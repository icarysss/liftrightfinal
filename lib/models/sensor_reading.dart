/// Sensor reading models for IMU and EMG data
/// 
/// These models represent sensor data from the BLE device
/// and are stored in the database for tracking workout metrics
library;

import 'dart:math';

/// IMU (Inertial Measurement Unit) sensor data
/// Contains accelerometer, gyroscope, and magnetometer readings
class ImuReading {
  final String readingId;
  final String userId;
  final String deviceId;
  
  // Accelerometer (in m/s²)
  final double accelX;
  final double accelY;
  final double accelZ;
  
  // Gyroscope (in rad/s)
  final double gyroX;
  final double gyroY;
  final double gyroZ;
  
  // Magnetometer (in µT - microtesla)
  final double magX;
  final double magY;
  final double magZ;
  
  // Metadata
  final int timestamp; // milliseconds since epoch
  final double temperature; // optional temperature reading
  
  // Derived values (calculated from raw sensor data)
  final double? acceleration; // magnitude of acceleration
  final double? rotation; // magnitude of angular velocity
  
  ImuReading({
    required this.readingId,
    required this.userId,
    required this.deviceId,
    required this.accelX,
    required this.accelY,
    required this.accelZ,
    required this.gyroX,
    required this.gyroY,
    required this.gyroZ,
    required this.magX,
    required this.magY,
    required this.magZ,
    required this.timestamp,
    this.temperature = 0.0,
    this.acceleration,
    this.rotation,
  });

  /// Calculate magnitude of acceleration from components
  static double calculateAcceleration(double x, double y, double z) {
    return sqrt(x * x + y * y + z * z);
  }

  /// Calculate magnitude of rotation from components
  static double calculateRotation(double x, double y, double z) {
    return sqrt(x * x + y * y + z * z);
  }

  factory ImuReading.fromJson(Map<String, dynamic> json) => ImuReading(
    readingId: json['readingId'] as String,
    userId: json['userId'] as String,
    deviceId: json['deviceId'] as String,
    accelX: (json['accelX'] as num).toDouble(),
    accelY: (json['accelY'] as num).toDouble(),
    accelZ: (json['accelZ'] as num).toDouble(),
    gyroX: (json['gyroX'] as num).toDouble(),
    gyroY: (json['gyroY'] as num).toDouble(),
    gyroZ: (json['gyroZ'] as num).toDouble(),
    magX: (json['magX'] as num).toDouble(),
    magY: (json['magY'] as num).toDouble(),
    magZ: (json['magZ'] as num).toDouble(),
    timestamp: json['timestamp'] as int,
    temperature: (json['temperature'] as num?)?.toDouble() ?? 0.0,
    acceleration: (json['acceleration'] as num?)?.toDouble(),
    rotation: (json['rotation'] as num?)?.toDouble(),
  );
  Map<String, dynamic> toJson() => {
    'readingId': readingId,
    'userId': userId,
    'deviceId': deviceId,
    'accelX': accelX,
    'accelY': accelY,
    'accelZ': accelZ,
    'gyroX': gyroX,
    'gyroY': gyroY,
    'gyroZ': gyroZ,
    'magX': magX,
    'magY': magY,
    'magZ': magZ,
    'timestamp': timestamp,
    'temperature': temperature,
    'acceleration': acceleration,
    'rotation': rotation,
  };

  @override
  String toString() => 'ImuReading(accel: ($accelX, $accelY, $accelZ), '
      'gyro: ($gyroX, $gyroY, $gyroZ), mag: ($magX, $magY, $magZ))';
}

/// EMG (Electromyography) sensor data
/// Represents muscle electrical activity from multiple channels
class EmgReading {
  final String readingId;
  final String userId;
  final String deviceId;
  
  // EMG data from multiple channels (typically 3-8 channels)
  final List<double> channels;
  
  // Number of active channels
  final int channelCount;
  
  // Metadata
  final int timestamp; // milliseconds since epoch
  
  // Derived values
  final double? rmsValue; // Root Mean Square (overall muscle activity)
  final List<double>? rmsPerChannel; // RMS for each channel
  final double? maximumAbsoluteValue; // Peak value across channels
  
  EmgReading({
    required this.readingId,
    required this.userId,
    required this.deviceId,
    required this.channels,
    required this.timestamp,
    this.rmsValue,
    this.rmsPerChannel,
    this.maximumAbsoluteValue,
  }) : channelCount = channels.length;

  /// Calculate RMS (Root Mean Square) for a channel
  static double calculateRms(List<double> samples) {
    if (samples.isEmpty) return 0.0;
    final sumOfSquares = samples.fold<double>(
      0.0,
      (sum, value) => sum + (value * value),
    );
    return sqrt(sumOfSquares / samples.length);
  }

  /// Calculate RMS for each channel
  static List<double> calculateRmsPerChannel(List<List<double>> channelSamples) {
    return channelSamples.map((samples) => calculateRms(samples)).toList();
  }

  factory EmgReading.fromJson(Map<String, dynamic> json) => EmgReading(
    readingId: json['readingId'] as String,
    userId: json['userId'] as String,
    deviceId: json['deviceId'] as String,
    channels: List<double>.from((json['channels'] as List).map((e) => (e as num).toDouble())),
    timestamp: json['timestamp'] as int,
    rmsValue: (json['rmsValue'] as num?)?.toDouble(),
    rmsPerChannel: json['rmsPerChannel'] != null
      ? List<double>.from((json['rmsPerChannel'] as List).map((e) => (e as num).toDouble()))
      : null,
    maximumAbsoluteValue: (json['maximumAbsoluteValue'] as num?)?.toDouble(),
  );
  Map<String, dynamic> toJson() => {
    'readingId': readingId,
    'userId': userId,
    'deviceId': deviceId,
    'channels': channels,
    'timestamp': timestamp,
    'rmsValue': rmsValue,
    'rmsPerChannel': rmsPerChannel,
    'maximumAbsoluteValue': maximumAbsoluteValue,
  };

  @override
  String toString() => 'EmgReading(channels: ${channels.length}, rms: $rmsValue)';
}

/// Combined sensor reading containing both IMU and EMG data
/// Used when both sensors are sampled at the same timestamp
class CombinedSensorReading {
  final String readingId;
  final String userId;
  final String deviceId;
  final int timestamp;
  
  final ImuReading? imuReading;
  final EmgReading? emgReading;
  
  CombinedSensorReading({
    required this.readingId,
    required this.userId,
    required this.deviceId,
    required this.timestamp,
    this.imuReading,
    this.emgReading,
  });

  factory CombinedSensorReading.fromJson(Map<String, dynamic> json) => 
      CombinedSensorReading(
        readingId: json['readingId'] as String,
        userId: json['userId'] as String,
        deviceId: json['deviceId'] as String,
        timestamp: json['timestamp'] as int,
        imuReading: json['imuReading'] != null
          ? ImuReading.fromJson(json['imuReading'] as Map<String, dynamic>)
          : null,
        emgReading: json['emgReading'] != null
          ? EmgReading.fromJson(json['emgReading'] as Map<String, dynamic>)
          : null,
      );
  Map<String, dynamic> toJson() => {
    'readingId': readingId,
    'userId': userId,
    'deviceId': deviceId,
    'timestamp': timestamp,
    'imuReading': imuReading?.toJson(),
    'emgReading': emgReading?.toJson(),
  };
}
