# tekartik_audio_waveform_flutter

Widgets of `tekartik_audio_waveform`, no plugin:

* `AudioWaveformView`: a waveform drawn as an audio editor does, per pixel
  column the peaks and the RMS inside them, each channel in its lane or all
  together, the part played in another color, a playhead; a tap or a drag
  seeks; `start` and `end` show a part of the sound (a zoom).
* `AudioWaveformPlayerView`: a lightweight player row (play / stop, the
  waveform, `0:12 / 1:05`) over the app's own playback: the app gives
  `playing` and `position` and acts on `onPlay`, `onStop`, `onSeek`.
* `AudioPlaybackPositionBuilder`: rebuilds at every frame while a sound
  plays, to move the playhead between the updates of a player (or from a
  clock started with it).

## Getting started

Not on pub.dev, a git dependency:

```yaml
dependencies:
  tekartik_audio_waveform_flutter:
    git:
      url: https://github.com/tekartikprj/audio
      path: packages_flutter/waveform_flutter
```

```dart
AudioPlaybackPositionBuilder(
  playing: player.playing,
  position: () => player.position,
  builder: (context, position) => AudioWaveformPlayerView(
    waveform: waveform, // null while it is read: a thin line
    playing: player.playing,
    position: position,
    onPlay: player.play,
    onStop: player.stop,
    onSeek: (time) => player.play(from: time),
  ),
)
```

## Common mistakes

* `AudioWaveformView` fills the space it is given: put it in a sized box
  (the player row gives it its `height`).
* While a sound plays, `AudioPlaybackPositionBuilder` asks for frames: a
  widget test playing then calling `pumpAndSettle` never settles, `pump`
  instead.
* The colors follow the theme (`AudioWaveformStyle.of`: primary, tertiary
  for the part played); give a `style` for others.
