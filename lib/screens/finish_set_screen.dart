import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../theme/app_colors_enhanced.dart';
import '../services/exercise_selection_service.dart';
import '../services/auth_service.dart';
import '../database/database_manager.dart';

class FinishSetScreen extends StatefulWidget {
  const FinishSetScreen({super.key});

  @override
  State<FinishSetScreen> createState() => _FinishSetScreenState();
}

class _FinishSetScreenState extends State<FinishSetScreen>
    with SingleTickerProviderStateMixin {
  late AnimationController _animationController;
  bool _isCompleting = false;
  late DatabaseManager _databaseManager;

  // Live results handed off from ActiveWorkoutScreen via route arguments -
  // this screen only displays them, it never collects them as input.
  int _actualReps = 0;
  int _targetReps = 0;
  double _targetWeight = 0;
  int _targetSets = 1;
  int _currentSet = 1;
  // The session + this set's row were already created when the exercise
  // started (see ExerciseTrackingScreen._handlePerformExercise), with the
  // real readiness_score/rms_mvc captured before PreFatigueAssessmentService
  // got cleared - null only for entry points that skip that flow (e.g.
  // LiveTelemetryScreen's standalone "complete exercise" shortcut), in which
  // case _saveSetToDatabase falls back to creating a fresh session.
  int? _sessionId;
  int? _setId;
  bool _argsLoaded = false;

  bool get _hasMoreSets => _currentSet < _targetSets;

  @override
  void initState() {
    super.initState();
    _databaseManager = DatabaseManager();
    _animationController = AnimationController(
      duration: const Duration(milliseconds: 800),
      vsync: this,
    );
    _animationController.forward();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_argsLoaded) return;
    final args = ModalRoute.of(context)?.settings.arguments;
    if (args is Map) {
      _actualReps = (args['actualReps'] as int?) ?? 0;
      _targetReps = (args['targetReps'] as int?) ?? 0;
      _targetWeight = (args['targetWeight'] as num?)?.toDouble() ?? 0.0;
      _targetSets = (args['targetSets'] as int?) ?? 1;
      _currentSet = (args['currentSet'] as int?) ?? 1;
      _sessionId = args['sessionId'] as int?;
      _setId = args['setId'] as int?;
    }
    _argsLoaded = true;
  }

  @override
  void dispose() {
    _animationController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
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
        actions: [
          Padding(
            padding: const EdgeInsets.all(8.0),
            child: PopupMenuButton(
              onSelected: (value) {
                if (value == 'progress') {
                  Navigator.of(context).pushNamed('/progress');
                }
              },
              itemBuilder: (context) => [
                const PopupMenuItem(
                  value: 'progress',
                  child: Row(
                    children: [
                      Icon(Icons.analytics, size: 20),
                      SizedBox(width: 12),
                      Text('View Progress'),
                    ],
                  ),
                ),
              ],
              icon: Icon(
                Icons.more_vert,
                color: textColor,
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildHeader(textColor),
              const SizedBox(height: 28),
              _buildCompletionAnimation(cardColor, textColor),
              const SizedBox(height: 20),
              _buildSetStatus(cardColor, textColor),
              const SizedBox(height: 20),
              _buildActualPerformanceSection(cardColor, textColor),
              const SizedBox(height: 40),
              _buildActionButtons(context, textColor),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(Color textColor) {
    final selectedExercise =
        context.watch<ExerciseSelectionService>().selectedExercise ??
            'Exercise';
    return FadeTransition(
      opacity: _animationController,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Excellent Work! 💪',
            style: TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.w800,
              color: AppColorsEnhanced.primaryRed,
              height: 1.2,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Set Completed: $selectedExercise',
            style: TextStyle(
              fontSize: 16,
              color: textColor.withValues(alpha: 0.7),
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCompletionAnimation(Color cardColor, Color textColor) {
    return ScaleTransition(
      scale: Tween<double>(begin: 0.5, end: 1.0).animate(
        CurvedAnimation(parent: _animationController, curve: Curves.elasticOut),
      ),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [
              AppColorsEnhanced.primaryRed.withValues(alpha: 0.1),
              AppColorsEnhanced.primaryRed.withValues(alpha: 0.05),
            ],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: AppColorsEnhanced.primaryRed.withValues(alpha: 0.3),
            width: 2,
          ),
        ),
        child: Column(
          children: [
            Icon(
              Icons.check_circle,
              size: 64,
              color: AppColorsEnhanced.primaryRed,
            ),
            const SizedBox(height: 16),
            Text(
              'Set Completed Successfully',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: textColor,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Your performance has been recorded',
              style: TextStyle(
                fontSize: 13,
                color: textColor.withValues(alpha: 0.6),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Shows which set the user is currently on out of the target for this
  /// exercise, so "Next Set" vs "Complete Set" below makes sense at a glance.
  Widget _buildSetStatus(Color cardColor, Color textColor) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColorsEnhanced.borderGrey, width: 1),
      ),
      child: Row(
        children: [
          Icon(Icons.format_list_numbered, color: AppColorsEnhanced.accentOrange, size: 22),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              'Set $_currentSet of $_targetSets',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: textColor,
              ),
            ),
          ),
          Text(
            _hasMoreSets ? '${_targetSets - _currentSet} set(s) left' : 'Final set',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: textColor.withValues(alpha: 0.6),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActualPerformanceSection(Color cardColor, Color textColor) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: AppColorsEnhanced.borderGrey,
          width: 1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Actual Performance',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: textColor,
            ),
          ),
          const SizedBox(height: 20),
          _buildResultRow(
            'ACTUAL REPS',
            '$_actualReps / $_targetReps reps',
            textColor,
          ),
          const SizedBox(height: 16),
          _buildResultRow(
            'WEIGHT USED',
            '${_targetWeight.toStringAsFixed(1)} kg',
            textColor,
          ),
        ],
      ),
    );
  }

  Widget _buildResultRow(String label, String value, Color textColor) {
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
        const SizedBox(height: 8),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: AppColorsEnhanced.borderGrey,
              width: 1,
            ),
          ),
          child: Text(
            value,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: textColor,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildActionButtons(BuildContext context, Color textColor) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_hasMoreSets) ...[
          FilledButton(
            onPressed: _isCompleting ? null : () => _handleNextSet(context),
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 16),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              backgroundColor: AppColorsEnhanced.accentOrange,
            ),
            child: const Text(
              'NEXT SET',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.5,
              ),
            ),
          ),
          const SizedBox(height: 12),
        ],
        FilledButton(
          onPressed: _isCompleting ? null : () => _handleCompleteSet(context),
          style: FilledButton.styleFrom(
            padding: const EdgeInsets.symmetric(vertical: 16),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            backgroundColor: AppColorsEnhanced.primaryRed,
          ),
          child: Text(
            _isCompleting ? 'SAVING...' : 'COMPLETE SET',
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.5,
            ),
          ),
        ),
      ],
    );
  }

  /// Updates the session/set row(s) created back in ExerciseTrackingScreen
  /// with this set's real results, rather than creating a fresh session -
  /// the old code called createWorkoutSession() here on every "Complete/Next
  /// Set" tap, which left TWO session rows behind per exercise attempt: the
  /// original (real readiness_score/rms_mvc, placeholder form score) and one
  /// from here (real form score, but readiness_score/rms_mvc always null
  /// since the pre-fatigue result had already been cleared by this point).
  /// Returns the session id so callers can mark it complete/set its end_time.
  Future<int?> _saveSetToDatabase(BuildContext context) async {
    final authService = Provider.of<AuthService>(context, listen: false);
    final selectedExercise =
        context.read<ExerciseSelectionService>().selectedExercise ?? 'Unknown';

    final userId = authService.currentUserId ?? 1;
    final exerciseId = await _databaseManager.getOrCreateExerciseByName(selectedExercise);

    int sessionId;
    final existingSessionId = _sessionId;
    final existingSetId = _setId;
    if (existingSessionId != null && existingSetId != null) {
      sessionId = existingSessionId;
      if (_currentSet == 1) {
        // set_number 1's row already exists (created at exercise start) -
        // update it in place instead of logging a duplicate.
        await _databaseManager.updateWorkoutSet(existingSetId, {
          'exercise_id': exerciseId,
          'target_reps': _targetReps,
          'target_weight': _targetWeight,
          'actual_reps': _actualReps,
          'form_success_percent': 85,
          'remarks': 'Completed',
        });
        debugPrint('[FinishSet] ✅ Set $existingSetId updated (session $sessionId)');
      } else {
        await _databaseManager.logWorkoutSet(sessionId, {
          'exercise_id': exerciseId,
          'set_number': _currentSet,
          'target_reps': _targetReps,
          'target_weight': _targetWeight,
          'actual_reps': _actualReps,
          'form_success_percent': 85,
        });
        debugPrint('[FinishSet] ✅ Set $_currentSet logged (session $sessionId)');
      }
    } else {
      // Fallback for entry points that skip ExerciseTrackingScreen (e.g.
      // LiveTelemetryScreen's standalone "complete exercise" shortcut) -
      // nothing exists yet for this attempt, so create it here.
      final sessionData = {
        'user_id': userId,
        'start_time': DateTime.now().toIso8601String(),
        'completed': 1,
        'synced': 0,
      };
      sessionId = await _databaseManager.createWorkoutSession(userId, sessionData);
      await _databaseManager.logWorkoutSet(sessionId, {
        'exercise_id': exerciseId,
        'set_number': _currentSet,
        'target_reps': _targetReps,
        'target_weight': _targetWeight,
        'actual_reps': _actualReps,
        'form_success_percent': 85,
      });
      debugPrint('[FinishSet] ✅ Session $sessionId created from scratch (no sessionId/setId passed in)');
    }

    if (_databaseManager.isOnline && _databaseManager.firebaseEnabled) {
      try {
        if (authService.currentUser != null && authService.currentUser is String) {
          final firebaseUid = authService.currentUser as String;
          await _databaseManager.syncWorkoutsToFirebase(userId, firebaseUid);
          debugPrint('[FinishSet] ✅ Data synced to Firebase (Cloud)');
        }
      } catch (e) {
        debugPrint('[FinishSet] ⚠️ Firebase sync delayed: $e (will retry later)');
      }
    }

    return sessionId;
  }

  Future<void> _handleCompleteSet(BuildContext context) async {
    setState(() => _isCompleting = true);

    try {
      final sessionId = await _saveSetToDatabase(context);
      // This is the last set for this exercise attempt - stamp end_time now
      // so the workout-history/analysis screen can show a start->end range
      // and tell apart multiple sessions performed the same day.
      if (sessionId != null) {
        await _databaseManager.completeWorkoutSession(sessionId, {
          'end_time': DateTime.now().toIso8601String(),
        });
      }

      if (!mounted) return;
      setState(() => _isCompleting = false);

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('✅ Set completed and saved!'),
          duration: Duration(seconds: 2),
        ),
      );

      // Show post-workout stats (form success / muscle strain breakdown)
      // instead of dropping straight back to the menu - matches the
      // STATS / FORM SUCCESS / MUSCLE STRAIN wireframes.
      if (mounted) {
        Navigator.of(context).pushNamedAndRemoveUntil('/post-workout-stats', (route) => false);
      }
    } catch (e) {
      debugPrint('[FinishSet] ❌ Error: $e');
      if (!mounted) return;
      setState(() => _isCompleting = false);

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error: $e'),
          duration: const Duration(seconds: 3),
        ),
      );
    }
  }

  /// Saves this set's results, then hands control back to ActiveWorkoutScreen
  /// (which is still on the stack below this one) with a 'next_set' result so
  /// it can reset the live rep count for the next set. The session stays
  /// open (no end_time) since more sets are still coming.
  Future<void> _handleNextSet(BuildContext context) async {
    setState(() => _isCompleting = true);

    try {
      await _saveSetToDatabase(context);

      if (!mounted) return;
      setState(() => _isCompleting = false);

      Navigator.pop(context, 'next_set');
    } catch (e) {
      debugPrint('[FinishSet] ❌ Error: $e');
      if (!mounted) return;
      setState(() => _isCompleting = false);

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error: $e'),
          duration: const Duration(seconds: 3),
        ),
      );
    }
  }
}
