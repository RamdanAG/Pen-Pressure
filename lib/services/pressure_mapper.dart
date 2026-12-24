import 'dart:math' as math;

import '../models/sound_item.dart';

/// Calculated audio parameters for a single pen touch or pressure pulse.
class TriggerParameters {
  const TriggerParameters({
    required this.normalizedPressure,
    required this.gain,
    required this.pitchSemitones,
    required this.variationMode,
    required this.tierLabel,
  });

  final double normalizedPressure;
  final double gain;
  final double pitchSemitones;
  final int variationMode;
  final String tierLabel;
}

/// Maps raw pen pressure (0.0..1.0) into calibrated audio parameters.
class PressureMapper {
  const PressureMapper();

  /// Normalizes raw pressure using calibration bounds and sensitivity curve.
  double normalize(double rawPressure, PressureSettings settings) {
    final minP = settings.minPressure.clamp(0.0, 0.9);
    final maxP = math.max(minP + 0.05, settings.maxPressure.clamp(0.1, 1.0));
    final linear = ((rawPressure - minP) / (maxP - minP)).clamp(0.0, 1.0);
    // Higher sensitivity boosts light touches via a gentle power curve.
    final exponent = 1.4 - (settings.soundSensitivity.clamp(0.0, 1.0) * 0.9);
    return math.pow(linear, exponent).toDouble().clamp(0.0, 1.0);
  }

  /// Returns a human-readable pressure tier matching the PRD behavior table.
  String tierFor(double normalizedPressure) {
    if (normalizedPressure < 0.18) return 'Soft Touch';
    if (normalizedPressure < 0.40) return 'Low Pressure';
    if (normalizedPressure < 0.68) return 'Medium Pressure';
    if (normalizedPressure < 0.88) return 'High Pressure';
    return 'Max Pressure';
  }

  /// Computes gain, pitch, and variation mode from pressure and user settings.
  TriggerParameters map(double rawPressure, PressureSettings settings) {
    final norm = normalize(rawPressure, settings);
    final tier = tierFor(norm);

    double gain = 0.85;
    double pitchOffset = 0.0;
    int variation = 0;

    switch (settings.responseMode) {
      case PressureResponseMode.volume:
        gain = 0.25 + (norm * 0.95);
      case PressureResponseMode.pitch:
        pitchOffset = (norm - 0.35) * 8.0;
      case PressureResponseMode.variation:
        variation = norm < 0.35 ? 1 : (norm > 0.75 ? 2 : 0);
      case PressureResponseMode.all:
        gain = 0.30 + (norm * 0.90);
        pitchOffset = (norm - 0.35) * 6.0 * settings.soundVariation;
        variation = norm < 0.30 ? 1 : (norm > 0.75 ? 2 : 0);
    }

    return TriggerParameters(
      normalizedPressure: norm,
      gain: gain.clamp(0.05, 1.5),
      pitchSemitones: (settings.pitch + pitchOffset).clamp(-12.0, 12.0),
      variationMode: variation,
      tierLabel: tier,
    );
  }
}
