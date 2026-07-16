import 'exercise_rep_thresholds.dart';

/// EMG envelope is sampled at a fixed point during a chest-press-style
/// movement; resting muscle activity (looking idle) is near zero and rises
/// for the whole duration of a rep (concentric AND eccentric - lowering a
/// weight under control still costs muscle tension), peaking somewhere in
/// the middle. That peak position makes simple peak-picking useless as an
/// onset trigger: by the time the peak happens, the rep already started.
///
/// Instead this is a hysteresis (Schmitt-trigger) onset/offset detector,
/// the standard approach for EMG burst/activity segmentation:
/// - onset: envelope sustained above (adaptive rest baseline * onsetMultiplier)
///   for [minActiveMs] - counts the rep as "started", not "at its peak".
/// - offset: envelope sustained below (baseline * offsetMultiplier, lower
///   than the onset multiplier) for [minRestMs] - counts as "rep complete".
/// - a [refractoryMs] cooldown after each completed rep absorbs any envelope
///   wobble right at the concentric/eccentric handoff so it can't immediately
///   re-trigger a second rep.
///
/// An earlier version also tried to split a long "active" stretch into
/// multiple reps via local peak/valley-following (for fast-cadence reps that
/// never fully relax between each other). That made things worse in
/// practice: ordinary EMG envelope ripple during one sustained
/// squeeze/hold - which gets noisier the longer the hold lasts, since
/// there's just more time for it to wander - kept satisfying any bare
/// relax-then-recontract pattern and over-counting a single rep as several.
///
/// Re-added below in a narrower form that doesn't share that failure mode:
/// mid-active splitting only arms once the envelope has actually dipped
/// below [offsetThreshold] - the same "genuinely relaxing toward rest" bar
/// the full rest-to-complete path already uses, not an arbitrary local
/// minimum - and only fires once the following rise re-clears
/// [onsetThreshold] and holds for [minActiveMs] again, exactly like a fresh
/// onset. Ordinary ripple mid-squeeze sits nowhere near offsetThreshold (a
/// real sustained contraction's envelope stays well above it), so it can't
/// arm the split; a genuine-but-too-short rest between two real reps does.
///
/// Runs alongside [RepPhaseTracker] rather than replacing it: this owns the
/// rep *count* (EMG is the more reliable signal in this system), while
/// RepPhaseTracker keeps providing ROM/tempo/anchor-sway metrics from the
/// IMU for the same exercise.
enum EmgActivityPhase { resting, active }

class EmgRepDetector {
  /// [unitPrefixOverride] reads a specific BLE unit's fields ('master' or
  /// 'slave') instead of the one [ExerciseRepThresholds.unitPrefixFor]
  /// resolves to - used to run a second detector against the other arm's
  /// channel for exercises with two working sensor bands (left + right),
  /// rather than only ever counting the single connected unit.
  EmgRepDetector({
    required RepThresholds thresholds,
    String? unitPrefixOverride,
    this.onsetMultiplier = 2.0,
    this.offsetMultiplier = 1.3,
    this.minActiveMs = 150,
    this.minRestMs = 150,
    this.refractoryMs = 250,
    this.baselineSmoothing = 0.05,
  })  : _emgField = unitPrefixOverride != null
            ? '${unitPrefixOverride}_emg_envelope'
            : ExerciseRepThresholds.emgFieldFor(thresholds),
        _timestampField = unitPrefixOverride != null
            ? '${unitPrefixOverride}_timestamp_ms'
            : ExerciseRepThresholds.timestampFieldFor(thresholds);

  final String _emgField;
  final String _timestampField;

  /// Onset fires once envelope > baseline * onsetMultiplier for minActiveMs.
  final double onsetMultiplier;

  /// Offset fires once envelope < baseline * offsetMultiplier for minRestMs.
  /// Deliberately lower than [onsetMultiplier] so noise hovering near a
  /// single threshold can't toggle the phase back and forth.
  final double offsetMultiplier;

  final int minActiveMs;
  final int minRestMs;
  final int refractoryMs;

  /// Exponential-moving-average smoothing factor for the resting baseline
  /// (only updated while resting, well outside the refractory window) - low
  /// value because electrode contact/sweat drift the true resting level
  /// slowly over a session, not sample to sample.
  final double baselineSmoothing;

  /// How much slower the baseline is allowed to drift *upward* than
  /// downward (relative to [baselineSmoothing]). Without this, every
  /// resting-phase sample that fails to clear onsetThreshold - including
  /// genuine sub-threshold/missed contraction activity, since "below
  /// threshold" is the only test available and the threshold is itself
  /// derived from the baseline - nudges the baseline up, which raises
  /// onsetThreshold (baseline * onsetMultiplier) even further out of reach.
  /// That positive feedback loop was observed to run away far enough that
  /// the baseline ended up *above* real contraction peaks, permanently
  /// stuck in the resting phase despite clearly visible EMG activity.
  /// Letting the floor fall quickly (genuine rest) but rise slowly (likely
  /// just noise/missed activity, not real baseline drift) breaks the loop.
  static const double _risingBaselineDamping = 0.1;

  EmgActivityPhase _phase = EmgActivityPhase.resting;
  double _baseline = 0;
  bool _baselineSeeded = false;
  int? _candidateOnsetMs;
  int? _candidateOffsetMs;
  int? _refractoryUntilMs;
  int _repCount = 0;

  // Mid-active rep-boundary detection - see the class doc above. Armed by a
  // genuine dip below offsetThreshold that didn't last long enough to
  // complete the rep the normal way; cleared on every completed rep/split so
  // each boundary needs its own fresh dip, not a stale earlier one.
  bool _armedForSplit = false;
  int? _recoveryStartIndex;
  int? _reOnsetConfirmMs;

