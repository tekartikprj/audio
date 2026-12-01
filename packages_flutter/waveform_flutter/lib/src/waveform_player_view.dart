import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tekartik_audio_waveform/audio_waveform.dart';

import 'waveform_view.dart';

/// A lightweight player row over the app's own playback: a play / stop
/// button, the waveform (the part played, the playhead, a tap to seek),
/// the time (`0:12 / 1:05` while playing, the duration else). The app
/// plays: it gives [playing] and [position] (an
/// [AudioPlaybackPositionBuilder] moves the playhead between its updates)
/// and acts on [onPlay], [onStop] and [onSeek].
class AudioWaveformPlayerView extends StatelessWidget {
  /// The sound, null while it is read (a thin line drawn instead).
  final AudioWaveform? waveform;

  /// Its length when [waveform] is not read yet, if known.
  final Duration? duration;

  /// Whether it plays.
  final bool playing;

  /// Where it plays: the playhead, shown while [playing].
  final Duration position;

  /// Plays from the start (or where it was), the button disabled when null.
  final VoidCallback? onPlay;

  /// Stops.
  final VoidCallback? onStop;

  /// Plays from a time tapped on the waveform, no seeking when null.
  final ValueChanged<Duration>? onSeek;

  /// The height of the waveform.
  final double height;

  /// The colors of the waveform.
  final AudioWaveformStyle? style;

  /// The key of the play / stop button (tests).
  final Key? buttonKey;

  /// The key of the waveform (tests).
  final Key? waveformKey;

  /// A player row.
  const AudioWaveformPlayerView({
    super.key,
    required this.waveform,
    this.duration,
    this.playing = false,
    this.position = Duration.zero,
    this.onPlay,
    this.onStop,
    this.onSeek,
    this.height = 48,
    this.style,
    this.buttonKey,
    this.waveformKey,
  });

  @override
  Widget build(BuildContext context) {
    var theme = Theme.of(context);
    var waveform = this.waveform;
    var total = waveform?.duration ?? duration;
    var shown = position > (total ?? position) ? total! : position;
    var time = total == null
        ? (playing ? audioWaveformTimeText(shown) : '')
        : playing
        ? '${audioWaveformTimeText(shown)} / ${audioWaveformTimeText(total)}'
        : audioWaveformTimeText(total);
    return Row(
      children: [
        IconButton(
          key: buttonKey,
          tooltip: playing ? 'Stop' : 'Play',
          icon: Icon(
            playing ? Icons.stop_circle_outlined : Icons.play_circle_outline,
          ),
          onPressed: playing ? onStop : onPlay,
        ),
        const SizedBox(width: 4),
        Expanded(
          child: SizedBox(
            height: height,
            child: waveform == null
                ? Center(
                    child: Divider(
                      height: 1,
                      color: theme.colorScheme.outlineVariant,
                    ),
                  )
                : AudioWaveformView(
                    key: waveformKey,
                    waveform: waveform,
                    position: playing ? shown : null,
                    onSeek: onSeek,
                    splitChannels: false,
                    style: style,
                  ),
          ),
        ),
        const SizedBox(width: 12),
        Text(
          time,
          style: theme.textTheme.bodySmall?.copyWith(
            fontFeatures: const [FontFeature.tabularFigures()],
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

/// Rebuilds with the position of a playback at every frame while
/// [playing] ([position] read each time: a clock started with the
/// playback, a player's own position), once when it stops.
class AudioPlaybackPositionBuilder extends StatefulWidget {
  /// Whether it plays (frames asked while it does).
  final bool playing;

  /// The position now.
  final Duration Function() position;

  /// Builds with the position.
  final Widget Function(BuildContext context, Duration position) builder;

  /// A builder of [builder] with [position] while [playing].
  const AudioPlaybackPositionBuilder({
    super.key,
    required this.playing,
    required this.position,
    required this.builder,
  });

  @override
  State<AudioPlaybackPositionBuilder> createState() =>
      _AudioPlaybackPositionBuilderState();
}

class _AudioPlaybackPositionBuilderState
    extends State<AudioPlaybackPositionBuilder>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker((_) => setState(() {}));

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(AudioPlaybackPositionBuilder oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _sync() {
    if (widget.playing && !_ticker.isActive) {
      _ticker.start();
    } else if (!widget.playing && _ticker.isActive) {
      _ticker.stop();
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      widget.builder(context, widget.position());
}
