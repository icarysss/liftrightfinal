import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_liftright/services/rep_phase_tracker.dart';
import 'package:flutter_application_liftright/services/exercise_rep_thresholds.dart';

/// Builds a synthetic telemetry sample matching the exact shape produced by
/// `BleSensorService._handleTelemetryData` (lib/hardware/ble/ble_service.dart)
/// - both EMG and IMU fields for master and slave - so these tests prove the
/// recording/export pipeline doesn't drop either stream, without needing
/// real BLE hardware.
Map<String, dynamic> _fullSample(double angle, {required int seq}) => {
      'reading_id': 'device123_$seq',
      'user_id': 1,
      'device_id': 'device123',
      'seq': seq,
      'timestamp': 1000 + seq,
      // Master EMG
      'master_timestamp_ms': 1000 + seq,
      'master_emg_raw': 100 + seq,
      'master_emg_notched': 90 + seq,
      'master_emg_envelope': 80.0 + seq,
      'master_flexing': 1,
      // Master IMU
      'master_imu1_roll': 1.1 + seq,
      'master_imu1_pitch': 2.2 + seq,
      'master_imu1_yaw': 3.3 + seq,
      'master_imu2_roll': 4.4 + seq,
      'master_imu2_pitch': 5.5 + seq,
      'master_imu2_yaw': 6.6 + seq,
      'master_joint_angle': angle,
      // Slave EMG
      'slave_timestamp_ms': 1000 + seq,
      'slave_emg_raw': 200 + seq,
      'slave_emg_notched': 190 + seq,
      'slave_emg_envelope': 180.0 + seq,
      'slave_flexing': 0,
      // Slave IMU
      'slave_imu1_roll': 7.7 + seq,
      'slave_imu1_pitch': 8.8 + seq,
      'slave_imu1_yaw': 9.9 + seq,
      'slave_imu2_roll': 10.1 + seq,
      'slave_imu2_pitch': 11.2 + seq,
      'slave_imu2_yaw': 12.3 + seq,
      'slave_joint_angle': angle * 0.9,
    };

const _emgKeys = [
  'master_emg_raw', 'master_emg_notched', 'master_emg_envelope', 'master_flexing',
  'slave_emg_raw', 'slave_emg_notched', 'slave_emg_envelope', 'slave_flexing',
];

const _imuKeys = [
  'master_imu1_roll', 'master_imu1_pitch', 'master_imu1_yaw',
  'master_imu2_roll', 'master_imu2_pitch', 'master_imu2_yaw', 'master_joint_angle',
  'slave_imu1_roll', 'slave_imu1_pitch', 'slave_imu1_yaw',
  'slave_imu2_roll', 'slave_imu2_pitch', 'slave_imu2_yaw', 'slave_joint_angle',
];

void main() {
  const thresholds = RepThresholds(extensionAngle: 160, flexionAngle: 45);

  group('Recording pipeline preserves both EMG and IMU streams', () {
    test('every buffered sample in a completed rep retains all EMG and IMU keys', () {
      final tracker = RepPhaseTracker(thresholds: thresholds);
      final angles = [160.0, 150.0, 120.0, 90.0, 60.0, 45.0, 50.0, 100.0, 140.0, 160.0];

      for (var i = 0; i < angles.length; i++) {
        tracker.addSample(_fullSample(angles[i], seq: i));
      }

      expect(tracker.repCount, 1);
      final rep1 = tracker.repSegments['Rep 1'];
      expect(rep1, isNotNull);
      expect(rep1, isNotEmpty);

      for (final sample in rep1!) {
        for (final key in _emgKeys) {
          expect(sample.containsKey(key), true, reason: 'missing EMG key $key');
        }
        for (final key in _imuKeys) {
          expect(sample.containsKey(key), true, reason: 'missing IMU key $key');
        }
      }
    });

    test('sample values are preserved exactly (no mutation while buffering)', () {
      final tracker = RepPhaseTracker(thresholds: thresholds);
      final angles = [160.0, 150.0, 45.0, 60.0, 160.0];
      final originalSamples = [
        for (var i = 0; i < angles.length; i++) _fullSample(angles[i], seq: i),
      ];

      for (final sample in originalSamples) {
        tracker.addSample(sample);
      }

      final buffered = tracker.repSegments['Rep 1']!;
      // The buffered samples are the same map instances/values fed in (minus
      // the very first idle sample, which never leaves idle).
      for (final sample in buffered) {
        final seq = sample['seq'] as int;
        expect(sample, equals(originalSamples[seq]));
      }
    });

    test('a payload shaped like ActiveWorkoutScreen._buildPayload round-trips through JSON '
        'without dropping either stream', () {
      final tracker = RepPhaseTracker(thresholds: thresholds);
      final angles = [160.0, 150.0, 120.0, 45.0, 60.0, 140.0, 160.0];
      for (var i = 0; i < angles.length; i++) {
        tracker.addSample(_fullSample(angles[i], seq: i));
      }
      expect(tracker.repCount, 1);

      final payload = {
        'exercise_name': 'Bicep Curl',
        'session_id': 1,
        'set_id': 1,
        'target_sets': 3,
        'target_reps': 10,
        'target_weight': 20.0,
        'recorded_at': DateTime(2026, 1, 1).toIso8601String(),
        'reps_recorded': tracker.repSegments.length,
        'reps': tracker.repSegments,
      };

      final encoded = jsonEncode(payload);
      final decoded = jsonDecode(encoded) as Map<String, dynamic>;

      expect(decoded['reps_recorded'], 1);
      final decodedReps = decoded['reps'] as Map<String, dynamic>;
      expect(decodedReps.containsKey('Rep 1'), true);

      final decodedRep1 = (decodedReps['Rep 1'] as List).cast<Map<String, dynamic>>();
      expect(decodedRep1, isNotEmpty);
      for (final sample in decodedRep1) {
        for (final key in [..._emgKeys, ..._imuKeys]) {
          expect(sample.containsKey(key), true, reason: 'JSON round-trip dropped $key');
        }
      }
    });
  });
}
