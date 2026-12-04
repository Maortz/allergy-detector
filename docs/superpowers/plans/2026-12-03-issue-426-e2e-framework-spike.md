# Issue #426 — E2E framework spike (integration_test vs Patrol vs Maestro) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Pick the E2E framework for the epic #425. Back the choice with a decision doc and a minimal PoC that launches the app into onboarding on the `pixel` AVD and on headless Chrome, and takes one screenshot on each.

**Architecture:** The plan recommends Flutter `integration_test`, driven by `flutter drive` on both platforms. The PoC test calls `Supabase.initialize` with an in-process fake `http.Client` (`package:http/testing.dart` `MockClient`), so it needs no backend. It then pumps the real `MyApp` and asserts the onboarding screen with Hebrew text finders. A host-side driver (`test_driver/integration_test.dart`) writes the screenshots to `app/build/e2e_screenshots/`, which is gitignored.

**Tech Stack:** Flutter 3.47.7 / Dart 3.13.5, `integration_test` + `flutter_driver` (SDK packages), `supabase_flutter` 2.18.3, `http` 1.6.0 (`MockClient`), Chrome for Testing + chromedriver 158.0.8127.107, Android emulator 37.2.12 with AVD `pixel` (android-37 google_apis x86_64).

**Spec:** GitHub issue #426 (`gh issue view 426 --repo Maortz/allergy-detector`), parent epic #425.

**Planning-time validation (2026-12-03):** The planner ran the exact code in Task 1 once, from inside this worktree, and then deleted it. Results:
- Web: `flutter drive … -d web-server` with CfT Chrome and chromedriver 158.0.8127.107 printed `All tests passed.` It wrote `app/build/e2e_screenshots/onboarding_web.png` (412×915). Hebrew renders correctly.
- Android: `flutter drive … -d emulator-5584` (pixel AVD, `-read-only`) printed `All tests passed.` `assembleDebug` took 46.9s and the test 4s. It wrote `app/build/e2e_screenshots/onboarding_android.png` (1080×2400).
- `flutter analyze integration_test/e2e_poc_test.dart test_driver` reported `No issues found!`. On untouched origin/master, `flutter test` reported `+727: All tests passed!`.
- Chrome for Testing 158.0.8127.107 and its chromedriver are **already downloaded** to `/home/maortz/.cache/chrome-for-testing/158.0.8127.107/`. Task 2 reuses them.

## Global Constraints

- **All work happens in worktree `W=/home/maortz/code/allergy-detector/.claude/worktrees/issue-426`, on branch `agent/issue-426-e2e-framework-spike`.** Never check out branches in `/home/maortz/code/allergy-detector`.
- **ONE shell command per Bash call.** No `&&`, `;`, `||` or pipes. Use `git -C <W>`, `env -C <W>/app flutter …` and absolute paths, because CWD resets between calls.
- `flutter`/`dart` run from `W/app` (`env -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-426/app flutter …`).
- Never `pumpAndSettle` in E2E/PoC code. `SearchScanScreen`'s laser `AnimationController.repeat` hangs it. Use bounded `pump(Duration)` loops.
- Do not refactor app code (`app/lib/**` is untouched). Do not commit screenshots or binaries. Do not add Patrol or Maestro anywhere.
- No `sudo` and no system package installs. Chrome and chromedriver live only in `$HOME/.cache/chrome-for-testing/`.
- Emulator: run `adb devices` first. If an emulator is already running, you may use it, but never kill or wipe it. If none is running, boot `pixel` yourself on port **5584** and, at the end, shut down **only** `emulator-5584`.
- Long-running commands (emulator boot, chromedriver, `flutter drive`): use `run_in_background: true`, then wait for the completion notification or a Monitor/`until` loop. No `sleep` chains.
- Never merge PRs and never force-push. The PR body says `Refs #426`, **never** `Closes #426`.
- **Maintainer sign-off rule:** do NOT self-approve. Do NOT post anything that reads as the maintainer's confirmation. Do NOT touch the `blocked` label on any issue (#431 etc.). Do NOT edit other sub-issues.
- Commit footer: `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`. The PR body ends with `🤖 Generated with [Claude Code](https://claude.com/claude-code)`.
- Scratch dir for message/body files: `/tmp/claude-1000/s/190238241564/scratchpad`.
- If one platform genuinely cannot be made to pass at execution time, still finish the doc and open the PR. State the gap in the doc and the PR as an **unmet AC**, with the real error output, and report it. Never fake a result.

## Review Focus

