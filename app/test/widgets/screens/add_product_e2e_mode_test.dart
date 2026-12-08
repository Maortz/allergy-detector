import 'package:app/core/app_services_scope.dart';
import 'package:app/e2e/e2e_app_services.dart';
import 'package:app/screens/add_product_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../helpers/test_fixtures.dart';

/// Issue #430: the Add-Product wizard under an E2E [AppServicesScope].
Widget host(E2EAppServices s) => AppServicesScope(
  services: s,
  child: MaterialApp(
    localizationsDelegates: const [
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
    ],
    home: AddProductWizard(
      allergens: TestFixtures.sampleAllergens,
      brands: const ['תנובה'],
    ),
  ),
);

void main() {
  testWidgets('no MobileScanner is mounted in E2E mode', (tester) async {
    await tester.pumpWidget(host(E2EAppServices()));
    expect(find.byType(MobileScanner), findsNothing);
  });

  testWidgets('injected barcode pre-fills the barcode field', (tester) async {
    final s = E2EAppServices();
    await tester.pumpWidget(host(s));
    s.barcodeInjector.inject('7290000000002');
    await tester.pump();
    expect(find.text('7290000000002'), findsOneWidget);
  });

  testWidgets('wizard pushed above an earlier listener receives the barcode '
      '(LIFO)', (tester) async {
    final s = E2EAppServices();
    final earlier = <String>[];
    final detach = s.barcodeInjector.attach(earlier.add);

    await tester.pumpWidget(host(s));
    s.barcodeInjector.inject('7290000000003');
    await tester.pump();
    expect(earlier, isEmpty);
    expect(find.text('7290000000003'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    s.barcodeInjector.inject('7290000000004');
    expect(earlier, ['7290000000004']);
    detach();
  });
}
