import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_liftright/services/live_form_quality.dart';
import 'package:flutter_application_liftright/widgets/lean_indicator.dart';

void main() {
  Widget wrap(Widget child) => MaterialApp(home: Scaffold(body: child));

  for (final deviation in [-15.0, 0.0, 15.0]) {
    for (final quality in FormQuality.values) {
      testWidgets('renders without throwing for deviation $deviation, quality $quality', (tester) async {
        await tester.pumpWidget(wrap(LeanIndicator(deviationDeg: deviation, quality: quality)));
        expect(find.byType(LeanIndicator), findsOneWidget);
      });
    }
  }
}
