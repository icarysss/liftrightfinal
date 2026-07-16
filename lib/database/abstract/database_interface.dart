/// Abstract interface for database operations
/// Allows switching between SQLite, Firebase, or other implementations
abstract class DatabaseInterface {
  /// Initialize the database
  Future<void> initialize();

  /// User operations
  Future<Map<String, dynamic>?> getUserById(int userId);
  Future<int> createUser(Map<String, dynamic> userData);
  Future<bool> updateUserProfile(int userId, Map<String, dynamic> updates);
  Future<bool> updateFirebaseUid(int userId, String firebaseUid);
  Future<Map<String, dynamic>?> getUserByEmail(String email);

  /// Hardware Device operations
  Future<int> addHardwareDevice(int userId, Map<String, dynamic> deviceData);
  Future<List<Map<String, dynamic>>> getDevicesForUser(int userId);

  /// Exercise operations
  Future<List<Map<String, dynamic>>> getExerciseCategories();
  Future<List<Map<String, dynamic>>> getExercisesForCategory(int categoryId);
  Future<int> getOrCreateExerciseByName(String name);

  /// Workout Session operations
  Future<int> createWorkoutSession(int userId, Map<String, dynamic> sessionData);
  Future<bool> completeWorkoutSession(int sessionId, Map<String, dynamic> updates);
  Future<List<Map<String, dynamic>>> getWorkoutSessions(int userId);
  Future<Map<String, dynamic>?> getWorkoutSessionById(int sessionId);

  /// Workout Set operations
  Future<int> logWorkoutSet(int sessionId, Map<String, dynamic> setData);
  Future<List<Map<String, dynamic>>> getWorkoutSets(int sessionId);
  Future<bool> updateWorkoutSet(int setId, Map<String, dynamic> updates);

  /// User Stats operations
  Future<int> recordUserStats(int userId, Map<String, dynamic> statsData);
  Future<List<Map<String, dynamic>>> getUserStats(int userId);
  Future<Map<String, dynamic>?> getLatestUserStats(int userId);

  /// User Preferences operations
  Future<bool> saveUserPreferences(int userId, Map<String, dynamic> preferences);
  Future<Map<String, dynamic>?> getUserPreferences(int userId);

  /// Sync operations
  Future<List<Map<String, dynamic>>> getUnsyncedWorkouts(int userId);
  Future<bool> markWorkoutSynced(int workoutId, String? firebaseDocId);

  /// Close database
  Future<void> close();
}
