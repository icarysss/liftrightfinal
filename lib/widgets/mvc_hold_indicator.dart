import 'package:flutter/material.dart';
import '../theme/app_colors_enhanced.dart';

/// Compact progress ring + live EMG readout for the short MVC
/// (maximum voluntary contraction) calibration hold. A full [LiveTrackingFeed]
/// is unnecessary visual weight for a few-second hold with no joint-angle
/// gauge to show.
class MvcHoldIndicator extends StatelessWidget {
  const MvcHoldIndicator({
    super.key,
    required this.progress,
    required this.currentEmg,
    this.sideLabel,
    this.size = 160,
  });

  /// 0.0-1.0, how far through the hold duration we are.
  final double progress;
  final double currentEmg;

  /// Optional "LEFT"/"RIGHT" label shown above the ring, for when two of
  /// these are shown side by side (one per sensor unit).
  final String? sideLabel;

  /// Diameter of the progress ring - shrunk below the 160 default when two
  /// indicators need to fit side by side on one screen.
  final double size;

  @override
  Widget build(BuildContext context) {
    final isDarkMode = Theme.of(context).brightness == Brightness.dark;
    final textColor = isDarkMode ? Colors.white : AppColorsEnhanced.darkText;

    return Column(
      children: [
        if (sideLabel != null) ...[
          Text(
            sideLabel!,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.0,
              color: textColor.withValues(alpha: 0.6),
            ),
          ),
          const SizedBox(height: 8),
        ],
        SizedBox(
          width: size,
          height: size,
          child: Stack(
            alignment: Alignment.center,
            children: [
              SizedBox(
                width: size,
                height: size,
                child: CircularProgressIndicator(
                  value: progress,
                  strokeWidth: 10,
                  backgroundColor: textColor.withValues(alpha: 0.08),
                  color: AppColorsEnhanced.primaryRed,
                ),
              ),
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    currentEmg.toStringAsFixed(0),
                    style: TextStyle(fontSize: size < 140 ? 24 : 32, fontWeight: FontWeight.w800, color: textColor),
                  ),
                  Text(
                    'EMG',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.0,
                      color: textColor.withValues(alpha: 0.5),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Text(
          'HOLD',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.2,
            color: AppColorsEnhanced.primaryRed,
          ),
        ),
      ],
    );
  }
}
