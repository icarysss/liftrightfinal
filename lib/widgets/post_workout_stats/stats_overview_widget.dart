import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../models/post_workout_stats_data.dart';
import 'slate_palette.dart';

/// View 1 of the post-workout stats module - the landing dashboard shown
/// right after a set finishes. Purely presentational: data and navigation
/// callbacks are passed in via the constructor, and the parent
/// [PostWorkoutStatsScreen] owns which view is currently visible.
class StatsOverviewWidget extends StatelessWidget {
  const StatsOverviewWidget({
    super.key,
    required this.data,
    required this.onViewForm,
    required this.onViewStrain,
  });

  final PostWorkoutStatsData data;
  final VoidCallback onViewForm;
  final VoidCallback onViewStrain;

  @override
  Widget build(BuildContext context) {
    final isDarkMode = Theme.of(context).brightness == Brightness.dark;
    final textPrimary = SlatePalette.textPrimary(isDarkMode);
    final textSecondary = SlatePalette.textSecondary(isDarkMode);

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'STATS',
            style: TextStyle(fontSize: 28, fontWeight: FontWeight.w800, color: textPrimary, letterSpacing: 0.5),
          ),
          const SizedBox(height: 24),
          Text(
            'RECENT ACTIVITIES:',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, letterSpacing: 0.8, color: textSecondary),
          ),
          const SizedBox(height: 12),
          _buildRecentActivitiesList(isDarkMode, textPrimary, textSecondary),
          const SizedBox(height: 28),
          _buildNavCard(
            isDarkMode: isDarkMode,
            icon: Icons.check_circle_outline,
            title: 'FORM SUCCESS',
            subtitle: 'View your form stats',
            onTap: onViewForm,
          ),
          const SizedBox(height: 16),
          _buildNavCard(
            isDarkMode: isDarkMode,
            icon: Icons.bolt_outlined,
            title: 'MUSCLE STRAIN',
            subtitle: 'View muscle strain stats',
            onTap: onViewStrain,
          ),
        ],
      ),
    );
  }

  Widget _buildRecentActivitiesList(bool isDarkMode, Color textPrimary, Color textSecondary) {
    if (data.recentActivities.isEmpty) {
      return Text(
        'No recent activity yet - finish a set to see it here.',
        style: TextStyle(fontSize: 13, color: textSecondary),
      );
    }

    final dateFormat = DateFormat('MMM d, h:mm a');

    return Column(
      children: [
        for (final activity in data.recentActivities) ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: SlatePalette.surface(isDarkMode),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: SlatePalette.border(isDarkMode)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: SlatePalette.subtleFill(isDarkMode),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      activity.description,
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: textPrimary),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  dateFormat.format(activity.dateTime),
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w500, color: textSecondary),
                ),
              ],
            ),
          ),
          if (activity != data.recentActivities.last) const SizedBox(height: 10),
        ],
      ],
    );
  }

  Widget _buildNavCard({
    required bool isDarkMode,
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    final textPrimary = SlatePalette.textPrimary(isDarkMode);
    final textSecondary = SlatePalette.textSecondary(isDarkMode);

    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: SlatePalette.surface(isDarkMode),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: SlatePalette.border(isDarkMode)),
        ),
        child: Row(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: SlatePalette.subtleFill(isDarkMode),
                borderRadius: BorderRadius.circular(12),
              ),
              alignment: Alignment.center,
              child: Icon(icon, size: 24, color: textPrimary),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: textPrimary, letterSpacing: 0.4),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    style: TextStyle(fontSize: 12, color: textSecondary),
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right, color: textSecondary),
          ],
        ),
      ),
    );
  }
}
