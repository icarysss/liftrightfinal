// This is a basic Flutter widget test.
//
// To perform an interaction with a widget in your test, use the WidgetTester
// utility in the flutter_test package. For example, you can send tap and scroll
// gestures. You can also use WidgetTester to find child widgets in the widget
// tree, read text, and verify that the values of widget properties are correct.

// This is a basic Flutter widget test.
//
// To perform an interaction with a widget in Flutter, use the WidgetTester
// utility in the flutter_test package. For example, you can send tap and scroll
// gestures. You can also use WidgetTester to find child widgets in the widget
// tree, read text, and verify that the values of widget properties are correct.

import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:flutter_application_liftright/main.dart';
import 'package:flutter_application_liftright/services/workflow_manager.dart';
import 'package:flutter_application_liftright/services/sensor_analysis_service.dart';
import 'package:flutter_application_liftright/services/readiness_assessment_service.dart';
import 'package:flutter_application_liftright/database/database_manager.dart';
import 'package:flutter_application_liftright/services/accessibility_service.dart';
import 'package:flutter_application_liftright/services/ai_service.dart';
import 'package:flutter_application_liftright/hardware/ble/ble_service.dart';

void main() {
  testWidgets('App smoke test', (WidgetTester tester) async {
    // Create services for testing
    final accessibilityService = AccessibilityService();
    final aiService = AiService();
    final bleSensorService = BleSensorService();
    final workflowManager = WorkflowManager();
    final sensorAnalysisService = SensorAnalysisService();
    final readinessAssessmentService = ReadinessAssessmentService();
    final dbManager = DatabaseManager();

    // Build our app and trigger a frame.
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider<WorkflowManager>.value(value: workflowManager),
      ],
      child: MyApp(
        accessibilityService: accessibilityService,
        aiService: aiService,
        bleSensorService: bleSensorService,
        workflowManager: workflowManager,
        sensorAnalysisService: sensorAnalysisService,
        readinessAssessmentService: readinessAssessmentService,
        dbManager: dbManager,
      ),
    ));

    // Verify that the app builds without errors.
    expect(find.text('LIFTRIGHT'), findsOneWidget);
  });
}
