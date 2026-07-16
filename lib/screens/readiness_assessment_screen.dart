import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../services/workflow_manager.dart';
import '../services/readiness_assessment_service.dart';
import '../services/accessibility_service.dart';
import '../theme/app_colors_enhanced.dart';

/// Readiness Assessment Screen - Node E (Flowchart)
///
/// Analyzes user readiness to perform exercise:
/// 1. Request target reps input
/// 2. Run readiness algorithm
/// 3. Display readiness score
/// 4. Decision: Score > Threshold?
///    - No: Advise rest, return to dashboard
///    - Yes: Generate workout params, go to workout execution

/// Three-level fatigue/strain caution shown beneath the readiness score once
/// it drops under 50% - see [_resolveCautionLevel] for the exact bands.
/// [level3] is the only one that blocks starting the exercise outright
/// (rather than just warning), since a sub-30% score is treated as an
/// injury-risk threshold, not just a "go easier" suggestion.
enum _FatigueCautionLevel { level1, level2, level3 }

/// Maps a 0-100 readinessScore to a caution level, or null if no caution is
/// warranted (score >= 50). Bands: 40-49 -> level1 (minor), 30-39 -> level2
/// (moderate), 0-29 -> level3 (critical/blocking).
_FatigueCautionLevel? _resolveCautionLevel(double readinessScore) {
  if (readinessScore >= 50) return null;
  if (readinessScore >= 40) return _FatigueCautionLevel.level1;
  if (readinessScore >= 30) return _FatigueCautionLevel.level2;
  return _FatigueCautionLevel.level3;
}

class ReadinessAssessmentScreen extends StatefulWidget {
  const ReadinessAssessmentScreen({super.key});

  @override
  State<ReadinessAssessmentScreen> createState() =>
      _ReadinessAssessmentScreenState();
}

class _ReadinessAssessmentScreenState extends State<ReadinessAssessmentScreen> {
  late WorkflowManager _workflowManager;
  late ReadinessAssessmentService _readinessAssessmentService;
  late AccessibilityService _accessibilityService;

  final _targetRepsController = TextEditingController();
  final _exerciseNameController = TextEditingController();

  bool _isAnalyzing = false;
  Map<String, dynamic>? _readinessResult;

  @override
  void initState() {
    super.initState();
    _workflowManager = Provider.of<WorkflowManager>(context, listen: false);
    _readinessAssessmentService = Provider.of<ReadinessAssessmentService>(
      context,
      listen: false,
    );
    _accessibilityService = Provider.of<AccessibilityService>(
      context,
      listen: false,
    );

    _accessibilityService.speak(
      'Enter your exercise name and target reps for readiness assessment.',
    );
  }

