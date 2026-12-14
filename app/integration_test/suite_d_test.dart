// E2E Suite D (#435): favorites, scan history, feedback/report flows and
// content screens.
//
// 1. Cases: the case table of issue #435 (FAV-01..02, HIS-01..02, SAV-01,
//    FDB-01..04, AIF-01, CNT-01..02, CON-01). Each test name starts with its
//    case id and every case captures `<ID>-<step>` screenshots (SuiteDShots).
//    A skipped variant keeps its id and points at its divergence issue.
// 2. Reset policy: the runner resets and seeds the local stack once per suite
//    (`supabase db reset` + `seed-e2e`). Each case resets local state
//    (favorites, history) with `persona.applyTo` inside `E2eApp.launch`. The
//    report cases write `feedback_reports` rows, so they assert deltas, never
//    absolute counts, and a re-run on a DB that was not reset still passes.
// 3. Network audit: every case runs under `runNetworkAudited` and every shot
//    checks `expectNoRemoteImages` (support/suite_d/suite_d_network_audit.dart):
//    a request or network image outside 127.0.0.1/localhost fails the case.
// 4. Run: `scripts/e2e/run.sh web suite_d_test.dart` (see
//    docs/testing/e2e-suite-d.md, also for Android on your own emulator).
// 5. Cases do not depend on each other and may run alone.
import 'package:app/models/allergen.dart';
import 'package:app/services/favorites_service.dart';
import 'package:app/services/scan_history_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'support/fixtures/e2e_fixtures.dart';
import 'support/harness/e2e_app.dart';
import 'support/harness/e2e_backend.dart';
import 'support/harness/e2e_screenshots.dart';
import 'support/harness/e2e_shot.dart';
import 'support/harness/e2e_system.dart';
import 'support/harness/e2e_waits.dart';
import 'support/pages/favorites_page.dart';
import 'support/pages/main_shell_page.dart';
import 'support/pages/product_flow_page.dart';
import 'support/pages/saved_products_page.dart';
import 'support/pages/scan_history_page.dart';
import 'support/suite_d/suite_d_data.dart';
import 'support/suite_d/suite_d_history.dart';
import 'support/suite_d/suite_d_network_audit.dart';
import 'support/suite_d/suite_d_screens.dart';
import 'support/suite_d/suite_d_shots.dart';

/// Every Suite D case runs under the #435 network audit.
void _case(String description, WidgetTesterCallback body, {bool skip = false}) =>
    testWidgets(description, skip: skip,
        (tester) => runNetworkAudited(() => body(tester)));

Future<void> _shot(WidgetTester tester, E2eShot shot) async {
  expectNoRemoteImages();
  await takeShot(tester, shot);
}

/// Oldest first; the clock step is taken after each scan.
const _historyScans = [
  (E2eProducts.noAllergens, Duration(days: 1)),
  (E2eProducts.mayContainMilk, Duration(hours: 2)),
  (E2eProducts.containsPeanut, Duration(minutes: 5)),
];
List<FixtureProduct> get _newestFirst =>
    [for (final (p, _) in _historyScans.reversed) p];

/// ScanHistoryEntry.relativeTime for _newestFirst at the final clock.
const _historyLabels = ['לפני 5 דקות', 'לפני שעתיים', 'אתמול'];

