import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../theme/app_colors_enhanced.dart';
import '../hardware/ble/ble_constants.dart';
import '../hardware/ble/ble_service.dart';

/// Hinge-axis calibration flow, wired to the firmware's on-demand
/// CMD_TARGET_CALIBRATE_* protocol (see BleSensorService.sendCalibrationCommand).
/// The firmware now gates its own settle phase: on receiving the calibrate
/// write it waits for genuine stillness before locking the "straight" zero,
/// then runs a fixed bend window to derive the hinge axis. This screen sends
/// the ONE calibrate write and mirrors the firmware's timing as best it can -
/// it has no ack/status signal for either phase (Serial-only on the device).
///
/// Steps:
///   1. holdStraight   - user holds the joint straight and still; tapping
///      "Ready" sends the calibrate write EXACTLY ONCE and moves on
///      immediately - no client-side stillness detection or delay here,
///      that responsibility now lives entirely in firmware.
///   2. capturingZero  - brief indeterminate state covering the firmware's
///      settle phase. Duration is BleConstants.settleFallbackMs, a tunable
///      best-effort guess (see that constant's doc comment) - the firmware
///      never reports when its own settle phase actually ends.
///   3. bending        - BleConstants.bendWindowMs (matches the firmware's
///      HINGE_CAL_MS exactly) countdown, starting the instant capturingZero
///      ends.
///   4. complete       - countdown elapsed. Still no success/failure ack, so
///      this shows the live jointAngle plus a heuristic status (does it read
///      near 0 deg?) rather than a blind "success" message.
enum _CalStep { holdStraight, capturingZero, bending, complete }

class CalibrationScreen extends StatefulWidget {
  const CalibrationScreen({super.key});

  @override
  State<CalibrationScreen> createState() => _CalibrationScreenState();
}

class _CalibrationScreenState extends State<CalibrationScreen> {
  _CalStep _step = _CalStep.holdStraight;
  int _target = BleConstants.cmdTargetCalibrateBoth;

  DateTime? _bendStartedAt;
  Duration _remaining = const Duration(milliseconds: BleConstants.bendWindowMs);
  Timer? _settleFallbackTimer;
  Timer? _countdownTimer;

  StreamSubscription<Map<String, dynamic>>? _telemetrySub;
  double? _masterAngle;
  double? _slaveAngle;

  // UI-only heuristic (not a firmware value) for the completion sanity
  // check in _buildCompletionSanityRow - how close to 0 deg counts as
  // "looks right".
  static const double _completionAngleToleranceDeg = 15.0;

  bool get _showMaster =>
      _target == BleConstants.cmdTargetCalibrateMaster || _target == BleConstants.cmdTargetCalibrateBoth;
  bool get _showSlave =>
      _target == BleConstants.cmdTargetCalibrateSlave || _target == BleConstants.cmdTargetCalibrateBoth;

  @override
  void initState() {
    super.initState();
    final ble = context.read<BleSensorService>();
    _telemetrySub = ble.sensorDataStream.listen((data) {
      final m = (data['master_joint_angle'] as num?)?.toDouble();
      final s = (data['slave_joint_angle'] as num?)?.toDouble();
      if (m == null && s == null) return;
      setState(() {
        if (m != null) _masterAngle = m;
        if (s != null) _slaveAngle = s;
      });
    });
  }

  @override
  void dispose() {
    _settleFallbackTimer?.cancel();
    _countdownTimer?.cancel();
    _telemetrySub?.cancel();
    super.dispose();
  }

  /// Fires the calibrate write EXACTLY ONCE, then moves to the indeterminate
  /// "capturing zero" step. Deliberately not awaiting the write's BLE
  /// response before switching the UI - the firmware starts its own settle
  /// phase the instant the write arrives, not when the app hears back.
  void _beginCalibration() {
    final ble = context.read<BleSensorService>();
    unawaited(ble.sendCalibrationCommand(target: _target));

    _settleFallbackTimer?.cancel();
    _settleFallbackTimer = Timer(
      const Duration(milliseconds: BleConstants.settleFallbackMs),
      _beginBendCountdown,
    );
    setState(() => _step = _CalStep.capturingZero);
  }

