import 'dart:math';
import 'dart:typed_data';

import 'package:tekartik_audio_eq/audio_eq.dart';
import 'package:test/test.dart';

const _rate = 48000;

Float32List _sine(double frequency, double amplitude, {int frames = 16384}) =>
    Float32List.fromList([
      for (var i = 0; i < frames; i++)
        amplitude * sin(2 * pi * frequency * i / _rate),
    ]);

/// The level of [spectrum] closest to [frequency], and the frequency of its
/// highest level.
(double, double) _at(EqSpectrum spectrum, double frequency) {
  var levels = spectrum.levels();
  var frequencies = spectrum.frequencies;
  var nearest = 0;
  var top = 0;
  for (var i = 0; i < frequencies.length; i++) {
    if ((frequencies[i] - frequency).abs() <
        (frequencies[nearest] - frequency).abs()) {
      nearest = i;
    }
    if (levels[i] > levels[top]) {
      top = i;
    }
  }
  return (levels[nearest], frequencies[top]);
}

void main() {
  group('spectrum', () {
    test('a sine: its level (dBFS) at its frequency', () {
      for (var (frequency, amplitude) in [
        (1000.0, 0.5),
        (5000.0, 1.0),
        (50.0, 0.25),
      ]) {
        var spectrum = EqSpectrum()..add(_sine(frequency, amplitude));
        var (level, top) = _at(spectrum, frequency);
        var expected = 20 * log(amplitude) / ln10;
        // A Hann window loses at most 1.4 dB between two bins.
        expect(level, closeTo(expected, 1.5), reason: '$frequency Hz');
        // Within a bin (5.9 Hz) in the bass.
        expect(
          top,
          closeTo(frequency, max(frequency * 0.05, 6)),
          reason: '$frequency',
        );
      }
    });

    test('a NaN sample does not last', () {
      var spectrum = EqSpectrum()
        ..add(_sine(1000, 0.5)..[16000] = double.nan)
        ..levels()
        ..add(_sine(1000, 0.5)..[16000] = double.infinity);
      expect(spectrum.levels().every((level) => level.isFinite), isTrue);
      var (level, _) = _at(spectrum, 1000);
      expect(level, closeTo(20 * log(0.5) / ln10, 1.5));
    });

    test('silence, then a fall at its release speed', () {
      var spectrum = EqSpectrum(releaseDbPerSecond: 40);
      expect(spectrum.levels().every((level) => level == -100), isTrue);
      spectrum.add(_sine(1000, 1));
      var (loud, _) = _at(spectrum, 1000);
      spectrum.add(Float32List(8192));
      var fallen = spectrum.levels(elapsed: const Duration(milliseconds: 500));
      var index = spectrum.frequencies.indexed
          .reduce((a, b) => (a.$2 - 1000).abs() < (b.$2 - 1000).abs() ? a : b)
          .$1;
      expect(fallen[index], closeTo(loud - 20, 0.01));
      expect(spectrum.frequencies.first, 20);
      expect(spectrum.frequencies.last, closeTo(20000, 1e-6));
    });
  });
}
