import 'package:material_ui/material_ui.dart';
import 'package:tekartik_audio_waveform/audio_waveform.dart';

/// The colors of an [AudioWaveformView].
class AudioWaveformStyle {
  /// The peaks (lowest to highest sample) not played yet.
  final Color color;

  /// The RMS (inside the peaks) not played yet.
  final Color rmsColor;

  /// The peaks played (before the playhead).
  final Color playedColor;

  /// The RMS played.
  final Color playedRmsColor;

  /// The playhead.
  final Color playheadColor;

  /// The zero line of each channel and the line between channels.
  final Color lineColor;

  /// A style.
  const AudioWaveformStyle({
    required this.color,
    required this.rmsColor,
    required this.playedColor,
    required this.playedRmsColor,
    required this.playheadColor,
    required this.lineColor,
  });

  /// The style of the theme of [context]: its primary color, the tertiary
  /// one for what was played.
  factory AudioWaveformStyle.of(BuildContext context) {
    var scheme = Theme.of(context).colorScheme;
    return AudioWaveformStyle(
      color: scheme.primary.withValues(alpha: 0.45),
      rmsColor: scheme.primary.withValues(alpha: 0.85),
      playedColor: scheme.tertiary.withValues(alpha: 0.5),
      playedRmsColor: scheme.tertiary,
      playheadColor: scheme.onSurface,
      lineColor: scheme.outlineVariant,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is AudioWaveformStyle &&
      other.color == color &&
      other.rmsColor == rmsColor &&
      other.playedColor == playedColor &&
      other.playedRmsColor == playedRmsColor &&
      other.playheadColor == playheadColor &&
      other.lineColor == lineColor;

  @override
  int get hashCode => Object.hash(
    color,
    rmsColor,
    playedColor,
    playedRmsColor,
    playheadColor,
    lineColor,
  );
}

/// A waveform drawn as an audio editor does: per pixel column the peaks
/// (lowest to highest sample) and the RMS inside them, each channel in its
/// lane ([splitChannels]) or all together, what is before [position]
/// played, a playhead at [position]. It fills the space it is given.
///
/// [start] and [end] show a part of the sound (a zoom), the whole of it by
/// default. A tap or a horizontal drag calls [onSeek] with the time under
/// the pointer.
class AudioWaveformView extends StatelessWidget {
  /// The sound.
  final AudioWaveform waveform;

  /// The playhead (and the part played before it), none when null.
  final Duration? position;

  /// Called with the time tapped or dragged to, no seeking when null.
  final ValueChanged<Duration>? onSeek;

  /// The time at the left edge.
  final Duration start;

  /// The time at the right edge, the end of the sound when null.
  final Duration? end;

  /// Each channel in its own lane (an editor), else all together (a
  /// player).
  final bool splitChannels;

  /// Scaled to the loudest sample (a quiet sound drawn as tall as a loud
  /// one), else to full scale.
  final bool normalize;

  /// Its colors, [AudioWaveformStyle.of] the theme by default.
  final AudioWaveformStyle? style;

  /// A view of [waveform].
  const AudioWaveformView({
    super.key,
    required this.waveform,
    this.position,
    this.onSeek,
    this.start = Duration.zero,
    this.end,
    this.splitChannels = true,
    this.normalize = false,
    this.style,
  });

  Duration get _end => end ?? waveform.duration;

  /// The time at [dx] in a view [width] wide.
  Duration timeAt(double dx, double width) {
    if (width <= 0) {
      return start;
    }
    var span = _end - start;
    var time = start + span * (dx / width).clamp(0.0, 1.0);
    return time > waveform.duration ? waveform.duration : time;
  }

  @override
  Widget build(BuildContext context) {
    var painter = _AudioWaveformPainter(
      waveform: waveform,
      position: position,
      start: start,
      end: _end,
      splitChannels: splitChannels,
      normalize: normalize,
      style: style ?? AudioWaveformStyle.of(context),
    );
    var view = CustomPaint(
      painter: painter,
      child: Semantics(
        label: 'Waveform, ${audioWaveformTimeText(waveform.duration)}',
        child: const SizedBox.expand(),
      ),
    );
    var onSeek = this.onSeek;
    if (onSeek == null) {
      return view;
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        void seek(Offset local) =>
            onSeek(timeAt(local.dx, constraints.maxWidth));
        return MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (details) => seek(details.localPosition),
            onHorizontalDragUpdate: (details) => seek(details.localPosition),
            child: view,
          ),
        );
      },
    );
  }
}

