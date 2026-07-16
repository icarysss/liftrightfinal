import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../theme/app_colors.dart';
import '../services/exercise_selection_service.dart';

enum ExerciseCategory { upperBody, lowerBody }

class ExerciseSelectionScreen extends StatefulWidget {
  const ExerciseSelectionScreen({super.key, this.category});

  /// Restricts the list to exercises for this category. If null, all
  /// exercises are shown (kept for the legacy '/exercise-selection' route).
  final ExerciseCategory? category;

  @override
  State<ExerciseSelectionScreen> createState() =>
      _ExerciseSelectionScreenState();
}

class _ExerciseSelectionScreenState extends State<ExerciseSelectionScreen> {
  int? selectedExercise;

  late final List<Map<String, dynamic>> exercises = _getMergedExerciseList();

  List<Map<String, dynamic>> _getMergedExerciseList() {
    const upperBody = [
      {'name': 'Bicep Curl', 'icon': Icons.fitness_center},
      {'name': 'Tricep Pushdown', 'icon': Icons.fitness_center},
    ];
    const lowerBody = [
      {'name': 'Squat', 'icon': Icons.fitness_center},
      {'name': 'Romanian Deadlift', 'icon': Icons.fitness_center},
    ];

    switch (widget.category) {
      case ExerciseCategory.upperBody:
        return upperBody;
      case ExerciseCategory.lowerBody:
        return lowerBody;
      case null:
        return [...upperBody, ...lowerBody];
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.cream,
      appBar: AppBar(
        backgroundColor: AppColors.cream,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: AppColors.darkText),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildHeader(),
              const SizedBox(height: 32),
              _buildExerciseListSection(),
              const SizedBox(height: 40),
              _buildContinueButton(context),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    final categoryLabel = switch (widget.category) {
      ExerciseCategory.upperBody => 'Upper Body\nExercise',
      ExerciseCategory.lowerBody => 'Lower Body\nExercise',
      null => 'Select Your\nExercise',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          categoryLabel,
          style: const TextStyle(
            fontSize: 28,
            fontWeight: FontWeight.w800,
            color: AppColors.darkText,
            height: 1.2,
          ),
        ),
        const SizedBox(height: 8),
        const Text(
          'Choose from available exercises',
          style: TextStyle(
            fontSize: 14,
            color: AppColors.lightGrey,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }

  Widget _buildExerciseListSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: List.generate(
        exercises.length,
        (index) => Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: _buildExerciseItem(index),
        ),
      ),
    );
  }

  Widget _buildExerciseItem(int index) {
    final isSelected = selectedExercise == index;
    final exercise = exercises[index];

    return GestureDetector(
      onTap: () {
        setState(() {
          selectedExercise = index;
        });
        context.read<ExerciseSelectionService>().selectExercise(exercise['name'] as String);
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
        decoration: BoxDecoration(
          color: isSelected ? AppColors.primaryRed : Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isSelected ? AppColors.primaryRed : Colors.transparent,
            width: 0,
          ),
          boxShadow: [
            BoxShadow(
              color: isSelected
                  ? AppColors.redWithOpacity(0.2)
                  : Colors.black.withValues(alpha: 0.06),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Row(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: isSelected
                    ? Colors.white.withValues(alpha: 0.2)
                    : AppColors.inputBackground,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(
                exercise['icon'],
                color: isSelected ? Colors.white : AppColors.primaryRed,
                size: 24,
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    exercise['name'],
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: isSelected ? Colors.white : AppColors.darkText,
                      letterSpacing: 0.3,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Tap to select',
                    style: TextStyle(
                      fontSize: 12,
                      color: isSelected
                          ? Colors.white.withValues(alpha: 0.7)
                          : AppColors.lightGrey,
                      fontWeight: FontWeight.w400,
                    ),
                  ),
                ],
              ),
            ),
            if (isSelected)
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Icon(
                  Icons.check,
                  color: AppColors.primaryRed,
                  size: 16,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildContinueButton(BuildContext context) {
    return Column(
      children: [
        FilledButton(
          onPressed: selectedExercise != null
              ? () => Navigator.pushNamed(context, '/pre-fatigue-readiness')
              : null,
          style: FilledButton.styleFrom(
            padding: const EdgeInsets.symmetric(vertical: 16),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            backgroundColor: selectedExercise != null
                ? AppColors.primaryRed
                : Colors.grey.shade300,
          ),
          child: const Text(
            'CONTINUE',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.5,
            ),
          ),
        ),
      ],
    );
  }
}
