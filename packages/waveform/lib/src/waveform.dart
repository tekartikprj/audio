import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

/// The frames of a block of [AudioWaveformBuilder] by default: about 21 ms
/// at 48 kHz, a 5 minute stereo sound in about 300 KB of JSON.
const audioWaveformDefaultBlockFrames = 1024;

/// What the JSON form of an [AudioWaveform] says it is (`format`).
const audioWaveformJsonFormat = 'tekartik_audio_waveform';

/// The version of the JSON form written.
const audioWaveformJsonVersion = 1;

/// The sound of a column of a drawing (a pixel, a bar): its lowest and
/// highest sample and its RMS, from -1 to 1 (the RMS from 0 to 1).
class AudioWaveformColumn {
  /// The lowest sample.
  final double min;

  /// The highest sample.
  final double max;

  /// The root mean square of the samples.
  final double rms;

  /// A column.
  const AudioWaveformColumn(this.min, this.max, this.rms);

  /// Nothing (silence, or past the end).
  static const silent = AudioWaveformColumn(0, 0, 0);

  /// The highest absolute sample.
  double get peak => max > -min ? max : -min;

  @override
  String toString() =>
      'AudioWaveformColumn(${min.toStringAsFixed(3)}, '
      '${max.toStringAsFixed(3)}, rms ${rms.toStringAsFixed(3)})';
}

/// A summary of a sound to draw it (an audio editor keeps one per track):
/// for each block of [blockFrames] frames and each channel, the lowest and
/// highest sample and the RMS. [columns] gives what to draw for any width
/// and any part of the sound, down to a block.
///
/// Built from samples by [AudioWaveformBuilder]; saved with [toJson] (the
/// values as 16 bit integers, base64, about 12 bytes per block and channel
/// of text) and read back with [AudioWaveform.fromJson].
class AudioWaveform {
  /// The frames per second of the sound.
  final int sampleRate;

  /// Its channels.
  final int channels;

  /// Its frames (samples per channel): its length.
  final int frames;

  /// The frames of a block (the last one may be shorter).
  final int blockFrames;

  /// The lowest sample of each block, a list per channel.
  final List<Float32List> mins;

  /// The highest sample of each block, a list per channel.
  final List<Float32List> maxs;

  /// The RMS of each block, a list per channel.
  final List<Float32List> rmss;

  /// What the app keeps with it (the source file's size and date, a
  /// title...): JSON values, written and read back as they are.
  final Map<String, Object?> meta;

  /// A waveform; [mins], [maxs] and [rmss] have a list per channel of the
  /// same length, one value per block.
  AudioWaveform({
    required this.sampleRate,
    required this.channels,
    required this.frames,
    required this.blockFrames,
    required this.mins,
    required this.maxs,
    required this.rmss,
    this.meta = const {},
  }) {
    if (mins.length != channels ||
        maxs.length != channels ||
        rmss.length != channels) {
      throw ArgumentError('one list per channel ($channels)');
    }
  }

  /// The silence of [frames] frames (no block).
  factory AudioWaveform.empty({
    int sampleRate = 48000,
    int channels = 1,
    int blockFrames = audioWaveformDefaultBlockFrames,
  }) => AudioWaveform(
    sampleRate: sampleRate,
    channels: channels,
    frames: 0,
    blockFrames: blockFrames,
    mins: List.generate(channels, (_) => Float32List(0)),
    maxs: List.generate(channels, (_) => Float32List(0)),
    rmss: List.generate(channels, (_) => Float32List(0)),
  );

  /// The waveform of [samples] (interleaved, [channels] per frame).
  factory AudioWaveform.fromSamples(
    Float32List samples, {
    required int sampleRate,
    int channels = 1,
    int blockFrames = audioWaveformDefaultBlockFrames,
    Map<String, Object?> meta = const {},
  }) => (AudioWaveformBuilder(
    sampleRate: sampleRate,
    channels: channels,
    blockFrames: blockFrames,
  )..add(samples)).build(meta: meta);

