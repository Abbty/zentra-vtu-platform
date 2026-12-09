// Smoke test: without Supabase settings the app must show the
// "not configured" notice (the admin dashboard has no demo mode).
import 'package:flutter_test/flutter_test.dart';

import 'package:zentra_admin/main.dart';

void main() {
  testWidgets('Shows not-configured notice without settings',
      (WidgetTester tester) async {
    await tester.pumpWidget(const ZentraAdminApp());
    expect(find.textContaining('without Supabase settings'), findsOneWidget);
  });
}
