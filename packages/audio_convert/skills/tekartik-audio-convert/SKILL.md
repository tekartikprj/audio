---
name: tekartik-audio-convert
description: >-
  Use when converting audio files (WAV, FLAC, AIFF...) to MP3 in dart, when
  copying the tags of audio files to others (another folder, another format),
  matching audio files by name, title or track number, or resizing and
  converting a cover image, with tekartik_audio_convert: audioConvertPlan,
  AudioConvertItem, AudioConverter (convert, convertAll), AudioConvertResult,
  AudioConvertException, AudioEncoder, AudioEncoderFfmpeg, audioFindFfmpeg,
  AudioConvertOptions, audioConvertBitrates, audioConvertDefaultFolder,
  audioConvertIsSource, audioConvertSourceExtensions, audioTagSourcesOf,
  AudioTagSource, audioTagCopyPlan, AudioTagCopyItem, AudioTagCopier (copyTo,
  newId3Tag), audioTagCopy, audioTagIsEncodingValue, audioTagMatch,
  AudioTagMatchKind, AudioTrackName, audioCoverConvert, AudioCoverOptions,
  AudioCoverFormat, AudioCoverImage and the audio_convert command line tool.
---

# Audio files to MP3, tags copied (tekartik_audio_convert)

Converts through the `ffmpeg` command (LAME), tags with `tekartik_audio_tag`
(see its skill for the tags themselves).

## Guidelines

* Git dependency (not on pub.dev): url
  `https://github.com/tekartikprj/audio`, path `packages/audio_convert`.
* Two imports: `audio_convert.dart` (pure Dart: plan, tags, covers, on a
  fs_shim `FileSystem`) and `audio_convert_io.dart` (VM:
  `AudioEncoderFfmpeg`). ffmpeg is not shipped: `audioFindFfmpeg()` is null
  when it is missing, say so to the user.
* Convert in two steps: `audioConvertPlan(fs, sources, outputFolder: ...,
  tagSources: ..., overwrite: false)` writes nothing and answers an
  `AudioConvertItem` per file (`output`, `tagSource`, `matchKind`, `problem`
  when it is left), to show first; then `AudioConverter(fs: fs, encoder: const
  AudioEncoderFfmpeg()).convertAll(plan, options: ..., onStart: ...,
  isCancelled: ...)` answers an `AudioConvertResult` per file tried (an
  `error` does not stop the others; a cancel stops after the file being
  converted).
* `tagSources` is `await audioTagSourcesOf(fs, folder)`; without it, or when
  no file matches, the file keeps its own tags (a WAV file has none).
* Matching (`audioTagMatch`): the name (or number and title), else the title,
  else the track number alone (`AudioTagMatchKind.track`: the titles differ,
  show it to the user); null rather than a guess.
* Tags only: `audioTagCopyPlan(paths, sources)`, then
  `AudioTagCopier(fs: fs).copyTo(path, source.tags, cover: ...)`. What the
  source does not have is kept in the file; `cover: null` leaves its pictures.
  Keep one `AudioTagCopier` for an album: its cover is converted once. It
  refuses a WAV file: never write a tag there with `audioFileWriteTag`, it
  would put an ID3 tag before the `RIFF` header.
* `audioTagCopy(from, to)` on tags in memory, any format to any other; the
  encoder, ReplayGain and gapless values are left out
  (`audioTagIsEncodingValue`).
* Covers: `audioCoverConvert(bytes, AudioCoverOptions(maxSize: 600, format:
  AudioCoverFormat.jpeg, quality: 90))`; the same bytes come back when the
  image fits already, a `FormatException` when it is not an image. It takes
  up to a second: off the UI thread (`Isolate.run`, `compute`);
  `AudioTagCopier` and `AudioConverter` do it.
* Tests: implement `AudioEncoder` with a fake writing a few bytes in a
  `newFileSystemMemory()`.
* Command line: `dart run tekartik_audio_convert:audio_convert mp3 -b 192
  --tags <tagged folder> [--out <folder>] [--cover-size 600] [--cover-format
  jpeg] [-n] <file or folder>...`, and `tags --from <tagged folder> [-n]
  <file or folder>...`.
