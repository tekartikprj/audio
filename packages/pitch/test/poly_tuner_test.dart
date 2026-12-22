import 'dart:math' as math;
import 'dart:typed_data';

import 'package:tekartik_pitch/pitch.dart';
import 'package:tekartik_pitch/pitch_signal.dart';
import 'package:test/test.dart';

const _rate = 44100;

PitchTargets? _tune(Float32List samples, List<double> targets, {int? size}) =>
    PolyTunerPitchAlgorithm(targets: targets, fftSize: size ?? 8192).analyze(
      PitchFrame(
        size == null ? samples : Float32List.sublistView(samples, 0, size),
        sampleRate: _rate,
      ),
    );

/// The low E of three real guitars (electric, classic, folk): the level of
/// each harmonic, in dB.
const _lowE = {
  'electric': [0, -1, -5, -17, -11, -18, -34, -26, -21, -28, -50, -36],
  'classic': [-16, -3, -1, 0, -5, -8, -25, -24, -17, -15, -21, -15],
  'folk': [-16, 0, -5, -20, -16, -20, -22, -23, -30, -25, -30, -34],
};

/// A real string plucked, its harmonics at [decibels].
Float32List _string(
  double frequency,
  List<int> decibels, {
  double cents = 0,
  double stiffness = 1e-4,
}) => PitchSignal.pluck(
  frequency,
  cents: cents,
  stiffness: stiffness,
  seconds: 3,
  harmonics: [for (var level in decibels) math.pow(10, level / 20).toDouble()],
);

final _guitar = PitchTuning.byId('guitar_standard')!.frequencies();

