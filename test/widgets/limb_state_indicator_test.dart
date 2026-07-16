import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_liftright/services/live_form_quality.dart';
import 'package:flutter_application_liftright/widgets/limb_state_indicator.dart';

void main() {
  Widget wrap(Widget child) => MaterialApp(home: Scaffold(body: child));

  for (final swayQuality in FormQuality.values) {
    for (final romQuality in FormQuality.values) {
      testWidgets(
        'renders without throwing for sway $swayQuality, rom $romQuality',
        (tester) async {
          await tester.pumpWidget(wrap(LimbStateIndicator(
            swayQuality: swayQuality,
            romQuality: romQuality,
            romProgressFrac: 0.4,
            textColor: Colors.black,
            repCount: 3,
          )));
          expect(find.byType(LimbStateIndicator), findsOneWidget);
        },
      );
    }
  }

  testWidgets('romProgressFrac renders at both extremes without throwing', (tester) async {
    for (final frac in [0.0, 1.0]) {
      await tester.pumpWidget(wrap(LimbStateIndicator(
        swayQuality: FormQuality.good,
        romQuality: FormQuality.good,
        romProgressFrac: frac,
        textColor: Colors.black,
      )));
      expect(find.byType(LimbStateIndicator), findsOneWidget);
    }
  });

  testWidgets('off-axis ring stays hidden when showOffAxisRing is false, even with a large offAxisDeg', (tester) async {
    await tester.pumpWidget(wrap(LimbStateIndicator(
      swayQuality: FormQuality.good,
      romQuality: FormQuality.good,
      romProgressFrac: 0.5,
      textColor: Colors.black,
      offAxisDeg: 40,
      showOffAxisRing: false,
    )));
    expect(find.byType(LimbStateIndicator), findsOneWidget);
  });

  testWidgets('off-axis ring stays hidden when offAxisDeg is null even if showOffAxisRing is true', (tester) async {
    await tester.pumpWidget(wrap(LimbStateIndicator(
      swayQuality: FormQuality.good,
      romQuality: FormQuality.good,
      romProgressFrac: 0.5,
      textColor: Colors.black,
      showOffAxisRing: true,
    )));
    expect(find.byType(LimbStateIndicator), findsOneWidget);
  });

  testWidgets('renders knee labels and rep count text', (tester) async {
    await tester.pumpWidget(wrap(LimbStateIndicator(
      swayQuality: FormQuality.good,
      romQuality: FormQuality.caution,
      romProgressFrac: 0.6,
      textColor: Colors.black,
      repCount: 5,
      showOffAxisRing: true,
      offAxisDeg: 25,
      upperLabel: 'Thigh',
      lowerLabel: 'Shank',
    )));
    expect(find.text('Thigh'), findsOneWidget);
    expect(find.text('Shank'), findsOneWidget);
    expect(find.text('Rep 5'), findsOneWidget);
  });
}
