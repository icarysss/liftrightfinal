/// BLE Sensor Service - Production-Grade
/// Real BLE device communication for LiftRight sensors
library;

import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';
import 'package:permission_handler/permission_handler.dart';
import '../../database/index.dart';
import 'ble_parser.dart';
import 'ble_constants.dart';
import 'angle_spike_filter.dart';

class BleSensorService extends ChangeNotifier {
  static final BleSensorService _instance = BleSensorService._internal();
  factory BleSensorService() => _instance;
  BleSensorService._internal();

  late final FlutterReactiveBle _ble;
  late final DatabaseManager _dbManager;

  StreamSubscription? _connectionSubscription;
  StreamSubscription? _charNotificationSubscription;
  String? _connectedDeviceId;
  String? _userId;
  final _statusController = StreamController<String>.broadcast();
  final _sensorDataController = StreamController<Map<String, dynamic>>.broadcast();
  final _masterAngleFilter = AngleSpikeFilter();
  final _slaveAngleFilter = AngleSpikeFilter();

  final _imuBuffer = <Map<String, dynamic>>[];
  Timer? _flushTimer;

  // Counts valid parsed packets; used to throttle the emgEnvelope diagnostic
  // print (~1s intervals at the 100Hz BLE notify rate).
  int _telemetryCount = 0;
  // Rate-limits the wrong-packet-size warning so it doesn't flood the status
  // stream if every notification is truncated (MTU too small).
  DateTime? _lastSizeWarnAt;

  bool _isInitialized = false;
  bool _isScanning = false;
  bool _isConnected = false;

  // ========== Getters ==========
  bool get isInitialized => _isInitialized;
  bool get isScanning => _isScanning;
  bool get isConnected => _isConnected;
  String? get connectedDeviceId => _connectedDeviceId;
  Stream<String> get statusStream => _statusController.stream;
  Stream<Map<String, dynamic>> get sensorDataStream => _sensorDataController.stream;
  int get bufferedReadingsCount => _imuBuffer.length;

  // ========== Initialization ==========

  Future<void> initialize(DatabaseManager dbManager) async {
    try {
      _ble = FlutterReactiveBle();
      _dbManager = dbManager;
      _isInitialized = true;
      _startAutoFlush();
      _addStatus('✅ BLE Service initialized');
      notifyListeners();
    } catch (e) {
      _addStatus('❌ BLE initialization failed: $e');
      rethrow;
    }
  }

  // ========== Permissions ==========

  /// Requests the runtime permissions BLE scanning needs on Android 12+
  /// (BLUETOOTH_SCAN/BLUETOOTH_CONNECT) and on older Android (location).
  /// Returns true only if everything required was granted.
  Future<bool> requestPermissions() async {
    final statuses = await [
      Permission.bluetoothScan,
      Permission.bluetoothConnect,
      Permission.locationWhenInUse,
    ].request();

    final granted = statuses.values.every(
      (status) => status.isGranted || status.isLimited,
    );

    if (!granted) {
      _addStatus('❌ Bluetooth/location permission denied');
    }

    return granted;
  }

  // ========== Adapter Status ==========

  /// Waits briefly for the platform's BLE status to resolve out of
  /// [BleStatus.unknown] (it can still be unknown right after the plugin is
  /// constructed), then returns whatever the current status is.
  Future<BleStatus> _resolveBleStatus() async {
    if (_ble.status != BleStatus.unknown) return _ble.status;
    try {
      return await _ble.statusStream
          .firstWhere((status) => status != BleStatus.unknown)
          .timeout(const Duration(seconds: 2));
    } catch (_) {
      return _ble.status;
    }
  }

  /// Returns a human-readable reason the adapter can't scan right now, or
  /// null if it's ready. Calling scanForDevices() while the adapter isn't
  /// ready is what produces flutter_reactive_ble's opaque
  /// "Scan error: generic failure" - checking first lets us tell the user
  /// what's actually wrong (Bluetooth off, location services off, etc.)
  /// instead of just surfacing that exception.
  String? _describeUnreadyStatus(BleStatus status) {
    switch (status) {
      case BleStatus.ready:
        return null;
      case BleStatus.poweredOff:
        return 'Bluetooth is turned off. Please enable Bluetooth and try again.';
      case BleStatus.unauthorized:
        return 'Bluetooth permission was denied. Enable it in system settings and try again.';
      case BleStatus.unsupported:
        return 'This device does not support Bluetooth Low Energy.';
      case BleStatus.locationServicesDisabled:
        return 'Location services must be turned on for Bluetooth scanning on this device.';
      case BleStatus.unknown:
        return 'Bluetooth status is unknown. Please try again.';
    }
  }

