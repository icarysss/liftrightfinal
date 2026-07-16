import 'package:flutter/material.dart';
import '../database_helper.dart';
import '../models/user.dart';
import 'firebase_sync_service.dart';
import 'sync_manager.dart';
import 'ai_service.dart';

class AuthService extends ChangeNotifier {
  static final AuthService _instance = AuthService._internal();
  factory AuthService() => _instance;

  AuthService._internal();

  final DatabaseHelper _dbHelper = DatabaseHelper();
  final FirebaseSyncService _firebaseSync = FirebaseSyncService();
  final SyncManager _syncManager = SyncManager();
  final AiService _aiService = AiService();
  User? _currentUser;
  String? _firebaseUid;

  User? get currentUser => _currentUser;
  int? get currentUserId => _currentUser?.id;
  String? get firebaseUid => _firebaseUid;
  bool get isAuthenticated => _currentUser != null;
  bool get hasFirebaseSync => _firebaseSync.isInitialized && _firebaseUid != null;

  // Initialize the service (call this in main.dart)
  Future<void> initialize() async {
    try {
      // Initialize Firebase sync (gracefully handles missing config)
      await _firebaseSync.initialize();
      
      // Enable offline persistence only if Firebase initialized
      if (_firebaseSync.isInitialized) {
        await _firebaseSync.enableOfflinePersistence();
      }
      
      debugPrint('[AuthService] ✅ Service initialized (Firebase: ${_firebaseSync.isInitialized ? 'enabled' : 'disabled'})');
    } catch (e) {
      debugPrint('[AuthService] ⚠️ Init error (app continues offline): $e');
    }
  }

  // Register a new user (with comprehensive sync)
  Future<AuthResult> register({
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
      // Normalize email: trim and convert to lowercase
      final normalizedEmail = email.trim().toLowerCase();

      // Validate input
      if (normalizedEmail.isEmpty || password.isEmpty || name.isEmpty) {
        return AuthResult.failure('All required fields must be filled');
      }

      if (password.length < 6) {
        return AuthResult.failure('Password must be at least 6 characters');
      }

      if (!normalizedEmail.contains('@')) {
        return AuthResult.failure('Please enter a valid email');
      }

      debugPrint('[AuthService] Starting registration for: $normalizedEmail');

      // Check if user already exists locally (with normalized email)
      final existingUser = await _dbHelper.getUserByEmail(normalizedEmail);

      if (existingUser != null) {
        debugPrint('[AuthService] Email already registered: $normalizedEmail');
        return AuthResult.failure('Email already registered');
      }

      debugPrint('[AuthService] Email is available, proceeding with registration');

      // Use SyncManager for comprehensive registration
      final registrationSuccess = await _syncManager.registerAndSyncUser(
        email: normalizedEmail,
        password: password,
        name: name.trim(),
        age: age,
        sex: sex,
        height: height,
        weight: weight,
        heightUnit: heightUnit,
        weightUnit: weightUnit,
        activityLevel: activityLevel,
        fitnessLevel: fitnessLevel,
      );

      if (!registrationSuccess) {
        debugPrint('[AuthService] SyncManager registration failed');
        return AuthResult.failure('Failed to create account');
      }

      debugPrint('[AuthService] SyncManager registration succeeded');

      // Try Firebase registration if available and online
      if (_firebaseSync.isInitialized && _firebaseSync.isOnline) {
        final user = User(
          email: normalizedEmail,
          password: password,
          name: name.trim(),
          age: age,
          sex: sex,
          height: height,
          weight: weight,
          heightUnit: heightUnit,
          weightUnit: weightUnit,
          activityLevel: activityLevel,
          fitnessLevel: fitnessLevel,
          createdAt: DateTime.now().toIso8601String(),
        );

        final firebaseSuccess = await _firebaseSync.registerUserWithFirebase(
          email: normalizedEmail,
          password: password,
          userData: user,
        );

        if (firebaseSuccess) {
          _firebaseUid = _firebaseSync.getCurrentUserUid();
          debugPrint('[AuthService] Registered with Firebase: $_firebaseUid');
        }
      }

      // Get the created user (with normalized email)
      final userMap = await _dbHelper.getUserByEmail(normalizedEmail);
      if (userMap != null) {
        _currentUser = User.fromMap(userMap);
        notifyListeners();
        debugPrint('[AuthService] Registration completed successfully for: $normalizedEmail');
        return AuthResult.success(_currentUser!);
      }

      debugPrint('[AuthService] Failed to retrieve user after registration');
      return AuthResult.failure('Failed to retrieve user after registration');
    } catch (e) {
      debugPrint('[AuthService] Registration error: $e');
      return AuthResult.failure('Registration failed: ${e.toString()}');
    }
  }

