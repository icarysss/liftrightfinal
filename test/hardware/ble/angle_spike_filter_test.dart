import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_liftright/hardware/ble/angle_spike_filter.dart';

void main() {
  group('AngleSpikeFilter', () {
    test('passes through the first reading unconditionally', () {
      final filter = AngleSpikeFilter();
      expect(filter.filter(170.0), 170.0);
    });

    test('passes through a normal, plausible sequence of fast reps unchanged', () {
      final filter = AngleSpikeFilter(maxDeltaPerSample: 60.0);
      final input = [10.0, 40.0, 70.0, 100.0, 130.0, 100.0, 70.0, 40.0, 10.0];

      final output = input.map(filter.filter).toList();

      expect(output, input);
    });

    test('suppresses a single implausible jump and holds the last good value', () {
      final filter = AngleSpikeFilter(maxDeltaPerSample: 60.0);

      expect(filter.filter(20.0), 20.0);
      expect(filter.filter(25.0), 25.0);
      // Gimbal-lock-style spike: jumps by 150° in one sample.
      expect(filter.filter(175.0), 25.0); // held at last good value
      // Recovers once readings return to a plausible delta from the held value.
      expect(filter.filter(30.0), 30.0);
    });

    test('reset() clears the held value so the next reading is accepted unconditionally', () {
      final filter = AngleSpikeFilter(maxDeltaPerSample: 60.0);
      filter.filter(20.0);
      filter.filter(175.0); // suppressed, held at 20.0

      filter.reset();

      expect(filter.filter(175.0), 175.0);
    });

    test('accepts a delta exactly at the threshold boundary, rejects just past it', () {
      final filter = AngleSpikeFilter(maxDeltaPerSample: 60.0);
      filter.filter(10.0);
      expect(filter.filter(70.0), 70.0); // delta == 60.0, accepted
      expect(filter.filter(130.1), 70.0); // delta == 60.1 from new baseline 70.0, rejected
    });

    test('never accepts a NaN reading, even as the very first sample', () {
      final filter = AngleSpikeFilter();
      expect(filter.filter(double.nan), 0.0); // no prior good value -> falls back to 0.0
    });

    test('never accepts an Infinity reading, even as the very first sample', () {
      final filter = AngleSpikeFilter();
      expect(filter.filter(double.infinity), 0.0);
      expect(filter.filter(double.negativeInfinity), 0.0);
    });

    test('holds the last good value when a NaN/Infinity reading arrives mid-stream', () {
      final filter = AngleSpikeFilter();
      filter.filter(45.0);
      expect(filter.filter(double.nan), 45.0);
      expect(filter.filter(double.infinity), 45.0);
      // Recovers once a real reading arrives again.
      expect(filter.filter(50.0), 50.0);
    });

    test(
      're-locks onto a sustained new value after enough consecutive samples agree, '
      'instead of holding the stale value forever (the "bending one way does nothing" bug)',
      () {
        final filter = AngleSpikeFilter(
          maxDeltaPerSample: 60.0,
          reacquireConfirmSamples: 3,
          reacquireToleranceDeg: 15.0,
        );

        expect(filter.filter(20.0), 20.0); // lastGood = 20
        // Firmware discontinuity: limb is actually held steady around 170°,
        // but every sample is >60° from the stale lastGood, so each one
        // individually looks like a spike.
        expect(filter.filter(170.0), 20.0); // rejected, pending streak 1
        expect(filter.filter(172.0), 20.0); // agrees with pending candidate, streak 2
        // Third consecutive agreeing sample re-locks onto the new region.
        expect(filter.filter(171.0), 171.0);
        // Subsequent samples near the new region are now accepted normally.
        expect(filter.filter(175.0), 175.0);
      },
    );

    test('does not re-lock from isolated noise that never agrees with itself', () {
      final filter = AngleSpikeFilter(
        maxDeltaPerSample: 60.0,
        reacquireConfirmSamples: 3,
        reacquireToleranceDeg: 15.0,
      );

      expect(filter.filter(20.0), 20.0);
      // Each rejected sample lands far from the previous rejected sample too
      // (not a sustained new value) - never accumulates a confirm streak.
      expect(filter.filter(170.0), 20.0);
      expect(filter.filter(95.0), 20.0);
      expect(filter.filter(160.0), 20.0);
      expect(filter.filter(90.0), 20.0);
    });
  });
}
