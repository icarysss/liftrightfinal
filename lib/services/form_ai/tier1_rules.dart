/// Tier-1 (ROM-based) form rules - a Dart port of liftright_rules.py.
///
/// Each rule compares a completed rep's `rom_deg` against a per-exercise
/// threshold. `rom_deg` is the frame-invariant trigger (invariant to sensor
/// offset and baseline drift). Thresholds are the exact values validated on
/// 1054 labeled reps; 'loose' (few false alarms) is the live default because a
/// false buzz/flag on a good rep erodes trust more than a missed one.
///
/// If you need to retune, edit liftright_rules.py's THRESHOLDS and mirror the
/// number here (keep the two in sync - the Python file stays the source of
/// truth and the paper's evidence table).
library;

enum FormExercise { squat, rdl, bicep, tricep }

enum Tier1Sensitivity { loose, balanced }

/// One ROM rule. [low] true => fire when rom < threshold (incomplete range);
/// false => fire when rom > threshold (excessive range).
class _Tier1Rule {
  const _Tier1Rule({
    required this.error,
    required this.low,
    required this.loose,
    required this.balanced,
    required this.message,
    this.enabled = true,
  });

  final String error;
  final bool low;
  final double loose;
  final double balanced;
  final String message;

  /// Disabled rules are never evaluated. squat/knees_past_toes is disabled: it
  /// does NOT separate on rom_deg (good deep squats reach HIGHER rom than the
  /// bad examples), so it is unusable and must be unreachable from feedback.
  final bool enabled;

  double threshold(Tier1Sensitivity s) =>
      s == Tier1Sensitivity.balanced ? balanced : loose;

  bool fires(double rom, Tier1Sensitivity s) {
    final t = threshold(s);
    return low ? rom < t : rom > t;
  }
}

/// Per-exercise rules, mirroring liftright_rules.THRESHOLDS + FEEDBACK.
///
/// bicep is the VALIDATED COMBINED "incomplete ROM" detector: incomplete_curl
/// and incomplete_extension share the same low-ROM signature and threshold, and
/// only the combined detection is validated (the curl-vs-extension split is a
/// per-session heuristic). So it is a single rule with a combined message.
const Map<FormExercise, List<_Tier1Rule>> _rules = {
  FormExercise.squat: [
    _Tier1Rule(
      error: 'shallow_depth',
      low: true,
      loose: 38.3,
      balanced: 50.6,
      message: 'Squat deeper - hit full depth before standing up.',
    ),
    _Tier1Rule(
      error: 'knees_past_toes',
      low: false,
      loose: 96.9,
      balanced: 90.0,
      message: '', // never surfaced
      enabled: false, // low-confidence, does not separate on ROM - UNUSABLE
    ),
  ],
  FormExercise.rdl: [
    _Tier1Rule(
      error: 'excessive_knee_bend',
      low: false,
      loose: 55.0,
      balanced: 52.2,
      message: 'Too much knee bend - hinge at the hips, keep the shins vertical.',
    ),
  ],
  FormExercise.bicep: [
    _Tier1Rule(
      error: 'incomplete_rom',
      low: true,
      loose: 102.8,
      balanced: 102.8,
      message: 'Full range each rep - curl all the way up and lower all the way down.',
    ),
  ],
  FormExercise.tricep: [
    _Tier1Rule(
      error: 'incomplete_extension',
      low: true,
      loose: 107.3,
      balanced: 103.9,
      message: 'Extend fully - lock out at the bottom of the pushdown.',
    ),
  ],
};

/// Result of tier-1 evaluation for one rep.
class Tier1Result {
  const Tier1Result.pass()
      : fired = false,
        error = null,
        message = null;
  const Tier1Result.fired(this.error, this.message) : fired = true;

  final bool fired;
  final String? error;
  final String? message;
}

/// Evaluate every ENABLED rule for [exercise] against [romDeg]; return the first
/// that fires (or a pass). knees_past_toes is disabled and can never fire.
Tier1Result evaluateTier1(
  FormExercise exercise,
  double romDeg, {
  Tier1Sensitivity sensitivity = Tier1Sensitivity.loose,
}) {
  for (final rule in _rules[exercise] ?? const <_Tier1Rule>[]) {
    if (!rule.enabled) continue;
    if (rule.fires(romDeg, sensitivity)) {
      return Tier1Result.fired(rule.error, rule.message);
    }
  }
  return const Tier1Result.pass();
}
