import 'package:flutter/material.dart';

import '../theme/app_colors_enhanced.dart';
import 'anchor_stability_tracker.dart';
import 'exercise_rep_thresholds.dart';
import 'flexion_direction.dart';

/// Live, per-frame classification of how a rep is being executed right now.
/// The whole point is that every color-coded visual channel (limb-state
/// indicator, gauge color, status banner, haptic pulse) reads off the SAME
/// [FormStatus] each frame, computed once by [LiveFormQualityTracker],
/// instead of several widgets independently re-deriving a "good enough"
/// judgment and drifting out of sync with each other.
///
/// Deliberately NOT named `FormState` - Flutter's SDK already has a real
/// `FormState extends State<Form>` (the built-in form-validation widget);
/// reusing that name would collide.
enum FormQuality { good, caution, bad }

/// Which deviation is currently driving a non-good [FormStatus.overall] -
/// `none` when everything is good.
enum DeviationType { none, romUndershoot, romHyperextension, sway }

/// Immutable snapshot bundling both live quality signals for one sensor
/// side (left or right) at one point in time.
class FormStatus {
  const FormStatus({
    required this.romQuality,
    required this.romReason,
    required this.swayQuality,
    required this.swayReason,
    this.swayRollDeltaDeg = 0,
    this.swayPitchDeltaDeg = 0,
    this.romProgressFrac = 0,
    this.jointAngleBaseline = 0,
  });

  final FormQuality romQuality;
  final String romReason;
  final FormQuality swayQuality;
  final String swayReason;

  /// Live re-zero reference for the DISPLAYED jointAngle - see
  /// [LiveFormQualityTracker]'s stillness gate. Callers should show
  /// `jointAngle - jointAngleBaseline`, not raw `jointAngle`: this is
  /// refreshed every time the limb is detected at rest (a stillness check,
  /// immune to absolute offset), so any magnetometer-free yaw drift
  /// accumulated since the last re-zero is wiped out before the next rep
  /// rather than shown as a nonzero "neutral" position. Purely a display
  /// correction - the ROM classification below still judges the raw
  /// jointAngle against the calibrated extension/flexion thresholds, which
  /// were themselves captured in raw jointAngle space.
  final double jointAngleBaseline;

  /// Signed roll/pitch components of the current sway deviation from the
  /// live-captured baseline - same field vocabulary as
  /// [RepFormSummary.swayRollDeltaDeg]/[RepFormSummary.swayPitchDeltaDeg].
  /// Feeds the separate lean-indicator visual (see lean_indicator.dart).
  final double swayRollDeltaDeg;
  final double swayPitchDeltaDeg;

  /// [FlexionDirection.progressFrac] at this sample, clamped to [0, 1] - 0 at
  /// the rest/extension reference, 1.0 at the flexion target. Drives the
  /// limb-state indicator's ROM progress bar; unclamped upstream (progress
  /// can exceed 1 past target or go negative on hyperextension) is still what
  /// [LiveFormQualityTracker._classifyRom] judges against - this is purely a
  /// display-friendly clamp of the same underlying signal.
  final double romProgressFrac;

  /// Worst-of-both-signals, in priority order: ROM bad, sway bad, ROM
  /// caution, sway caution, else good. This is the single value every
  /// synchronized visual channel ultimately keys off.
  FormQuality get overall {
    if (romQuality == FormQuality.bad) return FormQuality.bad;
    if (swayQuality == FormQuality.bad) return FormQuality.bad;
    if (romQuality == FormQuality.caution) return FormQuality.caution;
    if (swayQuality == FormQuality.caution) return FormQuality.caution;
    return FormQuality.good;
  }

  /// Same priority order as [overall] - which specific deviation is
  /// responsible for the current non-good state.
  DeviationType get activeDeviation {
    if (romQuality == FormQuality.bad) return DeviationType.romHyperextension;
    if (swayQuality == FormQuality.bad) return DeviationType.sway;
    if (romQuality == FormQuality.caution) return DeviationType.romUndershoot;
    if (swayQuality == FormQuality.caution) return DeviationType.sway;
    return DeviationType.none;
  }

