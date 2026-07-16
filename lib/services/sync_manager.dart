import 'package:flutter/foundation.dart' show debugPrint, ChangeNotifier;
import '../database_helper.dart';
import 'firebase_sync_service.dart';
import 'ai_service.dart';

class SyncManager extends ChangeNotifier {
  static final SyncManager _instance = SyncManager._internal();
  factory SyncManager() => _instance;

  SyncManager._internal();

  final DatabaseHelper _dbHelper = DatabaseHelper();
  final FirebaseSyncService _firebaseSync = FirebaseSyncService();
  final AiService _aiService = AiService();

  bool _isSyncing = false;
  String? _syncStatus;
  DateTime? _lastSyncTime;

  bool get isSyncing => _isSyncing;
  String? get syncStatus => _syncStatus;
  DateTime? get lastSyncTime => _lastSyncTime;

  /// Comprehensive user registration sync
  Future<bool> registerAndSyncUser({
    required String email,
    required String password,
    required String name,
    int? age,
    String? sex,
    double? height,
    double? weight,
    String heightUnit = 'cm',
    String weightUnit = 'kg',
    int activityLevel = 0,
    int fitnessLevel = 0,
  }) async {
    try {
      _setSyncStatus('Registering user...');

      // Register locally with provided parameters
      final userId = await _dbHelper.registerUser(
        email: email,
        passwordHash: password,
        name: name,
        age: age,
        sex: sex,
        heightCm: height,
        weightKg: weight,
        activityLevel: activityLevel,
        fitnessLevel: fitnessLevel,
      );

      if (userId <= 0) {
        throw Exception('Failed to create local user account');
      }

      debugPrint('[SyncManager] User registered with ID: $userId');

      // Create default user preferences (non-blocking)
      try {
        await _dbHelper.saveUserPreferences(userId, {
          'theme_mode': 'light',
          'notifications_enabled': 1,
          'workout_reminders': 1,
          'ai_personalization': 1,
          'language': 'en',
          'metric_system': 'metric',
          'privacy_level': 0,
        });
        debugPrint('[SyncManager] User preferences created for user: $userId');
      } catch (e) {
        debugPrint('[SyncManager] Warning: Failed to create preferences: $e');
        // Don't fail registration if preferences fail - continue
      }

      // Load AI profile (non-blocking)
      try {
        await _aiService.loadUserProfile(userId);
        debugPrint('[SyncManager] AI profile loaded for user: $userId');
      } catch (e) {
        debugPrint('[SyncManager] Warning: Failed to load AI profile: $e');
        // Don't fail registration if AI profile fails - continue
      }

      _setSyncStatus('User registered successfully');
      debugPrint('[SyncManager] User registration completed: $userId');
      return true;
    } catch (e) {
      _setSyncStatus('Registration failed: $e');
      debugPrint('[SyncManager] Registration error: $e');
      return false;
    }
  }

  /// Comprehensive user login and data sync
  Future<bool> loginAndSyncUser({
    required int userId,
    required String firebaseUid,
  }) async {
    try {
      _setSyncStatus('Syncing user data...');

      // Update Firebase UID
      await _dbHelper.updateUserFirebaseUid(userId, firebaseUid);

      // Load AI profile
      await _aiService.loadUserProfile(userId);

      // Sync all local data to Firebase if online
      if (_firebaseSync.isOnline) {
        await syncAllUserDataToFirebase(userId, firebaseUid);
      }

      // Fetch latest data from Firebase if online
      if (_firebaseSync.isOnline) {
        await syncAllDataFromFirebase(userId, firebaseUid);
      }

      await _dbHelper.updateLastSync(userId);
      _lastSyncTime = DateTime.now();
      _setSyncStatus('Sync complete');

      debugPrint('[SyncManager] User synced: $userId');
      return true;
    } catch (e) {
      _setSyncStatus('Sync failed: $e');
      debugPrint('[SyncManager] Sync error: $e');
      return false;
    }
  }

