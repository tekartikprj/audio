import 'package:fs_shim/fs_shim.dart';
import 'package:tekartik_audio_tag/audio_tag.dart';

import 'options.dart';
import 'plan.dart';
import 'tag_copy.dart';

/// A sound that could not be converted, for the user.
class AudioConvertException implements Exception {
  /// Why.
  final String message;

  /// Not converted: [message].
  const AudioConvertException(this.message);

  @override
  String toString() => message;
}

/// Encodes sounds as MP3 files: `AudioEncoderFfmpeg`, or a fake one in tests.
abstract interface class AudioEncoder {
  /// Writes the sound of the file [source] in [output], an MP3 of a constant
  /// [bitrate] (kbit/s) without tags, replacing the file there; throws an
  /// [AudioConvertException] when it cannot.
  Future<void> encodeMp3(String source, String output, {required int bitrate});
}

/// What became of a file: converted, or its [error].
class AudioConvertResult {
  /// The file.
  final AudioConvertItem item;

  /// Why it was not converted, null when it was.
  final Object? error;

  /// The result of [item].
  const AudioConvertResult(this.item, {this.error});
}

/// Converts the files of a plan one after the other: encoded, tagged, then
/// given their name, so that a file seen in the output folder is complete.
class AudioConverter {
  /// The file system of the files.
  final FileSystem fs;

  /// Encodes the sounds.
  final AudioEncoder encoder;

  final AudioTagCopier _tags;

  /// A converter reading and writing in [fs] (the one of [encoder]).
  AudioConverter({required this.fs, required this.encoder})
    : _tags = AudioTagCopier(fs: fs);

  /// Converts [item]; throws when it cannot, nothing written.
  Future<void> convert(
    AudioConvertItem item, {
    AudioConvertOptions options = const AudioConvertOptions(),
  }) async {
    var problem = item.problem;
    if (problem != null) {
      throw AudioConvertException(problem);
    }
    var tags = item.tagSource?.tags;
    if (tags == null && audioFileHasExtension(item.source)) {
      tags = await audioFileReadTags(fs.file(item.source));
    }
    var tag = tags == null
        ? null
        : await _tags.newId3Tag(tags, cover: options.cover);
    await fs.directory(fs.path.dirname(item.output)).create(recursive: true);
    var temp = fs.file('${item.output}.converting');
    try {
      await encoder.encodeMp3(item.source, temp.path, bitrate: options.bitrate);
      if (tag != null && tag.frames.isNotEmpty) {
        await audioFileWriteTag(temp, tag);
      }
      // Again: the conversion took a while.
      if (!item.overwrite && await fs.file(item.output).exists()) {
        throw const AudioConvertException('Already there');
      }
      await temp.rename(item.output);
    } catch (e, st) {
      try {
        await temp.delete();
      } catch (_) {
        // Not created.
      }
      Error.throwWithStackTrace(e, st);
    }
  }

  /// Converts the files of [plan] without problem, in order; answers one
  /// result per file tried.
  ///
  /// [onStart] is called before each file with the number of files done;
  /// [isCancelled], asked at the same time, stops there.
  Future<List<AudioConvertResult>> convertAll(
    List<AudioConvertItem> plan, {
    AudioConvertOptions options = const AudioConvertOptions(),
    void Function(AudioConvertItem item, int done)? onStart,
    bool Function()? isCancelled,
  }) async {
    var results = <AudioConvertResult>[];
    for (var item in plan) {
      if (item.problem != null) {
        continue;
      }
      if (isCancelled?.call() ?? false) {
        break;
      }
      onStart?.call(item, results.length);
      try {
        await convert(item, options: options);
        results.add(AudioConvertResult(item));
      } catch (e) {
        results.add(AudioConvertResult(item, error: e));
      }
    }
    return results;
  }
}
