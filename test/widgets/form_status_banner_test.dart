import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_liftright/services/live_form_quality.dart';
import 'package:flutter_application_liftright/widgets/form_status_banner.dart';

void main() {
  Widget wrap(Widget child) => MaterialApp(home: Scaffold(body: child));

  const statuses = [
    FormStatus.initial,
    FormStatus(
      romQuality: FormQuality.caution,
      romReason: 'Incomplete range - go deeper',
      swayQuality: FormQuality.good,
      swayReason: 'Stable',
    ),
    FormStatus(
      romQuality: FormQuality.bad,
      romReason: 'Hyperextension',
      swayQuality: FormQuality.good,
      swayReason: 'Stable',
    ),
  ];

  for (final status in statuses) {
    testWidgets('renders without throwing for ${status.overall}', (tester) async {
      await tester.pumpWidget(wrap(FormStatusBanner(status: status)));
      expect(find.text(status.bannerMessage), findsOneWidget);
    });
  }
}
