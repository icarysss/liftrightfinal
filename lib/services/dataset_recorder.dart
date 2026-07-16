import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'exercise_rep_thresholds.dart';
import 'live_form_quality.dart';
import 'rep_state_machine.dart';

/// Whether [flagLastRep] found a rep to flag, and if not, why - so the UI
/// can distinguish "nothing has finished yet" from "it finished, but already
/// got flushed to disk and evicted from the in-memory editable tail" (see
/// [DatasetRecorder.flushPending]'s keepEditableTail) rather than reporting
/// both cases as the same misleading "nothing to flag."
enum FlagResult { flagged, alreadySaved, noneFinished }

class FlagOutcome {
  const FlagOutcome(this.result, this.repNumber);
  final FlagResult result;
  final int? repNumber;
}

/// Records ONE CSV row per received BLE packet for AI-training data capture.
/// Owns its own [LiveFormQualityTracker] + [RepStateMachine] (fed at full
/// 100Hz, independent of the throttled display path in LiveTrackingFeed) so
/// every row's jointAngle_rel, atRest, live_classification and
/// rep_number/rep_type are mutually consistent with each other.
///
/// Rows are grouped per rep so rep_type (only known once the excursion ends)
/// and human_label (set by the flag button after the rep) can be stamped on
/// every row of that rep before it's flushed. Only a small tail of reps is
/// held in memory - older sealed reps are appended to the CSV file and
/// dropped, so memory stays bounded regardless of session length (item 5).
///
/// Packet-audit note (see conversation): the firmware never transmits
/// offAxisDeg or a native atRest/accelFlexDeg channel, even though
/// accelFlexDeg is already computed on-device. atRest and accelFlexDeg below
/// are therefore APP-SIDE RECONSTRUCTIONS from data that IS in the packet
/// (gyro+EMG stillness gate, and the angle between the two IMUs' raw accel
/// vectors respectively) - close approximations, not the on-device values.
/// offAxisDeg has no app-side equivalent (it needs the firmware's calibrated
/// hinge axis, which is never sent) and is left empty. Longer-term this
/// should be addressed by extending SensorPacket to transmit the firmware's
/// own accelFlexDeg/offAxisDeg rather than approximating them here.
class DatasetRecorder {
  DatasetRecorder({
    required this.sessionId,
    required this.exerciseName,
    required RepThresholds thresholds,
    String Function()? limbSide,
    this.unitPrefix = ExerciseRepThresholds.connectedUnitPrefix,
  })  : _thresholds = thresholds,
        _limbSideFn = limbSide,
        _form = LiveFormQualityTracker(thresholds: thresholds),
        _rep = RepStateMachine(thresholds: thresholds);

  final int sessionId;
  final String exerciseName;
  final RepThresholds _thresholds;
  final String Function()? _limbSideFn;

  /// BLE unit prefix the row's IMU/EMG columns are read from - the single
  /// connected unit ('master'), matching every other consumer in the app.
  final String unitPrefix;

  final LiveFormQualityTracker _form;
  final RepStateMachine _rep;

  // accelFlexDeg app-side reconstruction: the instantaneous angle between the
  // two IMUs' accel vectors is already drift-free (no integration), but a
  // flat smoothing rate would blend in samples corrupted by real linear
  // acceleration during fast motion. _accelTrust below mirrors the
  // firmware's accelTrust() gating (full trust near 1g, zero trust past a
  // reject band) so the estimate freezes through untrustworthy motion
  // instead of smoothing it in - matching what the on-device channel this
  // approximates actually does.
  double _accelFlex = 0;
  bool _accelFlexSeeded = false;
  static const double _accelFlexAlpha = 0.2;
  static const double _accelTrustBand = 0.20;
  static const double _accelRejectBand = 0.60;

  _RepRows? _openRep;
  final List<_RepRows> _sealedReps = [];
  int _lastRepNumber = 0;

  // Tracks the rep_number of the last rep actually written to disk (and thus
  // evicted from _sealedReps), even after it's no longer flaggable - lets
  // flagLastRep() report "already saved" instead of a misleading "nothing
  // finished yet" for a rep that genuinely did finish.
  int? _lastFlushedRepNumber;

  File? _file;
  bool _headerWritten = false;

  static const List<String> columns = [
    'session_id', 'exercise_name', 'limb_side', 'timestamp_ms', 'rep_number',
    'rep_type', 'rep_phase',
    'a1x', 'a1y', 'a1z', 'g1x', 'g1y', 'g1z',
    'a2x', 'a2y', 'a2z', 'g2x', 'g2y', 'g2z',
    'jointAngle_rel', 'accelFlexDeg', 'offAxisDeg', 'emgEnvelope', 'atRest',
    'live_classification', 'human_label',
  ];

