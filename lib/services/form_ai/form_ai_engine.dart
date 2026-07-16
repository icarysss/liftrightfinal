import 'dart:math' as math;

import '../exercise_rep_thresholds.dart' show ExerciseRepThresholds;
import 'rep_segmenter.dart';
import 'rf_forest.dart';
import 'tier1_rules.dart';
import 'tier2_features.dart';

export 'tier1_rules.dart' show FormExercise, Tier1Sensitivity;

/// One rep's combined form verdict (tier-1 rules + tier-2 model).
class FormVerdict {
  const FormVerdict._({
    required this.repNumber,
    required this.good,
    required this.source,
    required this.message,
    required this.romDeg,
    this.error,
    this.probability,
  });

  factory FormVerdict.good(int repNumber, double romDeg) => FormVerdict._(
        repNumber: repNumber,
        good: true,
        source: FormVerdictSource.good,
        message: 'Good rep.',
        romDeg: romDeg,
      );

  factory FormVerdict.tier1(
          int repNumber, double romDeg, String error, String message) =>
      FormVerdict._(
        repNumber: repNumber,
        good: false,
        source: FormVerdictSource.tier1,
        error: error,
        message: message,
        romDeg: romDeg,
      );

  factory FormVerdict.tier2(int repNumber, double romDeg, String error,
          String message, double probability) =>
      FormVerdict._(
        repNumber: repNumber,
        good: false,
        source: FormVerdictSource.tier2,
        error: error,
        message: message,
        romDeg: romDeg,
        probability: probability,
      );

  final int repNumber;
  final bool good;
  final FormVerdictSource source;

  /// Machine error id, e.g. 'shallow_depth' / 'elbowdrift'. Null when good.
  final String? error;

  /// Athlete-facing corrective message (or "Good rep.").
  final String message;

  /// The rep's rom_deg (build_reps definition), for display.
  final double romDeg;

  /// P(error) from the tier-2 model, only when [source] is tier2.
  final double? probability;

  @override
  String toString() => 'REP $repNumber: ${good ? 'GOOD' : 'BAD'} '
      '(${source.name}${error != null ? '/$error' : ''}) rom=$romDeg';
}

enum FormVerdictSource { good, tier1, tier2 }

/// On-device form engine for ONE exercise on ONE set. Feed the app's telemetry
/// map per BLE packet via [addSampleMap]; it returns a [FormVerdict] the instant
/// a rep completes, else null. Combines:
///   - tier-1 ROM rules (every exercise, every rep - cheap, always available),
///   - tier-2 RF model (bicep/tricep only, and never on rep 1 of a set).
///
/// Combination (per project spec):
///   1. tier-1 first. If it fires, that is the verdict; tier-2 is NOT run.
///   2. else, if a shipping tier-2 model exists AND this isn't rep 1, run it.
///      If it flags, that is the verdict (ROM being fine does not override it -
///      tier-2 exists to catch what ROM structurally cannot see).
///   3. else good.
/// squat and RDL have no tier-2 model, so they are always tier-1 only, which is
/// why squat/fastdescent and squat/knees_past_toes are unreachable here.
class FormAiEngine {
  FormAiEngine({
    required this.exercise,
    RandomForestModel? tier2Model,
    this.sensitivity = Tier1Sensitivity.loose,
    String? unitPrefix,
  })  : _tier2 = _tier2ModelFor(exercise, tier2Model),
        _unitPrefix = unitPrefix ?? ExerciseRepThresholds.connectedUnitPrefix {
    _seg = FeatureSegmenter(gate: gateFor(exercise));
  }

  final FormExercise exercise;
  final Tier1Sensitivity sensitivity;
  final RandomForestModel? _tier2;
  final String _unitPrefix;

  late FeatureSegmenter _seg;
  final _AccelFlexEstimator _accel = _AccelFlexEstimator();

  /// The tier-2 model actually in effect (null for squat/rdl - they are tier-1
  /// only). Guards against a squat/rdl model ever being wired in by mistake.
  static RandomForestModel? _tier2ModelFor(
      FormExercise ex, RandomForestModel? model) {
    if (ex != FormExercise.bicep && ex != FormExercise.tricep) return null;
    return model;
  }

  /// Whether this exercise runs any tier-2 model at all.
  bool get hasTier2 => _tier2 != null;

  static GateSignal gateFor(FormExercise ex) =>
      ex == FormExercise.rdl ? GateSignal.accelFlex : GateSignal.jointAngle;

  /// Reset all per-set state (rep counter, buffers, accelFlex) at a set
  /// boundary so rep 1 of the NEW set is treated as rep 1 (tier-2 skipped).
  void resetForNewSet() {
    _seg = FeatureSegmenter(gate: gateFor(exercise));
    _accel.reset();
  }

  /// Feed one BLE telemetry map (same shape as the app's live sample handler).
  FormVerdict? addSampleMap(Map<String, dynamic> data) {
    final rep = _seg.feed(_toRawSample(data));
    return rep == null ? null : _evaluate(rep);
  }

