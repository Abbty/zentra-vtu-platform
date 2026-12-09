// Widget smoke test for the Zentra app (Phase 3 UI).
// Verifies the app starts on the Splash screen with Zentra branding,
// then auto-advances to the Welcome screen after the splash delay.
import 'package:flutter_test/flutter_test.dart';

import 'package:zentra_app/main.dart';

void main() {
  testWidgets('App starts on splash, then shows welcome',
      (WidgetTester tester) async {
    await tester.pumpWidget(const ZentraApp());

    // Splash: brand name and tagline are visible.
    expect(find.text('Zentra'), findsOneWidget);
    expect(find.text('Everything digital. One place.'), findsOneWidget);

    // Let the 2-second splash timer fire and the transition finish.
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();

    // Welcome: the three entry actions from the brand mockup.
    expect(find.text('Create Account'), findsOneWidget);
    expect(find.text('Login'), findsOneWidget);
  });
}
