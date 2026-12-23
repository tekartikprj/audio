@TestOn('vm')
library;

import 'dart:io' as io;
import 'dart:math';
import 'dart:typed_data';

import 'package:fs_shim/fs_shim.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:tekartik_audio_convert/audio_convert.dart';
import 'package:tekartik_audio_convert/audio_convert_io.dart';
import 'package:tekartik_audio_tag/audio_tag.dart';
import 'package:test/test.dart';

import '../bin/audio_convert.dart' as command;

/// One second of a 440 Hz tone, 24 bit stereo at [sampleRate].
Uint8List wav({int sampleRate = 48000}) {
  var dataSize = sampleRate * 6;
  var bytes = Uint8List(44 + dataSize);
  var data = ByteData.sublistView(bytes);
  void text(int offset, String text) =>
      bytes.setRange(offset, offset + 4, text.codeUnits);
  text(0, 'RIFF');
  data.setUint32(4, 36 + dataSize, Endian.little);
  text(8, 'WAVE');
  text(12, 'fmt ');
  data
    ..setUint32(16, 16, Endian.little)
    ..setUint16(20, 1, Endian.little)
    ..setUint16(22, 2, Endian.little)
    ..setUint32(24, sampleRate, Endian.little)
    ..setUint32(28, sampleRate * 6, Endian.little)
    ..setUint16(32, 6, Endian.little)
    ..setUint16(34, 24, Endian.little);
  text(36, 'data');
  data.setUint32(40, dataSize, Endian.little);
  for (var i = 0; i < sampleRate; i++) {
    var value = (sin(2 * pi * 440 * i / sampleRate) * 0.5 * 0x7fffff).round();
    for (var offset in [44 + i * 6, 47 + i * 6]) {
      bytes[offset] = value & 0xff;
      bytes[offset + 1] = (value >> 8) & 0xff;
      bytes[offset + 2] = (value >> 16) & 0xff;
    }
  }
  return bytes;
}

/// The first MPEG frame header after the ID3v2 tag: the bitrate (kbit/s) and
/// the rate.
(int, int) mp3Header(Uint8List bytes) {
  var start = Id3Tag.sizeOf(bytes) ?? 0;
  expect(bytes[start], 0xff);
  // MPEG-1 Layer III, no CRC.
  expect(bytes[start + 1] & 0xfe, 0xfa);
  const bitrates = [
    ...[0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320],
  ];
  return (
    bitrates[bytes[start + 2] >> 4],
    const [44100, 48000, 32000][(bytes[start + 2] >> 2) & 3],
  );
}

void main() {
  var skip = audioFindFfmpeg() == null ? 'ffmpeg not installed' : null;
  var fs = fileSystemIo;
  late String dir;

  setUp(() {
    dir = io.Directory.systemTemp.createTempSync('audio_convert').path;
  });
  tearDown(() => io.Directory(dir).deleteSync(recursive: true));

  Future<void> write(String path, Uint8List bytes) async {
    var file = io.File(p.join(dir, path));
    file.parent.createSync(recursive: true);
    file.writeAsBytesSync(bytes);
  }

  Uint8List read(String path) => io.File(p.join(dir, path)).readAsBytesSync();

  test('ffmpeg: a constant bitrate, the rate of the sound', () async {
    await write('a b:c.wav', wav());
    await write('high.wav', wav(sampleRate: 96000));
    await write('text.wav', Uint8List.fromList('not a sound'.codeUnits));
    const encoder = AudioEncoderFfmpeg();
    var output = p.join(dir, 'out.mp3');
    await encoder.encodeMp3(p.join(dir, 'a b:c.wav'), output, bitrate: 192);
    expect(mp3Header(read('out.mp3')), (192, 48000));
    // One second, at 192 kbit/s.
    expect(read('out.mp3').length, closeTo(24000, 2500));
    expect(AudioFileTags.decode(read('out.mp3')).hasTags, isFalse);
    await encoder.encodeMp3(p.join(dir, 'high.wav'), output, bitrate: 320);
    expect(mp3Header(read('out.mp3')), (320, 48000));
    await expectLater(
      encoder.encodeMp3(p.join(dir, 'text.wav'), output, bitrate: 192),
      throwsA(isA<AudioConvertException>()),
    );
  }, skip: skip ?? (io.Platform.isWindows ? 'a : in a name' : null));

  test('ffmpeg missing', () async {
    await expectLater(
      const AudioEncoderFfmpeg(
        ffmpegPath: '/no/ffmpeg',
      ).encodeMp3('a.wav', p.join(dir, 'a.mp3'), bitrate: 192),
      throwsA(isA<AudioConvertException>()),
    );
  });

  test('command line', () async {
    var cover = img.encodePng(img.Image(width: 600, height: 600));
    await write('Album WAV/01 - One.wav', wav());
    await write('Album WAV/notes.txt', Uint8List(1));
    await write('Album MP3/01 One.mp3', wav());
    var tag = Id3Tag()
      ..setField(AudioTagField.title, 'One')
      ..setFrontCover(AudioTagPicture(mimeType: 'image/png', data: cover));
    await audioFileWriteTag(fs.file(p.join(dir, 'Album MP3/01 One.mp3')), tag);

    var tagFolder = p.join(dir, 'Album MP3');
    var arguments = ['--tags', tagFolder, p.join(dir, 'Album WAV')];
    await command.main(['mp3', '-n', ...arguments]);
    expect(io.Directory(p.join(dir, 'Album MP3 192')).existsSync(), isFalse);
    await command.main([
      ...['mp3', '--cover-size', '300', '--cover-format', 'jpeg'],
      ...arguments,
    ]);
    expect(io.exitCode, 0);
    var bytes = read('Album MP3 192/01 - One.mp3');
    expect(mp3Header(bytes).$1, 192);
    var tags = AudioFileTags.decode(bytes);
    expect(tags.getField(AudioTagField.title), 'One');
    expect(tags.frontCover!.mimeType, 'image/jpeg');
    expect(audioTagImageSize(tags.frontCover!.data)!.width, 300);

    // Then the tags of the original on it: the whole cover.
    await command.main([
      ...['tags', '--from', tagFolder, '--cover-size', '0'],
      p.join(dir, 'Album MP3 192'),
    ]);
    expect(io.exitCode, 0);
    tags = AudioFileTags.decode(read('Album MP3 192/01 - One.mp3'));
    expect(tags.frontCover!.data, cover);

    // Already there: left, and told.
    await command.main(['mp3', ...arguments]);
    expect(io.exitCode, 1);
    io.exitCode = 0;
  }, skip: skip);
}
