import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pitch_lab/src/app.dart';
import 'package:pitch_lab/src/controller.dart';
import 'package:pitch_lab/src/sounds.dart';
import 'package:tekartik_pitch/pitch_signal.dart';
import 'package:tekartik_pitch_flutter/pitch_flutter.dart';

Future<void> _hear(
  WidgetTester tester,
  AudioInputPush input,
  Float32List samples,
) async {
  for (var start = 0; start < samples.length; start += 4096) {
    var end = math.min(start + 4096, samples.length);
    input.push(Float32List.sublistView(samples, start, end));
    await tester.pump();
  }
  await tester.pump();
}

void main() {
  testWidgets('a musette heard: note, reeds, notes, compare', (tester) async {
    tester.view.physicalSize = const Size(900, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var microphone = AudioInputPush();
    var controller = PitchLabController(microphone: microphone);
    await tester.pumpWidget(PitchLabApp(controller: controller));
    expect(find.text('Pitch lab'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('pitch_start')));
    await tester.pump();
    await tester.pump();
    expect(microphone.started, isTrue);
    await _hear(
      tester,
      microphone,
      PitchSignal.reeds(440, [-19.6, 0, 19.6], seconds: 1.5),
    );
    // The note.
    expect(find.text('A4'), findsOneWidget);
    expect(find.byKey(const ValueKey('note_cents')), findsOneWidget);
    // The reeds.
    await tester.tap(find.byKey(const ValueKey('view_reeds')));
    await tester.pump();
    expect(find.text('3 reeds · A4'), findsOneWidget);
    // The notes played.
    await tester.tap(find.byKey(const ValueKey('view_notes')));
    await tester.pump();
    expect(find.byIcon(Icons.check), findsWidgets);
    // The algorithms compared.
    await tester.tap(find.byKey(const ValueKey('view_compare')));
    await tester.pump();
    expect(find.byKey(const ValueKey('compare_table')), findsOneWidget);
    expect(find.text('In an isolate'), findsOneWidget);
    expect(find.text('The analyses run on the main thread'), findsOneWidget);
    expect(find.text('yin'), findsWidgets);
    expect(find.textContaining('Total '), findsOneWidget);
    // A4 at 442: set at once.
    controller.setA4(442);
    await tester.pump();
    expect(find.text('A4 = 442 Hz'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('pitch_stop')));
    await tester.pump();
    await tester.pump();
    expect(microphone.started, isFalse);
    controller.dispose();
  });

  testWidgets('the strings of a guitar, the test sounds', (tester) async {
    tester.view.physicalSize = const Size(900, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var microphone = AudioInputPush();
    var controller = PitchLabController(microphone: microphone);
    await tester.pumpWidget(PitchLabApp(controller: controller));
    await tester.tap(find.byKey(const ValueKey('view_strings')));
    await tester.pump();
    expect(find.text('E2'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('pitch_start')));
    await tester.pump();
    await tester.pump();
    var chord = labSounds.firstWhere((sound) => sound.id == 'guitar_chord');
    await _hear(tester, microphone, chord.build(44100));
    expect(find.textContaining('Notes found'), findsOneWidget);
    expect(controller.strings.value.whereType<PitchReading>(), isNotEmpty);
    // Every test sound computes.
    for (var sound in labSounds) {
      expect(sound.build(8000), isNotEmpty, reason: sound.id);
    }
    // Another tuning.
    controller.setTuning(PitchTuning.byId('ukulele')!);
    await tester.pump();
    expect(find.text('G4'), findsWidgets);
    await controller.setSource(const LabMicrophone());
    controller.dispose();
  });

  testWidgets('a low E alone: the B and the high E dimmed', (tester) async {
    tester.view.physicalSize = const Size(900, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var microphone = AudioInputPush();
    var controller = PitchLabController(microphone: microphone);
    await tester.pumpWidget(PitchLabApp(controller: controller));
    await tester.tap(find.byKey(const ValueKey('view_strings')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('pitch_start')));
    await tester.pump();
    await tester.pump();
    var string = labSounds.firstWhere((sound) => sound.id == 'guitar_e2');
    // Its first second: its harmonics fade before it does.
    await _hear(
      tester,
      microphone,
      Float32List.sublistView(string.build(44100), 0, 44100),
    );
    var strings = tester
        .widget<PitchStringsView>(find.byType(PitchStringsView))
        .strings;
    expect(strings.first.overtone, isFalse);
    expect(strings.first.cents, closeTo(-8, 2));
    // Its third and fourth harmonics, 8 cents flat as it is.
    for (var index in [4, 5]) {
      expect(strings[index].overtone, isTrue, reason: strings[index].name);
      expect(strings[index].cents, closeTo(-8, 4));
    }
    for (var index in [1, 2, 3]) {
      expect(strings[index].cents, isNull, reason: strings[index].name);
    }
    await tester.tap(find.byKey(const ValueKey('pitch_stop')));
    await tester.pump();
    await tester.pump();
    controller.dispose();
  });

  test('a file that is not a WAV keeps the source and the listening', () async {
    var controller = PitchLabController(microphone: AudioInputPush());
    var listening = controller.listening;
    await expectLater(
      controller.setSource(LabFile('bad.wav', Uint8List(16)), start: true),
      throwsFormatException,
    );
    expect(controller.source, isA<LabMicrophone>());
    expect(controller.listening, same(listening));
    controller.dispose();
  });

  testWidgets('the reeds window in ms at the sample rate of the input', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var microphone = AudioInputPush(sampleRate: 48000);
    var controller = PitchLabController(microphone: microphone);
    await tester.pumpWidget(PitchLabApp(controller: controller));
    await tester.tap(find.byKey(const ValueKey('pitch_start')));
    await tester.pump();
    await tester.pump();
    await _hear(
      tester,
      microphone,
      PitchSignal.reeds(440, [-19.6, 0, 19.6], seconds: 1.5, sampleRate: 48000),
    );
    await tester.tap(find.byKey(const ValueKey('view_reeds')));
    await tester.pump();
    var size = controller.reeds.value!.size;
    var ms = (size / 48000 * 1000).round();
    expect(ms, isNot((size / 44100 * 1000).round()));
    expect(find.textContaining('harmonics, $ms ms'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('pitch_stop')));
    await tester.pump();
    await tester.pump();
    controller.dispose();
  });

  testWidgets('the microphone chip tapped again keeps listening', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var microphone = AudioInputPush();
    var controller = PitchLabController(microphone: microphone);
    await tester.pumpWidget(PitchLabApp(controller: controller));
    await tester.tap(find.byKey(const ValueKey('pitch_start')));
    await tester.pump();
    await tester.pump();
    var listening = controller.listening;
    expect(listening.isOn, isTrue);
    await tester.tap(find.byKey(const ValueKey('source_microphone')));
    await tester.pump();
    await tester.pump();
    expect(controller.listening, same(listening));
    expect(listening.isOn, isTrue);
    expect(microphone.started, isTrue);
    await tester.tap(find.byKey(const ValueKey('pitch_stop')));
    await tester.pump();
    await tester.pump();
    controller.dispose();
  });
}
