import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tekartik_audio_eq/audio_eq.dart';

/// The lowest frequency of the curve (Hz).
const eqCurveMinFrequency = 20.0;

/// The highest frequency of the curve (Hz).
const eqCurveMaxFrequency = 20000.0;

/// The gain range of the curve (± dB).
const eqCurveMaxDb = 24.0;

/// The x (0 to [width]) of [frequency] on the log axis.
double eqCurveX(double frequency, double width) =>
    width *
    log(frequency / eqCurveMinFrequency) /
    log(eqCurveMaxFrequency / eqCurveMinFrequency);

/// The frequency at [x] (0 to [width]) on the log axis.
double eqCurveFrequency(double x, double width) =>
    eqCurveMinFrequency *
    pow(eqCurveMaxFrequency / eqCurveMinFrequency, (x / width).clamp(0, 1));

/// The y (0 at the top) of [db] in [height].
double eqCurveY(double db, double height) =>
    height / 2 - db / eqCurveMaxDb * height / 2;

/// The gain (dB) at [y] (0 at the top) in [height], the inverse of
/// [eqCurveY].
double eqCurveDb(double y, double height) =>
    (height / 2 - y) / (height / 2) * eqCurveMaxDb;

/// The Q range of the curve's gestures and of the band rows' sliders.
const eqCurveMinQ = 0.1;

/// See [eqCurveMinQ].
const eqCurveMaxQ = 20.0;

/// How far (logical pixels) an Alt or Ctrl drag goes to double Q.
const eqCurveQDoublingPixels = 60.0;

/// What the curve's gestures do, for a hint next to it.
const eqCurveGesturesHint =
    'Drag a handle: frequency and gain · Scroll over it, or Alt (Ctrl) + '
    'drag up and down: Q · Double-click: add a band';

/// A spectrum drawn behind the curve (a real time analyzer): [levels]
/// (dBFS) at [frequencies], from [minDb] at the bottom to [maxDb] at the
/// top. Give a new [levels] list for each frame (the painter compares them).
class EqCurveSpectrum {
  /// The frequencies (Hz).
  final List<double> frequencies;

  /// The levels (dBFS), one per frequency.
  final List<double> levels;

  /// The level at the bottom.
  final double minDb;

  /// The level at the top.
  final double maxDb;

  /// A spectrum frame.
  const EqCurveSpectrum({
    required this.frequencies,
    required this.levels,
    this.minDb = -90,
    this.maxDb = 0,
  });
}

/// The response curve of a preset (preamp included) with a handle per
/// enabled band: drag a handle (frequency and gain); scroll over it, or
/// drag it with Alt or Ctrl held, up to narrow and down to widen (Q, as
/// the usual parametric equalizers do); double-click (double tap) away
/// from the handles to add a peaking band there, its handle under the
/// click, or on a handle to pick its band.
class EqCurveView extends StatefulWidget {
  /// The preset shown.
  final EqPreset preset;

  /// Called with the preset changed by a drag, a scroll or a double click
  /// (null: read only, no gesture changes it).
  final ValueChanged<EqPreset>? onChanged;

  /// The band selected (highlighted), null when none.
  final int? selectedBand;

  /// Called with the index of a band when its handle is picked (a drag, a
  /// double click on it) and when a double click adds it: then right
  /// after [onChanged], with the index of the new band, the last.
  final ValueChanged<int>? onSelectBand;

  /// The spectrum behind the curve (the RTA), none when null.
  final EqCurveSpectrum? spectrum;

  /// Creates a curve of [preset].
  const EqCurveView({
    super.key,
    required this.preset,
    this.onChanged,
    this.selectedBand,
    this.onSelectBand,
    this.spectrum,
  });

  @override
  State<EqCurveView> createState() => _EqCurveViewState();
}

class _EqCurveViewState extends State<EqCurveView> {
  int? _dragged;

