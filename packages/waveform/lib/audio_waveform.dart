/// Waveform summaries ([AudioWaveform]): built from samples as they come
/// ([AudioWaveformBuilder], [audioWaveformFromWav]), saved as JSON with
/// the duration, read back to draw a sound at any zoom
/// ([AudioWaveform.columns]).
library;

export 'src/waveform.dart'
    show
        AudioWaveform,
        AudioWaveformBuilder,
        AudioWaveformColumn,
        audioWaveformDefaultBlockFrames,
        audioWaveformJsonFormat,
        audioWaveformJsonVersion;
export 'src/waveform_wav.dart' show audioWaveformFromWav;
