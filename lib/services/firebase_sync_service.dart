import 'package:flutter/foundation.dart' show debugPrint, defaultTargetPlatform, TargetPlatform;
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart' as fb_auth;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import '../models/user.dart';

// NOTE: Generate firebase_options.dart by running: flutterfire configure
// This file is required for proper Firebase initialization
FirebaseOptions _getFirebaseOptions() {
  // Fallback configuration - REPLACE with generated options from flutterfire configure
  if (defaultTargetPlatform == TargetPlatform.android) {
    return FirebaseOptions(
      apiKey: 'AIzaSyDummyKey',
      appId: '1:123456789:android:abcdef1234567890',
      messagingSenderId: '123456789',
      projectId: 'liftright-dummy',
      storageBucket: 'liftright-dummy.appspot.com',
    );
  } else if (defaultTargetPlatform == TargetPlatform.iOS) {
    return FirebaseOptions(
      apiKey: 'AIzaSyDummyKey',
      appId: '1:123456789:ios:abcdef1234567890',
      messagingSenderId: '123456789',
      projectId: 'liftright-dummy',
      storageBucket: 'liftright-dummy.appspot.com',
      iosBundleId: 'com.example.liftright',
    );
  }
  throw UnsupportedError('DefaultFirebaseOptions not configured');
}

const String _firebaseConfigWarning = '''[Firebase] ⚠️  WARNING: Firebase options not properly configured.
To fix this:
1. Run: flutterfire configure
2. Select your Firebase project
3. This will generate lib/firebase_options.dart
Until then, the app will work offline with SQLite only.''';

class FirebaseSyncService {
  static final FirebaseSyncService _instance =
      FirebaseSyncService._internal();
  factory FirebaseSyncService() => _instance;

  FirebaseSyncService._internal();

  bool _isInitialized = false;
  bool _isOnline = true;
  final Connectivity _connectivity = Connectivity();

  bool get isInitialized => _isInitialized;
  bool get isOnline => _isOnline;

  /// Initialize Firebase (call once in main.dart)
  /// Firebase is optional - app works with or without it
  Future<void> initialize() async {
    if (_isInitialized) return;

    try {
      debugPrint('[Firebase] Attempting to initialize Firebase with DefaultFirebaseOptions...');
      await Firebase.initializeApp(
        options: _getFirebaseOptions(),
      );
      _isInitialized = true;
      debugPrint('[Firebase] ✅ Initialized successfully');
    } catch (e) {
      debugPrint(_firebaseConfigWarning);
      debugPrint('[Firebase] Error details: $e');
      _isInitialized = false;
      // App will work offline with SQLite
    }

    // Always monitor connectivity regardless of Firebase status
    try {
      _connectivity.onConnectivityChanged.listen((result) {
        _isOnline = result != ConnectivityResult.none;
        debugPrint('[Connectivity] Status: ${_isOnline ? 'Online' : 'Offline'}');
      });

      // Check initial connectivity
      final result = await _connectivity.checkConnectivity();
      _isOnline = result != ConnectivityResult.none;
      debugPrint('[Connectivity] Initial status: ${_isOnline ? 'Online' : 'Offline'}');
    } catch (e) {
      debugPrint('[Connectivity] Check error: $e');
      _isOnline = false;
    }
  }

  /// Register user with Firebase Auth and save to Firestore
  Future<bool> registerUserWithFirebase({
    required String email,
    required String password,
    required User userData,
  }) async {
    if (!_isInitialized || !_isOnline) return false;

    try {
      // Create Firebase Auth user
      final userCredential =
          await fb_auth.FirebaseAuth.instance.createUserWithEmailAndPassword(
        email: email,
        password: password,
      );

      if (userCredential.user == null) return false;

      final uid = userCredential.user!.uid;

      // Prepare user data for Firestore
      final firestoreData = {
        ...userData.toMap(),
        'uid': uid,
        'email': email,
        'updated_at': FieldValue.serverTimestamp(),
      };

      // Save to Firestore
      await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .set(firestoreData, SetOptions(merge: true));

      debugPrint('[Firebase] User registered: $uid');
      return true;
    } catch (e) {
      debugPrint('[Firebase] Registration error: $e');
      return false;
    }
  }

  /// Authenticate user with Firebase
  Future<String?> authenticateUserWithFirebase({
    required String email,
    required String password,
  }) async {
    if (!_isInitialized || !_isOnline) return null;

    try {
      final userCredential =
          await fb_auth.FirebaseAuth.instance.signInWithEmailAndPassword(
        email: email,
        password: password,
      );

      final uid = userCredential.user?.uid;
      debugPrint('[Firebase] User authenticated: $uid');
      return uid;
    } catch (e) {
      debugPrint('[Firebase] Auth error: $e');
      return null;
    }
  }