  // Alt and Ctrl as this view saw them go down since the window last had
  // the focus. The keyboard alone is not to be trusted: a key released
  // while another window has the focus (Alt + Tab away, back with a click)
  // stays held for Flutter until the next key, and every drag would change
  // Q.
  static final _qModifiers = {
    LogicalKeyboardKey.alt,
    LogicalKeyboardKey.altLeft,
    LogicalKeyboardKey.altRight,
    LogicalKeyboardKey.control,
    LogicalKeyboardKey.controlLeft,
    LogicalKeyboardKey.controlRight,
  };
  final _modifiersDown = <LogicalKeyboardKey>{};
  late final AppLifecycleListener _lifecycle;

  bool _onKey(KeyEvent event) {
    if (_qModifiers.contains(event.logicalKey)) {
      if (event is KeyUpEvent) {
        _modifiersDown.remove(event.logicalKey);
      } else {
        _modifiersDown.add(event.logicalKey);
      }
    }
    return false;
  }

  /// Whether Alt or Ctrl is held: for the keyboard, and for us.
  bool get _qModifierHeld {
    var keyboard = HardwareKeyboard.instance;
    return _modifiersDown.isNotEmpty &&
        (keyboard.isAltPressed || keyboard.isControlPressed);
  }

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
    _lifecycle = AppLifecycleListener(
      onStateChange: (state) {
        if (state != AppLifecycleState.resumed) {
          // The window lost the focus: its keys are released elsewhere.
          _modifiersDown.clear();
        }
      },
    );
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    _lifecycle.dispose();
    super.dispose();
  }

  // The gain being dragged: it moves with the drag (no jump when a
  // handle drawn on the curve is picked).
  var _dragGain = 0.0;

  // A drag with Alt or Ctrl held changes Q (from [_dragQ], unrounded).
  var _dragOfQ = false;
  var _dragQ = 1.0;

  double _qOf(DragUpdateDetails details) {
    _dragQ = (_dragQ * pow(2, -details.delta.dy / eqCurveQDoublingPixels))
        .clamp(eqCurveMinQ, eqCurveMaxQ)
        .toDouble();
    return (_dragQ * 100).round() / 100;
  }

  double _gainOf(DragUpdateDetails details, Size size) {
    _dragGain =
        (_dragGain - details.delta.dy / (size.height / 2) * eqCurveMaxDb).clamp(
          -eqCurveMaxDb,
          eqCurveMaxDb,
        );
    return (_dragGain * 10).round() / 10;
  }

  /// The position of band [index] in [size].
  Offset _handle(int index, Size size) {
    var band = widget.preset.bands[index];
    // On the curve of the bands (the preamp apart).
    var db = EqChain.fromPreset(
      widget.preset.copyWith(preamp: 0),
      48000,
    ).gainDbAt(band.frequency);
    return Offset(
      eqCurveX(band.frequency, size.width),
      eqCurveY(db.clamp(-eqCurveMaxDb, eqCurveMaxDb), size.height),
    );
  }

  int? _hit(Offset position, Size size) {
    int? best;
    var bestDistance = 18.0;
    for (var i = 0; i < widget.preset.bands.length; i++) {
      if (!widget.preset.bands[i].enabled) {
        continue;
      }
      var distance = (_handle(i, size) - position).distance;
      if (distance < bestDistance) {
        best = i;
        bestDistance = distance;
      }
    }
    return best;
  }

  void _change(int index, EqBand band) {
    var bands = [...widget.preset.bands]..[index] = band;
    widget.onChanged?.call(widget.preset.copyWith(bands: bands));
  }

  // Where the second press of a double click went down.
  Offset? _doubleTapAt;

  /// A double click at [position]: on a handle, that band picked; anywhere
  /// else, a peaking band added at its frequency, with the gain that puts
  /// its handle (on the curve of the bands) where the click was, picked.
  void _addBandAt(Offset position, Size size) {
    var index = _hit(position, size);
    if (index != null) {
      widget.onSelectBand?.call(index);
      return;
    }
    var preset = widget.preset;
    var frequency = eqCurveFrequency(position.dx, size.width).roundToDouble();
    // A peaking band adds its whole gain at its own frequency.
    var curveDb = EqChain.fromPreset(
      preset.copyWith(preamp: 0),
      48000,
    ).gainDbAt(frequency);
    var gain = (eqCurveDb(position.dy, size.height) - curveDb).clamp(
      -eqCurveMaxDb,
      eqCurveMaxDb,
    );
    var band = EqBand.peaking(frequency, (gain * 10).round() / 10);
    widget.onChanged?.call(preset.copyWith(bands: [...preset.bands, band]));
    widget.onSelectBand?.call(preset.bands.length);
  }

  @override
  Widget build(BuildContext context) {
    var scheme = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, constraints) {
        var size = Size(constraints.maxWidth, constraints.maxHeight);
        return Listener(
          onPointerSignal: (event) {
            if (event is! PointerScrollEvent || widget.onChanged == null) {
              return;
            }
            var index = _hit(event.localPosition, size);
            if (index == null) {
              // Not on a handle: the wheel is the page's (it scrolls).
              return;
            }
            // On a handle the wheel is ours: taken, the page stays.
            GestureBinding.instance.pointerSignalResolver.register(event, (
              event,
            ) {
              var band = widget.preset.bands[index];
              var delta = (event as PointerScrollEvent).scrollDelta.dy;
              var factor = pow(1.1, -delta.sign).toDouble();
              _change(
                index,
                band.copyWith(
                  q: (band.q * factor).clamp(eqCurveMinQ, eqCurveMaxQ),
                ),
              );
            });
          },
          child: GestureDetector(
            // Hit-test where the finger went down, not where the drag is
            // recognised.
            dragStartBehavior: DragStartBehavior.down,
            onPanStart: (details) {
              var index = _hit(details.localPosition, size);
              setState(() => _dragged = index);
              if (index != null) {
                _dragGain = widget.preset.bands[index].gain;
                _dragQ = widget.preset.bands[index].q;
                _dragOfQ = _qModifierHeld;
                widget.onSelectBand?.call(index);
              }
            },
            onPanUpdate: (details) {
              var index = _dragged;
              if (index == null || widget.onChanged == null) {
                return;
              }
              var band = widget.preset.bands[index];
              if (_dragOfQ) {
                _change(index, band.copyWith(q: _qOf(details)));
                return;
              }
              var frequency = eqCurveFrequency(
                details.localPosition.dx,
                size.width,
              );
              _change(
                index,
                band.copyWith(
                  frequency: frequency.roundToDouble(),
                  gain: band.type.hasGain ? _gainOf(details, size) : null,
                ),
              );
            },
            onPanEnd: (_) => setState(() => _dragged = null),
            // Read only: no double click waiting in the gesture arena.
            onDoubleTapDown: widget.onChanged == null
                ? null
                : (details) => _doubleTapAt = details.localPosition,
            onDoubleTap: widget.onChanged == null
                ? null
                : () {
                    var at = _doubleTapAt;
                    _doubleTapAt = null;
                    if (at != null) {
                      _addBandAt(at, size);
                    }
                  },
            child: CustomPaint(
              size: size,
              painter: _EqCurvePainter(
                preset: widget.preset,
                handles: [
                  for (var i = 0; i < widget.preset.bands.length; i++)
                    if (widget.preset.bands[i].enabled) (i, _handle(i, size)),
                ],
                selected: widget.selectedBand,
                spectrum: widget.spectrum,
                spectrumColor: scheme.tertiary,
                curveColor: scheme.primary,
                gridColor: scheme.outlineVariant,
                // The app's font (a painter has no default text style: the
                // engine's default family otherwise).
                labelStyle: DefaultTextStyle.of(
                  context,
                ).style.copyWith(color: scheme.onSurfaceVariant, fontSize: 10),
                handleColor: scheme.tertiary,
                clipColor: scheme.error,
              ),
            ),
          ),
        );
      },
    );
  }
}

