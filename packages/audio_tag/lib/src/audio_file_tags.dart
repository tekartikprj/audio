import 'dart:math';
import 'dart:typed_data';

import 'package:fs_shim/fs_shim.dart';

import 'audio_tag.dart';
import 'audio_tag_field.dart';
import 'flac.dart';
import 'id3_frame.dart';
import 'id3_tag.dart';
import 'id3v1.dart';
import 'ogg.dart';
import 'vorbis_comment.dart';

/// The format of the audio file starting with [head] (its first 64 KB are
/// enough): FLAC (`fLaC`, an ID3v2 tag first allowed), Ogg Opus, Ogg Vorbis
/// (an Ogg file of another codec too: its tags cannot be read), else MP3.
AudioFileFormat audioFileFormatOf(Uint8List head) {
  if (oggIsStart(head)) {
    return oggFormatOf(head) ?? AudioFileFormat.oggVorbis;
  }
  if (flacMarkerOffset(head) != null) {
    return AudioFileFormat.flac;
  }
  return AudioFileFormat.mp3;
}

/// The tags of an audio file, by [format]: the ID3v2 tag (at the start) and
/// the ID3v1 tag (the last 128 bytes) of an MP3 file, each one optional, and
/// where the audio is; the Vorbis comment and pictures of a FLAC or Ogg file.
class AudioFileTags {
  /// The format of the file.
  final AudioFileFormat format;

  /// The tag of a FLAC or Ogg file, null for MP3 or when it could not be read
  /// ([vorbisCommentError]).
  final VorbisCommentTag? vorbisComment;

  /// Why the tag of a FLAC or Ogg file could not be read.
  final AudioTagException? vorbisCommentError;

  /// The ID3v2 tag, null when the file has none or it could not be read
  /// ([id3v2Error]).
  final Id3Tag? id3v2;

  /// Why the ID3v2 tag at the start of the file could not be read.
  final Id3Exception? id3v2Error;

  /// The ID3v1 tag, null when the file has none.
  final Id3v1Tag? id3v1;

  /// The bytes the ID3v2 tag takes at the start of the file, 0 when none.
  final int id3v2Size;

  /// The size of the file.
  final int length;

  /// The tags of a file of [length] bytes, an MP3 file by default.
  AudioFileTags({
    this.format = AudioFileFormat.mp3,
    this.vorbisComment,
    this.vorbisCommentError,
    this.id3v2,
    this.id3v2Error,
    this.id3v1,
    this.id3v2Size = 0,
    required this.length,
  });

  /// Reads the tags of the whole file [bytes].
  factory AudioFileTags.decode(Uint8List bytes) =>
      AudioFileTags.decodeParts(head: bytes, tail: bytes, length: bytes.length);

  /// Reads the tags from the start of a file of [length] bytes ([head]: its
  /// ID3v2 tag at least, see [Id3Tag.sizeOf], the metadata blocks of a FLAC
  /// file, the comment header of an Ogg file) and the end of an MP3 file
  /// ([tail]: its last 128 bytes at least, null when not read).
  factory AudioFileTags.decodeParts({
    required Uint8List head,
    Uint8List? tail,
    required int length,
  }) {
    var format = audioFileFormatOf(head);
    if (format != AudioFileFormat.mp3) {
      return _decodeVorbisFormat(format, head, length);
    }
    var id3v2Size = min(Id3Tag.sizeOf(head) ?? 0, length);
    Id3Tag? id3v2;
    Id3Exception? error;
    try {
      id3v2 = Id3Tag.decode(head);
    } on Id3Exception catch (e) {
      error = e;
    }
    Id3v1Tag? id3v1;
    if (tail != null && length - id3v2Size >= Id3v1Tag.size) {
      id3v1 = Id3v1Tag.decode(tail);
    }
    return AudioFileTags(
      id3v2: id3v2,
      id3v2Error: error,
      id3v1: id3v1,
      id3v2Size: id3v2Size,
      length: length,
    );
  }

  static AudioFileTags _decodeVorbisFormat(
    AudioFileFormat format,
    Uint8List head,
    int length,
  ) {
    VorbisCommentTag? tag;
    AudioTagException? error;
    try {
      if (format == AudioFileFormat.flac) {
        tag = flacDecodeTag(head);
      } else {
        var decoded = oggDecodeTag(head);
        format = decoded.format;
        tag = decoded.tag;
      }
    } on AudioTagException catch (e) {
      error = e;
    }
    return AudioFileTags(
      format: format,
      vorbisComment: tag,
      vorbisCommentError: error,
      length: length,
    );
  }

