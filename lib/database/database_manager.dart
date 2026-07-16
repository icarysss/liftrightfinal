import 'package:flutter/foundation.dart' show debugPrint;
import 'sqlite/sqlite_database.dart';
import 'firebase/firebase_database.dart';

/// Database Manager - Facade for coordinating SQLite (local) and Firebase (cloud)
/// Provides a unified interface for database operations
class DatabaseManager {
  static final DatabaseManager _instance = DatabaseManager._internal();
  
  late final SqliteDatabase _sqliteDb;
  late final FirebaseDatabase _firebaseDb;
  
  bool _initialized = false;

  factory DatabaseManager() => _instance;

  DatabaseManager._internal() {
    _sqliteDb = SqliteDatabase();
    _firebaseDb = FirebaseDatabase();
  }

  // Getters for direct access to implementations if needed
  SqliteDatabase get sqlite => _sqliteDb;
  FirebaseDatabase get firebase => _firebaseDb;
  
  bool get isInitialized => _initialized;
  bool get isOnline => _firebaseDb.isOnline;
  bool get firebaseEnabled => _firebaseDb.isInitialized;

  /// Initialize both database systems
  Future<void> initialize() async {
    try {
      debugPrint('[DatabaseManager] Initializing...');
      
      // Initialize SQLite (always available)
      await _sqliteDb.initialize();
      
      // Initialize Firebase (optional, graceful fallback)
      await _firebaseDb.initialize();
      
      _initialized = true;
      debugPrint('[DatabaseManager] ✅ Initialized (SQLite: enabled, Firebase: ${_firebaseDb.isInitialized ? 'enabled' : 'disabled'})');
    } catch (e) {
      debugPrint('[DatabaseManager] ❌ Error during init: $e');
      rethrow;
    }
  }

  // ============================================================================
  // USER OPERATIONS - Dual-source (SQLite + Firebase)
  // ============================================================================

  /// Create user locally and optionally sync to Firebase
  Future<int> createUser(Map<String, dynamic> userData) async {
    try {
      // Always save locally first
      final userId = await _sqliteDb.createUser(userData);
      
      // Sync to Firebase if available
      if (_firebaseDb.isInitialized && _firebaseDb.isOnline) {
        await _firebaseDb.saveUserProfile(_firebaseDb.currentUser ?? '', userData);
      }
      
      return userId;
    } catch (e) {
      debugPrint('[DatabaseManager] Error creating user: $e');
      rethrow;
    }
  }

  /// Get user from local database
  Future<Map<String, dynamic>?> getUserById(int userId) => _sqliteDb.getUserById(userId);

  /// Get user by email from local database
  Future<Map<String, dynamic>?> getUserByEmail(String email) => _sqliteDb.getUserByEmail(email);

  /// Update user profile locally and sync to Firebase
  Future<bool> updateUserProfile(int userId, Map<String, dynamic> updates) async {
    try {
      final result = await _sqliteDb.updateUserProfile(userId, updates);
      
      // Sync to Firebase if available
      if (_firebaseDb.isInitialized && _firebaseDb.isOnline && _firebaseDb.currentUser != null) {
        await _firebaseDb.saveUserProfile(_firebaseDb.currentUser!, updates);
      }
      
      return result;
    } catch (e) {
      debugPrint('[DatabaseManager] Error updating profile: $e');
      return false;
    }
  }

  /// Update Firebase UID after authentication
  Future<bool> updateFirebaseUid(int userId, String firebaseUid) {
    return _sqliteDb.updateFirebaseUid(userId, firebaseUid);
  }

  // ============================================================================
  // HARDWARE DEVICE OPERATIONS
  // ============================================================================

  Future<int> addHardwareDevice(int userId, Map<String, dynamic> deviceData) {
    return _sqliteDb.addHardwareDevice(userId, deviceData);
  }

  Future<List<Map<String, dynamic>>> getDevicesForUser(int userId) {
    return _sqliteDb.getDevicesForUser(userId);
  }

  // ============================================================================
  // EXERCISE OPERATIONS
  // ============================================================================

  Future<List<Map<String, dynamic>>> getExerciseCategories() {
    return _sqliteDb.getExerciseCategories();
  }

  Future<List<Map<String, dynamic>>> getExercisesForCategory(int categoryId) {
    return _sqliteDb.getExercisesForCategory(categoryId);
  }

