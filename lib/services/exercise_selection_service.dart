import 'package:flutter/material.dart';

class ExerciseSelectionService extends ChangeNotifier {
  String? _selectedExercise;

  String? get selectedExercise => _selectedExercise;

  void selectExercise(String exercise) {
    _selectedExercise = exercise;
    notifyListeners();
  }

  void clearSelection() {
    _selectedExercise = null;
    notifyListeners();
  }
}
