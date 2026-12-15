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