  /// Same priority order as [overall] - the single line shown on
  /// FormStatusBanner, so the banner text always agrees with the color
  /// every other channel just switched to.
  String get bannerMessage {
    if (romQuality == FormQuality.bad) return romReason;
    if (swayQuality == FormQuality.bad) return swayReason;
    if (romQuality == FormQuality.caution) return romReason;
    if (swayQuality == FormQuality.caution) return swayReason;
    return 'Good form';
  }

  static const FormStatus initial = FormStatus(
    romQuality: FormQuality.good,
    romReason: 'Good form',
    swayQuality: FormQuality.good,
    swayReason: 'Stable',
  );
}

Color colorForFormQuality(FormQuality quality) {
  switch (quality) {
    case FormQuality.good:
      return AppColorsEnhanced.successGreen;
    case FormQuality.caution:
      return AppColorsEnhanced.accentOrange;
    case FormQuality.bad:
      return AppColorsEnhanced.errorRed;
  }
}

/// Live per-sample hysteresis classifier - one instance per sensor side
/// (left/right), fed every sample via [update]. Deliberately standalone, no
/// [RepThresholds]-only dependency and no `RepPhaseTracker` link: only one of
/// the three screens that embed `LiveTrackingFeed` even owns a
/// `RepPhaseTracker`, so this has to work from just jointAngle + the anchor
/// IMU's roll/pitch - the same two numbers `LiveTrackingFeed` already reads
/// off the BLE stream for its own angle/min/max bookkeeping.
///
/// Threshold constants below are first-pass estimates, not measured against
/// real reps - same caveat already carried by
/// `RepPhaseTracker._anchorSwayThresholdDeg` and the per-exercise angles in
/// `ExerciseRepThresholds`. Tune once labeled correct/deviation rep data
/// exists.
class LiveFormQualityTracker {
  LiveFormQualityTracker({required RepThresholds thresholds})
      : _thresholds = thresholds,
        _flexion = FlexionDirection.fromThresholds(thresholds);

  RepThresholds _thresholds;

  // Direction-agnostic view of jointAngle: converts this session's arbitrary
  // raw sign into "degrees toward the calibrated flexion direction" so ROM
  // and hyperextension are judged by magnitude/direction, never by raw sign
  // (see flexion_direction.dart).
  FlexionDirection _flexion;

  double? _baselineRoll;
  double? _baselinePitch;
  double? _jointAngleBaseline;

  // Stillness gate: the single "at rest" signal every baseline capture below
  // (anchor sway AND jointAngleBaseline) re-arms from. This
  // is deliberately a DELTA/motion test, not an absolute-angle window - a
  // resting limb is defined by "not currently moving", which stays valid
  // even after jointAngle has drifted away from wherever it sat at the last
  // calibration. Prefers the raw gyro magnitude (a direct angular-velocity
  // reading) when the caller supplies one; falls back to the spread
  // (max-min) of jointAngle itself over the same window when it doesn't.
  final List<_TimedSample> _gyroWindow = [];
  final List<_TimedSample> _jointAngleWindow = [];
  bool _forceRezero = false;

  static const int _stillnessWindowMs = 400;

  // Typical resting MEMS gyro noise floor is a couple deg/s; real rep motion
  // is tens-to-hundreds of deg/s, so this leaves comfortable margin without
  // being so loose that a slow drift-y movement reads as "still".
  static const double _stillnessGyroMagnitudeDegPerSec = 15.0;

  // Fallback when no gyro magnitude is supplied: jointAngle shouldn't wander
  // more than a couple degrees of jitter while genuinely at rest.
  static const double _stillnessJointAngleSpreadDeg = 3.0;

  // Placeholder, unmeasured against real EMG data (same caveat as the
  // hysteresis constants below) - deliberately generous so it only excludes
  // clear muscle activation, not resting noise, until tuned against labeled
  // sessions.
  static const double _stillnessEmgEnvelopeThreshold = 300.0;

