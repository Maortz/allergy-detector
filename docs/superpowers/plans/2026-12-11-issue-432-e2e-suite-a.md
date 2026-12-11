# E2E Suite A (onboarding, allergen profile, settings, navigation) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Implement the 16 Suite A cases of issue #432 (ONB-01..07, PRF-01..02, SET-01..05, NAV-01..02) as `flutter drive` integration tests against the local Supabase stack. They run on web (headless Chrome) and on Android. Each case is tagged with its ID and captures `<ID>-<step>` screenshots.

**Architecture:**
1. The #428 fixture manifest moves into `app/integration_test/support/fixtures/`. The web build of `flutter drive` can only read files under `integration_test/`. Thin `export` shims stay at `app/test_fixtures/` so `test/`, the seed tool and other open branches keep compiling.
2. A shared, web-safe harness lives in `integration_test/support/harness/`: backend bootstrap, a backend on/off switch, bounded finder-based waits, system back, screenshots and app launch/relaunch. Page objects live in `integration_test/support/pages/`.
3. Suite A is one file, `integration_test/suite_a_test.dart`. Its screenshot ids live in its own `support/suite_a/` folder, so Suites B–D add sibling files and never edit a shared list.

**Tech Stack:** Flutter 3.47.7, `integration_test` + `flutter drive`, `supabase_flutter` against the local stack (#427), fixtures from #428, test seams from #430 (`E2EAppServices`, `AppKeys`, `E2ETarget`), runner from #431.

**Spec:** GitHub issue #432 (case table + acceptance criteria). The screen specs in `docs/superpowers/specs/2026-05-19-stitch-screens/`: `onboarding-allergen-selection.md`, `onboarding-step-2-notifications.md`, `home-dashboard.md`, `settings-profile.md`, `allergen-management.md`, `profile-edit.md`, `nav-drawer-user.md`, `_dialogs.md` (D-2) and `_components-glossary.md#bottom-nav`.

**Worktree / branch (already exist, do not recreate):** `<repo>/.claude/worktrees/issue-432` on branch `agent/issue-432-e2e-suite-a`, created from `origin/master` at `618b17a`. Execution starts at Task 1, inside the worktree. `<wt>` below means `<repo>/.claude/worktrees/issue-432`. `<scratch>` means a fresh folder inside the executing agent's own session scratchpad. Write `<repo>`, `<wt>`, `<scratch>` in commits, the PR body and comments. Never write an absolute home-directory path anywhere.

## Hard rules (restated from the orchestrator; they override anything below)

- Work only in the worktree `<wt>`. The main working copy `<repo>` stays on `master`, clean. Never commit there.
- ONE shell command per Bash call. No `&&`, `;` or pipes chaining approval-gated commands. In zsh, never put backtick-quoted text inside a double-quoted command-line argument. Write PR and issue bodies to a file under the scratchpad and pass them with `--body-file`.
- A shared local Supabase stack runs on port 54321. Never `supabase db reset` or `supabase stop` it, and never seed or write to it. Live runs use a scratch copy (`SUPABASE_WORKDIR=<scratch>/stack`) with project id `allergy-detector-i432` and ports `56xxx`. Afterwards, stop it with `--no-backup` and delete the copy.
- Never touch an already-running emulator: do not kill, reset, install onto or drive it. `scripts/e2e/run.sh android` reuses any running emulator, so **never run the runner's `android` or `all` targets**. Android runs only on an emulator this task boots itself (Task 9).
- Before the PR, audit `git -C <wt> log origin/master..HEAD --oneline` for foreign commits (STOP if any).
- Do not block on long GitHub Actions runs. Report what was observed and move on.
- RTL only. Never add LTR variants. Assert against the spec copy and layout, not against current behaviour.
- Commit footer: `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`. The PR body ends with the line `🤖 Generated with [Claude Code](https://claude.com/claude-code)`.

## Global Constraints

- Commands run from `<wt>/app` unless stated otherwise. Do not prefix with `cd app` when the CWD is already `app/` (CLAUDE.md).
- Every file under `app/integration_test/` must be web-safe:
  - no `dart:io`;
  - no relative import, export or part that resolves outside `app/integration_test/`;
  - `package:` imports are fine.
- `flutter analyze` must print `No issues found!` for the whole app, including `integration_test/`, `test_fixtures/` and `tool/`. That includes infos (`prefer_const_constructors` and so on).
- `flutter test --exclude-tags golden` must stay all green.
- Never `pumpAndSettle` without a timeout. The harness `settle()` caps it at 10 s. It is safe only because the harness always mounts `MyApp(services: E2EAppServices())` (frozen Scan laser, #430). Everything else uses finder- or condition-based waits (`pumpUntil*`). No fixed sleeps.
- Spec copy used in assertions, verbatim:
  - Onboarding:
    - `'ברוכים הבאים ל-SafeBite'`
    - `'שלב 1 מתוך 2'`
    - `'בחרו אלרגנים (N נבחרו)'`
    - `'שלב 2 מתוך 2'`
    - `'כמעט סיימנו!'`
  - Bottom nav, RTL right→left: `בית`, `סריקה`, `קהילה`, `מועדפים`.
  - Drawer rows: `פרופיל`, `היסטוריית סריקה`, `מוצרים שמורים`, `ביקורות שלי`, `מרכז עזרה`, `אודות`. Drawer greeting: `'שלום, <name>'`. Logout button: `'התנתקות'`.
  - D-2 logout dialog:
    - title `'התנתק מהחשבון?'`
    - body `'כל הגדרות הפרופיל ישמרו במכשיר. תוכל להתחבר שוב בכל עת.'`
    - actions `'ביטול'` / `'התנתק'`
  - Settings:
    - logout `'התנתק מהחשבון'`
    - `'נהל אלרגיות'`
    - `'ערוך פרופיל'`
  - Allergen management counter: `'אלרגנים פעילים: N'`.
  - Profile edit save: `'שמור'`.
  - Retry CTA: `'נסה שוב'`.
- Allergen names come from the fixture manifest (`E2eAllergens.*.nameHe`, which pins `supabase/seed.sql`), never literals (DD-7).
- Screenshot ids match `^[A-Z]{2,4}-\d{2,3}-[a-z0-9]+(?:-[a-z0-9]+)*$`, the #439/#491 pattern. `screen` must be a slug from the §1/§2 tables of `docs/superpowers/specs/2026-05-19-stitch-screens/index.md`.
- Spec index: this issue adds tests only. **No row of `index.md` changes.** Say so in the PR.

## Review Focus

1. **Web build reads outside `integration_test/`.** A suite or helper with `import '../test_fixtures/…'` compiles on Android but fails on Chrome with "File not found". Pinned by `integration_test_layout_test.dart` (Task 1).
2. **Relaunch races pending SharedPreferences writes.** `AppShell._onProfileUpdated` writes keys one after another, asynchronously. A relaunch before the asserted key lands gives a flaky ONB-04 / SET-01 / SET-03. Each relaunch is preceded by `app.waitForPrefs(...)` on the exact key it later asserts (Tasks 4 and 6).
3. **Device dark mode leaks into SET-01/SET-02.** An emulator in night mode would make "dark after choosing כהה" pass trivially. `E2eApp.launch` pins platform brightness to light. SET-02 flips it explicitly (Tasks 2 and 6).
4. **Soft keyboard covers buttons on Android.** A real IME resizes the scaffold and hides `סיים` / `שמור`. `E2eApp.launch` registers `TestTextInput`, so no real keyboard opens (Task 2).
5. **Test hooks leak after a failure.** If ONB-07 fails while the backend switch is down, or NAV-02 leaves the `SystemNavigator.pop` mock installed, every later case fails. Both are undone with `addTearDown` at the point they are installed (Tasks 2, 4 and 7). The switch's own behaviour is unit-tested (Task 2).

## Decisions (and why)

- **Web-import fix: move + shim, not copy or symlink.**
  - A copy drifts.
  - A symlink is untested on the web frontend, and it makes the analyzer see the same library under two URIs.
  - Moving to `lib/` would ship test data in the app.
  - Moving the two files into `integration_test/support/fixtures/` follows #491's precedent for its checkpoint manifest. It keeps one source of truth. The one-line `export` shims at the old paths keep every `test/` importer, `app/tool/` and any other open branch compiling, with no edit.
  - The seed tool is re-pointed at the canonical path, so tooling never depends on a shim.
- **Screenshots before #491 merges.** #491 (#439) is OPEN, so its `checkpoint()` / `E2eCheckpoints` are not on master.
  - We do not branch off it: its commits would be foreign commits in our PR.
  - We do not create files with its names: that would be an add/add conflict.
  - Suite A instead uses an interim `takeShot(tester, E2eShot)` in `support/harness/e2e_screenshots.dart`. Its id pattern, uniqueness check and once-per-test Android surface conversion match #491's, and `E2eShot` has the same fields as #491's `E2eCheckpoint` (`id`, `screen`, `description`).
  - The PNGs land in `$E2E_SCREENSHOT_DIR/<id>.png` through the existing driver.
  - Migration is mechanical. Task 10 files a follow-up issue for it.
- **ONB-07 "backend stopped".** The test process cannot stop Docker containers, least of all from inside Chrome. Supabase is therefore initialised with `E2eBackendSwitch`, an `http.BaseClient` that passes through by default.
  - `goDown()` makes every request fail with `http.ClientException('Connection refused …')`, which is what a stopped stack gives.
  - `comeBack()` stands for the restart.
  - It is deterministic, works on both platforms, and never touches a real stack.
- **SET-02 "system dark".** `adb shell cmd uimode night yes` and CDP `prefers-color-scheme` emulation both reach the app as `PlatformDispatcher.platformBrightness`. The test sets `tester.platformDispatcher.platformBrightnessTestValue`, which drives exactly that input in-process on both platforms. The host-side triggers are not driven.
- **ONB-04 / SET-01 / SET-03 "restart".** A real kill or reload would also end the test process. `E2eApp.relaunch()`:
  1. unmounts the whole tree;
  2. calls `SharedPreferences.reload()`, which re-reads the platform store (localStorage on web, the Android prefs file);
  3. mounts a fresh `MyApp` with a fresh `E2EAppServices`, so `AppShell` re-runs its cold-start load.
- **NAV-02 back.**
  - `pressSystemBack()` sends the `popRoute` platform message on `flutter/navigation`. That message is what Android's back key and the web engine's `popstate` handler both deliver.
  - At the root, the framework then calls `SystemNavigator.pop`. On Android that would exit the app, killing the test; on web the engine would leave the page. So that one call is recorded through a scoped mock and asserted.
  - The real browser-chrome back button cannot be pressed from inside the page. The PR states this.
- **Per-suite DB reset.** Suite A never writes to the database: it is read-only catalog/product queries plus anonymous sign-in. The runner's `db reset` + `seed-e2e` before the suite is the reset. Each case additionally resets local state with `persona.applyTo` (clears SharedPreferences, including the search cache and local scan history). This is documented in `docs/testing/e2e-suites.md`.
- **Opening products.** PRF cases open product details through `E2EAppServices.barcodeInjector`, the same path as a camera scan, on both platforms. PRF-01's "before" step uses the real search UI. After sesame is added the product becomes Avoid, and the `peanutMilk` persona's default filter (`cautionAndAbove`) hides Avoid products from lists (`settings-profile.md §5.3`). So the "after" step opens it by barcode.
- **`full_flow_test.dart` is deleted.** It is a placeholder that never initialised Supabase. `e2e-framework-decision.md` says the suites replace the placeholders, and ONB-01/03 cover it. `offline_test.dart` and `search_filter_test.dart` belong to other suites and stay.

## Expected spec ambiguities and divergences (pre-analysis; confirm before filing)

| Case | Finding | Handling |
|---|---|---|
| SET-04 highlight | The issue expects the reopened drawer to highlight the visited row. `nav-drawer-user.md §5.3` says the active row reflects the *current* destination. `MainContainer` resets the active row to null on pop. The user drawer opens only from the root shell, so "drawer over a pushed destination" cannot be reached in the UI. | Genuine ambiguity. File a `question` issue in Task 6 and add the highlight test as `skip: true` pointing to it. The navigation part of SET-04 runs. |
| SET-05 via Settings | `_dialogs.md` D-2 says confirm navigates to `OnboardingScreen` via `pushAndRemoveUntil`. `SettingsScreen._logout` only bubbles an empty profile. The pushed Settings route likely stays on top. | Implement the test against D-2. If it fails the same way on two runs, follow the divergence protocol. |
| ONB-06 ✕ | `onboarding-allergen-selection.md §4.1`: "behaviour TBD — likely no-op". | Assert no crash, onboarding still shown, selection kept (the spec's "likely no-op"). Note it in the PR. No issue. |
| ONB-07 copy | No spec defines AppShell's catalog-error copy. | Assert behaviour only: no onboarding, a `'נסה שוב'` retry CTA (the glossary retry copy, `active-search-results §5.4`), then the grid after retry. |

### Divergence protocol (used by Tasks 8 and 9)

A case counts as a spec divergence only when:
- it fails on the same assertion in two consecutive live runs; and
- the failing assertion encodes spec copy or behaviour cited in this plan.

For each one:
1. Search for duplicates: `gh issue list --repo Maortz/allergy-detector --state open --search "<keyword>" --json number,title`.
2. Write `<scratch>/bug-<case>.md`. Sections: **Found by** (`#432 <CASE-ID>`, platform), **Spec** (file + § + quoted copy), **Actual** (what the run showed, plus the failing expectation text), **Repro** (persona + steps), **Out of scope for #432** (tests only).
3. File it: `gh issue create --repo Maortz/allergy-detector --title "[e2e] <screen>: <summary> (<CASE-ID>)" --label bug --body-file <scratch>/bug-<case>.md`.
4. Link it from the epic with a comment on #425. Write `<scratch>/epic-<case>.md` containing `Suite A (#432) found #<n> (<CASE-ID>).` and run `gh issue comment 425 --repo Maortz/allergy-detector --body-file <scratch>/epic-<case>.md`.
5. In `suite_a_test.dart`, add `skip: true` to that `testWidgets` with the comment `// Skipped: spec divergence, see #<n>.` directly above it. Commit.

A flaky failure (passes on rerun) is never filed. Fix the wait instead (a better finder or condition), never with a sleep.

---

## File Structure

| Path (under `<wt>`) | Action | Responsibility |
|---|---|---|
| `app/integration_test/support/fixtures/e2e_fixture_data.dart` | `git mv` from `app/test_fixtures/` | Canonical pure-Dart fixture data (unchanged content) |
| `app/integration_test/support/fixtures/e2e_fixtures.dart` | `git mv` from `app/test_fixtures/` | Canonical Flutter-side manifest (personas). Header import notes updated |
| `app/test_fixtures/e2e_fixture_data.dart`, `app/test_fixtures/e2e_fixtures.dart` | Create (shims) | One `export` each, so old import paths keep working |
| `app/tool/e2e_seed/seed_plan.dart:27` | Modify | Import the canonical data path |
| `app/tool/seed_e2e.dart:22` | Modify | Comment path |
| `app/test/e2e_fixtures/e2e_fixture_data_test.dart:285` | Modify | Import-free pin reads the canonical path |
| `app/test/e2e_fixtures/integration_test_layout_test.dart` | Create | Guards the web rule, the shims and the Suite A shot manifest |
| `app/test/e2e_fixtures/e2e_backend_switch_test.dart` | Create | Unit test for the backend switch |
| `app/integration_test/support/harness/e2e_network.dart` | Create | `E2eBackendSwitch` |
| `app/integration_test/support/harness/e2e_backend.dart` | Create | One-time Supabase bootstrap against the local stack |
| `app/integration_test/support/harness/e2e_waits.dart` | Create | `pumpUntil`, `pumpUntilFound`, `pumpUntilGone`, `settle` |
| `app/integration_test/support/harness/e2e_shot.dart` | Create | Pure-Dart `E2eShot` (host-testable) |
| `app/integration_test/support/harness/e2e_screenshots.dart` | Create | Interim `takeShot` (until #491) |
| `app/integration_test/support/harness/e2e_system.dart` | Create | `pressSystemBack`, `recordSystemNavigatorPop`, `setPlatformBrightness` |
| `app/integration_test/support/harness/e2e_app.dart` | Create | `E2eApp.launch` / `relaunch` / `waitForPrefs` |
| `app/integration_test/support/pages/onboarding_page.dart` | Create | Onboarding steps 1–2 page object |
| `app/integration_test/support/pages/main_shell_page.dart` | Create | Bottom tabs, user drawer, home chips, drawer logout |
| `app/integration_test/support/pages/settings_page.dart` | Create | Settings, allergen management, profile-edit sheet |
| `app/integration_test/support/pages/product_flow_page.dart` | Create | Search → details, barcode → details, status, back to shell |
| `app/integration_test/support/suite_a/suite_a_shots.dart` | Create | Suite A screenshot ids (pure Dart) |
| `app/integration_test/suite_a_test.dart` | Create | The 16 cases |
| `app/integration_test/full_flow_test.dart` | Delete | Superseded placeholder |
| `scripts/README.md` (lines 7, 49–51, 116) | Modify | New canonical manifest path + web rule |
| `docs/testing/e2e-suites.md` | Create | How suites are built: layout, web rule, harness, reset, screenshots, Suite A case table |

---

### Task 1: Move the fixture manifest into `integration_test/` (web-safe), with shims and a layout guard

**Files:**
- Move: `app/test_fixtures/e2e_fixture_data.dart` → `app/integration_test/support/fixtures/e2e_fixture_data.dart`
- Move: `app/test_fixtures/e2e_fixtures.dart` → `app/integration_test/support/fixtures/e2e_fixtures.dart`
- Create: both shims at `app/test_fixtures/`
- Modify: `app/tool/e2e_seed/seed_plan.dart:27`, `app/tool/seed_e2e.dart:22`, `app/test/e2e_fixtures/e2e_fixture_data_test.dart:285`, `scripts/README.md`
- Test: `app/test/e2e_fixtures/integration_test_layout_test.dart`

**Interfaces:**
- Produces: the import path `support/fixtures/e2e_fixtures.dart`, relative to `integration_test/`, used by every later task. It exports `E2ePersona`, `E2eAllergens`, `E2eProducts`, `E2eBarcodes`, `FixtureProduct`, `FixtureStatus`.

- [ ] **Step 1: Write the failing guard test** `app/test/e2e_fixtures/integration_test_layout_test.dart`:

```dart
// Guards the E2E file layout (#432): `flutter drive`'s web build roots its
// file system at integration_test/, so nothing there may reach outside it
// with a relative URI (see docs/testing/e2e-suites.md).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

final _directive = RegExp(
  r'''^\s*(?:import|export|part)\s+['"]([^'"]+)['"]''',
  multiLine: true,
);

void main() {
  test('integration_test/ never reaches outside itself by relative URI', () {
    final root = Directory('integration_test').absolute.uri;
    final offenders = <String>[];
    for (final file in Directory('integration_test')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))) {
      for (final m in _directive.allMatches(file.readAsStringSync())) {
        final uri = m.group(1)!;
        if (uri.startsWith('package:') || uri.startsWith('dart:')) continue;
        final resolved = file.absolute.uri.resolve(uri);
        if (!resolved.path.startsWith(root.path)) {
          offenders.add('${file.path} -> $uri');
        }
      }
    }
    expect(offenders, isEmpty,
        reason: 'web builds cannot read these files; move them under '
            'integration_test/ (docs/testing/e2e-suites.md)');
  });

  test('test_fixtures/ only re-exports the integration_test manifest', () {
    const shims = {
      'test_fixtures/e2e_fixtures.dart':
          "export '../integration_test/support/fixtures/e2e_fixtures.dart';",
      'test_fixtures/e2e_fixture_data.dart':
          "export '../integration_test/support/fixtures/e2e_fixture_data.dart';",
    };
    for (final MapEntry(key: path, value: line) in shims.entries) {
      final code = File(path)
          .readAsLinesSync()
          .map((l) => l.trim())
          .where((l) => l.isNotEmpty && !l.startsWith('//'))
          .toList();
      expect(code, [line], reason: path);
    }
  });
}
```

- [ ] **Step 2: Run it and see it fail.**
  Run: `flutter test test/e2e_fixtures/integration_test_layout_test.dart`
  Expected: the shim test FAILS, because the files at `test_fixtures/` are the full manifests. The relative-URI test passes, because no file reaches outside yet.

- [ ] **Step 3: Move the two files** (one command per call, from `<wt>`):
  `git -C <wt> mv app/test_fixtures/e2e_fixture_data.dart app/integration_test/support/fixtures/e2e_fixture_data.dart`
  `git -C <wt> mv app/test_fixtures/e2e_fixtures.dart app/integration_test/support/fixtures/e2e_fixtures.dart`
  Create `app/integration_test/support/fixtures/` first if `git mv` refuses (`mkdir -p`).

- [ ] **Step 4: Update the moved `e2e_fixtures.dart` header.** Replace its "Import paths" bullet list with:
  - from `integration_test/<suite>_test.dart`: `import 'support/fixtures/e2e_fixtures.dart';`
  - from `integration_test/support/<dir>/…`: `import '../fixtures/e2e_fixtures.dart';`
  - from `test/…`: the old `test_fixtures/` path still works (a re-export shim).
  - Add one sentence on why it lives under `integration_test/`: the web build of `flutter drive` roots its file system there (#432, same finding as #491).
  - Leave the code unchanged. Its relative `export 'e2e_fixture_data.dart';` still resolves.

- [ ] **Step 5: Create the shims.**
  - `app/test_fixtures/e2e_fixtures.dart`: a 3-line `//` comment ("Re-export shim (#432). The manifest lives in integration_test/support/fixtures/ so web E2E builds can read it. New code imports it from there.") followed by exactly `export '../integration_test/support/fixtures/e2e_fixtures.dart';`.
  - `app/test_fixtures/e2e_fixture_data.dart`: the same comment and `export '../integration_test/support/fixtures/e2e_fixture_data.dart';`.

- [ ] **Step 6: Re-point the tooling.**
  - `app/tool/e2e_seed/seed_plan.dart:27` becomes `import '../../integration_test/support/fixtures/e2e_fixture_data.dart';`.
  - `app/tool/seed_e2e.dart:22`: the comment now names `integration_test/support/fixtures/e2e_fixture_data.dart`.
  - `app/test/e2e_fixtures/e2e_fixture_data_test.dart:285` becomes `File('integration_test/support/fixtures/e2e_fixture_data.dart')`.

- [ ] **Step 7: Update `scripts/README.md`.** Change only these hunks; #491 appends at the end of the file, so keep away from it.
  - Line 7: `app/test_fixtures/e2e_fixtures.dart` becomes `app/integration_test/support/fixtures/e2e_fixtures.dart`.
  - Lines 49–51: the import example becomes
    - `// integration_test/<suite>_test.dart (web-safe):` then `import 'support/fixtures/e2e_fixtures.dart';`
    - `// test/<file>.dart (re-export shim):` then `import '../test_fixtures/e2e_fixtures.dart';`
  - Line 116: `app/integration_test/support/fixtures/e2e_fixture_data.dart`.

- [ ] **Step 8: Verify.** One command per call:
  - `flutter test test/e2e_fixtures test/tool`. Expected: all pass, including the layout test and the seed plan, runner and CLI tests.
  - `dart run ../scripts/seed-e2e.dart --dry-run`, run from `<wt>/app`. The wrapper imports `../app/tool/…` relative to `scripts/`, so it works from any CWD. Expected: it prints the plan with exit code 0. If the wrapper insists on the repo root, run `dart scripts/seed-e2e.dart --dry-run` from `<wt>` instead.
  - `flutter analyze`. Expected: `No issues found!`

- [ ] **Step 9: Commit.**
  - `git -C <wt> add -A app/test_fixtures app/integration_test/support/fixtures app/tool app/test/e2e_fixtures scripts/README.md`
  - `git -C <wt> commit -m "<msg>"`, with the message: `test(e2e): move the fixture manifest under integration_test/ for web suites (#432)`. Body: one paragraph on the web root and the shims. Then the footer.

---

### Task 2: Shared web-safe harness (backend, switch, waits, screenshots, system, app launcher)

**Files:**
- Create: `app/integration_test/support/harness/{e2e_network,e2e_backend,e2e_waits,e2e_shot,e2e_screenshots,e2e_system,e2e_app}.dart`
- Test: `app/test/e2e_fixtures/e2e_backend_switch_test.dart`

**Interfaces (Produces, used by Tasks 3–7):**
```dart
// e2e_network.dart (imports only package:http)
class E2eBackendSwitch extends http.BaseClient {
  E2eBackendSwitch([http.Client? inner]);
  bool get isDown;
  void goDown();
  void comeBack();
}
// e2e_backend.dart
abstract final class E2eBackend {
  static final E2eBackendSwitch network;
  static Future<void> ensureInitialized();
}
// e2e_waits.dart
const Duration kE2eTimeout = Duration(seconds: 20);
Future<void> pumpUntil(WidgetTester tester, bool Function() condition,
    {required String reason, Duration timeout = kE2eTimeout});
Future<void> pumpUntilFound(WidgetTester tester, Finder finder,
    {Duration timeout = kE2eTimeout});
Future<void> pumpUntilGone(WidgetTester tester, Finder finder,
    {Duration timeout = kE2eTimeout});
Future<void> settle(WidgetTester tester);
// e2e_shot.dart (pure Dart, no imports)
final class E2eShot {
  const E2eShot({required this.id, required this.screen, required this.description});
  final String id, screen, description;
  String get caseId; // 'ONB-01' for 'ONB-01-grid'
  static final RegExp idPattern;
}
// e2e_screenshots.dart
Future<void> takeShot(WidgetTester tester, E2eShot shot);
// e2e_system.dart
Future<void> pressSystemBack(WidgetTester tester);
List<MethodCall> recordSystemNavigatorPop(WidgetTester tester);
Future<void> setPlatformBrightness(WidgetTester tester, Brightness brightness);
// e2e_app.dart
final class E2eApp {
  final WidgetTester tester;
  final E2EAppServices services;
  static Future<E2eApp> launch(WidgetTester tester, {required E2ePersona persona});
  Future<E2eApp> relaunch();
  Future<void> waitForPrefs(bool Function(SharedPreferences prefs) predicate,
      {required String reason});
}
```

- [ ] **Step 1: Write the failing switch test** `app/test/e2e_fixtures/e2e_backend_switch_test.dart`. Import `../../integration_test/support/harness/e2e_network.dart`, `package:http/http.dart as http` and `package:http/testing.dart`. Use an inner `MockClient((r) async => http.Response('ok', 200, request: r))`. Tests:
  - `'passes requests through while up'`: `(await sw.get(uri)).body == 'ok'` and `sw.isDown == false`.
  - `'fails every request with a connection error while down'`: after `goDown()`, `expectLater(sw.get(uri), throwsA(isA<http.ClientException>().having((e) => e.message.toLowerCase(), 'message', contains('connection refused'))))`. AppShell's network-error branch matches on `connection`.
  - `'comeBack restores pass-through'`: `goDown()`, then `comeBack()`, then the body is `'ok'`.

- [ ] **Step 2: Run it.** `flutter test test/e2e_fixtures/e2e_backend_switch_test.dart`. Expected: FAIL (the file does not exist).

- [ ] **Step 3: Implement `e2e_network.dart`.**
  - `send` returns `Future.error(http.ClientException('Connection refused (E2E: backend stopped)', request.url))` while down, otherwise `_inner.send(request)`.
  - `close()` forwards to the inner client.
  - Add a doc comment on why ONB-07 uses it (see Decisions).

- [ ] **Step 4: Run the test.** Expected: PASS.

- [ ] **Step 5: Implement `e2e_backend.dart`.**
  - `url = String.fromEnvironment('SUPABASE_URL')` and `anonKey = String.fromEnvironment('SUPABASE_KEY')`, both `static const`.
  - `ensureInitialized()` is idempotent through a static `_initialized`. It mirrors `main()`:
    1. If either define is empty, throw `StateError('E2E: SUPABASE_URL/SUPABASE_KEY missing; run via scripts/e2e/run.sh or pass --dart-define-from-file=<env file>')`.
    2. Refuse any URL that does not start with `http://127.0.0.1:` or `http://localhost:` (the same guard as the runner).
    3. Call `AppFonts.configure()`.
    4. `await Supabase.initialize(url: url, publishableKey: anonKey, httpClient: network)`.
    5. `await AuthService(Supabase.instance.client).ensureSession()` inside `try`/`catch`, with `debugPrint` on failure (best-effort, like `main()`).
  - Imports: `package:app/theme/app_fonts.dart`, `package:app/services/auth_service.dart`, `package:supabase_flutter/supabase_flutter.dart`, `package:flutter/foundation.dart`.

- [ ] **Step 6: Implement `e2e_waits.dart`.**
  - `pumpUntil` loops `await tester.pump(const Duration(milliseconds: 100))`, measured by a `Stopwatch`, until the condition holds. On timeout it throws `TestFailure('Timed out after $timeout waiting for $reason')`.
  - `pumpUntilFound` / `pumpUntilGone` delegate with `reason: '$finder'`.
  - `settle(tester)` is `tester.pumpAndSettle(const Duration(milliseconds: 100), EnginePhase.sendSemanticsUpdate, const Duration(seconds: 10))`. Its doc comment names the frozen-laser precondition.

- [ ] **Step 7: Implement `e2e_shot.dart`** (no imports).
  - `idPattern = RegExp(r'^[A-Z]{2,4}-\d{2,3}-[a-z0-9]+(?:-[a-z0-9]+)*$')`.
  - `caseId` returns the text before the second `-`.
  - Header comment: interim twin of #491's `E2eCheckpoint`. The follow-up issue migrates it.

- [ ] **Step 8: Implement `e2e_screenshots.dart`.** It ports #491's `checkpoint()` logic, so migration is mechanical:
  1. Throw `StateError` when `!E2eShot.idPattern.hasMatch(shot.id)`, or when the id was already taken in this process (a top-level `Set<String> _taken`).
  2. On Android (`!kIsWeb && defaultTargetPlatform == TargetPlatform.android`), call `IntegrationTestWidgetsFlutterBinding.instance.convertFlutterSurfaceToImage()` once per test. Track it with a `_surfaceConverted` flag that is reset through `addTearDown`.
  3. `await tester.pump()`.
  4. `await binding.takeScreenshot(shot.id)`.

  The header says the driver (`test_driver/integration_test.dart`) writes `$E2E_SCREENSHOT_DIR/<id>.png`.

- [ ] **Step 9: Implement `e2e_system.dart`.**
  - `pressSystemBack` sends the engine's message, then calls `pump()` and `settle()`:

    ```dart
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      SystemChannels.navigation.name,
      SystemChannels.navigation.codec
          .encodeMethodCall(const MethodCall('popRoute')),
      (_) {},
    );
    ```
  - `recordSystemNavigatorPop` installs `setMockMethodCallHandler(SystemChannels.platform, …)`. The handler adds a call to the returned list when `call.method == 'SystemNavigator.pop'` and returns `null` for every method. It registers `addTearDown(() => …setMockMethodCallHandler(SystemChannels.platform, null))`. The doc comment says to keep it scoped to the single root-back step.
  - `setPlatformBrightness` sets `tester.platformDispatcher.platformBrightnessTestValue = brightness`, then calls `pump()` and `settle()`.

- [ ] **Step 10: Implement `e2e_app.dart`.**
  - `launch`:
    1. `await E2eBackend.ensureInitialized()`.
    2. `await persona.applyTo(await SharedPreferences.getInstance())`.
    3. `tester.testTextInput.register()` plus `addTearDown(tester.testTextInput.unregister)`. The integration binding does not register it, and a real IME would cover buttons.
    4. `tester.platformDispatcher.platformBrightnessTestValue = Brightness.light` plus `addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue)`.
    5. `_mount(tester)`.
  - `relaunch()`:
    1. `await tester.pumpWidget(const SizedBox.shrink())` and `pump()`.
    2. `await (await SharedPreferences.getInstance()).reload()`.
    3. `_mount(tester)`.
  - `_mount`:
    1. `final services = E2EAppServices()` (`package:app/e2e/e2e_app_services.dart`).
    2. `await tester.pumpWidget(MyApp(services: services))`.
    3. `pumpUntil` any of these is found: `find.byType(OnboardingScreen)`, `find.byType(MainContainer)`, `find.widgetWithText(ElevatedButton, 'נסה שוב')`. Reason: `'app shell to finish loading'`. Timeout `kE2eTimeout`. The catalog retry budget is about 2 s when the backend is down.
    4. Return `E2eApp._(tester, services)`.
  - `waitForPrefs` polls `predicate(await SharedPreferences.getInstance())` between `tester.pump(100ms)` steps, up to `kE2eTimeout`, with the same `TestFailure` message format.
  - The class doc lists the relaunch semantics (see Decisions).

- [ ] **Step 11: Verify.** `flutter analyze`. Expected: `No issues found!`. Then `flutter test test/e2e_fixtures`. Expected: all pass.

- [ ] **Step 12: Commit.** Message: `test(e2e): shared web-safe E2E harness (backend switch, waits, shots, system back, relaunch) (#432)`, plus the footer.

---

### Task 3: Page objects + Suite A screenshot manifest

**Files:**
- Create: `app/integration_test/support/pages/{onboarding_page,main_shell_page,settings_page,product_flow_page}.dart`
- Create: `app/integration_test/support/suite_a/suite_a_shots.dart`
- Modify (test): `app/test/e2e_fixtures/integration_test_layout_test.dart` (adds the shot-manifest group)

**Interfaces:**
- Consumes: `E2eApp`, the waits, `pressSystemBack` and `takeShot` (Task 2); `AppKeys` (`package:app/core/app_keys.dart`); the fixtures (Task 1).
- Produces:
```dart
final class OnboardingPage {
  OnboardingPage(this.tester);
  Finder get title;            // find.text('ברוכים הבאים ל-SafeBite')
  Finder get stepOneLabel;     // find.text('שלב 1 מתוך 2')
  Finder counter(int n);       // find.text('בחרו אלרגנים ($n נבחרו)')
  Finder card(String allergenId);   // ValueKey<String>(AppKeys.onboardingAllergen(id))
  Finder get continueButton;   // ElevatedButton under ValueKey(AppKeys.onboardingContinue)
  Finder get closeButton;      // find.byTooltip('סגור')
  Finder get stepTwoTitle;     // find.text('כמעט סיימנו!')
  Finder get stepTwoLabel;     // find.text('שלב 2 מתוך 2')
  bool isSelected(String allergenId); // check_circle badge (DD-13) inside card
  Future<void> toggle(String allergenId); // scrollUntilVisible(card.hitTestable()) + tap + pump
  Future<void> tapContinue();             // tap + settle + pumpUntilFound(stepTwoTitle)
  Future<void> finishStepTwo(String name);// enterText(TextField in OnboardingStep2Screen) + tap ValueKey(AppKeys.onboardingFinish) + pumpUntilFound(MainContainer)
  Future<void> completeOnboarding({required Set<String> allergenIds, required String name});
  Future<void> expectCatalogComplete();   // every E2eAllergens.all card reachable and shows its nameHe
}
final class MainShellPage {
  MainShellPage(this.tester);
  static const tabKeys = [AppKeys.navHome, AppKeys.navScan, AppKeys.navCommunity, AppKeys.navFavorites];
  static const tabLabels = ['בית', 'סריקה', 'קהילה', 'מועדפים'];     // glossary bottom-nav
  static const tabScreens = [HomeScreen, SearchScanScreen, CommunityScreen, FavoritesScreen];
  static const drawerLabels = <DrawerDestination, String>{ /* spec §3 copy */ };
  static const drawerScreens = <DrawerDestination, Type>{ /* see Step 3 */ };
  Finder get shell;                       // find.byType(MainContainer)
  int get selectedTab;                    // NavigationBar.selectedIndex
  Future<void> selectTab(int index);      // tap ValueKey(tabKeys[index]) + settle
  Future<void> openDrawer();              // tap ValueKey(AppKeys.navMenu) + settle + pumpUntilFound(DrawerUserScreen)
  Finder drawerRow(DrawerDestination d);  // ValueKey(AppKeys.userDrawerRow(d.name))
  Finder drawerGreeting(String name);     // find.text('שלום, $name')
  bool isDrawerRowHighlighted(DrawerDestination d); // ListTile.selected under drawerRow(d)
  Future<void> openDrawerDestination(DrawerDestination d); // openDrawer, tap row, settle, pumpUntilFound(byType(drawerScreens[d]))
  List<String> homeChipLabels();          // AllergenChip.label under HomeScreen, in order
  Future<void> tapDrawerLogout();         // openDrawer + tap 'התנתקות' under DrawerUserScreen + pumpUntilFound(dialog title)
  Future<void> backToShellRoot();         // pressSystemBack until no route above MainContainer (max 5)
}
final class SettingsPage {
  SettingsPage(this.tester);
  Future<void> open();                           // MainShellPage.openDrawerDestination(profile)
  Future<void> chooseAppearance(String label);   // 'בהיר' | 'כהה' | 'מערכת', scrolled into view
  Future<void> openAllergenManagement();         // 'נהל אלרגיות' → AllergenManagementScreen
  Finder managedCounter(int n);                  // find.text('אלרגנים פעילים: $n')
  Future<void> toggleManagedAllergen(String nameHe);
  Future<void> openProfileEdit();                // 'ערוך פרופיל' → pumpUntilFound(BottomSheet)
  Future<void> saveDisplayName(String name);     // name field ← name → 'שמור' → pumpUntilGone(BottomSheet)
  Future<void> tapLogout();                      // 'התנתק מהחשבון' (scrolled) → dialog title shown
}
final class ProductFlowPage {
  ProductFlowPage(this.app);                     // needs app.services.barcodeInjector
  Finder status(AllergenStatus s);               // ValueKey(AppKeys.productStatus(s.name))
  Future<void> searchAndOpen(FixtureProduct p);  // Scan tab → scanSearchEntry → searchField ← p.nameHe → searchResultRow(p.id) → details
  Future<void> openByBarcode(String barcode);    // Scan tab → services.barcodeInjector.inject(barcode) → details
}
abstract final class SuiteAShots { static const List<E2eShot> all; /* + one const per shot */ }
// D-2 dialog copy, shared by SET-05 tests (in main_shell_page.dart):
abstract final class LogoutDialog {
  static const title = 'התנתק מהחשבון?';
  static const body = 'כל הגדרות הפרופיל ישמרו במכשיר. תוכל להתחבר שוב בכל עת.';
  static const cancel = 'ביטול';
  static const confirm = 'התנתק';
}
```

- [ ] **Step 1: Write the failing manifest test.** Add a `group('Suite A shots', …)` to `integration_test_layout_test.dart`. It imports `../../integration_test/support/suite_a/suite_a_shots.dart`, which is pure Dart through `e2e_shot.dart`, so the VM can load it:
  - `'ids match the #439 pattern and are unique'`: each `E2eShot.idPattern.hasMatch(id)`, and `ids.toSet().length == ids.length`.
  - `'every Suite A case has at least one shot'`: `SuiteAShots.all.map((s) => s.caseId).toSet()` equals `{'ONB-01','ONB-02','ONB-03','ONB-04','ONB-05','ONB-06','ONB-07','PRF-01','PRF-02','SET-01','SET-02','SET-03','SET-04','SET-05','NAV-01','NAV-02'}`.
  - `'every screen slug exists in the spec tracker'`: `File('../docs/superpowers/specs/2026-05-19-stitch-screens/index.md').readAsStringSync()` contains '`${shot.screen}`' for each shot.

- [ ] **Step 2: Run it.** `flutter test test/e2e_fixtures/integration_test_layout_test.dart`. Expected: FAIL (the file does not exist).

- [ ] **Step 3: Create `suite_a_shots.dart`.** It contains one `static const` per row and `all` in table order. Ids and slugs:

| const | id | screen | description |
|---|---|---|---|
| onb01Grid | ONB-01-grid | onboarding-allergen-selection | Fresh launch: step 1 grid, 0 selected |
| onb02Selected | ONB-02-selected | onboarding-allergen-selection | Peanut + milk selected (counter 2) |
| onb03StepTwo | ONB-03-step-two | onboarding-step-2-notifications | Step 2 after continue |
| onb03Home | ONB-03-home | home-dashboard | Home with peanut + milk chips |
| onb04Relaunch | ONB-04-relaunch-home | home-dashboard | Relaunch lands on Home, selections kept |
| onb05Blocked | ONB-05-blocked | onboarding-allergen-selection | Continue disabled with 0 selected |
| onb06AfterClose | ONB-06-after-close | onboarding-allergen-selection | After ✕: still step 1, no crash |
| onb07Error | ONB-07-error | onboarding-allergen-selection | Catalog error state with retry |
| onb07Recovered | ONB-07-recovered | onboarding-allergen-selection | Grid after retry |
| prf01BeforeSafe | PRF-01-before-safe | product-details-safe | Sesame halva is Safe before |
| prf01Management | PRF-01-management | allergen-management | Sesame added (3 active) |
| prf01AfterAvoid | PRF-01-after-avoid | product-details-avoid | Sesame halva is Avoid after |
| prf02BeforeAvoid | PRF-02-before-avoid | product-details-avoid | Peanut snack is Avoid before |
| prf02AfterSafe | PRF-02-after-safe | product-details-safe | Peanut snack after peanut removed |
| set01HomeDark | SET-01-home-dark | home-dashboard | Dark after relaunch: Home |
| set01SearchDark | SET-01-search-dark | active-search-results | Dark: search |
| set01DetailsDark | SET-01-details-dark | product-details-safe | Dark: product details |
| set01SettingsDark | SET-01-settings-dark | settings-profile | Dark: settings |
| set02SystemDark | SET-02-system-dark | home-dashboard | System appearance follows OS dark |
| set02SystemLight | SET-02-system-light | home-dashboard | System appearance follows OS light |
| set03EditSheet | SET-03-edit-sheet | profile-edit | Profile edit sheet with new name |
| set03DrawerName | SET-03-drawer-name | nav-drawer-user | Drawer greets the new name |
| set03Relaunch | SET-03-relaunch-drawer | nav-drawer-user | Name kept after relaunch |
| set04Drawer | SET-04-drawer | nav-drawer-user | User drawer rows |
| set05Dialog | SET-05-dialog | nav-drawer-user | D-2 logout confirmation |
| set05Onboarding | SET-05-onboarding | onboarding-allergen-selection | After drawer logout |
| set05SettingsOnboarding | SET-05-settings-onboarding | onboarding-allergen-selection | After settings logout |
| nav01Home | NAV-01-home | home-dashboard | Home tab |
| nav01Scan | NAV-01-scan | search-scan | Scan tab |
| nav01Community | NAV-01-community | community-hub | Community tab (Favorites has no spec slug, so no shot) |
| nav02Back | NAV-02-back | home-dashboard | Back from a pushed route |

- [ ] **Step 4: Implement the four page objects** with the signatures above. Decisions the signatures do not settle:
  - **Scrolling.** Scrollables are scoped as `find.descendant(of: find.byType(<Screen>), matching: find.byType(Scrollable)).first`. Use `tester.scrollUntilVisible(target.hitTestable(), 120, scrollable: …)` before every tap on a grid card, a settings row or an option. Never use `ensureVisible`, because the grid builds lazily.
  - **Allergen management.** Toggle by tapping `find.descendant(of: find.byType(AllergenManagementScreen), matching: find.text(nameHe))`. The screen has no `AppKeys` (it is out of scope to add them).
  - **Settings rows.** Find `'כהה'`, `'בהיר'`, `'מערכת'`, `'נהל אלרגיות'` and `'התנתק מהחשבון'` as `find.descendant(of: find.byType(SettingsScreen), matching: find.text(label))`.
  - **Edit profile.**
    - Tap `find.descendant(of: find.byType(SettingsScreen), matching: find.text('ערוך פרופיל'))`. It is a `TextButton.icon`, so `widgetWithText(TextButton, …)` would miss it.
    - The name field is `find.descendant(of: find.byType(BottomSheet), matching: find.byType(TextFormField)).first`. Clear it with `enterText(field, name)`.
    - Save with `find.descendant(of: find.byType(BottomSheet), matching: find.text('שמור'))`.
    - Then `pumpUntilGone(find.byType(BottomSheet))`.
  - **Drawer screens.** `drawerScreens` maps `profile→SettingsScreen`, `scanHistory→ScanHistoryScreen`, `savedProducts→SavedProductsScreen`, `myReviews→MyReviewsScreen`, `helpCenter→HelpCenterScreen`, `about→AboutScreen`.
  - **Drawer labels.** `drawerLabels` is `{profile:'פרופיל', scanHistory:'היסטוריית סריקה', savedProducts:'מוצרים שמורים', myReviews:'ביקורות שלי', helpCenter:'מרכז עזרה', about:'אודות'}`.
  - **`isDrawerRowHighlighted`.** Read `tester.widget<ListTile>(find.descendant(of: drawerRow(d), matching: find.byType(ListTile))).selected`.
  - **`backToShellRoot`.** Call `pressSystemBack` while any of `SettingsScreen`, `AllergenManagementScreen`, `SearchScreenContent`, `ProductDetailsScreen` or `MainShellPage.drawerScreens.values` is found. Stop after 5 presses and throw `TestFailure` if any is still present.
  - **`searchAndOpen`.**
    1. `selectTab(1)`.
    2. Tap `ValueKey(AppKeys.scanSearchEntry)`.
    3. `pumpUntilFound(find.byType(SearchScreenContent))`.
    4. `enterText(find.descendant(of: find.byKey(ValueKey(AppKeys.searchField)), matching: find.byType(TextField)), p.nameHe)`.
    5. `pumpUntilFound(find.byKey(ValueKey(AppKeys.searchResultRow(p.id))))`, then tap it.
    6. `pumpUntilFound(find.byType(ProductDetailsScreen))`.
  - **`openByBarcode`.**
    1. `selectTab(1)`.
    2. `app.services.barcodeInjector.inject(barcode)`.
    3. `pumpUntilFound(find.byType(ProductDetailsScreen))`.
  - `homeChipLabels` returns `tester.widgetList<AllergenChip>(find.descendant(of: find.byType(HomeScreen), matching: find.byType(AllergenChip))).map((c) => c.label).toList()`.

- [ ] **Step 5: Verify.** `flutter test test/e2e_fixtures/integration_test_layout_test.dart`. Expected: PASS. Then `flutter analyze`. Expected: `No issues found!`

- [ ] **Step 6: Commit.** Message: `test(e2e): Suite A page objects and screenshot manifest (#432)`, plus the footer.

---

### Task 4: Suite A — onboarding cases (ONB-01..07)

**Files:**
- Create: `app/integration_test/suite_a_test.dart`
- Delete: `app/integration_test/full_flow_test.dart` (`git -C <wt> rm app/integration_test/full_flow_test.dart`)

**Interfaces:**
- Consumes: Tasks 1–3.

The file header comment states:
1. the case table source (#432);
2. the per-suite reset policy (runner `db reset` + `seed-e2e` once; `persona.applyTo` per case; Suite A never writes to the DB);
3. the run command (`scripts/e2e/run.sh web suite_a_test.dart`; see `docs/testing/e2e-suites.md`);
4. that cases do not depend on each other.

`main()` calls `IntegrationTestWidgetsFlutterBinding.ensureInitialized();` and `setUpAll(E2eBackend.ensureInitialized);`. Groups: `'Onboarding'`, `'Allergen profile'`, `'Settings'`, `'Navigation'`. The test names below are exact. Constants: `const _onboardingName = 'דנה בדיקה';`, plus `final _peanut = E2eAllergens.peanuts;` and `final _milk = E2eAllergens.dairy;`.

- [ ] **Step 1: Write the ONB tests** (one `testWidgets` each, each starting with `final app = await E2eApp.launch(tester, persona: E2ePersona.fresh);` unless noted):

  - `'ONB-01 fresh launch shows the local catalog grid, step 1 of 2, ordered RTL'`
    - `expect(page.title, findsOneWidget); expect(page.stepOneLabel, findsOneWidget); expect(page.counter(0), findsOneWidget);`
    - RTL order. Run this before any scrolling:
      ```dart
      final cards = find.byType(AllergenCard);
      final first = tester.getRect(cards.at(0));
      final second = tester.getRect(cards.at(1));
      final width = tester.getSize(find.byType(OnboardingScreen)).width;
      expect(first.right, moreOrLessEquals(width - AppSpacing.margin, epsilon: 1));
      expect(second.top, moreOrLessEquals(first.top, epsilon: 1));
      expect(second.right, lessThan(first.left));
      ```
    - `await takeShot(tester, SuiteAShots.onb01Grid);` then `await page.expectCatalogComplete();`
  - `'ONB-02 selecting and deselecting allergens updates the counter and the selected state'`
    - Toggle peanut. Expect `counter(1)`, `isSelected(_peanut.id)` true, `isSelected(_milk.id)` false.
    - Toggle milk. Expect `counter(2)` and both selected.
    - Take shot `onb02Selected`.
    - Toggle milk. Expect `counter(1)`, milk not selected, peanut selected.
    - Toggle milk. Expect `counter(2)`.
  - `'ONB-03 continue + finish lands on Home showing exactly the chosen allergens'`
    1. Toggle peanut and milk, then `tapContinue()`.
    2. Expect `stepTwoLabel` and `stepTwoTitle`. Take shot `onb03StepTwo`.
    3. `finishStepTwo(_onboardingName)`.
    4. Expect `MainShellPage(tester).shell` `findsOneWidget` and `find.byType(OnboardingScreen)` `findsNothing`.
    5. `expect(shell.homeChipLabels()..sort(), [_peanut.nameHe, _milk.nameHe]..sort());`
    6. Take shot `onb03Home`.
  - `'ONB-04 after onboarding a relaunch goes straight to Home with selections kept'`
    1. `completeOnboarding(allergenIds: {_peanut.id, _milk.id}, name: _onboardingName)`.
    2. `await app.waitForPrefs((p) => p.getBool(PrefsKeys.hasCompletedOnboarding) == true && (p.getStringList(PrefsKeys.selectedAllergenIds)?.toSet().containsAll({_peanut.id, _milk.id}) ?? false), reason: 'onboarding persisted');`
    3. `final relaunched = await app.relaunch();`
    4. Expect the shell found, `OnboardingScreen` not found, and chips equal the sorted pair.
    5. Take shot `onb04Relaunch`.
  - `'ONB-05 continue is blocked with zero allergens selected'`
    1. `expect(tester.widget<ElevatedButton>(page.continueButton).onPressed, isNull);`
    2. `await tester.tap(page.continueButton, warnIfMissed: false); await tester.pump();`
    3. Expect `stepTwoTitle` `findsNothing`, `counter(0)` `findsOneWidget` and `find.byType(SnackBar)` `findsNothing`. That is spec §5.1: disabled, no message.
    4. Take shot `onb05Blocked`.
  - `'ONB-06 the close button on step 1 does not crash and keeps the user on onboarding'`
    1. Toggle peanut, tap `closeButton`, then `settle`.
    2. `expect(tester.takeException(), isNull);`
    3. Expect `title`, `counter(1)` and `isSelected(_peanut.id)`.
    4. Take shot `onb06AfterClose`.
    5. Add a comment citing `onboarding-allergen-selection.md §4.1` ("behaviour TBD — likely no-op").
  - `'ONB-07 with the backend stopped the catalog shows a retry state that recovers'`
    1. `E2eBackend.network.goDown(); addTearDown(E2eBackend.network.comeBack);`, then `E2eApp.launch(fresh)`.
    2. Expect `find.byType(OnboardingScreen)` `findsNothing` and `find.widgetWithText(ElevatedButton, 'נסה שוב')` `findsOneWidget`. Take shot `onb07Error`.
    3. `E2eBackend.network.comeBack();`, tap the retry button, then `pumpUntilFound(tester, page.title)`.
    4. Expect `counter(0)`. Take shot `onb07Recovered`. Then `expectCatalogComplete()`.

- [ ] **Step 2: Compile-check.** `flutter analyze`. Expected: `No issues found!` (the live run is Task 8).

- [ ] **Step 3: Commit.** Message: `test(e2e): Suite A onboarding cases ONB-01..07 (#432)`, plus the footer. Stage `suite_a_test.dart` and the deleted `full_flow_test.dart`.

---

### Task 5: Suite A — allergen profile cases (PRF-01..02)

**Files:** Modify `app/integration_test/suite_a_test.dart` (group `'Allergen profile'`).

- [ ] **Step 1: Write the tests** (persona `E2ePersona.peanutMilk`; `final flow = ProductFlowPage(app); final settings = SettingsPage(tester); final shell = MainShellPage(tester);`):

  - `'PRF-01 adding sesame turns the sesame-only fixture from Safe to Avoid'`
    1. `final product = E2eProducts.unselectedOnly;`. Assert the fixture is what the case needs: `expect(product.allergens.map((a) => a.allergenId), [E2eAllergens.sesameId]);` and `expect(E2ePersona.peanutMilk.expectedStatus(product), FixtureStatus.safe);`.
    2. Before:
       - `flow.searchAndOpen(product)`.
       - Expect `flow.status(AllergenStatus.safe)` `findsOneWidget`. Take shot `prf01BeforeSafe`.
       - `shell.backToShellRoot()`.
    3. Change:
       - `settings.open()`, then `openAllergenManagement()`. Expect `managedCounter(2)`.
       - `toggleManagedAllergen(E2eAllergens.sesame.nameHe)`. Expect `managedCounter(3)`. Take shot `prf01Management`.
       - `app.waitForPrefs((p) => p.getStringList(PrefsKeys.selectedAllergenIds)?.contains(E2eAllergens.sesameId) ?? false, reason: 'sesame saved')`.
       - `shell.backToShellRoot()`.
    4. After:
       - Add the comment: "`peanutMilk`'s default filter hides Avoid from lists (settings-profile §5.3), so open by barcode".
       - `flow.openByBarcode(product.barcode)`.
       - Expect `status(avoid)` `findsOneWidget` and `status(safe)` `findsNothing`. Take shot `prf01AfterAvoid`.
  - `'PRF-02 removing peanut means the peanut-only fixture is no longer Avoid'`
    1. `final product = E2eProducts.containsPeanut;` with `expect(product.barcode, E2eBarcodes.known);`.
    2. Before: `openByBarcode`. Expect `status(avoid)` `findsOneWidget`. Take shot `prf02BeforeAvoid`. Then `backToShellRoot`.
    3. Change: open allergen management, toggle `E2eAllergens.peanuts.nameHe`, expect `managedCounter(1)`.
    4. `waitForPrefs` on peanuts being absent, then `backToShellRoot`.
    5. After: `openByBarcode`. Expect `status(avoid)` `findsNothing` and `status(safe)` `findsOneWidget`. The product contains peanut only, and dairy is still selected. Take shot `prf02AfterSafe`.

- [ ] **Step 2: Verify.** `flutter analyze`. Expected: `No issues found!`
- [ ] **Step 3: Commit.** Message: `test(e2e): Suite A allergen-profile cases PRF-01..02 (#432)`, plus the footer.

---

### Task 6: Suite A — settings cases (SET-01..05), including the SET-04 question issue

**Files:** Modify `app/integration_test/suite_a_test.dart` (group `'Settings'`). Add a helper in the test file: `void expectBrightness(WidgetTester tester, Finder within, Brightness b) => expect(Theme.of(tester.element(within)).brightness, b, reason: '$within');`.

- [ ] **Step 1: File the SET-04 ambiguity question** (before writing that test).
  - Body file `<scratch>/q-set04.md` covers:
    1. #432 SET-04 expects "reopened drawer highlights the visited row (#244)".
    2. `nav-drawer-user.md §5.3`: the active row reflects the current destination.
    3. `MainContainer._resetActiveUserDestination` clears the highlight on pop.
    4. The user drawer opens only from the root shell, so a highlight over a pushed destination is unreachable.
    5. The question: should the drawer remember the last-visited row after returning to a tab?
  - `gh issue create --repo Maortz/allergy-detector --title "[e2e] nav-drawer-user: highlight the last-visited row after returning to a tab? (SET-04)" --label question --label needs-human-decision --body-file <scratch>/q-set04.md`
  - Record the number as `<q>`. Link it from the epic: `gh issue comment 425 --repo Maortz/allergy-detector --body-file <scratch>/epic-set04.md`, where the file says `Suite A (#432) question: #<q> (SET-04).`

- [ ] **Step 2: Write the tests** (persona `peanutMilk` unless noted; `const _newName = 'נועה בדיקה';`):

  - `'SET-01 choosing dark appearance makes the whole app dark and survives a relaunch'`
    1. `settings.open()`, then `chooseAppearance('כהה')`.
    2. `app.waitForPrefs((p) => p.getString(PrefsKeys.appearanceMode) == 'dark', reason: 'dark persisted')`, then `final r = await app.relaunch();`.
    3. Home: `expectBrightness(tester, find.byType(HomeScreen), Brightness.dark)`. Shot `set01HomeDark`.
    4. Search: `selectTab(1)`, tap `scanSearchEntry`, `pumpUntilFound(SearchScreenContent)`, expect dark. Shot `set01SearchDark`.
    5. Details: enter `E2eProducts.noAllergens.nameHe`, tap its result row, expect `ProductDetailsScreen` dark. Shot `set01DetailsDark`.
    6. Settings: `backToShellRoot()`, `settings.open()`, expect `SettingsScreen` dark. Shot `set01SettingsDark`.
    7. Platform brightness stays pinned to light throughout, so dark can only come from the saved choice.
  - `'SET-02 system appearance follows the OS brightness'`
    1. `settings.open()`, `chooseAppearance('מערכת')`, `waitForPrefs(appearanceMode == 'system')`, `backToShellRoot()`.
    2. `setPlatformBrightness(tester, Brightness.dark)`. Expect Home dark. Shot `set02SystemDark`.
    3. `setPlatformBrightness(tester, Brightness.light)`. Expect Home light. Shot `set02SystemLight`.
  - `'SET-03 editing the profile name updates the drawer greeting now and after a relaunch'`
    1. `shell.openDrawer()`. Expect `drawerGreeting('משתמש')`: `peanutMilk` has no display name (nav-drawer-user §4.1). Close it with `pressSystemBack`.
    2. `settings.open()`, `openProfileEdit()`. Shot `set03EditSheet`. Then `saveDisplayName(_newName)`.
    3. `backToShellRoot()`, `openDrawer()`. Expect `drawerGreeting(_newName)`. Shot `set03DrawerName`.
    4. `waitForPrefs(displayName == _newName)`, `relaunch()`, `openDrawer()`. Expect the greeting again. Shot `set03Relaunch`.
  - `'SET-04 every user drawer row opens its destination and back returns to the shell'`
    1. `openDrawer()`. For each `DrawerDestination.values`, expect `find.descendant(of: shell.drawerRow(d), matching: find.text(MainShellPage.drawerLabels[d]!))` `findsOneWidget`. Shot `set04Drawer`.
    2. `pressSystemBack` (closes the drawer).
    3. For each destination:
       - `openDrawerDestination(d)` and expect `find.byType(MainShellPage.drawerScreens[d]!)` `findsOneWidget`.
       - `pressSystemBack`. Expect that type `findsNothing` and `shell.shell` `findsOneWidget`.
  - `'SET-04 reopened drawer highlights the visited row'` with `skip: true` and the comment `// Skipped: spec ambiguity, see #<q>.` The body asserts the issue's expectation, so it is ready to un-skip:
    1. `openDrawerDestination(DrawerDestination.about)`, then `pressSystemBack`, then `openDrawer()`.
    2. `expect(shell.isDrawerRowHighlighted(DrawerDestination.about), isTrue);`
  - `'SET-05 drawer logout asks for confirmation, then returns to a fresh onboarding'`
    1. `tapDrawerLogout()`. Expect `LogoutDialog.title`, `body`, and `find.widgetWithText(TextButton, LogoutDialog.cancel)` / `confirm`. Shot `set05Dialog`.
    2. Tap cancel. `pumpUntilGone(title)`. Expect the shell and no `OnboardingScreen` (§5.4: cancel dismisses).
    3. `tapDrawerLogout()` again, tap confirm, then `pumpUntilFound(OnboardingPage(tester).title)`.
    4. Expect `counter(0)` and the shell `findsNothing`.
    5. `waitForPrefs((p) => p.getBool(PrefsKeys.hasCompletedOnboarding) != true && (p.getStringList(PrefsKeys.selectedAllergenIds) ?? const []).isEmpty && p.getString(PrefsKeys.displayName) == null, reason: 'profile cleared (D-2)')`.
    6. Shot `set05Onboarding`.
  - `'SET-05 settings logout confirms, then returns to onboarding (D-2)'`
    1. `settings.open()`, `tapLogout()`, tap confirm.
    2. `pumpUntilFound(OnboardingPage(tester).title.hitTestable())`.
    3. Expect `find.byType(SettingsScreen)` `findsNothing`. D-2: `pushAndRemoveUntil` to onboarding.
    4. Shot `set05SettingsOnboarding`.
    5. This is the suspected divergence; see the pre-analysis table.

- [ ] **Step 3: Verify.** `flutter analyze`. Expected: `No issues found!`
- [ ] **Step 4: Commit.** Message: `test(e2e): Suite A settings cases SET-01..05 (#432)`, plus the footer.

---

### Task 7: Suite A — navigation cases (NAV-01..02)

**Files:** Modify `app/integration_test/suite_a_test.dart` (group `'Navigation'`).

- [ ] **Step 1: Write the tests** (persona `peanutMilk`):
  - `'NAV-01 the four bottom tabs render in RTL order and keep their state'`
    1. Labels in RTL order:
       ```dart
       final xs = [for (final l in MainShellPage.tabLabels)
         tester.getCenter(find.descendant(of: find.byType(NavigationBar), matching: find.text(l))).dx];
       for (var i = 1; i < xs.length; i++) expect(xs[i], lessThan(xs[i - 1]));
       ```
    2. `final before = [for (final t in MainShellPage.tabScreens) tester.state(find.byType(t, skipOffstage: false))];`
    3. For `i` in `0..3`:
       - `selectTab(i)` and `expect(shell.selectedTab, i)`.
       - `expect(find.byType(MainShellPage.tabScreens[i]), findsOneWidget)`. The other three are `findsNothing` (offstage).
       - Take shot `nav01Home` / `nav01Scan` / `nav01Community` for `i` in `0..2`.
    4. `selectTab(0)`. For each tab, `expect(identical(tester.state(find.byType(t, skipOffstage: false)), before[i]), isTrue)`. The IndexedStack keeps each tab's State.
  - `'NAV-02 system back pops pushed routes and the drawer, and root back keeps the app mounted'`
    1. Drawer: `openDrawer()`, `pressSystemBack`. Expect `find.byType(DrawerUserScreen)` `findsNothing` and the shell found (nav-drawer-user §5.1).
    2. Two-level route:
       - `settings.open()`, `openAllergenManagement()`.
       - `pressSystemBack`. Expect `AllergenManagementScreen` `findsNothing` and `SettingsScreen` `findsOneWidget`.
       - `pressSystemBack`. Expect `SettingsScreen` `findsNothing` and `HomeScreen` `findsOneWidget`. Shot `nav02Back`.
    3. Root:
       - `final pops = recordSystemNavigatorPop(tester); await pressSystemBack(tester);`
       - Expect `pops.length` to be 1 (the app hands exit to the platform), `shell.shell` `findsOneWidget` and `HomeScreen` `findsOneWidget`. No blank navigator inside the app.
       - Comment: the browser-chrome back button and the engine's page exit are host-level. They are not driven (see the PR).

- [ ] **Step 2: Verify.** `flutter analyze`. Expected: `No issues found!` Then `flutter test --exclude-tags golden`. Expected: all pass, with the number of skips unchanged from master.
- [ ] **Step 3: Commit.** Message: `test(e2e): Suite A navigation cases NAV-01..02 (#432)`, plus the footer.

---

### Task 8: Live web runs on a scratch stack (flakiness gate), divergence triage, suite docs

Time-box: 90 minutes for the runs and triage. Every command runs on its own, from `<wt>` unless stated otherwise.

- [ ] **Step 1: Prepare the scratch stack.**
  1. `ss -ltn`. Confirm nothing listens on 56320–56329 and pick a free chromedriver port `<cd>`, e.g. 4532.
  2. `mkdir -p <scratch>/stack`
  3. `cp -r <wt>/supabase <scratch>/stack/supabase`
  4. `sed -i -E -e 's/^project_id = "allergy-detector"/project_id = "allergy-detector-i432"/' -e 's/^(port|shadow_port) = 54([0-9]{3})$/\1 = 56\2/' <scratch>/stack/supabase/config.toml`
  5. `grep -nE '^(project_id|port|shadow_port) =' <scratch>/stack/supabase/config.toml`. Expected: `allergy-detector-i432` and only `56xxx` ports.

- [ ] **Step 2: Run 1** (background; wait for the completion notification instead of polling):
  `SUPABASE_WORKDIR=<scratch>/stack E2E_ENV_FILE=<scratch>/stack/e2e.env.json E2E_ARTIFACTS_ROOT=<scratch>/artifacts E2E_CHROMEDRIVER_PORT=<cd> scripts/e2e/run.sh web --keep suite_a_test.dart`
  - The runner starts the scratch stack, resets and seeds it, runs the suite on headless Chrome (412×915) and keeps the stack up.
  - Read `<scratch>/artifacts/<ts>/summary.txt` and `web/suite_a_test/flutter_drive.log`.
  - Confirm that `web/suite_a_test/screenshots/` holds the expected `<ID>-<step>.png` files. Open two or three with Read and check the Hebrew RTL rendering.

- [ ] **Step 3: Triage failures.**
  - Fix flaky waits and test bugs in the harness or pages. Never add sleeps.
  - Apply the **divergence protocol** to app-vs-spec failures that repeat on the same assertion on the next run.
  - Commit fixes in small commits: `fix(e2e): …` or `test(e2e): skip <CASE> pending #<n>`.

- [ ] **Step 4: Runs 2 and 3.**
  - Repeat the Step 2 command until **3 consecutive** runs show `PASS web suite_a_test`. Skipped cases are allowed.
  - Each run resets and reseeds the scratch stack (per-suite reset).
  - Record each run's timestamp folder, pass/skip counts and wall time for the PR.

- [ ] **Step 5: Write `docs/testing/e2e-suites.md`.** Sections, in this order:
  1. **Layout.** The tree under `app/integration_test/`: `support/fixtures`, `support/harness`, `support/pages`, `support/suite_<x>`, and `suite_<x>_test.dart`. One page object per file. Each suite owns its `support/suite_<x>/` folder and shot list.
  2. **The web rule.** No relative import may leave `integration_test/`. Explain why, and that `integration_test_layout_test.dart` enforces it. The `test_fixtures/` shims exist for `test/`.
  3. **Harness API.** One line per function from Task 2's Interfaces block, plus `settle()`'s precondition.
  4. **State reset.** Per suite: runner `db reset` + seed. Per case: `persona.applyTo`. Relaunch semantics.
  5. **Seams used.** The backend switch (ONB-07), platform brightness (SET-02), system back (NAV-02) and the barcode injector, each with its justification from Decisions.
  6. **Screenshots.** Interim `takeShot` / `E2eShot`, and the migration plan to #439's `checkpoint()`.
  7. **Running Suite A.** Use the scratch-stack runner command from Task 8 Step 2 with placeholders. The runner's `android` target reuses a running emulator, so on a shared machine boot your own AVD (see Task 9's commands).
  8. **Suite A cases.** A table with ID, persona, what is asserted (spec §), and status. Status is `run` or `skipped → #n`.

  Use `<repo>` / `<scratch>` placeholders only.

- [ ] **Step 6: Commit the docs.** Message: `docs(e2e): how E2E suites are built + Suite A case table (#432)`, plus the footer.

- [ ] **Step 7: Leave the scratch stack up if Task 9 will run. Otherwise tear it down now:**
  1. `supabase --workdir <scratch>/stack stop --no-backup`
  2. `rm -rf <scratch>/stack`
  3. `ss -ltn`, to confirm no `56xxx` listeners remain. Port 54321 must still be listening: the shared stack is untouched.

---

### Task 9: Android on an emulator this task boots itself (time-boxed, optional)

Time-box: 45 minutes. If any step fails, stop, tear down what this task started, and state in the PR exactly what was not run and why. **Never pass `-s` with any serial this task did not boot.**

- [ ] **Step 1: Find a free port.** Run `adb devices` and note the serials already running (e.g. `emulator-5554`). Never use them. Pick console port 5590, or the next free even port.
- [ ] **Step 2: Create an AVD under an isolated AVD home.**
  1. `mkdir -p <scratch>/avd`
  2. `ANDROID_AVD_HOME=<scratch>/avd ${ANDROID_HOME:-$HOME/Android/Sdk}/cmdline-tools/latest/bin/avdmanager create avd -n e2e432 -k "system-images;android-37.0;google_apis;x86_64" -d pixel_6 < /dev/null`
- [ ] **Step 3: Boot it** (background): `ANDROID_AVD_HOME=<scratch>/avd ${ANDROID_HOME:-$HOME/Android/Sdk}/emulator/emulator -avd e2e432 -port 5590 -read-only -no-window -no-audio -no-boot-anim -no-snapshot -gpu swiftshader_indirect`
  - Then `adb -s emulator-5590 wait-for-device`.
  - Poll `adb -s emulator-5590 shell getprop sys.boot_completed`, one call each, until it prints `1`. Give up after 5 minutes.
- [ ] **Step 4: Backend.**
  1. If the stack was torn down, redo Task 8 Step 1.
  2. `SUPABASE_WORKDIR=<scratch>/stack E2E_ENV_FILE=<scratch>/stack/e2e.env.json scripts/e2e/supabase-up.sh`
  3. `SUPABASE_WORKDIR=<scratch>/stack dart scripts/seed-e2e.dart`
  4. `adb -s emulator-5590 reverse tcp:56321 tcp:56321`
- [ ] **Step 5: Run the suite 3 times** (background, from `<wt>/app`; re-seed between runs with the Step 4 seed command):
  `E2E_SCREENSHOT_DIR=<scratch>/android/run<N> flutter drive --driver=test_driver/integration_test.dart --target=integration_test/suite_a_test.dart -d emulator-5590 --dart-define-from-file=<scratch>/stack/e2e.env.json --dart-define=E2E=true`
  - Expected: `All tests passed.` (skips allowed). Triage as in Task 8 Step 3.
- [ ] **Step 6: Teardown** (always):
  1. `adb -s emulator-5590 reverse --remove tcp:56321`
  2. `adb -s emulator-5590 emu kill`
  3. `rm -rf <scratch>/avd`
  4. `supabase --workdir <scratch>/stack stop --no-backup`
  5. `rm -rf <scratch>/stack`
  6. `adb devices`: the pre-existing serials are still there, untouched.

---

### Task 10: Final verification, drift check, PR, issue hygiene, cleanup

- [ ] **Step 1: Full verification** (from `<wt>/app`, one call each):
  1. `flutter pub get`. Expected: `Got dependencies!`
  2. `flutter analyze`. Expected: `No issues found!`
  3. `flutter test --exclude-tags golden`. Expected: `All tests passed!` (note the counts).
- [ ] **Step 2: Path hygiene.** Run `git -C <wt> grep -n --untracked -e "/hom[e]/" -- docs`. It must print nothing. Run the same with `-- app scripts` as well.
- [ ] **Step 3: Drift check.**
  1. `git -C <wt> fetch origin`
  2. `git -C <wt> log origin/master..HEAD --oneline`. Only this task's commits may appear. Foreign commits mean **STOPPED**.
  3. If `origin/master` moved: `git -C <wt> rebase origin/master`, then re-run Step 1.
  4. If #491 merged meanwhile, there are no textual conflicts (different files; `scripts/README.md` hunks are apart). Do **not** migrate the shots in this PR (follow-up).
- [ ] **Step 4: File the follow-up.**
  - Body `<scratch>/followup.md`: replace Suite A's interim `takeShot`/`E2eShot` with #439's `checkpoint()`/`E2eCheckpoint` once #491 merges. Spread `SuiteAShots.all` into `E2eCheckpoints.all`, delete `support/harness/e2e_screenshots.dart` and `e2e_shot.dart`, and update `docs/testing/e2e-suites.md`.
  - `gh issue create --repo Maortz/allergy-detector --title "[e2e] Migrate Suite A screenshots to #439 checkpoints" --label enhancement --label area:infra --body-file <scratch>/followup.md`. Note the number.
- [ ] **Step 5: Push.** `git -C <wt> push -u origin agent/issue-432-e2e-suite-a`
- [ ] **Step 6: PR.**
  - Write `<scratch>/pr-body.md` with these sections:
    - `Closes #432`.
    - **Summary**: the case list and the harness/pages layout.
    - **Web import fix**: move + shims, and the guard test.
    - **Seams and justifications**: ONB-07, SET-02, restart, NAV-02.
    - **Screenshots**: interim helper and the follow-up `#<f>`.
    - **Spec tracker**: "No `index.md` row affected: tests only".
    - **Bugs / questions filed**: `#<q>`, plus any bugs, with the skipped cases.
  - **Verification** must say exactly what ran and what did not:
    - the pub get, analyze and test output lines;
    - web: 3 runs, timestamps, pass/skip counts, CfT version, viewport;
    - Android: the 3 runs or "not run: <reason>";
    - not driven: the real browser-chrome back button and the host-level uimode/`prefers-color-scheme` triggers.
  - **Overlaps / conflict risk** (see Risks).
  - The last line is exactly `🤖 Generated with [Claude Code](https://claude.com/claude-code)`.
  - Run `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-432-e2e-suite-a --title "[e2e] Suite A: onboarding, allergen profile, settings & navigation (#432)" --body-file <scratch>/pr-body.md`.
- [ ] **Step 7: Issue hygiene.**
  1. Write `<scratch>/issue-comment.md`: the PR link, a one-line summary and the skipped cases with issue links.
  2. `gh issue comment 432 --repo Maortz/allergy-detector --body-file <scratch>/issue-comment.md`
  3. `gh issue edit 432 --repo Maortz/allergy-detector --remove-label agent-in-progress`
- [ ] **Step 8: Cleanup.**
  1. Confirm the scratch stack and AVD are gone (`ss -ltn`, `adb devices`).
  2. `git -C <repo> worktree remove <repo>/.claude/worktrees/issue-432`
  3. `git -C <repo> status --short`. The main copy is still on master, with no new changes from this task.

---

## Risks and conflict notes

- **PR #491 (#439, open).**
  - Overlapping area: `app/integration_test/support/`. #491 adds `checkpoint.dart` and `e2e_checkpoints.dart`; we add `support/fixtures/`, `support/harness/`, `support/pages/` and `support/suite_a/`. There are no same-name files.
  - `scripts/README.md`: #491 appends at the end, and we edit lines 7, 49–51 and 116. Different hunks, so expect a clean merge.
  - `app/test/e2e_fixtures/`: both add new, differently named test files.
  - Semantic overlap: two screenshot helpers coexist until the follow-up migration. #491's report treats unregistered PNGs per its own rules. Suite A shots are not in its manifest until the migration.
  - Conflict is possible but limited to these files.
- **PR #492 (#440).** It touches `app/pubspec.yaml`, `docs/testing/e2e-runner.md`, `goldens.md` and `e2e-ci.md`. We touch none of them. Its CI workflow runs `integration_test/*_test.dart`, so `suite_a_test.dart` joins it automatically (non-blocking per #440).
- **PR #493 (#489).** It touches `scripts/e2e/run.sh`, `run-lib.sh`, the runner tests and `e2e-runner.md`. We do not touch them.
- **PR #396.** No overlap (`.claude/skills`, `ci.yml`, `docker/*`).
- **Sibling suites #433–#435.** They reuse `support/harness`, `support/fixtures` and the page objects. They add their own `support/suite_<x>/` and `suite_<x>_test.dart`, and new page files. Shared edits are limited to adding methods to a page object.
- **`test_fixtures/` move.** Any open branch that adds a new `test/` importer keeps compiling through the shims. A branch that *edits* the old manifest files would conflict, and no open PR does today.
- **Flake sources.** Network latency against the local stack is covered by `kE2eTimeout` 20 s, and the catalog retry backoff by about 2 s. Raise the timeout before adding any other wait.
