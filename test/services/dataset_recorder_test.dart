import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:flutter_application_liftright/services/dataset_recorder.dart';
import 'package:flutter_application_liftright/services/exercise_rep_thresholds.dart';

/// Fakes path_provider with a real temp directory so flushPending()'s actual
/// file-append path can be exercised without touching device storage or
/// requiring platform channels in a plain `flutter_test` unit test.
class _FakePathProvider extends PathProviderPlatform with MockPlatformInterfaceMixin {
  _FakePathProvider(this._dir);
  final Directory _dir;

  @override
  Future<String?> getApplicationDocumentsPath() async => _dir.path;
}

Map<String, dynamic> _sample({
  required double angle,
  required int tsMs,
  double emg = 0,
  double gyro = 0,
  double a1x = 0,
  double a1y = 0,
  double a1z = 1,
  double a2x = 0,
  double a2y = 0,
  double a2z = 1,
}) =>
    {
      'master_joint_angle': angle,
      'master_emg_envelope': emg,
      'master_timestamp_ms': tsMs,
      'master_imu1_roll': 0.0,
      'master_imu1_pitch': 0.0,
      'master_imu1_ax': a1x,
      'master_imu1_ay': a1y,
      'master_imu1_az': a1z,
      'master_imu1_gx': gyro,
      'master_imu1_gy': 0.0,
      'master_imu1_gz': 0.0,
      'master_imu2_ax': a2x,
      'master_imu2_ay': a2y,
      'master_imu2_az': a2z,
      'master_imu2_gx': 0.0,
      'master_imu2_gy': 0.0,
      'master_imu2_gz': 0.0,
    };

// Column indices, mirrored from DatasetRecorder.columns for readability.
const _iRepNumber = 4;
const _iRepType = 5;
const _iJointAngleRel = 19;
const _iAccelFlexDeg = 20;
const _iOffAxisDeg = 21;
const _iAtRest = 23;
const _iHumanLabel = 25;

