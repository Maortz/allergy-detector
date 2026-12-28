import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:app/models/allergen.dart';
import 'package:app/services/product_photo_uploads.dart';
import 'package:app/services/scanner_service.dart';
import 'package:app/theme/app_colors.dart';
import 'package:app/theme/app_theme.dart';
import 'package:app/widgets/photo_upload_card.dart';
import 'package:app/screens/add_product_screen.dart';

// No-op [MobileScanner] replacement for tests: renders an empty box and never
// starts camera hardware. Mirrors the seam in search_scan_screen_test.dart;
// tests drive the denial path via `state.onScannerError(...)` directly.
Widget _noOpMobileScannerBuilder(
  MobileScannerController controller,
  Widget Function(BuildContext, MobileScannerException) errorBuilder,
) =>
    const SizedBox.shrink();

// Test double that reports a scripted permanent-denial status and records
// whether the settings deep-link was invoked, so the denied-recovery CTA can
// be exercised without a real OS permission backend. Mirrors the fake in
// search_scan_screen_test.dart.
class _FakeScannerService extends ScannerService {
  _FakeScannerService({required this.permanentlyDenied});

  final bool permanentlyDenied;
  bool openSettingsCalled = false;

  // No-op: tests never need a real MobileScannerController. Without this the
  // base ScannerService.initialize() runs in AddProductWizardState.initState
  // and hits real camera platform channels in the test VM (mirrors the seam in
  // search_scan_screen_test.dart).
  @override
  Future<void> initialize() async {}

  @override
  Future<bool> isCameraPermissionPermanentlyDenied() async => permanentlyDenied;

  @override
  Future<bool> openSettings() async {
    openSettingsCalled = true;
    return true;
  }
}