  /// Reads the JSON form of [toJson]. Throws a [FormatException] on another
  /// format or a later version.
  factory AudioWaveform.fromJson(Map<String, Object?> json) {
    if (json['format'] != audioWaveformJsonFormat) {
      throw FormatException('not a waveform: ${json['format']}');
    }
    var version = json['version'];
    if (version is! int || version > audioWaveformJsonVersion) {
      throw FormatException('waveform version $version');
    }
    var channels = json['channels'] as int;
    List<Float32List> values(String key, {bool unsigned = false}) {
      var list = json[key] as List;
      return [
        for (var text in list.cast<String>())
          _decode(base64.decode(text), unsigned: unsigned),
      ];
    }

    return AudioWaveform(
      sampleRate: json['sampleRate'] as int,
      channels: channels,
      frames: json['frames'] as int,
      blockFrames: json['blockFrames'] as int,
      mins: values('min'),
      maxs: values('max'),
      rmss: values('rms', unsigned: true),
      meta: (json['meta'] as Map?)?.cast<String, Object?>() ?? const {},
    );
  }

  /// Reads the JSON text of [toJsonText].
  factory AudioWaveform.fromJsonText(String text) =>
      AudioWaveform.fromJson((jsonDecode(text) as Map).cast<String, Object?>());

  /// Its blocks.
  int get blockCount => channels == 0 ? 0 : mins.first.length;

  /// Its length.
  Duration get duration => Duration(
    microseconds: frames * Duration.microsecondsPerSecond ~/ sampleRate,
  );

  /// The highest absolute sample of the sound (0 to 1).
  double get peak {
    var peak = 0.0;
    for (var channel = 0; channel < channels; channel++) {
      for (var value in mins[channel]) {
        peak = max(peak, -value);
      }
      for (var value in maxs[channel]) {
        peak = max(peak, value);
      }
    }
    return peak;
  }

  /// The frame at [time] (clamped to the sound).
  int frameAt(Duration time) =>
      (time.inMicroseconds * sampleRate ~/ Duration.microsecondsPerSecond)
          .clamp(0, frames);

  /// The time of [frame].
  Duration timeOf(int frame) => Duration(
    microseconds: frame * Duration.microsecondsPerSecond ~/ sampleRate,
  );

  /// What to draw in [count] columns from frame [start] to [end] (the
  /// whole sound by default), of [channel] (every channel together when
  /// null): each column the blocks it covers merged (the lowest and highest
  /// of them, the RMS over the column's frames), the block it falls in
  /// when narrower than a block, [AudioWaveformColumn.silent] past the end.
  List<AudioWaveformColumn> columns(
    int count, {
    int start = 0,
    int? end,
    int? channel,
  }) {
    var last = end ?? frames;
    if (count <= 0 || last <= start) {
      return List.filled(count < 0 ? 0 : count, AudioWaveformColumn.silent);
    }
    var lanes = channel == null
        ? [for (var c = 0; c < channels; c++) c]
        : [channel];
    var span = (last - start) / count;
    return List.generate(count, (index) {
      var from = start + index * span;
      var to = from + span;
      if (from >= frames) {
        return AudioWaveformColumn.silent;
      }
      var firstBlock = from ~/ blockFrames;
      var lastBlock = max(firstBlock, (to.ceil() - 1) ~/ blockFrames);
      lastBlock = min(lastBlock, blockCount - 1);
      if (firstBlock > lastBlock) {
        return AudioWaveformColumn.silent;
      }
      var low = double.infinity;
      var high = double.negativeInfinity;
      // The mean of the squares over the column's frames: each block's
      // weighs the frames it has in the column (a part at either edge, a
      // short last block).
      var squares = 0.0;
      var weights = 0.0;
      for (var block = firstBlock; block <= lastBlock; block++) {
        var blockStart = block * blockFrames;
        var blockEnd = min(blockStart + blockFrames, frames);
        var weight = max(0.0, min(to, blockEnd) - max(from, blockStart));
        for (var lane in lanes) {
          low = min(low, mins[lane][block]);
          high = max(high, maxs[lane][block]);
          var rms = rmss[lane][block];
          squares += rms * rms * weight;
          weights += weight;
        }
      }
      return AudioWaveformColumn(
        low,
        high,
        weights > 0 ? sqrt(squares / weights) : 0,
      );
    });
  }

