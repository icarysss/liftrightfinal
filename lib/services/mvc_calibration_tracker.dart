/// Tracks peak EMG envelope over a fixed-duration maximal voluntary
/// contraction (MVC) hold. Separate from [RepPhaseTracker] since it has
/// nothing to do with joint angle or rep phases - it's a plain EMG
/// max-tracker over a timed window, used as the strain/fatigue normalization
/// reference for the pre-fatigue assessment.
import 'package:flutter/foundation.dart';

class MvcCalibrationTracker {
  MvcCalibrationTracker({
    this.holdDuration = const Duration(seconds: 3),
    this.emgField = 'master_emg_envelope',
  });

  final Duration holdDuration;

  /// Which telemetry field this tracker reads its EMG envelope from -
  /// 'master_emg_envelope' for the left/primary unit, 'slave_emg_envelope'
  /// for the right/secondary unit. Lets one tracker per side run off the
  /// same combined telemetry sample.
  final String emgField;

  double _peakEmg = 0.0;
  DateTime? _startedAt;
  bool _finished = false;
  bool _loggedFirstSample = false;

  double get peakEmg => _peakEmg;
  bool get isFinished => _finished;

  Duration get elapsed => _startedAt == null ? Duration.zero : DateTime.now().difference(_startedAt!);

  double get progress =>
      _startedAt == null ? 0.0 : (elapsed.inMilliseconds / holdDuration.inMilliseconds).clamp(0.0, 1.0);

  void start() {
    _startedAt = DateTime.now();
    _peakEmg = 0.0;
    _finished = false;
    _loggedFirstSample = false;
    debugPrint('[MVC] Hold started ($emgField, ${holdDuration.inSeconds}s window)');
  }

  /// Feed one telemetry sample (reads [emgField]). Returns true exactly
  /// once, the moment the hold duration elapses.
  bool addSample(Map<String, dynamic> data) {
    if (_startedAt == null || _finished) return false;

    final emg = (data[emgField] as num?)?.toDouble() ?? 0.0;

    // Log the first sample so we can confirm the tracker is receiving data
    // and the emgEnvelope field resolves to a non-zero value when flexing.
    if (!_loggedFirstSample) {
      _loggedFirstSample = true;
      debugPrint('[MVC] First sample on $emgField: emg=$emg');
    }

    if (emg > _peakEmg) _peakEmg = emg;

    if (elapsed >= holdDuration) {
      _finished = true;
      debugPrint('[MVC] Hold complete on $emgField: peakEmg=$_peakEmg');
      return true;
    }
    return false;
  }
}