void main() {
  group('poly tuner', () {
    test('one result per target, the silent ones low', () {
      var targets = _tune(PitchSignal.sine(440, seconds: 0.2), [
        440,
        329.63,
        246.94,
      ])!.targets;
      expect(targets.map((target) => target.target), [440, 329.63, 246.94]);
      var a4 = targets.first;
      expect(a4.found, isTrue);
      expect(a4.frequency, closeTo(440, 1));
      expect(a4.cents, closeTo(0, 4));
      expect(a4.level, 1);
      expect(a4.clarity, greaterThan(0.9));
      expect(a4.sounds(), isTrue);
      for (var silent in targets.skip(1)) {
        expect(silent.level, lessThan(0.05), reason: '$silent');
        expect(silent.sounds(), isFalse, reason: '$silent');
      }
    });

    test('the strings of a guitar out of tune, each to a few cents', () {
      var tuning = PitchTuning.byId('guitar_standard')!;
      var frequencies = tuning.frequencies();
      const detune = [-18.0, 10.0, -12.0, 22.0, -8.0, 17.0];
      var chord = PitchSignal.mix([
        for (var (index, frequency) in frequencies.indexed)
          PitchSignal.pluck(frequency, cents: detune[index]),
      ], amplitude: 0.8);
      var targets = _tune(chord, frequencies, size: 32768)!.targets;
      expect(targets, hasLength(6));
      for (var (index, target) in targets.indexed) {
        expect(target.cents, closeTo(detune[index], 3), reason: '$target');
        expect(target.sounds(), isTrue, reason: '$target');
      }
    });

    test('noise: no string sounds; silence', () {
      var frequencies = PitchTuning.byId('guitar_standard')!.frequencies();
      var targets = _tune(
        PitchSignal.noise(8192, amplitude: 0.3),
        frequencies,
      )!.targets;
      for (var target in targets) {
        expect(target.clarity, lessThan(0.3), reason: '$target');
        expect(target.sounds(minClarity: 0.5), isFalse, reason: '$target');
      }
      expect(_tune(Float32List(8192), [440]), isNull);
    });

    for (var MapEntry(:key, :value) in _lowE.entries) {
      test('a low E alone ($key): not the B nor the high E', () {
        for (var cents in [-20.0, -3.0, 0.0, 12.0]) {
          var targets = _tune(
            _string(_guitar.first, value, cents: cents),
            _guitar,
            size: 32768,
          )!.targets;
          // Its fundamental may be its quietest harmonic.
          expect(targets[0].sounds(), isTrue, reason: '$targets');
          expect(targets[0].cents, closeTo(cents, 3));
          for (var target in targets.skip(1)) {
            expect(target.sounds(), isFalse, reason: '$cents: $target');
          }
          // The third harmonic: loud, and explained.
          expect(targets[4].overtone, isTrue);
          expect(targets[4].sounds(overtone: true), isTrue);
        }
      });
    }

    test('an A alone: not the high E', () {
      var targets = _tune(
        _string(_guitar[1], [-4, 0, -2, -11, -4, -5, -12, -24]),
        _guitar,
        size: 32768,
      )!.targets;
      expect(
        [for (var target in targets) target.sounds()],
        [false, true, false, false, false, false],
      );
      expect(targets.last.overtone, isTrue);
    });

    test('the B and the high E played over the low E', () {
      // A few cents from its harmonics: closer than two peaks of a spectrum.
      for (var cents in [-25.0, -12.0, 10.0, 18.0]) {
        var chord = PitchSignal.mix([
          _string(_guitar[0], _lowE['folk']!),
          _string(_guitar[4], [0, -9, -14, -20], cents: cents, stiffness: 0),
          _string(_guitar[5], [0, -6, -14, -20], cents: -cents, stiffness: 0),
        ], amplitude: 0.8);
        var targets = _tune(chord, _guitar, size: 32768)!.targets;
        for (var (index, expected) in [(4, cents), (5, -cents)]) {
          var target = targets[index];
          expect(target.sounds(), isTrue, reason: '$cents: $target');
          expect(target.cents, closeTo(expected, 3), reason: '$cents');
        }
      }
    });

    test('the B in tune with the low E: its second harmonic tells', () {
      var chord = PitchSignal.mix([
        _string(_guitar[0], _lowE['folk']!),
        _string(_guitar[4], [0, -1, -5, -20], stiffness: 0),
      ], amplitude: 0.8);
      var target = _tune(chord, _guitar, size: 32768)!.targets[4];
      expect(target.sounds(), isTrue, reason: '$target');
      expect(target.cents, closeTo(0, 2));
    });

    test('the B and the high E alone', () {
      for (var index in [4, 5]) {
        var targets = _tune(
          _string(_guitar[index], [0, -4, -9, -15], cents: 6, stiffness: 0),
          _guitar,
          size: 32768,
        )!.targets;
        expect(targets[index].sounds(), isTrue);
        expect(targets[index].cents, closeTo(6, 2));
        expect(targets.where((target) => target.sounds()), hasLength(1));
      }
    });

    test('live, a low E plucked: the B and the high E never shown', () {
      var pluck = _string(_guitar.first, _lowE['classic']!);
      var runner = PitchRunner(
        sampleRate: _rate,
        analyses: [
          PitchAnalysis(
            'strings',
            PolyTunerPitchAlgorithm(targets: _guitar, fftSize: 32768),
          ),
        ],
      );
      var bank = PitchSmootherBank(_guitar.length);
      var shown = List.filled(_guitar.length, 0);
      var steps = 0;
      // From before the pluck to its end.
      for (var chunk in [Float32List(20000), pluck]) {
        for (var offset = 0; offset < chunk.length; offset += 1000) {
          for (var step in runner.add(
            Float32List.sublistView(
              chunk,
              offset,
              math.min(offset + 1000, chunk.length),
            ),
          )) {
            steps++;
            var readings = bank.add(
              step.result<PitchTargets>('strings'),
              step.time,
            );
            for (var (index, reading) in readings.indexed) {
              shown[index] += reading == null ? 0 : 1;
            }
          }
        }
      }
      expect(shown[0], greaterThan(steps * 0.7));
      expect(shown.skip(1), everyElement(0));
    });
  });
}
