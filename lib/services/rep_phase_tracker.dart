import 'anchor_stability_tracker.dart';
import 'exercise_rep_thresholds.dart';
import 'flexion_direction.dart';
import 'rep_form_summary.dart';

/// Rep-counting state machine, driven by the IMU joint angle of whichever
/// unit (master/slave) is physically worn on the limb this exercise moves -
/// see [ExerciseRepThresholds.unitPrefixFor] - using an exercise's
/// [RepThresholds]:
///
/// idle            -> arm at rest, angle at the extension threshold
/// concentric      -> lifting/descending, angle moving toward the flexion threshold
/// peakContraction -> angle has crossed the flexion threshold (not yet counted)
/// eccentric       -> returning, angle moving back toward the extension threshold
///
/// A rep only counts once the user returns to idle (flexion progress crosses
/// back to the extension/rest reference), so partial reps and angle jitter
/// near a threshold don't get double-counted. The state machine is driven by
/// direction-agnostic "flexion progress" ([FlexionDirection]): jointAngle's
/// raw sign is arbitrary per session (mirror-image mountings flip it), and
/// even the configured extension->flexion direction can be flipped relative
/// to how the band was actually strapped on, so the flexion direction is
/// locked from the first real bend and everything downstream works in
/// magnitude toward that direction. This subsumes the old ascending
/// (bicep curl, squat) vs. descending (tricep pushdown, which starts bent
/// and straightens out) special-casing.
enum RepPhase { idle, concentric, peakContraction, eccentric }

/// Plain Dart class (not a widget/ChangeNotifier) - the caller owns an
/// instance, feeds it samples via [addSample], and re-renders itself
/// (e.g. via setState) when needed. Also segments the raw sample stream into
/// per-rep buckets ("Rep 1", "Rep 2", ...) for export/analysis.
class RepPhaseTracker {
  RepPhaseTracker({required RepThresholds thresholds, int? targetReps})
      : _thresholds = thresholds,
        _targetReps = targetReps,
        _flexion = FlexionDirection.fromThresholds(thresholds),
        _lastAngle = thresholds.extensionAngle,
        _jointAngleField = ExerciseRepThresholds.jointAngleFieldFor(thresholds),
        _anchorRollField = ExerciseRepThresholds.anchorRollFieldFor(thresholds),
        _anchorPitchField = ExerciseRepThresholds.anchorPitchFieldFor(thresholds),
        _emgField = ExerciseRepThresholds.emgFieldFor(thresholds),
        _timestampField = ExerciseRepThresholds.timestampFieldFor(thresholds);

  final RepThresholds _thresholds;
  final int? _targetReps;

  // Direction-agnostic view of jointAngle. The state machine below is driven
  // entirely by "flexion progress" (degrees toward the calibrated flexion
  // direction) instead of raw signed angle vs. an ascending/descending
  // assumption, so a session whose mounting flips jointAngle's sign still
  // counts reps correctly. The flexion direction is locked from the first
  // real bend (see flexion_direction.dart). The raw signed angle is still
  // what gets buffered/exported unchanged - only the phase logic uses this.
  final FlexionDirection _flexion;

  // BLE field names for the unit physically worn on the limb this exercise
  // moves - resolved once from [RepThresholds.isLowerBody] (this is the fix
  // for the bug where rep counting always read 'master_joint_angle'
  // regardless of exercise, silently breaking squat/deadlift whenever the leg
  // unit was the slave).
  final String _jointAngleField;
  final String _anchorRollField;
  final String _anchorPitchField;
  final String _emgField;
  final String _timestampField;

  /// Safety cap on the in-progress rep buffer. If the angle thresholds don't
  /// match the exercise/hardware and the state machine never reaches "rep
  /// complete", _activeRepBuffer would otherwise grow forever for as long as
  /// the device stays connected - this was observed to grow large enough to
  /// get the whole app killed by Android's low-memory killer. Once over the
  /// cap, oldest samples are dropped (sliding window) so memory stays bounded
  /// while still preserving the most recent context if exported.
  static const int _maxActiveRepBufferSize = 2000;

  RepPhase _phase = RepPhase.idle;
  double _lastAngle;
  int? _lastSampleTsMs;
  int _repCount = 0;
  List<Map<String, dynamic>> _activeRepBuffer = [];
  final Map<String, List<Map<String, dynamic>>> _repSegments = {};
  final Map<String, RepFormSummary> _repFormSummaries = {};

