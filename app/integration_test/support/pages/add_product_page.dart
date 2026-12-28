import 'dart:math' as math;

import 'package:app/core/app_keys.dart';
import 'package:app/models/allergen_declaration.dart';
import 'package:app/screens/add_product_screen.dart';
import 'package:app/screens/add_product_success_screen.dart';
import 'package:app/screens/community_screen.dart';
import 'package:app/services/duplicate_barcode_checker.dart';
import 'package:app/utils/gtin.dart';
import 'package:app/widgets/allergen_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../harness/e2e_waits.dart';
import 'main_shell_page.dart';

/// The add-product wizard (`add-product-step-1-barcode.md`,
/// `add-product-step-2-photos.md`, `add-product-step-3-contains.md`,
/// `add-product-step-4-may-contain.md`, with the summary before sending in
/// its §7.10, #687) and its success screen (`add-product-success.md`).
final class AddProductPage {
  AddProductPage(this.tester);

  final WidgetTester tester;

  static const successTitle = 'המוצר נוסף בהצלחה!';
  static const pendingLabel = 'ממתין לאישור';
  static const nameError = 'נא למלא שם מוצר';
  static const brandError = 'נא לבחור מותג';
  static const offlineError = 'אין חיבור לאינטרנט. בדוק את החיבור ונסה שוב.';
  static const duplicateError = 'מוצר עם הברקוד הזה כבר קיים';
  static const duplicateRedirectToast = 'המוצר כבר קיים במאגר. הנה הפרטים שלו.';
  static const addBrandItem = '➕ הוסף מותג חדש';
  static const brandAddFailed = 'לא ניתן להוסיף מותג, נסו שוב';

  Finder _key(String id) => find.byKey(ValueKey<String>(id));

  Finder step(int n) => _key(AppKeys.wizardStep(n));

  /// The summary before sending (#687).
  Finder get summary => step(AddProductWizardState.summaryStep);

  /// The app-bar ✕ that exits the wizard (#473).
  Finder get closeButton =>
      find.byTooltip(AddProductWizardState.wizardCloseTooltip);

  /// Community tab → "הוספת מוצר חדש" → wizard step 1.
  Future<void> openFromCommunity() async {
    await MainShellPage(tester).selectTab(2);
    final add = find.descendant(
      of: find.byType(CommunityScreen),
      matching: find.text('הוספת מוצר חדש'),
    );
    await tester.ensureVisible(add);
    await tester.pump();
    await tester.tap(add);
    await pumpUntilFound(tester, step(1));
    await settle(tester);
  }

  Finder _field(String keyId) =>
      find.descendant(of: _key(keyId), matching: find.byType(TextField));

  Future<void> enterBarcode(String text) async {
    await tester.enterText(_field(AppKeys.wizardBarcode), text);
    await tester.pump();
  }

  Future<void> enterName(String text) async {
    await tester.enterText(_field(AppKeys.wizardName), text);
    await tester.pump();
  }

  /// Waits, with the backend down, until the step-1 duplicate lookup of the
  /// barcode just typed has failed for good (#588).
  ///
  /// The lookup is a postgrest GET, and postgrest retries a GET that fails
  /// with a network error `retryCount` times (default 3), waiting
  /// `min(2^attempt, 30)` s before each retry: 1 s, 2 s, 4 s. Restoring the
  /// backend before the last retry lets that retry find the known product, so
  /// the wizard redirects to its details and closes. This waits the
  /// [DuplicateBarcodeChecker] debounce plus every retry delay, plus a margin.
  Future<void> waitForOfflineLookupToGiveUp() async {
    final rest = Supabase.instance.client.rest;
    var wait = DuplicateBarcodeChecker.defaultDebounce + const Duration(seconds: 2);
    if (rest.retryEnabled) {
      for (var attempt = 0; attempt < rest.retryCount; attempt++) {
        wait += Duration(seconds: math.min(math.pow(2, attempt).toInt(), 30));
      }
    }
    await tester.pump(wait);
  }

  String _text(String keyId) => tester
      .widget<EditableText>(
        find.descendant(of: _key(keyId), matching: find.byType(EditableText)),
      )
      .controller
      .text;

  String get barcodeText => _text(AppKeys.wizardBarcode);

  String get nameText => _text(AppKeys.wizardName);

  /// Whether step 1 shows a barcode error (#679): the invalid or the
  /// in-store copy. It shows for typed input only once the field loses
  /// focus, so check it after focusing another field.
  bool get barcodeErrorShown => BarcodeProblem.values
      .any((p) => find.text(p.message).evaluate().isNotEmpty);

  Future<void> openBrandMenu() async {
    final brand = _key(AppKeys.wizardBrand);
    await tester.ensureVisible(brand);
    await tester.pump();
    await tester.tap(brand);
    await settle(tester);
  }