  /// A copy of at most [blocks] blocks over the whole sound, its channels
  /// merged (one channel: the lowest and highest sample of all of them): what
  /// a mini player draws, 800 blocks in about 6 KB of JSON where a 4 minute
  /// stereo sound is 180 KB. Never finer than this waveform; [frames],
  /// [sampleRate] and [meta] are kept.
  AudioWaveform preview({int blocks = 800}) {
    if (blocks < 1) {
      throw ArgumentError.value(blocks, 'blocks', '1 at least');
    }
    var previewBlockFrames = max(blockFrames, (frames / blocks).ceil());
    var count = (frames / previewBlockFrames).ceil();
    var columns = this.columns(count, end: count * previewBlockFrames);
    return AudioWaveform(
      sampleRate: sampleRate,
      channels: 1,
      frames: frames,
      blockFrames: previewBlockFrames,
      mins: [
        Float32List.fromList([for (var c in columns) c.min]),
      ],
      maxs: [
        Float32List.fromList([for (var c in columns) c.max]),
      ],
      rmss: [
        Float32List.fromList([for (var c in columns) c.rms]),
      ],
      meta: meta,
    );
  }

  /// The JSON form: the format, its version, the sound (`sampleRate`,
  /// `channels`, `frames`, `durationMs`), `blockFrames`, then per channel
  /// the values of the blocks as 16 bit little endian integers in base64
  /// (`min`, `max`: -32767 to 32767; `rms`: 0 to 65535), and [meta].
  Map<String, Object?> toJson() => {
    'format': audioWaveformJsonFormat,
    'version': audioWaveformJsonVersion,
    'sampleRate': sampleRate,
    'channels': channels,
    'frames': frames,
    'durationMs': duration.inMilliseconds,
    'blockFrames': blockFrames,
    'min': [for (var list in mins) base64.encode(_encode(list, round: -1))],
    'max': [for (var list in maxs) base64.encode(_encode(list, round: 1))],
    'rms': [
      for (var list in rmss) base64.encode(_encode(list, unsigned: true)),
    ],
    if (meta.isNotEmpty) 'meta': meta,
  };

  /// [toJson] as text.
  String toJsonText() => jsonEncode(toJson());

  /// A copy with [meta].
  AudioWaveform withMeta(Map<String, Object?> meta) => AudioWaveform(
    sampleRate: sampleRate,
    channels: channels,
    frames: frames,
    blockFrames: blockFrames,
    mins: mins,
    maxs: maxs,
    rmss: rmss,
    meta: meta,
  );

  // 16 bit little endian; the lows rounded down, the highs up, so the
  // envelope read back is never smaller than the sound.
  static Uint8List _encode(
    Float32List values, {
    int round = 0,
    bool unsigned = false,
  }) {
    var data = ByteData(values.length * 2);
    for (var (i, value) in values.indexed) {
      if (unsigned) {
        data.setUint16(
          i * 2,
          (value * 65535).round().clamp(0, 65535),
          Endian.little,
        );
      } else {
        var scaled = value * 32767;
        var integer = round < 0
            ? scaled.floor()
            : round > 0
            ? scaled.ceil()
            : scaled.round();
        data.setInt16(i * 2, integer.clamp(-32767, 32767), Endian.little);
      }
    }
    return data.buffer.asUint8List();
  }

  static Float32List _decode(Uint8List bytes, {bool unsigned = false}) {
    var data = ByteData.sublistView(bytes);
    var values = Float32List(bytes.length ~/ 2);
    for (var i = 0; i < values.length; i++) {
      values[i] = unsigned
          ? data.getUint16(i * 2, Endian.little) / 65535
          : data.getInt16(i * 2, Endian.little) / 32767;
    }
    return values;
  }

  @override
  String toString() =>
      'AudioWaveform($channels ch, $sampleRate Hz, $frames frames, '
      '$blockCount blocks of $blockFrames)';
}

