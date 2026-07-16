import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_liftright/models/post_workout_stats_data.dart';
import 'package:flutter_application_liftright/widgets/post_workout_stats/post_workout_stats_screen.dart';

void main() {
  Widget wrap(Widget child) => MaterialApp(home: Scaffold(body: child));

  testWidgets('starts on the overview with header and both nav cards', (tester) async {
    await tester.pumpWidget(wrap(const PostWorkoutStatsScreen()));

    expect(find.text('STATS'), findsOneWidget);
    expect(find.text('RECENT ACTIVITIES:'), findsOneWidget);
    expect(find.text('FORM SUCCESS'), findsOneWidget);
    expect(find.text('MUSCLE STRAIN'), findsOneWidget);
  });

  testWidgets('tapping the Form Success card navigates to the form view, back returns', (tester) async {
    await tester.pumpWidget(wrap(const PostWorkoutStatsScreen()));

    await tester.tap(find.text('FORM SUCCESS'));
    await tester.pumpAndSettle();

    expect(find.text('UPPER BODY'), findsOneWidget);
    expect(find.text('LOWER BODY'), findsOneWidget);
    expect(find.text('STATS'), findsNothing); // overview is gone, not stacked

    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();

    expect(find.text('STATS'), findsOneWidget);
  });

  testWidgets('tapping the Muscle Strain card navigates to the strain view, back returns', (tester) async {
    await tester.pumpWidget(wrap(const PostWorkoutStatsScreen()));

    await tester.tap(find.text('MUSCLE STRAIN'));
    await tester.pumpAndSettle();

    expect(find.text('UPPER BODY'), findsOneWidget);
    expect(find.text('LOWER BODY'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();

    expect(find.text('STATS'), findsOneWidget);
  });

  testWidgets('renders supplied data instead of mock data when provided', (tester) async {
    final data = PostWorkoutStatsData(
      recentActivities: [
        RecentActivity(description: 'Custom Activity', dateTime: DateTime(2026, 1, 1, 9, 30)),
      ],
      formStats: const BodyRegionStats(upperBody: [], lowerBody: []),
      strainStats: const BodyRegionStats(upperBody: [], lowerBody: []),
    );

    await tester.pumpWidget(wrap(PostWorkoutStatsScreen(data: data)));

    expect(find.text('Custom Activity'), findsOneWidget);
  });
}
