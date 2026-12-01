/// Widgets of `tekartik_audio_waveform`: [AudioWaveformView] (a waveform
/// as an audio editor draws it, a playhead, seeking), the player row
/// [AudioWaveformPlayerView] over the app's own playback, and
/// [AudioPlaybackPositionBuilder] moving a playhead while it plays.
library;

export 'src/waveform_player_view.dart'
    show AudioPlaybackPositionBuilder, AudioWaveformPlayerView;
export 'src/waveform_view.dart'
    show AudioWaveformStyle, AudioWaveformView, audioWaveformTimeText;