  // Form-quality bookkeeping for the rep currently in progress.
  double? _anchorBaselineRoll;
  double? _anchorBaselinePitch;
  double _maxAnchorDeviationDeg = 0;
  double _swayRollDeltaDeg = 0;
  double _swayPitchDeltaDeg = 0;
  double _minAngleSeen = 0;
  double _maxAngleSeen = 0;
  double _onsetVelocityDegPerMs = 0;
  final List<double> _idleEmgSamples = [];
  double _idleEmgBaseline = 0;
  final List<double> _concentricEmgSamples = [];
  int? _phaseEnteredAtMs;
  int _concentricMs = 0;
  int _eccentricMs = 0;

  RepPhase get phase => _phase;
  int get repCount => _repCount;
  Map<String, List<Map<String, dynamic>>> get repSegments => Map.unmodifiable(_repSegments);
  Map<String, RepFormSummary> get repFormSummaries => Map.unmodifiable(_repFormSummaries);
  bool get isComplete => _targetReps != null && _repCount >= _targetReps;

  /// How long (ms) the current phase has been active, as of the most recent
  /// sample - 0 if timestamps aren't available. Unlike [RepFormSummary]'s
  /// per-rep fields, this is live/in-progress: it's what lets a consumer
  /// notice "stuck mid-rep, not yet failed/completed" (e.g. a squat that's
  /// stalled partway up) in real time, rather than only after the rep
  /// finishes one way or the other.
  int get currentPhaseElapsedMs {
    if (_lastSampleTsMs == null || _phaseEnteredAtMs == null) return 0;
    return _lastSampleTsMs! - _phaseEnteredAtMs!;
  }

  /// Number of samples buffered for the rep currently in progress. Bounded
  /// by [_maxActiveRepBufferSize] - exposed for diagnostics/testing.
  int get activeBufferLength => _activeRepBuffer.length;

