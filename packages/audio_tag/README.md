# tekartik_audio_tag

Reads and writes the tags of MP3 files in pure Dart (VM, web, Flutter, no
plugin):

- ID3v2.3 and 2.4 read and written, ID3v2.2 read (written as 2.3); ID3v1
  read, and updated when the file has one;
- the fields of a music tag as text: title, artist, album artist, album,
  track, disc, year, genre, comment (the description players show),
  composer, BPM, copyright, web page (`WXXX`, `WOAR`) and lyrics (`USLT`);
- pictures (front cover first), named values (`TXXX`, `getUserText`,
  `setUserText`), comments with a description, links (`W***`); every other
  frame is kept as it was;
- file names: `AudioTagNamePattern('{track} - {title}')` reads fields from
  a name (`parse`) and makes one from the tags (`format`);
- unsynchronisation, extended headers, ID3v2.4 sizes written as plain
  integers (old iTunes) handled when reading;
- written as ISO-8859-1 when the text fits, UTF-16 (2.3) or UTF-8 (2.4)
  otherwise; the audio is never touched.

Checked against ffmpeg/ffprobe and mutagen (mid3v2): `test/data` holds files
they wrote (`tool/make_test_data.dart`), and the files written here read the
same in both.

## Getting started

Not on pub.dev, a git dependency:

```yaml
dependencies:
  tekartik_audio_tag:
    git:
      url: https://github.com/tekartikprj/audio
      path: packages/audio_tag
```

```dart
import 'package:fs_shim/fs_shim.dart';
import 'package:tekartik_audio_tag/audio_tag.dart';

Future<void> main() async {
  var file = fileSystemIo.file('song.mp3');
  var tags = await audioFileReadTags(file); // only the tags are read
  print(tags.formatLabel); // ID3v2.3 + ID3v1
  print(tags.getField(AudioTagField.title));

  var tag = tags.toEditableTag()
    ..setField(AudioTagField.album, 'Concerts 2026')
    ..setField(AudioTagField.comment, 'Recorded live')
    ..setFrontCover(
      Id3PictureFrame(
        mimeType: 'image/jpeg',
        data: await fileSystemIo.file('cover.jpg').readAsBytes(),
      ),
    );
  await audioFileWriteTag(file, tag); // written next to it, then renamed
}
```

Bytes only (the web, a picked file): `AudioFileTags.decode(bytes)` and
`audioFileBytesWithTag(bytes, tag)`.

## Command line

```sh
dart run tekartik_audio_tag:audio_tag show song.mp3
dart run tekartik_audio_tag:audio_tag set --album "Concerts 2026" \
  --track 3/12 --cover cover.jpg *.mp3
# Tags from the names: "01 - Intro.mp3" gets track 1, title Intro
dart run tekartik_audio_tag:audio_tag from-name -p "{track} - {title}" *.mp3
# Names from the tags, -n shows them first without renaming
dart run tekartik_audio_tag:audio_tag rename -n -p "{track}. {title}" *.mp3
```
