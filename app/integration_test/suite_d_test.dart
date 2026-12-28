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
//    They read those rows with the service-role harness client (`E2eDb`):
//    row level security (#607) hides reports from the app's own session.
// 3. Network audit: every case runs under `runNetworkAudited` and every shot
//    checks `expectNoRemoteImages` (support/suite_d/suite_d_network_audit.dart):
//    a request or network image outside 127.0.0.1/localhost fails the case.
//    AUDIT-01 (not a #435 case) proves on the live binding that the audit
//    also sees requests made from widget lifecycle code.
// 4. Run: `scripts/e2e/run.sh web suite_d_test.dart` (see
//    docs/testing/e2e-suite-d.md, also for Android on your own emulator).
// 5. Cases do not depend on each other and may run alone.
import 'package:app/e2e/recording_github_backend.dart';
import 'package:app/e2e/scripted_ai_chat_session.dart';
import 'package:app/models/allergen.dart';
import 'package:app/screens/about_screen.dart';
import 'package:app/screens/app_preferences_screen.dart';
import 'package:app/screens/drawer_user_screen.dart';
import 'package:app/screens/help_tips_screen.dart';
import 'package:app/screens/product_details.dart';
import 'package:app/screens/settings_screen.dart';
import 'package:app/screens/weekly_tip_screen.dart';
import 'package:app/services/contact_mail.dart';
import 'package:app/services/favorites_service.dart';
import 'package:app/services/issue_ai_service.dart';
import 'package:app/services/scan_history_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'support/fixtures/e2e_fixtures.dart';
import 'support/harness/e2e_app.dart';
import 'support/harness/e2e_backend.dart';
import 'support/harness/e2e_db.dart';
import 'support/harness/e2e_screenshots.dart';
import 'support/harness/e2e_shot.dart';
import 'support/harness/e2e_system.dart';
import 'support/harness/e2e_waits.dart';
import 'support/pages/ai_feedback_page.dart';
import 'support/pages/contact_page.dart';
import 'support/pages/favorites_page.dart';
import 'support/pages/help_center_page.dart';
import 'support/pages/main_shell_page.dart';
import 'support/pages/product_flow_page.dart';
import 'support/pages/report_issue_page.dart';
import 'support/pages/saved_products_page.dart';
import 'support/pages/scan_history_page.dart';
import 'support/pages/settings_page.dart';
import 'support/suite_d/suite_d_audit_probe.dart';
import 'support/suite_d/suite_d_data.dart';
import 'support/suite_d/suite_d_db.dart';
import 'support/suite_d/suite_d_history.dart';
import 'support/suite_d/suite_d_network_audit.dart';
import 'support/suite_d/suite_d_screens.dart';
import 'support/suite_d/suite_d_shots.dart';
import 'support/suite_d/suite_d_url_launcher.dart';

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

  group('Network audit', () {
    // Not a #435 case: proves on the live binding that the audit every case
    // runs under can fail. A host test cannot, because test/'s
    // flutter_test_config.dart installs the automated binding, which builds
    // widgets in the caller's zone.
    testWidgets('AUDIT-01 the audit blocks and records requests made from '
        'widget lifecycle code, and lifecycle code outside it gets a real '
        'client', (tester) async {
      final audited = EgressProbeLog();
      final blocked = await auditNetwork(() async {
        await tester.pumpWidget(EgressProbe(log: audited));
        await pumpUntil(tester, () => audited.allSettled,
            reason: 'every probe request to settle');
      });
      for (final site in ProbeSite.values) {
        expect(audited.clients[site], isA<AuditingHttpClient>(),
            reason: site.name);
      }
      expect(blocked.toSet(), {for (final s in ProbeSite.values) s.uri});

      // The same probe fails a case that runs under runNetworkAudited. (Not
      // expectLater: it would run while the body's pumpWidget is still
      // pending, which TestAsyncUtils rejects.)
      final failing = EgressProbeLog();
      TestFailure? failure;
      try {
        await runNetworkAudited(() async {
          await tester.pumpWidget(EgressProbe(key: UniqueKey(), log: failing));
          await pumpUntil(tester, () => failing.allSettled,
              reason: 'every probe request to settle');
        });
      } on TestFailure catch (e) {
        failure = e;
      }
      expect(failure?.message, contains('E2E network audit (#435)'));

      final outside = EgressProbeLog();
      await tester.pumpWidget(
          EgressProbe(key: UniqueKey(), log: outside, send: false));
      await pumpUntil(tester, () => outside.allClientsSeen,
          reason: 'every probe client outside the audit');
      for (final site in ProbeSite.values) {
        expect(outside.clients[site], isNot(isA<AuditingHttpClient>()),
            reason: site.name);
      }
    });
  });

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

    _case('HIS-01 (status) each injected scan keeps its product status',
        (tester) async {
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

  group('Product report', () {
    // The Avoid fixture, opened through the scan path: peanutMilk's default
    // filter hides Avoid from lists. The FDB cases assert the report flow only.
    const product = E2eProducts.containsPeanut;

    // Only admins may read reports (#607), so the cases read feedback_reports
    // with the service-role harness client. It needs the service-role key
    // define that scripts/e2e/run.sh passes (docs/testing/e2e-runner.md).
    late E2eDb db;
    late SuiteDDb reports;

    setUpAll(() async {
      db = E2eDb.open();
      reports = SuiteDDb(db);
      // An admin session could read reports; FDB-03's RLS check needs a
      // plain one.
      await db.setAdmin(await E2eDb.appUid(), isAdmin: false);
    });
    tearDownAll(() => db.dispose());

    _case('FDB-01 the report screen shows the product context card and '
        'preselects allergens_wrong', (tester) async {
      final app = await E2eApp.launch(tester, persona: E2ePersona.peanutMilk);
      final report = ReportIssuePage(tester);
      expect(E2ePersona.peanutMilk.expectedStatus(product), FixtureStatus.avoid);

      await ProductFlowPage(app).openByBarcode(product.barcode);
      await ProductFlowPage(app).openReport();
      expect(report.text(ReportIssuePage.title), findsOneWidget);
      expect(report.text(product.nameHe), findsOneWidget); // §4.2
      expect(report.text(product.barcode), findsOneWidget); // §4.2
      expect(report.isChipSelected('allergens_wrong'), isTrue); // §6.2/§7.7
      for (final key in ['ingredients_wrong', 'image_mismatch', 'other']) {
        expect(report.isChipSelected(key), isFalse, reason: key);
      }
      await _shot(tester, SuiteDShots.fdb01Report);
    });

    _case('FDB-02 submitting an ingredients report shows success and stores '
        'one feedback_reports row', (tester) async {
      final app = await E2eApp.launch(tester, persona: E2ePersona.peanutMilk);
      final report = ReportIssuePage(tester);
      final before = await reports.feedbackRows(product.id);

      await ProductFlowPage(app).openByBarcode(product.barcode);
      await ProductFlowPage(app).openReport();
      await report.chooseChip('ingredients_wrong');
      expect(report.isChipSelected('ingredients_wrong'), isTrue);
      expect(report.isChipSelected('allergens_wrong'), isFalse);
      await report.enterDetails(SuiteDData.reportDetails);
      await report.submit();
      await pumpUntilFound(tester, find.text(ReportIssuePage.successHeadline));
      // Let the replaced route finish its exit transition.
      await settle(tester);
      expect(report.screen, findsNothing); // §5.5 pushReplacement
      await _shot(tester, SuiteDShots.fdb02Success);

      final rows = await reports.feedbackRows(product.id);
      expect(rows, hasLength(before.length + 1));
      expect(
        rows.where((r) =>
            r['type'] == 'ingredients_wrong' &&
            r['message'] == SuiteDData.reportDetails),
        hasLength(before.where((r) =>
                r['type'] == 'ingredients_wrong' &&
                r['message'] == SuiteDData.reportDetails).length +
            1),
      );
      // A product report goes to the database only: no Gemini session and no
      // GitHub issue (the #430 fakes record nothing).
      expect(app.services.gitHub.issues, isEmpty);
      expect(app.services.lastAiSession, isNull);
    });

    _case('FDB-03 cancel pops back to the details without storing a report',
        (tester) async {
      final app = await E2eApp.launch(tester, persona: E2ePersona.peanutMilk);
      final report = ReportIssuePage(tester);
      // Positive control: the reader must see a stored row, or the "no row"
      // check below could not fail.
      final control = (await reports.feedbackRows(product.id)).length;
      await SuiteDDb.insertControlRow(
          product.id, SuiteDData.reportControlMessage);
      final before = await reports.feedbackRows(product.id);
      expect(before, hasLength(control + 1));
      // #607: the app's anonymous session stored that row but cannot read
      // any report back.
      expect(await SuiteDDb.rowsVisibleToApp(product.id), isEmpty);

      await ProductFlowPage(app).openByBarcode(product.barcode);
      await ProductFlowPage(app).openReport();
      await report.chooseChip('other');
      await report.enterDetails(SuiteDData.reportDetails);
      await _shot(tester, SuiteDShots.fdb03Filled);
      await report.cancel(); // §5.6
      expect(find.byType(ProductDetailsScreen), findsOneWidget);
      expect(find.text(ReportIssuePage.successHeadline), findsNothing);
      expect(await reports.feedbackRows(product.id), hasLength(before.length));
      expect(app.services.gitHub.issues, isEmpty);
    });

    _case('FDB-04 with the backend stopped submit shows an error toast, stays '
        'on the form, and a retry succeeds', (tester) async {
      final app = await E2eApp.launch(tester, persona: E2ePersona.peanutMilk);
      final report = ReportIssuePage(tester);
      final before = await reports.feedbackRows(product.id);

      await ProductFlowPage(app).openByBarcode(product.barcode);
      await ProductFlowPage(app).openReport();
      await report.enterDetails(SuiteDData.reportDetails);
      E2eBackend.network.goDown();
      addTearDown(E2eBackend.network.comeBack);
      await report.submit();
      await pumpUntilFound(tester, find.text(ReportIssuePage.errorToast));
      expect(report.screen, findsOneWidget);
      expect(find.text(ReportIssuePage.successHeadline), findsNothing);
      await _shot(tester, SuiteDShots.fdb04Error);

      E2eBackend.network.comeBack();
      await report.submit();
      await pumpUntilFound(tester, find.text(ReportIssuePage.successHeadline));
      await _shot(tester, SuiteDShots.fdb04RetrySuccess);
      expect(await reports.feedbackRows(product.id),
          hasLength(before.length + 1));
    });
  });

  group('AI feedback', () {
    _case('AIF-01 the assistant renders the scripted Gemini turns and files '
        'the issue through the recording GitHub fake', (tester) async {
      final app = await E2eApp.launch(tester, persona: E2ePersona.peanutMilk);
      final help = HelpCenterPage(tester);
      final ai = AiFeedbackPage(tester);

      await help.open();
      await help.openAiFeedback();
      await ai.waitUntilReady();
      expect(ai.text(AiFeedbackPage.greeting), findsOneWidget);

      await ai.send(SuiteDData.aiFirstMessage,
          awaitText: ScriptedAiChatSession.clarifyingQuestion);
      await _shot(tester, SuiteDShots.aif01Question);

      final markdown = AiReply.parse(ScriptedAiChatSession.finalMarkdown).text;
      await ai.send(SuiteDData.aiSecondMessage,
          awaitText: AiFeedbackPage.summaryNote);
      expect(ai.text(markdown), findsOneWidget);
      await _shot(tester, SuiteDShots.aif01Final);
      expect(app.services.lastAiSession!.sentMessages,
          [SuiteDData.aiFirstMessage, SuiteDData.aiSecondMessage]);

      await ai.createIssue();
      expect(
          find.text(AiFeedbackPage.successBody(
              RecordingGitHubBackend.firstIssueNumber)),
          findsOneWidget);
      await _shot(tester, SuiteDShots.aif01Created);
      // Recorded by the in-memory fake (MockClient), never sent.
      final issue = app.services.gitHub.issues.single;
      expect(issue.uri, Uri.parse(
          'https://api.github.com/repos/Maortz/allergy-detector/issues'));
      expect(issue.title, ScriptedAiChatSession.finalIssueTitle);
      expect(issue.body, markdown);
      expect(issue.body,
          startsWith('# ${ScriptedAiChatSession.finalIssueTitle}\n'));

      await ai.closeSuccess();
      expect(help.screen, findsOneWidget);
    });
  });

  group('Contact', () {
    _case('CNT-01 the contact sheet has one address row that opens mailto:, no '
        'phone or hours rows, and points product mistakes to the product page',
        (tester) async {
      final launches = recordUrlLaunches();
      await E2eApp.launch(tester, persona: E2ePersona.peanutMilk);
      final help = HelpCenterPage(tester);
      final contact = ContactPage(tester);

      await help.open();
      await help.openContact();
      expect(contact.text(kContactEmail), findsOneWidget);
      for (final row in ContactPage.removedRows) {
        expect(contact.text(row), findsNothing, reason: row);
      }
      expect(contact.text(ContactPage.productMistakeNote), findsOneWidget);
      await _shot(tester, SuiteDShots.cnt01Contact);

      await contact.tapRow(ContactPage.emailRow);
      expect(launches.launched, ['mailto:$kContactEmail']);
      expect(contact.screen, findsOneWidget);
    });

    _case('CNT-02 the contact form validates on submit, then opens the mail app '
        'with the subject and message and claims nothing was sent',
        (tester) async {
      final launches = recordUrlLaunches();
      await E2eApp.launch(tester, persona: E2ePersona.peanutMilk);
      final help = HelpCenterPage(tester);
      final contact = ContactPage(tester);
      await help.open();
      await help.openContact();

      await contact.submit(); // §5.1 eager-enabled, §5.3 validates on submit
      expect(contact.errorCount, 2);
      expect(launches.launched, isEmpty);
      await _shot(tester, SuiteDShots.cnt02Errors);

      await contact.chooseSubject(SuiteDData.contactSubject);
      await contact.enterMessage(SuiteDData.contactMessage);
      await contact.submit();
      final mail = Uri.parse(launches.launched.single);
      expect(mail.scheme, 'mailto');
      expect(mail.path, kContactEmail);
      expect(mail.queryParameters, {
        'subject': SuiteDData.contactSubject,
        'body': SuiteDData.contactMessage,
      });
      expect(contact.form, findsOneWidget);
      expect(contact.text(ContactPage.oldSuccessTitle), findsNothing);
      expect(contact.text(SuiteDData.contactMessage), findsOneWidget);
      await _shot(tester, SuiteDShots.cnt02MailOpened);
    });

    _case('CNT-02 (mail unavailable) a launch nothing can open shows the '
        'fallback card and keeps the typed text', (tester) async {
      final launches = recordUrlLaunches(launches: false);
      await E2eApp.launch(tester, persona: E2ePersona.peanutMilk);
      final help = HelpCenterPage(tester);
      final contact = ContactPage(tester);
      await help.open();
      await help.openContact();

      await contact.chooseSubject(SuiteDData.contactSubject);
      await contact.enterMessage(SuiteDData.contactMessage);
      await contact.submit();
      expect(launches.launched, hasLength(1));
      await pumpUntilFound(tester, contact.mailFallback);
      expect(contact.text(ContactPage.mailUnavailableTitle), findsOneWidget);
      expect(contact.text(SuiteDData.contactMessage), findsOneWidget);
      expect(contact.text(ContactPage.oldSuccessTitle), findsNothing);
      await _shot(tester, SuiteDShots.cnt02MailUnavailable);
    });

    _case('CNT-02 (copy) inline errors use the contact-us.md §5.3 copy',
        (tester) async {
      await E2eApp.launch(tester, persona: E2ePersona.peanutMilk);
      final help = HelpCenterPage(tester);
      final contact = ContactPage(tester);
      await help.open();
      await help.openContact();
      await contact.submit();
      for (final error in ContactPage.specErrors) {
        expect(contact.text(error), findsOneWidget, reason: error);
      }
    });
  });

  group('Content screens', () {
    _case('CON-01 help center, help tips, weekly tip, about and app '
        'preferences render without errors and back returns', (tester) async {
      await E2eApp.launch(tester, persona: E2ePersona.peanutMilk);
      final shell = MainShellPage(tester);
      final help = HelpCenterPage(tester);

      await help.open(); // nav-drawer-user §3 row 5
      expect(find.text(HelpCenterPage.faqHeading), findsOneWidget);
      for (final q in HelpCenterPage.faqQuestions) {
        expect(find.text(q), findsOneWidget, reason: q);
      }
      await help.expandFaq(HelpCenterPage.faqQuestions.first);
      expect(find.text(HelpCenterPage.firstAnswer), findsOneWidget);
      await scrollToEnd(tester, help.screen);
      expectNoFrameworkErrors(tester, 'help center');
      await _shot(tester, SuiteDShots.con01HelpCenter);
      await pressSystemBack(tester);
      expect(help.screen, findsNothing);
      expect(shell.shell, findsOneWidget);

      // No in-app entry point by spec: search-scan §7.3 defers the tip-card
      // destinations, community-hub §7.2 keeps the insight cards non-tappable.
      // So these two are pushed on the app's own navigator.
      for (final (screen, title, shot) in [
        (const HelpTipsScreen(), 'טיפים לבטיחות', SuiteDShots.con01HelpTips),
        (const WeeklyTipScreen(), 'טיפ השבוע', SuiteDShots.con01WeeklyTip),
      ]) {
        await pushOnAppNavigator(tester, screen);
        final finder = find.byType(screen.runtimeType);
        expect(find.descendant(of: finder, matching: find.text(title)),
            findsWidgets);
        await scrollToEnd(tester, finder);
        expectNoFrameworkErrors(tester, title);
        await _shot(tester, shot);
        await pressSystemBack(tester);
        expect(finder, findsNothing);
      }

      await shell.openDrawerDestination(DrawerDestination.about); // row 6
      expect(find.text('אודות האפליקציה'), findsOneWidget);
      await scrollToEnd(tester, find.byType(AboutScreen));
      expectNoFrameworkErrors(tester, 'about');
      await _shot(tester, SuiteDShots.con01About);
      await pressSystemBack(tester);
      expect(find.byType(AboutScreen), findsNothing);

      final settings = SettingsPage(tester);
      await settings.open();
      await settings.openAppPreferences(); // settings-profile §4.3
      expect(find.text('התראות'), findsOneWidget);
      expect(find.text('נקה מטמון חיפוש'), findsOneWidget);
      await scrollToEnd(tester, find.byType(AppPreferencesScreen));
      expectNoFrameworkErrors(tester, 'app preferences');
      await _shot(tester, SuiteDShots.con01AppPreferences);
      await pressSystemBack(tester);
      expect(find.byType(AppPreferencesScreen), findsNothing);
      expect(find.byType(SettingsScreen), findsOneWidget);
      await pressSystemBack(tester);
      expect(shell.shell, findsOneWidget);
    });
  });
}
