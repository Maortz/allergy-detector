# How E2E suites are built (issue #432)

Part of epic #425. This page describes how the `flutter drive` suites under `app/integration_test/` are put together. It uses Suite A (#432) as the example. Suites B–D (#433–#435) follow the same layout. Suite C (#434) adds a harness-only service-role client for DB assertions and admin promotion; see [e2e-suite-c.md](e2e-suite-c.md). The framework choice is in [e2e-framework-decision.md](e2e-framework-decision.md). The runner is in [e2e-runner.md](e2e-runner.md). The fixtures are in [`scripts/README.md`](../../scripts/README.md).

## 1. Layout

```
app/integration_test/
  suite_a_test.dart            # one file per suite: the cases, tagged with their ids
  suite_b_test.dart            # Suite B (#433): search, scan, allergen status
  support/
    fixtures/                  # the #428 fixture manifest (canonical location)
      e2e_fixture_data.dart    #   pure-Dart data, also read by the seed CLI
      e2e_fixtures.dart        #   personas, prefs presets, app-model conversion
    harness/                   # shared, web-safe test plumbing (section 3)
    pages/                     # page objects, one per file
      onboarding_page.dart
      main_shell_page.dart     #   bottom tabs, user drawer, Home chips, D-2 copy
      settings_page.dart       #   settings, allergen management, profile edit
      product_flow_page.dart   #   search → details, barcode → details
      search_page.dart         #   active-search overlay: query, rows, row status + colour, states, scroll
      product_details_page.dart #  status pill / avoid banner, chips, ingredients highlight, share, back
      scan_page.dart           #   Scan tab: injected barcode, recently-scanned card
    suite_a/
      suite_a_shots.dart       # Suite A's screenshot ids (pure Dart)
    suite_b/
      suite_b_shots.dart       # Suite B's screenshot ids (pure Dart)
      suite_b_queries.dart     # Suite B's search queries, pinned against the seed (pure Dart)
```

- One page object per file. A new suite adds new page files, or adds methods to an existing page object. It never forks one.
- Each suite owns its `support/suite_<x>/` folder and its shot list. Suites never edit each other's lists.
- `e2e_poc_test.dart`, `offline_test.dart` and `search_filter_test.dart` predate this layout. They belong to other suites.

## 2. The web rule

**No relative `import`, `export` or `part` in `app/integration_test/` may resolve outside `app/integration_test/`.** `package:` and `dart:` imports are fine.

