import 'dart:typed_data';

import 'package:fs_shim/fs_memory.dart';
import 'package:image/image.dart' as img;
import 'package:tekartik_audio_convert/audio_convert.dart';
import 'package:tekartik_audio_tag/audio_tag.dart';
import 'package:test/test.dart';

AudioTagPicture picture(int type, [List<int> data = const [1, 2, 3]]) =>
    AudioTagPicture(
      mimeType: 'image/jpeg',
      pictureType: type,
      data: Uint8List.fromList(data),
    );

/// As FL Studio writes it, and what other taggers add.
Id3Tag id3Tag({int version = 3}) => Id3Tag(version: version)
  ..setField(AudioTagField.title, 'Matin')
  ..setField(AudioTagField.year, '2021')
  ..setField(AudioTagField.comment, 'A comment')
  ..frames.addAll([
    Id3TextFrame.text('TENC', 'LAME in FL Studio 2025'),
    Id3TextFrame.text('TSRC', 'FRX762700001'),
    const Id3UserTextFrame(description: 'Mood', value: 'Calm'),
    const Id3UserTextFrame(
      description: 'REPLAYGAIN_TRACK_GAIN',
      value: '-3 dB',
    ),
    const Id3CommentFrame(description: 'iTunSMPB', text: '0000'),
    Id3UnknownFrame('PRIV', version: version, data: Uint8List.fromList([9])),
    Id3PictureFrame(
      mimeType: 'image/jpeg',
      data: Uint8List.fromList([1, 2, 3]),
    ),
    Id3PictureFrame(
      mimeType: 'image/jpeg',
      pictureType: Id3PictureType.coverBack,
      data: Uint8List.fromList([4]),
    ),
  ]);

