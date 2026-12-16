import 'package:tekartik_audio_eq/audio_eq.dart';

/// The words of the equalizer widgets ([EqBandRow], [EqPresetEditor]):
/// English by default, [EqTexts.french], or an app's own.
class EqTexts {
  /// The name of each band type.
  final Map<EqFilterType, String> filterTypes;

  /// The tooltip of a band's remove button.
  final String removeBand;

  /// The tooltip of a band's Q slider.
  final String qSlider;

  /// The label of the preamp slider.
  final String preamp;

  /// The button setting the preamp so that the curve does not clip.
  final String autoPreamp;

  /// What is said when the curve clips: `{db}` replaced by the decibels
  /// over 0 ([clips]).
  final String clipsTemplate;

  /// The button adding a band.
  final String addBand;

  /// What the curve's gestures do, shown under it.
  final String gesturesHint;

  /// The decimal separator of the numbers shown (`.` or `,`).
  final String decimal;

  /// The texts given, English by default.
  const EqTexts({
    this.filterTypes = const {
      EqFilterType.peaking: 'Peaking',
      EqFilterType.lowShelf: 'Low shelf',
      EqFilterType.highShelf: 'High shelf',
      EqFilterType.lowPass: 'Low pass',
      EqFilterType.highPass: 'High pass',
      EqFilterType.notch: 'Notch',
      EqFilterType.bandPass: 'Band pass',
      EqFilterType.allPass: 'All pass',
    },
    this.removeBand = 'Remove the band',
    this.qSlider = 'Q: wide to the left, narrow to the right',
    this.preamp = 'Preamp',
    this.autoPreamp = 'Auto',
    this.clipsTemplate = 'Clips +{db} dB',
    this.addBand = 'Add band',
    this.gesturesHint =
        'Drag a handle: frequency and gain · Scroll over it, or Alt (Ctrl) + '
        'drag up and down: Q · Double-click: add a band',
    this.decimal = '.',
  });

  /// The texts in French.
  static const french = EqTexts(
    filterTypes: {
      EqFilterType.peaking: 'En cloche',
      EqFilterType.lowShelf: 'Plateau grave',
      EqFilterType.highShelf: 'Plateau aigu',
      EqFilterType.lowPass: 'Passe-bas',
      EqFilterType.highPass: 'Passe-haut',
      EqFilterType.notch: 'Coupe-bande',
      EqFilterType.bandPass: 'Passe-bande',
      EqFilterType.allPass: 'Passe-tout',
    },
    removeBand: 'Retirer la bande',
    qSlider: 'Q : large à gauche, étroit à droite',
    preamp: 'Préampli',
    autoPreamp: 'Auto',
    clipsTemplate: 'Sature +{db} dB',
    addBand: 'Ajouter une bande',
    gesturesHint:
        'Glisser une poignée : fréquence et gain · Molette dessus, ou Alt '
        '(Ctrl) + glisser vers le haut ou le bas : Q · Double-clic : ajouter '
        'une bande',
    decimal: ',',
  );

  /// What is said when the curve clips by [db] decibels.
  String clips(String db) => clipsTemplate.replaceAll('{db}', db);

  /// [value] with [decimals] decimals at most (trailing zeros dropped), in
  /// [decimal]: `1000`, `2.5`, `-3,2`.
  String number(double value, int decimals) => eqFormatNumber(
    double.parse(value.toStringAsFixed(decimals)),
  ).replaceAll('.', decimal);
}
