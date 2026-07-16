import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../services/workflow_manager.dart';
import '../theme/app_colors_enhanced.dart';

/// Main Dashboard Screen - Node A/D (Flowchart Entry Point)
/// 
/// Primary navigation hub for the application.
/// Routes to:
/// - CONNECT DEVICE (BLE Connection)
/// - SELECT SPECIFIC EXERCISE (Readiness Assessment)
/// - STATS DASHBOARD (Post-workout analysis)
/// - EXIT LIFTRIGHT

class MainDashboardScreen extends StatefulWidget {
  const MainDashboardScreen({super.key});

  @override
  State<MainDashboardScreen> createState() => _MainDashboardScreenState();
}

class _MainDashboardScreenState extends State<MainDashboardScreen> {
  late WorkflowManager _workflowManager;
  String? _connectedDeviceStatus;

  @override
  void initState() {
    super.initState();
    _workflowManager = Provider.of<WorkflowManager>(
      context,
      listen: false,
    );

    // Load connection status from session data
    _checkConnectedDevice();
  }

  void _checkConnectedDevice() {
    final connectedDevice = _workflowManager.getSessionData('connectedDevice');
    if (connectedDevice != null) {
      setState(() {
        _connectedDeviceStatus = connectedDevice['deviceName'] ?? 'Connected Device';
      });
    }
  }

  /// Handle "Connect Device" button tap
  void _onConnectDevice() {
    _workflowManager.navigateToDeviceConnection();
  }

  /// Handle "Select Exercise" button tap
  void _onSelectExercise() {
    _workflowManager.navigateToReadinessAssessment();
  }

  /// Handle "Stats Dashboard" button tap
  void _onStatsDashboard() {
    _workflowManager.navigateToStats();
  }

  /// Handle "Exit" button tap
  void _onExit() {
    _showExitConfirmation();
  }

  /// Show exit confirmation dialog
  void _showExitConfirmation() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Done using app?'),
        content: const Text('Are you sure you want to exit LiftRight?'),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(context);
            },
            child: const Text('No'),
          ),
          TextButton(
            onPressed: () {
              _workflowManager.exitApplication();
              // Exit app or navigate to appropriate screen
              Navigator.of(context).popUntil((route) => route.isFirst);
            },
            child: const Text('Yes'),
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
        title: const Text('LiftRight Dashboard'),
        elevation: 0,
        backgroundColor: isDarkMode
            ? const Color(0xFF1E1E1E)
            : AppColorsEnhanced.primaryRed,
        centerTitle: true,
        actions: [
          if (_connectedDeviceStatus != null)
            Padding(
              padding: const EdgeInsets.all(16.0),
              child: Center(
                child: Text(
                  '✓ $_connectedDeviceStatus',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                  ),
                ),
              ),
            ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                // Welcome Header
                Text(
                  'LIFTRIGHT',
                  style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: AppColorsEnhanced.primaryRed,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  'Select Main Dashboard Options',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: isDarkMode ? Colors.grey[400] : Colors.grey[600],
                  ),
                ),
                const SizedBox(height: 50),

                // Option 1: Connect Device
                _buildDashboardButton(
                  context: context,
                  icon: Icons.bluetooth_connected,
                  title: 'CONNECT DEVICE',
                  subtitle: 'Pair with ESP32 Wearable',
                  status: _connectedDeviceStatus,
                  onTap: _onConnectDevice,
                  isDarkMode: isDarkMode,
                ),
                const SizedBox(height: 20),

                // Option 2: Select Exercise
                _buildDashboardButton(
                  context: context,
                  icon: Icons.fitness_center,
                  title: 'SELECT SPECIFIC EXERCISE',
                  subtitle: 'Start Workout with Readiness Check',
                  onTap: _onSelectExercise,
                  isDarkMode: isDarkMode,
                ),
                const SizedBox(height: 20),

                // Option 3: Stats Dashboard
                _buildDashboardButton(
                  context: context,
                  icon: Icons.assessment,
                  title: 'STATS DASHBOARD',
                  subtitle: 'View Performance & Analytics',
                  onTap: _onStatsDashboard,
                  isDarkMode: isDarkMode,
                ),
                const SizedBox(height: 50),

                // Exit Button
                SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: ElevatedButton.icon(
                    onPressed: _onExit,
                    icon: const Icon(Icons.exit_to_app),
                    label: const Text('EXIT LIFTRIGHT'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.redAccent,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildDashboardButton({
    required BuildContext context,
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
    required bool isDarkMode,
    String? status,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          color: isDarkMode
              ? const Color(0xFF2A2A2A)
              : AppColorsEnhanced.offWhite,
          border: Border.all(
            color: isDarkMode
                ? Colors.grey[700]!
                : Colors.grey[300]!,
            width: 1,
          ),
          boxShadow: [
            BoxShadow(
              color: AppColorsEnhanced.primaryRed.withAlpha(25),
              blurRadius: 8,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColorsEnhanced.primaryRed.withAlpha(25),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    icon,
                    color: AppColorsEnhanced.primaryRed,
                    size: 28,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      if (status != null)
                        Text(
                          status,
                          style: TextStyle(
                            color: Colors.green,
                            fontSize: 12,
                          ),
                        ),
                    ],
                  ),
                ),
                Icon(
                  Icons.arrow_forward_ios,
                  color: AppColorsEnhanced.primaryRed,
                  size: 20,
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              subtitle,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: isDarkMode ? Colors.grey[400] : Colors.grey[600],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
