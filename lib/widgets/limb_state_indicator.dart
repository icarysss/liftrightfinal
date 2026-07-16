import 'package:flutter/material.dart';

import '../services/live_form_quality.dart';
import '../theme/app_colors_enhanced.dart';

/// Static, color-only replacement for the old per-frame-rotated stick
/// figures (see the deleted upper_body_stick_figure.dart /
/// lower_body_stick_figure.dart). Nothing here ever rotates or tracks a live
/// angle - the segment geometry is fixed - because the mover/anchor
/// per-segment deviation math those figures drew from
/// (moverFlexionDeg/anchorDeviationDeg) has been removed from
/// live_form_quality.dart entirely. All that's left to show live is color:
/// - upper segment: [swayQuality] (FormStatus.swayQuality)
/// - lower segment: [romQuality] (FormStatus.romQuality)
/// - joint ring: hidden unless [showOffAxisRing] AND [offAxisDeg] clears
///   [offAxisWarnDeg]/[offAxisBadDeg].
///
/// [offAxisDeg] is the firmware's new valgus/off-plane signal, but it is NOT
/// wired to real telemetry anywhere in this app yet: the firmware computes
/// it (see LiftRight_Master/Slave.ino's offAxisDeg) and prints it over the
/// serial CSV/diagnostic log ONLY - it was never added to the wire
/// `SensorPacket` struct those same files define, so it never reaches the
/// BLE-connected app (confirmed against lib/hardware/ble/ble_models.dart's
/// SensorPacketReading, and already flagged by dataset_recorder.dart's own
/// packet-audit doc comment for the identical reason). Callers should pass
/// null until the firmware/BLE contract actually carries this field - do not
/// synthesize an approximation the way dataset_recorder.dart's accelFlexDeg
/// reconstruction does, since (unlike accelFlex) offAxisDeg needs the
/// firmware's calibrated hinge axis, which has no app-side equivalent.
class LimbStateIndicator extends StatelessWidget {
  const LimbStateIndicator({
    super.key,
    required this.swayQuality,
    required this.romQuality,
    required this.romProgressFrac,
    required this.textColor,
    this.repCount = 0,
    this.offAxisDeg,
    this.showOffAxisRing = false,
    this.offAxisWarnDeg = 10.0,
    this.offAxisBadDeg = 18.0,
    this.upperLabel = 'Sway',
    this.lowerLabel = 'ROM',
    this.iconWidth = 34,
    this.iconHeight = 82,
    this.barWidth = 96,
  });

  final FormQuality swayQuality;
  final FormQuality romQuality;

  /// FormStatus.romProgressFrac, already clamped to [0, 1] - fills the bar
  /// below the icon.
  final double romProgressFrac;
  final Color textColor;
  final int repCount;

  /// Off-axis/valgus magnitude in degrees, or null while the BLE packet
  /// doesn't carry it (see class doc) - null always hides the ring
  /// regardless of [showOffAxisRing].
  final double? offAxisDeg;

  /// Only knee-based exercises get a ring at all - elbow off-axis isn't a
  /// meaningful fault signal yet, so arm callers should leave this false and
  /// the ring stays hidden even if [offAxisDeg] is ever supplied.
  final bool showOffAxisRing;

  /// Unmeasured placeholders (same caveat as live_form_quality.dart's
  /// hysteresis constants) - tune once labeled valgus data exists.
  final double offAxisWarnDeg;
  final double offAxisBadDeg;

  final String upperLabel;
  final String lowerLabel;
  final double iconWidth;
  final double iconHeight;

  /// Width of the ROM progress bar below the icon. Together with
  /// [iconWidth]/[iconHeight] these are fixed pixel sizes, not proportions of
  /// some outer container - the whole widget is wrapped in a [FittedBox] in
  /// [build] so it scales down (never overflows) if the caller ever gives it
  /// less space than that, instead of the old fixed-width SizedBox that
  /// produced a hard RenderFlex overflow whenever the panel squeezed this
  /// widget narrower than its assumed width (see live_tracking_feed.dart).
  final double barWidth;

