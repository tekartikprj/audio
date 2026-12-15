@TestOn('vm')
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart';
import 'package:tekartik_audio_tag/audio_tag.dart';
import 'package:tekartik_audio_tag/src/ogg.dart';
import 'package:test/test.dart';

/// The files of test/data (tool/make_test_data.dart).
Uint8List dataBytes(String name) =>
    File(join('test', 'data', name)).readAsBytesSync();

/// A page of an Ogg file, read here apart from the package.
typedef Page = ({
  int headerType,
  List<int> granule,
  int serial,
  int sequence,
  bool crcValid,
  Uint8List data,
});

List<Page> pagesOf(Uint8List bytes) {
  var pages = <Page>[];
  var offset = 0;
  while (offset < bytes.length) {
    var view = ByteData.sublistView(bytes);
    var count = bytes[offset + 26];
    var dataOffset = offset + 27 + count;
    var length = bytes
        .sublist(offset + 27, dataOffset)
        .fold<int>(0, (a, b) => a + b);
    var raw = Uint8List.fromList(bytes.sublist(offset, dataOffset + length));
    var crc = view.getUint32(offset + 22, Endian.little);
    raw.setAll(22, [0, 0, 0, 0]);
    pages.add((
      headerType: bytes[offset + 5],
      granule: bytes.sublist(offset + 6, offset + 14),
      serial: view.getUint32(offset + 14, Endian.little),
      sequence: view.getUint32(offset + 18, Endian.little),
      crcValid: oggCrc(raw) == crc,
      data: Uint8List.sublistView(bytes, dataOffset, dataOffset + length),
    ));
    offset = dataOffset + length;
  }
  return pages;
}

/// Checks the pages of [bytes]: checksums, sequence numbers from 0.
void expectValidPages(Uint8List bytes) {
  var pages = pagesOf(bytes);
  for (var i = 0; i < pages.length; i++) {
    expect(pages[i].crcValid, isTrue, reason: 'page $i checksum');
    expect(pages[i].sequence, i, reason: 'page $i sequence');
  }
}

/// The pages after the header pages: their granule positions and data.
List<List<List<int>>> audioPagesOf(Uint8List bytes, int headerPages) => [
  for (var page in pagesOf(bytes).skip(headerPages))
    [page.granule.toList(), page.data.toList()],
];

void main() {
  test('the checksums of libogg', () {
    for (var name in ['ffmpeg_vorbis.ogg', 'ffmpeg.opus']) {
      expectValidPages(dataBytes(name));
    }
    // CRC-32/OGG check value.
    expect(oggCrc('123456789'.codeUnits), 0x89a1897f);
  });

  test('read Vorbis', () async {
    var bytes = dataBytes('ffmpeg_vorbis.ogg');
    var tags = AudioFileTags.decode(bytes);
    expect(tags.format, AudioFileFormat.oggVorbis);
    expect(tags.formatLabel, 'Ogg Vorbis');
    expect(tags.getField(AudioTagField.title), 'Été');
    expect(tags.getField(AudioTagField.track), '3/12');
    expect(tags.getField(AudioTagField.comment), 'Une description');
    expect(tags.vorbisComment!.customValues.single.name, 'encoder');
    expect(tags.frontCover, isNull);
    // Several audio pages: renumbering is tested below.
    expect(pagesOf(bytes).length, greaterThan(3));
  });

  test('read Opus', () {
    var tags = AudioFileTags.decode(dataBytes('ffmpeg.opus'));
    expect(tags.format, AudioFileFormat.oggOpus);
    expect(tags.formatLabel, 'Ogg Opus');
    expect(tags.getField(AudioTagField.title), 'Opus ★');
    expect(tags.getField(AudioTagField.track), '1');
  });

  for (var name in ['ffmpeg_vorbis.ogg', 'ffmpeg.opus']) {
    group(name, () {
      test('a small change: same pages after the headers', () {
        var bytes = dataBytes(name);
        var headerPages = name.endsWith('.ogg') ? 2 : 2;
        var tag = AudioFileTags.decode(bytes).toEditableAudioTag()
          ..setField(AudioTagField.album, 'Live 2026')
          ..setField(AudioTagField.year, '2026');
        var written = audioFileBytesWithTag(bytes, tag);
        expectValidPages(written);
        expect(
          audioPagesOf(written, headerPages),
          audioPagesOf(bytes, headerPages),
        );
        var tags = AudioFileTags.decode(written);
        expect(tags.getField(AudioTagField.album), 'Live 2026');
        expect(tags.getField(AudioTagField.title), isNotNull);
        expect(
          tags.format,
          AudioFileFormat.values.byName(
            name.endsWith('.ogg') ? 'oggVorbis' : 'oggOpus',
          ),
        );
      });

      test('a cover over several pages: next pages renumbered', () {
        var bytes = dataBytes(name);
        var oldHeaderPages = 2;
        var cover = Uint8List(150000)..setAll(0, dataBytes('cover.png'));
        var tag = AudioFileTags.decode(bytes).toEditableAudioTag()
          ..setFrontCover(AudioTagPicture(mimeType: 'image/png', data: cover));
        var written = audioFileBytesWithTag(bytes, tag);
        expectValidPages(written);
        var pages = pagesOf(written);
        var added = pages.length - pagesOf(bytes).length;
        // 200 KB of base64: 4 pages of 64 KB at most.
        expect(added, 3);
        expect(
          audioPagesOf(written, oldHeaderPages + added),
          audioPagesOf(bytes, oldHeaderPages),
        );
        // A header page where no packet ends: granule position -1.
        expect(pages[1].granule, List.filled(8, 0xff));
        expect(pages[2].headerType, 1);
        var tags = AudioFileTags.decode(written);
        expect(tags.frontCover!.data, cover);
        // And back: the old page count.
        var removed = tags.toEditableAudioTag()..setFrontCover(null);
        var back = audioFileBytesWithTag(written, removed);
        expectValidPages(back);
        expect(pagesOf(back).length, pagesOf(bytes).length);
      });
    });
  }

  test('another codec is not written', () {
    var bytes = dataBytes('ffmpeg.opus');
    // The identification packet renamed: an unknown codec.
    var other = Uint8List.fromList(bytes);
    var pages = pagesOf(other);
    var dataStart = 27 + other[26];
    other.setAll(dataStart, 'OtherHd!'.codeUnits);
    expect(pages, isNotEmpty);
    var tags = AudioFileTags.decode(other);
    expect(tags.format, AudioFileFormat.oggVorbis);
    expect(tags.vorbisCommentError, isA<AudioTagException>());
    expect(tags.formatLabel, 'Ogg Vorbis (unreadable)');
    expect(tags.toEditableAudioTag, throwsA(isA<AudioTagException>()));
    expect(
      () => audioFileBytesWithTag(other, VorbisCommentTag()),
      throwsA(isA<AudioTagException>()),
    );
  });
}
