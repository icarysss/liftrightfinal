import 'dart:async';
import 'package:flutter/foundation.dart';

/// Readiness Assessment Service - Implements Node E Logic
/// 
/// Analyzes user readiness to perform an exercise based on:
/// - Current fatigue level
/// - Recent workout history
/// - User's target reps
/// - Historical performance data
/// - Muscle strain indicators

class ReadinessAssessmentService extends ChangeNotifier {
  static const double readinessThreshold = 70.0; // Minimum readiness score
  static const int restRecoveryHours = 24; // Hours before muscle groups recover
  static const double highStrainThreshold = 85.0; // Maximum safe strain %
  static const double safeStrainLimit = 70.0; // Safe strain percentage

  ReadinessAssessmentService();

  /// Analyze user readiness for exercise (Node E - Readiness Assessment)
  /// 
  /// Returns:
  /// - readinessScore: 0-100 (>READINESS_THRESHOLD = ready)
  /// - fatigueLevel: 0-100
  /// - lastWorkoutTime: DateTime of last workout
  /// - recoveryHoursNeeded: Hours until ready
  /// - recommendation: String with advice
  Future<Map<String, dynamic>> analyzeReadiness({
    required String userId,
    required String exerciseName,
    required int targetReps,
  }) async {
    try {
      // Get user's recent workout history
      final lastWorkout = await _getLastWorkoutForExercise(userId, exerciseName);
      final recentSessions = await _getRecentSessions(userId, exerciseName);

      // Calculate readiness score based on multiple factors
      final fatigueLevel = _calculateFatigueLevel(recentSessions, lastWorkout);
      final recoveryScore = _calculateRecoveryScore(lastWorkout);
      final performanceScore = _calculatePerformanceScore(targetReps, recentSessions);
      final strainScore = _calculateStrainScore(recentSessions);

      // Weighted readiness calculation
      final readinessScore = (
        (recoveryScore * 0.40) + // Recovery time is most important
        (performanceScore * 0.30) + // Performance consistency
        (100 - fatigueLevel) * 0.20 + // Current fatigue
        (100 - strainScore) * 0.10 // Muscle strain
      );

      // Determine if user should rest
      final shouldRest = readinessScore < readinessThreshold;
      final recoveryHoursNeeded = _calculateRecoveryHours(lastWorkout);

      return {
        'readinessScore': readinessScore.clamp(0, 100),
        'fatigueLevel': fatigueLevel,
        'recoveryScore': recoveryScore,
        'performanceScore': performanceScore,
        'strainScore': strainScore,
        'shouldRest': shouldRest,
        'recommendation': _generateRecommendation(
          readinessScore,
          fatigueLevel,
          recoveryHoursNeeded,
        ),
        'lastWorkoutTime': lastWorkout,
        'recoveryHoursNeeded': recoveryHoursNeeded,
        'nextReadyTime': _calculateNextReadyTime(lastWorkout),
      };
    } catch (e) {
      debugPrint('[ReadinessAssessmentService] Error analyzing readiness: $e');
      rethrow;
    }
  }

  /// Get last workout time for specific exercise
  Future<DateTime?> _getLastWorkoutForExercise(
    String userId,
    String exerciseName,
  ) async {
    try {
      // Query database for most recent session with this exercise
      // Implementation depends on database structure
      return null; // Placeholder - would query actual database
    } catch (e) {
      debugPrint('[ReadinessAssessmentService] Error getting last workout: $e');
      return null;
    }
  }

  /// Get recent session data for exercise
  Future<List<Map<String, dynamic>>> _getRecentSessions(
    String userId,
    String exerciseName,
  ) async {
    try {
      // Query database for recent sessions (last 30 days)
      return [];
    } catch (e) {
      debugPrint('[ReadinessAssessmentService] Error getting recent sessions: $e');
      return [];
    }
  }

  /// Calculate fatigue level (0-100)
  /// Based on workout frequency and intensity
  double _calculateFatigueLevel(
    List<Map<String, dynamic>> recentSessions,
    DateTime? lastWorkout,
  ) {
    if (recentSessions.isEmpty || lastWorkout == null) {
      return 0.0; // Fresh start
    }

    final hoursSinceLastWorkout = DateTime.now().difference(lastWorkout).inHours;

    // Fatigue decreases exponentially with time
    // 24 hours = 50% recovery
    // 48 hours = 90% recovery
    final fatigueDecayRate = 0.97; // Per hour
    var currentFatigue = 100.0;

    for (final session in recentSessions.take(5)) {
      final sessionIntensity = (session['avgStrain'] as double?) ?? 50.0;
      currentFatigue += sessionIntensity * 0.3; // Add fatigue from session
    }

    // Apply decay based on time
    currentFatigue *= pow(fatigueDecayRate, hoursSinceLastWorkout);

    return currentFatigue.clamp(0, 100);
  }

