import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_liftright/services/live_coaching_phrase_bank.dart';

void main() {
  group('resolveLiveCoachingInsight', () {
    test('falls back to a generic good message for an unsupported exercise', () {
      final result = resolveLiveCoachingInsight({'exercise_name': 'Lateral Raise', 'rep_count': 1});
      expect(result['severity'], 'good');
      expect(result['message'], isNotEmpty);
    });

    test('squat with no flags returns a good-tier phrase from the squat pool', () {
      final result = resolveLiveCoachingInsight({
        'exercise_name': 'Squat',
        'rep_count': 1,
        'imu_phase': 'idle',
      });
      expect(result['severity'], 'good');
      expect(liveCoachingPhraseBank['squat']!.good, contains(result['message']));
    });

    test('squat reduced ROM triggers a warning from the reduced_rom pool', () {
      final result = resolveLiveCoachingInsight({
        'exercise_name': 'Squat',
        'rep_count': 2,
        'imu_phase': 'idle',
        'extension_angle': 10,
        'flexion_angle': 70,
        'last_rep_rom_achieved_deg': 30.0, // well under 70% of the 60deg range
      });
      expect(result['severity'], 'warning');
      expect(result['message'], "Go a little deeper — you're just above parallel.");
    });

    test('squat forward-dominant sway over the critical threshold escalates to critical', () {
      final result = resolveLiveCoachingInsight({
        'exercise_name': 'Squat',
        'rep_count': 3,
        'imu_phase': 'idle',
        'last_rep_excessive_sway': true,
        'last_rep_max_anchor_deviation_deg': 30.0,
        'last_rep_sway_pitch_delta_deg': 29.0,
        'last_rep_sway_roll_delta_deg': 2.0,
      });
      expect(result['severity'], 'critical');
      expect(result['message'], contains('forward lean'));
    });

    test('squat roll-dominant sway under the critical threshold stays a lateral warning', () {
      final result = resolveLiveCoachingInsight({
        'exercise_name': 'Squat',
        'rep_count': 4,
        'imu_phase': 'idle',
        'last_rep_excessive_sway': true,
        'last_rep_max_anchor_deviation_deg': 18.0,
        'last_rep_sway_pitch_delta_deg': 2.0,
        'last_rep_sway_roll_delta_deg': 17.9,
      });
      expect(result['severity'], 'warning');
      expect(result['message'], "You're shifting to one side — stay centered.");
    });

    test('a live stuck-mid-rep stall outranks everything about the last completed rep', () {
      final result = resolveLiveCoachingInsight({
        'exercise_name': 'Squat',
        'rep_count': 5,
        'imu_phase': 'concentric',
        'recent_concentric_ms_avg': 800.0,
        'current_phase_elapsed_ms': 2000.0,
        // Even though a sway flag is also set, the live stall should win.
        'last_rep_excessive_sway': true,
        'last_rep_max_anchor_deviation_deg': 30.0,
      });
      expect(result['severity'], 'critical');
      expect(result['message'], contains("You're stuck"));
    });

    test('romanian deadlift jerk-at-onset triggers the jerk_onset critical phrase', () {
      final result = resolveLiveCoachingInsight({
        'exercise_name': 'Romanian Deadlift',
        'rep_count': 1,
        'imu_phase': 'idle',
        'last_rep_onset_velocity_deg_per_ms': 0.5,
      });
      expect(result['severity'], 'critical');
      expect(result['message'], contains('yank'));
    });

    test('romanian deadlift fatigue trend (engagement dropped well below early session) is critical', () {
      final result = resolveLiveCoachingInsight({
        'exercise_name': 'Romanian Deadlift',
        'rep_count': 5,
        'imu_phase': 'idle',
        'early_engagement_ratio_avg': 2.0,
        'last_rep_engagement_ratio': 1.0, // 50% of early avg, well under the 60% cutoff
      });
      expect(result['severity'], 'critical');
      expect(result['message'], contains('breaking down'));
    });

    test('fatigue trend does not fire before the minimum rep count, even if the ratio qualifies', () {
      final result = resolveLiveCoachingInsight({
        'exercise_name': 'Romanian Deadlift',
        'rep_count': 2, // below _minRepsForFatigueTrend (4)
        'imu_phase': 'idle',
        'early_engagement_ratio_avg': 2.0,
        'last_rep_engagement_ratio': 1.0,
      });
      expect(result['severity'], isNot('critical'));
    });

    test('tricep pushdown sway warning rotates between its two phrases by rep count', () {
      final messages = List.generate(4, (repCount) {
        final result = resolveLiveCoachingInsight({
          'exercise_name': 'Tricep Pushdown',
          'rep_count': repCount,
          'imu_phase': 'idle',
          'last_rep_excessive_sway': true,
          'last_rep_max_anchor_deviation_deg': 16.0,
          'last_rep_sway_pitch_delta_deg': 16.0,
          'last_rep_sway_roll_delta_deg': 0.0,
        });
        expect(result['severity'], 'warning');
        return result['message'];
      });

      expect(messages[0], messages[2]); // rotation period of 2
      expect(messages[1], messages[3]);
      expect(messages[0], isNot(messages[1])); // actually rotates, not stuck on one phrase
    });

    test('bicep curl low engagement critical (severe momentum/swinging)', () {
      final result = resolveLiveCoachingInsight({
        'exercise_name': 'Bicep Curl',
        'rep_count': 6,
        'imu_phase': 'idle',
        'last_rep_low_engagement': true,
        'last_rep_engagement_ratio': 1.0, // under the 1.05 critical cutoff
      });
      expect(result['severity'], 'critical');
      expect(result['message'], contains('swinging hard'));
    });

    test('exercise name matching is case-insensitive and tolerates the legacy "deadlift" alias', () {
      final upper = resolveLiveCoachingInsight({'exercise_name': 'SQUAT', 'rep_count': 1});
      final legacy = resolveLiveCoachingInsight({'exercise_name': 'Deadlift', 'rep_count': 1});

      expect(liveCoachingPhraseBank['squat']!.good, contains(upper['message']));
      expect(liveCoachingPhraseBank['romanian_deadlift']!.good, contains(legacy['message']));
    });
  });
}
