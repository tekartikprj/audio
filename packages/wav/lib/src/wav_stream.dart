import 'dart:async';
import 'dart:typed_data';

import 'byte_utils.dart';

/// The format of the samples of a WAV stream ([wavSampleChunks]).
class WavStreamFormat {
  /// Its channels (1 mono, 2 stereo...).
  final int channels;

  /// Its frames per second (48000, 44100...).
  final int sampleRate;

  /// The bits of one sample: 8, 16, 24 or 32 (integer), 32 or 64 (float).
  final int bitsPerSample;

  /// Whether the samples are floats (WAVE_FORMAT_IEEE_FLOAT), else
  /// integers (WAVE_FORMAT_PCM).
  final bool float;

  /// A format.
  const WavStreamFormat({
    required this.channels,
    required this.sampleRate,
    required this.bitsPerSample,
    this.float = false,
  });

  /// The bytes of one frame (a sample of every channel).
  int get frameBytes => channels * (bitsPerSample ~/ 8);

  @override
  String toString() =>
      'WavStreamFormat($channels ch, $sampleRate Hz, $bitsPerSample bit'
      '${float ? ' float' : ''})';
}

/// Samples of a WAV stream: whole frames, interleaved (`l r l r...` in
/// stereo), each sample from -1 to 1.
class WavSampleChunk {
  /// The format of the stream.
  final WavStreamFormat format;

  /// The samples, interleaved, a whole number of frames.
  final Float32List samples;

  /// A chunk of [samples] in [format].
  const WavSampleChunk(this.format, this.samples);

  /// Its frames.
  int get frames => samples.length ~/ format.channels;
}

// 'RIFF', 'RF64', 'WAVE', 'fmt ', 'data' (big endian ids).
const _riff = 0x52494646;
const _rf64 = 0x52463634;
const _wave = 0x57415645;
const _fmt = 0x666d7420;
const _data = 0x64617461;

/// Reads the samples of the WAV file in [bytes] as they come, without
/// keeping the file in memory: integer PCM of 8, 16, 24 or 32 bits, float
/// of 32 or 64 bits, the extensible form of both; a data chunk of unknown
/// size (`0` or `0xFFFFFFFF`: a WAV written to a pipe, an RF64 file) runs
/// to the end of the stream. The chunks before the data one (`LIST`,
/// `JUNK`...) are skipped.
///
/// Throws a [FormatException] on what is not a WAV file of those formats,
/// and on a stream ending before its data chunk.
Stream<WavSampleChunk> wavSampleChunks(Stream<List<int>> bytes) async* {
  var reader = _WavStreamReader();
  await for (var data in bytes) {
    var chunk = reader.add(data);
    if (chunk != null) {
      yield chunk;
    }
    if (reader.done) {
      break;
    }
  }
  if (reader.format == null || !reader.dataStarted) {
    throw const FormatException('truncated: no data chunk');
  }
}

class _WavStreamReader {
  // Bytes received and not used yet.
  var _pending = Uint8List(0);
  var _headerRead = false;
  WavStreamFormat? format;
  var dataStarted = false;
  // Bytes of the data chunk still to come, null when unknown (to the end).
  int? _dataLeft;
  // Bytes of a chunk to skip.
  var _skip = 0;
  var done = false;

