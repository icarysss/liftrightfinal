import 'package:flutter/foundation.dart';

/// Workflow Manager - Implements LiftRight Flowchart State Machine
/// 
/// Manages navigation flow between nodes:
/// - Node A/D: Main Dashboard
/// - Node B: Workout Execution
/// - Node C: Stats & Post-Workout Analysis
/// - Node E: Readiness Assessment
/// - BLE: Device Connection

enum WorkflowNode {
  mainDashboard, // Node A/D
  bleConnection, // BLE Device Connection
  readinessAssessment, // Node E
  workoutExecution, // Node B
  statsAnalysis, // Node C
  exit
}

class WorkflowManager extends ChangeNotifier {
  WorkflowNode _currentNode = WorkflowNode.mainDashboard;
  final Map<String, dynamic> _sessionData = {};
  bool _isWorkoutActive = false;

  WorkflowNode get currentNode => _currentNode;
  Map<String, dynamic> get sessionData => _sessionData;
  bool get isWorkoutActive => _isWorkoutActive;

  /// Initialize workflow at main dashboard
  void initializeWorkflow() {
    _currentNode = WorkflowNode.mainDashboard;
    _sessionData.clear();
    _isWorkoutActive = false;
    notifyListeners();
  }

  /// Navigate to BLE Connection (Device Connection Flow)
  void navigateToDeviceConnection() {
    _currentNode = WorkflowNode.bleConnection;
    notifyListeners();
  }

  /// Complete device connection - route to main dashboard
  void completeDeviceConnection(Map<String, dynamic> connectionData) {
    _sessionData['connectedDevice'] = connectionData;
    _currentNode = WorkflowNode.mainDashboard;
    notifyListeners();
  }

  /// Navigate to Readiness Assessment (Node E)
  void navigateToReadinessAssessment() {
    _currentNode = WorkflowNode.readinessAssessment;
    _sessionData['exerciseStartTime'] = DateTime.now();
    notifyListeners();
  }

  /// User passes readiness check - go to Workout Execution (Node B)
  void passReadinessCheck(Map<String, dynamic> workoutParams) {
    _currentNode = WorkflowNode.workoutExecution;
    _sessionData['workoutParams'] = workoutParams;
    _isWorkoutActive = true;
    _sessionData['workoutStartTime'] = DateTime.now();
    notifyListeners();
  }

  /// User fails readiness check - route back to main dashboard
  void failReadinessCheck(Map<String, dynamic> restAdvice) {
    _sessionData['restAdvice'] = restAdvice;
    _sessionData['lastRestDay'] = DateTime.now();
    _currentNode = WorkflowNode.mainDashboard;
    notifyListeners();
  }

  /// Complete workout - route to stats analysis (Node C)
  void completeWorkoutExecution(Map<String, dynamic> sessionData) {
    _currentNode = WorkflowNode.statsAnalysis;
    _sessionData['sessionData'] = sessionData;
    _sessionData['workoutEndTime'] = DateTime.now();
    _isWorkoutActive = false;
    notifyListeners();
  }

  /// Navigate directly to stats from main dashboard
  void navigateToStats() {
    _currentNode = WorkflowNode.statsAnalysis;
    notifyListeners();
  }

  /// From stats - user wants to do exercise again (return to Node E)
  void repeatExerciseFromStats() {
    _currentNode = WorkflowNode.readinessAssessment;
    _sessionData['exerciseStartTime'] = DateTime.now();
    notifyListeners();
  }

  /// From stats - user done (return to Node D/A - Main Dashboard)
  void exitFromStats() {
    _currentNode = WorkflowNode.mainDashboard;
    notifyListeners();
  }

  /// Exit application
  void exitApplication() {
    _currentNode = WorkflowNode.exit;
    _sessionData.clear();
    _isWorkoutActive = false;
    notifyListeners();
  }

  /// Return to main dashboard from any flow
  void returnToMainDashboard() {
    _currentNode = WorkflowNode.mainDashboard;
    _isWorkoutActive = false;
    notifyListeners();
  }

  /// Store session data
  void updateSessionData(String key, dynamic value) {
    _sessionData[key] = value;
    notifyListeners();
  }

  /// Get session data
  dynamic getSessionData(String key) => _sessionData[key];

  /// Clear session data
  void clearSessionData() {
    _sessionData.clear();
    notifyListeners();
  }
}
