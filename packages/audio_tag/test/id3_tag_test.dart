import 'dart:convert';
import 'dart:typed_data';

import 'package:tekartik_audio_tag/audio_tag.dart';
import 'package:test/test.dart';

/// The syncsafe form of [value].
List<int> syncsafe(int value) => [
  (value >> 21) & 0x7f,
  (value >> 14) & 0x7f,
  (value >> 7) & 0x7f,
  value & 0x7f,
];

/// A big endian integer of 4 bytes.
List<int> uint32(int value) => [
  (value >> 24) & 0xff,
  (value >> 16) & 0xff,
  (value >> 8) & 0xff,
  value & 0xff,
];

/// An ID3v2.[version] tag of [frames] bytes (built by hand).
Uint8List tagBytes(int version, List<int> frames, {int flags = 0}) =>
    Uint8List.fromList([
      ...'ID3'.codeUnits,
      version,
      0,
      flags,
      ...syncsafe(frames.length),
      ...frames,
    ]);

/// A frame of ID3v2.3 (or 2.4 with [syncsafeSize]).
List<int> frame(
  String id,
  List<int> data, {
  bool syncsafeSize = false,
  int status = 0,
  int format = 0,
}) => [
  ...id.codeUnits,
  ...(syncsafeSize ? syncsafe(data.length) : uint32(data.length)),
  status,
  format,
  ...data,
];

/// A text frame content in ISO-8859-1.
List<int> latin1Text(String text) => [0, ...latin1.encode(text)];

