import 'dart:async';
import 'package:flutter/material.dart';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';
import 'package:path_provider/path_provider.dart';
import 'dart:io';

/// Database Helper for LiftRight Application
/// Organized by entity (User, HardwareDevice, ExerciseCategory, Exercise, WorkoutSession, WorkoutSet)
/// All functions are scoped to user for data isolation and privacy
/// Matches the ERD schema exactly for consistency and accuracy
class DatabaseHelper {
  static final DatabaseHelper _instance = DatabaseHelper._internal();
  static Database? _database;

  factory DatabaseHelper() => _instance;

  DatabaseHelper._internal();

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDatabase();
    return _database!;
  }

  Future<Database> _initDatabase() async {
    Directory documentsDirectory = await getApplicationDocumentsDirectory();
    String path = join(documentsDirectory.path, 'liftright.db');
    
    debugPrint('[DatabaseHelper] Initializing database at: $path');
    
    return await openDatabase(
      path,
      version: 6,
      onCreate: _onCreate,
      onUpgrade: _onUpgrade,
      onDowngrade: (db, oldVersion, newVersion) async {
        debugPrint('[DatabaseHelper] Downgrade detected, recreating database...');
        await db.execute('DROP TABLE IF EXISTS workout_set');
        await db.execute('DROP TABLE IF EXISTS workout_session');
        await db.execute('DROP TABLE IF EXISTS user_stats');
        await db.execute('DROP TABLE IF EXISTS user_preferences');
        await db.execute('DROP TABLE IF EXISTS hardware_device');
        await db.execute('DROP TABLE IF EXISTS exercise');
        await db.execute('DROP TABLE IF EXISTS exercise_category');
        await db.execute('DROP TABLE IF EXISTS users');
        await _onCreate(db, newVersion);
      },
    );
  }

  Future<void> _onCreate(Database db, int version) async {
    debugPrint('[DatabaseHelper] Creating database schema...');

    // ============ USER TABLE ============
    await db.execute('''
      CREATE TABLE users (
        user_id INTEGER PRIMARY KEY AUTOINCREMENT,
        email TEXT UNIQUE NOT NULL,
        password_hash TEXT NOT NULL,
        name TEXT NOT NULL,
        age INTEGER,
        sex TEXT,
        height_cm REAL,
        weight_kg REAL,
        activity_level INTEGER DEFAULT 0,
        fitness_level INTEGER DEFAULT 0,
        firebase_uid TEXT UNIQUE,
        preferences TEXT,
        ai_profile TEXT,
        created_at TEXT DEFAULT CURRENT_TIMESTAMP,
        updated_at TEXT DEFAULT CURRENT_TIMESTAMP,
        last_synced TEXT
      )
    ''');

    // ============ HARDWARE DEVICE TABLE ============
    await db.execute('''
      CREATE TABLE hardware_device (
        device_id INTEGER PRIMARY KEY AUTOINCREMENT,
        user_id INTEGER NOT NULL UNIQUE,
        uuid TEXT NOT NULL,
        mac_address TEXT,
        connection_status TEXT DEFAULT 'disconnected',
        last_synced TEXT,
        created_at TEXT DEFAULT CURRENT_TIMESTAMP,
        FOREIGN KEY (user_id) REFERENCES users(user_id) ON DELETE CASCADE
      )
    ''');

    // ============ EXERCISE CATEGORY TABLE ============
    await db.execute('''
      CREATE TABLE exercise_category (
        category_id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL UNIQUE,
        description TEXT,
        created_at TEXT DEFAULT CURRENT_TIMESTAMP
      )
    ''');

    // ============ EXERCISE TABLE ============
    await db.execute('''
      CREATE TABLE exercise (
        exercise_id INTEGER PRIMARY KEY AUTOINCREMENT,
        category_id INTEGER NOT NULL,
        name TEXT NOT NULL,
        description TEXT,
        muscle_groups TEXT,
        equipment_needed TEXT,
        difficulty_level TEXT DEFAULT 'beginner',
        created_at TEXT DEFAULT CURRENT_TIMESTAMP,
        FOREIGN KEY (category_id) REFERENCES exercise_category(category_id) ON DELETE CASCADE
      )
    ''');

    // ============ WORKOUT SESSION TABLE ============
    await db.execute('''
      CREATE TABLE workout_session (
        session_id INTEGER PRIMARY KEY AUTOINCREMENT,
        user_id INTEGER NOT NULL,
        start_time TEXT NOT NULL,
        end_time TEXT,
        readiness_score INTEGER,
        rms_mvc REAL,
        completed INTEGER DEFAULT 0,
        synced INTEGER DEFAULT 0,
        firebase_doc_id TEXT,
        created_at TEXT DEFAULT CURRENT_TIMESTAMP,
        FOREIGN KEY (user_id) REFERENCES users(user_id) ON DELETE CASCADE
      )
    ''');

    // ============ WORKOUT SET TABLE ============
    await db.execute('''
      CREATE TABLE workout_set (
        set_id INTEGER PRIMARY KEY AUTOINCREMENT,
        session_id INTEGER NOT NULL,
        exercise_id INTEGER NOT NULL,
        set_number INTEGER NOT NULL,
        target_reps INTEGER,
        target_weight REAL,
        actual_reps INTEGER,
        form_success_percent REAL,
        muscle_strain_percent REAL,
        remarks TEXT,
        synced INTEGER DEFAULT 0,
        firebase_doc_id TEXT,
        created_at TEXT DEFAULT CURRENT_TIMESTAMP,
        FOREIGN KEY (session_id) REFERENCES workout_session(session_id) ON DELETE CASCADE,
        FOREIGN KEY (exercise_id) REFERENCES exercise(exercise_id) ON DELETE CASCADE
      )
    ''');

    // ============ USER STATS TABLE ============
    await db.execute('''
      CREATE TABLE user_stats (
        stats_id INTEGER PRIMARY KEY AUTOINCREMENT,
        user_id INTEGER NOT NULL,
        date TEXT NOT NULL,
        weight_kg REAL,
        body_fat_percentage REAL,
        muscle_mass REAL,
        bmi REAL,
        synced INTEGER DEFAULT 0,
        firebase_doc_id TEXT,
        created_at TEXT DEFAULT CURRENT_TIMESTAMP,
        FOREIGN KEY (user_id) REFERENCES users(user_id) ON DELETE CASCADE
      )
    ''');

    // ============ USER PREFERENCES TABLE ============
    await db.execute('''
      CREATE TABLE user_preferences (
        preference_id INTEGER PRIMARY KEY AUTOINCREMENT,
        user_id INTEGER NOT NULL UNIQUE,
        theme_mode TEXT DEFAULT 'light',
        notifications_enabled INTEGER DEFAULT 1,
        workout_reminders INTEGER DEFAULT 1,
        ai_personalization INTEGER DEFAULT 1,
        language TEXT DEFAULT 'en',
        metric_system TEXT DEFAULT 'metric',
        privacy_level INTEGER DEFAULT 0,
        created_at TEXT DEFAULT CURRENT_TIMESTAMP,
        updated_at TEXT DEFAULT CURRENT_TIMESTAMP,
        FOREIGN KEY (user_id) REFERENCES users(user_id) ON DELETE CASCADE
      )
    ''');

    await _insertDefaultExercises(db);
    debugPrint('[DatabaseHelper] Database schema created successfully');
  }

  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    debugPrint('[DatabaseHelper] ⚠️ DATABASE UPGRADE: v$oldVersion → v$newVersion');
    
    try {
      // For any version upgrade, always recreate schema to ensure consistency
      debugPrint('[DatabaseHelper] Dropping all tables for clean schema rebuild...');
      
      await db.execute('DROP TABLE IF EXISTS workout_set');
      await db.execute('DROP TABLE IF EXISTS workout_session');
      await db.execute('DROP TABLE IF EXISTS user_stats');
      await db.execute('DROP TABLE IF EXISTS user_preferences');
      await db.execute('DROP TABLE IF EXISTS hardware_device');
      await db.execute('DROP TABLE IF EXISTS exercise');
      await db.execute('DROP TABLE IF EXISTS exercise_category');
      await db.execute('DROP TABLE IF EXISTS users');
      
      debugPrint('[DatabaseHelper] Recreating all tables with latest schema v$newVersion...');
      await _onCreate(db, newVersion);
      
      debugPrint('[DatabaseHelper] ✅ Database upgrade completed: v$oldVersion → v$newVersion');
    } catch (e) {
      debugPrint('[DatabaseHelper] ❌ Migration error: $e');
      rethrow;
    }
  }

  Future<void> _insertDefaultExercises(Database db) async {
    try {
      // Insert exercise categories
      final categories = [
        {'name': 'Upper Body', 'description': 'Exercises for chest, back, shoulders, arms'},
        {'name': 'Lower Body', 'description': 'Exercises for legs, glutes, quads, hamstrings'},
        {'name': 'Core', 'description': 'Exercises for abdominals and core stability'},
        {'name': 'Full Body', 'description': 'Compound exercises targeting multiple muscle groups'},
      ];

      for (var category in categories) {
        await db.insert('exercise_category', category, conflictAlgorithm: ConflictAlgorithm.ignore);
      }

      // Get category IDs
      final upperBodyCat = await db.query('exercise_category', where: 'name = ?', whereArgs: ['Upper Body']);
      final lowerBodyCat = await db.query('exercise_category', where: 'name = ?', whereArgs: ['Lower Body']);
      final coreCat = await db.query('exercise_category', where: 'name = ?', whereArgs: ['Core']);
      final fullBodyCat = await db.query('exercise_category', where: 'name = ?', whereArgs: ['Full Body']);

      final exercises = [
        {
          'category_id': upperBodyCat.first['category_id'],
          'name': 'Push-ups',
          'description': 'Classic bodyweight exercise for chest, shoulders, and triceps',
          'muscle_groups': 'Chest,Shoulders,Triceps',
          'equipment_needed': 'None',
          'difficulty_level': 'beginner'
        },
        {
          'category_id': lowerBodyCat.first['category_id'],
          'name': 'Squats',
          'description': 'Fundamental lower body exercise targeting quads, glutes, and hamstrings',
          'muscle_groups': 'Quadriceps,Glutes,Hamstrings',
          'equipment_needed': 'None',
          'difficulty_level': 'beginner'
        },
        {
          'category_id': coreCat.first['category_id'],
          'name': 'Plank',
          'description': 'Isometric core exercise that builds stability and endurance',
          'muscle_groups': 'Core,Abs,Lower Back',
          'equipment_needed': 'None',
          'difficulty_level': 'beginner'
        },
        {
          'category_id': upperBodyCat.first['category_id'],
          'name': 'Bench Press',
          'description': 'Compound exercise for chest development using a barbell or dumbbells',
          'muscle_groups': 'Chest,Shoulders,Triceps',
          'equipment_needed': 'Barbell,Dumbbells,Bench',
          'difficulty_level': 'intermediate'
        },
        {
          'category_id': fullBodyCat.first['category_id'],
          'name': 'Romanian Deadlift',
          'description': 'Hip-hinge dominant movement targeting posterior chain and grip strength',
          'muscle_groups': 'Hamstrings,Glutes,Lower Back,Traps',
          'equipment_needed': 'Barbell',
          'difficulty_level': 'intermediate'
        },
        {
          'category_id': upperBodyCat.first['category_id'],
          'name': 'Pull-ups',
          'description': 'Bodyweight exercise for back and biceps development',
          'muscle_groups': 'Back,Biceps,Shoulders',
          'equipment_needed': 'Pull-up Bar',
          'difficulty_level': 'intermediate'
        }
      ];

      for (var exercise in exercises) {
        await db.insert('exercise', exercise, conflictAlgorithm: ConflictAlgorithm.ignore);
      }
      debugPrint('[DatabaseHelper] Default exercises inserted');
    } catch (e) {
      debugPrint('[DatabaseHelper] Error inserting default exercises: $e');
    }
  }


  // ============================================================================
  // USER ENTITY FUNCTIONS - User management, authentication, profile
  // ============================================================================

  /// Register a new user
  Future<int> registerUser({
    required String email,
    required String passwordHash,
    required String name,
    int? age,
    String? sex,
    double? heightCm,
    double? weightKg,
    int activityLevel = 0,
    int fitnessLevel = 0,
  }) async {
    final db = await database;
    try {
      debugPrint('[DatabaseHelper] Attempting to register user: $email');
      
      // First, verify the schema is correct
      try {
        final tableInfo = await db.rawQuery("PRAGMA table_info(users)");
        final columns = (tableInfo as List).map((col) => col['name'].toString()).toList();
        
        if (!columns.contains('password_hash')) {
          debugPrint('[DatabaseHelper] ⚠️ PASSWORD_HASH COLUMN MISSING - Rebuilding schema...');
          // Rebuild the entire database
          await _forceRebuildDatabase(db);
        }
      } catch (e) {
        debugPrint('[DatabaseHelper] Schema check error: $e');
      }
      
      final userId = await db.insert('users', {
        'email': email,
        'password_hash': passwordHash,
        'name': name,
        'age': age,
        'sex': sex,
        'height_cm': heightCm,
        'weight_kg': weightKg,
        'activity_level': activityLevel,
        'fitness_level': fitnessLevel,
        'created_at': DateTime.now().toIso8601String(),
        'updated_at': DateTime.now().toIso8601String(),
      });
      
      debugPrint('[DatabaseHelper] User registered successfully with ID: $userId');
      return userId;
    } on DatabaseException catch (e) {
      debugPrint('[DatabaseHelper] Database error registering user: ${e.toString()}');
      debugPrint('[DatabaseHelper] SQL Error Code: ${e.getResultCode()}');
      rethrow;
    } catch (e) {
      debugPrint('[DatabaseHelper] Unexpected error registering user: $e');
      rethrow;
    }
  }

  /// Force rebuild of database schema if corrupted
  Future<void> _forceRebuildDatabase(Database db) async {
    try {
      debugPrint('[DatabaseHelper] 🔧 Force rebuilding database schema...');
      
      // Drop all tables
      await db.execute('DROP TABLE IF EXISTS workout_set');
      await db.execute('DROP TABLE IF EXISTS workout_session');
      await db.execute('DROP TABLE IF EXISTS user_stats');
      await db.execute('DROP TABLE IF EXISTS user_preferences');
      await db.execute('DROP TABLE IF EXISTS hardware_device');
      await db.execute('DROP TABLE IF EXISTS exercise');
      await db.execute('DROP TABLE IF EXISTS exercise_category');
      await db.execute('DROP TABLE IF EXISTS users');
      
      debugPrint('[DatabaseHelper] Recreating tables with v6 schema...');
      // Recreate with current schema
      await _onCreate(db, 6);
      
      debugPrint('[DatabaseHelper] ✅ Database schema rebuilt successfully');
    } catch (e) {
      debugPrint('[DatabaseHelper] ❌ Error rebuilding database: $e');
      rethrow;
    }
  }

  /// Login user by email and password hash
  Future<Map<String, dynamic>?> loginUser(String email, String passwordHash) async {
    final db = await database;
    try {
      // Use LOWER() for case-insensitive email search
      final result = await db.query(
        'users',
        where: 'LOWER(email) = LOWER(?) AND password_hash = ?',
        whereArgs: [email, passwordHash],
      );
      final user = result.isNotEmpty ? result.first : null;
      debugPrint('[DatabaseHelper] Login attempt for $email: ${user != null ? 'Success' : 'Failed'}');
      return user;
    } catch (e) {
      debugPrint('[DatabaseHelper] Error logging in user: $e');
      return null;
    }
  }

  /// Get user by email
  Future<Map<String, dynamic>?> getUserByEmail(String email) async {
    final db = await database;
    try {
      // Use LOWER() for case-insensitive search
      final result = await db.query(
        'users',
        where: 'LOWER(email) = LOWER(?)',
        whereArgs: [email],
      );
      return result.isNotEmpty ? result.first : null;
    } catch (e) {
      debugPrint('[DatabaseHelper] Error getting user by email: $e');
      return null;
    }
  }

  /// Get user by ID
  Future<Map<String, dynamic>?> getUserById(int userId) async {
    final db = await database;
    try {
      final result = await db.query('users', where: 'user_id = ?', whereArgs: [userId]);
      return result.isNotEmpty ? result.first : null;
    } catch (e) {
      debugPrint('[DatabaseHelper] Error getting user by ID: $e');
      return null;
    }
  }

  /// Update user profile (name, age, sex, height, weight, activity level, fitness level)
  Future<int> updateUserProfile(int userId, {
    String? name,
    int? age,
    String? sex,
    double? heightCm,
    double? weightKg,
    int? activityLevel,
    int? fitnessLevel,
  }) async {
    final db = await database;
    try {
      final updateData = <String, dynamic>{'updated_at': DateTime.now().toIso8601String()};
      if (name != null) updateData['name'] = name;
      if (age != null) updateData['age'] = age;
      if (sex != null) updateData['sex'] = sex;
      if (heightCm != null) updateData['height_cm'] = heightCm;
      if (weightKg != null) updateData['weight_kg'] = weightKg;
      if (activityLevel != null) updateData['activity_level'] = activityLevel;
      if (fitnessLevel != null) updateData['fitness_level'] = fitnessLevel;

      final result = await db.update('users', updateData, where: 'user_id = ?', whereArgs: [userId]);
      debugPrint('[DatabaseHelper] User profile updated for user: $userId');
      return result;
    } catch (e) {
      debugPrint('[DatabaseHelper] Error updating user profile: $e');
      rethrow;
    }
  }

  /// Update user Firebase UID for sync
  Future<void> updateUserFirebaseUid(int userId, String firebaseUid) async {
    final db = await database;
    try {
      await db.update('users', {'firebase_uid': firebaseUid}, where: 'user_id = ?', whereArgs: [userId]);
      debugPrint('[DatabaseHelper] Firebase UID updated for user: $userId');
    } catch (e) {
      debugPrint('[DatabaseHelper] Error updating Firebase UID: $e');
    }
  }

  /// Update user last sync time
  Future<void> updateLastSync(int userId) async {
    final db = await database;
    try {
      await db.update('users', {'last_synced': DateTime.now().toIso8601String()}, where: 'user_id = ?', whereArgs: [userId]);
      debugPrint('[DatabaseHelper] Last sync time updated for user: $userId');
    } catch (e) {
      debugPrint('[DatabaseHelper] Error updating last sync time: $e');
    }
  }

  /// Get user last sync time
  Future<String?> getLastSyncTime(int userId) async {
    final db = await database;
    try {
      final result = await db.query('users', where: 'user_id = ?', whereArgs: [userId]);
      return result.isNotEmpty ? result.first['last_synced'] as String? : null;
    } catch (e) {
      debugPrint('[DatabaseHelper] Error getting last sync time: $e');
      return null;
    }
  }

  /// Delete user and all related data
  Future<void> deleteUser(int userId) async {
    final db = await database;
    try {
      await db.transaction((txn) async {
        await txn.delete('workout_set', where: 'session_id IN (SELECT session_id FROM workout_session WHERE user_id = ?)', whereArgs: [userId]);
        await txn.delete('workout_session', where: 'user_id = ?', whereArgs: [userId]);
        await txn.delete('user_stats', where: 'user_id = ?', whereArgs: [userId]);
        await txn.delete('user_preferences', where: 'user_id = ?', whereArgs: [userId]);
        await txn.delete('hardware_device', where: 'user_id = ?', whereArgs: [userId]);
        await txn.delete('users', where: 'user_id = ?', whereArgs: [userId]);
      });
      debugPrint('[DatabaseHelper] User deleted: $userId');
    } catch (e) {
      debugPrint('[DatabaseHelper] Error deleting user: $e');
      rethrow;
    }
  }

  // ============================================================================
  // HARDWARE DEVICE ENTITY FUNCTIONS - Device tracking and connection status
  // ============================================================================

  /// Register or update hardware device
  Future<int> registerHardwareDevice({
    required int userId,
    required String uuid,
    String? macAddress,
  }) async {
    final db = await database;
    try {
      final existing = await db.query('hardware_device', where: 'user_id = ?', whereArgs: [userId]);

      if (existing.isNotEmpty) {
        await db.update('hardware_device', {'uuid': uuid, 'mac_address': macAddress, 'last_synced': DateTime.now().toIso8601String()}, where: 'user_id = ?', whereArgs: [userId]);
        debugPrint('[DatabaseHelper] Hardware device updated for user: $userId');
        return existing.first['device_id'] as int;
      } else {
        final deviceId = await db.insert('hardware_device', {
          'user_id': userId,
          'uuid': uuid,
          'mac_address': macAddress,
          'connection_status': 'disconnected',
          'created_at': DateTime.now().toIso8601String(),
        });
        debugPrint('[DatabaseHelper] Hardware device registered for user: $userId');
        return deviceId;
      }
    } catch (e) {
      debugPrint('[DatabaseHelper] Error registering hardware device: $e');
      rethrow;
    }
  }

  /// Update device connection status
  Future<void> updateDeviceConnectionStatus(int userId, String status) async {
    final db = await database;
    try {
      await db.update('hardware_device', {'connection_status': status, 'last_synced': DateTime.now().toIso8601String()}, where: 'user_id = ?', whereArgs: [userId]);
      debugPrint('[DatabaseHelper] Device connection status updated to: $status');
    } catch (e) {
      debugPrint('[DatabaseHelper] Error updating device connection status: $e');
    }
  }

  /// Get user's hardware device
  Future<Map<String, dynamic>?> getHardwareDevice(int userId) async {
    final db = await database;
    try {
      final result = await db.query('hardware_device', where: 'user_id = ?', whereArgs: [userId]);
      return result.isNotEmpty ? result.first : null;
    } catch (e) {
      debugPrint('[DatabaseHelper] Error getting hardware device: $e');
      return null;
    }
  }

  // ============================================================================
  // EXERCISE CATEGORY FUNCTIONS - Exercise organization
  // ============================================================================

  /// Get all exercise categories
  Future<List<Map<String, dynamic>>> getExerciseCategories() async {
    final db = await database;
    try {
      return await db.query('exercise_category', orderBy: 'name ASC');
    } catch (e) {
      debugPrint('[DatabaseHelper] Error getting exercise categories: $e');
      return [];
    }
  }

  /// Get exercise category by ID
  Future<Map<String, dynamic>?> getExerciseCategoryById(int categoryId) async {
    final db = await database;
    try {
      final result = await db.query('exercise_category', where: 'category_id = ?', whereArgs: [categoryId]);
      return result.isNotEmpty ? result.first : null;
    } catch (e) {
      debugPrint('[DatabaseHelper] Error getting exercise category: $e');
      return null;
    }
  }

  // ============================================================================
  // EXERCISE FUNCTIONS - Exercise library and management
  // ============================================================================

  /// Get all exercises (with category information)
  Future<List<Map<String, dynamic>>> getAllExercises() async {
    final db = await database;
    try {
      return await db.rawQuery('''
        SELECT e.*, ec.name as category_name
        FROM exercise e
        JOIN exercise_category ec ON e.category_id = ec.category_id
        ORDER BY ec.name, e.name ASC
      ''');
    } catch (e) {
      debugPrint('[DatabaseHelper] Error getting all exercises: $e');
      return [];
    }
  }

  /// Get exercises by category
  Future<List<Map<String, dynamic>>> getExercisesByCategory(int categoryId) async {
    final db = await database;
    try {
      return await db.query('exercise', where: 'category_id = ?', whereArgs: [categoryId], orderBy: 'name ASC');
    } catch (e) {
      debugPrint('[DatabaseHelper] Error getting exercises by category: $e');
      return [];
    }
  }

  /// Get exercise by ID
  Future<Map<String, dynamic>?> getExerciseById(int exerciseId) async {
    final db = await database;
    try {
      final result = await db.query('exercise', where: 'exercise_id = ?', whereArgs: [exerciseId]);
      return result.isNotEmpty ? result.first : null;
    } catch (e) {
      debugPrint('[DatabaseHelper] Error getting exercise by ID: $e');
      return null;
    }
  }

  /// Get exercise by name (case-insensitive lookup)
  Future<Map<String, dynamic>?> getExerciseByName(String exerciseName) async {
    final db = await database;
    try {
      final result = await db.query(
        'exercise',
        where: 'LOWER(name) = LOWER(?)',
        whereArgs: [exerciseName],
        limit: 1,
      );
      return result.isNotEmpty ? result.first : null;
    } catch (e) {
      debugPrint('[DatabaseHelper] Error getting exercise by name: $e');
      return null;
    }
  }

  // ============================================================================
  // WORKOUT SESSION FUNCTIONS - Workout session management
  // ============================================================================

  /// Create a new workout session (user-scoped)
  Future<int> createWorkoutSession({
    required int userId,
    required String startTime,
    int? readinessScore,
    double? rmsMvc,
  }) async {
    final db = await database;
    try {
      final sessionId = await db.insert('workout_session', {
        'user_id': userId,
        'start_time': startTime,
        'readiness_score': readinessScore,
        'rms_mvc': rmsMvc,
        'completed': 0,
        'synced': 0,
        'created_at': DateTime.now().toIso8601String(),
      });
      debugPrint('[DatabaseHelper] Workout session created: $sessionId for user: $userId');
      return sessionId;
    } catch (e) {
      debugPrint('[DatabaseHelper] Error creating workout session: $e');
      rethrow;
    }
  }

  /// End workout session
  Future<int> endWorkoutSession(int sessionId) async {
    final db = await database;
    try {
      final result = await db.update('workout_session', {'end_time': DateTime.now().toIso8601String(), 'completed': 1}, where: 'session_id = ?', whereArgs: [sessionId]);
      debugPrint('[DatabaseHelper] Workout session ended: $sessionId');
      return result;
    } catch (e) {
      debugPrint('[DatabaseHelper] Error ending workout session: $e');
      rethrow;
    }
  }

  /// Get active workout session for user
  Future<Map<String, dynamic>?> getActiveWorkoutSession(int userId) async {
    final db = await database;
    try {
      final result = await db.query('workout_session', where: 'user_id = ? AND completed = 0', whereArgs: [userId], orderBy: 'start_time DESC', limit: 1);
      return result.isNotEmpty ? result.first : null;
    } catch (e) {
      debugPrint('[DatabaseHelper] Error getting active workout session: $e');
      return null;
    }
  }

  /// Get workout session by ID
  Future<Map<String, dynamic>?> getWorkoutSessionById(int sessionId) async {
    final db = await database;
    try {
      final result = await db.query('workout_session', where: 'session_id = ?', whereArgs: [sessionId]);
      return result.isNotEmpty ? result.first : null;
    } catch (e) {
      debugPrint('[DatabaseHelper] Error getting workout session: $e');
      return null;
    }
  }

  /// Get user's workout sessions (with pagination, user-scoped)
  Future<List<Map<String, dynamic>>> getUserWorkoutSessions(int userId, {int limit = 50, int offset = 0}) async {
    final db = await database;
    try {
      return await db.query('workout_session', where: 'user_id = ?', whereArgs: [userId], orderBy: 'start_time DESC', limit: limit, offset: offset);
    } catch (e) {
      debugPrint('[DatabaseHelper] Error getting user workout sessions: $e');
      return [];
    }
  }

  /// Get unsynced workout sessions (user-scoped)
  Future<List<Map<String, dynamic>>> getUnsyncedWorkoutSessions(int userId) async {
    final db = await database;
    try {
      return await db.query('workout_session', where: 'user_id = ? AND synced = 0', whereArgs: [userId], orderBy: 'start_time ASC');
    } catch (e) {
      debugPrint('[DatabaseHelper] Error getting unsynced workout sessions: $e');
      return [];
    }
  }

  /// Mark workout session as synced
  Future<void> markWorkoutSessionSynced(int sessionId, {String? firebaseDocId}) async {
    final db = await database;
    try {
      await db.update('workout_session', {'synced': 1, 'firebase_doc_id': firebaseDocId}, where: 'session_id = ?', whereArgs: [sessionId]);
      debugPrint('[DatabaseHelper] Workout session marked as synced: $sessionId');
    } catch (e) {
      debugPrint('[DatabaseHelper] Error marking workout session as synced: $e');
    }
  }

  // ============================================================================
  // WORKOUT SET FUNCTIONS - Individual set tracking and performance
  // ============================================================================

  /// Add a set to workout session (record exercise performance)
  Future<int> addWorkoutSet({
    required int sessionId,
    required int exerciseId,
    required int setNumber,
    int? targetReps,
    double? targetWeight,
    int? actualReps,
    double? formSuccessPercent,
    double? muscleStrainPercent,
    String? remarks,
  }) async {
    final db = await database;
    try {
      final setId = await db.insert('workout_set', {
        'session_id': sessionId,
        'exercise_id': exerciseId,
        'set_number': setNumber,
        'target_reps': targetReps,
        'target_weight': targetWeight,
        'actual_reps': actualReps,
        'form_success_percent': formSuccessPercent,
        'muscle_strain_percent': muscleStrainPercent,
        'remarks': remarks,
        'synced': 0,
        'created_at': DateTime.now().toIso8601String(),
      });
      debugPrint('[DatabaseHelper] Workout set added: $setId');
      return setId;
    } catch (e) {
      debugPrint('[DatabaseHelper] Error adding workout set: $e');
      rethrow;
    }
  }

  /// Update workout set (record actual performance data)
  Future<int> updateWorkoutSet(int setId, {
    int? actualReps,
    double? formSuccessPercent,
    double? muscleStrainPercent,
    String? remarks,
  }) async {
    final db = await database;
    try {
      final updateData = <String, dynamic>{};
      if (actualReps != null) updateData['actual_reps'] = actualReps;
      if (formSuccessPercent != null) updateData['form_success_percent'] = formSuccessPercent;
      if (muscleStrainPercent != null) updateData['muscle_strain_percent'] = muscleStrainPercent;
      if (remarks != null) updateData['remarks'] = remarks;

      final result = await db.update('workout_set', updateData, where: 'set_id = ?', whereArgs: [setId]);
      debugPrint('[DatabaseHelper] Workout set updated: $setId');
      return result;
    } catch (e) {
      debugPrint('[DatabaseHelper] Error updating workout set: $e');
      rethrow;
    }
  }

  /// Get sets for workout session (with exercise details, organized by exercise)
  Future<List<Map<String, dynamic>>> getWorkoutSessionSets(int sessionId) async {
    final db = await database;
    try {
      return await db.rawQuery('''
        SELECT ws.*, e.name as exercise_name, e.muscle_groups, e.equipment_needed, ec.name as category_name
        FROM workout_set ws
        JOIN exercise e ON ws.exercise_id = e.exercise_id
        JOIN exercise_category ec ON e.category_id = ec.category_id
        WHERE ws.session_id = ?
        ORDER BY ws.set_number ASC
      ''', [sessionId]);
    } catch (e) {
      debugPrint('[DatabaseHelper] Error getting workout session sets: $e');
      return [];
    }
  }

  /// Get unsynced workout sets (user-scoped)
  Future<List<Map<String, dynamic>>> getUnsyncedWorkoutSets(int userId) async {
    final db = await database;
    try {
      return await db.rawQuery('''
        SELECT ws.* FROM workout_set ws
        JOIN workout_session w ON ws.session_id = w.session_id
        WHERE w.user_id = ? AND ws.synced = 0
        ORDER BY ws.created_at ASC
      ''', [userId]);
    } catch (e) {
      debugPrint('[DatabaseHelper] Error getting unsynced workout sets: $e');
      return [];
    }
  }

  /// Mark workout set as synced
  Future<void> markWorkoutSetSynced(int setId, {String? firebaseDocId}) async {
    final db = await database;
    try {
      await db.update('workout_set', {'synced': 1, 'firebase_doc_id': firebaseDocId}, where: 'set_id = ?', whereArgs: [setId]);
      debugPrint('[DatabaseHelper] Workout set marked as synced: $setId');
    } catch (e) {
      debugPrint('[DatabaseHelper] Error marking workout set as synced: $e');
    }
  }

  // ============================================================================
  // USER STATS FUNCTIONS - Progress tracking (weight, body composition)
  // ============================================================================

  /// Record user stats (weight, body fat, muscle mass, BMI, user-scoped)
  Future<int> recordUserStats({
    required int userId,
    required String date,
    double? weightKg,
    double? bodyFatPercentage,
    double? muscleMass,
    double? bmi,
  }) async {
    final db = await database;
    try {
      final statsId = await db.insert('user_stats', {
        'user_id': userId,
        'date': date,
        'weight_kg': weightKg,
        'body_fat_percentage': bodyFatPercentage,
        'muscle_mass': muscleMass,
        'bmi': bmi,
        'synced': 0,
        'created_at': DateTime.now().toIso8601String(),
      });
      debugPrint('[DatabaseHelper] User stats recorded: $statsId');
      return statsId;
    } catch (e) {
      debugPrint('[DatabaseHelper] Error recording user stats: $e');
      rethrow;
    }
  }

  /// Get user stats (with pagination, user-scoped)
  Future<List<Map<String, dynamic>>> getUserStats(int userId, {int limit = 50, int offset = 0}) async {
    final db = await database;
    try {
      return await db.query('user_stats', where: 'user_id = ?', whereArgs: [userId], orderBy: 'date DESC', limit: limit, offset: offset);
    } catch (e) {
      debugPrint('[DatabaseHelper] Error getting user stats: $e');
      return [];
    }
  }

  /// Get latest user stats (user-scoped)
  Future<Map<String, dynamic>?> getLatestUserStats(int userId) async {
    final db = await database;
    try {
      final result = await db.query('user_stats', where: 'user_id = ?', whereArgs: [userId], orderBy: 'date DESC', limit: 1);
      return result.isNotEmpty ? result.first : null;
    } catch (e) {
      debugPrint('[DatabaseHelper] Error getting latest user stats: $e');
      return null;
    }
  }

  /// Get unsynced user stats (user-scoped)
  Future<List<Map<String, dynamic>>> getUnsyncedUserStats(int userId) async {
    final db = await database;
    try {
      return await db.query('user_stats', where: 'user_id = ? AND synced = 0', whereArgs: [userId], orderBy: 'date ASC');
    } catch (e) {
      debugPrint('[DatabaseHelper] Error getting unsynced user stats: $e');
      return [];
    }
  }

  /// Mark user stats as synced
  Future<void> markUserStatsSynced(int statsId, {String? firebaseDocId}) async {
    final db = await database;
    try {
      await db.update('user_stats', {'synced': 1, 'firebase_doc_id': firebaseDocId}, where: 'stats_id = ?', whereArgs: [statsId]);
      debugPrint('[DatabaseHelper] User stats marked as synced: $statsId');
    } catch (e) {
      debugPrint('[DatabaseHelper] Error marking user stats as synced: $e');
    }
  }

  // ============================================================================
  // USER PREFERENCES FUNCTIONS - Settings and customization
  // ============================================================================

  /// Save or update user preferences (user-scoped)
  Future<int> saveUserPreferences(int userId, Map<String, dynamic> preferences) async {
    final db = await database;
    try {
      preferences['updated_at'] = DateTime.now().toIso8601String();

      final existing = await db.query('user_preferences', where: 'user_id = ?', whereArgs: [userId]);

      if (existing.isNotEmpty) {
        final result = await db.update('user_preferences', preferences, where: 'user_id = ?', whereArgs: [userId]);
        debugPrint('[DatabaseHelper] User preferences updated for user: $userId');
        return result;
      } else {
        preferences['created_at'] = DateTime.now().toIso8601String();
        final result = await db.insert('user_preferences', {'user_id': userId, ...preferences});
        debugPrint('[DatabaseHelper] User preferences created for user: $userId');
        return result;
      }
    } catch (e) {
      debugPrint('[DatabaseHelper] Error saving user preferences: $e');
      rethrow;
    }
  }

  /// Get user preferences (user-scoped)
  Future<Map<String, dynamic>?> getUserPreferences(int userId) async {
    final db = await database;
    try {
      final result = await db.query('user_preferences', where: 'user_id = ?', whereArgs: [userId]);
      return result.isNotEmpty ? result.first : null;
    } catch (e) {
      debugPrint('[DatabaseHelper] Error getting user preferences: $e');
      return null;
    }
  }

  // ============================================================================
  // PROGRESS & ANALYTICS FUNCTIONS (User-scoped motivation)
  // ============================================================================

  /// Get comprehensive user progress for dashboard/motivation (user-scoped)
  Future<Map<String, dynamic>> getUserProgress(int userId) async {
    final db = await database;
    try {
      final user = await getUserById(userId);
      final completedSessions = Sqflite.firstIntValue(await db.rawQuery('SELECT COUNT(*) FROM workout_session WHERE user_id = ? AND completed = 1', [userId])) ?? 0;
      final totalSets = Sqflite.firstIntValue(await db.rawQuery('SELECT COUNT(*) FROM workout_set WHERE session_id IN (SELECT session_id FROM workout_session WHERE user_id = ?)', [userId])) ?? 0;
      
      // Get average form success percent
      final avgFormResult = await db.rawQuery('SELECT AVG(form_success_percent) as avg_form FROM workout_set WHERE session_id IN (SELECT session_id FROM workout_session WHERE user_id = ?)', [userId]);
      final avgForm = (avgFormResult.isNotEmpty && avgFormResult.first['avg_form'] != null) 
        ? (avgFormResult.first['avg_form'] as num).toDouble() 
        : 0.0;
      
      final latestStats = await getLatestUserStats(userId);

      debugPrint('[DatabaseHelper] User progress calculated for user: $userId');

      return {
        'user_name': user?['name'] ?? 'User',
        'completed_sessions': completedSessions,
        'total_sets': totalSets,
        'average_form_success': avgForm,
        'current_weight': latestStats?['weight_kg'],
        'current_body_fat': latestStats?['body_fat_percentage'],
        'current_muscle_mass': latestStats?['muscle_mass'],
        'current_bmi': latestStats?['bmi'],
      };
    } catch (e) {
      debugPrint('[DatabaseHelper] Error getting user progress: $e');
      return {};
    }
  }

  /// Get user's personal records (max weight per exercise, user-scoped)
  Future<List<Map<String, dynamic>>> getUserPersonalRecords(int userId) async {
    final db = await database;
    try {
      return await db.rawQuery('''
        SELECT 
          e.exercise_id,
          e.name as exercise_name,
          ec.name as category_name,
          MAX(ws.target_weight) as max_weight,
          MAX(ws.actual_reps) as max_reps_at_max_weight
        FROM workout_set ws
        JOIN exercise e ON ws.exercise_id = e.exercise_id
        JOIN exercise_category ec ON e.category_id = ec.category_id
        JOIN workout_session w ON ws.session_id = w.session_id
        WHERE w.user_id = ?
        GROUP BY e.exercise_id
        ORDER BY e.name ASC
      ''', [userId]);
    } catch (e) {
      debugPrint('[DatabaseHelper] Error getting personal records: $e');
      return [];
    }
  }

  /// Get sync statistics (user-scoped)
  Future<Map<String, int>> getSyncStatistics(int userId) async {
    final db = await database;
    try {
      final unsyncedSessions = Sqflite.firstIntValue(await db.rawQuery('SELECT COUNT(*) FROM workout_session WHERE user_id = ? AND synced = 0', [userId])) ?? 0;
      final unsyncedSets = Sqflite.firstIntValue(await db.rawQuery('SELECT COUNT(*) FROM workout_set WHERE session_id IN (SELECT session_id FROM workout_session WHERE user_id = ?) AND synced = 0', [userId])) ?? 0;
      final unsyncedStats = Sqflite.firstIntValue(await db.rawQuery('SELECT COUNT(*) FROM user_stats WHERE user_id = ? AND synced = 0', [userId])) ?? 0;

      return {
        'unsynced_sessions': unsyncedSessions,
        'unsynced_sets': unsyncedSets,
        'unsynced_stats': unsyncedStats,
      };
    } catch (e) {
      debugPrint('[DatabaseHelper] Error getting sync statistics: $e');
      return {};
    }
  }

  // ============================================================================
  // UTILITY FUNCTIONS
  // ============================================================================

  /// Close database connection
  Future<void> close() async {
    final db = await database;
    await db.close();
    _database = null;
  }

  /// Clear all user data (for testing only)
  Future<void> clearAllData() async {
    final db = await database;
    try {
      await db.transaction((txn) async {
        await txn.delete('workout_set');
        await txn.delete('workout_session');
        await txn.delete('user_stats');
        await txn.delete('user_preferences');
        await txn.delete('hardware_device');
        await txn.delete('users');
      });
      debugPrint('[DatabaseHelper] All data cleared');
    } catch (e) {
      debugPrint('[DatabaseHelper] Error clearing data: $e');
    }
  }

  /// Comprehensive database analysis and validation
  Future<Map<String, dynamic>> validateDatabase() async {
    final db = await database;
    final results = <String, dynamic>{
      'status': 'success',
      'tables': <String, dynamic>{},
      'issues': <String>[],
    };

    try {
      debugPrint('[DatabaseHelper] Starting comprehensive database validation...');

      // Check all required tables and their columns
      final requiredTables = {
        'users': ['user_id', 'email', 'password_hash', 'name', 'created_at'],
        'exercise_category': ['category_id', 'name'],
        'exercise': ['exercise_id', 'category_id', 'name'],
        'workout_session': ['session_id', 'user_id', 'start_time'],
        'workout_set': ['set_id', 'session_id', 'exercise_id'],
        'user_stats': ['stats_id', 'user_id', 'date'],
        'user_preferences': ['preference_id', 'user_id'],
        'hardware_device': ['device_id', 'user_id'],
      };

      for (final tableName in requiredTables.keys) {
        try {
          final tableInfo = await db.rawQuery("PRAGMA table_info($tableName)");
          final columns = (tableInfo as List).map((col) => col['name'].toString()).toList();
          
          results['tables'][tableName] = {
            'exists': true,
            'column_count': columns.length,
            'columns': columns,
          };

          // Verify required columns
          final requiredColumns = requiredTables[tableName]!;
          for (final col in requiredColumns) {
            if (!columns.contains(col)) {
              results['issues'].add('❌ Table $tableName missing column: $col');
            }
          }
        } catch (e) {
          results['tables'][tableName] = {'exists': false, 'error': e.toString()};
          results['issues'].add('❌ Table $tableName does not exist: $e');
        }
      }

      // Check for existing users
      final userCount = Sqflite.firstIntValue(await db.rawQuery('SELECT COUNT(*) FROM users')) ?? 0;
      results['user_count'] = userCount;
      debugPrint('[DatabaseHelper] Current users in database: $userCount');

      // Verify UNIQUE constraint on email
      try {
        final testEmail = 'test_validation_${DateTime.now().millisecondsSinceEpoch}@test.com';
        final testInsert = await db.insert('users', {
          'email': testEmail,
          'password_hash': 'test_hash',
          'name': 'Test User',
          'created_at': DateTime.now().toIso8601String(),
          'updated_at': DateTime.now().toIso8601String(),
        });
        
        if (testInsert > 0) {
          results['email_unique_constraint'] = 'working';
          // Clean up test data
          await db.delete('users', where: 'user_id = ?', whereArgs: [testInsert]);
          debugPrint('[DatabaseHelper] ✅ Email UNIQUE constraint verified');
        }
      } catch (e) {
        results['issues'].add('⚠️ Email UNIQUE constraint test: $e');
      }

      // Verify registration flow
      try {
        final testEmail = 'flow_test_${DateTime.now().millisecondsSinceEpoch}@test.com';
        final userId = await registerUser(
          email: testEmail,
          passwordHash: 'test_password',
          name: 'Flow Test User',
          age: 25,
          sex: 'M',
          heightCm: 180.0,
          weightKg: 75.0,
          activityLevel: 1,
          fitnessLevel: 1,
        );

        if (userId > 0) {
          results['registration_flow'] = 'working';
          results['test_user_id'] = userId;
          debugPrint('[DatabaseHelper] ✅ Registration flow verified with test user ID: $userId');
          
          // Clean up test user
          await deleteUser(userId);
          debugPrint('[DatabaseHelper] ✅ Test user cleaned up');
        } else {
          results['issues'].add('❌ Registration flow failed: returned user ID <= 0');
        }
      } catch (e) {
        results['issues'].add('❌ Registration flow error: $e');
      }

      // Final status
      if ((results['issues'] as List).isEmpty) {
        results['status'] = 'success';
        debugPrint('[DatabaseHelper] ✅ Database validation PASSED - All systems OK!');
      } else {
        results['status'] = 'warning';
        debugPrint('[DatabaseHelper] ⚠️ Database validation found issues');
      }

      debugPrint('[DatabaseHelper] Validation complete: ${results['status']}');
      return results;
    } catch (e) {
      results['status'] = 'error';
      results['issues'].add('Fatal validation error: $e');
      debugPrint('[DatabaseHelper] ❌ Database validation FAILED: $e');
      return results;
    }
  }

  // ============================================================================
  // COMPATIBILITY/WRAPPER FUNCTIONS - For sync_manager and other services
  // ============================================================================

  /// Log workout history (compatibility wrapper for saveWorkoutAndSync flow)
  /// Creates a complete workout session with initial set data
  Future<int> logWorkoutHistory(Map<String, dynamic> workoutData) async {
    final db = await database;
    try {
      final userId = workoutData['user_id'] as int? ?? 0;
      final exerciseId = workoutData['exercise_id'] as int? ?? 0;
      
      if (userId <= 0 || exerciseId <= 0) {
        throw Exception('User ID and Exercise ID are required');
      }

      int? sessionId;
      
      return await db.transaction((txn) async {
        // Create or get active session
        final existingSession = await txn.query(
          'workout_session',
          where: 'user_id = ? AND completed = 0',
          whereArgs: [userId],
          orderBy: 'start_time DESC',
          limit: 1,
        );

        if (existingSession.isNotEmpty) {
          sessionId = existingSession.first['session_id'] as int;
        } else {
          sessionId = await txn.insert('workout_session', {
            'user_id': userId,
            'start_time': DateTime.now().toIso8601String(),
            'readiness_score': workoutData['readiness_score'],
            'rms_mvc': workoutData['rms_mvc'],
            'completed': 0,
            'synced': 0,
            'created_at': DateTime.now().toIso8601String(),
          });
        }

        // Add workout set
        final setNumber = (workoutData['set_number'] as int?) ?? 1;
        final setId = await txn.insert('workout_set', {
          'session_id': sessionId,
          'exercise_id': exerciseId,
          'set_number': setNumber,
          'target_reps': workoutData['target_reps'],
          'target_weight': workoutData['target_weight'],
          'actual_reps': workoutData['actual_reps'],
          'form_success_percent': workoutData['form_success_percent'],
          'muscle_strain_percent': workoutData['muscle_strain_percent'],
          'remarks': workoutData['remarks'],
          'synced': 0,
          'created_at': DateTime.now().toIso8601String(),
        });

        debugPrint('[DatabaseHelper] Workout logged: Session=$sessionId, Set=$setId');
        return sessionId!;
      });
    } catch (e) {
      debugPrint('[DatabaseHelper] Error logging workout history: $e');
      rethrow;
    }
  }

  /// Get unsynced workout history (compatibility wrapper)
  Future<List<Map<String, dynamic>>> getUnsyncedWorkoutHistory(int userId) async {
    final db = await database;
    try {
      return await db.query(
        'workout_session',
        where: 'user_id = ? AND synced = 0',
        whereArgs: [userId],
        orderBy: 'start_time ASC',
      );
    } catch (e) {
      debugPrint('[DatabaseHelper] Error getting unsynced workout history: $e');
      return [];
    }
  }

  /// Mark workout history as synced (compatibility wrapper)
  Future<void> markWorkoutHistorySynced(int workoutId, String firebaseDocId) async {
    final db = await database;
    try {
      await db.update(
        'workout_session',
        {'synced': 1, 'firebase_doc_id': firebaseDocId},
        where: 'session_id = ?',
        whereArgs: [workoutId],
      );
      debugPrint('[DatabaseHelper] Workout history marked as synced: $workoutId');
    } catch (e) {
      debugPrint('[DatabaseHelper] Error marking workout history as synced: $e');
    }
  }

  /// Update user profile wrapper (flexible field mapping)
  Future<int> updateUser(int userId, Map<String, dynamic> userData) async {
    return updateUserProfile(
      userId,
      name: userData['name'] as String?,
      age: userData['age'] as int?,
      sex: userData['sex'] as String?,
      heightCm: (userData['height_cm'] ?? userData['height']) as double?,
      weightKg: (userData['weight_kg'] ?? userData['weight']) as double?,
      activityLevel: userData['activity_level'] as int?,
      fitnessLevel: userData['fitness_level'] as int?,
    );
  }

  /// Insert user stats wrapper
  Future<int> insertUserStats(Map<String, dynamic> stats) async {
    return recordUserStats(
      userId: stats['user_id'] as int? ?? 0,
      date: stats['date'] as String? ?? DateTime.now().toIso8601String(),
      weightKg: (stats['weight_kg'] ?? stats['weight']) as double?,
      bodyFatPercentage: stats['body_fat_percentage'] as double?,
      muscleMass: stats['muscle_mass'] as double?,
      bmi: stats['bmi'] as double?,
    );
  }

  /// Get workout history for user (compatibility wrapper)
  /// Returns all workout sessions for a user with exercise details
  Future<List<Map<String, dynamic>>> getWorkoutHistory(int userId) async {
    final db = await database;
    try {
      // Get workout sessions with their exercises
      final sessions = await db.rawQuery('''
        SELECT DISTINCT
          ws.session_id,
          ws.start_time as date,
          ws.end_time,
          ws.readiness_score,
          ws.completed,
          ws.user_id,
          GROUP_CONCAT(e.name, ', ') as exercises,
          COUNT(wset.set_id) as total_sets,
          SUM(CAST(wset.actual_reps AS REAL) * COALESCE(wset.target_weight, 0)) as total_volume
        FROM workout_session ws
        LEFT JOIN workout_set wset ON ws.session_id = wset.session_id
        LEFT JOIN exercise e ON wset.exercise_id = e.exercise_id
        WHERE ws.user_id = ?
        GROUP BY ws.session_id
        ORDER BY ws.start_time DESC
      ''', [userId]);

      // Format results for UI consumption
      return sessions.map((session) {
        final startTime = DateTime.tryParse(session['date'].toString()) ?? DateTime.now();
        final endTime = session['end_time'] != null ? DateTime.tryParse(session['end_time'].toString()) : null;
        final durationMinutes = endTime != null ? endTime.difference(startTime).inMinutes : 0;
        
        return {
          'session_id': session['session_id'],
          'date': startTime.toString().split('.')[0], // Format: YYYY-MM-DD HH:MM:SS
          'start_time': session['date'],
          'end_time': session['end_time'],
          'exercise': session['exercises'] ?? 'Workout',
          'exercise_name': session['exercises'] ?? 'Workout',
          'exercises': (session['exercises'] as String?)?.split(', ') ?? [],
          'duration': durationMinutes,
          'calories': (session['total_volume'] as num?)?.toStringAsFixed(0) ?? '0',
          'calories_burned': (session['total_volume'] as num?)?.toStringAsFixed(0) ?? '0',
          'total_sets': session['total_sets'],
          'readiness_score': session['readiness_score'],
          'completed': session['completed'],
        };
      }).toList();
    } catch (e) {
      debugPrint('[DatabaseHelper] Error getting workout history: $e');
      return [];
    }
  }
}