  /// Resolve an exercise_id from its name, creating the exercise if it doesn't exist yet
  Future<int> getOrCreateExerciseByName(String name) {
    return _sqliteDb.getOrCreateExerciseByName(name);
  }

  // ============================================================================
  // WORKOUT SESSION OPERATIONS - Dual-source
  // ============================================================================

  /// Create workout session locally and mark for sync
  Future<int> createWorkoutSession(int userId, Map<String, dynamic> sessionData) {
    return _sqliteDb.createWorkoutSession(userId, sessionData);
  }

  /// Complete workout session
  Future<bool> completeWorkoutSession(int sessionId, Map<String, dynamic> updates) {
    return _sqliteDb.completeWorkoutSession(sessionId, updates);
  }

  /// Get user's workout sessions from local database
  Future<List<Map<String, dynamic>>> getWorkoutSessions(int userId) {
    return _sqliteDb.getWorkoutSessions(userId);
  }

  /// Get specific workout session
  Future<Map<String, dynamic>?> getWorkoutSessionById(int sessionId) {
    return _sqliteDb.getWorkoutSessionById(sessionId);
  }

  /// One row per completed set (date + exercise name + form score % +
  /// session readiness score) - what the calendar-based workout history
  /// screen groups by day/exercise.
  Future<List<Map<String, dynamic>>> getWorkoutHistoryDetailed(int userId) {
    return _sqliteDb.getWorkoutHistoryDetailed(userId);
  }

  /// Last [limit] completed sessions' average muscle strain, most-recent
  /// first - historical input to PreFatigueAssessmentService.computeReadiness.
  Future<List<double>> getRecentMuscleStrain(int userId, {required int limit}) {
    return _sqliteDb.getRecentMuscleStrain(userId, limit: limit);
  }

  /// Sync unsynced workouts to Firebase
  Future<void> syncWorkoutsToFirebase(int userId, String firebaseUid) async {
    if (!_firebaseDb.isInitialized || !_firebaseDb.isOnline) {
      debugPrint('[DatabaseManager] Cannot sync workouts - Firebase not available');
      return;
    }

    try {
      final unsyncedWorkouts = await _sqliteDb.getUnsyncedWorkouts(userId);
      
      for (final workout in unsyncedWorkouts) {
        final docId = await _firebaseDb.saveWorkoutSession(firebaseUid, workout);
        if (docId != null) {
          await _sqliteDb.markWorkoutSynced(workout['session_id'] as int, docId);
        }
      }

      debugPrint('[DatabaseManager] Synced ${unsyncedWorkouts.length} workouts to Firebase');
    } catch (e) {
      debugPrint('[DatabaseManager] Error syncing workouts: $e');
    }
  }

  // ============================================================================
  // WORKOUT SET OPERATIONS
  // ============================================================================

  Future<int> logWorkoutSet(int sessionId, Map<String, dynamic> setData) {
    return _sqliteDb.logWorkoutSet(sessionId, setData);
  }

  Future<List<Map<String, dynamic>>> getWorkoutSets(int sessionId) {
    return _sqliteDb.getWorkoutSets(sessionId);
  }

  Future<bool> updateWorkoutSet(int setId, Map<String, dynamic> updates) {
    return _sqliteDb.updateWorkoutSet(setId, updates);
  }

  // ============================================================================
  // USER STATS OPERATIONS - Dual-source
  // ============================================================================

  /// Record user statistics locally and optionally sync
  Future<int> recordUserStats(int userId, Map<String, dynamic> statsData) async {
    try {
      final statsId = await _sqliteDb.recordUserStats(userId, statsData);
      
      // Sync to Firebase if available
      if (_firebaseDb.isInitialized && _firebaseDb.isOnline && _firebaseDb.currentUser != null) {
        await _firebaseDb.saveUserStats(_firebaseDb.currentUser!, statsData);
      }
      
      return statsId;
    } catch (e) {
      debugPrint('[DatabaseManager] Error recording stats: $e');
      rethrow;
    }
  }

  /// Get user statistics from local database
  Future<List<Map<String, dynamic>>> getUserStats(int userId) {
    return _sqliteDb.getUserStats(userId);
  }

  /// Get latest user statistics
  Future<Map<String, dynamic>?> getLatestUserStats(int userId) {
    return _sqliteDb.getLatestUserStats(userId);
  }

  // ============================================================================
  // USER PREFERENCES OPERATIONS - Dual-source
  // ============================================================================

