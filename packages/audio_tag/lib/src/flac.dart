import 'dart:typed_data';

import 'audio_tag.dart';
import 'id3_tag.dart';
import 'vorbis_comment.dart';

const _streamInfoType = 0;
const _paddingType = 1;
const _vorbisCommentType = 4;
const _pictureType = 6;

/// The largest block of a FLAC file (a 24 bit length).
const _maxBlockLength = 0xffffff;

bool _isFlacMarker(List<int> bytes, int offset) =>
    bytes.length >= offset + 4 &&
    bytes[offset] == 0x66 && // f
    bytes[offset + 1] == 0x4c && // L
    bytes[offset + 2] == 0x61 && // a
    bytes[offset + 3] == 0x43; // C

/// The offset of the `fLaC` marker of a FLAC file starting with [head]: 0,
/// or the size of the ID3v2 tag some taggers put first; null when [head] is
/// not the start of a FLAC file.
int? flacMarkerOffset(List<int> head) {
  if (_isFlacMarker(head, 0)) {
    return 0;
  }
  var id3Size = Id3Tag.sizeOf(head);
  if (id3Size != null && _isFlacMarker(head, id3Size)) {
    return id3Size;
  }
  return null;
}

/// A metadata block of a FLAC file.
class _FlacBlock {
  final int type;
  final Uint8List data;

  _FlacBlock(this.type, this.data);
}

/// The metadata blocks of the FLAC file [bytes] whose marker is at
/// [markerOffset], and the offset of its audio frames.
({List<_FlacBlock> blocks, int audioOffset}) _readBlocks(
  Uint8List bytes,
  int markerOffset,
) {
  var offset = markerOffset + 4;
  var blocks = <_FlacBlock>[];
  while (true) {
    if (offset + 4 > bytes.length) {
      throw AudioTagTruncatedException('FLAC metadata truncated');
    }
    var header = bytes[offset];
    var length =
        (bytes[offset + 1] << 16) |
        (bytes[offset + 2] << 8) |
        bytes[offset + 3];
    offset += 4;
    if (offset + length > bytes.length) {
      throw AudioTagTruncatedException('FLAC metadata truncated');
    }
    blocks.add(
      _FlacBlock(
        header & 0x7f,
        Uint8List.sublistView(bytes, offset, offset + length),
      ),
    );
    offset += length;
    if (header & 0x80 != 0) {
      break;
    }
  }
  if (blocks.isEmpty || blocks.first.type != _streamInfoType) {
    throw AudioTagException('FLAC file without STREAMINFO block');
  }
  return (blocks: blocks, audioOffset: offset);
}

/// The tag of the FLAC file starting with [head]: its Vorbis comment block
/// (an empty tag when it has none) and its picture blocks. Throws an
/// [AudioTagException] when [head] is not a FLAC file or ends before the
/// last metadata block.
VorbisCommentTag flacDecodeTag(Uint8List head) {
  var marker = flacMarkerOffset(head);
  if (marker == null) {
    throw AudioTagException('not a FLAC file');
  }
  VorbisCommentTag? tag;
  var pictures = <AudioTagPicture>[];
  for (var block in _readBlocks(head, marker).blocks) {
    if (block.type == _vorbisCommentType && tag == null) {
      tag = VorbisCommentTag.decodeAt(block.data).tag;
    } else if (block.type == _pictureType) {
      pictures.add(flacPictureDecode(block.data));
    }
  }
  tag ??= VorbisCommentTag();
  tag.pictures.addAll(pictures);
  return tag;
}

/// The FLAC file [bytes] with [tag] as its Vorbis comment block and its
/// pictures as picture blocks, the other blocks (stream info, seek table,
/// cue sheet, application) and the audio unchanged.
///
/// When the new blocks fit in the old ones and their padding, the padding
/// shrinks and the audio does not move; otherwise a padding block of
/// [padding] bytes is added after them, room for the next edit.
Uint8List flacBytesWithTag(
  Uint8List bytes,
  VorbisCommentTag tag, {
  int padding = id3DefaultPadding,
}) {
  var marker = flacMarkerOffset(bytes);
  if (marker == null) {
    throw AudioTagException('not a FLAC file');
  }
  var read = _readBlocks(bytes, marker);
  var tagBlocks = [
    _FlacBlock(_vorbisCommentType, tag.encode()),
    for (var picture in tag.pictures)
      _FlacBlock(_pictureType, flacPictureEncode(picture)),
  ];
  // The tag blocks go where the first old one was, else before the padding.
  var blocks = <_FlacBlock>[];
  var placed = false;
  for (var block in read.blocks) {
    switch (block.type) {
      case _vorbisCommentType || _pictureType:
        if (!placed) {
          blocks.addAll(tagBlocks);
          placed = true;
        }
      case _paddingType:
        break;
      default:
        blocks.add(block);
    }
  }
  if (!placed) {
    blocks.addAll(tagBlocks);
  }
  for (var block in blocks) {
    if (block.data.length > _maxBlockLength) {
      throw AudioTagException(
        'FLAC block of ${block.data.length} bytes, 16 MB at most',
      );
    }
  }
  var oldSize = read.audioOffset - marker - 4;
  var newSize = blocks.fold<int>(
    0,
    (size, block) => size + 4 + block.data.length,
  );
  if (newSize != oldSize) {
    var room = oldSize - newSize - 4;
    var paddingLength = room >= 0 ? room : padding;
    blocks.add(_FlacBlock(_paddingType, Uint8List(paddingLength)));
  }
  var builder = BytesBuilder(copy: false);
  builder.add(Uint8List.sublistView(bytes, 0, marker + 4));
  for (var i = 0; i < blocks.length; i++) {
    var block = blocks[i];
    var length = block.data.length;
    builder.add([
      (i == blocks.length - 1 ? 0x80 : 0) | block.type,
      (length >> 16) & 0xff,
      (length >> 8) & 0xff,
      length & 0xff,
    ]);
    builder.add(block.data);
  }
  builder.add(Uint8List.sublistView(bytes, read.audioOffset));
  return builder.takeBytes();
}
