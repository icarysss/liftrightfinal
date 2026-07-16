/// BLE Constants and Configuration
library;

class BleConstants {
  // Device advertising name (must match DEVICE_NAME in the Master firmware)
  static const String deviceName = 'LiftRight';

  // Service & Characteristic UUIDs (must match the Master firmware's
  // SERVICE_UUID / TELEMETRY_CHAR_UUID / CONTROL_CHAR_UUID)
  static const String serviceUuid = '8f3b8f00-0a1b-4e9a-9c2e-7a9f3a0c1001';
  static const String imuCharacteristicUuid = '8f3b8f00-0a1b-4e9a-9c2e-7a9f3a0c1002';
  static const String controlCharacteristicUuid = '8f3b8f00-0a1b-4e9a-9c2e-7a9f3a0c1003';

  // Data Format — must match the firmware's packed SensorPacket /
  // CombinedPacket structs (see Master/Slave .ino WIRE PACKET FORMAT):
  //   SensorPacket = 126 bytes (unitId, timestamp, 3x emg int32, flexing,
  //     15 floats: imu1 roll/pitch/yaw/quat, imu2 roll/pitch/yaw/quat, jointAngle,
  //     + 12 raw floats: imu1 ax/ay/az/gx/gy/gz, imu2 ax/ay/az/gx/gy/gz)
  //   CombinedPacket = 4-byte seq + master SensorPacket + slave SensorPacket
  static const int sensorPacketSize = 126;
  static const int combinedPacketSize = 4 + sensorPacketSize * 2; // 256 bytes

  // Requested ATT MTU so the 256-byte notification fits in a single packet
  // (default MTU of 23 only allows 20 usable bytes; a 256-byte payload needs
  // MTU >= 259 to fit — 256 bytes of ATT payload + 3-byte ATT header).
  static const int requestedMtu = 512;

  // Minimum MTU actually required for the 256-byte notification to arrive
  // whole. If the platform/peripheral only grants less than this, the
  // notification gets truncated - callers should surface a clear warning
  // rather than silently parsing garbage/short packets.
  static const int minUsableMtu = 259;

  // Control characteristic command format - 2 bytes [target, state], must
  // match CMD_TARGET_* in the Master firmware's onWrite handler. Motor
  // targets (0-2) use `state` as on/off; calibrate targets (3-5) ignore it.
  static const int cmdTargetMotorMaster = 0;
  static const int cmdTargetMotorSlave = 1;
  static const int cmdTargetMotorBoth = 2;
  static const int cmdTargetCalibrateMaster = 3;
  static const int cmdTargetCalibrateSlave = 4;
  static const int cmdTargetCalibrateBoth = 5;

  // FIRM - Bend-phase window, must match the firmware's HINGE_CAL_MS
  // exactly. The firmware only starts this window AFTER its own settle
  // phase locks the "straight" zero (see settleFallbackMs below), so the
  // app's bend countdown must start from the settle->bend transition, not
  // from when the calibrate write was sent. If HINGE_CAL_MS changes on the
  // firmware side, update this too.
  static const int bendWindowMs = 5000;

  // BEST-EFFORT GUESS, NOT A GUARANTEE - tune by hand if real-world timing
  // looks off. The firmware's settle phase (CAL_SETTLE) waits for genuine
  // stillness on both IMUs before locking the straight-zero: as little as
  // CAL_SETTLE_DWELL_MS (500 ms) if the user is already still the instant
  // the calibrate write lands, or as long as CAL_SETTLE_TIMEOUT_MS (6000 ms)
  // if it never detects stillness and gives up (best-effort capture). None
  // of this is exposed over BLE - the settle->bend transition is Serial-only
  // ("Straight zero captured...") - so the app cannot know exactly when it
  // happens. Set to the full CAL_SETTLE_TIMEOUT_MS (rather than a shorter
  // guess) because real-device testing showed the settle phase routinely
  // runs close to that 6 s ceiling in practice, not the 500 ms best case -
  // a shorter fallback here was cutting to "bend now" while the firmware
  // was still mid-CAL_SETTLE, desyncing the two. If on-device behavior
  // changes (e.g. ZUPT thresholds get tuned so stillness is confirmed
  // faster), this can be lowered again.
  static const int settleFallbackMs = 6000;

  // HINGE_CAL_MIN_SWING from the firmware - the minimum relative motion (deg)
  // the firmware requires during the window above before it will trust the
  // new hinge axis; below this it silently keeps the previous axis. Not
  // enforceable from the app (no ack exists - see CombinedTelemetry docs),
  // kept here only so the calibration screen's copy can reference the real
  // number instead of a hardcoded string.
  static const double hingeCalMinSwingDeg = 45.0;

  static const int imuBufferSize = 10;
  static const int flushIntervalMs = 1000;

  // Sensor Rates
  static const List<int> imuSamplingRates = [10, 20, 50];
  static const List<int> emgSamplingRates = [100, 500, 1000];

  // EMG Configuration
  static const int maxEmgChannels = 8;
  static const int defaultEmgChannels = 3;

  // Connection Parameters
  static const Duration connectionTimeout = Duration(seconds: 10);
  static const Duration reconnectionInterval = Duration(seconds: 5);
  static const int maxReconnectAttempts = 3;
}

/// BLE Connection Configuration
class BleConnectionConfig {
  final int requestedMtu;
  final bool autoSubscribe;
  final bool autoReconnect;
  final Duration reconnectionInterval;
  final int maxReconnectAttempts;

  const BleConnectionConfig({
    this.requestedMtu = 512,
    this.autoSubscribe = true,
    this.autoReconnect = true,
    this.reconnectionInterval = const Duration(seconds: 5),
    this.maxReconnectAttempts = 3,
  });
}

/// Sensor Configuration
class SensorConfig {
  final bool enableImu;
  final bool enableEmg;
  final int imuSamplingRate;
  final int emgSamplingRate;
  final int emgChannels;

  const SensorConfig({
    this.enableImu = true,
    this.enableEmg = false,
    this.imuSamplingRate = 20,
    this.emgSamplingRate = 500,
    this.emgChannels = 3,
  });
}

/// BLE Discovery Filter
class BleDiscoveryFilter {
  final List<String> serviceUuids;
  final bool withNames;
  final String? namePrefix;

  const BleDiscoveryFilter({
    this.serviceUuids = const [],
    this.withNames = true,
    this.namePrefix,
  });
}
