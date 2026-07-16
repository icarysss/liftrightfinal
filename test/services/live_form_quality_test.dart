import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_liftright/services/live_form_quality.dart';
import 'package:flutter_application_liftright/services/exercise_rep_thresholds.dart';
import 'package:flutter_application_liftright/theme/app_colors_enhanced.dart';

void main() {
  // Ascending-style thresholds (bicep curl): extension low, flexion high.
  const ascendingThresholds = RepThresholds(extensionAngle: 10, flexionAngle: 115);
  // Descending-style thresholds (tricep pushdown): extension high, flexion low.
  const descendingThresholds = RepThresholds(extensionAngle: 85, flexionAngle: 30);

  group('LiveFormQualityTracker - ROM, ascending thresholds', () {
    test('stays good progressing smoothly from extension to flexion', () {
      final tracker = LiveFormQualityTracker(thresholds: ascendingThresholds);
      FormStatus status = FormStatus.initial;
      for (final angle in [10.0, 30.0, 60.0, 90.0, 115.0]) {
        status = tracker.update(jointAngle: angle, anchorRoll: 0, anchorPitch: 0);
      }
      expect(status.romQuality, FormQuality.good);
      expect(status.romReason, 'Good ROM');
    });

    test('flags caution when reversing well short of the flexion target', () {
      final tracker = LiveFormQualityTracker(thresholds: ascendingThresholds);
      tracker.update(jointAngle: 10, anchorRoll: 0, anchorPitch: 0);
      tracker.update(jointAngle: 60, anchorRoll: 0, anchorPitch: 0); // peak ~48% of the way
      final status = tracker.update(jointAngle: 50, anchorRoll: 0, anchorPitch: 0); // reversing
      expect(status.romQuality, FormQuality.caution);
    });

    test('flags bad (hyperextension) past the resting reference, with hysteresis', () {
      final tracker = LiveFormQualityTracker(thresholds: ascendingThresholds);
      tracker.update(jointAngle: 10, anchorRoll: 0, anchorPitch: 0);
      // Establish the flexion direction with a real bend toward flexion, then
      // return to rest - so moving PAST rest the other way now reads as
      // genuine hyperextension (the direction is calibrated, not assumed).
      tracker.update(jointAngle: 60, anchorRoll: 0, anchorPitch: 0);
      tracker.update(jointAngle: 10, anchorRoll: 0, anchorPitch: 0);

      final entered = tracker.update(jointAngle: 1, anchorRoll: 0, anchorPitch: 0); // 9deg past rest
      expect(entered.romQuality, FormQuality.bad);
      expect(entered.romReason, 'Hyperextension');

      // Dead zone: partially recovered (6deg past rest), between exit(4) and
      // enter(8) - must NOT clear yet.
      final deadZone = tracker.update(jointAngle: 4, anchorRoll: 0, anchorPitch: 0);
      expect(deadZone.romQuality, FormQuality.bad);

      // Recovered inside the exit margin (1deg past rest) - now clears.
      final recovered = tracker.update(jointAngle: 9, anchorRoll: 0, anchorPitch: 0);
      expect(recovered.romQuality, isNot(FormQuality.bad));
    });
  });

  group('LiveFormQualityTracker - ROM, descending thresholds (direction-agnostic)', () {
    test('stays good progressing smoothly from extension to flexion', () {
      final tracker = LiveFormQualityTracker(thresholds: descendingThresholds);
      FormStatus status = FormStatus.initial;
      for (final angle in [85.0, 70.0, 50.0, 30.0]) {
        status = tracker.update(jointAngle: angle, anchorRoll: 0, anchorPitch: 0);
      }
      expect(status.romQuality, FormQuality.good);
      expect(status.romReason, 'Good ROM');
    });

    test('flags caution when reversing well short of the flexion target', () {
      final tracker = LiveFormQualityTracker(thresholds: descendingThresholds);
      tracker.update(jointAngle: 85, anchorRoll: 0, anchorPitch: 0);
      tracker.update(jointAngle: 50, anchorRoll: 0, anchorPitch: 0); // peak ~64% of the way
      final status = tracker.update(jointAngle: 60, anchorRoll: 0, anchorPitch: 0); // reversing
      expect(status.romQuality, FormQuality.caution);
    });

    test('flags bad (hyperextension) past the resting reference, with hysteresis', () {
      final tracker = LiveFormQualityTracker(thresholds: descendingThresholds);
      tracker.update(jointAngle: 85, anchorRoll: 0, anchorPitch: 0);
      // Calibrate the flexion direction (toward 30, i.e. downward) with a real
      // bend, then return to rest before hyperextending the other way (up).
      tracker.update(jointAngle: 50, anchorRoll: 0, anchorPitch: 0);
      tracker.update(jointAngle: 85, anchorRoll: 0, anchorPitch: 0);

      final entered = tracker.update(jointAngle: 95, anchorRoll: 0, anchorPitch: 0); // 10deg past rest
      expect(entered.romQuality, FormQuality.bad);

      // Dead zone: 5deg past rest, between exit(4) and enter(8).
      final deadZone = tracker.update(jointAngle: 90, anchorRoll: 0, anchorPitch: 0);
      expect(deadZone.romQuality, FormQuality.bad);

      // Recovered inside the exit margin (2deg past rest).
      final recovered = tracker.update(jointAngle: 87, anchorRoll: 0, anchorPitch: 0);
      expect(recovered.romQuality, isNot(FormQuality.bad));
    });
  });

  group('LiveFormQualityTracker - sway hysteresis', () {
    test('walks good -> caution -> bad -> caution -> good with dead zones held', () {
      final tracker = LiveFormQualityTracker(thresholds: ascendingThresholds);

      // First sample at rest captures the baseline (roll=0, pitch=0).
      expect(
        tracker.update(jointAngle: 10, anchorRoll: 0, anchorPitch: 0).swayQuality,
        FormQuality.good,
      );
      // Moves off rest (progress >= 0.15) - baseline freezes here.
      expect(
        tracker.update(jointAngle: 60, anchorRoll: 0, anchorPitch: 0).swayQuality,
        FormQuality.good,
      );

      expect(
        tracker.update(jointAngle: 60, anchorRoll: 9, anchorPitch: 0).swayQuality,
        FormQuality.caution,
      );
      // Dead zone within caution.
      expect(
        tracker.update(jointAngle: 60, anchorRoll: 10, anchorPitch: 0).swayQuality,
        FormQuality.caution,
      );
      expect(
        tracker.update(jointAngle: 60, anchorRoll: 16, anchorPitch: 0).swayQuality,
        FormQuality.bad,
      );
      // Dead zone within bad (between exit=10 and enter=15).
      expect(
        tracker.update(jointAngle: 60, anchorRoll: 12, anchorPitch: 0).swayQuality,
        FormQuality.bad,
      );
      expect(
        tracker.update(jointAngle: 60, anchorRoll: 9, anchorPitch: 0).swayQuality,
        FormQuality.caution,
      );
      // Dead zone within caution on the way back down.
      expect(
        tracker.update(jointAngle: 60, anchorRoll: 6, anchorPitch: 0).swayQuality,
        FormQuality.caution,
      );
      expect(
        tracker.update(jointAngle: 60, anchorRoll: 4, anchorPitch: 0).swayQuality,
        FormQuality.good,
      );
    });

    test('sway reason names the deviation by body region', () {
      final upperTracker = LiveFormQualityTracker(thresholds: ascendingThresholds);
      upperTracker.update(jointAngle: 10, anchorRoll: 0, anchorPitch: 0);
      final upperStatus = upperTracker.update(jointAngle: 60, anchorRoll: 20, anchorPitch: 0);
      expect(upperStatus.swayQuality, FormQuality.bad);
      expect(upperStatus.swayReason, contains('Elbow'));

      const lowerThresholds = RepThresholds(extensionAngle: 70, flexionAngle: 10, isLowerBody: true);
      final lowerTracker = LiveFormQualityTracker(thresholds: lowerThresholds);
      lowerTracker.update(jointAngle: 70, anchorRoll: 0, anchorPitch: 0);
      final lowerStatus = lowerTracker.update(jointAngle: 40, anchorRoll: 20, anchorPitch: 0);
      expect(lowerStatus.swayQuality, FormQuality.bad);
      expect(lowerStatus.swayReason, contains('Knee'));
    });
  });

  group('LiveFormQualityTracker - arbitrary session sign (regression)', () {
    // Pins the core requirement: jointAngle's sign is an arbitrary per-session
    // mounting artifact, so a mirror-mounted session whose flexion drives
    // jointAngle NEGATIVE must read identically to a positive one - full
    // flexion is full flexion, and the negative direction is never treated as
    // improper form on its own.

    test('full flexion reads as good ROM even when jointAngle is sign-flipped negative', () {
      // Ascending exercise (span 105deg), but this session's mounting makes
      // flexion drive jointAngle DOWN from ~10 to ~-95 instead of up to ~115.
      final tracker = LiveFormQualityTracker(thresholds: ascendingThresholds);
      FormStatus status = FormStatus.initial;
      for (final angle in [10.0, -20.0, -50.0, -95.0]) {
        status = tracker.update(jointAngle: angle, anchorRoll: 0, anchorPitch: 0);
      }
      expect(status.romQuality, FormQuality.good);
      expect(status.romReason, 'Good ROM');
    });

    test('a sign-flipped flexion is never mistaken for hyperextension', () {
      final tracker = LiveFormQualityTracker(thresholds: ascendingThresholds);
      tracker.update(jointAngle: 10, anchorRoll: 0, anchorPitch: 0);
      // First bend goes negative, so that direction is locked in as flexion -
      // deep negative angles are deep FLEXION, not hyperextension.
      final deep = tracker.update(jointAngle: -80, anchorRoll: 0, anchorPitch: 0);
      expect(deep.romQuality, isNot(FormQuality.bad));
    });
  });

  group('LiveFormQualityTracker - romProgressFrac', () {
    test('clamps to [0, 1] past target and on hyperextension', () {
      final tracker = LiveFormQualityTracker(thresholds: ascendingThresholds);
      tracker.update(jointAngle: 10, anchorRoll: 0, anchorPitch: 0);
      tracker.update(jointAngle: 60, anchorRoll: 0, anchorPitch: 0);

      final pastTarget = tracker.update(jointAngle: 130, anchorRoll: 0, anchorPitch: 0);
      expect(pastTarget.romProgressFrac, 1.0);

      final hyperextended = tracker.update(jointAngle: 0, anchorRoll: 0, anchorPitch: 0);
      expect(hyperextended.romProgressFrac, 0.0);
    });

    test('reads ~0.5 at the midpoint of the calibrated span', () {
      final tracker = LiveFormQualityTracker(thresholds: ascendingThresholds);
      tracker.update(jointAngle: 10, anchorRoll: 0, anchorPitch: 0);
      final mid = tracker.update(jointAngle: 62.5, anchorRoll: 0, anchorPitch: 0); // span 105, mid=62.5
      expect(mid.romProgressFrac, closeTo(0.5, 1e-9));
    });
  });

  group('FormStatus.overall / bannerMessage priority', () {
    const romBad = FormStatus(
      romQuality: FormQuality.bad,
      romReason: 'Hyperextension',
      swayQuality: FormQuality.good,
      swayReason: 'Stable',
    );
    const swayBad = FormStatus(
      romQuality: FormQuality.good,
      romReason: 'Good ROM',
      swayQuality: FormQuality.bad,
      swayReason: 'Elbow flaring',
    );
    const romCautionSwayBad = FormStatus(
      romQuality: FormQuality.caution,
      romReason: 'Incomplete range - go deeper',
      swayQuality: FormQuality.bad,
      swayReason: 'Elbow flaring',
    );
    const bothCaution = FormStatus(
      romQuality: FormQuality.caution,
      romReason: 'Incomplete range - go deeper',
      swayQuality: FormQuality.caution,
      swayReason: 'Elbow flaring',
    );
    const swayCautionOnly = FormStatus(
      romQuality: FormQuality.good,
      romReason: 'Good ROM',
      swayQuality: FormQuality.caution,
      swayReason: 'Elbow flaring',
    );

    test('rom-bad wins over everything', () {
      expect(romBad.overall, FormQuality.bad);
      expect(romBad.bannerMessage, 'Hyperextension');
    });

    test('sway-bad wins over good rom', () {
      expect(swayBad.overall, FormQuality.bad);
      expect(swayBad.bannerMessage, 'Elbow flaring');
    });

    test('sway-bad wins over rom-caution', () {
      expect(romCautionSwayBad.overall, FormQuality.bad);
      expect(romCautionSwayBad.bannerMessage, 'Elbow flaring');
    });

    test('rom-caution wins over sway-caution', () {
      expect(bothCaution.overall, FormQuality.caution);
      expect(bothCaution.bannerMessage, 'Incomplete range - go deeper');
    });

    test('sway-caution alone reports caution', () {
      expect(swayCautionOnly.overall, FormQuality.caution);
      expect(swayCautionOnly.bannerMessage, 'Elbow flaring');
    });

    test('all-good reports "Good form"', () {
      expect(FormStatus.initial.overall, FormQuality.good);
      expect(FormStatus.initial.bannerMessage, 'Good form');
    });
  });

  test('colorForFormQuality maps to the app palette', () {
    expect(colorForFormQuality(FormQuality.good), AppColorsEnhanced.successGreen);
    expect(colorForFormQuality(FormQuality.caution), AppColorsEnhanced.accentOrange);
    expect(colorForFormQuality(FormQuality.bad), AppColorsEnhanced.errorRed);
  });
}
