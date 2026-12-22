import 'dart:math' as math;
import 'dart:typed_data';

import '../algorithm.dart';
import '../frame.dart';
import '../overtones.dart';
import '../pitch_math.dart';
import '../result.dart';

double _double(Object? value, double defaultValue) =>
    (value as num?)?.toDouble() ?? defaultValue;

/// Several targets at once (the strings of a guitar): for each target,
/// the frequency near it whose harmonics hold the most energy, and how
/// many cents it is off.
///
/// Each [PitchTarget] has a clarity (its peak over the noise floor of its
/// search window: about 0 for noise, 0.9 and more for a clean string) and a
/// level (the loudest of its first harmonics against the loudest target: a
/// string that does not sound is low); [PitchTarget.sounds] combines them.
///
/// The harmonics of a low string fall on higher ones (the third of the low E
/// of a guitar on its B, the fourth on its high E), often as loud as them. A
/// target they may account for is checked: it sounds when its second harmonic
/// stands out of theirs, or when they leave part of the sound around it
/// unexplained (two strings a few cents apart beat, one only decays). Else it
/// is a [PitchTarget.overtone]: silent, or close to them (within some 10
/// cents at most for a loud string).
class PolyTunerPitchAlgorithm extends PitchAlgorithm<PitchTargets> {
  /// The JSON type.
  static const jsonType = 'poly_tuner';

  /// The frequencies aimed at, in Hz.
  final List<double> targets;

  /// The search window each side of a target, in cents.
  final double searchCents;

  /// The harmonics scored.
  final int harmonics;

  /// The FFT size (a power of two; 32768 for the low strings to the cent).
  final int fftSize;

  /// The RMS level under which nothing is heard.
  final double minLevel;

  /// The [targets] (Hz) searched [searchCents] each side, scored on
  /// [harmonics] harmonics in the spectrum of the last [fftSize] samples,
  /// nothing under the RMS level [minLevel].
  const PolyTunerPitchAlgorithm({
    required this.targets,
    this.searchCents = 100,
    this.harmonics = 3,
    this.fftSize = 8192,
    this.minLevel = 0.004,
  });

  /// The algorithm of a JSON form made by [toJson].
  factory PolyTunerPitchAlgorithm.fromJson(Map<String, Object?> json) =>
      PolyTunerPitchAlgorithm(
        targets: [
          for (var target in json['targets'] as List)
            (target as num).toDouble(),
        ],
        searchCents: _double(json['searchCents'], 100),
        harmonics: (json['harmonics'] as int?) ?? 3,
        fftSize: (json['fftSize'] as int?) ?? 8192,
        minLevel: _double(json['minLevel'], 0.004),
      );

  @override
  String get type => jsonType;

  @override
  int windowSize(int sampleRate) => fftSize;

  @override
  PitchTargets? analyze(PitchFrame frame, {PitchStep? step}) {
    var spectrum = frame.spectrum(fftSize);
    if (spectrum.level < minLevel) {
      return null;
    }
    var found = [
      for (var target in targets) _find(spectrum.magnitudes, spectrum, target),
    ];
    // The level of each target: its peak against the loudest one.
    var levels = [
      for (var index = 0; index < targets.length; index++)
        _level(spectrum, index, found[index]),
    ];
    var loudest = levels.fold(0.0, math.max);
    var results = [
      for (var (index, target) in found.indexed)
        PitchTarget(
          target.target,
          target.frequency,
          clarity: target.clarity,
          level: loudest > 0 ? levels[index] / loudest : 0,
        ),
    ];
    // The strings that may sound, clear or not (they are not yet at their
    // attack): enough to account for a higher one.
    var heard = [
      for (var index = 0; index < targets.length; index++)
        found[index].found &&
            _loudness(spectrum, index, found[index].frequency!) >=
                _minHeard * loudest,
    ];
    // Low to high: a string is checked against the lower ones that sound.
    ToneFit? fit;
    var order = [for (var index = 0; index < targets.length; index++) index]
      ..sort((a, b) => targets[a].compareTo(targets[b]));
    for (var index in order) {
      if (!results[index].sounds(minClarity: 0)) {
        continue;
      }
      var under = [
        for (var other in order)
          if (_overtone(targets[other], targets[index]) != null && heard[other])
            other,
      ];
      if (under.isEmpty) {
        continue;
      }
      fit ??= _fit(frame);
      results[index] = _checked(spectrum, fit, results, heard, index, under);
    }
    return PitchTargets(results);
  }

