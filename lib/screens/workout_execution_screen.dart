import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../services/workflow_manager.dart';
import '../services/sensor_analysis_service.dart';
import '../services/accessibility_service.dart';

import '../theme/app_colors_enhanced.dart';

/// Workout Execution Screen - Node B (Flowchart)
/// 
/// Implements the active workout loop:
/// 1. Hardware Calibration
/// 2. Listen for IMU & EMG data
/// 3. Form correctness analysis
/// 4. High strain detection
/// 5. Set completion tracking
/// 6. Rest timer management

class WorkoutExecutionScreen extends StatefulWidget {
  const WorkoutExecutionScreen({super.key});

  @override
  State<WorkoutExecutionScreen> createState() => _WorkoutExecutionScreenState();
}

class _WorkoutExecutionScreenState extends State<WorkoutExecutionScreen> {
  late WorkflowManager _workflowManager;
  late SensorAnalysisService _sensorAnalysisService;
  late AccessibilityService _accessibilityService;

  // Workout state
  int _currentSet = 1;
  int _currentReps = 0;
  int _targetSets = 3;
  int _targetReps = 10;
  double _targetWeight = 20.0;

  bool _isCalibrated = false;
  bool _isWorkoutActive = false;
  bool _formCorrect = true;
  bool _highStrainDetected = false;
  double _formConfidence = 0.0;
  double _currentStrainLevel = 0.0;
  List<double> _strainByChannel = [];

  String _workoutStatus = 'Initializing...';
  int _restTimeRemaining = 0;
  Timer? _restTimer;

  final List<Map<String, dynamic>> _sessionData = [];

  @override
  void initState() {
    super.initState();
    _workflowManager = Provider.of<WorkflowManager>(context, listen: false);
    _sensorAnalysisService = Provider.of<SensorAnalysisService>(
      context,
      listen: false,
    );
    _accessibilityService = Provider.of<AccessibilityService>(
      context,
      listen: false,
    );

    _loadWorkoutParams();
    _startHardwareCalibration();
    _setupSensorListeners();
  }

  /// Load workout parameters from workflow session
  void _loadWorkoutParams() {
    final params = _workflowManager.getSessionData('workoutParams');
    if (params != null) {
      setState(() {
        _targetSets = params['sets'] ?? 3;
        _targetReps = params['reps'] ?? 10;
        _targetWeight = (params['weight'] ?? 20.0).toDouble();
      });
    }
  }

  /// Initialize hardware calibration (Node B - Hardware Calibration)
  Future<void> _startHardwareCalibration() async {
    _accessibilityService.speak(
      'Starting hardware calibration. Please keep your arm still.',
    );

    setState(() {
      _workoutStatus = 'Calibrating sensors...';
    });

    // Calibration loop: Condition - Sensors Aligned?
    int calibrationAttempts = 0;
    while (!_isCalibrated && calibrationAttempts < 5) {
      calibrationAttempts++;
      debugPrint('[WorkoutExecution] Calibration attempt $calibrationAttempts');

      final calibrationSuccess = await _sensorAnalysisService.initializeCalibration();

      if (calibrationSuccess) {
        _isCalibrated = true;
        _accessibilityService.speak('✓ Sensors aligned. Ready to begin workout.');
        setState(() {
          _workoutStatus = 'Calibrated - Starting workout';
        });
        
        // YES path: Trigger Commence Set
        await _commenceSet();
      } else {
        // NO path: Loop back to Hardware Calibration
        if (calibrationAttempts < 5) {
          _accessibilityService.speak(
            'Sensors not aligned. Attempt ${calibrationAttempts + 1}. Please adjust position.',
          );
          setState(() {
            _workoutStatus = 'Recalibrating... Attempt ${calibrationAttempts + 1}/5';
          });
          await Future.delayed(const Duration(seconds: 2));
        }
      }
    }

    if (!_isCalibrated) {
      _accessibilityService.speak('Calibration failed. Returning to dashboard.');
      _workflowManager.returnToMainDashboard();
    }
  }