  // Login user (with comprehensive sync)
  Future<AuthResult> login(String email, String password) async {
    try {
      if (email.isEmpty || password.isEmpty) {
        return AuthResult.failure('Email and password are required');
      }

      // Try Firebase login first if available and online
      if (_firebaseSync.isInitialized && _firebaseSync.isOnline) {
        final firebaseUid = await _firebaseSync.authenticateUserWithFirebase(
          email: email,
          password: password,
        );

        if (firebaseUid != null) {
          _firebaseUid = firebaseUid;
          final firebaseUserData =
              await _firebaseSync.fetchUserFromFirebase(firebaseUid);

          if (firebaseUserData != null) {
            _currentUser = User.fromMap(firebaseUserData);
            
            // Get local user ID and sync
            final localUser = await _dbHelper.getUserByEmail(email);
            if (localUser != null && (localUser['user_id'] ?? localUser['id']) != null) {
              final userId = (localUser['user_id'] ?? localUser['id']) as int;
              await _syncManager.loginAndSyncUser(
                userId: userId,
                firebaseUid: firebaseUid,
              );
            }
            
            debugPrint('[AuthService] Firebase login successful: $_firebaseUid');
            notifyListeners();
            return AuthResult.success(_currentUser!);
          }
        }
      }

      // Fall back to local authentication
      final userMap = await _dbHelper.loginUser(email, password);

      if (userMap != null) {
        _currentUser = User.fromMap(userMap);
        
        // Perform local sync if user ID available
        final userId = (userMap['user_id'] ?? userMap['id']) as int?;
        if (userId != null && userId > 0) {
          await _aiService.loadUserProfile(userId);
          await _dbHelper.updateLastSync(userId);
        }
        
        debugPrint('[AuthService] Local login successful');
        notifyListeners();
        return AuthResult.success(_currentUser!);
      } else {
        return AuthResult.failure('Invalid email or password');
      }
    } catch (e) {
      debugPrint('[AuthService] Login error: $e');
      return AuthResult.failure('Login failed: ${e.toString()}');
    }
  }

  // Logout user
  Future<void> logout() async {
    try {
      if (_firebaseSync.isInitialized) {
        await _firebaseSync.signOutFirebase();
      }

      _currentUser = null;
      _firebaseUid = null;

      debugPrint('[AuthService] User logged out');
      notifyListeners();
    } catch (e) {
      debugPrint('[AuthService] Logout error: $e');
    }
  }

  // Clear all app data (debug/recovery function)
  Future<void> clearAllData() async {
    try {
      await _dbHelper.clearAllData();
      _currentUser = null;
      _firebaseUid = null;
      debugPrint('[AuthService] All app data cleared');
      notifyListeners();
    } catch (e) {
      debugPrint('[AuthService] Error clearing data: $e');
    }
  }

  // Validate database and account creation flow
  Future<Map<String, dynamic>> validateDatabaseAndRegistration() async {
    try {
      debugPrint('[AuthService] Starting database validation...');
      final results = await _dbHelper.validateDatabase();
      debugPrint('[AuthService] Validation results: ${results['status']}');
      return results;
    } catch (e) {
      debugPrint('[AuthService] Validation error: $e');
      return {
        'status': 'error',
        'error': e.toString(),
        'issues': [e.toString()],
      };
    }
  }

  // Update current user profile (with sync)
  Future<AuthResult> updateProfile({
    String? name,
    int? age,
    String? sex,
    double? height,
    double? weight,
    String? heightUnit,
    String? weightUnit,
    int? activityLevel,
    int? fitnessLevel,
  }) async {
    if (_currentUser == null) {
      return AuthResult.failure('No user logged in');
    }

    try {
      final updateData = <String, dynamic>{};
      if (name != null) updateData['name'] = name;
      if (age != null) updateData['age'] = age;
      if (sex != null) updateData['sex'] = sex;
      if (height != null) updateData['height'] = height;
      if (weight != null) updateData['weight'] = weight;
      if (heightUnit != null) updateData['height_unit'] = heightUnit;
      if (weightUnit != null) updateData['weight_unit'] = weightUnit;
      if (activityLevel != null) updateData['activity_level'] = activityLevel;
      if (fitnessLevel != null) updateData['fitness_level'] = fitnessLevel;

      // Use SyncManager for comprehensive update
      final updateSuccess = await _syncManager.updateUserProfileAndSync(
        userId: _currentUser!.id!,
        firebaseUid: _firebaseUid,
        updates: updateData,
      );

      if (updateSuccess) {
        // Reload current user
        final updatedUserMap = await _dbHelper.getUserById(_currentUser!.id!);

        if (updatedUserMap != null) {
          _currentUser = User.fromMap(updatedUserMap);
          notifyListeners();
          return AuthResult.success(_currentUser!);
        }
      }

      return AuthResult.failure('Failed to update profile');
    } catch (e) {
      debugPrint('[AuthService] Update profile error: $e');
      return AuthResult.failure('Update failed: ${e.toString()}');
    }
  }

