import 'dart:typed_data';

import 'audio_tag.dart';
import 'audio_tag_field.dart';
import 'id3_bytes.dart';
import 'id3_frame.dart';
import 'id3_text.dart';

/// The padding written after the frames by default: room for the next edit.
const id3DefaultPadding = 1024;

/// A tag that cannot be read (an unknown version, a compressed ID3v2.2
/// tag).
class Id3Exception extends AudioTagException {
  /// An exception explained by [message].
  Id3Exception(super.message);

  @override
  String toString() => 'Id3Exception: $message';
}

/// The ID3v2.3 ids of the text frames of ID3v2.2 (and the comment, lyrics
/// and picture frames), used to convert a 2.2 tag when it is read.
const _v22Ids = <String, String>{
  'TT1': 'TIT1',
  'TT2': 'TIT2',
  'TT3': 'TIT3',
  'TP1': 'TPE1',
  'TP2': 'TPE2',
  'TP3': 'TPE3',
  'TP4': 'TPE4',
  'TCM': 'TCOM',
  'TXT': 'TEXT',
  'TLA': 'TLAN',
  'TCO': 'TCON',
  'TAL': 'TALB',
  'TPA': 'TPOS',
  'TRK': 'TRCK',
  'TRC': 'TSRC',
  'TYE': 'TYER',
  'TDA': 'TDAT',
  'TIM': 'TIME',
  'TRD': 'TRDA',
  'TMT': 'TMED',
  'TFT': 'TFLT',
  'TBP': 'TBPM',
  'TCR': 'TCOP',
  'TPB': 'TPUB',
  'TEN': 'TENC',
  'TSS': 'TSSE',
  'TOF': 'TOFN',
  'TLE': 'TLEN',
  'TSI': 'TSIZ',
  'TDY': 'TDLY',
  'TKE': 'TKEY',
  'TOT': 'TOAL',
  'TOA': 'TOPE',
  'TOL': 'TOLY',
  'TOR': 'TORY',
  'TXX': 'TXXX',
  'COM': 'COMM',
  'ULT': 'USLT',
  'PIC': 'APIC',
  'WAF': 'WOAF',
  'WAR': 'WOAR',
  'WAS': 'WOAS',
  'WCM': 'WCOM',
  'WCP': 'WCOP',
  'WPB': 'WPUB',
  'WXX': 'WXXX',
};

const _fieldIds = <AudioTagField, String>{
  AudioTagField.title: 'TIT2',
  AudioTagField.artist: 'TPE1',
  AudioTagField.albumArtist: 'TPE2',
  AudioTagField.album: 'TALB',
  AudioTagField.track: 'TRCK',
  AudioTagField.disc: 'TPOS',
  AudioTagField.genre: 'TCON',
  AudioTagField.composer: 'TCOM',
  AudioTagField.bpm: 'TBPM',
  AudioTagField.copyright: 'TCOP',
};

bool _isFrameIdChar(int c) =>
    (c >= 0x41 && c <= 0x5a) || (c >= 0x30 && c <= 0x39);

bool _isFrameId(List<int> bytes, int offset, int length) {
  if (offset + length > bytes.length) {
    return false;
  }
  for (var i = 0; i < length; i++) {
    if (!_isFrameIdChar(bytes[offset + i])) {
      return false;
    }
  }
  return true;
}

/// An ID3v2 tag: a list of frames, at the start of an MP3 file.
///
/// Read with [Id3Tag.decode], changed through [getField] / [setField] (or
/// [frames] directly), written with [encode]. A tag read keeps its version
/// (2.3 or 2.4; a 2.2 tag is written as 2.3) and the frames this package does
/// not understand.
class Id3Tag implements AudioTag {
  /// The size of the tag header (and of the footer of an ID3v2.4 tag).
  static const headerSize = 10;

  /// The major version: 3 (ID3v2.3, the most widely read) or 4; 2 for a
  /// tag read from an ID3v2.2 tag, written as 2.3.
  int version;

  /// The frames, in file order.
  final List<Id3Frame> frames;

  /// A tag of [version] (2.3 by default) holding [frames].
  Id3Tag({this.version = 3, List<Id3Frame>? frames})
    : frames = frames ?? <Id3Frame>[];

