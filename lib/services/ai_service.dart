import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart' show defaultTargetPlatform, TargetPlatform, debugPrint, ChangeNotifier;
import 'package:http/http.dart' as http;
import '../models/user.dart';
import '../database_helper.dart';
import 'accessibility_service.dart';
import 'live_coaching_phrase_bank.dart';

class AiService extends ChangeNotifier {
  static const List<int> _preferredPorts = [5000, 8080, 8000];
  static const String _localBackendHost = '127.0.0.1';
  static const String _androidEmulatorHost = '10.0.2.2';

  bool _backendOnline = false;
  bool _backendStatusKnown = false;
  String _backendHost = _localBackendHost;
  int _backendPort = _preferredPorts.first;
  String? _backendError;
  Timer? _healthCheckTimer;
  
  // AI personalization data
  Map<String, dynamic>? _currentUserProfile;
  Map<String, dynamic>? _aiInsights;
  final DatabaseHelper _dbHelper = DatabaseHelper();

  List<String> get _candidateHosts {
    if (defaultTargetPlatform == TargetPlatform.android) {
      return [_androidEmulatorHost, _localBackendHost, 'localhost'];
    }

    return [_localBackendHost, 'localhost'];
  }

  String get backendUrl => 'http://$_backendHost:$_backendPort';
  String? get backendError => _backendError;
  bool get isBackendOnline => _backendOnline;
  bool get backendStatusKnown => _backendStatusKnown;
  Map<String, dynamic>? get aiInsights => _aiInsights;
  Map<String, dynamic>? get currentUserProfile => _currentUserProfile;

  String _buildUrl(String host, int port) => 'http://$host:$port';

  Future<void> loadModel() async {
    // The Python backend performs TensorFlow model loading.
    // Keep this so startup flow remains consistent.
  }

  Future<bool> checkBackendHealth() async {
    String? lastError;
    
    // Optimize: Try Android emulator first, then fallback to localhost
    // Use shorter timeout to fail fast
    final hostsToTry = defaultTargetPlatform == TargetPlatform.android
        ? [_androidEmulatorHost, _localBackendHost]
        : [_localBackendHost];
    
    for (final host in hostsToTry) {
      for (final port in _preferredPorts) {
        final url = _buildUrl(host, port);
        final uri = Uri.parse('$url/health');
        try {
          final response = await http
              .get(uri)
              .timeout(const Duration(seconds: 2)); // Reduced timeout
          if (response.statusCode == 200) {
            final body = jsonDecode(response.body) as Map<String, dynamic>;
            if (body['status'] == 'ok') {
              _backendHost = host;
              _backendPort = port;
              _backendError = null;
              _updateBackendStatus(true);
              debugPrint('[AI] ✅ Backend available at $url');
              return true;
            }
          }
        } catch (e) {
          lastError = 'Unreachable: $host:$port';
          // Silently continue trying other hosts/ports
        }
      }
    }

    _backendError = 'Backend offline (app uses local AI fallback)';
    _updateBackendStatus(false);
    debugPrint('[AI] ⚠️ $_backendError');
    return false;
  }

  void _updateBackendStatus(bool online) {
    _backendStatusKnown = true;
    if (_backendOnline != online) {
      _backendOnline = online;
      notifyListeners();
    }
  }

  Future<bool> refreshBackendHealth() async => checkBackendHealth();

  void startHealthMonitoring({
    Duration interval = const Duration(seconds: 30),
  }) {
    if (_healthCheckTimer != null) return;
    _healthCheckTimer = Timer.periodic(interval, (_) async {
      await checkBackendHealth();
    });
  }

  void stopHealthMonitoring() {
    _healthCheckTimer?.cancel();
    _healthCheckTimer = null;
  }

  Future<String> fetchWorkoutRecommendation(
    User? user,
    int currentProgress, {
    String goal = 'balanced',
  }) async {
    final fallback = getWorkoutRecommendation(user, currentProgress);
    try {
      final payload = {
        'age': user?.age ?? 30,
        'sex': user?.sex ?? 'unknown',
        'height': user?.heightInCm ?? 170.0,
        'weight': user?.weightInKg ?? 70.0,
        'activity_level': user?.activityLevel ?? 1,
        'fitness_level': user?.fitnessLevel ?? 1,
        'goal': goal,
        'current_progress': currentProgress,
      };

      final uri = Uri.parse('$backendUrl/recommendation');
      final response = await http.post(
        uri,
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode(payload),
      );

      if (response.statusCode == 200) {
        final body = jsonDecode(response.body) as Map<String, dynamic>;
        final recommendation = body['recommendation'] as String?;
        if (recommendation != null && recommendation.isNotEmpty) {
          _updateBackendStatus(true);
          return recommendation;
        }
      }
    } catch (_) {
      _updateBackendStatus(false);
    }

    return fallback;
  }

