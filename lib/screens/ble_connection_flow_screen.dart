import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../services/workflow_manager.dart';
import '../services/auth_service.dart';
import '../hardware/ble/ble_service.dart';
import '../services/accessibility_service.dart';
import '../theme/app_colors_enhanced.dart';

/// BLE Connection Flow Screen - Node: BLE Device Connection (Flowchart)
///
/// Implements device connection logic:
/// 1. Initiate scan for the LiftRight device
/// 2. Device Found? condition
///    - No: Loop back and continue scanning
///    - Yes: Generate connected status output, route to Node D

class BleConnectionFlowScreen extends StatefulWidget {
  const BleConnectionFlowScreen({super.key});

  @override
  State<BleConnectionFlowScreen> createState() =>
      _BleConnectionFlowScreenState();
}

class _BleConnectionFlowScreenState extends State<BleConnectionFlowScreen> {
  late WorkflowManager _workflowManager;
  late BleSensorService _bleSensorService;
  late AccessibilityService _accessibilityService;
  late AuthService _authService;

  bool _isScanning = false;
  int _scanAttempts = 0;
  static const int maxScanAttempts = 5;

  @override
  void initState() {
    super.initState();
    _workflowManager = Provider.of<WorkflowManager>(context, listen: false);
    _bleSensorService = Provider.of<BleSensorService>(context, listen: false);
    _accessibilityService = Provider.of<AccessibilityService>(
      context,
      listen: false,
    );
    _authService = Provider.of<AuthService>(context, listen: false);

    // Start scanning immediately
    _startScan();
  }

  /// Start scanning for the LiftRight device
  Future<void> _startScan() async {
    _accessibilityService.speak(
      'Starting scan for LiftRight device. Please wait.',
    );

    final userId = _authService.currentUserId?.toString() ?? '1';

    // Scan loop: Node BLE - Initiate Scan for LiftRight device
    while (_scanAttempts < maxScanAttempts) {
      setState(() {
        _isScanning = true;
        _scanAttempts++;
      });

      debugPrint('[BleConnection] Scan attempt $_scanAttempts/$maxScanAttempts');

      // Scan for device
      final deviceFound = await _bleSensorService.scanAndConnect(userId: userId);

      // Condition: Device Found?
      if (deviceFound) {
        // YES: Generate OUTPUT: Connected Status
        if (mounted) {
          setState(() {
            _isScanning = false;
          });

          _accessibilityService.speak(
            'Device found! Connected to ${_bleSensorService.connectedDeviceId}.',
          );

          // Route to Node D (Main Dashboard)
          _completeConnection();
        }
        return;
      } else {
        // NO: Loop back and continue scanning
        if (_scanAttempts < maxScanAttempts && mounted) {
          _accessibilityService.speak(
            'Device not found. Attempt ${_scanAttempts + 1}. Retrying...',
          );

          setState(() {
            _isScanning = true;
          });

          // Small delay before next scan
          await Future.delayed(const Duration(seconds: 2));
        }
      }
    }

    // Max attempts reached
    if (mounted) {
      setState(() {
        _isScanning = false;
      });

      _accessibilityService.speak(
        'Could not find the LiftRight device. Please check device and try again.',
      );

      _showScanFailedDialog();
    }
  }

  /// Complete connection and route back to dashboard
  void _completeConnection() {
    final connectionStatus = {
      'isConnected': _bleSensorService.isConnected,
      'deviceId': _bleSensorService.connectedDeviceId,
      'timestamp': DateTime.now(),
    };
    _workflowManager.completeDeviceConnection(connectionStatus);
  }

