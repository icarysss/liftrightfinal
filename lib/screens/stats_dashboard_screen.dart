import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../services/workflow_manager.dart';
import '../services/accessibility_service.dart';
import '../theme/app_colors_enhanced.dart';

/// Stats & Post-Workout Analysis Screen - Node C (Flowchart)
/// 
/// Evaluates workout performance based on:
/// 1. Form success (from IMU analysis)
/// 2. Muscle strain (from EMG analysis)
/// 3. Performance metrics
/// 4. Generates corrective remarks and recommendations

class StatsDashboardScreen extends StatefulWidget {
  const StatsDashboardScreen({super.key});

  @override
  State<StatsDashboardScreen> createState() => _StatsDashboardScreenState();
}

class _StatsDashboardScreenState extends State<StatsDashboardScreen> {
  late WorkflowManager _workflowManager;
  late AccessibilityService _accessibilityService;

  late Map<String, dynamic> _sessionData;
  late Map<String, dynamic> _analysis;

  @override
  void initState() {
    super.initState();
    _workflowManager = Provider.of<WorkflowManager>(context, listen: false);
    _accessibilityService = Provider.of<AccessibilityService>(
      context,
      listen: false,
    );

    // Load session data from workflow
    final data = _workflowManager.getSessionData('sessionData') as Map<String, dynamic>?;
    _sessionData = data ?? {};

    // Perform analysis
    _analysis = _performPostWorkoutAnalysis();

    // Announce results
    _accessibilityService.speak(
      'Workout analysis complete. Reviewing your performance metrics.',
    );
  }

  /// Perform post-workout analysis (Node C - Evaluation Logic)
  Map<String, dynamic> _performPostWorkoutAnalysis() {
    final formSuccessRate = _calculateFormSuccessRate();
    final avgStrainLevel = _calculateAverageStrain();
    final maxStrainLevel = _calculateMaxStrain();

    // Condition: Check FORM SUCCESS?
    final formCheckPassed = formSuccessRate >= 75.0;

    String formRemarks = '';
    List<String> formSuggestions = [];

    if (formCheckPassed) {
      // YES: Check Success %
      formRemarks = 'Excellent form! Your technique is solid.';
      formSuggestions = _generateFormPositiveRemarks(formSuccessRate);
    } else {
      // NO: Output Corrective Remarks
      formRemarks = 'Your form needs improvement. Review the suggestions below.';
      formSuggestions = _generateFormCorrectiveRemarks(formSuccessRate);
    }

    // Condition: Check MUSCLE STRAIN?
    String strainRemarks = '';
    List<String> strainSuggestions = [];
    bool strainCheckPassed = avgStrainLevel < 60.0;

    if (!strainCheckPassed) {
      // YES: Check Strain Level > Safe Limit?
      if (maxStrainLevel > 80.0) {
        // YES: Output Corrective Remarks about strain
        strainRemarks = '⚠ High muscle strain detected. Consider reducing weight.';
        strainSuggestions = _generateStrainCorrectiveRemarks(maxStrainLevel);
      } else {
        // NO: Output Remarks
        strainRemarks = 'Moderate strain detected. Continue monitoring.';
        strainSuggestions = _generateStrainRemarks(avgStrainLevel);
      }
    }
    // If NO on first strain check, route directly to Node D (no output)

    return {
      'formSuccessRate': formSuccessRate,
      'formCheckPassed': formCheckPassed,
      'formRemarks': formRemarks,
      'formSuggestions': formSuggestions,
      'avgStrainLevel': avgStrainLevel,
      'maxStrainLevel': maxStrainLevel,
      'strainCheckPassed': strainCheckPassed,
      'strainRemarks': strainRemarks,
      'strainSuggestions': strainSuggestions,
      'recommendation': _generateOverallRecommendation(
        formSuccessRate,
        avgStrainLevel,
        maxStrainLevel,
      ),
    };
  }

