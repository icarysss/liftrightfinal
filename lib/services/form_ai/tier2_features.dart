import 'dart:collection';
import 'dart:math' as math;

import 'rep_segmenter.dart';

/// The 12 live-computable tier-2 features, for reference. The model JSON's
/// "features" array is the ORDER contract; this only documents membership.
const tier2FeatureNames = <String>[
  'rom_deg',
  'concentric_ms', 'eccentric_ms', 'tempo_ratio',
  'peak_vel_up', 'peak_vel_down', 'vel_asymmetry',
  'imu1_gyro_rms', 'imu1_gyro_peak', 'imu2_gyro_rms', 'imu2_gyro_peak',
  'duration_ms',
];

/// Compute the 12 tier-2 features from ONE rep's raw sample window. A verbatim
/// port of liftright_segmenter.segment_file()'s per-rep block (via
/// liftright_live_features.compute_tier2_features), INCLUDING its rounding
/// (rom 2dp, tempo 3dp, velocity 1dp, gyro 2dp, times truncated to int) - the
/// model was trained on those rounded numbers, so live extraction must round
/// the same way.
Map<String, double> computeTier2Features(List<RawSample> rows) {
  final n = rows.length;
  final ja = [for (final r in rows) r.jointAngle];
  final t = [for (final r in rows) r.tMs];

  final ip = _argmax(ja); // peak = jointAngle argmax within the window
  final restVal = _min(ja.sublist(0, ip + 1)); // min on APPROACH to peak
  final peakVal = ja[ip];

  // --- tempo / velocity (per-sample), segment_file lines 276-285 ---
  final vel = List<double>.filled(n - 1, double.nan);
  for (var k = 0; k < n - 1; k++) {
    final dt = (t[k + 1] - t[k]) / 1000.0;
    vel[k] = dt == 0 ? double.nan : (ja[k + 1] - ja[k]) / dt; // deg/s
  }
  final relPeak = ip; // ip - i0, with i0 = 0
  final conMs = t[ip] - t[0]; // rest -> peak
  final eccMs = t[n - 1] - t[ip]; // peak -> end
  final velUp = relPeak > 0 ? _nanmax(vel.sublist(0, relPeak)) : double.nan;
  final velDn =
      relPeak < vel.length ? -_nanmin(vel.sublist(relPeak)) : double.nan;
  final tempoRatio = conMs > 0 ? eccMs / conMs : double.nan;
  final velAsym =
      (velUp.isFinite && velUp > 0) ? velDn / velUp : double.nan;

  // --- segment rotation (elbow drift / snapback live here) ---
  final g1 = [for (final r in rows) math.sqrt(r.g1x * r.g1x + r.g1y * r.g1y + r.g1z * r.g1z)];
  final g2 = [for (final r in rows) math.sqrt(r.g2x * r.g2x + r.g2y * r.g2y + r.g2z * r.g2z)];

  return {
    'rom_deg': _round(peakVal - restVal, 2),
    'concentric_ms': conMs.truncateToDouble(),
    'eccentric_ms': eccMs.truncateToDouble(),
    'tempo_ratio': _round(tempoRatio, 3),
    'peak_vel_up': _round(velUp, 1),
    'peak_vel_down': _round(velDn, 1),
    'vel_asymmetry': _round(velAsym, 3),
    'imu1_gyro_rms': _round(_rms(g1), 2),
    'imu1_gyro_peak': _round(_nanmax(g1), 2),
    'imu2_gyro_rms': _round(_rms(g2), 2),
    'imu2_gyro_peak': _round(_nanmax(g2), 2),
    'duration_ms': (t[n - 1] - t[0]).truncateToDouble(),
  };
}

/// [RepSegmenter] that also attaches [RepSummary.tier2Features] to every
/// completed rep, reconstructing the trough-to-trough window the tier-2 models
/// were trained on. A direct port of liftright_live_features.FeatureSegmenter -
/// see that class's doc for why the raw ON->OFF buffer is NOT used directly.
///
/// Boundary detection is inherited unchanged; only the feature window differs.
/// This MUST stay bit-for-bit with the Python reference (same history, same
/// argmin/argmax bounds, same prev-window-end tracking).
class FeatureSegmenter extends RepSegmenter {
  FeatureSegmenter({super.gate});

