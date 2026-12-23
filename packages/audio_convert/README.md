# tekartik_audio_convert

Converts audio files (WAV, FLAC, AIFF, whatever ffmpeg reads) to MP3, with
the tags of the files of another folder and a lighter cover: a command line
and a library, on [`tekartik_audio_tag`](../audio_tag).

- the sound is encoded by LAME through the `ffmpeg` command, to install apart
  (`apt install ffmpeg`, `brew install ffmpeg`, `winget install ffmpeg`), at a
  constant bitrate;
- the tags come from the file of the same track of another folder (the
  320 kbit/s MP3 files of an album for its WAV files), else from the file
  itself. The file is found by its name (accents, apostrophes and punctuation
  ignored), else by its title, else by its track number when nothing says
  otherwise;
- every field, the custom values, the other ID3 frames (ISRC, publisher,
  links...) and the pictures are copied, between MP3, FLAC and Ogg too; what
  tells how the other file was made (its encoder, its ReplayGain) is not;
- the cover is resized (1000 px at most by default) and converted (JPEG, PNG),
  or kept byte for byte when it fits;
- a file already there is never replaced unless asked, a file seen in the
  output folder is complete.

## Command line

```sh
# "Album - MP3 192" next to "Album - WAV", tagged as the 320 kbit/s files
dart run tekartik_audio_convert:audio_convert mp3 -b 192 \
  --tags "Album - MP3" "Album - WAV"
# -n shows what would be written; a cover of 600 px, in JPEG
dart run tekartik_audio_convert:audio_convert mp3 -n --cover-size 600 \
  --cover-format jpeg --out ~/car "Album - FLAC"
# The tags only, on files already there
dart run tekartik_audio_convert:audio_convert tags --from "Album - MP3" \
  "Album - FLAC"
```

As a command of its own:

```sh
dart install 'tekartik_audio_convert@{git: {url: https://github.com/tekartikprj/audio, path: packages/audio_convert}}'
audio_convert --help
```

## Library

Not on pub.dev, a git dependency:

```yaml
dependencies:
  tekartik_audio_convert:
    git:
      url: https://github.com/tekartikprj/audio
      path: packages/audio_convert
```

```dart
import 'package:fs_shim/fs_shim.dart';
import 'package:tekartik_audio_convert/audio_convert.dart';
import 'package:tekartik_audio_convert/audio_convert_io.dart';

Future<void> main() async {
  var fs = fileSystemIo;
  const options = AudioConvertOptions(
    bitrate: 192,
    cover: AudioCoverOptions(maxSize: 600, format: AudioCoverFormat.jpeg),
  );
  var plan = await audioConvertPlan(
    fs,
    ['Album - WAV/01 - Intro.wav'],
    outputFolder: audioConvertDefaultFolder('Album - WAV', options),
    tagSources: await audioTagSourcesOf(fs, 'Album - MP3'),
  );
  for (var item in plan) {
    print('${item.source}: ${item.problem ?? item.tagSource?.path}');
  }
  var results = await AudioConverter(
    fs: fs,
    encoder: const AudioEncoderFfmpeg(),
  ).convertAll(plan, options: options);
  print(results.map((result) => result.error ?? 'done').join('\n'));
}
```

- `audio_convert.dart` (pure Dart but the encoder): the plan, the matching
  (`audioTagMatch`), the tags (`audioTagCopy`, `AudioTagCopier`), the covers
  (`audioCoverConvert`), `AudioConverter` on an `AudioEncoder`.
- `audio_convert_io.dart` (VM): `AudioEncoderFfmpeg`, `audioFindFfmpeg`.

The tests of the encoder and of the command line are skipped where ffmpeg is
not installed.
