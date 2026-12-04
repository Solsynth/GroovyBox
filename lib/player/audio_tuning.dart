/// The shapes the player's tone controls take: the equalizer bands, the presets
/// they start from, and the libmpv filter chain that makes them audible.
///
/// Kept away from both the transport and the settings page so the same list of
/// bands is drawn and heard. Nothing here touches a player: it is the vocabulary
/// the player and the UI share.
library;

/// The ten bands an equalizer is expected to have, in hertz.
///
/// The spacing is roughly octave-wide from 31 Hz to 16 kHz, which is the range
/// a listener can actually hear and the range every preset is tuned against.
const kEqualizerBandFrequencies = <double>[
  31,
  62,
  125,
  250,
  500,
  1000,
  2000,
  4000,
  8000,
  16000,
];

/// The band names the settings sheet prints under each slider.
const kEqualizerBandLabels = <String>[
  '31',
  '62',
  '125',
  '250',
  '500',
  '1k',
  '2k',
  '4k',
  '8k',
  '16k',
];

/// The number of bands, so a saved list can be checked against the UI.
const kEqualizerBandCount = 10;

/// Every band at zero: the chain is empty and no filter is installed.
const kFlatEqualizerGains = <double>[0, 0, 0, 0, 0, 0, 0, 0, 0, 0];

/// The presets the sheet offers, and the last entry for a curve the user moved
/// by hand.
enum EqualizerPreset {
  flat,
  bassBoost,
  vocal,
  rock,
  jazz,
  classical,
  electronic,
  custom,
}

/// The gains, in decibels, each preset starts from.
const Map<EqualizerPreset, List<double>> kEqualizerPresets = {
  EqualizerPreset.flat: kFlatEqualizerGains,
  EqualizerPreset.bassBoost: [6, 5, 4, 2, 0, 0, 0, 0, 0, 0],
  EqualizerPreset.vocal: [-2, -2, -1, 1, 3, 4, 3, 1, 0, 0],
  EqualizerPreset.rock: [4, 3, 2, 0, -1, -1, 1, 2, 3, 3],
  EqualizerPreset.jazz: [3, 2, 1, 1, -1, -1, 0, 1, 2, 3],
  EqualizerPreset.classical: [3, 2, 1, 0, -1, -1, 0, 2, 3, 4],
  EqualizerPreset.electronic: [5, 3, 1, 0, -1, 1, 2, 3, 4, 5],
};

/// The gains for [preset], or the flat curve for [EqualizerPreset.custom],
/// which has no table of its own.
List<double> equalizerGainsFor(EqualizerPreset preset) =>
    kEqualizerPresets[preset] ?? kFlatEqualizerGains;

/// The loudness the normalizer levels every track toward, in LUFS — the
/// target most streaming services normalize to, and quiet enough to leave
/// headroom for the equalizer's boosts.
const kLoudnessTarget = -16.0;

/// The libmpv audio-filter chain for [gains], or null when every band is flat.
///
/// `lavfi` is how libmpv exposes libavfilter's `equalizer`; one octave per band
/// is what makes neighbouring sliders overlap the way a hardware EQ's do. The
/// empty answer matters: installing a chain of zero-gain filters would still
/// put a resampler in the path.
String? equalizerFilterChain(List<double> gains) =>
    audioFilterChain(equalizerGains: gains, normalizeLoudness: false);

/// The full libmpv `af` chain for a tuning: the equalizer curve first, and the
/// loudness normalizer last, so every track arrives at the same level whatever
/// the curve did to it on the way through. Null when neither is active, which
/// keeps the resampler out of the path entirely.
String? audioFilterChain({
  required List<double> equalizerGains,
  required bool normalizeLoudness,
}) {
  final filters = <String>[];
  for (var index = 0; index < kEqualizerBandFrequencies.length; index++) {
    final gain = index < equalizerGains.length
        ? equalizerGains[index]
        : 0.0;
    // A tenth of a decibel is below what anyone can hear, and skipping it
    // keeps the chain shorter.
    if (gain.abs() < 0.1) continue;
    final frequency = kEqualizerBandFrequencies[index].toStringAsFixed(0);
    filters.add('equalizer=f=$frequency:t=o:w=1:g=${gain.toStringAsFixed(1)}');
  }
  if (normalizeLoudness) {
    // Dynamic mode: a stream has no second pass to analyse with, so the
    // filter measures as it plays — the only levelling a streamed track can
    // get, and the reason quiet intros stay quiet while the loud parts are
    // pulled down.
    filters.add(
      'loudnorm=I=$kLoudnessTarget:TP=-1.5:LRA=11',
    );
  }
  if (filters.isEmpty) return null;
  return 'lavfi=[${filters.join(',')}]';
}

/// A gain clamped to the range the sliders expose.
double clampEqualizerGain(double gain) => gain.clamp(-12, 12).toDouble();