  /// Rolling raw history so a closed rep's window can be rebuilt trough-to-
  /// trough (must span one rep + surrounding rest; 500 = 10 s at 50 Hz).
  static const int historyLen = 500;
  final ListQueue<MapEntry<int, RawSample>> _history = ListQueue();
  int _prevWindowEnd = -1;

  @override
  RepSummary? feed(RawSample s) {
    final rep = super.feed(s); // increments i; may close a rep
    _history.addLast(MapEntry(i, s));
    while (_history.length > historyLen) {
      _history.removeFirst();
    }
    if (rep != null) rep.tier2Features = _reconstructFeatures(rep);
    return rep;
  }

  @override
  RepSummary? finish() {
    final rep = super.finish();
    if (rep != null) rep.tier2Features = _reconstructFeatures(rep);
    return rep;
  }

  Map<String, double> _reconstructFeatures(RepSummary rep) {
    final hist = _history.toList(growable: false);
    final idx = [for (final e in hist) e.key];
    final ja = [for (final e in hist) e.value.jointAngle];

    // positions (into history) of this rep's captured span
    var a0 = -1, a1 = -1;
    for (var p = 0; p < idx.length; p++) {
      if (idx[p] >= rep.startRow && idx[p] <= rep.endRow) {
        if (a0 < 0) a0 = p;
        a1 = p;
      }
    }
    if (a0 < 0) {
      // rep older than the history window (shouldn't happen with 500 samples)
      return computeTier2Features([for (final e in hist) e.value]);
    }

    final peakPos = a0 + _argmax(ja.sublist(a0, a1 + 1));

    // start-trough: argmin from previous window end (exclusive) up to peak
    var lo = 0;
    for (var p = 0; p < idx.length; p++) {
      if (idx[p] > _prevWindowEnd) {
        lo = p;
        break;
      }
    }
    final startPos = lo + _argmin(ja.sublist(lo, peakPos + 1));

    // end-trough: argmin from peak to the base buffer's last captured sample
    final endPos = peakPos + _argmin(ja.sublist(peakPos, a1 + 1));

    _prevWindowEnd = idx[endPos];
    final windowRows = [for (var p = startPos; p <= endPos; p++) hist[p].value];
    return computeTier2Features(windowRows);
  }
}

// --- numeric helpers, matching numpy semantics used by the Python port ---

int _argmax(List<double> x) {
  var best = 0;
  for (var k = 1; k < x.length; k++) {
    if (x[k] > x[best]) best = k; // first occurrence on ties (like np.argmax)
  }
  return best;
}

int _argmin(List<double> x) {
  var best = 0;
  for (var k = 1; k < x.length; k++) {
    if (x[k] < x[best]) best = k;
  }
  return best;
}

double _min(List<double> x) {
  var m = x[0];
  for (final v in x) {
    if (v < m) m = v;
  }
  return m;
}

double _nanmax(List<double> x) {
  var m = double.nan;
  for (final v in x) {
    if (v.isNaN) continue;
    if (m.isNaN || v > m) m = v;
  }
  return m;
}

double _nanmin(List<double> x) {
  var m = double.nan;
  for (final v in x) {
    if (v.isNaN) continue;
    if (m.isNaN || v < m) m = v;
  }
  return m;
}

double _rms(List<double> x) {
  var sum = 0.0;
  var count = 0;
  for (final v in x) {
    if (v.isNaN) continue;
    sum += v * v;
    count++;
  }
  return count == 0 ? double.nan : math.sqrt(sum / count);
}

/// Round-or-NaN, matching Python's `round(v, nd) if v == v else nan`. Uses the
/// decimal-string rounding path; this can differ from numpy's banker's rounding
/// only at an exact half at the last kept digit, which is measure-zero for
/// continuous sensor measurements and never affects the golden-vector contract
/// (that validates stored values, not re-rounded ones).
double _round(double v, int nd) =>
    v.isNaN ? double.nan : double.parse(v.toStringAsFixed(nd));
