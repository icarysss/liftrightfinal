import 'exercise_rep_thresholds.dart';
import 'flexion_direction.dart';

/// Debounced rep-counting state machine for DATASET labeling: REST -> MOVING
/// -> PEAK -> MOVING -> REST. Distinct from the EMG-driven UI counter
/// (EmgRepDetector) - this owns the dataset's rep_number primary key, so it
/// is deliberately strict: a miscount would silently corrupt every row
/// tagged with that number.
///
/// - Leaves REST only once relative ROM (measured from the per-rep stillness
///   baseline, along the locked flexion direction - see [FlexionDirection])
///   exceeds [moveEnterFrac] of the exercise's expected span, SUSTAINED for
///   [moveEnterDebounceMs] - one noisy sample must never trigger a
///   transition (same rationale as the flexion-sign lock's own debounce).
/// - Counts a FULL rep only on a confirmed return to REST (the app-side
///   [atRest] stillness flag, not a raw angle window) that follows a PEAK
///   reaching >= [peakFrac] of the expected ROM.
/// - A movement that leaves REST but never reaches [peakFrac] still
///   completes as a PARTIAL: it does NOT increment the full-rep count, but
///   it is still assigned a rep_number and reported so it can be logged as a
///   negative example rather than discarded.
enum RepMachinePhase { rest, moving, peak }

enum RepType { full, partial }

enum RepPhaseLabel { resting, concentric, eccentric }

class RepCompletion {
  const RepCompletion({required this.repNumber, required this.type});
  final int repNumber;
  final RepType type;
}

class RepStateMachine {
  RepStateMachine({
    required RepThresholds thresholds,
    this.moveEnterFrac = 0.18, // ~15-20% of span to leave REST
    this.peakFrac = 0.70, // >=70% of span = a real (full) rep
    this.restReturnFrac = 0.12, // hysteresis: below this (+ atRest) = REST
    this.moveEnterDebounceMs = 140, // sustained window out of REST
  }) : _flexion = FlexionDirection.fromThresholds(thresholds);

  final FlexionDirection _flexion;
  final double moveEnterFrac;
  final double peakFrac;
  final double restReturnFrac;
  final int moveEnterDebounceMs;

  RepMachinePhase _phase = RepMachinePhase.rest;
  bool _reachedPeak = false;
  int _fullRepCount = 0;
  int _repNumber = 0;
  int? _moveCandidateMs;

  RepMachinePhase get phase => _phase;
  int get fullRepCount => _fullRepCount;

  /// rep_number for the excursion currently in progress (or the most
  /// recently started one while at rest). 0 before the first confirmed
  /// movement of the session.
  int get currentRepNumber => _repNumber;

  RepPhaseLabel get phaseLabel {
    switch (_phase) {
      case RepMachinePhase.rest:
        return RepPhaseLabel.resting;
      case RepMachinePhase.peak:
        return RepPhaseLabel.concentric;
      case RepMachinePhase.moving:
        return _reachedPeak ? RepPhaseLabel.eccentric : RepPhaseLabel.concentric;
    }
  }

  /// Relative ROM as a fraction of the expected span, measured from the
  /// per-rep stillness baseline (never the raw firmware value), along the
  /// locked flexion direction.
  double relFrac(double jointAngle, double restBaseline) {
    final span = _flexion.spanDeg;
    if (span == 0) return 0;
    return ((jointAngle - restBaseline) * _flexion.flexionSign) / span;
  }

  /// Feed one sample. Returns a [RepCompletion] iff an excursion just
  /// finished (full or partial) on this sample, else null.
  RepCompletion? addSample({
    required double jointAngle,
    required double restBaseline,
    required bool atRest,
    int? tsMs,
  }) {
    _flexion.observe(jointAngle, tsMs: tsMs);
    final frac = relFrac(jointAngle, restBaseline);

    switch (_phase) {
      case RepMachinePhase.rest:
        if (frac >= moveEnterFrac) {
          _moveCandidateMs ??= tsMs;
          final sustained = tsMs == null ||
              _moveCandidateMs == null ||
              tsMs - _moveCandidateMs! >= moveEnterDebounceMs;
          if (sustained) {
            _phase = RepMachinePhase.moving;
            _reachedPeak = false;
            _repNumber++; // new rep_number assigned at departure
            _moveCandidateMs = null;
          }
        } else {
          _moveCandidateMs = null; // dipped back under threshold - reset dwell
        }
        return null;

      case RepMachinePhase.moving:
        if (!_reachedPeak && frac >= peakFrac) {
          _reachedPeak = true;
          _phase = RepMachinePhase.peak;
          return null;
        }
        if (atRest && frac <= restReturnFrac) {
          final type = _reachedPeak ? RepType.full : RepType.partial;
          if (type == RepType.full) _fullRepCount++;
          _phase = RepMachinePhase.rest;
          _reachedPeak = false;
          return RepCompletion(repNumber: _repNumber, type: type);
        }
        return null;

      case RepMachinePhase.peak:
        if (frac < peakFrac) {
          _phase = RepMachinePhase.moving; // descending; _reachedPeak stays true
        }
        if (atRest && frac <= restReturnFrac) {
          _fullRepCount++; // straight peak -> rest (held at top)
          _phase = RepMachinePhase.rest;
          _reachedPeak = false;
          return RepCompletion(repNumber: _repNumber, type: RepType.full);
        }
        return null;
    }
  }

  void reset() {
    _flexion.reset();
    _phase = RepMachinePhase.rest;
    _reachedPeak = false;
    _fullRepCount = 0;
    _repNumber = 0;
    _moveCandidateMs = null;
  }
}