  FormQuality _romQuality = FormQuality.good;
  FormQuality _swayQuality = FormQuality.good;
  double _progressHighWaterMark = 0;

  bool _lastIsAtRest = false;

  /// The stillness-gate result from the most recent [update] - the firmware
  /// never sends an atRest flag (see the dataset recorder's packet-audit
  /// doc), so this is the app-side equivalent (gyro magnitude + EMG),
  /// exposed so per-row dataset logging and rep-completion gating can use the
  /// exact same signal the live baseline re-zero already trusts.
  bool get isAtRest => _lastIsAtRest;

  // "Back near the calibrated rest angle" proxy, in normalized progress
  // space (0 = at extensionAngle) - ONLY for resetting the ROM high-water
  // mark below, so each rep's excursion is judged independently. This is
  // deliberately still an absolute-angle check rather than the stillness
  // gate above: the high-water mark must stay put while the limb pauses
  // anywhere mid-rep (e.g. holding peak contraction), and only reset once
  // the rep has actually returned near the extension end - stillness alone
  // can't tell "paused at the top" from "resting at the bottom", but this
  // absolute check can. (The stillness gate is what fixes drift for the
  // baselines below; this constant fixes a different problem - marking a
  // rep "concluded" - and was never drift-sensitive in the same way.)
  static const double _restProgressThreshold = 0.15;
  static const double _reversalSlack = 0.05;

  // ROM hyperextension: degrees the joint has overshot past the calibrated
  // extensionAngle reference, in the direction opposite the working range
  // (e.g. an elbow bending backward past its "straight" calibration point).
  // Hysteresis: only enters "bad" past the enter margin, only clears once
  // back within the (smaller) exit margin.
  static const double _romHyperextendEnterDeg = 8.0;
  static const double _romHyperextendExitDeg = 4.0;

  // ROM undershoot: how close (in degrees, converted to normalized progress
  // via the exercise's own extension/flexion span) the peak of a rep must
  // get to the flexion target to count as "reached".
  static const double _romNearTargetMarginDeg = 15.0;

  // Sway (anchor IMU roll/pitch deviation from its live-captured baseline).
  // Enter/exit-bad intentionally matches
  // RepPhaseTracker._anchorSwayThresholdDeg (15.0) - live "bad" sway should
  // roughly agree with what the post-hoc excessiveSway flag would later
  // report, not invent an unrelated number.
  static const double _swayEnterBadDeg = 15.0;
  static const double _swayExitBadDeg = 10.0;
  static const double _swayEnterCautionDeg = 8.0;
  static const double _swayExitCautionDeg = 5.0;

  FormStatus update({
    required double jointAngle,
    required double anchorRoll,
    required double anchorPitch,
    int? timestampMs,
    double? gyroMagnitudeDegPerSec,
    double? emgEnvelope,
  }) {
    // Lock the flexion direction on the first real bend, then judge ROM by
    // how far along THAT direction the joint is (a magnitude), so a session
    // whose mounting flips jointAngle's sign reads full flexion as full
    // flexion instead of as hyperextension. See flexion_direction.dart.
    // Pass the RAW nullable timestamp (not the DateTime.now() fallback used
    // below for the stillness gate) - observe()'s debounce needs a genuine
    // "unknown elapsed time" signal when the caller has none, not a
    // fabricated one that would make consecutive calls look artificially
    // close together.
    _flexion.observe(jointAngle, tsMs: timestampMs);
    final progress = _flexion.progressFrac(jointAngle);

    final isAtRest = _consumeForceRezero() ||
        _computeIsAtRest(
          jointAngle: jointAngle,
          timestampMs: timestampMs ?? DateTime.now().millisecondsSinceEpoch,
          gyroMagnitudeDegPerSec: gyroMagnitudeDegPerSec,
          emgEnvelope: emgEnvelope,
        );
    _lastIsAtRest = isAtRest;

    final rom = _classifyRom(jointAngle: jointAngle, progress: progress);
    _updateBaselines(isAtRest, anchorRoll, anchorPitch, jointAngle);
    final sway = _classifySway(anchorRoll, anchorPitch);

    return FormStatus(
      romQuality: rom.quality,
      romReason: rom.reason,
      swayQuality: sway.quality,
      swayReason: sway.reason,
      swayRollDeltaDeg: sway.dRoll,
      swayPitchDeltaDeg: sway.dPitch,
      romProgressFrac: progress.clamp(0.0, 1.0),
      jointAngleBaseline: _jointAngleBaseline!,
    );
  }