  /// Calculate form success rate from session data
  double _calculateFormSuccessRate() {
    if (!_sessionData.containsKey('setData')) return 0.0;

    final setData = _sessionData['setData'] as List<dynamic>;
    if (setData.isEmpty) return 0.0;

    double totalConfidence = 0;
    for (final set in setData) {
      totalConfidence += (set['formConfidence'] as double?) ?? 0.0;
    }

    return (totalConfidence / setData.length).clamp(0, 100);
  }

  /// Calculate average strain level
  double _calculateAverageStrain() {
    if (!_sessionData.containsKey('setData')) return 0.0;

    final setData = _sessionData['setData'] as List<dynamic>;
    if (setData.isEmpty) return 0.0;

    double totalStrain = 0;
    for (final set in setData) {
      totalStrain += (set['avgStrain'] as double?) ?? 0.0;
    }

    return (totalStrain / setData.length).clamp(0, 100);
  }

  /// Calculate max strain level
  double _calculateMaxStrain() {
    if (!_sessionData.containsKey('avgStrain')) return 0.0;
    return (_sessionData['avgStrain'] as double?) ?? 0.0;
  }

  /// Generate positive form remarks
  List<String> _generateFormPositiveRemarks(double successRate) {
    return [
      '✓ Maintain this excellent form in future workouts',
      '✓ Your movement pattern is consistent and controlled',
      '✓ Great job executing proper technique (${successRate.toStringAsFixed(0)}% success)',
      '✓ Continue this level of discipline for continued progress',
    ];
  }

  /// Generate corrective form remarks
  List<String> _generateFormCorrectiveRemarks(double successRate) {
    return [
      '⚠ Form accuracy: ${successRate.toStringAsFixed(0)}% - Below optimal',
      '→ Focus on slow, controlled movements',
      '→ Record yourself to check form between sets',
      '→ Reduce weight if form suffers due to fatigue',
      '→ Watch instructional videos for proper technique',
    ];
  }

  /// Generate strain remarks
  List<String> _generateStrainRemarks(double strainLevel) {
    return [
      'Muscle strain level: ${strainLevel.toStringAsFixed(0)}%',
      '→ Adequate recovery between sets is important',
      '→ Stay hydrated throughout your workout',
      '→ Consider foam rolling after exercise',
    ];
  }

  /// Generate corrective strain remarks
  List<String> _generateStrainCorrectiveRemarks(double maxStrain) {
    return [
      '⚠ High muscle strain detected: ${maxStrain.toStringAsFixed(0)}%',
      '→ Consider reducing weight by 10-15%',
      '→ Increase rest time between sets',
      '→ Focus on proper form to reduce unnecessary strain',
      '→ If pain occurs, stop immediately and rest',
    ];
  }

  /// Generate overall recommendation
  String _generateOverallRecommendation(
    double formRate,
    double avgStrain,
    double maxStrain,
  ) {
    if (formRate >= 85 && maxStrain < 70) {
      return '🌟 Excellent workout! Maintain this intensity and form.';
    } else if (formRate >= 75 && maxStrain < 80) {
      return '✓ Good workout! Minor adjustments to form will improve results.';
    } else if (formRate >= 65 || maxStrain > 85) {
      return '⚠ Moderate workout. Focus on form improvement and strain reduction.';
    } else {
      return '→ Focus on fundamentals. Work with lighter weight for now.';
    }
  }

  /// Handle "Perform Exercise Again" choice
  void _repeatExercise() {
    _accessibilityService.speak('Going back to exercise selection.');
    _workflowManager.repeatExerciseFromStats();
  }

  /// Handle exit to main dashboard
  void _exitToMainDashboard() {
    _accessibilityService.speak('Returning to main dashboard.');
    _workflowManager.exitFromStats();
  }