1. **Hebrew text finder drift.** If onboarding copy changes, the PoC's `find.text('ברוכים הבאים ל-SafeBite')` fails. That failure is expected and correct; the doc flags Keys/Semantics identifiers (#430) as the long-term targeting strategy.
2. **Bare `flutter test` picking up `integration_test/`.** `flutter test` defaults to `test/` only. The PoC must not run in the plain `flutter test` CI step. Task 4 verifies this: the count stays `+727`, or at least the count from origin/master.
3. **Fake response without `request:`.** postgrest dereferences `response.request!` (postgrest 2.9.1 `postgrest_builder.dart:462`). Every `MockClient` response must pass `request: request`. Without it the app shows the "לא ניתן לטעון את הנתונים" error screen. Planning hit exactly this.
4. **Stale AVD lock.** `~/.android/avd/pixel.avd/hardware-qemu.ini.lock` holds pid 6922, now reused by `mpris-proxy`, so a normal boot fails with "Running multiple emulators with the same AVD". The plan boots with `-read-only`. Do not delete the lock files.
5. **Chrome sandbox on Ubuntu 23.10+.** Plain CfT Chrome aborts with "No usable sandbox!" because AppArmor restricts userns. `flutter drive` already passes `--no-sandbox` (flutter_tools `web_driver_service.dart:345`). Do not "fix" it host-side.

---

### Task 1: PoC test + driver

**Files:**
- Modify: `app/pubspec.yaml` (dev_dependencies: add `flutter_driver: sdk: flutter` right after `integration_test`)
- Create: `app/integration_test/e2e_poc_test.dart`
- Create: `app/test_driver/integration_test.dart`

**Interfaces:**
- Produces: test `app launches into onboarding`. Screenshot names `onboarding_android` / `onboarding_web`, written to `app/build/e2e_screenshots/<name>.png`. Drive command shape: `flutter drive --driver=test_driver/integration_test.dart --target=integration_test/e2e_poc_test.dart -d <device> …`

- [ ] **Step 1: Add `flutter_driver` to `app/pubspec.yaml`**

The `dev_dependencies` block becomes:
```yaml
dev_dependencies:
  flutter_test:
    sdk: flutter
  integration_test:
    sdk: flutter
  flutter_driver:
    sdk: flutter
  mockito: ^5.4.5
  build_runner: ^2.4.15
```
(`app/pubspec.lock` is gitignored at the repo root `.gitignore:13`, so only `pubspec.yaml` changes.)

- [ ] **Step 2: Create `app/integration_test/e2e_poc_test.dart`** with exactly this content. It is validated as-is and it is the deliverable.

```dart
// E2E framework spike PoC (issue #426): launch the real app widget tree and
// assert the onboarding screen renders, on both the Android emulator and
// Chrome, capturing one screenshot per platform.
//
// Hermetic by design: Supabase is initialised with an in-process fake HTTP
// client, so no backend (local or hosted) is needed. The real `main()` is not
// called because it reads SUPABASE_URL/SUPABASE_KEY from --dart-define and an
// unreachable backend makes AppShell show its error screen instead of
// onboarding (see `_allergenLoadError` in lib/main.dart). The local Supabase
// stack is a separate sub-issue (#427).
//
// Run (from app/), see docs/testing/e2e-framework-decision.md:
//   flutter drive --driver=test_driver/integration_test.dart \
//     --target=integration_test/e2e_poc_test.dart -d <device>
import 'dart:convert';

import 'package:app/main.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:integration_test/integration_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Minimal allergen catalog served by the fake backend.
const _fakeAllergens = <Map<String, Object?>>[
  {'id': 'gluten', 'name_he': 'גלוטן', 'name_en': 'Gluten', 'emoji': '🌾'},
  {'id': 'milk', 'name_he': 'חלב', 'name_en': 'Milk', 'emoji': '🥛'},
  {'id': 'peanuts', 'name_he': 'בוטנים', 'name_en': 'Peanuts', 'emoji': '🥜'},
];

/// Fake Supabase HTTP backend: serves the allergen catalog for
/// `GET /rest/v1/allergens` and answers everything else with an empty JSON
/// array, so no request ever leaves the process.
///
/// Every response must carry `request:` — postgrest reads
/// `response.request!.method` while parsing and throws on a null request.
http.Client _fakeSupabaseHttpClient() {
  return MockClient((request) async {
    const headers = {'content-type': 'application/json; charset=utf-8'};
    final body = request.url.path == '/rest/v1/allergens'
        ? jsonEncode(_fakeAllergens)
        : '[]';
    return http.Response.bytes(
      utf8.encode(body),
      200,
      headers: headers,
      request: request,
    );
  });
}

/// Screenshot name, suffixed with the platform so the Android and web runs
/// produce distinct files (`onboarding_android.png`, `onboarding_web.png`).
String _screenshotName(String base) =>
    '${base}_${kIsWeb ? 'web' : defaultTargetPlatform.name}';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    // Fresh, in-memory preferences: has_completed_onboarding is unset, so
    // AppShell must route to OnboardingScreen.
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'http://supabase.invalid',
      publishableKey: 'e2e-poc-dummy-key',
      httpClient: _fakeSupabaseHttpClient(),
      authOptions: const FlutterAuthClientOptions(
        persistSession: false,
        detectSessionInUri: false,
        autoRefreshToken: false,
      ),
      debug: false,
    );
  });

  testWidgets('app launches into onboarding', (tester) async {
    await tester.pumpWidget(const MyApp());

    // Never pumpAndSettle in E2E tests: SearchScanScreen's laser runs a
    // perpetual animation. Pump in bounded steps until onboarding appears.
    final title = find.text('ברוכים הבאים ל-SafeBite');
    for (var i = 0; i < 100 && title.evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(title, findsOneWidget);
    expect(find.text('שלב 1 מתוך 2'), findsOneWidget);
    expect(find.text('גלוטן'), findsOneWidget);

    // Give the web engine time to download its Hebrew fallback font from the
    // CDN and google_fonts time to fetch Public Sans / Inter, so the
    // screenshot shows glyphs instead of tofu boxes. Bundled fonts (#429)
    // will make this unnecessary.
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    // Android renders to a SurfaceView; it must be converted to an image
    // surface before takeScreenshot can capture it. Not needed on web.
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      await binding.convertFlutterSurfaceToImage();
      await tester.pump();
    }
    await binding.takeScreenshot(_screenshotName('onboarding'));
  });
}
```