  /// The level from which a low string may account for a higher one.
  static const _minHeard = 0.05;

  /// The harmonic of [low] (Hz) within the search window of [high], null
  /// when none (or when it is not above it).
  int? _overtone(double low, double high) {
    var harmonic = (high / low).round();
    return harmonic >= 2 &&
            pitchCents(harmonic * low, high).abs() <= searchCents
        ? harmonic
        : null;
  }

  /// The magnitude of the peak within a bin or so of [frequency].
  double _peak(PitchSpectrum spectrum, double frequency) {
    var magnitudes = spectrum.magnitudes;
    var bin = (frequency / spectrum.binHertz).round();
    var peak = 0.0;
    for (
      var k = math.max(bin - 1, 0);
      k <= math.min(bin + 1, magnitudes.length - 1);
      k++
    ) {
      peak = math.max(peak, magnitudes[k]);
    }
    return peak;
  }

  /// The magnitude of the target [index], as [found]: its loudness, only its
  /// fundamental when it is not clear (nothing says the others are its own).
  double _level(PitchSpectrum spectrum, int index, PitchTarget found) {
    var frequency = found.frequency;
    if (frequency == null) {
      return 0;
    }
    return found.clarity < 0.1
        ? _peak(spectrum, frequency)
        : _loudness(spectrum, index, frequency);
  }

  /// The magnitude of the loudest of the first harmonics of the target
  /// [index] at [frequency], those another target could sound at left out:
  /// the fundamental of a low string is often its quietest harmonic.
  double _loudness(PitchSpectrum spectrum, int index, double frequency) {
    var loudest = _peak(spectrum, frequency);
    for (var harmonic = 2; harmonic <= 3; harmonic++) {
      var shared = targets.indexed.any((other) {
        var near = (harmonic * targets[index] / other.$2).round();
        return other.$1 != index &&
            near >= 1 &&
            near <= 4 &&
            pitchCents(near * other.$2, harmonic * targets[index]).abs() <=
                searchCents;
      });
      if (!shared) {
        loudest = math.max(loudest, _peak(spectrum, harmonic * frequency));
      }
    }
    return loudest;
  }

  /// The fits of the sound since the last attack.
  ToneFit _fit(PitchFrame frame) {
    var samples = frame.latest(fftSize);
    return ToneFit(
      Float32List.sublistView(samples, lastAttack(samples)),
      sampleRate: frame.sampleRate,
      size: fftSize,
    );
  }

  /// The target [index] of [results], checked against the harmonics of the
  /// lower ones that fall on it ([under]): itself (its frequency read apart
  /// from theirs) when something else sounds there, else marked as their
  /// [PitchTarget.overtone].
  PitchTarget _checked(
    PitchSpectrum spectrum,
    ToneFit fit,
    List<PitchTarget> results,
    List<bool> heard,
    int index,
    List<int> under,
  ) {
    var result = results[index];
    var frequency =
        _secondHarmonic(spectrum, results, index, under) ??
        _apart(spectrum, fit, results, heard, index);
    return PitchTarget(
      result.target,
      frequency ?? result.frequency,
      clarity: result.clarity,
      level: result.level,
      overtone: frequency == null,
    );
  }

  /// True when a target above [index] could sound at [frequency]: whether it
  /// does is not known yet.
  bool _above(int index, double frequency) => targets.any((other) {
    var near = (frequency / other).round();
    return other > targets[index] &&
        near >= 1 &&
        pitchCents(near * other, frequency).abs() <= searchCents;
  });

  /// The frequency of the target [index] from its second harmonic when it
  /// stands out of the harmonics of the strings [under] it around that
  /// place (their 6th for a fifth above the octave, their 8th for two
  /// octaves: weak, where the second harmonic of a string is strong), else
  /// null.
  double? _secondHarmonic(
    PitchSpectrum spectrum,
    List<PitchTarget> results,
    int index,
    List<int> under,
  ) {
    var second = 2 * results[index].frequency!;
    if (_above(index, 2 * targets[index])) {
      return null;
    }
    var around = 0.0;
    for (var low in under) {
      var harmonic = 2 * _overtone(targets[low], targets[index])!;
      var loudest = 0.0;
      for (var n = harmonic - 2; n <= harmonic + 2; n++) {
        if (n >= 1 && n != harmonic) {
          var frequency = _partial(results[low].frequency!, n);
          if (_alone(spectrum, results, index, low, frequency)) {
            loudest = math.max(loudest, _peak(spectrum, frequency));
          }
        }
      }
      if (loudest == 0) {
        loudest = _peak(spectrum, results[low].frequency!);
      }
      around += loudest * loudest;
    }
    var bin = _peakBin(spectrum.magnitudes, second / spectrum.binHertz, 3);
    var magnitude = spectrum.magnitudes[bin.round()];
    return magnitude * magnitude > _standsOut * around
        ? bin * spectrum.binHertz / 2
        : null;
  }