  /// Marks the very next [update] call as "at rest" regardless of what the
  /// stillness gate actually measures - the manual re-zero affordance in the
  /// live-form UI. A button press is itself the user's assertion that the
  /// limb is still right now, so this deliberately bypasses the gate instead
  /// of waiting for it to agree.
  void requestRezero() {
    _forceRezero = true;
  }

  bool _consumeForceRezero() {
    if (!_forceRezero) return false;
    _forceRezero = false;
    return true;
  }

  /// The single stillness signal every baseline capture below re-arms from -
  /// see the field doc above. [emgEnvelope] gates both branches: sustained
  /// muscle activation means the limb is being held under tension, not
  /// truly at rest, even if it happens to be momentarily motionless.
  bool _computeIsAtRest({
    required double jointAngle,
    required int timestampMs,
    double? gyroMagnitudeDegPerSec,
    double? emgEnvelope,
  }) {
    final emgLow = emgEnvelope == null || emgEnvelope <= _stillnessEmgEnvelopeThreshold;
    if (!emgLow) return false;

    if (gyroMagnitudeDegPerSec != null) {
      _pushSample(_gyroWindow, timestampMs, gyroMagnitudeDegPerSec);
      return _maxValue(_gyroWindow) <= _stillnessGyroMagnitudeDegPerSec;
    }

    _pushSample(_jointAngleWindow, timestampMs, jointAngle);
    return _spread(_jointAngleWindow) <= _stillnessJointAngleSpreadDeg;
  }

  void _pushSample(List<_TimedSample> window, int timestampMs, double value) {
    window.add(_TimedSample(timestampMs, value));
    window.removeWhere((s) => timestampMs - s.timestampMs > _stillnessWindowMs);
  }

  double _spread(List<_TimedSample> window) {
    if (window.isEmpty) return 0;
    var lo = window.first.value;
    var hi = window.first.value;
    for (final s in window) {
      if (s.value < lo) lo = s.value;
      if (s.value > hi) hi = s.value;
    }
    return hi - lo;
  }

  double _maxValue(List<_TimedSample> window) {
    var hi = 0.0;
    for (final s in window) {
      if (s.value > hi) hi = s.value;
    }
    return hi;
  }

  ({FormQuality quality, String reason}) _classifyRom({
    required double jointAngle,
    required double progress,
  }) {
    // >0 once the joint has moved past its resting reference in the direction
    // OPPOSITE the calibrated flexion direction - i.e. genuine
    // hyperextension, defined relative to the locked flexion direction rather
    // than to jointAngle's arbitrary raw sign.
    final hyperextensionDeg = -_flexion.progressDeg(jointAngle);

    final stayBad = _romQuality == FormQuality.bad && hyperextensionDeg > _romHyperextendExitDeg;
    final enterBad = hyperextensionDeg >= _romHyperextendEnterDeg;

    if (enterBad || stayBad) {
      _romQuality = FormQuality.bad;
      return (quality: _romQuality, reason: 'Hyperextension');
    }

    // Reset the high-water-mark once back near rest so each rep excursion is
    // judged independently, rather than a strong earlier rep masking a weak
    // later one.
    if (progress < _restProgressThreshold) {
      _progressHighWaterMark = 0;
    } else if (progress > _progressHighWaterMark) {
      _progressHighWaterMark = progress;
    }

    final span = _flexion.spanDeg;
    final marginFrac = span == 0 ? 0.0 : (_romNearTargetMarginDeg / span);
    final reachedNearTarget = _progressHighWaterMark >= (1.0 - marginFrac);
    final isReversingNow = progress < _progressHighWaterMark - _reversalSlack;

    _romQuality = reachedNearTarget
        ? FormQuality.good
        : (isReversingNow ? FormQuality.caution : FormQuality.good);

    return (
      quality: _romQuality,
      reason: _romQuality == FormQuality.caution ? 'Incomplete range - go deeper' : 'Good ROM',
    );
  }

