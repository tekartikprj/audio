import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:tekartik_audio_eq/audio_eq.dart';

import 'eq_curve.dart';
import 'eq_texts.dart';

/// A band of a preset in a row: enabled, its number, its type, its
/// frequency, gain (for the types that have one) and Q typed in, Q on a
/// slider, a button to remove it. Keys for the tests: `band-<index>-enabled`,
/// `-type`, `-frequency`, `-gain`, `-q`, `-q-slider`, `-delete`.
class EqBandRow extends StatelessWidget {
  /// The position of the band in its preset (0 first, shown from 1).
  final int index;

  /// The band.
  final EqBand band;

  /// Whether it is the band selected (highlighted).
  final bool selected;

  /// Called when the row is tapped (to select it).
  final VoidCallback? onTap;

  /// Called with the band changed.
  final ValueChanged<EqBand> onChanged;

  /// Called to remove the band.
  final VoidCallback onDelete;

  /// The words shown.
  final EqTexts texts;

  /// A row of [band], number [index] of its preset.
  const EqBandRow({
    super.key,
    required this.index,
    required this.band,
    required this.onChanged,
    required this.onDelete,
    this.selected = false,
    this.onTap,
    this.texts = const EqTexts(),
  });

  @override
  Widget build(BuildContext context) {
    var theme = Theme.of(context);
    return Material(
      color: selected
          ? theme.colorScheme.secondaryContainer.withValues(alpha: 0.4)
          : Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(
            children: [
              Checkbox(
                key: ValueKey('band-$index-enabled'),
                value: band.enabled,
                onChanged: (value) =>
                    onChanged(band.copyWith(enabled: value ?? true)),
              ),
              SizedBox(width: 24, child: Text('${index + 1}')),
              SizedBox(
                width: 130,
                child: DropdownButton<EqFilterType>(
                  key: ValueKey('band-$index-type'),
                  isExpanded: true,
                  value: band.type,
                  items: [
                    for (var type in EqFilterType.values)
                      DropdownMenuItem(
                        value: type,
                        child: Text(texts.filterTypes[type] ?? type.name),
                      ),
                  ],
                  onChanged: (type) {
                    if (type != null) {
                      onChanged(band.copyWith(type: type));
                    }
                  },
                ),
              ),
              const SizedBox(width: 12),
              EqNumberField(
                key: ValueKey('band-$index-frequency'),
                label: 'Hz',
                value: band.frequency,
                decimals: 0,
                min: 10,
                max: 22000,
                texts: texts,
                onChanged: (value) =>
                    onChanged(band.copyWith(frequency: value)),
              ),
              EqNumberField(
                key: ValueKey('band-$index-gain'),
                label: 'dB',
                value: band.gain,
                decimals: 1,
                min: -30,
                max: 30,
                enabled: band.type.hasGain,
                texts: texts,
                onChanged: (value) => onChanged(band.copyWith(gain: value)),
              ),
              EqNumberField(
                key: ValueKey('band-$index-q'),
                label: 'Q',
                value: band.q,
                decimals: 2,
                min: 0.05,
                max: 30,
                texts: texts,
                onChanged: (value) => onChanged(band.copyWith(q: value)),
              ),
              // What the width leaves it, up to 200 px.
              Flexible(
                child: EqQSlider(
                  key: ValueKey('band-$index-q-slider'),
                  q: band.q,
                  tooltip: texts.qSlider,
                  onChanged: (q) => onChanged(band.copyWith(q: q)),
                ),
              ),
              IconButton(
                key: ValueKey('band-$index-delete'),
                tooltip: texts.removeBand,
                onPressed: onDelete,
                icon: const Icon(Icons.delete_outline),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The Q of a band on a log scale ([eqCurveMinQ] to [eqCurveMaxQ]): to the
/// left wide, to the right narrow; the same room for 0.1 to 1 as for 1 to
/// 10. A Q outside the range (typed) shows at its end. At most 200 pixels
/// wide.
class EqQSlider extends StatelessWidget {
  /// The Q shown.
  final double q;

  /// Called with the Q chosen (2 decimals).
  final ValueChanged<double> onChanged;

  /// Shown when the pointer stays over it.
  final String tooltip;

  /// A slider of [q].
  const EqQSlider({
    super.key,
    required this.q,
    required this.onChanged,
    this.tooltip = 'Q: wide to the left, narrow to the right',
  });

  static final _span = log(eqCurveMaxQ / eqCurveMinQ);

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: 200),
    child: Tooltip(
      message: tooltip,
      waitDuration: const Duration(milliseconds: 600),
      child: Slider(
        value: (log(q / eqCurveMinQ) / _span).clamp(0.0, 1.0),
        onChanged: (position) {
          var value = eqCurveMinQ * exp(position * _span);
          onChanged((value * 100).round() / 100);
        },
      ),
    ),
  );
}

/// A number typed in: applied on enter or when the field is left (clamped
/// to [min] and [max]; what is not a number puts the value back), shown
/// again when the value changes elsewhere (a drag on the curve). A comma
/// or a dot for the decimals.
class EqNumberField extends StatefulWidget {
  /// The unit shown after the number (`Hz`, `dB`, `Q`).
  final String label;

  /// The value shown.
  final double value;

  /// The decimals kept.
  final int decimals;

  /// The lowest value.
  final double min;

  /// The highest value.
  final double max;

  /// Whether it can be typed in.
  final bool enabled;

  /// Called with the value typed, when it changed.
  final ValueChanged<double> onChanged;

  /// The decimal separator shown ([EqTexts.decimal]).
  final EqTexts texts;

  /// A field of [value].
  const EqNumberField({
    super.key,
    required this.label,
    required this.value,
    required this.decimals,
    required this.min,
    required this.max,
    required this.onChanged,
    this.enabled = true,
    this.texts = const EqTexts(),
  });

  @override
  State<EqNumberField> createState() => _EqNumberFieldState();
}

class _EqNumberFieldState extends State<EqNumberField> {
  late final _text = TextEditingController(text: _format());
  final _focus = FocusNode();

  String _format() => widget.texts.number(widget.value, widget.decimals);

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus) {
        _apply();
      }
    });
  }

  @override
  void didUpdateWidget(EqNumberField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_focus.hasFocus && oldWidget.value != widget.value) {
      _text.text = _format();
    }
  }

  void _apply() {
    var value = double.tryParse(_text.text.trim().replaceAll(',', '.'));
    if (value == null) {
      _text.text = _format();
      return;
    }
    value = value.clamp(widget.min, widget.max).toDouble();
    if (value != widget.value) {
      widget.onChanged(value);
    }
    _text.text = widget.texts.number(value, widget.decimals);
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 110,
    child: Padding(
      padding: const EdgeInsets.only(right: 8),
      child: TextField(
        controller: _text,
        focusNode: _focus,
        enabled: widget.enabled,
        keyboardType: const TextInputType.numberWithOptions(
          decimal: true,
          signed: true,
        ),
        decoration: InputDecoration(
          suffixText: widget.label,
          isDense: true,
          border: const OutlineInputBorder(),
        ),
        onSubmitted: (_) => _apply(),
      ),
    ),
  );
}