  /// True when no other string than [low] sounds, or may sound, at
  /// [frequency], the target [index] being checked: the lower ones are known.
  bool _alone(
    PitchSpectrum spectrum,
    List<PitchTarget> results,
    int index,
    int low,
    double frequency,
  ) {
    for (var other = 0; other < targets.length; other++) {
      // An overtone of the lower strings is theirs: not another string.
      if (other == low || !results[other].sounds()) {
        continue;
      }
      // The strings not checked yet, anywhere they may be.
      var known = targets[other] < targets[index];
      var base = known ? results[other].frequency! : targets[other];
      var near = (frequency / base).round();
      if (near < 1 || near > 8) {
        continue;
      }
      if (known
          ? (near * base - frequency).abs() < 4 * spectrum.binHertz
          : pitchCents(near * base, frequency).abs() < 60) {
        return false;
      }
    }
    return true;
  }

  /// The frequency expected for the harmonic [n] of the string [low], from
  /// its harmonics around it that sound alone, the loud ones first: its
  /// fundamental, often weak, may be several cents off them.
  double _expected(
    PitchSpectrum spectrum,
    List<PitchTarget> results,
    int index,
    int low,
    int n,
  ) {
    var fundamental = results[low].frequency!;
    var sum = 0.0;
    var weights = 0.0;
    for (var near = math.max(1, n - 2); near <= n + 2; near++) {
      var frequency = _partial(fundamental, near);
      if (near == n || !_alone(spectrum, results, index, low, frequency)) {
        continue;
      }
      var bin = frequency / spectrum.binHertz;
      // Up to 20 cents off.
      var place = _peakBin(
        spectrum.magnitudes,
        bin,
        math.max(1, (bin * 0.012).round()),
      );
      var magnitude = spectrum.magnitudes[place.round()];
      sum += magnitude * place / bin;
      weights += magnitude;
    }
    return _partial(fundamental, n) * (weights > 0 ? sum / weights : 1);
  }

  /// The power ratio a second harmonic stands out by (11 dB).
  static const _standsOut = 12.0;

  /// The place of the peak within [width] bins of [bin].
  static double _peakBin(Float64List magnitudes, double bin, int width) {
    var low = math.max(1, bin.round() - width);
    var high = math.min(magnitudes.length - 2, bin.round() + width);
    var peak = math.min(low, high);
    for (var k = low; k <= high; k++) {
      if (magnitudes[k] > magnitudes[peak]) {
        peak = k;
      }
    }
    var s0 = magnitudes[peak - 1];
    var s1 = magnitudes[peak];
    var s2 = magnitudes[peak + 1];
    var divisor = 2 * (2 * s1 - s2 - s0);
    return divisor <= 0
        ? peak.toDouble()
        : peak + ((s2 - s0) / divisor).clamp(-0.5, 0.5);
  }