  WavSampleChunk? add(List<int> data) {
    _pending = _pending.isEmpty
        ? Uint8List.fromList(data)
        : (BytesBuilder(copy: false)
                ..add(_pending)
                ..add(data))
              .takeBytes();
    var offset = 0;
    int available() => _pending.length - offset;
    ByteData view(int length) =>
        ByteData.sublistView(_pending, offset, offset + length);
    if (!_headerRead) {
      if (available() < 12) {
        return null;
      }
      var header = view(12);
      var riff = header.getUint32(0);
      if ((riff != _riff && riff != _rf64) || header.getUint32(8) != _wave) {
        throw const FormatException('not a WAV file (RIFF/WAVE)');
      }
      offset += 12;
      _headerRead = true;
    }
    while (!dataStarted) {
      if (_skip > 0) {
        var count = _skip < available() ? _skip : available();
        offset += count;
        _skip -= count;
        if (_skip > 0) {
          _pending = Uint8List(0);
          return null;
        }
      }
      if (available() < 8) {
        _pending = Uint8List.sublistView(_pending, offset);
        return null;
      }
      var chunkHeader = view(8);
      var id = chunkHeader.getUint32(0);
      var size = chunkHeader.getUint32(4, Endian.little);
      if (id == _fmt) {
        if (size < 16) {
          throw FormatException("'fmt ' chunk of $size bytes, 16 at least");
        }
        if (size > wavFmtMaxSize) {
          // Never waited for in memory.
          throw FormatException("'fmt ' chunk of $size bytes");
        }
        if (available() < 8 + size) {
          _pending = Uint8List.sublistView(_pending, offset);
          return null;
        }
        format = _parseFormat(
          ByteData.sublistView(_pending, offset + 8, offset + 8 + size),
        );
        offset += 8 + size;
        // The padding byte, that may not be there yet.
        _skip = size.isOdd ? 1 : 0;
      } else if (id == _data) {
        if (format == null) {
          throw const FormatException("'data' chunk before the 'fmt ' chunk");
        }
        offset += 8;
        dataStarted = true;
        _dataLeft = size == 0 || size == 0xFFFFFFFF ? null : size;
      } else {
        offset += 8;
        _skip = size + (size.isOdd ? 1 : 0);
      }
    }
    // The data: whole frames now, the rest kept for the next bytes.
    var current = format!;
    var usable = available();
    var left = _dataLeft;
    if (left != null && usable >= left) {
      usable = left;
      done = true;
    }
    var frames = usable ~/ current.frameBytes;
    var length = frames * current.frameBytes;
    var samples = _decode(current, view(length), frames * current.channels);
    if (left != null) {
      _dataLeft = left - length;
    }
    offset += length;
    _pending = done ? Uint8List(0) : Uint8List.sublistView(_pending, offset);
    return samples.isEmpty ? null : WavSampleChunk(current, samples);
  }

  static WavStreamFormat _parseFormat(ByteData fmt) {
    var tag = fmt.getUint16(0, Endian.little);
    var channels = fmt.getUint16(2, Endian.little);
    var sampleRate = fmt.getUint32(4, Endian.little);
    var bits = fmt.getUint16(14, Endian.little);
    // WAVE_FORMAT_EXTENSIBLE: the format is the first 2 bytes of the sub
    // format GUID.
    if (tag == 0xFFFE && fmt.lengthInBytes >= 26) {
      tag = fmt.getUint16(24, Endian.little);
    }
    var float = tag == 3;
    if (tag != 1 && !float) {
      throw FormatException('WAV format $tag: PCM or float only');
    }
    if (float ? bits != 32 && bits != 64 : ![8, 16, 24, 32].contains(bits)) {
      throw FormatException('$bits bit${float ? ' float' : ''} samples');
    }
    if (channels == 0 || sampleRate == 0) {
      throw const FormatException('no channel or a sample rate of 0');
    }
    return WavStreamFormat(
      channels: channels,
      sampleRate: sampleRate,
      bitsPerSample: bits,
      float: float,
    );
  }

  static Float32List _decode(WavStreamFormat format, ByteData data, int count) {
    var samples = Float32List(count);
    switch ((format.float, format.bitsPerSample)) {
      case (true, 32):
        for (var i = 0; i < count; i++) {
          samples[i] = data.getFloat32(i * 4, Endian.little);
        }
      case (true, _):
        for (var i = 0; i < count; i++) {
          samples[i] = data.getFloat64(i * 8, Endian.little);
        }
      case (false, 8):
        for (var i = 0; i < count; i++) {
          samples[i] = (data.getUint8(i) - 128) / 128;
        }
      case (false, 16):
        for (var i = 0; i < count; i++) {
          samples[i] = data.getInt16(i * 2, Endian.little) / 32768;
        }
      case (false, 24):
        for (var i = 0; i < count; i++) {
          var o = i * 3;
          // Not `<< 16` for the signed byte: unsigned once compiled to js.
          var value =
              data.getInt8(o + 2) * 65536 +
              (data.getUint8(o + 1) << 8) +
              data.getUint8(o);
          samples[i] = value / 8388608;
        }
      case (false, _):
        for (var i = 0; i < count; i++) {
          samples[i] = data.getInt32(i * 4, Endian.little) / 2147483648;
        }
    }
    return samples;
  }
}
