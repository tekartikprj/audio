import 'dart:typed_data';

import 'package:tekartik_wav/wav_stream.dart';
import 'package:test/test.dart';

/// A WAV file of [samples] (interleaved) in the format given; [dataSize]
/// overrides the size of the data chunk (`0xFFFFFFFF`: written to a pipe),
/// [extra] adds a chunk before the data one.
Uint8List wavBytes(
  List<double> samples, {
  int channels = 1,
  int sampleRate = 8000,
  int bits = 16,
  bool float = false,
  bool extensible = false,
  int? dataSize,
  bool extra = false,
}) {
  var sampleBytes = bits ~/ 8;
  var data = ByteData(samples.length * sampleBytes);
  for (var (i, value) in samples.indexed) {
    var o = i * sampleBytes;
    switch ((float, bits)) {
      case (true, 32):
        data.setFloat32(o, value, Endian.little);
      case (true, _):
        data.setFloat64(o, value, Endian.little);
      case (false, 8):
        data.setUint8(o, (value * 128 + 128).round().clamp(0, 255));
      case (false, 16):
        data.setInt16(o, (value * 32768).round().clamp(-32768, 32767), .little);
      case (false, 24):
        var v = (value * 8388608).round().clamp(-8388608, 8388607);
        data.setUint8(o, v & 0xFF);
        data.setUint8(o + 1, (v >> 8) & 0xFF);
        data.setInt8(o + 2, v >> 16);
      case (false, _):
        data.setInt32(
          o,
          (value * 2147483648).round().clamp(-2147483648, 2147483647),
          Endian.little,
        );
    }
  }
  var fmtSize = extensible ? 40 : 16;
  var fmt = ByteData(fmtSize)
    ..setUint16(0, extensible ? 0xFFFE : (float ? 3 : 1), Endian.little)
    ..setUint16(2, channels, Endian.little)
    ..setUint32(4, sampleRate, Endian.little)
    ..setUint32(8, sampleRate * channels * sampleBytes, Endian.little)
    ..setUint16(12, channels * sampleBytes, Endian.little)
    ..setUint16(14, bits, Endian.little);
  if (extensible) {
    fmt
      ..setUint16(16, 22, Endian.little)
      ..setUint16(24, float ? 3 : 1, Endian.little);
  }
  var builder = BytesBuilder();
  void id(String text) => builder.add(text.codeUnits);
  void u32(int value) => builder.add(
    (ByteData(4)..setUint32(0, value, Endian.little)).buffer.asUint8List(),
  );
  id('RIFF');
  u32(0xFFFFFFFF);
  id('WAVE');
  id('fmt ');
  u32(fmtSize);
  builder.add(fmt.buffer.asUint8List());
  if (extra) {
    id('LIST');
    u32(3);
    builder.add([1, 2, 3, 0]);
  }
  id('data');
  u32(dataSize ?? data.lengthInBytes);
  builder.add(data.buffer.asUint8List());
  return builder.takeBytes();
}

/// [bytes] in pieces of [size].
Stream<List<int>> pieces(Uint8List bytes, int size) async* {
  for (var i = 0; i < bytes.length; i += size) {
    yield Uint8List.sublistView(
      bytes,
      i,
      i + size < bytes.length ? i + size : bytes.length,
    );
  }
}

Future<(WavStreamFormat, List<double>)> readAll(
  Uint8List bytes, {
  int piece = 7,
}) async {
  WavStreamFormat? format;
  var samples = <double>[];
  await for (var chunk in wavSampleChunks(pieces(bytes, piece))) {
    format = chunk.format;
    expect(chunk.samples.length % chunk.format.channels, 0);
    samples.addAll(chunk.samples);
  }
  return (format!, samples);
}

void main() {
  const values = [0.0, 0.5, -0.5, 0.25, -1.0, 0.75];
  group('wavSampleChunks', () {
    for (var (bits, float, tolerance) in [
      (8, false, 1 / 128),
      (16, false, 1 / 32768),
      (24, false, 1 / 8388608),
      (32, false, 1e-9),
      (32, true, 0.0),
      (64, true, 0.0),
    ]) {
      test('$bits bit${float ? ' float' : ''}', () async {
        var (format, samples) = await readAll(
          wavBytes(values, channels: 2, bits: bits, float: float),
        );
        expect(format.channels, 2);
        expect(format.sampleRate, 8000);
        expect(format.bitsPerSample, bits);
        expect(format.float, float);
        expect(samples.length, values.length);
        for (var (i, value) in values.indexed) {
          expect(samples[i], closeTo(value, tolerance + 1e-7));
        }
      });
    }

    test('extensible, a chunk before the data, any piece size', () async {
      for (var piece in [1, 3, 64, 1000]) {
        var (format, samples) = await readAll(
          wavBytes(values, bits: 24, extensible: true, extra: true),
          piece: piece,
        );
        expect(format.bitsPerSample, 24);
        expect(samples, hasLength(values.length));
        expect(samples[1], closeTo(0.5, 1e-6));
      }
    });

    test('a data chunk of unknown size runs to the end', () async {
      var (_, samples) = await readAll(
        wavBytes(values, float: true, bits: 32, dataSize: 0xFFFFFFFF),
      );
      expect(samples, values);
    });

    test('a known data size: what follows is not read', () async {
      var bytes = wavBytes(values, bits: 16, dataSize: 4);
      var (_, samples) = await readAll(bytes);
      expect(samples, [0.0, 0.5]);
    });

    test("a 'fmt ' chunk of an odd size, cut anywhere", () async {
      var bytes = wavBytes(values);
      // 17 bytes and its padding byte
      var odd = Uint8List.fromList([
        ...bytes.sublist(0, 36),
        0,
        0,
        ...bytes.sublist(36),
      ])..[16] = 17;
      for (var piece = 1; piece < 60; piece++) {
        var (_, samples) = await readAll(odd, piece: piece);
        expect(samples, hasLength(values.length), reason: 'pieces of $piece');
        expect(samples[1], closeTo(0.5, 1e-4));
      }
    });

    test("a huge 'fmt ' chunk is refused at once", () async {
      var bytes = wavBytes(values);
      ByteData.sublistView(bytes).setUint32(16, 0xFFFFFFF0, Endian.little);
      var read = 0;
      Stream<List<int>> endless() async* {
        yield bytes;
        for (; read < 100; read++) {
          yield Uint8List(1000);
        }
      }

      await expectLater(
        wavSampleChunks(endless()).toList(),
        throwsFormatException,
      );
      expect(read, 0);
    });

    test('errors', () async {
      expect(
        readAll(Uint8List.fromList('RIFF....WAVX'.codeUnits)),
        throwsFormatException,
      );
      var header = wavBytes(values).sublist(0, 30);
      expect(readAll(header), throwsFormatException);
      var compressed = wavBytes(values)..[20] = 2;
      expect(readAll(compressed), throwsFormatException);
    });
  });
}
