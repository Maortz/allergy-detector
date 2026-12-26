import 'package:app/core/app_services_scope.dart';
import 'package:app/e2e/e2e_app_services.dart';
import 'package:app/e2e/manual_clock.dart';
import 'package:app/models/product.dart';
import 'package:app/models/user_profile.dart';
import 'package:app/screens/home_screen.dart';
import 'package:app/screens/scan_history_screen.dart';
import 'package:app/services/scan_history_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/test_fixtures.dart';

/// Issue #430: time-dependent UI follows the injected [AppServices] clock.
Widget scoped(DateTime now, Widget child) => AppServicesScope(
  services: E2EAppServices(clock: ManualClock(now)),
  child: MaterialApp(home: Scaffold(body: child)),
);

Widget home() => HomeScreen(
  userProfile: TestFixtures.sampleProfile,
  allergens: TestFixtures.sampleAllergens,
  onProfileUpdated: (_) {},
  onScanTap: () {},
  currentNavIndex: 0,
  onNavIndexChanged: (_) {},
);

void main() {
  testWidgets('home greeting follows the injected clock (morning)',
      (tester) async {
    await tester.pumpWidget(scoped(DateTime.utc(2026, 1, 15, 8), home()));
    expect(find.text('בוקר טוב!'), findsOneWidget);
  });

  testWidgets('home greeting follows the injected clock (evening)',
      (tester) async {
    await tester.pumpWidget(scoped(DateTime.utc(2026, 1, 15, 20), home()));
    expect(find.text('ערב טוב!'), findsOneWidget);
  });

  testWidgets('home greeting follows the injected clock (02:00 is evening)',
      (tester) async {
    await tester.pumpWidget(scoped(DateTime.utc(2026, 1, 15, 2), home()));
    expect(find.text('ערב טוב!'), findsOneWidget);
  });

  testWidgets('scan history relative time follows the injected clock',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    await ScanHistoryService.record(
      const Product(id: 'p1', nameHe: 'מוצר בדיקה'),
      const UserProfile(),
      now: DateTime.utc(2026, 1, 15, 9),
    );
    await tester.pumpWidget(
      scoped(DateTime.utc(2026, 1, 15, 11), const ScanHistoryScreen(userProfile: UserProfile())),
    );
    await tester.pumpAndSettle();
    expect(find.text('לפני שעתיים'), findsOneWidget);
  });
}