  /// Opens the brand menu, picks "add a new brand", types [name] and taps
  /// save. Does NOT wait for the dialog to close: the caller asserts success
  /// ([waitForDialogClosed]) or failure ([brandAddFailed]).
  Future<void> addBrandByName(String name) async {
    await openBrandMenu();
    await tester.tap(find.text(addBrandItem).last);
    await settle(tester);
    await pumpUntilFound(tester, find.byType(AlertDialog));
    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      name,
    );
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'שמירה'));
    await tester.pump();
  }

  Future<void> waitForDialogClosed() async {
    await pumpUntilGone(tester, find.byType(AlertDialog));
    await settle(tester);
  }

  bool brandShown(String name) => find
      .descendant(of: _key(AppKeys.wizardBrand), matching: find.text(name))
      .evaluate()
      .isNotEmpty;

  /// Whether the button under [keyId] is enabled.
  bool isEnabled(String keyId) => tester
      .widget<ButtonStyleButton>(
        find
            .descendant(
              of: _key(keyId),
              matching: find.bySubtype<ButtonStyleButton>(),
            )
            .first,
      )
      .enabled;

  Future<void> tapKey(String keyId) async {
    final target = _key(keyId);
    await tester.ensureVisible(target);
    await tester.pump();
    await tester.tap(target);
    await tester.pump();
  }

  Future<void> continueTo(int nextStep) async {
    await tapKey(AppKeys.wizardContinue);
    await pumpUntilFound(tester, step(nextStep));
    await settle(tester);
  }

  /// Taps a step-2 photo slot ([AppKeys.wizardPhotoFront] or
  /// [AppKeys.wizardPhotoLabel]) and picks from the gallery (#648). On
  /// Android a source sheet asks camera or gallery; on web the gallery opens
  /// directly. Pair with `E2eImagePicker.install()`.
  Future<void> pickPhoto(String slotKey) async {
    await tapKey(slotKey);
    await settle(tester);
    final gallery = find.text('גלריה');
    if (gallery.evaluate().isNotEmpty) {
      await tester.tap(gallery);
      await settle(tester);
    }
  }

  /// Step 2 "דילוג והזנה ידנית" → step 3.
  Future<void> skipPhotos() async {
    final skip = find.text('דילוג והזנה ידנית');
    await tester.ensureVisible(skip);
    await tester.pump();
    await tester.tap(skip);
    await pumpUntilFound(tester, step(3));
    await settle(tester);
  }

  Future<void> toggleContains(String id) =>
      tapKey(AppKeys.wizardContainsAllergen(id));

  Future<void> toggleMayContain(String id) =>
      tapKey(AppKeys.wizardMayContainAllergen(id));

  AllergenCard _card(String keyId) => tester.widget<AllergenCard>(
        find.descendant(of: _key(keyId), matching: find.byType(AllergenCard)),
      );

  AllergenCard containsCard(String id) =>
      _card(AppKeys.wizardContainsAllergen(id));

  AllergenCard mayContainCard(String id) =>
      _card(AppKeys.wizardMayContainAllergen(id));

  Future<void> back() async {
    await tapKey(AppKeys.wizardBack);
    await settle(tester);
  }

  /// Step 4 "המשך" → the summary before sending (#687).
  Future<void> openSummary() => continueTo(AddProductWizardState.summaryStep);

  /// Ticks the summary's label-comparison checkbox (#687).
  Future<void> confirmLabel() => tapKey(AppKeys.wizardConfirmLabel);

  /// Whether the summary lists [nameHe] under [mark] (#687).
  bool summaryLists(AllergenMark mark, String nameHe) => find
      .descendant(
        of: _key(AppKeys.wizardSummaryGroup(mark.name)),
        matching: find.text(nameHe),
      )
      .evaluate()
      .isNotEmpty;

  /// On the summary, taps "סיום ושליחה". Never settles: the in-flight
  /// spinner animates.
  Future<void> submit() => tapKey(AppKeys.wizardSubmit);

  /// From step 4: opens the summary, confirms the label comparison and
  /// submits (#687).
  Future<void> confirmAndSubmit() async {
    await openSummary();
    await confirmLabel();
    await submit();
  }

  Future<void> waitForSuccess() async {
    await pumpUntilFound(tester, find.byType(AddProductSuccessScreen));
    await settle(tester);
  }

  /// Step 1 (barcode, name, brand via the add-brand dialog) → skip photos →
  /// [contains] picks → step 4 → [mayContain] picks.
  Future<void> fillToStep4({
    required String barcode,
    required String name,
    required String brand,
    Set<String> contains = const {},
    Set<String> mayContain = const {},
  }) async {
    await enterBarcode(barcode);
    await enterName(name);
    await addBrandByName(brand);
    await waitForDialogClosed();
    await continueTo(2);
    await skipPhotos();
    for (final id in contains) {
      await toggleContains(id);
    }
    await continueTo(4);
    for (final id in mayContain) {
      await toggleMayContain(id);
    }
  }
}
