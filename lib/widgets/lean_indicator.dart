import 'package:flutter/material.dart';
import '../services/live_form_quality.dart';

/// Small horizontal tilt bar showing lateral lean (signed roll deviation
/// from the live-captured baseline) as a linear offset - deliberately NOT a
/// second rotation axis drawn onto a stick figure. Elbow flare / knee
/// valgus is a frontal-plane signal the 2D side-view stick figures can't
/// honestly represent as a rotation without implying 3D tracking this
/// system doesn't have, so it gets its own minimal, non-rotational widget
/// instead.
class LeanIndicator extends StatelessWidget {
  const LeanIndicator({
    super.key,
    required this.deviationDeg,
    required this.quality,
    this.maxDeg = 20,
    this.width = 64,
    this.height = 14,
  });

  /// Signed roll delta, degrees (FormStatus.swayRollDeltaDeg).
  final double deviationDeg;
  final FormQuality quality;

  /// Deviation magnitude that pins the marker to the edge of the track.
  final double maxDeg;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    final t = maxDeg == 0 ? 0.0 : (deviationDeg / maxDeg).clamp(-1.0, 1.0);
    return SizedBox(
      width: width,
      height: height,
      child: CustomPaint(painter: _LeanPainter(t: t, color: colorForFormQuality(quality))),
    );
  }
}

class _LeanPainter extends CustomPainter {
  _LeanPainter({required this.t, required this.color});

  final double t;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final midY = size.height / 2;
    final trackPaint = Paint()
      ..color = Colors.grey.withValues(alpha: 0.25)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(2, midY), Offset(size.width - 2, midY), trackPaint);

    // Center tick - 0 deg reads as neutral.
    final centerTickPaint = Paint()
      ..color = Colors.grey.withValues(alpha: 0.4)
      ..strokeWidth = 2;
    canvas.drawLine(
      Offset(size.width / 2, midY - 4),
      Offset(size.width / 2, midY + 4),
      centerTickPaint,
    );

    const markerRadius = 4.5;
    final travel = size.width / 2 - markerRadius - 2;
    final markerX = size.width / 2 + t * travel;
    canvas.drawCircle(Offset(markerX, midY), markerRadius, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _LeanPainter oldDelegate) {
    return oldDelegate.t != t || oldDelegate.color != color;
  }
}
