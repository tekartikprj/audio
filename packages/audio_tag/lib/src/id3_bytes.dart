import 'dart:convert';
import 'dart:typed_data';

/// Reads a syncsafe integer (4 bytes of 7 bits, ID3v2) at [offset].
int id3ReadSyncsafe(List<int> bytes, int offset) =>
    (bytes[offset] & 0x7f) << 21 |
    (bytes[offset + 1] & 0x7f) << 14 |
    (bytes[offset + 2] & 0x7f) << 7 |
    (bytes[offset + 3] & 0x7f);

/// Writes [value] as a syncsafe integer (4 bytes of 7 bits).
void id3WriteSyncsafe(BytesBuilder builder, int value) {
  if (value < 0 || value >= 1 << 28) {
    throw ArgumentError.value(value, 'value', 'not a 28 bit syncsafe size');
  }
  builder.add([
    (value >> 21) & 0x7f,
    (value >> 14) & 0x7f,
    (value >> 7) & 0x7f,
    value & 0x7f,
  ]);
}

/// Reads a big endian unsigned integer of 4 bytes at [offset].
int id3ReadUint32(List<int> bytes, int offset) =>
    bytes[offset] << 24 |
    bytes[offset + 1] << 16 |
    bytes[offset + 2] << 8 |
    bytes[offset + 3];

/// Reads a big endian unsigned integer of 3 bytes at [offset].
int id3ReadUint24(List<int> bytes, int offset) =>
    bytes[offset] << 16 | bytes[offset + 1] << 8 | bytes[offset + 2];

/// Writes [value] as a big endian unsigned integer of 4 bytes.
void id3WriteUint32(BytesBuilder builder, int value) {
  builder.add([
    (value >> 24) & 0xff,
    (value >> 16) & 0xff,
    (value >> 8) & 0xff,
    value & 0xff,
  ]);
}

/// Undoes the unsynchronisation of ID3v2: each `FF 00` becomes `FF`.
Uint8List id3Resynchronise(Uint8List data) {
  var out = BytesBuilder(copy: false);
  var start = 0;
  for (var i = 0; i < data.length - 1; i++) {
    if (data[i] == 0xff && data[i + 1] == 0x00) {
      out.add(Uint8List.sublistView(data, start, i + 1));
      start = i + 2;
      i++;
    }
  }
  if (start == 0) {
    return data;
  }
  out.add(Uint8List.sublistView(data, start));
  return out.toBytes();
}

/// True when [bytes] at [offset] hold [ascii].
bool id3BytesMatch(List<int> bytes, int offset, String ascii) {
  if (offset + ascii.length > bytes.length) {
    return false;
  }
  for (var i = 0; i < ascii.length; i++) {
    if (bytes[offset + i] != ascii.codeUnitAt(i)) {
      return false;
    }
  }
  return true;
}

/// Reads [length] bytes at [offset] as ASCII.
String id3ReadAscii(List<int> bytes, int offset, int length) =>
    ascii.decode(bytes.sublist(offset, offset + length), allowInvalid: true);