class _AudioWaveformPainter extends CustomPainter {
  final AudioWaveform waveform;
  final Duration? position;
  final Duration start;
  final Duration end;
  final bool splitChannels;
  final bool normalize;
  final AudioWaveformStyle style;

  _AudioWaveformPainter({
    required this.waveform,
    required this.position,
    required this.start,
    required this.end,
    required this.splitChannels,
    required this.normalize,
    required this.style,
  });

  @override
  void paint(Canvas canvas, Size size) {
    var count = size.width.floor();
    if (count <= 0 || size.height <= 0) {
      return;
    }
    var lanes = splitChannels ? waveform.channels : 1;
    var laneHeight = size.height / lanes;
    var peak = normalize ? waveform.peak : 1.0;
    var scale = peak > 0 ? 1 / peak : 1.0;
    var span = (end - start).inMicroseconds;
    var position = this.position;
    var played = position == null || span <= 0
        ? -1.0
        : (position - start).inMicroseconds / span * size.width;
    var line = Paint()
      ..color = style.lineColor
      ..strokeWidth = 1;
    var paths = List.generate(4, (_) => Path());
    var startFrame = waveform.frameAt(start);
    var endFrame = waveform.frameAt(end);
    for (var lane = 0; lane < lanes; lane++) {
      var top = lane * laneHeight;
      var center = top + laneHeight / 2;
      var half = laneHeight / 2 * 0.92;
      canvas.drawLine(Offset(0, center), Offset(size.width, center), line);
      if (lane > 0) {
        canvas.drawLine(Offset(0, top), Offset(size.width, top), line);
      }
      var columns = waveform.columns(
        count,
        start: startFrame,
        end: endFrame,
        channel: splitChannels ? lane : null,
      );
      for (var (x, column) in columns.indexed) {
        if (column.max <= column.min && column.max == 0) {
          continue;
        }
        var high = center - (column.max * scale).clamp(-1.0, 1.0) * half;
        var low = center - (column.min * scale).clamp(-1.0, 1.0) * half;
        if (low - high < 1) {
          var middle = (low + high) / 2;
          high = middle - 0.5;
          low = middle + 0.5;
        }
        var isPlayed = x < played;
        paths[isPlayed ? 2 : 0].addRect(
          Rect.fromLTRB(x.toDouble(), high, x + 1.0, low),
        );
        var rms = (column.rms * scale).clamp(0.0, 1.0) * half;
        var rmsHigh = (center - rms).clamp(high, low);
        var rmsLow = (center + rms).clamp(high, low);
        if (rmsLow > rmsHigh) {
          paths[isPlayed ? 3 : 1].addRect(
            Rect.fromLTRB(x.toDouble(), rmsHigh, x + 1.0, rmsLow),
          );
        }
      }
    }
    var colors = [
      style.color,
      style.rmsColor,
      style.playedColor,
      style.playedRmsColor,
    ];
    for (var (i, path) in paths.indexed) {
      canvas.drawPath(path, Paint()..color = colors[i]);
    }
    if (played >= 0 && played <= size.width) {
      canvas.drawLine(
        Offset(played, 0),
        Offset(played, size.height),
        Paint()
          ..color = style.playheadColor
          ..strokeWidth = 1.5,
      );
    }
  }

  @override
  bool shouldRepaint(_AudioWaveformPainter old) =>
      old.waveform != waveform ||
      old.position != position ||
      old.start != start ||
      old.end != end ||
      old.splitChannels != splitChannels ||
      old.normalize != normalize ||
      old.style != style;
}

String _two(int value) => value.toString().padLeft(2, '0');

/// [time] as `1:05`, `12:34`, `1:02:03` (hours only when there are some),
/// tenths added when [tenths] (`1:05.3`).
String audioWaveformTimeText(Duration time, {bool tenths = false}) {
  var hours = time.inHours;
  var minutes = time.inMinutes % 60;
  var seconds = time.inSeconds % 60;
  var text = hours > 0
      ? '$hours:${_two(minutes)}:${_two(seconds)}'
      : '$minutes:${_two(seconds)}';
  return tenths ? '$text.${time.inMilliseconds % 1000 ~/ 100}' : text;
}