  // ========== Device Scanning ==========

  StreamSubscription<DiscoveredDevice>? _scanSubscription;

  Future<void> startScan() async {
    if (!_isInitialized) {
      _addStatus('❌ BLE not initialized');
      return;
    }

    if (_isScanning) {
      _addStatus('⚠️ Already scanning');
      return;
    }

    if (!await requestPermissions()) {
      return;
    }

    final unreadyMessage = _describeUnreadyStatus(await _resolveBleStatus());
    if (unreadyMessage != null) {
      _addStatus('❌ $unreadyMessage');
      return;
    }

    try {
      _isScanning = true;
      notifyListeners();
      _addStatus('🔍 Scanning for ${BleConstants.deviceName}...');

      await _scanSubscription?.cancel();
      _scanSubscription = _ble
          .scanForDevices(
            withServices: [Uuid.parse(BleConstants.serviceUuid)],
          )
          .listen(
            (device) {
              if (device.name == BleConstants.deviceName) {
                _addStatus('📡 Found: ${device.name}');
                notifyListeners();
              }
            },
            onError: (e) {
              _addStatus('❌ Scan error: $e');
              _isScanning = false;
              notifyListeners();
            },
          );
    } catch (e) {
      _addStatus('❌ Scan failed: $e');
      _isScanning = false;
      notifyListeners();
    }
  }

  Future<void> stopScan() async {
    await _scanSubscription?.cancel();
    _scanSubscription = null;
    _isScanning = false;
    notifyListeners();
  }

  /// Scans for the LiftRight device and connects to the first match.
  /// Returns true once the connection is established, or false on
  /// timeout/permission denial/error.
  Future<bool> scanAndConnect({
    required String userId,
    Duration timeout = const Duration(seconds: 15),
  }) async {
    if (!_isInitialized) {
      _addStatus('❌ BLE not initialized');
      return false;
    }

    if (!await requestPermissions()) {
      return false;
    }

    final unreadyMessage = _describeUnreadyStatus(await _resolveBleStatus());
    if (unreadyMessage != null) {
      _addStatus('❌ $unreadyMessage');
      return false;
    }

    final completer = Completer<bool>();
    StreamSubscription<DiscoveredDevice>? scanSub;
    Timer? timeoutTimer;

    void finish(bool result) {
      if (completer.isCompleted) return;
      scanSub?.cancel();
      timeoutTimer?.cancel();
      _isScanning = false;
      notifyListeners();
      completer.complete(result);
    }

    _isScanning = true;
    notifyListeners();
    _addStatus('🔍 Scanning for ${BleConstants.deviceName}...');

    timeoutTimer = Timer(timeout, () {
      _addStatus('⏱️ Scan timed out');
      finish(false);
    });

    scanSub = _ble
        .scanForDevices(withServices: [Uuid.parse(BleConstants.serviceUuid)])
        .listen(
          (device) async {
            if (device.name != BleConstants.deviceName) return;
            if (completer.isCompleted) return;

            await scanSub?.cancel();
            _addStatus('📡 Found ${device.name}, connecting...');

            try {
              final connected = await _connectAndWait(device.id, userId, timeout);
              finish(connected);
            } catch (e) {
              _addStatus('❌ Connection failed: $e');
              finish(false);
            }
          },
          onError: (e) {
            _addStatus('❌ Scan error: $e');
            finish(false);
          },
        );

    return completer.future;
  }

  Future<bool> _connectAndWait(
    String deviceId,
    String userId,
    Duration timeout,
  ) async {
    final completer = Completer<bool>();
    await connect(deviceId, userId);

    late VoidCallback listener;
    listener = () {
      if (completer.isCompleted) return;
      if (_isConnected) {
        completer.complete(true);
        removeListener(listener);
      }
    };
    addListener(listener);

    return completer.future.timeout(
      timeout,
      onTimeout: () {
        removeListener(listener);
        return _isConnected;
      },
    );
  }

  // ========== Device Connection ==========

