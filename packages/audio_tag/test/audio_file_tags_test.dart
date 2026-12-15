@TestOn('vm')
library;

import 'dart:typed_data';

import 'package:fs_shim/fs_memory.dart';
import 'package:fs_shim/fs_shim.dart';
import 'package:path/path.dart';
import 'package:tekartik_audio_tag/audio_tag.dart';
import 'package:test/test.dart';

/// The files of test/data, written by ffmpeg and mid3v2
/// (tool/make_test_data.dart).
File dataFile(String name) => fileSystemIo.file(join('test', 'data', name));

/// The fields of [tags], absent ones left out.
Map<String, String> fieldsOf(AudioFileTags tags) => {
  for (var field in AudioTagField.values)
    if (tags.getField(field) != null) field.name: tags.getField(field)!,
};

/// The audio of the MP3 file [bytes]: without its tags.
Uint8List audioOf(Uint8List bytes) {
  var tags = AudioFileTags.decode(bytes);
  return bytes.sublist(
    tags.id3v2Size,
    bytes.length - (tags.id3v1 != null ? Id3v1Tag.size : 0),
  );
}

void main() {
  group('read files of other taggers', () {
    test('ffmpeg ID3v2.3 + ID3v1', () async {
      var tags = await audioFileReadTags(dataFile('ffmpeg_v23.mp3'));
      expect(tags.formatLabel, 'ID3v2.3 + ID3v1');
      expect(fieldsOf(tags), {
        'title': 'Été à Paris',
        'artist': 'Fanfare Ω',
        'albumArtist': 'La Fanfare',
        'album': 'Concerts 2026',
        'track': '3/12',
        'disc': '1/2',
        'year': '2026',
        'genre': 'Chanson',
        'comment': 'Une description',
      });
      var cover = tags.frontCover!;
      expect(cover.mimeType, 'image/png');
      expect(cover.description, 'Album cover');
      expect(cover.data, await dataFile('cover.png').readAsBytes());
      // ID3v1 is ISO-8859-1: ffmpeg wrote the UTF-8 bytes of Ω there.
      expect(tags.id3v1!.artist, 'Fanfare \u00ce\u00a9');
    });

    test('ffmpeg ID3v2.4', () async {
      var tags = await audioFileReadTags(dataFile('ffmpeg_v24.mp3'));
      expect(tags.formatLabel, 'ID3v2.4');
      expect(fieldsOf(tags), {
        'title': '日本の歌',
        'artist': 'Fanfare',
        'album': 'Concerts 2026',
        'track': '4',
        'year': '2026-12-15',
        'genre': 'Rock',
        'comment': 'Ünïcode',
      });
    });

    test('ffmpeg ID3v1', () async {
      var tags = await audioFileReadTags(dataFile('ffmpeg_v1.mp3'));
      expect(tags.formatLabel, 'ID3v1');
      expect(tags.id3v2, isNull);
      expect(fieldsOf(tags), {
        'title': 'Old title',
        'artist': 'Old artist',
        'album': 'Old album',
        'track': '7',
        'year': '1999',
        'genre': 'Jazz',
        'comment': 'Old comment',
      });
    });

    test('mutagen ID3v2.4', () async {
      var tags = await audioFileReadTags(dataFile('mutagen_v24.mp3'));
      expect(tags.formatLabel, 'ID3v2.4');
      expect(fieldsOf(tags), {
        'title': 'Ça va ★',
        'artist': 'Artiste',
        'album': 'Album',
        'track': '2/9',
        'year': '2025',
        'genre': 'Folk',
        'comment': 'Commentaire',
      });
      var frames = tags.id3v2!.frames;
      expect(
        frames.whereType<Id3UserTextFrame>().single,
        isA<Id3UserTextFrame>()
            .having((f) => f.description, 'description', 'Mood')
            .having((f) => f.value, 'value', 'Joyeux'),
      );
      var other = frames.whereType<Id3CommentFrame>().firstWhere(
        (frame) => frame.description.isNotEmpty,
      );
      expect(other.language, 'fra');
      expect(other.text, 'Description à part');
      expect(tags.frontCover!.description, 'Face');
    });

    test('whole bytes and parts read the same', () async {
      for (var name in [
        'ffmpeg_v23.mp3',
        'ffmpeg_v24.mp3',
        'ffmpeg_v1.mp3',
        'mutagen_v24.mp3',
      ]) {
        var file = dataFile(name);
        var fromBytes = AudioFileTags.decode(await file.readAsBytes());
        var fromFile = await audioFileReadTags(file);
        expect(fieldsOf(fromBytes), fieldsOf(fromFile), reason: name);
        expect(fromBytes.id3v2Size, fromFile.id3v2Size, reason: name);
      }
    });
  });

  group('write', () {
    late FileSystem fs;
    setUp(() {
      fs = newFileSystemMemory();
    });

    Future<File> copyOf(String name) async {
      var file = fs.file(name);
      await file.writeAsBytes(await dataFile(name).readAsBytes());
      return file;
    }

    test('change fields, keep the audio and the other frames', () async {
      var file = await copyOf('mutagen_v24.mp3');
      var before = await file.readAsBytes();
      var tag = (await audioFileReadTags(file)).toEditableTag();
      tag.setField(AudioTagField.title, 'Nouveau titre');
      tag.setField(AudioTagField.albumArtist, 'La Fanfare');
      tag.setField(AudioTagField.comment, null);
      var written = await audioFileWriteTag(file, tag);
      expect(written.formatLabel, 'ID3v2.4');

      var after = await file.readAsBytes();
      expect(audioOf(after), audioOf(before));
      var tags = await audioFileReadTags(file);
      expect(fieldsOf(tags), {
        'title': 'Nouveau titre',
        'artist': 'Artiste',
        'albumArtist': 'La Fanfare',
        'album': 'Album',
        'track': '2/9',
        'year': '2025',
        'genre': 'Folk',
      });
      var frames = tags.id3v2!.frames;
      expect(frames.whereType<Id3UserTextFrame>().single.value, 'Joyeux');
      expect(frames.whereType<Id3CommentFrame>().single.language, 'fra');
      expect(tags.frontCover!.description, 'Face');
      // No temporary file left.
      expect(await fs.file('mutagen_v24.mp3.tagging').exists(), isFalse);
    });

    test('ID3v1 only: a new ID3v2.3 tag, the ID3v1 tag updated', () async {
      var file = await copyOf('ffmpeg_v1.mp3');
      var before = await file.readAsBytes();
      var tags = await audioFileReadTags(file);
      var tag = tags.toEditableTag();
      expect(tag.version, 3);
      expect(tag.getField(AudioTagField.title), 'Old title');
      tag.setField(AudioTagField.title, 'New title');
      tag.setField(AudioTagField.albumArtist, 'Band');
      tag.setFrontCover(
        Id3PictureFrame(
          mimeType: 'image/png',
          data: await dataFile('cover.png').readAsBytes(),
        ),
      );
      await audioFileWriteTag(file, tag);

      var after = await file.readAsBytes();
      expect(audioOf(after), audioOf(before));
      tags = await audioFileReadTags(file);
      expect(tags.formatLabel, 'ID3v2.3 + ID3v1');
      expect(tags.getField(AudioTagField.title), 'New title');
      expect(tags.getField(AudioTagField.albumArtist), 'Band');
      expect(tags.getField(AudioTagField.genre), 'Jazz');
      expect(tags.id3v1!.title, 'New title');
      expect(tags.id3v1!.track, 7);
      expect(tags.frontCover!.mimeType, 'image/png');
    });

    test('keep the ID3v1 tag as is', () async {
      var bytes = await dataFile('ffmpeg_v23.mp3').readAsBytes();
      var tag = AudioFileTags.decode(bytes).toEditableTag()
        ..setField(AudioTagField.title, 'Changed');
      var written = audioFileBytesWithTag(bytes, tag, updateId3v1: false);
      expect(
        written.sublist(written.length - Id3v1Tag.size),
        bytes.sublist(bytes.length - Id3v1Tag.size),
      );
      expect(
        AudioFileTags.decode(written).getField(AudioTagField.title),
        'Changed',
      );
    });

    test('a file without tags', () async {
      // Two fake MPEG frame headers.
      var audio = Uint8List.fromList([
        0xff,
        0xfb,
        0x90,
        0x64,
        ...List.filled(200, 1),
      ]);
      var file = fs.file('bare.mp3');
      await file.writeAsBytes(audio);
      var tags = await audioFileReadTags(file);
      expect(tags.hasTags, isFalse);
      expect(tags.formatLabel, '');
      var tag = tags.toEditableTag()..setField(AudioTagField.title, 'Title');
      await audioFileWriteTag(file, tag, padding: 0);
      var after = await file.readAsBytes();
      expect(audioOf(after), audio);
      expect(
        (await audioFileReadTags(file)).getField(AudioTagField.title),
        'Title',
      );
    });

    test('the padding is room for the next edit', () async {
      var file = await copyOf('ffmpeg_v24.mp3');
      var tag = (await audioFileReadTags(file)).toEditableTag();
      var written = await audioFileWriteTag(file, tag, padding: 500);
      var bytes = await file.readAsBytes();
      expect(
        bytes.sublist(written.id3v2Size - 500, written.id3v2Size),
        List.filled(500, 0),
      );
    });
  });

  group('FLAC and Ogg files', () {
    late FileSystem fs;
    setUp(() => fs = newFileSystemMemory());

    Future<File> copyIn(String name) async {
      var file = fs.file('/music/$name');
      await file.parent.create(recursive: true);
      await file.writeAsBytes(await dataFile(name).readAsBytes());
      return file;
    }

    test('format from the content, extensions', () async {
      for (var (name, format) in [
        ('flac.flac', AudioFileFormat.flac),
        ('ffmpeg_vorbis.ogg', AudioFileFormat.oggVorbis),
        ('ffmpeg.opus', AudioFileFormat.oggOpus),
        ('ffmpeg_v23.mp3', AudioFileFormat.mp3),
      ]) {
        expect(audioFileFormatOf(await dataFile(name).readAsBytes()), format);
        expect(audioFileHasExtension(name.toUpperCase()), isTrue);
      }
      expect(audioFileHasExtension('cover.png'), isFalse);
    });

    test('write in place, read back the tags only', () async {
      var file = await copyIn('flac.flac');
      var cover = Uint8List(100000)
        ..setAll(0, await dataFile('cover.png').readAsBytes());
      var tag = (await audioFileReadTags(file)).toEditableAudioTag()
        ..setField(AudioTagField.year, '2026')
        ..setFrontCover(AudioTagPicture(mimeType: 'image/png', data: cover));
      var written = await audioFileWriteTag(file, tag);
      expect(written.getField(AudioTagField.year), '2026');
      // The cover ends past the first 64 KB read: read further.
      var tags = await audioFileReadTags(file);
      expect(tags.vorbisCommentError, isNull);
      expect(tags.frontCover!.data, cover);
      expect(tags.getField(AudioTagField.artist), 'Alice; Bob');
      expect(await fs.file('/music/flac.flac.tagging').exists(), isFalse);
    });

    test('Ogg: whole bytes and the file read the same', () async {
      for (var name in ['ffmpeg_vorbis.ogg', 'ffmpeg.opus']) {
        var file = await copyIn(name);
        var tags = await audioFileReadTags(file);
        var whole = AudioFileTags.decode(await file.readAsBytes());
        expect(tags.format, whole.format);
        expect(fieldsOf(tags), fieldsOf(whole));
        expect(tags.vorbisComment!.vendor, whole.vorbisComment!.vendor);
      }
    });
  });

  group('Id3v1Tag', () {
    test('encode, decode, cut fields', () {
      var tag = Id3v1Tag(
        title: 'T' * 40,
        artist: 'Ωmega',
        year: '2026',
        comment: 'C' * 30,
        track: 12,
        genre: 17,
      );
      var bytes = tag.encode();
      expect(bytes.length, 128);
      var read = Id3v1Tag.decode(bytes)!;
      expect(read.title, 'T' * 30);
      expect(read.artist, '?mega');
      expect(read.comment, 'C' * 28);
      expect(read.track, 12);
      expect(read.getField(AudioTagField.genre), 'Rock');
      expect(read.getField(AudioTagField.albumArtist), isNull);
    });

    test('setField', () {
      var tag = Id3v1Tag()
        ..setField(AudioTagField.track, '3/12')
        ..setField(AudioTagField.year, '2026-12-15')
        ..setField(AudioTagField.genre, 'jazz');
      expect(tag.track, 3);
      expect(tag.year, '2026');
      expect(tag.genre, 8);
      tag.setField(AudioTagField.genre, 'Chanson française');
      expect(tag.genre, 255);
    });

    test('no tag', () {
      expect(Id3v1Tag.decode(List.filled(128, 0)), isNull);
      expect(Id3v1Tag.decode([1, 2, 3]), isNull);
    });
  });
}