  /// A copy whose frame list can change without changing this one.
  @override
  Id3Tag copy() => Id3Tag(version: version, frames: [...frames]);

  /// The whole size of the tag at the start of [header] (its first 10 bytes
  /// at least): header, frames, padding and footer. Null when [header] does
  /// not start with an ID3v2 tag.
  static int? sizeOf(List<int> header) {
    if (header.length < headerSize || !id3BytesMatch(header, 0, 'ID3')) {
      return null;
    }
    var major = header[3];
    if (major == 0xff || header[4] == 0xff) {
      return null;
    }
    for (var i = 6; i < 10; i++) {
      if (header[i] >= 0x80) {
        return null;
      }
    }
    var size = headerSize + id3ReadSyncsafe(header, 6);
    if (major == 4 && header[5] & 0x10 != 0) {
      size += headerSize;
    }
    return size;
  }

  /// Reads the tag at the start of [bytes] (the tag at least, a whole file
  /// works). Null when [bytes] does not start with an ID3v2 tag; throws an
  /// [Id3Exception] when the tag cannot be read.
  static Id3Tag? decode(Uint8List bytes) {
    var size = sizeOf(bytes);
    if (size == null) {
      return null;
    }
    var version = bytes[3];
    if (version < 2 || version > 4) {
      throw Id3Exception('unsupported version 2.$version');
    }
    var flags = bytes[5];
    var end = headerSize + id3ReadSyncsafe(bytes, 6);
    if (end > bytes.length) {
      end = bytes.length;
    }
    var body = Uint8List.sublistView(bytes, headerSize, end);
    var unsync = flags & 0x80 != 0;
    if (version < 4 && unsync) {
      body = id3Resynchronise(body);
    }
    var pos = 0;
    if (flags & 0x40 != 0) {
      if (version == 2) {
        throw Id3Exception('compressed ID3v2.2 tag');
      }
      if (body.length < 4) {
        return Id3Tag(version: version);
      }
      pos = version == 3
          ? 4 + id3ReadUint32(body, 0)
          : id3ReadSyncsafe(body, 0);
    }
    var tag = Id3Tag(version: version);
    var idLength = version == 2 ? 3 : 4;
    var frameHeaderSize = version == 2 ? 6 : 10;
    var plainSizes = version == 4 && _v4PlainSizes(body, pos);
    while (pos + frameHeaderSize <= body.length) {
      if (!_isFrameId(body, pos, idLength)) {
        // Padding (zeros) or garbage: the end of the frames.
        break;
      }
      var id = id3ReadAscii(body, pos, idLength);
      int frameSize;
      var statusFlags = 0;
      var formatFlags = 0;
      if (version == 2) {
        frameSize = id3ReadUint24(body, pos + 3);
      } else {
        frameSize = version == 3
            ? id3ReadUint32(body, pos + 4)
            : (plainSizes
                  ? id3ReadUint32(body, pos + 4)
                  : id3ReadSyncsafe(body, pos + 4));
        statusFlags = body[pos + 8];
        formatFlags = body[pos + 9];
      }
      var dataStart = pos + frameHeaderSize;
      var dataEnd = dataStart + frameSize;
      if (dataEnd > body.length) {
        break;
      }
      var data = Uint8List.sublistView(body, dataStart, dataEnd);
      pos = dataEnd;
      var frame = _decodeFrame(
        version: version,
        id: id,
        statusFlags: statusFlags,
        formatFlags: formatFlags,
        tagUnsync: unsync,
        data: data,
      );
      if (frame != null) {
        tag.frames.add(frame);
      }
    }
    return tag;
  }

