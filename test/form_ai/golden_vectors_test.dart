import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_liftright/services/form_ai/rf_forest.dart';

/// HARD GATE (acceptance criterion): the Dart forest must reproduce Python's
/// sklearn probability for every golden vector to within 1e-6, and the flag
/// exactly. golden_vectors.json carries real reps + the exact probability
/// scikit-learn produced. If this fails, the bug is almost certainly the
/// float32 cast or a feature-order mismatch (see rf_forest.dart) - NOT the
/// tree data. No model output may drive the UI until this passes.
void main() {
  // flutter test runs with CWD = project root; the exported assets live there.
  const modelPaths = {
    'bicep_elbowdrift': 'flutter_assets/model_bicep_elbowdrift.json',
    'tricep_snapback': 'flutter_assets/model_tricep_snapback.json',
  };
  const goldenPath = 'flutter_assets/golden_vectors.json';
  const tol = 1e-6;

  final models = <String, RandomForestModel>{};
  late List<dynamic> golden;

  setUpAll(() {
    for (final e in modelPaths.entries) {
      final f = File(e.value);
      expect(f.existsSync(), isTrue,
          reason: '${e.value} missing - run `python liftright_export_model.py`');
      models['${_ex(e.key)}/${_err(e.key)}'] =
          RandomForestModel.parse(f.readAsStringSync());
    }
    final gf = File(goldenPath);
    expect(gf.existsSync(), isTrue,
        reason: '$goldenPath missing - run `python liftright_export_model.py`');
    golden = jsonDecode(gf.readAsStringSync()) as List<dynamic>;
    expect(golden, isNotEmpty);
  });

  test('golden vectors exist for both shipping models', () {
    final byModel = <String, int>{};
    for (final v in golden) {
      final m = v as Map<String, dynamic>;
      byModel['${m['exercise']}/${m['error']}'] =
          (byModel['${m['exercise']}/${m['error']}'] ?? 0) + 1;
    }
    expect(byModel['bicep/elbowdrift'], greaterThan(0));
    expect(byModel['tricep/snapback'], greaterThan(0));
  });

  test('Dart RF reproduces sklearn probability to 1e-6 and the flag exactly',
      () {
    var checked = 0;
    var worstErr = 0.0;
    for (final v in golden) {
      final m = v as Map<String, dynamic>;
      final key = '${m['exercise']}/${m['error']}';
      final model = models[key];
      expect(model, isNotNull, reason: 'no model loaded for $key');

      final feats = (m['features'] as Map<String, dynamic>)
          .map((k, val) => MapEntry(k, (val as num).toDouble()));
      final x = model!.vectorFrom(feats);

      final prob = model.predictProba(x);
      final expectedProb = (m['expected_probability'] as num).toDouble();
      final expectedFlag = m['expected_flag'] as bool;

      final err = (prob - expectedProb).abs();
      if (err > worstErr) worstErr = err;

      expect(err, lessThan(tol),
          reason: '$key: prob $prob vs expected $expectedProb '
              '(|Δ|=$err > $tol) for ${m['true_label']}');
      expect(model.predictFlag(x), expectedFlag,
          reason: '$key: flag mismatch (prob $prob, threshold ${model.threshold})');
      checked++;
    }
    // Surface the worst error so a regression that stays under tolerance is
    // still visible in the test log.
    // ignore: avoid_print
    print('golden vectors: checked $checked, worst |Δprob| = $worstErr');
    expect(checked, golden.length);
  });
}

String _ex(String key) => key.split('_').first;
String _err(String key) => key.split('_').sublist(1).join('_');
