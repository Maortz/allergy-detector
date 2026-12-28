import 'dart:async';

import 'package:app/models/allergen.dart';
import 'package:app/models/product.dart';
import 'package:app/screens/add_product_screen.dart';
import 'package:app/screens/feedback_screen.dart';
import 'package:app/screens/product_details.dart';
import 'package:app/services/duplicate_barcode_checker.dart';
import 'package:app/services/feedback_service.dart';
import 'package:app/services/product_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../helpers/recording_feedback_service.dart';

/// Step-1 duplicate-barcode redirect (spec add-product-step-1-barcode.md
/// §5 / §7.5, #507).
class _FakeProductService extends ProductService {
  _FakeProductService({this.products = const {}})
      : super(SupabaseClient(
          'http://localhost',
          'anon-key',
          authOptions: const AuthClientOptions(autoRefreshToken: false),
        ));

  final Map<String, Product> products;
  bool fail = false;
  final List<String> lookups = [];
  final Map<String, Completer<Product?>> gates = {};

  @override
  Future<Product?> searchProduct(String barcode) async {
    lookups.add(barcode);
    final gate = gates[barcode];
    if (gate != null) return gate.future;
    if (fail) throw Exception('offline');
    return products[barcode];
  }

  @override
  Future<bool> isRemovedBarcode(String barcode) async => false;
}

class _ReplaceCounter extends NavigatorObserver {
  int replaces = 0;

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) =>
      replaces++;
}

const _known = '9520428000037';
const _unknown = '9520428999997';
const _other = '96385074';
const _knownProduct =
    Product(id: 'p-known', nameHe: 'חטיף תירס בוטנים', barcode: _known);
const _otherProduct = Product(id: 'p-other', nameHe: 'במבה', barcode: _other);

const _catalog = [
  Allergen(id: 'a0000000-0000-0000-0000-000000000001', nameHe: 'חלב'),
];
const _brands = ['תנובה'];

