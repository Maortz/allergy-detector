// E2E Suite B (#433): search, scan and allergen status computation.
//
// 1. Cases: the case table of issue #433 (SRC-01..15, SCN-01..03,
//    DET-01..02) plus SRC-16 (#640), SRC-17 and SRC-18 (#701). Each test
//    name starts with its case id
//    and every case captures `<ID>-<step>` screenshots (SuiteBShots).
// 2. The status rule under test: any selected allergen the product contains
//    → Avoid; otherwise any selected allergen it may contain → Caution;
//    otherwise Safe if the product is verified, else Unchecked (#640). The
//    default filter level hides Avoid from lists. Every
//    status assertion also checks the DD-16 colour token.
// 3. Reset policy: the runner resets and seeds the local stack once per suite
//    (`supabase db reset` + `seed-e2e`). Suite B never writes to the
//    database (search, barcode lookup and anonymous sign-in only). Each case
//    resets local state (profile, search cache, scan history) with
//    `persona.applyTo` inside `E2eApp.launch`.
// 4. Run: `scripts/e2e/run.sh web suite_b_test.dart` (see
//    docs/testing/e2e-suites.md, also for Android on your own emulator).
// 5. Cases do not depend on each other and may run alone.
import 'package:app/models/allergen.dart';
import 'package:app/services/search_cache.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'support/fixtures/e2e_fixtures.dart';
import 'support/harness/e2e_app.dart';
import 'support/harness/e2e_backend.dart';
import 'support/harness/e2e_screenshots.dart';
import 'support/harness/e2e_share.dart';
import 'support/harness/e2e_shot.dart';
import 'support/harness/e2e_system.dart';
import 'support/harness/e2e_waits.dart';
import 'support/pages/add_product_page.dart';
import 'support/pages/main_shell_page.dart';
import 'support/pages/product_details_page.dart';
import 'support/pages/product_flow_page.dart';
import 'support/pages/scan_page.dart';
import 'support/pages/search_page.dart';
import 'support/suite_b/suite_b_queries.dart';
import 'support/suite_b/suite_b_shots.dart';