  /// The frequency of the target [index] when the harmonics of the lower
  /// strings leave sound around it that one more string explains, else null.
  double? _apart(
    PitchSpectrum spectrum,
    ToneFit fit,
    List<PitchTarget> results,
    List<bool> heard,
    int index,
  ) {
    if (fit.length < fftSize ~/ 2 - 1) {
      // Too soon after the attack to tell close tones apart.
      return null;
    }
    var target = targets[index];
    var energy = 0.0;
    var left = 0.0;
    var leftByExpected = 0.0;
    var models = <({int harmonic, ToneBandModel model})>[];
    // Two harmonics: further up, those of a low string (its 12th, its 16th)
    // are up to 30 cents sharp, by its stiffness.
    for (var harmonic = 1; harmonic <= 2; harmonic++) {
      var center = harmonic * target;
      if (_above(index, center)) {
        continue;
      }
      var ratio = math.pow(2, searchCents / 1200);
      const margin = 3.0;
      var low = center / ratio - margin;
      var high = center * ratio + margin;
      var tones = <double>[
        for (var (other, result) in results.indexed)
          if (targets[other] < target && heard[other])
            for (var n = 1; n <= 20; n++)
              if (_partial(result.frequency!, n) case var frequency
                  when frequency > low - margin && frequency < high + margin)
                if (n == 1)
                  frequency
                else
                  _expected(spectrum, results, index, other, n),
      ];
      var band = fit.band(low, high);
      energy += band.energy;
      left += band.nearest(tones, 4.0 + 2 * harmonic).residual;
      var model = ToneBandModel(band, tones);
      leftByExpected += model.residual;
      models.add((harmonic: harmonic, model: model));
    }
    if (left <= _leftOver * energy) {
      return null;
    }
    double gain(double cents) {
      var sum = 0.0;
      for (var (:harmonic, :model) in models) {
        sum += model.gain(harmonic * target * math.pow(2, cents / 1200));
      }
      return sum;
    }

    // Where one more string explains the most.
    var best = 0.0;
    var bestGain = 0.0;
    void search(double from, double to, double step) {
      for (var cents = from; cents <= to; cents += step) {
        var value = gain(cents);
        if (value > bestGain) {
          bestGain = value;
          best = cents;
        }
      }
    }

    search(-searchCents, searchCents, 4);
    search(best - 3, best + 3, 1);
    search(best - 0.75, best + 0.75, 0.25);
    // One tone, not noise, nor the edge of a sound out of the window.
    return bestGain > _leftOver * energy &&
            bestGain > _oneTone * leftByExpected &&
            best.abs() < searchCents - 2
        ? target * math.pow(2, best / 1200)
        : null;
  }

  /// The share of what the lower strings leave that one more string explains.
  static const _oneTone = 0.6;

  /// The share of the energy around a string the harmonics of the lower ones
  /// may leave without it: one string alone leaves less, two strings some
  /// 5 to 10 cents apart leave more.
  static const _leftOver = 0.008;

  /// The frequency of the harmonic [n] of a string sounding at
  /// [frequency]: a little sharp, more so for the high ones (its
  /// stiffness).
  static double _partial(double frequency, int n) =>
      frequency * n * (1 + 2e-5 * n * n);

  PitchTarget _find(
    Float64List magnitudes,
    PitchSpectrum spectrum,
    double target,
  ) {
    var bin = spectrum.binHertz;
    var ratio = math.pow(2, searchCents / 1200).toDouble();
    var low = math.max(1, (target / ratio / bin).floor());
    var high = math.min(magnitudes.length - 2, (target * ratio / bin).ceil());
    if (low > high) {
      return PitchTarget(target, null);
    }
    var peak = low;
    var peakScore = 0.0;
    for (var k = low; k <= high; k++) {
      var score = 0.0;
      for (var h = 1; h <= harmonics; h++) {
        score += magnitudes[math.min(k * h, magnitudes.length - 1)];
      }
      if (score > peakScore) {
        peakScore = score;
        peak = k;
      }
    }
    if (peakScore == 0) {
      return PitchTarget(target, null);
    }
    var refined = peak.toDouble();
    var s0 = magnitudes[peak - 1];
    var s1 = magnitudes[peak];
    var s2 = magnitudes[peak + 1];
    var divisor = 2 * (2 * s1 - s2 - s0);
    if (divisor != 0) {
      refined = peak + ((s2 - s0) / divisor).clamp(-1.0, 1.0);
    }
    // The peak over the noise floor around it (the median of its window,
    // 16 bins each side at least): noise peaks reach about 3 times it,
    // clarity 0; a clean string 30 times, 0.9.
    var floorLow = math.max(1, math.min(low, peak - 16));
    var floorHigh = math.min(magnitudes.length - 1, math.max(high, peak + 16));
    var floor = (Float64List.fromList(
      Float64List.sublistView(magnitudes, floorLow, floorHigh + 1),
    )..sort())[(floorHigh - floorLow + 1) ~/ 2];
    var top = magnitudes[peak];
    var clarity = top > 0 ? (1 - 3 * floor / top).clamp(0.0, 1.0) : 0.0;
    return PitchTarget(target, refined * bin, clarity: clarity);
  }

  @override
  Map<String, Object?> toJson() => {
    'type': type,
    'targets': targets,
    'searchCents': searchCents,
    'harmonics': harmonics,
    'fftSize': fftSize,
    'minLevel': minLevel,
  };
}