/// Builds an [AudioWaveform] from samples as they come: [add] them (a
/// recording, the chunks of a stream), then [build].
class AudioWaveformBuilder {
  /// The frames per second of the sound.
  final int sampleRate;

  /// Its channels.
  final int channels;

  /// The frames of a block.
  final int blockFrames;

  final List<List<double>> _mins;
  final List<List<double>> _maxs;
  final List<List<double>> _rmss;
  final List<double> _low;
  final List<double> _high;
  final List<double> _squares;
  var _inBlock = 0;
  var _frames = 0;
  // Samples of a frame not complete yet.
  final _partial = <double>[];

  /// A builder of a sound of [channels] at [sampleRate], by blocks of
  /// [blockFrames] frames.
  AudioWaveformBuilder({
    required this.sampleRate,
    this.channels = 1,
    this.blockFrames = audioWaveformDefaultBlockFrames,
  }) : _mins = List.generate(channels, (_) => <double>[]),
       _maxs = List.generate(channels, (_) => <double>[]),
       _rmss = List.generate(channels, (_) => <double>[]),
       _low = List.filled(channels, double.infinity),
       _high = List.filled(channels, double.negativeInfinity),
       _squares = List.filled(channels, 0) {
    if (channels < 1 || sampleRate < 1 || blockFrames < 1) {
      throw ArgumentError('channels, sampleRate and blockFrames: 1 at least');
    }
  }

  /// The frames added so far.
  int get frames => _frames;

  /// Adds [samples], interleaved ([channels] per frame); a frame cut
  /// between two calls is completed by the next one. A sample that is not a
  /// finite number (a float file may hold one) counts as 0.
  void add(List<double> samples) {
    var index = 0;
    if (_partial.isNotEmpty) {
      while (_partial.length < channels && index < samples.length) {
        _partial.add(samples[index++]);
      }
      if (_partial.length < channels) {
        return;
      }
      _addFrame(_partial, 0);
      _partial.clear();
    }
    var whole = (samples.length - index) ~/ channels * channels + index;
    for (; index < whole; index += channels) {
      _addFrame(samples, index);
    }
    for (; index < samples.length; index++) {
      _partial.add(samples[index]);
    }
  }

  void _addFrame(List<double> samples, int offset) {
    for (var channel = 0; channel < channels; channel++) {
      var value = samples[offset + channel];
      if (!value.isFinite) {
        value = 0;
      }
      if (value < _low[channel]) {
        _low[channel] = value;
      }
      if (value > _high[channel]) {
        _high[channel] = value;
      }
      _squares[channel] += value * value;
    }
    _frames++;
    if (++_inBlock == blockFrames) {
      _endBlock();
    }
  }

  void _endBlock() {
    for (var channel = 0; channel < channels; channel++) {
      _mins[channel].add(_low[channel]);
      _maxs[channel].add(_high[channel]);
      _rmss[channel].add(sqrt(_squares[channel] / _inBlock));
      _low[channel] = double.infinity;
      _high[channel] = double.negativeInfinity;
      _squares[channel] = 0;
    }
    _inBlock = 0;
  }

  /// The waveform of what was added (its last block shorter when it is not
  /// complete), with [meta]; adding more then building again goes on.
  AudioWaveform build({Map<String, Object?> meta = const {}}) {
    List<Float32List> lists(
      List<List<double>> blocks,
      List<double> current,
      double Function(int channel) partial,
    ) => [
      for (var channel = 0; channel < channels; channel++)
        Float32List.fromList([
          ...blocks[channel],
          if (_inBlock > 0) partial(channel),
        ]),
    ];
    return AudioWaveform(
      sampleRate: sampleRate,
      channels: channels,
      frames: _frames,
      blockFrames: blockFrames,
      mins: lists(_mins, _low, (c) => _low[c]),
      maxs: lists(_maxs, _high, (c) => _high[c]),
      rmss: lists(_rmss, _squares, (c) => sqrt(_squares[c] / _inBlock)),
      meta: meta,
    );
  }
}
