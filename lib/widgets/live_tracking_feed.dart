import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:fl_chart/fl_chart.dart';
import '../theme/app_colors_enhanced.dart';
import '../hardware/ble/ble_service.dart';
import '../services/exercise_rep_thresholds.dart';
import '../services/live_form_quality.dart';
import 'form_status_banner.dart';
import 'lean_indicator.dart';
import 'limb_state_indicator.dart';

/// Live EMG + IMU feed for the left/right arm sensor units.
/// EMG is rendered as a scrolling line chart. A live good/caution/bad
/// form-quality classification (see live_form_quality.dart) drives a static
/// color-only limb-state indicator (see limb_state_indicator.dart - replaces
/// both the old per-frame-rotated stick figures and the old numeric angle
/// dial gauge, both removed in favor of a simpler color-only readout), a
/// lean indicator, and a status banner off one shared value per side, so
/// all three channels stay synchronized instead of drifting apart.
class LiveTrackingFeed extends StatefulWidget {
  const LiveTrackingFeed({
    super.key,
    this.isRecording = false,
    this.onSample,
    this.height = 520,
    this.thresholds = const RepThresholds(extensionAngle: 10, flexionAngle: 115),
    this.armSide,
    this.leftRepCount = 0,
    this.rightRepCount = 0,
  });

  final bool isRecording;
  /// Called with the raw telemetry map for every sample received over BLE.
  final void Function(Map<String, dynamic> data)? onSample;
  final double height;
  final RepThresholds thresholds;

  /// Rep count to show under each side's limb-state indicator. This widget
  /// doesn't own rep counting itself (EmgRepDetector, one level up in the
  /// owning screen, is the source of truth - see active_workout_screen.dart)
  /// so callers that track reps pass the live count in; callers that don't
  /// (e.g. the pre-workout preview in exercise_tracking_screen.dart) leave
  /// these at the 0 default.
  final int leftRepCount;
  final int rightRepCount;

  /// Which arm the single connected band ('master' in the BLE packet) is
  /// actually strapped to right now - null for lower-body exercises, where
  /// this selector doesn't apply. When set to left/right (the unilateral
  /// testing setup - one working band, no second unit), only that one
  /// panel is shown, labeled to match instead of the old hardcoded "Left
  /// Arm" for 'master' regardless of where it was worn. [ArmSide.both]
  /// keeps the original dual master/slave panel display.
  final ArmSide? armSide;

  @override
  State<LiveTrackingFeed> createState() => _LiveTrackingFeedState();
}

class _LiveTrackingFeedState extends State<LiveTrackingFeed> {
  late BleSensorService _bleSensorService;
  StreamSubscription<Map<String, dynamic>>? _sensorDataSubscription;

  static const int _maxLivePoints = 60;
  // Caps how often the chart actually repaints. Real hardware can
  // notify far faster than the screen can usefully redraw (each repaint here
  // rebuilds 2 fl_chart LineCharts) - without this, a fast enough
  // notification rate floods the UI thread, shows up as "Skipped N frames!"
  // in logcat, and severe/sustained cases can get the app killed outright.
  // This only throttles the *visual* update; widget.onSample below still
  // fires for every single raw sample, so rep counting/recording/export see
  // full-fidelity, unthrottled data.
  static const Duration _minUiUpdateInterval = Duration(milliseconds: 33); // ~30fps cap
  DateTime? _lastUiUpdate;

  double _sampleX = 0;
  final List<FlSpot> _emgSpotsLeft = [];
  final List<FlSpot> _emgSpotsRight = [];
  late double _leftJointAngle = widget.thresholds.extensionAngle;
  late double _rightJointAngle = widget.thresholds.extensionAngle;

  // Live good/caution/bad form-quality classification, one hysteresis
  // tracker per side - see live_form_quality.dart. Not `late final`: reset
  // in didUpdateWidget if the exercise (and therefore thresholds) changes
  // while this widget stays mounted.
  late LiveFormQualityTracker _leftFormTracker;
  late LiveFormQualityTracker _rightFormTracker;
  FormStatus _leftFormStatus = FormStatus.initial;
  FormStatus _rightFormStatus = FormStatus.initial;

