/// Per-exercise IMU joint-angle thresholds for rep counting and the live
/// angle dial. Each exercise defines:
/// - [extensionAngle]: the resting/start-of-rep angle (State 0 / 3)
/// - [flexionAngle]: the peak-contraction angle (State 2), not yet counted
///
/// Unified convention (as of the hinge-axis-calibration firmware): jointAngle
/// is a signed twist about the calibrated hinge axis, 0° at the "hold
/// straight" pose captured during calibration. Calibration itself orients
/// that axis so the bend performed right after ("now BEND through full
/// range") always reads POSITIVE, regardless of which physical
/// orientation/mounting the sensor happens to be in. So every exercise here
/// is "ascending" (flexionAngle > extensionAngle) EXCEPT tricep pushdown,
/// which starts bent (holding the bar up near the shoulder) and straightens
/// out as the working, triceps-contracting phase progresses - that's
/// intrinsic to the movement itself, not a mounting artifact, so it stays
/// "descending" regardless of firmware version. Squat/romanian deadlift used
/// to also be "descending" here, but only as a workaround for the OLD
/// firmware's mounting-dependent sign inversion (the knee-angle pair read
/// backwards depending on physical orientation) - the new firmware's
/// per-session calibration removes that dependency entirely, so they're back
/// to "ascending" like every other knee/elbow-flexion exercise. The rep
/// state machine derives its direction generically from comparing
/// [extensionAngle] and [flexionAngle] ([isAscending]), so no state-machine
/// code changes for this - just the threshold values below.
///
/// IMPORTANT: these are still a second-round estimate, not measured values -
/// AND the underlying angle computation itself changed (complementary-filter
/// pitch difference -> quaternion swing/twist about a calibrated hinge axis)
/// since they were last tuned, so the actual degree-per-physical-bend
/// mapping is likely different now even where the direction is unchanged.
/// Recalibrate using the live angle dial (lib/widgets/angle_dial_gauge.dart)
/// during a few real reps on this firmware: it shows the live degree number
/// plus the actual min/max angle seen this session, so the *real* numbers
/// can finally be read off directly instead of guessed.
class RepThresholds {
  const RepThresholds({
    required this.extensionAngle,
    required this.flexionAngle,
    this.isLowerBody = false,
    this.hipHingeFlexionAngle,
  });

  final double extensionAngle;
  final double flexionAngle;

  /// True for squat/deadlift: the knee-angle sensor pair lives on the unit
  /// mounted on the leg (hamstring/calf) rather than the arm (tricep/forearm).
  /// Drives which BLE unit prefix ('master_'/'slave_') a tracker reads from -
  /// see [ExerciseRepThresholds.lowerBodyUnitPrefix].
  final bool isLowerBody;

  /// Deadlift-only: depth there is hip-hinge dominant, not knee dominant, so
  /// the knee-angle [flexionAngle] above is a poor primary depth signal (see
  /// the repeated "loosening" history below). When set, callers should prefer
  /// this as the rep-depth check, computed from the hamstring IMU's own
  /// inclination-from-vertical (sqrt(roll^2 + pitch^2)) rather than the knee
  /// jointAngle between hamstring and calf.
  final double? hipHingeFlexionAngle;

  /// True when the angle increases as the joint flexes, false when it decreases.
  bool get isAscending => flexionAngle > extensionAngle;
}

/// Which arm a recording should be *labeled* as, for upper-body (arm)
/// exercises. This is a label only, not a BLE channel selector: testing is
/// currently unilateral with a single working arm-band pair, wired to
/// always report as the 'master' unit in the combined packet regardless of
/// which physical arm a person straps it onto (that identity is fixed in
/// hardware, not something the app can reassign). Earlier this enum also
/// switched which raw prefix ('master'/'slave') detection read from for
/// [ArmSide.right] - that was wrong: 'slave' is the other, currently
/// disconnected/broken unit, so selecting "right" silently fed the rep
/// detectors garbage instead of the real (single) band's data. Detection
/// now always reads the one connected unit ([upperBodyUnitPrefix]); this
/// enum only controls the live-feed label and the JSON's 'arm_side' tag/
/// which channel gets kept in the export - see ActiveWorkoutScreen.
enum ArmSide { left, right, both }

class ExerciseRepThresholds {
  ExerciseRepThresholds._();

  /// BLE unit prefix that's intended, by physical wiring convention, to
  /// carry the leg (hamstring/calf) IMU pair for squat/deadlift - see
  /// [unitPrefixFor] for why this isn't actually read from right now.
  static const String lowerBodyUnitPrefix = 'slave';
  static const String upperBodyUnitPrefix = 'master';