  /// Save user preferences locally and sync to Firebase
  Future<bool> saveUserPreferences(int userId, Map<String, dynamic> preferences) async {
    try {
      final result = await _sqliteDb.saveUserPreferences(userId, preferences);
      
      // Sync to Firebase if available
      if (_firebaseDb.isInitialized && _firebaseDb.isOnline && _firebaseDb.currentUser != null) {
        await _firebaseDb.savePreferences(_firebaseDb.currentUser!, preferences);
      }
      
      return result;
    } catch (e) {
      debugPrint('[DatabaseManager] Error saving preferences: $e');
      return false;
    }
  }

  /// Get user preferences from local database
  Future<Map<String, dynamic>?> getUserPreferences(int userId) {
    return _sqliteDb.getUserPreferences(userId);
  }

  // ============================================================================
  // SYNC OPERATIONS
  // ============================================================================

  /// Get unsynced workouts for a user
  Future<List<Map<String, dynamic>>> getUnsyncedWorkouts(int userId) {
    return _sqliteDb.getUnsyncedWorkouts(userId);
  }

  /// Mark workout as synced
  Future<bool> markWorkoutSynced(int workoutId, String? firebaseDocId) {
    return _sqliteDb.markWorkoutSynced(workoutId, firebaseDocId);
  }

  /// Get sync status information
  Future<Map<String, dynamic>> getSyncStatus(int userId) async {
    try {
      final unsyncedWorkouts = await _sqliteDb.getUnsyncedWorkouts(userId);
      
      return {
        'isOnline': _firebaseDb.isOnline,
        'firebaseEnabled': _firebaseDb.isInitialized,
        'unsyncedWorkoutCount': unsyncedWorkouts.length,
        'lastChecked': DateTime.now().toIso8601String(),
      };
    } catch (e) {
      debugPrint('[DatabaseManager] Error getting sync status: $e');
      return {'error': e.toString()};
    }
  }

  // ============================================================================
  // SENSOR READING OPERATIONS - IMU Data
  // ============================================================================

  /// Save IMU sensor reading locally
  Future<bool> saveSensorReading(int userId, Map<String, dynamic> sensorData) {
    return _sqliteDb.saveSensorReading(userId, sensorData);
  }

  /// Save multiple sensor readings (batch)
  Future<int> saveSensorReadingsBatch(List<Map<String, dynamic>> readings) {
    return _sqliteDb.saveSensorReadingsBatch(readings);
  }

  /// Save multiple LiftRight telemetry readings (batch) - EMG + dual-IMU
  /// orientation + joint angle, for master and slave units.
  Future<int> saveTelemetryBatch(List<Map<String, dynamic>> readings) {
    return _sqliteDb.saveTelemetryBatch(readings);
  }

  /// Get sensor readings for a user
  Future<List<Map<String, dynamic>>> getSensorReadingsForUser(
    int userId, {
    int? startTime,
    int? endTime,
    int limit = 100,
  }) {
    return _sqliteDb.getSensorReadingsForUser(
      userId,
      startTime: startTime,
      endTime: endTime,
      limit: limit,
    );
  }

  /// Get latest sensor reading
  Future<Map<String, dynamic>?> getLatestSensorReading(int userId) {
    return _sqliteDb.getLatestSensorReading(userId);
  }

  /// Get unsynced sensor readings
  Future<List<Map<String, dynamic>>> getUnsyncedSensorReadings(int userId) {
    return _sqliteDb.getUnsyncedSensorReadings(userId);
  }

  /// Mark sensor readings as synced
  Future<bool> markSensorReadingsSynced(List<String> readingIds, String? firebaseDocId) {
    return _sqliteDb.markSensorReadingsSynced(readingIds, firebaseDocId);
  }

  /// Delete old sensor readings
  Future<int> deleteSensorReadingsOlderThan(int daysAgo) {
    return _sqliteDb.deleteSensorReadingsOlderThan(daysAgo);
  }

  /// Get sensor statistics
  Future<Map<String, dynamic>> getSensorStatistics(int userId, int startTime, int endTime) {
    return _sqliteDb.getSensorStatistics(userId, startTime, endTime);
  }

  // ============================================================================
  // CLEANUP
  // ============================================================================

  /// Close databases
  Future<void> close() async {
    await _sqliteDb.close();
    debugPrint('[DatabaseManager] Closed');
  }
}
