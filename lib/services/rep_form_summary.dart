/// Per-rep form-quality signals, computed once a rep completes from the
/// samples buffered during it. These answer "was that a good rep", layered
/// on top of [RepThresholds]/[RepPhaseTracker]'s "did the joint move far
/// enough" rep counting.
class RepFormSummary {
  const RepFormSummary({
    required this.concentricMs,
    required this.eccentricMs,
    required this.maxAnchorDeviationDeg,
    required this.engagementRatio,
    required this.fastEccentric,
    required this.excessiveSway,
    required this.lowEngagement,
    this.romAchievedDeg = 0,
    this.swayRollDeltaDeg = 0,
    this.swayPitchDeltaDeg = 0,
    this.onsetVelocityDegPerMs = 0,
  });

  /// Time spent moving toward the flexion threshold.
  final int concentricMs;

  /// Time spent returning to the extension threshold.
  final int eccentricMs;

  /// Eccentric duration as a fraction of concentric duration. Well-controlled
  /// reps are usually >= 1.0 (lowering no faster than lifting); momentum/
  /// "dropping the weight" reps show a small ratio.
  double get tempoRatio => concentricMs == 0 ? 0 : eccentricMs / concentricMs;

  /// Largest angular deviation (degrees) of the anchor IMU from its
  /// idle-phase baseline, seen anywhere during the rep.
  final double maxAnchorDeviationDeg;

  /// Average EMG envelope during the concentric phase divided by the EMG
  /// envelope average during the preceding idle phase. A rep where the joint
  /// angle moved but this stays near 1.0 suggests momentum rather than
  /// muscular effort.
  final double engagementRatio;

  final bool fastEccentric;
  final bool excessiveSway;
  final bool lowEngagement;

  /// Range of motion actually achieved this rep (max angle - min angle seen
  /// in the active buffer) - compare against the exercise's
  /// (flexionAngle - extensionAngle).abs() to flag a partial/short rep
  /// ("reduced ROM" in the live-coaching dataset). Raw measurement, not a
  /// precomputed flag, since the expected range lives on RepThresholds, not
  /// here - same reasoning as not precomputing severity tiers below.
  final double romAchievedDeg;

  /// Signed roll/pitch components of the sample that produced
  /// [maxAnchorDeviationDeg] (0/0 if no anchor baseline was ever captured,
  /// e.g. a rep with no IMU data). Lets a consumer tell forward lean
  /// (pitch-dominant) apart from a lateral shift (roll-dominant) instead of
  /// just knowing "some sway happened" - see anchor_stability_tracker.dart's
  /// signedAngularDeviation.
  final double swayRollDeltaDeg;
  final double swayPitchDeltaDeg;

  /// Angular velocity (degrees per millisecond) between the last idle-phase
  /// sample and the first concentric-phase sample - a sudden high value here
  /// is a "yanking"/"jerking" rep start rather than a smooth pull. 0 if
  /// timestamps weren't available to compute it.
  final double onsetVelocityDegPerMs;

  bool get hasFlags => fastEccentric || excessiveSway || lowEngagement;

  Map<String, dynamic> toJson() => {
        'concentric_ms': concentricMs,
        'eccentric_ms': eccentricMs,
        'tempo_ratio': tempoRatio,
        'max_anchor_deviation_deg': maxAnchorDeviationDeg,
        'engagement_ratio': engagementRatio,
        'fast_eccentric': fastEccentric,
        'excessive_sway': excessiveSway,
        'low_engagement': lowEngagement,
        'rom_achieved_deg': romAchievedDeg,
        'sway_roll_delta_deg': swayRollDeltaDeg,
        'sway_pitch_delta_deg': swayPitchDeltaDeg,
        'onset_velocity_deg_per_ms': onsetVelocityDegPerMs,
      };
}