  /// The single sensor band unit currently in use, for every exercise -
  /// always 'master'. There's only one working band right now (no separate
  /// leg unit wired up, and for arm exercises it's strapped to whichever
  /// arm is being tested - see [ArmSide]). 'slave' is the other,
  /// currently-disconnected/no-hardware unit.
  static const String connectedUnitPrefix = upperBodyUnitPrefix;
  static const String disconnectedUnitPrefix = lowerBodyUnitPrefix;

  static const Map<String, RepThresholds> _byExercise = {
    // Flexion loosened from 140° - full-ROM curls weren't reaching it.
    'bicep curl': RepThresholds(extensionAngle: 10, flexionAngle: 115),
    // Flexion loosened from 15° - lockout wasn't reaching that low; this was
    // already flagged as the most likely wrong pair of numbers.
    'tricep pushdown': RepThresholds(extensionAngle: 85, flexionAngle: 30),
    // Reverted to ascending (10/70) - the 70/10 "descending" swap was a
    // workaround for the OLD firmware's mounting-dependent sign inversion
    // (see class doc comment above), which the new hinge-axis-calibration
    // firmware no longer has: calibration orients the axis so the bend
    // performed during calibration always reads positive, regardless of
    // mounting. Magnitudes are still the unmeasured second-round estimate,
    // and the underlying angle computation itself changed - recalibrate off
    // the live angle dial once real reps are tested on this firmware.
    'squat': RepThresholds(extensionAngle: 10, flexionAngle: 70, isLowerBody: true),
    'barbell squat': RepThresholds(extensionAngle: 10, flexionAngle: 70, isLowerBody: true),
    // Same reversion as squat above - back to ascending (10/30) now that the
    // new firmware's per-session hinge-axis calibration removes the old
    // mounting-dependent sign inversion. hipHingeFlexionAngle is a magnitude
    // (sqrt(roll^2 + pitch^2)), so it was never affected by that sign issue
    // either way. Knee angle is kept as a secondary/sanity check;
    // hipHingeFlexionAngle is the primary depth signal for the hip-hinge-
    // dominant RDL.
    'romanian deadlift': RepThresholds(
      extensionAngle: 10,
      flexionAngle: 30,
      isLowerBody: true,
      hipHingeFlexionAngle: 30,
    ),
  };

  static const RepThresholds _fallback = RepThresholds(extensionAngle: 10, flexionAngle: 115);

  static RepThresholds forExercise(String exerciseName) {
    final key = exerciseName.trim().toLowerCase();
    final exact = _byExercise[key];
    if (exact != null) return exact;

    for (final entry in _byExercise.entries) {
      if (key.contains(entry.key) || entry.key.contains(key)) return entry.value;
    }
    return _fallback;
  }

  /// BLE field prefix for the unit whose joint-angle/IMU/EMG data should
  /// drive rep counting and form metrics for this exercise. Always
  /// [connectedUnitPrefix] - there's currently only one working sensor
  /// band, full stop, so squat/deadlift ([RepThresholds.isLowerBody]) read
  /// from the same connected unit as arm exercises rather than the
  /// leg-designated 'slave' prefix, which has no real hardware behind it
  /// right now. Reading 'slave' there is what left the EMG/baseline/onset/
  /// offset/phase diagnostics completely empty for squat/deadlift - same
  /// failure mode as the single-arm-band issue [ArmSide] fixes for arm
  /// exercises, just without a label to pick since legs aren't left/right.
  ///
  /// [thresholds] is accepted for forward-compatibility (so callers don't
  /// need to change) and to keep [RepThresholds.isLowerBody] as the single
  /// place that's documented as relevant to channel selection, even though
  /// it isn't consulted here anymore. Once a second working unit is wired
  /// up for legs, restore `thresholds.isLowerBody ? lowerBodyUnitPrefix :
  /// upperBodyUnitPrefix`.
  static String unitPrefixFor(RepThresholds thresholds) => connectedUnitPrefix;

  // Shared BLE field-name lookups, single source of truth for every consumer
  // that needs to read the correct unit's data for a given exercise
  // (RepPhaseTracker for angle/ROM, EmgRepDetector for EMG-driven counting).
  static String jointAngleFieldFor(RepThresholds t) => '${unitPrefixFor(t)}_joint_angle';
  static String anchorRollFieldFor(RepThresholds t) => '${unitPrefixFor(t)}_imu1_roll';
  static String anchorPitchFieldFor(RepThresholds t) => '${unitPrefixFor(t)}_imu1_pitch';
  static String emgFieldFor(RepThresholds t) => '${unitPrefixFor(t)}_emg_envelope';
  static String timestampFieldFor(RepThresholds t) => '${unitPrefixFor(t)}_timestamp_ms';
}