const _peanut = E2eAllergens.peanuts;
const _milk = E2eAllergens.dairy;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(E2eBackend.ensureInitialized);

  group('Search', () {
    testWidgets(
        'SRC-01 the series prefix lists every series product with its status '
        'while scrolling', (tester) async {
      const persona = E2ePersona.peanutMilkShowAll;
      await E2eApp.launch(tester, persona: persona);
      final search = SearchPage(tester);

      await search.open();
      await search.search(E2eSearch.seriesPrefix);
      // The backend decides the order, so only the first rows' kind is fixed.
      expect(search.builtNames, isNotEmpty);
      expect(
        search.builtNames,
        everyElement(startsWith(E2eSearch.seriesPrefix)),
      );
      await takeShot(tester, SuiteBShots.src01Results);

      FixtureProduct? deepest;
      var deepestOffset = 0.0;
      for (final p in E2eProducts.searchSeries) {
        await search.scrollTo(p);
        search.expectRowStatus(p, persona.expectedStatus(p).appStatus);
        if (search.scrollOffset > deepestOffset) {
          deepest = p;
          deepestOffset = search.scrollOffset;
        }
      }
      expect(deepestOffset, greaterThan(0));
      await search.scrollTo(deepest!);
      await takeShot(tester, SuiteBShots.src01Scrolled);
    });

    // active-search-results §4.4/§6.4, glossary #product-row Variant B, DD-3.
    testWidgets(
        'SRC-01 (row copy) result rows carry the contextual status text and '
        'the DD-3 labels',
        (tester) async {
      await E2eApp.launch(tester, persona: E2ePersona.peanutMilkShowAll);
      final search = SearchPage(tester);

      await search.open();
      await search.search(SuiteBQueries.statusMix);
      for (final (p, copy) in [
        (E2eProducts.unselectedOnly, 'בטוח לצריכה'),
        (E2eProducts.mayContainMilk, 'חשש ל${_milk.nameHe}'),
        (E2eProducts.containsPeanutMayContainMilk, 'מכיל ${_peanut.nameHe}'),
      ]) {
        await search.scrollTo(p);
        search.expectRowText(p, copy);
      }
      expect(
        search.rowStatusLabel(E2eProducts.containsPeanutMayContainMilk).data,
        SearchPage.pillLabels[AllergenStatus.avoid],
      );
      await takeShot(tester, SuiteBShots.src01RowCopy);
    });

    testWidgets(
        'SRC-02 Latin and mixed Hebrew/Latin queries find the bidi product, '
        'rendered verbatim in RTL', (tester) async {
      await E2eApp.launch(tester, persona: E2ePersona.peanutMilkShowAll);
      final search = SearchPage(tester);
      const p = E2eProducts.mixedBidi;

      await search.open();
      for (final (query, shot) in [
        (SuiteBQueries.latin, SuiteBShots.src02Latin),
        (p.nameHe, SuiteBShots.src02Mixed),
      ]) {
        await search.search(query);
        expect(search.row(p), findsOneWidget, reason: query);
        final name =
            find.descendant(of: search.row(p), matching: find.text(p.nameHe));
        expect(name, findsOneWidget, reason: query);
        expect(Directionality.of(tester.element(name)), TextDirection.rtl,
            reason: query);
        expect(
          find.descendant(
            of: search.row(p),
            matching: find.text(E2eBrands.englishName.nameHe),
          ),
          findsOneWidget,
          reason: query,
        );
        expect(tester.takeException(), isNull);
        await takeShot(tester, shot);
      }
    });

    testWidgets('SRC-03 a zero-result query shows the empty state',
        (tester) async {
      await E2eApp.launch(tester, persona: E2ePersona.peanutMilk);
      final search = SearchPage(tester);

      await search.open();
      await search.search(E2eSearch.zeroResultQuery);
      expect(search.text(SearchPage.emptyTitle), findsOneWidget);
      expect(search.text(SearchPage.emptyBody), findsOneWidget);
      expect(
        find.descendant(
          of: search.screen,
          matching: find.byIcon(Icons.search_off),
        ),
        findsOneWidget,
      );
      expect(search.cards, findsNothing);
      await takeShot(tester, SuiteBShots.src03Empty);
    });

    testWidgets('SRC-04 the default filter hides Avoid products',
        (tester) async {
      await _expectFilter(
        tester,
        E2ePersona.peanutMilk,
        shown: {E2eProducts.unselectedOnly, E2eProducts.mayContainMilk},
        allowed: {AllergenStatus.safe, AllergenStatus.caution},
        shot: SuiteBShots.src04DefaultFilter,
      );
    });

    testWidgets(
        'SRC-05 show all lists Safe, Caution and Avoid in distinct colours',
        (tester) async {
      await _expectFilter(
        tester,
        E2ePersona.peanutMilkShowAll,
        shown: SuiteBQueries.statusMixFixtures.toSet(),
        allowed: AllergenStatus.values.toSet(),
        shot: SuiteBShots.src05ShowAll,
      );
      final search = SearchPage(tester);
      expect(
        {for (final s in AllergenStatus.values) search.statusToken(s)},
        hasLength(AllergenStatus.values.length),
      );
    });

    testWidgets('SRC-06 safe only lists only Safe products', (tester) async {
      await _expectFilter(
        tester,
        E2ePersona.safeOnly,
        shown: {E2eProducts.unselectedOnly},
        allowed: {AllergenStatus.safe},
        shot: SuiteBShots.src06SafeOnly,
      );
    });

    testWidgets(
        'SRC-17 the brand name, alone or with a word of the name in any '
        'order, finds its products, ignoring case (#701)', (tester) async {
      await E2eApp.launch(tester, persona: E2ePersona.peanutMilkShowAll);
      final search = SearchPage(tester);

      await search.open();
      await search.search(SuiteBQueries.brand);
      expect(
        (await search.collectRows()).keys.toSet(),
        {for (final p in SuiteBQueries.brandFixtures) p.id},
      );
      await takeShot(tester, SuiteBShots.src17Brand);

      for (final query in SuiteBQueries.nameAndBrand) {
        await search.search(query);
        expect(
          search.builtNames,
          [E2eProducts.noImage.nameHe],
          reason: query,
        );
      }
      await takeShot(tester, SuiteBShots.src17NameAndBrand);

      await search.search(SuiteBQueries.latinBrandLower);
      expect(
        (await search.collectRows()).keys.toSet(),
        {for (final p in SuiteBQueries.latinBrandFixtures) p.id},
      );
      await takeShot(tester, SuiteBShots.src17LowerCase);
    });

    testWidgets(
        'SRC-18 a typed barcode finds its product, and an unknown one offers '
        'to add it (#701)', (tester) async {
      await E2eApp.launch(tester, persona: E2ePersona.peanutMilkShowAll);
      final search = SearchPage(tester);

      await search.open();
      await search.search(E2eBarcodes.known);
      expect(search.builtNames, [E2eProducts.containsPeanut.nameHe]);
      search.expectRowStatus(E2eProducts.containsPeanut, AllergenStatus.avoid);
      await takeShot(tester, SuiteBShots.src18Barcode);

      await search.search(E2eBarcodes.unknown);
      expect(search.barcodeNotFound, findsOneWidget);
      expect(search.cards, findsNothing);
      await takeShot(tester, SuiteBShots.src18Unknown);

      // "הוספת המוצר": the wizard opens with the barcode filled in. Leaving
      // it untouched writes nothing and returns to the search overlay.
      await tester.tap(search.addProductAction);
      final wizard = AddProductPage(tester);
      await pumpUntilFound(tester, wizard.step(1));
      await settle(tester);
      expect(wizard.barcodeText, E2eBarcodes.unknown);

      await tester.tap(wizard.closeButton);
      await pumpUntilGone(tester, wizard.step(1));
      await settle(tester);
      expect(search.screen, findsOneWidget);
    });
  });

  group('Product details', () {
    const persona = E2ePersona.peanutMilkShowAll;

    testWidgets(
        'SRC-07 a product without allergens is Safe and lists the checked '
        'allergens', (tester) async {
      final d = await _openDetails(tester, persona, E2eProducts.noAllergens);

      _expectOnlyStatus(d, AllergenStatus.safe);
      d.expectPill(AllergenStatus.safe);
      expect(d.text(ProductDetailsPage.checkedHeading), findsOneWidget);
      expect(d.text(ProductDetailsPage.detectedHeading), findsNothing);
      d.expectChips(_peanut.nameHe, ChipStyle.display, count: 1);
      d.expectChips(_milk.nameHe, ChipStyle.display, count: 1);
      await takeShot(tester, SuiteBShots.src07Safe);
    });

    testWidgets(
        'SRC-08 may-contain milk is Caution with amber chips and an amber '
        'ingredients highlight', (tester) async {
      const p = E2eProducts.mayContainMilk;
      final d = await _openDetails(tester, persona, p);

      _expectOnlyStatus(d, AllergenStatus.caution);
      d.expectPill(AllergenStatus.caution);
      expect(d.text(ProductDetailsPage.checkedHeading), findsOneWidget);
      // Once under the detected allergens, once under the checked ones.
      d.expectChips(_milk.nameHe, ChipStyle.caution, count: 2);
      d.expectChips(_peanut.nameHe, ChipStyle.display, count: 1);
      await takeShot(tester, SuiteBShots.src08Caution);

      await d.expandIngredients();
      expect(d.highlighted(p.ingredients!, d.cautionHighlight), [_milk.nameHe]);
    });

    testWidgets(
        'SRC-09 contains peanut is Avoid with the red banner, a red chip and '
        'a red ingredients highlight', (tester) async {
      const p = E2eProducts.ingredientsHighlight;
      final d = await _openDetails(tester, persona, p);

      _expectOnlyStatus(d, AllergenStatus.avoid);
      d.expectAvoidBanner();
      expect(d.text(ProductDetailsPage.detectedHeading), findsOneWidget);
      d.expectChips(_peanut.nameHe, ChipStyle.detected, count: 1);
      expect(d.text(ProductDetailsPage.checkedHeading), findsNothing);
      await takeShot(tester, SuiteBShots.src09Avoid);

      await d.expandIngredients();
      expect(d.highlighted(p.ingredients!, d.avoidRed), [_peanut.nameHe]);
      await takeShot(tester, SuiteBShots.src09Ingredients);
    });

    testWidgets(
        'SRC-10 contains peanut + may-contain milk is Avoid (contains wins)',
        (tester) async {
      final d = await _openDetails(
        tester,
        persona,
        E2eProducts.containsPeanutMayContainMilk,
      );

      _expectOnlyStatus(d, AllergenStatus.avoid);
      d.expectAvoidBanner();
      d.expectChips(_peanut.nameHe, ChipStyle.detected, count: 1);
      d.expectChips(_milk.nameHe, ChipStyle.caution, count: 1);
      expect(d.text(ProductDetailsPage.checkedHeading), findsNothing);
      await takeShot(tester, SuiteBShots.src10ContainsWins);
    });

    testWidgets(
        'SRC-11 a product with only unselected allergens is Safe',
        (tester) async {
      final d = await _openDetails(tester, persona, E2eProducts.unselectedOnly);

      _expectOnlyStatus(d, AllergenStatus.safe);
      d.expectPill(AllergenStatus.safe);
      d.expectChips(E2eAllergens.sesame.nameHe, ChipStyle.display, count: 1);
      expect(d.text(ProductDetailsPage.checkedHeading), findsOneWidget);
      d.expectChips(_peanut.nameHe, ChipStyle.display, count: 1);
      d.expectChips(_milk.nameHe, ChipStyle.display, count: 1);
      await takeShot(tester, SuiteBShots.src11Unselected);
    });

    testWidgets(
        'SRC-12 (row) with no allergens selected the every-allergen product '
        'lists as Safe', (tester) async {
      const p = E2eProducts.everyAllergen;
      expect(E2ePersona.noAllergens.expectedStatus(p), FixtureStatus.safe);
      await E2eApp.launch(tester, persona: E2ePersona.noAllergens);
      final search = SearchPage(tester);

      await search.open();
      await search.search(p.nameHe);
      search.expectRowStatus(p, AllergenStatus.safe);
      expect(tester.takeException(), isNull);
      await takeShot(tester, SuiteBShots.src12Row);
    });

    testWidgets(
        'SRC-12 with no allergens selected even the every-allergen product is '
        'Safe',
        (tester) async {
      const p = E2eProducts.everyAllergen;
      expect(E2ePersona.noAllergens.expectedStatus(p), FixtureStatus.safe);
      final d = await _openDetails(tester, E2ePersona.noAllergens, p);

      _expectOnlyStatus(d, AllergenStatus.safe);
      d.expectPill(AllergenStatus.safe);
      for (final a in E2eAllergens.all) {
        d.expectChips(a.nameHe, ChipStyle.display, count: 1);
      }
      await takeShot(tester, SuiteBShots.src12EveryAllergen);
    });

    testWidgets(
        'SRC-16 a product nobody has checked is grey "לא נבדק", never Safe '
        '(#640)', (tester) async {
      const p = E2eProducts.unverified;
      expect(p.verified, isFalse);
      expect(persona.expectedStatus(p), FixtureStatus.unchecked);
      final d = await _openDetails(tester, persona, p);

      _expectOnlyStatus(d, AllergenStatus.unchecked);
      d.expectPill(AllergenStatus.unchecked);
      expect(d.text(ProductDetailsPage.checkedHeading), findsNothing);
      expect(
        find.descendant(of: d.screen, matching: find.textContaining('בטוח')),
        findsNothing,
      );
      await takeShot(tester, SuiteBShots.src16Unchecked);
    });

    testWidgets(
        'SRC-13 long, brandless and image-less products render without '
        'overflow', (tester) async {
      await E2eApp.launch(tester, persona: persona);
      final search = SearchPage(tester);
      final d = ProductDetailsPage(tester);
      await search.open();

      // Long name: kept inside its row (details: SRC-13 (long name details)).
      const long = E2eProducts.longHebrewName;
      await search.search(long.nameHe);
      _expectRowKeepsName(tester, search, long);
      expect(tester.takeException(), isNull);
      await takeShot(tester, SuiteBShots.src13LongNameRow);

      // No brand: no brand line in the row or on details.
      const noBrand = E2eProducts.noBrand;
      await search.search(noBrand.nameHe);
      for (final b in E2eBrands.all) {
        expect(
          find.descendant(
            of: search.row(noBrand),
            matching: find.text(b.nameHe),
          ),
          findsNothing,
          reason: b.key,
        );
      }
      await search.openRow(noBrand);
      for (final b in E2eBrands.all) {
        expect(d.text(b.nameHe), findsNothing, reason: b.key);
      }
      expect(tester.takeException(), isNull);
      await takeShot(tester, SuiteBShots.src13NoBrand);
      await d.tapBack();

      // No image: the details placeholder.
      const noImage = E2eProducts.noImage;
      expect(noImage.imageUrl, isNull);
      await search.search(noImage.nameHe);
      await search.openRow(noImage);
      expect(d.imagePlaceholder, findsOneWidget);
      expect(tester.takeException(), isNull);
      await takeShot(tester, SuiteBShots.src13NoImage);
    });

    testWidgets(
        'SRC-13 (long name details) the long name wraps on details without '
        'overflow',
        (tester) async {
      const long = E2eProducts.longHebrewName;
      final d = await _openDetails(tester, persona, long);

      final title = d.text(long.nameHe);
      final style = tester.widget<Text>(title).style!;
      expect(tester.getSize(title).height, greaterThan(style.fontSize! * 2));
      expect(tester.getSize(title).width,
          lessThanOrEqualTo(tester.getSize(d.screen).width));
      expect(tester.takeException(), isNull);
      await takeShot(tester, SuiteBShots.src13LongName);
    });

    // Glossary #product-row: the no-image thumbnail is Icons.fastfood.
    testWidgets(
        'SRC-13 (row placeholder) an image-less row shows the glossary '
        'placeholder',
        (tester) async {
      await E2eApp.launch(tester, persona: persona);
      final search = SearchPage(tester);
      const p = E2eProducts.noImage;

      await search.open();
      await search.search(p.nameHe);
      expect(
        find.descendant(of: search.row(p), matching: find.byIcon(Icons.fastfood)),
        findsOneWidget,
      );
      await takeShot(tester, SuiteBShots.src13RowPlaceholder);
    });
  });

  group('Search cache', () {
    const persona = E2ePersona.peanutMilk;
    // A product with an allergen link (listed under the default filter), so a
    // link lost on the cache round trip turns the row Safe and fails SRC-14.
    const p = E2eProducts.mayContainMilk;

    testWidgets(
        'SRC-14 with the backend down a fresh cached query still shows its '
        'results', (tester) async {
      expect(persona.expectedStatus(p), FixtureStatus.caution);
      final app = await E2eApp.launch(tester, persona: persona);
      final search = SearchPage(tester);
      await _warmCacheThenGoDown(app, search, p);

      // The clock has not moved: the entry is within the cache TTL.
      await search.search(p.nameHe);
      expect(search.row(p), findsOneWidget);
      expect(search.text(SearchPage.errorTitle), findsNothing);
      expect(search.text(SearchPage.offlineBanner), findsOneWidget);
      search.expectRowStatus(p, persona.expectedStatus(p).appStatus);
      expect(tester.takeException(), isNull);
      await takeShot(tester, SuiteBShots.src14Cached);
    });

    testWidgets(
        'SRC-15 with the backend down a stale cache shows the error state, '
        'and retry recovers', (tester) async {
      final app = await E2eApp.launch(tester, persona: persona);
      final search = SearchPage(tester);
      await _warmCacheThenGoDown(
        app,
        search,
        p,
        advanceBy: SearchCache.staleThreshold + const Duration(minutes: 1),
      );

      await search.search(p.nameHe);
      expect(search.row(p), findsNothing);
      expect(search.text(SearchPage.errorTitle), findsOneWidget);
      expect(search.retryButton, findsOneWidget);
      expect(tester.takeException(), isNull);
      await takeShot(tester, SuiteBShots.src15Error);

      E2eBackend.network.comeBack();
      await search.tapRetry();
      expect(search.row(p), findsOneWidget);
      expect(search.text(SearchPage.errorTitle), findsNothing);
      await takeShot(tester, SuiteBShots.src15Recovered);
    });
  });

  group('Scan', () {
    const persona = E2ePersona.peanutMilk;
    const p = E2eProducts.containsPeanut;

    testWidgets(
        'SCN-01 scanning a known barcode opens the product and lists it under '
        'recent scans', (tester) async {
      expect(p.barcode, E2eBarcodes.known);
      final app = await E2eApp.launch(tester, persona: persona);
      final scan = ScanPage(app);
      final details = ProductDetailsPage(tester);

      await scan.open();
      expect(scan.recentHeadingText, findsOneWidget);
      expect(scan.recentEmpty, findsOneWidget);

      await ProductFlowPage(app).openByBarcode(E2eBarcodes.known);
      expect(details.text(p.nameHe), findsOneWidget);

      await details.tapBack();
      await scan.waitForRecentScan(p);
      expect(scan.recentEmpty, findsNothing);
      await takeShot(tester, SuiteBShots.scn01Recent);
    });

    testWidgets(
        'SCN-01 (status) a scanned contains-peanut product is Avoid on details '
        'and in recent scans',
        (tester) async {
      expect(p.barcode, E2eBarcodes.known);
      final app = await E2eApp.launch(tester, persona: persona);
      final scan = ScanPage(app);
      final details = ProductDetailsPage(tester);

      await ProductFlowPage(app).openByBarcode(E2eBarcodes.known);
      _expectOnlyStatus(details, AllergenStatus.avoid);
      details.expectAvoidBanner();
      await takeShot(tester, SuiteBShots.scn01DetailsAvoid);

      await details.tapBack();
      await scan.waitForRecentScan(p);
      expect(scan.recentStatus, AllergenStatus.avoid);
      await takeShot(tester, SuiteBShots.scn01RecentAvoid);
    });

    testWidgets(
        'SCN-02 an unknown barcode offers to add the product, and the wizard '
        'returns to the Scan tab', (tester) async {
      final app = await E2eApp.launch(tester, persona: persona);
      final scan = ScanPage(app);

      await scan.open();
      await scan.inject(E2eBarcodes.unknown);
      await pumpUntilFound(tester, scan.notFoundSheet);
      await settle(tester);

      // search-scan.md §7.9 (#643): the sheet names the barcode and offers
      // both actions; a not-found is never the lookup-error SnackBar.
      expect(
          find.descendant(
              of: scan.notFoundSheet,
              matching: find.text(E2eBarcodes.unknown)),
          findsOneWidget);
      expect(scan.addProductAction, findsOneWidget);
      expect(scan.scanAgainAction, findsOneWidget);
      expect(scan.snack(ScanPage.lookupErrorSnack), findsNothing);
      expect(ProductDetailsPage(tester).screen, findsNothing);
      expect(MainShellPage(tester).selectedTab, 1);
      expect(tester.takeException(), isNull);
      await takeShot(tester, SuiteBShots.scn02NotFound);

      // "הוספת המוצר": the wizard opens with the barcode filled in.
      await tester.tap(scan.addProductAction);
      final wizard = AddProductPage(tester);
      await pumpUntilFound(tester, wizard.step(1));
      await settle(tester);
      expect(wizard.barcodeText, E2eBarcodes.unknown);

      // Leaving the untouched wizard asks nothing and lands on Scan.
      await tester.tap(wizard.closeButton);
      await pumpUntilGone(tester, wizard.step(1));
      await settle(tester);
      expect(MainShellPage(tester).selectedTab, 1);
      expect(scan.recentEmpty, findsOneWidget);

      // Scanning works again; "סריקה נוספת" closes the sheet.
      await scan.inject(E2eBarcodes.unknown);
      await pumpUntilFound(tester, scan.notFoundSheet);
      await settle(tester);
      await tester.tap(scan.scanAgainAction);
      await pumpUntilGone(tester, scan.notFoundSheet);
      expect(MainShellPage(tester).selectedTab, 1);
    });

    // Skipped: integration_test cannot drive native permission dialogs
    // (docs/testing/e2e-framework-decision.md), and E2EAppServices disables
    // the camera (#430), so the denied state is unreachable. Covered by
    // test/widgets/screens/search_scan_screen_test.dart.
    testWidgets(
        'SCN-03 a denied camera permission shows the denied state with retry',
        skip: true, (tester) async {
      final app = await E2eApp.launch(tester, persona: persona);
      await ScanPage(app).open();
      expect(find.widgetWithText(OutlinedButton, 'נסה שוב'), findsOneWidget);
      await takeShot(tester, SuiteBShots.scn03Denied);
    });
  });

  group('Details actions', () {
    const persona = E2ePersona.peanutMilk;

    testWidgets(
        'DET-01 (Android) share asks the OS to share the Hebrew name and '
        'barcode',
        skip: kIsWeb, (tester) async {
      const p = E2eProducts.noAllergens;
      await E2eApp.launch(tester, persona: persona);
      final shares = recordNativeShare(tester);
      final search = SearchPage(tester);
      final d = ProductDetailsPage(tester);

      await search.open();
      await search.search(p.nameHe);
      await search.openRow(p);
      await d.tapShare();
      await pumpUntil(
        tester,
        () => shares.isNotEmpty,
        reason: 'native share request',
      );

      expect(shares.single.method, 'share');
      final text = (shares.single.arguments as Map)['text'] as String;
      expect(text, contains(p.nameHe));
      expect(text, contains(p.barcode));
      await settle(tester);
      expect(find.text(ProductDetailsPage.copiedToast), findsNothing);
      await takeShot(tester, SuiteBShots.det01Native);
    });

    // Web only (Android is DET-01 (Android)). Headless Chrome may deny the
    // clipboard write, so either fallback toast passes; #501 was no toast and
    // an uncaught PlatformException.
    testWidgets(
        'DET-01 (web) share without the Web Share API falls back to the '
        'clipboard and always shows a toast',
        skip: !kIsWeb, (tester) async {
      const p = E2eProducts.noAllergens;
      await E2eApp.launch(tester, persona: persona);
      final search = SearchPage(tester);
      final d = ProductDetailsPage(tester);

      await search.open();
      await search.search(p.nameHe);
      await search.openRow(p);
      await d.tapShare();
      // The clipboard itself is not read (headless Chrome permission prompt).
      await pumpUntilFound(tester, d.shareFallbackToast);
      expect(tester.takeException(), isNull);
      await takeShot(tester, SuiteBShots.det01Clipboard);
    });

    testWidgets(
        'DET-02 back from details keeps the query and the scroll position',
        (tester) async {
      final target = E2eProducts.searchSeries[7];
      await E2eApp.launch(tester, persona: persona);
      final search = SearchPage(tester);

      await search.open();
      await search.search(E2eSearch.seriesPrefix);
      await search.scrollTo(target);
      final offset = search.scrollOffset;
      expect(offset, greaterThan(0));

      await search.openRow(target);
      await ProductDetailsPage(tester).tapBack();

      expect(search.screen, findsOneWidget);
      expect(search.query, E2eSearch.seriesPrefix);
      expect(search.scrollOffset, moreOrLessEquals(offset, epsilon: 1));
      expect(search.row(target).hitTestable(), findsOneWidget);
      await takeShot(tester, SuiteBShots.det02Back);
    });
  });
}

