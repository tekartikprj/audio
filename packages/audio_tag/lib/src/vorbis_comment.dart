import 'dart:convert';
import 'dart:typed_data';

import 'audio_tag.dart';
import 'audio_tag_field.dart';
import 'audio_tag_image.dart';

/// The vendor written in a new Vorbis comment (an existing one keeps the
/// vendor of the encoder).
const vorbisCommentDefaultVendor = 'tekartik_audio_tag';

/// The name of the comment holding a picture in an Ogg file: a FLAC
/// `PICTURE` block in base64.
const vorbisCommentPictureName = 'METADATA_BLOCK_PICTURE';

/// One comment of a Vorbis comment: a [name] (ASCII, case ignored when
/// read) and a [value].
typedef VorbisComment = ({String name, String value});

/// A Vorbis comment read ended early (a file read in part reads more).
class AudioTagTruncatedException extends AudioTagException {
  /// A truncated [message].
  AudioTagTruncatedException(super.message);
}

/// The names of the comments of each field, the one written first; the
/// other ones are read when the first is absent (written by other taggers).
const _fieldNames = <AudioTagField, List<String>>{
  AudioTagField.title: ['TITLE'],
  AudioTagField.artist: ['ARTIST'],
  AudioTagField.albumArtist: ['ALBUMARTIST', 'ALBUM ARTIST', 'ALBUM_ARTIST'],
  AudioTagField.album: ['ALBUM'],
  AudioTagField.track: ['TRACKNUMBER'],
  AudioTagField.disc: ['DISCNUMBER'],
  AudioTagField.year: ['DATE', 'YEAR'],
  AudioTagField.genre: ['GENRE'],
  AudioTagField.comment: ['COMMENT', 'DESCRIPTION'],
  AudioTagField.composer: ['COMPOSER'],
  AudioTagField.bpm: ['BPM'],
  AudioTagField.copyright: ['COPYRIGHT'],
  AudioTagField.url: ['WEBSITE', 'URL'],
  AudioTagField.lyrics: ['LYRICS', 'UNSYNCEDLYRICS'],
};

const _trackTotalNames = ['TRACKTOTAL', 'TOTALTRACKS'];
const _discTotalNames = ['DISCTOTAL', 'TOTALDISCS'];

/// The names that are not custom values (upper case).
final _knownNames = <String>{
  for (var names in _fieldNames.values) ...names,
  ..._trackTotalNames,
  ..._discTotalNames,
  vorbisCommentPictureName,
};

/// True when [name] can name a comment: printable ASCII but `=`, not empty.
bool _isValidName(String name) =>
    name.isNotEmpty &&
    name.codeUnits.every(
      (unit) => unit >= 0x20 && unit <= 0x7d && unit != 0x3d,
    );

/// The tag of a FLAC or Ogg file: a Vorbis comment (a [vendor] and a list
/// of `NAME=value` [comments]) and its [pictures] (FLAC `PICTURE` blocks,
/// `METADATA_BLOCK_PICTURE` comments in Ogg).
///
/// A name may be repeated (two `ARTIST` comments): [getField] joins the
/// values with `; `, and [setField] leaves them as they are when the value
/// does not change. The track and disc totals (`TRACKTOTAL`, `DISCTOTAL`)
/// are read and written with their number, `3/12`.
class VorbisCommentTag implements AudioTag {
  /// The encoder that wrote the stream, kept as read.
  String vendor;

  /// The comments, in file order, their names as read.
  final List<VorbisComment> comments;

  /// The pictures, in file order.
  final List<AudioTagPicture> pictures;

  /// A tag of [comments] and [pictures].
  VorbisCommentTag({
    this.vendor = vorbisCommentDefaultVendor,
    List<VorbisComment>? comments,
    List<AudioTagPicture>? pictures,
  }) : comments = comments ?? <VorbisComment>[],
       pictures = pictures ?? <AudioTagPicture>[];