  /// BEST-EFFORT transition from "capturing zero" to "bend now" - see
  /// BleConstants.settleFallbackMs for why this timing is a guess. Starts
  /// the FIRM bend countdown (BleConstants.bendWindowMs, matches the
  /// firmware's HINGE_CAL_MS).
  void _beginBendCountdown() {
    _bendStartedAt = DateTime.now();
    setState(() {
      _step = _CalStep.bending;
      _remaining = const Duration(milliseconds: BleConstants.bendWindowMs);
    });

    _countdownTimer?.cancel();
    _countdownTimer = Timer.periodic(const Duration(milliseconds: 100), _onCountdownTick);
  }

  void _onCountdownTick(Timer timer) {
    final elapsed = DateTime.now().difference(_bendStartedAt!);
    final remaining = const Duration(milliseconds: BleConstants.bendWindowMs) - elapsed;
    if (remaining <= Duration.zero) {
      timer.cancel();
      setState(() {
        _remaining = Duration.zero;
        _step = _CalStep.complete;
      });
    } else {
      setState(() => _remaining = remaining);
    }
  }

  void _restart() {
    _settleFallbackTimer?.cancel();
    _countdownTimer?.cancel();
    setState(() {
      _step = _CalStep.holdStraight;
      _remaining = const Duration(milliseconds: BleConstants.bendWindowMs);
    });
  }

