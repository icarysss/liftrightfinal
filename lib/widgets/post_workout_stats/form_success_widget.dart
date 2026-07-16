import 'package:flutter/material.dart';
import '../../models/post_workout_stats_data.dart';
import 'exercise_stat_section.dart';
import 'slate_palette.dart';

/// View 2 of the post-workout stats module - form success detail, broken
/// into upper/lower body sections. Triggered from
/// [StatsOverviewWidget]'s "FORM SUCCESS" card; [onBack] returns to the
/// overview via the parent [PostWorkoutStatsScreen]'s setState-driven view
/// switch, not Navigator.
class FormSuccessWidget extends StatelessWidget {
  const FormSuccessWidget({
    super.key,
    required this.stats,
    required this.onBack,
  });

  final BodyRegionStats stats;
  final VoidCallback onBack;

  static const Color _accentColor = Color(0xFF22C55E); // success green

  @override
  Widget build(BuildContext context) {
    final isDarkMode = Theme.of(context).brightness == Brightness.dark;
    final textPrimary = SlatePalette.textPrimary(isDarkMode);

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IconButton(
                onPressed: onBack,
                icon: Icon(Icons.arrow_back, color: textPrimary),
                tooltip: 'Back to stats overview',
              ),
              const SizedBox(width: 4),
              Text(
                'FORM SUCCESS',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: textPrimary, letterSpacing: 0.5),
              ),
            ],
          ),
          const SizedBox(height: 20),
          ExerciseStatSection(
            title: 'UPPER BODY',
            stats: stats.upperBody,
            percentLabel: 'SUCCESS',
            accentColor: _accentColor,
            isDarkMode: isDarkMode,
          ),
          const SizedBox(height: 24),
          Divider(color: SlatePalette.border(isDarkMode)),
          const SizedBox(height: 24),
          ExerciseStatSection(
            title: 'LOWER BODY',
            stats: stats.lowerBody,
            percentLabel: 'SUCCESS',
            accentColor: _accentColor,
            isDarkMode: isDarkMode,
          ),
        ],
      ),
    );
  }
}
