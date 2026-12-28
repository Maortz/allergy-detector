# E2E Suite D (issue #435): favorites, scan history, feedback and content screens

## 1. Scope

Suite D covers issue #435: favorites, scan history, saved products, the product report, the AI feedback assistant, the contact sheet and the content screens (help center, help tips, weekly tip, about, app preferences).

It uses the shared #432 harness (`E2eApp`, `E2eBackend` and its on/off switch, the waits, `takeShot`/`E2eShot`, and the `MainShellPage`, `SettingsPage` and `ProductFlowPage` page objects). How suites are laid out, the web rule and the harness API are in [`e2e-suites.md`](e2e-suites.md). This page covers only what Suite D adds.

Suite D files (all under `app/`):

| Path | Responsibility |
|---|---|
| `integration_test/suite_d_test.dart` | The cases |
| `integration_test/support/suite_d/suite_d_network_audit.dart` | `leavesMachine`, `AuditingHttpClient`, `auditNetwork`, `runNetworkAudited`, `remoteImageUrls`, `expectNoRemoteImages` |
| `integration_test/support/suite_d/suite_d_audit_probe.dart` | `EgressProbe`: AUDIT-01's lifecycle request probe |
| `integration_test/support/suite_d/suite_d_url_launcher.dart` | `RecordingUrlLauncher`, `recordUrlLaunches({launches})` |
| `integration_test/support/suite_d/suite_d_data.dart` | Pure-Dart test data (`SuiteDData`) |
| `integration_test/support/suite_d/suite_d_shots.dart` | `SuiteDShots`: every screenshot id |
| `integration_test/support/suite_d/suite_d_db.dart` | `SuiteDDb.feedbackRows` (service-role `E2eDb`), FDB-03's `insertControlRow` and `rowsVisibleToApp` (the app's anonymous client) |
| `integration_test/support/suite_d/suite_d_history.dart` | `seedSyntheticHistory` (HIS-02) |
| `integration_test/support/suite_d/suite_d_screens.dart` | `pushOnAppNavigator`, `scrollToEnd`, `expectNoFrameworkErrors` |
| `integration_test/support/pages/favorites_page.dart` | Favorites tab |
| `integration_test/support/pages/scan_history_page.dart` | Scan history (drawer) |
| `integration_test/support/pages/saved_products_page.dart` | Saved products (drawer) |
| `integration_test/support/pages/report_issue_page.dart` | `FeedbackScreen` and its success screen |
| `integration_test/support/pages/help_center_page.dart` | Help center, with its AI and contact entries |
| `integration_test/support/pages/ai_feedback_page.dart` | `AiFeedbackScreen` |
| `integration_test/support/pages/contact_page.dart` | `ContactScreen` (bottom sheet) |
| `integration_test/support/pages/product_flow_page.dart` | Added: favorite toggle, report entry. `searchAndOpen` now goes through `SearchPage` (#530) |
| `integration_test/support/pages/settings_page.dart` | Added: `openAppPreferences()` |
| `test/e2e_fixtures/suite_d_harness_test.dart` | Host tests: network audit and url_launcher recorder |
| `test/e2e_fixtures/suite_d_manifest_test.dart` | Host tests: shots and test data |

The only manifest change is the dev dependency `url_launcher_platform_interface`.

## 2. Cases

Personas come from the fixture manifest (`E2ePersona`).

| ID | Persona | Asserted (spec §) | Status |
|---|---|---|---|
| FAV-01 | `peanutMilk` | Caution product → heart → `נוסף למועדפים`; listed on the Favorites tab with its brand; opens details still Caution and favorited, also after a relaunch (tracker §3 FavoritesScreen) | run |
| FAV-02 | `peanutMilk` | Removing the last favorite shows the empty state (`לא שמרת מוצרים עדיין`) on the tab and on saved products; `סרוק מוצר` goes to the Scan tab | run |
| HIS-01 | `peanutMilk` | Three barcode scans listed newest first, with relative times from the injected clock (`לפני 5 דקות`, `לפני שעתיים`, `אתמול`) (nav-drawer-user §3 row 2) | run |
| HIS-01 (status) | `peanutMilk` | Each barcode-scanned history row keeps its Avoid / Caution / Safe status | run |
| HIS-01 (search) | `peanutMilkShowAll` | Products opened from search keep their order, time and status in the history | run |
| HIS-02 | `peanutMilk` | History capped at `ScanHistoryService.maxEntries` (50); the two oldest entries are dropped, the newest scans are on top | run |
| SAV-01 | `peanutMilk` | Saved products: empty state, then one favorite listed with its brand, which opens its details (nav-drawer-user §3 row 3) | run |
| FDB-01 | `peanutMilk` | Report screen: product context card (name, barcode), `allergens_wrong` preselected (report-issue §4.2, §4.4, §6.2) | run |
| FDB-02 | `peanutMilk` | Submit an `ingredients_wrong` report → success screen, one new `feedback_reports` row, no AI session, no GitHub issue (report-issue §5.5, §6.3) | run |
| FDB-03 | `peanutMilk` | Cancel pops back to details; no row stored (report-issue §5.6). A positive control first stores one `other` row through the app's `FeedbackService` and checks that `SuiteDDb.feedbackRows` sees it, so the "no row" check can fail, and that the app's own session cannot read it (RLS, #607) | run |
| FDB-04 | `peanutMilk`, backend down | Submit shows the error toast and stays on the form; a retry after `comeBack` succeeds (report-issue §5.5) | run |
| AIF-01 | `peanutMilk` | AI assistant renders the scripted clarifying question and final markdown; "צור דיווח" files issue #9001 through the recording GitHub fake | run |
| CNT-01 | `peanutMilk` | One address row (`kContactEmail`), no phone or hours rows, the product-mistake note; the row asks the platform to launch `mailto:<address>` (contact-us §4.2, §4.5, §5.7) | run |
| CNT-02 | `peanutMilk` | Empty submit: two inline errors (subject, message) and no launch; valid form: one `mailto:` launch with the subject and message, the form stays, nothing says the message was sent (contact-us §5.3, §5.4, §5.5) | run |
| CNT-02 (mail unavailable) | `peanutMilk` | The recorder answers "not launched": the mail-unavailable card shows and the typed message stays (contact-us §5.6) | run |
| CNT-02 (copy) | `peanutMilk` | Inline errors use the §5.3 copy | run |
| CON-01 | `peanutMilk` | Help center (FAQ expands), help tips, weekly tip, about and app preferences render with no framework error; back returns each time | run |
| AUDIT-01 | none | Not a #435 case: the network audit's self-check (§4). A probe widget's requests from `initState`, `build`, a post-frame callback and a future started in `initState` are blocked and recorded, and they fail a case run under `runNetworkAudited`; after the audit the same sites get a real client | run |

## 3. Seams and interpretations

- **CNT-01: url_launcher recorder.** `integration_test` cannot observe an Android intent (dialer, mail app) or a new browser window: both leave the app under test. So `recordUrlLaunches()` installs a `UrlLauncherPlatform` that records each launch and answers "launched". The url_launcher platform call is the observable contract, and the app stays in the foreground. `addTearDown` restores the real platform, also when a case fails. `recordUrlLaunches(launches: false)` answers "not launched" instead, for CNT-02 (mail unavailable). On Android the real plugin throws `ACTIVITY_NOT_FOUND` there; the widget tests cover that path.
- **Search waits for the typed results (#512, #530).** Since #516, `SearchScreenContent` loads the unfiltered list only when it opens; focusing the field starts no load. The remaining race is in the test: `enterText` does not pump a frame, so a finder checked right after it still sees the list from before typing, and a tap can land on a stale row (#530). FAV-01 and HIS-01 (search) use `ProductFlowPage.searchAndOpen`, which goes through `SearchPage.open()`/`search()`/`openRow()`: it pumps after typing, waits for the skeleton to go, waits until the target row is hit-testable, then taps it.
- **Help tips and weekly tip are pushed directly.** The spec defers their entry points (search-scan §7.3 tip cards, community-hub §7.2 non-tappable insight cards), so CON-01 pushes both screens on the app's own navigator with `pushOnAppNavigator`.
- **HIS-02 seeding.** The fixture catalog has 24 products and the history dedupes by product id, so real scans cannot reach the cap. HIS-02 first records 49 synthetic entries through the app's own `ScanHistoryService.record` (never raw SharedPreferences keys), then scans three fixtures.
- **FDB-02 and the fakes.** The case table's "fake GitHub/Gemini recorded the expected call" is read as "a product report creates no AI session and no GitHub issue". A product report goes to `feedback_reports`; only the AI assistant (AIF-01) files a GitHub issue.
- **FAV-01 status.** The Favorites tile has no status (tracker §3 list variant), so "listed with correct status" is asserted on the details screen the tile opens.
- **FDB opens the Avoid fixture by barcode.** `peanutMilk`'s default filter hides Avoid products from lists, so the FDB cases reach the product through the scan path; they assert the report flow only.
- **No contact success state (#707).** The app only opens the user's mail app and cannot know whether the mail was sent, so CNT-02 asserts that nothing claims it was. `contact-us.md` §5.5 and §7.3/§7.4 now agree.

## 4. Network audit

Every Suite D case runs inside `runNetworkAudited`, and every screenshot first runs `expectNoRemoteImages`.

- `runNetworkAudited` runs the case under `http.runWithClient`, so every `http.Client()` created inside the case (and the top-level `http.get`/`http.post` helpers) is an `AuditingHttpClient`. A request to a host other than `127.0.0.1`/`localhost` is recorded, never sent, and fails the case when it ends, even if the app swallowed the error.
- That includes widget lifecycle code: `initState`, `build`, post-frame callbacks, and the timers, futures and microtasks they start. Under the live `IntegrationTestWidgetsFlutterBinding` the engine runs each frame in the zone in which `onBeginFrame`/`onDrawFrame` were registered, which is outside the case. So `auditNetwork` (which `runNetworkAudited` wraps) re-registers both inside the audit zone while the case runs and back outside it when it ends.
- AUDIT-01 proves this on the live binding, so it runs on web and Android with the suite. A host test cannot prove it: `test/flutter_test_config.dart` installs the automated binding, which builds widgets in the caller's zone.
- `expectNoRemoteImages` walks the widget tree for `NetworkImage`s (plain or wrapped in `ResizeImage`, in an `Image` or a `BoxDecoration`) whose URL leaves the machine. That covers image loads that go through dart:io's `HttpClient` instead of `package:http`.
- Only `http`/`https`/`ws`/`wss` URIs to another host count. `data:`, `asset:`, `blob:`, `file:` and relative URIs never do (pinned by the `leavesMachine` table in `suite_d_harness_test.dart`).

Limits:

- Supabase traffic is local by construction: `E2eBackend` refuses a non-local `SUPABASE_URL`.
- GitHub and Gemini are #430 fakes (`MockClient`, scripted session), so a *recorded* GitHub issue is never *sent*.
- Browser-level fetches that bypass Dart are not intercepted. Fonts and assets are bundled (#429) and served by the local `flutter drive` web server.
- Code the engine calls outside a frame through a callback registered before the case (a platform-channel handler, a metrics or lifecycle change) keeps its registration zone, so a client it creates is not audited. `lib/` registers no such handler today.

## 5. Database access

`feedback_reports` has row level security (#607): any client may file a report, but only admins may read, change or delete one. So `SuiteDDb.feedbackRows` reads it with the service-role harness client (`E2eDb`, #434), which bypasses RLS and does not go through `E2eBackend.network`. The "Product report" group opens that client in `setUpAll`, demotes the app's anonymous user (`profiles.is_admin = false`) and disposes the client in `tearDownAll`. It needs the `E2E_SERVICE_ROLE_KEY` define that `scripts/e2e/run.sh` passes; with `--external-backend`, export the key first (see [e2e-runner.md](e2e-runner.md#the-service-role-key-harness-only)), or FDB-01..04 fail with `E2E: E2E_SERVICE_ROLE_KEY missing …`. FDB-03's positive control still inserts through the app's `FeedbackService`, and then checks that the app's own session reads no report back (`SuiteDDb.rowsVisibleToApp`). The report cases compare row counts before and after (deltas), never absolute counts, so a re-run on a stack that was not reset still passes.

## 6. Running it

Use a stack of your own; `db reset` wipes the stack it runs on. Copy `<repo>/supabase` to `<scratch>/stack/supabase`, then in its `config.toml` set `project_id = "allergy-detector-suite-d"` and move every `54xxx` port to `57xxx` (`54320`–`54329` → `57320`–`57329`). Check with `ss -ltn` that the range and your chromedriver port are free.

Web, from `<repo>`:

```bash
SUPABASE_WORKDIR=<scratch>/stack \
E2E_ENV_FILE=<scratch>/stack/e2e.env.json \
E2E_ARTIFACTS_ROOT=<scratch>/artifacts \
E2E_CHROMEDRIVER_PORT=4466 \
scripts/e2e/run.sh web --keep suite_d_test.dart
```

Android: if `adb devices` lists no device, create your own AVD under `ANDROID_AVD_HOME=<scratch>/avd` and let the runner boot it:

```bash
ANDROID_AVD_HOME=<scratch>/avd avdmanager create avd -n suite-d -k "system-images;android-37.0;google_apis;x86_64" -d pixel_6
ANDROID_AVD_HOME=<scratch>/avd E2E_AVD=suite-d E2E_EMULATOR_PORT=5596 \
SUPABASE_WORKDIR=<scratch>/stack E2E_ENV_FILE=<scratch>/stack/e2e.env.json \
E2E_ARTIFACTS_ROOT=<scratch>/artifacts \
scripts/e2e/run.sh android --keep suite_d_test.dart
```

If someone else's emulator is already listed, the runner would reuse it, so follow [`e2e-suites.md` §7](e2e-suites.md#7-running-suite-a) instead: boot your own AVD on console port 5596, `adb -s emulator-5596 reverse tcp:57321 tcp:57321`, reset and seed with `scripts/e2e/supabase-up.sh` and `dart scripts/seed-e2e.dart` (both with `SUPABASE_WORKDIR=<scratch>/stack`), then run `flutter drive --target=integration_test/suite_d_test.dart -d emulator-5596` from `<repo>/app` with `--dart-define-from-file=<scratch>/stack/e2e.env.json --dart-define=E2E=true`.

Teardown (only what you started): `supabase --workdir <scratch>/stack stop --no-backup`; if you booted an emulator, `adb -s emulator-5596 reverse --remove tcp:57321`, then `adb -s emulator-5596 emu kill`.
