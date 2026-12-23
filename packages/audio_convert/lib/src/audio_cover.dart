import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:tekartik_audio_tag/audio_tag.dart';

/// The largest side of a cover by default, in pixels: players show covers at
/// a few hundred pixels.
const audioCoverDefaultMaxSize = 1000;

/// The JPEG quality of a cover by default.
const audioCoverDefaultQuality = 90;

/// The image formats of a cover, the ones every player reads.
enum AudioCoverFormat {
  /// JPEG, the lightest for a photo; transparent parts become white.
  jpeg('image/jpeg'),

  /// PNG, without loss.
  png('image/png');

  /// The MIME type written in the tag.
  final String mimeType;

  const AudioCoverFormat(this.mimeType);
}

/// What a cover becomes: its largest side, its format.
class AudioCoverOptions {
  /// The largest width and height in pixels, a larger image is resized (its
  /// proportions kept, a smaller one never enlarged); null for any size.
  final int? maxSize;

  /// The format written; null to keep a JPEG or a PNG in its format (another
  /// format, WebP, GIF or BMP, becomes a JPEG).
  final AudioCoverFormat? format;

  /// The quality of a JPEG encoded, 1 to 100.
  final int quality;

  /// By default 1000 pixels at most, the format of the image kept.
  const AudioCoverOptions({
    this.maxSize = audioCoverDefaultMaxSize,
    this.format,
    this.quality = audioCoverDefaultQuality,
  });

  /// The image left as it is (but a format players do not read).
  const AudioCoverOptions.original() : this(maxSize: null);

  @override
  bool operator ==(Object other) =>
      other is AudioCoverOptions &&
      other.maxSize == maxSize &&
      other.format == format &&
      other.quality == quality;

  @override
  int get hashCode => Object.hash(maxSize, format, quality);

  @override
  String toString() =>
      'AudioCoverOptions(${maxSize ?? 'any size'}, '
      '${format?.name ?? 'format kept'}, quality $quality)';
}

/// An image ready to be a cover.
class AudioCoverImage {
  /// The image file, JPEG or PNG.
  final Uint8List data;

  /// `image/jpeg` or `image/png`.
  final String mimeType;

  /// The width in pixels.
  final int width;

  /// The height in pixels.
  final int height;

  /// An image of [width] x [height] pixels.
  const AudioCoverImage(
    this.data,
    this.mimeType, {
    required this.width,
    required this.height,
  });
}

AudioCoverFormat _formatOf(Uint8List bytes, AudioCoverOptions options) =>
    options.format ??
    (audioTagImageMimeType(bytes) == AudioCoverFormat.png.mimeType
        ? AudioCoverFormat.png
        : AudioCoverFormat.jpeg);

/// The image file [bytes] when it is as [options] want it already (its header
/// tells), null when it has to be converted.
AudioCoverImage? audioCoverAsIs(Uint8List bytes, AudioCoverOptions options) {
  var maxSize = options.maxSize;
  var format = _formatOf(bytes, options);
  var size = audioTagImageSize(bytes);
  return audioTagImageMimeType(bytes) == format.mimeType &&
          size != null &&
          (maxSize == null || (size.width <= maxSize && size.height <= maxSize))
      ? AudioCoverImage(
          bytes,
          format.mimeType,
          width: size.width,
          height: size.height,
        )
      : null;
}

/// The image file [bytes] (JPEG, PNG, WebP, GIF, BMP...) as [options] want
/// it: the very same bytes when it fits already (never encoded again for
/// nothing), else decoded, turned upright (Exif), resized and encoded.
///
/// Throws a [FormatException] when [bytes] is not an image. Takes up to a
/// second for a large image: call it off the UI thread.
AudioCoverImage audioCoverConvert(
  Uint8List bytes, [
  AudioCoverOptions options = const AudioCoverOptions(),
]) {
  var asIs = audioCoverAsIs(bytes, options);
  if (asIs != null) {
    return asIs;
  }
  var maxSize = options.maxSize;
  var format = _formatOf(bytes, options);
  img.Image? image;
  try {
    image = img.decodeImage(bytes);
  } catch (_) {
    // A truncated file: the decoder reads past its end.
  }
  if (image == null) {
    throw const FormatException('Not an image (JPEG, PNG, WebP, GIF, BMP)');
  }
  image = img.bakeOrientation(image);
  if (maxSize != null && (image.width > maxSize || image.height > maxSize)) {
    var landscape = image.width >= image.height;
    image = img.copyResize(
      image,
      width: landscape ? maxSize : null,
      height: landscape ? null : maxSize,
      interpolation: img.Interpolation.average,
    );
  }
  Uint8List data;
  if (format == AudioCoverFormat.png) {
    data = img.encodePng(image);
  } else {
    if (image.hasAlpha || image.hasPalette) {
      var ground = img.Image(width: image.width, height: image.height)
        ..clear(img.ColorRgb8(255, 255, 255));
      image = img.compositeImage(ground, image);
    }
    data = img.encodeJpg(image, quality: options.quality);
  }
  return AudioCoverImage(
    data,
    format.mimeType,
    width: image.width,
    height: image.height,
  );
}
