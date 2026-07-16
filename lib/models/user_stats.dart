class UserStats {
  final String name;
  final int age;
  final double height;
  final double weight;
  final double bodyFat;
  final int totalWorkouts;
  final int totalCaloriesBurned;
  final double personalBest;
  final DateTime lastWorkout;
  final int currentStreak;

  UserStats({
    required this.name,
    required this.age,
    required this.height,
    required this.weight,
    required this.bodyFat,
    required this.totalWorkouts,
    required this.totalCaloriesBurned,
    required this.personalBest,
    required this.lastWorkout,
    required this.currentStreak,
  });

  double get bmi => weight / ((height / 100) * (height / 100));
}

class WorkoutSession {
  final String exerciseName;
  final int sets;
  final int reps;
  final double weight;
  final int caloriesBurned;
  final DateTime date;
  final int durationMinutes;

  WorkoutSession({
    required this.exerciseName,
    required this.sets,
    required this.reps,
    required this.weight,
    required this.caloriesBurned,
    required this.date,
    required this.durationMinutes,
  });
}

class ProgressMetric {
  final DateTime date;
  final double weight;
  final double bodyFat;
  final double muscleGain;

  ProgressMetric({
    required this.date,
    required this.weight,
    required this.bodyFat,
    required this.muscleGain,
  });
}