void main() {
  test('to a new ID3 tag: all but how the file was made', () {
    var tag = Id3Tag();
    audioTagCopy(id3Tag(version: 4), tag);
    expect(tag.version, 4);
    expect(tag.getField(AudioTagField.title), 'Matin');
    expect(tag.getField(AudioTagField.year), '2021');
    expect(tag.getField(AudioTagField.comment), 'A comment');
    expect(tag.frames.map((frame) => frame.id), isNot(contains('TENC')));
    expect(tag.frames.map((frame) => frame.id), containsAll(['TSRC', 'PRIV']));
    expect(tag.customValues, [(name: 'Mood', value: 'Calm')]);
    expect(tag.frames.whereType<Id3CommentFrame>(), hasLength(1));
    expect(tag.pictures.map((picture) => picture.pictureType), [3, 4]);
  });

  test('to an existing tag: what is not copied is kept', () {
    var tag = Id3Tag(version: 4)
      ..setField(AudioTagField.title, 'Old')
      ..setField(AudioTagField.lyrics, 'La la')
      ..setUserText('Mood', 'Sad')
      ..setUserText('Other', 'Kept')
      ..frames.add(Id3TextFrame.text('TENC', 'LAME 3.100'))
      ..setFrontCover(picture(3, [7]));
    audioTagCopy(id3Tag(), tag, pictures: const []);
    expect(tag.version, 4);
    expect(tag.getField(AudioTagField.title), 'Matin');
    expect(tag.getField(AudioTagField.year), '2021');
    expect(tag.getField(AudioTagField.lyrics), 'La la');
    expect(tag.getUserText('Mood'), 'Calm');
    expect(tag.getUserText('Other'), 'Kept');
    expect(tag.getUserText('REPLAYGAIN_TRACK_GAIN'), isNull);
    var texts = {
      for (var frame in tag.frames.whereType<Id3TextFrame>())
        frame.id: frame.text,
    };
    // Its own encoder; the 2.3 bytes of PRIV left out of a 2.4 tag.
    expect(texts['TENC'], 'LAME 3.100');
    expect(texts['TSRC'], 'FRX762700001');
    expect(tag.frames.whereType<Id3UnknownFrame>(), isEmpty);
    // No picture copied.
    expect(tag.pictures.single.data, [7]);
    // Again: nothing twice.
    var count = tag.frames.length;
    audioTagCopy(id3Tag(), tag, pictures: const []);
    expect(tag.frames, hasLength(count));
  });

  test('between ID3 and Vorbis comments', () {
    var flac = VorbisCommentTag();
    audioTagCopy(id3Tag(), flac);
    expect(flac.getField(AudioTagField.title), 'Matin');
    expect(flac.getField(AudioTagField.comment), 'A comment');
    expect(flac.getCustomValue('ISRC'), 'FRX762700001');
    expect(flac.getCustomValue('Mood'), 'Calm');
    expect(flac.customValues, hasLength(2));
    expect(flac.pictures.map((picture) => picture.pictureType), [3, 4]);

    flac.setCustomValue('ENCODER', 'FL Studio');
    var tag = Id3Tag();
    audioTagCopy(flac, tag);
    expect(tag.getField(AudioTagField.title), 'Matin');
    expect(
      tag.frames
          .whereType<Id3TextFrame>()
          .singleWhere((frame) => frame.id == 'TSRC')
          .text,
      'FRX762700001',
    );
    expect(tag.customValues, [(name: 'Mood', value: 'Calm')]);
    expect(tag.pictures, hasLength(2));

    // Vorbis to Vorbis: repeated values stay apart.
    var other = VorbisCommentTag();
    audioTagCopy(
      VorbisCommentTag(
        comments: [
          (name: 'ARTIST', value: 'A'),
          (name: 'ARTIST', value: 'B'),
          (name: 'ENCODER', value: 'x'),
        ],
      ),
      other,
    );
    expect(other.getValues('ARTIST'), ['A', 'B']);
    expect(other.comments, hasLength(2));
  });

  group('AudioTagCopier', () {
    late FileSystem fs;
    setUp(() => fs = newFileSystemMemory());

    Uint8List mp3(Id3Tag? tag) => Uint8List.fromList([
      ...?tag?.encode(padding: 0),
      ...[0xff, 0xfb, 0x90, 0x64],
      ...List.filled(200, 7),
    ]);

    test('the cover resized once for an album', () async {
      var cover = img.encodeJpg(img.Image(width: 300, height: 300));
      var source = AudioFileTags.decode(
        mp3(Id3Tag()..setFrontCover(picture(3, cover))),
      );
      var copier = AudioTagCopier(fs: fs);
      const options = AudioCoverOptions(maxSize: 100);
      var first = await copier.newId3Tag(source, cover: options);
      // The same picture, read from another file.
      var second = await copier.newId3Tag(
        AudioFileTags.decode(
          mp3(Id3Tag()..setFrontCover(picture(3, cover.toList()))),
        ),
        cover: options,
      );
      expect(audioTagImageSize(first.frontCover!.data)!.width, 100);
      expect(second.frontCover!.data, same(first.frontCover!.data));
      var whole = await copier.newId3Tag(
        source,
        cover: const AudioCoverOptions.original(),
      );
      expect(whole.frontCover!.data, cover);
    });

    test('a file tagged, the sound unchanged', () async {
      await fs.file('a.mp3').writeAsBytes(mp3(null));
      var copier = AudioTagCopier(fs: fs);
      var source = AudioFileTags.decode(mp3(id3Tag()));
      var tags = await copier.copyTo('a.mp3', source);
      expect(tags.getField(AudioTagField.title), 'Matin');
      // No cover option: the pictures stay out.
      expect(tags.frontCover, isNull);
      var bytes = await fs.file('a.mp3').readAsBytes();
      expect(bytes.sublist(bytes.length - 204), mp3(null));
      // Not an image: copied as it is.
      tags = await copier.copyTo(
        'a.mp3',
        source,
        cover: const AudioCoverOptions(),
      );
      expect(tags.frontCover!.data, [1, 2, 3]);
    });

    test('a WAV file or unreadable tags: nothing written', () async {
      var copier = AudioTagCopier(fs: fs);
      var source = AudioFileTags.decode(mp3(id3Tag()));
      await fs.file('a.wav').writeAsBytes(mp3(null));
      await expectLater(copier.copyTo('a.wav', source), throwsUnsupportedError);
      expect(await fs.file('a.wav').readAsBytes(), mp3(null));
      // ID3v2.9.
      var unreadable = mp3(id3Tag())..[3] = 9;
      await fs.file('a.mp3').writeAsBytes(unreadable);
      await expectLater(
        copier.copyTo('a.mp3', source),
        throwsA(isA<Id3Exception>()),
      );
      expect(await fs.file('a.mp3').readAsBytes(), unreadable);
      await expectLater(
        copier.newId3Tag(AudioFileTags.decode(unreadable)),
        throwsA(isA<Id3Exception>()),
      );
    });
  });
}