  /// Setup listeners for sensor analysis callbacks
  void _setupSensorListeners() {
    // Listen for form analysis
    _sensorAnalysisService.addFormListener((isCorrect, confidence) {
      setState(() {
        _formCorrect = isCorrect;
        _formConfidence = confidence;
      });

      // Condition: Form Correct?
      if (!isCorrect) {
        // NO: Output Haptic Visual Warning
        _showFormWarning(confidence);
      }
    });

    // Listen for strain analysis
    _sensorAnalysisService.addStrainListener((strainLevel, channelValues) {
      setState(() {
        _currentStrainLevel = strainLevel;
        _strainByChannel = channelValues;
      });

      // Condition: High Strain Detected?
      if (strainLevel > SensorAnalysisService.highStrainThreshold) {
        // YES: Auto Stop Set to Prevent Injury
        _triggerAutoStopSet();
      }
    });
  }

  /// Commence a set (Node B - Active Set Loop)
  Future<void> _commenceSet() async {
    _accessibilityService.speak(
      'Set $_currentSet. Get ready. Listen for sensor data.',
    );

    setState(() {
      _isWorkoutActive = true;
      _currentReps = 0;
      _workoutStatus = 'Set $_currentSet - Active';
    });

    // Active Set Loop: Listen for Raw IMU & EMG Data
    // Continue listening until one of the exit conditions is met
  }

