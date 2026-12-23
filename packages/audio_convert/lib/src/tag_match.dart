import 'package:path/path.dart' as p;
import 'package:tekartik_app_text/diacritic.dart';

final _discTrack = RegExp(
  r'^\s*(\d{1,2})[-.](\d{2,3})(?:\s*[-._)]+\s*|\s+)(\S.*)$',
);
final _track = RegExp(r'^\s*(\d{1,3})(?:\s*[-._)]+\s*|\s+)(\S.*)$');
final _trackOnly = RegExp(r'^\s*(\d{1,3})\s*$');
final _combining = RegExp('[\u0300-\u036f]');
final _notWord = RegExp(r'[^\p{L}\p{N}]+', unicode: true);

/// [text] compared whatever its case, accents (composed or not, `œ` as `oe`),
/// apostrophes and punctuation.
String _key(String text) => text
    .removeDiacritics()
    .toLowerCase()
    .replaceAll(_combining, '')
    .replaceAll(_notWord, ' ')
    .trim();

/// What the name of an audio file tells of its track: `01 - Intro.wav`.
class AudioTrackName {
  /// The file name, without its folder and its extension.
  final String name;

  /// The disc number of a `1-07 Title` name, null when absent.
  final int? disc;

  /// The track number the name starts with, null when absent.
  final int? track;

  /// The title: the name after its numbers, empty for `01.wav`.
  final String title;

  /// The title of its tags, null when unknown.
  final String? tagTitle;

  AudioTrackName._(
    this.name, {
    this.disc,
    this.track,
    required this.title,
    this.tagTitle,
  });

  /// The name of the file at [path]; [tagTitle] and [tagTrack] (`3/12`) are
  /// those of its tags when known, [tagTrack] is used for a name without
  /// number.
  factory AudioTrackName(String path, {String? tagTitle, String? tagTrack}) {
    var name = p.basenameWithoutExtension(path);
    var match = _discTrack.firstMatch(name);
    if (match != null) {
      return AudioTrackName._(
        name,
        disc: int.parse(match.group(1)!),
        track: int.parse(match.group(2)!),
        title: match.group(3)!,
        tagTitle: tagTitle,
      );
    }
    match = _track.firstMatch(name);
    if (match != null) {
      return AudioTrackName._(
        name,
        track: int.parse(match.group(1)!),
        title: match.group(2)!,
        tagTitle: tagTitle,
      );
    }
    match = _trackOnly.firstMatch(name);
    return AudioTrackName._(
      name,
      track: int.tryParse(
        match?.group(1) ?? tagTrack?.split('/').first.trim() ?? '',
      ),
      title: match == null ? name : '',
      tagTitle: tagTitle,
    );
  }

  late final String _nameKey = _key(name);
  late final Set<String> _titleKeys = {
    _key(title),
    _key(tagTitle ?? ''),
  }.difference({''});

  bool _sameTrack(AudioTrackName other) =>
      track != null &&
      track == other.track &&
      (disc == null || other.disc == null || disc == other.disc);

  @override
  String toString() => 'AudioTrackName(${[?disc, ?track, title].join(', ')})';
}

/// How a file was matched to another one, the surest first.
enum AudioTagMatchKind {
  /// The same file name, or the same number and title (case, accents and
  /// punctuation ignored).
  name,

  /// The same title, another number or none.
  title,

  /// The same track number only: the titles differ, to check.
  track,
}

/// The file matched: its index in the sources, and how.
typedef AudioTagMatch = ({int source, AudioTagMatchKind kind});

/// Finds for each of [targets] the file of [sources] of the same track: the
/// one of the same name, else of the same title, else of the same track number
/// when it is the only one and no other file has a better claim to it. Null
/// when none, or when it cannot tell.
///
/// Several targets may match one source when they are the same track
/// (`01 - Intro.wav` and `01 - Intro.flac`).
List<AudioTagMatch?> audioTagMatch(
  List<AudioTrackName> targets,
  List<AudioTrackName> sources,
) {
  List<int> where(bool Function(AudioTrackName source) test) => [
    for (var i = 0; i < sources.length; i++)
      if (test(sources[i])) i,
  ];
  AudioTagMatch? byText(AudioTrackName target) {
    var found = target._nameKey.isEmpty
        ? const <int>[]
        : where((source) => source._nameKey == target._nameKey);
    if (found.isNotEmpty) {
      // Several: the same track in several formats.
      return (source: found.first, kind: AudioTagMatchKind.name);
    }
    found = where(
      (source) => source._titleKeys.intersection(target._titleKeys).isNotEmpty,
    );
    if (found.length > 1) {
      // The same title twice (a reprise): the one of the same number.
      found = found.where((i) => target._sameTrack(sources[i])).toList();
    }
    return found.length == 1
        ? (
            source: found.single,
            kind: target._sameTrack(sources[found.single])
                ? AudioTagMatchKind.name
                : AudioTagMatchKind.title,
          )
        : null;
  }

  var matches = [for (var target in targets) byText(target)];
  var claimed = {for (var match in matches) ?match?.source};
  // By number: the targets of each source not claimed yet.
  var byTrack = <int, List<int>>{};
  for (var i = 0; i < targets.length; i++) {
    if (matches[i] == null) {
      var found = where(targets[i]._sameTrack);
      if (found.length == 1 && !claimed.contains(found.single)) {
        (byTrack[found.single] ??= []).add(i);
      }
    }
  }
  byTrack.forEach((source, indexes) {
    var titles = {for (var i in indexes) _key(targets[i].title)};
    if (titles.length == 1) {
      for (var i in indexes) {
        matches[i] = (source: source, kind: AudioTagMatchKind.track);
      }
    }
  });
  return matches;
}
