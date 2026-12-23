import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:tekartik_audio_convert/audio_convert.dart';
import 'package:test/test.dart';

void main() {
  test('an image that fits is kept, byte for byte', () {
    var jpeg = img.encodeJpg(img.Image(width: 40, height: 30));
    var png = img.encodePng(img.Image(width: 1000, height: 10));
    for (var (bytes, mimeType) in [(jpeg, 'image/jpeg'), (png, 'image/png')]) {
      var cover = audioCoverConvert(bytes);
      expect(cover.data, same(bytes));
      expect(cover.mimeType, mimeType);
    }
    var big = img.encodeJpg(img.Image(width: 1200, height: 1200));
    expect(
      audioCoverConvert(big, const AudioCoverOptions.original()).data,
      same(big),
    );
  });

  test('resized, its proportions and its format kept', () {
    var png = img.encodePng(img.Image(width: 1500, height: 1000));
    var cover = audioCoverConvert(png);
    expect(
      [cover.mimeType, cover.width, cover.height],
      ['image/png', 1000, 667],
    );
    var decoded = img.decodePng(cover.data)!;
    expect([decoded.width, decoded.height], [1000, 667]);
    var portrait = audioCoverConvert(
      img.encodeJpg(img.Image(width: 300, height: 600)),
      const AudioCoverOptions(maxSize: 200),
    );
    expect([portrait.width, portrait.height], [100, 200]);
  });

  test('converted, transparent parts white in a JPEG', () {
    var png = img.encodePng(img.Image(width: 20, height: 20, numChannels: 4));
    var cover = audioCoverConvert(
      png,
      const AudioCoverOptions(format: AudioCoverFormat.jpeg),
    );
    expect(cover.mimeType, 'image/jpeg');
    expect(img.decodeJpg(cover.data)!.getPixel(10, 10).r, greaterThan(250));
    // Not a format players read: a JPEG even without a format asked.
    var gif = img.encodeGif(img.Image(width: 20, height: 10));
    expect(audioCoverConvert(gif).mimeType, 'image/jpeg');
    var jpeg = img.encodeJpg(img.Image(width: 20, height: 10));
    expect(
      audioCoverConvert(
        jpeg,
        const AudioCoverOptions(format: AudioCoverFormat.png),
      ).mimeType,
      'image/png',
    );
  });

  test('not an image', () {
    expect(
      () => audioCoverConvert(Uint8List.fromList([1, 2, 3])),
      throwsFormatException,
    );
    // A JPEG cut short: its header is read, not the rest.
    var jpeg = img.encodeJpg(img.Image(width: 40, height: 30));
    expect(
      () => audioCoverConvert(
        Uint8List.sublistView(jpeg, 0, 3),
        const AudioCoverOptions(maxSize: 10),
      ),
      throwsFormatException,
    );
  });
}
