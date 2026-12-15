import 'dart:typed_data';

import 'audio_tag.dart';
import 'id3_genres.dart';

/// A frame of an ID3v2 tag: one piece of information (the title, a picture,
/// a comment...), named by its 4 character [id] (`TIT2`, `APIC`, `COMM`).
///
/// The frames this package understands are [Id3TextFrame],
/// [Id3UserTextFrame], [Id3CommentFrame], [Id3PictureFrame], [Id3UrlFrame] and
/// [Id3UserUrlFrame]; any other is an [Id3UnknownFrame], written back as it
/// was read.
abstract class Id3Frame {
  /// The frame id, 4 characters (ID3v2.3 and 2.4 ids, the ids of an ID3v2.2
  /// tag are converted when read).
  final String id;

  /// A frame of [id].
  const Id3Frame(this.id);
}

/// A text frame (`T...` but `TXXX`): the title (`TIT2`), the artist
/// (`TPE1`), the album (`TALB`), the track (`TRCK`)...
class Id3TextFrame extends Id3Frame {
  /// The values: one, or several in an ID3v2.4 tag (separated by nulls).
  final List<String> values;

  /// A text frame of [id] holding [values].
  Id3TextFrame(super.id, List<String> values)
    : values = List.unmodifiable(values);

  /// A text frame of [id] holding a single [text].
  Id3TextFrame.text(String id, String text) : this(id, [text]);

  /// The values joined by `/` (the separator of ID3v2.3).
  String get text => values.join('/');

  @override
  String toString() => '$id: $text';
}

/// A user defined text frame (`TXXX`): a value named by its description
/// (ffmpeg writes the comment as `TXXX` `comment`).
class Id3UserTextFrame extends Id3Frame {
  /// The name of the value, telling apart the `TXXX` frames.
  final String description;

  /// The value.
  final String value;

  /// A user text frame naming [value] by [description].
  const Id3UserTextFrame({required this.description, required this.value})
    : super('TXXX');

  @override
  String toString() => 'TXXX[$description]: $value';
}

/// A link (`W...` but `WXXX`): the official page of the artist (`WOAR`), of
/// the file (`WOAF`), the copyright (`WCOP`)...
class Id3UrlFrame extends Id3Frame {
  /// The address (ISO-8859-1).
  final String url;

  /// A link frame of [id] to [url].
  const Id3UrlFrame(super.id, this.url);

  @override
  String toString() => '$id: $url';
}

/// A user defined link (`WXXX`): an address named by its description (empty
/// for the main one).
class Id3UserUrlFrame extends Id3Frame {
  /// The name of the link, telling apart the `WXXX` frames.
  final String description;

  /// The address (ISO-8859-1).
  final String url;

  /// A user link to [url] named by [description].
  const Id3UserUrlFrame({this.description = '', required this.url})
    : super('WXXX');

  @override
  String toString() => 'WXXX[$description]: $url';
}

/// A comment (`COMM`) or unsynchronised lyrics (`USLT`): a language, a short
/// description telling apart several frames of the same id (empty for the
/// main comment) and the text.
class Id3CommentFrame extends Id3Frame {
  /// The language, 3 letters of ISO-639-2 (`eng`, `fra`), `XXX` if unknown.
  final String language;

  /// The content descriptor, empty for the main comment.
  final String description;

  /// The text.
  final String text;

  /// A comment (or lyrics with [id] `USLT`).
  const Id3CommentFrame({
    String id = 'COMM',
    this.language = 'eng',
    this.description = '',
    required this.text,
  }) : super(id);

  @override
  String toString() => '$id[$language,$description]: $text';
}

/// The picture types of an attached picture (`APIC`).
abstract final class Id3PictureType {
  /// Other.
  static const other = 0;

  /// 32x32 pixels file icon (PNG only).
  static const fileIcon = 1;

  /// Other file icon.
  static const otherFileIcon = 2;

  /// Cover (front): the picture players show.
  static const coverFront = 3;

  /// Cover (back).
  static const coverBack = 4;

  /// The names of the types, by type (0 to 20).
  static const names = <String>[
    'Other',
    'File icon',
    'Other file icon',
    'Cover (front)',
    'Cover (back)',
    'Leaflet page',
    'Media',
    'Lead artist',
    'Artist',
    'Conductor',
    'Band',
    'Composer',
    'Lyricist',
    'Recording location',
    'During recording',
    'During performance',
    'Video screen capture',
    'A bright coloured fish',
    'Illustration',
    'Band logotype',
    'Publisher logotype',
  ];

  /// The name of [type], `Type <n>` when unknown.
  static String name(int type) =>
      type >= 0 && type < names.length ? names[type] : 'Type $type';
}

/// An attached picture (`APIC`): a cover, an artist photo...
class Id3PictureFrame extends Id3Frame implements AudioTagPicture {
  /// The MIME type of [data]: `image/jpeg` or `image/png` (read by every
  /// player), `-->` when [data] is a link.
  @override
  final String mimeType;

  /// The type of picture, one of [Id3PictureType] (3 = front cover).
  @override
  final int pictureType;

  /// A short description, may be empty.
  @override
  final String description;

  /// The image file bytes.
  @override
  final Uint8List data;

  /// An attached picture of [data] in [mimeType], a front cover by default.
  Id3PictureFrame({
    required this.mimeType,
    this.pictureType = Id3PictureType.coverFront,
    this.description = '',
    required this.data,
  }) : super('APIC');

  @override
  String toString() =>
      'APIC[${Id3PictureType.name(pictureType)},$mimeType,'
      '$description]: ${data.length} bytes';
}

/// A frame this package does not decode, kept as read and written back
/// unchanged in a tag of the same [version].
class Id3UnknownFrame extends Id3Frame {
  /// The major version of the tag it was read from (2, 3 or 4): the frame is
  /// written only in a tag of that version.
  final int version;

  /// The status flags (first flag byte, 0 in ID3v2.2).
  final int statusFlags;

  /// The format flags (second flag byte, without unsynchronisation).
  final int formatFlags;

  /// The frame content, resynchronised.
  final Uint8List data;

  /// A frame of [id] kept as [data].
  Id3UnknownFrame(
    super.id, {
    required this.version,
    this.statusFlags = 0,
    this.formatFlags = 0,
    required this.data,
  });

  /// True when the frame asks to be dropped once the tag is changed and its
  /// meaning unknown (tag alter preservation flag).
  bool get discardOnTagChange =>
      (version == 3 && statusFlags & 0x80 != 0) ||
      (version == 4 && statusFlags & 0x40 != 0);

  @override
  String toString() => '$id: ${data.length} bytes';
}

/// The readable genre of a genre frame (`TCON`), its values joined by ` / `.
String id3GenreOfValues(List<String> values) =>
    values.map(id3GenreText).where((text) => text.isNotEmpty).join(' / ');
