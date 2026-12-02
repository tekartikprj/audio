import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tekartik_audio_eq/audio_eq.dart';
import 'package:tekartik_audio_eq_flutter/audio_eq_flutter.dart';

/// An editor of [preset] (the preset changed kept in the notifier).
Future<ValueNotifier<EqPreset>> _pumpEditor(
  WidgetTester tester,
  EqPreset preset, {
  EqTexts texts = const EqTexts(),
}) async {
  await tester.binding.setSurfaceSize(const Size(1100, 900));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  var notifier = ValueNotifier(preset);
  addTearDown(notifier.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: ValueListenableBuilder(
            valueListenable: notifier,
            builder: (context, preset, _) => EqPresetEditor(
              preset: preset,
              texts: texts,
              onChanged: (preset) => notifier.value = preset,
            ),
          ),
        ),
      ),
    ),
  );
  return notifier;
}

Finder _field(String key) => find.descendant(
  of: find.byKey(ValueKey(key)),
  matching: find.byType(TextField),
);

void main() {
  testWidgets('add a band, type its gain, the preamp, remove it', (
    tester,
  ) async {
    var preset = await _pumpEditor(tester, EqPreset(name: 'Mine'));
    expect(find.byKey(EqPresetEditorKeys.clip), findsNothing);
    await tester.tap(find.byKey(EqPresetEditorKeys.addBand));
    await tester.pump();
    expect(preset.value.bands, [const EqBand.peaking(1000, 0)]);
    expect(preset.value.name, 'Mine');

    await tester.enterText(_field('band-0-gain'), '6');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(preset.value.bands.single.gain, 6);
    // The curve clips: said, until Auto lowers the preamp.
    expect(find.text('Clips +6 dB'), findsOneWidget);
    await tester.tap(find.byKey(EqPresetEditorKeys.autoPreamp));
    await tester.pump();
    expect(preset.value.preamp, closeTo(-6, 0.1));
    expect(find.byKey(EqPresetEditorKeys.clip), findsNothing);

    // Out of range: clamped.
    await tester.enterText(_field('band-0-frequency'), '99999');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(preset.value.bands.single.frequency, 22000);

    await tester.tap(find.byKey(const ValueKey('band-0-delete')));
    await tester.pump();
    expect(preset.value.bands, isEmpty);
  });

  testWidgets('drag a handle of the curve: frequency and gain', (tester) async {
    var preset = await _pumpEditor(
      tester,
      EqPreset(bands: const [EqBand.peaking(1000, 0)]),
    );
    var curve = tester.getRect(find.byKey(EqPresetEditorKeys.curve));
    var handle = Offset(
      curve.left + eqCurveX(1000, curve.width),
      curve.top + eqCurveY(0, curve.height),
    );
    await tester.dragFrom(handle, const Offset(60, -50));
    await tester.pump();
    var band = preset.value.bands.single;
    expect(band.frequency, greaterThan(1100));
    expect(band.gain, greaterThan(3));
    // The row shows it.
    expect(
      tester.widget<TextField>(_field('band-0-gain')).controller!.text,
      const EqTexts().number(band.gain, 1),
    );
  });

  testWidgets('in french', (tester) async {
    await _pumpEditor(
      tester,
      EqPreset(preamp: -3.5, bands: const [EqBand.lowShelf(100, 2.5)]),
      texts: EqTexts.french,
    );
    expect(find.text('Ajouter une bande'), findsOneWidget);
    expect(find.text('Préampli'), findsOneWidget);
    expect(find.text('-3,5 dB'), findsOneWidget);
    expect(find.text('Plateau grave'), findsOneWidget);
    expect(
      tester.widget<TextField>(_field('band-0-gain')).controller!.text,
      '2,5',
    );
  });
}
