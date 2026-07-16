import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../theme/app_colors_enhanced.dart';
import '../hardware/ble/ble_service.dart';

class LiveTelemetryScreen extends StatefulWidget {
  const LiveTelemetryScreen({super.key});

  @override
  State<LiveTelemetryScreen> createState() => _LiveTelemetryScreenState();
}

class _LiveTelemetryScreenState extends State<LiveTelemetryScreen>
    with TickerProviderStateMixin {
  late AnimationController _pulseController;
  Map<String, dynamic> _telemetry = const {};

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      duration: const Duration(milliseconds: 1500),
      vsync: this,
    )..repeat();
  }

  @override
  void dispose() {
    _pulseController.dispose();
    super.dispose();
  }

  double _val(String key) => (_telemetry[key] as num?)?.toDouble() ?? 0.0;
  bool _flexing(String key) => (_telemetry[key] as int?) == 1;

  @override
  Widget build(BuildContext context) {
    final isDarkMode = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDarkMode
        ? const Color(0xFF121212)
        : AppColorsEnhanced.offWhite;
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
        title: Text(
          'Live Telemetry',
          style: TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.bold,
            color: textColor,
          ),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.all(12.0),
            child: Center(
              child: ScaleTransition(
                scale: Tween<double>(begin: 1.0, end: 1.2).animate(
                  CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
                ),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: AppColorsEnhanced.successGreen.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: AppColorsEnhanced.successGreen.withValues(alpha: 0.3),
                      width: 1,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: AppColorsEnhanced.successGreen,
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'LIVE',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: AppColorsEnhanced.successGreen,
                          letterSpacing: 1.0,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: StreamBuilder<Map<String, dynamic>>(
          stream: context.read<BleSensorService>().sensorDataStream,
          builder: (context, snapshot) {
            if (snapshot.hasData) {
              _telemetry = snapshot.data!;
            }

            return SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildConnectionStatus(textColor, isDarkMode),
                  const SizedBox(height: 24),
                  _buildUnitSection(
                    'Master Unit',
                    'master',
                    textColor,
                    isDarkMode,
                  ),
                  const SizedBox(height: 24),
                  _buildUnitSection(
                    'Slave Unit',
                    'slave',
                    textColor,
                    isDarkMode,
                  ),
                  const SizedBox(height: 24),
                  _buildMetadataCard(textColor, isDarkMode),
                  const SizedBox(height: 32),
                  _buildActionButtons(context, textColor),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildConnectionStatus(Color textColor, bool isDarkMode) {
    final bleSensorService = context.read<BleSensorService>();
    final isConnected = bleSensorService.isConnected;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: isConnected
              ? [
                  AppColorsEnhanced.successGreen.withValues(alpha: 0.1),
                  AppColorsEnhanced.successGreen.withValues(alpha: 0.05),
                ]
              : [
                  AppColorsEnhanced.errorRed.withValues(alpha: 0.1),
                  AppColorsEnhanced.errorRed.withValues(alpha: 0.05),
                ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isConnected
              ? AppColorsEnhanced.successGreen.withValues(alpha: 0.2)
              : AppColorsEnhanced.errorRed.withValues(alpha: 0.2),
          width: 1,
        ),
      ),
      child: Row(
        children: [
          Icon(
            isConnected ? Icons.bluetooth_connected : Icons.bluetooth_disabled,
            color: isConnected
                ? AppColorsEnhanced.successGreen
                : AppColorsEnhanced.errorRed,
            size: 24,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isConnected ? 'Connected' : 'Disconnected',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: isConnected
                        ? AppColorsEnhanced.successGreen
                        : AppColorsEnhanced.errorRed,
                  ),
                ),
                Text(
                  isConnected
                      ? 'Receiving sensor data in real-time'
                      : 'Waiting for device connection',
                  style: TextStyle(
                    fontSize: 12,
                    color: textColor.withValues(alpha: 0.6),
                  ),
                ),
              ],
            ),
          ),
          if (isConnected)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: AppColorsEnhanced.successGreen.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                'Buffered: ${context.read<BleSensorService>().bufferedReadingsCount}',
                style: TextStyle(
                  fontSize: 11,
                  color: AppColorsEnhanced.successGreen,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildUnitSection(
    String title,
    String prefix,
    Color textColor,
    bool isDarkMode,
  ) {
    final flexing = _flexing('${prefix}_flexing');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            _buildSectionHeader(title, textColor),
            const Spacer(),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: flexing
                    ? AppColorsEnhanced.primaryRed.withValues(alpha: 0.15)
                    : AppColorsEnhanced.borderGrey.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                flexing ? 'FLEXING' : 'RELAXED',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                  color: flexing
                      ? AppColorsEnhanced.primaryRed
                      : textColor.withValues(alpha: 0.6),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        _buildMetricsGrid([
          _buildMetricCard(
            'EMG Envelope',
            _val('${prefix}_emg_envelope').toStringAsFixed(0),
            Icons.bolt,
            textColor,
            isDarkMode,
            isPrimary: true,
          ),
          _buildMetricCard(
            'Joint Angle',
            '${_val('${prefix}_joint_angle').toStringAsFixed(1)}°',
            Icons.architecture,
            textColor,
            isDarkMode,
            isPrimary: true,
          ),
          _buildMetricCard(
            'IMU1 Roll/Pitch/Yaw',
            '${_val('${prefix}_imu1_roll').toStringAsFixed(0)}/'
                '${_val('${prefix}_imu1_pitch').toStringAsFixed(0)}/'
                '${_val('${prefix}_imu1_yaw').toStringAsFixed(0)}°',
            Icons.rotate_right,
            textColor,
            isDarkMode,
          ),
          _buildMetricCard(
            'IMU2 Roll/Pitch/Yaw',
            '${_val('${prefix}_imu2_roll').toStringAsFixed(0)}/'
                '${_val('${prefix}_imu2_pitch').toStringAsFixed(0)}/'
                '${_val('${prefix}_imu2_yaw').toStringAsFixed(0)}°',
            Icons.threed_rotation,
            textColor,
            isDarkMode,
          ),
        ]),
      ],
    );
  }

  Widget _buildSectionHeader(String title, Color textColor) {
    return Text(
      title,
      style: TextStyle(
        fontSize: 18,
        fontWeight: FontWeight.bold,
        color: textColor,
        letterSpacing: 0.5,
      ),
    );
  }

  Widget _buildMetricsGrid(List<Widget> children) {
    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 12,
      crossAxisSpacing: 12,
      childAspectRatio: 1.3,
      children: children,
    );
  }

  Widget _buildMetricCard(
    String label,
    String value,
    IconData icon,
    Color textColor,
    bool isDarkMode, {
    bool isPrimary = false,
  }) {
    final cardColor = isDarkMode ? const Color(0xFF1E1E1E) : Colors.white;
    final accentColor = isPrimary
        ? AppColorsEnhanced.primaryRed
        : AppColorsEnhanced.accentBlue;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isPrimary
              ? accentColor.withValues(alpha: 0.2)
              : AppColorsEnhanced.borderGrey.withValues(alpha: 0.2),
          width: isPrimary ? 2 : 1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: accentColor.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(
                  icon,
                  size: 16,
                  color: accentColor,
                ),
              ),
              const Spacer(),
              if (isPrimary)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: accentColor.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    'PRIMARY',
                    style: TextStyle(
                      fontSize: 9,
                      color: accentColor,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 0.5,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              color: textColor.withValues(alpha: 0.6),
              fontWeight: FontWeight.w500,
              letterSpacing: 0.3,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            value,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: textColor,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMetadataCard(Color textColor, bool isDarkMode) {
    final cardColor = isDarkMode ? const Color(0xFF1E1E1E) : Colors.white;
    final seq = (_telemetry['seq'] as int?) ?? 0;
    final timestamp = DateTime.now();

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: AppColorsEnhanced.borderGrey.withValues(alpha: 0.2),
          width: 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Session Metadata',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.bold,
              color: textColor,
            ),
          ),
          const SizedBox(height: 12),
          _buildMetadataRow(
            'Last Update',
            '${timestamp.hour.toString().padLeft(2, '0')}:${timestamp.minute.toString().padLeft(2, '0')}:${timestamp.second.toString().padLeft(2, '0')}',
            Icons.access_time,
            textColor,
          ),
          const SizedBox(height: 8),
          _buildMetadataRow(
            'Packet Sequence',
            '#$seq',
            Icons.numbers,
            textColor,
          ),
          const SizedBox(height: 8),
          _buildMetadataRow(
            'Notify Rate',
            '100 Hz (10ms)',
            Icons.speed,
            textColor,
          ),
        ],
      ),
    );
  }

  Widget _buildMetadataRow(
    String label,
    String value,
    IconData icon,
    Color textColor,
  ) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Row(
          children: [
            Icon(icon, size: 16, color: AppColorsEnhanced.accentBlue),
            const SizedBox(width: 8),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                color: textColor.withValues(alpha: 0.7),
              ),
            ),
          ],
        ),
        Text(
          value,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: textColor,
          ),
        ),
      ],
    );
  }

  Widget _buildActionButtons(BuildContext context, Color textColor) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FilledButton(
          onPressed: () => _handleCompleteExercise(context),
          style: FilledButton.styleFrom(
            padding: const EdgeInsets.symmetric(vertical: 16),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            backgroundColor: AppColorsEnhanced.successGreen,
          ),
          child: const Text(
            'COMPLETE EXERCISE',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.5,
            ),
          ),
        ),
        const SizedBox(height: 12),
        OutlinedButton(
          onPressed: () => Navigator.pop(context),
          style: OutlinedButton.styleFrom(
            padding: const EdgeInsets.symmetric(vertical: 16),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            side: BorderSide(
              color: AppColorsEnhanced.borderGrey,
              width: 1,
            ),
          ),
          child: Text(
            'PAUSE RECORDING',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.5,
              color: textColor,
            ),
          ),
        ),
      ],
    );
  }

  void _handleCompleteExercise(BuildContext context) {
    final bleSensorService = context.read<BleSensorService>();

    // Flush any remaining buffered data
    bleSensorService.flushNow();

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('✅ Exercise completed! Telemetry recorded.'),
        duration: Duration(seconds: 2),
      ),
    );

    // Navigate back to finish set screen
    Future.delayed(const Duration(seconds: 1), () {
      Navigator.of(context).pushNamedAndRemoveUntil('/finish-set', (route) => false);
    });
  }
}
