/// Flutter widgets of tekartik_audio_eq: the response curve of a preset to
/// edit with the mouse ([EqCurveView]), a row per band ([EqBandRow]) and a
/// preset editor putting them together with the preamp ([EqPresetEditor]),
/// their words in [EqTexts].
library;

export 'src/eq_band_row.dart' show EqBandRow, EqNumberField, EqQSlider;
export 'src/eq_curve.dart'
    show
        EqCurveSpectrum,
        EqCurveView,
        eqCurveDb,
        eqCurveFrequency,
        eqCurveGesturesHint,
        eqCurveMaxDb,
        eqCurveMaxFrequency,
        eqCurveMaxQ,
        eqCurveMinFrequency,
        eqCurveMinQ,
        eqCurveQDoublingPixels,
        eqCurveX,
        eqCurveY;
export 'src/eq_preset_editor.dart' show EqPresetEditor, EqPresetEditorKeys;
export 'src/eq_texts.dart' show EqTexts;