  Future<String> analyzePose(
    Map<String, double> poseFeatures, {
    String exercise = 'general',
  }) async {
    final fallback = getLocalPoseFeedback(poseFeatures);
    try {
      final payload = {
        'exercise': exercise,
        'knee_angle': poseFeatures['knee_angle'] ?? 90.0,
        'hip_angle': poseFeatures['hip_angle'] ?? 45.0,
        'shoulder_angle': poseFeatures['shoulder_angle'] ?? 45.0,
        'torso_angle': poseFeatures['torso_angle'] ?? 10.0,
        'symmetry': poseFeatures['symmetry'] ?? 0.9,
      };

      final uri = Uri.parse('$backendUrl/pose-analysis');
      final response = await http.post(
        uri,
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode(payload),
      );

      if (response.statusCode == 200) {
        final body = jsonDecode(response.body) as Map<String, dynamic>;
        final feedback = body['feedback'] as String?;
        if (feedback != null && feedback.isNotEmpty) {
          _updateBackendStatus(true);
          return feedback;
        }
      }
    } catch (_) {
      _updateBackendStatus(false);
    }

    return fallback;
  }

  /// Real-time coaching cue for the active-workout screen. [snapshot] is a
  /// periodic IMU/EMG sample (see ActiveWorkoutScreen._buildAiSnapshot) -
  /// not the full per-rep recording payload. Returns a map with 'message'
  /// and 'severity' ('good'/'warning'/'critical'), from the backend's
  /// /live-coaching endpoint, or the local dataset-driven equivalent (see
  /// live_coaching_phrase_bank.dart) if the backend can't be reached - this
  /// feature should keep working with the device offline, same as the
  /// other AI methods on this class.
  Future<Map<String, dynamic>> fetchLiveCoachingInsight(
    Map<String, dynamic> snapshot,
  ) async {
    try {
      final uri = Uri.parse('$backendUrl/live-coaching');
      final response = await http
          .post(
            uri,
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(snapshot),
          )
          .timeout(const Duration(seconds: 4));

      if (response.statusCode == 200) {
        final body = jsonDecode(response.body) as Map<String, dynamic>;
        final message = body['message'] as String?;
        if (message != null && message.isNotEmpty) {
          _updateBackendStatus(true);
          return body;
        }
      }
    } catch (_) {
      _updateBackendStatus(false);
    }

    return getLocalLiveCoachingInsight(snapshot);
  }

  /// Offline fallback for [fetchLiveCoachingInsight] - delegates to
  /// [resolveLiveCoachingInsight], the dataset-driven engine in
  /// live_coaching_phrase_bank.dart that mirrors python_ai/app.py's
  /// /live-coaching logic (same priority order, same thresholds).
  Map<String, dynamic> getLocalLiveCoachingInsight(Map<String, dynamic> snapshot) =>
      resolveLiveCoachingInsight(snapshot);

  // Simple AI recommendation based on user data
  String getWorkoutRecommendation(User? user, int currentProgress) {
    if (user == null) return 'General fitness routine based on your progress.';

    final age = user.age ?? 30;
    if (age < 30) {
      return 'Focus on strength and interval training while maintaining good form.';
    } else if (age < 60) {
      return 'Combine strength, cardio, and mobility to maintain steady gains.';
    } else {
      return 'Prioritize low-impact movement, flexibility, and recovery today.';
    }
  }

  String getLocalPoseFeedback(Map<String, double> features) {
    final knee = features['knee_angle'] ?? 90.0;
    final hip = features['hip_angle'] ?? 45.0;
    final shoulder = features['shoulder_angle'] ?? 45.0;
    final torso = features['torso_angle'] ?? 10.0;
    final symmetry = features['symmetry'] ?? 0.9;
    final variation =
        (knee - 90).abs() + (hip - 45).abs() + (shoulder - 45).abs() + torso;

    if (variation < 35 && symmetry > 0.85) {
      return 'Excellent form. Keep your posture stable and controlled.';
    }
    if (variation < 65 && symmetry > 0.65) {
      return 'Good effort. Refine your alignment and slow the tempo slightly.';
    }
    return 'Focus on alignment and core stability for safer reps.';
  }

  // Load user profile for AI personalization
  Future<void> loadUserProfile(int userId) async {
    try {
      final user = await _dbHelper.getUserById(userId);
      if (user != null) {
        _currentUserProfile = user;
        _aiInsights = await _generateAIInsights(user);
        notifyListeners();
        debugPrint('[AI] User profile loaded and insights generated');
      }
    } catch (e) {
      debugPrint('[AI] Error loading user profile: $e');
    }
  }

