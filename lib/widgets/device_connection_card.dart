import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../theme/app_colors_enhanced.dart';
import '../hardware/ble/ble_service.dart';
import '../services/auth_service.dart';
import 'bubble_effects.dart';

/// Connect/disconnect card for the LiftRight BLE device. Shared by any
/// screen that needs to gate on a live sensor connection before proceeding
/// (e.g. `ExerciseTrackingScreen`, the pre-fatigue assessment screen).
class DeviceConnectionCard extends StatefulWidget {
  const DeviceConnectionCard({super.key, this.onConnected});

  /// Called once, right after a successful connect.
  final VoidCallback? onConnected;

  @override
  State<DeviceConnectionCard> createState() => _DeviceConnectionCardState();
}

class _DeviceConnectionCardState extends State<DeviceConnectionCard> {
  late BleSensorService _bleSensorService;
  bool _isScanning = false;
  bool _isConnecting = false;
  String _connectionStatus = 'Not connected';

  @override
  void initState() {
    super.initState();
    _bleSensorService = Provider.of<BleSensorService>(context, listen: false);
    _bleSensorService.statusStream.listen((status) {
      if (mounted) {
        setState(() => _connectionStatus = status);
      }
    });
  }

  Future<void> _handleDeviceConnection() async {
    if (_bleSensorService.isConnected) {
      await _bleSensorService.disconnect();
      return;
    }

    setState(() => _isScanning = true);

    try {
      final authService = Provider.of<AuthService>(context, listen: false);
      final userId = authService.currentUserId?.toString() ?? '1';

      setState(() {
        _isScanning = false;
        _isConnecting = true;
      });

      final success = await _bleSensorService.scanAndConnect(userId: userId);

      if (!mounted) return;

      setState(() => _isConnecting = false);

      if (success) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Successfully connected to ${_bleSensorService.connectedDeviceId}'),
          ),
        );
        widget.onConnected?.call();
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('No device found. Make sure it is powered on and nearby.'),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isScanning = false;
          _isConnecting = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Error: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDarkMode = Theme.of(context).brightness == Brightness.dark;
    final cardColor = isDarkMode ? const Color(0xFF1E1E1E) : Colors.white;
    final textColor = isDarkMode ? Colors.white : AppColorsEnhanced.darkText;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColorsEnhanced.borderGrey, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Device Connection',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: textColor),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: _bleSensorService.isConnected
                      ? AppColorsEnhanced.primaryRed.withValues(alpha: 0.1)
                      : isDarkMode
                      ? const Color(0xFF2A2A2A)
                      : AppColorsEnhanced.offWhite,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Icon(
                      _bleSensorService.isConnected ? Icons.bluetooth_connected : Icons.bluetooth,
                      size: 16,
                      color: _bleSensorService.isConnected
                          ? AppColorsEnhanced.primaryRed
                          : textColor.withValues(alpha: 0.6),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      _bleSensorService.isConnected ? 'Connected' : 'Disconnected',
                      style: TextStyle(
                        fontSize: 12,
                        color: _bleSensorService.isConnected
                            ? AppColorsEnhanced.primaryRed
                            : textColor.withValues(alpha: 0.6),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            _connectionStatus,
            style: TextStyle(fontSize: 12, color: textColor.withValues(alpha: 0.7)),
          ),
          if (_bleSensorService.connectedDeviceId != null) ...[
            const SizedBox(height: 8),
            Text(
              'Connected to: ${_bleSensorService.connectedDeviceId}',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppColorsEnhanced.primaryRed,
              ),
            ),
          ],
          const SizedBox(height: 16),
          BubbleButton(
            glowColor: AppColorsEnhanced.primaryRed,
            onPressed: _isScanning || _isConnecting ? null : _handleDeviceConnection,
            child: SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: null, // Handled by BubbleButton
                icon: Icon(
                  _bleSensorService.isConnected ? Icons.bluetooth_disabled : Icons.bluetooth_searching,
                  size: 18,
                ),
                label: Text(
                  _isScanning
                      ? 'Scanning...'
                      : _isConnecting
                      ? 'Connecting...'
                      : _bleSensorService.isConnected
                      ? 'Disconnect Device'
                      : 'Connect Device',
                ),
                style: FilledButton.styleFrom(
                  backgroundColor: _bleSensorService.isConnected
                      ? AppColorsEnhanced.errorRed
                      : AppColorsEnhanced.primaryRed,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
