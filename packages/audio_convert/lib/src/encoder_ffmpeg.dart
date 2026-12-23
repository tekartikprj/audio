import 'dart:io';
import 'dart:isolate';

import 'package:path/path.dart' as p;
import 'package:process_run/shell.dart';

import 'converter.dart';

/// Where Homebrew and MacPorts put commands: not in the PATH of a macOS app
/// started from the Finder.
const _macOSFolders = ['/opt/homebrew/bin', '/usr/local/bin', '/opt/local/bin'];

/// The path of the `ffmpeg` command, null when it is not installed.
String? audioFindFfmpeg() {
  var path = whichSync('ffmpeg');
  if (path == null && Platform.isMacOS) {
    for (var folder in _macOSFolders) {
      var candidate = p.join(folder, 'ffmpeg');
      if (File(candidate).existsSync()) {
        return candidate;
      }
    }
  }
  return path;
}

/// Encodes with the `ffmpeg` command (libmp3lame, LAME), which reads every
/// sound. A sound at a rate an MP3 cannot have (88.2, 96 kHz...) is resampled,
/// one of more than two channels mixed in stereo.
class AudioEncoderFfmpeg implements AudioEncoder {
  /// The path of the command, null for the one installed ([audioFindFfmpeg],
  /// looked up at each use).
  final String? ffmpegPath;

  /// An encoder running [ffmpegPath], the `ffmpeg` installed by default.
  const AudioEncoderFfmpeg({this.ffmpegPath});

  @override
  Future<void> encodeMp3(
    String source,
    String output, {
    required int bitrate,
  }) async {
    var ffmpeg = ffmpegPath ?? audioFindFfmpeg();
    if (ffmpeg == null) {
      throw const AudioConvertException('ffmpeg is not installed');
    }
    var arguments = [
      ...['-v', 'error', '-nostdin', '-y'],
      // Absolute: `a:b.wav` would be read as a protocol.
      ...['-i', p.absolute(source)],
      // The sound only: the tags are written apart.
      ...['-map', '0:a:0', '-map_metadata', '-1', '-map_chapters', '-1'],
      ...['-c:a', 'libmp3lame', '-b:a', '${bitrate}k'],
      ...['-id3v2_version', '0', '-f', 'mp3', p.absolute(output)],
    ];
    // In an isolate: starting a process forks the whole app, its window
    // frozen meanwhile when done from its isolate.
    var error = await Isolate.run(() => _run(ffmpeg, arguments));
    if (error != null) {
      throw AudioConvertException(error);
    }
  }
}

/// Runs ffmpeg; answers what it says when it fails, null when it works.
Future<String?> _run(String ffmpeg, List<String> arguments) async {
  ProcessResult result;
  try {
    result = await Shell(
      verbose: false,
      throwOnError: false,
    ).runExecutableArguments(ffmpeg, arguments);
  } catch (e) {
    return '$ffmpeg cannot run: $e';
  }
  if (result.exitCode == 0) {
    return null;
  }
  var error = result.errText.trim();
  return 'ffmpeg failed (${result.exitCode})${error.isEmpty ? '' : ': $error'}';
}