  Future<void> connect(String deviceId, String userId) async {
    if (!_isInitialized) {
      _addStatus('❌ BLE not initialized');
      return;
    }

    try {
      _userId = userId;
      _addStatus('🔗 Connecting...');

      await _connectionSubscription?.cancel();

      _connectionSubscription = _ble.connectToDevice(
        id: deviceId,
      ).listen(
        (connectionState) => _handleConnectionStateChange(deviceId, connectionState),
        onError: (error) {
          _addStatus('❌ Connection error: $error');
          _isConnected = false;
          notifyListeners();
        },
        onDone: () {
          _addStatus('🔌 Connection closed');
          _isConnected = false;
          notifyListeners();
        },
      );
    } catch (e) {
      _addStatus('❌ Connection failed: $e');
      _isConnected = false;
      notifyListeners();
    }
  }

  void _handleConnectionStateChange(String deviceId, ConnectionStateUpdate connectionStateUpdate) {
    final isConnected = connectionStateUpdate.connectionState == DeviceConnectionState.connected;
    _connectedDeviceId = isConnected ? deviceId : null;
    _isConnected = isConnected;

    if (_isConnected) {
      _addStatus('✅ Connected');
      _negotiateMtuAndSubscribe(deviceId);
    } else {
      _addStatus('🔌 Disconnected');
      _imuBuffer.clear();
      _telemetryCount = 0;
      _lastSizeWarnAt = null;
    }

    notifyListeners();
  }

  // ========== Data Subscription ==========

  Future<void> _negotiateMtuAndSubscribe(String deviceId) async {
    try {
      final mtu = await _ble.requestMtu(deviceId: deviceId, mtu: BleConstants.requestedMtu);
      _addStatus('🔧 MTU negotiated: $mtu bytes');
      if (mtu < BleConstants.minUsableMtu) {
        _addStatus(
          '⚠️ Granted MTU ($mtu) is below the ${BleConstants.minUsableMtu} bytes the '
          '${BleConstants.combinedPacketSize}-byte telemetry packet needs - notifications '
          'will arrive truncated and fail to parse.',
        );
      }
    } catch (e) {
      _addStatus('⚠️ MTU negotiation failed: $e');
    }

    await _subscribeToTelemetryCharacteristic();
  }

  Future<void> _subscribeToTelemetryCharacteristic() async {
    if (!_isConnected || _connectedDeviceId == null) return;

    try {
      _addStatus('📊 Subscribing to sensor data...');

      await _charNotificationSubscription?.cancel();

      _charNotificationSubscription = _ble
          .subscribeToCharacteristic(
            QualifiedCharacteristic(
              serviceId: Uuid.parse(BleConstants.serviceUuid),
              characteristicId: Uuid.parse(BleConstants.imuCharacteristicUuid),
              deviceId: _connectedDeviceId!,
            ),
          )
          .listen(
            (data) => _handleTelemetryData(data),
            onError: (e) => _addStatus('❌ Subscription error: $e'),
          );

      _addStatus('✅ Receiving sensor data');
    } catch (e) {
      _addStatus('❌ Subscription failed: $e');
    }
  }