class _EqCurvePainter extends CustomPainter {
  final EqPreset preset;
  final List<(int, Offset)> handles;
  final int? selected;
  final EqCurveSpectrum? spectrum;
  final Color spectrumColor;
  final Color curveColor;
  final Color gridColor;
  final TextStyle labelStyle;
  final Color handleColor;
  final Color clipColor;

  _EqCurvePainter({
    required this.preset,
    required this.handles,
    required this.selected,
    required this.spectrum,
    required this.spectrumColor,
    required this.curveColor,
    required this.gridColor,
    required this.labelStyle,
    required this.handleColor,
    required this.clipColor,
  });

  void _label(Canvas canvas, String text, Offset at) {
    var painter = TextPainter(
      text: TextSpan(text: text, style: labelStyle),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(canvas, at);
  }

  /// The spectrum, filled from the bottom, a line on top.
  void _paintSpectrum(Canvas canvas, Size size, EqCurveSpectrum spectrum) {
    var range = spectrum.maxDb - spectrum.minDb;
    var line = Path();
    for (var i = 0; i < spectrum.frequencies.length; i++) {
      var x = eqCurveX(spectrum.frequencies[i], size.width);
      var level = (spectrum.levels[i] - spectrum.minDb) / range;
      var y = size.height * (1 - level.clamp(0.0, 1.0));
      if (i == 0) {
        line.moveTo(x, y);
      } else {
        line.lineTo(x, y);
      }
    }
    var fill = Path.from(line)
      ..lineTo(eqCurveX(spectrum.frequencies.last, size.width), size.height)
      ..lineTo(eqCurveX(spectrum.frequencies.first, size.width), size.height)
      ..close();
    canvas
      ..drawPath(fill, Paint()..color = spectrumColor.withValues(alpha: 0.18))
      ..drawPath(
        line,
        Paint()
          ..color = spectrumColor.withValues(alpha: 0.55)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2,
      );
  }

  @override
  void paint(Canvas canvas, Size size) {
    var spectrum = this.spectrum;
    if (spectrum != null) {
      _paintSpectrum(canvas, size, spectrum);
    }
    var grid = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    for (var f in [50, 100, 200, 500, 1000, 2000, 5000, 10000]) {
      var x = eqCurveX(f.toDouble(), size.width);
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), grid);
      _label(canvas, f >= 1000 ? '${f ~/ 1000}k' : '$f', Offset(x + 2, 2));
    }
    for (var db = -18; db <= 18; db += 6) {
      var y = eqCurveY(db.toDouble(), size.height);
      canvas.drawLine(
        Offset(0, y),
        Offset(size.width, y),
        grid..strokeWidth = db == 0 ? 2 : 1,
      );
      _label(canvas, '${db > 0 ? '+' : ''}$db dB', Offset(2, y - 12));
    }
    var points = max(64, size.width ~/ 3);
    // The curve of the bands, red when they clip with the preamp.
    var response = EqResponse.compute(
      preset,
      points: points,
      minFrequency: eqCurveMinFrequency,
      maxFrequency: eqCurveMaxFrequency,
      includePreamp: false,
    );
    var clips = response.maxGain + preset.preamp > 0.05;
    var path = Path();
    for (var i = 0; i < points; i++) {
      var x = eqCurveX(response.frequencies[i], size.width);
      var y = eqCurveY(
        response.gains[i].clamp(-eqCurveMaxDb * 1.2, eqCurveMaxDb * 1.2),
        size.height,
      );
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = clips ? clipColor : curveColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5,
    );
    for (var (index, at) in handles) {
      canvas.drawCircle(
        at,
        index == selected ? 9 : 7,
        Paint()..color = handleColor.withValues(alpha: 0.85),
      );
      _label(canvas, '${index + 1}', at + const Offset(-3, -6));
    }
  }

  @override
  bool shouldRepaint(_EqCurvePainter oldDelegate) =>
      oldDelegate.preset != preset ||
      oldDelegate.selected != selected ||
      oldDelegate.spectrum?.levels != spectrum?.levels ||
      oldDelegate.curveColor != curveColor ||
      oldDelegate.labelStyle != labelStyle;
}
