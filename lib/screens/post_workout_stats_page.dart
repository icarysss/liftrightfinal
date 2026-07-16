import 'package:flutter/material.dart';
import '../theme/app_colors_enhanced.dart';
import '../widgets/post_workout_stats/post_workout_stats_screen.dart';

/// Thin route-level wrapper around the self-contained
/// [PostWorkoutStatsScreen] module. Shown right after a set is completed
/// (see FinishSetScreen._handleCompleteSet) to match the STATS / FORM
/// SUCCESS / MUSCLE STRAIN wireframes.
///
/// [PostWorkoutStatsScreen] itself stays a plain, Scaffold-less widget so
/// it can be embedded anywhere - this wrapper is what gives it page chrome
/// (an AppBar with a way back to the dashboard) for the case where it's
/// shown as its own full route, which is all this file does. The module's
/// internal view switching (overview/form/strain) is untouched. The bottom
/// action bar below it is what actually confirms the exercise was recorded
/// and gives the two ways forward - viewing history or starting another
/// exercise - the old single "Done" appbar button gave neither.
class PostWorkoutStatsPage extends StatelessWidget {
  const PostWorkoutStatsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final isDarkMode = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDarkMode ? const Color(0xFF121212) : AppColorsEnhanced.offWhite;
    final textColor = isDarkMode ? Colors.white : AppColorsEnhanced.darkText;

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        backgroundColor: bgColor,
        elevation: 0,
        automaticallyImplyLeading: false,
      ),
      body: Column(
        children: [
          _buildRecordedBanner(textColor),
          Expanded(child: const PostWorkoutStatsScreen()),
          _buildActionBar(context, isDarkMode),
        ],
      ),
    );
  }

  Widget _buildRecordedBanner(Color textColor) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: AppColorsEnhanced.successGreen.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColorsEnhanced.successGreen.withValues(alpha: 0.3)),
        ),
        child: Row(
          children: [
            const Icon(Icons.check_circle, color: AppColorsEnhanced.successGreen, size: 20),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Your exercise was recorded to your workout history.',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: textColor.withValues(alpha: 0.85)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildActionBar(BuildContext context, bool isDarkMode) {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
      decoration: BoxDecoration(
        color: isDarkMode ? const Color(0xFF1E1E1E) : Colors.white,
        border: Border(top: BorderSide(color: AppColorsEnhanced.borderGrey.withValues(alpha: 0.3))),
      ),
      child: Row(
        children: [
          Expanded(
            child: OutlinedButton(
              onPressed: () => Navigator.of(context).pushNamed('/workout-history'),
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                side: const BorderSide(color: AppColorsEnhanced.primaryRed, width: 1.5),
                foregroundColor: AppColorsEnhanced.primaryRed,
              ),
              child: const Text('Workout History', style: TextStyle(fontWeight: FontWeight.w700)),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: FilledButton(
              onPressed: () =>
                  Navigator.of(context).pushNamedAndRemoveUntil('/home', (route) => false),
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                backgroundColor: AppColorsEnhanced.primaryRed,
              ),
              child: const Text('Perform Another Exercise', style: TextStyle(fontWeight: FontWeight.w700)),
            ),
          ),
        ],
      ),
    );
  }
}
