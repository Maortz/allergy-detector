import 'package:app/core/app_services.dart';
import 'package:app/core/app_services_scope.dart';
import 'package:app/e2e/e2e_app_services.dart';
import 'package:app/e2e/manual_clock.dart';
import 'package:app/models/product.dart';
import 'package:app/screens/product_details.dart';
import 'package:app/screens/search_scan_screen.dart';
import 'package:app/services/product_service.dart';
import 'package:app/services/scan_history_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../helpers/test_fixtures.dart';

/// Issue #430: SearchScanScreen under an E2E [AppServicesScope].
///
/// `pumpAndSettle` is allowed here ONLY under an E2E scope (frozen laser).
/// The no-scope test below must never settle — the laser repeats forever.
class _FakeProductService extends ProductService {
  _FakeProductService({this.product})
      : super(SupabaseClient(
          'http://localhost',
          'anon-key',
          authOptions: const AuthClientOptions(autoRefreshToken: false),
        ));

  final Product? product;
  String? lastBarcode;

  @override
  Future<Product?> searchProduct(String barcode) async {
    lastBarcode = barcode;
    return product;
  }

  @override
  Future<bool> isRemovedBarcode(String barcode) async => false;
}

Widget host(AppServices? s, {ProductService? ps}) {
  final app = MaterialApp(
    home: Scaffold(
      body: SearchScanScreen(
        userProfile: TestFixtures.sampleProfile,
        allergens: TestFixtures.sampleAllergens,
        currentNavIndex: 1,
        onNavIndexChanged: (_) {},
        productService: ps,
        mobileScannerBuilder: (_, _) => const SizedBox.shrink(),
      ),
    ),
  );
  return s == null ? app : AppServicesScope(services: s, child: app);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('reaches an idle frame in E2E mode', (tester) async {
    await tester.pumpWidget(host(E2EAppServices()));
    await tester.pumpAndSettle();
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('does not start the camera in E2E mode', (tester) async {
    await tester.pumpWidget(host(E2EAppServices()));
    // The dark placeholder is drawn only when no scanner controller exists.
    expect(
      find.byKey(SearchScanScreen.viewfinderPlaceholderKey),
      findsOneWidget,
    );
  });

  testWidgets('without a scope the laser still animates (widget tests unchanged)',
      (tester) async {
    await tester.pumpWidget(host(null));
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isTrue);
  });

  testWidgets(
      'injected barcode follows the camera-scan path with the injected clock',
      (tester) async {
    final s = E2EAppServices(clock: ManualClock(DateTime.utc(2026, 1, 16, 9)));
    final ps = _FakeProductService(
      product: const Product(
        id: 'prod-e2e',
        nameHe: 'מוצר בדיקה',
        barcode: '7290000000015',
      ),
    );
    await tester.pumpWidget(host(s, ps: ps));

    s.barcodeInjector.inject('7290000000015');
    await tester.pumpAndSettle();

    expect(ps.lastBarcode, '7290000000015');
    expect(find.byType(ProductDetailsScreen), findsOneWidget);
    final history = await ScanHistoryService.recentScans();
    expect(history.single.productId, 'prod-e2e');
    expect(history.single.scannedAt, DateTime.utc(2026, 1, 16, 9));
  });

  testWidgets('safety tip is chosen from the injected clock', (tester) async {
    // Day 16 % 3 == 1 → the second tip.
    final s = E2EAppServices(clock: ManualClock(DateTime.utc(2026, 1, 16, 9)));
    await tester.pumpWidget(host(s));
    expect(find.text('בדוק את רשימת המרכיבים בזהירות'), findsOneWidget);
  });

  testWidgets('detaches its injection handler on dispose', (tester) async {
    final s = E2EAppServices();
    await tester.pumpWidget(host(s));
    await tester.pumpWidget(const SizedBox());
    expect(s.barcodeInjector.hasListener, isFalse);
    expect(() => s.barcodeInjector.inject('1'), throwsStateError);
  });
}
