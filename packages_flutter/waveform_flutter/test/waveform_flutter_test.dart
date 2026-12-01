import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tekartik_audio_waveform/audio_waveform.dart';
import 'package:tekartik_audio_waveform_flutter/audio_waveform_flutter.dart';

/// Two seconds at 1 kHz, stereo: a 50 Hz sine on the left, half as loud
/// on the right.
AudioWaveform _waveform() {
  var samples = Float32List(4000);
  for (var i = 0; i < 2000; i++) {
    var value = sin(2 * pi * 50 * i / 1000);
    samples[i * 2] = value;
    samples[i * 2 + 1] = value / 2;
  }
  return AudioWaveform.fromSamples(
    samples,
    sampleRate: 1000,
    channels: 2,
    blockFrames: 20,
  );
}

void main() {
  test('audioWaveformTimeText', () {
    expect(audioWaveformTimeText(Duration.zero), '0:00');
    expect(audioWaveformTimeText(const Duration(seconds: 65)), '1:05');
    expect(
      audioWaveformTimeText(const Duration(hours: 1, minutes: 2, seconds: 3)),
      '1:02:03',
    );
    expect(
      audioWaveformTimeText(
        const Duration(seconds: 5, milliseconds: 420),
        tenths: true,
      ),
      '0:05.4',
    );
  });

  Future<void> pump(WidgetTester tester, Widget child) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(child: SizedBox(width: 400, height: 80, child: child)),
        ),
      ),
    );
  }

  testWidgets('view: painted, a tap seeks to the time under it', (
    tester,
  ) async {
    var waveform = _waveform();
    var seeks = <Duration>[];
    await pump(
      tester,
      AudioWaveformView(
        waveform: waveform,
        position: const Duration(seconds: 1),
        onSeek: seeks.add,
      ),
    );
    expect(find.byType(AudioWaveformView), findsOneWidget);
    var box = tester.getRect(find.byType(AudioWaveformView));
    await tester.tapAt(box.centerLeft + Offset(box.width / 4, 0));
    expect(seeks.single.inMilliseconds, closeTo(500, 10));
    // A part of it: the same width for a second.
    var view = AudioWaveformView(
      waveform: waveform,
      start: const Duration(seconds: 1),
    );
    expect(view.timeAt(200, 400), const Duration(milliseconds: 1500));
    expect(view.timeAt(900, 400), const Duration(seconds: 2));
  });

  testWidgets('player: the duration, play, stop, seek, the time played', (
    tester,
  ) async {
    var waveform = _waveform();
    var actions = <String>[];
    Widget player({bool playing = false, Duration? position}) =>
        AudioWaveformPlayerView(
          waveform: waveform,
          playing: playing,
          position: position ?? Duration.zero,
          buttonKey: const ValueKey('button'),
          waveformKey: const ValueKey('waveform'),
          onPlay: () => actions.add('play'),
          onStop: () => actions.add('stop'),
          onSeek: (time) => actions.add('seek ${time.inMilliseconds ~/ 100}'),
        );
    await pump(tester, player());
    expect(find.text('0:02'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('button')));
    expect(actions, ['play']);
    await pump(
      tester,
      player(playing: true, position: const Duration(seconds: 1)),
    );
    expect(find.text('0:01 / 0:02'), findsOneWidget);
    expect(find.byTooltip('Stop'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('button')));
    var waveformBox = tester.getRect(find.byKey(const ValueKey('waveform')));
    await tester.tapAt(waveformBox.center);
    expect(actions, ['play', 'stop', 'seek 10']);

    // Not read yet: a line, the duration if known.
    await pump(
      tester,
      const AudioWaveformPlayerView(
        waveform: null,
        duration: Duration(seconds: 3),
      ),
    );
    expect(find.byType(AudioWaveformView), findsNothing);
    expect(find.text('0:03'), findsOneWidget);
  });

  testWidgets('position builder: frames while playing only', (tester) async {
    var position = Duration.zero;
    Widget builder(bool playing) => AudioPlaybackPositionBuilder(
      playing: playing,
      position: () => position,
      builder: (context, position) =>
          Text('${position.inMilliseconds}', textDirection: TextDirection.ltr),
    );
    await tester.pumpWidget(builder(true));
    position = const Duration(milliseconds: 300);
    await tester.pump(const Duration(milliseconds: 16));
    expect(find.text('300'), findsOneWidget);
    await tester.pumpWidget(builder(false));
    expect(tester.hasRunningAnimations, isFalse);
  });
}
