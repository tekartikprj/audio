import 'package:flutter/gestures.dart';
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
    // The curve also listens for a double click: Flutter's recognizer
    // keeps a timer of kDoubleTapMinTime from each press, to let run
    // before the end of a test.
    await tester.pump(kDoubleTapMinTime);
    var band = preset.value.bands.single;
    expect(band.frequency, greaterThan(1100));
    expect(band.gain, greaterThan(3));
    // The row shows it.
    expect(
      tester.widget<TextField>(_field('band-0-gain')).controller!.text,
      const EqTexts().number(band.gain, 1),
    );
  });

  testWidgets('double click on the curve: a band added there', (tester) async {
    var start = EqPreset(
      bands: const [EqBand.peaking(1000, 0), EqBand.lowShelf(100, 4)],
    );
    var preset = await _pumpEditor(tester, start);
    expect(find.textContaining('Double-click: add a band'), findsOneWidget);
    var curve = tester.getRect(find.byKey(EqPresetEditorKeys.curve));
    Future<void> clickTwice(Offset at, Duration between) async {
      await tester.tapAt(at, kind: PointerDeviceKind.mouse);
      await tester.pump(between);
      await tester.tapAt(at, kind: PointerDeviceKind.mouse);
      // Past the wait for a second click.
      await tester.pump(kDoubleTapTimeout);
      await tester.pump();
    }

    /// Where the handle of a band at [frequency] is, [over] dB above the
    /// curve of the bands of [of].
    Offset onCurve(EqPreset of, double frequency, [double over = 0]) {
      var db = EqChain.fromPreset(
        of.copyWith(preamp: 0),
        48000,
      ).gainDbAt(frequency);
      return curve.topLeft +
          Offset(
            eqCurveX(frequency, curve.width),
            eqCurveY(db + over, curve.height),
          );
    }

    bool selected(int index) =>
        tester.widget<EqBandRow>(find.byType(EqBandRow).at(index)).selected;

    // At 400 Hz, 6 dB over the curve there: a peaking band of +6 dB, its
    // handle under the click, its row picked.
    var at = onCurve(start, 400, 6);
    await clickTwice(at, kDoubleTapMinTime);
    var bands = preset.value.bands;
    expect(bands, hasLength(3));
    expect(bands.sublist(0, 2), start.bands);
    var added = bands.last;
    expect(added.type, EqFilterType.peaking);
    expect(added.frequency, closeTo(400, 4));
    expect(added.gain, closeTo(6, 0.2));
    expect((onCurve(preset.value, added.frequency) - at).distance, lessThan(2));
    expect(find.byType(EqBandRow), findsNWidgets(3));
    expect(selected(2), isTrue);

    // On a handle: nothing added, its band picked.
    await clickTwice(onCurve(preset.value, 1000), kDoubleTapMinTime);
    expect(preset.value.bands, bands);
    expect(selected(0), isTrue);
    expect(selected(2), isFalse);

    // Two clicks too far apart in time: nothing added.
    await clickTwice(
      curve.topLeft + Offset(curve.width * 0.85, curve.height / 4),
      kDoubleTapTimeout + const Duration(milliseconds: 100),
    );
    expect(preset.value.bands, bands);
  });

  testWidgets('a read only curve takes no double click', (tester) async {
    var picked = <int>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 600,
            height: 240,
            child: EqCurveView(
              preset: EqPreset(bands: const [EqBand.peaking(1000, 3)]),
              onSelectBand: picked.add,
            ),
          ),
        ),
      ),
    );
    var detector = tester.widget<GestureDetector>(
      find.descendant(
        of: find.byType(EqCurveView),
        matching: find.byType(GestureDetector),
      ),
    );
    expect(detector.onDoubleTap, isNull);
    expect(detector.onDoubleTapDown, isNull);
  });

  test('eqCurveDb is the inverse of eqCurveY', () {
    for (var db in [-24.0, -7.5, 0.0, 6.0, 24.0]) {
      expect(eqCurveDb(eqCurveY(db, 260), 260), closeTo(db, 1e-9));
    }
  });

  testWidgets('in french', (tester) async {
    await _pumpEditor(
      tester,
      EqPreset(preamp: -3.5, bands: const [EqBand.lowShelf(100, 2.5)]),
      texts: EqTexts.french,
    );
    expect(find.text('Ajouter une bande'), findsOneWidget);
    expect(
      find.textContaining('Double-clic : ajouter une bande'),
      findsOneWidget,
    );
    expect(find.text('Préampli'), findsOneWidget);
    expect(find.text('-3,5 dB'), findsOneWidget);
    expect(find.text('Plateau grave'), findsOneWidget);
    expect(
      tester.widget<TextField>(_field('band-0-gain')).controller!.text,
      '2,5',
    );
  });
}
