import 'package:path/path.dart' as p;

import 'audio_cover.dart';

/// The constant bitrates of an MP3 offered, in kbit/s, the best first.
const audioConvertBitrates = <int>[320, 256, 224, 192, 160, 128, 112, 96, 64];

/// The extensions of the files converted when a folder is given (lower case,
/// with the dot): the lossless ones.
const audioConvertSourceExtensions = <String>{'.wav', '.flac', '.aif', '.aiff'};

/// True when [path] has one of [audioConvertSourceExtensions], case ignored.
bool audioConvertIsSource(String path) =>
    audioConvertSourceExtensions.contains(p.extension(path).toLowerCase());

/// How files are converted: an MP3 of a constant [bitrate], its [cover].
class AudioConvertOptions {
  /// The constant bitrate in kbit/s, one of [audioConvertBitrates].
  final int bitrate;

  /// What the cover (and the other pictures) become.
  final AudioCoverOptions cover;

  /// Options: 192 kbit/s, covers of 1000 pixels at most.
  const AudioConvertOptions({
    this.bitrate = 192,
    this.cover = const AudioCoverOptions(),
  });

  /// `MP3 192`: how a folder of these files is named.
  String get label => 'MP3 $bitrate';

  @override
  String toString() => 'AudioConvertOptions($label, $cover)';
}

/// The format at the end of a folder name: `WAV`, `FLAC 24 bits`.
final _formatSuffix = RegExp(
  r'(?<=^|[\s_-])(wav|flac|aiff?)([\s_-]*\d+[\s_-]*bits?)?$',
  caseSensitive: false,
);

/// Where the files of [folder] converted with [options] go by default: next to
/// it when its name ends with its format (`Album - WAV` or
/// `Album - FLAC 24 bits` gives `Album - MP3 192`), else in it
/// (`Album/MP3 192`). [context] is the path style, the one of the platform by
/// default.
String audioConvertDefaultFolder(
  String folder,
  AudioConvertOptions options, {
  p.Context? context,
}) {
  var path = context ?? p.context;
  var name = path.basename(folder);
  return _formatSuffix.hasMatch(name)
      ? path.join(
          path.dirname(folder),
          name.replaceFirst(_formatSuffix, options.label),
        )
      : path.join(folder, options.label);
}