  Color? get _ringColor {
    if (!showOffAxisRing) return null;
    final deg = offAxisDeg?.abs();
    if (deg == null) return null;
    if (deg >= offAxisBadDeg) return AppColorsEnhanced.errorRed;
    if (deg >= offAxisWarnDeg) return AppColorsEnhanced.accentOrange;
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final swayColor = colorForFormQuality(swayQuality);
    final romColor = colorForFormQuality(romQuality);

    // FittedBox(scaleDown) rather than a fixed-width SizedBox: this widget's
    // natural size is fully determined by iconWidth/iconHeight/barWidth
    // below, so wrapping it here means a caller that ever gives it less
    // space than that (e.g. a narrow phone) gets a uniformly scaled-down
    // render instead of a RenderFlex overflow - see [barWidth]'s doc.
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            height: iconHeight,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: iconWidth,
                  child: CustomPaint(
                    painter: _LimbIconPainter(
                      upperColor: swayColor,
                      lowerColor: romColor,
                      ringColor: _ringColor,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Column(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _legendLabel(upperLabel, swayColor),
                    _legendLabel(lowerLabel, romColor),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Rep $repCount',
            style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: textColor),
          ),
          const SizedBox(height: 4),
          SizedBox(
            width: barWidth,
            height: 6,
            child: _RomProgressBar(fraction: romProgressFrac, color: romColor),
          ),
        ],
      ),
    );
  }

  Widget _legendLabel(String text, Color color) {
    return Text(
      text,
      style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: color),
    );
  }
}

class _LimbIconPainter extends CustomPainter {
  _LimbIconPainter({required this.upperColor, required this.lowerColor, required this.ringColor});

  final Color upperColor;
  final Color lowerColor;
  final Color? ringColor;

  @override
  void paint(Canvas canvas, Size size) {
    final segmentWidth = size.width * 0.55;
    final jointRadius = size.width * 0.22;
    final gap = jointRadius * 0.35;
    final segmentHeight = size.height * 0.36;
    final jointCenter = Offset(size.width / 2, size.height / 2);

    final upperRect = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(size.width / 2, jointCenter.dy - jointRadius - gap - segmentHeight / 2),
        width: segmentWidth,
        height: segmentHeight,
      ),
      Radius.circular(segmentWidth / 2),
    );
    final lowerRect = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(size.width / 2, jointCenter.dy + jointRadius + gap + segmentHeight / 2),
        width: segmentWidth,
        height: segmentHeight,
      ),
      Radius.circular(segmentWidth / 2),
    );

    canvas.drawRRect(upperRect, Paint()..color = upperColor);
    canvas.drawRRect(upperRect, Paint()
      ..color = upperColor.withValues(alpha: 0.9)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5);
    canvas.drawRRect(lowerRect, Paint()..color = lowerColor);
    canvas.drawRRect(lowerRect, Paint()
      ..color = lowerColor.withValues(alpha: 0.9)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5);

    canvas.drawCircle(jointCenter, jointRadius, Paint()..color = Colors.grey.withValues(alpha: 0.6));

    final ring = ringColor;
    if (ring != null) {
      canvas.drawCircle(
        jointCenter,
        jointRadius + 4,
        Paint()
          ..color = ring
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _LimbIconPainter oldDelegate) {
    return oldDelegate.upperColor != upperColor ||
        oldDelegate.lowerColor != lowerColor ||
        oldDelegate.ringColor != ringColor;
  }
}

class _RomProgressBar extends StatelessWidget {
  const _RomProgressBar({required this.fraction, required this.color});

  final double fraction;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final clamped = fraction.clamp(0.0, 1.0);
    return ClipRRect(
      borderRadius: BorderRadius.circular(3),
      child: Stack(
        children: [
          Container(color: Colors.grey.withValues(alpha: 0.22)),
          FractionallySizedBox(
            widthFactor: clamped,
            child: Container(color: color),
          ),
        ],
      ),
    );
  }
}
