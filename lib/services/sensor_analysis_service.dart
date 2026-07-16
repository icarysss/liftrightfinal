import 'dart:async';
import 'dart:math';
import 'package:flutter/foundation.dart';
import '../models/sensor_reading.dart';

/// Sensor Analysis Service - Processes IMU & EMG Data
/// 
/// Real-time analysis of:
/// - Form correctness (from IMU data)
/// - Muscle strain (from EMG data)
/// - Sensor alignment/calibration
/// - Injury prevention triggers

typedef SensorDataCallback = void Function(ImuReading imu, EmgReading emg);
typedef FormAnalysisCallback = void Function(bool isCorrect, double confidence);
typedef StrainAnalysisCallback = void Function(double strainLevel, List<double> channelValues);

class SensorAnalysisService extends ChangeNotifier {
  // Form analysis thresholds
  static const double formCorrectThreshold = 0.75; // 75% confidence required
  static const double sensorAlignmentThreshold = 0.85; // 85% alignment required
  
  // Strain analysis thresholds
  static const double highStrainThreshold = 85.0; // 85% EMG indicates high strain
  static const double safeStrainLimit = 70.0; // Safe working limit
  
  // Data processing
  static const int bufferSize = 50; // Rolling window for analysis
  static const int minSamplesForAnalysis = 10;

  final List<ImuReading> _imuBuffer = [];
  final List<EmgReading> _emgBuffer = [];
  
  bool _isCalibrated = false;
  
  StreamSubscription? _dataStreamSubscription;
  final List<SensorDataCallback> _dataListeners = [];
  final List<FormAnalysisCallback> _formListeners = [];
  final List<StrainAnalysisCallback> _strainListeners = [];

  bool get isCalibrated => _isCalibrated;
  List<ImuReading> get imuBuffer => List.unmodifiable(_imuBuffer);
  List<EmgReading> get emgBuffer => List.unmodifiable(_emgBuffer);

  /// Register callback for raw sensor data
  void addDataListener(SensorDataCallback callback) {
    _dataListeners.add(callback);
  }

  /// Register callback for form analysis
  void addFormListener(FormAnalysisCallback callback) {
    _formListeners.add(callback);
  }

  /// Register callback for strain analysis
  void addStrainListener(StrainAnalysisCallback callback) {
    _strainListeners.add(callback);
  }

  /// Remove listeners
  void removeDataListener(SensorDataCallback callback) {
    _dataListeners.remove(callback);
  }

  void removeFormListener(FormAnalysisCallback callback) {
    _formListeners.remove(callback);
  }

  void removeStrainListener(StrainAnalysisCallback callback) {
    _strainListeners.remove(callback);
  }

  /// Initialize sensor calibration
  /// Must be called before workout begins
  Future<bool> initializeCalibration() async {
    try {
      debugPrint('[SensorAnalysisService] Starting hardware calibration...');
      
      // Request user to align sensors
      
      // Collect baseline readings for 3 seconds
      await _collectCalibrationSamples();
      
      // Analyze calibration quality
      final alignmentScore = _calculateSensorAlignment();
      
      if (alignmentScore >= sensorAlignmentThreshold) {
        _isCalibrated = true;
        debugPrint('[SensorAnalysisService] ✓ Calibration successful (alignment: $alignmentScore)');
        notifyListeners();
        return true;
      } else {
        debugPrint('[SensorAnalysisService] ✗ Calibration failed (alignment: $alignmentScore)');
        return false;
      }
    } catch (e) {
      debugPrint('[SensorAnalysisService] Error during calibration: $e');
      return false;
    }
  }

  /// Collect baseline samples for calibration
  Future<void> _collectCalibrationSamples() async {
    _imuBuffer.clear();
    _emgBuffer.clear();
    
    // In real implementation, this would:
    // 1. Prompt user to hold position
    // 2. Collect sensor data for 3 seconds
    // 3. Analyze baseline values
    
    await Future.delayed(const Duration(seconds: 3));
  }