- [ ] **Step 3: Create `app/test_driver/integration_test.dart`** with exactly this content:

```dart
// Host-side driver for `flutter drive` runs of app/integration_test/*.
//
// Writes every screenshot taken with `binding.takeScreenshot(name)` to
// `build/e2e_screenshots/<name>.png`, relative to the app/ directory that
// `flutter drive` runs from. `build/` is gitignored, so screenshots are never
// committed. See docs/testing/e2e-framework-decision.md.
import 'dart:io';

import 'package:integration_test/integration_test_driver_extended.dart';

Future<void> main() async {
  await integrationDriver(
    onScreenshot:
        (String name, List<int> bytes, [Map<String, Object?>? args]) async {
          final file = File('build/e2e_screenshots/$name.png');
          await file.create(recursive: true);
          await file.writeAsBytes(bytes);
          stdout.writeln('E2E screenshot written: ${file.absolute.path}');
          return true;
        },
  );
}
```

- [ ] **Step 4: Resolve deps.** Run `env -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-426/app flutter pub get`. Expected output: `Got dependencies!` (or `Changed N dependencies!`), with no errors.

- [ ] **Step 5: Analyze.** Run `env -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-426/app flutter analyze --no-fatal-infos`, which matches CI. Expected: `No issues found!`.

- [ ] **Step 6: Confirm gitignore of output.** Run `git -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-426 check-ignore -v app/build/e2e_screenshots/onboarding_web.png`. Expected: a match on `app/.gitignore` `/build/`.

- [ ] **Step 7: Commit**

Use Write to create `/tmp/claude-1000/s/190238241564/scratchpad/commit-426-poc.txt`:
```
test(e2e): add integration_test PoC for onboarding on Android + web (#426)

Hermetic flutter drive PoC: Supabase initialised with an in-process fake
http.Client, real MyApp pumped, onboarding asserted via Hebrew text
finders, one screenshot per platform written by test_driver to
app/build/e2e_screenshots/ (gitignored). Adds flutter_driver (SDK) dev dep.

Refs #426

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>
```
Then run, one command per call:
1. `git -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-426 add app/pubspec.yaml app/integration_test/e2e_poc_test.dart app/test_driver/integration_test.dart`
2. `git -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-426 commit -F /tmp/claude-1000/s/190238241564/scratchpad/commit-426-poc.txt`

---

### Task 2: Run the PoC on headless Chrome

**Interfaces:**
- Consumes: Task 1's drive command shape and screenshot path.
- Produces: `app/build/e2e_screenshots/onboarding_web.png`, plus the recorded result line for the doc and PR.

- [ ] **Step 1: Verify the prerequisites exist.**
  - `/home/maortz/.cache/chrome-for-testing/158.0.8127.107/chrome-linux64/chrome --version` → `Google Chrome for Testing 158.0.8127.107`
  - `/home/maortz/.cache/chrome-for-testing/158.0.8127.107/chromedriver-linux64/chromedriver --version` → `ChromeDriver 158.0.8127.107 (…)`

  If either is missing, run the doc's "Host prerequisites → Chrome" commands (Task 4), one per call.
- [ ] **Step 2: Check that port 4444 is free.** Run `ss -ltn`. No `:4444` listener should appear. If one does, pick 4445 and use it in both commands below.
- [ ] **Step 3: Start chromedriver in the background** (`run_in_background: true`): `/home/maortz/.cache/chrome-for-testing/158.0.8127.107/chromedriver-linux64/chromedriver --port=4444`
- [ ] **Step 4: Run the web PoC** (foreground, timeout 600000):
  `env -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-426/app flutter drive --driver=test_driver/integration_test.dart --target=integration_test/e2e_poc_test.dart -d web-server --browser-name=chrome --chrome-binary=/home/maortz/.cache/chrome-for-testing/158.0.8127.107/chrome-linux64/chrome --headless --browser-dimension=412x915 --driver-port=4444`
  Expected: `E2E screenshot written: …/app/build/e2e_screenshots/onboarding_web.png`, a result line `{"result":"true",…}` and `All tests passed.` Record the exact final lines for the PR.
