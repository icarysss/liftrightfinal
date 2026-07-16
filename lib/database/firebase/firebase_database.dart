import 'package:flutter/foundation.dart' show debugPrint, defaultTargetPlatform, TargetPlatform;
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart' as fb_auth;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import '../../models/user.dart';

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

/// Firebase Database Implementation for Cloud Sync
/// Handles all Firestore operations - optional, app works offline with SQLite
class FirebaseDatabase {
  static final FirebaseDatabase _instance = FirebaseDatabase._internal();
  factory FirebaseDatabase() => _instance;

  FirebaseDatabase._internal();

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
      debugPrint('[Firebase] Attempting initialization with DefaultFirebaseOptions...');
      // Initialize with platform-specific options
      try {
        await Firebase.initializeApp(
          options: _getFirebaseOptions(),
        );
        _isInitialized = true;
        debugPrint('[Firebase] ✅ Initialized successfully');
      } catch (e) {
        debugPrint(_firebaseConfigWarning);
        debugPrint('[Firebase] Error: $e');
        _isInitialized = false;
        // App will work offline with SQLite
      }
    } catch (e) {
      debugPrint('[Firebase] ⚠️ Init failed (app works offline): $e');
      _isInitialized = false;
    }

    // Monitor connectivity
    try {
      _connectivity.onConnectivityChanged.listen((result) {
        _isOnline = result != ConnectivityResult.none;
        debugPrint('[Connectivity] Status: ${_isOnline ? 'Online' : 'Offline'}');
      });

      final result = await _connectivity.checkConnectivity();
      _isOnline = result != ConnectivityResult.none;
      debugPrint('[Connectivity] Initial: ${_isOnline ? 'Online' : 'Offline'}');
    } catch (e) {
      debugPrint('[Connectivity] Check error: $e');
      _isOnline = false;
    }
  }

  /// Enable offline persistence
  Future<void> enableOfflinePersistence() async {
    if (!_isInitialized) return;
    try {
      await FirebaseFirestore.instance.enableNetwork();
      debugPrint('[Firebase] Offline persistence enabled');
    } catch (e) {
      debugPrint('[Firebase] Error enabling persistence: $e');
    }
  }

  // ============================================================================
  // AUTHENTICATION OPERATIONS
  // ============================================================================

  /// Register user with Firebase Auth
  Future<bool> registerUser({
    required String email,
    required String password,
    required User userData,
  }) async {
    if (!_isInitialized || !_isOnline) return false;

    try {
      final userCredential = await fb_auth.FirebaseAuth.instance.createUserWithEmailAndPassword(
        email: email,
        password: password,
      );

      if (userCredential.user == null) return false;

      final uid = userCredential.user!.uid;

      // Save user profile to Firestore
      final firestoreData = {
        ...userData.toMap(),
        'uid': uid,
        'email': email,
        'updated_at': FieldValue.serverTimestamp(),
      };

      await FirebaseFirestore.instance.collection('users').doc(uid).set(firestoreData, SetOptions(merge: true));

      debugPrint('[Firebase] User registered: $uid');
      return true;
    } catch (e) {
      debugPrint('[Firebase] Registration error: $e');
      return false;
    }
  }

  /// Authenticate user with Firebase
  Future<String?> authenticateUser({
    required String email,
    required String password,
  }) async {
    if (!_isInitialized || !_isOnline) return null;

    try {
      final userCredential = await fb_auth.FirebaseAuth.instance.signInWithEmailAndPassword(
        email: email,
        password: password,
      );

      debugPrint('[Firebase] User authenticated: ${userCredential.user?.uid}');
      return userCredential.user?.uid;
    } catch (e) {
      debugPrint('[Firebase] Auth error: $e');
      return null;
    }
  }

  /// Get current Firebase user
  String? get currentUser => fb_auth.FirebaseAuth.instance.currentUser?.uid;

  /// Sign out user
  Future<void> signOut() async {
    try {
      await fb_auth.FirebaseAuth.instance.signOut();
      debugPrint('[Firebase] User signed out');
    } catch (e) {
      debugPrint('[Firebase] Sign out error: $e');
    }
  }

  // ============================================================================
  // USER DATA OPERATIONS
  // ============================================================================

  /// Save user profile to Firestore
  Future<bool> saveUserProfile(String uid, Map<String, dynamic> profileData) async {
    if (!_isInitialized || !_isOnline) return false;

    try {
      await FirebaseFirestore.instance.collection('users').doc(uid).set(
            {...profileData, 'updated_at': FieldValue.serverTimestamp()},
            SetOptions(merge: true),
          );
      debugPrint('[Firebase] Profile saved: $uid');
      return true;
    } catch (e) {
      debugPrint('[Firebase] Error saving profile: $e');
      return false;
    }
  }

  /// Get user profile from Firestore
  Future<Map<String, dynamic>?> getUserProfile(String uid) async {
    if (!_isInitialized || !_isOnline) return null;

    try {
      final doc = await FirebaseFirestore.instance.collection('users').doc(uid).get();
      if (doc.exists) {
        debugPrint('[Firebase] Profile fetched: $uid');
        return doc.data();
      }
      return null;
    } catch (e) {
      debugPrint('[Firebase] Error fetching profile: $e');
      return null;
    }
  }

  // ============================================================================
  // WORKOUT OPERATIONS
  // ============================================================================

  /// Save workout session to Firestore
  Future<String?> saveWorkoutSession(String uid, Map<String, dynamic> sessionData) async {
    if (!_isInitialized || !_isOnline) return null;

    try {
      final docRef = await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection('workouts')
          .add({
        ...sessionData,
        'created_at': FieldValue.serverTimestamp(),
      });

      debugPrint('[Firebase] Workout saved: ${docRef.id}');
      return docRef.id;
    } catch (e) {
      debugPrint('[Firebase] Error saving workout: $e');
      return null;
    }
  }

  /// Get user's workouts from Firestore
  Future<List<Map<String, dynamic>>> getWorkoutSessions(String uid) async {
    if (!_isInitialized || !_isOnline) return [];

    try {
      final snapshot = await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection('workouts')
          .orderBy('created_at', descending: true)
          .get();

      final workouts = snapshot.docs.map((doc) => {'id': doc.id, ...doc.data()}).toList();
      debugPrint('[Firebase] Workouts fetched: ${workouts.length}');
      return workouts;
    } catch (e) {
      debugPrint('[Firebase] Error fetching workouts: $e');
      return [];
    }
  }

  // ============================================================================
  // STATS OPERATIONS
  // ============================================================================

  /// Save user statistics to Firestore
  Future<bool> saveUserStats(String uid, Map<String, dynamic> statsData) async {
    if (!_isInitialized || !_isOnline) return false;

    try {
      await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection('stats')
          .add({
        ...statsData,
        'created_at': FieldValue.serverTimestamp(),
      });

      debugPrint('[Firebase] Stats saved: $uid');
      return true;
    } catch (e) {
      debugPrint('[Firebase] Error saving stats: $e');
      return false;
    }
  }

  /// Get user statistics from Firestore
  Future<List<Map<String, dynamic>>> getUserStats(String uid) async {
    if (!_isInitialized || !_isOnline) return [];

    try {
      final snapshot = await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection('stats')
          .orderBy('created_at', descending: true)
          .get();

      final stats = snapshot.docs.map((doc) => {'id': doc.id, ...doc.data()}).toList();
      debugPrint('[Firebase] Stats fetched: ${stats.length}');
      return stats;
    } catch (e) {
      debugPrint('[Firebase] Error fetching stats: $e');
      return [];
    }
  }

  // ============================================================================
  // PREFERENCES OPERATIONS
  // ============================================================================

  /// Save user preferences to Firestore
  Future<bool> savePreferences(String uid, Map<String, dynamic> preferencesData) async {
    if (!_isInitialized || !_isOnline) return false;

    try {
      await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection('preferences')
          .doc('settings')
          .set(
            {...preferencesData, 'updated_at': FieldValue.serverTimestamp()},
            SetOptions(merge: true),
          );

      debugPrint('[Firebase] Preferences saved: $uid');
      return true;
    } catch (e) {
      debugPrint('[Firebase] Error saving preferences: $e');
      return false;
    }
  }

  /// Get user preferences from Firestore
  Future<Map<String, dynamic>?> getPreferences(String uid) async {
    if (!_isInitialized || !_isOnline) return null;

    try {
      final doc = await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection('preferences')
          .doc('settings')
          .get();

      if (doc.exists) {
        debugPrint('[Firebase] Preferences fetched: $uid');
        return doc.data();
      }
      return null;
    } catch (e) {
      debugPrint('[Firebase] Error fetching preferences: $e');
      return null;
    }
  }

  // ============================================================================
  // AI PROFILE OPERATIONS
  // ============================================================================

  /// Save AI profile to Firestore
  Future<bool> saveAiProfile(String uid, Map<String, dynamic> aiProfileData) async {
    if (!_isInitialized || !_isOnline) return false;

    try {
      await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection('ai')
          .doc('profile')
          .set(
            {...aiProfileData, 'updated_at': FieldValue.serverTimestamp()},
            SetOptions(merge: true),
          );

      debugPrint('[Firebase] AI profile saved: $uid');
      return true;
    } catch (e) {
      debugPrint('[Firebase] Error saving AI profile: $e');
      return false;
    }
  }

  /// Get AI profile from Firestore
  Future<Map<String, dynamic>?> getAiProfile(String uid) async {
    if (!_isInitialized || !_isOnline) return null;

    try {
      final doc = await FirebaseFirestore.instance
          .collection('users')
          .doc(uid)
          .collection('ai')
          .doc('profile')
          .get();

      if (doc.exists) {
        debugPrint('[Firebase] AI profile fetched: $uid');
        return doc.data();
      }
      return null;
    } catch (e) {
      debugPrint('[Firebase] Error fetching AI profile: $e');
      return null;
    }
  }

  // ============================================================================
  // BATCH OPERATIONS
  // ============================================================================

  /// Sync all user data to Firebase
  Future<bool> syncAllUserData(String uid, Map<String, dynamic> allData) async {
    if (!_isInitialized || !_isOnline) return false;

    try {
      await FirebaseFirestore.instance.collection('users').doc(uid).set(
            {
              ...allData,
              'synced_at': FieldValue.serverTimestamp(),
            },
            SetOptions(merge: true),
          );

      debugPrint('[Firebase] All user data synced: $uid');
      return true;
    } catch (e) {
      debugPrint('[Firebase] Error syncing all data: $e');
      return false;
    }
  }

  /// Fetch all user data from Firebase
  Future<Map<String, dynamic>?> fetchAllUserData(String uid) async {
    if (!_isInitialized || !_isOnline) return null;

    try {
      final doc = await FirebaseFirestore.instance.collection('users').doc(uid).get();

      if (doc.exists) {
        debugPrint('[Firebase] All user data fetched: $uid');
        return doc.data();
      }
      return null;
    } catch (e) {
      debugPrint('[Firebase] Error fetching all data: $e');
      return null;
    }
  }
}
