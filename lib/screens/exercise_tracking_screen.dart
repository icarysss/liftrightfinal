import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../theme/app_colors_enhanced.dart';
import '../widgets/live_tracking_feed.dart';
import '../widgets/device_connection_card.dart';
import '../services/accessibility_service.dart';
import '../services/auth_service.dart';
import '../services/exercise_selection_service.dart';
import '../services/exercise_rep_thresholds.dart';
import '../services/pre_fatigue_assessment_service.dart';
import '../database/database_manager.dart';
import 'active_workout_screen.dart';

class ExerciseTrackingScreen extends StatefulWidget {
  const ExerciseTrackingScreen({super.key});

  @override
  State<ExerciseTrackingScreen> createState() => _ExerciseTrackingScreenState();
}

class _ExerciseTrackingScreenState extends State<ExerciseTrackingScreen> {
  late TextEditingController targetSetController;
  late TextEditingController targetRepController;
  late TextEditingController weightController;

  late DatabaseManager _databaseManager;
  bool _isSaving = false;
  late AccessibilityService _accessibilityService;

  @override
  void initState() {
    super.initState();
    // Initialize completely blank - users must input their own data
    targetSetController = TextEditingController();
    targetRepController = TextEditingController();
    weightController = TextEditingController();

    _databaseManager = DatabaseManager();
    _accessibilityService = Provider.of<AccessibilityService>(
      context,
      listen: false,
    );
    _accessibilityService.speak(
      'Welcome to exercise tracking. Please enter your exercise parameters.',
    );
  }

