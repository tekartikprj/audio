/// Converts audio files to MP3, their tags copied from other files, their
/// cover resized: the plan, the tags and the covers in pure Dart, on a
/// fs_shim file system. The encoder is in `audio_convert_io.dart`
/// (`AudioEncoderFfmpeg`).
///
/// ```dart
/// var fs = fileSystemIo;
/// var plan = await audioConvertPlan(
///   fs,
///   ['album WAV/01 - Intro.wav'],
///   outputFolder: 'album MP3 192',
///   tagSources: await audioTagSourcesOf(fs, 'album MP3 320'),
/// );
/// var results = await AudioConverter(
///   fs: fs,
///   encoder: AudioEncoderFfmpeg(),
/// ).convertAll(plan, options: const AudioConvertOptions(bitrate: 192));
/// ```
library;

export 'src/audio_cover.dart'
    show
        AudioCoverFormat,
        AudioCoverImage,
        AudioCoverOptions,
        audioCoverConvert,
        audioCoverDefaultMaxSize,
        audioCoverDefaultQuality;
export 'src/converter.dart'
    show
        AudioConvertException,
        AudioConvertResult,
        AudioConverter,
        AudioEncoder;
export 'src/options.dart'
    show
        AudioConvertOptions,
        audioConvertBitrates,
        audioConvertDefaultFolder,
        audioConvertIsSource,
        audioConvertSourceExtensions;
export 'src/plan.dart'
    show
        AudioConvertItem,
        AudioTagCopyItem,
        AudioTagSource,
        audioConvertPlan,
        audioTagCopyPlan,
        audioTagSourcesOf;
export 'src/tag_copy.dart'
    show AudioTagCopier, audioTagCopy, audioTagIsEncodingValue;
export 'src/tag_match.dart'
    show AudioTagMatch, AudioTagMatchKind, AudioTrackName, audioTagMatch;
