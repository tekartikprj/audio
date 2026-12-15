/// The MIME type of the image file [bytes] from its first bytes: JPEG, PNG,
/// GIF, WebP or BMP; null when none of them. Only JPEG and PNG are read by
/// every player as a cover.
String? audioTagImageMimeType(List<int> bytes) {
  bool starts(List<int> magic, [int offset = 0]) {
    if (bytes.length < offset + magic.length) {
      return false;
    }
    for (var i = 0; i < magic.length; i++) {
      if (bytes[offset + i] != magic[i]) {
        return false;
      }
    }
    return true;
  }

  if (starts([0xff, 0xd8, 0xff])) {
    return 'image/jpeg';
  }
  if (starts([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a])) {
    return 'image/png';
  }
  if (starts('GIF8'.codeUnits)) {
    return 'image/gif';
  }
  if (starts('RIFF'.codeUnits) && starts('WEBP'.codeUnits, 8)) {
    return 'image/webp';
  }
  if (starts('BM'.codeUnits)) {
    return 'image/bmp';
  }
  return null;
}

/// The size of the PNG or JPEG image [bytes] read from its header: width
/// and height in pixels, depth in bits per pixel; null for another format or
/// a header that cannot be read (a FLAC picture block then records zeros).
({int width, int height, int depth})? audioTagImageSize(List<int> bytes) {
  int be16(int offset) => (bytes[offset] << 8) | bytes[offset + 1];
  int be32(int offset) =>
      (be16(offset) << 16) | be16(offset + 2); // Below 2^31 in a header.
  var mimeType = audioTagImageMimeType(bytes);
  if (mimeType == 'image/png' && bytes.length >= 26) {
    // IHDR, the first chunk: width, height, bit depth, color type.
    var channels = switch (bytes[25]) {
      0 => 1,
      2 => 3,
      3 => 1,
      4 => 2,
      6 => 4,
      _ => 0,
    };
    return (width: be32(16), height: be32(20), depth: bytes[24] * channels);
  }
  if (mimeType == 'image/jpeg') {
    var offset = 2;
    while (offset + 4 <= bytes.length) {
      if (bytes[offset] != 0xff) {
        return null;
      }
      var marker = bytes[offset + 1];
      if (marker == 0xff) {
        offset++;
        continue;
      }
      // A start of frame (SOF0 to SOF15 but DHT, JPG and DAC).
      if (marker >= 0xc0 &&
          marker <= 0xcf &&
          marker != 0xc4 &&
          marker != 0xc8 &&
          marker != 0xcc) {
        if (offset + 10 > bytes.length) {
          return null;
        }
        return (
          width: be16(offset + 7),
          height: be16(offset + 5),
          depth: bytes[offset + 4] * bytes[offset + 9],
        );
      }
      if (marker == 0xd9 || marker == 0xda) {
        return null;
      }
      offset += 2 + be16(offset + 2);
    }
  }
  return null;
}
