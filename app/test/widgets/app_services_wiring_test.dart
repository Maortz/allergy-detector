import 'package:app/core/app_services.dart';
import 'package:app/core/app_services_scope.dart';
import 'package:app/e2e/e2e_app_services.dart';
import 'package:app/main.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  // pumpWidget only: AppShell shows a spinner while it loads, and its Supabase
  // access sits inside a try that fails closed.
  testWidgets('MyApp exposes injected services to the tree', (tester) async {
    final s = E2EAppServices();
    await tester.pumpWidget(MyApp(services: s));
    expect(
      identical(AppServicesScope.of(tester.element(find.byType(AppShell))), s),
      isTrue,
    );
  });

  testWidgets('const MyApp() selects production services when the flag is off',
      (tester) async {
    await tester.pumpWidget(const MyApp());
    expect(
      AppServicesScope.of(tester.element(find.byType(AppShell))),
      isA<ProductionAppServices>(),
    );
  });
}