void main() {
  testWidgets('Step 1 renders: live scanner card, manual barcode, product name, brand dropdown', (tester) async {
    final allergens = [
      const Allergen(id: 'milk', nameHe: 'חלב'),
    ];

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
        ],
        home: AddProductWizard(
          allergens: allergens,
          mobileScannerBuilder: _noOpMobileScannerBuilder,
        ),
      ),
    );

    expect(find.text('הוספת מוצר חדש'), findsOneWidget);
    // On a native test host the live scanner viewport renders (issue #265):
    // the camera-unavailable placeholder is the fallback, not the default.
    expect(find.text('סריקת ברקוד'), findsOneWidget);
    expect(find.text('המצלמה לא זמינה'), findsNothing);
    expect(find.text('מספר ברקוד (ידני)'), findsOneWidget);
    expect(find.text('שם המוצר'), findsOneWidget);
    expect(find.text('מותג / יצרן'), findsOneWidget);
  });

  // Issue #332: when the camera is unavailable (web / controller not ready) the
  // placeholder must stay height-capped so a 16:9 box stretched to full
  // container width on wide layouts can't balloon to ~675px tall.
  testWidgets('Step 1 camera-unavailable placeholder is height-capped',
      (tester) async {
    // The fake's no-op initialize leaves the controller null, so the scanner
    // card falls back to the unavailable placeholder.
    final fake = _FakeScannerService(permanentlyDenied: false);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: _l10n,
        home: AddProductWizard(
          allergens: const <Allergen>[],
          scannerService: fake,
        ),
      ),
    );

    expect(find.text('המצלמה לא זמינה'), findsOneWidget);

    // The placeholder is wrapped in a ConstrainedBox capping its height at 200.
    final constrainedBoxes = tester.widgetList<ConstrainedBox>(
      find.ancestor(
        of: find.text('המצלמה לא זמינה'),
        matching: find.byType(ConstrainedBox),
      ),
    );
    expect(
      constrainedBoxes.any((c) => c.constraints.maxHeight == 200),
      isTrue,
      reason: 'placeholder should be wrapped in a maxHeight:200 ConstrainedBox',
    );

    // And it actually renders no taller than the cap.
    expect(
      tester.getSize(find.text('המצלמה לא זמינה')).height,
      lessThanOrEqualTo(200),
    );
  });

  // Issue #265: a denied camera degrades the live viewport to a recovery card
  // (recoverable denial → "נסה שוב") while the manual barcode field stays usable.
  testWidgets('Step 1 camera-denied shows recovery card, manual entry stays',
      (tester) async {
    final fake = _FakeScannerService(permanentlyDenied: false);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
        ],
        home: AddProductWizard(
          allergens: const <Allergen>[],
          scannerService: fake,
          mobileScannerBuilder: _noOpMobileScannerBuilder,
        ),
      ),
    );

    expect(find.text('סריקת ברקוד'), findsOneWidget);
    expect(find.text('גישה למצלמה נדחתה'), findsNothing);

    final state = tester.state<AddProductWizardState>(
      find.byType(AddProductWizard),
    );
    state.onScannerError(
      const MobileScannerException(
        errorCode: MobileScannerErrorCode.permissionDenied,
      ),
    );
    // Pumps: deferred setState (denied card) + async permanent-denial resolution.
    await tester.pump();
    await tester.pump();
    await tester.pump();

    // Recoverable denial → retry CTA, NOT the settings deep-link.
    expect(find.text('גישה למצלמה נדחתה'), findsOneWidget);
    expect(find.text('נסה שוב'), findsOneWidget);
    expect(find.text('פתח הגדרות'), findsNothing);
    // Manual barcode entry remains functional.
    expect(find.text('מספר ברקוד (ידני)'), findsOneWidget);
  });

  // Issue #265 AC#3: a *permanent* denial swaps the retry CTA for an "open
  // settings" deep-link, since a re-prompt would be a silent no-op.
  testWidgets('Step 1 permanent denial swaps retry CTA for an "open settings" deep-link',
      (tester) async {
    final fake = _FakeScannerService(permanentlyDenied: true);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
        ],
        home: AddProductWizard(
          allergens: const <Allergen>[],
          scannerService: fake,
          mobileScannerBuilder: _noOpMobileScannerBuilder,
        ),
      ),
    );

    final state = tester.state<AddProductWizardState>(
      find.byType(AddProductWizard),
    );
    state.onScannerError(
      const MobileScannerException(
        errorCode: MobileScannerErrorCode.permissionDenied,
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.pump();

    expect(find.text('פתח הגדרות'), findsOneWidget);
    expect(find.text('נסה שוב'), findsNothing);

    await tester.tap(find.text('פתח הגדרות'));
    await tester.pump();

    expect(fake.openSettingsCalled, isTrue);
    // Deep-linking out does not dismiss the denied card.
    expect(find.text('גישה למצלמה נדחתה'), findsOneWidget);
  });

  // Issue #328: back walks back one wizard step instead of tearing down the
  // whole route, and preserves data already entered. Since #473 the app bar
  // has no back arrow (the ✕ exits), so this is the system back gesture.
  testWidgets('system back returns to the previous step, not step 1',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: _l10n,
        home: const AddProductWizard(
          allergens: _catalog,
          brands: _brands,
          mobileScannerBuilder: _noOpMobileScannerBuilder,
        ),
      ),
    );

    final state = tester.state<AddProductWizardState>(
      find.byType(AddProductWizard),
    );
    state.goToStepForTest(3);
    await tester.pumpAndSettle();
    expect(find.text('מהם האלרגנים במוצר?'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    // Back lands on step 2 (the photo cards), NOT step 1.
    expect(find.byType(PhotoUploadCard), findsNWidgets(2));
    expect(find.text('מהם האלרגנים במוצר?'), findsNothing);
  });

  testWidgets('system back preserves data entered on step 1', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: _l10n,
        home: const AddProductWizard(
          allergens: <Allergen>[],
          brands: _brands,
          mobileScannerBuilder: _noOpMobileScannerBuilder,
        ),
      ),
    );

    await _completeStep1(tester); // fills name "מוצר בדיקה", advances to step 2
    expect(find.byType(PhotoUploadCard), findsNWidgets(2));

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    // Back on step 1 with the entered product name still present.
    expect(find.byType(PhotoUploadCard), findsNothing);
    expect(find.text('מוצר בדיקה'), findsOneWidget);
  });

  // AC#3: the app-bar ✕ exits the wizard (#473, formerly the back arrow on
  // step 1). A clean form exits with no prompt; a dirty form confirms first.
  testWidgets('✕ on a clean step 1 exits the wizard immediately',
      (tester) async {
    await _pushWizard(tester);
    expect(find.text('הוספת מוצר חדש'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();

    expect(find.text('הוספת מוצר חדש'), findsNothing);
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('✕ on a dirty step 1 confirms before exiting',
      (tester) async {
    await _pushWizard(tester, brands: _brands);

    await tester.enterText(find.byType(TextFormField).last, 'מוצר');
    await tester.pump();

    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();

    // Confirmation appears; "continue editing" keeps the wizard.
    expect(find.text('לצאת מהוספת מוצר?'), findsOneWidget);
    await tester.tap(find.text('המשך עריכה'));
    await tester.pumpAndSettle();
    expect(find.text('הוספת מוצר חדש'), findsOneWidget);

    // Back again and confirm → the wizard is popped.
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    await tester.tap(find.text('צא'));
    await tester.pumpAndSettle();
    expect(find.text('הוספת מוצר חדש'), findsNothing);
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('system-back with only a barcode entered confirms before exiting',
      (tester) async {
    await _pushWizard(tester);
    expect(find.text('הוספת מוצר חדש'), findsOneWidget);

    await tester.enterText(find.byType(TextFormField).first, '7290000000001');
    await tester.pump();

    // Simulate the Android hardware/predictive back gesture.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    // The wizard stays put and the confirm dialog is shown.
    expect(find.text('לצאת מהוספת מוצר?'), findsOneWidget);
    expect(find.text('הוספת מוצר חדש'), findsOneWidget);
  });

  // Issue #483: the wizard uses the shared D-1 dialog (_dialogs.md), not an
  // inline AlertDialog with its own copy and primary-blue actions.
  testWidgets('dirty-exit confirmation is the shared D-1 dialog (#483)',
      (tester) async {
    await _pushWizard(tester, brands: _brands);
    await tester.enterText(find.byType(TextFormField).last, 'מוצר');
    await tester.pump();

    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();

    expect(find.text('לצאת מהוספת מוצר?'), findsOneWidget);
    expect(find.text('הנתונים שהזנת לא יישמרו.'), findsOneWidget);
    expect(find.widgetWithText(TextButton, 'המשך עריכה'), findsOneWidget);
    expect(find.widgetWithText(TextButton, 'צא'), findsOneWidget);
    // The old inline copy is gone.
    expect(find.text('לצאת מהוספת המוצר?'), findsNothing);
    expect(find.text('צא ללא שמירה'), findsNothing);

    // The confirm action is destructive (avoidText), not primary blue.
    final exit = tester.widget<TextButton>(
      find.widgetWithText(TextButton, 'צא'),
    );
    expect(
      exit.style?.foregroundColor?.resolve(<WidgetState>{}),
      AppColorsExt.light().avoidText,
    );
  });

  testWidgets('tapping the scrim keeps the wizard open (#483)',
      (tester) async {
    await _pushWizard(tester, brands: _brands);
    await tester.enterText(find.byType(TextFormField).last, 'מוצר');
    await tester.pump();

    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    expect(find.text('לצאת מהוספת מוצר?'), findsOneWidget);

    // Top-left corner is barrier, outside the centred dialog.
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();

    expect(find.text('לצאת מהוספת מוצר?'), findsNothing);
    expect(find.text('הוספת מוצר חדש'), findsOneWidget);
    expect(find.text('מוצר'), findsOneWidget);
  });

  // Issue #265: scanning a barcode pre-fills the manual barcode field.
  testWidgets('Step 1 scan pre-fills the barcode field', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
        ],
        home: const AddProductWizard(
          allergens: <Allergen>[],
          mobileScannerBuilder: _noOpMobileScannerBuilder,
        ),
      ),
    );

    final state = tester.state<AddProductWizardState>(
      find.byType(AddProductWizard),
    );
    state.handleBarcodeScan(
      const BarcodeCapture(barcodes: [Barcode(rawValue: '7290000000015')]),
    );
    await tester.pump();

    expect(find.text('7290000000015'), findsOneWidget);
  });

  // Issue #330: the step-2 "דילוג והזנה ידנית" link must do something distinct
  // from "המשך" — it discards any added photos and advances to step 3.
  testWidgets('Step 2 skip discards added photos and advances to step 3',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
        ],
        home: const AddProductWizard(
          allergens: [Allergen(id: 'milk', nameHe: 'חלב')],
          mobileScannerBuilder: _noOpMobileScannerBuilder,
        ),
      ),
    );

    final state = tester.state<AddProductWizardState>(
      find.byType(AddProductWizard),
    );
    state.goToStepForTest(2);
    await tester.pump();

    final front = XFile.fromData(Uint8List(0), name: 'front.jpg', path: 'front.jpg');
    final label = XFile.fromData(Uint8List(0), name: 'label.jpg', path: 'label.jpg');
    state.selectPhotoForTest(ProductPhotoSlot.front, front);
    state.selectPhotoForTest(ProductPhotoSlot.label, label);
    await tester.pump();
    expect(state.photosForTest.photo(ProductPhotoSlot.front), same(front));
    expect(state.photosForTest.photo(ProductPhotoSlot.label), same(label));

    await tester.ensureVisible(find.text('דילוג והזנה ידנית'));
    await tester.tap(find.text('דילוג והזנה ידנית'));
    await tester.pump();

    // Skip discarded both photos and advanced to step 3 (allergen grid heading).
    expect(state.photosForTest.photo(ProductPhotoSlot.front), isNull);
    expect(state.photosForTest.photo(ProductPhotoSlot.label), isNull);
    expect(find.text('מהם האלרגנים במוצר?'), findsOneWidget);
  });

  // Issue #329: the manual barcode field rejects non-numeric input.
  testWidgets('Step 1 barcode field strips non-numeric characters',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
        ],
        home: const AddProductWizard(
          allergens: <Allergen>[],
          mobileScannerBuilder: _noOpMobileScannerBuilder,
        ),
      ),
    );

    // The barcode field is the first TextFormField (product name is .last).
    await tester.enterText(find.byType(TextFormField).first, 'a12b3-c4');
    await tester.pump();

    expect(find.text('1234'), findsOneWidget);
  });

  // Spec §7.6 / issue AC #2 — required-field validation. The Continue button is
  // disabled until both required fields (name + brand) are valid; touching a
  // field surfaces inline error copy for any field still invalid. Filling both
  // clears the errors, enables the button, and lets the wizard reach step 2.
  testWidgets('Step 1 invalid->valid: button disabled + inline errors',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
        ],
        home: const AddProductWizard(
          allergens: <Allergen>[],
          brands: ['תנובה', 'שטראוס'],
          mobileScannerBuilder: _noOpMobileScannerBuilder,
        ),
      ),
    );

    // Pristine form: no error copy yet, and the Continue button is disabled.
    expect(find.text('נא למלא שם מוצר'), findsNothing);
    expect(find.text('נא לבחור מותג'), findsNothing);
    ElevatedButton continueButton() => tester.widget<ElevatedButton>(
          find.widgetWithText(ElevatedButton, 'המשך'),
        );
    expect(continueButton().onPressed, isNull);

    // Tapping the disabled button does nothing — stays on step 1.
    await tester.ensureVisible(find.text('המשך'));
    await tester.tap(find.text('המשך'));
    await tester.pump();
    expect(find.byType(PhotoUploadCard), findsNothing);

    // Fill the product name → its error stays clear; brand error now shows
    // (the form has been touched) and the button is still disabled.
    await tester.enterText(find.byType(TextFormField).last, 'ביסקוויטים');
    await tester.pump();
    expect(find.text('נא למלא שם מוצר'), findsNothing);
    expect(find.text('נא לבחור מותג'), findsOneWidget);
    expect(continueButton().onPressed, isNull);

    // Select a brand → brand error clears and the button enables.
    final dropdown = find.byType(DropdownButtonFormField<String>);
    await tester.ensureVisible(dropdown);
    await tester.pumpAndSettle();
    await tester.tap(dropdown);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('תנובה').last);
    await tester.pumpAndSettle();
    expect(find.text('נא לבחור מותג'), findsNothing);
    expect(continueButton().onPressed, isNotNull);

    // Now valid → המשך advances to step 2.
    await tester.ensureVisible(find.text('המשך'));
    await tester.tap(find.text('המשך'));
    await tester.pumpAndSettle();
    expect(find.byType(PhotoUploadCard), findsNWidgets(2));
  });

  testWidgets('Step 1 continue button exists', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: AddProductWizard(
          allergens: const [],
          mobileScannerBuilder: _noOpMobileScannerBuilder,
        ),
      ),
    );

    await tester.ensureVisible(find.text('המשך'));
    await tester.pumpAndSettle();

    expect(find.text('המשך'), findsOneWidget);
  });

  testWidgets('Step 1 tap advances to step 2 with photo cards', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: _l10n,
        home: const AddProductWizard(
          allergens: <Allergen>[],
          brands: _brands,
          mobileScannerBuilder: _noOpMobileScannerBuilder,
        ),
      ),
    );

    await _completeStep1(tester);

    expect(find.byType(PhotoUploadCard), findsNWidgets(2));
    expect(find.text('חזית המוצר'), findsOneWidget);
    expect(find.text(AddProductWizardState.labelPhotoLabel), findsOneWidget);
  });

  testWidgets('Step 2 tap advances to step 3 with allergen grid', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: _l10n,
        home: const AddProductWizard(
          allergens: _catalog,
          brands: _brands,
          mobileScannerBuilder: _noOpMobileScannerBuilder,
        ),
      ),
    );

    await _completeStep1(tester);
    await tester.ensureVisible(find.text('המשך'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('המשך'));
    await tester.pumpAndSettle();

    expect(find.text('מהם האלרגנים במוצר?'), findsOneWidget);
    expect(find.text('חלב וביצים'), findsOneWidget);
  });

  testWidgets('Step 3 tap advances to step 4 with may contain grid', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: _l10n,
        home: const AddProductWizard(
          allergens: _catalog,
          brands: _brands,
          mobileScannerBuilder: _noOpMobileScannerBuilder,
        ),
      ),
    );

    await _completeStep1(tester);
    for (var i = 0; i < 2; i++) {
      await tester.ensureVisible(find.text('המשך'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('המשך'));
      await tester.pumpAndSettle();
    }

    // Step 4 spec (S4-3, S4-9, #687): heading + "המשך" to the summary + back button.
    expect(find.text('האם יש חשש לעקבות?'), findsOneWidget);
    expect(find.text('המשך'), findsOneWidget);
    expect(find.text('סיום ושליחה'), findsNothing);
    expect(find.text('חזרה'), findsOneWidget);
  });

  // Regression for issue #59: when the allergen catalog fails to load
  // (AppShell's fetch returns []), steps 3/4 must show an error state instead
  // of an empty grid, and must NOT expose the advance/save button — otherwise
  // an empty allergen set could be submitted as if it were a deliberate choice.
  testWidgets('Step 3 with empty catalog shows error state and hides advance',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: _l10n,
        home: const AddProductWizard(
          allergens: <Allergen>[],
          brands: _brands,
          mobileScannerBuilder: _noOpMobileScannerBuilder,
        ),
      ),
    );

    // step 1 -> 2 (fill required fields first)
    await _completeStep1(tester);
    // step 2 -> 3
    await tester.ensureVisible(find.text('המשך'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('המשך'));
    await tester.pumpAndSettle();

    expect(find.text('טעינת רשימת האלרגנים נכשלה. נסה שוב.'), findsOneWidget);
    expect(find.text('מהם האלרגנים במוצר?'), findsNothing);
    // advance button is gone, so the empty-set submit path is closed
    expect(find.text('המשך'), findsNothing);
  });

  testWidgets('empty-catalog error state shows retry when handler is wired',
      (tester) async {
    var retried = false;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: _l10n,
        home: AddProductWizard(
          allergens: const [],
          brands: _brands,
          onRetryCatalog: () => retried = true,
          mobileScannerBuilder: _noOpMobileScannerBuilder,
        ),
      ),
    );

    // step 1 -> 2 (fill required fields first)
    await _completeStep1(tester);
    // step 2 -> 3
    await tester.ensureVisible(find.text('המשך'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('המשך'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('נסה שוב'));
    await tester.pumpAndSettle();
    expect(retried, isTrue);
  });

  testWidgets('dark-mode smoke: renders without error, shows wizard title', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildDarkAppTheme(),
        localizationsDelegates: _l10n,
        home: const AddProductWizard(
          allergens: _catalog,
          brands: _brands,
          mobileScannerBuilder: _noOpMobileScannerBuilder,
        ),
      ),
    );

    expect(find.text('הוספת מוצר חדש'), findsOneWidget);
  });
}

