import 'dart:math';
import 'dart:typed_data';

import 'package:tekartik_audio_waveform/audio_waveform.dart';
import 'package:tekartik_wav/sound_utils.dart';
import 'package:tekartik_wav/wav_file_fs.dart';
import 'package:test/test.dart';

void main() {
  group('AudioWaveformBuilder', () {
    test('blocks: min, max, rms per channel; a short last block', () {
      // Stereo, 10 frames, blocks of 4: left a ramp, right a constant.
      var samples = Float32List.fromList([
        for (var i = 0; i < 10; i++) ...[i / 10, -0.5],
      ]);
      var waveform = AudioWaveform.fromSamples(
        samples,
        sampleRate: 10,
        channels: 2,
        blockFrames: 4,
      );
      expect(waveform.frames, 10);
      expect(waveform.blockCount, 3);
      expect(waveform.duration, const Duration(seconds: 1));
      expect(waveform.mins[0], [0, closeTo(0.4, 1e-6), closeTo(0.8, 1e-6)]);
      expect(waveform.maxs[0], [
        closeTo(0.3, 1e-6),
        closeTo(0.7, 1e-6),
        closeTo(0.9, 1e-6),
      ]);
      expect(waveform.rmss[1], everyElement(closeTo(0.5, 1e-6)));
      expect(waveform.peak, closeTo(0.9, 1e-6));
    });

    test('samples in pieces, a frame cut in two: the same', () {
      var random = Random(1);
      var samples = Float32List.fromList([
        for (var i = 0; i < 3001; i++) random.nextDouble() * 2 - 1,
      ]);
      var whole = AudioWaveform.fromSamples(
        samples,
        sampleRate: 8000,
        channels: 1,
        blockFrames: 100,
      );
      var builder = AudioWaveformBuilder(sampleRate: 8000, blockFrames: 100);
      for (var i = 0; i < samples.length; i += 77) {
        builder.add(samples.sublist(i, min(i + 77, samples.length)));
      }
      var pieces = builder.build();
      expect(pieces.mins[0], whole.mins[0]);
      expect(pieces.rmss[0], whole.rmss[0]);

      // Stereo cut in the middle of a frame.
      var stereo = AudioWaveformBuilder(
        sampleRate: 8000,
        channels: 2,
        blockFrames: 2,
      );
      stereo
        ..add([0.1, 0.2, 0.3])
        ..add([0.4]);
      var built = stereo.build();
      expect(built.frames, 2);
      expect(built.maxs[0], [closeTo(0.3, 1e-6)]);
      expect(built.maxs[1], [closeTo(0.4, 1e-6)]);
    });
  });

  group('AudioWaveform', () {
    // One second at 1000 Hz: silence, then a full scale square.
    var samples = Float32List(1000);
    for (var i = 500; i < 1000; i++) {
      samples[i] = i.isEven ? 1 : -1;
    }
    var waveform = AudioWaveform.fromSamples(
      samples,
      sampleRate: 1000,
      blockFrames: 10,
    );

    test('columns: wider and narrower than a block, a part, past the end', () {
      var two = waveform.columns(2);
      expect(two[0].peak, 0);
      expect(two[1].min, -1);
      expect(two[1].max, 1);
      expect(two[1].rms, closeTo(1, 1e-6));
      // 1000 columns of 100 blocks: each one its block.
      var fine = waveform.columns(1000);
      expect(fine, hasLength(1000));
      expect(fine[499].peak, 0);
      expect(fine[500].peak, 1);
      // The second half only.
      var half = waveform.columns(4, start: 500);
      expect(half.every((column) => column.peak == 1), isTrue);
      // Past the end: silent.
      var past = waveform.columns(4, start: 500, end: 1500);
      expect(past.last.peak, 0);
      expect(waveform.columns(0), isEmpty);
      expect(waveform.frameAt(const Duration(milliseconds: 250)), 250);
      expect(waveform.timeOf(750), const Duration(milliseconds: 750));
    });

    test('columns: the RMS weighs the frames of each block, a short last '
        'one', () {
      // 2560 frames: blocks of 1024, 1024, then 512.
      var source = AudioWaveform(
        sampleRate: 48000,
        channels: 1,
        frames: 2560,
        blockFrames: 1024,
        mins: [
          _f([-0.3, -0.3, -0.9]),
        ],
        maxs: [
          _f([0.3, 0.3, 0.9]),
        ],
        rmss: [
          _f([0.3, 0.3, 0.9]),
        ],
      );
      // (0.09 * 1024 + 0.09 * 1024 + 0.81 * 512) / 2560, not their mean.
      expect(source.columns(1).single.rms, closeTo(sqrt(599.04 / 2560), 1e-6));
      // A column inside a block: that block's RMS.
      expect(source.columns(10)[9].rms, closeTo(0.9, 1e-6));
    });

    test('JSON: the duration, the values back, the meta', () {
      var json = waveform.withMeta({'size': 1234}).toJson();
      expect(json['format'], audioWaveformJsonFormat);
      expect(json['durationMs'], 1000);
      var back = AudioWaveform.fromJsonText(
        AudioWaveform.fromJson(json).toJsonText(),
      );
      expect(back.frames, 1000);
      expect(back.blockCount, 100);
      expect(back.meta, {'size': 1234});
      // 16 bit: the envelope never smaller.
      for (var i = 0; i < back.blockCount; i++) {
        expect(back.mins[0][i], lessThanOrEqualTo(waveform.mins[0][i]));
        expect(back.maxs[0][i], greaterThanOrEqualTo(waveform.maxs[0][i]));
        expect(back.rmss[0][i], closeTo(waveform.rmss[0][i], 1e-4));
      }
      expect(
        () => AudioWaveform.fromJson({'format': 'other'}),
        throwsFormatException,
      );
      expect(
        () => AudioWaveform.fromJson({...json, 'version': 99}),
        throwsFormatException,
      );
    });

    test('a sample that is not a number counts as 0', () {
      var waveform = AudioWaveform.fromSamples(
        Float32List.fromList([
          0.5,
          double.nan,
          double.infinity,
          double.negativeInfinity,
        ]),
        sampleRate: 8000,
        blockFrames: 4,
      );
      expect(waveform.maxs[0], [0.5]);
      expect(waveform.mins[0], [0]);
      expect(waveform.rmss[0][0], closeTo(0.25, 1e-6));
      expect(AudioWaveform.fromJson(waveform.toJson()).blockCount, 1);
    });

    test('a WAV without sample keeps the meta', () async {
      var waveform = await audioWaveformFromWav(
        Stream.value(
          writeWavBytes(
            sampleRate: 8000,
            numChannels: 1,
            soundBuffers: [SoundBuffer(8000, 0)],
          ),
        ),
        blockFrames: 80,
        meta: {'name': 'a.wav'},
      );
      expect(waveform.frames, 0);
      expect(waveform.blockFrames, 80);
      expect(waveform.meta, {'name': 'a.wav'});
    });

    test('from a WAV stream', () async {
      var buffer = SoundBuffer(8000, 800);
      for (var i = 0; i < 800; i++) {
        buffer[i] = 0.5 * sin(2 * pi * 440 * i / 8000);
      }
      var bytes = writeWavBytes(
        sampleRate: 8000,
        numChannels: 1,
        soundBuffers: [buffer],
      );
      var fromWav = await audioWaveformFromWav(
        Stream.fromIterable([
          for (var i = 0; i < bytes.length; i += 100)
            bytes.sublist(i, min(i + 100, bytes.length)),
        ]),
        blockFrames: 80,
        meta: {'name': 'a.wav'},
      );
      expect(fromWav.sampleRate, 8000);
      expect(fromWav.frames, 800);
      expect(fromWav.blockCount, 10);
      expect(fromWav.peak, closeTo(0.5, 0.01));
      expect(fromWav.rmss[0][3], closeTo(0.5 / sqrt2, 0.02));
      expect(fromWav.meta['name'], 'a.wav');
    });
  });

  group('preview', () {
    test('800 blocks at most, channels merged, the sound unchanged', () {
      // 4 min stereo at 48 kHz, 1024-frame blocks (11250), random values.
      var source = _syntheticWaveform(seconds: 240, channels: 2);
      var preview = source.preview();
      expect(preview.channels, 1);
      expect(preview.blockCount, lessThanOrEqualTo(800));
      expect(preview.blockFrames, (source.frames / 800).ceil());
      expect(preview.frames, source.frames);
      expect(preview.sampleRate, source.sampleRate);
      expect(preview.duration, source.duration);
      expect(preview.peak, source.peak);
      expect(preview.toJsonText().length, lessThan(7000));
    });

    test(
      'a block: the lowest and highest of the channels and blocks it covers',
      () {
        // 2 channels, 4 blocks of 1024 frames (4096 frames).
        var source = AudioWaveform(
          sampleRate: 48000,
          channels: 2,
          frames: 4096,
          blockFrames: 1024,
          mins: [
            _f([-0.1, -0.5, -0.2, -0.3]),
            _f([-0.4, -0.1, -0.1, -0.6]),
          ],
          maxs: [
            _f([0.2, 0.1, 0.4, 0.3]),
            _f([0.1, 0.3, 0.2, 0.5]),
          ],
          rmss: [
            _f([0.1, 0.2, 0.3, 0.4]),
            _f([0.2, 0.2, 0.1, 0.1]),
          ],
        );
        var preview = source.preview(blocks: 2);
        expect(preview.blockFrames, 2048);
        expect(preview.mins.single, [closeTo(-0.5, 1e-6), closeTo(-0.6, 1e-6)]);
        expect(preview.maxs.single, [closeTo(0.3, 1e-6), closeTo(0.5, 1e-6)]);
        expect(preview.rmss.single, [
          closeTo(sqrt(0.0325), 1e-6),
          closeTo(sqrt(0.0675), 1e-6),
        ]);
      },
    );

    test('a block over parts of the source blocks: the RMS by frames', () {
      // 3072 frames in 3 blocks of 1024; 2 preview blocks of 1536 frames:
      // the first one is block 0 and half of block 1.
      var source = AudioWaveform(
        sampleRate: 48000,
        channels: 1,
        frames: 3072,
        blockFrames: 1024,
        mins: [
          _f([0, -0.6, 0]),
        ],
        maxs: [
          _f([0, 0.6, 0]),
        ],
        rmss: [
          _f([0, 0.6, 0]),
        ],
      );
      var preview = source.preview(blocks: 2);
      expect(preview.blockFrames, 1536);
      // (0 * 1024 + 0.36 * 512) / 1536 = 0.12 (the mean would be 0.18).
      expect(preview.rmss.single, [
        closeTo(sqrt(0.12), 1e-6),
        closeTo(sqrt(0.12), 1e-6),
      ]);
      // The envelope still covers every block it touches.
      expect(preview.maxs.single, [closeTo(0.6, 1e-6), closeTo(0.6, 1e-6)]);
    });

    test('blocks under 1: an ArgumentError', () {
      var source = _syntheticWaveform(seconds: 1, channels: 1);
      expect(() => source.preview(blocks: 0), throwsArgumentError);
      expect(() => source.preview(blocks: -1), throwsArgumentError);
    });

    test('never finer than the source; meta kept', () {
      var source = _syntheticWaveform(seconds: 1, channels: 1); // 47 blocks
      var preview = source.withMeta({'title': 'x'}).preview();
      expect(preview.blockFrames, source.blockFrames);
      expect(preview.blockCount, source.blockCount);
      expect(preview.meta, {'title': 'x'});
    });

    test('an empty sound: an empty preview', () {
      var preview = AudioWaveform.empty(
        sampleRate: 48000,
        channels: 2,
      ).preview();
      expect([preview.channels, preview.blockCount, preview.frames], [1, 0, 0]);
    });
  });
}

Float32List _f(List<double> values) => Float32List.fromList(values);

/// A waveform of [seconds] at 48 kHz with random blocks (no samples: fast).
AudioWaveform _syntheticWaveform({
  required int seconds,
  required int channels,
  int blockFrames = 1024,
}) {
  var random = Random(1);
  var frames = seconds * 48000;
  var blocks = (frames / blockFrames).ceil();
  Float32List values(double Function() next) =>
      Float32List.fromList([for (var i = 0; i < blocks; i++) next()]);
  return AudioWaveform(
    sampleRate: 48000,
    channels: channels,
    frames: frames,
    blockFrames: blockFrames,
    mins: [
      for (var c = 0; c < channels; c++) values(() => -random.nextDouble()),
    ],
    maxs: [
      for (var c = 0; c < channels; c++) values(() => random.nextDouble()),
    ],
    rmss: [
      for (var c = 0; c < channels; c++) values(() => random.nextDouble() / 2),
    ],
  );
}