  @override
  Widget build(BuildContext context) {
    final isDarkMode = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDarkMode ? const Color(0xFF121212) : AppColorsEnhanced.offWhite;
    final textColor = isDarkMode ? Colors.white : AppColorsEnhanced.darkText;
    final cardColor = isDarkMode ? const Color(0xFF1E1E1E) : Colors.white;
    final isConnected = context.watch<BleSensorService>().isConnected;

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        backgroundColor: bgColor,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back, color: textColor),
          onPressed: () => Navigator.pop(context, false),
        ),
        title: Text(
          'Sensor Calibration',
          style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: textColor),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!isConnected) _buildDisconnectedWarning(cardColor, textColor),
              if (!isConnected) const SizedBox(height: 20),
              switch (_step) {
                _CalStep.holdStraight => _buildHoldStraightStep(cardColor, textColor, isConnected),
                _CalStep.capturingZero => _buildCapturingZeroStep(cardColor, textColor),
                _CalStep.bending => _buildBendingStep(cardColor, textColor),
                _CalStep.complete => _buildCompleteStep(cardColor, textColor),
              },
              const SizedBox(height: 20),
              if (_step != _CalStep.bending) _buildLiveAngleCard(cardColor, textColor),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDisconnectedWarning(Color cardColor, Color textColor) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColorsEnhanced.errorRed.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColorsEnhanced.errorRed.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          const Icon(Icons.bluetooth_disabled, color: AppColorsEnhanced.errorRed),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              'Not connected to the sensor - connect first, then come back to calibrate.',
              style: TextStyle(fontSize: 13, color: textColor.withValues(alpha: 0.85)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStepCard({
    required Color cardColor,
    required Color textColor,
    required String stepLabel,
    required IconData icon,
    required String title,
    required String body,
    required List<Widget> children,
  }) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColorsEnhanced.borderGrey.withValues(alpha: 0.3)),
        boxShadow: [
          BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 12, offset: const Offset(0, 4)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            stepLabel,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.8,
              color: AppColorsEnhanced.primaryRed,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Icon(icon, color: AppColorsEnhanced.primaryRed, size: 26),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: textColor),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            body,
            style: TextStyle(fontSize: 14, color: textColor.withValues(alpha: 0.75), height: 1.4),
          ),
          ...children,
        ],
      ),
    );
  }

  Widget _buildHoldStraightStep(Color cardColor, Color textColor, bool isConnected) {
    return _buildStepCard(
      cardColor: cardColor,
      textColor: textColor,
      stepLabel: 'STEP 1 OF 2',
      icon: Icons.straighten,
      title: 'Hold the joint completely straight',
      body: 'Keep it still and fully straight, then tap the button below. The '
          "sensor will confirm you're actually still before it locks in this "
          'pose as the 0° reference - so keep holding straight for a few '
          'seconds after tapping too, not just at the moment you tap.',
      children: [
        const SizedBox(height: 20),
        _buildTargetSelector(textColor),
        const SizedBox(height: 20),
        FilledButton(
          onPressed: isConnected ? _beginCalibration : null,
          style: FilledButton.styleFrom(
            padding: const EdgeInsets.symmetric(vertical: 16),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            backgroundColor: AppColorsEnhanced.primaryRed,
          ),
          child: const Text(
            "Ready — I'm holding it straight",
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
          ),
        ),
      ],
    );
  }

  Widget _buildTargetSelector(Color textColor) {
    return Row(
      children: [
        Text(
          'Calibrate:',
          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: textColor.withValues(alpha: 0.6)),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: SegmentedButton<int>(
            segments: const [
              ButtonSegment(value: BleConstants.cmdTargetCalibrateBoth, label: Text('Both')),
              ButtonSegment(value: BleConstants.cmdTargetCalibrateMaster, label: Text('Master')),
              ButtonSegment(value: BleConstants.cmdTargetCalibrateSlave, label: Text('Slave')),
            ],
            selected: {_target},
            onSelectionChanged: (selection) => setState(() => _target = selection.first),
            style: const ButtonStyle(visualDensity: VisualDensity.compact),
          ),
        ),
      ],
    );
  }

  Widget _buildCapturingZeroStep(Color cardColor, Color textColor) {
    return _buildStepCard(
      cardColor: cardColor,
      textColor: textColor,
      stepLabel: 'STEP 1 OF 2',
      icon: Icons.hourglass_top,
      title: 'Capturing zero...',
      body: 'Keep holding the joint straight and still. The sensor is '
          'confirming stillness before it locks this pose as the 0° '
          'reference - this can take anywhere from under a second up to '
          'about 6 seconds depending on how still you hold.',
      children: const [
        SizedBox(height: 24),
        Center(
          child: SizedBox(
            width: 56,
            height: 56,
            child: CircularProgressIndicator(strokeWidth: 5),
          ),
        ),
        SizedBox(height: 24),
      ],
    );
  }

  Widget _buildBendingStep(Color cardColor, Color textColor) {
    final totalMs = BleConstants.bendWindowMs;
    final progress = 1.0 - (_remaining.inMilliseconds / totalMs).clamp(0.0, 1.0);
    final secondsLeft = (_remaining.inMilliseconds / 1000).ceil();

    return _buildStepCard(
      cardColor: cardColor,
      textColor: textColor,
      stepLabel: 'STEP 2 OF 2',
      icon: Icons.sync_alt,
      title: 'Now BEND through the full range of motion',
      body: 'Keep moving the joint through as much of its range as you can until '
          'the countdown ends - a small wiggle is not enough, the sensor needs to '
          'see a real, full bend (at least ${BleConstants.hingeCalMinSwingDeg.toStringAsFixed(0)}° of motion) '
          "to trust the new axis. This can't be paused - the firmware started its "
          'own bend window the moment your straight-zero was locked, and this '
          'countdown is timed to match it.',
      children: [
        const SizedBox(height: 24),
        Center(
          child: SizedBox(
            width: 140,
            height: 140,
            child: Stack(
              alignment: Alignment.center,
              children: [
                SizedBox(
                  width: 140,
                  height: 140,
                  child: CircularProgressIndicator(
                    value: progress,
                    strokeWidth: 8,
                    backgroundColor: AppColorsEnhanced.borderGrey.withValues(alpha: 0.25),
                    valueColor: const AlwaysStoppedAnimation<Color>(AppColorsEnhanced.accentBlue),
                  ),
                ),
                Text(
                  '$secondsLeft',
                  style: TextStyle(fontSize: 44, fontWeight: FontWeight.w800, color: textColor),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 24),
        _buildLiveAngleRow(textColor, emphasize: true),
      ],
    );
  }

  Widget _buildCompleteStep(Color cardColor, Color textColor) {
    return _buildStepCard(
      cardColor: cardColor,
      textColor: textColor,
      stepLabel: 'DONE',
      icon: Icons.check_circle,
      title: 'Bend window complete',
      body: 'The firmware\'s bend window has ended. There\'s still no '
          "success/failure ack over BLE (Serial-only), so this can't be "
          'certain - but hold the joint straight now and check the live '
          "status below: if it doesn't settle near 0°, the bend probably "
          "wasn't big enough and the sensor kept its previous axis.",
      children: [
        const SizedBox(height: 16),
        _buildCompletionSanityRow(textColor),
        const SizedBox(height: 20),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: _restart,
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  side: const BorderSide(color: AppColorsEnhanced.primaryRed, width: 1.5),
                  foregroundColor: AppColorsEnhanced.primaryRed,
                ),
                child: const Text('Recalibrate', style: TextStyle(fontWeight: FontWeight.w700)),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: FilledButton(
                onPressed: () => Navigator.pop(context, true),
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  backgroundColor: AppColorsEnhanced.successGreen,
                ),
                child: const Text('Done', style: TextStyle(fontWeight: FontWeight.w700)),
              ),
            ),
          ],
        ),
      ],
    );
  }

  /// Live heuristic only - NOT a firmware ack (none exists over BLE).
  /// Reflects whichever calibrated unit(s)' jointAngle is most recently
  /// known, and updates automatically as telemetry streams in - so it
  /// naturally flips from "waiting" to "looks right"/"doesn't look right"
  /// once the user actually returns to a straight pose after the bend
  /// window ends, rather than judging a single snapshot mid-motion.
  Widget _buildCompletionSanityRow(Color textColor) {
    final angles = [
      if (_showMaster) _masterAngle,
      if (_showSlave) _slaveAngle,
    ];

    final Color color;
    final IconData icon;
    final String label;
    if (angles.isEmpty || angles.any((a) => a == null)) {
      color = textColor.withValues(alpha: 0.6);
      icon = Icons.hourglass_empty;
      label = 'Waiting for a reading...';
    } else if (angles.any((a) => a!.abs() > _completionAngleToleranceDeg)) {
      color = AppColorsEnhanced.errorRed;
      icon = Icons.error_outline;
      label = "Not reading ~0° yet - hold straight, or Recalibrate if it doesn't settle.";
    } else {
      color = AppColorsEnhanced.successGreen;
      icon = Icons.check_circle_outline;
      label = 'Reading ~0° - looks correctly calibrated.';
    }

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(label, style: TextStyle(fontSize: 13, color: textColor.withValues(alpha: 0.85))),
          ),
        ],
      ),
    );
  }

  Widget _buildLiveAngleCard(Color cardColor, Color textColor) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColorsEnhanced.borderGrey.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Live joint angle',
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: textColor.withValues(alpha: 0.6)),
          ),
          const SizedBox(height: 10),
          _buildLiveAngleRow(textColor),
        ],
      ),
    );
  }

  Widget _buildLiveAngleRow(Color textColor, {bool emphasize = false}) {
    final entries = <Widget>[];
    if (_showMaster) {
      entries.add(_buildAngleReadout('Master', _masterAngle, textColor, emphasize));
    }
    if (_showSlave) {
      entries.add(_buildAngleReadout('Slave', _slaveAngle, textColor, emphasize));
    }
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: entries,
    );
  }

  Widget _buildAngleReadout(String label, double? angle, Color textColor, bool emphasize) {
    final display = angle == null ? '--' : '${angle.toStringAsFixed(1)}°';
    return Column(
      children: [
        Text(
          label,
          style: TextStyle(fontSize: 11, color: textColor.withValues(alpha: 0.55), fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        Text(
          display,
          style: TextStyle(
            fontSize: emphasize ? 28 : 20,
            fontWeight: FontWeight.w800,
            color: AppColorsEnhanced.accentBlue,
          ),
        ),
      ],
    );
  }
}
