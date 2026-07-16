/// BLE Data Parser
/// Decodes the firmware's packed CombinedPacket notifications into
/// typed Dart objects.
library;

import 'dart:typed_data';
import 'ble_constants.dart';
import 'ble_models.dart';

class BleDataParser {
  /// Decodes one `SensorPacket` (126 bytes, packed, little-endian) starting
  /// at [offset] within [byteData].
  static SensorPacketReading _parseSensorPacket(ByteData byteData, int offset) {
    final start = offset;

    final unitId = byteData.getUint8(offset);
    offset += 1;
    final timestampMs = byteData.getUint32(offset, Endian.little);
    offset += 4;
    final emgRaw = byteData.getInt32(offset, Endian.little);
    offset += 4;
    final emgNotched = byteData.getInt32(offset, Endian.little);
    offset += 4;
    final emgEnvelope = byteData.getInt32(offset, Endian.little);
    offset += 4;
    final flexing = byteData.getUint8(offset) != 0;
    offset += 1;

    double nextFloat() {
      final value = byteData.getFloat32(offset, Endian.little);
      offset += 4;
      return value;
    }

    final imu1Roll = nextFloat();
    final imu1Pitch = nextFloat();
    final imu1Yaw = nextFloat();
    final imu1Q0 = nextFloat();
    final imu1Q1 = nextFloat();
    final imu1Q2 = nextFloat();
    final imu1Q3 = nextFloat();
    final imu2Roll = nextFloat();
    final imu2Pitch = nextFloat();
    final imu2Yaw = nextFloat();
    final imu2Q0 = nextFloat();
    final imu2Q1 = nextFloat();
    final imu2Q2 = nextFloat();
    final imu2Q3 = nextFloat();
    final jointAngle = nextFloat();

    // Raw accel (g) / gyro (deg/s) samples the fused quaternions/jointAngle
    // above were computed from - appended after jointAngle so every
    // existing field keeps its original byte offset.
    final imu1Ax = nextFloat();
    final imu1Ay = nextFloat();
    final imu1Az = nextFloat();
    final imu1Gx = nextFloat();
    final imu1Gy = nextFloat();
    final imu1Gz = nextFloat();
    final imu2Ax = nextFloat();
    final imu2Ay = nextFloat();
    final imu2Az = nextFloat();
    final imu2Gx = nextFloat();
    final imu2Gy = nextFloat();
    final imu2Gz = nextFloat();

    assert(offset - start == BleConstants.sensorPacketSize);

    return SensorPacketReading(
      unitId: unitId,
      timestampMs: timestampMs,
      emgRaw: emgRaw,
      emgNotched: emgNotched,
      emgEnvelope: emgEnvelope,
      flexing: flexing,
      imu1Roll: imu1Roll,
      imu1Pitch: imu1Pitch,
      imu1Yaw: imu1Yaw,
      imu1Q0: imu1Q0,
      imu1Q1: imu1Q1,
      imu1Q2: imu1Q2,
      imu1Q3: imu1Q3,
      imu2Roll: imu2Roll,
      imu2Pitch: imu2Pitch,
      imu2Yaw: imu2Yaw,
      imu2Q0: imu2Q0,
      imu2Q1: imu2Q1,
      imu2Q2: imu2Q2,
      imu2Q3: imu2Q3,
      jointAngle: jointAngle,
      imu1Ax: imu1Ax,
      imu1Ay: imu1Ay,
      imu1Az: imu1Az,
      imu1Gx: imu1Gx,
      imu1Gy: imu1Gy,
      imu1Gz: imu1Gz,
      imu2Ax: imu2Ax,
      imu2Ay: imu2Ay,
      imu2Az: imu2Az,
      imu2Gx: imu2Gx,
      imu2Gy: imu2Gy,
      imu2Gz: imu2Gz,
    );
  }

  /// Decodes a full `CombinedPacket` notification (seq + master + slave).
  static CombinedTelemetry parseCombinedPacket(List<int> rawData) {
    if (rawData.length != BleConstants.combinedPacketSize) {
      throw ArgumentError(
        'Invalid telemetry packet: ${rawData.length} bytes '
        '(expected ${BleConstants.combinedPacketSize})',
      );
    }

    final byteData = ByteData.view(Uint8List.fromList(rawData).buffer);
    final seq = byteData.getUint32(0, Endian.little);
    final master = _parseSensorPacket(byteData, 4);
    final slave = _parseSensorPacket(byteData, 4 + BleConstants.sensorPacketSize);

    return CombinedTelemetry(seq: seq, master: master, slave: slave);
  }
}