  /// True when the frame sizes of the ID3v2.4 tag [body] (frames from
  /// [start]) are plain integers: some writers (old iTunes) wrote them so
  /// instead of syncsafe. Both readings walk the frames, the one reading
  /// more whole frames (then ending cleanly) wins, syncsafe on a tie.
  static bool _v4PlainSizes(Uint8List body, int start) {
    ({int count, bool clean}) walk(bool plain) {
      var pos = start;
      var count = 0;
      while (true) {
        if (pos == body.length) {
          return (count: count, clean: true);
        }
        if (pos < body.length && body[pos] == 0) {
          // Padding: zeros up to the end.
          var padding = true;
          for (var i = pos; i < body.length; i++) {
            if (body[i] != 0) {
              padding = false;
              break;
            }
          }
          return (count: count, clean: padding);
        }
        if (pos + 10 > body.length || !_isFrameId(body, pos, 4)) {
          return (count: count, clean: false);
        }
        var size = plain
            ? id3ReadUint32(body, pos + 4)
            : id3ReadSyncsafe(body, pos + 4);
        if (pos + 10 + size > body.length) {
          return (count: count, clean: false);
        }
        count++;
        pos += 10 + size;
      }
    }

    var syncsafe = walk(false);
    if (syncsafe.clean) {
      return false;
    }
    var plain = walk(true);
    return plain.count > syncsafe.count ||
        (plain.count == syncsafe.count && plain.clean);
  }

  static Id3Frame? _decodeFrame({
    required int version,
    required String id,
    required int statusFlags,
    required int formatFlags,
    required bool tagUnsync,
    required Uint8List data,
  }) {
    var opaque = false;
    if (version == 4) {
      if (formatFlags & 0x02 != 0 || tagUnsync) {
        data = id3Resynchronise(data);
        formatFlags &= ~0x02;
      }
      // Grouping, compression, encryption.
      opaque = formatFlags & 0x4c != 0;
      if (!opaque && formatFlags & 0x01 != 0) {
        if (data.length < 4) {
          return null;
        }
        data = Uint8List.sublistView(data, 4);
        formatFlags &= ~0x01;
      }
    } else if (version == 3) {
      // Compression, encryption, grouping.
      opaque = formatFlags & 0xe0 != 0;
    }
    var frameId = version == 2 ? (_v22Ids[id] ?? id) : id;
    if (!opaque) {
      try {
        var frame = _decodeKnownFrame(version, frameId, data);
        if (frame != null) {
          return frame;
        }
      } catch (_) {
        // Malformed: kept as is.
      }
    }
    return Id3UnknownFrame(
      frameId,
      version: version,
      statusFlags: statusFlags,
      formatFlags: formatFlags,
      data: Uint8List.fromList(data),
    );
  }

  static Id3Frame? _decodeKnownFrame(int version, String id, Uint8List data) {
    if (id.length != 4 || data.isEmpty) {
      return null;
    }
    if (id.startsWith('W') && id != 'WXXX') {
      return Id3UrlFrame(
        id,
        id3ReadTerminated(data, 0, id3EncodingLatin1).text,
      );
    }
    var encoding = data[0];
    if (encoding > 3) {
      return null;
    }
    if (id == 'TXXX') {
      var description = id3ReadTerminated(data, 1, encoding);
      var values = id3DecodeTextValues(data, description.next, encoding);
      return Id3UserTextFrame(
        description: description.text,
        value: values.join('/'),
      );
    }
    if (id.startsWith('T')) {
      return Id3TextFrame(id, id3DecodeTextValues(data, 1, encoding));
    }
    if (id == 'WXXX') {
      var description = id3ReadTerminated(data, 1, encoding);
      return Id3UserUrlFrame(
        description: description.text,
        url: id3ReadTerminated(data, description.next, id3EncodingLatin1).text,
      );
    }
    if (id == 'COMM' || id == 'USLT') {
      if (data.length < 4) {
        return null;
      }
      var language = id3ReadAscii(data, 1, 3);
      var description = id3ReadTerminated(data, 4, encoding);
      var text = id3ReadTerminated(data, description.next, encoding);
      return Id3CommentFrame(
        id: id,
        language: language,
        description: description.text,
        text: text.text,
      );
    }
    if (id == 'APIC') {
      String mimeType;
      int offset;
      if (version == 2) {
        // PIC: a 3 letter image format instead of a MIME type.
        var format = id3ReadAscii(data, 1, 3).toUpperCase();
        mimeType = switch (format) {
          'JPG' => 'image/jpeg',
          'PNG' => 'image/png',
          _ => 'image/${format.toLowerCase()}',
        };
        offset = 4;
      } else {
        var mime = id3ReadTerminated(data, 1, id3EncodingLatin1);
        mimeType = mime.text;
        offset = mime.next;
      }
      var pictureType = data[offset];
      var description = id3ReadTerminated(data, offset + 1, encoding);
      return Id3PictureFrame(
        mimeType: mimeType,
        pictureType: pictureType,
        description: description.text,
        data: Uint8List.fromList(Uint8List.sublistView(data, description.next)),
      );
    }
    return null;
  }

