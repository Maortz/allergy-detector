# E2E Suite D (#435): favorites, scan history, feedback/report flows & content screens — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add `app/integration_test/suite_d_test.dart`, the E2E suite for issue #435: cases FAV-01..02, HIS-01..02, SAV-01, FDB-01..04, AIF-01, CNT-01..02 and CON-01. Each case runs under a network audit. Spec divergences are confirmed by a real run, filed as `bug` issues and skipped.

**Architecture:** The suite reuses the shared #432 harness on master: `E2eApp`, `E2eBackend` with its on/off switch, the waits, `takeShot`/`E2eShot`, and the `MainShellPage`, `SettingsPage` and `ProductFlowPage` page objects. Everything Suite D owns lives in new files:
- `support/suite_d/`: shots, pure test data, a DB reader on the app's own anonymous client, a scan-history seeder, the network audit, a url_launcher recorder, and route/scroll helpers.
- `support/pages/`: six new page objects.

Two shared page objects get new methods only (`ProductFlowPage`, `SettingsPage`). No app code changes. The only manifest change is one dev dependency (`url_launcher_platform_interface`). No sibling PR is a dependency: this plan does not use #502, #508 or #493.

**Tech Stack:** Flutter 3.47.7 / Dart 3.11, `integration_test` + `flutter drive` (headless Chrome, Android emulator), `flutter_test`, `package:http` (`runWithClient`), `url_launcher_platform_interface`, local Supabase via `scripts/e2e/run.sh`.

**Spec:** Issue #435 (case table + acceptance criteria). Screen specs in `docs/superpowers/specs/2026-05-19-stitch-screens/`: `report-issue.md` §4.2, §4.4, §5.5, §5.6, §6.3, §7.2; `report-success.md`; `contact-us.md` §4.2, §5.3, §5.5, §5.7, §6.5, §7.3; `nav-drawer-user.md` §3; `search-scan.md` §7.3; `community-hub.md` §7.2; `settings-profile.md` §4.3; tracker `index.md` §3/§5 rows. Harness conventions: `docs/testing/e2e-suites.md`.

## Execution context (read first)

- `<repo>` is the main checkout. `<wt>` is the worktree `<repo>/.claude/worktrees/issue-435`. `<scratch>` is your session scratchpad directory. **All work happens in `<wt>`.** Never check out a branch in `<repo>`, and never touch `<repo>/.claude/jobs/`.
- Branch `agent/issue-435-e2e-suite-d` already exists in `<wt>` at origin/master `7eed976`, with no upstream (step A3 is done). Before starting, verify with `git -C <wt> status` (expected: `On branch agent/issue-435-e2e-suite-d`) and `git -C <wt> log -1 --oneline`. Execution starts at Task 1.
- **One shell command per tool call.** Never chain with `&&`, `;` or `||`. Use `git -C <wt> …` and `env -C <wt>/app flutter …` / `env -C <wt> scripts/e2e/run.sh …`, never `cd`.
- Never merge a PR. Never force-push. Never reset or wipe a shared or running Supabase stack: always use the scratch stack from Task 3 (`SUPABASE_WORKDIR=<scratch>/stack`, ports 573xx). Stop only processes and stacks you started.
- Flutter 3.47.7 is on `PATH`. Never write an absolute home-directory path into a committed file, the PR, or an issue: use `<repo>`, `<wt>`, `<scratch>` or `$HOME/...`.

## Global Constraints