  void _handleTelemetryData(List<int> rawData) {
    if (_userId == null || _connectedDeviceId == null) return;

    try {
      if (rawData.length != BleConstants.combinedPacketSize) {
        // Rate-limit to one warning per 5 seconds so a fully-truncated stream
        // doesn't flood the status UI.  Surface via _addStatus (not just
        // debugPrint) so the user can see it in any status-watching widget.
        final now = DateTime.now();
        if (_lastSizeWarnAt == null ||
            now.difference(_lastSizeWarnAt!) > const Duration(seconds: 5)) {
          _lastSizeWarnAt = now;
          _addStatus(
            '⚠️ Wrong notification size: ${rawData.length} bytes '
            '(expected ${BleConstants.combinedPacketSize}). '
            'Likely MTU < ${BleConstants.minUsableMtu} — '
            'flash firmware with BLEDevice::setMTU(512) before init().',
          );
        }
        return;
      }

      final telemetry = BleDataParser.parseCombinedPacket(rawData);

      // Periodic EMG-envelope diagnostic: confirms the field arrives non-zero
      // while the user is flexing.  Runs at ~1s intervals (100Hz notify rate).
      // Remove once EMG is confirmed live on the new 256-byte packet format.
      _telemetryCount++;
      if (_telemetryCount % 100 == 1) {
        debugPrint(
          '[BLE] emgEnvelope master=${telemetry.master.emgEnvelope}'
          ' slave=${telemetry.slave.emgEnvelope}'
          ' flexing M/S: ${telemetry.master.flexing}/${telemetry.slave.flexing}',
        );
      }
      final nowMs = DateTime.now().millisecondsSinceEpoch;

      final sensorData = {
        'reading_id': '${_connectedDeviceId}_${telemetry.seq}',
        'user_id': int.tryParse(_userId!) ?? 0,
        'device_id': _connectedDeviceId!,
        'seq': telemetry.seq,
        'timestamp': nowMs,
        'master_unit_id': telemetry.master.unitId,
        'master_timestamp_ms': telemetry.master.timestampMs,
        'master_emg_raw': telemetry.master.emgRaw,
        'master_emg_notched': telemetry.master.emgNotched,
        'master_emg_envelope': telemetry.master.emgEnvelope,
        'master_flexing': telemetry.master.flexing ? 1 : 0,
        'master_imu1_roll': telemetry.master.imu1Roll,
        'master_imu1_pitch': telemetry.master.imu1Pitch,
        'master_imu1_yaw': telemetry.master.imu1Yaw,
        'master_imu1_q0': telemetry.master.imu1Q0,
        'master_imu1_q1': telemetry.master.imu1Q1,
        'master_imu1_q2': telemetry.master.imu1Q2,
        'master_imu1_q3': telemetry.master.imu1Q3,
        'master_imu2_roll': telemetry.master.imu2Roll,
        'master_imu2_pitch': telemetry.master.imu2Pitch,
        'master_imu2_yaw': telemetry.master.imu2Yaw,
        'master_imu2_q0': telemetry.master.imu2Q0,
        'master_imu2_q1': telemetry.master.imu2Q1,
        'master_imu2_q2': telemetry.master.imu2Q2,
        'master_imu2_q3': telemetry.master.imu2Q3,
        'master_joint_angle': _masterAngleFilter.filter(telemetry.master.jointAngle),
        // Raw accel (g) / gyro (deg/s) samples, own body frame - kept so
        // jointAngle can be recomputed offline from scratch instead of only
        // trusting the on-device scalar (see SensorPacketReading doc comment).
        'master_imu1_ax': telemetry.master.imu1Ax,
        'master_imu1_ay': telemetry.master.imu1Ay,
        'master_imu1_az': telemetry.master.imu1Az,
        'master_imu1_gx': telemetry.master.imu1Gx,
        'master_imu1_gy': telemetry.master.imu1Gy,
        'master_imu1_gz': telemetry.master.imu1Gz,
        'master_imu2_ax': telemetry.master.imu2Ax,
        'master_imu2_ay': telemetry.master.imu2Ay,
        'master_imu2_az': telemetry.master.imu2Az,
        'master_imu2_gx': telemetry.master.imu2Gx,
        'master_imu2_gy': telemetry.master.imu2Gy,
        'master_imu2_gz': telemetry.master.imu2Gz,
        'slave_unit_id': telemetry.slave.unitId,
        'slave_timestamp_ms': telemetry.slave.timestampMs,
        'slave_emg_raw': telemetry.slave.emgRaw,
        'slave_emg_notched': telemetry.slave.emgNotched,
        'slave_emg_envelope': telemetry.slave.emgEnvelope,
        'slave_flexing': telemetry.slave.flexing ? 1 : 0,
        'slave_imu1_roll': telemetry.slave.imu1Roll,
        'slave_imu1_pitch': telemetry.slave.imu1Pitch,
        'slave_imu1_yaw': telemetry.slave.imu1Yaw,
        'slave_imu1_q0': telemetry.slave.imu1Q0,
        'slave_imu1_q1': telemetry.slave.imu1Q1,
        'slave_imu1_q2': telemetry.slave.imu1Q2,
        'slave_imu1_q3': telemetry.slave.imu1Q3,
        'slave_imu2_roll': telemetry.slave.imu2Roll,
        'slave_imu2_pitch': telemetry.slave.imu2Pitch,
        'slave_imu2_yaw': telemetry.slave.imu2Yaw,
        'slave_imu2_q0': telemetry.slave.imu2Q0,
        'slave_imu2_q1': telemetry.slave.imu2Q1,
        'slave_imu2_q2': telemetry.slave.imu2Q2,
        'slave_imu2_q3': telemetry.slave.imu2Q3,
        'slave_joint_angle': _slaveAngleFilter.filter(telemetry.slave.jointAngle),
        'slave_imu1_ax': telemetry.slave.imu1Ax,
        'slave_imu1_ay': telemetry.slave.imu1Ay,
        'slave_imu1_az': telemetry.slave.imu1Az,
        'slave_imu1_gx': telemetry.slave.imu1Gx,
        'slave_imu1_gy': telemetry.slave.imu1Gy,
        'slave_imu1_gz': telemetry.slave.imu1Gz,
        'slave_imu2_ax': telemetry.slave.imu2Ax,
        'slave_imu2_ay': telemetry.slave.imu2Ay,
        'slave_imu2_az': telemetry.slave.imu2Az,
        'slave_imu2_gx': telemetry.slave.imu2Gx,
        'slave_imu2_gy': telemetry.slave.imu2Gy,
        'slave_imu2_gz': telemetry.slave.imu2Gz,
      };

      _imuBuffer.add(sensorData);

      // Emit real-time telemetry for UI consumption
      _sensorDataController.add(sensorData);

      if (_imuBuffer.length >= BleConstants.imuBufferSize) {
        _flushBufferedData();
      }

      notifyListeners();
    } catch (e) {
      debugPrint('[BLE] Parse error: $e');
    }
  }