  /// The version [encode] writes: 4 for an ID3v2.4 tag, 3 otherwise.
  int get writeVersion => version == 4 ? 4 : 3;

  /// Writes the tag: header, frames and [padding] zeros (room for a later
  /// edit in place). An ID3v2.2 tag is written as ID3v2.3, without the
  /// frames it could not convert.
  Uint8List encode({int padding = id3DefaultPadding}) {
    var out = writeVersion;
    var framesBytes = BytesBuilder(copy: false);
    for (var frame in frames) {
      var data = _encodeFrameData(out, frame);
      if (data == null) {
        continue;
      }
      var statusFlags = 0;
      var formatFlags = 0;
      if (frame is Id3UnknownFrame) {
        statusFlags = frame.statusFlags;
        formatFlags = frame.formatFlags;
      }
      framesBytes.add(frame.id.codeUnits);
      if (out == 4) {
        id3WriteSyncsafe(framesBytes, data.length);
      } else {
        id3WriteUint32(framesBytes, data.length);
      }
      framesBytes.add([statusFlags, formatFlags]);
      framesBytes.add(data);
    }
    var size = framesBytes.length + padding;
    var builder = BytesBuilder(copy: false);
    builder.add([0x49, 0x44, 0x33, out, 0, 0]);
    id3WriteSyncsafe(builder, size);
    builder.add(framesBytes.takeBytes());
    if (padding > 0) {
      builder.add(Uint8List(padding));
    }
    return builder.takeBytes();
  }

  static List<int>? _encodeFrameData(int version, Id3Frame frame) {
    if (frame is Id3UnknownFrame) {
      if (frame.version != version ||
          frame.id.length != 4 ||
          frame.discardOnTagChange) {
        return null;
      }
      return frame.data;
    }
    if (frame is Id3TextFrame) {
      if (frame.values.isEmpty) {
        return null;
      }
      var values = version == 4 ? frame.values : [frame.text];
      var encoding = id3ChooseEncoding(version, values);
      var data = <int>[encoding];
      for (var i = 0; i < values.length; i++) {
        data.addAll(
          id3EncodeText(values[i], encoding, terminate: i < values.length - 1),
        );
      }
      return data;
    }
    if (frame is Id3UserTextFrame) {
      var encoding = id3ChooseEncoding(version, [
        frame.description,
        frame.value,
      ]);
      return [
        encoding,
        ...id3EncodeText(frame.description, encoding, terminate: true),
        ...id3EncodeText(frame.value, encoding),
      ];
    }
    if (frame is Id3UrlFrame) {
      return id3EncodeLatin1(frame.url);
    }
    if (frame is Id3UserUrlFrame) {
      var encoding = id3ChooseEncoding(version, [frame.description]);
      return [
        encoding,
        ...id3EncodeText(frame.description, encoding, terminate: true),
        ...id3EncodeLatin1(frame.url),
      ];
    }
    if (frame is Id3CommentFrame) {
      var encoding = id3ChooseEncoding(version, [
        frame.description,
        frame.text,
      ]);
      var language = '${frame.language}XXX'.substring(0, 3);
      return [
        encoding,
        ...id3EncodeLatin1(language),
        ...id3EncodeText(frame.description, encoding, terminate: true),
        ...id3EncodeText(frame.text, encoding),
      ];
    }
    if (frame is Id3PictureFrame) {
      var encoding = id3ChooseEncoding(version, [frame.description]);
      return [
        encoding,
        ...id3EncodeLatin1(frame.mimeType),
        0,
        frame.pictureType & 0xff,
        ...id3EncodeText(frame.description, encoding, terminate: true),
        ...frame.data,
      ];
    }
    return null;
  }

  /// The first text frame of [id], if any.
  Id3TextFrame? textFrame(String id) {
    for (var frame in frames) {
      if (frame is Id3TextFrame && frame.id == id) {
        return frame;
      }
    }
    return null;
  }