const _l10n = <LocalizationsDelegate<dynamic>>[
  GlobalMaterialLocalizations.delegate,
  GlobalWidgetsLocalizations.delegate,
];

const _brands = ['תנובה', 'שטראוס'];

const _catalog = <Allergen>[
  Allergen(id: 'a0000000-0000-0000-0000-000000000004', nameHe: 'חלב'),
  Allergen(id: 'a0000000-0000-0000-0000-000000000005', nameHe: 'גלוטן'),
];

/// Pushes an [AddProductWizard] onto a route stack (behind a host screen) so
/// tests can assert the wizard pops itself on a step-1 back (issue #328).
Future<void> _pushWizard(
  WidgetTester tester, {
  List<String> brands = const [],
}) async {
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: _l10n,
      home: Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: ElevatedButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => AddProductWizard(
                    allergens: const <Allergen>[],
                    brands: brands,
                    mobileScannerBuilder: _noOpMobileScannerBuilder,
                  ),
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

/// Fills the step-1 required fields (product name + brand) per spec §7.6 and
/// taps המשך to advance to step 2.
Future<void> _completeStep1(WidgetTester tester) async {
  await tester.enterText(find.byType(TextFormField).last, 'מוצר בדיקה');
  await tester.pump();
  // The brand dropdown sits in a scroll view; bring it on-screen, open it, and
  // give the menu route a timed pump (pumpAndSettle alone races the open).
  final dropdown = find.byType(DropdownButtonFormField<String>);
  await tester.ensureVisible(dropdown);
  await tester.pumpAndSettle();
  await tester.tap(dropdown);
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
  await tester.tap(find.text('תנובה').last);
  await tester.pumpAndSettle();
  await tester.ensureVisible(find.text('המשך'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('המשך'));
  await tester.pumpAndSettle();
}
