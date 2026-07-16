import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:provider/provider.dart';
import 'screens/welcome_screen.dart';
import 'services/exercise_selection_service.dart';
import 'services/pre_fatigue_assessment_service.dart';
import 'screens/login_screen.dart';
import 'screens/about_you_screen.dart';
import 'screens/exercise_menu_screen.dart';
import 'screens/exercise_selection_screen.dart';
import 'screens/pre_fatigue_validation_readiness_screen.dart';
import 'screens/exercise_tracking_screen.dart';
import 'services/auth_service.dart';
import 'services/theme_service.dart';
import 'screens/finish_set_screen.dart';
import 'screens/post_workout_stats_page.dart';
import 'screens/progress_tracking_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/workout_history_screen.dart';
import 'screens/help_faq_screen.dart';
import 'screens/about_us_screen.dart';
import 'screens/edit_profile_screen.dart';
import 'screens/hardware_setup_screen.dart';
import 'screens/live_telemetry_screen.dart';
import 'screens/calibration_screen.dart';
import 'theme/app_theme.dart';
import 'services/accessibility_service.dart';
import 'services/ai_service.dart';
import 'hardware/ble/ble_service.dart';

// Flowchart Implementation Services
import 'services/workflow_manager.dart';
import 'services/sensor_analysis_service.dart';
import 'services/readiness_assessment_service.dart';

// Flowchart Implementation Screens
import 'screens/main_dashboard_screen.dart';
import 'screens/workout_execution_screen.dart';
import 'screens/stats_dashboard_screen.dart';
import 'screens/readiness_assessment_screen.dart';
import 'screens/ble_connection_flow_screen.dart';

// Organized modules
import 'database/index.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  
  // Create service instances (non-blocking instantiation)
  final dbManager = DatabaseManager();
  final workflowManager = WorkflowManager();
  final sensorAnalysisService = SensorAnalysisService();
  final readinessAssessmentService = ReadinessAssessmentService();
  final accessibilityService = AccessibilityService();
  final aiService = AiService();
  final bleSensorService = BleSensorService();
  
  runApp(
    MyApp(
      accessibilityService: accessibilityService,
      aiService: aiService,
      bleSensorService: bleSensorService,
      workflowManager: workflowManager,
      sensorAnalysisService: sensorAnalysisService,
      readinessAssessmentService: readinessAssessmentService,
      dbManager: dbManager,
    ),
  );
}

class MyApp extends StatefulWidget {
  final AccessibilityService accessibilityService;
  final AiService aiService;
  final BleSensorService bleSensorService;
  final WorkflowManager workflowManager;
  final SensorAnalysisService sensorAnalysisService;
  final ReadinessAssessmentService readinessAssessmentService;
  final DatabaseManager dbManager;

  const MyApp({
    super.key,
    required this.accessibilityService,
    required this.aiService,
    required this.bleSensorService,
    required this.workflowManager,
    required this.sensorAnalysisService,
    required this.readinessAssessmentService,
    required this.dbManager,
  });

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  late final ThemeService _themeService;
  late final AuthService _authService;
  late final AccessibilityService _accessibilityService;
  late final AiService _aiService;
  late final BleSensorService _bleSensorService;
  late final WorkflowManager _workflowManager;
  late final SensorAnalysisService _sensorAnalysisService;
  late final ReadinessAssessmentService _readinessAssessmentService;
  late VoidCallback _themeListener;
  late VoidCallback _workflowListener;
  
  bool _isInitialized = false;

