import 'dart:typed_data';

import 'audio_tag_field.dart';
import 'id3_bytes.dart';
import 'id3_genres.dart';
import 'id3_text.dart';

/// An ID3v1 tag (ID3v1.1 with a track number): the last 128 bytes of an MP3
/// file, fields of 30 ISO-8859-1 characters at most.
class Id3v1Tag {
  /// The size of the tag.
  static const size = 128;

  /// The title (30 characters).
  String title;

  /// The artist (30 characters).
  String artist;

  /// The album (30 characters).
  String album;

  /// The year (4 characters).
  String year;

  /// The comment (28 characters with a track, 30 otherwise).
  String comment;

  /// The track number (1 to 255, ID3v1.1), null when absent.
  int? track;

  /// The genre index in [id3v1Genres], 255 for none.
  int genre;

  /// A tag of these fields, empty by default.
  Id3v1Tag({
    this.title = '',
    this.artist = '',
    this.album = '',
    this.year = '',
    this.comment = '',
    this.track,
    this.genre = 255,
  });

  /// A copy of this tag.
  Id3v1Tag copy() => Id3v1Tag(
    title: title,
    artist: artist,
    album: album,
    year: year,
    comment: comment,
    track: track,
    genre: genre,
  );

  /// Reads the tag in the last 128 bytes of [bytes] (a whole file works);
  /// null when they are not an ID3v1 tag.
  static Id3v1Tag? decode(List<int> bytes) {
    if (bytes.length < size) {
      return null;
    }
    var start = bytes.length - size;
    if (!id3BytesMatch(bytes, start, 'TAG')) {
      return null;
    }
    String text(int offset, int length) {
      var field = bytes.sublist(start + offset, start + offset + length);
      var end = field.indexOf(0);
      if (end >= 0) {
        field = field.sublist(0, end);
      }
      return id3DecodeText(
        Uint8List.fromList(field),
        id3EncodingLatin1,
      ).trimRight();
    }

    int? track;
    var commentLength = 30;
    if (bytes[start + 125] == 0 && bytes[start + 126] != 0) {
      track = bytes[start + 126];
      commentLength = 28;
    }
    return Id3v1Tag(
      title: text(3, 30),
      artist: text(33, 30),
      album: text(63, 30),
      year: text(93, 4),
      comment: text(97, commentLength),
      track: track,
      genre: bytes[start + 127],
    );
  }

  /// The 128 bytes of the tag, each field cut to its size.
  Uint8List encode() {
    var bytes = Uint8List(size);
    bytes.setAll(0, 'TAG'.codeUnits);
    void text(int offset, int length, String value) {
      var encoded = id3EncodeLatin1(value);
      if (encoded.length > length) {
        encoded = encoded.sublist(0, length);
      }
      bytes.setAll(offset, encoded);
    }

    text(3, 30, title);
    text(33, 30, artist);
    text(63, 30, album);
    text(93, 4, year);
    var track = this.track;
    if (track != null && track > 0 && track < 256) {
      text(97, 28, comment);
      bytes[126] = track;
    } else {
      text(97, 30, comment);
    }
    bytes[127] = genre & 0xff;
    return bytes;
  }

  /// The value of [field], null when absent or not held by ID3v1 (see
  /// [audioTagId3v1Fields]).
  String? getField(AudioTagField field) {
    String? nonEmpty(String text) => text.isEmpty ? null : text;
    switch (field) {
      case AudioTagField.title:
        return nonEmpty(title);
      case AudioTagField.artist:
        return nonEmpty(artist);
      case AudioTagField.album:
        return nonEmpty(album);
      case AudioTagField.year:
        return nonEmpty(year);
      case AudioTagField.comment:
        return nonEmpty(comment);
      case AudioTagField.track:
        return track?.toString();
      case AudioTagField.genre:
        return id3v1GenreName(genre);
      case AudioTagField.albumArtist:
      case AudioTagField.disc:
      case AudioTagField.composer:
      case AudioTagField.bpm:
      case AudioTagField.copyright:
      case AudioTagField.url:
      case AudioTagField.lyrics:
        return null;
    }
  }

  /// Sets [field] to [value] (cut when written); a genre that is not one of
  /// [id3v1Genres] is none, the fields ID3v1 does not hold are ignored.
  void setField(AudioTagField field, String? value) {
    var text = value?.trim() ?? '';
    switch (field) {
      case AudioTagField.title:
        title = text;
      case AudioTagField.artist:
        artist = text;
      case AudioTagField.album:
        album = text;
      case AudioTagField.year:
        year = RegExp(r'^\d{4}').firstMatch(text)?.group(0) ?? '';
      case AudioTagField.comment:
        comment = text;
      case AudioTagField.track:
        var number = int.tryParse(text.split('/').first.trim());
        track = (number != null && number > 0 && number < 256) ? number : null;
      case AudioTagField.genre:
        genre = text.isEmpty ? 255 : (id3v1GenreIndex(text) ?? 255);
      case AudioTagField.albumArtist:
      case AudioTagField.disc:
      case AudioTagField.composer:
      case AudioTagField.bpm:
      case AudioTagField.copyright:
      case AudioTagField.url:
      case AudioTagField.lyrics:
        break;
    }
  }
}