  /// Show scan failed dialog
  void _showScanFailedDialog() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Scan Failed'),
        content: const Text(
          'Could not find the LiftRight device after 5 attempts. '
          'Please ensure the device is powered on and nearby.',
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(context);
              _scanAttempts = 0;
              _startScan();
            },
            child: const Text('Try Again'),
          ),
          TextButton(
            onPressed: () {
              Navigator.pop(context);
              _workflowManager.returnToMainDashboard();
            },
            child: const Text('Cancel'),
          ),
        ],
      ),
    );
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
        title: const Text('Connect Device'),
        elevation: 0,
        backgroundColor: isDarkMode
            ? const Color(0xFF1E1E1E)
            : AppColorsEnhanced.primaryRed,
        automaticallyImplyLeading: false,
      ),
      body: SafeArea(
        child: Consumer<BleSensorService>(
          builder: (context, bleService, _) {
            return StreamBuilder<String>(
              stream: bleService.statusStream,
              builder: (context, statusSnapshot) {
                final statusText = statusSnapshot.data ?? 'Idle';

                return Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        // Scanning Status
                        if (_isScanning) ...[
                          const SizedBox(height: 40),
                          Container(
                            padding: const EdgeInsets.all(24),
                            decoration: BoxDecoration(
                              color: AppColorsEnhanced.primaryRed.withAlpha(25),
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: Column(
                              children: [
                                const CircularProgressIndicator(),
                                const SizedBox(height: 24),
                                Text(
                                  'Scanning for Device',
                                  style: Theme.of(context)
                                      .textTheme
                                      .titleMedium
                                      ?.copyWith(
                                        fontWeight: FontWeight.bold,
                                      ),
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  statusText,
                                  textAlign: TextAlign.center,
                                  style:
                                      Theme.of(context).textTheme.bodyMedium,
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  'Attempt $_scanAttempts/$maxScanAttempts',
                                  style: Theme.of(context).textTheme.labelSmall,
                                ),
                              ],
                            ),
                          ),
                        ] else if (bleService.isConnected) ...[
                          // Connected
                          const SizedBox(height: 40),
                          Container(
                            padding: const EdgeInsets.all(24),
                            decoration: BoxDecoration(
                              color: Colors.green.withAlpha(25),
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: Colors.green,
                                width: 2,
                              ),
                            ),
                            child: Column(
                              children: [
                                const Icon(
                                  Icons.check_circle,
                                  size: 64,
                                  color: Colors.green,
                                ),
                                const SizedBox(height: 24),
                                Text(
                                  'Device Connected',
                                  style: Theme.of(context)
                                      .textTheme
                                      .titleMedium
                                      ?.copyWith(
                                        fontWeight: FontWeight.bold,
                                      ),
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  'OUTPUT: Connected Status',
                                  style: Theme.of(context).textTheme.labelSmall,
                                ),
                                const SizedBox(height: 12),
                                Container(
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: isDarkMode
                                        ? const Color(0xFF2A2A2A)
                                        : Colors.grey[100],
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Device: ${bleService.connectedDeviceId}',
                                        style: const TextStyle(
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                      Text('Status: $statusText'),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ] else ...[
                          // Not Connected
                          const SizedBox(height: 40),
                          Container(
                            padding: const EdgeInsets.all(24),
                            decoration: BoxDecoration(
                              color: Colors.orange.withAlpha(25),
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: Column(
                              children: [
                                const Icon(
                                  Icons.bluetooth_disabled,
                                  size: 64,
                                  color: Colors.orange,
                                ),
                                const SizedBox(height: 24),
                                Text(
                                  'No Device Connected',
                                  style: Theme.of(context)
                                      .textTheme
                                      .titleMedium
                                      ?.copyWith(
                                        fontWeight: FontWeight.bold,
                                      ),
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  statusText,
                                  textAlign: TextAlign.center,
                                ),
                              ],
                            ),
                          ),
                        ],
                        const SizedBox(height: 40),

                        // Action Buttons
                        SizedBox(
                          width: double.infinity,
                          height: 50,
                          child: ElevatedButton.icon(
                            onPressed: _isScanning
                                ? null
                                : () async {
                                    _scanAttempts = 0;
                                    _startScan();
                                  },
                            icon: const Icon(Icons.bluetooth_searching),
                            label: _isScanning
                                ? const Text('Scanning...')
                                : const Text('Start Scan'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColorsEnhanced.primaryRed,
                              disabledBackgroundColor: Colors.grey,
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),

                        if (bleService.isConnected)
                          SizedBox(
                            width: double.infinity,
                            height: 50,
                            child: ElevatedButton.icon(
                              onPressed: () {
                                _completeConnection();
                              },
                              icon: const Icon(Icons.arrow_forward),
                              label: const Text('Continue to Dashboard'),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.green,
                              ),
                            ),
                          ),
                        if (!bleService.isConnected)
                          SizedBox(
                            width: double.infinity,
                            height: 50,
                            child: OutlinedButton.icon(
                              onPressed: () {
                                _workflowManager.returnToMainDashboard();
                              },
                              icon: const Icon(Icons.cancel),
                              label: const Text('Cancel'),
                            ),
                          ),
                      ],
                    ), // Closes Column
                  ), // Closes SingleChildScrollView
                ); // Closes Center
              },
            );
          }, // Closes builder
        ), // Closes Consumer
      ), // Closes SafeArea
    ); // Closes Scaffold
  }
}