  // Generate comprehensive AI insights based on user data
  Future<Map<String, dynamic>> _generateAIInsights(Map<String, dynamic> userMap) async {
    try {
      final user = User.fromMap(userMap);
      final stats = await _dbHelper.getUserStats(user.id ?? 0);
      final progress = await _dbHelper.getUserProgress(user.id ?? 0);
      
      final insights = {
        'user_name': user.name,
        'user_email': user.email,
        'fitness_level': user.fitnessLevel,
        'activity_level': user.activityLevel,
        'age_group': _getAgeGroup(user.age ?? 30),
        'primary_goal': _determinePrimaryGoal(user, stats),
        'recommended_workouts': _generateWorkoutRecommendations(user, stats),
        'progress_summary': _generateProgressSummary(progress),
        'next_milestones': _generateMilestones(user, progress),
        'generated_at': DateTime.now().toIso8601String(),
      };

      return insights;
    } catch (e) {
      debugPrint('[AI] Error generating insights: $e');
      return {};
    }
  }

  // Helper methods for AI insights
  String _getAgeGroup(int age) {
    if (age < 25) return 'Young Adult (18-24)';
    if (age < 35) return 'Adult (25-34)';
    if (age < 50) return 'Mid-Adult (35-49)';
    if (age < 65) return 'Senior Adult (50-64)';
    return 'Senior (65+)';
  }

  String _determinePrimaryGoal(User user, List<Map<String, dynamic>> stats) {
    if (user.fitnessLevel == 0) return 'Build Foundation';
    if (user.activityLevel == 0) return 'Increase Activity';
    return 'Improve Performance';
  }

  List<String> _generateWorkoutRecommendations(User user, List<Map<String, dynamic>> stats) {
    final recommendations = <String>[];
    final age = user.age ?? 30;
    final fitnessLevel = user.fitnessLevel;

    if (fitnessLevel <= 1) {
      recommendations.add('Start with bodyweight exercises 3x per week');
      recommendations.add('Focus on proper form over weight/reps');
    } else if (fitnessLevel <= 2) {
      recommendations.add('Progress to weighted exercises 4x per week');
      recommendations.add('Include both strength and cardio days');
    } else {
      recommendations.add('Advanced training splits 5-6x per week');
      recommendations.add('Periodized training with progressive overload');
    }

    if (age >= 50) {
      recommendations.add('Incorporate mobility and flexibility training');
      recommendations.add('Prioritize joint health and recovery');
    }

    return recommendations;
  }

  Map<String, dynamic> _generateProgressSummary(Map<String, dynamic> progress) {
    return {
      'total_workouts': progress['total_workouts'] ?? 0,
      'total_time': progress['total_exercise_time'] ?? 0,
      'calories_burned': progress['total_calories_burned'] ?? 0,
      'consistency': _calculateConsistency(progress['total_workouts'] as int? ?? 0),
    };
  }

  String _calculateConsistency(int totalWorkouts) {
    if (totalWorkouts < 5) return 'Building Habit';
    if (totalWorkouts < 20) return 'Developing Routine';
    if (totalWorkouts < 50) return 'Established Pattern';
    return 'Consistent Performer';
  }

  List<String> _generateMilestones(User user, Map<String, dynamic> progress) {
    final milestones = <String>[];
    final workouts = progress['total_workouts'] as int? ?? 0;

    if (workouts == 0) milestones.add('Complete your first workout');
    if (workouts < 10 && workouts >= 5) milestones.add('5 workouts completed');
    if (workouts < 20 && workouts >= 10) milestones.add('10 workouts completed');
    if (workouts >= 20) milestones.add('20+ workouts completed - You\'re dedicated!');

    return milestones;
  }

  // Generate personalized recommendation with full user context
  Future<String> generatePersonalizedRecommendation(
    User? user, {
    String goal = 'balanced',
  }) async {
    if (user != null) {
      await loadUserProfile(user.id ?? 0);
    }

    final fallback = getWorkoutRecommendation(user, 0);
    try {
      final payload = {
        'user_profile': _currentUserProfile,
        'ai_insights': _aiInsights,
        'age': user?.age ?? 30,
        'sex': user?.sex ?? 'unknown',
        'height': user?.heightInCm ?? 170.0,
        'weight': user?.weightInKg ?? 70.0,
        'activity_level': user?.activityLevel ?? 1,
        'fitness_level': user?.fitnessLevel ?? 1,
        'goal': goal,
      };

      final uri = Uri.parse('$backendUrl/personalized-recommendation');
      final response = await http.post(
        uri,
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode(payload),
      ).timeout(const Duration(seconds: 5));

      if (response.statusCode == 200) {
        final body = jsonDecode(response.body) as Map<String, dynamic>;
        final recommendation = body['recommendation'] as String?;
        if (recommendation != null && recommendation.isNotEmpty) {
          _updateBackendStatus(true);
          return recommendation;
        }
      }
    } catch (_) {
      _updateBackendStatus(false);
    }

    return fallback;
  }

