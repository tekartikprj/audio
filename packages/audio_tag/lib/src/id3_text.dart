import 'dart:convert';
import 'dart:typed_data';

/// ISO-8859-1, one byte per character.
const id3EncodingLatin1 = 0;

/// UTF-16 with a byte order mark.
const id3EncodingUtf16 = 1;

/// UTF-16 big endian without a byte order mark (ID3v2.4 only).
const id3EncodingUtf16Be = 2;

/// UTF-8 (ID3v2.4 only).
const id3EncodingUtf8 = 3;

/// The size of the terminator of a string in [encoding].
int id3TerminatorSize(int encoding) =>
    (encoding == id3EncodingUtf16 || encoding == id3EncodingUtf16Be) ? 2 : 1;

/// A string read up to its terminator, and where the next field starts.
class Id3TerminatedText {
  /// The text, without its terminator.
  final String text;

  /// The offset after the terminator (the end of the data when there was
  /// none).
  final int next;

  /// A string and the offset after it.
  Id3TerminatedText(this.text, this.next);
}

/// Reads a string terminated by a null in [encoding] from [offset].
Id3TerminatedText id3ReadTerminated(Uint8List data, int offset, int encoding) {
  var size = id3TerminatorSize(encoding);
  var end = offset;
  if (size == 1) {
    while (end < data.length && data[end] != 0) {
      end++;
    }
  } else {
    while (end + 1 < data.length && !(data[end] == 0 && data[end + 1] == 0)) {
      end += 2;
    }
    if (end + 1 >= data.length) {
      end = data.length;
    }
  }
  var text = id3DecodeText(Uint8List.sublistView(data, offset, end), encoding);
  var next = end + size;
  return Id3TerminatedText(text, next > data.length ? data.length : next);
}

/// Decodes [bytes] in [encoding] (one string, no terminator handling).
String id3DecodeText(Uint8List bytes, int encoding) {
  switch (encoding) {
    case id3EncodingUtf16:
      return _decodeUtf16(bytes, bigEndian: null);
    case id3EncodingUtf16Be:
      return _decodeUtf16(bytes, bigEndian: true);
    case id3EncodingUtf8:
      return utf8.decode(bytes, allowMalformed: true);
    default:
      return latin1.decode(bytes);
  }
}

String _decodeUtf16(Uint8List bytes, {required bool? bigEndian}) {
  var start = 0;
  var be = bigEndian ?? false;
  if (bigEndian == null && bytes.length >= 2) {
    if (bytes[0] == 0xff && bytes[1] == 0xfe) {
      start = 2;
    } else if (bytes[0] == 0xfe && bytes[1] == 0xff) {
      be = true;
      start = 2;
    }
  }
  var units = <int>[];
  for (var i = start; i + 1 < bytes.length; i += 2) {
    units.add(be ? bytes[i] << 8 | bytes[i + 1] : bytes[i + 1] << 8 | bytes[i]);
  }
  return String.fromCharCodes(units);
}

/// Decodes the values of a text frame: strings separated by nulls (ID3v2.4),
/// empty trailing ones dropped.
List<String> id3DecodeTextValues(Uint8List data, int offset, int encoding) {
  var values = <String>[];
  while (offset < data.length) {
    var read = id3ReadTerminated(data, offset, encoding);
    values.add(read.text);
    offset = read.next;
  }
  while (values.isNotEmpty && values.last.isEmpty) {
    values.removeLast();
  }
  return values;
}

/// True when every character of [texts] fits in ISO-8859-1.
bool id3IsLatin1(Iterable<String> texts) {
  for (var text in texts) {
    for (var unit in text.codeUnits) {
      if (unit > 0xff) {
        return false;
      }
    }
  }
  return true;
}

/// The encoding written for [texts] in an ID3v2.[version] tag: ISO-8859-1
/// when it fits (read everywhere), else UTF-16 (2.3) or UTF-8 (2.4).
int id3ChooseEncoding(int version, Iterable<String> texts) {
  if (id3IsLatin1(texts)) {
    return id3EncodingLatin1;
  }
  return version >= 4 ? id3EncodingUtf8 : id3EncodingUtf16;
}

/// Encodes [text] in [encoding], with its terminator when [terminate] is
/// true.
List<int> id3EncodeText(String text, int encoding, {bool terminate = false}) {
  var out = <int>[];
  switch (encoding) {
    case id3EncodingUtf16:
      out.addAll([0xff, 0xfe]);
      for (var unit in text.codeUnits) {
        out.add(unit & 0xff);
        out.add(unit >> 8);
      }
    case id3EncodingUtf16Be:
      for (var unit in text.codeUnits) {
        out.add(unit >> 8);
        out.add(unit & 0xff);
      }
    case id3EncodingUtf8:
      out.addAll(utf8.encode(text));
    default:
      for (var unit in text.codeUnits) {
        out.add(unit > 0xff ? 0x3f : unit);
      }
  }
  if (terminate) {
    out.addAll(List.filled(id3TerminatorSize(encoding), 0));
  }
  return out;
}

/// Encodes [text] in ISO-8859-1, `?` for the characters it lacks.
List<int> id3EncodeLatin1(String text) =>
    id3EncodeText(text, id3EncodingLatin1);
