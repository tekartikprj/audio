/// Reads the samples of a WAV stream as they come (PCM of 8 to 32 bits,
/// float of 32 or 64 bits, a data chunk of unknown size): long files
/// without keeping them in memory.
library;

export 'src/wav_stream.dart'
    show WavSampleChunk, WavStreamFormat, wavSampleChunks;
