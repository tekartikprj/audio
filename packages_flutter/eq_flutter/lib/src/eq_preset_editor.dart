import 'package:material_ui/material_ui.dart';
import 'package:tekartik_audio_eq/audio_eq.dart';

import 'eq_band_row.dart';
import 'eq_curve.dart';
import 'eq_texts.dart';

/// Keys of [EqPresetEditor]'s widgets, for the tests (the band rows have
/// theirs: [EqBandRow]).
abstract final class EqPresetEditorKeys {
  /// The curve.
  static const curve = ValueKey('curve');

  /// The hint under the curve.
  static const curveHint = ValueKey('curve-hint');

  /// The preamp slider.
  static const preamp = ValueKey('preamp');

  /// The automatic preamp button.
  static const autoPreamp = ValueKey('auto-preamp');

  /// What says the curve clips.
  static const clip = ValueKey('clip');

  /// The Add band button.
  static const addBand = ValueKey('add-band');
}

/// A preset to edit: its curve (drag the handles, [EqCurveView]), the
/// preamp (a slider, Auto: as high as it goes without the curve clipping,
/// the decibels it clips by), a row per band ([EqBandRow]) and Add band (a
/// peaking band at 1 kHz). Changes go to [onChanged]; the band selected is
/// its own. Lays out as a column: give it a scroll view around when it may
/// be taller than its room.
class EqPresetEditor extends StatefulWidget {
  /// The preset shown.
  final EqPreset preset;

  /// Called with the preset changed.
  final ValueChanged<EqPreset> onChanged;

  /// The words shown.
  final EqTexts texts;

  /// The height of the curve.
  final double curveHeight;

  /// The spectrum behind the curve (a real time analyzer), none when null.
  final EqCurveSpectrum? spectrum;

  /// An editor of [preset].
  const EqPresetEditor({
    super.key,
    required this.preset,
    required this.onChanged,
    this.texts = const EqTexts(),
    this.curveHeight = 240,
    this.spectrum,
  });

  @override
  State<EqPresetEditor> createState() => _EqPresetEditorState();
}

class _EqPresetEditorState extends State<EqPresetEditor> {
  int? _selectedBand;

  EqPreset get _preset => widget.preset;

  void _set(EqPreset preset) => widget.onChanged(preset);

  void _setBand(int index, EqBand band) =>
      _set(_preset.copyWith(bands: [..._preset.bands]..[index] = band));

  @override
  Widget build(BuildContext context) {
    var theme = Theme.of(context);
    var texts = widget.texts;
    var response = EqResponse.compute(_preset, includePreamp: false);
    var clip = response.maxGain + _preset.preamp;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            border: Border.all(color: theme.colorScheme.outlineVariant),
            borderRadius: BorderRadius.circular(8),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: SizedBox(
              height: widget.curveHeight,
              child: EqCurveView(
                key: EqPresetEditorKeys.curve,
                preset: _preset,
                selectedBand: _selectedBand,
                spectrum: widget.spectrum,
                onSelectBand: (index) => setState(() => _selectedBand = index),
                onChanged: _set,
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(left: 4, top: 4),
          child: Text(
            texts.gesturesHint,
            key: EqPresetEditorKeys.curveHint,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        Row(
          children: [
            SizedBox(width: 80, child: Text(texts.preamp)),
            Expanded(
              child: Slider(
                key: EqPresetEditorKeys.preamp,
                min: -24,
                max: 12,
                value: _preset.preamp.clamp(-24, 12),
                onChanged: (value) =>
                    _set(_preset.copyWith(preamp: (value * 10).round() / 10)),
              ),
            ),
            SizedBox(
              width: 70,
              child: Text('${texts.number(_preset.preamp, 1)} dB'),
            ),
            TextButton(
              key: EqPresetEditorKeys.autoPreamp,
              onPressed: () => _set(
                _preset.copyWith(
                  preamp: double.parse(
                    eqAutoPreamp(
                      _preset.copyWith(preamp: 0),
                    ).toStringAsFixed(1),
                  ),
                ),
              ),
              child: Text(texts.autoPreamp),
            ),
            SizedBox(
              width: 120,
              child: clip > 0.05
                  ? Text(
                      texts.clips(texts.number(clip, 1)),
                      key: EqPresetEditorKeys.clip,
                      style: TextStyle(color: theme.colorScheme.error),
                    )
                  : const SizedBox(),
            ),
          ],
        ),
        const Divider(),
        for (var i = 0; i < _preset.bands.length; i++)
          EqBandRow(
            key: ValueKey('band-$i'),
            index: i,
            band: _preset.bands[i],
            selected: i == _selectedBand,
            texts: texts,
            onTap: () => setState(() => _selectedBand = i),
            onChanged: (band) => _setBand(i, band),
            onDelete: () {
              _set(_preset.copyWith(bands: [..._preset.bands]..removeAt(i)));
              setState(() => _selectedBand = null);
            },
          ),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.tonalIcon(
            key: EqPresetEditorKeys.addBand,
            onPressed: () {
              _set(
                _preset.copyWith(
                  bands: [..._preset.bands, const EqBand.peaking(1000, 0)],
                ),
              );
              setState(() => _selectedBand = _preset.bands.length);
            },
            icon: const Icon(Icons.add),
            label: Text(texts.addBand),
          ),
        ),
      ],
    );
  }
}