  // Resolved from `columns` rather than hardcoded literals, so a future
  // reordering of the schema can't silently desync these from the actual
  // column position.
  static final int _repTypeIndex = columns.indexOf('rep_type');
  static final int _humanLabelIndex = columns.indexOf('human_label');

  int get fullRepCount => _rep.fullRepCount;

  String get _limbSide => _limbSideFn?.call() ?? (_thresholds.isLowerBody ? 'n/a' : 'left');

  double _f(Map<String, dynamic> d, String key) => (d['${unitPrefix}_$key'] as num?)?.toDouble() ?? 0.0;

  double _gyroMag(Map<String, dynamic> d, String imu) {
    final gx = _f(d, '${imu}_gx'), gy = _f(d, '${imu}_gy'), gz = _f(d, '${imu}_gz');
    return math.sqrt(gx * gx + gy * gy + gz * gz);
  }

  /// Feed one telemetry packet - writes exactly one row.
  void addSample(Map<String, dynamic> data) {
    final jointAngle = _f(data, 'joint_angle');
    final emg = _f(data, 'emg_envelope');
    final tsMs = (data['${unitPrefix}_timestamp_ms'] as num?)?.toInt();
    final gyroMag = math.max(_gyroMag(data, 'imu1'), _gyroMag(data, 'imu2'));

    final status = _form.update(
      jointAngle: jointAngle,
      anchorRoll: _f(data, 'imu1_roll'),
      anchorPitch: _f(data, 'imu1_pitch'),
      timestampMs: tsMs,
      gyroMagnitudeDegPerSec: gyroMag,
      emgEnvelope: emg,
    );
    final atRest = _form.isAtRest;
    final baseline = status.jointAngleBaseline;

    final a1x = _f(data, 'imu1_ax'), a1y = _f(data, 'imu1_ay'), a1z = _f(data, 'imu1_az');
    final a2x = _f(data, 'imu2_ax'), a2y = _f(data, 'imu2_ay'), a2z = _f(data, 'imu2_az');
    final accelFlex = _updateAccelFlex(a1x, a1y, a1z, a2x, a2y, a2z);

    final completion = _rep.addSample(
      jointAngle: jointAngle,
      restBaseline: baseline,
      atRest: atRest,
      tsMs: tsMs,
    );

    // A REST->MOVING transition bumps the rep number: the previous rep's
    // trailing-rest rows are now complete, so seal it and open a fresh bucket.
    if (_rep.currentRepNumber != _lastRepNumber) {
      _sealOpenRep();
      _lastRepNumber = _rep.currentRepNumber;
    }
    _openRep ??= _RepRows(_rep.currentRepNumber);

    final row = <Object?>[
      sessionId,
      exerciseName,
      _limbSide,
      tsMs ?? '',
      _rep.currentRepNumber,
      _openRep!.type?.name ?? '', // '' until the excursion completes
      _rep.phaseLabel.name,
      a1x, a1y, a1z,
      _f(data, 'imu1_gx'), _f(data, 'imu1_gy'), _f(data, 'imu1_gz'),
      a2x, a2y, a2z,
      _f(data, 'imu2_gx'), _f(data, 'imu2_gy'), _f(data, 'imu2_gz'),
      jointAngle - baseline, // jointAngle_rel (never raw)
      accelFlex,
      '', // offAxisDeg - not in packet (see class doc's firmware TODO)
      emg,
      atRest ? 1 : 0,
      status.overall.name, // live_classification (comparison only)
      '', // human_label - back-filled by flagLastRep
    ];
    _openRep!.rows.add(row);

    if (completion != null) {
      _openRep!.type = completion.type;
      for (final r in _openRep!.rows) {
        r[_repTypeIndex] = completion.type.name; // back-stamp pre-completion rows
      }
    }
  }

  /// Back-fills human_label on every row of the most recently FINISHED rep
  /// (full or partial). The label vocabulary is intentionally just this one
  /// hardcoded 'bad' flag for now - real captured data hasn't been reviewed
  /// yet, so a fuller schema (binary vs. fault-type) isn't being guessed at
  /// here; revisit once there's data to look at.
  FlagOutcome flagLastRep({String label = 'bad'}) {
    _RepRows? target;
    if (_openRep?.type != null) {
      target = _openRep;
    } else {
      for (var i = _sealedReps.length - 1; i >= 0; i--) {
        if (_sealedReps[i].type != null) {
          target = _sealedReps[i];
          break;
        }
      }
    }

    if (target != null) {
      for (final r in target.rows) {
        r[_humanLabelIndex] = label;
      }
      return FlagOutcome(FlagResult.flagged, target.repNumber);
    }
    if (_lastFlushedRepNumber != null) {
      return FlagOutcome(FlagResult.alreadySaved, _lastFlushedRepNumber);
    }
    return const FlagOutcome(FlagResult.noneFinished, null);
  }

