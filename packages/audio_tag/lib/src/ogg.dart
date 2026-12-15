import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'audio_tag.dart';
import 'vorbis_comment.dart';

const _pageHeaderSize = 27;
const _continuedFlag = 0x01;
const _firstPageFlag = 0x02;

final _vorbisCommentPrefix = Uint8List.fromList([
  0x03,
  ...ascii.encode('vorbis'),
]);
final _opusTagsPrefix = ascii.encode('OpusTags');

/// True when [bytes] start with an Ogg page (`OggS`).
bool oggIsStart(List<int> bytes) =>
    bytes.length >= 4 &&
    bytes[0] == 0x4f && // O
    bytes[1] == 0x67 && // g
    bytes[2] == 0x67 && // g
    bytes[3] == 0x53; // S

bool _startsWith(List<int> bytes, List<int> prefix, [int offset = 0]) {
  if (bytes.length < offset + prefix.length) {
    return false;
  }
  for (var i = 0; i < prefix.length; i++) {
    if (bytes[offset + i] != prefix[i]) {
      return false;
    }
  }
  return true;
}

/// The codec of the identification packet [packet]: Vorbis or Opus; null
/// for another one (FLAC, Speex, Theora...).
AudioFileFormat? _formatOfPacket(List<int> packet) {
  if (_startsWith(packet, [0x01, ...ascii.encode('vorbis')])) {
    return AudioFileFormat.oggVorbis;
  }
  if (_startsWith(packet, ascii.encode('OpusHead'))) {
    return AudioFileFormat.oggOpus;
  }
  return null;
}

/// A page of an Ogg file.
class _OggPage {
  final int offset;
  final int headerType;
  final int serial;
  final int sequence;
  final Uint8List lacing;
  final int dataOffset;
  final int end;

  _OggPage({
    required this.offset,
    required this.headerType,
    required this.serial,
    required this.sequence,
    required this.lacing,
    required this.dataOffset,
    required this.end,
  });
}

_OggPage _readPage(Uint8List bytes, int offset) {
  if (offset + _pageHeaderSize > bytes.length) {
    throw AudioTagTruncatedException('Ogg page truncated');
  }
  if (!oggIsStart(Uint8List.sublistView(bytes, offset, offset + 4)) ||
      bytes[offset + 4] != 0) {
    throw AudioTagException('no Ogg page at $offset');
  }
  var data = ByteData.sublistView(bytes);
  var count = bytes[offset + 26];
  var dataOffset = offset + _pageHeaderSize + count;
  if (dataOffset > bytes.length) {
    throw AudioTagTruncatedException('Ogg page truncated');
  }
  var lacing = Uint8List.sublistView(
    bytes,
    offset + _pageHeaderSize,
    dataOffset,
  );
  var end = dataOffset + lacing.fold<int>(0, (size, value) => size + value);
  if (end > bytes.length) {
    throw AudioTagTruncatedException('Ogg page truncated');
  }
  return _OggPage(
    offset: offset,
    headerType: bytes[offset + 5],
    serial: data.getUint32(offset + 14, Endian.little),
    sequence: data.getUint32(offset + 18, Endian.little),
    lacing: lacing,
    dataOffset: dataOffset,
    end: end,
  );
}

/// The header packets of the first stream of an Ogg file.
class _OggHeaders {
  final AudioFileFormat format;
  final int serial;

  /// The header packets, the identification first.
  final List<Uint8List> packets;

  /// The end of the first page.
  final int firstPageEnd;

  /// True when the first page holds the identification packet only.
  final bool identificationAlone;

  /// The pages after the first one up to the page where the last header
  /// packet ends.
  final int headerPageCount;

  /// The end of the page where the last header packet ends.
  final int headersEnd;

  /// True when that page holds nothing after the last header packet.
  final bool headersEndPage;

  _OggHeaders({
    required this.format,
    required this.serial,
    required this.packets,
    required this.firstPageEnd,
    required this.identificationAlone,
    required this.headerPageCount,
    required this.headersEnd,
    required this.headersEndPage,
  });
}

