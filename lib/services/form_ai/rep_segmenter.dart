import 'dart:collection';
import 'dart:math' as math;

/// One raw per-sample reading, in the same fields as build_reps.py's RAW_COLS
/// (only the ones the segmenter + tier-2 features actually read). Built from the
/// app's BLE telemetry map for the single connected 'master' unit: imu1 = anchor
/// segment (a1/g1), imu2 = mover segment (a2/g2) - matching how the training
/// data and dataset_recorder.dart map them.
class RawSample {
  const RawSample({
    required this.tMs,
    required this.jointAngle,
    this.accelFlex = 0,
    this.emg = 0,
    this.g1x = 0,
    this.g1y = 0,
    this.g1z = 0,
    this.g2x = 0,
    this.g2y = 0,
    this.g2z = 0,
  });

  final double tMs;
  final double jointAngle;
  final double accelFlex;
  final double emg;
  final double g1x, g1y, g1z;
  final double g2x, g2y, g2z;
}

/// One completed rep. `rom_deg` here is the build_reps definition (gate span
/// over the active buffer) - the value the tier-1 rule thresholds were
/// calibrated against. `tier2Features` (added by [FeatureSegmenter]) carries
/// the trough-to-trough tier-2 feature set instead.
class RepSummary {
  RepSummary({
    required this.repNumber,
    required this.startRow,
    required this.endRow,
    required this.nSamples,
    required this.startTMs,
    required this.endTMs,
    required this.restBaselineJointAngle,
    required this.peakJointAngle,
    required this.romDeg,
  });

  final int repNumber;
  final int startRow;
  final int endRow;
  final int nSamples;
  final int startTMs;
  final int endTMs;
  final double restBaselineJointAngle;
  final double peakJointAngle;
  final double romDeg;

  /// Populated by [FeatureSegmenter] only. Null on a bare [RepSegmenter].
  Map<String, double>? tier2Features;
}

/// Which signal the segmenter thresholds on (and measures rom_deg from).
/// jointAngle for squat/bicep/tricep; accelFlex for the RDL hinge (its fused
/// jointAngle drifts). See build_reps.RepSegmenter.
enum GateSignal { jointAngle, accelFlex }

/// Streaming rep detector - a faithful port of build_reps.py's RepSegmenter.
/// Feed samples with [feed]; it returns a completed [RepSummary] the instant a
/// rep ends, else null. Boundary detection (state machine + hysteresis +
/// percentile-driven ON/OFF levels) mirrors the Python exactly so live results
/// match the reference the tier-1 thresholds were built on.
///
/// The 'emg'/'auto' gate modes of the Python version are intentionally omitted
/// here: the app only ever tracks with jointAngle (bicep/tricep/squat) or
/// accelFlex (rdl), never the EMG envelope.
class RepSegmenter {
  RepSegmenter({this.gate = GateSignal.jointAngle});

  final GateSignal gate;

  // --- tuning constants (50 Hz sensor), identical to build_reps.py ---
  static const int fs = 50;
  static const int smoothN = 7;
  static const int minRepSamples = 30;
  static const double minRepRom = 5.0;
  static const int minRestSamples = 8;
  static const double onFrac = 0.35;
  static const double offFrac = 0.20;
  static const int calibSamples = 100;
  static const int _gateHistMax = calibSamples * 4;

  int i = -1;
  int repNumber = 0;
  final List<MapEntry<int, RawSample>> _buf = [];
  String _state = 'REST';
  int _belowRun = 0;
  final ListQueue<double> _smoothWin = ListQueue<double>();
  final ListQueue<double> _gateHist = ListQueue<double>();
  double? _on;
  double? _off;

  double _gateValue(RawSample s) =>
      gate == GateSignal.accelFlex ? s.accelFlex : s.jointAngle;

  static double _movingAvg(ListQueue<double> seq, int n) {
    if (seq.length < n) {
      var sum = 0.0;
      for (final v in seq) {
        sum += v;
      }
      return sum / seq.length;
    }
    // mean of the last n
    final list = seq.toList(growable: false);
    var sum = 0.0;
    for (var k = list.length - n; k < list.length; k++) {
      sum += list[k];
    }
    return sum / n;
  }

  /// Linear-interpolated percentile - a port of build_reps._percentile so the
  /// ON/OFF levels match to the bit.
  static double _percentile(List<double> vals, double p) {
    if (vals.isEmpty) return 0.0;
    final s = List<double>.of(vals)..sort();
    final k = (s.length - 1) * p / 100.0;
    final f = k.floor();
    final c = math.min(f + 1, s.length - 1);
    return s[f] + (s[c] - s[f]) * (k - f);
  }

  void _recalcLevels() {
    final hist = _gateHist.toList(growable: false);
    final lo = _percentile(hist, 10);
    final hi = _percentile(hist, 90);
    final span = math.max(hi - lo, 1e-6);
    _on = lo + onFrac * span;
    _off = lo + offFrac * span;
  }

  void _pushCapped(ListQueue<double> q, double v, int cap) {
    q.addLast(v);
    while (q.length > cap) {
      q.removeFirst();
    }
  }

  /// Feed one sample. Returns a [RepSummary] when a rep just completed, else
  /// null.
  RepSummary? feed(RawSample s) {
    i += 1;
    final g = _gateValue(s);
    _pushCapped(_gateHist, g, _gateHistMax);
    _pushCapped(_smoothWin, g, smoothN);
    final gs = _movingAvg(_smoothWin, smoothN);

    if (_gateHist.length < calibSamples) return null; // warm up level estimate
    _recalcLevels();

    RepSummary? rep;
    if (_state == 'REST') {
      if (gs >= _on!) {
        _state = 'ACTIVE';
        _buf
          ..clear()
          ..add(MapEntry(i, s));
        _belowRun = 0;
      }
    } else {
      // ACTIVE
      _buf.add(MapEntry(i, s));
      if (gs <= _off!) {
        _belowRun += 1;
        if (_belowRun >= minRestSamples) {
          rep = _closeRep();
          _state = 'REST';
          _belowRun = 0;
        }
      } else {
        _belowRun = 0;
      }
    }
    return rep;
  }

  /// Flush a rep still in progress at end of stream.
  RepSummary? finish() {
    if (_state == 'ACTIVE') {
      final rep = _closeRep();
      _state = 'REST';
      return rep;
    }
    return null;
  }

  RepSummary? _closeRep() {
    final rows = _buf;
    if (rows.length < minRepSamples) return null;
    final ja = [for (final e in rows) e.value.jointAngle];
    final t = [for (final e in rows) e.value.tMs];
    final base = ja.reduce(math.min);
    final peak = ja.reduce(math.max);
    final gateSeries = [for (final e in rows) _gateValue(e.value)];
    final rom = gateSeries.reduce(math.max) - gateSeries.reduce(math.min);
    if (rom < minRepRom) return null; // noise / shuffle, not a rep
    repNumber += 1;
    return RepSummary(
      repNumber: repNumber,
      startRow: rows.first.key,
      endRow: rows.last.key,
      nSamples: rows.length,
      startTMs: t.first.toInt(),
      endTMs: t.last.toInt(),
      restBaselineJointAngle: _round2(base),
      peakJointAngle: _round2(peak),
      romDeg: _round2(rom),
    );
  }

  static double _round2(double v) => double.parse(v.toStringAsFixed(2));

  /// Read-only view of the current active buffer (used by [FeatureSegmenter]).
  List<MapEntry<int, RawSample>> get activeBuffer => _buf;
}