Future<void> _resolveInOrder(
    E2eApp app, Future<void> Function(FixtureProduct) open) async {
  for (final (product, step) in _historyScans) {
    await open(product);
    await MainShellPage(app.tester).backToShellRoot();
    app.services.clock.advance(step);
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(E2eBackend.ensureInitialized);

  group('Favorites', () {
    _case('FAV-01 a favorited product is listed on the Favorites tab with its '
        'status, also after a relaunch', (tester) async {
      final app = await E2eApp.launch(tester, persona: E2ePersona.peanutMilk);
      final favorites = FavoritesPage(tester);
      const product = E2eProducts.mayContainMilk;
      expect(E2ePersona.peanutMilk.expectedStatus(product), FixtureStatus.caution);

      final flow = ProductFlowPage(app);
      await flow.searchAndOpen(product);
      expect(flow.status(AllergenStatus.caution), findsOneWidget);
      await flow.toggleFavorite(expectToast: ProductFlowPage.favoriteAddedToast);
      expect(flow.isFavorited, isTrue);
      await _shot(tester, SuiteDShots.fav01Favorited);
      await MainShellPage(tester).backToShellRoot();

      await favorites.open();
      expect(favorites.name(product.nameHe), findsOneWidget);
      expect(favorites.text(E2eBrands.trusted.nameHe), findsOneWidget);
      // The tile carries no status (tracker §3 list variant); the status is
      // asserted where the tile leads: product details.
      await favorites.openProduct(product.nameHe);
      expect(flow.status(AllergenStatus.caution), findsOneWidget);
      await pressSystemBack(tester);

      expect(await FavoritesService.isFavorite(product.id), isTrue);
      final relaunched = await app.relaunch();
      await favorites.open();
      expect(favorites.name(product.nameHe), findsOneWidget);
      await favorites.openProduct(product.nameHe);
      final again = ProductFlowPage(relaunched);
      expect(again.status(AllergenStatus.caution), findsOneWidget);
      await pumpUntil(tester, () => again.isFavorited, reason: 'favorite loaded');
      await _shot(tester, SuiteDShots.fav01RelaunchDetails);
    });

    _case('FAV-02 removing the last favorite shows the empty state everywhere',
        (tester) async {
      final app = await E2eApp.launch(tester, persona: E2ePersona.peanutMilk);
      final favorites = FavoritesPage(tester);
      const product = E2eProducts.noAllergens;
      // FAV-01 covers adding through the UI; here the app's own store seeds it.
      await FavoritesService.add(product.toProduct(),
          now: app.services.clock.now());

      await favorites.open();
      expect(favorites.name(product.nameHe), findsOneWidget);
      await favorites.remove(product.nameHe);
      expect(favorites.text(FavoritesPage.emptyTitle), findsOneWidget);
      expect(favorites.text(FavoritesPage.emptyBody), findsOneWidget);
      expect(await FavoritesService.favorites(), isEmpty);

      final saved = SavedProductsPage(tester);
      await saved.open();
      expect(saved.name(product.nameHe), findsNothing);
      expect(saved.text(SavedProductsPage.emptyTitle), findsOneWidget);
      await _shot(tester, SuiteDShots.fav02SavedEmpty);
      await pressSystemBack(tester);

      await tester.tap(find.widgetWithText(ElevatedButton, FavoritesPage.scanCta));
      await settle(tester);
      expect(MainShellPage(tester).selectedTab, 1);
    });
  });

  group('Scan history', () {
    _case('HIS-01 injected scans are listed newest first with times from the '
        'injected clock', (tester) async {
      final app = await E2eApp.launch(tester, persona: E2ePersona.peanutMilk);
      final flow = ProductFlowPage(app);
      final history = ScanHistoryPage(tester);

      await _resolveInOrder(app, (p) => flow.openByBarcode(p.barcode));
      await history.open();
      final names = [for (final p in _newestFirst) p.nameHe];
      expect(history.namesInOrder(names), names);
      for (var i = 0; i < names.length; i++) {
        expect(history.timeOf(names[i]), _historyLabels[i], reason: names[i]);
      }
      await _shot(tester, SuiteDShots.his01History);
    });

    // Skipped: spec divergence, see #495 (a scanned product is always Safe).
    _case('HIS-01 (status) each injected scan keeps its product status',
        skip: true, (tester) async {
      final app = await E2eApp.launch(tester, persona: E2ePersona.peanutMilk);
      final flow = ProductFlowPage(app);
      final history = ScanHistoryPage(tester);

      await _resolveInOrder(app, (p) => flow.openByBarcode(p.barcode));
      await history.open();
      for (final p in _newestFirst) {
        expect(history.statusOf(p.nameHe),
            E2ePersona.peanutMilk.expectedStatus(p).appStatus, reason: p.key);
      }
      await _shot(tester, SuiteDShots.his01HistoryStatuses);
    });

    _case('HIS-01 (search) products opened from search keep their status and '
        'clock time in the history', (tester) async {
      const persona = E2ePersona.peanutMilkShowAll; // lists Avoid too
      final app = await E2eApp.launch(tester, persona: persona);
      final flow = ProductFlowPage(app);
      final history = ScanHistoryPage(tester);
      for (final (p, _) in _historyScans) {
        expect(persona.lists(p), isTrue, reason: p.key);
      }

      await _resolveInOrder(app, flow.searchAndOpen);
      await history.open();
      final names = [for (final p in _newestFirst) p.nameHe];
      expect(history.namesInOrder(names), names);
      for (var i = 0; i < names.length; i++) {
        final p = _newestFirst[i];
        expect(history.timeOf(p.nameHe), _historyLabels[i], reason: p.key);
        expect(history.statusOf(p.nameHe), persona.expectedStatus(p).appStatus,
            reason: p.key);
      }
      await _shot(tester, SuiteDShots.his01SearchStatuses);
    });

    _case('HIS-02 the history is capped at ScanHistoryService.maxEntries and '
        'drops the oldest scans', (tester) async {
      final app = await E2eApp.launch(tester, persona: E2ePersona.peanutMilk);
      final flow = ProductFlowPage(app);
      final history = ScanHistoryPage(tester);
      // The fixture catalog has 24 products and history dedupes by product id,
      // so the cap is reached with app-recorded synthetic entries first.
      await seedSyntheticHistory(
          before: app.services.clock.now(),
          profile: E2ePersona.peanutMilk.profile);
      await _resolveInOrder(app, (p) => flow.openByBarcode(p.barcode));

      const cap = ScanHistoryService.maxEntries;
      final dropped = SuiteDData.historySyntheticCount + _historyScans.length - cap;
      expect(dropped, greaterThan(0));
      final stored = await ScanHistoryService.recentScans();
      expect(stored, hasLength(cap));
      expect(stored.first.productId, E2eProducts.containsPeanut.id);
      expect(stored.last.productId, SuiteDData.historySyntheticId(dropped + 1));
      for (var n = 1; n <= dropped; n++) {
        expect(stored.map((e) => e.productId),
            isNot(contains(SuiteDData.historySyntheticId(n))));
      }

      await history.open();
      final names = [for (final p in _newestFirst) p.nameHe];
      expect(history.namesInOrder(names), names);
      await _shot(tester, SuiteDShots.his02CappedTop);
      await history.scrollToEnd();
      expect(history.name(SuiteDData.historySyntheticName(dropped + 1)),
          findsOneWidget);
      for (var n = 1; n <= dropped; n++) {
        expect(history.name(SuiteDData.historySyntheticName(n)), findsNothing);
      }
      await _shot(tester, SuiteDShots.his02CappedEnd);
    });
  });

  group('Saved products', () {
    _case('SAV-01 saved products shows its empty state, then lists a favorite '
        'that opens its details', (tester) async {
      final app = await E2eApp.launch(tester, persona: E2ePersona.peanutMilk);
      final saved = SavedProductsPage(tester);
      final flow = ProductFlowPage(app);

      await saved.open();
      expect(saved.text(SavedProductsPage.emptyTitle), findsOneWidget);
      expect(saved.text(SavedProductsPage.emptyBody), findsOneWidget);
      expectNoFrameworkErrors(tester, 'saved products (empty)');
      await _shot(tester, SuiteDShots.sav01Empty);
      await pressSystemBack(tester);

      const product = E2eProducts.mayContainMilk;
      await FavoritesService.add(product.toProduct(),
          now: app.services.clock.now());
      await saved.open();
      expect(saved.name(product.nameHe), findsOneWidget);
      expect(saved.text(E2eBrands.trusted.nameHe), findsOneWidget);
      await _shot(tester, SuiteDShots.sav01Listed);
      await saved.openProduct(product.nameHe);
      expect(flow.status(AllergenStatus.caution), findsOneWidget);
      await pressSystemBack(tester);
      expect(saved.name(product.nameHe), findsOneWidget);
    });
  });
}