  @override
  void initState() {
    super.initState();
    _leftFormTracker = LiveFormQualityTracker(thresholds: widget.thresholds);
    _rightFormTracker = LiveFormQualityTracker(thresholds: widget.thresholds);
    _bleSensorService = Provider.of<BleSensorService>(context, listen: false);
    _sensorDataSubscription = _bleSensorService.sensorDataStream.listen((data) {
      widget.onSample?.call(data);

      if (!mounted) return;
      final now = DateTime.now();
      if (_lastUiUpdate != null && now.difference(_lastUiUpdate!) < _minUiUpdateInterval) {
        return; // too soon since the last repaint - skip this sample for UI purposes
      }
      _lastUiUpdate = now;

      setState(() {
        _sampleX += 1;
        final leftEmg = (data['master_emg_envelope'] as num?)?.toDouble() ?? 0.0;
        final rightEmg = (data['slave_emg_envelope'] as num?)?.toDouble() ?? 0.0;
        _leftJointAngle = (data['master_joint_angle'] as num?)?.toDouble() ?? _leftJointAngle;
        _rightJointAngle = (data['slave_joint_angle'] as num?)?.toDouble() ?? _rightJointAngle;

        _emgSpotsLeft.add(FlSpot(_sampleX, leftEmg));
        _emgSpotsRight.add(FlSpot(_sampleX, rightEmg));
        if (_emgSpotsLeft.length > _maxLivePoints) _emgSpotsLeft.removeAt(0);
        if (_emgSpotsRight.length > _maxLivePoints) _emgSpotsRight.removeAt(0);

        // Read the anchor IMU's roll/pitch directly by BLE prefix, the same
        // way _leftJointAngle/_rightJointAngle above read 'master_'/'slave_'
        // directly rather than via ExerciseRepThresholds.anchorRollFieldFor -
        // that helper always resolves to 'master_*' regardless of side (the
        // documented single-connected-band workaround), so using it here
        // would silently break the right panel's sway detection the same way
        // it once broke right-side joint-angle rep counting.
        final leftRoll = (data['master_imu1_roll'] as num?)?.toDouble() ?? 0.0;
        final leftPitch = (data['master_imu1_pitch'] as num?)?.toDouble() ?? 0.0;
        final rightRoll = (data['slave_imu1_roll'] as num?)?.toDouble() ?? 0.0;
        final rightPitch = (data['slave_imu1_pitch'] as num?)?.toDouble() ?? 0.0;

        // Raw gyro magnitude (deg/s) - the stillness gate's preferred signal
        // over jointAngle's own spread (see live_form_quality.dart). Combines
        // BOTH the anchor and mover IMU on each side: either one moving means
        // the joint isn't at rest, so this takes the larger of the two.
        final leftGyroMag = math.max(
          _gyroMagnitude(data, 'master_imu1'),
          _gyroMagnitude(data, 'master_imu2'),
        );
        final rightGyroMag = math.max(
          _gyroMagnitude(data, 'slave_imu1'),
          _gyroMagnitude(data, 'slave_imu2'),
        );
        final leftTimestampMs = (data['master_timestamp_ms'] as num?)?.toInt();
        final rightTimestampMs = (data['slave_timestamp_ms'] as num?)?.toInt();

        final previousLeftOverall = _leftFormStatus.overall;
        final previousRightOverall = _rightFormStatus.overall;

        _leftFormStatus = _leftFormTracker.update(
          jointAngle: _leftJointAngle,
          anchorRoll: leftRoll,
          anchorPitch: leftPitch,
          timestampMs: leftTimestampMs,
          gyroMagnitudeDegPerSec: leftGyroMag,
          emgEnvelope: leftEmg,
        );
        _rightFormStatus = _rightFormTracker.update(
          jointAngle: _rightJointAngle,
          anchorRoll: rightRoll,
          anchorPitch: rightPitch,
          timestampMs: rightTimestampMs,
          gyroMagnitudeDegPerSec: rightGyroMag,
          emgEnvelope: rightEmg,
        );

        // Edge-triggered haptic pulse: fires once on the sample a side just
        // transitioned into "bad" (not on every sample while it stays bad,
        // not on caution) - a physical cue paired with the color change so
        // feedback isn't purely visual.
        final enteringBadLeft =
            previousLeftOverall != FormQuality.bad && _leftFormStatus.overall == FormQuality.bad;
        final enteringBadRight =
            previousRightOverall != FormQuality.bad && _rightFormStatus.overall == FormQuality.bad;
        if (enteringBadLeft || enteringBadRight) {
          HapticFeedback.mediumImpact();
        }
      });
    });
  }

  /// sqrt(gx^2+gy^2+gz^2) for one IMU's raw gyro fields (deg/s) - the
  /// stillness gate's angular-velocity signal (see live_form_quality.dart).
  /// [prefix] is e.g. 'master_imu1' or 'slave_imu2'.
  double _gyroMagnitude(Map<String, dynamic> data, String prefix) {
    final gx = (data['${prefix}_gx'] as num?)?.toDouble() ?? 0.0;
    final gy = (data['${prefix}_gy'] as num?)?.toDouble() ?? 0.0;
    final gz = (data['${prefix}_gz'] as num?)?.toDouble() ?? 0.0;
    return math.sqrt(gx * gx + gy * gy + gz * gz);
  }

