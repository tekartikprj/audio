import 'dart:typed_data';

import 'audio_tag_field.dart';

/// A file or a tag this package cannot read or write: an unknown version, a
/// truncated block, an Ogg stream laid out in an unsupported way.
class AudioTagException implements Exception {
  /// What is wrong.
  final String message;

  /// An exception explained by [message].
  AudioTagException(this.message);

  @override
  String toString() => 'AudioTagException: $message';
}

/// A picture of a tag: a cover, an artist photo... The same in every format
/// (an ID3 `APIC` frame, a FLAC `PICTURE` block, an Ogg
/// `METADATA_BLOCK_PICTURE` comment).
class AudioTagPicture {
  /// The MIME type of [data]: `image/jpeg` or `image/png` (read by every
  /// player).
  final String mimeType;

  /// The type of picture, the same numbers in every format (3 = front
  /// cover, see `Id3PictureType`).
  final int pictureType;

  /// A short description, may be empty.
  final String description;

  /// The image file bytes.
  final Uint8List data;

  /// A picture of [data] in [mimeType], a front cover by default.
  AudioTagPicture({
    required this.mimeType,
    this.pictureType = 3,
    this.description = '',
    required this.data,
  });

  @override
  String toString() =>
      'Picture[$pictureType,$mimeType,$description]: ${data.length} bytes';
}

/// A custom value of a tag: an ID3 `TXXX` frame, a Vorbis comment of a name
/// this package does not map to an [AudioTagField].
typedef AudioTagCustomValue = ({String name, String value});

/// The tag of an audio file, whatever its format: an ID3v2 tag (`Id3Tag`,
/// MP3) or a Vorbis comment (`VorbisCommentTag`, FLAC and Ogg).
///
/// Read the fields with [getField], change them with [setField], then write
/// the tag with `audioFileWriteTag` (or `audioFileBytesWithTag`).
abstract interface class AudioTag {
  /// The value of [field] as text, null when absent or empty.
  String? getField(AudioTagField field);

  /// Sets [field] to [value]; a null or blank [value] removes it.
  void setField(AudioTagField field, String? value);

  /// The custom values, in file order.
  List<AudioTagCustomValue> get customValues;

  /// The value of the first custom value named [name], null when absent or
  /// empty.
  String? getCustomValue(String name);

  /// Sets the custom values named [name] to [value] (one value, where the
  /// first one was, else at the end); a null or blank [value] removes them.
  void setCustomValue(String name, String? value);

  /// The picture players show: the first front cover, else the first
  /// picture; null when none.
  AudioTagPicture? get frontCover;

  /// Replaces the picture [frontCover] answers by [picture] (added when there
  /// is none); a null [picture] removes it.
  void setFrontCover(AudioTagPicture? picture);

  /// A copy to change without changing this tag.
  AudioTag copy();
}

/// The audio file formats whose tags this package reads and writes.
enum AudioFileFormat {
  /// MP3 (and any file without a known header): ID3v2 and ID3v1 tags.
  mp3('MP3', ['.mp3'], 'audio/mpeg'),

  /// FLAC: a Vorbis comment block and picture blocks.
  flac('FLAC', ['.flac'], 'audio/flac'),

  /// Vorbis in Ogg: a Vorbis comment header, pictures as
  /// `METADATA_BLOCK_PICTURE` comments.
  oggVorbis('Ogg Vorbis', ['.ogg', '.oga'], 'audio/ogg'),

  /// Opus in Ogg: an `OpusTags` header (a Vorbis comment), pictures as
  /// `METADATA_BLOCK_PICTURE` comments.
  oggOpus('Ogg Opus', ['.opus', '.ogg'], 'audio/ogg');

  /// The name shown to the user.
  final String label;

  /// The file extensions, lower case with the dot, the usual one first.
  final List<String> extensions;

  /// The MIME type of the files.
  final String mimeType;

  const AudioFileFormat(this.label, this.extensions, this.mimeType);
}

/// The extensions (lower case, with the dot) of the files whose tags this
/// package reads and writes.
const audioFileExtensions = <String>{'.mp3', '.flac', '.ogg', '.oga', '.opus'};

/// True when [name] (a file name or a path) ends with one of
/// [audioFileExtensions], case ignored.
bool audioFileHasExtension(String name) {
  var lower = name.toLowerCase();
  return audioFileExtensions.any(lower.endsWith);
}
