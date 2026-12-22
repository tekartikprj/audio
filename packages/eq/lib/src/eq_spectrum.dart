import 'dart:math';
import 'dart:typed_data';

import 'package:tekartik_pitch/pitch.dart' show PitchFft;

/// The spectrum of a real time analyzer (RTA): the last [fftSize] samples
/// added ([add]), through a Hann window and an FFT, as levels (dBFS: a
/// full scale sine is 0) at [points] log spaced [frequencies] from
/// [minFrequency] to [maxFrequency]. Each level is the highest of the FFT
/// bins of its band (interpolated where a band is narrower than a bin, in
/// the bass); [levels] rises at once and falls by [releaseDbPerSecond], as
/// analyzers do, and never goes under [floorDb]. What an equalizer curve
/// shows behind it.
class EqSpectrum {
  /// The sample rate of the samples added (48000 by default).
  final int sampleRate;

  /// The FFT size, a power of two (8192: bins of 5.9 Hz at 48 kHz).
  final int fftSize;

  /// The number of levels.
  final int points;

  /// The lowest frequency (Hz).
  final double minFrequency;

  /// The highest frequency (Hz).
  final double maxFrequency;

  /// How fast a level falls (dB per second).
  final double releaseDbPerSecond;

  /// The lowest level (dBFS): silence.
  final double floorDb;

  /// The frequencies of the levels (Hz), log spaced.
  late final Float64List frequencies = Float64List.fromList([
    for (var i = 0; i < points; i++)
      minFrequency * pow(maxFrequency / minFrequency, i / (points - 1)),
  ]);

  late final _fft = PitchFft(fftSize);
  late final _window = Float64List.fromList([
    for (var i = 0; i < fftSize; i++)
      0.5 - 0.5 * cos(2 * pi * i / (fftSize - 1)),
  ]);
  late final _windowSum = _window.fold(0.0, (sum, value) => sum + value);
  late final _ring = Float64List(fftSize);
  late final _re = Float64List(fftSize);
  late final _im = Float64List(fftSize);
  late final _amplitudes = Float64List(fftSize ~/ 2 + 1);
  late final _levels = Float64List(points)..fillRange(0, points, floorDb);

  var _position = 0;
  var _filled = 0;

  /// A spectrum of samples at [sampleRate].
  EqSpectrum({
    this.sampleRate = 48000,
    this.fftSize = 8192,
    this.points = 240,
    this.minFrequency = 20,
    this.maxFrequency = 20000,
    this.releaseDbPerSecond = 40,
    this.floorDb = -100,
  }) : assert(points >= 2);

  /// Adds [samples] (the newest last), one that is not a finite number as 0.
  void add(Float32List samples) {
    for (var value in samples) {
      _ring[_position] = value.isFinite ? value : 0;
      _position = (_position + 1) % fftSize;
    }
    _filled = min(fftSize, _filled + samples.length);
  }

  /// The levels now (dBFS, one per frequency), [elapsed] after the
  /// previous call: each new level when higher, else the previous one
  /// fallen by [releaseDbPerSecond]. The same list on every call (copy it
  /// to keep it).
  Float64List levels({Duration elapsed = Duration.zero}) {
    var fall = releaseDbPerSecond * elapsed.inMicroseconds / 1e6;
    var current = _compute();
    for (var i = 0; i < points; i++) {
      _levels[i] = max(current[i], max(floorDb, _levels[i] - fall));
    }
    return _levels;
  }

  /// The levels of the last [fftSize] samples, unsmoothed (zeros before
  /// enough samples: the window covers what came).
  Float64List _compute() {
    for (var i = 0; i < fftSize; i++) {
      // The oldest first.
      var sample = _ring[(_position + i) % fftSize];
      _re[i] = sample * _window[i];
      _im[i] = 0;
    }
    _fft.transform(_re, _im);
    // A full scale sine gives an amplitude of 1.
    var scale = 2 / _windowSum;
    for (var k = 0; k < _amplitudes.length; k++) {
      _amplitudes[k] = sqrt(_re[k] * _re[k] + _im[k] * _im[k]) * scale;
    }
    var binWidth = sampleRate / fftSize;
    var last = _amplitudes.length - 1;
    var result = Float64List(points);
    for (var i = 0; i < points; i++) {
      // The band of a point: from the middle with its neighbour below to
      // the middle with the one above (geometric).
      var low = i == 0
          ? frequencies[0]
          : sqrt(frequencies[i - 1] * frequencies[i]);
      var high = i == points - 1
          ? frequencies[i]
          : sqrt(frequencies[i] * frequencies[i + 1]);
      var from = (low / binWidth).ceil();
      var to = min(last, (high / binWidth).floor());
      double amplitude;
      if (from <= to) {
        amplitude = 0;
        for (var k = from; k <= to; k++) {
          amplitude = max(amplitude, _amplitudes[k]);
        }
      } else {
        // Narrower than a bin: between the two bins around it.
        var position = (frequencies[i] / binWidth).clamp(0, last.toDouble());
        var k = position.floor();
        var next = min(last, k + 1);
        var t = position - k;
        amplitude = _amplitudes[k] * (1 - t) + _amplitudes[next] * t;
      }
      result[i] = _filled == 0 || amplitude <= 0
          ? floorDb
          : max(floorDb, 20 * log(amplitude) / ln10);
    }
    return result;
  }
}
