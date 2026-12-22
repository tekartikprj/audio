import 'package:tekartik_wav/wav_stream.dart';

import 'waveform.dart';

/// The waveform of the WAV file in [bytes], read as it comes (a file of
/// any length, a WAV written to a pipe by a decoder), by blocks of
/// [blockFrames] frames, with [meta]. Throws a [FormatException] on what
/// `wavSampleChunks` cannot read.
Future<AudioWaveform> audioWaveformFromWav(
  Stream<List<int>> bytes, {
  int blockFrames = audioWaveformDefaultBlockFrames,
  Map<String, Object?> meta = const {},
}) async {
  AudioWaveformBuilder? builder;
  await for (var chunk in wavSampleChunks(bytes)) {
    builder ??= AudioWaveformBuilder(
      sampleRate: chunk.format.sampleRate,
      channels: chunk.format.channels,
      blockFrames: blockFrames,
    );
    builder.add(chunk.samples);
  }
  return builder?.build(meta: meta) ??
      AudioWaveform.empty(blockFrames: blockFrames).withMeta(meta);
}
