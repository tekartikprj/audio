import 'dart:typed_data';

import 'package:tekartik_pitch/pitch.dart';
import 'package:tekartik_pitch/pitch_signal.dart';
import 'package:tekartik_pitch/src/overtones.dart';
import 'package:test/test.dart';

const _rate = 44100;

void main() {
  group('overtones', () {
    test('the last attack', () {
      var ringing = PitchSignal.pluck(110, seconds: 2);
      var samples = Float32List(44100);
      for (var i = 20000; i < samples.length; i++) {
        samples[i] = ringing[i - 20000];
      }
      expect(lastAttack(samples), inInclusiveRange(20000, 21100));
      expect(lastAttack(Float32List.sublistView(ringing, 4000, 40000)), 0);
      expect(lastAttack(Float32List(4096)), 0);
      expect(lastAttack(Float32List(10)), 0);
    });

    test('one string decaying leaves nothing, two leave their beating', () {
      double left(List<double> cents) {
        var sound = PitchSignal.mix([
          for (var value in cents) PitchSignal.pluck(247, cents: value),
        ]);
        var band = ToneFit(
          Float32List.sublistView(sound, 2000, 2000 + 32768),
          sampleRate: _rate,
          size: 32768,
        ).band(233, 262);
        return band.nearest([247], 6).residual / band.energy;
      }

      expect(left([0]), lessThan(0.001));
      expect(left([4]), lessThan(0.001));
      expect(left([0, 20]), greaterThan(0.01));
      expect(left([0, 25]), greaterThan(0.1));
    });

    test('where one more tone explains the most', () {
      var sound = PitchSignal.mix([
        PitchSignal.pluck(247),
        PitchSignal.pluck(247, cents: 20),
      ]);
      var model = ToneBandModel(
        ToneFit(
          Float32List.sublistView(sound, 2000, 2000 + 32768),
          sampleRate: _rate,
          size: 32768,
        ).band(233, 262),
        [247],
      );
      double gain(int cents) =>
          model.gain(pitchFrequency(69, cents: cents * 1.0, a4: 247));
      var best = [
        for (var cents = -50; cents <= 50; cents++) cents,
      ].reduce((a, b) => gain(b) > gain(a) ? b : a);
      expect(best, closeTo(20, 2));
      expect(gain(best), greaterThan(0.95 * model.residual));
    });
  });
}
