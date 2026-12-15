# tekartik_audio_tag

Reads and writes the tags of audio files in pure Dart (VM, web, Flutter,
no plugin): MP3 (ID3), FLAC and Ogg Vorbis or Opus (Vorbis comment).

MP3:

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

FLAC and Ogg (`VorbisCommentTag`, the same fields):

- FLAC: the Vorbis comment block and the picture blocks are written again,
  in the padding when they fit (the audio does not move), else with new
  padding; the other blocks are kept;
- Ogg Vorbis and Opus: the comment header, pictures as
  `METADATA_BLOCK_PICTURE` comments; the header pages are written again and,
  when their number changes, the next pages of the stream are renumbered
  (new checksums), the audio packets unchanged. An Ogg file of another codec
  or with several streams multiplexed is read as unreadable, not written;
- a name may be repeated (two `ARTIST`): the values are joined with `; ` and
  kept as they are while the field does not change; the names of other
  taggers are read (`DESCRIPTION` for the comment, `TOTALTRACKS`...); the
  track and disc totals (`TRACKTOTAL`, `DISCTOTAL`) read and written with
  their number, `3/12`.

Checked against ffmpeg/ffprobe, mutagen (mid3v2) and flac/metaflac:
`test/data` holds files they wrote (`tool/make_test_data.dart`), and the
files written here read the same in them (`flac -t` checks the FLAC audio,
ffmpeg decodes the Ogg pages).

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
  var file = fileSystemIo.file('song.flac'); // or .mp3, .ogg, .opus
  var tags = await audioFileReadTags(file); // only the tags are read
  print(tags.formatLabel); // FLAC (ID3v2.3 + ID3v1 for an MP3 file)
  print(tags.getField(AudioTagField.title));

  var tag = tags.toEditableAudioTag() // of the format of the file
    ..setField(AudioTagField.album, 'Concerts 2026')
    ..setField(AudioTagField.comment, 'Recorded live')
    ..setFrontCover(
      AudioTagPicture(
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
  --track 3/12 --cover cover.jpg *.mp3 *.flac
# Tags from the names: "01 - Intro.mp3" gets track 1, title Intro
dart run tekartik_audio_tag:audio_tag from-name -p "{track} - {title}" *.mp3
# Names from the tags, -n shows them first without renaming
dart run tekartik_audio_tag:audio_tag rename -n -p "{track}. {title}" *.mp3
```
