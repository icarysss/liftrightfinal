/// BLE Data Models
library;

/// One unit's sensor data, decoded from the firmware's packed `SensorPacket`
/// struct (EMG + Madgwick-fused dual-IMU orientation + joint angle, plus the
/// raw accel/gyro samples that orientation was fused from). unitId: 0 =
/// master, 1 = slave. imu1 = anchor segment, imu2 = mover segment - accel in
/// g, gyro in deg/s, both in each sensor's own body frame (see the firmware's
/// SensorPacket comment). Carrying the raw samples (not just the fused
/// quaternion/jointAngle) is what lets jointAngle be recomputed offline from
/// scratch instead of only trusting the on-device scalar.
class SensorPacketReading {
  final int unitId;
  final int timestampMs;
  final int emgRaw;
  final int emgNotched;
  final int emgEnvelope;
  final bool flexing;
  final double imu1Roll, imu1Pitch, imu1Yaw;
  final double imu1Q0, imu1Q1, imu1Q2, imu1Q3;
  final double imu2Roll, imu2Pitch, imu2Yaw;
  final double imu2Q0, imu2Q1, imu2Q2, imu2Q3;
  final double jointAngle;
  final double imu1Ax, imu1Ay, imu1Az;
  final double imu1Gx, imu1Gy, imu1Gz;
  final double imu2Ax, imu2Ay, imu2Az;
  final double imu2Gx, imu2Gy, imu2Gz;

  const SensorPacketReading({
    required this.unitId,
    required this.timestampMs,
    required this.emgRaw,
    required this.emgNotched,
    required this.emgEnvelope,
    required this.flexing,
    required this.imu1Roll,
    required this.imu1Pitch,
    required this.imu1Yaw,
    required this.imu1Q0,
    required this.imu1Q1,
    required this.imu1Q2,
    required this.imu1Q3,
    required this.imu2Roll,
    required this.imu2Pitch,
    required this.imu2Yaw,
    required this.imu2Q0,
    required this.imu2Q1,
    required this.imu2Q2,
    required this.imu2Q3,
    required this.jointAngle,
    required this.imu1Ax,
    required this.imu1Ay,
    required this.imu1Az,
    required this.imu1Gx,
    required this.imu1Gy,
    required this.imu1Gz,
    required this.imu2Ax,
    required this.imu2Ay,
    required this.imu2Az,
    required this.imu2Gx,
    required this.imu2Gy,
    required this.imu2Gz,
  });
}

/// Decoded `CombinedPacket` notified by the Master over BLE: a sequence
/// number plus the Master's own reading and the latest reading relayed
/// from the Slave over ESP-NOW.
class CombinedTelemetry {
  final int seq;
  final SensorPacketReading master;
  final SensorPacketReading slave;

  const CombinedTelemetry({
    required this.seq,
    required this.master,
    required this.slave,
  });
}

/// Discovered BLE device information
class BleDevice {
  final String id;
  final String name;
  final int rssi;
  final DateTime discoveredAt;

  bool get isSensor => name.contains('LiftRight-Sensor') || name.contains('ESP32');

  int get signalStrength {
    if (rssi >= -30) return 100;
    if (rssi <= -100) return 0;
    return ((rssi + 100) * 2).clamp(0, 100).toInt();
  }

  BleDevice({
    required this.id,
    required this.name,
    required this.rssi,
    DateTime? discoveredAt,
  }) : discoveredAt = discoveredAt ?? DateTime.now();

  @override
  String toString() => 'BleDevice($name, signal: $signalStrength%)';
}

/// Connected BLE device information
class ConnectedBleDevice {
  final String id;
  final String name;
  final bool isConnected;
  final DateTime connectedAt;
  
  final String? firmwareVersion;
  final String? modelNumber;
  
  final bool imuActive;
  final bool emgActive;
  final int currentImuRate;
  final int currentEmgRate;
  final int emgChannels;
  
  final int rssi;
  final int mtu;

  int get connectionDuration => DateTime.now().difference(connectedAt).inSeconds;

  ConnectedBleDevice({
    required this.id,
    required this.name,
    required this.isConnected,
    DateTime? connectedAt,
    this.firmwareVersion,
    this.modelNumber,
    this.imuActive = false,
    this.emgActive = false,
    this.currentImuRate = 20,
    this.currentEmgRate = 500,
    this.emgChannels = 3,
    this.rssi = -100,
    this.mtu = 23,
  }) : connectedAt = connectedAt ?? DateTime.now();

  @override
  String toString() => 'ConnectedBleDevice($name, connected: $connectionDuration seconds)';
}

/// BLE connection state
enum BleConnectionState {
  disconnected,
  connecting,
  connected,
  disconnecting,
  error,
}

/// Device status
class BleDeviceStatus {
  final BleConnectionState connectionState;
  final String? errorMessage;
  final bool isSyncing;
  final int bufferedReadings;
  final DateTime lastUpdateTime;

  BleDeviceStatus({
    required this.connectionState,
    this.errorMessage,
    this.isSyncing = false,
    this.bufferedReadings = 0,
    DateTime? lastUpdateTime,
  }) : lastUpdateTime = lastUpdateTime ?? DateTime.now();

  @override
  String toString() => 'BleDeviceStatus($connectionState)';
}

/// Scan result
class BleScanResult {
  final List<BleDevice> devices;
  final bool isScanning;
  final DateTime scanStartTime;

  List<BleDevice> get sensorDevices => devices.where((d) => d.isSensor).toList();
  List<BleDevice> get sortedBySignal {
    final sorted = [...devices];
    sorted.sort((a, b) => b.signalStrength.compareTo(a.signalStrength));
    return sorted;
  }

  BleScanResult({
    required this.devices,
    this.isScanning = false,
    DateTime? scanStartTime,
  }) : scanStartTime = scanStartTime ?? DateTime.now();

  @override
  String toString() => 'BleScanResult(${devices.length} devices)';
}
