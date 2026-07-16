/// Pure, unit-testable geometry helpers for form-quality metrics. Both
/// functions operate on roll/pitch only - the firmware's Madgwick filter
/// makes those gravity-referenced and yaw-free, so they stay valid without a
/// magnetometer (unlike yaw, which drifts and is unusable on its own).
library;

import 'dart:math' as math;

/// Angular deviation (degrees) of a roll/pitch reading from a baseline
/// reading, e.g. the "anchor" IMU's orientation at the start of a rep vs its
/// orientation mid-rep. Used to flag movement of a segment that's supposed
/// to stay still (elbow swinging on a curl, excess sway on a squat/deadlift).
double angularDeviationDeg(
  double roll,
  double pitch,
  double baselineRoll,
  double baselinePitch,
) {
  final dRoll = _wrappedDelta(roll, baselineRoll);
  final dPitch = _wrappedDelta(pitch, baselinePitch);
  return math.sqrt(dRoll * dRoll + dPitch * dPitch);
}

/// Same magnitude as [angularDeviationDeg], but also returns the signed
/// roll/pitch components that produced it - used to tell *which way* a
/// limb/torso swayed (e.g. forward lean vs lateral shift), not just that it
/// swayed. [angularDeviationDeg] stays as the simple magnitude-only API for
/// existing callers that only need the "how much", not the "which way".
({double magnitudeDeg, double dRollDeg, double dPitchDeg}) signedAngularDeviation(
  double roll,
  double pitch,
  double baselineRoll,
  double baselinePitch,
) {
  final dRoll = _wrappedDelta(roll, baselineRoll);
  final dPitch = _wrappedDelta(pitch, baselinePitch);
  return (
    magnitudeDeg: math.sqrt(dRoll * dRoll + dPitch * dPitch),
    dRollDeg: dRoll,
    dPitchDeg: dPitch,
  );
}

/// Inclination from vertical (degrees) of a single IMU, independent of any
/// paired joint angle. Used as the deadlift hip-hinge depth proxy: the
/// hamstring IMU's own tilt is a more direct depth signal than the knee
/// jointAngle (which conflates knee bend with hip hinge).
double inclinationFromVertical(double roll, double pitch) {
  return math.sqrt(roll * roll + pitch * pitch);
}

/// Shortest signed difference between two angles in degrees, wrapped to
/// (-180, 180] so a reading near +179° vs -179° doesn't read as a ~358° jump.
double _wrappedDelta(double a, double b) {
  var delta = (a - b) % 360.0;
  if (delta > 180.0) delta -= 360.0;
  if (delta < -180.0) delta += 360.0;
  return delta;
}