  /// Fetch user data from Firestore by UID
  Future<Map<String, dynamic>?> fetchUserFromFirebase(String uid) async {
    if (!_isInitialized || !_isOnline) return null;

    try {
      final doc =
          await FirebaseFirestore.instance.collection('users').doc(uid).get();

      if (doc.exists) {
        debugPrint('[Firebase] User fetched: $uid');
        return doc.data();
      }
      return null;
    } catch (e) {
      debugPrint('[Firebase] Fetch user error: $e');
      return null;
    }
  }

  /// Update user data in Firestore
  Future<bool> updateUserInFirebase({
    required String uid,
    required Map<String, dynamic> updates,
  }) async {
    if (!_isInitialized || !_isOnline) return false;

    try {
      updates['updated_at'] = FieldValue.serverTimestamp();
      await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .update(updates);

      debugPrint('[Firebase] User updated: $uid');
      return true;
    } catch (e) {
      debugPrint('[Firebase] Update user error: $e');
      return false;
    }
  }

  /// Save workout session to Firestore
  Future<bool> saveWorkoutSessionToFirebase({
    required String uid,
    required Map<String, dynamic> workoutData,
  }) async {
    if (!_isInitialized || !_isOnline) return false;

    try {
      await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection('workouts')
          .add({
        ...workoutData,
        'created_at': FieldValue.serverTimestamp(),
        'synced': true,
      });

      debugPrint('[Firebase] Workout saved: $uid');
      return true;
    } catch (e) {
      debugPrint('[Firebase] Save workout error: $e');
      return false;
    }
  }

  /// Fetch workout history from Firestore
  Future<List<Map<String, dynamic>>> fetchWorkoutHistoryFromFirebase(
      String uid) async {
    if (!_isInitialized || !_isOnline) return [];

    try {
      final snapshot = await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection('workouts')
          .orderBy('created_at', descending: true)
          .limit(100)
          .get();

      final workouts = snapshot.docs
          .map((doc) => {'id': doc.id, ...doc.data()})
          .toList();

      debugPrint('[Firebase] Fetched ${workouts.length} workouts');
      return workouts;
    } catch (e) {
      debugPrint('[Firebase] Fetch workouts error: $e');
      return [];
    }
  }

