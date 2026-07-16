import 'dart:async';
import 'package:flutter/material.dart';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';
import 'package:path_provider/path_provider.dart';
import 'dart:io';
import '../abstract/database_interface.dart';

/// SQLite Database Implementation for LiftRight
/// Manages all local SQLite operations with comprehensive CRUD functions
/// Organized by entity: User, HardwareDevice, Exercise, WorkoutSession, WorkoutSet, Stats, Preferences
class SqliteDatabase implements DatabaseInterface {
  static final SqliteDatabase _instance = SqliteDatabase._internal();
  static Database? _database;

  factory SqliteDatabase() => _instance;

  SqliteDatabase._internal();

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDatabase();
    return _database!;
  }

  @override
  Future<void> initialize() async {
    await database;
    debugPrint('[SQLiteDatabase] ✅ Initialized');
  }

  Future<Database> _initDatabase() async {
    Directory documentsDirectory = await getApplicationDocumentsDirectory();
    String path = join(documentsDirectory.path, 'liftright.db');
    
    debugPrint('[SQLiteDatabase] Initializing database at: $path');
    
    return await openDatabase(
      path,
      version: 9,
      onCreate: _onCreate,
      onUpgrade: _onUpgrade,
      onDowngrade: (db, oldVersion, newVersion) async {
        debugPrint('[SQLiteDatabase] Downgrade detected, recreating database...');
        await _dropAllTables(db);
        await _onCreate(db, newVersion);
      },
    );
  }

  Future<void> _dropAllTables(Database db) async {
    await db.execute('DROP TABLE IF EXISTS liftright_telemetry');
    await db.execute('DROP TABLE IF EXISTS sensor_reading');
    await db.execute('DROP TABLE IF EXISTS workout_set');
    await db.execute('DROP TABLE IF EXISTS workout_session');
    await db.execute('DROP TABLE IF EXISTS user_stats');
    await db.execute('DROP TABLE IF EXISTS user_preferences');
    await db.execute('DROP TABLE IF EXISTS hardware_device');
    await db.execute('DROP TABLE IF EXISTS exercise');
    await db.execute('DROP TABLE IF EXISTS exercise_category');
    await db.execute('DROP TABLE IF EXISTS users');
  }

  Future<void> _onCreate(Database db, int version) async {
    debugPrint('[SQLiteDatabase] Creating database schema v$version...');
    
    await _createUserTable(db);
    await _createHardwareDeviceTable(db);
    await _createExerciseTables(db);
    await _createWorkoutTables(db);
    await _createUserStatsTables(db);
    await _createUserPreferencesTable(db);
    await _createSensorReadingTable(db);
    await _createTelemetryTable(db);

    await _insertDefaultExercises(db);
    debugPrint('[SQLiteDatabase] Database schema created successfully');
  }

  Future<void> _createUserTable(Database db) async {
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
  }

  Future<void> _createHardwareDeviceTable(Database db) async {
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
  }

  Future<void> _createExerciseTables(Database db) async {
    await db.execute('''
      CREATE TABLE exercise_category (
        category_id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL UNIQUE,
        description TEXT,
        created_at TEXT DEFAULT CURRENT_TIMESTAMP
      )
    ''');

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
  }

  Future<void> _createWorkoutTables(Database db) async {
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
  }

  Future<void> _createUserStatsTables(Database db) async {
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
  }

  Future<void> _createUserPreferencesTable(Database db) async {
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
  }

  Future<void> _createSensorReadingTable(Database db) async {
    await db.execute('''
      CREATE TABLE sensor_reading (
        reading_id TEXT PRIMARY KEY,
        user_id INTEGER NOT NULL,
        device_id TEXT NOT NULL,
        accel_x REAL NOT NULL,
        accel_y REAL NOT NULL,
        accel_z REAL NOT NULL,
        gyro_x REAL NOT NULL,
        gyro_y REAL NOT NULL,
        gyro_z REAL NOT NULL,
        mag_x REAL NOT NULL,
        mag_y REAL NOT NULL,
        mag_z REAL NOT NULL,
        temperature REAL,
        acceleration REAL,
        rotation REAL,
        timestamp INTEGER NOT NULL,
        synced INTEGER DEFAULT 0,
        firebase_doc_id TEXT,
        created_at TEXT DEFAULT CURRENT_TIMESTAMP,
        FOREIGN KEY (user_id) REFERENCES users(user_id) ON DELETE CASCADE
      )
    ''');
    await db.execute('CREATE INDEX idx_sensor_user_timestamp ON sensor_reading(user_id, timestamp DESC)');
    await db.execute('CREATE INDEX idx_sensor_synced ON sensor_reading(synced)');
  }

  /// LiftRight hardware telemetry: EMG (raw/notched/envelope/flexing) +
  /// Mahony-fused dual-IMU orientation (quaternions) + joint angle + the raw
  /// accel (g) / gyro (deg/s) samples that orientation was fused from, for
  /// the master and slave units, decoded from the firmware's CombinedPacket.
  /// The raw + quaternion columns are what let jointAngle be recomputed
  /// offline from scratch instead of only trusting the on-device scalar.
  Future<void> _createTelemetryTable(Database db) async {
    await db.execute('''
      CREATE TABLE liftright_telemetry (
        reading_id TEXT PRIMARY KEY,
        user_id INTEGER NOT NULL,
        device_id TEXT NOT NULL,
        seq INTEGER NOT NULL,
        timestamp INTEGER NOT NULL,
        master_unit_id INTEGER,
        master_timestamp_ms INTEGER,
        master_emg_raw INTEGER,
        master_emg_notched INTEGER,
        master_emg_envelope INTEGER,
        master_flexing INTEGER,
        master_imu1_roll REAL,
        master_imu1_pitch REAL,
        master_imu1_yaw REAL,
        master_imu1_q0 REAL,
        master_imu1_q1 REAL,
        master_imu1_q2 REAL,
        master_imu1_q3 REAL,
        master_imu2_roll REAL,
        master_imu2_pitch REAL,
        master_imu2_yaw REAL,
        master_imu2_q0 REAL,
        master_imu2_q1 REAL,
        master_imu2_q2 REAL,
        master_imu2_q3 REAL,
        master_joint_angle REAL,
        master_imu1_ax REAL,
        master_imu1_ay REAL,
        master_imu1_az REAL,
        master_imu1_gx REAL,
        master_imu1_gy REAL,
        master_imu1_gz REAL,
        master_imu2_ax REAL,
        master_imu2_ay REAL,
        master_imu2_az REAL,
        master_imu2_gx REAL,
        master_imu2_gy REAL,
        master_imu2_gz REAL,
        slave_unit_id INTEGER,
        slave_timestamp_ms INTEGER,
        slave_emg_raw INTEGER,
        slave_emg_notched INTEGER,
        slave_emg_envelope INTEGER,
        slave_flexing INTEGER,
        slave_imu1_roll REAL,
        slave_imu1_pitch REAL,
        slave_imu1_yaw REAL,
        slave_imu1_q0 REAL,
        slave_imu1_q1 REAL,
        slave_imu1_q2 REAL,
        slave_imu1_q3 REAL,
        slave_imu2_roll REAL,
        slave_imu2_pitch REAL,
        slave_imu2_yaw REAL,
        slave_imu2_q0 REAL,
        slave_imu2_q1 REAL,
        slave_imu2_q2 REAL,
        slave_imu2_q3 REAL,
        slave_joint_angle REAL,
        slave_imu1_ax REAL,
        slave_imu1_ay REAL,
        slave_imu1_az REAL,
        slave_imu1_gx REAL,
        slave_imu1_gy REAL,
        slave_imu1_gz REAL,
        slave_imu2_ax REAL,
        slave_imu2_ay REAL,
        slave_imu2_az REAL,
        slave_imu2_gx REAL,
        slave_imu2_gy REAL,
        slave_imu2_gz REAL,
        synced INTEGER DEFAULT 0,
        firebase_doc_id TEXT,
        created_at TEXT DEFAULT CURRENT_TIMESTAMP,
        FOREIGN KEY (user_id) REFERENCES users(user_id) ON DELETE CASCADE
      )
    ''');
    await db.execute('CREATE INDEX idx_telemetry_user_timestamp ON liftright_telemetry(user_id, timestamp DESC)');
    await db.execute('CREATE INDEX idx_telemetry_synced ON liftright_telemetry(synced)');
  }

  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    debugPrint('[SQLiteDatabase] Upgrading: v$oldVersion → v$newVersion');
    await _dropAllTables(db);
    await _onCreate(db, newVersion);
  }

  Future<void> _insertDefaultExercises(Database db) async {
    try {
      final categories = [
        {'name': 'Upper Body', 'description': 'Chest, back, shoulders, arms'},
        {'name': 'Lower Body', 'description': 'Legs, glutes, quads, hamstrings'},
        {'name': 'Core', 'description': 'Abdominals and core stability'},
        {'name': 'Full Body', 'description': 'Compound exercises'},
      ];

      for (var category in categories) {
        await db.insert('exercise_category', category, conflictAlgorithm: ConflictAlgorithm.ignore);
      }

      final upperBody = await db.query('exercise_category', where: 'name = ?', whereArgs: ['Upper Body']);
      final lowerBody = await db.query('exercise_category', where: 'name = ?', whereArgs: ['Lower Body']);
      final core = await db.query('exercise_category', where: 'name = ?', whereArgs: ['Core']);
      final fullBody = await db.query('exercise_category', where: 'name = ?', whereArgs: ['Full Body']);

      final exercises = [
        {
          'category_id': upperBody.first['category_id'],
          'name': 'Push-ups',
          'description': 'Bodyweight exercise for chest, shoulders, and triceps',
          'muscle_groups': 'Chest,Shoulders,Triceps',
          'equipment_needed': 'None',
          'difficulty_level': 'beginner'
        },
        {
          'category_id': lowerBody.first['category_id'],
          'name': 'Squats',
          'description': 'Fundamental lower body exercise',
          'muscle_groups': 'Quadriceps,Glutes,Hamstrings',
          'equipment_needed': 'None',
          'difficulty_level': 'beginner'
        },
        {
          'category_id': core.first['category_id'],
          'name': 'Plank',
          'description': 'Isometric core exercise',
          'muscle_groups': 'Core,Abs,Lower Back',
          'equipment_needed': 'None',
          'difficulty_level': 'beginner'
        },
        {
          'category_id': upperBody.first['category_id'],
          'name': 'Bench Press',
          'description': 'Compound exercise for chest development',
          'muscle_groups': 'Chest,Shoulders,Triceps',
          'equipment_needed': 'Barbell,Dumbbells,Bench',
          'difficulty_level': 'intermediate'
        },
        {
          'category_id': fullBody.first['category_id'],
          'name': 'Romanian Deadlift',
          'description': 'Hip-hinge dominant compound movement',
          'muscle_groups': 'Hamstrings,Glutes,Lower Back,Traps',
          'equipment_needed': 'Barbell',
          'difficulty_level': 'intermediate'
        },
        {
          'category_id': upperBody.first['category_id'],
          'name': 'Pull-ups',
          'description': 'Bodyweight exercise for back and biceps',
          'muscle_groups': 'Back,Biceps,Shoulders',
          'equipment_needed': 'Pull-up Bar',
          'difficulty_level': 'intermediate'
        }
      ];

      for (var exercise in exercises) {
        await db.insert('exercise', exercise, conflictAlgorithm: ConflictAlgorithm.ignore);
      }
      debugPrint('[SQLiteDatabase] Default exercises inserted');
    } catch (e) {
      debugPrint('[SQLiteDatabase] Error inserting exercises: $e');
    }
  }

  // ============================================================================
  // USER OPERATIONS
  // ============================================================================

  @override
  Future<int> createUser(Map<String, dynamic> userData) async {
    final db = await database;
    try {
      final userId = await db.insert('users', {
        ...userData,
        'created_at': DateTime.now().toIso8601String(),
        'updated_at': DateTime.now().toIso8601String(),
      });
      debugPrint('[SQLiteDatabase] User created: $userId');
      return userId;
    } catch (e) {
      debugPrint('[SQLiteDatabase] Error creating user: $e');
      rethrow;
    }
  }

  @override
  Future<Map<String, dynamic>?> getUserById(int userId) async {
    final db = await database;
    try {
      final result = await db.query('users', where: 'user_id = ?', whereArgs: [userId]);
      return result.isNotEmpty ? result.first : null;
    } catch (e) {
      debugPrint('[SQLiteDatabase] Error getting user: $e');
      return null;
    }
  }

  @override
  Future<Map<String, dynamic>?> getUserByEmail(String email) async {
    final db = await database;
    try {
      final result = await db.query('users', where: 'LOWER(email) = LOWER(?)', whereArgs: [email]);
      return result.isNotEmpty ? result.first : null;
    } catch (e) {
      debugPrint('[SQLiteDatabase] Error getting user by email: $e');
      return null;
    }
  }

  @override
  Future<bool> updateUserProfile(int userId, Map<String, dynamic> updates) async {
    final db = await database;
    try {
      final updateData = {...updates, 'updated_at': DateTime.now().toIso8601String()};
      await db.update('users', updateData, where: 'user_id = ?', whereArgs: [userId]);
      debugPrint('[SQLiteDatabase] User profile updated: $userId');
      return true;
    } catch (e) {
      debugPrint('[SQLiteDatabase] Error updating user profile: $e');
      return false;
    }
  }

  @override
  Future<bool> updateFirebaseUid(int userId, String firebaseUid) async {
    final db = await database;
    try {
      await db.update('users', {'firebase_uid': firebaseUid}, where: 'user_id = ?', whereArgs: [userId]);
      debugPrint('[SQLiteDatabase] Firebase UID updated: $userId');
      return true;
    } catch (e) {
      debugPrint('[SQLiteDatabase] Error updating Firebase UID: $e');
      return false;
    }
  }

  // ============================================================================
  // HARDWARE DEVICE OPERATIONS
  // ============================================================================

  @override
  Future<int> addHardwareDevice(int userId, Map<String, dynamic> deviceData) async {
    final db = await database;
    try {
      final deviceId = await db.insert('hardware_device', {
        'user_id': userId,
        ...deviceData,
        'connection_status': 'disconnected',
        'created_at': DateTime.now().toIso8601String(),
      });
      debugPrint('[SQLiteDatabase] Device added: $deviceId');
      return deviceId;
    } catch (e) {
      debugPrint('[SQLiteDatabase] Error adding device: $e');
      rethrow;
    }
  }

  @override
  Future<List<Map<String, dynamic>>> getDevicesForUser(int userId) async {
    final db = await database;
    try {
      return await db.query('hardware_device', where: 'user_id = ?', whereArgs: [userId]);
    } catch (e) {
      debugPrint('[SQLiteDatabase] Error getting devices: $e');
      return [];
    }
  }

  // ============================================================================
  // EXERCISE OPERATIONS
  // ============================================================================

  @override
  Future<List<Map<String, dynamic>>> getExerciseCategories() async {
    final db = await database;
    try {
      return await db.query('exercise_category', orderBy: 'name ASC');
    } catch (e) {
      debugPrint('[SQLiteDatabase] Error getting categories: $e');
      return [];
    }
  }

  @override
  Future<List<Map<String, dynamic>>> getExercisesForCategory(int categoryId) async {
    final db = await database;
    try {
      return await db.query('exercise', where: 'category_id = ?', whereArgs: [categoryId], orderBy: 'name ASC');
    } catch (e) {
      debugPrint('[SQLiteDatabase] Error getting exercises: $e');
      return [];
    }
  }

  @override
  Future<int> getOrCreateExerciseByName(String name) async {
    final db = await database;
    try {
      final existing = await db.query('exercise', where: 'name = ?', whereArgs: [name]);
      if (existing.isNotEmpty) {
        return existing.first['exercise_id'] as int;
      }

      var fallbackCategory = await db.query('exercise_category', where: 'name = ?', whereArgs: ['Full Body']);
      final categoryId = fallbackCategory.isNotEmpty
          ? fallbackCategory.first['category_id'] as int
          : await db.insert('exercise_category', {'name': 'Full Body', 'description': 'Compound exercises'});

      final exerciseId = await db.insert('exercise', {
        'category_id': categoryId,
        'name': name,
        'difficulty_level': 'beginner',
      });
      debugPrint('[SQLiteDatabase] Created exercise "$name" ($exerciseId)');
      return exerciseId;
    } catch (e) {
      debugPrint('[SQLiteDatabase] Error resolving exercise "$name": $e');
      rethrow;
    }
  }

  // ============================================================================
  // WORKOUT SESSION OPERATIONS
  // ============================================================================

  @override
  Future<int> createWorkoutSession(int userId, Map<String, dynamic> sessionData) async {
    final db = await database;
    try {
      final sessionId = await db.insert('workout_session', {
        'user_id': userId,
        ...sessionData,
        'completed': 0,
        'synced': 0,
        'created_at': DateTime.now().toIso8601String(),
      });
      debugPrint('[SQLiteDatabase] Session created: $sessionId');
      return sessionId;
    } catch (e) {
      debugPrint('[SQLiteDatabase] Error creating session: $e');
      rethrow;
    }
  }

  @override
  Future<bool> completeWorkoutSession(int sessionId, Map<String, dynamic> updates) async {
    final db = await database;
    try {
      await db.update('workout_session', {...updates, 'completed': 1}, where: 'session_id = ?', whereArgs: [sessionId]);
      debugPrint('[SQLiteDatabase] Session completed: $sessionId');
      return true;
    } catch (e) {
      debugPrint('[SQLiteDatabase] Error completing session: $e');
      return false;
    }
  }

  @override
  Future<List<Map<String, dynamic>>> getWorkoutSessions(int userId) async {
    final db = await database;
    try {
      return await db.query('workout_session', where: 'user_id = ?', whereArgs: [userId], orderBy: 'start_time DESC');
    } catch (e) {
      debugPrint('[SQLiteDatabase] Error getting sessions: $e');
      return [];
    }
  }

  @override
  Future<Map<String, dynamic>?> getWorkoutSessionById(int sessionId) async {
    final db = await database;
    try {
      final result = await db.query('workout_session', where: 'session_id = ?', whereArgs: [sessionId]);
      return result.isNotEmpty ? result.first : null;
    } catch (e) {
      debugPrint('[SQLiteDatabase] Error getting session: $e');
      return null;
    }
  }

  /// One row per completed set, joined with its session's date/readiness/
  /// MVC/end time and its exercise's name - what the calendar-based workout
  /// history + analysis screen needs to answer "which exercises were done on
  /// day X, with what form score/readiness/MVC, and when did each session
  /// start and end" (multiple sessions can exist for the same exercise on
  /// the same day). Not part of [DatabaseInterface] (same precedent as the
  /// sensor-reading methods below) since it's a read-model specific to this
  /// screen, not a generic CRUD operation.
  Future<List<Map<String, dynamic>>> getWorkoutHistoryDetailed(int userId) async {
    final db = await database;
    try {
      return await db.rawQuery('''
        SELECT
          ws.session_id,
          ws.start_time,
          ws.end_time,
          ws.readiness_score,
          ws.rms_mvc,
          e.name as exercise_name,
          wset.form_success_percent
        FROM workout_session ws
        JOIN workout_set wset ON wset.session_id = ws.session_id
        JOIN exercise e ON e.exercise_id = wset.exercise_id
        WHERE ws.user_id = ?
        ORDER BY ws.start_time ASC
      ''', [userId]);
    } catch (e) {
      debugPrint('[SQLiteDatabase] Error getting detailed history: $e');
      return [];
    }
  }

  /// One averaged muscle_strain_percent per session, most-recent session
  /// first, for the last [limit] sessions that captured a pre-fatigue
  /// strain reading. Sessions from entry points that skip the pre-fatigue
  /// validation screen (e.g. LiveTelemetryScreen's standalone "complete
  /// exercise" shortcut) never populate muscle_strain_percent and are
  /// excluded via the NOT NULL filter, rather than counted as a 0. Feeds
  /// PreFatigueAssessmentService.computeReadiness's historical-strain
  /// cross-reference - an empty result means the user has no qualifying
  /// prior session (first session).
  Future<List<double>> getRecentMuscleStrain(int userId, {required int limit}) async {
    final db = await database;
    try {
      final rows = await db.rawQuery('''
        SELECT AVG(wset.muscle_strain_percent) as avg_strain
        FROM workout_set wset
        JOIN workout_session ws ON ws.session_id = wset.session_id
        WHERE ws.user_id = ? AND wset.muscle_strain_percent IS NOT NULL
        GROUP BY wset.session_id
        ORDER BY wset.session_id DESC
        LIMIT ?
      ''', [userId, limit]);
      return rows.map((r) => (r['avg_strain'] as num).toDouble()).toList();
    } catch (e) {
      debugPrint('[SQLiteDatabase] Error getting recent muscle strain: $e');
      return [];
    }
  }

  // ============================================================================
  // WORKOUT SET OPERATIONS
  // ============================================================================

  @override
  Future<int> logWorkoutSet(int sessionId, Map<String, dynamic> setData) async {
    final db = await database;
    try {
      final setId = await db.insert('workout_set', {
        'session_id': sessionId,
        ...setData,
        'synced': 0,
        'created_at': DateTime.now().toIso8601String(),
      });
      debugPrint('[SQLiteDatabase] Set logged: $setId');
      return setId;
    } catch (e) {
      debugPrint('[SQLiteDatabase] Error logging set: $e');
      rethrow;
    }
  }

  @override
  Future<List<Map<String, dynamic>>> getWorkoutSets(int sessionId) async {
    final db = await database;
    try {
      return await db.query('workout_set', where: 'session_id = ?', whereArgs: [sessionId]);
    } catch (e) {
      debugPrint('[SQLiteDatabase] Error getting sets: $e');
      return [];
    }
  }

  @override
  Future<bool> updateWorkoutSet(int setId, Map<String, dynamic> updates) async {
    final db = await database;
    try {
      await db.update('workout_set', updates, where: 'set_id = ?', whereArgs: [setId]);
      debugPrint('[SQLiteDatabase] Set updated: $setId');
      return true;
    } catch (e) {
      debugPrint('[SQLiteDatabase] Error updating set: $e');
      return false;
    }
  }

  // ============================================================================
  // USER STATS OPERATIONS
  // ============================================================================

  @override
  Future<int> recordUserStats(int userId, Map<String, dynamic> statsData) async {
    final db = await database;
    try {
      final statsId = await db.insert('user_stats', {
        'user_id': userId,
        ...statsData,
        'synced': 0,
        'created_at': DateTime.now().toIso8601String(),
      });
      debugPrint('[SQLiteDatabase] Stats recorded: $statsId');
      return statsId;
    } catch (e) {
      debugPrint('[SQLiteDatabase] Error recording stats: $e');
      rethrow;
    }
  }

  @override
  Future<List<Map<String, dynamic>>> getUserStats(int userId) async {
    final db = await database;
    try {
      return await db.query('user_stats', where: 'user_id = ?', whereArgs: [userId], orderBy: 'date DESC');
    } catch (e) {
      debugPrint('[SQLiteDatabase] Error getting stats: $e');
      return [];
    }
  }

  @override
  Future<Map<String, dynamic>?> getLatestUserStats(int userId) async {
    final db = await database;
    try {
      final result = await db.query('user_stats', where: 'user_id = ?', whereArgs: [userId], orderBy: 'date DESC', limit: 1);
      return result.isNotEmpty ? result.first : null;
    } catch (e) {
      debugPrint('[SQLiteDatabase] Error getting latest stats: $e');
      return null;
    }
  }

  // ============================================================================
  // USER PREFERENCES OPERATIONS
  // ============================================================================

  @override
  Future<bool> saveUserPreferences(int userId, Map<String, dynamic> preferences) async {
    final db = await database;
    try {
      final existing = await db.query('user_preferences', where: 'user_id = ?', whereArgs: [userId]);
      
      if (existing.isNotEmpty) {
        await db.update('user_preferences', {...preferences, 'updated_at': DateTime.now().toIso8601String()}, where: 'user_id = ?', whereArgs: [userId]);
      } else {
        await db.insert('user_preferences', {'user_id': userId, ...preferences, 'created_at': DateTime.now().toIso8601String()});
      }
      debugPrint('[SQLiteDatabase] Preferences saved: $userId');
      return true;
    } catch (e) {
      debugPrint('[SQLiteDatabase] Error saving preferences: $e');
      return false;
    }
  }

  @override
  Future<Map<String, dynamic>?> getUserPreferences(int userId) async {
    final db = await database;
    try {
      final result = await db.query('user_preferences', where: 'user_id = ?', whereArgs: [userId]);
      return result.isNotEmpty ? result.first : null;
    } catch (e) {
      debugPrint('[SQLiteDatabase] Error getting preferences: $e');
      return null;
    }
  }

  // ============================================================================
  // SYNC OPERATIONS
  // ============================================================================

  @override
  Future<List<Map<String, dynamic>>> getUnsyncedWorkouts(int userId) async {
    final db = await database;
    try {
      return await db.query('workout_session', where: 'user_id = ? AND synced = 0', whereArgs: [userId], orderBy: 'start_time ASC');
    } catch (e) {
      debugPrint('[SQLiteDatabase] Error getting unsynced workouts: $e');
      return [];
    }
  }

  @override
  Future<bool> markWorkoutSynced(int workoutId, String? firebaseDocId) async {
    final db = await database;
    try {
      await db.update('workout_session', {'synced': 1, 'firebase_doc_id': firebaseDocId}, where: 'session_id = ?', whereArgs: [workoutId]);
      debugPrint('[SQLiteDatabase] Workout marked synced: $workoutId');
      return true;
    } catch (e) {
      debugPrint('[SQLiteDatabase] Error marking synced: $e');
      return false;
    }
  }

  // ============================================================================
  // SENSOR READING OPERATIONS - IMU Data (Accelerometer, Gyroscope, Magnetometer)
  // ============================================================================

  /// Save IMU sensor reading to database
  Future<bool> saveSensorReading(int userId, Map<String, dynamic> sensorData) async {
    final db = await database;
    try {
      await db.insert('sensor_reading', sensorData, conflictAlgorithm: ConflictAlgorithm.replace);
      debugPrint('[SQLiteDatabase] Sensor reading saved: ${sensorData['reading_id']}');
      return true;
    } catch (e) {
      debugPrint('[SQLiteDatabase] Error saving sensor reading: $e');
      return false;
    }
  }

  /// Save multiple sensor readings (batch insert)
  Future<int> saveSensorReadingsBatch(List<Map<String, dynamic>> readings) async {
    final db = await database;
    try {
      int count = 0;
      for (final reading in readings) {
        await db.insert('sensor_reading', reading, conflictAlgorithm: ConflictAlgorithm.replace);
        count++;
      }
      debugPrint('[SQLiteDatabase] Batch saved $count sensor readings');
      return count;
    } catch (e) {
      debugPrint('[SQLiteDatabase] Error saving sensor readings batch: $e');
      return 0;
    }
  }

  // ============================================================================
  // LIFTRIGHT TELEMETRY OPERATIONS - EMG + Dual-IMU Orientation + Joint Angle
  // ============================================================================

  /// Save multiple LiftRight telemetry readings (batch insert)
  Future<int> saveTelemetryBatch(List<Map<String, dynamic>> readings) async {
    final db = await database;
    try {
      int count = 0;
      for (final reading in readings) {
        await db.insert('liftright_telemetry', reading, conflictAlgorithm: ConflictAlgorithm.replace);
        count++;
      }
      debugPrint('[SQLiteDatabase] Batch saved $count telemetry readings');
      return count;
    } catch (e) {
      debugPrint('[SQLiteDatabase] Error saving telemetry batch: $e');
      return 0;
    }
  }

  /// Get sensor readings for a user within a time range
  Future<List<Map<String, dynamic>>> getSensorReadingsForUser(
    int userId, {
    int? startTime,
    int? endTime,
    int limit = 100,
  }) async {
    final db = await database;
    try {
      String where = 'user_id = ?';
      List<dynamic> whereArgs = [userId];

      if (startTime != null) {
        where += ' AND timestamp >= ?';
        whereArgs.add(startTime);
      }
      if (endTime != null) {
        where += ' AND timestamp <= ?';
        whereArgs.add(endTime);
      }

      final results = await db.query(
        'sensor_reading',
        where: where,
        whereArgs: whereArgs,
        orderBy: 'timestamp DESC',
        limit: limit,
      );
      return results;
    } catch (e) {
      debugPrint('[SQLiteDatabase] Error getting sensor readings: $e');
      return [];
    }
  }

  /// Get latest sensor reading for user
  Future<Map<String, dynamic>?> getLatestSensorReading(int userId) async {
    final db = await database;
    try {
      final results = await db.query(
        'sensor_reading',
        where: 'user_id = ?',
        whereArgs: [userId],
        orderBy: 'timestamp DESC',
        limit: 1,
      );
      return results.isNotEmpty ? results.first : null;
    } catch (e) {
      debugPrint('[SQLiteDatabase] Error getting latest sensor reading: $e');
      return null;
    }
  }

  /// Get unsynced sensor readings
  Future<List<Map<String, dynamic>>> getUnsyncedSensorReadings(int userId) async {
    final db = await database;
    try {
      return await db.query(
        'sensor_reading',
        where: 'user_id = ? AND synced = 0',
        whereArgs: [userId],
        orderBy: 'timestamp ASC',
      );
    } catch (e) {
      debugPrint('[SQLiteDatabase] Error getting unsynced readings: $e');
      return [];
    }
  }

  /// Mark sensor readings as synced to Firebase
  Future<bool> markSensorReadingsSynced(List<String> readingIds, String? firebaseDocId) async {
    final db = await database;
    try {
      for (final id in readingIds) {
        await db.update(
          'sensor_reading',
          {'synced': 1, 'firebase_doc_id': firebaseDocId},
          where: 'reading_id = ?',
          whereArgs: [id],
        );
      }
      debugPrint('[SQLiteDatabase] ${readingIds.length} readings marked synced');
      return true;
    } catch (e) {
      debugPrint('[SQLiteDatabase] Error marking readings synced: $e');
      return false;
    }
  }

  /// Delete old sensor readings (older than X days)
  Future<int> deleteSensorReadingsOlderThan(int daysAgo) async {
    final db = await database;
    try {
      final cutoffTimestamp = DateTime.now().subtract(Duration(days: daysAgo)).millisecondsSinceEpoch;
      final count = await db.delete(
        'sensor_reading',
        where: 'timestamp < ?',
        whereArgs: [cutoffTimestamp],
      );
      debugPrint('[SQLiteDatabase] Deleted $count old sensor readings');
      return count;
    } catch (e) {
      debugPrint('[SQLiteDatabase] Error deleting old readings: $e');
      return 0;
    }
  }

  /// Get sensor statistics for a time window
  Future<Map<String, dynamic>> getSensorStatistics(int userId, int startTime, int endTime) async {
    final db = await database;
    try {
      final results = await db.query(
        'sensor_reading',
        where: 'user_id = ? AND timestamp >= ? AND timestamp <= ?',
        whereArgs: [userId, startTime, endTime],
      );

      if (results.isEmpty) {
        return {'count': 0, 'avgAcceleration': 0.0, 'maxAcceleration': 0.0, 'avgTemperature': 0.0};
      }

      final count = results.length;
      final accelerations = results.map((r) => (r['acceleration'] as num?)?.toDouble() ?? 0.0).toList();
      final temperatures = results.map((r) => (r['temperature'] as num?)?.toDouble() ?? 0.0).toList();

      final avgAccel = accelerations.fold(0.0, (sum, val) => sum + val) / count;
      final maxAccel = accelerations.reduce((a, b) => a > b ? a : b);
      final avgTemp = temperatures.where((t) => t > 0).isEmpty
          ? 0.0
          : temperatures.where((t) => t > 0).fold(0.0, (sum, val) => sum + val) / 
              temperatures.where((t) => t > 0).length;

      return {
        'count': count,
        'avgAcceleration': avgAccel,
        'maxAcceleration': maxAccel,
        'avgTemperature': avgTemp,
      };
    } catch (e) {
      debugPrint('[SQLiteDatabase] Error getting sensor statistics: $e');
      return {'count': 0, 'avgAcceleration': 0.0, 'maxAcceleration': 0.0, 'avgTemperature': 0.0};
    }
  }

  @override
  Future<void> close() async {
    if (_database != null) {
      await _database!.close();
      _database = null;
    }
  }
}