  @override
  Widget build(BuildContext context) {
    final isDarkMode = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDarkMode
        ? const Color(0xFF121212)
        : AppColorsEnhanced.offWhite;

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        title: const Text('Workout Analysis'),
        elevation: 0,
        backgroundColor: isDarkMode
            ? const Color(0xFF1E1E1E)
            : AppColorsEnhanced.primaryRed,
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Overall Recommendation
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppColorsEnhanced.primaryRed.withAlpha(25),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: AppColorsEnhanced.primaryRed,
                    width: 2,
                  ),
                ),
                child: Text(
                  _analysis['recommendation'] as String,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              const SizedBox(height: 24),

              // Form Analysis Section
              _buildAnalysisSection(
                context: context,
                title: 'Form Analysis',
                icon: Icons.check_circle,
                successRate: _analysis['formSuccessRate'] as double,
                remarks: _analysis['formRemarks'] as String,
                suggestions: _analysis['formSuggestions'] as List<String>,
                isDarkMode: isDarkMode,
              ),
              const SizedBox(height: 20),

              // Strain Analysis Section
              if (!(_analysis['strainCheckPassed'] as bool))
                Column(
                  children: [
                    _buildAnalysisSection(
                      context: context,
                      title: 'Muscle Strain Analysis',
                      icon: Icons.warning,
                      successRate: 100 - (_analysis['avgStrainLevel'] as double),
                      remarks: _analysis['strainRemarks'] as String,
                      suggestions: _analysis['strainSuggestions'] as List<String>,
                      isDarkMode: isDarkMode,
                    ),
                    const SizedBox(height: 20),
                  ],
                ),

              // Session Summary
              _buildSessionSummary(isDarkMode),
              const SizedBox(height: 30),

              // Decision: Would you like to perform Exercise again?
              Text(
                'Would you like to perform Exercise again?',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 12),

              Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: _repeatExercise,
                      icon: const Icon(Icons.refresh),
                      label: const Text('Yes, Again'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColorsEnhanced.primaryRed,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: _exitToMainDashboard,
                      icon: const Icon(Icons.home),
                      label: const Text('No, Dashboard'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.grey,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Build analysis section widget
  Widget _buildAnalysisSection({
    required BuildContext context,
    required String title,
    required IconData icon,
    required double successRate,
    required String remarks,
    required List<String> suggestions,
    required bool isDarkMode,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: isDarkMode
            ? const Color(0xFF2A2A2A)
            : Colors.grey[50],
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isDarkMode
              ? Colors.grey[700]!
              : Colors.grey[300]!,
        ),
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: AppColorsEnhanced.primaryRed, size: 24),
              const SizedBox(width: 12),
              Text(
                title,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Success Rate Bar
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(
              value: successRate / 100,
              minHeight: 20,
              backgroundColor: Colors.grey[300],
              valueColor: AlwaysStoppedAnimation<Color>(
                successRate >= 75
                    ? Colors.green
                    : successRate >= 50
                    ? Colors.orange
                    : Colors.red,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            '${successRate.toStringAsFixed(0)}%',
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 16),

          // Remarks
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: isDarkMode
                  ? const Color(0xFF3A3A3A)
                  : Colors.grey[200],
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(remarks),
          ),
          const SizedBox(height: 16),

          // Suggestions
          Text(
            'Suggestions:',
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 8),
          ...suggestions.map(
            (suggestion) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Text('• $suggestion'),
            ),
          ),
        ],
      ),
    );
  }

  /// Build session summary widget
  Widget _buildSessionSummary(bool isDarkMode) {
    final repsCompleted = _sessionData.containsKey('totalReps')
        ? _sessionData['totalReps']
        : 0;
    final targetReps = _sessionData.containsKey('totalTargetReps')
        ? _sessionData['totalTargetReps']
        : 0;
    final weight = _sessionData['weight'] ?? 0.0;

    return Container(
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
          Text(
            'Session Summary',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Reps Completed:'),
                  Text(
                    '$repsCompleted / $targetReps',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ],
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Weight:'),
                  Text(
                    '$weight lbs',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}