  /// Decodes the Vorbis comment of [bytes] at [offset] (after the packet
  /// type of an Ogg header): the tag and the offset after its last comment.
  ///
  /// With [picturesInComments] (Ogg), the `METADATA_BLOCK_PICTURE` comments
  /// become [pictures]. A comment without `=` is skipped. Throws an
  /// [AudioTagException] when [bytes] end before the last comment.
  static ({VorbisCommentTag tag, int end}) decodeAt(
    Uint8List bytes, {
    int offset = 0,
    bool picturesInComments = false,
  }) {
    var data = ByteData.sublistView(bytes);
    int uint32() {
      if (offset + 4 > bytes.length) {
        throw AudioTagTruncatedException('Vorbis comment truncated');
      }
      var value = data.getUint32(offset, Endian.little);
      offset += 4;
      return value;
    }

    String text(int length) {
      if (offset + length > bytes.length) {
        throw AudioTagTruncatedException('Vorbis comment truncated');
      }
      var value = utf8.decode(
        Uint8List.sublistView(bytes, offset, offset + length),
        allowMalformed: true,
      );
      offset += length;
      return value;
    }

    var vendor = text(uint32());
    var count = uint32();
    var comments = <VorbisComment>[];
    var pictures = <AudioTagPicture>[];
    for (var i = 0; i < count; i++) {
      var entry = text(uint32());
      var index = entry.indexOf('=');
      if (index <= 0) {
        continue;
      }
      var comment = (
        name: entry.substring(0, index),
        value: entry.substring(index + 1),
      );
      if (picturesInComments &&
          comment.name.toUpperCase() == vorbisCommentPictureName) {
        var picture = _tryDecodePicture(comment.value);
        if (picture != null) {
          pictures.add(picture);
          continue;
        }
      }
      comments.add(comment);
    }
    return (
      tag: VorbisCommentTag(
        vendor: vendor,
        comments: comments,
        pictures: pictures,
      ),
      end: offset,
    );
  }

  static AudioTagPicture? _tryDecodePicture(String base64Value) {
    try {
      return flacPictureDecode(base64Decode(base64Value.trim()));
    } on FormatException {
      return null;
    } on AudioTagException {
      return null;
    }
  }

  /// The Vorbis comment: vendor, then the comments; with
  /// [picturesAsComments] (Ogg), the [pictures] follow as
  /// `METADATA_BLOCK_PICTURE` comments.
  Uint8List encode({bool picturesAsComments = false}) {
    var entries = <List<int>>[
      for (var comment in comments)
        utf8.encode('${comment.name}=${comment.value}'),
      if (picturesAsComments)
        for (var picture in pictures)
          utf8.encode(
            '$vorbisCommentPictureName='
            '${base64Encode(flacPictureEncode(picture))}',
          ),
    ];
    var builder = BytesBuilder(copy: false);
    void uint32(int value) {
      builder.add(
        (ByteData(4)..setUint32(0, value, Endian.little)).buffer.asUint8List(),
      );
    }

    var vendorBytes = utf8.encode(vendor);
    uint32(vendorBytes.length);
    builder.add(vendorBytes);
    uint32(entries.length);
    for (var entry in entries) {
      uint32(entry.length);
      builder.add(entry);
    }
    return builder.takeBytes();
  }

  /// The values of the comments named [name] (case ignored), empty ones
  /// left out.
  List<String> getValues(String name) {
    var upper = name.toUpperCase();
    return [
      for (var comment in comments)
        if (comment.name.toUpperCase() == upper && comment.value.isNotEmpty)
          comment.value,
    ];
  }

  /// The values of the first of [names] that has some.
  List<String> _valuesOf(List<String> names) {
    for (var name in names) {
      var values = getValues(name);
      if (values.isNotEmpty) {
        return values;
      }
    }
    return const [];
  }

  /// Replaces the comments of [names] by one comment `names.first=value`
  /// where the first of them was (else at the end); a null [value] removes
  /// them.
  void _set(List<String> names, String? value) {
    var upper = {for (var name in names) name.toUpperCase()};
    bool matches(VorbisComment comment) =>
        upper.contains(comment.name.toUpperCase());
    var index = comments.indexWhere(matches);
    comments.removeWhere(matches);
    if (value != null) {
      comments.insert(index < 0 ? comments.length : index, (
        name: names.first,
        value: value,
      ));
    }
  }

  static String? _clean(String? value) =>
      (value == null || value.trim().isEmpty) ? null : value;

  @override
  String? getField(AudioTagField field) {
    var names = _fieldNames[field]!;
    switch (field) {
      case AudioTagField.track:
      case AudioTagField.disc:
        var number = _valuesOf(names).firstOrNull;
        if (number == null || number.contains('/')) {
          return number;
        }
        var total = _valuesOf(
          field == AudioTagField.track ? _trackTotalNames : _discTotalNames,
        ).firstOrNull;
        return total == null ? number : '$number/$total';
      default:
        var values = _valuesOf(names);
        return values.isEmpty ? null : values.join('; ');
    }
  }