  /// Delivers AI recommendations with both text and voice output
  /// 
  /// This method fetches personalized recommendations and optionally 
  /// delivers them via Text-to-Speech for dual modality delivery.
  /// 
  /// Parameters:
  /// - user: Current user for personalization
  /// - goal: Fitness goal type (e.g., 'strength', 'endurance', 'balanced')
  /// - accessibilityService: Service to handle TTS delivery
  /// - enableTts: Whether to speak the recommendation aloud
  /// 
  /// Returns: Map with 'recommendation' (text) and 'spoken' (bool) keys
  Future<Map<String, dynamic>> deliverRecommendationWithVoice(
    User? user,
    AccessibilityService accessibilityService, {
    String goal = 'balanced',
    bool enableTts = true,
  }) async {
    try {
      // Get the AI recommendation
      final recommendation = await generatePersonalizedRecommendation(
        user,
        goal: goal,
      );

      // Deliver via TTS if enabled
      if (enableTts && accessibilityService.isTtsEnabled) {
        await accessibilityService.speak(recommendation);
        return {
          'recommendation': recommendation,
          'spoken': true,
          'success': true,
        };
      }

      return {
        'recommendation': recommendation,
        'spoken': false,
        'success': true,
      };
    } catch (e) {
      debugPrint('[AI] Error delivering recommendation: $e');
      return {
        'recommendation': getWorkoutRecommendation(user, 0),
        'spoken': false,
        'success': false,
        'error': e.toString(),
      };
    }
  }

  /// Gets live tracking recommendations for current exercise session
  /// 
  /// This method provides real-time AI insights during active workouts
  /// with support for both UI display and voice feedback.
  /// 
  /// Parameters:
  /// - user: Current user
  /// - poseAnalysis: Current pose/form analysis data
  /// - accessibilityService: Service for TTS delivery
  /// - enableVoiceFeedback: Whether to provide voice guidance
  /// 
  /// Returns: Map with real-time recommendations and feedback
  Future<Map<String, dynamic>> getLiveTrackingRecommendation(
    User? user,
    Map<String, double> poseAnalysis,
    AccessibilityService accessibilityService, {
    bool enableVoiceFeedback = true,
  }) async {
    try {
      // Analyze current pose/form
      final formFeedback = await analyzePose(
        poseAnalysis,
        exercise: 'general',
      );

      // Get AI insights for current session
      final insights = await generatePersonalizedRecommendation(
        user,
        goal: 'form-improvement',
      );

      // Combine feedback
      final combinedFeedback = '$formFeedback. $insights';

      // Deliver via voice if enabled
      if (enableVoiceFeedback && accessibilityService.isTtsEnabled) {
        await accessibilityService.speak(formFeedback);
      }

      return {
        'form_feedback': formFeedback,
        'form_score': _calculateFormScore(poseAnalysis),
        'insights': insights,
        'combined_message': combinedFeedback,
        'voice_delivered': enableVoiceFeedback && accessibilityService.isTtsEnabled,
        'timestamp': DateTime.now().toIso8601String(),
      };
    } catch (e) {
      debugPrint('[AI] Error getting live tracking recommendation: $e');
      return {
        'form_feedback': getLocalPoseFeedback(poseAnalysis),
        'voice_delivered': false,
        'error': e.toString(),
      };
    }
  }

  /// Helper method to calculate form score from pose analysis
  double _calculateFormScore(Map<String, double> poseAnalysis) {
    final knee = (poseAnalysis['knee_angle'] ?? 90.0) - 90.0;
    final hip = (poseAnalysis['hip_angle'] ?? 45.0) - 45.0;
    final shoulder = (poseAnalysis['shoulder_angle'] ?? 45.0) - 45.0;
    final torso = poseAnalysis['torso_angle'] ?? 10.0;
    final symmetry = poseAnalysis['symmetry'] ?? 0.9;

    // Calculate deviation from ideal form
    final angleDeviation = (knee.abs() + hip.abs() + shoulder.abs() + torso) / 4;
    final symmetryScore = symmetry * 100;
    final angleScore = 100 - angleDeviation.clamp(0, 100);

    // Weighted average: 60% angle correctness, 40% symmetry
    return (angleScore * 0.6 + symmetryScore * 0.4).clamp(0, 100);
  }
}