  bool get _isMp3 => format == AudioFileFormat.mp3;

  /// True when the file has tags: an ID3v2 or ID3v1 tag, a Vorbis comment.
  bool get hasTags =>
      _isMp3 ? id3v2 != null || id3v1 != null : vorbisComment != null;

  /// The tags as shown to the user: `ID3v2.3`, `ID3v2.4 + ID3v1`, `ID3v1`,
  /// empty when none, for MP3; `FLAC`, `Ogg Vorbis`, `Ogg Opus` otherwise.
  String get formatLabel => _isMp3
      ? [
          if (id3v2 != null) 'ID3v2.${id3v2!.version}',
          if (id3v2 == null && id3v2Error != null) 'ID3v2 (unreadable)',
          if (id3v1 != null) 'ID3v1',
        ].join(' + ')
      : [
          format.label,
          if (vorbisCommentError != null) '(unreadable)',
        ].join(' ');

  /// The tag of the file, any format: the ID3v2 tag of an MP3 file, the
  /// Vorbis comment of a FLAC or Ogg file; null when none.
  AudioTag? get tag => _isMp3 ? id3v2 : vorbisComment;

  /// The value of [field]: from the ID3v2 tag, else the ID3v1 tag, of an MP3
  /// file; from the Vorbis comment of a FLAC or Ogg file.
  String? getField(AudioTagField field) => _isMp3
      ? id3v2?.getField(field) ?? id3v1?.getField(field)
      : vorbisComment?.getField(field);

  /// The picture players show (see [AudioTag.frontCover]), as an
  /// [Id3PictureFrame] whatever the format (the picture of a FLAC or Ogg
  /// file converted; [tag] gives it as read).
  Id3PictureFrame? get frontCover {
    var picture = tag?.frontCover;
    return picture == null || picture is Id3PictureFrame
        ? picture as Id3PictureFrame?
        : Id3PictureFrame(
            mimeType: picture.mimeType,
            pictureType: picture.pictureType,
            description: picture.description,
            data: picture.data,
          );
  }

  /// A tag to change and write back, any format: [toEditableTag] for an MP3
  /// file, a copy of the Vorbis comment (or a new one) for a FLAC or Ogg
  /// file. Throws [vorbisCommentError] when the tags of a FLAC or Ogg file
  /// could not be read: a new tag written would lose them.
  AudioTag toEditableAudioTag() {
    if (_isMp3) {
      return toEditableTag();
    }
    var error = vorbisCommentError;
    if (error != null) {
      throw error;
    }
    return vorbisComment?.copy() ?? VorbisCommentTag();
  }

  /// A tag to change and write back, MP3 files only (see
  /// [toEditableAudioTag]): a copy of the ID3v2 tag, or a new ID3v2.3 tag
  /// holding the fields of the ID3v1 tag. Throws a [StateError] for a FLAC
  /// or Ogg file.
  Id3Tag toEditableTag() {
    if (!_isMp3) {
      throw StateError('${format.label} file: use toEditableAudioTag');
    }
    var tag = id3v2?.copy();
    if (tag != null) {
      return tag;
    }
    tag = Id3Tag();
    var id3v1 = this.id3v1;
    if (id3v1 != null) {
      for (var field in AudioTagField.values) {
        tag.setField(field, id3v1.getField(field));
      }
    }
    return tag;
  }
}

