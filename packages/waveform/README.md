# tekartik_audio_waveform

Waveform summaries, as an audio editor keeps them: for each block of frames
(1024 by default, about 21 ms at 48 kHz) and each channel, the lowest and
highest sample and the RMS. Enough to draw a sound at any width and any
zoom down to a block, without reading its samples again.

Pure Dart: Dart VM, Flutter and the web. The widgets are in
`tekartik_audio_waveform_flutter`.

## Getting started

Not on pub.dev, a git dependency:

```yaml
dependencies:
  tekartik_audio_waveform:
    git:
      url: https://github.com/tekartikprj/audio
      path: packages/waveform
```

```dart
import 'dart:io';

import 'package:tekartik_audio_waveform/audio_waveform.dart';

Future<void> main() async {
  // A WAV file read as it comes (any length, any PCM or float format).
  var waveform = await audioWaveformFromWav(
    File('song.wav').openRead(),
    meta: {'title': 'Song'},
  );
  print('${waveform.duration}, peak ${waveform.peak}');

  // Saved as JSON (the duration, the values as 16 bit integers in base64),
  // read back.
  await File('song.waveform.json').writeAsString(waveform.toJsonText());
  var back = AudioWaveform.fromJsonText(
    await File('song.waveform.json').readAsString(),
  );

  // What to draw in 600 pixels, the second minute only.
  var columns = back.columns(
    600,
    start: back.frameAt(const Duration(minutes: 1)),
    end: back.frameAt(const Duration(minutes: 2)),
  );
  print(columns.first);
}
```

## What to use

* `AudioWaveformBuilder`: `add` interleaved samples as they come (a
  recording, the chunks of a decoder; a frame cut between two calls is
  fine), `build` at any time.
* `AudioWaveform`: `duration`, `peak`, `columns(count, start:, end:,
  channel:)` (each column the blocks it covers merged; every channel
  together when `channel` is null), `frameAt` / `timeOf`, `preview`, `toJson` /
  `fromJson`, `meta` (the app's own values, kept in the JSON).
* `audioWaveformFromWav(stream)`: the waveform of a WAV byte stream
  (`tekartik_wav` `wavSampleChunks`).

## Previews

A summary of the default blocks is too much per row of a feed (180 KB of
JSON for a 4 minute stereo song). `preview()` gives a coarse copy over the
whole sound, its channels merged, of 800 blocks by default: about 6 KB of
JSON, enough to draw a track a few hundred pixels wide.

```dart
var small = waveform.preview(); // or preview(blocks: 400)
await File('song.preview.json').writeAsString(small.toJsonText());
```

## Common mistakes

* A column narrower than a block shows its whole block: the summary has no
  detail below `blockFrames`. Read the samples again for a closer zoom.
* The JSON grows with the length: about 12 bytes per block and channel,
  300 KB for 5 minutes of stereo at 48 kHz with the default blocks. Choose
  a larger `blockFrames` for long sounds shown small.
* `fromJson` throws a `FormatException` on a later `version`: keep the
  source to build it again.