  /// Show form warning (visual + haptic)
  void _showFormWarning(double confidence) {
    _accessibilityService.speak(
      'Warning: Form incorrect. Confidence: ${confidence.toStringAsFixed(0)}%. Adjust position.',
    );

    // Visual warning
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('⚠ Form Incorrect (${confidence.toStringAsFixed(0)}%)'),
        backgroundColor: Colors.orange,
        duration: const Duration(seconds: 2),
      ),
    );

    // TODO: Trigger haptic feedback via hardware
  }

  /// Auto-stop set to prevent injury
  Future<void> _triggerAutoStopSet() async {
    _accessibilityService.speak(
      'Warning: High muscle strain detected. Auto-stopping set to prevent injury.',
    );

    setState(() {
      _highStrainDetected = true;
      _isWorkoutActive = false;
    });

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('🛑 Auto-stop: High strain detected'),
        backgroundColor: Colors.red,
        duration: Duration(seconds: 3),
      ),
    );

    // Go to Finish Current Set
    await _finishCurrentSet();
  }

  /// Record a completed rep
  void _recordRep() {
    setState(() {
      _currentReps++;
    });

    _accessibilityService.speak('Rep $_currentReps completed.');

    // Condition: Target Reps Reached?
    if (_currentReps >= _targetReps) {
      // YES: Go to Finish Current Set
      _finishCurrentSet();
    }
    // NO: Loop back to listen for Raw IMU & EMG Data (continues in active loop)
  }

  /// Finish current set
  Future<void> _finishCurrentSet() async {
    _isWorkoutActive = false;
    _sensorAnalysisService.resetBuffers();

    // Store set data
    _sessionData.add({
      'set': _currentSet,
      'repsCompleted': _currentReps,
      'repsTarget': _targetReps,
      'weight': _targetWeight,
      'formCorrect': _formCorrect,
      'formConfidence': _formConfidence,
      'avgStrain': _currentStrainLevel,
      'strainByChannel': _strainByChannel,
      'highStrainDetected': _highStrainDetected,
      'timestamp': DateTime.now(),
    });

    _accessibilityService.speak(
      'Set $_currentSet complete. $_currentReps reps completed.',
    );

    // Condition: Target Sets Reached?
    if (_currentSet >= _targetSets) {
      // YES: End Exercise Session and route to Node C
      await _endExerciseSession();
    } else {
      // NO: Initiate Rest Timer
      await _initiateRestTimer();
      // Loop back to Commence Set
      _currentSet++;
      _highStrainDetected = false;
      await _commenceSet();
    }
  }

  /// Initiate rest timer between sets
  Future<void> _initiateRestTimer() async {
    const restSeconds = 60; // 1 minute rest between sets

    _restTimer?.cancel();

    setState(() {
      _restTimeRemaining = restSeconds;
      _workoutStatus = 'Rest Timer: ${_restTimeRemaining}s';
    });

    _accessibilityService.speak('Rest time: $restSeconds seconds.');

    _restTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      setState(() {
        _restTimeRemaining--;
        _workoutStatus = 'Rest Timer: ${_restTimeRemaining}s';
      });

      if (_restTimeRemaining <= 0) {
        timer.cancel();
        _accessibilityService.speak('Rest time complete. Get ready for next set.');
      }
    });

    // Wait for rest timer to complete
    await Future.delayed(Duration(seconds: restSeconds));
  }

  /// End exercise session (Node B -> Node C)
  Future<void> _endExerciseSession() async {
    _restTimer?.cancel();
    _isWorkoutActive = false;

    _accessibilityService.speak(
      'Workout complete. All $_targetSets sets finished. Proceeding to analysis.',
    );

    // Compile session data
    final compiledData = {
      'exerciseName': 'Weight Training',
      'totalSets': _currentSet,
      'targetSets': _targetSets,
      'totalReps': _sessionData.fold<int>(
        0,
        (sum, set) => sum + (set['repsCompleted'] as int),
      ),
      'totalTargetReps': _targetSets * _targetReps,
      'weight': _targetWeight,
      'duration': DateTime.now().difference(
        _workflowManager.getSessionData('workoutStartTime') as DateTime,
      ),
      'setData': _sessionData,
      'avgFormCorrect': _calculateAverageFormCorrect(),
      'avgStrain': _calculateAverageStrain(),
      'maxStrain': _calculateMaxStrain(),
      'timestamp': DateTime.now(),
    };

    // Route to Node C: Stats Analysis
    _workflowManager.completeWorkoutExecution(compiledData);
  }

  double _calculateAverageFormCorrect() {
    if (_sessionData.isEmpty) return 0.0;
    double total = 0;
    for (final set in _sessionData) {
      total += (set['formConfidence'] as double?) ?? 0.0;
    }
    return total / _sessionData.length;
  }

  double _calculateAverageStrain() {
    if (_sessionData.isEmpty) return 0.0;
    double total = 0;
    for (final set in _sessionData) {
      total += (set['avgStrain'] as double?) ?? 0.0;
    }
    return total / _sessionData.length;
  }

  double _calculateMaxStrain() {
    if (_sessionData.isEmpty) return 0.0;
    double max = 0;
    for (final set in _sessionData) {
      final strain = (set['avgStrain'] as double?) ?? 0.0;
      if (strain > max) max = strain;
    }
    return max;
  }

  @override
  void dispose() {
    _restTimer?.cancel();
    _sensorAnalysisService.removeFormListener(_setupSensorListeners as void Function(bool, double));
    _sensorAnalysisService.removeStrainListener(_setupSensorListeners as void Function(double, List<double>));
    super.dispose();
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
        title: const Text('Workout Execution'),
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
              // Workout Status
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: isDarkMode
                      ? const Color(0xFF2A2A2A)
                      : Colors.blue[50],
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: AppColorsEnhanced.primaryRed.withAlpha(50),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Workout Status',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(_workoutStatus),
                    const SizedBox(height: 8),
                    Text('Set $_currentSet / $_targetSets'),
                    Text('Reps $_currentReps / $_targetReps'),
                  ],
                ),
              ),
              const SizedBox(height: 20),

              // Sensor Status
              if (_isCalibrated)
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: isDarkMode
                        ? const Color(0xFF2A2A2A)
                        : Colors.green[50],
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Sensor Data',
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('Form Status:'),
                              Text(
                                _formCorrect ? '✓ Correct' : '✗ Incorrect',
                                style: TextStyle(
                                  color: _formCorrect ? Colors.green : Colors.orange,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('Confidence:'),
                              Text(
                                '${_formConfidence.toStringAsFixed(0)}%',
                                style: const TextStyle(fontWeight: FontWeight.bold),
                              ),
                            ],
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('Muscle Strain:'),
                              Text(
                                '${_currentStrainLevel.toStringAsFixed(0)}%',
                                style: TextStyle(
                                  color: _currentStrainLevel > 85
                                      ? Colors.red
                                      : Colors.orange,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 20),

              // Action Buttons
              if (_isWorkoutActive)
                Column(
                  children: [
                    SizedBox(
                      width: double.infinity,
                      height: 50,
                      child: ElevatedButton.icon(
                        onPressed: _recordRep,
                        icon: const Icon(Icons.check_circle),
                        label: const Text('Record Rep'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColorsEnhanced.primaryRed,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      height: 50,
                      child: ElevatedButton.icon(
                        onPressed: _finishCurrentSet,
                        icon: const Icon(Icons.stop_circle),
                        label: const Text('Finish Set'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.orange,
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
}
