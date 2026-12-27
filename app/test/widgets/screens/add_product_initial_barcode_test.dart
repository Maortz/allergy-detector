import 'package:app/models/allergen.dart';
import 'package:app/models/product.dart';
import 'package:app/screens/add_product_screen.dart';
import 'package:app/services/duplicate_barcode_checker.dart';
import 'package:app/services/product_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Wizard opened from the Scan tab's not-found sheet with the barcode filled
/// in (#643, search-scan.md §7.9).
class _FakeProductService extends ProductService {
  _FakeProductService()
      : super(SupabaseClient(
          'http://localhost',
          'anon-key',
          authOptions: const AuthClientOptions(autoRefreshToken: false),
        ));

  final List<String> lookups = [];

  @override
  Future<Product?> searchProduct(String barcode) async {
    lookups.add(barcode);
    return null;
  }

  @override
  Future<bool> isRemovedBarcode(String barcode) async => false;
}

const _barcode = '7290000000091';
const _catalog = [
  Allergen(id: 'a0000000-0000-0000-0000-000000000001', nameHe: 'חלב'),
];

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  final barcodeField = find.widgetWithText(TextFormField, 'מספר ברקוד (ידני)');
  final close = find.byTooltip(AddProductWizardState.wizardCloseTooltip);

  Widget host(ProductService service) => MaterialApp(
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
        ],
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => AddProductWizard(
                      allergens: _catalog,
                      brands: const ['תנובה'],
                      productService: service,
                      initialBarcode: _barcode,
                    ),
                  ),
                ),
                child: const Text('פתח אשף'),
              ),
            ),
          ),
        ),
      );

  Future<void> openWizard(WidgetTester tester) async {
    await tester.tap(find.text('פתח אשף'));
    await tester.pumpAndSettle();
  }

  testWidgets('the barcode from the scan is filled in', (tester) async {
    await tester.pumpWidget(host(_FakeProductService()));
    await openWizard(tester);

    expect(
      tester.widget<TextFormField>(barcodeField).controller!.text,
      _barcode,
    );
  });

  testWidgets('the pre-filled barcode is not looked up again', (tester) async {
    final service = _FakeProductService();
    await tester.pumpWidget(host(service));
    await openWizard(tester);

    await tester.pump(DuplicateBarcodeChecker.defaultDebounce);
    await tester.pumpAndSettle();

    expect(service.lookups, isEmpty);
  });

  testWidgets('the untouched pre-filled barcode exits without the D-1 dialog',
      (tester) async {
    await tester.pumpWidget(host(_FakeProductService()));
    await openWizard(tester);

    await tester.tap(close);
    await tester.pumpAndSettle();

    expect(find.text('לצאת מהוספת מוצר?'), findsNothing);
    expect(find.byType(AddProductWizard), findsNothing);
    expect(find.text('פתח אשף'), findsOneWidget);
  });

  testWidgets('an edited barcode still asks before leaving', (tester) async {
    await tester.pumpWidget(host(_FakeProductService()));
    await openWizard(tester);

    await tester.enterText(barcodeField, '7290000000107');
    await tester.pump();
    await tester.tap(close);
    await tester.pumpAndSettle();

    expect(find.text('לצאת מהוספת מוצר?'), findsOneWidget);
  });
}
