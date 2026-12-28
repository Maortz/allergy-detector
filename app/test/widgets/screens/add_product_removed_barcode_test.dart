import 'package:app/core/app_keys.dart';
import 'package:app/models/allergen.dart';
import 'package:app/models/product.dart';
import 'package:app/screens/add_product_screen.dart';
import 'package:app/services/duplicate_barcode_checker.dart';
import 'package:app/services/product_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Issue #713: a barcode held by a removed product cannot be added again.
class _FakeProductService extends ProductService {
  _FakeProductService()
      : super(SupabaseClient(
          'http://localhost',
          'anon-key',
          authOptions: const AuthClientOptions(autoRefreshToken: false),
        ));

  final Set<String> removed = {_removed};
  int addCalls = 0;

  @override
  Future<Product?> searchProduct(String barcode) async => null;

  @override
  Future<bool> isRemovedBarcode(String barcode) async =>
      removed.contains(barcode);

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
    addCalls++;
    return const Product(id: 'new-id', nameHe: 'x');
  }
}

const _removed = '7290000066325';
const _unknown = '7290000066318';
const _message = AddProductWizardState.removedBarcodeError;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  final barcodeField = find.widgetWithText(TextFormField, 'מספר ברקוד (ידני)');

  Widget host(_FakeProductService service) => MaterialApp(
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
          mobileScannerBuilder: (_, _) => const SizedBox.shrink(),
        ),
      );

  AddProductWizardState stateOf(WidgetTester tester) =>
      tester.state<AddProductWizardState>(find.byType(AddProductWizard));

  VoidCallback? continueButton(WidgetTester tester) => tester
      .widget<ElevatedButton>(find.widgetWithText(ElevatedButton, 'המשך'))
      .onPressed;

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

  Future<void> typeRemoved(WidgetTester tester) async {
    await tester.enterText(barcodeField, _removed);
    await tester.pump(DuplicateBarcodeChecker.defaultDebounce);
    await tester.pump();
  }

  testWidgets(
      'a typed removed barcode shows the message at once and blocks Continue '
      '(#713)', (tester) async {
    await tester.pumpWidget(host(_FakeProductService()));
    await fillNameAndBrand(tester);

    await typeRemoved(tester);

    // The field still has focus: no blur is needed for this server answer.
    expect(
      tester.widget<EditableText>(
        find.descendant(of: barcodeField, matching: find.byType(EditableText)),
      ).focusNode.hasFocus,
      isTrue,
    );
    expect(find.text(_message), findsOneWidget);
    expect(continueButton(tester), isNull);
    expect(find.text('שלב 1 מתוך 4'), findsOneWidget);
  });

  testWidgets('a scanned removed barcode shows the message (#713)',
      (tester) async {
    await tester.pumpWidget(host(_FakeProductService()));
    await fillNameAndBrand(tester);

    await scan(tester, _removed);
    await tester.pump();

    expect(find.text(_message), findsOneWidget);
    expect(continueButton(tester), isNull);
  });

  testWidgets(
      'editing the barcode clears the message and enables Continue (#713)',
      (tester) async {
    await tester.pumpWidget(host(_FakeProductService()));
    await fillNameAndBrand(tester);
    await typeRemoved(tester);
    expect(find.text(_message), findsOneWidget);

    await tester.enterText(barcodeField, _unknown);
    await tester.pump();
    expect(find.text(_message), findsNothing);

    await tester.pump(DuplicateBarcodeChecker.defaultDebounce);
    await tester.pump();
    expect(continueButton(tester), isNotNull);
    expect(find.text(_message), findsNothing);
  });

  testWidgets('an unknown barcode that was not removed shows no message (#713)',
      (tester) async {
    await tester.pumpWidget(host(_FakeProductService()));
    await fillNameAndBrand(tester);

    await tester.enterText(barcodeField, _unknown);
    await tester.pump(DuplicateBarcodeChecker.defaultDebounce);
    await tester.pump();

    expect(find.text(_message), findsNothing);
    expect(continueButton(tester), isNotNull);
  });

  testWidgets('a removed barcode blocks the submit with the message (#713)',
      (tester) async {
    final service = _FakeProductService();
    await tester.pumpWidget(host(service));
    await fillNameAndBrand(tester);
    await typeRemoved(tester);
    expect(find.text(_message), findsOneWidget);

    // The submit lives on the summary and needs the label confirmation (#687).
    stateOf(tester).goToStepForTest(AddProductWizardState.summaryStep);
    await tester.pump();
    final confirm =
        find.byKey(const ValueKey<String>(AppKeys.wizardConfirmLabel));
    await tester.ensureVisible(confirm);
    await tester.tap(confirm);
    await tester.pump();
    final submit = find.widgetWithText(ElevatedButton, 'סיום ושליחה');
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pump();

    expect(service.addCalls, 0);
    expect(find.text(_message), findsOneWidget);
    expect(find.text(AddProductWizardState.summarySubtitle), findsOneWidget);
  });
}