  // Get user progress data
  Future<Map<String, dynamic>> getUserProgress() async {
    if (_currentUser == null) {
      return {};
    }

    try {
      return await _dbHelper.getUserProgress(_currentUser!.id!);
    } catch (e) {
      debugPrint('[AuthService] Get progress error: $e');
      return {};
    }
  }

  // Save workout session locally and sync to Firebase when available
  Future<bool> saveWorkoutSession({
    required String exerciseName,
    required int sets,
    required int reps,
    required double weight,
    required int caloriesBurned,
    required int durationMinutes,
  }) async {
    if (_currentUser == null) return false;

    try {
      // Validate user ID
      if (_currentUser!.id == null || _currentUser!.id! <= 0) {
        debugPrint('[AuthService] Invalid user ID for workout save');
        return false;
      }

      // Get or create exercise ID from exercise name
      int exerciseId = 1; // Default exercise ID
      try {
        // Try to find exercise by name if database helper has this method
        final exercise = await _dbHelper.getExerciseByName(exerciseName).catchError((_) => null);
        if (exercise != null && exercise['exercise_id'] != null) {
          exerciseId = exercise['exercise_id'] as int;
        }
      } catch (e) {
        debugPrint('[AuthService] Could not lookup exercise: $e, using default ID');
      }

      final workoutData = {
        'user_id': _currentUser!.id,
        'exercise_id': exerciseId,
        'exercise_name': exerciseName,
        'date': DateTime.now().toIso8601String(),
        'duration': durationMinutes,
        'sets_completed': sets,
        'reps_completed': reps,
        'weight_used': weight,
        'calories_burned': caloriesBurned,
        'notes': 'Completed $sets sets of $exerciseName',
      };

      // Use SyncManager for comprehensive workout saving
      return await _syncManager.saveWorkoutAndSync(
        userId: _currentUser!.id!,
        firebaseUid: _firebaseUid,
        workoutData: workoutData,
      );
    } catch (e) {
      debugPrint('[AuthService] Save workout session error: $e');
      return false;
    }
  }

  Future<List<Map<String, dynamic>>> getWorkoutHistory() async {
    if (_currentUser == null) return [];

    try {
      return await _dbHelper.getWorkoutHistory(_currentUser!.id!);
    } catch (e) {
      debugPrint('[AuthService] Get workout history error: $e');
      return [];
    }
  }

  // Check if email is available
  Future<bool> isEmailAvailable(String email) async {
    try {
      final existingUser = await _dbHelper.getUserByEmail(email);
      return existingUser == null;
    } catch (e) {
      return false;
    }
  }

  // Sync workout session to Firebase
  Future<bool> syncWorkoutToFirebase(Map<String, dynamic> workoutData) async {
    if (!hasFirebaseSync) return false;

    try {
      return await _firebaseSync.saveWorkoutSessionToFirebase(
        uid: _firebaseUid!,
        workoutData: workoutData,
      );
    } catch (e) {
      debugPrint('[AuthService] Sync workout error: $e');
      return false;
    }
  }

  // Fetch workout history from Firebase
  Future<List<Map<String, dynamic>>> fetchWorkoutHistoryFromFirebase() async {
    if (!hasFirebaseSync) return [];

    try {
      return await _firebaseSync.fetchWorkoutHistoryFromFirebase(_firebaseUid!);
    } catch (e) {
      debugPrint('[AuthService] Fetch workouts error: $e');
      return [];
    }
  }

  // Sync user stats to Firebase
  Future<bool> syncUserStatsToFirebase(Map<String, dynamic> statsData) async {
    if (!hasFirebaseSync) return false;

    try {
      return await _firebaseSync.saveUserStatsToFirebase(
        uid: _firebaseUid!,
        statsData: statsData,
      );
    } catch (e) {
      debugPrint('[AuthService] Sync stats error: $e');
      return false;
    }
  }

  // Fetch user stats from Firebase
  Future<List<Map<String, dynamic>>> fetchUserStatsFromFirebase() async {
    if (!hasFirebaseSync) return [];

    try {
      return await _firebaseSync.fetchUserStatsFromFirebase(_firebaseUid!);
    } catch (e) {
      debugPrint('[AuthService] Fetch stats error: $e');
      return [];
    }
  }
}

// Result class for authentication operations
class AuthResult {
  final bool success;
  final User? user;
  final String? error;

  AuthResult._({required this.success, this.user, this.error});

  factory AuthResult.success(User user) {
    return AuthResult._(success: true, user: user);
  }

  factory AuthResult.failure(String error) {
    return AuthResult._(success: false, error: error);
  }
}