  /// Sync all user data to Firebase
  Future<void> syncAllUserDataToFirebase(int userId, String firebaseUid) async {
    try {
      _isSyncing = true;
      notifyListeners();

      final user = await _dbHelper.getUserById(userId);
      if (user == null) return;

      // Sync main user data
      _setSyncStatus('Syncing profile...');
      await _firebaseSync.syncAllUserDataToFirebase(
        uid: firebaseUid,
        userData: user,
      );

      // Sync user preferences
      _setSyncStatus('Syncing preferences...');
      final preferences = await _dbHelper.getUserPreferences(userId);
      if (preferences != null) {
        await _firebaseSync.saveUserPreferencesToFirebase(
          uid: firebaseUid,
          preferences: preferences,
        );
      }

      // Sync AI profile
      _setSyncStatus('Syncing AI profile...');
      if (_aiService.aiInsights != null) {
        await _firebaseSync.saveAIProfileToFirebase(
          uid: firebaseUid,
          aiProfile: _aiService.aiInsights!,
        );
      }

      // Sync unsynced workout history
      _setSyncStatus('Syncing workout history...');
      final unsyncedWorkouts = await _dbHelper.getUnsyncedWorkoutHistory(userId);
      for (final workout in unsyncedWorkouts) {
        final success = await _firebaseSync.saveWorkoutSessionToFirebase(
          uid: firebaseUid,
          workoutData: workout,
        );
        if (success) {
          await _dbHelper.markWorkoutHistorySynced(workout['session_id'] as int, '');
        }
      }

      // Sync unsynced user stats
      _setSyncStatus('Syncing statistics...');
      final unsyncedStats = await _dbHelper.getUnsyncedUserStats(userId);
      for (final stat in unsyncedStats) {
        final success = await _firebaseSync.saveUserStatsToFirebase(
          uid: firebaseUid,
          statsData: stat,
        );
        if (success) {
          // Mark as synced (no specific doc ID available, use null)
          await _dbHelper.markUserStatsSynced(stat['stats_id'] as int, firebaseDocId: null);
        }
      }

      debugPrint('[SyncManager] All data synced to Firebase');
    } catch (e) {
      debugPrint('[SyncManager] Firebase sync error: $e');
    } finally {
      _isSyncing = false;
      notifyListeners();
    }
  }

  /// Sync all data from Firebase to local database
  Future<void> syncAllDataFromFirebase(int userId, String firebaseUid) async {
    try {
      _isSyncing = true;
      notifyListeners();

      _setSyncStatus('Downloading profile...');
      final firebaseData = await _firebaseSync.fetchAllUserDataFromFirebase(firebaseUid);

      if (firebaseData == null) return;

      // Update user profile if newer
      if (firebaseData['user'] != null) {
        await _dbHelper.updateUser(userId, firebaseData['user']);
      }

      // Fetch and store preferences
      _setSyncStatus('Downloading preferences...');
      final firebasePrefs = await _firebaseSync.fetchUserPreferencesFromFirebase(firebaseUid);
      if (firebasePrefs != null) {
        await _dbHelper.saveUserPreferences(userId, firebasePrefs);
      }

      // Fetch and store AI profile
      _setSyncStatus('Downloading AI insights...');
      final aiProfile = await _firebaseSync.fetchAIProfileFromFirebase(firebaseUid);
      if (aiProfile != null) {
        // Store in memory for UI
        // Can be extended to store in database
      }

      debugPrint('[SyncManager] All data synced from Firebase');
    } catch (e) {
      debugPrint('[SyncManager] Local sync error: $e');
    } finally {
      _isSyncing = false;
      notifyListeners();
    }
  }

  /// Update user profile and sync
  Future<bool> updateUserProfileAndSync({
    required int userId,
    required String? firebaseUid,
    required Map<String, dynamic> updates,
  }) async {
    try {
      _setSyncStatus('Updating profile...');

      // Update locally
      final rowsAffected = await _dbHelper.updateUser(userId, updates);
      if (rowsAffected == 0) return false;

      // Sync to Firebase if available
      if (firebaseUid != null && _firebaseSync.isOnline) {
        await _firebaseSync.syncAllUserDataToFirebase(
          uid: firebaseUid,
          userData: updates,
        );
      }

      // Reload AI profile with updated data
      await _aiService.loadUserProfile(userId);

      _setSyncStatus('Profile updated');
      debugPrint('[SyncManager] User profile updated: $userId');
      return true;
    } catch (e) {
      _setSyncStatus('Update failed: $e');
      debugPrint('[SyncManager] Update error: $e');
      return false;
    }
  }