  @override
  void setField(AudioTagField field, String? value) {
    value = _clean(value);
    if (value == getField(field)) {
      // Repeated values and the names of other taggers kept.
      return;
    }
    var names = _fieldNames[field]!;
    switch (field) {
      case AudioTagField.track:
      case AudioTagField.disc:
        var number = value;
        String? total;
        var slash = value?.indexOf('/') ?? -1;
        if (slash >= 0) {
          number = _clean(value!.substring(0, slash).trim());
          total = _clean(value.substring(slash + 1).trim());
        }
        _set(names, number?.trim());
        _set(
          field == AudioTagField.track ? _trackTotalNames : _discTotalNames,
          total,
        );
      default:
        _set(names, value);
    }
  }

  @override
  List<AudioTagCustomValue> get customValues => [
    for (var comment in comments)
      if (!_knownNames.contains(comment.name.toUpperCase()))
        (name: comment.name, value: comment.value),
  ];

  @override
  String? getCustomValue(String name) => getValues(name).firstOrNull;

  /// Sets the comments named [name] (case ignored) to [value], written with
  /// the [name] given (printable ASCII but `=`); a null or blank [value]
  /// removes them.
  @override
  void setCustomValue(String name, String? value) {
    if (!_isValidName(name)) {
      throw ArgumentError.value(name, 'name', 'not a Vorbis comment name');
    }
    _set([name], _clean(value));
  }

  @override
  AudioTagPicture? get frontCover {
    for (var picture in pictures) {
      if (picture.pictureType == 3) {
        return picture;
      }
    }
    return pictures.firstOrNull;
  }

  @override
  void setFrontCover(AudioTagPicture? picture) {
    var current = frontCover;
    var index = current == null ? -1 : pictures.indexOf(current);
    if (index < 0) {
      if (picture != null) {
        pictures.add(picture);
      }
    } else if (picture == null) {
      pictures.removeAt(index);
    } else {
      pictures[index] = picture;
    }
  }

  @override
  VorbisCommentTag copy() => VorbisCommentTag(
    vendor: vendor,
    comments: [...comments],
    pictures: [...pictures],
  );

  @override
  String toString() =>
      'VorbisComment($vendor, ${comments.length} comments, '
      '${pictures.length} pictures)';
}

/// The FLAC `PICTURE` block of [picture] (also the content of an Ogg
/// `METADATA_BLOCK_PICTURE` comment): type, MIME type, description, size
/// (read from a PNG or JPEG header, zeros otherwise), data.
Uint8List flacPictureEncode(AudioTagPicture picture) {
  var mimeType = ascii.encode(picture.mimeType);
  var description = utf8.encode(picture.description);
  var size = audioTagImageSize(picture.data);
  var builder = BytesBuilder(copy: false);
  void uint32(int value) {
    builder.add((ByteData(4)..setUint32(0, value)).buffer.asUint8List());
  }

  uint32(picture.pictureType);
  uint32(mimeType.length);
  builder.add(mimeType);
  uint32(description.length);
  builder.add(description);
  uint32(size?.width ?? 0);
  uint32(size?.height ?? 0);
  uint32(size?.depth ?? 0);
  // The number of colors, for indexed images only.
  uint32(0);
  uint32(picture.data.length);
  builder.add(picture.data);
  return builder.takeBytes();
}

/// The picture of the FLAC `PICTURE` block [bytes]. Throws an
/// [AudioTagException] when it ends early.
AudioTagPicture flacPictureDecode(Uint8List bytes) {
  var data = ByteData.sublistView(bytes);
  var offset = 0;
  int uint32() {
    if (offset + 4 > bytes.length) {
      throw AudioTagException('FLAC picture truncated');
    }
    var value = data.getUint32(offset);
    offset += 4;
    return value;
  }

  Uint8List take(int length) {
    if (offset + length > bytes.length) {
      throw AudioTagException('FLAC picture truncated');
    }
    var value = Uint8List.sublistView(bytes, offset, offset + length);
    offset += length;
    return value;
  }

  var pictureType = uint32();
  var mimeType = latin1.decode(take(uint32()));
  var description = utf8.decode(take(uint32()), allowMalformed: true);
  // Width, height, depth, colors.
  take(16);
  var image = Uint8List.fromList(take(uint32()));
  return AudioTagPicture(
    mimeType: mimeType,
    pictureType: pictureType,
    description: description,
    data: image,
  );
}
