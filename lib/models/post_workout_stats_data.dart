import 'package:flutter/material.dart';

/// One row in the "Recent Activities" feed on the post-workout stats
/// overview - a short description (e.g. "Completed Bicep Curl - Set 2")
/// plus when it happened.
class RecentActivity {
  const RecentActivity({required this.description, required this.dateTime});

  final String description;
  final DateTime dateTime;
}

/// One exercise's row in either the Form Success or Muscle Strain detail
/// view. [percentage] is 0-100 and means "form success %" in the former,
/// "strain %" in the latter - the same shape works for both since the
/// views only differ in label/styling, not structure.
///
/// [imagePlaceholder] stands in for a future exercise thumbnail (e.g. a
/// network image URL) - using an [IconData] for now keeps this module
/// fully self-contained with no asset/network dependency.
class ExerciseStat {
  const ExerciseStat({
    required this.exerciseName,
    required this.percentage,
    required this.remarks,
    this.imagePlaceholder = Icons.fitness_center,
  });

  final String exerciseName;
  final double percentage;
  final String remarks;
  final IconData imagePlaceholder;
}

/// A list of [ExerciseStat] split by body region - the same shape backs
/// both `formStats` and `strainStats` on [PostWorkoutStatsData].
class BodyRegionStats {
  const BodyRegionStats({required this.upperBody, required this.lowerBody});

  final List<ExerciseStat> upperBody;
  final List<ExerciseStat> lowerBody;
}

/// Everything the post-workout stats UI needs to render. Pass a real
/// instance in once a stats backend/query exists - [PostWorkoutStatsData.mock]
/// exists purely so the UI has something to render today.
class PostWorkoutStatsData {
  const PostWorkoutStatsData({
    required this.recentActivities,
    required this.formStats,
    required this.strainStats,
  });

  final List<RecentActivity> recentActivities;
  final BodyRegionStats formStats;
  final BodyRegionStats strainStats;

  factory PostWorkoutStatsData.mock() {
    final now = DateTime.now();

    return PostWorkoutStatsData(
      recentActivities: [
        RecentActivity(
          description: 'Completed Bicep Curl - Set 3',
          dateTime: now.subtract(const Duration(minutes: 2)),
        ),
        RecentActivity(
          description: 'Completed Tricep Pushdown - Set 2',
          dateTime: now.subtract(const Duration(minutes: 14)),
        ),
        RecentActivity(
          description: 'Completed Squat - Set 3',
          dateTime: now.subtract(const Duration(hours: 1, minutes: 5)),
        ),
        RecentActivity(
          description: 'Completed Romanian Deadlift - Set 1',
          dateTime: now.subtract(const Duration(hours: 1, minutes: 22)),
        ),
      ],
      formStats: BodyRegionStats(
        upperBody: const [
          ExerciseStat(
            exerciseName: 'Bicep Curl',
            percentage: 92,
            remarks: 'Excellent control through the full range of motion.',
            imagePlaceholder: Icons.fitness_center,
          ),
          ExerciseStat(
            exerciseName: 'Tricep Pushdown',
            percentage: 78,
            remarks: 'Slight elbow drift - keep your upper arm fixed.',
            imagePlaceholder: Icons.fitness_center,
          ),
        ],
        lowerBody: const [
          ExerciseStat(
            exerciseName: 'Squat',
            percentage: 85,
            remarks: 'Good depth, watch for forward knee travel.',
            imagePlaceholder: Icons.accessibility_new,
          ),
          ExerciseStat(
            exerciseName: 'Romanian Deadlift',
            percentage: 81,
            remarks: 'Hip hinge looked controlled and consistent.',
            imagePlaceholder: Icons.accessibility_new,
          ),
        ],
      ),
      strainStats: BodyRegionStats(
        upperBody: const [
          ExerciseStat(
            exerciseName: 'Bicep Curl',
            percentage: 64,
            remarks: 'Moderate strain - within expected range for this load.',
            imagePlaceholder: Icons.fitness_center,
          ),
          ExerciseStat(
            exerciseName: 'Tricep Pushdown',
            percentage: 71,
            remarks: 'Elevated strain on the final set - consider a short rest.',
            imagePlaceholder: Icons.fitness_center,
          ),
        ],
        lowerBody: const [
          ExerciseStat(
            exerciseName: 'Squat',
            percentage: 58,
            remarks: 'Strain steady across all sets.',
            imagePlaceholder: Icons.accessibility_new,
          ),
          ExerciseStat(
            exerciseName: 'Romanian Deadlift',
            percentage: 69,
            remarks: 'Hamstring strain trending up - monitor next session.',
            imagePlaceholder: Icons.accessibility_new,
          ),
        ],
      ),
    );
  }
}