Why: the web build of `flutter drive` roots its file system at `integration_test/`. A suite that imports `../test_fixtures/…` compiles for Android but fails on Chrome with "File not found" (#432, the same finding as #491). The fixture manifest was therefore moved into `support/fixtures/`.

- `app/test/e2e_fixtures/integration_test_layout_test.dart` enforces the rule on every `flutter test` run.
- `app/test_fixtures/e2e_fixtures.dart` and `e2e_fixture_data.dart` are one-line `export` shims. They exist so `test/` files and other branches can keep importing the old path. New code imports from `integration_test/support/fixtures/`. The same test pins that the shims stay shims.
- Also, no `dart:io` anywhere under `integration_test/`.

## 3. Harness API (`support/harness/`)

| File | API | What it does |
|---|---|---|
| `e2e_network.dart` | `E2eBackendSwitch` (`isDown`, `goDown()`, `comeBack()`) | `http.BaseClient` that every Supabase request goes through; while down, every request fails with `ClientException('Connection refused …')` |
| `e2e_backend.dart` | `E2eBackend.network`, `E2eBackend.ensureInitialized()` | One-time Supabase bootstrap from `SUPABASE_URL` / `SUPABASE_KEY` (local URLs only), through `network`, plus a best-effort anonymous session, like `main()` |
| `e2e_waits.dart` | `kE2eTimeout` (45 s) | Upper bound for any single wait. With the backend down, AppShell took about 23 s on web to reach its catalog error state (ONB-07). |
| | `pumpUntil(tester, condition, reason:)` | Pumps 100 ms frames until the condition holds; fails with `Timed out after … waiting for <reason>` |
| | `pumpUntilFound(tester, finder)` / `pumpUntilGone(tester, finder)` | Finder-based waits |
| | `settle(tester)` | `pumpAndSettle` capped at 10 s. **Safe only because the harness always mounts `MyApp(services: E2EAppServices())`**, whose Scan laser is frozen (#430). Prefer the finder waits. |
| `e2e_shot.dart` | `E2eShot(id, screen, description)`, `caseId`, `idPattern` | A named screenshot (pure Dart) |
| `e2e_screenshots.dart` | `takeShot(tester, shot)` | Validates the id, refuses duplicates, converts the Android surface once per test, takes the screenshot |
| `e2e_system.dart` | `pressSystemBack(tester)` | Sends the engine's `popRoute` message, then settles |
| | `recordSystemNavigatorPop(tester)` | Records `SystemNavigator.pop` instead of exiting; removed by `addTearDown` |
| | `setPlatformBrightness(tester, brightness)` | Sets `platformBrightnessTestValue`, then settles |
| `e2e_share.dart` | `recordNativeShare(tester)`, `kSharePlusChannel` | Records share_plus `share` requests (Android) and answers success, so the app takes its native path and no OS sheet opens; removed by `addTearDown` |
| `e2e_app.dart` | `E2eApp.launch(tester, persona:)` | Backend bootstrap, persona prefs, `TestTextInput` registered, platform brightness pinned to light, app mounted and settled (Home skeleton loaded, theme animation done) |
| | `app.relaunch()` | Stands in for an app restart (section 4) |
| | `app.waitForPrefs(predicate, reason:)` | Waits until the stored preferences match |

The onboarding and allergen-management grids are lazy. At 412×915 only one onboarding row fits, so page objects scroll a card into view (from the top of the grid) before reading or tapping it.

Never use fixed sleeps. Never `pumpAndSettle` without the cap. When a wait flakes, use a better finder or condition, or raise `kE2eTimeout`.

## 4. State reset

- **Per suite (database):** the runner runs `supabase db reset` and `seed-e2e` once before each suite run. Suite A never writes to the database. It only reads the catalog and products, and signs in anonymously. So that reset is the whole database story.
- **Per case (local state):** `E2eApp.launch` runs `persona.applyTo(prefs)`. This clears SharedPreferences (including the search cache and the local scan history) and writes the persona's preset. Cases do not depend on each other.
- **Relaunch:** a real kill or page reload would also end the test process. `E2eApp.relaunch()` therefore:
  1. unmounts the whole tree;
  2. calls `SharedPreferences.reload()`, which re-reads the platform store (localStorage on web, the prefs file on Android);
  3. mounts a fresh `MyApp` with fresh `E2EAppServices`, so `AppShell` re-runs its cold-start load.

  `AppShell` writes profile keys one after another, asynchronously. So before a relaunch, call `app.waitForPrefs(...)` on the exact key the case asserts afterwards.

## 5. Seams used

| Seam | Used by | Why this and not the real thing |
|---|---|---|
| `E2eBackend.network` (`E2eBackendSwitch`) | ONB-07 "backend stopped" | The test process cannot stop Docker containers (least of all from inside Chrome), and a shared stack must never be touched. `goDown()` gives the same connection error as a stopped stack; `comeBack()` stands for the restart. Deterministic on both platforms. |
| `platformBrightnessTestValue` | SET-02 "system dark" | `adb shell cmd uimode night yes` and CDP `prefers-color-scheme` emulation both reach the app as `PlatformDispatcher.platformBrightness`. The test drives exactly that input, in-process, on both platforms. The host-level triggers are not driven. `launch` pins it to light, so device dark mode cannot leak into SET-01. |
| `pressSystemBack` + `recordSystemNavigatorPop` | NAV-02 | `popRoute` on `flutter/navigation` is what Android's back key and the web engine's `popstate` handler deliver. At the root the framework calls `SystemNavigator.pop`; on Android that would exit the app (and end the test), so that one call is recorded and asserted. The browser-chrome back button cannot be pressed from inside the page. |
| `E2EAppServices.barcodeInjector` | PRF-01, PRF-02 | Opens product details through the camera-scan path on both platforms (#430). PRF-01 needs it after sesame is added: the product becomes Avoid, and `peanutMilk`'s default filter hides Avoid products from lists (`settings-profile.md §5.3`). |
| `E2eApp.relaunch` | ONB-04, SET-01, SET-03 | See section 4. |
| `E2eBackend.network` (`E2eBackendSwitch`) | SRC-14, SRC-15 "backend stopped" | Same reason as ONB-07: a stopped Docker stack cannot be driven from the test process, and a shared stack must never be touched. SRC-15 calls `comeBack()` before retry. |
| `E2EAppServices.clock` (`ManualClock.advance`) | SRC-15 "stale cache" | `SearchScreenContent` reads cache freshness from the injected clock (#430). Advancing it past `SearchCache.staleThreshold` makes the cached entry stale without waiting 30 minutes. |
| `recordNativeShare` | DET-01 (Android) | A request on share_plus's channel is exactly what opens the native sheet. `integration_test` can neither see nor dismiss native UI (e2e-framework-decision.md), and an open sheet would cover later cases. The web part drives the real fallback path (clipboard toast). |
| `E2EAppServices.barcodeInjector` | SCN-01, SCN-02 | The camera is disabled in E2E (#430); injection drives the same `onDetect` path as a real scan, on both platforms. |

## 6. Screenshots

Suite A uses an interim helper until #491 (#439's `checkpoint()` / `E2eCheckpoint`) merges:

- `E2eShot` has the same fields as `E2eCheckpoint` (`id`, `screen`, `description`).
- `takeShot` ports `checkpoint()`'s logic:
  - ids must match `^[A-Z]{2,4}-\d{2,3}-[a-z0-9]+(?:-[a-z0-9]+)*$` (`<CASE-ID>-<step>`);
  - an id can be taken only once per process;
  - the Android surface is converted once per test.
- `screen` is a slug from the §1/§2 tables of [`index.md`](../superpowers/specs/2026-05-19-stitch-screens/index.md). The layout test checks it.
- The driver writes `$E2E_SCREENSHOT_DIR/<id>.png`. The runner puts them in `<run dir>/<platform>/<suite>/screenshots/`.

Migration once #491 merges (tracked in a follow-up issue):
1. Spread `SuiteAShots.all` into `E2eCheckpoints.all`.
2. Replace `takeShot` with `checkpoint`.
3. Delete `e2e_screenshots.dart` and `e2e_shot.dart`, and update this section.

Suite B (#433) uses the same interim helper (`SuiteBShots`). #497's migration covers it too.

## 7. Running Suite A

Web, on a stack of your own. On a shared machine, never reset someone else's stack: `db reset` wipes it. Copy `<repo>/supabase` to `<scratch>/stack/supabase`, then in its `config.toml` give it its own `project_id` and move every `54xxx` port to a free range (for example `56xxx`). Then, from `<repo>`:

```bash
SUPABASE_WORKDIR=<scratch>/stack \
E2E_ENV_FILE=<scratch>/stack/e2e.env.json \
E2E_ARTIFACTS_ROOT=<scratch>/artifacts \
E2E_CHROMEDRIVER_PORT=<free port> \
scripts/e2e/run.sh web --keep suite_a_test.dart
```

Suite B: the same commands with `suite_b_test.dart`.

Afterwards: `supabase --workdir <scratch>/stack stop --no-backup`, then delete `<scratch>/stack`.

On a machine of your own, `just e2e-web suite_a_test.dart` is enough.

Android: the runner's `android` and `all` targets reuse **any** running emulator. On a shared machine, boot your own AVD instead, under an isolated `ANDROID_AVD_HOME` and on a free console port, and drive only that serial:

```bash
ANDROID_AVD_HOME=<scratch>/avd avdmanager create avd -n e2e -k "system-images;android-37.0;google_apis;x86_64" -d pixel_6
ANDROID_AVD_HOME=<scratch>/avd emulator -avd e2e -port <port> -read-only -no-window -no-audio -no-boot-anim -no-snapshot -gpu swiftshader_indirect
SUPABASE_WORKDIR=<scratch>/stack E2E_ENV_FILE=<scratch>/stack/e2e.env.json scripts/e2e/supabase-up.sh
SUPABASE_WORKDIR=<scratch>/stack dart scripts/seed-e2e.dart
adb -s emulator-<port> reverse tcp:<api port> tcp:<api port>
# from <repo>/app:
E2E_SCREENSHOT_DIR=<scratch>/android flutter drive --driver=test_driver/integration_test.dart \
  --target=integration_test/suite_a_test.dart -d emulator-<port> \
  --dart-define-from-file=<scratch>/stack/e2e.env.json --dart-define=E2E=true
```

Teardown: `adb -s emulator-<port> reverse --remove tcp:<api port>`, then `adb -s emulator-<port> emu kill`, then delete `<scratch>/avd`.

## 8. Suite A cases

Personas are from the fixture manifest. Allergen names come from `E2eAllergens.*.nameHe`, never from literals (DD-7).

| ID | Persona | Asserted (spec) | Status |
|---|---|---|---|
| ONB-01 | `fresh` | Title, `שלב 1 מתוך 2`, `בחרו אלרגנים (0 נבחרו)`; first card at the right edge, second to its left (RTL); every catalog allergen reachable (onboarding-allergen-selection) | run |
| ONB-02 | `fresh` | Counter 1→2→1→2; DD-13 `check_circle` badge tracks the selection | run |
| ONB-03 | `fresh` | Continue → step 2 (`שלב 2 מתוך 2`, `כמעט סיימנו!`, no `אפשר התראות`, #682) → finish → Home chips are exactly peanut + milk (home-dashboard) | run |
| ONB-04 | `fresh` → onboarded | Relaunch goes straight to Home, chips kept | run |
| ONB-05 | `fresh` | Continue disabled with 0 selected, no step 2, no message (§5.1) | run |
| ONB-06 | `fresh` | ✕: no crash, still step 1, selection kept (§4.1 "TBD — likely no-op") | run |
| ONB-07 | `fresh`, backend down | No onboarding, `נסה שוב` retry; after `comeBack` + retry the grid loads (behaviour only; no spec copy for this state) | run |
| PRF-01 | `peanutMilk` | Sesame-only product Safe → add sesame (`אלרגנים פעילים: 3`) → Avoid (allergen-management, product-details-*) | run |
| PRF-02 | `peanutMilk` | Peanut-only product Avoid → remove peanut (`אלרגנים פעילים: 1`) → Safe | run |
| SET-01 | `peanutMilk` | `כהה` persists across a relaunch; Home, search, details, settings are dark (settings-profile) | run |
| SET-02 | `peanutMilk` | `מערכת` follows platform brightness dark → light | run |
| SET-03 | `peanutMilk` | Drawer greets `שלום, משתמש`; after editing the name it greets `שלום, <name>`, also after a relaunch (profile-edit, nav-drawer-user §4.1) | run |
| SET-04 | `peanutMilk` | Every drawer row (§3 copy) opens its destination; back returns to the shell | run |
| SET-04 (highlight) | `peanutMilk` | Reopened drawer highlights the visited row (nav-drawer-user §5.3, #494) | run |
| SET-05 (drawer) | `peanutMilk` | D-2 guest dialog copy (#674); cancel keeps the session; confirm → fresh onboarding, profile cleared (_dialogs D-2) | run |
| SET-05 (settings) | `peanutMilk` | Confirm from Settings lands on onboarding with no Settings route left (D-2) | run |
| NAV-01 | `peanutMilk` | Tabs `בית`, `סריקה`, `קהילה`, `מועדפים` right → left; each renders; each tab's State is kept (IndexedStack) | run |
| NAV-02 | `peanutMilk` | Back closes the drawer, pops a two-level route, and at the root hands exit to the platform while the app stays mounted | run |


## 9. Suite B cases

Suite B (#433): search, scan and the allergen status computation. Every status assertion also checks the DD-16 colour token, read from the theme (`context.colors`), never a hex literal. Search results come back sorted by the backend on `name_he` and the list is lazy, so `SearchPage` scrolls a row into view before asserting it, and the filter cases collect every row before asserting absence.

| ID | Persona | Asserted (spec) | Status |
|---|---|---|---|
| SRC-01 | `peanutMilkShowAll` | All 12 series rows reachable by scrolling, each with its status label + colour; the list scrolls (active-search-results) | run |
| SRC-01 (row copy) | `peanutMilkShowAll` | Row context text `בטוח לצריכה` / `מכיל <allergen>` / `חשש ל<allergen>`, DD-3 Avoid label `להימנע` (§4.4/§6.4, glossary `#product-row` Variant B) | skipped → #499 |
| SRC-02 | `peanutMilkShowAll` | Latin (`Crunchy Bites`) and mixed queries find the bidi product; name verbatim, RTL, English brand shown, no overflow | run |
| SRC-03 | `peanutMilk` | `לא נמצאו תוצאות` + `נסה מילת חיפוש אחרת או סרוק ברקוד` + `search_off` (§5.3) | run |
| SRC-04 | `peanutMilk` | Query `שו`: Safe + Caution listed, Avoid hidden (default filter) | run |
| SRC-05 | `peanutMilkShowAll` | Query `שו`: Safe, Caution and Avoid listed; the status tokens are distinct | run |
| SRC-06 | `safeOnly` | Query `שו`: only Safe listed | run |
| SRC-07 | `peanutMilkShowAll` | Safe pill (`בטוח`, `ללא אלרגנים עבורך`, green tokens); `אלרגנים שנבדקו` with blue peanut + milk chips (product-details-safe) | run |
| SRC-08 | `peanutMilkShowAll` | Caution pill (`זהירות`, `עלול להכיל אלרגנים`, amber tokens); amber milk chips; milk highlighted bold amber in ingredients (product-details-caution) | run |
| SRC-09 | `peanutMilkShowAll` | Full-width red banner `הימנע – מכיל אלרגנים`; red detected chip; peanut highlighted bold red; no `אלרגנים שנבדקו` (product-details-avoid) | run |
| SRC-10 | `peanutMilkShowAll` | Contains peanut + may-contain milk is Avoid (contains wins) | run |
| SRC-11 | `peanutMilkShowAll` | Sesame-only product is Safe | run |
| SRC-12 (row) | `noAllergens` | The every-allergen row is Safe (label + colour) | run |
| SRC-12 | `noAllergens` | Every-allergen details: Safe pill, 14 blue chips | run |
| SRC-13 | `peanutMilkShowAll` | Long name stays inside its row; no brand line in row or details; image placeholder on details; no overflow | run |
| SRC-13 (long name details) | `peanutMilkShowAll` | Long name wraps on details without overflow | run |
| SRC-13 (row placeholder) | `peanutMilkShowAll` | Image-less row thumbnail is `Icons.fastfood` (glossary `#product-row`) | skipped → #499 |
| SRC-14 | `peanutMilk`, backend down | A fresh cached query (`mayContainMilk`) still shows its row as Caution (label + colour, so a lost allergen link fails), the `מצב לא מקוון - מציג תוצאות שמורות` banner, no error state | run |
| SRC-15 | `peanutMilk`, backend down, clock + 31 min | Stale cache (`mayContainMilk`): `שגיאה בטעינת תוצאות` + `נסה שוב`, no rows; after `comeBack` + retry the rows load | run |
| SRC-16 | `peanutMilkShowAll` | Unverified product (`unverified`): row and details show the grey `לא נבדק` pill (`uncheckedText` / `uncheckedBackground`) with `המידע עוד לא אומת. בדקו את התווית`; no `אלרגנים שנבדקו`; no `בטוח` anywhere (#640) | run |
| SRC-17 | `peanutMilkShowAll` | Brand `מאפיית הכפר` lists both its products; `קרקר הכפר` and `הכפר קרקר` list only `קרקר מלוח`; `northwind` lists the two `Northwind Snacks` products (#701) | run |
| SRC-18 | `peanutMilkShowAll` | Typed `E2eBarcodes.known` lists only `חטיף תירס בוטנים` (Avoid); typed `E2eBarcodes.unknown` shows `מוצר לא נמצא במאגר` with `הוספת המוצר`, which opens the wizard with the barcode filled in; ✕ returns to search (#701) | run |
| SCN-01 | `peanutMilk` | Injected known barcode opens the product; it appears under `נסרק לאחרונה` (search-scan §7.4) | run |
| SCN-01 (status) | `peanutMilk` | Scanned contains-peanut product is Avoid on details and in the recent-scan card | run |
| SCN-02 | `peanutMilk` | Unknown barcode: the not-found sheet shows the barcode, `הוספת המוצר` and `סריקה נוספת` (search-scan §7.9, #643), never the lookup-error `שגיאה בחיפוש מוצר`; `הוספת המוצר` opens the wizard with the barcode filled in; ✕ returns to the Scan tab with no dialog; a repeat scan shows the sheet again and `סריקה נוספת` closes it; recent scans stay empty | run |
| SCN-03 | `peanutMilk` | Camera denied state | skipped (native dialog; see e2e-framework-decision.md) |
| DET-01 (Android) | `peanutMilk` | Share sends one share_plus `share` request whose text holds the Hebrew name + barcode; no clipboard toast | run (Android only) |
| DET-01 (web) | `peanutMilk` | Share falls back to the clipboard: toast `הקישור הועתק ללוח` (#391), or `שגיאה לא צפויה. נסה שוב.` when the browser denies the clipboard write (#501); no uncaught exception | run (web only) |
| DET-02 | `peanutMilk` | Back from details keeps the query and the scroll offset (±1 px); the row is still hit-testable | run |

SCN-02: the not-found state is `search-scan.md` §7.9 (#643); a failed lookup keeps the `שגיאה בחיפוש מוצר` SnackBar and never opens the sheet.
