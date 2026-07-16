import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../theme/app_colors_enhanced.dart';
import '../services/exercise_selection_service.dart';
import '../services/emg_rep_detector.dart';
import '../services/exercise_rep_thresholds.dart';
import '../services/mvc_calibration_tracker.dart';
import '../services/pre_fatigue_assessment_service.dart';
import '../services/auth_service.dart';
import '../database/database_manager.dart';
import '../hardware/ble/ble_constants.dart';
import '../hardware/ble/ble_service.dart';
import '../widgets/device_connection_card.dart';
import '../widgets/mvc_hold_indicator.dart';
import '../widgets/live_tracking_feed.dart';

enum _ScreenPhase { deviceGate, imuCalibration, mvcInstructions, mvcHold, baselineInstructions, baselineReps, results }

/// Sub-steps within _ScreenPhase.imuCalibration - the firmware's hinge-axis
/// calibration needs the user to actually bend the joint, not just hold it
/// straight, so this is a multi-step prompt rather than a single button.
/// holdStraight is just a "get ready" lead-in before the write is sent - the
/// firmware's own settle phase (mirrored here by capturingZero) is what
/// actually gates the straight-zero capture, not this countdown.
enum _CalStep { instructions, holdStraight, capturingZero, flexing }

class PreFatigueValidationReadinessScreen extends StatefulWidget {
  const PreFatigueValidationReadinessScreen({super.key});

  @override
  State<PreFatigueValidationReadinessScreen> createState() =>
      _PreFatigueValidationReadinessScreenState();
}

class _PreFatigueValidationReadinessScreenState extends State<PreFatigueValidationReadinessScreen> {
  // Below this peak EMG envelope during the MVC hold, the reading is too low
  // to be a real maximal contraction (sensor placement issue, etc.) - still
  // allowed to proceed, but flagged with a warning.
  static const double _minPlausibleMvcEnvelope = 5.0;

  late BleSensorService _bleSensorService;
  late _ScreenPhase _phase;

  late RepThresholds _thresholds;
  // Two trackers, one per sensor unit, so the MVC hold calibrates both the
  // left (master) and right (slave) sides at once instead of only ever
  // reading the master channel and leaving the slave's MVC unregistered.
  final MvcCalibrationTracker _mvcTrackerLeft = MvcCalibrationTracker(emgField: 'master_emg_envelope');
  final MvcCalibrationTracker _mvcTrackerRight = MvcCalibrationTracker(emgField: 'slave_emg_envelope');
  // EMG-driven: onset/offset hysteresis on the EMG envelope is the reliable
  // signal in this system, so this owns the rep count, the per-rep sample
  // segmentation used for fatigue averaging, and "baseline set complete"
  // gating - see EmgRepDetector's doc comment for why peak-picking doesn't
  // work and a Schmitt-trigger does. Two detectors, one per sensor unit -
  // same reasoning as the dual MVC trackers above: reading only the master
  // channel left the slave/other arm's reps never counted at all.
  EmgRepDetector? _emgDetectorLeft;
  EmgRepDetector? _emgDetectorRight;
  StreamSubscription<Map<String, dynamic>>? _sampleSub;

  _CalStep _calStep = _CalStep.instructions;
  Timer? _calTimer;
  int _calSecondsLeft = 0;
  // Just a "get ready" lead-in before the calibrate write is sent - has no
  // firmware meaning, unlike the two constants below.
  static const int _calHoldStraightSeconds = 2;
  // BEST-EFFORT mirror of the firmware's settle phase - see
  // BleConstants.settleFallbackMs's doc comment for why this can't be exact.
  static const int _calCapturingZeroSeconds = BleConstants.settleFallbackMs ~/ 1000;
  // FIRM - matches the firmware's HINGE_CAL_MS (BleConstants.bendWindowMs).
  // The bend window only starts once the firmware's settle phase completes
  // (see capturingZero above), not from when the calibrate write was sent.
  static const int _calFlexSeconds = BleConstants.bendWindowMs ~/ 1000;

  static const int _minBaselineReps = 5;
  static const int _maxBaselineReps = 10;
  int _baselineRepCount = _minBaselineReps;
  // Both feed the readiness/fatigue math in _finishBaseline: each side's MVC
  // is paired with that side's baseline rep averages into its own
  // PreFatigueAssessmentResult, and the two results are averaged into the
  // final readinessScore - see _finishBaseline for the combining logic.
  double _mvcReference = 0.0;
  double _mvcReferenceRight = 0.0;
  PreFatigueReadinessOutcome? _result;