  /// The text of the first text frame of [id], null when absent or empty.
  String? getText(String id) {
    var text = textFrame(id)?.text;
    return (text == null || text.isEmpty) ? null : text;
  }

  /// Sets the text of the frames of [id] (one frame, where the first one
  /// was); a null or blank [text] removes them.
  void setText(String id, String? text) {
    _replace(
      (frame) => frame is Id3TextFrame && frame.id == id,
      (text == null || text.trim().isEmpty)
          ? null
          : Id3TextFrame.text(id, text),
    );
  }

  /// Replaces the frames matching [test] by [frame] (at the place of the
  /// first one, or at the end), removes them when [frame] is null.
  void _replace(bool Function(Id3Frame frame) test, Id3Frame? frame) {
    var index = frames.indexWhere(test);
    frames.removeWhere(test);
    if (frame != null) {
      if (index < 0 || index > frames.length) {
        frames.add(frame);
      } else {
        frames.insert(index, frame);
      }
    }
  }

  /// The main comment: the first `COMM` frame without description.
  Id3CommentFrame? get comment {
    for (var frame in frames) {
      if (frame is Id3CommentFrame &&
          frame.id == 'COMM' &&
          frame.description.isEmpty) {
        return frame;
      }
    }
    return null;
  }

  bool _isMainComment(Id3Frame frame) =>
      frame is Id3CommentFrame &&
      frame.id == 'COMM' &&
      frame.description.isEmpty;

  // The comment as ffmpeg writes it.
  bool _isUserComment(Id3Frame frame) =>
      frame is Id3UserTextFrame && frame.description.toLowerCase() == 'comment';

  /// The value of [field] as text, null when absent or empty.
  @override
  String? getField(AudioTagField field) {
    switch (field) {
      case AudioTagField.year:
        return version == 4
            ? getText('TDRC') ?? getText('TYER')
            : getText('TYER') ?? getText('TDRC');
      case AudioTagField.genre:
        var frame = textFrame('TCON');
        if (frame == null) {
          return null;
        }
        var genre = id3GenreOfValues(frame.values);
        return genre.isEmpty ? null : genre;
      case AudioTagField.comment:
        var text = comment?.text;
        if (text != null && text.isNotEmpty) {
          return text;
        }
        for (var frame in frames) {
          if (_isUserComment(frame) &&
              frame is Id3UserTextFrame &&
              frame.value.isNotEmpty) {
            return frame.value;
          }
        }
        return null;
      case AudioTagField.url:
        var url = switch (_urlFrame) {
          Id3UserUrlFrame frame => frame.url,
          Id3UrlFrame frame => frame.url,
          _ => null,
        };
        return (url == null || url.isEmpty) ? null : url;
      case AudioTagField.lyrics:
        var text = lyrics?.text;
        return (text == null || text.trim().isEmpty) ? null : text;
      default:
        return getText(_fieldIds[field]!);
    }
  }

  /// Sets [field] to [value]; a null or blank [value] removes it.
  ///
  /// The year goes to `TDRC` in an ID3v2.4 tag, `TYER` (4 digits) otherwise;
  /// the comment (a `COMM` frame) keeps the language of the comment it
  /// replaces and replaces a `TXXX` `comment` frame (written by ffmpeg).
  @override
  void setField(AudioTagField field, String? value) {
    switch (field) {
      case AudioTagField.year:
        if (writeVersion == 4) {
          setText('TDRC', value);
          setText('TYER', null);
        } else {
          var year = value;
          if (value != null) {
            var match = RegExp(r'^\s*(\d{4})').firstMatch(value);
            if (match != null) {
              year = match.group(1);
            }
          }
          setText('TYER', year);
          setText('TDRC', null);
        }
      case AudioTagField.comment:
        var language = comment?.language ?? 'eng';
        _replace(
          (frame) => _isMainComment(frame) || _isUserComment(frame),
          (value == null || value.trim().isEmpty)
              ? null
              : Id3CommentFrame(language: language, text: value),
        );
      case AudioTagField.url:
        var url = value?.trim() ?? '';
        if (url.isEmpty) {
          frames.removeWhere(
            (frame) => _isMainUserUrl(frame) || _isWoar(frame),
          );
        } else {
          var current = _urlFrame;
          _replace(
            (frame) => identical(frame, current),
            current is Id3UrlFrame
                ? Id3UrlFrame(current.id, url)
                : Id3UserUrlFrame(url: url),
          );
        }
      case AudioTagField.lyrics:
        var current = lyrics;
        _replace(
          (frame) => identical(frame, current),
          (value == null || value.trim().isEmpty)
              ? null
              : Id3CommentFrame(
                  id: 'USLT',
                  language: current?.language ?? 'eng',
                  description: current?.description ?? '',
                  text: value,
                ),
        );
      default:
        setText(_fieldIds[field]!, value);
    }
  }