/// The bytes of the audio file [bytes] with [tag] (of its format: an
/// [Id3Tag] for MP3, a [VorbisCommentTag] for FLAC and Ogg, see
/// [AudioFileTags.toEditableAudioTag]), the audio unchanged.
///
/// MP3: [tag] becomes its ID3v2 tag ([padding] bytes of room after it); an
/// ID3v1 tag at the end gets the fields of [tag] when [updateId3v1] is true
/// (none is added). FLAC: see [flacBytesWithTag]. Ogg: see
/// [oggBytesWithTag]. Throws an [ArgumentError] when [tag] is not of the
/// format of the file, an [AudioTagException] when the file cannot be
/// written.
Uint8List audioFileBytesWithTag(
  Uint8List bytes,
  AudioTag tag, {
  int padding = id3DefaultPadding,
  bool updateId3v1 = true,
}) {
  var format = audioFileFormatOf(bytes);
  if (format != AudioFileFormat.mp3) {
    if (tag is! VorbisCommentTag) {
      throw ArgumentError.value(
        tag,
        'tag',
        'a ${format.label} file takes a VorbisCommentTag',
      );
    }
    return format == AudioFileFormat.flac
        ? flacBytesWithTag(bytes, tag, padding: padding)
        : oggBytesWithTag(bytes, tag);
  }
  if (tag is! Id3Tag) {
    throw ArgumentError.value(tag, 'tag', 'an MP3 file takes an Id3Tag');
  }
  var tags = AudioFileTags.decode(bytes);
  var audioEnd = bytes.length;
  Uint8List? id3v1Bytes;
  var id3v1 = tags.id3v1;
  if (id3v1 != null) {
    audioEnd -= Id3v1Tag.size;
    if (updateId3v1) {
      var updated = id3v1.copy();
      for (var field in AudioTagField.values) {
        updated.setField(field, tag.getField(field));
      }
      id3v1Bytes = updated.encode();
    } else {
      id3v1Bytes = Uint8List.sublistView(bytes, audioEnd);
    }
  }
  var builder = BytesBuilder(copy: false);
  builder.add(tag.encode(padding: padding));
  builder.add(Uint8List.sublistView(bytes, tags.id3v2Size, audioEnd));
  if (id3v1Bytes != null) {
    builder.add(id3v1Bytes);
  }
  return builder.takeBytes();
}

Future<Uint8List> _readRange(File file, int start, int end) async {
  var builder = BytesBuilder(copy: false);
  await for (var chunk in file.openRead(start, end)) {
    builder.add(chunk);
  }
  return builder.takeBytes();
}

/// The bytes read first from a file: the start of its tags.
const _headChunk = 64 * 1024;

/// Reads the tags of the audio [file], only its tags, not the audio: the
/// start and the last 128 bytes of an MP3 file, the start of a FLAC or Ogg
/// file up to its last metadata block or its comment header.
Future<AudioFileTags> audioFileReadTags(File file) async {
  var length = (await file.stat()).size;
  var head = await _readRange(file, 0, min(Id3Tag.headerSize, length));
  var size = Id3Tag.sizeOf(head);
  var want = min(length, (size ?? 0) + _headChunk);
  head = await _readRange(file, 0, want);
  var format = audioFileFormatOf(head);
  if (format != AudioFileFormat.mp3) {
    while (want < length) {
      try {
        if (format == AudioFileFormat.flac) {
          flacDecodeTag(head);
        } else {
          oggDecodeTag(head);
        }
        break;
      } on AudioTagTruncatedException {
        want = min(length, want * 2);
        head = await _readRange(file, 0, want);
      } on AudioTagException {
        break;
      }
    }
    return AudioFileTags.decodeParts(head: head, length: length);
  }
  Uint8List? tail;
  if (length - (size ?? 0) >= Id3v1Tag.size) {
    tail = await _readRange(file, length - Id3v1Tag.size, length);
  }
  return AudioFileTags.decodeParts(head: head, tail: tail, length: length);
}

/// Writes [tag] in the audio [file] (see [audioFileBytesWithTag]: an
/// [Id3Tag] for MP3, a [VorbisCommentTag] for FLAC and Ogg) and answers its
/// new tags.
///
/// The new file is written next to it (`<name>.tagging`) then renamed over
/// it: a failure leaves the file as it was.
Future<AudioFileTags> audioFileWriteTag(
  File file,
  AudioTag tag, {
  int padding = id3DefaultPadding,
  bool updateId3v1 = true,
}) async {
  var bytes = await file.readAsBytes();
  var newBytes = audioFileBytesWithTag(
    bytes,
    tag,
    padding: padding,
    updateId3v1: updateId3v1,
  );
  var temp = file.fs.file('${file.path}.tagging');
  try {
    await temp.writeAsBytes(newBytes, flush: true);
    await temp.rename(file.path);
  } catch (e, st) {
    try {
      await temp.delete();
    } catch (_) {}
    Error.throwWithStackTrace(e, st);
  }
  return AudioFileTags.decode(newBytes);
}
