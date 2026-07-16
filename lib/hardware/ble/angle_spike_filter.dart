/// Suppresses implausible single-sample jumps in a joint-angle reading.
///
/// Originally written when the firmware computed jointAngle via a 2-axis
/// complementary-filter pitch difference, which had a real gimbal-lock-style
/// discontinuity (documented on the firmware side as driving jointAngle to
/// +-700 near the singularity). The firmware has since moved to a quaternion
/// swing/twist decomposition about a calibrated hinge axis specifically to
/// eliminate that singularity, so this specific failure mode should no
/// longer occur. Kept anyway as a general client-side safety net - BLE
/// packet loss/corruption, a stale/duplicate sample, or an uncalibrated
/// hinge axis (see exercise_rep_thresholds.dart) can all still produce an
/// implausible jump - not because of a known firmware bug anymore: if a new
/// reading jumps further than a real limb could move in one BLE notification
/// interval, hold the last good value instead of passing the spike through
/// to rep counting / the gauge / storage.
class AngleSpikeFilter {
  AngleSpikeFilter({
    this.maxDeltaPerSample = 60.0,
    this.reacquireConfirmSamples = 3,
    this.reacquireToleranceDeg = 15.0,
  });

  /// Starting value - generous enough for fast reps at typical BLE
  /// notification rates, tight enough to catch a gimbal-lock-style instant
  /// jump of 90°+. Tune on-device if it ever suppresses real fast movement
  /// or lets a smaller spike through.
  final double maxDeltaPerSample;

  /// How many consecutive rejected samples must land within
  /// [reacquireToleranceDeg] of each other before they're treated as a real,
  /// sustained angle change rather than transient noise - see
  /// [_pendingCandidate] for why this exists.
  final int reacquireConfirmSamples;

  /// How tightly consecutive rejected samples must agree with each other
  /// (not with [_lastGood]) to count toward [reacquireConfirmSamples].
  final double reacquireToleranceDeg;

  double? _lastGood;

  /// First-rejected-sample anchor for re-acquisition: when a new region is
  /// held past a single bad jump for several samples in a row, that's a
  /// real angle the limb is actually sitting at, not noise - without this,
  /// once the firmware's gimbal-lock-style Euler discontinuity (see the
  /// class doc comment) is crossed in one direction, *every* subsequent
  /// sample on that side remains >[maxDeltaPerSample] from the stale
  /// [_lastGood] forever, so the filter holds the pre-discontinuity value
  /// indefinitely - observed on-device as "bending one way updates the
  /// angle, bending the other way does nothing" (it only "recovers" once
  /// the limb moves back within [maxDeltaPerSample] of the stale value).
  double? _pendingCandidate;
  int _pendingStreak = 0;

  /// Returns a spike-corrected angle: if the jump from the last accepted
  /// value exceeds [maxDeltaPerSample], holds the last good value instead of
  /// passing the spike through - unless [reacquireConfirmSamples] consecutive
  /// readings have now agreed with each other in the new region, in which
  /// case it re-locks onto that as the new accepted value (see
  /// [_pendingCandidate]). Otherwise accepts and remembers the new value.
  ///
  /// A non-finite reading (NaN/Infinity - e.g. from a malformed or stale
  /// relay packet) is never accepted, even as the very first sample, since
  /// downstream consumers (the piston gauge's heightFactor in particular)
  /// crash on non-finite values. Falls back to 0.0 if no good value has ever
  /// been seen yet.
  double filter(double angle) {
    if (!angle.isFinite) {
      return _lastGood ?? 0.0;
    }

    final lastGood = _lastGood;
    if (lastGood == null || (angle - lastGood).abs() <= maxDeltaPerSample) {
      _lastGood = angle;
      _pendingCandidate = null;
      _pendingStreak = 0;
      return angle;
    }

    final pendingCandidate = _pendingCandidate;
    if (pendingCandidate != null && (angle - pendingCandidate).abs() <= reacquireToleranceDeg) {
      _pendingStreak++;
    } else {
      _pendingCandidate = angle;
      _pendingStreak = 1;
    }

    if (_pendingStreak >= reacquireConfirmSamples) {
      _lastGood = angle;
      _pendingCandidate = null;
      _pendingStreak = 0;
      return angle;
    }

    return lastGood;
  }

  /// Clears the held value so a stale reading from a previous connection
  /// can't suppress the first real reading next time.
  void reset() {
    _lastGood = null;
    _pendingCandidate = null;
    _pendingStreak = 0;
  }
}