- The app is RTL-only. Never add an LTR test variant.
- Web rule (`docs/testing/e2e-suites.md` §2): nothing under `app/integration_test/` may use a relative `import`/`export`/`part` that resolves outside `app/integration_test/`, and nothing there may import `dart:io`. `app/test/e2e_fixtures/integration_test_layout_test.dart` enforces this.
- Screenshot ids match `^[A-Z]{2,4}-\d{2,3}-[a-z0-9]+(?:-[a-z0-9]+)*$`, are unique, and each `screen` is a backticked slug in the spec tracker `index.md`. Use the interim `E2eShot`/`takeShot` like Suites A–C. The migration to `checkpoint()` is #497.
- Never use fixed sleeps. Never call `pumpAndSettle` directly: use `settle`, `pumpUntil`, `pumpUntilFound` and `pumpUntilGone` from `support/harness/e2e_waits.dart`.
- Each test name starts with its case id. A skipped variant keeps the id and has a `// Skipped: spec divergence, see #N.` comment above it.
- Do not edit the shared hotspot files: `app/test/a11y/ux_guidelines_test.dart`, `app/test/a11y/ux_known_issues.dart`, the DD numbers, `app/test/goldens/images/`. Do not edit `docs/testing/e2e-suites.md` (#502 and #508 both edit it), `scripts/e2e/run.sh` (#493 and #508), or `support/harness/*` (#508 adds `e2e_db.dart` there). Suite D's documentation goes in a new `docs/testing/e2e-suite-d.md`.
- No file under `app/integration_test/` may contain the string `E2E_SERVICE_ROLE_KEY`. #508's isolation test pins that only its `e2e_db.dart` reads it.
- Use theme tokens and `const` constructors, and dispose what you create. No business logic goes into widgets. Test-side setup that writes app state (favorites, history) goes through the app's own services (`FavoritesService`, `ScanHistoryService`), never through raw SharedPreferences keys.

## Review Focus

1. **Non-network URIs passed to the audit.** `data:`, `asset:`, `blob:`, `file:` and relative URIs must never count as egress. Only `http`/`https`/`ws`/`wss` to a host other than `127.0.0.1`/`localhost` does. Pinned by the `leavesMachine` table test (Task 1).
2. **A case that fails half-way must not leak its fakes into later cases.** The url_launcher recorder and the backend switch are restored through `addTearDown`. Pinned by the `recordUrlLaunches restores the platform` test (Task 1) and by FDB-04's `addTearDown(E2eBackend.network.comeBack)` (Task 4).
3. **Re-running the suite on a DB that was not reset.** Feedback assertions compare row counts before and after (deltas), never absolute counts (Task 4: FDB-02, FDB-03, FDB-04).
4. **Scans that share a timestamp.** `ManualClock` never moves by itself. The HIS cases advance it between scans, so both order and relative-time labels are asserted on distinct instants (Task 3).
5. **Synthetic test data colliding with fixtures.** If a synthetic history id or name matched a fixture, HIS-02 would dedupe it away. Pinned by the `synthetic history never collides with fixtures` manifest test (Task 2).

---

## File structure

| Path | Action | Responsibility |
|---|---|---|
| `app/pubspec.yaml` | modify | dev_dependency `url_launcher_platform_interface: ^2.3.2` |
| `app/integration_test/support/suite_d/suite_d_network_audit.dart` | create | `leavesMachine`, `AuditingHttpClient`, `runNetworkAudited`, `remoteImageUrls`, `expectNoRemoteImages` |
| `app/integration_test/support/suite_d/suite_d_url_launcher.dart` | create | `RecordingUrlLauncher`, `recordUrlLaunches()` |
| `app/integration_test/support/suite_d/suite_d_data.dart` | create | Pure-Dart test data (`SuiteDData`) |
| `app/integration_test/support/suite_d/suite_d_shots.dart` | create | `SuiteDShots` (every `E2eShot`) |
| `app/integration_test/support/suite_d/suite_d_db.dart` | create | `SuiteDDb.feedbackRows` (app's anon client) |
| `app/integration_test/support/suite_d/suite_d_history.dart` | create | `seedSyntheticHistory` |
| `app/integration_test/support/suite_d/suite_d_screens.dart` | create | `pushOnAppNavigator`, `scrollToEnd`, `expectNoFrameworkErrors` |
| `app/integration_test/support/pages/favorites_page.dart` | create | Favorites tab |
| `app/integration_test/support/pages/scan_history_page.dart` | create | Scan history drawer screen |
| `app/integration_test/support/pages/saved_products_page.dart` | create | Saved products drawer screen |
| `app/integration_test/support/pages/report_issue_page.dart` | create | `FeedbackScreen` + success |
| `app/integration_test/support/pages/help_center_page.dart` | create | Help center + its AI and contact entries |
| `app/integration_test/support/pages/ai_feedback_page.dart` | create | `AiFeedbackScreen` |
| `app/integration_test/support/pages/contact_page.dart` | create | `ContactScreen` (bottom sheet) |
| `app/integration_test/support/pages/product_flow_page.dart` | modify (add only) | favorite toggle + report entry |
| `app/integration_test/support/pages/settings_page.dart` | modify (add only) | `openAppPreferences()` |
| `app/integration_test/suite_d_test.dart` | create | The cases |
| `app/test/e2e_fixtures/suite_d_harness_test.dart` | create | Host tests: audit + url recorder |
| `app/test/e2e_fixtures/suite_d_manifest_test.dart` | create | Host tests: shots + data |
| `docs/testing/e2e-suite-d.md` | create | Suite D doc |

---

### Task 1: Network audit and url_launcher recorder (host-tested harness)

**Files:**
- Modify: `app/pubspec.yaml` (`dev_dependencies:` block, after `mockito`)
- Create: `app/integration_test/support/suite_d/suite_d_network_audit.dart`
- Create: `app/integration_test/support/suite_d/suite_d_url_launcher.dart`
- Test: `app/test/e2e_fixtures/suite_d_harness_test.dart`

**Interfaces:**
- Produces (`suite_d_network_audit.dart`; imports only `package:flutter/widgets.dart`, `package:flutter/painting.dart`, `package:flutter_test/flutter_test.dart` and `package:http/http.dart` as `http`):
  - `bool leavesMachine(Uri uri)`: true only when `uri.scheme` is `http`, `https`, `ws` or `wss` **and** `uri.host` is not `127.0.0.1` or `localhost`.
  - `final class AuditingHttpClient extends http.BaseClient`, `AuditingHttpClient(http.Client inner)`, `List<Uri> get blocked` (unmodifiable). `send`: if `leavesMachine(request.url)`, record it and return `Future.error(http.ClientException('E2E network audit (#435): blocked non-local request', request.url))`; otherwise forward to `inner`. `close()` is a no-op, because the caller owns `inner`.
  - `Future<void> runNetworkAudited(Future<void> Function() body)`: create `inner = http.Client()` **before** entering the zone, run `await http.runWithClient(body, () => audit)`, close `inner` in `finally`, then `expect(audit.blocked, isEmpty, reason: 'E2E network audit (#435): requests left 127.0.0.1/localhost')`.
  - `List<String> remoteImageUrls()`: walk `find.byType(Image, skipOffstage: false)` (use `widget.image`) and `find.byType(DecoratedBox, skipOffstage: false)` (use `(decoration as BoxDecoration?)?.image?.image`). Unwrap `ResizeImage.imageProvider`. Collect `NetworkImage.url` values where `leavesMachine(Uri.parse(url))`.
  - `void expectNoRemoteImages()`: `expect(remoteImageUrls(), isEmpty, reason: 'E2E network audit (#435): network images outside 127.0.0.1/localhost')`.
- Produces (`suite_d_url_launcher.dart`; imports `package:flutter_test/flutter_test.dart`, `package:url_launcher_platform_interface/url_launcher_platform_interface.dart` and `package:url_launcher_platform_interface/link.dart`):
  - `final class RecordingUrlLauncher extends UrlLauncherPlatform`, `List<String> get launched` (unmodifiable). Overrides: `linkDelegate => null`; `canLaunch(url) async => true`; `launchUrl(url, options)` records and returns true; `launch(url, {…all required named params})` records and returns true.
  - `RecordingUrlLauncher recordUrlLaunches()`: save `UrlLauncherPlatform.instance`, install a new recorder, `addTearDown` to restore the original, return the recorder. Header comment, same rationale as #502's share mock: `integration_test` cannot observe an Android intent or a new browser window. The url_launcher platform call is the observable contract, and the recorder keeps the app in the foreground.

- [ ] **Step 1: Add the dev dependency.** In `app/pubspec.yaml`, under `dev_dependencies:`, add `  url_launcher_platform_interface: ^2.3.2` after the `mockito` line. Then run `env -C <wt>/app flutter pub get`. Expected: `Got dependencies!` (or `Changed N dependencies!`), exit 0.

- [ ] **Step 2: Write the failing test** `app/test/e2e_fixtures/suite_d_harness_test.dart`:

```dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

import '../../integration_test/support/suite_d/suite_d_network_audit.dart';
import '../../integration_test/support/suite_d/suite_d_url_launcher.dart';

void main() {
  group('leavesMachine', () {
    const cases = <String, bool>{
      'http://127.0.0.1:57321/rest/v1/products': false,
      'http://localhost:8080/version.json': false,
      'ws://127.0.0.1:57321/realtime/v1': false,
      'https://api.github.com/repos/Maortz/allergy-detector/issues': true,
      'https://generativelanguage.googleapis.com/v1beta/models': true,
      'http://10.0.2.2:57321/rest/v1': true,
      'data:image/png;base64,AAAA': false,
      'asset:fonts/Inter-Regular.ttf': false,
      'blob:http://localhost/abc': false,
      'version.json': false,
    };
    for (final MapEntry(key: url, value: leaves) in cases.entries) {
      test(url, () => expect(leavesMachine(Uri.parse(url)), leaves));
    }
  });

  group('AuditingHttpClient', () {
    test('forwards local requests to the inner client', () async {
      final seen = <Uri>[];
      final audit = AuditingHttpClient(MockClient((r) async {
        seen.add(r.url);
        return http.Response('ok', 200);
      }));
      final res = await audit.get(Uri.parse('http://127.0.0.1:57321/rest/v1/x'));
      expect(res.statusCode, 200);
      expect(seen, [Uri.parse('http://127.0.0.1:57321/rest/v1/x')]);
      expect(audit.blocked, isEmpty);
    });

    test('blocks and records non-local requests without sending them', () async {
      var sent = 0;
      final audit = AuditingHttpClient(MockClient((r) async {
        sent++;
        return http.Response('', 200);
      }));
      final remote = Uri.parse('https://api.github.com/repos/x/y/issues');
      await expectLater(audit.post(remote), throwsA(isA<http.ClientException>()));
      expect(sent, 0);
      expect(audit.blocked, [remote]);
    });
  });

  group('runNetworkAudited', () {
    test('http.Client() inside the body is the auditing client', () async {
      await runNetworkAudited(() async {
        expect(http.Client(), isA<AuditingHttpClient>());
      });
    });

    test('fails the case when the body reached a non-local host', () async {
      await expectLater(
        runNetworkAudited(() async {
          try {
            await http.get(Uri.parse('https://example.invalid/x'));
          } on http.ClientException {
            // The app may swallow the error; the audit must still fail.
          }
        }),
        throwsA(isA<TestFailure>()),
      );
    });
  });

  testWidgets('remoteImageUrls lists only non-local network images',
      (tester) async {
    Widget img(String url) =>
        Image.network(url, errorBuilder: (_, _, _) => const SizedBox());
    await tester.pumpWidget(Directionality(
      textDirection: TextDirection.rtl,
      child: Column(children: [
        img('https://cdn.example.invalid/a.png'),
        img('http://127.0.0.1:57321/storage/v1/b.png'),
      ]),
    ));
    expect(remoteImageUrls(), ['https://cdn.example.invalid/a.png']);
  });

  group('recordUrlLaunches', () {
    late UrlLauncherPlatform original;
    setUpAll(() => original = UrlLauncherPlatform.instance);

    test('records mailto: and tel: launches instead of opening them', () async {
      final rec = recordUrlLaunches();
      final mail = Uri(scheme: 'mailto', path: 'support@allergycare.co.il');
      expect(await canLaunchUrl(mail), isTrue);
      expect(await launchUrl(mail), isTrue);
      expect(await launchUrl(Uri(scheme: 'tel', path: '031234567')), isTrue);
      expect(rec.launched,
          ['mailto:support@allergycare.co.il', 'tel:031234567']);
    });

    test('recordUrlLaunches restores the platform after the test', () {
      expect(identical(UrlLauncherPlatform.instance, original), isTrue);
    });
  });
}
```

- [ ] **Step 3: Run it to verify it fails.** Run `env -C <wt>/app flutter test test/e2e_fixtures/suite_d_harness_test.dart`. Expected: compile error, because `suite_d_network_audit.dart` / `suite_d_url_launcher.dart` do not exist.

- [ ] **Step 4: Implement both files** with exactly the Interfaces above. Each file opens with a header comment that names #435 and says what it is for. The audit header must also state the limits: Supabase traffic is already local by construction (`E2eBackend` refuses a non-local URL); GitHub and Gemini are #430 fakes (`MockClient`, scripted session), so a *recorded* GitHub issue is never *sent*; dart:io `HttpClient` image loads are covered by the tree scan; browser-level fetches that bypass Dart are not intercepted (fonts and assets are bundled, #429, and served by the local `flutter drive` web server).

- [ ] **Step 5: Run the test to verify it passes.** Run `env -C <wt>/app flutter test test/e2e_fixtures/suite_d_harness_test.dart`. Expected: `All tests passed!`

- [ ] **Step 6: Commit.**
  - `git -C <wt> add app/pubspec.yaml app/integration_test/support/suite_d/suite_d_network_audit.dart app/integration_test/support/suite_d/suite_d_url_launcher.dart app/test/e2e_fixtures/suite_d_harness_test.dart`
  - `git -C <wt> commit -m "test(e2e): Suite D network audit and url_launcher recorder (#435)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

---

### Task 2: Suite D data, shots and manifest test

**Files:**
- Create: `app/integration_test/support/suite_d/suite_d_data.dart` (pure Dart, **no imports**)
- Create: `app/integration_test/support/suite_d/suite_d_shots.dart` (imports only `../harness/e2e_shot.dart`)
- Test: `app/test/e2e_fixtures/suite_d_manifest_test.dart`

**Interfaces:**
- Produces `abstract final class SuiteDData` with these exact values:
  - `reportDetails = 'רשימת הרכיבים באריזה שונה מהמוצג באפליקציה (E2E)'`
  - `aiFirstMessage = 'הסריקה לא מציגה את המוצר הנכון'`
  - `aiSecondMessage = 'במסך הסריקה, ציפיתי לראות את פרטי המוצר'`
  - `contactName = 'דנה בדיקה'`, `contactEmail = 'dana.e2e@example.com'`, `contactBadEmail = 'not-an-email'`, `contactSubject = 'תמיכה טכנית'`, `contactMessage = 'שאלה מבדיקה אוטומטית'`
  - `historySyntheticCount = 49`
  - `static String historySyntheticId(int n)` → `'e2e-his02-NN'` (two-digit, zero-padded)
  - `static String historySyntheticName(int n)` → `'היסטוריה סינתטית NN'`
- Produces `abstract final class SuiteDShots` with these constants, plus `static const List<E2eShot> all` in this order:

| const | id | screen | description |
|---|---|---|---|
| `fav01Favorited` | `FAV-01-favorited` | `product-details-caution` | Caution product after "add to favorites" (filled heart) |
| `fav01RelaunchDetails` | `FAV-01-relaunch-details` | `product-details-caution` | After relaunch: opened from the Favorites tab, still Caution and favorited |
| `fav02SavedEmpty` | `FAV-02-saved-empty` | `nav-drawer-user` | After removal: saved products (same store) is empty. The Favorites tab has no slug in index.md |
| `his01History` | `HIS-01-history` | `nav-drawer-user` | Scan history: three injected scans, newest first, clock-relative times |
| `his01HistoryStatuses` | `HIS-01-history-statuses` | `nav-drawer-user` | Scan history statuses after barcode scans (#495) |
| `his01SearchStatuses` | `HIS-01-search-statuses` | `nav-drawer-user` | Scan history after opening from search: Avoid / Caution / Safe |
| `his02CappedTop` | `HIS-02-capped-top` | `nav-drawer-user` | Capped history: newest injected scans on top |
| `his02CappedEnd` | `HIS-02-capped-end` | `nav-drawer-user` | Capped history end: oldest kept entry, the two oldest dropped |
| `sav01Empty` | `SAV-01-empty` | `nav-drawer-user` | Saved products empty state |
| `sav01Listed` | `SAV-01-listed` | `nav-drawer-user` | Saved products with one favorite |
| `fdb01Report` | `FDB-01-report` | `report-issue` | Report screen: context card, allergens_wrong preselected |
| `fdb02Success` | `FDB-02-success` | `report-success` | Report sent |
| `fdb03Filled` | `FDB-03-filled` | `report-issue` | Filled report before cancel |
| `fdb04Error` | `FDB-04-error` | `report-issue` | Backend down at submit: error toast, still on the form |
| `fdb04RetrySuccess` | `FDB-04-retry-success` | `report-success` | Retry after the backend is back |
| `aif01Question` | `AIF-01-question` | `nav-drawer-user` | AI assistant (no slug; reached from the drawer's help center): scripted clarifying question |
| `aif01Final` | `AIF-01-final` | `nav-drawer-user` | AI assistant: scripted final markdown + create button |
| `aif01Created` | `AIF-01-created` | `nav-drawer-user` | AI assistant: issue #9001 recorded by the fake |
| `cnt01Contact` | `CNT-01-contact` | `contact-us` | Contact sheet with the direct-contact rows |
| `cnt02Errors` | `CNT-02-errors` | `contact-us` | Empty submit: four inline errors |
| `cnt02Success` | `CNT-02-success` | `contact-us` | Valid submit: in-place success state (§5.5) |
| `con01HelpCenter` | `CON-01-help-center` | `nav-drawer-user` | Help center, first FAQ expanded |
| `con01HelpTips` | `CON-01-help-tips` | `search-scan` | Help tips (search-scan §7.3; no in-app entry yet) |
| `con01WeeklyTip` | `CON-01-weekly-tip` | `community-hub` | Weekly tip (community-hub §7.2; no in-app entry yet) |
| `con01About` | `CON-01-about` | `nav-drawer-user` | About |
| `con01AppPreferences` | `CON-01-app-preferences` | `settings-profile` | App preferences (settings §4.3) |

- [ ] **Step 1: Write the failing test** `app/test/e2e_fixtures/suite_d_manifest_test.dart`:

```dart
import 'dart:io';

import 'package:app/services/scan_history_service.dart';
import 'package:app/utils/validators.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../integration_test/support/fixtures/e2e_fixture_data.dart';
import '../../integration_test/support/harness/e2e_shot.dart';
import '../../integration_test/support/suite_a/suite_a_shots.dart';
import '../../integration_test/support/suite_d/suite_d_data.dart';
import '../../integration_test/support/suite_d/suite_d_shots.dart';

void main() {
  group('Suite D shots', () {
    final ids = [for (final s in SuiteDShots.all) s.id];

    test('ids match the #439 pattern and are unique', () {
      for (final id in ids) {
        expect(E2eShot.idPattern.hasMatch(id), isTrue, reason: id);
      }
      expect(ids.toSet(), hasLength(ids.length));
    });

    test('ids never reuse a Suite A id', () {
      final a = {for (final s in SuiteAShots.all) s.id};
      expect(ids.where(a.contains), isEmpty);
    });

    test('every Suite D case has at least one shot', () {
      expect(SuiteDShots.all.map((s) => s.caseId).toSet(), {
        'FAV-01', 'FAV-02', 'HIS-01', 'HIS-02', 'SAV-01', //
        'FDB-01', 'FDB-02', 'FDB-03', 'FDB-04', 'AIF-01', //
        'CNT-01', 'CNT-02', 'CON-01',
      });
    });

    test('every screen slug exists in the spec tracker', () {
      final index = File(
        '../docs/superpowers/specs/2026-05-19-stitch-screens/index.md',
      ).readAsStringSync();
      for (final shot in SuiteDShots.all) {
        expect(index, contains('`${shot.screen}`'), reason: shot.id);
      }
    });
  });

  group('Suite D data', () {
    test('synthetic history never collides with fixtures', () {
      final ids = {for (final p in E2eProducts.all) p.id};
      final names = {for (final p in E2eProducts.all) p.nameHe};
      final synthetic = [
        for (var n = 1; n <= SuiteDData.historySyntheticCount; n++) n,
      ];
      expect(synthetic.map(SuiteDData.historySyntheticId).toSet(),
          hasLength(synthetic.length));
      for (final n in synthetic) {
        expect(ids, isNot(contains(SuiteDData.historySyntheticId(n))));
        expect(names, isNot(contains(SuiteDData.historySyntheticName(n))));
      }
    });

    test('HIS-02 seeds plus three scans exceed the history cap', () {
      expect(SuiteDData.historySyntheticCount + 3,
          greaterThan(ScanHistoryService.maxEntries));
      expect(SuiteDData.historySyntheticCount,
          lessThan(ScanHistoryService.maxEntries));
    });

    test('contact e-mails are valid / invalid for the app validator', () {
      expect(Validators.isValidEmail(SuiteDData.contactEmail), isTrue);
      expect(Validators.isValidEmail(SuiteDData.contactBadEmail), isFalse);
    });
  });
}
```

- [ ] **Step 2: Run it to verify it fails.** Run `env -C <wt>/app flutter test test/e2e_fixtures/suite_d_manifest_test.dart`. Expected: compile error (missing `suite_d_data.dart` / `suite_d_shots.dart`).

- [ ] **Step 3: Create both files** with exactly the values above. `suite_d_data.dart` starts with the comment `// PURE DART, NO IMPORTS (#435): the host-side manifest test loads it.` and contains no `import`.

- [ ] **Step 4: Run the test to verify it passes.** Same command. Expected: `All tests passed!`

- [ ] **Step 5: Commit.**
  - `git -C <wt> add app/integration_test/support/suite_d/suite_d_data.dart app/integration_test/support/suite_d/suite_d_shots.dart app/test/e2e_fixtures/suite_d_manifest_test.dart`
  - `git -C <wt> commit -m "test(e2e): Suite D shots and test data (#435)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

---

### Task 3: Scratch stack; favorites, scan history and saved products (FAV, HIS, SAV)

**Files:**
- Create: `app/integration_test/support/suite_d/suite_d_history.dart`
- Create: `app/integration_test/support/suite_d/suite_d_screens.dart`
- Create: `app/integration_test/support/pages/favorites_page.dart`
- Create: `app/integration_test/support/pages/scan_history_page.dart`
- Create: `app/integration_test/support/pages/saved_products_page.dart`
- Modify (add members only): `app/integration_test/support/pages/product_flow_page.dart`
- Create: `app/integration_test/suite_d_test.dart`

**Interfaces:**
- Consumes: Task 1 (`runNetworkAudited`, `expectNoRemoteImages`), Task 2 (`SuiteDShots`, `SuiteDData`), master harness (`E2eApp.launch`/`relaunch`, `app.services` (`E2EAppServices`: `clock` `ManualClock`, `gitHub`, `lastAiSession`), `takeShot`, `pressSystemBack`, waits), `MainShellPage` (`selectTab`, `openDrawerDestination`, `backToShellRoot`, `shell`, `selectedTab`), `ProductFlowPage` (`searchAndOpen`, `openByBarcode`, `status`), fixtures (`E2eProducts`, `E2eBrands`, `E2ePersona`, `FixtureProductApp.toProduct`, `FixtureStatusApp.appStatus`).
- Produces:
  - `suite_d_history.dart`: `Future<void> seedSyntheticHistory({required DateTime before, required UserProfile profile})`. For `n = 1..SuiteDData.historySyntheticCount`, it calls `ScanHistoryService.record(Product(id: historySyntheticId(n), nameHe: historySyntheticName(n)), profile, now: before.subtract(Duration(minutes: historySyntheticCount + 1 - n)))`, so n = 1 is the oldest.
  - `suite_d_screens.dart`:
    - `Future<void> pushOnAppNavigator(WidgetTester tester, Widget screen)`: `unawaited(Navigator.of(tester.element(find.byType(MainContainer))).push(MaterialPageRoute<void>(builder: (_) => screen)))`, then `pump`, `pumpUntilFound(find.byType(screen.runtimeType))`, `settle`.
    - `Future<void> scrollToEnd(WidgetTester tester, Finder within)`: on the first `Scrollable` under `within`, drag `Offset(0, -600)` and `settle` while `position.extentAfter > 0`, at most 50 times. Throw `TestFailure('not at the end of $within after 50 drags')` if it never gets there. Return early if `within` has no `Scrollable`.
    - `void expectNoFrameworkErrors(WidgetTester tester, String where)`: `expect(tester.takeException(), isNull, reason: where)`.
  - `FavoritesPage(WidgetTester tester)`:
    - consts `emptyTitle = 'לא שמרת מוצרים עדיין'`, `emptyBody = 'סרוק מוצר כדי להוסיף למועדפים'`, `scanCta = 'סרוק מוצר'`, `removeTooltip = 'הסר ממועדפים'`
    - `Finder get screen` (`FavoritesScreen`); `Finder text(String s)` and `Finder name(String nameHe)` (both `find.text` descendants of `screen`)
    - `Future<void> open()`: `selectTab(3)`, then `pumpUntilGone` of a `CircularProgressIndicator` under `screen`
    - `Future<void> openProduct(String nameHe)`: tap the name, `pumpUntilFound(ProductDetailsScreen)`, `settle`
    - `Future<void> remove(String nameHe)`: tap `find.descendant(of: <nearest InkWell ancestor of name>, matching: find.byTooltip(removeTooltip))`, then `pumpUntilGone(name(nameHe))`
  - `ScanHistoryPage(WidgetTester tester)`:
    - `Finder get screen` (`ScanHistoryScreen`); `Finder name(String nameHe)`
    - `Future<void> open()`: `openDrawerDestination(DrawerDestination.scanHistory)` + `pumpUntilGone` of the spinner
    - `Finder row(String nameHe)`: `find.ancestor(of: name(nameHe), matching: find.byType(Row)).first`
    - `AllergenStatus statusOf(String nameHe)`: the `StatusBadge.status` under `row`
    - `String timeOf(String nameHe)`: the **last** `Text` under `row`, i.e. the relative-time label
    - `List<String> namesInOrder(Iterable<String> candidates)`: the candidates found under `screen`, sorted by `tester.getTopLeft(...).dy`
    - `Future<void> scrollToEnd()`: delegates to `suite_d_screens.dart`
  - `SavedProductsPage(WidgetTester tester)`:
    - consts `emptyTitle = 'אין מוצרים שמורים'`, `emptyBody = 'שמור מוצרים מועדפים כדי לגשת אליהם במהירות'`
    - `screen`, `text`, `name`
    - `open()`: drawer `savedProducts` + spinner gone
    - `openProduct(nameHe)`: same as `FavoritesPage.openProduct`
  - `ProductFlowPage` additions:
    - consts `addFavoriteTooltip = 'הוסף למועדפים'`, `removeFavoriteTooltip = 'הסר ממועדפים'`, `favoriteAddedToast = 'נוסף למועדפים'`
    - `Finder get favoriteButton` (key `AppKeys.productFavorite`)
    - `bool get isFavorited`: the `IconButton` under `favoriteButton` has tooltip `removeFavoriteTooltip`
    - `Future<void> toggleFavorite({required String expectToast})`: `pumpUntil` the IconButton's `onPressed != null` (the async favorite load finished), tap, `pump`, `pumpUntilFound(find.text(expectToast))`
    - `Future<void> openReport()`: `ensureVisible` key `AppKeys.productReport`, `settle`, tap, `pumpUntilFound(FeedbackScreen)`, `settle`. Task 4 uses this.

- [ ] **Step 1: Prepare the scratch stack (one-time; never the shared one).**
  - `mkdir -p <scratch>/stack`
  - `cp -r <wt>/supabase <scratch>/stack/supabase`
  - With the Edit tool, in `<scratch>/stack/supabase/config.toml`: set `project_id = "allergy-detector-suite-d"` and move every `54xxx` port to `57xxx` (`54321→57321`, `54322→57322`, `54320→57320`, `54329→57329`, `54323→57323`, `54324→57324`, `54327→57327`).
  - `ss -ltn`. Expected: no listener on 57320–57329 or 4466. If one is busy, pick another free range and use it consistently below.

- [ ] **Step 2: Write the helpers and page objects** listed in Interfaces. Each file gets a header comment naming #435 and its spec section (`nav-drawer-user.md §3` rows 2/3; the Favorites tab is the tracker §3 "FavoritesScreen" rows).

- [ ] **Step 3: Write the failing tests.** Create `app/integration_test/suite_d_test.dart`:
  - Header comment like `suite_a_test.dart` (cases, reset policy, network audit, run command, independence).
  - Imports: `package:` and relative `support/...` only.
  - `main()`: `IntegrationTestWidgetsFlutterBinding.ensureInitialized(); setUpAll(E2eBackend.ensureInitialized);` and these file-level helpers:

```dart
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
```

  Then the cases:

```dart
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
```

- [ ] **Step 4: Static check.** Run `env -C <wt>/app flutter analyze lib test integration_test`. Expected: `No issues found!`

- [ ] **Step 5: Run on web; confirm the known divergence.**
  - Command: `env -C <wt> SUPABASE_WORKDIR=<scratch>/stack E2E_ENV_FILE=<scratch>/stack/e2e.env.json E2E_ARTIFACTS_ROOT=<scratch>/artifacts E2E_CHROMEDRIVER_PORT=4466 scripts/e2e/run.sh web --keep suite_d_test.dart`
  - Expected: exit 1. Every case passes **except** `HIS-01 (status)`, which fails on `statusOf('חטיף תירס בוטנים')` (Expected `AllergenStatus.avoid`, Actual `AllergenStatus.safe`). That is #495: a scanned product is always Safe. Read `<scratch>/artifacts/<run>/web/suite_d_test.dart/flutter_drive.log`.
  - Any **other** failure: use superpowers:systematic-debugging. If the cause is the test, fix the test. If it is an app-vs-spec divergence, handle it like Task 4 Step 5 (file, link, skip).

- [ ] **Step 6: Skip the confirmed variant.** Add `skip: true` to `HIS-01 (status)` with the comment `// Skipped: spec divergence, see #495 (a scanned product is always Safe).` Re-run the Step 5 command. Expected: exit 0, `PASS web suite_d_test.dart` in `summary.txt`.

- [ ] **Step 7: Commit.**
  - `git -C <wt> add app/integration_test/suite_d_test.dart app/integration_test/support/suite_d/suite_d_history.dart app/integration_test/support/suite_d/suite_d_screens.dart app/integration_test/support/pages/favorites_page.dart app/integration_test/support/pages/scan_history_page.dart app/integration_test/support/pages/saved_products_page.dart app/integration_test/support/pages/product_flow_page.dart`
  - `git -C <wt> commit -m "test(e2e): Suite D favorites, scan history and saved products (#435)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

---

### Task 4: Product report and AI feedback (FDB-01..04, AIF-01)

**Files:**
- Create: `app/integration_test/support/suite_d/suite_d_db.dart`
- Create: `app/integration_test/support/pages/report_issue_page.dart`
- Create: `app/integration_test/support/pages/help_center_page.dart`
- Create: `app/integration_test/support/pages/ai_feedback_page.dart`
- Modify: `app/integration_test/suite_d_test.dart` (add two groups)

**Interfaces:**
- Consumes: Task 3 (`_case`, `_shot`, `ProductFlowPage.openReport`, `pushOnAppNavigator`, `scrollToEnd`, `expectNoFrameworkErrors`), `E2eBackend.network` (`goDown`/`comeBack`), `RecordingGitHubBackend.firstIssueNumber` (9001), `ScriptedAiChatSession.clarifyingQuestion` / `.finalIssueTitle` / `.finalMarkdown`, `AiReply.parse`.
- Produces:
  - `abstract final class SuiteDDb { static Future<List<Map<String, dynamic>>> feedbackRows(String productId); }`. It selects `product_id, type, message` from `feedback_reports` where `product_id = productId`, through `Supabase.instance.client`: the app's own anonymous session, which goes through `E2eBackend.network`. Header comment: on master `feedback_reports` has no RLS (`supabase/schema.sql`), so the anon role can read it. If RLS is added, switch to #508's harness DB client.
  - `ReportIssuePage(WidgetTester tester)`:
    - consts `title = 'דיווח על שגיאה'`, `submitLabel = 'שלח דיווח לבדיקה'`, `cancelLabel = 'ביטול'`, `successHeadline = 'הדיווח נשלח בהצלחה!'`, `errorToast = 'שגיאה בשליחת המשוב. נסה שנית.'`
    - `chipLabels = {'allergens_wrong': 'אלרגנים שגויים', 'ingredients_wrong': 'רכיבים לא נכונים', 'image_mismatch': 'תמונה לא תואמת', 'other': 'אחר'}` (`report-issue.md` §6.3)
    - `Finder get screen` (`FeedbackScreen`); `Finder text(String)`
    - `bool isChipSelected(String key)`: the label `Text`'s style has `fontWeight == FontWeight.w600` and `color == Theme.of(element).colorScheme.primary` (§4.4 selected state)
    - `Future<void> chooseChip(String key)`: `ensureVisible` + tap the label + `pump`
    - `Future<void> enterDetails(String text)`: the single `TextField` under `screen`
    - `Future<void> submit()`: `ensureVisible` key `AppKeys.feedbackSubmit`, `settle`, tap, `pump`
    - `Future<void> cancel()`: `ensureVisible` + tap `find.widgetWithText(OutlinedButton, cancelLabel)`, `pumpUntilGone(screen)`, `settle`
  - `HelpCenterPage(WidgetTester tester)`:
    - consts `title = 'מרכז עזרה'`, `faqHeading = 'שאלות נפוצות'`, `aiEntry = 'דווח על תקלה או הצעה'`, `contactEntry = 'פנה אלינו'`
    - `faqQuestions = ['איך סורקים מוצר?', 'איך מעדכנים את רשימת האלרגיות שלי?', 'מה המשמעות של צבעי הסטטוס?', 'המוצר שחיפשתי לא נמצא — מה לעשות?']`
    - `firstAnswer = 'פתח את לשונית הסריקה, יישר את הברקוד בתוך המסגרת והמתן לקריאה אוטומטית.'`
    - `screen`; `open()` (drawer `helpCenter`); `expandFaq(String question)`
    - `openAiFeedback()`: ensureVisible + tap `aiEntry`, `pumpUntilFound(AiFeedbackScreen)`
    - `openContact()`: tap `contactEntry`, `pumpUntilFound(ContactScreen)`, `settle`
  - `AiFeedbackPage(WidgetTester tester)`:
    - consts `greeting = 'שלום! ספר/י לי בקצרה על התקלה או ההצעה שלך, ואשאל שאלות עד שיהיה לנו דיווח מסודר.'`, `summaryNote = 'סיכמתי את הדיווח. בדוק/י ולחץ/י "צור דיווח" כדי לשלוח.'`, `successTitle = 'תודה על המשוב!'`, `closeLabel = 'סגור'`
    - `static String successBody(int n) => 'הדיווח נפתח בהצלחה (#$n).'`
    - `screen`; `text(String)`
    - `waitUntilReady()`: `pumpUntil` the `TextField` under key `AppKeys.aiFeedbackInput` is enabled
    - `send(String message, {required String awaitText})`: `enterText`, tap key `AppKeys.aiFeedbackSend`, `pumpUntilFound(find.text(awaitText))`, `settle`
    - `createIssue()`: ensureVisible + tap key `AppKeys.aiFeedbackCreateIssue`, `pumpUntilFound(find.text(successTitle))`
    - `closeSuccess()`: tap `find.widgetWithText(FilledButton, closeLabel)`, `pumpUntilGone(screen)`, `settle`

- [ ] **Step 1: Write the helper and page objects** listed in Interfaces.

- [ ] **Step 2: Write the tests.** Write them **unskipped**: the real run in Step 4 decides what is a divergence. Add to `suite_d_test.dart`:

```dart
  group('Product report', () {
    // The Avoid fixture, opened through the scan path: peanutMilk's default
    // filter hides Avoid from lists. Its details render Safe until #495; the
    // FDB cases assert the report flow only.
    const product = E2eProducts.containsPeanut;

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
      final before = await SuiteDDb.feedbackRows(product.id);

      await ProductFlowPage(app).openByBarcode(product.barcode);
      await ProductFlowPage(app).openReport();
      await report.chooseChip('ingredients_wrong');
      expect(report.isChipSelected('ingredients_wrong'), isTrue);
      expect(report.isChipSelected('allergens_wrong'), isFalse);
      await report.enterDetails(SuiteDData.reportDetails);
      await report.submit();
      await pumpUntilFound(tester, find.text(ReportIssuePage.successHeadline));
      expect(report.screen, findsNothing); // §5.5 pushReplacement
      await _shot(tester, SuiteDShots.fdb02Success);

      final rows = await SuiteDDb.feedbackRows(product.id);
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
      final before = await SuiteDDb.feedbackRows(product.id);

      await ProductFlowPage(app).openByBarcode(product.barcode);
      await ProductFlowPage(app).openReport();
      await report.chooseChip('other');
      await report.enterDetails(SuiteDData.reportDetails);
      await _shot(tester, SuiteDShots.fdb03Filled);
      await report.cancel(); // §5.6
      expect(find.byType(ProductDetailsScreen), findsOneWidget);
      expect(find.text(ReportIssuePage.successHeadline), findsNothing);
      expect(await SuiteDDb.feedbackRows(product.id), hasLength(before.length));
      expect(app.services.gitHub.issues, isEmpty);
    });

    _case('FDB-04 with the backend stopped submit shows an error toast, stays '
        'on the form, and a retry succeeds', (tester) async {
      final app = await E2eApp.launch(tester, persona: E2ePersona.peanutMilk);
      final report = ReportIssuePage(tester);
      final before = await SuiteDDb.feedbackRows(product.id);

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
      expect(await SuiteDDb.feedbackRows(product.id),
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
```

- [ ] **Step 3: Static check.** Run `env -C <wt>/app flutter analyze lib test integration_test`. Expected: `No issues found!`

- [ ] **Step 4: Run on web; confirm the divergences.** Same command as Task 3 Step 5. The expected outcome on master:
  - FDB-01, FDB-03 and AIF-01 pass.
  - **FDB-02 fails** at `expect(rows, hasLength(before.length + 1))` with 0 new rows. `product_details.dart` `_buildReportRow` passes `onSubmit: (type, message, image) async {}`, so nothing is stored and `FeedbackService` is unused. On top of that, the DB enum `feedback_type` (`allergen_missing`, `allergen_wrong`, `product_info_wrong`, `other`) lacks the spec keys (`report-issue.md` §6.3, §7.2).
  - **FDB-04 fails** at `pumpUntilFound(errorToast)`: the no-op submit "succeeds" offline, so the success screen appears instead of the §5.5 error path.
  - Read the log and record the exact failure lines. If FDB-02/04 instead **pass**, do not skip them (the app was fixed upstream). If anything else fails, debug as in Task 3 Step 5.

- [ ] **Step 5: File the divergence (one bug for both cases).**
  - With the Write tool, create `<scratch>/bug-fdb.md`. It must contain:
    - **Found by:** #435 FDB-02, FDB-04, web, local seeded stack, two runs.
    - **Spec:** `report-issue.md` §1 ("On successful submission … report-success"), §5.5 (submit awaited; error → snackbar), §6.3 keys, §7.2 ("App and any Supabase enum/column storing the type must be updated").
    - **Actual:** the exact failure lines from Step 4. `onSubmit` is a no-op, so no `feedback_reports` row is written and an offline submit shows success. The `feedback_type` enum has no `allergens_wrong` / `ingredients_wrong` / `image_mismatch`.
    - **Repro:** persona `peanutMilk` → scan `2990428000003` → "דווח על טעות" → "רכיבים לא נכונים" → "שלח דיווח לבדיקה" → no row in `feedback_reports`.
    - **Out of scope for #435:** tests only. FDB-02/FDB-04 are skipped and point here.
  - `gh issue create --repo Maortz/allergy-detector --label bug --title "[e2e] report-issue: a product report is never stored (no-op onSubmit; feedback_type lacks the spec keys) (FDB-02, FDB-04)" --body-file <scratch>/bug-fdb.md`. Note the printed issue number, `#F` below.
  - `gh issue comment 425 --repo Maortz/allergy-detector --body "Suite D (#435) divergence: #F (report-issue submit never stored; FDB-02, FDB-04 skipped)."`

- [ ] **Step 6: Skip FDB-02 and FDB-04.** Add `skip: true` to both, each with `// Skipped: spec divergence, see #F.` (the real number). Re-run the Task 3 Step 5 command. Expected: exit 0.

- [ ] **Step 7: Commit.**
  - `git -C <wt> add app/integration_test/suite_d_test.dart app/integration_test/support/suite_d/suite_d_db.dart app/integration_test/support/pages/report_issue_page.dart app/integration_test/support/pages/help_center_page.dart app/integration_test/support/pages/ai_feedback_page.dart`
  - `git -C <wt> commit -m "test(e2e): Suite D product report and AI feedback flows (#435)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

---

### Task 5: Contact and content screens (CNT-01..02, CON-01)

**Files:**
- Create: `app/integration_test/support/pages/contact_page.dart`
- Modify (add one method): `app/integration_test/support/pages/settings_page.dart`
- Modify: `app/integration_test/suite_d_test.dart` (add two groups)

**Interfaces:**
- Consumes: Task 1 (`recordUrlLaunches`), Tasks 3–4 page objects and helpers.
- Produces:
  - `enum ContactField { name, email, message }`: index into the screen's `TextFormField`s, in widget order.
  - `ContactPage(WidgetTester tester)`:
    - consts `emailRow = 'דואר אלקטרוני'`, `phoneRow = 'מוקד טלפוני'`, `hoursRow = 'שעות פעילות'`, `submitLabel = 'שלח הודעה'`, `subjectHint = 'בחר נושא'`, `successTitle = 'ההודעה נשלחה בהצלחה!'`, `successBody = 'נחזור אליכם בהקדם האפשרי.'`, `returnHomeLabel = 'חזרה לדף הבית'`, `invalidEmailError = 'נא להזין כתובת דוא"ל תקינה'`
    - `specErrors = ['נא למלא שם מלא', 'נא להזין כתובת דוא"ל תקינה', 'נא לבחור נושא', 'נא לכתוב הודעה']` (`contact-us.md` §5.3)
    - `screen` (`ContactScreen`); `text(String)`
    - `tapRow(String label)`: ensureVisible + tap the label + `pump`
    - `enter(ContactField f, String value)`: `enterText` on `find.descendant(of: screen, matching: find.byType(TextFormField)).at(f.index)`
    - `chooseSubject(String subject)`: tap `subjectHint`, `settle`, tap `find.text(subject).last`, `settle`
    - `submit()`: ensureVisible + tap `find.widgetWithText(FilledButton, submitLabel)`, `settle`
    - `int get errorCount`: the number of `InputDecorator`s under `screen` whose `decoration.errorText != null`
    - `returnHome()`: ensureVisible + tap `returnHomeLabel`, `pumpUntilGone(screen)`, `settle`
  - `SettingsPage.openAppPreferences()`: like `openAllergenManagement`, but for the row `'העדפות אפליקציה'`, then `pumpUntilFound(AppPreferencesScreen)`.

- [ ] **Step 1: Write the page object and the settings method.**

- [ ] **Step 2: Write the tests**, the copy variant unskipped:

```dart
  group('Contact', () {
    _case('CNT-01 the e-mail and phone rows ask the platform to open mailto: '
        'and tel:', (tester) async {
      final launches = recordUrlLaunches();
      await E2eApp.launch(tester, persona: E2ePersona.peanutMilk);
      final help = HelpCenterPage(tester);
      final contact = ContactPage(tester);

      await help.open();
      await help.openContact();
      expect(contact.text('support@allergycare.co.il'), findsOneWidget);
      expect(contact.text('03-1234567'), findsOneWidget);
      await _shot(tester, SuiteDShots.cnt01Contact);

      await contact.tapRow(ContactPage.emailRow);
      await contact.tapRow(ContactPage.phoneRow);
      await contact.tapRow(ContactPage.hoursRow); // §5.7: no tap action
      // §5.7 / §6.5 (the dial string has no dash, §6.5 code).
      expect(launches.launched,
          ['mailto:support@allergycare.co.il', 'tel:031234567']);
      expect(contact.screen, findsOneWidget);
    });

    _case('CNT-02 the contact form validates on submit, then replaces itself '
        'with the success state', (tester) async {
      await E2eApp.launch(tester, persona: E2ePersona.peanutMilk);
      final help = HelpCenterPage(tester);
      final contact = ContactPage(tester);
      await help.open();
      await help.openContact();

      await contact.submit(); // §5.1 eager-enabled, §5.3 validates on submit
      expect(contact.errorCount, 4);
      expect(contact.text(ContactPage.successTitle), findsNothing);
      await _shot(tester, SuiteDShots.cnt02Errors);

      await contact.enter(ContactField.name, SuiteDData.contactName);
      await contact.enter(ContactField.email, SuiteDData.contactBadEmail);
      await contact.chooseSubject(SuiteDData.contactSubject);
      await contact.enter(ContactField.message, SuiteDData.contactMessage);
      await contact.submit();
      expect(contact.errorCount, 1);
      expect(contact.text(ContactPage.invalidEmailError), findsOneWidget);

      await contact.enter(ContactField.email, SuiteDData.contactEmail);
      await contact.submit();
      expect(contact.errorCount, 0);
      expect(contact.text(ContactPage.successTitle), findsOneWidget); // §5.5
      expect(contact.text(ContactPage.successBody), findsOneWidget);
      await _shot(tester, SuiteDShots.cnt02Success);
      await contact.returnHome();
      expect(MainShellPage(tester).shell, findsOneWidget);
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
```

- [ ] **Step 3: Static check.** Run `env -C <wt>/app flutter analyze lib test integration_test`. Expected: `No issues found!`

- [ ] **Step 4: Run on web; confirm the copy divergence.** Same command as Task 3 Step 5. Expected:
  - CNT-01, CNT-02 and CON-01 pass.
  - `CNT-02 (copy)` fails on `'נא למלא שם מלא'`: the app shows `'נא להזין שם'`. The app also shows `'נא להזין דוא"ל'` and `'נא להזין הודעה'` where the spec has `'נא להזין כתובת דוא"ל תקינה'` and `'נא לכתוב הודעה'`.
  - Record the failure line. If CNT-02 (copy) passes, keep it unskipped. Any other failure: debug as in Task 3 Step 5.

- [ ] **Step 5: File the divergence.**
  - With the Write tool, create `<scratch>/bug-cnt.md` with these sections: found by #435 CNT-02 (copy); spec `contact-us.md` §5.3 (the four bold strings); actual (the app strings above + the failure line); repro (drawer → מרכז עזרה → פנה אלינו → שלח הודעה with an empty form); out of scope for #435 (tests only, case skipped).
  - `gh issue create --repo Maortz/allergy-detector --label bug --title "[e2e] contact-us: inline validation copy differs from §5.3 (CNT-02)" --body-file <scratch>/bug-cnt.md`. Note the number `#C`.
  - `gh issue comment 425 --repo Maortz/allergy-detector --body "Suite D (#435) divergence: #C (contact-us §5.3 validation copy; CNT-02 (copy) skipped)."`

- [ ] **Step 6: Skip CNT-02 (copy)** with `skip: true` and `// Skipped: spec divergence, see #C.` Re-run the web command. Expected: exit 0.

- [ ] **Step 7: Commit.**
  - `git -C <wt> add app/integration_test/suite_d_test.dart app/integration_test/support/pages/contact_page.dart app/integration_test/support/pages/settings_page.dart`
  - `git -C <wt> commit -m "test(e2e): Suite D contact and content screens (#435)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

---

### Task 6: Suite D documentation

**Files:**
- Create: `docs/testing/e2e-suite-d.md`

- [ ] **Step 1: Write the doc.** Use plain language, `<repo>`/`<scratch>` placeholders and no absolute local paths. Sections:
  1. **Scope.** Link to #435 and `e2e-suites.md` (layout and harness); list the Suite D files from the File structure table.
  2. **Case table** like `e2e-suites.md` §8: ID | persona | asserted (spec §) | status. Status values: `run`, or `skipped → #495`, `#F` or `#C`. Include the variants `HIS-01 (status)`, `HIS-01 (search)` and `CNT-02 (copy)`.
  3. **Seams and interpretations:**
     - the recorded url_launcher platform call for CNT-01, and why intents and windows cannot be observed;
     - help tips and weekly tip are pushed directly (spec defers their entry points);
     - HIS-02 is seeded through `ScanHistoryService.record` (24 fixtures, dedupe by product id);
     - FDB-02's "fake GitHub/Gemini recorded the expected call" is read as "a product report creates no AI session and no GitHub issue"; the report goes to `feedback_reports`;
     - FAV-01's "listed with correct status" is asserted on the details screen the tile opens (the tile has no status);
     - FDB opens the Avoid fixture by barcode (persona filter), and details show Safe until #495;
     - `contact-us.md` §5.5 (success state) contradicts §7.3/§7.4 (toast, no success); the tracker's Tier-2 "contact-us — success state" row (V-Spec ✓, #372) settles it for §5.5, which CNT-02 asserts.
  4. **Network audit:** what `runNetworkAudited` and `expectNoRemoteImages` catch, how a violation fails a case, and the limits (from Task 1 Step 4).
  5. **DB access:** `SuiteDDb` reads through the anonymous app client (no RLS on `feedback_reports`); counts are deltas; switch to #508's harness client if RLS lands.
  6. **Running it:** the scratch-stack recipe (Task 3 Step 1), the web command from Task 3 Step 5, and the Android recipe from Task 7.

- [ ] **Step 2: Check for local paths.** Run `git -C <wt> grep -n --untracked -e "/hom[e]/" -- docs`. Expected: no output.

- [ ] **Step 3: Commit.**
  - `git -C <wt> add docs/testing/e2e-suite-d.md`
  - `git -C <wt> commit -m "docs(e2e): Suite D cases, seams and network audit (#435)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

---

### Task 7: Full verification (one command per step)

- [ ] **Step 1:** `env -C <wt>/app flutter pub get`. Expected: exit 0.
- [ ] **Step 2:** `env -C <wt>/app flutter analyze lib test integration_test`. Expected: `No issues found!`
- [ ] **Step 3 (CI form):** `env -C <wt>/app flutter analyze --no-fatal-infos`. Expected: `No issues found!`, exit 0.
- [ ] **Step 4:** `env -C <wt>/app flutter test --exclude-tags golden`. Expected: `All tests passed!` This includes `integration_test_layout_test.dart`, `suite_d_harness_test.dart` and `suite_d_manifest_test.dart`. Record the pass count.
- [ ] **Step 5 (CI E2E-mode step):** `env -C <wt>/app flutter test --dart-define=E2E=true test/e2e_mode test/unit/e2e test/widgets/e2e_keys_test.dart test/widgets/screens/search_scan_screen_e2e_mode_test.dart`. Expected: `All tests passed!`
- [ ] **Steps 6–8 (web flakiness gate, 3 consecutive runs).** Run three times: `env -C <wt> SUPABASE_WORKDIR=<scratch>/stack E2E_ENV_FILE=<scratch>/stack/e2e.env.json E2E_ARTIFACTS_ROOT=<scratch>/artifacts E2E_CHROMEDRIVER_PORT=4466 scripts/e2e/run.sh web --keep suite_d_test.dart`. Expected each time: exit 0, `PASS web suite_d_test.dart`. Record the three run directories and the passed/skipped counts from `integration_response_data.json`. If any run fails, fix the root cause (no retries-until-green) and restart the count at 1.
- [ ] **Step 9 (Android, own AVD).** Run `adb devices`.
  - **If no device is listed:**
    - `avdmanager create avd -n suite-d -k "system-images;android-37.0;google_apis;x86_64" -d pixel_6 -p <scratch>/avd/suite-d.avd`, then write `<scratch>/avd/suite-d.ini` (Write tool) with `path=<scratch>/avd/suite-d.avd` and `target=android-37`.
    - Run three times: `env -C <wt> ANDROID_AVD_HOME=<scratch>/avd E2E_AVD=suite-d E2E_EMULATOR_PORT=5596 SUPABASE_WORKDIR=<scratch>/stack E2E_ENV_FILE=<scratch>/stack/e2e.env.json E2E_ARTIFACTS_ROOT=<scratch>/artifacts scripts/e2e/run.sh android --keep suite_d_test.dart`.
  - **If a device is already listed** (someone else's emulator): the runner would reuse it, so follow `docs/testing/e2e-suites.md` §7 instead:
    - boot your own AVD on console port 5596 (`ANDROID_AVD_HOME=<scratch>/avd`);
    - `adb -s emulator-5596 reverse tcp:57321 tcp:57321`;
    - run `flutter drive --driver=test_driver/integration_test.dart --target=integration_test/suite_d_test.dart -d emulator-5596 --dart-define-from-file=<scratch>/stack/e2e.env.json --dart-define=E2E=true` from `<wt>/app` (via `env -C`, with `E2E_SCREENSHOT_DIR=<scratch>/android`), three times.
    - Before each run, reset and seed the stack: `env -C <wt> SUPABASE_WORKDIR=<scratch>/stack E2E_ENV_FILE=<scratch>/stack/e2e.env.json scripts/e2e/supabase-up.sh`, then `env -C <wt> SUPABASE_WORKDIR=<scratch>/stack dart scripts/seed-e2e.dart`.
  - Expected: 3 passes. **If the system image is missing or the emulator cannot boot**, record the exact error. The PR then says that Android was not run, and why. Never claim an Android pass you did not see.
- [ ] **Step 10 (network audit evidence).** Run `env -C <wt>/app flutter test test/e2e_fixtures/suite_d_harness_test.dart --plain-name "fails the case when the body reached a non-local host"`. Expected: pass. This proves that a non-local request fails the case. Note in the PR that every Suite D case runs under `runNetworkAudited` and that every shot runs `expectNoRemoteImages`.
- [ ] **Step 11 (teardown: only what you started).**
  - `supabase --workdir <scratch>/stack stop --no-backup`
  - If you booted an emulator: `adb -s emulator-5596 reverse --remove tcp:57321`, then `adb -s emulator-5596 emu kill`.
  - Leave `<scratch>` contents in place (scratchpad).
- [ ] **Step 12:** `git -C <wt> status`. Expected: clean (artifacts are outside the repo).

---

### Task 8: A6 tracker, A7 drift check, A8 PR, A9 hand-off

- [ ] **A6: index.md: no change.** This issue adds tests only. No screen's Code, V-Spec or V-Art status is fixed by it: the divergences are filed (#F, #C; #495 already exists), not fixed. So `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` is not edited (hotspot rule: only rows for screens this change fixes). State this in the PR.
- [ ] **A7 Step 1:** `git -C <wt> fetch origin`
- [ ] **A7 Step 2:** `git -C <wt> log origin/master..HEAD --oneline`. Expected: only this branch's commits (the plan commit plus Tasks 1–6). **If any foreign commit appears, STOP**: do not push, and report `STOPPED foreign commits on agent/issue-435-e2e-suite-d`.
- [ ] **A7 Step 3:** `git -C <wt> log HEAD..origin/master --oneline`. If master moved, check whether #502, #508 or #493 merged. If so, read `gh pr diff <n> --repo Maortz/allergy-detector --name-only` for any overlap with this branch's files. Only `product_flow_page.dart` / `settings_page.dart` (additive) and `pubspec.yaml` can overlap. Note it in the PR; do not rebase or force-push.
- [ ] **A7 Step 4:** `git -C <wt> grep -n --untracked -e "/hom[e]/" -- docs app/integration_test app/test`. Expected: no output.
- [ ] **A8 Step 1:** `git -C <wt> push -u origin agent/issue-435-e2e-suite-d` (never `--force`).
- [ ] **A8 Step 2:** With the Write tool, write `<scratch>/pr-body.md` containing:
  - `Closes #435`
  - **Summary:** the files added, plus the additive page-object methods and the dev dependency.
  - **Cases:** the run/skipped table, with links to #495, #F and #C.
  - **Network audit:** design and limits.
  - **Interpretations:** FAV-01 status, FDB-02 fakes, HIS-02 seeding, help tips/weekly tip push, contact §5.5-vs-§7.3.
  - **Verification:** analyze (both forms), `flutter test --exclude-tags golden` count, the E2E-mode step, 3 web runs (run ids, pass/skip counts), Android result (or the exact reason it was not run), the network-audit test.
  - **Filed divergence issues:** #F, #C (linked from #425).
  - **Conflicts to expect:**
    - #502 may add a `ProductDetailsPage` that overlaps `ProductFlowPage.toggleFavorite/openReport`;
    - #508's harness DB client could replace `SuiteDDb` if RLS lands;
    - #493 rewrites `run.sh`, whose documented commands may change.
  - **index.md:** no change (test-only).
  - Last line exactly: `🤖 Generated with [Claude Code](https://claude.com/claude-code)`
- [ ] **A8 Step 3:** `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-435-e2e-suite-d --title "[e2e] Suite D: favorites, scan history, feedback/report flows & content screens (#435)" --body-file <scratch>/pr-body.md`. Record the PR URL.
- [ ] **A9 Step 1:** `gh issue comment 435 --repo Maortz/allergy-detector --body "Implementation PR: <PR URL>. Divergences filed: #F, #C (plus existing #495)."`
- [ ] **A9 Step 2:** `gh issue edit 435 --repo Maortz/allergy-detector --remove-label agent-in-progress`

Never merge the PR.
