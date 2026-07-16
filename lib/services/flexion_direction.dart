import 'dart:math' as math;

import 'exercise_rep_thresholds.dart';

/// Direction-agnostic projection of the firmware's raw jointAngle onto an
/// exercise's flexion axis.
///
/// The firmware reports jointAngle as a swing magnitude relative to the
/// calibrated "straight" pose, but which way that swing ends up *signed* is
/// an arbitrary artifact of how the band happened to be strapped on this
/// session - the same physical full-flexion can arrive as +140 on one
/// mounting and -140 on the mirror-image one. Neither is "more correct" and
/// neither means bad form. This helper strips out that arbitrariness: it
/// locks the flexion direction from the first real bend of the session
/// ("whichever way the joint first moves away from straight is flexion"),
/// then reports how far along THAT direction the joint currently sits, as a
/// signed magnitude that is >= 0 while flexing and < 0 only for genuine
/// hyperextension (moving the opposite way past the straight/rest reference)
/// - in either mounting sign.
///
/// Only the live form/ROM/rep-counting/display logic routes through here.
/// The raw signed jointAngle is left completely untouched for data logging
/// (see the recording/export path), so nothing here changes what gets stored.
///
/// Before the first bend is seen, [flexionSign] falls back to the direction
/// the exercise's configured [RepThresholds] imply
/// ([RepThresholds.isAscending]); the observed first bend overrides that the
/// moment real motion appears, which is what makes a mirror-mounted
/// (sign-flipped) session behave identically to a normally-mounted one.
class FlexionDirection {
  FlexionDirection({
    required double extensionAngle,
    required double flexionAngle,
  })  : _extension = extensionAngle,
        _spanDeg = (flexionAngle - extensionAngle).abs(),
        _configSign = (flexionAngle - extensionAngle) < 0 ? -1 : 1 {
    _sign = _configSign;
  }

  factory FlexionDirection.fromThresholds(RepThresholds t) =>
      FlexionDirection(extensionAngle: t.extensionAngle, flexionAngle: t.flexionAngle);

  /// The resting / "straight" reference the joint sits at between reps - the
  /// same value rep counting and ROM already treat as the start-of-rep angle
  /// ([RepThresholds.extensionAngle]).
  final double _extension;

  /// Full travel of one rep, in degrees - always positive, taken as the
  /// magnitude of the configured extension->flexion span so it is unaffected
  /// by this session's arbitrary jointAngle sign.
  final double _spanDeg;

  /// Direction the configured thresholds expect flexion to move jointAngle
  /// (+1 ascending, -1 descending) - used only until a real bend locks the
  /// observed direction in.
  final int _configSign;

  late int _sign;
  bool _locked = false;

  /// Span-aware lock threshold - replaces the old flat 8deg trigger, which
  /// was small enough relative to a large-span exercise (e.g. bicep curl's
  /// ~105deg) that ordinary at-rest jitter/noise could clear it and latch the
  /// WRONG direction off a single bad sample, silently corrupting every
  /// downstream progress/sign computation for the rest of the session (the
  /// only way out is [reset], which nothing calls automatically). Scales with
  /// how far a full rep of THIS exercise actually travels, with a floor so a
  /// degenerate/zero-span exercise still requires *some* real motion.
  static const double _lockThresholdFrac = 0.12;
  static const double _minLockThresholdDeg = 5.0;

  double get _lockThresholdDeg => math.max(_minLockThresholdDeg, _lockThresholdFrac * _spanDeg);

  /// How long (ms) a candidate direction must be sustained before locking,
  /// when sample timestamps are available - mirrors RepStateMachine's
  /// moveEnterDebounceMs, same rationale: a single noisy/spike sample must
  /// never be enough to latch the direction on its own. Only meaningful with
  /// real timestamps (real BLE telemetry always has them); callers with no
  /// timestamp (e.g. a caller feeding pre-batched/offline samples) fall back
  /// to locking on the first sample that clears the threshold above, same as
  /// before - there's no reliable notion of "elapsed time" to debounce
  /// against without one.
  static const int _lockDebounceMs = 140;

  int? _candidateSign;
  int? _candidateStartMs;

  double get spanDeg => _spanDeg;
  bool get isLocked => _locked;

  /// The locked (or, until then, configured) flexion direction as +1/-1.
  int get flexionSign => _sign;

  /// Feed every raw jointAngle sample, with the sample's timestamp if known.
  /// On a candidate direction sustained for [_lockDebounceMs] (or, with no
  /// timestamp, the first sample past [_lockThresholdDeg]), locks the flexion
  /// direction to whichever way it moved and keeps it for the rest of the
  /// session (until [reset]). No-op once locked.
  void observe(double jointAngle, {int? tsMs}) {
    if (_locked) return;
    final delta = jointAngle - _extension;
    if (delta.abs() < _lockThresholdDeg) {
      _resetCandidate();
      return;
    }
    final sign = delta < 0 ? -1 : 1;

    if (tsMs == null) {
      _sign = sign;
      _locked = true;
      return;
    }

    if (_candidateSign != sign) {
      _candidateSign = sign;
      _candidateStartMs = tsMs;
      return;
    }
    if (tsMs - _candidateStartMs! >= _lockDebounceMs) {
      _sign = sign;
      _locked = true;
      _resetCandidate();
    }
  }

  void _resetCandidate() {
    _candidateSign = null;
    _candidateStartMs = null;
  }

  /// Degrees of flexion past the rest reference, measured along the
  /// calibrated flexion direction: >= 0 while bending toward flexion, < 0
  /// while moving the opposite way (genuine hyperextension). Independent of
  /// whatever raw sign this session's mounting produced.
  double progressDeg(double jointAngle) => (jointAngle - _extension) * _sign;

  /// [progressDeg] as a fraction of a full rep (0 at rest, 1.0 at the flexion
  /// target). Clamped to nothing here - callers that need a bounded value
  /// clamp themselves, since values > 1 (past target) and < 0 (hyperextended)
  /// are both meaningful.
  double progressFrac(double jointAngle) =>
      _spanDeg == 0 ? 0.0 : progressDeg(jointAngle) / _spanDeg;

  /// Re-arm for a new session/exercise: forget the locked direction and fall
  /// back to the configured one until the next first bend.
  void reset() {
    _sign = _configSign;
    _locked = false;
    _resetCandidate();
  }
}