  /// Analyze readiness
  Future<void> _analyzeReadiness() async {
    if (_targetRepsController.text.isEmpty ||
        _exerciseNameController.text.isEmpty) {
      _accessibilityService.speak('Please enter both exercise name and target reps.');
      return;
    }

    setState(() {
      _isAnalyzing = true;
    });

    _accessibilityService.speak('Analyzing your readiness. Please wait.');

    try {
      // Get user ID from auth service (simplified - would get from actual auth)
      const userId = 'current_user';

      // Run readiness analysis (Node E - Analyze Readiness Algorithm)
      final result = await _readinessAssessmentService.analyzeReadiness(
        userId: userId,
        exerciseName: _exerciseNameController.text,
        targetReps: int.parse(_targetRepsController.text),
      );

      setState(() {
        _readinessResult = result;
        _isAnalyzing = false;
      });

      // Condition: Score > Threshold?
      final shouldRest = result['shouldRest'] as bool;

      if (shouldRest) {
        // NO: System Advises Rest
        _handleReadinessFailed(result);
      } else {
        // YES: Proceed to workout
        _handleReadinessPassed(result);
      }
    } catch (e) {
      setState(() {
        _isAnalyzing = false;
      });
      _accessibilityService.speak('Error analyzing readiness. Please try again.');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error: $e')),
      );
    }
  }

  /// Handle readiness check failure
  void _handleReadinessFailed(Map<String, dynamic> result) {
    _accessibilityService.speak(
      'System advises rest. ${result['recommendation']}',
    );

    // Log rest day in database
    _readinessAssessmentService.logRestDay(
      userId: 'current_user',
      reason: 'System readiness check recommended rest',
      readinessData: result,
    );

    // Route to Node D (Main Dashboard)
    _showRestAdviceDialog(result);
  }

  /// Handle readiness check success
  void _handleReadinessPassed(Map<String, dynamic> result) {
    _accessibilityService.speak(
      'Great! You are ready to exercise. Starting workout.',
    );

    // Generate workout parameters
    final workoutParams = {
      'exerciseName': _exerciseNameController.text,
      'targetReps': int.parse(_targetRepsController.text),
      'sets': 3, // Default sets
      'weight': 20.0, // Default weight - would come from user input
      'readinessScore': result['readinessScore'],
    };

    // Route to Node B (Workout Execution)
    _workflowManager.passReadinessCheck(workoutParams);
  }

  /// Show rest advice dialog
  void _showRestAdviceDialog(Map<String, dynamic> result) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: const Text('Rest Recommended'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              result['recommendation'] as String,
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 16),
            Text(
              'Readiness Score: ${(result['readinessScore'] as double).toStringAsFixed(0)}/100',
            ),
            Text(
              'Recovery Hours Needed: ${result['recoveryHoursNeeded']}',
            ),
            Text(
              'Fatigure Level: ${(result['fatigueLevel'] as double).toStringAsFixed(0)}%',
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(context);
              _workflowManager.failReadinessCheck(result);
            },
            child: const Text('OK, Return to Dashboard'),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _targetRepsController.dispose();
    _exerciseNameController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDarkMode = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDarkMode
        ? const Color(0xFF121212)
        : AppColorsEnhanced.offWhite;

    if (_isAnalyzing) {
      return Scaffold(
        backgroundColor: bgColor,
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: const [
              CircularProgressIndicator(),
              SizedBox(height: 20),
              Text('Analyzing readiness...'),
            ],
          ),
        ),
      );
    }

    if (_readinessResult != null) {
      return _buildReadinessResultScreen();
    }

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        title: const Text('Readiness Assessment'),
        elevation: 0,
        backgroundColor: isDarkMode
            ? const Color(0xFF1E1E1E)
            : AppColorsEnhanced.primaryRed,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () {
            _workflowManager.returnToMainDashboard();
          },
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Readiness Assessment',
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                'Let\'s check if you\'re ready for today\'s workout.',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: isDarkMode ? Colors.grey[400] : Colors.grey[600],
                ),
              ),
              const SizedBox(height: 30),

              // Exercise Name Input
              Text(
                'INPUT: Exercise Name',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _exerciseNameController,
                decoration: InputDecoration(
                  hintText: 'e.g., Bench Press, Squats',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                  filled: true,
                  fillColor: isDarkMode
                      ? const Color(0xFF2A2A2A)
                      : Colors.grey[100],
                ),
              ),
              const SizedBox(height: 24),

              // Target Reps Input
              Text(
                'INPUT: Target Reps',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _targetRepsController,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  hintText: 'Enter number of reps',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                  filled: true,
                  fillColor: isDarkMode
                      ? const Color(0xFF2A2A2A)
                      : Colors.grey[100],
                ),
              ),
              const SizedBox(height: 30),

              // Analyze Button
              SizedBox(
                width: double.infinity,
                height: 50,
                child: ElevatedButton.icon(
                  onPressed: _analyzeReadiness,
                  icon: const Icon(Icons.assessment),
                  label: const Text('Analyze Readiness'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColorsEnhanced.primaryRed,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),

              // Cancel Button
              SizedBox(
                width: double.infinity,
                height: 50,
                child: OutlinedButton(
                  onPressed: () {
                    _workflowManager.returnToMainDashboard();
                  },
                  style: OutlinedButton.styleFrom(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  child: const Text('Cancel'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Build readiness result screen
  Widget _buildReadinessResultScreen() {
    final isDarkMode = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDarkMode
        ? const Color(0xFF121212)
        : AppColorsEnhanced.offWhite;

    final readinessScore = _readinessResult!['readinessScore'] as double;
    final shouldRest = _readinessResult!['shouldRest'] as bool;
    final cautionLevel = _resolveCautionLevel(readinessScore);
    // Level 3 always blocks starting the exercise, regardless of what the
    // backend's own shouldRest flag says - this is the "crucial" safety
    // requirement, enforced defensively in the UI rather than trusting a
    // single upstream signal.
    final blockStartForSafety = cautionLevel == _FatigueCautionLevel.level3;
    final canStartWorkout = !shouldRest && !blockStartForSafety;

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        title: const Text('Readiness Result'),
        elevation: 0,
        backgroundColor: isDarkMode
            ? const Color(0xFF1E1E1E)
            : AppColorsEnhanced.primaryRed,
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            children: [
              // Result Card
              Container(
                decoration: BoxDecoration(
                  color: shouldRest
                      ? Colors.red.withAlpha(25)
                      : Colors.green.withAlpha(25),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: shouldRest ? Colors.red : Colors.green,
                    width: 2,
                  ),
                ),
                padding: const EdgeInsets.all(24),
                child: Column(
                  children: [
                    Icon(
                      shouldRest ? Icons.warning : Icons.check_circle,
                      size: 64,
                      color: shouldRest ? Colors.red : Colors.green,
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'OUTPUT: Display Readiness Score',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Colors.grey,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '${readinessScore.toStringAsFixed(0)}/100',
                      style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: shouldRest ? Colors.red : Colors.green,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      _readinessResult!['recommendation'] as String,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ],
                ),
              ),

              // Fatigue/strain caution note - lower-middle of the page,
              // directly under the main score display. Hidden entirely
              // when cautionLevel is null (score >= 50%).
              if (cautionLevel != null) ...[
                const SizedBox(height: 16),
                _buildFatigueCautionNote(cautionLevel),
              ],

              const SizedBox(height: 30),

              // Details
              Container(
                decoration: BoxDecoration(
                  color: isDarkMode
                      ? const Color(0xFF2A2A2A)
                      : Colors.grey[50],
                  borderRadius: BorderRadius.circular(12),
                ),
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildDetailRow(
                      'Readiness Score',
                      '${readinessScore.toStringAsFixed(0)}/100',
                    ),
                    const SizedBox(height: 12),
                    _buildDetailRow(
                      'Fatigue Level',
                      '${(_readinessResult!['fatigueLevel'] as double).toStringAsFixed(0)}%',
                    ),
                    const SizedBox(height: 12),
                    _buildDetailRow(
                      'Recovery Hours Needed',
                      '${_readinessResult!['recoveryHoursNeeded']} hours',
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 30),

              // Action Buttons - canStartWorkout folds in both the
              // backend's shouldRest flag and the Level 3 safety block, so
              // a critical caution can never be bypassed by starting anyway.
              if (canStartWorkout)
                SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: ElevatedButton.icon(
                    onPressed: () {
                      final workoutParams = {
                        'exerciseName': _exerciseNameController.text,
                        'targetReps': int.parse(_targetRepsController.text),
                        'sets': 3,
                        'weight': 20.0,
                        'readinessScore': _readinessResult!['readinessScore'],
                      };
                      _workflowManager.passReadinessCheck(workoutParams);
                    },
                    icon: const Icon(Icons.play_arrow),
                    label: const Text('Start Workout'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.green,
                    ),
                  ),
                )
              else
                SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: ElevatedButton.icon(
                    onPressed: () {
                      _workflowManager.failReadinessCheck(_readinessResult!);
                    },
                    icon: const Icon(Icons.home),
                    label: const Text('Back to Dashboard'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColorsEnhanced.primaryRed,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// Conditionally-styled caution note for [cautionLevel] - yellow/minor,
  /// orange/moderate, or red/critical. Centered and width-constrained so it
  /// stays readable and doesn't stretch oddly on wide screens, without
  /// touching the layout of the score card above or the details/buttons
  /// below it.
  Widget _buildFatigueCautionNote(_FatigueCautionLevel cautionLevel) {
    final (Color color, Color background, IconData icon, String title, String message) =
        switch (cautionLevel) {
      _FatigueCautionLevel.level1 => (
          const Color(0xFFB45309), // amber-800, readable on a light yellow fill
          AppColorsEnhanced.warningYellow.withAlpha(60),
          Icons.info_outline,
          'Minor Fatigue Caution',
          'Consider lowering weight or volume for this set.',
        ),
      _FatigueCautionLevel.level2 => (
          AppColorsEnhanced.accentOrange,
          AppColorsEnhanced.accentOrange.withAlpha(35),
          Icons.warning_amber_rounded,
          'Moderate Fatigue Alert',
          'Recommended: switch to active recovery or very light form-work only.',
        ),
      _FatigueCautionLevel.level3 => (
          AppColorsEnhanced.errorRed,
          AppColorsEnhanced.errorRed.withAlpha(35),
          Icons.dangerous_outlined,
          'Critical Fatigue - Exercise Blocked',
          'Strain is too high to safely continue. Starting this exercise has '
              'been disabled to prevent injury - please rest before retrying.',
        ),
    };

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: color, width: 1.5),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: color, size: 22),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(fontWeight: FontWeight.bold, color: color, fontSize: 14),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      message,
                      style: TextStyle(color: color.withAlpha(230), fontSize: 13, height: 1.3),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDetailRow(String label, String value) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label),
        Text(
          value,
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
      ],
    );
  }
}