  @override
  void didUpdateWidget(covariant LiveTrackingFeed oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_thresholdsChanged(oldWidget.thresholds, widget.thresholds)) {
      _leftFormTracker.reset(thresholds: widget.thresholds);
      _rightFormTracker.reset(thresholds: widget.thresholds);
      _leftFormStatus = FormStatus.initial;
      _rightFormStatus = FormStatus.initial;
    }
  }

  bool _thresholdsChanged(RepThresholds a, RepThresholds b) =>
      a.extensionAngle != b.extensionAngle ||
      a.flexionAngle != b.flexionAngle ||
      a.isLowerBody != b.isLowerBody ||
      a.hipHingeFlexionAngle != b.hipHingeFlexionAngle;

  @override
  void dispose() {
    _sensorDataSubscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDarkMode = Theme.of(context).brightness == Brightness.dark;
    final cardColor = isDarkMode ? const Color(0xFF1E1E1E) : Colors.white;
    final textColor = isDarkMode ? Colors.white : AppColorsEnhanced.darkText;
    final isConnected = _bleSensorService.isConnected;
    final hasData = _emgSpotsLeft.isNotEmpty;

    return Container(
      height: widget.height,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColorsEnhanced.borderGrey, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Live Tracking Feed',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: textColor,
                ),
              ),
              if (isConnected && widget.isRecording)
                Row(
                  children: [
                    const Icon(Icons.fiber_manual_record, size: 10, color: Colors.redAccent),
                    const SizedBox(width: 4),
                    Text(
                      'Recording',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: Colors.redAccent.withValues(alpha: 0.85),
                      ),
                    ),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 8),
          Expanded(
            child: !isConnected
                ? Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.show_chart, size: 36, color: textColor.withValues(alpha: 0.3)),
                        const SizedBox(height: 8),
                        Text(
                          'Connect device to view live EMG & IMU data',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: textColor.withValues(alpha: 0.5), fontSize: 12),
                        ),
                      ],
                    ),
                  )
                : !hasData
                ? Center(
                    child: Text(
                      'Waiting for sensor data...',
                      style: TextStyle(color: textColor.withValues(alpha: 0.5), fontSize: 12),
                    ),
                  )
                : _buildPanels(textColor),
          ),
        ],
      ),
    );
  }

  /// Builds the EMG/IMU panel layout. For [ArmSide.left]/[ArmSide.right]
  /// (unilateral testing with one working band) only the connected unit's
  /// data is shown, labeled to match the selected side instead of the old
  /// hardcoded "Left Arm". Null `armSide` (lower-body exercises) or
  /// [ArmSide.both] keeps the original dual master/slave panel layout. Both
  /// branches share [_buildSidePanelColumn] so the chart/banner/
  /// limb-state-indicator/lean-indicator stack is defined once and applies
  /// identically to left, right, single, and dual layouts.
  Widget _buildPanels(Color textColor) {
    final singleSide = widget.armSide;
    if (singleSide != null && singleSide != ArmSide.both) {
      final label = singleSide == ArmSide.right ? 'Right Arm' : 'Left Arm';
      return _buildSidePanelColumn(
        label: label,
        emgSpots: _emgSpotsLeft,
        formStatus: _leftFormStatus,
        textColor: textColor,
        onRezero: () => _rezero(_leftFormTracker, label),
        repCount: widget.leftRepCount,
      );
    }

    return Row(
      children: [
        Expanded(
          child: _buildSidePanelColumn(
            label: 'Left Arm',
            emgSpots: _emgSpotsLeft,
            formStatus: _leftFormStatus,
            textColor: textColor,
            onRezero: () => _rezero(_leftFormTracker, 'Left arm'),
            repCount: widget.leftRepCount,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _buildSidePanelColumn(
            label: 'Right Arm',
            emgSpots: _emgSpotsRight,
            formStatus: _rightFormStatus,
            textColor: textColor,
            onRezero: () => _rezero(_rightFormTracker, 'Right arm'),
            repCount: widget.rightRepCount,
          ),
        ),
      ],
    );
  }

  /// One side's full stack: EMG chart, status banner, and static limb-state
  /// indicator + lean indicator - all reading off the same [formStatus]
  /// snapshot for this side, computed once per throttled sample (see
  /// initState), so every channel changes together. The ROM section below
  /// the chart is centered across the FULL panel width (via [Center], not
  /// squeezed into a fraction of a Row the way it sat alongside the old
  /// angle dial gauge), matching how the EMG chart above it already spans
  /// the whole panel width.
  Widget _buildSidePanelColumn({
    required String label,
    required List<FlSpot> emgSpots,
    required FormStatus formStatus,
    required Color textColor,
    required VoidCallback onRezero,
    required int repCount,
  }) {
    // offAxisDeg is deliberately not read from the BLE stream here - the
    // firmware computes it but never added it to the wire SensorPacket
    // struct (confirmed against ble_models.dart's SensorPacketReading and
    // dataset_recorder.dart's own packet-audit doc), so there is no field to
    // read yet. Passing null keeps LimbStateIndicator's ring hidden instead
    // of faking a value. Revisit once the firmware/BLE contract adds it.
    const double? offAxisDeg = null;

    return Column(
      children: [
        Expanded(
          flex: 3,
          child: _buildMiniChart('EMG · $label', emgSpots, AppColorsEnhanced.primaryRed, textColor),
        ),
        const SizedBox(height: 8),
        FormStatusBanner(status: formStatus),
        const SizedBox(height: 6),
        _buildCalibrationRow(textColor, onRezero),
        const SizedBox(height: 6),
        Expanded(
          flex: 5,
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                LimbStateIndicator(
                  swayQuality: formStatus.swayQuality,
                  romQuality: formStatus.romQuality,
                  romProgressFrac: formStatus.romProgressFrac,
                  textColor: textColor,
                  repCount: repCount,
                  offAxisDeg: offAxisDeg,
                  // Off-axis/valgus is only a meaningful fault signal for
                  // knee-based exercises (squat/RDL) - elbow off-axis stays
                  // hidden even once real telemetry exists.
                  showOffAxisRing: widget.thresholds.isLowerBody,
                  upperLabel: widget.thresholds.isLowerBody ? 'Thigh' : 'Sway',
                  lowerLabel: widget.thresholds.isLowerBody ? 'Shank' : 'ROM',
                ),
                const SizedBox(height: 8),
                LeanIndicator(
                  deviationDeg: formStatus.swayRollDeltaDeg,
                  quality: formStatus.swayQuality,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// "Calibrated ✓ / neutral = 0°" indicator + manual re-zero affordance, so
  /// the neutral reference the rep tracker's live baseline subtracts is
  /// explicit and re-settable on demand instead of an invisible
  /// implementation detail - see FormStatus.jointAngleBaseline.
  Widget _buildCalibrationRow(Color textColor, VoidCallback onRezero) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Row(
          children: [
            Icon(Icons.check_circle, size: 11, color: AppColorsEnhanced.successGreen),
            const SizedBox(width: 3),
            Text(
              'Calibrated · neutral = 0°',
              style: TextStyle(fontSize: 9, color: textColor.withValues(alpha: 0.55)),
            ),
          ],
        ),
        InkWell(
          onTap: onRezero,
          borderRadius: BorderRadius.circular(4),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 1),
            child: Row(
              children: [
                Icon(Icons.refresh, size: 12, color: textColor.withValues(alpha: 0.6)),
                const SizedBox(width: 2),
                Text(
                  'Re-zero',
                  style: TextStyle(
                    fontSize: 9,
                    fontWeight: FontWeight.w600,
                    color: textColor.withValues(alpha: 0.6),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// Manual re-zero: bypasses the stillness gate (see
  /// LiveFormQualityTracker.requestRezero) so tapping the button re-zeroes
  /// the tracker's neutral reference immediately, regardless of whether the
  /// automatic detector currently agrees the limb is at rest.
  void _rezero(LiveFormQualityTracker tracker, String label) {
    tracker.requestRezero();
    HapticFeedback.selectionClick();
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: Text('$label neutral (0°) reset'),
        duration: const Duration(seconds: 1, milliseconds: 500),
      ),
    );
  }

  Widget _buildMiniChart(String label, List<FlSpot> spots, Color lineColor, Color textColor) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w600,
            color: textColor.withValues(alpha: 0.6),
          ),
        ),
        const SizedBox(height: 4),
        Expanded(
          child: LineChart(
            LineChartData(
              gridData: const FlGridData(show: false),
              titlesData: const FlTitlesData(show: false),
              borderData: FlBorderData(show: false),
              lineTouchData: const LineTouchData(enabled: false),
              lineBarsData: [
                LineChartBarData(
                  spots: spots,
                  isCurved: true,
                  color: lineColor,
                  barWidth: 2,
                  dotData: const FlDotData(show: false),
                  belowBarData: BarAreaData(show: true, color: lineColor.withValues(alpha: 0.1)),
                ),
              ],
            ),
            // LineChart is an ImplicitlyAnimatedWidget with a 150ms default
            // swap animation between data updates. At live-streaming update
            // rates (every ~33ms here) that animation never finishes before
            // the next update arrives, forcing many extra native-side
            // (Skia) repaints per visible frame - this was the cause of an
            // explosive native-heap leak observed on-device. Disable it:
            // for a live feed we want instant updates, not interpolation.
            duration: Duration.zero,
          ),
        ),
      ],
    );
  }
}