  /// Save user stats to Firestore
  Future<bool> saveUserStatsToFirebase({
    required String uid,
    required Map<String, dynamic> statsData,
  }) async {
    if (!_isInitialized || !_isOnline) return false;

    try {
      final date = DateTime.now().toIso8601String().split('T')[0];
      await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection('stats')
          .doc(date)
          .set({
        ...statsData,
        'date': date,
        'updated_at': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      debugPrint('[Firebase] Stats saved: $uid');
      return true;
    } catch (e) {
      debugPrint('[Firebase] Save stats error: $e');
      return false;
    }
  }

  /// Fetch user stats from Firestore
  Future<List<Map<String, dynamic>>> fetchUserStatsFromFirebase(
      String uid) async {
    if (!_isInitialized || !_isOnline) return [];

    try {
      final snapshot = await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection('stats')
          .orderBy('date', descending: true)
          .limit(365)
          .get();

      final stats = snapshot.docs
          .map((doc) => {'id': doc.id, ...doc.data()})
          .toList();

      debugPrint('[Firebase] Fetched ${stats.length} stat records');
      return stats;
    } catch (e) {
      debugPrint('[Firebase] Fetch stats error: $e');
      return [];
    }
  }

  /// Sign out from Firebase
  Future<void> signOutFirebase() async {
    if (!_isInitialized) return;

    try {
      await fb_auth.FirebaseAuth.instance.signOut();
      debugPrint('[Firebase] User signed out');
    } catch (e) {
      debugPrint('[Firebase] Signout error: $e');
    }
  }

  /// Get current Firebase user UID
  String? getCurrentUserUid() {
    if (!_isInitialized) return null;
    return fb_auth.FirebaseAuth.instance.currentUser?.uid;
  }

  /// Enable offline persistence (for mobile)
  Future<void> enableOfflinePersistence() async {
    if (!_isInitialized) return;

    try {
      FirebaseFirestore.instance.settings = const Settings(
        persistenceEnabled: true,
        cacheSizeBytes: Settings.CACHE_SIZE_UNLIMITED,
      );
      debugPrint('[Firebase] Offline persistence enabled');
    } catch (e) {
      debugPrint('[Firebase] Offline persistence error: $e');
    }
  }

  /// Save user preferences to Firestore
  Future<bool> saveUserPreferencesToFirebase({
    required String uid,
    required Map<String, dynamic> preferences,
  }) async {
    if (!_isInitialized || !_isOnline) return false;

    try {
      await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection('settings')
          .doc('preferences')
          .set({
        ...preferences,
        'updated_at': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      debugPrint('[Firebase] Preferences saved: $uid');
      return true;
    } catch (e) {
      debugPrint('[Firebase] Save preferences error: $e');
      return false;
    }
  }

  /// Fetch user preferences from Firestore
  Future<Map<String, dynamic>?> fetchUserPreferencesFromFirebase(
      String uid) async {
    if (!_isInitialized || !_isOnline) return null;

    try {
      final doc = await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection('settings')
          .doc('preferences')
          .get();

      if (doc.exists) {
        debugPrint('[Firebase] Preferences fetched: $uid');
        return doc.data();
      }
      return null;
    } catch (e) {
      debugPrint('[Firebase] Fetch preferences error: $e');
      return null;
    }
  }

  /// Sync all user data to Firestore (comprehensive sync)
  Future<bool> syncAllUserDataToFirebase({
    required String uid,
    required Map<String, dynamic> userData,
  }) async {
    if (!_isInitialized || !_isOnline) return false;

    try {
      // Update main user profile
      await FirebaseFirestore.instance.collection('users').doc(uid).update({
        'name': userData['name'],
        'email': userData['email'],
        'age': userData['age'],
        'sex': userData['sex'],
        'height': userData['height'],
        'weight': userData['weight'],
        'height_unit': userData['height_unit'],
        'weight_unit': userData['weight_unit'],
        'activity_level': userData['activity_level'],
        'fitness_level': userData['fitness_level'],
        'updated_at': FieldValue.serverTimestamp(),
      });

      debugPrint('[Firebase] User data synced: $uid');
      return true;
    } catch (e) {
      debugPrint('[Firebase] Sync user data error: $e');
      return false;
    }
  }

  /// Fetch all user data from Firestore
  Future<Map<String, dynamic>?> fetchAllUserDataFromFirebase(String uid) async {
    if (!_isInitialized || !_isOnline) return null;

    try {
      final userDoc = await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .get();

      if (!userDoc.exists) return null;

      final workouts =
          await fetchWorkoutHistoryFromFirebase(uid);
      final stats = await fetchUserStatsFromFirebase(uid);
      final preferences = await fetchUserPreferencesFromFirebase(uid);

      debugPrint('[Firebase] All user data fetched: $uid');
      return {
        'user': userDoc.data(),
        'workouts': workouts,
        'stats': stats,
        'preferences': preferences,
      };
    } catch (e) {
      debugPrint('[Firebase] Fetch all data error: $e');
      return null;
    }
  }

  /// Save AI profile/insights to Firestore
  Future<bool> saveAIProfileToFirebase({
    required String uid,
    required Map<String, dynamic> aiProfile,
  }) async {
    if (!_isInitialized || !_isOnline) return false;

    try {
      await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection('settings')
          .doc('ai_profile')
          .set({
        ...aiProfile,
        'updated_at': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      debugPrint('[Firebase] AI profile saved: $uid');
      return true;
    } catch (e) {
      debugPrint('[Firebase] Save AI profile error: $e');
      return false;
    }
  }

  /// Fetch AI profile/insights from Firestore
  Future<Map<String, dynamic>?> fetchAIProfileFromFirebase(String uid) async {
    if (!_isInitialized || !_isOnline) return null;

    try {
      final doc = await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection('settings')
          .doc('ai_profile')
          .get();

      if (doc.exists) {
        debugPrint('[Firebase] AI profile fetched: $uid');
        return doc.data();
      }
      return null;
    } catch (e) {
      debugPrint('[Firebase] Fetch AI profile error: $e');
      return null;
    }
  }

  /// Monitor connectivity and sync when coming back online
  void startConnectivityMonitoring(Future<void> Function() onOnline) {
    _connectivity.onConnectivityChanged.listen((result) {
      final wasOffline = !_isOnline;
      _isOnline = result != ConnectivityResult.none;

      if (wasOffline && _isOnline) {
        debugPrint('[Firebase] Back online - triggering sync');
        onOnline();
      }
      debugPrint('[Firebase] Connectivity: $_isOnline');
    });
  }
}