void main() {
  group('Id3Tag', () {
    test('sizeOf', () {
      expect(Id3Tag.sizeOf([]), isNull);
      expect(Id3Tag.sizeOf('NOT A TAG!'.codeUnits), isNull);
      expect(Id3Tag.sizeOf(tagBytes(3, List.filled(300, 0))), 310);
      // A footer (ID3v2.4) adds 10 bytes.
      expect(Id3Tag.sizeOf(tagBytes(4, List.filled(5, 0), flags: 0x10)), 25);
      // A size byte with its high bit set is not syncsafe: not a tag.
      expect(Id3Tag.sizeOf([...'ID3'.codeUnits, 3, 0, 0, 0, 0, 0x80, 0]), null);
    });

    test('decode returns null when no tag', () {
      expect(Id3Tag.decode(Uint8List.fromList([0xff, 0xfb, 0x90, 0x00])), null);
    });

    test('unsupported version', () {
      expect(
        () => Id3Tag.decode(tagBytes(5, [])),
        throwsA(isA<Id3Exception>()),
      );
    });

    test('write and read every field (2.3)', () {
      var tag = Id3Tag();
      tag.setField(AudioTagField.title, 'Été');
      tag.setField(AudioTagField.artist, 'Fanfare Ω');
      tag.setField(AudioTagField.albumArtist, 'La Fanfare');
      tag.setField(AudioTagField.album, 'Live');
      tag.setField(AudioTagField.track, '3/12');
      tag.setField(AudioTagField.disc, '1/2');
      tag.setField(AudioTagField.year, '2026-12-15');
      tag.setField(AudioTagField.genre, 'Chanson');
      tag.setField(AudioTagField.comment, 'Une description ★');
      var cover = Uint8List.fromList([0xff, 0xd8, 0xff, 1, 2, 3]);
      tag.setFrontCover(Id3PictureFrame(mimeType: 'image/jpeg', data: cover));

      var bytes = tag.encode(padding: 100);
      expect(bytes.sublist(0, 4), [...'ID3'.codeUnits, 3]);
      expect(Id3Tag.sizeOf(bytes), bytes.length);
      expect(bytes.sublist(bytes.length - 100), List.filled(100, 0));

      var read = Id3Tag.decode(bytes)!;
      expect(read.version, 3);
      expect(read.getField(AudioTagField.title), 'Été');
      expect(read.getField(AudioTagField.artist), 'Fanfare Ω');
      expect(read.getField(AudioTagField.albumArtist), 'La Fanfare');
      expect(read.getField(AudioTagField.album), 'Live');
      expect(read.getField(AudioTagField.track), '3/12');
      expect(read.getField(AudioTagField.disc), '1/2');
      // ID3v2.3 holds the year only.
      expect(read.getField(AudioTagField.year), '2026');
      expect(read.getField(AudioTagField.genre), 'Chanson');
      expect(read.getField(AudioTagField.comment), 'Une description ★');
      expect(read.frontCover!.data, cover);
      expect(read.frontCover!.mimeType, 'image/jpeg');
      expect(read.frontCover!.pictureType, Id3PictureType.coverFront);
      // Latin-1 where it fits, UTF-16 otherwise.
      expect(read.textFrame('TIT2'), isNotNull);
      var title = _rawFrame(bytes, 'TIT2');
      expect(title[0], 0);
      var artist = _rawFrame(bytes, 'TPE1');
      expect(artist.sublist(0, 3), [1, 0xff, 0xfe]);
    });

    test('write and read 2.4', () {
      var tag = Id3Tag(version: 4);
      tag.setField(AudioTagField.title, '日本の歌');
      tag.setField(AudioTagField.year, '2026-12-15');
      tag.frames.add(Id3TextFrame('TPE1', ['A', 'B']));
      var bytes = tag.encode();
      var read = Id3Tag.decode(bytes)!;
      expect(read.version, 4);
      expect(read.getField(AudioTagField.title), '日本の歌');
      expect(read.getField(AudioTagField.year), '2026-12-15');
      expect(read.textFrame('TDRC'), isNotNull);
      expect(read.textFrame('TYER'), isNull);
      expect(read.textFrame('TPE1')!.values, ['A', 'B']);
      // UTF-8.
      expect(_rawFrame(bytes, 'TIT2', syncsafeSize: true)[0], 3);
    });

    test('blank value removes the field', () {
      var tag = Id3Tag()
        ..setField(AudioTagField.title, 'Title')
        ..setField(AudioTagField.comment, 'Comment');
      tag.setField(AudioTagField.title, '  ');
      tag.setField(AudioTagField.comment, null);
      expect(tag.frames, isEmpty);
    });

    test('setField keeps the frame order', () {
      var tag = Id3Tag(
        frames: [
          Id3TextFrame.text('TIT2', 'A'),
          Id3TextFrame.text('TALB', 'B'),
        ],
      );
      tag.setField(AudioTagField.title, 'C');
      expect(tag.frames.map((frame) => frame.id), ['TIT2', 'TALB']);
      expect(tag.getField(AudioTagField.title), 'C');
    });

    test('comment: COMM first, TXXX comment (ffmpeg) replaced', () {
      var tag = Id3Tag(
        frames: [
          const Id3UserTextFrame(description: 'comment', value: 'From ffmpeg'),
          const Id3CommentFrame(description: 'iTunNORM', text: '0000'),
        ],
      );
      expect(tag.getField(AudioTagField.comment), 'From ffmpeg');
      tag.setField(AudioTagField.comment, 'New');
      expect(tag.getField(AudioTagField.comment), 'New');
      expect(tag.frames.whereType<Id3UserTextFrame>(), isEmpty);
      // The comment with a description is kept.
      expect(tag.frames.whereType<Id3CommentFrame>().length, 2);
    });

    test('front cover', () {
      Id3PictureFrame picture(int type, int byte) => Id3PictureFrame(
        mimeType: 'image/png',
        pictureType: type,
        data: Uint8List.fromList([byte]),
      );
      var tag = Id3Tag();
      expect(tag.frontCover, isNull);
      tag.frames.add(picture(Id3PictureType.other, 1));
      expect(tag.frontCover!.data, [1]);
      tag.frames.add(picture(Id3PictureType.coverFront, 2));
      expect(tag.frontCover!.data, [2]);
      tag.setFrontCover(picture(Id3PictureType.coverFront, 3));
      expect(tag.pictures.map((p) => p.data.first), [1, 3]);
      tag.setFrontCover(null);
      expect(tag.frontCover!.data, [1]);
      tag.setFrontCover(null);
      expect(tag.pictures, isEmpty);
    });

    test('unknown frames are kept, tag alter frames dropped', () {
      var priv = [...'owner'.codeUnits, 0, 1, 2, 3];
      var bytes = tagBytes(3, [
        ...frame('TIT2', latin1Text('Title')),
        ...frame('PRIV', priv),
        ...frame('XYZW', [9, 9], status: 0x80),
        ...List.filled(20, 0),
      ]);
      var tag = Id3Tag.decode(bytes)!;
      expect(tag.frames.map((frame) => frame.id), ['TIT2', 'PRIV', 'XYZW']);
      var unknown = tag.frames[1] as Id3UnknownFrame;
      expect(unknown.data, priv);
      tag.setField(AudioTagField.title, 'New');
      var read = Id3Tag.decode(tag.encode())!;
      expect(read.frames.map((frame) => frame.id), ['TIT2', 'PRIV']);
      expect((read.frames[1] as Id3UnknownFrame).data, priv);
    });

    test('2.3 unsynchronisation', () {
      // The picture data holds FF E0 and FF 00: unsynchronised, each FF
      // followed by a 00 inserted.
      var picture = [
        0,
        ...'image/jpeg'.codeUnits,
        0,
        3,
        0,
        0xff,
        0xe0,
        0xff,
        0x00,
        7,
      ];
      var frames = [...frame('APIC', picture)];
      var unsynchronised = <int>[];
      for (var i = 0; i < frames.length; i++) {
        unsynchronised.add(frames[i]);
        if (frames[i] == 0xff) {
          unsynchronised.add(0);
        }
      }
      var tag = Id3Tag.decode(tagBytes(3, unsynchronised, flags: 0x80))!;
      expect(tag.frontCover!.data, [0xff, 0xe0, 0xff, 0x00, 7]);
      // Written back without unsynchronisation.
      var written = tag.encode(padding: 0);
      expect(written[5], 0);
      expect(Id3Tag.decode(written)!.frontCover!.data, [
        0xff,
        0xe0,
        0xff,
        0x00,
        7,
      ]);
    });

    test('2.4 frame unsynchronisation and data length indicator', () {
      var text = [0, ...'A'.codeUnits, 0xff, 0x00, ...'B'.codeUnits];
      // Unsynchronised then prefixed by the data length (syncsafe).
      var data = [...syncsafe(text.length), 0, 0x41, 0xff, 0x00, 0x00, 0x42];
      var bytes = tagBytes(4, [
        ...frame('TIT2', data, syncsafeSize: true, format: 0x03),
      ]);
      var tag = Id3Tag.decode(bytes)!;
      // The null after FF separates two values in ID3v2.4.
      expect(tag.textFrame('TIT2')!.values, ['A\u00ff', 'B']);
    });

    test('2.4 sizes written as plain integers (old iTunes)', () {
      // 200 bytes: syncsafe would be 00 00 01 48, iTunes wrote 00 00 00 C8.
      var title = latin1Text('T' * 199);
      var bytes = tagBytes(4, [
        ...frame('TIT2', title),
        ...frame('TALB', latin1Text('Album')),
      ]);
      var tag = Id3Tag.decode(bytes)!;
      expect(tag.getField(AudioTagField.title), 'T' * 199);
      expect(tag.getField(AudioTagField.album), 'Album');
    });

    test('2.4 plain integer size landing on a zero byte', () {
      // UTF-16 text of 256 bytes: read as syncsafe (128), the next frame
      // would start on a zero byte of the text, not on padding.
      var text = [
        1,
        0xff,
        0xfe,
        for (var i = 0; i < 126; i++) ...[0x41, 0],
      ];
      expect(text.length, 255);
      var bytes = tagBytes(4, [
        ...frame('TIT2', [...text, 0]),
        ...frame('TALB', latin1Text('Album')),
        ...List.filled(10, 0),
      ]);
      var tag = Id3Tag.decode(bytes)!;
      expect(tag.getField(AudioTagField.title), 'A' * 126);
      expect(tag.getField(AudioTagField.album), 'Album');
    });

    test('2.4 plain integer size with 7 bit bytes', () {
      // 256 bytes: 00 00 01 00, 128 if read as syncsafe.
      var bytes = tagBytes(4, [
        ...frame('TIT2', latin1Text('T' * 255)),
        ...frame('TALB', latin1Text('Album')),
      ]);
      var tag = Id3Tag.decode(bytes)!;
      expect(tag.getField(AudioTagField.title), 'T' * 255);
      expect(tag.getField(AudioTagField.album), 'Album');
    });

    test('2.2 converted to 2.3', () {
      List<int> frame22(String id, List<int> data) => [
        ...id.codeUnits,
        (data.length >> 16) & 0xff,
        (data.length >> 8) & 0xff,
        data.length & 0xff,
        ...data,
      ];
      var bytes = tagBytes(2, [
        ...frame22('TT2', latin1Text('Title')),
        ...frame22('TP1', latin1Text('Artist')),
        ...frame22('TCO', latin1Text('(17)')),
        ...frame22('COM', [0, ...'eng'.codeUnits, 0, ...'Comment'.codeUnits]),
        ...frame22('PIC', [0, ...'PNG'.codeUnits, 3, 0, 0x89, 0x50]),
        ...frame22('TXX', [0, ...'Mood'.codeUnits, 0, ...'Calme'.codeUnits]),
        ...frame22('WAR', latin1.encode('https://artist.example')),
        ...frame22('XXX', [1, 2]),
      ]);
      var tag = Id3Tag.decode(bytes)!;
      expect(tag.version, 2);
      expect(tag.getField(AudioTagField.title), 'Title');
      expect(tag.getField(AudioTagField.artist), 'Artist');
      expect(tag.getField(AudioTagField.genre), 'Rock');
      expect(tag.getField(AudioTagField.comment), 'Comment');
      expect(tag.frontCover!.mimeType, 'image/png');
      expect(tag.frontCover!.data, [0x89, 0x50]);
      expect(tag.getUserText('Mood'), 'Calme');
      expect(tag.getField(AudioTagField.url), 'https://artist.example');
      var written = Id3Tag.decode(tag.encode())!;
      expect(written.version, 3);
      expect(written.frames.map((frame) => frame.id), [
        'TIT2',
        'TPE1',
        'TCON',
        'COMM',
        'APIC',
        'TXXX',
        'WOAR',
      ]);
    });

    test('composer, bpm, copyright, url, lyrics (2.3 and 2.4)', () {
      for (var version in [3, 4]) {
        var tag = Id3Tag(version: version);
        tag.setField(AudioTagField.composer, 'Anaïs Ω');
        tag.setField(AudioTagField.bpm, '120');
        tag.setField(AudioTagField.copyright, '2026 La Fanfare');
        tag.setField(AudioTagField.url, 'https://example.com/fanfare');
        tag.setField(AudioTagField.lyrics, 'Première ligne\nSecond line ★');
        var read = Id3Tag.decode(tag.encode())!;
        expect(read.getField(AudioTagField.composer), 'Anaïs Ω');
        expect(read.getField(AudioTagField.bpm), '120');
        expect(read.getField(AudioTagField.copyright), '2026 La Fanfare');
        expect(read.getField(AudioTagField.url), 'https://example.com/fanfare');
        expect(
          read.getField(AudioTagField.lyrics),
          'Première ligne\nSecond line ★',
        );
        expect(read.frames.map((frame) => frame.id), [
          'TCOM',
          'TBPM',
          'TCOP',
          'WXXX',
          'USLT',
        ]);
        expect(read.lyrics!.language, 'eng');
        for (var field in [
          AudioTagField.composer,
          AudioTagField.bpm,
          AudioTagField.copyright,
          AudioTagField.url,
          AudioTagField.lyrics,
        ]) {
          read.setField(field, ' ');
        }
        expect(read.frames, isEmpty);
      }
    });

    test('url: WXXX first, WOAR otherwise, other links kept', () {
      var bytes = tagBytes(3, [
        ...frame('WOAR', latin1.encode('https://artist.example')),
        ...frame('WCOM', latin1.encode('https://shop.example')),
        ...frame('WXXX', [0, ...'Shop'.codeUnits, 0, ...'https://x'.codeUnits]),
      ]);
      var tag = Id3Tag.decode(bytes)!;
      expect(tag.getField(AudioTagField.url), 'https://artist.example');
      // Replaced where it was read from.
      tag.setField(AudioTagField.url, 'https://new.example');
      var read = Id3Tag.decode(tag.encode())!;
      expect(read.frames.whereType<Id3UrlFrame>().first.id, 'WOAR');
      expect(read.getField(AudioTagField.url), 'https://new.example');
      expect(read.frames.whereType<Id3UrlFrame>().map((frame) => frame.url), [
        'https://new.example',
        'https://shop.example',
      ]);
      var shop = read.frames.whereType<Id3UserUrlFrame>().single;
      expect(shop.description, 'Shop');
      expect(shop.url, 'https://x');
      // The main WXXX wins and both go when cleared.
      read.frames.add(const Id3UserUrlFrame(url: 'https://main.example'));
      expect(read.getField(AudioTagField.url), 'https://main.example');
      read.setField(AudioTagField.url, null);
      expect(read.getField(AudioTagField.url), isNull);
      expect(read.frames.map((frame) => frame.id), ['WCOM', 'WXXX']);
    });

    test('lyrics: the USLT without description first, language kept', () {
      var tag = Id3Tag()
        ..frames.addAll([
          const Id3CommentFrame(
            id: 'USLT',
            language: 'fra',
            description: 'Traduction',
            text: 'Texte',
          ),
          const Id3CommentFrame(id: 'USLT', language: 'fra', text: 'Paroles'),
        ]);
      expect(tag.getField(AudioTagField.lyrics), 'Paroles');
      tag.setField(AudioTagField.lyrics, 'Nouvelles paroles');
      var read = Id3Tag.decode(tag.encode())!;
      expect(read.lyrics!.language, 'fra');
      expect(read.getField(AudioTagField.lyrics), 'Nouvelles paroles');
      expect(
        read.frames.whereType<Id3CommentFrame>().first.description,
        'Traduction',
      );
    });

    test('user texts (TXXX)', () {
      var tag = Id3Tag()
        ..setField(AudioTagField.title, 'Title')
        ..setUserText('Mood', 'Joyeux')
        ..setUserText('Tempo', 'Lent');
      tag.setUserText('Mood', 'Calme');
      var read = Id3Tag.decode(tag.encode())!;
      expect(read.getUserText('Mood'), 'Calme');
      expect(read.getUserText('mood'), isNull);
      expect(
        read.userTexts.map((frame) => '${frame.description}=${frame.value}'),
        ['Mood=Calme', 'Tempo=Lent'],
      );
      read.setUserText('Mood', '');
      expect(read.userTexts.single.description, 'Tempo');
    });

    test('extended header skipped', () {
      // ID3v2.3: size (6, not counting itself), flags, padding size.
      var bytes = tagBytes(3, [
        ...uint32(6),
        0,
        0,
        ...uint32(0),
        ...frame('TIT2', latin1Text('Title')),
      ], flags: 0x40);
      expect(Id3Tag.decode(bytes)!.getField(AudioTagField.title), 'Title');
    });

    test('truncated frame stops the reading', () {
      var bytes = tagBytes(3, [
        ...frame('TIT2', latin1Text('Title')),
        ...'TALB'.codeUnits,
        ...uint32(1000),
        0,
        0,
        1,
      ]);
      var tag = Id3Tag.decode(bytes)!;
      expect(tag.frames.map((frame) => frame.id), ['TIT2']);
    });
  });

  group('genre', () {
    test('ID3v1 list', () {
      expect(id3v1Genres.length, 192);
      expect(id3v1GenreName(0), 'Blues');
      expect(id3v1GenreName(17), 'Rock');
      expect(id3v1GenreName(80), 'Folk');
      expect(id3v1GenreName(147), 'Synthpop');
      expect(id3v1GenreName(191), 'Psybient');
      expect(id3v1GenreName(255), isNull);
      expect(id3v1GenreIndex('rock'), 17);
      expect(id3v1GenreIndex('Not a genre'), isNull);
    });

    test('text forms', () {
      expect(id3GenreText('Rock'), 'Rock');
      expect(id3GenreText('(17)'), 'Rock');
      expect(id3GenreText('17'), 'Rock');
      expect(id3GenreText('(17)Hard'), 'Hard');
      expect(id3GenreText('(17)(8)'), 'Rock / Jazz');
      expect(id3GenreText('(RX)'), 'Remix');
      expect(id3GenreText('((Weird)'), '(Weird)');
      expect(id3GenreText('2026'), '2026');
    });

    test('2.4 values', () {
      var tag = Id3Tag(
        version: 4,
        frames: [
          Id3TextFrame('TCON', ['17', 'Chanson']),
        ],
      );
      expect(tag.getField(AudioTagField.genre), 'Rock / Chanson');
    });
  });

  group('AudioTagNamePattern', () {
    test('fields', () {
      expect(
        AudioTagNamePattern('{track} - {Album Artist} {album_artist}').fields,
        [AudioTagField.track, AudioTagField.albumArtist],
      );
      expect(() => AudioTagNamePattern('{tilte}'), throwsFormatException);
      expect(() => AudioTagNamePattern('{title'), throwsFormatException);
    });

    test('parse', () {
      var pattern = AudioTagNamePattern('{track} - {title}');
      expect(pattern.parse('03 - Intro'), {
        AudioTagField.track: '3',
        AudioTagField.title: 'Intro',
      });
      expect(pattern.parse('03-Intro - Live'), {
        AudioTagField.track: '3',
        AudioTagField.title: 'Intro - Live',
      });
      expect(pattern.parse('Intro'), isNull);
      expect(pattern.parse('A - Intro'), isNull);
      expect(
        AudioTagNamePattern(
          '{artist} - {album} - {*} - {title}',
        ).parse('Fanfare - Live 2026 - CD1 - Été'),
        {
          AudioTagField.artist: 'Fanfare',
          AudioTagField.album: 'Live 2026',
          AudioTagField.title: 'Été',
        },
      );
      expect(AudioTagNamePattern('{year} {title}').parse('2026 Concert'), {
        AudioTagField.year: '2026',
        AudioTagField.title: 'Concert',
      });
      expect(AudioTagNamePattern('{disc}.{track} {title}').parse('1.07 X'), {
        AudioTagField.disc: '1',
        AudioTagField.track: '7',
        AudioTagField.title: 'X',
      });
    });

    test('format', () {
      var pattern = AudioTagNamePattern('{track} - {artist} - {title}');
      String? Function(AudioTagField) fields(Map<AudioTagField, String> map) =>
          (field) => map[field];
      expect(
        pattern.format(
          fields({
            AudioTagField.track: '3/12',
            AudioTagField.artist: 'AC/DC',
            AudioTagField.title: 'Title: "Live" <1>?',
          }),
        ),
        "03 - AC-DC - Title - 'Live' 1",
      );
      expect(pattern.format(fields({AudioTagField.title: 'Intro'})), 'Intro');
      expect(pattern.format(fields({})), '');
      expect(
        AudioTagNamePattern('{track} {title}').format(
          fields({AudioTagField.track: '7/120', AudioTagField.title: 'X'}),
        ),
        '007 X',
      );
      expect(
        AudioTagNamePattern('{year} {title}').format(
          fields({AudioTagField.year: '2026-12-15', AudioTagField.title: 'X.'}),
        ),
        '2026 X',
      );
      expect(
        AudioTagNamePattern(
          '{title}',
        ).format(fields({AudioTagField.title: 'a' * 300})).length,
        audioTagFileNameMaxLength,
      );
    });

    test('audioTagFileNameText', () {
      expect(audioTagFileNameText(' a\tb / c\\d|e '), 'a b - c-d-e');
      expect(audioTagFileNameText('*?<>'), '');
    });
  });

  test('audioTagImageMimeType', () {
    expect(audioTagImageMimeType([0xff, 0xd8, 0xff, 0xe0]), 'image/jpeg');
    expect(
      audioTagImageMimeType([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]),
      'image/png',
    );
    expect(audioTagImageMimeType('GIF89a'.codeUnits), 'image/gif');
    expect(
      audioTagImageMimeType('RIFF\x00\x00\x00\x00WEBP'.codeUnits),
      'image/webp',
    );
    expect(audioTagImageMimeType([1, 2, 3]), isNull);
  });
}

/// The content of the first frame [id] of the encoded tag [bytes].
List<int> _rawFrame(Uint8List bytes, String id, {bool syncsafeSize = false}) {
  var pos = 10;
  while (pos + 10 <= bytes.length) {
    var frameId = String.fromCharCodes(bytes.sublist(pos, pos + 4));
    var size = syncsafeSize
        ? (bytes[pos + 4] << 21 |
              bytes[pos + 5] << 14 |
              bytes[pos + 6] << 7 |
              bytes[pos + 7])
        : (bytes[pos + 4] << 24 |
              bytes[pos + 5] << 16 |
              bytes[pos + 6] << 8 |
              bytes[pos + 7]);
    if (frameId == id) {
      return bytes.sublist(pos + 10, pos + 10 + size);
    }
    pos += 10 + size;
  }
  throw StateError('$id not found');
}
