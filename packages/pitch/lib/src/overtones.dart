import 'dart:math' as math;
import 'dart:typed_data';

import 'fft.dart';

/// The index after the last attack of [samples] (a pluck, a strum), 0 when
/// they ring all along: the last jump of the energy of their variations,
/// which a pluck raises whatever rings under it.
int lastAttack(Float32List samples, {int block = 512}) {
  var count = samples.length ~/ block;
  var offset = samples.length - count * block;
  var energies = Float64List(count);
  var top = 0.0;
  for (var b = 0; b < count; b++) {
    var start = offset + b * block;
    var energy = 0.0;
    for (var i = math.max(start, 1); i < start + block; i++) {
      var variation = samples[i] - samples[i - 1];
      energy += variation * variation;
    }
    energies[b] = energy;
    top = math.max(top, energy);
  }
  for (var b = count - 1; b > 0; b--) {
    var before = math.max(energies[b - 1], b > 1 ? energies[b - 2] : 0.0);
    if (energies[b] > 3 * before && energies[b] > 0.02 * top) {
      // The attack itself is left out with its block.
      return math.min(offset + (b + 1) * block, samples.length);
    }
  }
  return 0;
}

/// Least squares fits of ringing tones in narrow bands of a sound: tells
/// whether the tones expected (the harmonics of the low strings) account
/// for a band, or whether something else sounds there too, even closer to
/// them than the width of a spectrum peak (two tones a few cents apart beat,
/// one tone only decays).
class ToneFit {
  /// The sample rate.
  final int sampleRate;

  /// The FFT size.
  final int size;

  /// The samples analyzed.
  final int length;

  /// The spectrum, its phases from the middle of the samples: a steady tone
  /// has the same phase in every bin.
  final Float64List _re;
  final Float64List _im;

  ToneFit._(this.sampleRate, this.size, this.length, this._re, this._im);

  /// The fits of [samples] at [sampleRate], on an FFT of [size] points at
  /// least as many as the samples.
  factory ToneFit(
    Float32List samples, {
    required int sampleRate,
    required int size,
  }) {
    var length = math.min(samples.length, size);
    // An odd length has a middle.
    if (length.isEven) {
      length--;
    }
    var offset = samples.length - length;
    var middle = length ~/ 2;
    var re = Float64List(size);
    var im = Float64List(size);
    for (var i = 0; i < length; i++) {
      var hann = 0.5 - 0.5 * math.cos(2 * math.pi * (i + 1) / (length + 1));
      re[(i - middle) & (size - 1)] = samples[offset + i] * hann;
    }
    PitchFft(size).transform(re, im);
    return ToneFit._(sampleRate, size, length, re, im);
  }

  /// The band from [low] to [high] Hz.
  ToneBand band(double low, double high) {
    var bin = sampleRate / size;
    var from = math.max(1, (low / bin).floor());
    var to = math.min(size ~/ 2 - 1, (high / bin).ceil());
    return ToneBand._(this, from, math.max(from, to));
  }
}

/// A band of a [ToneFit].
class ToneBand {
  final ToneFit _fit;
  final int _from;
  final int _to;

  /// Its energy.
  late final double energy = () {
    var sum = 0.0;
    for (var k = _from; k <= _to; k++) {
      sum += _fit._re[k] * _fit._re[k] + _fit._im[k] * _fit._im[k];
    }
    return sum;
  }();

  ToneBand._(this._fit, this._from, this._to);

  /// The tones near [frequencies] (Hz) that leave the least energy, each
  /// moved up to [cents].
  ToneBandModel nearest(List<double> frequencies, double cents) {
    const steps = 4;
    var best = ToneBandModel(this, frequencies);
    for (var pass = 0; pass < (frequencies.length > 1 ? 2 : 1); pass++) {
      for (var index = 0; index < frequencies.length; index++) {
        for (var s = -steps; s <= steps; s++) {
          var moved = List.of(best.frequencies);
          moved[index] =
              frequencies[index] * math.pow(2, cents * s / steps / 1200);
          var model = ToneBandModel(this, moved);
          if (model.residual < best.residual) {
            best = model;
          }
        }
      }
    }
    return best;
  }
}

/// Tones fitted in a [ToneBand], each with a level changing smoothly (it
/// decays, fast then slowly, its pitch glides).
class ToneBandModel {
  /// The band.
  final ToneBand band;

  /// The frequencies of the tones, in Hz.
  final List<double> frequencies;

  /// The energy they leave.
  late final double residual;

  final _basis = <Float64List>[];

  /// The best tones at [frequencies] (Hz) in [band].
  ToneBandModel(this.band, this.frequencies) {
    var energy = band.energy;
    for (var frequency in frequencies) {
      energy -= _take(frequency, _basis);
    }
    residual = math.max(0, energy);
  }

  /// The energy one more tone at [frequency] Hz takes out of the
  /// [residual].
  double gain(double frequency) => _take(frequency, List.of(_basis));

  /// The energy a tone at [frequency] takes out once the [basis] is, added
  /// to the [basis].
  double _take(double frequency, List<Float64List> basis) {
    var fit = band._fit;
    var from = band._from;
    var count = band._to - from + 1;
    var scale = fit.length / fit.size;
    var center = frequency * fit.length / fit.sampleRate;
    var level = Float64List(count);
    var change = Float64List(count);
    var curve = Float64List(count);
    const h = 0.05;
    for (var i = 0; i < count; i++) {
      var u = (from + i) * scale - center;
      var before = _hann(u - h);
      var after = _hann(u + h);
      level[i] = _hann(u);
      change[i] = after - before;
      curve[i] = after + before - 2 * level[i];
    }
    return _project(level, basis) +
        _project(change, basis) +
        _project(curve, basis);
  }

  double _project(Float64List column, List<Float64List> basis) {
    double norm() {
      var sum = 0.0;
      for (var value in column) {
        sum += value * value;
      }
      return sum;
    }

    var before = norm();
    // Twice: once is not enough for tones close together.
    for (var pass = 0; pass < 2; pass++) {
      for (var other in basis) {
        var dot = 0.0;
        for (var i = 0; i < column.length; i++) {
          dot += column[i] * other[i];
        }
        for (var i = 0; i < column.length; i++) {
          column[i] -= dot * other[i];
        }
      }
    }
    var after = norm();
    if (after <= 1e-6 * before) {
      return 0;
    }
    var gain = 1 / math.sqrt(after);
    var re = band._fit._re;
    var im = band._fit._im;
    var from = band._from;
    var dotRe = 0.0;
    var dotIm = 0.0;
    for (var i = 0; i < column.length; i++) {
      var value = column[i] *= gain;
      dotRe += value * re[from + i];
      dotIm += value * im[from + i];
    }
    basis.add(column);
    return dotRe * dotRe + dotIm * dotIm;
  }

  /// The spectrum of a Hann window [u] periods off its tone, 1 at 0.
  static double _hann(double u) {
    var distance = u.abs();
    if (distance < 1e-6) {
      return 1;
    }
    if ((distance - 1).abs() < 1e-6) {
      return 0.5;
    }
    return math.sin(math.pi * u) / (math.pi * u) / (1 - u * u);
  }
}
