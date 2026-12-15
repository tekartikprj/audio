---
name: tekartik-audio-tag
description: >-
  Use when reading or writing the tags of MP3 files in dart (ID3v2, ID3v1):
  title, artist, album artist, album, track, disc, year, genre, comment,
  composer, bpm, copyright, web page, lyrics, custom values, cover image,
  or tags from file names and file names from tags, with tekartik_audio_tag:
  audioFileReadTags, audioFileWriteTag, AudioFileTags (decode, decodeParts,
  getField, frontCover, toEditableTag, formatLabel), audioFileBytesWithTag,
  Id3Tag (decode, encode, sizeOf, getField, setField, frames, pictures,
  frontCover, setFrontCover, lyrics, userTexts, getUserText, setUserText),
  the frames Id3TextFrame, Id3UserTextFrame, Id3CommentFrame,
  Id3PictureFrame, Id3UrlFrame, Id3UserUrlFrame, Id3UnknownFrame,
  Id3PictureType, AudioTagField, audioTagId3v1Fields, Id3v1Tag, id3v1Genres,
  AudioTagNamePattern, audioTagFileNameText, audioTagFileNameMaxLength,
  audioTagImageMimeType and the audio_tag command line tool.
---

# MP3 tags (tekartik_audio_tag)

A pure dart ID3 codec: runs on the VM, the web and Flutter. Files go through
`fs_shim`; the codec itself works on bytes.

## Guidelines

* Git dependency (not on pub.dev):

  ```yaml
  dependencies:
    tekartik_audio_tag:
      git:
        url: https://github.com/tekartikprj/audio
        path: packages/audio_tag
  ```

* One import: `package:tekartik_audio_tag/audio_tag.dart`.
* Read: `audioFileReadTags(file)` reads only the ID3v2 tag at the start and
  the last 128 bytes (ID3v1); `AudioFileTags.decode(bytes)` on whole file
  bytes. `tags.getField(field)` answers the ID3v2 value, else the ID3v1 one,
  null when absent. `tags.formatLabel` is `ID3v2.3`, `ID3v2.4 + ID3v1`,
  `ID3v1` or empty. An unreadable ID3v2 tag gives `id3v2Error`, not an
  exception.
* Change: `tags.toEditableTag()` (a copy of the ID3v2 tag, or a new 2.3 tag
  filled from ID3v1), then `setField(field, value)` (null or blank removes
  it) and `setFrontCover(Id3PictureFrame(...))` (null removes it). Fields are
  text: track `3/12`, disc `1/2`, year `2026` (a 2.3 tag keeps the 4 digits
  only, 2.4 keeps a date), genre a name (`(17)` is read as `Rock`).
* Write: `audioFileWriteTag(file, tag)` writes `<path>.tagging` then renames
  it over the file (a failure leaves the file unchanged) and answers the new
  `AudioFileTags`; `audioFileBytesWithTag(bytes, tag)` for bytes. The audio
  is copied as is; an existing ID3v1 tag gets the new fields
  (`updateId3v1: false` keeps it); `padding` (1024 by default) leaves room.
* The version is kept: 2.3 stays 2.3 (UTF-16 when the text is not
  ISO-8859-1), 2.4 stays 2.4 (UTF-8), 2.2 is written as 2.3 (only its
  converted frames). Frames not understood (`Id3UnknownFrame`) are written
  back unchanged, except the ones flagged to drop on change.
* The comment is the `COMM` frame without description; ffmpeg writes it as a
  `TXXX` named `comment`: read as a fallback, replaced on `setField`.
  Comments with a description (`iTunNORM`...) are kept.
* More fields: composer (`TCOM`), bpm (`TBPM`, `120`), copyright (`TCOP`,
  `2026 Name`), url (the `WXXX` without description, else `WOAR`; set
  replaces the frame it was read from, blank removes both) and lyrics (the
  `USLT` without description, else the first one; set keeps its language
  and description). ID3v1 has none of them: `audioTagId3v1Fields` lists the
  fields it can hold.
* Named values: `tag.userTexts` (every `TXXX`), `getUserText(name)` (exact
  name), `setUserText(name, value)` (blank removes it).
* File names: `AudioTagNamePattern('{track} - {title}')` (fields by
  `AudioTagField` name, case and spaces ignored; `{*}` skips text when
  parsing; an unknown field throws a `FormatException`). `parse(name)` (the
  name without its extension) answers the fields found or null when it does
  not match (case ignored, track, disc and year are numbers);
  `format((field) => value)` makes a name: the track on 2 digits (3 from 100
  tracks), the disc number alone, the 4 digits of the year, the text made
  safe (`audioTagFileNameText`: `/` and `:` replaced, `?` and `*` removed),
  at most `audioTagFileNameMaxLength` characters; add the extension.
* Covers: JPEG or PNG only are read by every player; check bytes with
  `audioTagImageMimeType(bytes)` (convert other formats first).
* Command line: `dart run tekartik_audio_tag:audio_tag show <files>`,
  `set --title ... --album-artist ... --track 3/12 --lyrics ... --cover
  cover.jpg --remove-cover <files>`, `from-name -p "{track} - {title}"
  <files>` (tags from the names) and `rename -p "{track}. {title}" <files>`
  (names from the tags; a name taken is skipped); `-n` shows what would
  change.
* Tests: `test/data` holds files written by ffmpeg and mid3v2
  (`tool/make_test_data.dart`); use `newFileSystemMemory()` to write in
  tests.

## Example

```dart
import 'package:fs_shim/fs_shim.dart';
import 'package:tekartik_audio_tag/audio_tag.dart';

/// Sets the album of every MP3 file of [folder] and numbers its tracks.
Future<void> tagAlbum(FileSystem fs, String folder, String album) async {
  var files = await fs
      .directory(folder)
      .list()
      .where((entity) => entity is File && entity.path.endsWith('.mp3'))
      .map((entity) => entity.path)
      .toList();
  files.sort();
  for (var i = 0; i < files.length; i++) {
    var file = fs.file(files[i]);
    var tag = (await audioFileReadTags(file)).toEditableTag()
      ..setField(AudioTagField.album, album)
      ..setField(AudioTagField.track, '${i + 1}/${files.length}');
    await audioFileWriteTag(file, tag);
  }
}
```
