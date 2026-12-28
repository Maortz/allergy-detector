// E2E Suite C (#434): add-product wizard, community review, my reviews and
// admin (DB writes + RLS).
//
// 1. Cases: the case table of issue #434 (ADD-01..05, CMR-01..06, MYR-01,
//    ADM-01..04), plus ADD-06 (#648, photos). Each test name starts with its
//    case id and every case captures `<ID>-<step>` screenshots
//    (SuiteCShots), except ADM-04's RLS
//    case, which drives the app's client directly and has no UI to capture.
// 2. Reset policy: `setUp` restores Suite C's DB state through
//    `SuiteCDb.restore` with the service-role harness client (`E2eDb`), and
//    `tearDownAll` restores it once more for later suites. Cases are
//    order-independent and may run alone.
// 3. The app never gets the service-role key: widgets and services always use
//    `Supabase.instance.client`; only harness code holds `E2eDb`.
// 4. Run: `scripts/e2e/run.sh web suite_c_test.dart` on a scratch
//    `SUPABASE_WORKDIR` (see docs/testing/e2e-suite-c.md).
import 'package:app/core/app_keys.dart';
import 'package:app/core/prefs_keys.dart';
import 'package:app/models/allergen_declaration.dart';
import 'package:app/screens/add_product_screen.dart';
import 'package:app/screens/admin_navigation_drawer.dart';
import 'package:app/screens/community_review_screen.dart';
import 'package:app/screens/community_screen.dart';
import 'package:app/screens/contribution_history_screen.dart';
import 'package:app/screens/drawer_user_screen.dart';
import 'package:app/screens/product_details.dart';
import 'package:app/screens/review_all_clear_screen.dart';
import 'package:app/screens/review_next_screen.dart';
import 'package:app/services/product_photo_url.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:integration_test/integration_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'support/fixtures/e2e_fixtures.dart';
import 'support/harness/e2e_app.dart';
import 'support/harness/e2e_backend.dart';
import 'support/harness/e2e_db.dart';
import 'support/harness/e2e_image_picker.dart';
import 'support/harness/e2e_screenshots.dart';
import 'support/harness/e2e_system.dart';
import 'support/harness/e2e_waits.dart';
import 'support/pages/add_product_page.dart';
import 'support/pages/admin_page.dart';
import 'support/pages/community_page.dart';
import 'support/pages/main_shell_page.dart';
import 'support/pages/settings_page.dart';
import 'support/suite_c/suite_c_data.dart';
import 'support/suite_c/suite_c_db.dart';
import 'support/suite_c/suite_c_shots.dart';

late E2eDb db;
late SuiteCDb suiteDb;

final _peanut = E2eAllergens.peanutsId;
final _milk = E2eAllergens.dairyId;
final _brand = E2eBrands.trusted.nameHe;

/// Whether [haystack] contains the byte sequence [needle] (ADD-06). A copy of
/// the helper in `test/unit/services/feedback_service_image_test.dart`.
bool _contains(List<int> haystack, List<int> needle) {
  outer:
  for (var i = 0; i + needle.length <= haystack.length; i++) {
    for (var j = 0; j < needle.length; j++) {
      if (haystack[i + j] != needle[j]) continue outer;
    }
    return true;
  }
  return false;
}