const _toastCopy = 'המוצר כבר קיים במאגר. הנה הפרטים שלו.';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  _FakeProductService newService() => _FakeProductService(
        products: const {_known: _knownProduct, _other: _otherProduct},
      );

  Widget host(
    ProductService service, {
    List<NavigatorObserver> observers = const <NavigatorObserver>[],
    FeedbackService? feedbackService,
  }) =>
      MaterialApp(
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
        ],
        navigatorObservers: observers,
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => AddProductWizard(
                      allergens: _catalog,
                      brands: _brands,
                      productService: service,
                      feedbackService: feedbackService,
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

  final barcodeField = find.widgetWithText(TextFormField, 'מספר ברקוד (ידני)');

  // ProductDetailsScreen has its own "דווח על טעות" button, so scope the
  // toast action to the SnackBar.
  Finder toastAction() => find.descendant(
        of: find.byType(SnackBar),
        matching: find.text('דווח על טעות'),
      );

  AddProductWizardState wizardState(WidgetTester tester) =>
      tester.state<AddProductWizardState>(find.byType(AddProductWizard));

  BarcodeCapture capture(String code) =>
      BarcodeCapture(barcodes: [Barcode(rawValue: code)]);

  Future<void> typeKnownAndRedirect(WidgetTester tester) async {
    await tester.enterText(barcodeField, _known);
    await tester.pump(DuplicateBarcodeChecker.defaultDebounce);
    await tester.pumpAndSettle();
  }

  testWidgets(
      'typing a known barcode replaces the wizard with its details and the '
      '§7.5 toast', (tester) async {
    final service = newService();
    await tester.pumpWidget(host(service));
    await openWizard(tester);

    await typeKnownAndRedirect(tester);

    expect(find.byType(ProductDetailsScreen), findsOneWidget);
    expect(find.byType(AddProductWizard), findsNothing);
    expect(find.text(_toastCopy), findsOneWidget);
    expect(toastAction(), findsOneWidget);
    expect(find.text('חטיף תירס בוטנים'), findsWidgets);
    expect(service.lookups, [_known]);

    // The wizard was replaced, not covered: popping the details returns to
    // the launcher.
    Navigator.of(tester.element(find.byType(ProductDetailsScreen))).pop();
    await tester.pumpAndSettle();
    expect(find.text('פתח אשף'), findsOneWidget);
    expect(find.byType(AddProductWizard), findsNothing);
  });

  testWidgets('the toast action opens the report form for that product',
      (tester) async {
    final service = newService();
    await tester.pumpWidget(host(service));
    await openWizard(tester);
    await typeKnownAndRedirect(tester);

    await tester.tap(toastAction());
    await tester.pumpAndSettle();

    expect(find.byType(FeedbackScreen), findsOneWidget);
    expect(
      tester.widget<FeedbackScreen>(find.byType(FeedbackScreen)).productId,
      'p-known',
    );
  });

  // #509: the toast's report form stores the report, success only after a
  // stored row; a failed insert shows the error toast and keeps the form.
  group('toast action report (#509)', () {
    const submitLabel = 'שלח דיווח לבדיקה';
    const successHeadline = 'הדיווח נשלח בהצלחה!';
    const errorToast = 'שגיאה בשליחת המשוב. נסה שנית.';

    Future<void> openToastReport(
      WidgetTester tester,
      RecordingFeedbackService feedback,
    ) async {
      await tester.pumpWidget(
        host(newService(), feedbackService: feedback),
      );
      await openWizard(tester);
      await typeKnownAndRedirect(tester);
      await tester.tap(toastAction());
      await tester.pumpAndSettle();
      expect(find.byType(FeedbackScreen), findsOneWidget);
      // The info toast can cover the submit button; dismiss it first.
      ScaffoldMessenger.of(tester.element(find.byType(FeedbackScreen)))
          .hideCurrentSnackBar();
      await tester.pumpAndSettle();
    }

    Future<void> tapSubmit(WidgetTester tester) async {
      await tester.ensureVisible(find.text(submitLabel));
      await tester.tap(find.text(submitLabel));
      await tester.pump();
    }

    testWidgets('submit stores one report for the existing product',
        (tester) async {
      final feedback = RecordingFeedbackService();
      await openToastReport(tester, feedback);

      await tester.tap(find.text('תמונה לא תואמת'));
      await tester.pump();
      await tester.enterText(
        find.descendant(
          of: find.byType(FeedbackScreen),
          matching: find.byType(TextField),
        ),
        'תמונה של מוצר אחר',
      );
      await tapSubmit(tester);
      await tester.pumpAndSettle();

      expect(feedback.calls.single, (
        productId: 'p-known',
        type: 'image_mismatch',
        message: 'תמונה של מוצר אחר',
      ));
      expect(find.text(successHeadline), findsOneWidget);
      expect(find.byType(FeedbackScreen), findsNothing);
    });

    testWidgets('a failed insert shows the error toast and keeps the form',
        (tester) async {
      final feedback = RecordingFeedbackService()..error = Exception('offline');
      await openToastReport(tester, feedback);

      await tapSubmit(tester);
      await tester.pump(const Duration(milliseconds: 100));

      expect(feedback.calls, hasLength(1));
      expect(find.text(errorToast), findsOneWidget);
      expect(find.byType(FeedbackScreen), findsOneWidget);
      expect(find.text(successHeadline), findsNothing);
    });
  });

  testWidgets('a scanned known barcode redirects without waiting for the '
      'debounce', (tester) async {
    final service = newService();
    await tester.pumpWidget(host(service));
    await openWizard(tester);

    wizardState(tester).handleBarcodeScan(capture(_known));
    await tester.pump();
    expect(service.lookups, [_known]);

    await tester.pumpAndSettle();
    expect(find.byType(ProductDetailsScreen), findsOneWidget);
  });

  testWidgets('partial barcodes and fast typing issue a single lookup',
      (tester) async {
    final service = newService();
    await tester.pumpWidget(host(service));
    await openWizard(tester);

    await tester.enterText(barcodeField, '9520428');
    await tester.pump(const Duration(seconds: 1));
    expect(service.lookups, isEmpty);

    await tester.enterText(barcodeField, '952042800003');
    await tester.pump(const Duration(milliseconds: 100));
    await tester.enterText(barcodeField, _known);
    await tester.pump(const Duration(milliseconds: 100));
    expect(service.lookups, isEmpty);

    await tester.pump(DuplicateBarcodeChecker.defaultDebounce);
    expect(service.lookups, [_known]);
    await tester.pumpAndSettle();
  });

  testWidgets('an unknown barcode keeps the wizard on step 1', (tester) async {
    final service = newService();
    await tester.pumpWidget(host(service));
    await openWizard(tester);

    await tester.enterText(barcodeField, _unknown);
    await tester.pump(DuplicateBarcodeChecker.defaultDebounce);
    await tester.pumpAndSettle();

    expect(find.byType(AddProductWizard), findsOneWidget);
    expect(find.text('שלב 1 מתוך 4'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    expect(find.text(_unknown), findsOneWidget);
  });

  testWidgets('a failed lookup is silent and stays on step 1', (tester) async {
    final service = newService()..fail = true;
    await tester.pumpWidget(host(service));
    await openWizard(tester);

    await tester.enterText(barcodeField, _known);
    await tester.pump(DuplicateBarcodeChecker.defaultDebounce);
    await tester.pumpAndSettle();

    expect(find.byType(AddProductWizard), findsOneWidget);
    expect(find.text('שלב 1 מתוך 4'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
    expect(find.byType(ProductDetailsScreen), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a stale response for an edited barcode does not redirect',
      (tester) async {
    final service = newService();
    service.gates[_known] = Completer<Product?>();
    await tester.pumpWidget(host(service));
    await openWizard(tester);

    await tester.enterText(barcodeField, _known);
    await tester.pump(DuplicateBarcodeChecker.defaultDebounce);
    // The lookup for _known is now in flight; the user edits the barcode.
    await tester.enterText(barcodeField, _unknown);
    service.gates[_known]!.complete(_knownProduct);
    await tester.pump(DuplicateBarcodeChecker.defaultDebounce);
    await tester.pumpAndSettle();

    expect(find.byType(AddProductWizard), findsOneWidget);
    expect(find.text('שלב 1 מתוך 4'), findsOneWidget);
    expect(find.byType(ProductDetailsScreen), findsNothing);
  });

  testWidgets('a lookup that resolves after leaving step 1 does not redirect',
      (tester) async {
    final service = newService();
    service.gates[_known] = Completer<Product?>();
    await tester.pumpWidget(host(service));
    await openWizard(tester);

    await tester.enterText(barcodeField, _known);
    await tester.pump(DuplicateBarcodeChecker.defaultDebounce);
    wizardState(tester).goToStepForTest(2);
    await tester.pump();
    service.gates[_known]!.complete(_knownProduct);
    await tester.pumpAndSettle();

    expect(find.text('שלב 2 מתוך 4'), findsOneWidget);
    expect(find.byType(ProductDetailsScreen), findsNothing);
  });

  Future<void> holdLookupAndOpenExitDialog(
    WidgetTester tester,
    _FakeProductService service,
  ) async {
    service.gates[_known] = Completer<Product?>();
    await tester.enterText(barcodeField, _known);
    await tester.pump(DuplicateBarcodeChecker.defaultDebounce);
    expect(service.lookups, [_known]);
    await tester.tap(find.byTooltip(AddProductWizardState.wizardCloseTooltip));
    await tester.pumpAndSettle();
    expect(find.text('לצאת מהוספת מוצר?'), findsOneWidget);
    // The lookup resolves while the D-1 exit dialog covers the wizard.
    service.gates[_known]!.complete(_knownProduct);
    await tester.pumpAndSettle();
  }

  testWidgets(
      'a match while the exit dialog is open does not replace the dialog; '
      'it redirects once the user keeps editing', (tester) async {
    final service = newService();
    final counter = _ReplaceCounter();
    await tester.pumpWidget(host(service, observers: [counter]));
    await openWizard(tester);

    await holdLookupAndOpenExitDialog(tester, service);

    // The dialog is still up over the wizard; nothing was replaced.
    expect(find.text('לצאת מהוספת מוצר?'), findsOneWidget);
    expect(find.byType(AddProductWizard), findsOneWidget);
    expect(find.byType(ProductDetailsScreen), findsNothing);
    expect(counter.replaces, 0);

    await tester.tap(find.text('המשך עריכה'));
    await tester.pumpAndSettle();

    expect(counter.replaces, 1);
    expect(find.byType(ProductDetailsScreen), findsOneWidget);
    expect(find.byType(AddProductWizard), findsNothing);
    expect(find.text(_toastCopy), findsOneWidget);

    // The wizard itself was replaced: back returns to the launcher.
    Navigator.of(tester.element(find.byType(ProductDetailsScreen))).pop();
    await tester.pumpAndSettle();
    expect(find.text('פתח אשף'), findsOneWidget);
    expect(find.byType(AddProductWizard), findsNothing);
  });

  testWidgets('a match while the exit dialog is open is dropped when the user '
      'exits', (tester) async {
    final service = newService();
    final counter = _ReplaceCounter();
    await tester.pumpWidget(host(service, observers: [counter]));
    await openWizard(tester);

    await holdLookupAndOpenExitDialog(tester, service);
    await tester.tap(find.text('צא'));
    await tester.pumpAndSettle();

    expect(counter.replaces, 0);
    expect(find.text('פתח אשף'), findsOneWidget);
    expect(find.byType(AddProductWizard), findsNothing);
    expect(find.byType(ProductDetailsScreen), findsNothing);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('a second match during the transition does not redirect twice',
      (tester) async {
    final service = newService();
    final counter = _ReplaceCounter();
    await tester.pumpWidget(host(service, observers: [counter]));
    await openWizard(tester);

    final state = wizardState(tester);
    state.handleBarcodeScan(capture(_known));
    // The redirect has fired and the transition has started; the wizard is
    // still mounted.
    await tester.pump();
    state.handleBarcodeScan(capture(_other));
    await tester.pumpAndSettle();

    expect(counter.replaces, 1);
    expect(find.text('חטיף תירס בוטנים'), findsWidgets);
    expect(find.text('במבה'), findsNothing);
  });
}