- [ ] **Step 5: Look at the screenshot** with the Read tool on `/home/maortz/code/allergy-detector/.claude/worktrees/issue-426/app/build/e2e_screenshots/onboarding_web.png`. Expected: the onboarding screen with readable Hebrew ("ברוכים הבאים ל-SafeBite", three allergen cards). The black band in the middle is expected: it is the app's own 1×1 black `assets/images/onboarding_hero.jpg` placeholder, not a PoC defect.
- [ ] **Step 6: Stop chromedriver** with TaskStop on the background task from Step 3.

---

### Task 3: Run the PoC on the `pixel` AVD

**Interfaces:**
- Consumes: Task 1's drive command shape.
- Produces: `app/build/e2e_screenshots/onboarding_android.png`, plus the recorded result.

- [ ] **Step 1:** Run `adb devices`.
  - If an `emulator-NNNN  device` line already exists, set `SERIAL=emulator-NNNN`, **skip Steps 2–3 and Step 6** (you must not kill it), and go to Step 4.
  - Otherwise `SERIAL=emulator-5584`.
- [ ] **Step 2: Boot headless** (`run_in_background: true`):
  `/home/maortz/Android/Sdk/emulator/emulator -avd pixel -read-only -no-window -no-audio -no-boot-anim -no-snapshot-save -gpu swiftshader_indirect -port 5584`
  (`-read-only` is required. A stale `multiinstance.lock` makes a normal boot fail with "Running multiple emulators with the same AVD is an experimental feature". Do not delete lock files.)
- [ ] **Step 3: Wait for boot** (`run_in_background: true`, then wait for its completion notification):
  `timeout 420 adb -s emulator-5584 wait-for-device shell 'while [ "$(getprop sys.boot_completed)" != "1" ]; do sleep 2; done; echo booted'`
  Expected: `booted`. The quoted script runs on the device as one adb argument, so it is a single host command.
- [ ] **Step 4: Run the Android PoC** (`run_in_background: true`; timeout 600000; wait for the notification, then Read its output file):
  `env -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-426/app flutter drive --driver=test_driver/integration_test.dart --target=integration_test/e2e_poc_test.dart -d <SERIAL>`
  Expected: `✓ Built build/app/outputs/flutter-apk/app-debug.apk`, `I/flutter (…): … All tests passed!`, `E2E screenshot written: …/app/build/e2e_screenshots/onboarding_android.png`, `All tests passed.` The Gradle/AGP/KGP "support will soon be dropped" warnings are pre-existing and expected. Record the assembleDebug time and the final lines.
- [ ] **Step 5: Look at the screenshot** with Read on `/home/maortz/code/allergy-detector/.claude/worktrees/issue-426/app/build/e2e_screenshots/onboarding_android.png`. Expected: the onboarding screen at 1080×2400 with readable Hebrew.
- [ ] **Step 6: Shut down only the emulator you started:** `adb -s emulator-5584 emu kill`. Expected: `OK: killing emulator, bye bye`. Skip this step if you reused an existing emulator.

---

### Task 4: Decision doc `docs/testing/e2e-framework-decision.md`

**Files:**
- Create: `docs/testing/e2e-framework-decision.md`

**Interfaces:**
- Consumes: the recorded results from Tasks 2 and 3, which fill the "PoC results" table.

- [ ] **Step 1: Write the doc** with the content below. Change only the `PoC results` table cells marked `‹from Task N›`. Fill them with the actual values you recorded: date, pass/fail, timings. If a platform failed, write `FAILED`, paste the key error lines, and add the line **"Unmet AC: PoC does not pass on <platform>"** under the table.

````markdown
# E2E framework decision (issue #426)

