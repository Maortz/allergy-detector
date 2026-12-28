import 'package:app/core/app_keys.dart';
import 'package:app/models/allergen.dart';
import 'package:app/models/product.dart';
import 'package:app/screens/add_product_screen.dart';
import 'package:app/services/product_service.dart';
import 'package:app/utils/gtin.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Issue #679: the step-1 barcode must be a valid, non-in-store product
/// barcode; QR codes and mistyped numbers never reach the field.
class _FakeProductService extends ProductService {
  _FakeProductService({this.failure})
      : super(SupabaseClient(
          'http://localhost',
          'anon-key',
          authOptions: const AuthClientOptions(autoRefreshToken: false),
        ));

  final Object? failure;

  final List<String> lookups = [];
  int calls = 0;
  String? lastBarcode;

  @override
  Future<Product?> searchProduct(String barcode) async {
    lookups.add(barcode);
    return null;
  }

  @override
  Future<bool> isRemovedBarcode(String barcode) async => false;

  @override
  Future<Product> addProduct({
    required String nameHe,
    String? brandName,
    String? barcode,
    String? ingredients,
    bool isKosher = false,
    List<String> containAllergenIds = const [],
    List<String> mayContainAllergenIds = const [],
    String? imageUrl,
    String? labelPhotoPath,
    String? requestId,
    void Function()? onSaveSent,
  }) async {
    calls++;
    lastBarcode = barcode;
    if (failure != null) throw failure!;
    return const Product(id: 'new-id', nameHe: 'x');
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  final invalid = BarcodeProblem.invalid.message;
  final inStore = BarcodeProblem.inStore.message;
  final barcodeField = find.widgetWithText(TextFormField, 'מספר ברקוד (ידני)');

  Widget host(_FakeProductService service, {String? initialBarcode}) =>
      MaterialApp(
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
        ],
        home: AddProductWizard(
          allergens: const [
            Allergen(id: 'a0000000-0000-0000-0000-000000000001', nameHe: 'חלב'),
          ],
          brands: const ['תנובה'],
          productService: service,
          initialBarcode: initialBarcode,
          mobileScannerBuilder: (_, _) => const SizedBox.shrink(),
        ),
      );

  AddProductWizardState stateOf(WidgetTester tester) =>
      tester.state<AddProductWizardState>(find.byType(AddProductWizard));

  String fieldText(WidgetTester tester) =>
      tester.widget<TextFormField>(barcodeField).controller!.text;

  VoidCallback? continueButton(WidgetTester tester) => tester
      .widget<ElevatedButton>(find.widgetWithText(ElevatedButton, 'המשך'))
      .onPressed;

  Future<void> blur(WidgetTester tester) async {
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();
  }

