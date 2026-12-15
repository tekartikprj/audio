@TestOn('vm')
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart';
import 'package:tekartik_audio_tag/audio_tag.dart';
import 'package:tekartik_audio_tag/src/flac.dart';
import 'package:test/test.dart';

/// The files of test/data (tool/make_test_data.dart).
Uint8List dataBytes(String name) =>
    File(join('test', 'data', name)).readAsBytesSync();

/// The blocks of the FLAC file [bytes]: (type, length), and where its audio
/// starts.
({List<(int, int)> blocks, int audio}) blocksOf(Uint8List bytes) {
  var offset = flacMarkerOffset(bytes)! + 4;
  var blocks = <(int, int)>[];
  while (true) {
    var header = bytes[offset];
    var length =
        (bytes[offset + 1] << 16) |
        (bytes[offset + 2] << 8) |
        bytes[offset + 3];
    blocks.add((header & 0x7f, length));
    offset += 4 + length;
    if (header & 0x80 != 0) {
      return (blocks: blocks, audio: offset);
    }
  }
}

Uint8List audioOf(Uint8List bytes) =>
    Uint8List.sublistView(bytes, blocksOf(bytes).audio);

void main() {
  test('read the reference encoder: repeated artist, total, picture', () {
    var tags = AudioFileTags.decode(dataBytes('flac.flac'));
    expect(tags.format, AudioFileFormat.flac);
    expect(tags.formatLabel, 'FLAC');
    expect(tags.hasTags, isTrue);
    expect(tags.getField(AudioTagField.title), 'Duo');
    expect(tags.getField(AudioTagField.artist), 'Alice; Bob');
    expect(tags.getField(AudioTagField.track), '2/5');
    expect(tags.vorbisComment!.vendor, startsWith('reference libFLAC'));
    expect(tags.vorbisComment!.customValues, [(name: 'MOOD', value: 'Calme')]);
    var cover = tags.frontCover!;
    expect(cover.description, 'Recto');
    expect(cover.data, dataBytes('cover.png'));
    expect(() => tags.toEditableTag(), throwsStateError);
  });

  test('read ffmpeg: lower case names, comment as DESCRIPTION', () {
    var tags = AudioFileTags.decode(dataBytes('ffmpeg.flac'));
    expect(
      {
        for (var field in AudioTagField.values)
          if (tags.getField(field) != null) field.name: tags.getField(field),
      },
      {
        'title': 'Été à Paris',
        'artist': 'Fanfare Ω',
        'albumArtist': 'La Fanfare',
        'album': 'Concerts 2026',
        'track': '3/12',
        'disc': '1/2',
        'year': '2026',
        'genre': 'Chanson',
        'comment': 'Une description',
      },
    );
    // A picture of type "other": the cover all the same.
    expect(tags.frontCover!.pictureType, 0);
  });

  test('write in the padding: the audio does not move', () {
    var bytes = dataBytes('ffmpeg.flac');
    var before = blocksOf(bytes);
    var tag = AudioFileTags.decode(bytes).toEditableAudioTag()
      ..setField(AudioTagField.album, 'Live 2026')
      ..setField(AudioTagField.bpm, '96')
      ..setCustomValue('MOOD', 'Joyeux');
    var written = audioFileBytesWithTag(bytes, tag);
    expect(written.length, bytes.length);
    expect(blocksOf(written).audio, before.audio);
    expect(audioOf(written), audioOf(bytes));
    var tags = AudioFileTags.decode(written);
    expect(tags.getField(AudioTagField.album), 'Live 2026');
    expect(tags.getField(AudioTagField.bpm), '96');
    expect(tags.getField(AudioTagField.title), 'Été à Paris');
    expect(tags.vorbisComment!.getCustomValue('mood'), 'Joyeux');
    expect(tags.frontCover!.data, dataBytes('cover.png'));
    // STREAMINFO first, the padding last, smaller.
    var blocks = blocksOf(written).blocks;
    expect(blocks.first.$1, 0);
    expect(blocks.last.$1, 1);
    expect(blocks.last.$2, lessThan(before.blocks.last.$2));
  });

  test('write beyond the padding: new padding, audio unchanged', () {
    var bytes = dataBytes('flac.flac');
    var big = Uint8List(20000)..setAll(0, dataBytes('cover.png'));
    var tag = AudioFileTags.decode(bytes).toEditableAudioTag()
      ..setFrontCover(AudioTagPicture(mimeType: 'image/png', data: big));
    var written = audioFileBytesWithTag(bytes, tag, padding: 512);
    expect(audioOf(written), audioOf(bytes));
    var blocks = blocksOf(written).blocks;
    expect(blocks.last, (1, 512));
    var tags = AudioFileTags.decode(written);
    expect(tags.vorbisComment!.pictures.single.data, big);
    // The cover replaced in place; the repeated artists kept.
    expect(tags.getField(AudioTagField.artist), 'Alice; Bob');
    // Removing it all fits again: no move.
    var cleared = tags.toEditableAudioTag()..setFrontCover(null);
    var again = audioFileBytesWithTag(written, cleared);
    expect(again.length, written.length);
    expect(AudioFileTags.decode(again).frontCover, isNull);
  });

  test('tag of another format', () {
    var bytes = dataBytes('flac.flac');
    expect(() => audioFileBytesWithTag(bytes, Id3Tag()), throwsArgumentError);
    expect(
      () => audioFileBytesWithTag(
        dataBytes('ffmpeg_v24.mp3'),
        VorbisCommentTag(),
      ),
      throwsArgumentError,
    );
  });
}
