/// The genres of ID3v1 by index (0 to 191: the original 80, then the
/// Winamp extensions). ID3v2 tags may refer to them as `(17)` or `17`.
const id3v1Genres = <String>[
  'Blues', 'Classic Rock', 'Country', 'Dance', 'Disco', 'Funk', 'Grunge', //
  'Hip-Hop', 'Jazz', 'Metal', 'New Age', 'Oldies', 'Other', 'Pop', 'R&B',
  'Rap', 'Reggae', 'Rock', 'Techno', 'Industrial', 'Alternative', 'Ska',
  'Death Metal', 'Pranks', 'Soundtrack', 'Euro-Techno', 'Ambient', 'Trip-Hop',
  'Vocal', 'Jazz+Funk', 'Fusion', 'Trance', 'Classical', 'Instrumental',
  'Acid', 'House', 'Game', 'Sound Clip', 'Gospel', 'Noise', 'Alternative Rock',
  'Bass', 'Soul', 'Punk', 'Space', 'Meditative', 'Instrumental Pop',
  'Instrumental Rock', 'Ethnic', 'Gothic', 'Darkwave', 'Techno-Industrial',
  'Electronic', 'Pop-Folk', 'Eurodance', 'Dream', 'Southern Rock', 'Comedy',
  'Cult', 'Gangsta', 'Top 40', 'Christian Rap', 'Pop/Funk', 'Jungle',
  'Native American', 'Cabaret', 'New Wave', 'Psychedelic', 'Rave',
  'Showtunes', 'Trailer', 'Lo-Fi', 'Tribal', 'Acid Punk', 'Acid Jazz', 'Polka',
  'Retro', 'Musical', 'Rock & Roll', 'Hard Rock', 'Folk', 'Folk-Rock',
  'National Folk', 'Swing', 'Fast Fusion', 'Bebop', 'Latin', 'Revival',
  'Celtic', 'Bluegrass', 'Avantgarde', 'Gothic Rock', 'Progressive Rock',
  'Psychedelic Rock', 'Symphonic Rock', 'Slow Rock', 'Big Band', 'Chorus',
  'Easy Listening', 'Acoustic', 'Humour', 'Speech', 'Chanson', 'Opera',
  'Chamber Music', 'Sonata', 'Symphony', 'Booty Bass', 'Primus',
  'Porn Groove', 'Satire', 'Slow Jam', 'Club', 'Tango', 'Samba', 'Folklore',
  'Ballad', 'Power Ballad', 'Rhythmic Soul', 'Freestyle', 'Duet', 'Punk Rock',
  'Drum Solo', 'A capella', 'Euro-House', 'Dance Hall', 'Goa', 'Drum & Bass',
  'Club-House', 'Hardcore', 'Terror', 'Indie', 'BritPop', 'Afro-Punk',
  'Polsk Punk', 'Beat', 'Christian Gangsta Rap', 'Heavy Metal', 'Black Metal',
  'Crossover', 'Contemporary Christian', 'Christian Rock', 'Merengue', 'Salsa',
  'Thrash Metal', 'Anime', 'JPop', 'Synthpop', 'Abstract', 'Art Rock',
  'Baroque', 'Bhangra', 'Big Beat', 'Breakbeat', 'Chillout', 'Downtempo',
  'Dub', 'EBM', 'Eclectic', 'Electro', 'Electroclash', 'Emo', 'Experimental',
  'Garage', 'Global', 'IDM', 'Illbient', 'Industro-Goth', 'Jam Band',
  'Krautrock', 'Leftfield', 'Lounge', 'Math Rock', 'New Romantic', 'Nu-Breakz',
  'Post-Punk', 'Post-Rock', 'Psytrance', 'Shoegaze', 'Space Rock', 'Trop Rock',
  'World Music', 'Neoclassical', 'Audiobook', 'Audio Theatre',
  'Neue Deutsche Welle', 'Podcast', 'Indie Rock', 'G-Funk', 'Dubstep',
  'Garage Rock', 'Psybient',
];

/// The name of genre [index] of ID3v1, null when unknown (255 is "none").
String? id3v1GenreName(int index) =>
    index >= 0 && index < id3v1Genres.length ? id3v1Genres[index] : null;

/// The ID3v1 index of genre [name] (case ignored), null when it is not one
/// of [id3v1Genres].
int? id3v1GenreIndex(String name) {
  var lower = name.trim().toLowerCase();
  for (var i = 0; i < id3v1Genres.length; i++) {
    if (id3v1Genres[i].toLowerCase() == lower) {
      return i;
    }
  }
  return null;
}

final _genreRefRegExp = RegExp(r'^\((\d+|RX|CR)\)');

/// The readable form of one value of an ID3v2 genre frame (TCON): `(17)`,
/// `17` and `(17)Rock` become `Rock`, `(RX)` Remix, `(CR)` Cover; any other
/// text is kept.
String id3GenreText(String value) {
  var text = value;
  var names = <String>[];
  while (true) {
    if (text.startsWith('((')) {
      // An escaped parenthesis: the rest is text.
      text = text.substring(1);
      break;
    }
    var match = _genreRefRegExp.firstMatch(text);
    if (match == null) {
      break;
    }
    var ref = match.group(1)!;
    if (ref == 'RX') {
      names.add('Remix');
    } else if (ref == 'CR') {
      names.add('Cover');
    } else {
      var name = id3v1GenreName(int.parse(ref));
      if (name != null) {
        names.add(name);
      }
    }
    text = text.substring(match.end);
  }
  if (text.isNotEmpty) {
    // A refinement replaces the references it follows.
    var number = int.tryParse(text);
    if (number != null && names.isEmpty) {
      return id3v1GenreName(number) ?? text;
    }
    return text;
  }
  return names.join(' / ');
}