  @override
  void dispose() {
    targetSetController.dispose();
    targetRepController.dispose();
    weightController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final selectedExercise =
        context.watch<ExerciseSelectionService>().selectedExercise ??
        'Selected Exercise';
    final isDarkMode = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDarkMode
        ? const Color(0xFF121212)
        : AppColorsEnhanced.offWhite;
    final cardColor = isDarkMode ? const Color(0xFF1E1E1E) : Colors.white;
    final textColor = isDarkMode ? Colors.white : AppColorsEnhanced.darkText;

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        backgroundColor: bgColor,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back, color: textColor),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildHeader(textColor),
              const SizedBox(height: 28),
              const DeviceConnectionCard(),
              const SizedBox(height: 28),
              LiveTrackingFeed(thresholds: ExerciseRepThresholds.forExercise(selectedExercise)),
              const SizedBox(height: 32),
              _buildInputFields(cardColor, textColor),
              const SizedBox(height: 32),
              _buildPerformExerciseButton(context, selectedExercise),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(Color textColor) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Ready to Track',
          style: TextStyle(
            fontSize: 28,
            fontWeight: FontWeight.w800,
            color: textColor,
            height: 1.2,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Set your workout parameters',
          style: TextStyle(
            fontSize: 14,
            color: textColor.withValues(alpha: 0.7),
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }

  Widget _buildInputFields(Color cardColor, Color textColor) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColorsEnhanced.borderGrey, width: 1),
      ),
      child: Column(
        children: [
          _buildInputRow('TARGET SET', 'Enter number of sets', targetSetController, textColor),
          const SizedBox(height: 16),
          _buildInputRow('TARGET REP', 'Enter target reps', targetRepController, textColor),
          const SizedBox(height: 16),
          _buildInputRow('WEIGHT', 'Enter weight in kg', weightController, textColor),
        ],
      ),
    );
  }

  Widget _buildInputRow(
    String label,
    String hint,
    TextEditingController controller,
    Color textColor,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 11,
            letterSpacing: 0.8,
            color: textColor.withValues(alpha: 0.7),
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 10),
        TextFormField(
          controller: controller,
          keyboardType: TextInputType.text,
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: TextStyle(
              color: textColor.withValues(alpha: 0.5),
              fontWeight: FontWeight.w500,
            ),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 10,
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide(
                color: AppColorsEnhanced.borderGrey,
                width: 1,
              ),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide(
                color: AppColorsEnhanced.borderGrey,
                width: 1,
              ),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(
                color: AppColorsEnhanced.primaryRed,
                width: 2,
              ),
            ),
            filled: true,
            fillColor: Theme.of(context).inputDecorationTheme.fillColor,
          ),
        ),
      ],
    );
  }

  Widget _buildPerformExerciseButton(BuildContext context, String exerciseName) {
    return FilledButton(
      onPressed: _isSaving ? null : () => _handlePerformExercise(context, exerciseName),
      style: FilledButton.styleFrom(
        padding: const EdgeInsets.symmetric(vertical: 16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        backgroundColor: AppColorsEnhanced.primaryRed.withValues(alpha: 0.85),
      ),
      child: Text(
        _isSaving ? 'PREPARING...' : 'PERFORM EXERCISE',
        style: const TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.5,
        ),
      ),
    );
  }

  Future<void> _handlePerformExercise(
    BuildContext context,
    String exerciseName,
  ) async {
    // Validate user input before performing exercise
    if (targetSetController.text.isEmpty || 
        targetRepController.text.isEmpty || 
        weightController.text.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please fill in all exercise parameters (Set, Reps, Weight)'),
          duration: Duration(seconds: 2),
        ),
      );
      return;
    }

    setState(() => _isSaving = true);

    try {
      final authService = Provider.of<AuthService>(context, listen: false);
      final sets = int.tryParse(targetSetController.text) ?? 0;
      final reps = int.tryParse(targetRepController.text) ?? 0;
      final weight = double.tryParse(weightController.text) ?? 0.0;

      if (sets <= 0 || reps <= 0 || weight <= 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Please enter valid numbers for Set, Reps, and Weight'),
            duration: Duration(seconds: 2),
          ),
        );
        setState(() => _isSaving = false);
        return;
      }

      // ===== DATA PERSISTENCE: Save to SQLite & Firebase =====
      final userId = authService.currentUserId ?? 1;
      final exerciseId = await _databaseManager.getOrCreateExerciseByName(exerciseName);

      // Create session in SQLite
      final preFatigueService = Provider.of<PreFatigueAssessmentService>(context, listen: false);
      final preFatigueResult = preFatigueService.latestResult;

      final sessionData = {
        'user_id': userId,
        'start_time': DateTime.now().toIso8601String(),
        'completed': 0,
        'synced': 0,
        if (preFatigueResult != null) 'readiness_score': preFatigueResult.readinessScore.round(),
        if (preFatigueResult != null) 'rms_mvc': preFatigueResult.mvcReference,
      };

      final sessionId = await _databaseManager.createWorkoutSession(userId, sessionData);
      debugPrint('[PerformExercise] ✅ Session created: $sessionId (SQLite)');
      preFatigueService.clear();

      // Log the workout set with target parameters
      final setData = {
        'session_id': sessionId,
        'exercise_id': exerciseId,
        'set_number': 1,
        'target_reps': reps,
        'target_weight': weight,
        'actual_reps': reps,
        'form_success_percent': 0, // Will be updated on finish
        if (preFatigueResult != null) 'muscle_strain_percent': preFatigueResult.normalizedStrainPercent,
        'remarks': 'Exercise started - awaiting completion',
      };
      
      final setId = await _databaseManager.logWorkoutSet(sessionId, setData);
      debugPrint('[PerformExercise] ✅ Workout set initialized: $sessionId (SQLite)');

      // Attempt Firebase sync
      if (_databaseManager.isOnline && _databaseManager.firebaseEnabled) {
        try {
          if (authService.currentUser != null && authService.currentUser is String) {
            final firebaseUid = authService.currentUser as String;
            await _databaseManager.syncWorkoutsToFirebase(userId, firebaseUid);
            debugPrint('[PerformExercise] ✅ Data synced to Firebase (Cloud)');
          }
        } catch (e) {
          debugPrint('[PerformExercise] ⚠️ Firebase sync delayed: $e (will retry on completion)');
        }
      } else {
        debugPrint('[PerformExercise] ℹ️ Firebase offline - data cached locally for sync');
      }

      if (!mounted) return;
      setState(() => _isSaving = false);

      // Clear form fields so they're blank if the user returns to set up another exercise
      targetSetController.clear();
      targetRepController.clear();
      weightController.clear();

      // Navigate to the active workout screen: live tracking feed, rep counter, and AI recommendation
      if (mounted) {
        Navigator.of(context).push(
          MaterialPageRoute(
            builder: (_) => ActiveWorkoutScreen(
              exerciseName: exerciseName,
              targetSets: sets,
              targetReps: reps,
              targetWeight: weight,
              sessionId: sessionId,
              setId: setId,
            ),
          ),
        );
      }
    } catch (e) {
      debugPrint('[PerformExercise] ❌ Error: $e');
      if (!mounted) return;
      setState(() => _isSaving = false);

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error: $e'),
          duration: const Duration(seconds: 3),
        ),
      );
    }
  }
}

