import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_liftright/services/form_ai/form_ai_engine.dart';
import 'package:flutter_application_liftright/services/form_ai/rf_forest.dart';
import 'package:flutter_application_liftright/services/form_ai/tier1_rules.dart';

void main() {
  group('tier-1 ROM rules', () {
    test('squat shallow_depth fires below threshold, good above', () {
      expect(evaluateTier1(FormExercise.squat, 30).error, 'shallow_depth');
      expect(evaluateTier1(FormExercise.squat, 80).fired, isFalse);
    });

    test('squat knees_past_toes is disabled and can never fire', () {
      // Even a huge ROM (which the disabled high-rule would have flagged) passes.
      final r = evaluateTier1(FormExercise.squat, 200);
      expect(r.fired, isFalse);
      expect(r.error, isNot('knees_past_toes'));
    });

    test('bicep combined incomplete-ROM fires below threshold', () {
      expect(evaluateTier1(FormExercise.bicep, 90).error, 'incomplete_rom');
      expect(evaluateTier1(FormExercise.bicep, 130).fired, isFalse);
    });

    test('tricep incomplete_extension fires below threshold', () {
      expect(evaluateTier1(FormExercise.tricep, 90).error, 'incomplete_extension');
      expect(evaluateTier1(FormExercise.tricep, 130).fired, isFalse);
    });

    test('rdl excessive_knee_bend fires above threshold', () {
      expect(evaluateTier1(FormExercise.rdl, 70).error, 'excessive_knee_bend');
      expect(evaluateTier1(FormExercise.rdl, 40).fired, isFalse);
    });
  });

  group('exercise name mapping', () {
    test('maps the four movements, null otherwise', () {
      expect(formExerciseFromName('Bicep Curl'), FormExercise.bicep);
      expect(formExerciseFromName('Tricep Pushdown'), FormExercise.tricep);
      expect(formExerciseFromName('Squat'), FormExercise.squat);
      expect(formExerciseFromName('Romanian Deadlift'), FormExercise.rdl);
      expect(formExerciseFromName('Bench Press'), isNull);
    });
  });

  group('combination engine', () {
    test('squat/rdl never carry a tier-2 model even if one is passed', () {
      final bicep = RandomForestModel.parse(
          File('flutter_assets/model_bicep_elbowdrift.json').readAsStringSync());
      expect(FormAiEngine(exercise: FormExercise.squat, tier2Model: bicep).hasTier2,
          isFalse);
      expect(FormAiEngine(exercise: FormExercise.rdl, tier2Model: bicep).hasTier2,
          isFalse);
      expect(FormAiEngine(exercise: FormExercise.bicep, tier2Model: bicep).hasTier2,
          isTrue);
    });

    test('rep 1 of a set never produces a tier-2 verdict; later reps can', () {
      final bicep = RandomForestModel.parse(
          File('flutter_assets/model_bicep_elbowdrift.json').readAsStringSync());
      final fx = jsonDecode(
              File('test/form_ai/fixtures/parity_fixture.json').readAsStringSync())
          as Map<String, dynamic>;
      final samples = (fx['samples'] as List).cast<Map<String, dynamic>>();
      double d(Map<String, dynamic> m, String k) => (m[k] as num).toDouble();
      Map<String, dynamic> toMap(Map<String, dynamic> s) => {
            'master_timestamp_ms': d(s, 't_ms'),
            'master_joint_angle': d(s, 'jointAngle'),
            'master_emg_envelope': d(s, 'emg'),
            'master_imu1_gx': d(s, 'g1x'), 'master_imu1_gy': d(s, 'g1y'),
            'master_imu1_gz': d(s, 'g1z'),
            'master_imu2_gx': d(s, 'g2x'), 'master_imu2_gy': d(s, 'g2y'),
            'master_imu2_gz': d(s, 'g2z'),
          };

      final engine = FormAiEngine(exercise: FormExercise.bicep, tier2Model: bicep);
      final verdicts = <FormVerdict>[];
      for (final s in samples) {
        final v = engine.addSampleMap(toMap(s));
        if (v != null) verdicts.add(v);
      }
      final tail = engine.finish();
      if (tail != null) verdicts.add(tail);

      expect(verdicts, isNotEmpty);
      for (final v in verdicts) {
        if (v.repNumber == 1) {
          expect(v.source, isNot(FormVerdictSource.tier2),
              reason: 'rep 1 must skip tier-2');
        }
      }
      // This synthetic set is high-gyro, so at least one later rep is a tier-2
      // flag - proving the tier-2 path is actually exercised past rep 1.
      expect(verdicts.any((v) => v.source == FormVerdictSource.tier2), isTrue);
    });
  });
}