  /// Calculate recovery score (0-100)
  double _calculateRecoveryScore(DateTime? lastWorkout) {
    if (lastWorkout == null) {
      return 100.0; // Fully recovered if no prior workout
    }

    final hoursSinceWorkout = DateTime.now().difference(lastWorkout).inHours;
    final recoveryHours = restRecoveryHours;

    if (hoursSinceWorkout >= recoveryHours) {
      return 100.0; // Fully recovered
    }

    // Linear recovery: 0% at 0 hours, 100% at REST_RECOVERY_HOURS
    return (hoursSinceWorkout / recoveryHours) * 100.0;
  }

  /// Calculate performance score (0-100)
  /// Based on historical target rep achievement
  double _calculatePerformanceScore(
    int targetReps,
    List<Map<String, dynamic>> recentSessions,
  ) {
    if (recentSessions.isEmpty) {
      return 80.0; // Default for new users
    }

    double totalRepsCompleted = 0;
    double totalTargetReps = 0;

    for (final session in recentSessions.take(10)) {
      totalRepsCompleted += (session['completedReps'] as int?) ?? 0;
      totalTargetReps += (session['targetReps'] as int?) ?? targetReps;
    }

    if (totalTargetReps == 0) return 80.0;

    final completionRate = (totalRepsCompleted / totalTargetReps) * 100.0;
    return completionRate.clamp(0, 100);
  }

  /// Calculate strain score (0-100)
  /// Based on recent muscle strain indicators
  double _calculateStrainScore(List<Map<String, dynamic>> recentSessions) {
    if (recentSessions.isEmpty) {
      return 0.0;
    }

    double totalStrain = 0;
    for (final session in recentSessions.take(7)) {
      totalStrain += (session['avgStrain'] as double?) ?? 0.0;
    }

    return (totalStrain / recentSessions.take(7).length).clamp(0, 100);
  }

  /// Calculate hours needed until user is ready again
  int _calculateRecoveryHours(DateTime? lastWorkout) {
    if (lastWorkout == null) {
      return 0; // Ready immediately
    }

    final hoursSinceWorkout = DateTime.now().difference(lastWorkout).inHours;
    final hoursNeeded = restRecoveryHours - hoursSinceWorkout;

    return (hoursNeeded > 0 ? hoursNeeded : 0).ceil();
  }

  /// Calculate when user will be ready to exercise
  DateTime _calculateNextReadyTime(DateTime? lastWorkout) {
    if (lastWorkout == null) {
      return DateTime.now();
    }

    return lastWorkout.add(Duration(hours: restRecoveryHours));
  }

  /// Generate personalized recommendation based on readiness
  String _generateRecommendation(
    double readinessScore,
    double fatigueLevel,
    int recoveryHoursNeeded,
  ) {
    if (readinessScore >= 85) {
      return '✓ You\'re ready! Your body is well-rested. Go for it!';
    } else if (readinessScore >= readinessThreshold) {
      return '✓ You can exercise, but take it easy. Your body is still recovering.';
    } else if (recoveryHoursNeeded > 0) {
      return '✗ System advises rest. Come back in $recoveryHoursNeeded hours for optimal results.';
    } else if (fatigueLevel > 80) {
      return '✗ High fatigue detected. Rest recommended to prevent injury.';
    } else {
      return '✗ Not ready. Your readiness score is below the safe threshold.';
    }
  }

  /// Log rest day in database
  Future<bool> logRestDay({
    required String userId,
    required String reason,
    required Map<String, dynamic> readinessData,
  }) async {
    try {
      // Store rest day note in local database
      debugPrint('[ReadinessAssessmentService] Logging rest day for user: $userId');
      return true;
    } catch (e) {
      debugPrint('[ReadinessAssessmentService] Error logging rest day: $e');
      return false;
    }
  }
}

// Helper function for pow (since we can't import dart:math if not already imported)
double pow(double base, int exponent) {
  double result = 1.0;
  for (int i = 0; i < exponent; i++) {
    result *= base;
  }
  return result;
}
