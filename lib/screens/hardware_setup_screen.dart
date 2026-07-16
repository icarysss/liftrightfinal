import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../theme/app_colors_enhanced.dart';
import '../hardware/ble/ble_service.dart';
import 'calibration_screen.dart';

class HardwareSetupScreen extends StatefulWidget {
  const HardwareSetupScreen({super.key});

  @override
  State<HardwareSetupScreen> createState() => _HardwareSetupScreenState();
}

class _HardwareSetupScreenState extends State<HardwareSetupScreen>
    with SingleTickerProviderStateMixin {
  late AnimationController _animationController;
  bool _isCalibrated = false;

  @override
  void initState() {
    super.initState();
    _animationController = AnimationController(
      duration: const Duration(milliseconds: 800),
      vsync: this,
    );
    _animationController.forward();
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
          'Hardware Setup',
          style: TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.bold,
            color: textColor,
          ),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildHeader(textColor),
              const SizedBox(height: 32),
              _buildConnectivityCheck(textColor, isDarkMode),
              const SizedBox(height: 28),
              _buildCalibrationSection(textColor, isDarkMode),
              const SizedBox(height: 28),
              _buildDeviceStatusCard(textColor, isDarkMode),
              const SizedBox(height: 40),
              _buildActionButtons(context, textColor),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(Color textColor) {
    return FadeTransition(
      opacity: Tween<double>(begin: 0.0, end: 1.0).animate(
        CurvedAnimation(parent: _animationController, curve: Curves.easeIn),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Pre-Exercise Validation',
            style: TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.w800,
              color: AppColorsEnhanced.primaryRed,
              height: 1.2,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Let\'s verify your hardware is ready',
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

  Widget _buildConnectivityCheck(Color textColor, bool isDarkMode) {
    final bleSensorService = context.read<BleSensorService>();
    final cardColor = isDarkMode ? const Color(0xFF1E1E1E) : Colors.white;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: AppColorsEnhanced.borderGrey.withValues(alpha: 0.3),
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
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppColorsEnhanced.primaryRed.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(
                  Icons.bluetooth,
                  color: AppColorsEnhanced.primaryRed,
                  size: 24,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Device Connectivity',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: textColor,
                      ),
                    ),
                    Text(
                      'BLE sensor connection status',
                      style: TextStyle(
                        fontSize: 12,
                        color: textColor.withValues(alpha: 0.6),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          StreamBuilder<String>(
            stream: bleSensorService.statusStream,
            builder: (context, snapshot) {
              final statusMsg = snapshot.data ?? 'Idle';
              final isConnected = bleSensorService.isConnected;

              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: isConnected
                          ? AppColorsEnhanced.successGreen.withValues(alpha: 0.1)
                          : AppColorsEnhanced.errorRed.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: isConnected
                            ? AppColorsEnhanced.successGreen.withValues(alpha: 0.3)
                            : AppColorsEnhanced.errorRed.withValues(alpha: 0.3),
                        width: 1,
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          isConnected
                              ? Icons.check_circle
                              : Icons.error_outline,
                          size: 18,
                          color: isConnected
                              ? AppColorsEnhanced.successGreen
                              : AppColorsEnhanced.errorRed,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            statusMsg,
                            style: TextStyle(
                              fontSize: 13,
                              color: isConnected
                                  ? AppColorsEnhanced.successGreen
                                  : AppColorsEnhanced.errorRed,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Signal Quality',
                        style: TextStyle(
                          fontSize: 12,
                          color: textColor.withValues(alpha: 0.6),
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      if (isConnected)
                        Row(
                          children: [
                            Icon(
                              Icons.signal_cellular_4_bar,
                              size: 16,
                              color: AppColorsEnhanced.successGreen,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              'Excellent',
                              style: TextStyle(
                                fontSize: 12,
                                color: AppColorsEnhanced.successGreen,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        )
                      else
                        Text(
                          'No Connection',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColorsEnhanced.errorRed,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                    ],
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildCalibrationSection(Color textColor, bool isDarkMode) {
    final cardColor = isDarkMode ? const Color(0xFF1E1E1E) : Colors.white;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: AppColorsEnhanced.borderGrey.withValues(alpha: 0.3),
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
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: _isCalibrated
                      ? AppColorsEnhanced.successGreen.withValues(alpha: 0.1)
                      : AppColorsEnhanced.accentBlue.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(
                  _isCalibrated ? Icons.check_circle : Icons.build_circle,
                  color: _isCalibrated
                      ? AppColorsEnhanced.successGreen
                      : AppColorsEnhanced.accentBlue,
                  size: 24,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Sensor Calibration',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: textColor,
                      ),
                    ),
                    Text(
                      _isCalibrated
                          ? 'Calibration complete ✓'
                          : 'Initialize sensor offsets',
                      style: TextStyle(
                        fontSize: 12,
                        color: textColor.withValues(alpha: 0.6),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: _isCalibrated
                  ? AppColorsEnhanced.successGreen.withValues(alpha: 0.1)
                  : AppColorsEnhanced.warningYellow.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: _isCalibrated
                    ? AppColorsEnhanced.successGreen.withValues(alpha: 0.3)
                    : AppColorsEnhanced.warningYellow.withValues(alpha: 0.3),
                width: 1,
              ),
            ),
            child: Text(
              _isCalibrated
                  ? '✓ Sensor ready for use'
                  : '⚠ Please calibrate before exercise',
              style: TextStyle(
                fontSize: 13,
                color: _isCalibrated
                    ? AppColorsEnhanced.successGreen
                    : AppColorsEnhanced.warningYellow,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _startCalibration,
            style: FilledButton.styleFrom(
              backgroundColor: AppColorsEnhanced.accentBlue,
              padding: const EdgeInsets.symmetric(vertical: 12),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            child: Text(
              _isCalibrated ? 'Recalibrate Sensor' : 'Start Calibration',
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDeviceStatusCard(Color textColor, bool isDarkMode) {
    final bleSensorService = context.read<BleSensorService>();
    final cardColor = isDarkMode ? const Color(0xFF1E1E1E) : Colors.white;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: AppColorsEnhanced.primaryRed.withValues(alpha: 0.1),
          width: 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Device Status Summary',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.bold,
              color: textColor,
            ),
          ),
          const SizedBox(height: 12),
          _buildStatusRow(
            'Connection',
            bleSensorService.isConnected ? '✓ Connected' : '✗ Disconnected',
            bleSensorService.isConnected,
            textColor,
          ),
          const SizedBox(height: 10),
          _buildStatusRow(
            'Calibration',
            _isCalibrated ? '✓ Calibrated' : '✗ Not Calibrated',
            _isCalibrated,
            textColor,
          ),
          const SizedBox(height: 10),
          _buildStatusRow(
            'Buffered Readings',
            '${bleSensorService.bufferedReadingsCount} readings',
            bleSensorService.bufferedReadingsCount > 0,
            textColor,
          ),
        ],
      ),
    );
  }

  Widget _buildStatusRow(
    String label,
    String value,
    bool isActive,
    Color textColor,
  ) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 12,
            color: textColor.withValues(alpha: 0.7),
            fontWeight: FontWeight.w500,
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: isActive
                ? AppColorsEnhanced.successGreen.withValues(alpha: 0.1)
                : AppColorsEnhanced.errorRed.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Text(
            value,
            style: TextStyle(
              fontSize: 12,
              color: isActive
                  ? AppColorsEnhanced.successGreen
                  : AppColorsEnhanced.errorRed,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildActionButtons(BuildContext context, Color textColor) {
    final bleSensorService = context.read<BleSensorService>();
    final isReady = bleSensorService.isConnected && _isCalibrated;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FilledButton(
          onPressed: isReady ? () => _handleProceed(context) : null,
          style: FilledButton.styleFrom(
            padding: const EdgeInsets.symmetric(vertical: 16),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            backgroundColor: AppColorsEnhanced.primaryRed,
          ),
          child: const Text(
            'PROCEED TO EXERCISE',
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
            'BACK',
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

  /// Pushes the real BLE-driven calibration flow (CalibrationScreen) and
  /// waits for it to report back. `true` means the user completed the full
  /// hold-straight -> bend -> countdown flow (see that screen's doc comment
  /// for why that's the best signal available - the firmware has no ack).
  Future<void> _startCalibration() async {
    final result = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => const CalibrationScreen()),
    );

    if (result == true && mounted) {
      setState(() => _isCalibrated = true);
    }
  }

  void _handleProceed(BuildContext context) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Hardware validated! Proceeding to live tracking...'),
        duration: Duration(seconds: 2),
      ),
    );

    // Navigate to live telemetry screen
    Navigator.of(context).pushNamed('/live-telemetry');
  }
}
