import 'package:fs_shim/fs_shim.dart';
import 'package:tekartik_audio_tag/audio_tag.dart';

import 'tag_match.dart';

/// An audio file whose tags can be copied to others.
class AudioTagSource {
  /// The path of the file.
  final String path;

  /// Its tags.
  final AudioFileTags tags;

  /// The file at [path] and its [tags].
  const AudioTagSource(this.path, this.tags);
}

/// The tagged audio files (MP3, FLAC, Ogg) of [folder], by name; a file
/// without tags, or whose tags cannot be read, is left out.
Future<List<AudioTagSource>> audioTagSourcesOf(
  FileSystem fs,
  String folder,
) async {
  var paths = <String>[
    await for (var entity in fs.directory(folder).list())
      if (entity is File &&
          audioFileHasExtension(entity.path) &&
          !fs.path.basename(entity.path).startsWith('.'))
        entity.path,
  ]..sort();
  var sources = <AudioTagSource>[];
  for (var path in paths) {
    var tags = await audioFileReadTags(fs.file(path));
    if (tags.hasTags &&
        tags.id3v2Error == null &&
        tags.vorbisCommentError == null) {
      sources.add(AudioTagSource(path, tags));
    }
  }
  return sources;
}

/// One file to convert, planned by [audioConvertPlan].
class AudioConvertItem {
  /// The path of the sound converted.
  final String source;

  /// The path of the file written.
  final String output;

  /// The file its tags come from, null for its own (none for a WAV file).
  final AudioTagSource? tagSource;

  /// How [tagSource] was found, null without one.
  final AudioTagMatchKind? matchKind;

  /// Why the file is not converted (its output is there already...), null
  /// when it is.
  final String? problem;

  /// True when [output] may replace a file already there.
  final bool overwrite;

  /// [source] converted as [output], or left for [problem].
  const AudioConvertItem({
    required this.source,
    required this.output,
    this.tagSource,
    this.matchKind,
    this.problem,
    this.overwrite = false,
  });
}

/// One file whose tags are replaced by those of another, planned by
/// [audioTagCopyPlan].
class AudioTagCopyItem {
  /// The path of the file tagged.
  final String path;

  /// The file its tags come from, null when none matches: left as it is.
  final AudioTagSource? tagSource;

  /// How [tagSource] was found, null without one.
  final AudioTagMatchKind? matchKind;

  /// The file at [path] tagged as [tagSource].
  const AudioTagCopyItem(this.path, {this.tagSource, this.matchKind});
}

List<AudioTagMatch?> _match(List<String> paths, List<AudioTagSource> sources) =>
    audioTagMatch(
      [for (var path in paths) AudioTrackName(path)],
      [
        for (var source in sources)
          AudioTrackName(
            source.path,
            tagTitle: source.tags.getField(AudioTagField.title),
            tagTrack: source.tags.getField(AudioTagField.track),
          ),
      ],
    );

/// Plans the copy to the audio files at [paths] of the tags of [tagSources]
/// (see [audioTagMatch]); a file never matches itself.
List<AudioTagCopyItem> audioTagCopyPlan(
  List<String> paths,
  List<AudioTagSource> tagSources,
) {
  var targets = paths.toSet();
  var sources = [
    for (var source in tagSources)
      if (!targets.contains(source.path)) source,
  ];
  var matches = _match(paths, sources);
  return [
    for (var (i, path) in paths.indexed)
      AudioTagCopyItem(
        path,
        tagSource: switch (matches[i]) {
          var match? => sources[match.source],
          null => null,
        },
        matchKind: matches[i]?.kind,
      ),
  ];
}

/// Plans the conversion of the files at [sources] to MP3 files of the same
/// name in [outputFolder], tagged as the file of [tagSources] of the same
/// track ([audioTagMatch]), else with their own tags.
///
/// A file is left ([AudioConvertItem.problem]) when its output is there
/// already (unless [overwrite]), is the file itself, or is the one of another
/// file.
Future<List<AudioConvertItem>> audioConvertPlan(
  FileSystem fs,
  List<String> sources, {
  required String outputFolder,
  List<AudioTagSource> tagSources = const [],
  bool overwrite = false,
}) async {
  var matches = _match(sources, tagSources);
  // Case ignored: macOS and Windows.
  String key(String path) =>
      fs.path.normalize(fs.path.absolute(path)).toLowerCase();
  var sourceKeys = {for (var source in sources) key(source)};
  var outputs = <String>{};
  var items = <AudioConvertItem>[];
  for (var (i, source) in sources.indexed) {
    var output = fs.path.join(
      outputFolder,
      '${fs.path.basenameWithoutExtension(source)}.mp3',
    );
    var match = matches[i];
    var problem = sourceKeys.contains(key(output))
        ? 'Would replace a file converted'
        : !outputs.add(key(output))
        ? 'Same name as another file'
        : !overwrite && await fs.file(output).exists()
        ? 'Already there'
        : null;
    items.add(
      AudioConvertItem(
        source: source,
        output: output,
        tagSource: match == null ? null : tagSources[match.source],
        matchKind: match?.kind,
        problem: problem,
        overwrite: overwrite,
      ),
    );
  }
  return items;
}
