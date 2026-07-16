/// Mathematical calculations for fitness metrics
library;

import 'dart:math';

/// Calculate BMI (Body Mass Index)
/// weight: kg, height: cm
double calculateBMI(double weight, double height) {
  final heightM = height / 100;
  return weight / (heightM * heightM);
}

/// Calculate TDEE (Total Daily Energy Expenditure) using Mifflin-St Jeor
/// weight: kg, height: cm, age: years
/// Returns calories per day
double calculateTDEE({
  required double weight,
  required double height,
  required int age,
  required bool isMale,
  required double activityLevel, // 1.2-1.9
}) {
  double bmr;
  if (isMale) {
    bmr = 10 * weight + 6.25 * height - 5 * age + 5;
  } else {
    bmr = 10 * weight + 6.25 * height - 5 * age - 161;
  }
  return bmr * activityLevel;
}

/// Calculate one rep max (1RM) using Epley formula
/// weight: kg lifted, reps: number of reps completed
double calculateOneRepMax(double weight, int reps) {
  if (reps == 1) return weight;
  return weight * (1 + reps / 30);
}

/// Calculate body fat percentage (YMCA formula for men)
/// Chest, abdomen, thigh: circumference in cm
double calculateBodyFatMale(double chest, double abdomen, double thigh) {
  final bodyDensity = 1.10938 - (0.0008267 * abdomen) + (0.0000016 * (abdomen * abdomen)) - (0.0002574 * chest);
  return ((495 / bodyDensity) - 450);
}

/// Calculate body fat percentage (YMCA formula for women)
/// Triceps, suprailiac, thigh, abdomen: circumference in cm
double calculateBodyFatFemale(double triceps, double suprailiac, double thigh, double abdomen) {
  final bodyDensity = 1.089733 - (0.0009245 * abdomen) + (0.0000015 * (abdomen * abdomen)) - (0.0005841 * triceps);
  return ((495 / bodyDensity) - 450);
}

/// Calculate max heart rate
int calculateMaxHeartRate(int age) {
  return 220 - age;
}

/// Calculate heart rate zone
/// zone: 1 (warm-up), 2 (endurance), 3 (aerobic), 4 (tempo), 5 (max)
/// Returns (minHR, maxHR)
(int, int) getHeartRateZone(int maxHR, int zone) {
  switch (zone) {
    case 1: return ((maxHR * 0.5).toInt(), (maxHR * 0.6).toInt());
    case 2: return ((maxHR * 0.6).toInt(), (maxHR * 0.7).toInt());
    case 3: return ((maxHR * 0.7).toInt(), (maxHR * 0.8).toInt());
    case 4: return ((maxHR * 0.8).toInt(), (maxHR * 0.9).toInt());
    case 5: return ((maxHR * 0.9).toInt(), maxHR);
    default: return (0, 0);
  }
}

/// Calculate distance using acceleration data
/// Initial velocity, acceleration, time
double calculateDistance(double v0, double a, double t) {
  return v0 * t + 0.5 * a * t * t;
}

/// Calculate velocity magnitude from 3D vector
double calculateVelocityMagnitude(double vx, double vy, double vz) {
  return sqrt(vx * vx + vy * vy + vz * vz);
}

/// Calculate RMS (Root Mean Square)
double calculateRMS(List<double> values) {
  if (values.isEmpty) return 0.0;
  final sumOfSquares = values.fold(0.0, (sum, val) => sum + (val * val));
  return sqrt(sumOfSquares / values.length);
}

/// Calculate average
double calculateAverage(List<double> values) {
  if (values.isEmpty) return 0.0;
  return values.fold(0.0, (sum, val) => sum + val) / values.length;
}

/// Calculate standard deviation
double calculateStandardDeviation(List<double> values) {
  if (values.isEmpty) return 0.0;
  final mean = calculateAverage(values);
  final variance = values.fold(
    0.0,
    (sum, val) => sum + ((val - mean) * (val - mean)),
  ) / values.length;
  return sqrt(variance);
}

/// Calculate rest time between sets (Epley formula)
int calculateRestTime(int reps, int weight, int maxWeight) {
  final percentage = (weight / maxWeight) * 100;
  if (percentage > 90) return 300; // 5 minutes
  if (percentage > 80) return 180; // 3 minutes
  return 90; // 1.5 minutes
}
