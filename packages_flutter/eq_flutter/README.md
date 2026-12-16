# tekartik_audio_eq_flutter

Flutter widgets of [`tekartik_audio_eq`](../../packages/eq): edit a
parametric equalizer preset with the mouse and the keyboard.

- `EqCurveView`: the response curve of a preset (preamp included, red when
  it clips) with a handle per enabled band. Drag a handle: frequency and
  gain; scroll over it, or drag with Alt (Ctrl) held: Q. Double-click away
  from the handles: a peaking band added there, its handle under the
  click (on a handle: its band picked). An optional spectrum behind
  (`EqCurveSpectrum`, a real time analyzer).
- `EqBandRow`: a band in a row (enabled, type, frequency, gain, Q typed
  in, Q on a log slider, remove), `EqNumberField`, `EqQSlider`.
- `EqPresetEditor`: the curve, its gestures, the preamp (a slider, Auto:
  as high as it goes without clipping, how much it clips), the bands, Add
  band.
- `EqTexts`: their words, English by default, `EqTexts.french`.

```dart
EqPresetEditor(
  preset: preset,
  texts: french ? EqTexts.french : const EqTexts(),
  onChanged: (preset) => setState(() => this.preset = preset),
)
```

Apply the preset to sound with `EqProcessor` of `tekartik_audio_eq`.