/// Reads the header packets of the Ogg file [bytes]: the comment (2
/// packets) or all of them ([all]: 3 for Vorbis, with the setup).
_OggHeaders _readHeaders(Uint8List bytes, {required bool all}) {
  var first = _readPage(bytes, 0);
  if (first.headerType & _firstPageFlag == 0) {
    throw AudioTagException('Ogg file without first page');
  }
  var packets = <Uint8List>[];
  var current = BytesBuilder(copy: false);
  AudioFileFormat? format;
  var needed = 2;
  var identificationAlone = false;
  var page = first;
  var pageCount = 0;
  while (true) {
    if (page.serial != first.serial) {
      throw AudioTagException('multiplexed Ogg streams are not supported');
    }
    var offset = page.dataOffset;
    for (var i = 0; i < page.lacing.length; i++) {
      var length = page.lacing[i];
      current.add(Uint8List.sublistView(bytes, offset, offset + length));
      offset += length;
      if (length < 255) {
        packets.add(current.takeBytes());
        if (packets.length == 1) {
          format = _formatOfPacket(packets.first);
          if (format == null) {
            throw AudioTagException('Ogg stream of an unsupported codec');
          }
          if (all && format == AudioFileFormat.oggVorbis) {
            needed = 3;
          }
          identificationAlone = page == first && i == page.lacing.length - 1;
        }
        if (packets.length == needed) {
          return _OggHeaders(
            format: format!,
            serial: first.serial,
            packets: packets,
            firstPageEnd: first.end,
            identificationAlone: identificationAlone,
            headerPageCount: pageCount,
            headersEnd: page.end,
            headersEndPage: i == page.lacing.length - 1,
          );
        }
      }
    }
    page = _readPage(bytes, page.end);
    pageCount++;
  }
}

/// The format of the Ogg file starting with [head] (its first page): Vorbis
/// or Opus; null when another codec or when [head] is too short to tell.
AudioFileFormat? oggFormatOf(Uint8List head) {
  try {
    var first = _readPage(head, 0);
    return _formatOfPacket(
      Uint8List.sublistView(head, first.dataOffset, first.end),
    );
  } on AudioTagException {
    return null;
  }
}

/// The format and the tag of the Ogg Vorbis or Opus file starting with
/// [head] (its comment header, pictures from its `METADATA_BLOCK_PICTURE`
/// comments). Throws an [AudioTagException] for another codec, several
/// streams multiplexed or a [head] ending before the comment.
({AudioFileFormat format, VorbisCommentTag tag}) oggDecodeTag(Uint8List head) {
  var headers = _readHeaders(head, all: false);
  var packet = headers.packets[1];
  var prefix = headers.format == AudioFileFormat.oggVorbis
      ? _vorbisCommentPrefix
      : _opusTagsPrefix;
  if (!_startsWith(packet, prefix)) {
    throw AudioTagException('Ogg comment header expected');
  }
  var tag = VorbisCommentTag.decodeAt(
    packet,
    offset: prefix.length,
    picturesInComments: true,
  ).tag;
  return (format: headers.format, tag: tag);
}