  // ========== Control Characteristic ==========

  /// Writes a 2-byte [target, state] command to the control characteristic.
  /// See BleConstants.cmdTarget* - the Master firmware's onWrite handler
  /// decodes the same bytes.
  Future<void> _writeControlCommand(int target, int state) async {
    if (!_isConnected || _connectedDeviceId == null) return;
    try {
      await _ble.writeCharacteristicWithResponse(
        QualifiedCharacteristic(
          serviceId: Uuid.parse(BleConstants.serviceUuid),
          characteristicId: Uuid.parse(BleConstants.controlCharacteristicUuid),
          deviceId: _connectedDeviceId!,
        ),
        value: [target, state],
      );
    } catch (e) {
      _addStatus('❌ Control command failed: $e');
    }
  }

  /// Starts the firmware's two-phase hinge-axis calibration. [target]
  /// selects which unit(s) - BleConstants.cmdTargetCalibrateMaster/Slave/Both
  /// (default: both) - the master runs it locally and/or relays the command
  /// to the slave over ESP-NOW depending on target. Fire-and-forget by
  /// design: the firmware gates everything else itself now - on receiving
  /// this write it waits for genuine stillness (its own settle phase, see
  /// BleConstants.settleFallbackMs) before locking the "straight" zero, then
  /// runs a fixed bend window (BleConstants.bendWindowMs) to compute the
  /// hinge axis. The app has no ack/status for either phase (Serial-only) -
  /// callers must send this exactly once per calibration attempt and drive
  /// their own UI timing off the constants above. See CalibrationScreen.
  Future<void> sendCalibrationCommand({
    int target = BleConstants.cmdTargetCalibrateBoth,
  }) {
    return _writeControlCommand(target, 0);
  }

  // ========== Data Management ==========

  void _startAutoFlush() {
    _flushTimer?.cancel();
    _flushTimer = Timer.periodic(
      Duration(milliseconds: BleConstants.flushIntervalMs),
      (_) => _flushBufferedData(),
    );
  }

  Future<void> _flushBufferedData() async {
    if (_imuBuffer.isEmpty) return;

    // Snapshot and clear synchronously (no `await` in between) so new BLE
    // samples arriving while the save below is in flight go into a fresh
    // list instead of mutating the one being iterated by the DB layer -
    // that's what was causing "Concurrent modification during iteration".
    final batch = List<Map<String, dynamic>>.of(_imuBuffer);
    _imuBuffer.clear();

    try {
      final count = await _dbManager.saveTelemetryBatch(batch);
      debugPrint('[BLE] Flushed $count readings');
      _addStatus('💾 Saved $count readings');
    } catch (e) {
      debugPrint('[BLE] Flush error: $e');
    }
  }

  Future<void> flushNow() => _flushBufferedData();

  // ========== Connection Management ==========

  Future<void> disconnect() async {
    try {
      await _connectionSubscription?.cancel();
      await _charNotificationSubscription?.cancel();
      await _flushBufferedData();

      _connectedDeviceId = null;
      _isConnected = false;
      _masterAngleFilter.reset();
      _slaveAngleFilter.reset();
      _addStatus('✅ Disconnected');
      notifyListeners();
    } catch (e) {
      _addStatus('❌ Disconnect error: $e');
    }
  }

  // ========== Status Management ==========

  void _addStatus(String message) {
    debugPrint('[BLE] $message');
    _statusController.add(message);
  }

  @override
  void dispose() {
    _scanSubscription?.cancel();
    _connectionSubscription?.cancel();
    _charNotificationSubscription?.cancel();
    _flushTimer?.cancel();
    _statusController.close();
    _sensorDataController.close();
    super.dispose();
  }
}
