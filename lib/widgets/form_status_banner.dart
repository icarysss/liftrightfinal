import 'package:flutter/material.dart';
import '../services/live_form_quality.dart';

/// Compact status strip naming the current deviation (or "Good form"),
/// colored by the same [FormStatus.overall] that drives the stick-figure
/// tint and gauge needle - mirrors the existing "Live AI Coach" severity
/// pattern (check_circle/warning_amber/dangerous + tinted color) already
/// used in active_workout_screen.dart, for visual consistency across the app.
class FormStatusBanner extends StatelessWidget {
  const FormStatusBanner({super.key, required this.status});

  final FormStatus status;

  @override
  Widget build(BuildContext context) {
    final quality = status.overall;
    final color = colorForFormQuality(quality);
    final icon = switch (quality) {
      FormQuality.good => Icons.check_circle_outline,
      FormQuality.caution => Icons.warning_amber_rounded,
      FormQuality.bad => Icons.dangerous_outlined,
    };

    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              status.bannerMessage,
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: color),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}