/// ADD-01's path: step 1 → skip photos → contains peanut → may-contain milk.
Future<AddProductPage> _wizardToStep4(
  WidgetTester tester,
  String barcode,
  String caseId,
) async {
  await E2eApp.launch(tester, persona: E2ePersona.peanutMilk);
  final w = AddProductPage(tester);
  await w.openFromCommunity();
  await w.fillToStep4(
    barcode: barcode,
    name: SuiteCData.productName(caseId),
    brand: _brand,
    contains: {_peanut},
    mayContain: {_milk},
  );
  return w;
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await E2eBackend.ensureInitialized();
    db = E2eDb.open();
    suiteDb = SuiteCDb(db);
  });
  setUp(() async {
    E2eBackend.network.comeBack();
    await suiteDb.restore(await E2eDb.appUid());
  });
  tearDownAll(() async {
    E2eBackend.network.comeBack();
    await suiteDb.restore(await E2eDb.appUid());
    await db.dispose();
  });

  group('Add product', () {
    testWidgets('ADD-01 full wizard saves the product with catalog allergen UUIDs (#42)', (tester) async {
      await E2eApp.launch(tester, persona: E2ePersona.peanutMilk);
      final w = AddProductPage(tester);
      await w.openFromCommunity();
      await w.enterBarcode(SuiteCData.add01Barcode);
      await w.enterName(SuiteCData.productName('ADD-01'));
      await w.addBrandByName(_brand);
      await w.waitForDialogClosed();
      expect(w.brandShown(_brand), isTrue);
      await takeShot(tester, SuiteCShots.add01Step1);
      await w.continueTo(2);
      await w.skipPhotos();
      await w.toggleContains(_peanut);
      expect(w.containsCard(_peanut).isSelected, isTrue);
      await w.continueTo(4);
      expect(w.mayContainCard(_peanut).locked, isTrue);
      await w.toggleMayContain(_milk);
      expect(w.mayContainCard(_milk).isSelected, isTrue);
      await takeShot(tester, SuiteCShots.add01Step4);

      await w.openSummary();
      expect(w.summaryLists(AllergenMark.contains, E2eAllergens.peanuts.nameHe), isTrue);
      expect(w.summaryLists(AllergenMark.mayContain, E2eAllergens.dairy.nameHe), isTrue);
      expect(w.summaryLists(AllergenMark.notOnLabel, E2eAllergens.sesame.nameHe), isTrue);
      expect(w.summaryLists(AllergenMark.mayContain, E2eAllergens.peanuts.nameHe), isFalse);
      expect(w.isEnabled(AppKeys.wizardSubmit), isFalse,
          reason: 'nothing is sent before the label comparison is confirmed (#687)');
      await takeShot(tester, SuiteCShots.add01Summary);
      await w.confirmLabel();
      expect(w.isEnabled(AppKeys.wizardSubmit), isTrue);
      await w.submit();
      await w.waitForSuccess();
      expect(find.text(AddProductPage.successTitle), findsOneWidget);
      expect(find.text(AddProductPage.pendingLabel), findsOneWidget);
      await takeShot(tester, SuiteCShots.add01Success);

      final row = await suiteDb.productByBarcode(SuiteCData.add01Barcode);
      expect(row, isNotNull);
      expect(row!.brandId, E2eBrands.trustedId);
      expect(row.allergens, {(_peanut, 'contains'), (_milk, 'may_contain')});
    });

    // #506: add_product_with_allergens queues the submission for review.
    testWidgets('ADD-01 (review queue) submitting creates one pending_reviews row with catalog UUIDs', (tester) async {
      final w = await _wizardToStep4(tester, SuiteCData.add01Barcode, 'ADD-01');
      await w.confirmAndSubmit();
      await w.waitForSuccess();
      final row = await suiteDb.productByBarcode(SuiteCData.add01Barcode);
      final reviews = await suiteDb.reviewsForProduct(row!.id);
      expect(reviews, hasLength(1));
      expect(reviews.single.status, 'pending');
      expect(reviews.single.reports, {(_peanut, 'contains'), (_milk, 'may_contain')});
    });

    // #505: MainContainer loads the catalog brands and passes them in.
    testWidgets('ADD-01 (brand list) step 1 lists the catalog brands (spec §6)', (tester) async {
      await E2eApp.launch(tester, persona: E2ePersona.peanutMilk);
      final w = AddProductPage(tester);
      await w.openFromCommunity();
      await w.openBrandMenu();
      await takeShot(tester, SuiteCShots.add01BrandList);
      for (final b in E2eBrands.all) {
        expect(find.text(b.nameHe), findsWidgets, reason: b.nameHe);
      }
    });

    // #505: brands_contributor_insert_unverified lets a non-admin insert an
    // unverified brand.
    testWidgets('ADD-01 (new brand) a contributor can add a brand that is not in the catalog', (tester) async {
      await E2eApp.launch(tester, persona: E2ePersona.peanutMilk);
      final w = AddProductPage(tester);
      await w.openFromCommunity();
      final name = SuiteCData.brandName('new');
      await w.addBrandByName(name);
      await pumpUntil(tester,
          () => find.byType(AlertDialog).evaluate().isEmpty ||
              find.text(AddProductPage.brandAddFailed).evaluate().isNotEmpty,
          reason: 'add-brand dialog to close or fail');
      await takeShot(tester, SuiteCShots.add01NewBrand);
      expect(find.text(AddProductPage.brandAddFailed), findsNothing);
      expect(w.brandShown(name), isTrue);
      expect(await suiteDb.brandVerified(name), isFalse, reason: 'stored unverified for an admin to approve');
    });

    testWidgets('ADD-02 step 1 blocks Continue until name and brand are valid; barcode takes digits only', (tester) async {
      await E2eApp.launch(tester, persona: E2ePersona.peanutMilk);
      final w = AddProductPage(tester);
      await w.openFromCommunity();
      expect(w.isEnabled(AppKeys.wizardContinue), isFalse);
      expect(find.text(AddProductPage.nameError), findsNothing);
      expect(find.text(AddProductPage.brandError), findsNothing);
      await takeShot(tester, SuiteCShots.add02Pristine);

      await w.enterBarcode(SuiteCData.add02TypedBarcode);
      expect(w.barcodeText, SuiteCData.add02Barcode);
      await w.enterName(SuiteCData.productName('ADD-02'));
      expect(w.barcodeErrorShown, isFalse,
          reason: 'a valid product barcode never blocks step 1 (#679)');
      expect(find.text(AddProductPage.brandError), findsOneWidget);
      expect(w.isEnabled(AppKeys.wizardContinue), isFalse);
      await w.enterName('   ');
      expect(find.text(AddProductPage.nameError), findsOneWidget);
      await takeShot(tester, SuiteCShots.add02Errors);
      await w.addBrandByName(_brand);
      await w.waitForDialogClosed();
      expect(find.text(AddProductPage.brandError), findsNothing);
      expect(find.text(AddProductPage.nameError), findsOneWidget);
      expect(w.isEnabled(AppKeys.wizardContinue), isFalse);

      await tester.tap(find.byKey(const ValueKey<String>(AppKeys.wizardContinue)), warnIfMissed: false);
      await tester.pump();
      expect(w.step(1), findsOneWidget);

      await w.enterName(SuiteCData.productName('ADD-02'));
      expect(w.isEnabled(AppKeys.wizardContinue), isTrue);
    });

    testWidgets('ADD-03 back ×3 and forward keeps every entry', (tester) async {
      final w = await _wizardToStep4(tester, SuiteCData.add03Barcode, 'ADD-03');
      for (var i = 0; i < 3; i++) {
        await w.back();
      }
      expect(w.step(1), findsOneWidget);
      expect(w.barcodeText, SuiteCData.add03Barcode);
      expect(w.nameText, SuiteCData.productName('ADD-03'));
      expect(w.brandShown(_brand), isTrue);
      await takeShot(tester, SuiteCShots.add03Step1Kept);
      await w.continueTo(2);
      await w.skipPhotos();
      expect(w.containsCard(_peanut).isSelected, isTrue);
      await w.continueTo(4);
      expect(w.mayContainCard(_peanut).locked, isTrue);
      expect(w.mayContainCard(_milk).isSelected, isTrue);
      await takeShot(tester, SuiteCShots.add03Step4Kept);
    });

    testWidgets('ADD-04 backend down at submit: inline error, still on the summary, retry inserts exactly one row', (tester) async {
      addTearDown(E2eBackend.network.comeBack);
      final w = await _wizardToStep4(tester, SuiteCData.add04Barcode, 'ADD-04');
      E2eBackend.network.goDown();
      await w.confirmAndSubmit();
      await pumpUntilFound(tester, find.text(AddProductPage.offlineError));
      expect(w.summary, findsOneWidget);
      expect(w.isEnabled(AppKeys.wizardSubmit), isTrue);
      expect(await suiteDb.productsWithBarcode(SuiteCData.add04Barcode), 0);
      await takeShot(tester, SuiteCShots.add04OfflineError);

      E2eBackend.network.comeBack();
      await w.submit();
      await w.waitForSuccess();
      await takeShot(tester, SuiteCShots.add04RetrySuccess);
      expect(await suiteDb.productsWithBarcode(SuiteCData.add04Barcode), 1);
    });

    testWidgets('ADD-05 step-1 lookup offline: submit still refuses a second product', (tester) async {
      addTearDown(E2eBackend.network.comeBack);
      final before = await suiteDb.productCount();
      await E2eApp.launch(tester, persona: E2ePersona.peanutMilk);
      final w = AddProductPage(tester);
      await w.openFromCommunity();
      // #507: with the backend down the step-1 duplicate lookup fails silently,
      // so the wizard stays open and only the submit-time 23505 guard is left.
      // The backend stays down until postgrest's GET retries are spent (#588):
      // a retry that succeeds would redirect to the known product.
      E2eBackend.network.goDown();
      await w.enterBarcode(E2eBarcodes.known);
      await w.waitForOfflineLookupToGiveUp();
      expect(w.step(1), findsOneWidget);
      E2eBackend.network.comeBack();
      await w.enterName(SuiteCData.productName('ADD-05'));
      await w.addBrandByName(_brand);
      await w.waitForDialogClosed();
      expect(find.byType(ProductDetailsScreen), findsNothing);
      expect(w.step(1), findsOneWidget);
      await w.continueTo(2);
      await w.skipPhotos();
      await w.toggleContains(_peanut);
      await w.continueTo(4);
      await w.toggleMayContain(_milk);
      await w.confirmAndSubmit();
      await pumpUntilFound(tester, find.text(AddProductPage.duplicateError));
      expect(w.summary, findsOneWidget);
      expect(w.isEnabled(AppKeys.wizardSubmit), isTrue);
      await takeShot(tester, SuiteCShots.add05DuplicateError);
      expect(await suiteDb.productsWithBarcode(E2eBarcodes.known), 1);
      expect(await suiteDb.productCount(), before);
    });

    testWidgets('ADD-05 (redirect) a known barcode in step 1 opens its details with the §7.5 toast', (tester) async {
      await E2eApp.launch(tester, persona: E2ePersona.peanutMilk);
      final w = AddProductPage(tester);
      await w.openFromCommunity();
      await w.enterBarcode(E2eBarcodes.known);
      await pumpUntilFound(tester, find.byType(ProductDetailsScreen));
      await pumpUntilGone(tester, find.byType(AddProductWizard));
      expect(find.text(AddProductPage.duplicateRedirectToast), findsOneWidget);
      expect(find.byType(AddProductWizard), findsNothing);
      // The details are the typed barcode's product, not just any product.
      const expected = E2eProducts.containsPeanut;
      expect(expected.barcode, E2eBarcodes.known);
      final details = tester.widget<ProductDetailsScreen>(find.byType(ProductDetailsScreen));
      expect(details.product.id, expected.id);
      expect(find.text(expected.nameHe), findsWidgets);
      await takeShot(tester, SuiteCShots.add05Redirect);
    });

    // #648: photos picked in step 2 upload on submit into the account's random
    // folder, without their location, and are linked to the new product.
    testWidgets('ADD-06 photos upload on submit: own folder, no location, linked to the product', (tester) async {
      final picker = E2eImagePicker.install();
      addTearDown(() => suiteDb.removeProductPhotos(SuiteCData.add06Barcode));
      await E2eApp.launch(tester, persona: E2ePersona.peanutMilk);
      final w = AddProductPage(tester);
      await w.openFromCommunity();
      await w.enterBarcode(SuiteCData.add06Barcode);
      await w.enterName(SuiteCData.productName('ADD-06'));
      await w.addBrandByName(_brand);
      await w.waitForDialogClosed();
      await w.continueTo(2);
      await w.pickPhoto(AppKeys.wizardPhotoFront);
      await w.pickPhoto(AppKeys.wizardPhotoLabel);
      expect(picker.maxWidths, [1600, 2400]);
      expect(find.text(AddProductWizardState.uncheckedNote), findsOneWidget);
      await takeShot(tester, SuiteCShots.add06Photos);
      await w.continueTo(3);
      await w.toggleContains(_peanut);
      await w.continueTo(4);
      await w.confirmAndSubmit();
      await w.waitForSuccess();

      final photos = await suiteDb.productPhotos(SuiteCData.add06Barcode);
      final pathPattern = RegExp(
        r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/\d+\.jpeg$',
      );
      expect(photos!.imageUrl, matches(pathPattern));
      expect(photos.labelPhotoPath, matches(pathPattern));
      final uid = await E2eDb.appUid();
      expect(photos.imageUrl, isNot(contains(uid)), reason: 'a public path must not hold the user id (#645)');
      for (final path in [photos.imageUrl!, photos.labelPhotoPath!]) {
        final response = await http.get(Uri.parse(resolveProductImageUrl(path)!));
        expect(response.statusCode, 200, reason: 'link-readable: $path');
        expect(_contains(response.bodyBytes, 'GPS'.codeUnits), isFalse, reason: path);
        expect(_contains(response.bodyBytes, 'Exif'.codeUnits), isFalse, reason: path);
        expect(_contains(response.bodyBytes, E2eImagePicker.pixels), isTrue, reason: path);
      }
    });
  });

  group('Community review', () {
    testWidgets('CMR-01 stat cards match the database', (tester) async {
      final verified = await suiteDb.checkedProductCount();
      final added = await suiteDb.activeProductCount();
      final pending = await suiteDb.reviewCount('pending');
      expect(pending, E2eBaseSeed.pendingQueueLengthAfterReset);
      await E2eApp.launch(tester, persona: E2ePersona.peanutMilk);
      final c = CommunityPage(tester);
      await c.open();
      await c.waitForStats(verified: verified, added: added);
      await c.waitForPending(pending);
      await takeShot(tester, SuiteCShots.cmr01Stats);
    });

    testWidgets('CMR-02 approve every item: counter decrements, All Clear, home lands on Home (#326)', (tester) async {
      final ids = [
        for (final r in E2ePendingReviews.pendingInQueueOrder) r.id,
        ...E2eBaseSeed.pendingReviewIds,
      ];
      await E2eApp.launch(tester, persona: E2ePersona.peanutMilk);
      final c = CommunityPage(tester);
      await c.open();
      await c.waitForPending(ids.length);
      await c.tapStart();
      await c.waitForReview();
      await takeShot(tester, SuiteCShots.cmr02ReviewFirst);
      for (var left = ids.length; left >= 1; left--) {
        expect(c.remaining(left), findsOneWidget);
        await c.approve();
        if (left > 1) {
          if (left == ids.length) await takeShot(tester, SuiteCShots.cmr02ReviewNext);
          await c.checkNextNow();
        }
      }
      await pumpUntilFound(tester, find.text(CommunityPage.allClearTitle));
      await settle(tester);
      expect(find.byType(ReviewAllClearScreen), findsOneWidget);
      await takeShot(tester, SuiteCShots.cmr02AllClear);
      await c.returnHome();
      expect(MainShellPage(tester).selectedTab, 0);
      await takeShot(tester, SuiteCShots.cmr02Home);
      for (final id in ids) {
        expect((await suiteDb.review(id)).status, 'approved', reason: id);
      }
      for (final r in E2ePendingReviews.pendingInQueueOrder) {
        expect(await suiteDb.isVerified(r.productId), isTrue, reason: r.key);
      }
    });

    testWidgets('CMR-03 reject needs a reason, then stores it', (tester) async {
      final first = E2ePendingReviews.pendingInQueueOrder.first;
      await E2eApp.launch(tester, persona: E2ePersona.peanutMilk);
      final c = CommunityPage(tester);
      await c.open();
      await c.waitForPending(E2eBaseSeed.pendingQueueLengthAfterReset);
      await c.tapStart();
      await c.waitForReview();
      await c.tapReject();
      expect(find.text(CommunityPage.reasonRequired), findsOneWidget);
      expect((await suiteDb.review(first.id)).status, 'pending');
      await takeShot(tester, SuiteCShots.cmr03ReasonRequired);
      await c.enterReason(SuiteCData.rejectionReason);
      await c.tapReject();
      await pumpUntilFound(tester, find.byType(ReviewNextScreen));
      await takeShot(tester, SuiteCShots.cmr03RejectedNext);
      final stored = await suiteDb.review(first.id);
      expect(stored.status, 'rejected');
      expect(stored.reason, SuiteCData.rejectionReason);
    });

    testWidgets('CMR-04 a fast double tap opens exactly one review session (#356)', (tester) async {
      await E2eApp.launch(tester, persona: E2ePersona.peanutMilk);
      final c = CommunityPage(tester);
      await c.open();
      await c.waitForPending(E2eBaseSeed.pendingQueueLengthAfterReset);
      await c.tapStart(twice: true);
      await c.waitForReview();
      expect(find.byType(CommunityReviewScreen), findsOneWidget);
      await takeShot(tester, SuiteCShots.cmr04SingleSession);
      await tester.tap(find.byTooltip('חזרה'));
      await settle(tester);
      expect(find.byType(CommunityReviewScreen), findsNothing);
      expect(find.byType(CommunityScreen), findsOneWidget);
    });

    testWidgets('CMR-05 backend down at start: error toast, no false All Clear, CTA re-enabled (#354)', (tester) async {
      addTearDown(E2eBackend.network.comeBack);
      await E2eApp.launch(tester, persona: E2ePersona.peanutMilk);
      final c = CommunityPage(tester);
      await c.open();
      await c.waitForPending(E2eBaseSeed.pendingQueueLengthAfterReset);
      E2eBackend.network.goDown();
      await c.tapStart();
      await pumpUntilFound(tester, find.text(CommunityPage.loadQueueError));
      expect(find.byType(ReviewAllClearScreen), findsNothing);
      expect(find.byType(CommunityReviewScreen), findsNothing);
      await pumpUntil(tester, () => c.startEnabled, reason: 'start CTA re-enabled');
      await takeShot(tester, SuiteCShots.cmr05ErrorToast);
      E2eBackend.network.comeBack();
      await c.tapStart();
      await c.waitForReview();
      await takeShot(tester, SuiteCShots.cmr05Retry);
    });

    testWidgets('CMR-06 one column below 600 dp, two columns at 1024 (#392/#410)', (tester) async {
      final binding = IntegrationTestWidgetsFlutterBinding.instance;
      addTearDown(() => binding.setSurfaceSize(null));
      final firstName = E2eProducts.all
          .firstWhere((p) => p.id == E2ePendingReviews.pendingInQueueOrder.first.productId)
          .nameHe;
      await E2eApp.launch(tester, persona: E2ePersona.peanutMilk);
      final c = CommunityPage(tester);
      await c.open();
      await c.waitForPending(E2eBaseSeed.pendingQueueLengthAfterReset);
      final deviceWidth = tester.getSize(find.byType(MaterialApp)).width;

      await c.setViewportWidth(SuiteCData.narrowWidth);
      var help = c.rectOfText(CommunityPage.helpTitle);
      var peer = c.rectOfText(CommunityPage.peerTitle);
      expect(peer.top, greaterThanOrEqualTo(help.bottom), reason: 'stacked');
      await takeShot(tester, SuiteCShots.cmr06CommunityNarrow);

      await c.setViewportWidth(SuiteCData.wideWidth);
      help = c.rectOfText(CommunityPage.helpTitle);
      peer = c.rectOfText(CommunityPage.peerTitle);
      expect(help.left, greaterThan(peer.right), reason: 'RTL: help card on the right');
      await takeShot(tester, SuiteCShots.cmr06CommunityWide);

      await c.tapStart();
      await c.waitForReview();
      var approve = tester.getRect(find.byKey(const ValueKey<String>(AppKeys.reviewApprove)));
      var name = c.rectOfText(firstName, within: CommunityReviewScreen);
      expect(approve.center.dx, greaterThan(name.center.dx), reason: 'decision column on the right');
      await takeShot(tester, SuiteCShots.cmr06ReviewWide);

      await c.setViewportWidth(SuiteCData.narrowWidth);
      approve = tester.getRect(find.byKey(const ValueKey<String>(AppKeys.reviewApprove)));
      name = c.rectOfText(firstName, within: CommunityReviewScreen);
      expect(name.bottom, lessThanOrEqualTo(approve.top), reason: 'product card above the decision');
      // Two columns also pass the check above (the name sits higher than the
      // approve button there too), so also assert that the two share a column.
      expect(name.right, greaterThan(approve.left), reason: 'one column: card and decision overlap horizontally');
      await takeShot(tester, SuiteCShots.cmr06ReviewNarrow);

      await binding.setSurfaceSize(null);
      await tester.pump();
      expect(tester.getSize(find.byType(MaterialApp)).width, deviceWidth, reason: 'surface restored');
    });
  });

  group('My reviews', () {
    // #506/#650: the revision's proposer is the app's own session uid, so
    // my_contributions() returns it.
    testWidgets('MYR-01 contribution history lists the submitted product as waiting', (tester) async {
      final w = await _wizardToStep4(tester, SuiteCData.myr01Barcode, 'MYR-01');
      await w.confirmAndSubmit();
      await w.waitForSuccess();
      await tester.tap(find.text('חזרה לקהילה'));
      await settle(tester);
      final s = SettingsPage(tester);
      await s.open();
      await s.openContributionHistory();
      await pumpUntilFound(tester, find.text(SuiteCData.productName('MYR-01')));
      expect(find.descendant(of: find.byType(ContributionHistoryScreen), matching: find.text('ממתין לאישור')), findsWidgets);
      // #650: the wizard stores no label photo yet (#648), so the waiting
      // product says a label photo is missing.
      expect(find.descendant(of: find.byType(ContributionHistoryScreen), matching: find.textContaining('תמונת תווית')), findsWidgets);
      await takeShot(tester, SuiteCShots.myr01ContributionHistory);
    });
  });

  group('Admin', () {
    testWidgets('ADM-01 a non-admin sees the user drawer only and no admin row in settings', (tester) async {
      await E2eApp.launch(tester, persona: E2ePersona.peanutMilk);
      final a = AdminPage(tester);
      await MainShellPage(tester).openDrawer();
      expect(find.byType(DrawerUserScreen), findsOneWidget);
      expect(find.byType(AdminNavigationDrawer), findsNothing);
      expect(a.anyAdminRow, findsNothing);
      expect(find.text(AdminPage.sectionSystem), findsNothing);
      await takeShot(tester, SuiteCShots.adm01UserDrawer);
      await pressSystemBack(tester); // close the drawer
      await settle(tester);
      expect(await a.settingsShowsBrandsRow(), isFalse);
      await takeShot(tester, SuiteCShots.adm01Settings);
    });

    testWidgets('ADM-01 (pushed screen) the admin brands screen shows the TB11 denied view to a non-admin', (tester) async {
      await E2eApp.launch(tester, persona: E2ePersona.peanutMilk);
      final a = AdminPage(tester);
      await a.pushProductionBrandsScreen();
      await pumpUntilFound(tester, find.text(AdminPage.deniedTitle));
      expect(find.text(AdminPage.deniedTitle), findsOneWidget);
      expect(find.text('ניהול מותגים מאושרים'), findsNothing);
      await takeShot(tester, SuiteCShots.adm01Denied);
    });

    testWidgets('ADM-02 a promoted uid gets the admin drawer after relaunch', (tester) async {
      final app = await E2eApp.launch(tester, persona: E2ePersona.peanutMilk);
      await db.setAdmin(await E2eDb.appUid(), isAdmin: true);
      await app.relaunch();
      final a = AdminPage(tester);
      await a.openAdminDrawer();
      expect(find.text(AdminPage.greetingDefault), findsOneWidget);
      expect(find.text(AdminPage.sectionSystem), findsOneWidget);
      expect(find.text(AdminPage.sectionContent), findsOneWidget);
      for (final d in AdminDrawerDestination.values) {
        expect(a.row(d), findsOneWidget, reason: d.name);
      }
      expect(AdminDrawerDestination.values, hasLength(SuiteCData.adminRowCount));
      expect(find.byType(DrawerUserScreen), findsNothing);
      await takeShot(tester, SuiteCShots.adm02AdminDrawer);
    });

    testWidgets('ADM-03 admin brands: search filters, add brand, toggle verified', (tester) async {
      final app = await E2eApp.launch(tester, persona: E2ePersona.peanutMilk);
      await db.setAdmin(await E2eDb.appUid(), isAdmin: true);
      await app.relaunch();
      final a = AdminPage(tester);
      await a.openBrandsFromDrawer();
      await pumpUntilFound(tester, find.text(E2eBrands.trusted.nameHe));
      expect(find.text(AdminPage.brandsLoadError), findsNothing);
      await tester.enterText(find.widgetWithText(TextField, AdminPage.brandSearchHint), E2eBrands.trusted.nameHe);
      await settle(tester);
      expect(find.text(E2eBrands.unverified.nameHe), findsNothing);
      await takeShot(tester, SuiteCShots.adm03Search);

      final added = SuiteCData.brandName('adm03');
      await tester.enterText(find.widgetWithText(TextField, AdminPage.brandSearchHint), '');
      await tester.tap(find.text(AdminPage.addBrandButton));
      await settle(tester);
      await a.fillBrandNameAndSave(added);
      await pumpUntilFound(tester, find.text(AdminPage.brandSaved));
      expect(await suiteDb.brandTrustScore(added), isNotNull);
      await takeShot(tester, SuiteCShots.adm03Added);

      // Toggle the brand added above (restore deletes it), never a fixture
      // brand. Searching for it leaves its row as the only one.
      await tester.enterText(find.widgetWithText(TextField, AdminPage.brandSearchHint), added);
      await pumpUntil(tester, () => find.byType(Switch).evaluate().length == 1,
          reason: 'only the $added row listed');
      final toggle = find.byType(Switch);
      final before = tester.widget<Switch>(toggle).value;
      await tester.tap(toggle);
      await settle(tester);
      expect(tester.widget<Switch>(toggle).value, !before);
      // The switch flips optimistically and reverts only on failure, so the
      // write itself is asserted in the database.
      await pollUntil(tester, () => suiteDb.brandVerified(added), equals(!before),
          reason: '$added verified = ${!before} in brands');
      expect(find.text(AdminPage.brandToggleError), findsNothing);
      await takeShot(tester, SuiteCShots.adm03Toggled);
    });

    // #564: the production route (MainContainer._navigateToAdminBrands) must
    // hand the signed-in profile to the brands screen's brand-bar avatar.
    // Without it the avatar falls back to the person icon.
    testWidgets('ADM-03 (avatar) the brands brand bar shows the signed-in admin initial', (tester) async {
      final app = await E2eApp.launch(tester, persona: E2ePersona.peanutMilk);
      // Stored after launch (which clears the store) and read by the relaunch.
      await (await SharedPreferences.getInstance())
          .setString(PrefsKeys.displayName, SuiteCData.adminDisplayName);
      await db.setAdmin(await E2eDb.appUid(), isAdmin: true);
      await app.relaunch();
      final a = AdminPage(tester);
      await a.openBrandsFromDrawer();
      await pumpUntilFound(tester, find.text(E2eBrands.trusted.nameHe));
      expect(a.brandsBarAvatar, findsOneWidget);
      expect(find.descendant(of: a.brandsBarAvatar, matching: find.text(SuiteCData.adminDisplayInitial)),
          findsOneWidget);
      expect(find.descendant(of: a.brandsBarAvatar, matching: find.byIcon(Icons.person)), findsNothing);
      await takeShot(tester, SuiteCShots.adm03Avatar);
    });

    testWidgets('ADM-04 brands RLS: writes follow is_admin(), including a mid-session demotion', (tester) async {
      final app = Supabase.instance.client; // the app's own session, never the service role
      final uid = await E2eDb.appUid();
      final name = SuiteCData.brandName('rls');
      Matcher rls() => throwsA(isA<PostgrestException>().having((e) => e.code, 'code', '42501'));

      // #505: a non-admin may insert a brand only unverified, and cannot verify it afterwards.
      await expectLater(app.from('brands').insert({'name_he': name, 'trust_score': 0.5, 'is_verified': true}), rls());
      // PR #622 review: "unverified" pins every server-owned column, not only is_verified
      // (trust_score >= 0.7 draws the verified check-mark).
      for (final bypass in <Map<String, Object>>[
        {'trust_score': 1.0},
        {'logo_url': 'https://example.invalid/logo.png'},
        {'notes': 'ADMIN APPROVED'},
        {'external_source_id': 'off:1'},
        {'created_at': '2000-01-01T00:00:00Z'},
      ]) {
        await expectLater(
            app.from('brands').insert({'name_he': SuiteCData.brandName('rls-bypass'), 'is_verified': false, ...bypass}),
            rls(),
            reason: '$bypass');
      }
      final contributed = SuiteCData.brandName('rls-unverified');
      await app.from('brands').insert({'name_he': contributed, 'trust_score': 0.5});
      expect(await suiteDb.brandVerified(contributed), isFalse);
      // One brand per name, compared as lower(btrim(name_he)) (#505): another case and padding
      // spaces is the same name, so the insert fails with a unique violation.
      await expectLater(
          app.from('brands').insert({'name_he': ' ${contributed.toUpperCase()} ', 'trust_score': 0.5}),
          throwsA(isA<PostgrestException>().having((e) => e.code, 'code', '23505')));
      final selfVerified = await app.from('brands').update({'is_verified': true}).eq('name_he', contributed).select('id');
      expect(selfVerified, isEmpty, reason: 'only admins verify a brand');
      expect(await suiteDb.brandVerified(contributed), isFalse);

      await db.setAdmin(uid, isAdmin: true);
      await app.from('brands').insert({'name_he': name, 'trust_score': 0.5});
      // An admin still inserts any row (brands_admin_insert).
      await app.from('brands').insert({
        'name_he': SuiteCData.brandName('rls-admin'),
        'trust_score': 1.0,
        'is_verified': true,
        'logo_url': 'https://example.invalid/logo.png',
        'notes': 'admin',
      });
      final updated = await app.from('brands').update({'trust_score': 0.9}).eq('name_he', name).select('id');
      expect(updated, hasLength(1));

      await db.setAdmin(uid, isAdmin: false); // demoted mid-session
      final denied = await app.from('brands').update({'trust_score': 0.1}).eq('name_he', name).select('id');
      expect(denied, isEmpty, reason: 'RLS USING hides the row from a non-admin update');
      expect(await suiteDb.brandTrustScore(name), 0.9);
      await expectLater(
          app.from('brands').insert({'name_he': SuiteCData.brandName('rls-2'), 'trust_score': 0.5, 'is_verified': true}),
          rls());
    });

    testWidgets('ADM-04 (UI) a demoted admin editing a brand sees an error, never false success', (tester) async {
      final app = await E2eApp.launch(tester, persona: E2ePersona.peanutMilk);
      final uid = await E2eDb.appUid();
      await db.setAdmin(uid, isAdmin: true);
      await app.relaunch();
      final a = AdminPage(tester);
      await a.openBrandsFromDrawer();
      await pumpUntilFound(tester, find.text(E2eBrands.trusted.nameHe));
      await db.setAdmin(uid, isAdmin: false);
      await tester.tap(find.byTooltip('עריכת מותג').first);
      await settle(tester);
      await tester.tap(find.text('שמור שינויים'));
      await pumpUntilFound(tester, find.text(AdminPage.brandSaveError));
      expect(find.text(AdminPage.brandSaved), findsNothing);
      await takeShot(tester, SuiteCShots.adm04EditRejected);
    });
  });
}