  /// Flush a rep still in progress (call when the set ends).
  FormVerdict? finish() {
    final rep = _seg.finish();
    return rep == null ? null : _evaluate(rep);
  }

  double _f(Map<String, dynamic> d, String key) =>
      (d['${_unitPrefix}_$key'] as num?)?.toDouble() ?? 0.0;

  RawSample _toRawSample(Map<String, dynamic> d) {
    final a1x = _f(d, 'imu1_ax'), a1y = _f(d, 'imu1_ay'), a1z = _f(d, 'imu1_az');
    final a2x = _f(d, 'imu2_ax'), a2y = _f(d, 'imu2_ay'), a2z = _f(d, 'imu2_az');
    return RawSample(
      tMs: (d['${_unitPrefix}_timestamp_ms'] as num?)?.toDouble() ?? 0.0,
      jointAngle: _f(d, 'joint_angle'),
      accelFlex: _accel.update(a1x, a1y, a1z, a2x, a2y, a2z),
      emg: _f(d, 'emg_envelope'),
      g1x: _f(d, 'imu1_gx'), g1y: _f(d, 'imu1_gy'), g1z: _f(d, 'imu1_gz'),
      g2x: _f(d, 'imu2_gx'), g2y: _f(d, 'imu2_gy'), g2z: _f(d, 'imu2_gz'),
    );
  }

  FormVerdict _evaluate(RepSummary rep) {
    // 1. tier-1 rules (always).
    final t1 = evaluateTier1(exercise, rep.romDeg, sensitivity: sensitivity);
    if (t1.fired) {
      return FormVerdict.tier1(rep.repNumber, rep.romDeg, t1.error!, t1.message!);
    }

    // 2. tier-2 model (bicep/tricep only; never rep 1 of the set).
    final model = _tier2;
    final feats = rep.tier2Features;
    if (model != null && rep.repNumber != 1 && feats != null) {
      final prob = model.predictProba(model.vectorFrom(feats));
      if (prob >= model.threshold) {
        return FormVerdict.tier2(rep.repNumber, rep.romDeg, model.error,
            _tier2Message(model.error), prob);
      }
    }

    // 3. good.
    return FormVerdict.good(rep.repNumber, rep.romDeg);
  }

  static String _tier2Message(String error) {
    switch (error) {
      case 'elbowdrift':
        return 'Keep your elbow tucked - stop it drifting/swinging.';
      case 'snapback':
        return 'Control the weight up - don\'t let it snap back.';
      default:
        return 'Check your form: $error';
    }
  }
}

/// Map an app exercise NAME to a [FormExercise], or null if it isn't one of the
/// four tracked movements. Mirrors ExerciseRepThresholds.forExercise's
/// substring matching so both agree on what "this exercise" is.
FormExercise? formExerciseFromName(String name) {
  final k = name.trim().toLowerCase();
  if (k.contains('bicep')) return FormExercise.bicep;
  if (k.contains('tricep')) return FormExercise.tricep;
  if (k.contains('romanian') || k.contains('deadlift') || k.contains('rdl')) {
    return FormExercise.rdl;
  }
  if (k.contains('squat')) return FormExercise.squat;
  return null;
}

/// App-side reconstruction of the firmware's accelFlexDeg channel (never sent
/// over BLE) - the instantaneous angle between the two IMUs' accel vectors,
/// trust-weighted so real linear acceleration during fast motion freezes the
/// estimate instead of corrupting it. A port of dataset_recorder.dart's
/// _updateAccelFlex; only the RDL gate consumes it (jointAngle-gated exercises
/// ignore accelFlex entirely).
class _AccelFlexEstimator {
  double _accelFlex = 0;
  bool _seeded = false;
  static const double _alpha = 0.2;
  static const double _trustBand = 0.20;
  static const double _rejectBand = 0.60;

  void reset() {
    _accelFlex = 0;
    _seeded = false;
  }

  double _trust(double normG) {
    final dev = (normG - 1.0).abs();
    if (dev >= _rejectBand) return 0.0;
    return 1.0 - (dev / _trustBand).clamp(0.0, 1.0);
  }

  double update(double a1x, double a1y, double a1z, double a2x, double a2y,
      double a2z) {
    final na = math.sqrt(a1x * a1x + a1y * a1y + a1z * a1z);
    final nb = math.sqrt(a2x * a2x + a2y * a2y + a2z * a2z);
    if (na < 1e-3 || nb < 1e-3) return _accelFlex; // hold last on invalid sample
    final dot =
        ((a1x * a2x + a1y * a2y + a1z * a2z) / (na * nb)).clamp(-1.0, 1.0);
    final inst = math.acos(dot) * 180 / math.pi;
    if (!_seeded) {
      _accelFlex = inst;
      _seeded = true;
      return _accelFlex;
    }
    final trust = math.min(_trust(na), _trust(nb));
    final alpha = _alpha * trust;
    _accelFlex += alpha * (inst - _accelFlex);
    return _accelFlex;
  }
}