Part of epic #425. Status: **Proposed. Awaiting maintainer confirmation on #426.**
Dependent sub-issues (#431 and the suites) stay `blocked` until a maintainer confirms.

## Recommendation

**Use Flutter `integration_test`, driven by `flutter drive`, on both the Android emulator and web (Chrome via chromedriver).**

- It is already a dev dependency. It needs no native Android/iOS project changes and no app-code changes.
- It passed this PoC on Flutter 3.47.7 on **both** the `pixel` AVD and headless Chrome, with screenshots.
- Tests are Dart and run **in the app process**. They reuse widget-test finders and Keys, can swap the Supabase `http.Client` for a fake, and can open a second service-role Supabase client for setup.
- The one gap is that it cannot tap native OS dialogs. This project does not need that (see Q7).

**Revisit trigger:** if a future flow truly requires tapping a native OS dialog that we cannot pre-grant or seam, move to **Patrol**. Patrol tests are `integration_test`-style Dart tests using the same finders, so migration is incremental.

## Comparison (verified against current releases, 2026-12-03)

| | Flutter `integration_test` | Patrol | Maestro |
|---|---|---|---|
| Version evaluated | Flutter SDK 3.47.7 (CI-pinned) | `patrol` 4.12.0 (pub.dev, Nov 2026) + `patrol_cli` ≥ 4.7.0 (compat table: patrol 4.9.0+ ↔ cli 4.7.0+ ↔ Flutter ≥ 3.32.0; web screenshots need patrol 4.12.0 + cli 4.8.0) | Maestro CLI 2.13.0 (27 Nov 2026) |
| Already a dependency | ✓ (`dev_dependencies`) | ✗ (package + global CLI) | ✗ (external CLI, JVM) |
| Android emulator | ✓ **validated by this PoC** | ✓, but needs native instrumentation setup (`PatrolJUnitRunner`, `androidTest/.../MainActivityTest`, test orchestrator) in `android/app` | ✓ |
| Web | ✓ **validated**: `flutter drive -d web-server` + chromedriver + Chrome | ✓ Chromium via Playwright. Needs Node ≥ 18 (**not installed** on the dev box); Playwright browsers download on first run; headed by default (`--web-headless` for CI). Web screenshots only arrived in 4.12.0 (released 9 days before this evaluation). | **Beta** ("Web support is currently in Beta", docs.maestro.dev), Chromium only, fixed viewport, en-US locale. Flutter web needs `SemanticsBinding.instance.ensureSemantics()` in app `main()` |
| Native OS dialogs (camera permission) | ✗ (pre-grant with `adb shell pm grant`, or avoid with the #430 seam) | ✓ | ✓ |
| Screenshots | ✓ both platforms (`binding.takeScreenshot` → driver `onScreenshot`), **validated** | ✓ `takeNativeScreenshot` (Android 4.10.0, web 4.12.0) | ✓ `takeScreenshot` |
| Reuses widget-test finders / `Key`s | ✓ | ✓ (`$` finders over the same Keys) | ✗: semantics tree only, Keys invisible. Needs `Semantics(identifier:)` / labels |
| In-process fakes (http client, clock, seams) | ✓ (this PoC fakes Supabase HTTP) | ✓ | ✗ black-box; needs a real backend or app-side test flags |
| Extra host tooling | Chrome + matching chromedriver | `patrol_cli` (pub global), Node ≥ 18, Playwright Chromium | Maestro CLI (+ Java 17, present), managed Chromium |
| App-code changes to adopt | none | none in `lib/`; Android Gradle + `androidTest` sources | `ensureSemantics()` in `main.dart` + Semantics labels/identifiers app-wide |

Corrections to the issue's draft table:
- Patrol web is documented as **Chromium-only**, and pub.dev does not mark it experimental. Its web screenshot support is very new (4.12.0).
- Maestro's Flutter page describes web as working "like standard web testing", but its web platform page labels web **Beta**. The Beta label is the binding one.

## Answers to the spike questions

1. **Flutter 3.47.7 on Ubuntu with `pixel` AVD + headless Chrome?** Yes for `integration_test`. Both runs passed (see PoC results). Patrol 4.12 supports Flutter ≥ 3.32 and Maestro is SDK-agnostic, but neither was trialled hands-on: Node is missing for Patrol web, and Maestro web is Beta.
2. **Perpetual `SearchScanScreen` laser animation?** Never call `pumpAndSettle`. Pump in bounded steps until a finder matches (`for (i < N && finder.evaluate().isEmpty) await tester.pump(100ms)`), as in `integration_test/e2e_poc_test.dart`. #430 adds a freezable-animation seam so screenshots are deterministic. (Patrol has the same issue; its `SettlePolicy.trySettle`/`noSettle` avoids the hang. Maestro waits for UI idle with a timeout, so a perpetual animation costs time on every step.)
3. **Screenshots on both platforms, and where?** Yes. The test calls `binding.takeScreenshot('<name>')`. On Android it first calls `binding.convertFlutterSurfaceToImage()`. The host driver `app/test_driver/integration_test.dart` writes `app/build/e2e_screenshots/<name>.png`:
   - Android: `app/build/e2e_screenshots/onboarding_android.png` (1080×2400)
   - Web: `app/build/e2e_screenshots/onboarding_web.png` (412×915, set by `--browser-dimension`)

   `app/build/` is gitignored. `flutter drive` also writes `app/build/integration_response_data.json`.
4. **Targeting Hebrew/RTL text?** Text finders match the exact Hebrew string (`find.text('ברוכים הבאים ל-SafeBite')`), independent of RTL layout. They worked on both platforms. Copy changes break them, so real suites should target `Key`s / `ValueKey`s added by #430, and keep text finders for asserting copy. Maestro would need `Semantics(identifier:)` on every target instead.
5. **Local Supabase with the service-role key for setup (promote anonymous session to admin)?** Yes. Test code runs in-process, so a suite can:
   1. Initialise Supabase against the local stack (URL/anon key via `--dart-define`; on Android use `10.0.2.2` or `adb reverse tcp:54321 tcp:54321`, plus a debug-only cleartext allowance from #427).
   2. `await AuthService(Supabase.instance.client).ensureSession()` to get the anonymous uid.
   3. Build a second client, `SupabaseClient(url, const String.fromEnvironment('SUPABASE_SERVICE_ROLE_KEY'))`, and `update({'is_admin': true}).eq('id', uid)` on `profiles`. The `guard_profiles_is_admin` trigger lets the `service_role` claim through.
   4. **Only then** `pumpWidget(const MyApp())`, because `AppShell` reads `is_admin` once at load.

   The service-role key is the local stack's (from `supabase status -o env`) and is never a production key. Patrol can do the same. Maestro would need `runScript` HTTP calls or an external pre-step.
6. **Cost on GitHub `ubuntu-latest` (CI follow-up #440)?** The repo is private, so it gets 2-core Linux runners at **$0.006/min** (after the Jan 2026 price cut; the Free plan includes 2,000 min/month).
   - Estimated Android job: ~10–12 min (Flutter/Java setup ~2, cold Gradle build ~4 (46.9s warm locally), KVM emulator boot ~2–3, test < 1) ≈ **$0.07/run**. It needs the usual KVM udev-rule step and `reactivecircus/android-emulator-runner@v2`.
   - Estimated web job: ~5–6 min ≈ **$0.04/run**. `ubuntu-latest` images ship Google Chrome + chromedriver (`$CHROMEWEBDRIVER`), so there is no download step.
   - Patrol adds Node + Playwright install time on web. Maestro adds its CLI install.
7. **Does the camera-permission dialog matter if the scanner is replaced by a barcode-injection seam?** No. In test mode, #430's seam keeps `mobile_scanner` from being built, so no permission is requested. Any flow that still needs the real camera can pre-grant it on Android (`adb -s <serial> shell pm grant com.example.app android.permission.CAMERA` after install). Web scanning is already manual-entry (#323). Native-dialog control, Patrol and Maestro's main advantage, is therefore not needed.

## Rejected alternatives

- **Patrol.** Rejected for now:
  - It adds a dependency, a global CLI with a version-compat matrix, and native Android instrumentation changes.
  - Web needs Node ≥ 18 + Playwright, which are absent on the dev box. Web screenshots are 9 days old (4.12.0).
  - Its headline benefit, native dialog control, is designed out by the #430 seam (Q7).

  It stays the designated fallback, because its tests are `integration_test`-compatible Dart.
- **Maestro.** Rejected:
  - Its Flutter web support is Beta, Chromium-only, with a fixed viewport and en-US locale (a poor fit for a Hebrew/RTL-first app).
  - It cannot see Flutter `Key`s, and it requires app-code changes (`ensureSemantics()` in `main`, Semantics identifiers everywhere).
  - It is black-box YAML, so it cannot inject in-process fakes (Gemini/GitHub/barcode seams, fake HTTP) or reuse existing Dart finders and fixtures.

## Host prerequisites (dev box, Ubuntu, no sudo)

Already present: Flutter 3.47.7, Android SDK at `/home/maortz/Android/Sdk` (emulator 37.2.12, `adb`), AVD `pixel` (android-37 google_apis x86_64), `/dev/kvm` (user in `kvm` group), Java.

**Chrome + matching chromedriver** (missing system-wide). Install Chrome for Testing into a user-local cache, one command at a time:

```bash
mkdir -p ~/.cache/chrome-for-testing/158.0.8127.107
curl -sSL -o ~/.cache/chrome-for-testing/158.0.8127.107/chrome-linux64.zip https://storage.googleapis.com/chrome-for-testing-public/158.0.8127.107/linux64/chrome-linux64.zip
curl -sSL -o ~/.cache/chrome-for-testing/158.0.8127.107/chromedriver-linux64.zip https://storage.googleapis.com/chrome-for-testing-public/158.0.8127.107/linux64/chromedriver-linux64.zip
unzip -q -o ~/.cache/chrome-for-testing/158.0.8127.107/chrome-linux64.zip -d ~/.cache/chrome-for-testing/158.0.8127.107
unzip -q -o ~/.cache/chrome-for-testing/158.0.8127.107/chromedriver-linux64.zip -d ~/.cache/chrome-for-testing/158.0.8127.107
~/.cache/chrome-for-testing/158.0.8127.107/chrome-linux64/chrome --version
~/.cache/chrome-for-testing/158.0.8127.107/chromedriver-linux64/chromedriver --version
```

To use a newer Stable, read the version and URLs from
`https://googlechromelabs.github.io/chrome-for-testing/last-known-good-versions-with-downloads.json` (`.channels.Stable`). Chrome and chromedriver **must share the exact version**.

Notes:
- On Ubuntu 23.10+, Chrome aborts with "No usable sandbox!" when launched by hand, because AppArmor restricts unprivileged userns. `flutter drive` already passes `--no-sandbox`, so no host change is needed.
- Fonts: `google_fonts` fetches Public Sans/Inter at runtime, and Flutter web downloads its Hebrew fallback font from the CDN. The PoC therefore needs network access and waits ~3s before the screenshot. #429 (bundled fonts) removes both.

## PoC run commands (from `app/`)

**Web (headless Chrome):**
```bash
# terminal 1 — leave running
~/.cache/chrome-for-testing/158.0.8127.107/chromedriver-linux64/chromedriver --port=4444
# terminal 2
flutter drive --driver=test_driver/integration_test.dart --target=integration_test/e2e_poc_test.dart \
  -d web-server --browser-name=chrome \
  --chrome-binary=$HOME/.cache/chrome-for-testing/158.0.8127.107/chrome-linux64/chrome \
  --headless --browser-dimension=412x915 --driver-port=4444
```

**Android (`pixel` AVD):**
```bash
adb devices   # reuse a running emulator if present; never kill one you did not start
$HOME/Android/Sdk/emulator/emulator -avd pixel -read-only -no-window -no-audio -no-boot-anim -no-snapshot-save -gpu swiftshader_indirect -port 5584 &
adb -s emulator-5584 wait-for-device shell 'while [ "$(getprop sys.boot_completed)" != "1" ]; do sleep 2; done'
flutter drive --driver=test_driver/integration_test.dart --target=integration_test/e2e_poc_test.dart -d emulator-5584
adb -s emulator-5584 emu kill
```
`-read-only` lets the AVD boot even when a stale `~/.android/avd/pixel.avd/*.lock` exists, or when another instance is running. It also never writes the AVD's state.

**Why the PoC does not call `main()`:** `main()` reads `SUPABASE_URL`/`SUPABASE_KEY` from `--dart-define`. With a dummy or unreachable URL, `AllergenService` fails, and `AppShell` shows the "לא ניתן לטעון את הנתונים" error screen instead of onboarding. The PoC instead initialises Supabase with a `MockClient` (`package:http/testing.dart`) that serves a 3-item allergen catalog, then pumps the real `MyApp`. Responses must set `request:`, because postgrest dereferences `response.request!`.

## PoC results

| Platform | Device | Result | Timing | Screenshot |
|---|---|---|---|---|
| Web | `web-server` + CfT Chrome 158.0.8127.107 headless, 412×915 | ‹from Task 2: `All tests passed.` / FAILED› | ‹from Task 2: e.g. debug-service connect ~22s› | `app/build/e2e_screenshots/onboarding_web.png` |
| Android | `pixel` AVD (android-37, x86_64), `‹serial from Task 3›` | ‹from Task 3: `All tests passed.` / FAILED› | ‹from Task 3: assembleDebug Ns, test Ns› | `app/build/e2e_screenshots/onboarding_android.png` |

Run on ‹date›, Flutter 3.47.7, branch `agent/issue-426-e2e-framework-spike`.
The black band in both screenshots is the app's 1×1 black placeholder `assets/images/onboarding_hero.jpg`, rendered as-is.

## Follow-ups this decision feeds

- #431 runner: wrap the two command blocks above (chromedriver lifecycle, emulator reuse/boot/kill) into `e2e-web` / `e2e-android`.
- #430: Keys on targets, barcode seam, freezable laser animation.
- #429: bundled fonts, removing the screenshot wait and the network dependency.
- The three placeholder tests in `app/integration_test/` (`full_flow_test.dart`, `offline_test.dart`, `search_filter_test.dart`) never initialise Supabase. The suites (#432–#435) should replace them.
````

- [ ] **Step 2: Sanity-check the doc.**
  - Run `grep -n '‹' /home/maortz/code/allergy-detector/.claude/worktrees/issue-426/docs/testing/e2e-framework-decision.md`. Expected: no output (exit 1), meaning every `‹…›` cell is filled.
  - Run `grep -c 'Closes #426' /home/maortz/code/allergy-detector/.claude/worktrees/issue-426/docs/testing/e2e-framework-decision.md`. Expected: `0`.

---

### Task 5: Full verification, index check, drift check, commit, PR, issue comment

- [ ] **Step 1: Analyze (CI parity).** Run `env -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-426/app flutter analyze --no-fatal-infos`. Expected: `No issues found!`
- [ ] **Step 2: Analyze the PoC dirs explicitly.** Run `env -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-426/app flutter analyze lib test integration_test test_driver`. Expected: `No issues found!`
- [ ] **Step 3: Unit/widget tests** (`run_in_background: true`, then wait). Run `env -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-426/app flutter test --reporter=failures-only`. Expected: `+727: All tests passed!`, or the count origin/master currently has. The PoC must not appear in it.
- [ ] **Step 4: A6 spec index.** Make no change to `docs/superpowers/specs/2026-05-19-stitch-screens/index.md`. This spike adds tests and docs only, and no screen's Stitch/Spec/Code/V-Spec/V-Art status changes.
- [ ] **Step 5: A7 drift check.**
  1. `git -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-426 fetch origin`
  2. `git -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-426 log origin/master..HEAD --oneline`

  Expected: only this issue's commit(s), which mention #426. If any foreign commit appears, STOP and report `STOPPED foreign commits on branch`. Do not push.
- [ ] **Step 6: Commit the doc + this plan.** Use Write to create `/tmp/claude-1000/s/190238241564/scratchpad/commit-426-doc.txt`:
```
docs(testing): E2E framework decision — recommend integration_test (#426)

Comparison of integration_test / Patrol 4.12 / Maestro 2.13 verified
against current releases, answers to the spike's 7 questions, rejected
alternatives, host prerequisites (Chrome for Testing + chromedriver),
exact PoC commands for the pixel AVD and headless Chrome, and screenshot
output paths. Awaiting maintainer confirmation on #426.

Refs #426

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>
```
  Then:
  1. `git -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-426 add docs/testing/e2e-framework-decision.md docs/superpowers/plans/2026-12-03-issue-426-e2e-framework-spike.md`
  2. `git -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-426 commit -F /tmp/claude-1000/s/190238241564/scratchpad/commit-426-doc.txt`
  3. `git -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-426 status --short`. Expected: empty (no stray screenshots or binaries).
- [ ] **Step 7: Push.** Run `git -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-426 push -u origin agent/issue-426-e2e-framework-spike`. Never use `--force`.
- [ ] **Step 8: PR body.** Use Write to create `/tmp/claude-1000/s/190238241564/scratchpad/pr-426-body.md`. Fill the results with the actual values recorded in Tasks 2, 3 and 5:
```markdown
Refs #426
Part of #425

## Summary
Spike deliverables for choosing the E2E framework:
- `docs/testing/e2e-framework-decision.md`: comparison table (verified against patrol 4.12.0, Maestro CLI 2.13.0, Flutter 3.47.7), answers to the 7 spike questions, recommendation, rejected alternatives, host prerequisites, exact PoC commands, screenshot paths.
- `app/integration_test/e2e_poc_test.dart`: hermetic PoC. Fakes the Supabase HTTP client, pumps the real `MyApp`, asserts onboarding with Hebrew text finders, takes one screenshot per platform.
- `app/test_driver/integration_test.dart`: `flutter drive` driver that writes screenshots to `app/build/e2e_screenshots/` (gitignored).
- `app/pubspec.yaml`: adds `flutter_driver` (SDK) dev dependency.

No app code (`app/lib`) changed.

## Recommendation
**Flutter `integration_test` via `flutter drive`** on both Android and web. Patrol is the documented fallback if native OS dialogs ever become necessary. Maestro is rejected: Beta web, no Keys, black-box, needs app-code changes.

## PoC results
| Platform | Result | Screenshot |
|---|---|---|
| Web: headless Chrome for Testing 158.0.8127.107 | <`All tests passed.` or FAILED + error> | `app/build/e2e_screenshots/onboarding_web.png` |
| Android: `pixel` AVD (<serial>) | <`All tests passed.` or FAILED + error> | `app/build/e2e_screenshots/onboarding_android.png` |

## Verification
- `flutter analyze --no-fatal-infos`: <No issues found!>
- `flutter analyze lib test integration_test test_driver`: <No issues found!>
- `flutter test`: <+N: All tests passed!>

## Maintainer sign-off required
Per #426's last acceptance criterion, a maintainer must confirm the recommendation in a comment on #426. This PR intentionally uses `Refs`, not `Closes`. Dependent sub-issues (e.g. #431) keep their `blocked` label until then. This PR does not change any labels.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
```
  If a platform failed, add an "Unmet AC" section above "Maintainer sign-off required" with the failure.
- [ ] **Step 9: Create the PR.** Run `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-426-e2e-framework-spike --title "[spike] E2E framework decision: integration_test + PoC on Android & web (#426)" --body-file /tmp/claude-1000/s/190238241564/scratchpad/pr-426-body.md`. Record the PR URL. Do not merge.
- [ ] **Step 10: Issue comment (A9).** Use Write to create `/tmp/claude-1000/s/190238241564/scratchpad/issue-426-comment.md`:
```markdown
Spike deliverables are up for review in <PR URL>.

**Recommendation:** Flutter `integration_test` driven by `flutter drive`, on both the `pixel` AVD and headless Chrome (chromedriver).
- Already a dependency, with no native/app-code changes. Tests reuse Dart finders/Keys and can inject in-process fakes. Local Supabase service-role setup is possible in-process.
- PoC (launch → onboarding visible + one screenshot per platform): web <result>, Android <result>. Screenshots land in `app/build/e2e_screenshots/onboarding_{web,android}.png`.
- Patrol is the fallback if a native OS dialog ever has to be tapped. Maestro is rejected: Beta web, no Keys, black-box.

Full comparison, answers to the 7 questions and host prerequisites: `docs/testing/e2e-framework-decision.md` in the PR.

@Maortz, could you confirm (or reject) this recommendation in a comment here? Per the last acceptance criterion, dependent sub-issues stay `blocked` until a maintainer confirms. I have not changed any labels on other issues.
```
  Run `gh issue comment 426 --repo Maortz/allergy-detector --body-file /tmp/claude-1000/s/190238241564/scratchpad/issue-426-comment.md`.
- [ ] **Step 11: Release the claim.** Run `gh issue edit 426 --repo Maortz/allergy-detector --remove-label agent-in-progress`. Do NOT touch `blocked` on any issue, and do not close #426.
- [ ] **Step 12: Final cleanup check.**
  - Run `adb devices`. Expected: no `emulator-5584` line if you started it.
  - Run `ss -ltn`. Expected: no `:4444` listener left by you.

  Report the PR URL, per-platform results, and any unmet AC.