  void _sealOpenRep() {
    final open = _openRep;
    _openRep = null;
    if (open != null && open.rows.isNotEmpty) _sealedReps.add(open);
  }

  double _accelTrust(double normG) {
    final dev = (normG - 1.0).abs();
    if (dev >= _accelRejectBand) return 0.0;
    return 1.0 - (dev / _accelTrustBand).clamp(0.0, 1.0);
  }

  double _updateAccelFlex(double a1x, double a1y, double a1z, double a2x, double a2y, double a2z) {
    final na = math.sqrt(a1x * a1x + a1y * a1y + a1z * a1z);
    final nb = math.sqrt(a2x * a2x + a2y * a2y + a2z * a2z);
    if (na < 1e-3 || nb < 1e-3) return _accelFlex; // hold last on invalid sample
    final dot = ((a1x * a2x + a1y * a2y + a1z * a2z) / (na * nb)).clamp(-1.0, 1.0);
    final inst = math.acos(dot) * 180 / math.pi;
    if (!_accelFlexSeeded) {
      _accelFlex = inst;
      _accelFlexSeeded = true;
      return _accelFlex;
    }
    // Trust-weighted alpha: freezes the estimate (alpha -> 0) when either
    // accel reading has departed from ~1g - i.e. during real motion, where
    // linear acceleration on top of gravity would otherwise corrupt the
    // angle - instead of blending it in at a flat rate regardless.
    final trust = math.min(_accelTrust(na), _accelTrust(nb));
    final alpha = _accelFlexAlpha * trust;
    _accelFlex += alpha * (inst - _accelFlex);
    return _accelFlex;
  }

  // ---- Persistence -------------------------------------------------------

  /// Append fully-sealed reps to the CSV file, keeping the most recent
  /// [keepEditableTail] in memory so a late "flag last rep" can still reach
  /// them. Bounds memory to a few reps regardless of session length.
  Future<void> flushPending({int keepEditableTail = 2}) async {
    while (_sealedReps.length > keepEditableTail) {
      final rep = _sealedReps.removeAt(0);
      await _writeRep(rep);
      if (rep.type != null) _lastFlushedRepNumber = rep.repNumber;
    }
  }

  /// Seal + flush everything and return the completed CSV file for sharing.
  /// Safe to call more than once in a session (subsequent reps append) - both
  /// the manual Export CSV button and Finish Set call this to guarantee a
  /// saved artifact exists.
  Future<File> finishAndExport() async {
    _sealOpenRep();
    await flushPending(keepEditableTail: 0);
    return _ensureFile();
  }

  /// Persist without sharing - a best-effort save for screen teardown. NOT a
  /// substitute for [finishAndExport]: dispose() can't await this (Flutter's
  /// dispose() is synchronous), so it is not a guaranteed save point. The
  /// guaranteed points are Finish Set and the screen's PopScope leave-guard,
  /// both of which await [finishAndExport]/[persistAll] before actually
  /// leaving.
  Future<void> persistAll() async {
    _sealOpenRep();
    await flushPending(keepEditableTail: 0);
  }

  Future<File> _ensureFile() async {
    if (_file != null) return _file!;
    final base = await getApplicationDocumentsDirectory();
    final dir = Directory('${base.path}/recordings');
    if (!await dir.exists()) await dir.create(recursive: true);
    final d = DateTime.now();
    final stamp = '${d.year}${_2(d.month)}${_2(d.day)}';
    final safe = exerciseName.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_');
    _file = File('${dir.path}/session${sessionId}_${safe}_$stamp.csv');
    return _file!;
  }

  Future<void> _writeRep(_RepRows rep) async {
    final file = await _ensureFile();
    final buf = StringBuffer();
    if (!_headerWritten) {
      buf.writeln(columns.join(','));
      _headerWritten = true;
    }
    for (final row in rep.rows) {
      buf.writeln(row.map(_csv).join(','));
    }
    await file.writeAsString(buf.toString(), mode: FileMode.append);
  }

  static String _2(int n) => n.toString().padLeft(2, '0');

  static String _csv(Object? v) {
    if (v == null) return '';
    if (v is num) return v.toString();
    final s = v.toString();
    if (s.contains(',') || s.contains('"') || s.contains('\n')) {
      return '"${s.replaceAll('"', '""')}"';
    }
    return s;
  }

  /// In-memory rows not yet flushed - for tests (no filesystem needed).
  @visibleForTesting
  Iterable<List<Object?>> get pendingRows sync* {
    for (final r in _sealedReps) {
      yield* r.rows;
    }
    if (_openRep != null) yield* _openRep!.rows;
  }
}

class _RepRows {
  _RepRows(this.repNumber);
  final int repNumber;
  RepType? type;
  final List<List<Object?>> rows = [];
}