  /// Save workout and sync
  Future<bool> saveWorkoutAndSync({
    required int userId,
    required String? firebaseUid,
    required Map<String, dynamic> workoutData,
  }) async {
    try {
      _setSyncStatus('Saving workout...');

      // Validate required IDs before attempting to save
      final workoutUserId = workoutData['user_id'] as int? ?? 0;
      final exerciseId = workoutData['exercise_id'] as int? ?? 0;
      
      if (workoutUserId <= 0) {
        final errorMsg = '[SyncManager] Invalid user ID: $workoutUserId (required for workout)';
        debugPrint(errorMsg);
        _setSyncStatus(errorMsg);
        return false;
      }
      
      if (exerciseId <= 0) {
        final errorMsg = '[SyncManager] Invalid exercise ID: $exerciseId (required for workout)';
        debugPrint(errorMsg);
        _setSyncStatus(errorMsg);
        return false;
      }

      // Save locally
      final workoutId = await _dbHelper.logWorkoutHistory(workoutData);
      if (workoutId <= 0) return false;

      // Sync to Firebase if available
      if (firebaseUid != null && _firebaseSync.isOnline) {
        final success = await _firebaseSync.saveWorkoutSessionToFirebase(
          uid: firebaseUid,
          workoutData: workoutData,
        );
        if (success) {
          await _dbHelper.markWorkoutHistorySynced(workoutId, '');
        }
      }

      _setSyncStatus('Workout saved');
      return true;
    } catch (e) {
      _setSyncStatus('Workout save failed: $e');
      debugPrint('[SyncManager] Workout save error: $e');
      return false;
    }
  }

  /// Save user stats and sync
  Future<bool> saveUserStatsAndSync({
    required int userId,
    required String? firebaseUid,
    required Map<String, dynamic> statsData,
  }) async {
    try {
      _setSyncStatus('Saving statistics...');

      // Save locally
      final statsId = await _dbHelper.insertUserStats(statsData);
      if (statsId <= 0) return false;

      // Sync to Firebase if available
      if (firebaseUid != null && _firebaseSync.isOnline) {
        final success = await _firebaseSync.saveUserStatsToFirebase(
          uid: firebaseUid,
          statsData: statsData,
        );
        if (success) {
          // Mark as synced (no specific doc ID available from service)
          await _dbHelper.markUserStatsSynced(statsId, firebaseDocId: null);
        }
      }

      _setSyncStatus('Statistics saved');
      return true;
    } catch (e) {
      _setSyncStatus('Stats save failed: $e');
      debugPrint('[SyncManager] Stats save error: $e');
      return false;
    }
  }

  /// Update user preferences and sync
  Future<bool> updatePreferencesAndSync({
    required int userId,
    required String? firebaseUid,
    required Map<String, dynamic> preferences,
  }) async {
    try {
      _setSyncStatus('Updating preferences...');

      // Update locally
      await _dbHelper.saveUserPreferences(userId, preferences);

      // Sync to Firebase if available
      if (firebaseUid != null && _firebaseSync.isOnline) {
        await _firebaseSync.saveUserPreferencesToFirebase(
          uid: firebaseUid,
          preferences: preferences,
        );
      }

      _setSyncStatus('Preferences updated');
      return true;
    } catch (e) {
      _setSyncStatus('Preferences update failed: $e');
      debugPrint('[SyncManager] Preferences update error: $e');
      return false;
    }
  }

  /// Get all user data for sync status check
  Future<Map<String, dynamic>> getAllUserSyncData(int userId) async {
    try {
      final user = await _dbHelper.getUserById(userId);
      final preferences = await _dbHelper.getUserPreferences(userId);
      final syncStats = await _dbHelper.getSyncStatistics(userId);
      
      return {
        'user': user,
        'preferences': preferences,
        'sync_statistics': syncStats,
        'sync_status': {
          'last_synced': _lastSyncTime?.toIso8601String(),
          'is_syncing': _isSyncing,
          'firebase_online': _firebaseSync.isOnline,
        },
      };
    } catch (e) {
      debugPrint('[SyncManager] Get sync data error: $e');
      return {};
    }
  }

  void _setSyncStatus(String status) {
    _syncStatus = status;
    debugPrint('[SyncManager] $status');
    notifyListeners();
  }
}