/// Launches [persona], finds [p] through the search UI (asserting its row
/// status on the way) and opens its details.
Future<ProductDetailsPage> _openDetails(
  WidgetTester tester,
  E2ePersona persona,
  FixtureProduct p,
) async {
  await E2eApp.launch(tester, persona: persona);
  final search = SearchPage(tester);
  await search.open();
  await search.search(p.nameHe);
  search.expectRowStatus(p, persona.expectedStatus(p).appStatus);
  await search.openRow(p);
  final details = ProductDetailsPage(tester);
  expect(details.text(p.nameHe), findsOneWidget);
  return details;
}

/// Searches the status-mix query as [persona]: exactly the [shown] fixtures
/// are listed, each with its expected status, and every listed row (also the
/// base-seed one) has a status in [allowed].
Future<void> _expectFilter(
  WidgetTester tester,
  E2ePersona persona, {
  required Set<FixtureProduct> shown,
  required Set<AllergenStatus> allowed,
  required E2eShot shot,
}) async {
  await E2eApp.launch(tester, persona: persona);
  final search = SearchPage(tester);
  await search.open();
  await search.search(SuiteBQueries.statusMix);

  // The list is lazy: collect every row before asserting absence.
  final rows = await search.collectRows();
  for (final p in SuiteBQueries.statusMixFixtures) {
    final listed = shown.contains(p);
    expect(rows.containsKey(p.id), listed, reason: p.key);
    if (listed) {
      await search.scrollTo(p);
      search.expectRowStatus(p, persona.expectedStatus(p).appStatus);
    }
  }
  expect(rows.values, isNotEmpty);
  expect(rows.values, everyElement(isIn(allowed)));
  await search.scrollToTop();
  await takeShot(tester, shot);
}