  @override
  void initState() {
    super.initState();
    _themeService = ThemeService();
    _authService = AuthService();
    _accessibilityService = widget.accessibilityService;
    _aiService = widget.aiService;
    _bleSensorService = widget.bleSensorService;
    _workflowManager = widget.workflowManager;
    _sensorAnalysisService = widget.sensorAnalysisService;
    _readinessAssessmentService = widget.readinessAssessmentService;

    _themeListener = () {
      setState(() {});
    };
    _workflowListener = () {
      setState(() {});
    };
    _themeService.addListener(_themeListener);
    _workflowManager.addListener(_workflowListener);
    
    // Schedule initialization to run after first frame is rendered
    // This prevents UI thread blocking during heavy initialization tasks
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _initializeServicesAsync();
    });
  }

  /// Initialize all services asynchronously after UI first renders
  /// This prevents frame skipping and freezing during startup
  Future<void> _initializeServicesAsync() async {
    try {
      // Run all initialization tasks in parallel
      await Future.wait([
        _themeService.initialize(),
        _authService.initialize(),
        widget.dbManager.initialize(),
      ]);
      
      // Initialize BLE after database is ready
      await _bleSensorService.initialize(widget.dbManager);
      
      // Initialize AI service (doesn't block on model loading if offline)
      await _aiService.loadModel();
      
      // Check backend health without blocking - run as a background fire-and-forget task
      _aiService.checkBackendHealth().then((_) {
        // Only start health monitoring after first check completes
        // This prevents excessive network retries during initialization
        if (mounted) {
          _aiService.startHealthMonitoring();
        }
      });
      
      // Initialize workflow
      _workflowManager.initializeWorkflow();
      
      // Mark initialization complete and rebuild UI
      if (mounted) {
        setState(() {
          _isInitialized = true;
        });
      }
    } catch (e) {
      debugPrint('[Init] Error during async initialization: $e');
      // Continue anyway - app works in degraded mode
      if (mounted) {
        setState(() {
          _isInitialized = true;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    // Show splash screen while initializing
    if (!_isInitialized) {
      return MaterialApp(
        title: 'LIFTRIGHT',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.lightTheme(),
        darkTheme: AppTheme.darkTheme(),
        themeMode: _themeService.isDarkMode ? ThemeMode.dark : ThemeMode.light,
        home: const _SplashScreen(),
      );
    }
    
    return MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: _themeService),
        ChangeNotifierProvider.value(value: _authService),
        ChangeNotifierProvider(create: (_) => ExerciseSelectionService()),
        ChangeNotifierProvider(create: (_) => PreFatigueAssessmentService()),
        ChangeNotifierProvider.value(value: _accessibilityService),
        ChangeNotifierProvider.value(value: _aiService),
        ChangeNotifierProvider.value(value: _bleSensorService),
        // Flowchart Implementation Providers
        ChangeNotifierProvider.value(value: _workflowManager),
        ChangeNotifierProvider.value(value: _sensorAnalysisService),
        ChangeNotifierProvider.value(value: _readinessAssessmentService),
      ],
      child: Consumer<ThemeService>(
        builder: (context, themeService, _) {
          return Consumer<AccessibilityService>(
            builder: (context, accessibilityService, _) {
              return Consumer<WorkflowManager>(
                builder: (context, workflowManager, _) {
                  return MediaQuery(
                    // ignore: deprecated_member_use
                    data: MediaQuery.of(
                      context,
                    ).copyWith(textScaler: TextScaler.linear(accessibilityService.textScale)),
                    child: MaterialApp(
                      title: 'LIFTRIGHT',
                      debugShowCheckedModeBanner: false,
                      theme: AppTheme.lightTheme(),
                      darkTheme: AppTheme.darkTheme(),
                      themeMode: themeService.isDarkMode
                          ? ThemeMode.dark
                          : ThemeMode.light,
                      home: _buildHomeScreen(workflowManager, _authService),
                      routes: {
                        // Authentication & Onboarding
                        '/login': (_) => const LoginScreen(),
                        '/about': (_) => const AboutYouScreen(),

                        // Flowchart Screens
                        '/dashboard': (_) => const MainDashboardScreen(),
                        '/workout': (_) => const WorkoutExecutionScreen(),
                        '/stats': (_) => const StatsDashboardScreen(),

                        // Legacy Exercise Flow (kept for compatibility)
                        '/home': (_) => const ExerciseMenuScreen(),
                        '/exercise-selection': (_) =>
                            const ExerciseSelectionScreen(),
                        '/pre-fatigue-readiness': (_) =>
                            const PreFatigueValidationReadinessScreen(),
                        '/exercise-tracking': (_) => const ExerciseTrackingScreen(),
                        '/hardware-setup': (_) => const HardwareSetupScreen(),
                        '/live-telemetry': (_) => const LiveTelemetryScreen(),
                        '/calibration': (_) => const CalibrationScreen(),
                        '/finish-set': (_) => const FinishSetScreen(),
                        '/post-workout-stats': (_) => const PostWorkoutStatsPage(),

                        // Secondary Screens
                        '/progress': (_) => const ProgressTrackingScreen(),
                        '/settings': (_) => const SettingsScreen(),
                        '/workout-history': (_) => const WorkoutHistoryScreen(),
                        '/help-faq': (_) => const HelpFaqScreen(),
                        '/about-us': (_) => const AboutUsScreen(),
                        '/edit-profile': (_) => const EditProfileScreen(),
                      },
                    ),
                  );
                },
              );
            },
          );
        },
      ),
    );
  }

  /// Build home screen based on workflow node
  Widget _buildHomeScreen(WorkflowManager workflowManager, AuthService authService) {
    if (!authService.isAuthenticated) {
      return const WelcomeScreen();
    }

    // Route based on current workflow node
    switch (workflowManager.currentNode) {
      case WorkflowNode.mainDashboard:
        return const MainDashboardScreen();
      case WorkflowNode.bleConnection:
        return const BleConnectionFlowScreen();
      case WorkflowNode.readinessAssessment:
        return const ReadinessAssessmentScreen();
      case WorkflowNode.workoutExecution:
        return const WorkoutExecutionScreen();
      case WorkflowNode.statsAnalysis:
        return const StatsDashboardScreen();
      case WorkflowNode.exit:
        return const WelcomeScreen();
    }
  }

  @override
  void dispose() {
    _themeService.removeListener(_themeListener);
    _workflowManager.removeListener(_workflowListener);
    super.dispose();
  }
}

/// Lightweight splash screen shown during initialization
/// Prevents frame drops by displaying minimal UI while background tasks run
class _SplashScreen extends StatelessWidget {
  const _SplashScreen();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              'LIFTRIGHT',
              style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
            ),
            const SizedBox(height: 32),
            const CircularProgressIndicator(),
            const SizedBox(height: 16),
            Text(
              'Initializing...',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ],
        ),
      ),
    );
  }
}