  /// Calculate sensor alignment quality
  double _calculateSensorAlignment() {
    if (_imuBuffer.length < minSamplesForAnalysis) {
      return 0.0;
    }

    // Check if IMU readings are stable (low variance = well-aligned)
    double accelVariance = 0;
    double gyroVariance = 0;
    
    final avgAccel = _calculateAverageAcceleration();
    final avgGyro = _calculateAverageRotation();
    
    for (final reading in _imuBuffer) {
      final accel = ImuReading.calculateAcceleration(
        reading.accelX,
        reading.accelY,
        reading.accelZ,
      );
      final gyro = ImuReading.calculateRotation(
        reading.gyroX,
        reading.gyroY,
        reading.gyroZ,
      );
      
      accelVariance += (pow(accel - avgAccel, 2) as double);
      gyroVariance += (pow(gyro - avgGyro, 2) as double);
    }
    
    accelVariance /= _imuBuffer.length;
    gyroVariance /= _imuBuffer.length;
    
    // Lower variance = better alignment
    // Max variance threshold: 5.0
    final alignmentScore = max(0, (1.0 - (accelVariance + gyroVariance) / 5.0));
    
    return (alignmentScore * 100).clamp(0, 100).toDouble();
  }

  /// Process incoming IMU & EMG sensor data
  void processSensorReading(ImuReading imu, EmgReading emg) {
    if (!_isCalibrated) {
      debugPrint('[SensorAnalysisService] Warning: Analyzing without calibration');
    }

    // Add to buffers
    _imuBuffer.add(imu);
    _emgBuffer.add(emg);
    
    // Maintain buffer size
    if (_imuBuffer.length > bufferSize) {
      _imuBuffer.removeAt(0);
      _emgBuffer.removeAt(0);
    }

    // Notify listeners of raw data
    _notifyDataListeners(imu, emg);

    // Perform real-time analysis
    if (_imuBuffer.length >= minSamplesForAnalysis) {
      _analyzeForm();
      _analyzeStrain();
    }
  }

  /// Analyze exercise form correctness based on IMU data
  void _analyzeForm() {
    try {
      // Calculate expected movement pattern
      final expectedPattern = _getExpectedMovementPattern();
      
      // Get actual pattern from recent IMU data
      final actualPattern = _extractMovementPattern(_imuBuffer.sublist(
        max(0, _imuBuffer.length - 10),
      ));
      
      // Compare patterns
      final similarity = _calculatePatternSimilarity(expectedPattern, actualPattern);
      final confidence = (similarity * 100).clamp(0, 100);
      
      final isFormCorrect = confidence >= formCorrectThreshold;
      
      _notifyFormListeners(isFormCorrect, (confidence * 100).toDouble());
      
      if (!isFormCorrect) {
        debugPrint('[SensorAnalysisService] ⚠ Form incorrect (confidence: $confidence%)');
      }
    } catch (e) {
      debugPrint('[SensorAnalysisService] Error analyzing form: $e');
    }
  }

  /// Analyze muscle strain from EMG data
  void _analyzeStrain() {
    try {
      if (_emgBuffer.isEmpty) return;
      
      // Get recent EMG readings
      final recentEmg = _emgBuffer.sublist(
        max(0, _emgBuffer.length - 10),
      );
      
      // Calculate overall strain level
      double totalStrain = 0;
      List<double> channelAverages = [];
      
      if (recentEmg.isNotEmpty && recentEmg.first.channelCount > 0) {
        final channelCount = recentEmg.first.channelCount;
        
        for (int ch = 0; ch < channelCount; ch++) {
          double channelSum = 0;
          for (final emg in recentEmg) {
            if (ch < emg.channels.length) {
              channelSum += emg.channels[ch].abs();
            }
          }
          final channelAvg = (channelSum / recentEmg.length) * 1.27; // Normalize to 0-100
          channelAverages.add(channelAvg.clamp(0, 100));
          totalStrain += channelAvg;
        }
        
        final strainLevel = (totalStrain / recentEmg.length).clamp(0, 100).toDouble();
        
        _notifyStrainListeners(strainLevel, channelAverages);
        
        if (strainLevel > highStrainThreshold) {
          debugPrint('[SensorAnalysisService] ⚠ High strain detected: $strainLevel%');
        }
      }
    } catch (e) {
      debugPrint('[SensorAnalysisService] Error analyzing strain: $e');
    }
  }

  /// Get expected movement pattern for current exercise
  Map<String, double> _getExpectedMovementPattern() {
    // This would be populated based on exercise type
    // Placeholder implementation
    return {
      'pitch': 0.0,
      'roll': 0.0,
      'yaw': 0.0,
      'acceleration': 0.0,
    };
  }

