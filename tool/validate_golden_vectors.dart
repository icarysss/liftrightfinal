// Standalone golden-vector gate runner (pure Dart, no Flutter).
//
//   dart run tool/validate_golden_vectors.dart
//
// Mirrors test/form_ai/golden_vectors_test.dart, but runs on the plain Dart VM
// so it works even when `flutter test` can't build native assets in this
// environment. Exits non-zero if any vector diverges from Python's sklearn
// probability by >= 1e-6 or disagrees on the flag. This is the hard gate that
// must pass before any model output drives the UI.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_application_liftright/services/form_ai/rf_forest.dart';

const _tol = 1e-6;

void main() {
  final models = {
    'bicep/elbowdrift': 'flutter_assets/model_bicep_elbowdrift.json',
    'tricep/snapback': 'flutter_assets/model_tricep_snapback.json',
  }.map((k, p) => MapEntry(k, RandomForestModel.parse(File(p).readAsStringSync())));

  final golden =
      jsonDecode(File('flutter_assets/golden_vectors.json').readAsStringSync())
          as List<dynamic>;

  var checked = 0, failures = 0;
  final worst = <String, double>{};
  for (final v in golden) {
    final m = v as Map<String, dynamic>;
    final key = '${m['exercise']}/${m['error']}';
    final model = models[key]!;
    final feats = (m['features'] as Map<String, dynamic>)
        .map((k, val) => MapEntry(k, (val as num).toDouble()));
    final x = model.vectorFrom(feats);

    final prob = model.predictProba(x);
    final flag = model.predictFlag(x);
    final expProb = (m['expected_probability'] as num).toDouble();
    final expFlag = m['expected_flag'] as bool;
    final err = (prob - expProb).abs();
    worst[key] = (worst[key] ?? 0) > err ? worst[key]! : err;

    if (err >= _tol || flag != expFlag) {
      failures++;
      stderr.writeln('FAIL $key: prob=$prob exp=$expProb |Δ|=$err '
          'flag=$flag exp=$expFlag (${m['true_label']})');
    }
    checked++;
  }

  stdout.writeln('Checked $checked golden vectors across ${models.length} models.');
  worst.forEach((k, e) => stdout.writeln('  $k: worst |Δprob| = $e'));
  if (failures == 0) {
    stdout.writeln('GOLDEN GATE: PASS (all within $_tol, flags exact)');
  } else {
    stderr.writeln('GOLDEN GATE: FAIL ($failures/$checked vectors)');
    exit(1);
  }
}
