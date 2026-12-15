/// The fields of a music tag that the tags of an MP3 file hold, read and
/// written as text by `Id3Tag.getField` / `setField`.
enum AudioTagField {
  /// The title of the track (`TIT2`).
  title,

  /// The artist of the track (`TPE1`).
  artist,

  /// The artist of the album (`TPE2`), what players group albums by.
  albumArtist,

  /// The album (`TALB`).
  album,

  /// The track number, `3` or `3/12` with the number of tracks (`TRCK`).
  track,

  /// The disc number, `1` or `1/2` with the number of discs (`TPOS`).
  disc,

  /// The year (`TYER` in ID3v2.3), or a date `2026-12-15` (`TDRC` in
  /// ID3v2.4).
  year,

  /// The genre (`TCON`), as text: a reference to an ID3v1 genre (`(17)`)
  /// is read as its name.
  genre,

  /// The comment (`COMM` without description), often the description of the
  /// track.
  comment,

  /// The composer (`TCOM`).
  composer,

  /// The tempo in beats per minute (`TBPM`), a whole number as text: `120`.
  bpm,

  /// The copyright message (`TCOP`), `2026 Name` (players show it after a
  /// ©).
  copyright,

  /// A web page about the track (`WXXX` without description, as Mp3tag and
  /// foobar2000 write it; the official artist page `WOAR` when there is
  /// none).
  url,

  /// The lyrics (`USLT`, unsynchronised: the text only).
  lyrics,
}

/// The fields ID3v1 holds: title, artist, album, year, comment, track and
/// genre.
const audioTagId3v1Fields = <AudioTagField>{
  AudioTagField.title,
  AudioTagField.artist,
  AudioTagField.album,
  AudioTagField.year,
  AudioTagField.comment,
  AudioTagField.track,
  AudioTagField.genre,
};