  bool _isMainUserUrl(Id3Frame frame) =>
      frame is Id3UserUrlFrame && frame.description.isEmpty;

  bool _isWoar(Id3Frame frame) => frame is Id3UrlFrame && frame.id == 'WOAR';

  /// The frame of the url field: the `WXXX` without description, else the
  /// `WOAR`.
  Id3Frame? get _urlFrame =>
      frames.where(_isMainUserUrl).firstOrNull ??
      frames.where(_isWoar).firstOrNull;

  /// The lyrics: the first `USLT` frame without description, else the first
  /// `USLT` frame.
  Id3CommentFrame? get lyrics {
    var all = frames
        .whereType<Id3CommentFrame>()
        .where((frame) => frame.id == 'USLT')
        .toList();
    return all.where((frame) => frame.description.isEmpty).firstOrNull ??
        all.firstOrNull;
  }

  /// The user text frames (`TXXX`), the comment ffmpeg writes (`comment`)
  /// included.
  List<Id3UserTextFrame> get userTexts =>
      frames.whereType<Id3UserTextFrame>().toList();

  /// The value of the first user text frame (`TXXX`) named [description],
  /// null when absent or empty.
  String? getUserText(String description) {
    for (var frame in userTexts) {
      if (frame.description == description) {
        return frame.value.isEmpty ? null : frame.value;
      }
    }
    return null;
  }

  /// Sets the user text frames (`TXXX`) named [description] to [value] (one
  /// frame, where the first one was, else at the end); a null or blank
  /// [value] removes them.
  void setUserText(String description, String? value) {
    _replace(
      (frame) => frame is Id3UserTextFrame && frame.description == description,
      (value == null || value.trim().isEmpty)
          ? null
          : Id3UserTextFrame(description: description, value: value),
    );
  }

  /// The user text frames (`TXXX`) as custom values, the comment ffmpeg
  /// writes (`comment`, the [AudioTagField.comment]) left out.
  @override
  List<AudioTagCustomValue> get customValues => [
    for (var frame in userTexts)
      if (!_isUserComment(frame)) (name: frame.description, value: frame.value),
  ];

  /// The value of the user text frame (`TXXX`) [name] (see [getUserText]).
  @override
  String? getCustomValue(String name) => getUserText(name);

  /// Sets the user text frame (`TXXX`) [name] (see [setUserText]).
  @override
  void setCustomValue(String name, String? value) => setUserText(name, value);

  /// The attached pictures.
  List<Id3PictureFrame> get pictures =>
      frames.whereType<Id3PictureFrame>().toList();

  /// The picture players show: the first front cover, else the first
  /// picture.
  @override
  Id3PictureFrame? get frontCover {
    var pictures = this.pictures;
    for (var picture in pictures) {
      if (picture.pictureType == Id3PictureType.coverFront) {
        return picture;
      }
    }
    return pictures.isEmpty ? null : pictures.first;
  }

  /// Replaces the picture [frontCover] answers by [picture] (added when there
  /// is none); a null [picture] removes it. A picture of another format
  /// becomes an [Id3PictureFrame].
  @override
  void setFrontCover(AudioTagPicture? picture) {
    var current = frontCover;
    _replace(
      (frame) => identical(frame, current),
      picture == null || picture is Id3PictureFrame
          ? picture as Id3PictureFrame?
          : Id3PictureFrame(
              mimeType: picture.mimeType,
              pictureType: picture.pictureType,
              description: picture.description,
              data: picture.data,
            ),
    );
  }
}