/// [p]'s name is rendered once and lies inside its row.
void _expectRowKeepsName(
  WidgetTester tester,
  SearchPage search,
  FixtureProduct p,
) {
  final name =
      find.descendant(of: search.row(p), matching: find.text(p.nameHe));
  expect(name, findsOneWidget);
  final nameRect = tester.getRect(name);
  final rowRect = tester.getRect(search.row(p));
  expect(nameRect.left, greaterThanOrEqualTo(rowRect.left - 0.5));
  expect(nameRect.right, lessThanOrEqualTo(rowRect.right + 0.5));
  expect(nameRect.bottom, lessThanOrEqualTo(rowRect.bottom + 0.5));
}

/// Details shows [s] and neither of the other two statuses.
void _expectOnlyStatus(ProductDetailsPage d, AllergenStatus s) {
  for (final other in AllergenStatus.values) {
    expect(d.status(other), other == s ? findsOneWidget : findsNothing,
        reason: '$other');
  }
}

/// The shared SRC-14/15 warm-up: cache [p]'s results, leave the overlay, take
/// the backend down ([advanceBy] moves the injected clock first) and reopen
/// the overlay, whose initial load now fails (proving the backend is down).
Future<void> _warmCacheThenGoDown(
  E2eApp app,
  SearchPage search,
  FixtureProduct p, {
  Duration? advanceBy,
}) async {
  final tester = app.tester;
  await search.open();
  await search.search(p.nameHe);
  expect(search.row(p), findsOneWidget);
  await pressSystemBack(tester);
  expect(search.screen, findsNothing);

  E2eBackend.network.goDown();
  addTearDown(E2eBackend.network.comeBack);
  if (advanceBy != null) app.services.clock.advance(advanceBy);
  await search.open();
  expect(search.text(SearchPage.errorTitle), findsOneWidget);
}