  /// Feed one telemetry sample. Returns true if this sample completed a rep.
  bool addSample(Map<String, dynamic> data) {
    final angle = (data[_jointAngleField] as num?)?.toDouble() ?? _lastAngle;
    final roll = (data[_anchorRollField] as num?)?.toDouble() ?? 0.0;
    final pitch = (data[_anchorPitchField] as num?)?.toDouble() ?? 0.0;
    final emg = (data[_emgField] as num?)?.toDouble() ?? 0.0;
    final tsMs = (data[_timestampField] as num?)?.toInt();

    // Lock the flexion direction on the first real bend, then run the whole
    // state machine in "degrees toward flexion" space: >0 means bent toward
    // the flexion target, the full span means the target is reached, back to
    // <=0 means returned to the start. This replaces the old raw-angle vs.
    // ascending/descending comparisons so an arbitrary session sign can't
    // invert rep detection.
    _flexion.observe(angle, tsMs: tsMs);
    final flexionProgress = _flexion.progressDeg(angle);
    final lastFlexionProgress = _flexion.progressDeg(_lastAngle);
    final span = _flexion.spanDeg;
    RepPhase nextPhase = _phase;

    switch (_phase) {
      case RepPhase.idle:
        _idleEmgSamples.add(emg);
        final leavingExtension = flexionProgress > 0;
        if (leavingExtension) nextPhase = RepPhase.concentric;
        break;
      case RepPhase.concentric:
        _concentricEmgSamples.add(emg);
        final reachedFlexion = flexionProgress >= span;
        if (reachedFlexion) nextPhase = RepPhase.peakContraction;
        break;
      case RepPhase.peakContraction:
        final reversing = flexionProgress < lastFlexionProgress;
        if (reversing) nextPhase = RepPhase.eccentric;
        break;
      case RepPhase.eccentric:
        final backToExtension = flexionProgress <= 0;
        if (backToExtension) nextPhase = RepPhase.idle;
        break;
    }

    if (_anchorBaselineRoll != null && _anchorBaselinePitch != null) {
      final deviation = signedAngularDeviation(roll, pitch, _anchorBaselineRoll!, _anchorBaselinePitch!);
      if (deviation.magnitudeDeg > _maxAnchorDeviationDeg) {
        _maxAnchorDeviationDeg = deviation.magnitudeDeg;
        _swayRollDeltaDeg = deviation.dRollDeg;
        _swayPitchDeltaDeg = deviation.dPitchDeg;
      }
    }

    // Buffer every sample that's part of an in-progress or just-finished rep
    // (i.e. everything except samples while sitting idle between reps).
    final staysIdle = _phase == RepPhase.idle && nextPhase == RepPhase.idle;
    if (!staysIdle) {
      _activeRepBuffer.add(data);
      if (_activeRepBuffer.length > _maxActiveRepBufferSize) {
        _activeRepBuffer.removeAt(0);
      }
      if (angle < _minAngleSeen) _minAngleSeen = angle;
      if (angle > _maxAngleSeen) _maxAngleSeen = angle;
    }

    if (_phase != nextPhase) {
      // Phase just changed - close out the phase we're leaving and set up
      // bookkeeping for the one we're entering.
      if (_phase == RepPhase.idle && nextPhase == RepPhase.concentric) {
        _anchorBaselineRoll = roll;
        _anchorBaselinePitch = pitch;
        _maxAnchorDeviationDeg = 0;
        _swayRollDeltaDeg = 0;
        _swayPitchDeltaDeg = 0;
        _minAngleSeen = angle;
        _maxAngleSeen = angle;
        // Angular velocity from the last idle sample to this, the first
        // concentric one - a sudden high value here means the rep was
        // yanked/jerked into motion rather than started smoothly (see
        // RepFormSummary.onsetVelocityDegPerMs).
        _onsetVelocityDegPerMs = (tsMs != null && _lastSampleTsMs != null && tsMs != _lastSampleTsMs)
            ? (angle - _lastAngle).abs() / (tsMs - _lastSampleTsMs!).abs()
            : 0;
        _idleEmgBaseline = _average(_idleEmgSamples);
        _idleEmgSamples.clear();
        _concentricEmgSamples.clear();
      } else if (_phase == RepPhase.concentric && nextPhase == RepPhase.peakContraction) {
        _concentricMs = _elapsedSincePhaseEntry(tsMs);
      } else if (_phase == RepPhase.eccentric && nextPhase == RepPhase.idle) {
        _eccentricMs = _elapsedSincePhaseEntry(tsMs);
      }
      _phaseEnteredAtMs = tsMs;
    }

    final repJustCompleted = _phase == RepPhase.eccentric && nextPhase == RepPhase.idle;
    if (repJustCompleted) {
      _repCount++;
      _repSegments['Rep $_repCount'] = List.of(_activeRepBuffer);
      final concentricEmgAvg = _average(_concentricEmgSamples);
      _repFormSummaries['Rep $_repCount'] = RepFormSummary(
        concentricMs: _concentricMs,
        eccentricMs: _eccentricMs,
        maxAnchorDeviationDeg: _maxAnchorDeviationDeg,
        engagementRatio: _idleEmgBaseline == 0 ? 0 : concentricEmgAvg / _idleEmgBaseline,
        fastEccentric: _concentricMs > 0 && _eccentricMs < _concentricMs * 0.5,
        excessiveSway: _maxAnchorDeviationDeg > _anchorSwayThresholdDeg,
        lowEngagement: _idleEmgBaseline > 0 && concentricEmgAvg < _idleEmgBaseline * 1.2,
        romAchievedDeg: (_maxAngleSeen - _minAngleSeen).abs(),
        swayRollDeltaDeg: _swayRollDeltaDeg,
        swayPitchDeltaDeg: _swayPitchDeltaDeg,
        onsetVelocityDegPerMs: _onsetVelocityDegPerMs,
      );
      _activeRepBuffer = [];
    }

    _lastAngle = angle;
    _lastSampleTsMs = tsMs;
    _phase = nextPhase;
    return repJustCompleted;
  }

  /// Anchor (proximal IMU) deviation beyond this is flagged as excess sway -
  /// elbow swinging on curls/pushdowns, or excess torso/hip travel on
  /// squat/deadlift. Not yet measured against real reps - same caveat as
  /// the angle thresholds above, tune once real "bad rep" data exists.
  static const double _anchorSwayThresholdDeg = 15.0;

  double _average(List<double> values) {
    if (values.isEmpty) return 0;
    return values.reduce((a, b) => a + b) / values.length;
  }

  int _elapsedSincePhaseEntry(int? nowMs) {
    if (nowMs == null || _phaseEnteredAtMs == null) return 0;
    return nowMs - _phaseEnteredAtMs!;
  }

  void reset() {
    _phase = RepPhase.idle;
    _flexion.reset();
    _lastAngle = _thresholds.extensionAngle;
    _lastSampleTsMs = null;
    _repCount = 0;
    _activeRepBuffer = [];
    _repSegments.clear();
    _repFormSummaries.clear();
    _anchorBaselineRoll = null;
    _anchorBaselinePitch = null;
    _maxAnchorDeviationDeg = 0;
    _swayRollDeltaDeg = 0;
    _swayPitchDeltaDeg = 0;
    _minAngleSeen = 0;
    _maxAngleSeen = 0;
    _onsetVelocityDegPerMs = 0;
    _idleEmgSamples.clear();
    _idleEmgBaseline = 0;
    _concentricEmgSamples.clear();
    _phaseEnteredAtMs = null;
    _concentricMs = 0;
    _eccentricMs = 0;
  }
}
