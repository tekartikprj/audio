import 'package:tekartik_audio_convert/audio_convert.dart';
import 'package:test/test.dart';

void main() {
  test('AudioTrackName', () {
    (int?, int?, String) parse(String path) {
      var name = AudioTrackName(path);
      return (name.disc, name.track, name.title);
    }

    expect(parse('/a/01 - Matin.wav'), (null, 1, 'Matin'));
    expect(parse('07. Au bord de la mer.flac'), (null, 7, 'Au bord de la mer'));
    expect(parse('3_Title'), (null, 3, 'Title'));
    expect(parse('12 Night boat.mp3'), (null, 12, 'Night boat'));
    expect(parse('2-07 Title.mp3'), (2, 7, 'Title'));
    expect(parse('04.wav'), (null, 4, ''));
    expect(parse('Café.wav'), (null, null, 'Café'));
    expect(parse('2Pac.wav'), (null, null, '2Pac'));
    expect(AudioTrackName('Matin.mp3', tagTrack: '3/13').track, 3);
    expect(AudioTrackName('01 - Matin.mp3', tagTrack: '3/13').track, 1);
  });

  List<(int, AudioTagMatchKind)?> match(
    List<String> targets,
    List<AudioTrackName> sources,
  ) => [
    for (var found in audioTagMatch([
      for (var target in targets) AudioTrackName(target),
    ], sources))
      if (found == null) null else (found.source, found.kind),
  ];

  test('the same name: apostrophes, accents, ligatures, case', () {
    expect(
      match(
        [
          '10 - D’ici ou d’ailleurs.wav',
          '06 - Grand cœur.wav',
          '03 - Cafe\u0301.wav',
        ],
        [
          AudioTrackName('03 - Café.mp3'),
          AudioTrackName('06 - grand coeur.mp3'),
          AudioTrackName("10 - D'ici ou d'ailleurs.mp3"),
        ],
      ),
      [
        (2, AudioTagMatchKind.name),
        (1, AudioTagMatchKind.name),
        (0, AudioTagMatchKind.name),
      ],
    );
  });

  test('the title wins over the number', () {
    // The order changed: 03 is another track in the sources.
    expect(
      match(
        ['03 - Café.wav', '04 - Bonus.wav', 'Matin.wav', '05 - Live.wav'],
        [
          AudioTrackName('03 - Matin.mp3'),
          AudioTrackName('04 - Café.mp3'),
          AudioTrackName('track5.mp3', tagTitle: 'Encore', tagTrack: '5/5'),
        ],
      ),
      [
        (1, AudioTagMatchKind.title),
        // 04 is Café, already found: not the tags of the bonus.
        null,
        (0, AudioTagMatchKind.title),
        (2, AudioTagMatchKind.track),
      ],
    );
  });

  test('two files of one track, two tracks of one number', () {
    var sources = [
      AudioTrackName('01 - One.mp3'),
      AudioTrackName('02 - Intro.mp3'),
      AudioTrackName('09 - Intro.mp3'),
      AudioTrackName('03.mp3'),
    ];
    expect(match(['01 - One.wav', '01 - One.flac'], sources), [
      (0, AudioTagMatchKind.name),
      (0, AudioTagMatchKind.name),
    ]);
    // A title twice: the number tells, else it cannot tell.
    expect(match(['9. Intro.wav', 'Intro.wav'], sources), [
      (2, AudioTagMatchKind.name),
      null,
    ]);
    expect(match(['03 - A.wav', '03 - B.wav'], sources), [null, null]);
    expect(match(['03 - A.wav', '03 - A.flac'], sources), [
      (3, AudioTagMatchKind.track),
      (3, AudioTagMatchKind.track),
    ]);
  });
}
