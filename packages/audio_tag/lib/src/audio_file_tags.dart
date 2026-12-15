import 'dart:math';
import 'dart:typed_data';

import 'package:fs_shim/fs_shim.dart';

import 'audio_tag_field.dart';
import 'id3_frame.dart';
import 'id3_tag.dart';
import 'id3v1.dart';

/// The tags of an MP3 file: its ID3v2 tag (at the start) and its ID3v1 tag
/// (the last 128 bytes), each one optional, and where the audio is.
class AudioFileTags {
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

  /// The tags of a file of [length] bytes.
  AudioFileTags({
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
  /// ID3v2 tag at least, see [Id3Tag.sizeOf]) and its end ([tail]: its last
  /// 128 bytes at least, null when not read).
  factory AudioFileTags.decodeParts({
    required Uint8List head,
    Uint8List? tail,
    required int length,
  }) {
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

  /// True when the file has an ID3v2 or ID3v1 tag.
  bool get hasTags => id3v2 != null || id3v1 != null;

  /// The tags as shown to the user: `ID3v2.3`, `ID3v2.4 + ID3v1`, `ID3v1`,
  /// empty when none.
  String get formatLabel => [
    if (id3v2 != null) 'ID3v2.${id3v2!.version}',
    if (id3v2 == null && id3v2Error != null) 'ID3v2 (unreadable)',
    if (id3v1 != null) 'ID3v1',
  ].join(' + ');

  /// The value of [field]: from the ID3v2 tag, else the ID3v1 tag.
  String? getField(AudioTagField field) =>
      id3v2?.getField(field) ?? id3v1?.getField(field);

  /// The picture players show (see [Id3Tag.frontCover]).
  Id3PictureFrame? get frontCover => id3v2?.frontCover;

  /// A tag to change and write back: a copy of the ID3v2 tag, or a new
  /// ID3v2.3 tag holding the fields of the ID3v1 tag.
  Id3Tag toEditableTag() {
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

/// The bytes of the MP3 file [bytes] with [tag] as its ID3v2 tag, the audio
/// unchanged. An ID3v1 tag at the end gets the fields of [tag] when
/// [updateId3v1] is true (none is added).
Uint8List audioFileBytesWithTag(
  Uint8List bytes,
  Id3Tag tag, {
  int padding = id3DefaultPadding,
  bool updateId3v1 = true,
}) {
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

/// Reads the tags of the MP3 [file], only its tags (the start and the last
/// 128 bytes), not the audio.
Future<AudioFileTags> audioFileReadTags(File file) async {
  var length = (await file.stat()).size;
  var head = await _readRange(file, 0, min(Id3Tag.headerSize, length));
  var size = Id3Tag.sizeOf(head);
  if (size != null) {
    head = await _readRange(file, 0, min(size, length));
  }
  Uint8List? tail;
  if (length - (size ?? 0) >= Id3v1Tag.size) {
    tail = await _readRange(file, length - Id3v1Tag.size, length);
  }
  return AudioFileTags.decodeParts(head: head, tail: tail, length: length);
}

/// Writes [tag] as the ID3v2 tag of the MP3 [file] (see
/// [audioFileBytesWithTag]) and answers its new tags.
///
/// The new file is written next to it (`<name>.tagging`) then renamed over
/// it: a failure leaves the file as it was.
Future<AudioFileTags> audioFileWriteTag(
  File file,
  Id3Tag tag, {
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