  /// Extract movement pattern from IMU readings
  Map<String, double> _extractMovementPattern(List<ImuReading> readings) {
    if (readings.isEmpty) {
      return {
        'pitch': 0.0,
        'roll': 0.0,
        'yaw': 0.0,
        'acceleration': 0.0,
      };
    }

    // Calculate pitch, roll, yaw from accelerometer
    final firstReading = readings.first;
    final pitch = atan2(firstReading.accelY,
        sqrt(pow(firstReading.accelX, 2) + pow(firstReading.accelZ, 2)));
    final roll = atan2(firstReading.accelX,
        sqrt(pow(firstReading.accelY, 2) + pow(firstReading.accelZ, 2)));

    return {
      'pitch': pitch,
      'roll': roll,
      'yaw': 0.0, // Would use gyroscope for better yaw calculation
      'acceleration': ImuReading.calculateAcceleration(
        firstReading.accelX,
        firstReading.accelY,
        firstReading.accelZ,
      ),
    };
  }

  /// Calculate similarity between expected and actual patterns
  double _calculatePatternSimilarity(
    Map<String, double> expected,
    Map<String, double> actual,
  ) {
    // Simplified: compare key metrics
    // In production, use more sophisticated ML-based comparison
    double similarity = 0;
    int count = 0;

    expected.forEach((key, expectedValue) {
      if (actual.containsKey(key)) {
        final actualValue = actual[key]!;
        // Similarity based on difference
        final diff = (expectedValue - actualValue).abs();
        final maxDiff = expectedValue.abs() > 1.0 ? expectedValue.abs() : 1.0;
        final match = (1.0 - min(1.0, diff / maxDiff));
        similarity += match;
        count++;
      }
    });

    return count > 0 ? similarity / count : 0.5;
  }

  /// Calculate average acceleration across buffer
  double _calculateAverageAcceleration() {
    if (_imuBuffer.isEmpty) return 0.0;
    
    double sum = 0;
    for (final reading in _imuBuffer) {
      sum += ImuReading.calculateAcceleration(
        reading.accelX,
        reading.accelY,
        reading.accelZ,
      );
    }
    return sum / _imuBuffer.length;
  }

  /// Calculate average rotation across buffer
  double _calculateAverageRotation() {
    if (_imuBuffer.isEmpty) return 0.0;
    
    double sum = 0;
    for (final reading in _imuBuffer) {
      sum += ImuReading.calculateRotation(
        reading.gyroX,
        reading.gyroY,
        reading.gyroZ,
      );
    }
    return sum / _imuBuffer.length;
  }

  /// Notify all data listeners
  void _notifyDataListeners(ImuReading imu, EmgReading emg) {
    for (final listener in _dataListeners) {
      try {
        listener(imu, emg);
      } catch (e) {
        debugPrint('[SensorAnalysisService] Error in data listener: $e');
      }
    }
  }

  /// Notify all form listeners
  void _notifyFormListeners(bool isCorrect, double confidence) {
    for (final listener in _formListeners) {
      try {
        listener(isCorrect, confidence);
      } catch (e) {
        debugPrint('[SensorAnalysisService] Error in form listener: $e');
      }
    }
  }

  /// Notify all strain listeners
  void _notifyStrainListeners(double strainLevel, List<double> channelValues) {
    for (final listener in _strainListeners) {
      try {
        listener(strainLevel, channelValues);
      } catch (e) {
        debugPrint('[SensorAnalysisService] Error in strain listener: $e');
      }
    }
  }

  /// Reset buffers
  void resetBuffers() {
    _imuBuffer.clear();
    _emgBuffer.clear();
  }

  /// Check if form is correct based on current data
  Future<bool> checkFormCorrect() async {
    if (_imuBuffer.length < minSamplesForAnalysis) {
      return true; // Not enough data yet
    }
    
    final actualPattern = _extractMovementPattern(_imuBuffer.sublist(
      max(0, _imuBuffer.length - 10),
    ));
    
    // Simplified check - actual value would come from form analysis
    return actualPattern['acceleration']! > 0;
  }

  /// Check if strain is high
  Future<bool> checkHighStrain() async {
    if (_emgBuffer.isEmpty) {
      return false;
    }
    
    final recentEmg = _emgBuffer.sublist(
      max(0, _emgBuffer.length - 10),
    );
    
    double totalStrain = 0;
    
    for (final emg in recentEmg) {
      for (final channel in emg.channels) {
        totalStrain += channel.abs();
      }
    }
    
    final avgStrain = (totalStrain / (recentEmg.length * recentEmg.first.channelCount)) * 1.27;
    
    return avgStrain > highStrainThreshold;
  }

  @override
  void dispose() {
    _dataStreamSubscription?.cancel();
    _dataListeners.clear();
    _formListeners.clear();
    _strainListeners.clear();
    super.dispose();
  }
}