/// The Ogg Vorbis or Opus file [bytes] with [tag] as its comment header
/// (its pictures as `METADATA_BLOCK_PICTURE` comments), the audio packets
/// unchanged.
///
/// The header pages after the first one are written again; when their
/// number changes, the next pages of the stream get new sequence numbers
/// (and checksums). Throws an [AudioTagException] for a layout this does
/// not write: another codec, several streams multiplexed, audio on a header
/// page.
Uint8List oggBytesWithTag(Uint8List bytes, VorbisCommentTag tag) {
  var headers = _readHeaders(bytes, all: true);
  if (!headers.identificationAlone || !headers.headersEndPage) {
    throw AudioTagException('Ogg header pages shared with other packets');
  }
  var old = headers.packets[1];
  var isVorbis = headers.format == AudioFileFormat.oggVorbis;
  var prefix = isVorbis ? _vorbisCommentPrefix : _opusTagsPrefix;
  if (!_startsWith(old, prefix)) {
    throw AudioTagException('Ogg comment header expected');
  }
  var comment = BytesBuilder(copy: false)
    ..add(prefix)
    ..add(tag.encode(picturesAsComments: true));
  if (isVorbis) {
    // The framing bit.
    comment.addByte(1);
  } else {
    // Binary data an Opus encoder may keep after the comments.
    var end = VorbisCommentTag.decodeAt(old, offset: prefix.length).end;
    comment.add(Uint8List.sublistView(old, end));
  }
  var pages = _paginate(
    [comment.takeBytes(), ...headers.packets.skip(2)],
    serial: headers.serial,
    firstSequence: 1,
  );
  var delta = pages.length - headers.headerPageCount;
  var builder = BytesBuilder(copy: false)
    ..add(Uint8List.sublistView(bytes, 0, headers.firstPageEnd));
  pages.forEach(builder.add);
  var offset = headers.headersEnd;
  if (delta == 0) {
    builder.add(Uint8List.sublistView(bytes, offset));
    return builder.takeBytes();
  }
  while (offset < bytes.length) {
    _OggPage page;
    try {
      page = _readPage(bytes, offset);
    } on AudioTagException {
      // A truncated or damaged end stays as it was.
      builder.add(Uint8List.sublistView(bytes, offset));
      break;
    }
    var copy = Uint8List.fromList(
      Uint8List.sublistView(bytes, page.offset, page.end),
    );
    if (page.serial == headers.serial) {
      ByteData.sublistView(
        copy,
      ).setUint32(18, (page.sequence + delta) & 0xffffffff, Endian.little);
      _setCrc(copy);
    }
    builder.add(copy);
    offset = page.end;
  }
  return builder.takeBytes();
}

/// The pages of [packets], each one with 255 segments at most, the first
/// one numbered [firstSequence]; granule position 0 on a page where a
/// packet ends, -1 otherwise (header pages).
List<Uint8List> _paginate(
  List<Uint8List> packets, {
  required int serial,
  required int firstSequence,
}) {
  var segments = <({Uint8List data, bool last})>[];
  for (var packet in packets) {
    var offset = 0;
    while (true) {
      var length = min(255, packet.length - offset);
      segments.add((
        data: Uint8List.sublistView(packet, offset, offset + length),
        last: length < 255,
      ));
      offset += length;
      if (length < 255) {
        break;
      }
    }
  }
  var pages = <Uint8List>[];
  var sequence = firstSequence;
  var continued = false;
  for (var start = 0; start < segments.length; start += 255) {
    var chunk = segments.sublist(start, min(start + 255, segments.length));
    var dataLength = chunk.fold<int>(
      0,
      (size, segment) => size + segment.data.length,
    );
    var page = Uint8List(_pageHeaderSize + chunk.length + dataLength);
    var data = ByteData.sublistView(page);
    page.setAll(0, ascii.encode('OggS'));
    page[5] = continued ? _continuedFlag : 0;
    if (!chunk.any((segment) => segment.last)) {
      page.fillRange(6, 14, 0xff);
    }
    data.setUint32(14, serial, Endian.little);
    data.setUint32(18, sequence++ & 0xffffffff, Endian.little);
    page[26] = chunk.length;
    var offset = _pageHeaderSize;
    for (var segment in chunk) {
      page[offset++] = segment.data.length;
    }
    for (var segment in chunk) {
      page.setAll(offset, segment.data);
      offset += segment.data.length;
    }
    _setCrc(page);
    pages.add(page);
    continued = !chunk.last.last;
  }
  return pages;
}

final _crcTable = List<int>.generate(256, (index) {
  var value = index << 24;
  for (var bit = 0; bit < 8; bit++) {
    value = (value & 0x80000000) != 0
        ? ((value << 1) ^ 0x04c11db7) & 0xffffffff
        : (value << 1) & 0xffffffff;
  }
  return value;
});

/// The Ogg checksum of [bytes]: CRC-32, polynomial 0x04c11db7, not
/// reflected, initial value 0.
int oggCrc(List<int> bytes) {
  var crc = 0;
  for (var byte in bytes) {
    crc = ((crc << 8) & 0xffffffff) ^ _crcTable[((crc >>> 24) ^ byte) & 0xff];
  }
  return crc;
}

/// Writes the checksum of the Ogg [page] in its header.
void _setCrc(Uint8List page) {
  var data = ByteData.sublistView(page)..setUint32(22, 0, Endian.little);
  data.setUint32(22, oggCrc(page), Endian.little);
}