  Future<void> fillNameAndBrand(WidgetTester tester) async {
    await tester.enterText(find.byType(TextFormField).at(1), 'מוצר בדיקה');
    await tester.pump();
    final dropdown = find.byType(DropdownButtonFormField<String>);
    await tester.ensureVisible(dropdown);
    await tester.pumpAndSettle();
    await tester.tap(dropdown);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('תנובה').last);
    await tester.pumpAndSettle();
  }

  Future<void> scan(WidgetTester tester, String value) async {
    stateOf(tester).handleBarcodeScan(
      BarcodeCapture(barcodes: [Barcode(rawValue: value)]),
    );
    await tester.pump();
  }

  // Step 1 → the summary (#687) with the label comparison confirmed.
  Future<void> continueToSummary(WidgetTester tester) async {
    for (var i = 0; i < 4; i++) {
      final next = find.widgetWithText(ElevatedButton, 'המשך');
      await tester.ensureVisible(next);
      await tester.pumpAndSettle();
      await tester.tap(next);
      await tester.pumpAndSettle();
    }
    final confirm =
        find.byKey(const ValueKey<String>(AppKeys.wizardConfirmLabel));
    await tester.ensureVisible(confirm);
    await tester.pumpAndSettle();
    await tester.tap(confirm);
    await tester.pumpAndSettle();
  }

  Future<void> tapSubmit(WidgetTester tester) async {
    final submit = find.widgetWithText(ElevatedButton, 'סיום ושליחה');
    await tester.ensureVisible(submit);
    await tester.tap(submit);
  }

  testWidgets(
      'a scanned QR code, mistyped number or short number never reaches the '
      'field (#679 repro)', (tester) async {
    final service = _FakeProductService();
    await tester.pumpWidget(host(service));

    for (final value in const [
      'https://example.com/promo?id=1',
      '7290000066319',
      '123',
    ]) {
      await scan(tester, value);
      expect(fieldText(tester), '', reason: value);
    }
    expect(service.lookups, isEmpty);
  });

  testWidgets('a scanned UPC-A is shown in its 13-digit form', (tester) async {
    final service = _FakeProductService();
    await tester.pumpWidget(host(service));

    await scan(tester, '042100005264');

    expect(find.text('0042100005264'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 600));
  });

  testWidgets(
      'a typed invalid number shows the error once the field loses focus and '
      'blocks Continue', (tester) async {
    await tester.pumpWidget(host(_FakeProductService()));
    await fillNameAndBrand(tester);

    await tester.enterText(barcodeField, '7290000066319');
    await tester.pump();
    expect(find.text(invalid), findsNothing);
    expect(continueButton(tester), isNull);

    await blur(tester);
    expect(find.text(invalid), findsOneWidget);
    expect(continueButton(tester), isNull);
  });

  testWidgets('no error while the field still has focus', (tester) async {
    await tester.pumpWidget(host(_FakeProductService()));

    await tester.enterText(barcodeField, '729');
    await tester.pump();

    expect(find.text(invalid), findsNothing);
  });

  testWidgets('correcting the number clears the error and enables Continue',
      (tester) async {
    await tester.pumpWidget(host(_FakeProductService()));
    await fillNameAndBrand(tester);
    await tester.enterText(barcodeField, '7290000066319');
    await tester.pump();
    await blur(tester);
    expect(find.text(invalid), findsOneWidget);

    await tester.enterText(barcodeField, '7290000066318');
    await tester.pump();
    await blur(tester);

    expect(find.text(invalid), findsNothing);
    expect(continueButton(tester), isNotNull);
    await tester.pump(const Duration(milliseconds: 600));
  });

  testWidgets('an empty barcode stays allowed', (tester) async {
    await tester.pumpWidget(host(_FakeProductService()));
    await fillNameAndBrand(tester);

    expect(continueButton(tester), isNotNull);
    expect(find.text(invalid), findsNothing);
  });

  testWidgets('a scanned in-store code is refused with its explanation',
      (tester) async {
    await tester.pumpWidget(host(_FakeProductService()));
    await fillNameAndBrand(tester);

    await scan(tester, '2900000123458');

    expect(find.text(inStore), findsOneWidget);
    expect(continueButton(tester), isNull);
  });

  testWidgets('a pre-filled invalid barcode shows the error at once',
      (tester) async {
    await tester.pumpWidget(
      host(_FakeProductService(), initialBarcode: '7290000066319'),
    );

    expect(find.text(invalid), findsOneWidget);
  });

  testWidgets('submit sends the canonical barcode', (tester) async {
    final service = _FakeProductService();
    await tester.pumpWidget(host(service));
    await fillNameAndBrand(tester);
    await tester.enterText(barcodeField, '042100005264');
    await tester.pump(const Duration(milliseconds: 600));

    await continueToSummary(tester);
    await tapSubmit(tester);
    await tester.pumpAndSettle();

    expect(service.lastBarcode, '0042100005264');
  });

  testWidgets('submit without a barcode sends null', (tester) async {
    final service = _FakeProductService();
    await tester.pumpWidget(host(service));
    await fillNameAndBrand(tester);

    await continueToSummary(tester);
    await tapSubmit(tester);
    await tester.pumpAndSettle();

    expect(service.calls, 1);
    expect(service.lastBarcode, isNull);
  });

  for (final problem in BarcodeProblem.values) {
    testWidgets(
        'the server refusing the barcode shows the Hebrew error '
        '(${problem.serverCode})', (tester) async {
      final service = _FakeProductService(
        failure: PostgrestException(message: 'x', code: problem.serverCode),
      );
      await tester.pumpWidget(host(service));
      await fillNameAndBrand(tester);
      await tester.enterText(barcodeField, '7290000066318');
      await tester.pump(const Duration(milliseconds: 600));

      await continueToSummary(tester);
      await tapSubmit(tester);
      await tester.pump();
      await tester.pump();

      expect(find.text(problem.message), findsOneWidget);
      expect(find.text(AddProductWizardState.summarySubtitle), findsOneWidget);
    });
  }
}
