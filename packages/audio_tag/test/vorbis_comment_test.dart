import 'dart:convert';
import 'dart:typed_data';

import 'package:tekartik_audio_tag/audio_tag.dart';
import 'package:tekartik_audio_tag/src/vorbis_comment.dart';
import 'package:test/test.dart';

/// A 3 × 2 PNG header (IHDR, RGBA 8 bits), enough for its size.
final pngHeader = Uint8List.fromList([
  0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, //
  0, 0, 0, 13, 0x49, 0x48, 0x44, 0x52, //
  0, 0, 0, 3, 0, 0, 0, 2, 8, 6, 0, 0, 0,
]);

VorbisCommentTag tagOf(List<String> entries) => VorbisCommentTag(
  vendor: 'test',
  comments: [
    for (var entry in entries)
      (
        name: entry.substring(0, entry.indexOf('=')),
        value: entry.substring(entry.indexOf('=') + 1),
      ),
  ],
);

List<String> entriesOf(VorbisCommentTag tag) => [
  for (var comment in tag.comments) '${comment.name}=${comment.value}',
];

void main() {
  group('fields', () {
    test('names of other taggers, case ignored', () {
      var tag = tagOf([
        'title=Été',
        'ALBUM ARTIST=La Fanfare',
        'DESCRIPTION=Une description',
        'year=2026',
        'UNSYNCEDLYRICS=La la',
        'URL=https://a.com',
      ]);
      expect(tag.getField(AudioTagField.title), 'Été');
      expect(tag.getField(AudioTagField.albumArtist), 'La Fanfare');
      expect(tag.getField(AudioTagField.comment), 'Une description');
      expect(tag.getField(AudioTagField.year), '2026');
      expect(tag.getField(AudioTagField.lyrics), 'La la');
      expect(tag.getField(AudioTagField.url), 'https://a.com');
      expect(tag.getField(AudioTagField.artist), isNull);
      expect(tag.customValues, isEmpty);
    });

    test('set: in place, under the usual name', () {
      var tag = tagOf(['title=Old', 'DESCRIPTION=Old comment', 'MOOD=Calme']);
      tag
        ..setField(AudioTagField.title, 'New')
        ..setField(AudioTagField.comment, 'New comment')
        ..setField(AudioTagField.album, 'Album');
      expect(entriesOf(tag), [
        'TITLE=New',
        'COMMENT=New comment',
        'MOOD=Calme',
        'ALBUM=Album',
      ]);
      tag
        ..setField(AudioTagField.title, ' ')
        ..setField(AudioTagField.album, null);
      expect(entriesOf(tag), ['COMMENT=New comment', 'MOOD=Calme']);
    });

    test('repeated values: joined, kept when unchanged', () {
      var tag = tagOf(['ARTIST=Alice', 'ARTIST=Bob', 'TITLE=Duo']);
      expect(tag.getField(AudioTagField.artist), 'Alice; Bob');
      tag.setField(AudioTagField.artist, 'Alice; Bob');
      expect(entriesOf(tag), ['ARTIST=Alice', 'ARTIST=Bob', 'TITLE=Duo']);
      tag.setField(AudioTagField.artist, 'Carol');
      expect(entriesOf(tag), ['ARTIST=Carol', 'TITLE=Duo']);
    });

    test('track and disc totals', () {
      var tag = tagOf(['TRACKNUMBER=2', 'TRACKTOTAL=5', 'DISCNUMBER=1/2']);
      expect(tag.getField(AudioTagField.track), '2/5');
      expect(tag.getField(AudioTagField.disc), '1/2');
      tag.setField(AudioTagField.track, '3/12');
      expect(entriesOf(tag), [
        'TRACKNUMBER=3',
        'TRACKTOTAL=12',
        'DISCNUMBER=1/2',
      ]);
      tag
        ..setField(AudioTagField.track, '4')
        ..setField(AudioTagField.disc, '2/3');
      expect(entriesOf(tag), ['TRACKNUMBER=4', 'DISCNUMBER=2', 'DISCTOTAL=3']);
      expect(tag.getField(AudioTagField.track), '4');
      tag.setField(AudioTagField.track, null);
      expect(tag.getField(AudioTagField.track), isNull);
      // TOTALTRACKS, read and replaced.
      tag = tagOf(['TRACKNUMBER=1', 'TOTALTRACKS=9']);
      expect(tag.getField(AudioTagField.track), '1/9');
      tag.setField(AudioTagField.track, '1/10');
      expect(entriesOf(tag), ['TRACKNUMBER=1', 'TRACKTOTAL=10']);
    });
  });

  test('custom values', () {
    var tag = tagOf(['TITLE=T', 'MOOD=Calme', 'encoder=Lavf']);
    expect(tag.customValues, [
      (name: 'MOOD', value: 'Calme'),
      (name: 'encoder', value: 'Lavf'),
    ]);
    expect(tag.getCustomValue('mood'), 'Calme');
    tag
      ..setCustomValue('mood', 'Joyeux')
      ..setCustomValue('PLACE', 'Paris')
      ..setCustomValue('encoder', null);
    expect(entriesOf(tag), ['TITLE=T', 'mood=Joyeux', 'PLACE=Paris']);
    expect(() => tag.setCustomValue('A=B', 'x'), throwsArgumentError);
  });

  test('pictures', () {
    var tag = VorbisCommentTag();
    var other = AudioTagPicture(
      mimeType: 'image/png',
      pictureType: 8,
      data: pngHeader,
    );
    tag.setFrontCover(other);
    expect(tag.frontCover, other);
    var cover = AudioTagPicture(mimeType: 'image/png', data: pngHeader);
    tag.pictures.add(cover);
    // The front cover wins over the first picture.
    expect(tag.frontCover, cover);
    tag.setFrontCover(null);
    expect(tag.pictures, [other]);
  });

  test('encode, decode, pictures as comments', () {
    var tag = tagOf(['TITLE=Été ★', 'ARTIST=A'])
      ..pictures.add(
        AudioTagPicture(
          mimeType: 'image/png',
          description: 'Recto',
          data: pngHeader,
        ),
      );
    var decoded = VorbisCommentTag.decodeAt(tag.encode()).tag;
    expect(decoded.vendor, 'test');
    expect(entriesOf(decoded), ['TITLE=Été ★', 'ARTIST=A']);
    expect(decoded.pictures, isEmpty);

    var bytes = tag.encode(picturesAsComments: true);
    var withPictures = VorbisCommentTag.decodeAt(
      bytes,
      picturesInComments: true,
    );
    expect(withPictures.end, bytes.length);
    expect(entriesOf(withPictures.tag), ['TITLE=Été ★', 'ARTIST=A']);
    var picture = withPictures.tag.pictures.single;
    expect(picture.description, 'Recto');
    expect(picture.data, pngHeader);
    // Read without pictures: a comment like another, not a custom value.
    var raw = VorbisCommentTag.decodeAt(bytes).tag;
    expect(raw.comments.last.name, vorbisCommentPictureName);
    expect(raw.customValues, isEmpty);

    expect(
      () => VorbisCommentTag.decodeAt(Uint8List.sublistView(bytes, 0, 20)),
      throwsA(isA<AudioTagException>()),
    );
  });

  test('FLAC picture block: size from the image header', () {
    var block = flacPictureEncode(
      AudioTagPicture(mimeType: 'image/png', data: pngHeader),
    );
    var data = ByteData.sublistView(block);
    expect(data.getUint32(0), 3);
    var offset = 8 + 'image/png'.length + 4;
    // Width, height, depth (8 bits × 4 channels), colors.
    expect(
      [for (var i = 0; i < 4; i++) data.getUint32(offset + i * 4)],
      [3, 2, 32, 0],
    );
    var picture = flacPictureDecode(block);
    expect(picture.mimeType, 'image/png');
    expect(picture.data, pngHeader);
    expect(audioTagImageSize(utf8.encode('not an image')), isNull);
  });
}