void main() {
  // Ascending-style thresholds (bicep curl): extension 10, flexion 115,
  // span = 105deg.
  const thresholds = RepThresholds(extensionAngle: 10, flexionAngle: 115);

  /// Feeds the same full-rep sequence used across several tests below:
  /// rest -> (debounced) departure -> peak (>=70% ROM) -> confirmed return to
  /// rest. Ends with exactly one completed full rep (rep_number 1).
  void feedOneFullRep(DatasetRecorder recorder) {
    recorder.addSample(_sample(angle: 10, tsMs: 0));
    recorder.addSample(_sample(angle: 40, tsMs: 50, gyro: 100));
    recorder.addSample(_sample(angle: 42, tsMs: 200, gyro: 100)); // debounced -> rep 1 starts
    recorder.addSample(_sample(angle: 100, tsMs: 800, gyro: 100)); // >=70% of span -> peak
    recorder.addSample(_sample(angle: 11, tsMs: 1600, gyro: 0)); // atRest -> rep 1 completes (full)
  }

  test('columns match the specified 26-column dataset schema', () {
    expect(DatasetRecorder.columns, [
      'session_id', 'exercise_name', 'limb_side', 'timestamp_ms', 'rep_number',
      'rep_type', 'rep_phase',
      'a1x', 'a1y', 'a1z', 'g1x', 'g1y', 'g1z',
      'a2x', 'a2y', 'a2z', 'g2x', 'g2y', 'g2z',
      'jointAngle_rel', 'accelFlexDeg', 'offAxisDeg', 'emgEnvelope', 'atRest',
      'live_classification', 'human_label',
    ]);
  });

  test('jointAngle_rel is relative to the stillness baseline, not the raw firmware value', () {
    final recorder =
        DatasetRecorder(sessionId: 1, exerciseName: 'Bicep Curl', thresholds: thresholds);
    // First-ever sample seeds the baseline to itself (LiveFormQualityTracker),
    // so jointAngle_rel must be 0 here even though the raw angle is 37.
    recorder.addSample(_sample(angle: 37, tsMs: 0));

    final row = recorder.pendingRows.first;
    expect(row[_iJointAngleRel], closeTo(0.0, 1e-9));
  });

  test('offAxisDeg is left empty - not available from the current BLE packet', () {
    final recorder =
        DatasetRecorder(sessionId: 1, exerciseName: 'Bicep Curl', thresholds: thresholds);
    recorder.addSample(_sample(angle: 10, tsMs: 0));

    expect(recorder.pendingRows.first[_iOffAxisDeg], '');
  });

  test('every row of a completed rep shares rep_number and gets back-stamped rep_type', () {
    final recorder =
        DatasetRecorder(sessionId: 1, exerciseName: 'Bicep Curl', thresholds: thresholds);
    feedOneFullRep(recorder);

    final rows = recorder.pendingRows.toList();
    expect(rows.length, 5);

    final rep1Rows = rows.where((r) => r[_iRepNumber] == 1).toList();
    expect(rep1Rows.length, 3); // the departure, peak and return-to-rest samples
    for (final r in rep1Rows) {
      // Back-stamped onto every row of the rep, including the ones recorded
      // BEFORE the completion sample - rep_type is only known in hindsight.
      expect(r[_iRepType], 'full');
    }
    expect(recorder.fullRepCount, 1);
  });

  group('flagLastRep', () {
    test('reports noneFinished before any rep has completed', () {
      final recorder =
          DatasetRecorder(sessionId: 1, exerciseName: 'Bicep Curl', thresholds: thresholds);
      recorder.addSample(_sample(angle: 10, tsMs: 0));

      final outcome = recorder.flagLastRep();
      expect(outcome.result, FlagResult.noneFinished);
      expect(outcome.repNumber, isNull);
    });

    test('back-fills human_label on exactly the just-finished rep\'s rows, not earlier ones', () {
      final recorder =
          DatasetRecorder(sessionId: 1, exerciseName: 'Bicep Curl', thresholds: thresholds);
      feedOneFullRep(recorder);

      final outcome = recorder.flagLastRep();
      expect(outcome.result, FlagResult.flagged);
      expect(outcome.repNumber, 1);

      for (final r in recorder.pendingRows) {
        if (r[_iRepNumber] == 1) {
          expect(r[_iHumanLabel], 'bad');
        } else {
          expect(r[_iHumanLabel], ''); // pre-rep-1 (still-resting) rows untouched
        }
      }
    });

    test('reports alreadySaved (not noneFinished) once the rep has been flushed to disk and evicted', () async {
      final tempDir = Directory.systemTemp.createTempSync('dataset_recorder_test_');
      addTearDown(() => tempDir.deleteSync(recursive: true));
      PathProviderPlatform.instance = _FakePathProvider(tempDir);

      final recorder =
          DatasetRecorder(sessionId: 1, exerciseName: 'Bicep Curl', thresholds: thresholds);
      feedOneFullRep(recorder);
      // A completed rep stays as the mutable "open" bucket (still collecting
      // trailing rest-phase rows) until the NEXT rep's departure seals it -
      // only sealed reps are eligible for flushPending() to write out. Start
      // (and confirm, via the same debounce pattern as feedOneFullRep) rep
      // 2's departure so rep 1 actually gets sealed.
      recorder.addSample(_sample(angle: 40, tsMs: 1700, gyro: 100));
      recorder.addSample(_sample(angle: 42, tsMs: 1900, gyro: 100));

      // keepEditableTail: 0 forces the now-sealed rep 1 straight to disk,
      // simulating the periodic flush timer catching up before a flag tap.
      await recorder.flushPending(keepEditableTail: 0);

      final outcome = recorder.flagLastRep();
      expect(outcome.result, FlagResult.alreadySaved);
      expect(outcome.repNumber, 1); // NOT null - it did finish, it's just too late
    });
  });

  group('accelFlexDeg trust-weighting', () {
    test('freezes through a motion-corrupted (far-from-1g) sample instead of blending it in', () {
      final recorder =
          DatasetRecorder(sessionId: 1, exerciseName: 'Bicep Curl', thresholds: thresholds);

      // Seed: both accel vectors aligned (0,0,1), 1g -> accelFlexDeg starts at 0.
      recorder.addSample(_sample(angle: 10, tsMs: 0, a1x: 0, a1y: 0, a1z: 1, a2x: 0, a2y: 0, a2z: 1));
      final seeded = recorder.pendingRows.last[_iAccelFlexDeg] as double;
      expect(seeded, closeTo(0.0, 1e-6));

      // A 60deg tilt on imu2, but scaled to 2.5g - clearly linear-acceleration
      // corrupted, not gravity. accelTrust() should reject this (dev=1.5 >=
      // the 0.6 reject band), freezing the estimate exactly where it was.
      recorder.addSample(_sample(
        angle: 40,
        tsMs: 50,
        gyro: 100,
        a1x: 0, a1y: 0, a1z: 1,
        a2x: 2.165, a2y: 0, a2z: 1.25, // 60deg tilt @ 2.5g magnitude
      ));
      final afterUntrustworthy = recorder.pendingRows.last[_iAccelFlexDeg] as double;
      expect(afterUntrustworthy, closeTo(seeded, 1e-6)); // unchanged - frozen

      // The SAME 60deg tilt, but at a genuine 1g - trustworthy, should move
      // the estimate this time.
      recorder.addSample(_sample(
        angle: 42,
        tsMs: 200,
        gyro: 100,
        a1x: 0, a1y: 0, a1z: 1,
        a2x: 0.866, a2y: 0, a2z: 0.5, // 60deg tilt @ 1g
      ));
      final afterTrustworthy = recorder.pendingRows.last[_iAccelFlexDeg] as double;
      expect(afterTrustworthy, greaterThan(afterUntrustworthy + 1.0));
    });
  });

  test('atRest column reflects the app-side stillness gate as 0/1', () {
    final recorder =
        DatasetRecorder(sessionId: 1, exerciseName: 'Bicep Curl', thresholds: thresholds);
    recorder.addSample(_sample(angle: 10, tsMs: 0)); // no motion, low EMG -> at rest
    expect(recorder.pendingRows.last[_iAtRest], 1);

    // Fast rotation (well past the 15deg/s stillness gate) -> not at rest.
    recorder.addSample(_sample(angle: 40, tsMs: 50, gyro: 200));
    expect(recorder.pendingRows.last[_iAtRest], 0);
  });
}