  void _updateBaselines(
    bool isAtRest,
    double anchorRoll,
    double anchorPitch,
    double jointAngle,
  ) {
    if (_baselineRoll == null || _baselinePitch == null || _jointAngleBaseline == null) {
      // First-ever sample - unaveraged, self-corrects on the next at-rest
      // re-arm below (unlike RepPhaseTracker's idle-window EMG baseline,
      // this is a live indicator, not a recorded metric).
      _baselineRoll = anchorRoll;
      _baselinePitch = anchorPitch;
      _jointAngleBaseline = jointAngle;
    } else if (isAtRest) {
      // Continuously re-arm while resting (so long-set drift isn't misread
      // as sway/jointAngle offset), frozen once a rep excursion begins so
      // mid-rep readings are measured against where the limb started THIS
      // rep. Both baselines are captured at the exact same moments so they
      // stay mutually consistent.
      _baselineRoll = anchorRoll;
      _baselinePitch = anchorPitch;
      _jointAngleBaseline = jointAngle;
    }
  }

  ({FormQuality quality, String reason, double dRoll, double dPitch}) _classifySway(
    double anchorRoll,
    double anchorPitch,
  ) {
    final deviation = signedAngularDeviation(anchorRoll, anchorPitch, _baselineRoll!, _baselinePitch!);
    final mag = deviation.magnitudeDeg;

    switch (_swayQuality) {
      case FormQuality.bad:
        if (mag < _swayExitBadDeg) {
          _swayQuality = mag < _swayExitCautionDeg ? FormQuality.good : FormQuality.caution;
        }
      case FormQuality.caution:
        if (mag >= _swayEnterBadDeg) {
          _swayQuality = FormQuality.bad;
        } else if (mag < _swayExitCautionDeg) {
          _swayQuality = FormQuality.good;
        }
      case FormQuality.good:
        if (mag >= _swayEnterBadDeg) {
          _swayQuality = FormQuality.bad;
        } else if (mag >= _swayEnterCautionDeg) {
          _swayQuality = FormQuality.caution;
        }
    }

    final label = _thresholds.isLowerBody ? 'Knee/hip sway' : 'Elbow flaring';
    final reason = _swayQuality == FormQuality.good ? 'Stable' : label;
    return (quality: _swayQuality, reason: reason, dRoll: deviation.dRollDeg, dPitch: deviation.dPitchDeg);
  }

  /// Clears all hysteresis/baseline state - call when the exercise (and
  /// therefore [RepThresholds]) changes under a still-mounted widget.
  void reset({RepThresholds? thresholds}) {
    if (thresholds != null) _thresholds = thresholds;
    // Rebuild the flexion calibration for the (possibly new) thresholds and
    // re-arm it so the flexion direction is relearned from the next session's
    // first bend.
    _flexion = FlexionDirection.fromThresholds(_thresholds);
    _baselineRoll = null;
    _baselinePitch = null;
    _jointAngleBaseline = null;
    _gyroWindow.clear();
    _jointAngleWindow.clear();
    _forceRezero = false;
    _romQuality = FormQuality.good;
    _swayQuality = FormQuality.good;
    _progressHighWaterMark = 0;
    _lastIsAtRest = false;
  }
}

/// One reading in a [LiveFormQualityTracker] stillness window - just enough
/// to evict samples older than the window and compute a spread/max over
/// what's left.
class _TimedSample {
  const _TimedSample(this.timestampMs, this.value);
  final int timestampMs;
  final double value;
}