  @override
  void initState() {
    super.initState();
    _bleSensorService = Provider.of<BleSensorService>(context, listen: false);
    _bleSensorService.addListener(_handleBleChange);
    _phase = _bleSensorService.isConnected ? _ScreenPhase.imuCalibration : _ScreenPhase.deviceGate;
  }

  @override
  void dispose() {
    _bleSensorService.removeListener(_handleBleChange);
    _sampleSub?.cancel();
    _calTimer?.cancel();
    super.dispose();
  }

  void _handleBleChange() {
    final stillNeedsDevice = _phase == _ScreenPhase.imuCalibration ||
        _phase == _ScreenPhase.mvcHold ||
        _phase == _ScreenPhase.baselineReps;
    if (!_bleSensorService.isConnected && stillNeedsDevice) {
      _sampleSub?.cancel();
      _sampleSub = null;
      _emgDetectorLeft = null;
      _emgDetectorRight = null;
      _calTimer?.cancel();
      _calTimer = null;
      _calStep = _CalStep.instructions;
      if (!mounted) return;
      setState(() => _phase = _ScreenPhase.deviceGate);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Device disconnected - reconnect to continue calibration.')),
      );
    }
  }

  /// Three-step IMU hinge-axis calibration: a short "hold straight" lead-in,
  /// then the calibrate write fires EXACTLY ONCE and the screen mirrors the
  /// firmware's own two phases - capturingZero (BEST-EFFORT, see
  /// BleConstants.settleFallbackMs) while the firmware waits for genuine
  /// stillness before locking the straight-zero, then flexing (FIRM,
  /// BleConstants.bendWindowMs) for the firmware's actual bend-sampling
  /// window. The bend countdown must start from the settle->bend
  /// transition, not from when the write was sent - starting it early was
  /// desyncing the two, prompting "bend now" while the firmware was still
  /// mid-settle.
  void _startImuCalibration() {
    setState(() {
      _calStep = _CalStep.holdStraight;
      _calSecondsLeft = _calHoldStraightSeconds;
    });
    _calTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      _calSecondsLeft--;
      if (_calSecondsLeft > 0) {
        setState(() {});
        return;
      }
      switch (_calStep) {
        case _CalStep.holdStraight:
          _bleSensorService.sendCalibrationCommand();
          setState(() {
            _calStep = _CalStep.capturingZero;
            _calSecondsLeft = _calCapturingZeroSeconds;
          });
        case _CalStep.capturingZero:
          setState(() {
            _calStep = _CalStep.flexing;
            _calSecondsLeft = _calFlexSeconds;
          });
        case _CalStep.flexing:
          timer.cancel();
          _calTimer = null;
          setState(() {
            _calStep = _CalStep.instructions;
            _phase = _ScreenPhase.mvcInstructions;
          });
        case _CalStep.instructions:
          break; // unreachable while the timer is running
      }
    });
  }

  void _startMvcHold() {
    _mvcTrackerLeft.start();
    _mvcTrackerRight.start();
    _sampleSub = _bleSensorService.sensorDataStream.listen((data) {
      // Use isFinished (not addSample's return value) to decide when the
      // hold is done: the two trackers can each flip to finished on
      // different sample ticks if one side's onsetMs/elapsed math lands a
      // hair ahead of the other, and addSample only returns true on the
      // exact tick it finishes - checking the return values would miss the
      // case where left finishes one tick before right.
      _mvcTrackerLeft.addSample(data);
      _mvcTrackerRight.addSample(data);
      if (!mounted) return;
      if (_mvcTrackerLeft.isFinished && _mvcTrackerRight.isFinished) {
        _sampleSub?.cancel();
        _sampleSub = null;
        _mvcReference = _mvcTrackerLeft.peakEmg;
        _mvcReferenceRight = _mvcTrackerRight.peakEmg;
        setState(() => _phase = _ScreenPhase.baselineInstructions);
      } else {
        setState(() {});
      }
    });
    setState(() => _phase = _ScreenPhase.mvcHold);
  }

  /// Two detectors, one per unit ('master'/'slave' - see EmgRepDetector's
  /// unitPrefixOverride), same pattern as the dual MVC trackers: reading
  /// only [ExerciseRepThresholds.emgFieldFor] (always 'master') left the
  /// other arm's reps never counted.
  void _startBaselineReps() {
    _emgDetectorLeft = EmgRepDetector(thresholds: _thresholds, unitPrefixOverride: 'master');
    _emgDetectorRight = EmgRepDetector(thresholds: _thresholds, unitPrefixOverride: 'slave');
    setState(() => _phase = _ScreenPhase.baselineReps);
  }

  void _handleBaselineSample(Map<String, dynamic> data) {
    final left = _emgDetectorLeft;
    final right = _emgDetectorRight;
    if (left == null || right == null) return;
    left.addSample(data);
    right.addSample(data);
    if (left.repCount >= _baselineRepCount && right.repCount >= _baselineRepCount) {
      _finishBaseline();
    } else if (mounted) {
      setState(() {});
    }
  }

  /// Combines whichever side(s) actually completed reps into one
  /// session-level strain/fatigue measurement - averaging both when both
  /// have data, falling back to just one side if the other never
  /// registered a rep (e.g. only one band is worn/working this session).
  /// That measurement is then cross-referenced with this user's historical
  /// muscle-strain trend (PreFatigueAssessmentService.computeReadiness) to
  /// get the final safety score - see that method's doc comment for the
  /// formula and the first-session special case.
  Future<void> _finishBaseline() async {
    final left = _emgDetectorLeft;
    final right = _emgDetectorRight;
    if (left == null || right == null) return;

    final measurements = <PreFatigueAssessmentResult>[
      if (left.repSegments.isNotEmpty)
        PreFatigueAssessmentService.compute(
          mvcReference: _mvcReference,
          baselineRepAverages: PreFatigueAssessmentService.repAverages(left.repSegments, 'master_emg_envelope'),
        ),
      if (right.repSegments.isNotEmpty)
        PreFatigueAssessmentService.compute(
          mvcReference: _mvcReferenceRight,
          baselineRepAverages: PreFatigueAssessmentService.repAverages(right.repSegments, 'slave_emg_envelope'),
        ),
    ];
    if (measurements.isEmpty) return;

    final mvcReference = measurements.length == 1
        ? measurements.single.mvcReference
        : (measurements[0].mvcReference + measurements[1].mvcReference) / 2;
    final sessionStrain = measurements.length == 1
        ? measurements.single.normalizedStrainPercent
        : (measurements[0].normalizedStrainPercent + measurements[1].normalizedStrainPercent) / 2;
    final sessionFatigue = measurements.length == 1
        ? measurements.single.normalizedFatigueIndex
        : (measurements[0].normalizedFatigueIndex + measurements[1].normalizedFatigueIndex) / 2;

    final userId = context.read<AuthService>().currentUserId ?? 1;
    final historicalStrain = await DatabaseManager().getRecentMuscleStrain(
      userId,
      limit: PreFatigueAssessmentService.historicalWindowSessions,
    );
    if (!mounted) return;

    final result = PreFatigueAssessmentService.computeReadiness(
      mvcReference: mvcReference,
      normalizedStrainPercent: sessionStrain,
      normalizedFatigueIndex: sessionFatigue,
      historicalStrainSamples: historicalStrain,
    );

    context.read<PreFatigueAssessmentService>().setResult(result);
    setState(() {
      _result = result;
      _phase = _ScreenPhase.results;
    });
  }

  @override
  Widget build(BuildContext context) {
    final selectedExercise =
        context.watch<ExerciseSelectionService>().selectedExercise ?? 'Exercise';
    _thresholds = ExerciseRepThresholds.forExercise(selectedExercise);

    final isDarkMode = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDarkMode ? const Color(0xFF121212) : AppColorsEnhanced.offWhite;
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
              _buildHeader(selectedExercise, textColor),
              const SizedBox(height: 28),
              switch (_phase) {
                _ScreenPhase.deviceGate => DeviceConnectionCard(
                    onConnected: () => setState(() => _phase = _ScreenPhase.imuCalibration),
                  ),
                _ScreenPhase.imuCalibration => _buildImuCalibration(cardColor, textColor),
                _ScreenPhase.mvcInstructions => _buildMvcInstructions(cardColor, textColor),
                _ScreenPhase.mvcHold => _buildMvcHold(cardColor, textColor),
                _ScreenPhase.baselineInstructions =>
                  _buildBaselineInstructions(cardColor, textColor),
                _ScreenPhase.baselineReps => _buildBaselineReps(cardColor, textColor),
                _ScreenPhase.results => _buildResults(cardColor, textColor),
              },
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(String selectedExercise, Color textColor) {
    final subtitle = switch (_phase) {
      _ScreenPhase.deviceGate => 'Connect your device to begin the pre-fatigue check',
      _ScreenPhase.imuCalibration => 'Calibrate sensors before testing',
      _ScreenPhase.mvcInstructions || _ScreenPhase.mvcHold => 'Maximum effort calibration',
      _ScreenPhase.baselineInstructions || _ScreenPhase.baselineReps => 'Baseline rep set',
      _ScreenPhase.results => 'How ready are you for this exercise?',
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Pre-Fatigue Check: $selectedExercise',
          style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: textColor, height: 1.2),
        ),
        const SizedBox(height: 8),
        Text(
          subtitle,
          style: TextStyle(fontSize: 14, color: textColor.withValues(alpha: 0.7), fontWeight: FontWeight.w500),
        ),
      ],
    );
  }

  /// IMU hinge-axis calibration, applies to every exercise (legs included)
  /// since it's purely about the joint-angle sensor geometry, not the
  /// EMG/MVC/rep-counting steps below it. Run once per session, before the
  /// MVC hold - see _startImuCalibration for why the two countdown steps
  /// and the BLE command have to be sequenced the way they are.
  Widget _buildImuCalibration(Color cardColor, Color textColor) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColorsEnhanced.borderGrey, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Calibrate Sensors',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: textColor),
          ),
          const SizedBox(height: 8),
          Text(
            'Run this once per session, before any exercise, so the joint-angle '
            'reading is accurate for both arms.',
            style: TextStyle(fontSize: 13, color: textColor.withValues(alpha: 0.7)),
          ),
          const SizedBox(height: 20),
          Center(
            child: switch (_calStep) {
              _CalStep.instructions => FilledButton(
                  onPressed: _startImuCalibration,
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 16),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    backgroundColor: AppColorsEnhanced.primaryRed,
                  ),
                  child: const Text(
                    'START CALIBRATION',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, letterSpacing: 0.5),
                  ),
                ),
              _CalStep.holdStraight => _buildCalCountdown(
                  'Hold the limb fully straight...', textColor),
              _CalStep.capturingZero => _buildCalCountdown(
                  'Capturing zero - keep holding straight and still...', textColor),
              _CalStep.flexing => _buildCalCountdown(
                  'Now bend to the full range...', textColor),
            },
          ),
        ],
      ),
    );
  }

  Widget _buildCalCountdown(String instruction, Color textColor) {
    return Column(
      children: [
        Text(
          instruction,
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: textColor),
        ),
        const SizedBox(height: 16),
        Text(
          '$_calSecondsLeft',
          style: const TextStyle(fontSize: 40, fontWeight: FontWeight.w800, color: AppColorsEnhanced.primaryRed),
        ),
      ],
    );
  }

  Widget _buildMvcInstructions(Color cardColor, Color textColor) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColorsEnhanced.borderGrey, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Maximum Effort Hold',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: textColor),
          ),
          const SizedBox(height: 8),
          Text(
            'Contract the target muscle as hard as you can and hold for 3 seconds. '
            'This calibrates your strain reference for today.',
            style: TextStyle(fontSize: 13, color: textColor.withValues(alpha: 0.7)),
          ),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: _startMvcHold,
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 16),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              backgroundColor: AppColorsEnhanced.primaryRed,
            ),
            child: const Text(
              'START HOLD',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, letterSpacing: 0.5),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMvcHold(Color cardColor, Color textColor) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColorsEnhanced.borderGrey, width: 1),
      ),
      child: Column(
        children: [
          Text(
            'Hold as hard as you can...',
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: textColor),
          ),
          const SizedBox(height: 20),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              MvcHoldIndicator(
                sideLabel: 'LEFT',
                size: 130,
                progress: _mvcTrackerLeft.progress,
                currentEmg: _mvcTrackerLeft.peakEmg,
              ),
              MvcHoldIndicator(
                sideLabel: 'RIGHT',
                size: 130,
                progress: _mvcTrackerRight.progress,
                currentEmg: _mvcTrackerRight.peakEmg,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildBaselineInstructions(Color cardColor, Color textColor) {
    final lowSignal =
        _mvcReference < _minPlausibleMvcEnvelope || _mvcReferenceRight < _minPlausibleMvcEnvelope;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColorsEnhanced.borderGrey, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Baseline Reps',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: textColor),
          ),
          const SizedBox(height: 8),
          Text(
            'Now perform the exercise movement with NO WEIGHT, at a normal pace.',
            style: TextStyle(fontSize: 13, color: textColor.withValues(alpha: 0.7)),
          ),
          const SizedBox(height: 10),
          Text(
            'MVC Left: ${_mvcReference.toStringAsFixed(0)} · MVC Right: ${_mvcReferenceRight.toStringAsFixed(0)}',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: textColor.withValues(alpha: 0.6)),
          ),
          if (lowSignal) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                const Icon(Icons.warning_amber_rounded, size: 16, color: Colors.orangeAccent),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'Low signal detected during the hold - check sensor placement for best results.',
                    style: TextStyle(fontSize: 12, color: textColor.withValues(alpha: 0.6)),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 20),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'REPS',
                style: TextStyle(fontSize: 11, letterSpacing: 0.8, fontWeight: FontWeight.w700, color: textColor.withValues(alpha: 0.6)),
              ),
              Row(
                children: [
                  Text(
                    '$_baselineRepCount',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: textColor),
                  ),
                  IconButton(
                    onPressed: _baselineRepCount < _maxBaselineReps
                        ? () => setState(() => _baselineRepCount++)
                        : null,
                    icon: const Icon(Icons.add_circle_outline),
                    color: AppColorsEnhanced.primaryRed,
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: _startBaselineReps,
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 16),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              backgroundColor: AppColorsEnhanced.primaryRed,
            ),
            child: const Text(
              'START',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, letterSpacing: 0.5),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBaselineReps(Color cardColor, Color textColor) {
    final left = _emgDetectorLeft;
    final right = _emgDetectorRight;
    final leftCount = left?.repCount ?? 0;
    final rightCount = right?.repCount ?? 0;
    final canFinishEarly = leftCount >= 1 || rightCount >= 1;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: cardColor,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: AppColorsEnhanced.borderGrey, width: 1),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _buildArmRepCount('LEFT', leftCount, textColor),
                  _buildArmRepCount('RIGHT', rightCount, textColor),
                ],
              ),
              if (left != null && right != null) ...[
                const SizedBox(height: 12),
                Text(
                  'L phase: ${left.phase.name} (base ${left.restBaseline.toStringAsFixed(0)})  ·  '
                  'R phase: ${right.phase.name} (base ${right.restBaseline.toStringAsFixed(0)})',
                  style: TextStyle(fontSize: 11, color: textColor.withValues(alpha: 0.45)),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 24),
        LiveTrackingFeed(
          isRecording: true,
          onSample: _handleBaselineSample,
          thresholds: _thresholds,
          leftRepCount: leftCount,
          rightRepCount: rightCount,
        ),
        const SizedBox(height: 16),
        OutlinedButton(
          onPressed: canFinishEarly ? _finishBaseline : null,
          style: OutlinedButton.styleFrom(
            padding: const EdgeInsets.symmetric(vertical: 14),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            side: BorderSide(color: AppColorsEnhanced.primaryRed.withValues(alpha: canFinishEarly ? 1 : 0.3)),
            foregroundColor: AppColorsEnhanced.primaryRed,
          ),
          child: const Text('Finish early', style: TextStyle(fontWeight: FontWeight.w700)),
        ),
      ],
    );
  }

  Widget _buildArmRepCount(String label, int count, Color textColor) {
    return Column(
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Text(
              '$count',
              style: const TextStyle(fontSize: 32, fontWeight: FontWeight.w800, color: AppColorsEnhanced.primaryRed),
            ),
            Text(
              ' / $_baselineRepCount',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: textColor.withValues(alpha: 0.6)),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          label,
          style: TextStyle(fontSize: 11, letterSpacing: 0.6, fontWeight: FontWeight.w700, color: textColor.withValues(alpha: 0.6)),
        ),
      ],
    );
  }

  Widget _buildResults(Color cardColor, Color textColor) {
    final result = _result;
    final score = result?.readinessScore.round() ?? 0;
    final needsRest = result?.needsRest ?? false;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 40),
          decoration: BoxDecoration(
            color: cardColor,
            borderRadius: BorderRadius.circular(20),
            boxShadow: [
              BoxShadow(color: AppColorsEnhanced.primaryRed.withValues(alpha: 0.12), blurRadius: 20, offset: const Offset(0, 8)),
            ],
          ),
          child: Column(
            children: [
              Container(
                width: 140,
                height: 140,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [AppColorsEnhanced.primaryRed, AppColorsEnhanced.primaryRed.withValues(alpha: 0.8)],
                  ),
                ),
                child: Center(
                  child: Text(
                    '$score%',
                    style: const TextStyle(fontSize: 38, fontWeight: FontWeight.w800, color: Colors.white, letterSpacing: -1),
                  ),
                ),
              ),
              const SizedBox(height: 24),
              Text(
                'READINESS SCORE',
                style: TextStyle(fontSize: 12, letterSpacing: 1.2, fontWeight: FontWeight.w700, color: textColor.withValues(alpha: 0.6)),
              ),
              const SizedBox(height: 16),
              if (result != null && result.isFirstSession) ...[
                Text(
                  'First session - no historical records yet. This session\'s '
                  'strain reading has been saved to build your baseline.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: textColor.withValues(alpha: 0.6)),
                ),
              ] else if (result != null) ...[
                _buildStatRow('Historical Strain', result.historicalStrainAvg, textColor),
                const SizedBox(height: 8),
                _buildStatRow('Fatigue Index', result.normalizedFatigueIndex, textColor),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),
        _buildRecommendationBanner(needsRest, textColor),
        const SizedBox(height: 32),
        Row(
          children: [
            Expanded(
              child: needsRest
                  ? FilledButton(
                      onPressed: () => Navigator.pop(context),
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                        backgroundColor: AppColorsEnhanced.primaryRed,
                      ),
                      child: const Text('REST', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, letterSpacing: 0.5)),
                    )
                  : OutlinedButton(
                      onPressed: () => Navigator.pop(context),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColorsEnhanced.primaryRed,
                        side: const BorderSide(color: AppColorsEnhanced.primaryRed, width: 2),
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                      ),
                      child: const Text('REST', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, letterSpacing: 0.5)),
                    ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: needsRest
                  ? OutlinedButton(
                      onPressed: () => Navigator.pushNamed(context, '/exercise-tracking'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: textColor.withValues(alpha: 0.6),
                        side: BorderSide(color: textColor.withValues(alpha: 0.3), width: 2),
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                      ),
                      child: const Text('CONTINUE ANYWAY', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, letterSpacing: 0.5)),
                    )
                  : FilledButton(
                      onPressed: () => Navigator.pushNamed(context, '/exercise-tracking'),
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                        backgroundColor: AppColorsEnhanced.primaryRed,
                      ),
                      child: const Text('CONTINUE', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, letterSpacing: 0.5)),
                    ),
            ),
          ],
        ),
      ],
    );
  }

  /// Tells the user outright whether to continue or rest, instead of
  /// leaving REST/CONTINUE as two neutral, equally-weighted options that
  /// ignore the readiness score that was just measured. Positioned directly
  /// under the score card, above the action buttons.
  Widget _buildRecommendationBanner(bool needsRest, Color textColor) {
    final color = needsRest ? AppColorsEnhanced.errorRed : AppColorsEnhanced.successGreen;
    final message = needsRest
        ? 'Rest day recommended - your readiness score is below ${PreFatigueAssessmentService.safetyThreshold.round()}%. '
            'Training now raises your injury risk; consider resting or keeping this session very light.'
        : "You're ready - your readiness score supports continuing with your planned exercises.";

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(needsRest ? Icons.bedtime_outlined : Icons.check_circle_outline, color: color, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: color, height: 1.35),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatRow(String label, double percent, Color textColor) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(label, style: TextStyle(fontSize: 13, color: textColor.withValues(alpha: 0.6))),
        const SizedBox(width: 8),
        Text(
          '${percent.round()}%',
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: textColor),
        ),
      ],
    );
  }
}
