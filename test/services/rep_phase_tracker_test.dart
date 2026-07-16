import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_liftright/services/rep_phase_tracker.dart';
import 'package:flutter_application_liftright/services/exercise_rep_thresholds.dart';

Map<String, dynamic> _sample(double angle, {double emg = 0}) => {
      'master_joint_angle': angle,
      'master_emg_envelope': emg,
    };

Map<String, dynamic> _sampleWithImu(
  double angle, {
  double roll = 0,
  double pitch = 0,
  int? timestampMs,
  double emg = 0,
}) =>
    {
      'master_joint_angle': angle,
      'master_imu1_roll': roll,
      'master_imu1_pitch': pitch,
      'master_emg_envelope': emg,
      if (timestampMs != null) 'master_timestamp_ms': timestampMs,
    };

void main() {
  // Descending-style thresholds (bicep curl): extension high, flexion low.
  const descendingThresholds = RepThresholds(extensionAngle: 160, flexionAngle: 45);
  // Ascending-style thresholds (squat/deadlift/tricep): extension low, flexion high.
  const ascendingThresholds = RepThresholds(extensionAngle: 10, flexionAngle: 90);

  group('RepPhaseTracker - descending exercise (e.g. bicep curl)', () {
    test('counts exactly one rep for a full idle->concentric->peak->eccentric->idle cycle', () {
      final tracker = RepPhaseTracker(thresholds: descendingThresholds);
      final angles = [160.0, 150.0, 120.0, 90.0, 60.0, 45.0, 50.0, 100.0, 140.0, 160.0];

      var repsCompletedDuringLoop = 0;
      for (final angle in angles) {
        if (tracker.addSample(_sample(angle))) repsCompletedDuringLoop++;
      }

      expect(repsCompletedDuringLoop, 1);
      expect(tracker.repCount, 1);
      expect(tracker.phase, RepPhase.idle);
      expect(tracker.repSegments.keys, ['Rep 1']);
      // Every sample from the moment it leaves idle through the moment it
      // returns to idle is buffered (9 of the 10 samples; the very first
      // sample at 160 never leaves idle so isn't buffered).
      expect(tracker.repSegments['Rep 1']!.length, 9);
    });

    test('does not count a rep that only reaches partial depth and returns without crossing flexion', () {
      final tracker = RepPhaseTracker(thresholds: descendingThresholds);
      // Dips toward flexion but never reaches <= 45, then returns to extension.
      final angles = [160.0, 140.0, 100.0, 80.0, 100.0, 140.0, 160.0];

      for (final angle in angles) {
        tracker.addSample(_sample(angle));
      }

      expect(tracker.repCount, 0);
      expect(tracker.repSegments, isEmpty);
    });

    test('isComplete reflects an optional targetReps cap', () {
      final uncapped = RepPhaseTracker(thresholds: descendingThresholds);
      final capped = RepPhaseTracker(thresholds: descendingThresholds, targetReps: 1);
      final angles = [160.0, 150.0, 120.0, 45.0, 60.0, 140.0, 160.0];

      for (final angle in angles) {
        uncapped.addSample(_sample(angle));
        capped.addSample(_sample(angle));
      }

      expect(uncapped.isComplete, false); // no targetReps set
      expect(capped.isComplete, true); // reached its target of 1
    });
  });

  group('RepPhaseTracker - ascending exercise (e.g. squat)', () {
    test('counts exactly one rep for a full idle->concentric->peak->eccentric->idle cycle', () {
      final tracker = RepPhaseTracker(thresholds: ascendingThresholds);
      final angles = [10.0, 30.0, 60.0, 90.0, 70.0, 40.0, 10.0];

      for (final angle in angles) {
        tracker.addSample(_sample(angle));
      }

      expect(tracker.repCount, 1);
      expect(tracker.phase, RepPhase.idle);
    });
  });

  group('RepPhaseTracker - arbitrary session sign (regression)', () {
    test('counts a rep when the mounting flips jointAngle opposite the configured direction', () {
      // Ascending config (extension 10 -> flexion 90, span 80), but this
      // session's mounting drives flexion the OTHER way: rest ~10, full
      // flexion at ~10 - 80 = -70. Rep detection keys off magnitude toward
      // the first-bend direction, so this still counts as one clean rep.
      final tracker = RepPhaseTracker(thresholds: ascendingThresholds);
      final angles = [10.0, -30.0, -70.0, -40.0, 10.0];

      var reps = 0;
      for (final angle in angles) {
        if (tracker.addSample(_sample(angle))) reps++;
      }

      expect(reps, 1);
      expect(tracker.repCount, 1);
      expect(tracker.phase, RepPhase.idle);
    });
  });

  group('RepPhaseTracker memory safety', () {
    test('caps the active-rep buffer instead of growing unbounded when a rep never completes', () {
      final tracker = RepPhaseTracker(thresholds: descendingThresholds);

      // Leave idle, then never reach flexion or return to extension - the
      // state machine gets stuck in "concentric" forever, exactly like a
      // mismatched threshold on real hardware would. Feed far more samples
      // than the cap to prove the buffer doesn't grow past it.
      tracker.addSample(_sample(150.0)); // leaves idle -> concentric
      for (var i = 0; i < 5000; i++) {
        tracker.addSample(_sample(100.0)); // stuck mid-range, never completes
      }

      expect(tracker.repCount, 0); // never actually completed a rep
      expect(tracker.activeBufferLength, 2000); // capped, not 5001
    });
  });

  group('RepPhaseTracker.reset', () {
    test('clears phase, repCount and repSegments', () {
      final tracker = RepPhaseTracker(thresholds: descendingThresholds);
      for (final angle in [160.0, 150.0, 45.0, 60.0, 160.0]) {
        tracker.addSample(_sample(angle));
      }
      expect(tracker.repCount, 1);

      tracker.reset();

      expect(tracker.repCount, 0);
      expect(tracker.phase, RepPhase.idle);
      expect(tracker.repSegments, isEmpty);
    });
  });

  group('RepPhaseTracker - new form-quality measurements (live-coaching dataset support)', () {
    test('romAchievedDeg is the full angle excursion seen during the rep', () {
      final tracker = RepPhaseTracker(thresholds: descendingThresholds);
      // Same sequence as the basic descending-rep test: leaves 160, bottoms
      // at 45, returns all the way to 160 - the textbook full ROM (115deg).
      final angles = [160.0, 150.0, 120.0, 90.0, 60.0, 45.0, 50.0, 100.0, 140.0, 160.0];
      for (final angle in angles) {
        tracker.addSample(_sample(angle));
      }

      expect(tracker.repFormSummaries['Rep 1']!.romAchievedDeg, 115.0);
    });

    test('a partial rep that never reaches flexion is not scored (no RepFormSummary made)', () {
      final tracker = RepPhaseTracker(thresholds: descendingThresholds);
      final angles = [160.0, 140.0, 100.0, 80.0, 100.0, 140.0, 160.0];
      for (final angle in angles) {
        tracker.addSample(_sample(angle));
      }

      expect(tracker.repFormSummaries, isEmpty);
    });

    test('sway components identify a pitch-dominant deviation as forward-lean-like, not lateral', () {
      final tracker = RepPhaseTracker(thresholds: ascendingThresholds);
      // Roll held at 0 throughout; pitch spikes to 20 mid-rep then settles -
      // the peak deviation should be almost entirely pitch, not roll.
      final samples = [
        _sampleWithImu(10.0, roll: 0, pitch: 0), // idle
        _sampleWithImu(30.0, roll: 0, pitch: 0), // leaves idle - baseline captured here
        _sampleWithImu(60.0, roll: 0, pitch: 20), // peak deviation: dPitch=20, dRoll=0
        _sampleWithImu(90.0, roll: 0, pitch: 5), // reaches flexion -> peakContraction
        _sampleWithImu(70.0, roll: 0, pitch: 0), // eccentric
        _sampleWithImu(40.0, roll: 0, pitch: 0),
        _sampleWithImu(10.0, roll: 0, pitch: 0), // back to idle - rep completes
      ];
      for (final sample in samples) {
        tracker.addSample(sample);
      }

      final summary = tracker.repFormSummaries['Rep 1']!;
      expect(summary.maxAnchorDeviationDeg, closeTo(20.0, 1e-9));
      expect(summary.swayPitchDeltaDeg, closeTo(20.0, 1e-9));
      expect(summary.swayRollDeltaDeg, closeTo(0.0, 1e-9));
    });

    test('sway components identify a roll-dominant deviation as a lateral shift, not forward lean', () {
      final tracker = RepPhaseTracker(thresholds: ascendingThresholds);
      final samples = [
        _sampleWithImu(10.0, roll: 0, pitch: 0),
        _sampleWithImu(30.0, roll: 0, pitch: 0),
        _sampleWithImu(60.0, roll: 18, pitch: 0), // peak deviation: dRoll=18, dPitch=0
        _sampleWithImu(90.0, roll: 4, pitch: 0),
        _sampleWithImu(70.0, roll: 0, pitch: 0),
        _sampleWithImu(40.0, roll: 0, pitch: 0),
        _sampleWithImu(10.0, roll: 0, pitch: 0),
      ];
      for (final sample in samples) {
        tracker.addSample(sample);
      }

      final summary = tracker.repFormSummaries['Rep 1']!;
      expect(summary.maxAnchorDeviationDeg, closeTo(18.0, 1e-9));
      expect(summary.swayRollDeltaDeg, closeTo(18.0, 1e-9));
      expect(summary.swayPitchDeltaDeg, closeTo(0.0, 1e-9));
    });

    test('onsetVelocityDegPerMs measures how abruptly the rep started, from timestamps', () {
      final tracker = RepPhaseTracker(thresholds: ascendingThresholds);
      final samples = [
        _sampleWithImu(10.0, timestampMs: 0), // idle
        _sampleWithImu(30.0, timestampMs: 1000), // leaves idle: 20deg in 1000ms
        _sampleWithImu(60.0, timestampMs: 1500),
        _sampleWithImu(90.0, timestampMs: 2000),
        _sampleWithImu(70.0, timestampMs: 2500),
        _sampleWithImu(40.0, timestampMs: 3000),
        _sampleWithImu(10.0, timestampMs: 3500),
      ];
      for (final sample in samples) {
        tracker.addSample(sample);
      }

      expect(tracker.repFormSummaries['Rep 1']!.onsetVelocityDegPerMs, closeTo(0.02, 1e-6));
    });

    test('onsetVelocityDegPerMs defaults to 0 when timestamps are unavailable', () {
      final tracker = RepPhaseTracker(thresholds: ascendingThresholds);
      final angles = [10.0, 30.0, 60.0, 90.0, 70.0, 40.0, 10.0];
      for (final angle in angles) {
        tracker.addSample(_sample(angle));
      }

      expect(tracker.repFormSummaries['Rep 1']!.onsetVelocityDegPerMs, 0.0);
    });

    test('currentPhaseElapsedMs reports live time stuck in the current phase, not just completed reps', () {
      final tracker = RepPhaseTracker(thresholds: ascendingThresholds);
      tracker.addSample(_sampleWithImu(10.0, timestampMs: 0)); // idle
      tracker.addSample(_sampleWithImu(30.0, timestampMs: 1000)); // enters concentric at t=1000
      tracker.addSample(_sampleWithImu(45.0, timestampMs: 4000)); // still concentric (45 < flexion 90)

      expect(tracker.phase, RepPhase.concentric);
      expect(tracker.currentPhaseElapsedMs, 3000); // 4000 - 1000, stuck for 3s and counting
    });

    test('currentPhaseElapsedMs is 0 before any timestamped sample has been seen', () {
      final tracker = RepPhaseTracker(thresholds: ascendingThresholds);
      expect(tracker.currentPhaseElapsedMs, 0);
    });
  });
}