  List<Map<String, dynamic>> _activeBuffer = [];
  final Map<String, List<Map<String, dynamic>>> _repSegments = {};

  EmgActivityPhase get phase => _phase;
  int get repCount => _repCount;
  double get restBaseline => _baseline;
  Map<String, List<Map<String, dynamic>>> get repSegments => Map.unmodifiable(_repSegments);

  /// Exposed for live diagnostics/calibration - same numbers [addSample]
  /// compares against internally.
  double get onsetThreshold => _baseline * onsetMultiplier;
  double get offsetThreshold => _baseline * offsetMultiplier;

  /// Feed one telemetry sample. Returns true if this sample completed a rep.
  bool addSample(Map<String, dynamic> data) {
    final emg = (data[_emgField] as num?)?.toDouble() ?? 0.0;
    final tsMs = (data[_timestampField] as num?)?.toInt();

    final inRefractory = tsMs != null && _refractoryUntilMs != null && tsMs < _refractoryUntilMs!;

    if (_phase == EmgActivityPhase.resting) {
      final onsetThreshold = _baseline * onsetMultiplier;
      final isElevated = !inRefractory && _baselineSeeded && emg > onsetThreshold;

      // Only let genuinely-at-rest samples feed the baseline. Updating it
      // from every resting-phase sample (including ones already climbing
      // toward onset) let the baseline chase the rising signal almost as
      // fast as the onset dwell window, so onsetThreshold rose right along
      // with emg and only the very largest bursts (full-ROM reps) could
      // ever clear it - which looked like "still gated on angle."
      if (!inRefractory && !isElevated) {
        _updateBaseline(emg);
      }

      if (isElevated) {
        _candidateOnsetMs ??= tsMs;
        if (tsMs != null && _candidateOnsetMs != null && tsMs - _candidateOnsetMs! >= minActiveMs) {
          _phase = EmgActivityPhase.active;
          _candidateOnsetMs = null;
          _candidateOffsetMs = null;
          _activeBuffer = [data];
        }
      } else {
        _candidateOnsetMs = null;
      }
      return false;
    }

    // EmgActivityPhase.active
    _activeBuffer.add(data);

    final offsetThreshold = _baseline * offsetMultiplier;
    final onsetThreshold = _baseline * onsetMultiplier;

    if (emg < offsetThreshold) {
      _candidateOffsetMs ??= tsMs;
      // A genuine dip toward rest - arm mid-active split detection even if
      // it doesn't end up lasting minRestMs (see class doc above).
      _armedForSplit = true;
      _recoveryStartIndex = null;
      _reOnsetConfirmMs = null;

      if (tsMs != null && _candidateOffsetMs != null && tsMs - _candidateOffsetMs! >= minRestMs) {
        _completeRep();
        _phase = EmgActivityPhase.resting;
        _candidateOffsetMs = null;
        _armedForSplit = false;
        _refractoryUntilMs = tsMs + refractoryMs;
        return true;
      }
      return false;
    }
    _candidateOffsetMs = null;

    if (_armedForSplit) {
      // Recovering from a dip that didn't last long enough to complete the
      // rep the normal way. The FIRST sample back above offsetThreshold is
      // the true boundary between "tail of the previous rep" and "rise of
      // the next" - that's what gets split on once confirmed below, not
      // wherever onsetThreshold later happens to be crossed.
      _recoveryStartIndex ??= _activeBuffer.length - 1;

      if (emg > onsetThreshold) {
        _reOnsetConfirmMs ??= tsMs;
        if (tsMs != null && _reOnsetConfirmMs != null && tsMs - _reOnsetConfirmMs! >= minActiveMs) {
          _splitRepAt(_recoveryStartIndex!);
          _armedForSplit = false;
          _recoveryStartIndex = null;
          _reOnsetConfirmMs = null;
          return true;
        }
      } else {
        // Sagging back down without ever confirming a real new contraction -
        // stay armed (still counts as "dipped"), just reset the confirmation
        // dwell so noise bouncing under onsetThreshold can't bank partial
        // credit toward it.
        _reOnsetConfirmMs = null;
      }
    }

    return false;
  }

  void _completeRep() {
    _repCount++;
    _repSegments['Rep $_repCount'] = List.of(_activeBuffer);
    _activeBuffer = [];
  }

  /// Same bookkeeping as [_completeRep], but for a rep boundary detected
  /// mid-buffer (see the active-phase branch of [addSample]): everything
  /// before [index] closes out as the completed rep, everything from
  /// [index] onward carries over as the start of the next one. The detector
  /// stays in [EmgActivityPhase.active] throughout - the new contraction is
  /// already underway, so there's no genuine rest to transition through.
  void _splitRepAt(int index) {
    _repCount++;
    _repSegments['Rep $_repCount'] = _activeBuffer.sublist(0, index);
    _activeBuffer = _activeBuffer.sublist(index);
  }

  void _updateBaseline(double emg) {
    if (!_baselineSeeded) {
      _baseline = emg;
      _baselineSeeded = true;
      return;
    }
    final smoothing = emg < _baseline ? baselineSmoothing : baselineSmoothing * _risingBaselineDamping;
    _baseline = _baseline + smoothing * (emg - _baseline);
  }

  void reset() {
    _phase = EmgActivityPhase.resting;
    _baseline = 0;
    _baselineSeeded = false;
    _candidateOnsetMs = null;
    _candidateOffsetMs = null;
    _refractoryUntilMs = null;
    _repCount = 0;
    _armedForSplit = false;
    _recoveryStartIndex = null;
    _reOnsetConfirmMs = null;
    _activeBuffer = [];
    _repSegments.clear();
  }
}
