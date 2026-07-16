import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_liftright/services/pre_fatigue_assessment_service.dart';

void main() {
  group('PreFatigueAssessmentService.compute', () {
    test('computes strain, fatigue and readiness from baseline rep averages', () {
      final result = PreFatigueAssessmentService.compute(
        mvcReference: 100,
        baselineRepAverages: [50, 55, 60, 65, 70],
      );

      // avg(50,55,60,65,70) = 60 -> strain% = 60/100*100 = 60
      expect(result.normalizedStrainPercent, closeTo(60.0, 0.001));
      // (70-50)/100*100 = 20
      expect(result.normalizedFatigueIndex, closeTo(20.0, 0.001));
      // (1-0.6)*0.6 + (1-0.2)*0.4 = 0.24 + 0.32 = 0.56 -> 56
      expect(result.readinessScore, closeTo(56.0, 0.001));
      expect(result.mvcReference, 100);
    });

    test('floors fatigue index at 0 when amplitude falls across reps', () {
      final result = PreFatigueAssessmentService.compute(
        mvcReference: 100,
        baselineRepAverages: [70, 65, 60, 55, 50],
      );

      expect(result.normalizedFatigueIndex, 0.0);
    });

    test('clamps strain and fatigue at 100 when averages exceed mvcReference', () {
      final result = PreFatigueAssessmentService.compute(
        mvcReference: 10,
        baselineRepAverages: [50, 100, 150],
      );

      expect(result.normalizedStrainPercent, 100.0);
      expect(result.normalizedFatigueIndex, 100.0);
      expect(result.readinessScore, 0.0);
    });

    test('returns 0%/0%/100 readiness when mvcReference is 0', () {
      final result = PreFatigueAssessmentService.compute(
        mvcReference: 0,
        baselineRepAverages: [10, 20, 30],
      );

      expect(result.normalizedStrainPercent, 0.0);
      expect(result.normalizedFatigueIndex, 0.0);
      expect(result.readinessScore, 100.0);
    });

    test('handles a single baseline rep (no fatigue trend possible)', () {
      final result = PreFatigueAssessmentService.compute(
        mvcReference: 100,
        baselineRepAverages: [40],
      );

      expect(result.normalizedStrainPercent, closeTo(40.0, 0.001));
      expect(result.normalizedFatigueIndex, 0.0);
    });
  });

  group('PreFatigueAssessmentService.computeReadiness', () {
    test('first session (no historical samples) forces strain/fatigue to 0 and score to 100', () {
      final result = PreFatigueAssessmentService.computeReadiness(
        mvcReference: 100,
        normalizedStrainPercent: 80, // this session's own reading - still returned as-measured
        normalizedFatigueIndex: 70, // this session's own reading - still returned as-measured
        historicalStrainSamples: [],
      );

      expect(result.isFirstSession, isTrue);
      expect(result.historicalStrainAvg, 0.0);
      expect(result.readinessScore, 100.0);
      expect(result.needsRest, isFalse);
      // this session's own measurements are preserved (not zeroed) so they
      // can be persisted and seed history for the next session
      expect(result.normalizedStrainPercent, 80);
      expect(result.normalizedFatigueIndex, 70);
    });

    test('averages historical strain samples and cross-references with real-time fatigue', () {
      final result = PreFatigueAssessmentService.computeReadiness(
        mvcReference: 100,
        normalizedStrainPercent: 999, // irrelevant to the score - not used here
        normalizedFatigueIndex: 20,
        historicalStrainSamples: [40, 60, 50], // avg = 50
      );

      expect(result.isFirstSession, isFalse);
      expect(result.historicalStrainAvg, closeTo(50.0, 0.001));
      // (1 - 50/100) * 0.6 + (1 - 20/100) * 0.4 = 0.30 + 0.32 = 0.62 -> 62
      expect(result.readinessScore, closeTo(62.0, 0.001));
    });

    test('needsRest flips true once the score drops below the safety threshold', () {
      final result = PreFatigueAssessmentService.computeReadiness(
        mvcReference: 100,
        normalizedStrainPercent: 0,
        normalizedFatigueIndex: 90,
        historicalStrainSamples: [90, 95], // avg = 92.5, high cumulative strain
      );

      expect(result.readinessScore, lessThan(PreFatigueAssessmentService.safetyThreshold));
      expect(result.needsRest, isTrue);
    });
  });

  group('PreFatigueAssessmentService.repAverages', () {
    test('averages master_emg_envelope per rep, preserving chronological order', () {
      final repSegments = {
        'Rep 1': [
          {'master_emg_envelope': 10},
          {'master_emg_envelope': 20},
        ],
        'Rep 2': [
          {'master_emg_envelope': 30},
          {'master_emg_envelope': 50},
        ],
      };

      final averages = PreFatigueAssessmentService.repAverages(repSegments, 'master_emg_envelope');

      expect(averages, [15.0, 40.0]);
    });

    test('treats missing master_emg_envelope as 0', () {
      final repSegments = {
        'Rep 1': [
          {'master_emg_envelope': 10},
          <String, dynamic>{},
        ],
      };

      final averages = PreFatigueAssessmentService.repAverages(repSegments, 'master_emg_envelope');

      expect(averages, [5.0]);
    });

    test('returns an empty list for an empty repSegments map', () {
      expect(PreFatigueAssessmentService.repAverages({}, 'master_emg_envelope'), isEmpty);
    });
  });

  group('PreFatigueAssessmentService result holder', () {
    test('setResult/latestResult/clear round-trip', () {
      final service = PreFatigueAssessmentService();
      expect(service.latestResult, isNull);

      const result = PreFatigueReadinessOutcome(
        mvcReference: 100,
        normalizedStrainPercent: 50,
        normalizedFatigueIndex: 10,
        historicalStrainAvg: 30,
        isFirstSession: false,
        readinessScore: 64,
      );
      service.setResult(result);
      expect(service.latestResult, same(result));

      service.clear();
      expect(service.latestResult, isNull);
    });
  });
}
