# Issue #439: E2E Screenshot Checkpoints + UX Review Report Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Suites call `checkpoint(tester, E2eCheckpoints.x)` to save named screenshots into `build/e2e/<ts>/<platform>/screens/`. After every web/android run a report script writes a self-contained `build/e2e/<ts>/report.html`: one row per checkpoint with Android | Web (| Stitch art), the spec file link and Stitch screen ID from the spec tracker, and an advisory pixel diff against an approved baseline that lives outside git. A UX review checklist tells a human or Claude reviewer how to read it.

**Architecture:** A pure-Dart, import-free checkpoint manifest (`app/test_fixtures/e2e_checkpoints.dart`) maps each checkpoint id to a tracker slug. It is shared by the on-device helper (`app/integration_test/support/checkpoint.dart`) and the report CLI, the same way `e2e_fixture_data.dart` is shared by the seed CLI and the suites. The report CLI follows the #428 seed pattern: logic in `app/tool/e2e_report.dart` + `app/tool/e2e_report/*.dart` (only `dart:` and relative imports, because it runs on the plain Dart VM from the repo root), a thin wrapper `scripts/e2e-report.dart`, and unit tests in `app/test/tool/`. PNG decode/encode is a small in-repo codec over `dart:io`'s `zlib`, so no new dependency is added. `scripts/e2e/run.sh` (#431) points `E2E_SCREENSHOT_DIR` at `<run>/<platform>/screens` and runs the report after the suites, never changing the run's exit code.

**Tech Stack:** Dart 3 (Flutter 3.47.7 SDK), `dart:io` `zlib`, `integration_test` + `flutter drive`, bash (`scripts/e2e/run.sh`), `just`, `flutter_test` for every test.

**Spec:** GitHub issue #439 (`gh issue view 439 --repo Maortz/allergy-detector`), part of epic #425. Inputs: `docs/testing/e2e-runner.md` and `scripts/e2e/run.sh` (#431 runner), `docs/testing/e2e-framework-decision.md` (screenshots via `binding.takeScreenshot`), `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` (tracker: slug → Screen ID), `_components-glossary.md` and `_design-decisions.md` (checklist).

## Starting state (already done by the planner, do not redo)

- Issue #439 is claimed (`agent-in-progress`).
- `<repo>` is on branch `agent/issue-439-e2e-screenshot-report`, created from `origin/master` at `618b17a`. **Do not create another branch.** Execution starts at Task 1.
- This plan file is untracked on that branch. Task 1 commits it.
- `<repo>` = the repository root. Every path and command in this plan uses `<repo>`. `<scratch>` = your session scratchpad directory. Never write either real absolute path into a committed file, the PR body or an issue comment.

## Hard constraints (maintainer rules)

- ONE shell command per Bash tool call: no `&&`, `;`, `||` chains or shell loops. A pipe into `grep`/`head` to filter one command's output is OK. Never `cd`: use `git -C <repo> ...` and `env -C <dir> ...`.
- Flutter: `env -C <repo>/app $HOME/development/flutter/bin/flutter <args>`. Dart CLI from the repo root: `env -C <repo> $HOME/development/flutter/bin/dart <args>`.
- A shared local Supabase stack runs on port 54321. NEVER run `supabase db reset`, `supabase stop`, `just e2e-up`, `just e2e*`, or `scripts/e2e/run.sh web|android|all` in this task. The live check in Task 9 uses `flutter drive` on the hermetic `e2e_poc_test.dart` directly and needs no stack.
- Never kill an emulator you did not start. Task 9 boots its own read-only AVD instance on console port 5586 and kills only that one.
- Never merge, never force-push, never rebase.
- Never `pumpAndSettle` in `search_scan_screen_test.dart` (not touched here). RTL only: never add LTR variants.
- Staff-level standards: business logic out of widgets (none added here; the helper is test code), idiomatic Dart 3 (`final class`, switch expressions, `const` constructors), dispose what you create (temp dirs via `addTearDown`), theme tokens for app UI (none added: this issue adds no app UI). The report HTML is a developer artifact, not app UI, so its inline CSS colours are not `AppColors` tokens.
- Commit footer on every commit: `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`. The PR body ends with the line `🤖 Generated with [Claude Code](https://claude.com/claude-code)`.
- Before the PR: `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs scripts Justfile app/tool app/test app/test_fixtures app/integration_test app/test_driver` must print nothing.

## Global Constraints (from the issue)

- Helper: `checkpoint(...)` with names `<CASE-ID>-<step>`, saved to `build/e2e/<ts>/<platform>/screens/`. Chosen form: `checkpoint(tester, E2eCheckpoints.<name>)`, where the constant's `id` is `<CASE-ID>-<step>` (typed, so suites use no magic strings, like the #428 fixture manifest).
- Report: `build/e2e/<ts>/report.html`, **self-contained, opens offline** (inline CSS, `data:` images, no scripts, no external URLs). One row per checkpoint: Android screenshot | Web screenshot | spec file link + Stitch screen ID (from the tracker `index.md`).
- Visual diff vs an **approved baseline run**: pixel diff with tolerance, changed checkpoints highlighted (open), unchanged collapsed (closed `<details>`).
- `approve` promotes the latest run to baseline. Chosen: **outside git**, default `$HOME/.cache/allergy-detector/e2e-baseline/`, override `E2E_BASELINE_DIR`. Documented with rationale.
- `--with-stitch` (optional, off by default) shows each referenced Stitch screen's art in a third column. **Deviation, documented:** Stitch `download_url`s need credentials (the Stitch MCP `download_file` tool says so), so a plain CLI cannot download them. `--with-stitch` reads a local art cache (`E2E_STITCH_ART_DIR`, default `$HOME/.cache/allergy-detector/stitch-art/<screen id>.png|jpg|jpeg|webp`) and writes `<run>/stitch-missing.txt` listing the IDs to fetch through the Stitch MCP (`get_screen` → `download_file`).
- Checklist `docs/testing/ux-review-checklist.md`, based on the glossary + DD-1..DD-19: RTL alignment, truncation/overlap, status colour semantics, canonical bottom nav (DD-4), brand text (DD-8), system-inset clearance, dark mode. Chrome is judged against the glossary/DDs, **never** against a single screen's art.
- Out of scope: making diffs a pass/fail gate (advisory; goldens are the gate), iOS, the suites themselves (#432–#435), CI (#440).
- Thresholds: per-channel tolerance `16` (0–255), changed when more than `0.1 %` (`0.001`) of pixels differ, or the size differs.

## Review Focus

1. **`E2E_BASELINE_DIR` points at a real, non-baseline folder.** `approve` must refuse and delete nothing. Test: `refuses to replace a non-empty folder that is not a baseline` (Task 4).
2. **An approve was interrupted, or the baseline path has a trailing slash.** A stale `<baseline>.staging` is replaced, staging is always a sibling (never a child that gets deleted with the baseline), and no `.staging` is left behind. Tests: `stale staging from an interrupted approve is replaced` and `a trailing slash still stages as a sibling` (Task 4).
3. **Android and web screenshots of one checkpoint have different sizes (1080×2400 vs 412×915).** Each platform is diffed only against its own baseline. Test: `platforms are diffed only against their own baseline` (Task 5).
4. **A screenshot is not a decodable 8-bit PNG (palette, 16-bit, truncated, zero bytes).** The report is still written; the row is `changed` with a `cannot diff: …` note. Tests: `unsupported colour type / bit depth / interlace throw FormatException` (Task 3), `undecodable PNG is changed with a cannot-diff note` (Task 5).
5. **A suite fails, or the report step itself crashes.** The report still runs after a failing suite, and a failing report only prints a warning; the run's exit code is unchanged. Tests: `a failing suite still gets a report`, `a failing report only warns` (Task 7).

## Shared-file conflict check (done while planning, 2026-12-11)

Open PRs: only **#396** (`feat/pipeline-efficiency-hardening`). Its files: `.claude/skills/*`, `.github/workflows/ci.yml`, `CLAUDE.md`, `docker/*`, `docs/superpowers/plans/2026-07-02-pipeline-efficiency-hardening.md`. **No overlap** with this plan's files (`Justfile`, `docs/testing/*`, `scripts/*`, `app/*`). This plan does not touch `CLAUDE.md`, `.gitignore` (`/build/` is already ignored), goldens, DD numbers, `ux_guidelines_test.dart`, `ux_known_issues.dart` or `index.md`. Re-check right before the PR (Task 10).

## File structure

| File | Action | Responsibility |
|---|---|---|
| `app/test_fixtures/e2e_checkpoints.dart` | Create | Import-free manifest: `E2eCheckpoint`, `E2eCheckpoints.all`, `idPattern`, `byId` |
| `app/tool/e2e_report/tracker_index.dart` | Create | Parse tracker `index.md`: slug → Stitch screen ID |
| `app/integration_test/support/checkpoint.dart` | Create | On-device `checkpoint(tester, cp)` helper |
| `app/integration_test/e2e_poc_test.dart` | Modify | Use `checkpoint(tester, E2eCheckpoints.pocOnboarding)` |
| `app/test_driver/integration_test.dart` | Modify | Header comment only (per-platform `screens/` dir) |
| `app/tool/e2e_report/png.dart` | Create | Minimal PNG decode (8-bit grey/RGB/grey-alpha/RGBA) + RGBA encode + CRC-32 |
| `app/tool/e2e_report/pixel_diff.dart` | Create | Tolerance pixel diff + diff visualisation |
| `app/tool/e2e_report/run_layout.dart` | Create | Run/baseline discovery, `approveRun` |
| `app/tool/e2e_report/report_model.dart` | Create | `buildReport`: rows, statuses, spec/Stitch lookup |
| `app/tool/e2e_report/report_html.dart` | Create | `renderReportHtml`: self-contained HTML |
| `app/tool/e2e_report.dart` | Create | CLI `report` / `approve` (`runE2eReport`) |
| `scripts/e2e-report.dart` | Create | Thin wrapper (repo-root entry point) |
| `scripts/e2e/run.sh` | Modify | `E2E_SCREENSHOT_DIR=<run>/<platform>/screens`; report step after the suites |
| `Justfile` | Modify | `e2e-report`, `e2e-approve` recipes after `goldens` |
| `docs/testing/e2e-screenshots.md` | Create | Checkpoints, report, baseline, `--with-stitch` |
| `docs/testing/ux-review-checklist.md` | Create | Reviewer checklist |
| `docs/testing/e2e-runner.md` | Modify | Commands, steps, artifacts tree, tests |
| `docs/testing/goldens.md` | Modify | Line 8 link to the new doc |
| `scripts/README.md` | Modify | Short `e2e-report.dart` section |
| `app/test/e2e_fixtures/e2e_checkpoints_test.dart` | Create | Manifest invariants (vs the real tracker) |
| `app/test/e2e_fixtures/checkpoint_helper_test.dart` | Create | Helper rejects unregistered checkpoints |
| `app/test/tool/e2e_report_tracker_index_test.dart` | Create | Parser |
| `app/test/tool/e2e_report_png_test.dart` | Create | Codec |
| `app/test/tool/e2e_report_pixel_diff_test.dart` | Create | Diff |
| `app/test/tool/e2e_report_support.dart` | Create | Shared test helpers (not a `_test` file) |
| `app/test/tool/e2e_report_run_layout_test.dart` | Create | Discovery + approve |
| `app/test/tool/e2e_report_report_test.dart` | Create | Model + HTML |
| `app/test/tool/e2e_report_cli_test.dart` | Create | CLI end to end (temp dirs) |
| `app/test/tool/e2e_runner_script_test.dart` | Modify | Screens dir + report hook |

---

### Task 1: Checkpoint manifest + tracker index parser

**Files:**
- Create: `app/test_fixtures/e2e_checkpoints.dart`, `app/tool/e2e_report/tracker_index.dart`
- Test: `app/test/tool/e2e_report_tracker_index_test.dart`, `app/test/e2e_fixtures/e2e_checkpoints_test.dart`

**Interfaces:**
- Produces: `final class E2eCheckpoint { const E2eCheckpoint({required String id, required String screen, required String description}); }`; `abstract final class E2eCheckpoints { static final RegExp idPattern; static const E2eCheckpoint pocOnboarding; static const List<E2eCheckpoint> all; static E2eCheckpoint? byId(String id); }`
- Produces: `final class TrackerScreen { const TrackerScreen({required String slug, String? screenId}); String get specFileName; }`; `Map<String, TrackerScreen> parseTrackerIndex(String markdown)`

- [ ] **Step 1: Write the failing parser test** `app/test/tool/e2e_report_tracker_index_test.dart`

```dart
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/e2e_report/tracker_index.dart';

const _sample = '''
| # | Stitch title | Slug | Dart file | Stitch | Spec | Code | V-Spec | V-Art | Screen ID |
|---|---|---|---|---|---|---|---|---|---|
| 1 | דף הבית | `home-dashboard` | `home_screen.dart` | ✓ | ✓ | ✓ | ✓ | ✓ (art `3a2bc2f1`) | `4cbae145a6a34837ab47bdec527b10df` |

| Slug | Source | Dart file | Stitch | Spec | Code | V-Spec | V-Art | Screen ID |
|---|---|---|---|---|---|---|---|---|
| `product-details-caution` | `product-details-safe §5` | `product_details.dart` | ✓ | ✓ | ✓ | ✓ | ✓ | `cc547da888234066a41c3f6b870f9109` |
| `_dialogs` D-1 wizard-exit | `_dialogs.md#d-1` | `utils/app_dialogs.dart` | ✓ | ✓ | ✓ | ✓ | ⚠ | `e04e8b6554954cf9b29b2e956db95e38` |
| `no-id-yet` | x | y | ✗ | ✓ | ✗ | — | — | — |
| `home-dashboard` | duplicate | z | ✓ | ✓ | ✓ | ✓ | ✓ | `00000000000000000000000000000000` |

| Item | Spec ref (parent §) | Stitch | Spec | Code | V-Spec | V-Art | Screen ID |
|---|---|---|---|---|---|---|---|
| active-search-results — empty | `active-search-results.md §5.3` | ✓ | ◐ | ✓ | ✓ | ⚠ | `e504f73fec524b4ba013905f061a5768` |
''';

void main() {
  final screens = parseTrackerIndex(_sample);

  test('reads the slug and the last-column screen ID', () {
    expect(screens['home-dashboard']!.screenId, '4cbae145a6a34837ab47bdec527b10df');
  });
  test('a slug in the first column (derived table) works', () {
    expect(screens['product-details-caution']!.screenId, 'cc547da888234066a41c3f6b870f9109');
  });
  test('only cells that are exactly one backticked kebab slug count', () {
    expect(screens.keys.toSet(), {'home-dashboard', 'product-details-caution', 'no-id-yet'});
  });
  test('the first row per slug wins', () {
    expect(screens['home-dashboard']!.screenId, isNot('00000000000000000000000000000000'));
  });
  test('a row without a screen ID has a null screenId', () {
    expect(screens['no-id-yet']!.screenId, isNull);
  });
  test('specFileName is <slug>.md', () {
    expect(screens['home-dashboard']!.specFileName, 'home-dashboard.md');
  });
  test('parses the real tracker', () {
    final real = parseTrackerIndex(
      File('../docs/superpowers/specs/2026-05-19-stitch-screens/index.md').readAsStringSync(),
    );
    expect(real['onboarding-allergen-selection']!.screenId, '565153749ead4760b7cb331cf3ae28a9');
    expect(real['product-details-caution']!.screenId, 'cc547da888234066a41c3f6b870f9109');
    expect(real.keys, contains('nav-drawer-admin'));
    expect(real.keys.where((k) => k.contains('.')), isEmpty);
  });
}
```

- [ ] **Step 2: Run it; expect a compile failure (file missing)**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/tool/e2e_report_tracker_index_test.dart`
Expected: FAIL, `Error when reading 'tool/e2e_report/tracker_index.dart'`.

- [ ] **Step 3: Create `app/tool/e2e_report/tracker_index.dart`** (validated against the real `index.md` while planning; it yields the 28 §1/§2 slugs)

```dart
// Reads the spec tracker (`docs/superpowers/specs/2026-05-19-stitch-screens/
// index.md`) for the E2E UX review report (#439): screen slug → Stitch
// screen ID. `dart:` imports only.
import 'dart:convert';

/// One screen row of the tracker (§1 primary and §2 derived tables: the rows
/// whose slug has its own `<slug>.md` spec file).
final class TrackerScreen {
  const TrackerScreen({required this.slug, this.screenId});

  /// Kebab-case slug, e.g. `onboarding-allergen-selection`.
  final String slug;

  /// Canonical 32-hex Stitch screen ID, or null when the row has none.
  final String? screenId;

  /// The spec file name next to `index.md`.
  String get specFileName => '$slug.md';
}

/// A table cell that is exactly one backticked kebab-case slug.
final RegExp _slugCell = RegExp(r'^`([a-z0-9]+(?:-[a-z0-9]+)+)`$');

/// A backticked canonical Stitch screen ID.
final RegExp _screenIdPattern = RegExp(r'`([0-9a-f]{32})`');

/// Parses the tracker's markdown tables. The first row per slug wins; the
/// screen ID is the row's last backticked 32-hex ID (the Screen ID column is
/// the last column).
Map<String, TrackerScreen> parseTrackerIndex(String markdown) {
  final screens = <String, TrackerScreen>{};
  for (final line in const LineSplitter().convert(markdown)) {
    if (!line.startsWith('|')) continue;
    String? slug;
    for (final cell in line.split('|')) {
      final match = _slugCell.firstMatch(cell.trim());
      if (match != null) {
        slug = match.group(1);
        break;
      }
    }
    if (slug == null || screens.containsKey(slug)) continue;
    final ids = _screenIdPattern.allMatches(line);
    screens[slug] = TrackerScreen(
      slug: slug,
      screenId: ids.isEmpty ? null : ids.last.group(1),
    );
  }
  return screens;
}
```

- [ ] **Step 4: Run the parser test; expect PASS (7 tests)**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/tool/e2e_report_tracker_index_test.dart`

- [ ] **Step 5: Write the failing manifest test** `app/test/e2e_fixtures/e2e_checkpoints_test.dart`

```dart
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../test_fixtures/e2e_checkpoints.dart';
import '../../tool/e2e_report/tracker_index.dart';

/// `flutter test` runs from app/.
const _specDir = '../docs/superpowers/specs/2026-05-19-stitch-screens';

void main() {
  final tracker = parseTrackerIndex(File('$_specDir/index.md').readAsStringSync());

  test('idPattern accepts <CASE-ID>-<step> only', () {
    for (final ok in ['ONB-01-grid', 'SRC-103-results-list', 'POC-01-onboarding', 'AB-01-x2']) {
      expect(ok, matches(E2eCheckpoints.idPattern), reason: ok);
    }
    for (final bad in ['onb-01-grid', 'ONB-1-grid', 'ONB-01', 'ONB-01-Grid', 'ONB-01-grid_2', 'ONB-01-grid-', 'ONBOARD-01-grid']) {
      expect(bad, isNot(matches(E2eCheckpoints.idPattern)), reason: bad);
    }
  });
  test('every id follows the pattern', () {
    for (final c in E2eCheckpoints.all) {
      expect(c.id, matches(E2eCheckpoints.idPattern));
    }
  });
  test('ids are unique', () {
    final ids = E2eCheckpoints.all.map((c) => c.id).toList();
    expect(ids.toSet(), hasLength(ids.length));
  });
  test('every screen is a tracker slug with a spec file and a Stitch screen ID', () {
    for (final c in E2eCheckpoints.all) {
      final screen = tracker[c.screen];
      expect(screen, isNotNull, reason: '${c.id}: ${c.screen} not in index.md');
      expect(screen!.screenId, isNotNull, reason: c.id);
      expect(File('$_specDir/${screen.specFileName}').existsSync(), isTrue, reason: c.id);
    }
  });
  test('descriptions are non-empty one-liners', () {
    for (final c in E2eCheckpoints.all) {
      expect(c.description.trim(), isNotEmpty);
      expect(c.description, isNot(contains('\n')));
    }
  });
  test('byId returns the registered instance, or null', () {
    expect(identical(E2eCheckpoints.byId('POC-01-onboarding'), E2eCheckpoints.pocOnboarding), isTrue);
    expect(E2eCheckpoints.byId('NOP-01-missing'), isNull);
  });
  test('the PoC checkpoint shows onboarding', () {
    expect(E2eCheckpoints.pocOnboarding.id, 'POC-01-onboarding');
    expect(E2eCheckpoints.pocOnboarding.screen, 'onboarding-allergen-selection');
    expect(E2eCheckpoints.all, contains(E2eCheckpoints.pocOnboarding));
  });
  test('the manifest stays import-free (the report CLI runs without Flutter)', () {
    final src = File('test_fixtures/e2e_checkpoints.dart').readAsStringSync();
    expect(RegExp(r'^\s*(import|export|part)\s', multiLine: true).hasMatch(src), isFalse);
  });
}
```

- [ ] **Step 6: Run it; expect a compile failure**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/e2e_fixtures/e2e_checkpoints_test.dart`

- [ ] **Step 7: Create `app/test_fixtures/e2e_checkpoints.dart`** (no imports at all)

```dart
// E2E screenshot checkpoints (#439): the single source of truth for every
// named screenshot the `integration_test/` suites take with `checkpoint()`
// (integration_test/support/checkpoint.dart), and for the screen each one
// shows. The UX review report (`dart scripts/e2e-report.dart`) reads the same
// list to put each screenshot next to its spec file and Stitch screen ID.
//
// PURE DART, NO IMPORTS. The report CLI imports this file by relative path
// and runs on the plain Dart VM, without Flutter. A test pins this.
//
// Conventions:
// - `id` is `<CASE-ID>-<step>`: the suite case ID (`ONB-01`, `SRC-03`, …,
//   from the suite issues #432–#435) plus a lowercase kebab step name. It is
//   also the PNG file name, so it is unique across all suites.
// - `screen` is a slug from the spec tracker's §1/§2 tables
//   (docs/superpowers/specs/2026-05-19-stitch-screens/index.md). A test pins
//   that every slug exists there.
// - Each checkpoint is taken by exactly one test.

/// One named E2E screenshot checkpoint.
final class E2eCheckpoint {
  const E2eCheckpoint({
    required this.id,
    required this.screen,
    required this.description,
  });

  /// `<CASE-ID>-<step>`, e.g. `ONB-01-grid`. Also the PNG file name.
  final String id;

  /// Spec tracker slug of the screen shown, e.g.
  /// `onboarding-allergen-selection`.
  final String screen;

  /// What the frame shows, in one line (English; shown in the report).
  final String description;
}

/// Every registered checkpoint. Add new ones next to their suite's group.
abstract final class E2eCheckpoints {
  /// `<CASE-ID>-<step>`: 2–4 uppercase letters, a dash, 2–3 digits, a dash,
  /// then lowercase kebab-case.
  static final RegExp idPattern = RegExp(
    r'^[A-Z]{2,4}-\d{2,3}-[a-z0-9]+(?:-[a-z0-9]+)*$',
  );

  // --- integration_test/e2e_poc_test.dart (#426) ---------------------------

  /// Fresh install: onboarding step 1 with the allergen grid.
  static const pocOnboarding = E2eCheckpoint(
    id: 'POC-01-onboarding',
    screen: 'onboarding-allergen-selection',
    description: 'Fresh install lands on onboarding step 1 (allergen grid)',
  );

  static const List<E2eCheckpoint> all = [pocOnboarding];

  /// The checkpoint with [id], or null.
  static E2eCheckpoint? byId(String id) {
    for (final checkpoint in all) {
      if (checkpoint.id == id) return checkpoint;
    }
    return null;
  }
}
```

- [ ] **Step 8: Run both tests; expect PASS**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/e2e_fixtures/e2e_checkpoints_test.dart test/tool/e2e_report_tracker_index_test.dart`

- [ ] **Step 9: Commit (one command per call)**

```bash
git -C <repo> add docs/superpowers/plans/2026-12-11-issue-439-e2e-screenshot-report.md app/test_fixtures/e2e_checkpoints.dart app/tool/e2e_report/tracker_index.dart app/test/tool/e2e_report_tracker_index_test.dart app/test/e2e_fixtures/e2e_checkpoints_test.dart
git -C <repo> commit -m "feat(e2e): checkpoint manifest + spec tracker parser (#439)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 2: On-device `checkpoint()` helper + PoC migration

**Files:**
- Create: `app/integration_test/support/checkpoint.dart`
- Modify: `app/integration_test/e2e_poc_test.dart`, `app/test_driver/integration_test.dart` (comment only)
- Test: `app/test/e2e_fixtures/checkpoint_helper_test.dart`

**Interfaces:**
- Consumes: `E2eCheckpoint`, `E2eCheckpoints.byId` (Task 1).
- Produces: `Future<void> checkpoint(WidgetTester tester, E2eCheckpoint checkpoint)`; writes `<E2E_SCREENSHOT_DIR>/<checkpoint.id>.png` through the existing driver.

Note: `run.sh` and `run-lib.sh` only enumerate `app/integration_test/*_test.dart` at depth 1, so `support/` is never run as a suite. On Android the driver receives screenshots at the end of the run without `args` (see `integration_test_driver_extended.dart`), which is why screen metadata lives in the manifest, not in screenshot args.

- [ ] **Step 1: Write the failing host test** `app/test/e2e_fixtures/checkpoint_helper_test.dart`. The registration check runs before the integration binding is touched, so it is testable under `flutter test`.

```dart
import 'package:flutter_test/flutter_test.dart';

import '../../integration_test/support/checkpoint.dart';
import '../../test_fixtures/e2e_checkpoints.dart';

void main() {
  testWidgets('rejects a checkpoint that is not in E2eCheckpoints.all', (tester) async {
    await expectLater(
      checkpoint(tester, const E2eCheckpoint(id: 'ZZZ-01-unregistered', screen: 'home-dashboard', description: 'x')),
      throwsA(isA<StateError>().having((e) => e.message, 'message', contains('not registered'))),
    );
  });
  testWidgets('rejects a lookalike of a registered id with other fields', (tester) async {
    await expectLater(
      checkpoint(tester, const E2eCheckpoint(id: 'POC-01-onboarding', screen: 'home-dashboard', description: 'x')),
      throwsA(isA<StateError>()),
    );
  });
}
```

- [ ] **Step 2: Run it; expect a compile failure**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/e2e_fixtures/checkpoint_helper_test.dart`

- [ ] **Step 3: Create `app/integration_test/support/checkpoint.dart`**

```dart
// E2E screenshot checkpoints (#439): `checkpoint(tester, E2eCheckpoints.x)`
// saves the current frame as `<id>.png`.
//
// The host driver (test_driver/integration_test.dart) writes it to
// $E2E_SCREENSHOT_DIR, which scripts/e2e/run.sh sets to
// build/e2e/<ts>/<platform>/screens/. `dart scripts/e2e-report.dart report`
// then builds the UX review report from those files. Every checkpoint must be
// registered in test_fixtures/e2e_checkpoints.dart, which maps it to its
// screen. See docs/testing/e2e-screenshots.md.
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import '../../test_fixtures/e2e_checkpoints.dart';

/// Checkpoint ids already taken in this suite process.
final Set<String> _taken = {};

/// Whether this test already converted the Android surface to an image.
bool _surfaceConverted = false;

/// Takes the screenshot for [checkpoint].
///
/// Pumps one frame first. On Android, converts the Flutter surface to an
/// image once per test (the binding reverts it at tear-down). Never call
/// `pumpAndSettle` before a checkpoint on a screen with a perpetual animation
/// (SearchScanScreen's laser): pump in bounded steps instead.
///
/// Throws a [StateError] when [checkpoint] is not registered in
/// [E2eCheckpoints.all] or was already taken in this suite.
Future<void> checkpoint(WidgetTester tester, E2eCheckpoint checkpoint) async {
  if (!identical(E2eCheckpoints.byId(checkpoint.id), checkpoint)) {
    throw StateError(
      'checkpoint ${checkpoint.id} is not registered in E2eCheckpoints.all '
      '(test_fixtures/e2e_checkpoints.dart)',
    );
  }
  if (!_taken.add(checkpoint.id)) {
    throw StateError('checkpoint ${checkpoint.id} was already taken');
  }
  final binding = IntegrationTestWidgetsFlutterBinding.instance;
  if (!kIsWeb &&
      defaultTargetPlatform == TargetPlatform.android &&
      !_surfaceConverted) {
    await binding.convertFlutterSurfaceToImage();
    _surfaceConverted = true;
    addTearDown(() => _surfaceConverted = false);
  }
  await tester.pump();
  await binding.takeScreenshot(checkpoint.id);
}
```

- [ ] **Step 4: Run the helper test; expect PASS (2 tests)**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/e2e_fixtures/checkpoint_helper_test.dart`

- [ ] **Step 5: Migrate `app/integration_test/e2e_poc_test.dart`**

- Header line 1–3: replace "capturing one screenshot per platform." with "capturing the `POC-01-onboarding` checkpoint (#439) on each platform."
- Remove `import 'package:flutter/foundation.dart';` and the `_screenshotName` function with its doc comment.
- Add imports `import '../test_fixtures/e2e_checkpoints.dart';` and `import 'support/checkpoint.dart';`.
- `final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();` → `IntegrationTestWidgetsFlutterBinding.ensureInitialized();`
- Replace the block from `// Android renders to a SurfaceView;` through `await binding.takeScreenshot(_screenshotName('onboarding'));` with:

```dart
    // checkpoint() converts the Android SurfaceView to an image first.
    await checkpoint(tester, E2eCheckpoints.pocOnboarding);
```

Keep the font-wait loop above it unchanged.

- [ ] **Step 6: Update the header comment of `app/test_driver/integration_test.dart`** (code unchanged). Replace the sentence "The one-command runner (scripts/e2e/run.sh, issue #431) sets E2E_SCREENSHOT_DIR and FLUTTER_TEST_OUTPUTS_DIR per suite; the latter is where …" with:

```dart
// gitignored, so screenshots are never committed. The one-command runner
// (scripts/e2e/run.sh, issue #431) sets E2E_SCREENSHOT_DIR per platform
// (build/e2e/<ts>/<platform>/screens/, where the #439 checkpoints land; see
// docs/testing/e2e-screenshots.md) and FLUTTER_TEST_OUTPUTS_DIR per suite;
// the latter is where `flutter_driver`'s `testOutputsDirectory` puts
// `integration_response_data.json`, which is also written when a test fails.
// See docs/testing/e2e-framework-decision.md and docs/testing/e2e-runner.md.
```

(Keep line 1–6 as they are up to "relative to the app/ directory that `flutter drive` runs from. `build/` is"; the new block continues from "gitignored".)

- [ ] **Step 7: Analyze the touched device-side files; expect `No issues found!`**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter analyze integration_test test_driver test_fixtures test/e2e_fixtures`

- [ ] **Step 8: Commit**

```bash
git -C <repo> add app/integration_test/support/checkpoint.dart app/integration_test/e2e_poc_test.dart app/test_driver/integration_test.dart app/test/e2e_fixtures/checkpoint_helper_test.dart
git -C <repo> commit -m "feat(e2e): checkpoint() screenshot helper; PoC suite uses it (#439)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 3: PNG codec + pixel diff

**Files:**
- Create: `app/tool/e2e_report/png.dart`, `app/tool/e2e_report/pixel_diff.dart`
- Test: `app/test/tool/e2e_report_png_test.dart`, `app/test/tool/e2e_report_pixel_diff_test.dart`

**Interfaces:**
- Produces: `final class RgbaImage { RgbaImage(int width, int height, Uint8List pixels); RgbaImage.blank(int w, int h); final int width, height; final Uint8List pixels; }`; `RgbaImage decodePng(Uint8List bytes)` (throws `FormatException`); `Uint8List encodePng(RgbaImage image)`; `int crc32(List<int> bytes)`.
- Produces: `const int defaultChannelTolerance = 16; const double defaultMaxChangedRatio = 0.001;` `final class PixelDiff { int changedPixels; int totalPixels; bool sizeChanged; RgbaImage? image; double get changedRatio; bool exceeds(double maxChangedRatio); }`; `PixelDiff diffImages(RgbaImage baseline, RgbaImage current, {int channelTolerance = defaultChannelTolerance})`.

- [ ] **Step 1: Write the failing codec test** `app/test/tool/e2e_report_png_test.dart`. Expected values were hand-computed for each PNG filter and verified while planning.

```dart
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/e2e_report/png.dart';

/// A PNG with the given IHDR fields and raw (already filtered) scanlines.
/// CRCs are zero: the decoder does not check them.
Uint8List pngOf(int w, int h, int colorType, List<List<int>> scanlines, {int bitDepth = 8, int interlace = 0}) {
  final b = BytesBuilder()..add([137, 80, 78, 71, 13, 10, 26, 10]);
  void chunk(String type, List<int> body) {
    b
      ..add((ByteData(4)..setUint32(0, body.length)).buffer.asUint8List())
      ..add(type.codeUnits)
      ..add(body)
      ..add([0, 0, 0, 0]);
  }

  final ihdr = ByteData(13)
    ..setUint32(0, w)
    ..setUint32(4, h)
    ..setUint8(8, bitDepth)
    ..setUint8(9, colorType)
    ..setUint8(12, interlace);
  chunk('IHDR', ihdr.buffer.asUint8List());
  chunk('IDAT', zlib.encode([for (final line in scanlines) ...line]));
  chunk('IEND', const []);
  return b.takeBytes();
}

/// 2×2 RGB (10,20,30) (40,50,60) / (70,80,90) (100,110,120) as RGBA.
const _expected = [10, 20, 30, 255, 40, 50, 60, 255, 70, 80, 90, 255, 100, 110, 120, 255];

void main() {
  test('filters Sub (row 0) and Up (row 1)', () {
    final image = decodePng(pngOf(2, 2, 2, [[1, 10, 20, 30, 30, 30, 30], [2, 60, 60, 60, 60, 60, 60]]));
    expect(image.width, 2);
    expect(image.height, 2);
    expect(image.pixels, _expected);
  });
  test('filter Average', () {
    expect(decodePng(pngOf(2, 2, 2, [[0, 10, 20, 30, 40, 50, 60], [3, 65, 70, 75, 45, 45, 45]])).pixels, _expected);
  });
  test('filter Paeth', () {
    expect(decodePng(pngOf(2, 2, 2, [[0, 10, 20, 30, 40, 50, 60], [4, 60, 60, 60, 30, 30, 30]])).pixels, _expected);
  });
  test('Sub wraps modulo 256', () {
    expect(decodePng(pngOf(2, 1, 0, [[1, 200, 100]])).pixels, [200, 200, 200, 255, 44, 44, 44, 255]);
  });
  test('grey and grey+alpha expand to RGBA', () {
    expect(decodePng(pngOf(1, 1, 0, [[0, 128]])).pixels, [128, 128, 128, 255]);
    expect(decodePng(pngOf(1, 1, 4, [[0, 50, 200]])).pixels, [50, 50, 50, 200]);
  });
  test('RGBA passes through', () {
    expect(decodePng(pngOf(1, 1, 6, [[0, 1, 2, 3, 4]])).pixels, [1, 2, 3, 4]);
  });
  test('bad signature / too short throw FormatException', () {
    expect(() => decodePng(Uint8List.fromList([1, 2, 3])), throwsFormatException);
    expect(() => decodePng(Uint8List(0)), throwsFormatException);
    expect(() => decodePng(Uint8List.fromList([137, 80, 78, 71, 13, 10, 26, 11])), throwsFormatException);
  });
  test('unsupported colour type / bit depth / interlace throw FormatException', () {
    expect(() => decodePng(pngOf(1, 1, 3, [[0, 0]])), throwsFormatException); // palette
    expect(() => decodePng(pngOf(1, 1, 0, [[0, 0, 0]], bitDepth: 16)), throwsFormatException);
    expect(() => decodePng(pngOf(1, 1, 0, [[0, 0]], interlace: 1)), throwsFormatException);
  });
  test('short image data throws FormatException', () {
    expect(() => decodePng(pngOf(2, 2, 2, [[0, 1, 2, 3, 4, 5, 6]])), throwsFormatException);
  });
  test('crc32 matches the PNG IEND chunk CRC', () {
    expect(crc32('IEND'.codeUnits), 0xAE426082);
  });
  test('encodePng round-trips and ends with a valid IEND chunk', () {
    final bytes = encodePng(RgbaImage(2, 2, Uint8List.fromList(_expected)));
    expect(bytes.sublist(bytes.length - 12), [0, 0, 0, 0, 73, 69, 78, 68, 0xAE, 0x42, 0x60, 0x82]);
    expect(decodePng(bytes).pixels, _expected);
  });
  test('decodes a real Flutter-encoded PNG and round-trips it', () {
    final golden = File('test/goldens/images/home__populated__light__phone.png').readAsBytesSync();
    final image = decodePng(golden);
    expect(image.width, greaterThan(0));
    expect(image.pixels.length, image.width * image.height * 4);
    expect(decodePng(encodePng(image)).pixels, image.pixels);
  });
}
```

- [ ] **Step 2: Run it; expect a compile failure**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/tool/e2e_report_png_test.dart`

- [ ] **Step 3: Create `app/tool/e2e_report/png.dart`** (validated while planning: all cases above pass; a 390×844 golden decodes in ~10 ms)

```dart
// Minimal PNG codec for the E2E UX review report (#439).
//
// Only `dart:` imports: the report CLI runs on the plain Dart VM from the
// repo root (`dart scripts/e2e-report.dart`), without a package config.
// Decodes 8-bit, non-interlaced PNGs of colour type 0 (grey), 2 (RGB),
// 4 (grey + alpha) or 6 (RGBA), which is what Flutter's `takeScreenshot`
// and chromedriver produce, into RGBA. Encodes RGBA (for diff images).
import 'dart:io';
import 'dart:typed_data';

/// An 8-bit RGBA raster: row-major, 4 bytes per pixel.
final class RgbaImage {
  RgbaImage(this.width, this.height, this.pixels)
    : assert(pixels.length == width * height * 4);

  /// A transparent-black image of the given size.
  RgbaImage.blank(int width, int height)
    : this(width, height, Uint8List(width * height * 4));

  final int width;
  final int height;
  final Uint8List pixels;
}

const List<int> _signature = [137, 80, 78, 71, 13, 10, 26, 10];

/// Channels per pixel, by PNG colour type.
const Map<int, int> _channelsByColorType = {0: 1, 2: 3, 4: 2, 6: 4};

/// Decodes [bytes] into an [RgbaImage].
///
/// Throws a [FormatException] for anything that is not an 8-bit,
/// non-interlaced grey / RGB / grey-alpha / RGBA PNG.
RgbaImage decodePng(Uint8List bytes) {
  if (bytes.length < _signature.length) {
    throw const FormatException('not a PNG: too short');
  }
  for (var i = 0; i < _signature.length; i++) {
    if (bytes[i] != _signature[i]) {
      throw const FormatException('not a PNG: bad signature');
    }
  }
  final view = ByteData.sublistView(bytes);
  final idat = BytesBuilder(copy: false);
  int? width;
  int? height;
  int? colorType;
  var offset = _signature.length;
  var ended = false;
  while (!ended && offset + 8 <= bytes.length) {
    final length = view.getUint32(offset);
    final type = String.fromCharCodes(bytes, offset + 4, offset + 8);
    final start = offset + 8;
    if (start + length + 4 > bytes.length) {
      throw FormatException('truncated PNG chunk $type');
    }
    final body = Uint8List.sublistView(bytes, start, start + length);
    if (type == 'IHDR') {
      final header = ByteData.sublistView(body);
      width = header.getUint32(0);
      height = header.getUint32(4);
      final bitDepth = body[8];
      colorType = body[9];
      if (bitDepth != 8) {
        throw FormatException('unsupported PNG bit depth $bitDepth');
      }
      if (!_channelsByColorType.containsKey(colorType)) {
        throw FormatException('unsupported PNG colour type $colorType');
      }
      if (body[12] != 0) {
        throw const FormatException('interlaced PNGs are not supported');
      }
    } else if (type == 'IDAT') {
      idat.add(body);
    } else if (type == 'IEND') {
      ended = true;
    }
    offset = start + length + 4; // skip the CRC
  }
  if (width == null || height == null || colorType == null) {
    throw const FormatException('PNG without IHDR');
  }
  final channels = _channelsByColorType[colorType]!;
  final stride = width * channels;
  final raw = zlib.decode(idat.takeBytes());
  if (raw.length < height * (stride + 1)) {
    throw const FormatException('PNG image data too short');
  }
  final rows = _unfilter(raw, width, height, channels);
  return RgbaImage(width, height, _toRgba(rows, width * height, channels));
}

Uint8List _unfilter(List<int> raw, int width, int height, int channels) {
  final stride = width * channels;
  final out = Uint8List(height * stride);
  for (var y = 0; y < height; y++) {
    final filter = raw[y * (stride + 1)];
    if (filter > 4) {
      throw FormatException('bad PNG filter type $filter');
    }
    final src = y * (stride + 1) + 1;
    final row = y * stride;
    final up = row - stride;
    for (var x = 0; x < stride; x++) {
      final a = x >= channels ? out[row + x - channels] : 0;
      final b = y > 0 ? out[up + x] : 0;
      final c = (x >= channels && y > 0) ? out[up + x - channels] : 0;
      final predictor = switch (filter) {
        0 => 0,
        1 => a,
        2 => b,
        3 => (a + b) >> 1,
        _ => _paeth(a, b, c),
      };
      out[row + x] = (raw[src + x] + predictor) & 0xff;
    }
  }
  return out;
}

int _paeth(int a, int b, int c) {
  final p = a + b - c;
  final pa = (p - a).abs();
  final pb = (p - b).abs();
  final pc = (p - c).abs();
  if (pa <= pb && pa <= pc) return a;
  if (pb <= pc) return b;
  return c;
}

Uint8List _toRgba(Uint8List rows, int pixelCount, int channels) {
  if (channels == 4) return rows;
  final rgba = Uint8List(pixelCount * 4);
  for (var p = 0; p < pixelCount; p++) {
    final i = p * channels;
    final o = p * 4;
    switch (channels) {
      case 1:
        rgba[o] = rows[i];
        rgba[o + 1] = rows[i];
        rgba[o + 2] = rows[i];
        rgba[o + 3] = 255;
      case 2:
        rgba[o] = rows[i];
        rgba[o + 1] = rows[i];
        rgba[o + 2] = rows[i];
        rgba[o + 3] = rows[i + 1];
      default: // 3: RGB
        rgba[o] = rows[i];
        rgba[o + 1] = rows[i + 1];
        rgba[o + 2] = rows[i + 2];
        rgba[o + 3] = 255;
    }
  }
  return rgba;
}

/// Encodes [image] as an 8-bit RGBA PNG (filter 0 on every row).
Uint8List encodePng(RgbaImage image) {
  final stride = image.width * 4;
  final raw = Uint8List(image.height * (stride + 1));
  for (var y = 0; y < image.height; y++) {
    final dst = y * (stride + 1) + 1; // raw[dst - 1] stays 0 (filter None)
    raw.setRange(dst, dst + stride, image.pixels, y * stride);
  }
  final header = ByteData(13)
    ..setUint32(0, image.width)
    ..setUint32(4, image.height)
    ..setUint8(8, 8) // bit depth
    ..setUint8(9, 6); // colour type RGBA; compression, filter, interlace = 0
  final out = BytesBuilder(copy: false)..add(_signature);
  _writeChunk(out, 'IHDR', header.buffer.asUint8List());
  _writeChunk(out, 'IDAT', Uint8List.fromList(zlib.encode(raw)));
  _writeChunk(out, 'IEND', Uint8List(0));
  return out.takeBytes();
}

void _writeChunk(BytesBuilder out, String type, Uint8List body) {
  final typeBytes = Uint8List.fromList(type.codeUnits);
  final crc = _crcUpdate(_crcUpdate(0xFFFFFFFF, typeBytes), body) ^ 0xFFFFFFFF;
  out
    ..add((ByteData(4)..setUint32(0, body.length)).buffer.asUint8List())
    ..add(typeBytes)
    ..add(body)
    ..add((ByteData(4)..setUint32(0, crc)).buffer.asUint8List());
}

/// CRC-32 (ISO 3309, as used by PNG chunks) of [bytes].
int crc32(List<int> bytes) => _crcUpdate(0xFFFFFFFF, bytes) ^ 0xFFFFFFFF;

final Uint32List _crcTable = _buildCrcTable();

Uint32List _buildCrcTable() {
  final table = Uint32List(256);
  for (var n = 0; n < 256; n++) {
    var c = n;
    for (var k = 0; k < 8; k++) {
      c = (c & 1) != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1;
    }
    table[n] = c;
  }
  return table;
}

int _crcUpdate(int crc, List<int> bytes) {
  var c = crc;
  for (final byte in bytes) {
    c = _crcTable[(c ^ byte) & 0xff] ^ (c >> 8);
  }
  return c;
}
```

- [ ] **Step 4: Run the codec test; expect PASS (12 tests)**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/tool/e2e_report_png_test.dart`

- [ ] **Step 5: Write the failing diff test** `app/test/tool/e2e_report_pixel_diff_test.dart`

```dart
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/e2e_report/pixel_diff.dart';
import '../../tool/e2e_report/png.dart';

RgbaImage solid(int w, int h, List<int> rgba) =>
    RgbaImage(w, h, Uint8List.fromList([for (var i = 0; i < w * h; i++) ...rgba]));

void main() {
  test('identical images: nothing changed', () {
    final d = diffImages(solid(2, 2, [0, 0, 0, 255]), solid(2, 2, [0, 0, 0, 255]));
    expect(d.changedPixels, 0);
    expect(d.totalPixels, 4);
    expect(d.sizeChanged, isFalse);
    expect(d.changedRatio, 0);
    expect(d.exceeds(defaultMaxChangedRatio), isFalse);
  });
  test('differences within the tolerance (16) are ignored', () {
    expect(diffImages(solid(2, 2, [0, 0, 0, 255]), solid(2, 2, [16, 16, 16, 255])).changedPixels, 0);
  });
  test('one channel off by 17 changes that pixel; diff image is red there, faded grey elsewhere', () {
    final current = solid(2, 2, [0, 0, 0, 255]);
    current.pixels[0] = 17;
    final d = diffImages(solid(2, 2, [0, 0, 0, 255]), current);
    expect(d.changedPixels, 1);
    expect(d.changedRatio, 0.25);
    expect(d.exceeds(defaultMaxChangedRatio), isTrue);
    expect(d.image!.pixels.sublist(0, 4), [255, 0, 0, 255]);
    expect(d.image!.pixels.sublist(4, 8), [192, 192, 192, 255]);
  });
  test('alpha differences count', () {
    expect(diffImages(solid(1, 1, [0, 0, 0, 255]), solid(1, 1, [0, 0, 0, 0])).changedPixels, 1);
  });
  test('a custom tolerance of 0 counts every difference', () {
    expect(diffImages(solid(1, 1, [0, 0, 0, 255]), solid(1, 1, [1, 0, 0, 255]), channelTolerance: 0).changedPixels, 1);
  });
  test('different sizes: sizeChanged, no image, ratio 1, always exceeds', () {
    final d = diffImages(solid(2, 2, [0, 0, 0, 255]), solid(3, 2, [0, 0, 0, 255]));
    expect(d.sizeChanged, isTrue);
    expect(d.image, isNull);
    expect(d.changedRatio, 1.0);
    expect(d.exceeds(1.0), isTrue);
  });
}
```

- [ ] **Step 6: Run it; expect a compile failure**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/tool/e2e_report_pixel_diff_test.dart`

- [ ] **Step 7: Create `app/tool/e2e_report/pixel_diff.dart`** with the Interfaces above. Header comment: "Pixel diff between a checkpoint screenshot and its approved baseline (#439). Advisory only: goldens stay the gate. `dart:` imports only." Imports: `dart:typed_data`, `png.dart`. Algorithm (the test pins it):
  - Sizes differ → `PixelDiff(changedPixels: w*h of current, totalPixels: same, sizeChanged: true)`, no image.
  - Else for each pixel `i` (step 4): changed iff any of the 4 channels differs by more than `channelTolerance`. Changed → output `[255, 0, 0, 255]`. Unchanged → `grey = (r*77 + g*150 + b*29) >> 8` of the **current** pixel, `faded = 192 + (grey >> 2)`, output `[faded, faded, faded, 255]`.
  - `changedRatio` = `totalPixels == 0 ? 0 : changedPixels / totalPixels`; `exceeds(r)` = `sizeChanged || changedRatio > r`.

- [ ] **Step 8: Run both tests; expect PASS**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/tool/e2e_report_png_test.dart test/tool/e2e_report_pixel_diff_test.dart`

- [ ] **Step 9: Commit**

```bash
git -C <repo> add app/tool/e2e_report/png.dart app/tool/e2e_report/pixel_diff.dart app/test/tool/e2e_report_png_test.dart app/test/tool/e2e_report_pixel_diff_test.dart
git -C <repo> commit -m "feat(e2e): dependency-free PNG codec + tolerance pixel diff for the UX report (#439)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 4: Run layout + baseline approval

**Files:**
- Create: `app/tool/e2e_report/run_layout.dart`, `app/test/tool/e2e_report_support.dart`
- Test: `app/test/tool/e2e_report_run_layout_test.dart`

**Interfaces:**
- Consumes: `encodePng`, `RgbaImage` (Task 3) in the support file.
- Produces (run_layout.dart): `const List<String> e2ePlatforms = ['android', 'web'];` `final RegExp runDirName = RegExp(r'^\d{8}T\d{6}Z$');` `const String baselineMetaFile = 'baseline.json';` `String baseName(FileSystemEntity entity)`; `SplayTreeMap<String, Map<String, File>> collectScreens(Directory root)` (id → platform → file, from `<root>/<platform>/screens/*.png`; empty if missing); `Directory? latestRun(Directory artifactsRoot)`; `String? approvedRunName(Directory baseline)`; `int approveRun(Directory run, Directory baseline, {DateTime? now})`.
- Produces (support): `const String onboardingScreenId = '565153749ead4760b7cb331cf3ae28a9';` `const String trackerSample` (header + separator + the onboarding §1 row); `Directory tempDir()` (system temp, deleted via `addTearDown`); `Uint8List solidPng(int w, int h, List<int> rgba, {List<int> redPixels = const []})` (pixels at those indexes painted `[255,0,0,255]`); `File writeShot(Directory root, String platform, String id, List<int> bytes)` (creates `<root>/<platform>/screens/<id>.png`); `File writeTracker(Directory repo)` (writes `trackerSample` to `<repo>/docs/superpowers/specs/2026-05-19-stitch-screens/index.md` plus an `onboarding-allergen-selection.md` there, returns the index file).

`trackerSample`:

```dart
const String trackerSample = '''
| # | Stitch title | Slug | Dart file | Stitch | Spec | Code | V-Spec | V-Art | Screen ID |
|---|---|---|---|---|---|---|---|---|---|
| 16 | Onboarding | `onboarding-allergen-selection` | `onboarding_screen.dart` | ✓ | ✓ | ✓ | ✓ | ⚠ | `565153749ead4760b7cb331cf3ae28a9` |
''';
```

- [ ] **Step 1: Create `app/test/tool/e2e_report_support.dart`** with the Interfaces above (imports: `dart:io`, `dart:typed_data`, `package:flutter_test/flutter_test.dart` for `addTearDown`, `../../tool/e2e_report/png.dart`).

- [ ] **Step 2: Write the failing test** `app/test/tool/e2e_report_run_layout_test.dart`

```dart
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/e2e_report/run_layout.dart';
import 'e2e_report_support.dart';

void main() {
  group('collectScreens', () {
    test('maps id → platform → file, sorted, PNGs under <platform>/screens only', () {
      final run = tempDir();
      writeShot(run, 'web', 'ONB-02-b', [1]);
      writeShot(run, 'android', 'ONB-01-a', [1]);
      writeShot(run, 'web', 'ONB-01-a', [1]);
      File('${run.path}/web/screens/notes.txt').writeAsStringSync('x');
      File('${run.path}/web/e2e_poc_test/screenshots/old.png').createSync(recursive: true);
      File('${run.path}/goldens/failures/x.png').createSync(recursive: true);
      final screens = collectScreens(run);
      expect(screens.keys.toList(), ['ONB-01-a', 'ONB-02-b']);
      expect(screens['ONB-01-a']!.keys.toSet(), {'android', 'web'});
      expect(screens['ONB-02-b']!.keys.toList(), ['web']);
    });
    test('a missing root gives an empty map', () {
      expect(collectScreens(Directory('${tempDir().path}/nope')), isEmpty);
    });
  });

  group('latestRun', () {
    test('newest timestamped run with screenshots; skips goldens-only and other folders', () {
      final root = tempDir();
      writeShot(Directory('${root.path}/20261211T090000Z'), 'web', 'A-01-a', [1]);
      writeShot(Directory('${root.path}/20261211T100000Z'), 'android', 'A-01-a', [1]);
      Directory('${root.path}/20261211T110000Z/goldens').createSync(recursive: true);
      writeShot(Directory('${root.path}/scratch'), 'web', 'A-01-a', [1]);
      expect(baseName(latestRun(root)!), '20261211T100000Z');
    });
    test('null when the root is missing or has no run with screenshots', () {
      final root = tempDir();
      expect(latestRun(Directory('${root.path}/nope')), isNull);
      Directory('${root.path}/20261211T110000Z/goldens').createSync(recursive: true);
      expect(latestRun(root), isNull);
    });
  });

  group('approveRun', () {
    final now = DateTime.utc(2026, 12, 11, 12);

    test('copies every screenshot and writes baseline.json', () {
      final run = Directory('${tempDir().path}/20261211T100000Z');
      writeShot(run, 'android', 'A-01-a', [1, 2]);
      writeShot(run, 'web', 'A-01-a', [3]);
      final baseline = Directory('${tempDir().path}/baseline');
      expect(approveRun(run, baseline, now: now), 2);
      expect(File('${baseline.path}/android/screens/A-01-a.png').readAsBytesSync(), [1, 2]);
      expect(File('${baseline.path}/web/screens/A-01-a.png').readAsBytesSync(), [3]);
      final meta = jsonDecode(File('${baseline.path}/baseline.json').readAsStringSync()) as Map<String, Object?>;
      expect(meta, {'run': '20261211T100000Z', 'approvedAt': '2026-12-11T12:00:00.000Z', 'screenshots': 2});
      expect(approvedRunName(baseline), '20261211T100000Z');
    });
    test('replaces the previous baseline completely', () {
      final baseline = Directory('${tempDir().path}/baseline');
      final first = Directory('${tempDir().path}/20261211T100000Z');
      writeShot(first, 'web', 'OLD-01-gone', [1]);
      approveRun(first, baseline, now: now);
      final second = Directory('${tempDir().path}/20261211T110000Z');
      writeShot(second, 'web', 'NEW-01-here', [2]);
      approveRun(second, baseline, now: now);
      expect(File('${baseline.path}/web/screens/OLD-01-gone.png').existsSync(), isFalse);
      expect(File('${baseline.path}/web/screens/NEW-01-here.png').existsSync(), isTrue);
      expect(approvedRunName(baseline), '20261211T110000Z');
    });
    test('refuses to replace a non-empty folder that is not a baseline', () {
      final run = Directory('${tempDir().path}/20261211T100000Z');
      writeShot(run, 'web', 'A-01-a', [1]);
      final precious = tempDir();
      final file = File('${precious.path}/keep.txt')..writeAsStringSync('mine');
      expect(() => approveRun(run, precious, now: now),
          throwsA(isA<StateError>().having((e) => e.message, 'message', contains('not an E2E baseline'))));
      expect(file.readAsStringSync(), 'mine');
    });
    test('a run without screenshots throws and leaves the baseline alone', () {
      final baseline = Directory('${tempDir().path}/baseline');
      final good = Directory('${tempDir().path}/20261211T100000Z');
      writeShot(good, 'web', 'A-01-a', [1]);
      approveRun(good, baseline, now: now);
      expect(() => approveRun(tempDir(), baseline, now: now), throwsStateError);
      expect(approvedRunName(baseline), '20261211T100000Z');
    });
    test('stale staging from an interrupted approve is replaced', () {
      final parent = tempDir();
      File('${parent.path}/baseline.staging/web/screens/STALE-01-x.png').createSync(recursive: true);
      final run = Directory('${tempDir().path}/20261211T100000Z');
      writeShot(run, 'web', 'A-01-a', [1]);
      final baseline = Directory('${parent.path}/baseline');
      approveRun(run, baseline, now: now);
      expect(File('${baseline.path}/web/screens/STALE-01-x.png').existsSync(), isFalse);
      expect(Directory('${parent.path}/baseline.staging').existsSync(), isFalse);
    });
    test('a trailing slash still stages as a sibling', () {
      final parent = tempDir();
      final run = Directory('${tempDir().path}/20261211T100000Z');
      writeShot(run, 'web', 'A-01-a', [1]);
      approveRun(run, Directory('${parent.path}/baseline/'), now: now);
      expect(File('${parent.path}/baseline/web/screens/A-01-a.png').existsSync(), isTrue);
      expect(Directory('${parent.path}/baseline.staging').existsSync(), isFalse);
    });
    test('approvedRunName is null without a baseline', () {
      expect(approvedRunName(Directory('${tempDir().path}/none')), isNull);
    });
  });
}
```

- [ ] **Step 3: Run it; expect a compile failure**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/tool/e2e_report_run_layout_test.dart`

- [ ] **Step 4: Create `app/tool/e2e_report/run_layout.dart`** with the Interfaces above. Header comment documents the layout (`build/e2e/<UTC yyyymmddThhmmssZ>/<platform>/screens/<id>.png`; `<baseline>/<platform>/screens/<id>.png` + `<baseline>/baseline.json`) and "`dart:` imports only" (`dart:collection`, `dart:convert`, `dart:io`). Decisions:
  - `baseName`: `entity.path.split('/').lastWhere((s) => s.isNotEmpty)`.
  - `latestRun`: subdirectories whose `baseName` matches `runDirName` **and** whose `collectScreens` is non-empty; the greatest name wins.
  - `approvedRunName`: `jsonDecode` of `baseline.json`, field `run`; null when the file is missing.
  - `approveRun`, in this order (this is the safety-critical part):

```dart
int approveRun(Directory run, Directory baseline, {DateTime? now}) {
  final screens = collectScreens(run);
  if (screens.isEmpty) {
    throw StateError('no checkpoint screenshots in ${run.path}');
  }
  if (baseline.existsSync() &&
      baseline.listSync().isNotEmpty &&
      !File('${baseline.path}/$baselineMetaFile').existsSync()) {
    throw StateError(
      'refusing to replace ${baseline.path}: not an E2E baseline '
      '(no $baselineMetaFile)',
    );
  }
  // Without a trailing slash, so staging is a sibling, never a child.
  final basePath = baseline.absolute.path.replaceFirst(RegExp(r'/+$'), '');
  final staging = Directory('$basePath.staging');
  if (staging.existsSync()) staging.deleteSync(recursive: true);
  var copied = 0;
  for (final entry in screens.entries) {
    for (final shot in entry.value.entries) {
      final target = File('${staging.path}/${shot.key}/screens/${entry.key}.png');
      target.parent.createSync(recursive: true);
      shot.value.copySync(target.path);
      copied++;
    }
  }
  File('${staging.path}/$baselineMetaFile').writeAsStringSync(
    const JsonEncoder.withIndent('  ').convert({
      'run': baseName(run),
      'approvedAt': (now ?? DateTime.now()).toUtc().toIso8601String(),
      'screenshots': copied,
    }),
  );
  if (baseline.existsSync()) baseline.deleteSync(recursive: true);
  staging.renameSync(basePath);
  return copied;
}
```

- [ ] **Step 5: Run it; expect PASS (11 tests)**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/tool/e2e_report_run_layout_test.dart`

- [ ] **Step 6: Commit**

```bash
git -C <repo> add app/tool/e2e_report/run_layout.dart app/test/tool/e2e_report_support.dart app/test/tool/e2e_report_run_layout_test.dart
git -C <repo> commit -m "feat(e2e): run discovery + safe baseline approval for the UX report (#439)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 5: Report model + self-contained HTML

**Files:**
- Create: `app/tool/e2e_report/report_model.dart`, `app/tool/e2e_report/report_html.dart`
- Test: `app/test/tool/e2e_report_report_test.dart`

**Interfaces:**
- Consumes: Tasks 1, 3, 4 (`E2eCheckpoints.byId`, `parseTrackerIndex`, `decodePng`, `encodePng`, `diffImages`, `collectScreens`, `approvedRunName`, `baseName`, `e2ePlatforms`).
- Produces (report_model.dart):
  - `enum ShotStatus { changed, added, removed, unchanged }` (declaration order = sort order, most attention first).
  - `final class PlatformShot { const PlatformShot({required ShotStatus status, Uint8List? current, Uint8List? baseline, Uint8List? diffPng, double? changedRatio, String? note}); }`
  - `final class ReportRow { const ReportRow({required String id, required Map<String, PlatformShot> shots, E2eCheckpoint? checkpoint, TrackerScreen? tracker, String? specUri, Uint8List? stitchArt, String? stitchArtMime}); ShotStatus get status; }` — `status` = the platform status with the lowest enum index.
  - `final class ReportModel { const ReportModel({required String runName, required List<ReportRow> rows, required bool withStitch, String? baselineRunName, List<String> missingStitchIds = const []}); int count(ShotStatus status); }`
  - `final class ReportOptions { const ReportOptions({required Directory run, required Directory baseline, required File trackerIndex, Directory? stitchArtDir, int channelTolerance = defaultChannelTolerance, double maxChangedRatio = defaultMaxChangedRatio}); }`
  - `ReportModel buildReport(ReportOptions options)`
- Produces (report_html.dart): `String renderReportHtml(ReportModel model)`.

`buildReport` rules (the tests pin each one):

| Situation (per checkpoint id × platform) | `PlatformShot` |
|---|---|
| only in the run | `added`, `current`, note `no approved baseline yet` |
| only in the baseline | `removed`, `baseline`, note `in the baseline, not captured in this run` |
| either PNG undecodable (`FormatException`) | `changed`, both bytes, note `cannot diff: <message>` |
| sizes differ | `changed`, both bytes, note `size changed: <w>×<h> → <w>×<h>` (baseline → current) |
| `diff.exceeds(maxChangedRatio)` | `changed`, both bytes, `diffPng: encodePng(diff.image!)`, `changedRatio` |
| otherwise | `unchanged`, both bytes, `changedRatio`, no `diffPng` |

- Ids = union of run and baseline ids. A platform with neither file is absent from `shots`.
- `checkpoint` = `E2eCheckpoints.byId(id)`; `tracker` = `parseTrackerIndex(index)[checkpoint.screen]` (empty map when the index file is missing); `specUri` = `File('<index dir>/<specFileName>').absolute.uri.toString()` only if that file exists.
- Stitch (only when `stitchArtDir != null` and the tracker row has a `screenId`): first existing `<dir>/<screenId>.<ext>` for `png`→`image/png`, `jpg`/`jpeg`→`image/jpeg`, `webp`→`image/webp`; if none, add the ID to `missingStitchIds` (deduplicated, sorted).
- Rows sorted by `status.index`, then `id`. `runName` = `baseName(run)`, `baselineRunName` = `approvedRunName(baseline)`, `withStitch` = `stitchArtDir != null`.

HTML contract (`renderReportHtml`; all text through `HtmlEscape`, images as `data:<mime>;base64,…`, one inline `<style>`, no `<script>`, no `<link>`, no `http(s)` URL):
- Starts `<!DOCTYPE html>`, `<html lang="en">`, `<meta charset="utf-8">`, `<title>E2E UX review: <run></title>`, `<h1>E2E UX review report</h1>`.
- Summary: `Run <code><run></code> · baseline <code><name></code>` or `baseline <em>none approved yet</em>`, then `· <n> checkpoints: <c> changed, <a> new, <r> removed, <u> unchanged.`
- Advisory line containing `Advisory only (goldens are the gate)` and `<code>docs/testing/ux-review-checklist.md</code>` and the phrase `never against one screen&#39;s Stitch art`.
- If `withStitch` and missing IDs: `<p class="note">No local Stitch art for: <code>ID</code>, … (see stitch-missing.txt in the run folder).</p>`
- No rows: `<p class="missing">No checkpoint screenshots in this run.</p>`
- Per row: `<details class="row <label>" id="<id>"[ open]>` where label is `changed` / `new` / `removed` / `unchanged`, and ` open` for every status except unchanged. `<summary><span class="badge"><label></span><code><id></code> · <description></summary>`.
- Meta line `<p class="meta">…</p>`: unregistered → `not in E2eCheckpoints (test_fixtures/e2e_checkpoints.dart)`; else `Screen <code><slug></code>` · `Spec <a href="<specUri>"><slug>.md</a>` (or `no spec file`) · `Stitch screen <code><id></code>` (or `no Stitch screen ID in the tracker`).
- `<div class="cols">` with one `<div class="col"><h3>Android</h3>…` and `<h3>Web</h3>` column; a missing platform renders `<p class="missing">not captured</p>`. A shot renders figures with captions `this run` (if current), `baseline` (only if status ≠ unchanged), `diff (red = changed)` (if `diffPng`), then `<p class="meta"><x.xx>% of pixels changed</p>` when `changedRatio != null`, then `<p class="note"><note></p>`.
- With `withStitch`: a third `<h3>Stitch art</h3>` column: the art `<img alt="Stitch art" …>` or `<p class="missing">no local art</p>`.
- CSS: status colours on the row's left border (changed `#dc2626`, new `#00478d`, removed `#ca8a04`, unchanged `#16a34a`), `img{max-width:240px}`, flex columns that wrap.

- [ ] **Step 1: Write the failing test** `app/test/tool/e2e_report_report_test.dart`

```dart
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import '../../test_fixtures/e2e_checkpoints.dart';
import '../../tool/e2e_report/png.dart';
import '../../tool/e2e_report/report_html.dart';
import '../../tool/e2e_report/report_model.dart';
import '../../tool/e2e_report/run_layout.dart';
import '../../tool/e2e_report/tracker_index.dart';
import 'e2e_report_support.dart';

const _poc = 'POC-01-onboarding';
const _white = [255, 255, 255, 255];

void main() {
  late Directory run;
  late Directory baseline;
  late File index;

  setUp(() {
    final repo = tempDir();
    index = writeTracker(repo);
    run = Directory('${tempDir().path}/20261211T110000Z');
    baseline = Directory('${tempDir().path}/baseline');
  });

  ReportModel build({double maxChangedRatio = 0.001, Directory? art}) => buildReport(ReportOptions(
        run: run, baseline: baseline, trackerIndex: index, stitchArtDir: art, maxChangedRatio: maxChangedRatio));

  void approveBaseline(Map<String, List<int>> webAndAndroid) {
    final old = Directory('${tempDir().path}/20261211T100000Z');
    webAndAndroid.forEach((id, bytes) {
      writeShot(old, 'android', id, bytes);
      writeShot(old, 'web', id, bytes);
    });
    approveRun(old, baseline);
  }

  group('buildReport', () {
    test('no baseline: every shot is new', () {
      writeShot(run, 'android', _poc, solidPng(10, 10, _white));
      writeShot(run, 'web', _poc, solidPng(10, 10, _white));
      final m = build();
      expect(m.baselineRunName, isNull);
      expect(m.rows.single.status, ShotStatus.added);
      expect(m.rows.single.shots.values.map((s) => s.note), everyElement('no approved baseline yet'));
    });
    test('identical to the baseline: unchanged, ratio 0, no diff image', () {
      approveBaseline({_poc: solidPng(10, 10, _white)});
      writeShot(run, 'android', _poc, solidPng(10, 10, _white));
      writeShot(run, 'web', _poc, solidPng(10, 10, _white));
      final m = build();
      expect(m.baselineRunName, '20261211T100000Z');
      final shot = m.rows.single.shots['web']!;
      expect(shot.status, ShotStatus.unchanged);
      expect(shot.changedRatio, 0);
      expect(shot.diffPng, isNull);
    });
    test('changes above the threshold: changed, ratio, diff PNG with the red pixel', () {
      approveBaseline({_poc: solidPng(10, 10, _white)});
      writeShot(run, 'android', _poc, solidPng(10, 10, _white));
      writeShot(run, 'web', _poc, solidPng(10, 10, _white, redPixels: [0]));
      final web = build().rows.single.shots['web']!;
      expect(web.status, ShotStatus.changed);
      expect(web.changedRatio, 0.01);
      expect(decodePng(web.diffPng!).pixels.sublist(0, 4), [255, 0, 0, 255]);
    });
    test('changes at or below the threshold stay unchanged', () {
      approveBaseline({_poc: solidPng(10, 10, _white)});
      writeShot(run, 'web', _poc, solidPng(10, 10, _white, redPixels: [0]));
      expect(build(maxChangedRatio: 0.05).rows.single.shots['web']!.status, ShotStatus.unchanged);
    });
    test('size change: changed with a size note', () {
      approveBaseline({_poc: solidPng(10, 10, _white)});
      writeShot(run, 'web', _poc, solidPng(12, 10, _white));
      final web = build().rows.single.shots['web']!;
      expect(web.status, ShotStatus.changed);
      expect(web.note, 'size changed: 10×10 → 12×10');
    });
    test('undecodable PNG is changed with a cannot-diff note', () {
      approveBaseline({_poc: [1, 2, 3]});
      writeShot(run, 'web', _poc, [1, 2, 3]);
      final web = build().rows.single.shots['web']!;
      expect(web.status, ShotStatus.changed);
      expect(web.note, startsWith('cannot diff: '));
    });
    test('only in the baseline: removed', () {
      approveBaseline({_poc: solidPng(2, 2, _white)});
      Directory(run.path).createSync(recursive: true);
      final row = build().rows.single;
      expect(row.status, ShotStatus.removed);
      expect(row.shots['web']!.current, isNull);
    });
    test('platforms are diffed only against their own baseline', () {
      final old = Directory('${tempDir().path}/20261211T100000Z');
      writeShot(old, 'android', _poc, solidPng(20, 40, _white));
      writeShot(old, 'web', _poc, solidPng(10, 20, _white));
      approveRun(old, baseline);
      writeShot(run, 'android', _poc, solidPng(20, 40, _white));
      writeShot(run, 'web', _poc, solidPng(10, 20, _white));
      expect(build().rows.single.status, ShotStatus.unchanged);
    });
    test('row status is the most severe platform status', () {
      approveBaseline({_poc: solidPng(10, 10, _white)});
      writeShot(run, 'android', _poc, solidPng(10, 10, _white));
      writeShot(run, 'web', _poc, solidPng(10, 10, _white, redPixels: [0, 1]));
      expect(build().rows.single.status, ShotStatus.changed);
    });
    test('rows sort changed, new, removed, unchanged, then by id', () {
      approveBaseline({'B-01-same': solidPng(2, 2, _white), 'C-01-gone': solidPng(2, 2, _white), 'D-01-diff': solidPng(2, 2, _white)});
      writeShot(run, 'web', 'B-01-same', solidPng(2, 2, _white));
      writeShot(run, 'android', 'B-01-same', solidPng(2, 2, _white));
      writeShot(run, 'web', 'A-01-new', solidPng(2, 2, _white));
      writeShot(run, 'web', 'D-01-diff', solidPng(2, 2, _white, redPixels: [0]));
      writeShot(run, 'android', 'D-01-diff', solidPng(2, 2, _white));
      expect(build().rows.map((r) => r.id), ['D-01-diff', 'A-01-new', 'C-01-gone', 'B-01-same']);
    });
    test('registered checkpoint: manifest entry, tracker row, spec file URI', () {
      writeShot(run, 'web', _poc, solidPng(2, 2, _white));
      final row = build().rows.single;
      expect(identical(row.checkpoint, E2eCheckpoints.pocOnboarding), isTrue);
      expect(row.tracker!.screenId, onboardingScreenId);
      expect(row.specUri, startsWith('file:///'));
      expect(row.specUri, endsWith('/onboarding-allergen-selection.md'));
    });
    test('unregistered id: no checkpoint, tracker or spec', () {
      writeShot(run, 'web', 'XYZ-01-unknown', solidPng(2, 2, _white));
      final row = build().rows.single;
      expect(row.checkpoint, isNull);
      expect(row.tracker, isNull);
      expect(row.specUri, isNull);
    });
    test('Stitch art: found by screen ID, else listed as missing', () {
      writeShot(run, 'web', _poc, solidPng(2, 2, _white));
      final art = tempDir();
      expect(build(art: art).missingStitchIds, [onboardingScreenId]);
      File('${art.path}/$onboardingScreenId.jpg').writeAsBytesSync([9, 9]);
      final m = build(art: art);
      expect(m.withStitch, isTrue);
      expect(m.missingStitchIds, isEmpty);
      expect(m.rows.single.stitchArt, [9, 9]);
      expect(m.rows.single.stitchArtMime, 'image/jpeg');
    });
    test('without an art dir there is no Stitch column data', () {
      writeShot(run, 'web', _poc, solidPng(2, 2, _white));
      final m = build();
      expect(m.withStitch, isFalse);
      expect(m.rows.single.stitchArt, isNull);
    });
  });

  group('renderReportHtml', () {
    final png = Uint8List.fromList(solidPng(2, 2, _white));
    const tracker = TrackerScreen(slug: 'onboarding-allergen-selection', screenId: onboardingScreenId);
    ReportModel model({bool withStitch = false, String? baselineRun = '20261211T100000Z'}) => ReportModel(
          runName: '20261211T110000Z',
          baselineRunName: baselineRun,
          withStitch: withStitch,
          missingStitchIds: withStitch ? const ['abc'] : const [],
          rows: [
            ReportRow(
              id: _poc,
              checkpoint: E2eCheckpoints.pocOnboarding,
              tracker: tracker,
              specUri: 'file:///x/onboarding-allergen-selection.md',
              shots: {
                'web': PlatformShot(status: ShotStatus.changed, current: png, baseline: png, diffPng: png, changedRatio: 0.01),
              },
            ),
            ReportRow(
              id: 'XYZ-01-same',
              checkpoint: const E2eCheckpoint(id: 'XYZ-01-same', screen: 's', description: 'a <b> & c'),
              shots: {
                'android': PlatformShot(status: ShotStatus.unchanged, current: png, baseline: png, changedRatio: 0),
                'web': PlatformShot(status: ShotStatus.unchanged, current: png, baseline: png, changedRatio: 0),
              },
            ),
            ReportRow(id: 'ZZZ-01-orphan', shots: {'web': PlatformShot(status: ShotStatus.added, current: png, note: 'no approved baseline yet')}),
          ],
        );

    test('is one self-contained document', () {
      final html = renderReportHtml(model());
      expect(html, startsWith('<!DOCTYPE html>'));
      expect(html, contains('<meta charset="utf-8">'));
      expect(html, isNot(contains('<script')));
      expect(html, isNot(contains('<link')));
      expect(RegExp(r'''(src|href)="https?:''').hasMatch(html), isFalse);
      for (final m in RegExp(r'src="([^"]+)"').allMatches(html)) {
        expect(m.group(1), startsWith('data:image/'));
      }
    });
    test('summary counts and baseline', () {
      final html = renderReportHtml(model());
      expect(html, contains('<code>20261211T100000Z</code>'));
      expect(html, contains('3 checkpoints: 1 changed, 1 new, 0 removed, 1 unchanged.'));
      expect(renderReportHtml(model(baselineRun: null)), contains('none approved yet'));
    });
    test('points the reviewer at the checklist', () {
      final html = renderReportHtml(model());
      expect(html, contains('docs/testing/ux-review-checklist.md'));
      expect(html, contains('Advisory only (goldens are the gate)'));
    });
    test('changed rows are open, unchanged rows collapsed', () {
      final html = renderReportHtml(model());
      expect(html, contains('<details class="row changed" id="POC-01-onboarding" open>'));
      expect(html, contains('<details class="row new" id="ZZZ-01-orphan" open>'));
      expect(html, contains('<details class="row unchanged" id="XYZ-01-same">'));
    });
    test('spec link and Stitch screen ID', () {
      final html = renderReportHtml(model());
      expect(html, contains('<a href="file:///x/onboarding-allergen-selection.md">onboarding-allergen-selection.md</a>'));
      expect(html, contains('Stitch screen <code>$onboardingScreenId</code>'));
    });
    test('unregistered and missing platforms are labelled', () {
      final html = renderReportHtml(model());
      expect(html, contains('not in E2eCheckpoints'));
      expect(html, contains('not captured'));
      expect(html, contains('no approved baseline yet'));
    });
    test('changed shots show baseline + diff + ratio; unchanged shots only this run', () {
      final html = renderReportHtml(model());
      expect('figcaption>baseline<'.allMatches(html), hasLength(1));
      expect(html, contains('diff (red = changed)'));
      expect(html, contains('1.00% of pixels changed'));
    });
    test('escapes text', () {
      expect(renderReportHtml(model()), contains('a &lt;b&gt; &amp; c'));
    });
    test('Stitch column only with --with-stitch', () {
      expect(renderReportHtml(model()), isNot(contains('<h3>Stitch art</h3>')));
      final html = renderReportHtml(model(withStitch: true));
      expect(html, contains('<h3>Stitch art</h3>'));
      expect(html, contains('no local art'));
      expect(html, contains('No local Stitch art for: <code>abc</code>'));
    });
    test('an empty run says so', () {
      final html = renderReportHtml(const ReportModel(runName: 'r', rows: [], withStitch: false));
      expect(html, contains('No checkpoint screenshots in this run.'));
    });
  });
}
```

- [ ] **Step 2: Run it; expect a compile failure**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/tool/e2e_report_report_test.dart`

- [ ] **Step 3: Create `app/tool/e2e_report/report_model.dart`** per the Interfaces, the rules table and the bullet rules above. Imports: `dart:io`, `dart:typed_data`, `../../test_fixtures/e2e_checkpoints.dart`, `pixel_diff.dart`, `png.dart`, `run_layout.dart`, `tracker_index.dart`. Decode both PNGs inside one `try { … } on FormatException catch (e)` before calling `diffImages`.

- [ ] **Step 4: Create `app/tool/e2e_report/report_html.dart`** per the HTML contract. Imports: `dart:convert` (`HtmlEscape`, `base64Encode`), `dart:typed_data`, `report_model.dart`, `run_layout.dart` (for `e2ePlatforms`). Build with a `StringBuffer`; platform labels `{'android': 'Android', 'web': 'Web'}`; status labels `{changed: 'changed', added: 'new', removed: 'removed', unchanged: 'unchanged'}`.

- [ ] **Step 5: Run it; expect PASS (24 tests)**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/tool/e2e_report_report_test.dart`

- [ ] **Step 6: Commit**

```bash
git -C <repo> add app/tool/e2e_report/report_model.dart app/tool/e2e_report/report_html.dart app/test/tool/e2e_report_report_test.dart
git -C <repo> commit -m "feat(e2e): UX review report model + self-contained HTML (#439)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 6: `report` / `approve` CLI, wrapper and `just` recipes

**Files:**
- Create: `app/tool/e2e_report.dart`, `scripts/e2e-report.dart`
- Modify: `Justfile` (after the `goldens:` recipe, before `# --- Diagnostics ---`)
- Test: `app/test/tool/e2e_report_cli_test.dart`

**Interfaces:**
- Consumes: `buildReport`, `ReportOptions`, `ShotStatus`, `renderReportHtml`, `latestRun`, `approveRun`, `baseName`.
- Produces: `const String trackerIndexPath = 'docs/superpowers/specs/2026-05-19-stitch-screens/index.md';` `const String usage` (text below); `int runE2eReport(List<String> args, {required Map<String, String> environment, required Directory repoRoot, required StringSink out, required StringSink err})`; `void main(List<String> args)` (sets `exitCode` from `runE2eReport(args, environment: Platform.environment, repoRoot: Directory.current, out: stdout, err: stderr)`).
- Command line consumed by Task 7: `dart scripts/e2e-report.dart report --run <run dir>`.

`usage` (exact):

```
Usage: dart scripts/e2e-report.dart <report|approve> [options]

Commands:
  report    write <run>/report.html: one row per checkpoint with the Android
            and web screenshots, spec file + Stitch screen ID, and a pixel
            diff against the approved baseline (advisory)
  approve   promote a run's checkpoint screenshots to the approved baseline

Options:
  --run <dir>     run directory (default: the newest build/e2e/<ts>/ with
                  checkpoint screenshots)
  --with-stitch   report only: add a Stitch art column from the local art
                  cache (E2E_STITCH_ART_DIR)
  -h, --help      print this help

Environment:
  E2E_ARTIFACTS_ROOT  runs root (default: <repo>/build/e2e)
  E2E_BASELINE_DIR    approved baseline (default: $HOME/.cache/allergy-detector/e2e-baseline)
  E2E_STITCH_ART_DIR  Stitch art cache (default: $HOME/.cache/allergy-detector/stitch-art)

Exit codes: 0 ok, 1 no run / nothing to approve, 2 usage error.
Docs: docs/testing/e2e-screenshots.md
```

(In the Dart string literal, escape `$HOME` as `\$HOME`.)

Behaviour (exact messages; every error line goes to `err` prefixed `e2e-report: `):

| Input | Result |
|---|---|
| `-h` / `--help` anywhere | usage to `out`, return 0 |
| no args | `missing command` + usage, 2 |
| command not `report`/`approve` | `unknown command '<x>'` + usage, 2 |
| any other arg; `--run` without a value; `--with-stitch` on `approve` | `unknown option '<arg>'` + usage, 2 |
| no `E2E_BASELINE_DIR` and no `HOME` | `set HOME or E2E_BASELINE_DIR` + usage, 2 |
| `--with-stitch`, no `E2E_STITCH_ART_DIR`, no `HOME` | `set HOME or E2E_STITCH_ART_DIR` + usage, 2 |
| no `--run` and `latestRun(<E2E_ARTIFACTS_ROOT or repoRoot/build/e2e>)` is null | `no E2E run with checkpoint screenshots under <root>`, 1 |
| `--run` dir does not exist | `run directory not found: <dir>`, 1 |
| `approve` → `approveRun` throws `StateError` | `<message>`, 1 |
| `approve` ok | `out`: `e2e-report: approved <run name> as the baseline (<n> screenshots) in <baseline dir>`, 0 |
| `report` | writes `<run>/report.html` (even with zero rows); `out`: `e2e-report: <n> checkpoints: <c> changed, <a> new, <r> removed, <u> unchanged` then `E2E report: <run>/report.html`; 0 |
| `report --with-stitch` with missing art | also writes `<run>/stitch-missing.txt` (below) and `err`: `e2e-report: no local Stitch art for <n> screen(s); see <file>`; with no missing art, deletes a stale `stitch-missing.txt` |

Defaults: baseline `E2E_BASELINE_DIR` ?? `$HOME/.cache/allergy-detector/e2e-baseline`; Stitch art `E2E_STITCH_ART_DIR` ?? `$HOME/.cache/allergy-detector/stitch-art`; tracker `<repoRoot>/<trackerIndexPath>`.

`stitch-missing.txt` content (exact; `<dir>` = the art dir, then one ID per line):

```
# Stitch art missing from <dir>. Fetch each screen with the
# Stitch MCP (project 16588854804615693446), then re-run the report:
#   get_screen projects/16588854804615693446/screens/<id> -> screenshot.name
#   download_file <screenshot.name> -> save the image as <dir>/<id>.png
<screen id>
```

- [ ] **Step 1: Write the failing test** `app/test/tool/e2e_report_cli_test.dart`

```dart
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/e2e_report.dart';
import 'e2e_report_support.dart';

const _poc = 'POC-01-onboarding';
const _white = [255, 255, 255, 255];

class Cli {
  Cli() : root = tempDir() {
    repo = Directory('${root.path}/repo')..createSync();
    writeTracker(repo);
    home = '${root.path}/home';
  }

  final Directory root;
  late final Directory repo;
  late final String home;
  final out = StringBuffer();
  final err = StringBuffer();

  String get runs => '${repo.path}/build/e2e';

  Directory runDir(String ts) => Directory('$runs/$ts');

  int call(List<String> args, {Map<String, String>? env}) {
    out.clear();
    err.clear();
    return runE2eReport(args, environment: env ?? {'HOME': home}, repoRoot: repo, out: out, err: err);
  }
}

void main() {
  late Cli cli;
  setUp(() => cli = Cli());

  group('usage', () {
    test('--help prints usage and exits 0', () {
      expect(cli(['report', '--help']), 0);
      expect(cli.out.toString(), contains('Usage: dart scripts/e2e-report.dart <report|approve> [options]'));
    });
    test('usage errors exit 2', () {
      expect(cli([]), 2);
      expect(cli.err.toString(), contains('missing command'));
      expect(cli(['bogus']), 2);
      expect(cli.err.toString(), contains("unknown command 'bogus'"));
      expect(cli(['report', '--bogus']), 2);
      expect(cli.err.toString(), contains("unknown option '--bogus'"));
      expect(cli(['report', '--run']), 2);
      expect(cli(['approve', '--with-stitch']), 2);
    });
    test('no HOME and no E2E_BASELINE_DIR exits 2', () {
      expect(cli(['report'], env: {}), 2);
      expect(cli.err.toString(), contains('set HOME or E2E_BASELINE_DIR'));
    });
  });

  group('report', () {
    test('no run exits 1', () {
      expect(cli(['report']), 1);
      expect(cli.err.toString(), contains('no E2E run with checkpoint screenshots under ${cli.runs}'));
    });
    test('defaults to the newest run, writes report.html and prints its path', () {
      writeShot(cli.runDir('20261211T100000Z'), 'web', _poc, solidPng(4, 4, _white));
      writeShot(cli.runDir('20261211T110000Z'), 'web', _poc, solidPng(4, 4, _white));
      expect(cli(['report']), 0);
      final newest = '${cli.runs}/20261211T110000Z';
      expect(File('$newest/report.html').existsSync(), isTrue);
      expect(File('${cli.runs}/20261211T100000Z/report.html').existsSync(), isFalse);
      expect(cli.out.toString(), contains('1 checkpoints: 0 changed, 1 new, 0 removed, 0 unchanged'));
      expect(cli.out.toString(), contains('E2E report: $newest/report.html'));
    });
    test('--run uses that run, even one without screenshots', () {
      final empty = cli.runDir('20261211T120000Z')..createSync(recursive: true);
      expect(cli(['report', '--run', empty.path]), 0);
      expect(File('${empty.path}/report.html').readAsStringSync(), contains('No checkpoint screenshots in this run.'));
    });
    test('--run of a missing directory exits 1', () {
      expect(cli(['report', '--run', '${cli.root.path}/nope']), 1);
      expect(cli.err.toString(), contains('run directory not found'));
    });
    test('E2E_ARTIFACTS_ROOT overrides the runs root', () {
      final other = '${cli.root.path}/elsewhere';
      writeShot(Directory('$other/20261211T100000Z'), 'web', _poc, solidPng(4, 4, _white));
      expect(cli(['report'], env: {'HOME': cli.home, 'E2E_ARTIFACTS_ROOT': other}), 0);
      expect(File('$other/20261211T100000Z/report.html').existsSync(), isTrue);
    });
  });

  group('approve', () {
    test('nothing to approve exits 1', () {
      expect(cli(['approve']), 1);
    });
    test('approve then report: unchanged; default baseline under HOME', () {
      final run = cli.runDir('20261211T100000Z');
      writeShot(run, 'android', _poc, solidPng(4, 4, _white));
      writeShot(run, 'web', _poc, solidPng(4, 4, _white));
      expect(cli(['approve']), 0);
      expect(cli.out.toString(), contains('approved 20261211T100000Z as the baseline (2 screenshots)'));
      expect(File('${cli.home}/.cache/allergy-detector/e2e-baseline/baseline.json').existsSync(), isTrue);
      expect(cli(['report']), 0);
      expect(cli.out.toString(), contains('1 checkpoints: 0 changed, 0 new, 0 removed, 1 unchanged'));
    });
    test('E2E_BASELINE_DIR overrides the baseline; a changed pixel shows up', () {
      final env = {'HOME': cli.home, 'E2E_BASELINE_DIR': '${cli.root.path}/base'};
      writeShot(cli.runDir('20261211T100000Z'), 'web', _poc, solidPng(4, 4, _white));
      expect(cli(['approve'], env: env), 0);
      expect(File('${cli.root.path}/base/web/screens/$_poc.png').existsSync(), isTrue);
      writeShot(cli.runDir('20261211T110000Z'), 'web', _poc, solidPng(4, 4, _white, redPixels: [0]));
      expect(cli(['report'], env: env), 0);
      expect(cli.out.toString(), contains('1 checkpoints: 1 changed, 0 new, 0 removed, 0 unchanged'));
      expect(File('${cli.runs}/20261211T110000Z/report.html').readAsStringSync(), contains('<details class="row changed" id="$_poc" open>'));
    });
    test('refusing a non-baseline folder exits 1', () {
      writeShot(cli.runDir('20261211T100000Z'), 'web', _poc, solidPng(4, 4, _white));
      final precious = Directory('${cli.root.path}/precious')..createSync();
      File('${precious.path}/keep.txt').writeAsStringSync('x');
      expect(cli(['approve'], env: {'HOME': cli.home, 'E2E_BASELINE_DIR': precious.path}), 1);
      expect(cli.err.toString(), contains('not an E2E baseline'));
    });
  });

  group('--with-stitch', () {
    test('lists missing art with fetch instructions, then embeds it once cached', () {
      final env = {'HOME': cli.home, 'E2E_STITCH_ART_DIR': '${cli.root.path}/art'};
      final run = cli.runDir('20261211T100000Z');
      writeShot(run, 'web', _poc, solidPng(4, 4, _white));
      expect(cli(['report', '--with-stitch'], env: env), 0);
      final missing = File('${run.path}/stitch-missing.txt');
      expect(missing.readAsStringSync(), contains('get_screen projects/16588854804615693446/screens/<id>'));
      expect(missing.readAsStringSync(), contains('\n$onboardingScreenId\n'));
      expect(cli.err.toString(), contains('no local Stitch art for 1 screen(s)'));
      File('${cli.root.path}/art/$onboardingScreenId.png')
        ..createSync(recursive: true)
        ..writeAsBytesSync(solidPng(2, 2, _white));
      expect(cli(['report', '--with-stitch'], env: env), 0);
      expect(missing.existsSync(), isFalse);
      final html = File('${run.path}/report.html').readAsStringSync();
      expect(html, contains('<h3>Stitch art</h3>'));
      expect(html, contains('alt="Stitch art" src="data:image/png;base64,'));
    });
  });

  test('the report tool uses only dart: and relative imports (runs without a package config)', () {
    final files = [File('tool/e2e_report.dart'), ...Directory('tool/e2e_report').listSync().whereType<File>()];
    for (final f in files) {
      expect(RegExp(r'''^import\s+'package:''', multiLine: true).hasMatch(f.readAsStringSync()), isFalse, reason: f.path);
    }
    expect(File('../scripts/e2e-report.dart').readAsStringSync(), contains("import '../app/tool/e2e_report.dart'"));
  });
}
```

- [ ] **Step 2: Run it; expect a compile failure**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/tool/e2e_report_cli_test.dart`

- [ ] **Step 3: Create `app/tool/e2e_report.dart`** per the Interfaces, the usage text and the behaviour table. Header comment: purpose, `Usage (from the repo root): dart scripts/e2e-report.dart <report|approve> [options]`, "`dart:` and relative imports only: scripts/e2e-report.dart imports this file and runs on the plain Dart VM without a package config. See docs/testing/e2e-screenshots.md." Parse args with a plain index loop (`--run` consumes the next arg; `--with-stitch` only for `report`).

- [ ] **Step 4: Create `scripts/e2e-report.dart`** (mirrors `scripts/seed-e2e.dart`)

```dart
// E2E UX review report + baseline approval (#439).
//
// Usage: dart scripts/e2e-report.dart <report|approve> [--run <dir>] [--with-stitch]
//
// Run from the repo root. scripts/e2e/run.sh runs `report` after every web /
// android run. See docs/testing/e2e-screenshots.md. The logic lives in
// app/tool/e2e_report.dart; this wrapper only forwards to it.

import '../app/tool/e2e_report.dart' as report;

void main(List<String> args) => report.main(args);
```

- [ ] **Step 5: Run the CLI test; expect PASS (14 tests)**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/tool/e2e_report_cli_test.dart`

- [ ] **Step 6: Smoke-test the real wrapper from the repo root (no package config involved); expect the usage text and exit 0**

Run: `env -C <repo> $HOME/development/flutter/bin/dart scripts/e2e-report.dart --help`

- [ ] **Step 7: Add the `just` recipes** to `Justfile`, directly after the `goldens:` recipe (before `# --- Diagnostics ---`), inside the #431 runner section:

```just
# UX review report for the newest E2E run (build/e2e/<ts>/report.html).
# Flags: --run <dir>, --with-stitch. Docs: docs/testing/e2e-screenshots.md
[positional-arguments]
e2e-report *args:
    dart scripts/e2e-report.dart report "$@"

# Promote the newest E2E run's checkpoint screenshots to the approved baseline.
[positional-arguments]
e2e-approve *args:
    dart scripts/e2e-report.dart approve "$@"
```

- [ ] **Step 8: Check the recipes parse; expect `e2e-approve` and `e2e-report` in the list**

Run: `just --justfile <repo>/Justfile --list`

- [ ] **Step 9: Commit**

```bash
git -C <repo> add app/tool/e2e_report.dart scripts/e2e-report.dart Justfile app/test/tool/e2e_report_cli_test.dart
git -C <repo> commit -m "feat(e2e): e2e-report report/approve CLI + just recipes (#439)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 7: Runner integration (`scripts/e2e/run.sh`)

**Files:**
- Modify: `scripts/e2e/run.sh` (`run_suite`, and a new block after the `case "$target"` dispatch at the end)
- Modify: `app/test/tool/e2e_runner_script_test.dart`
- Modify: `docs/testing/e2e-runner.md`

**Interfaces:**
- Consumes: the Task 6 command line `dart scripts/e2e-report.dart report --run <run dir>`.
- Produces: `E2E_SCREENSHOT_DIR="$run_dir/$platform/screens"`; `<run>/report.html` and `<run>/report.log` after every web/android/all run.

- [ ] **Step 1: Update the runner test (failing first).** In `app/test/tool/e2e_runner_script_test.dart`:
  - Replace the `dart` stub in `RunnerEnv.create`:

```dart
    env.stub('${env.stubs}/dart', '''
$log
if [ "\$1" = scripts/e2e-report.dart ]; then exit "\${STUB_REPORT_EXIT:-0}"; fi
exit 0''');
```

  - In `android: artifacts land in build/e2e/<ts>/android/<suite>`, replace `expect(drive, contains('shots=$dir/android/e2e_poc_test/screenshots'));` with `expect(drive, contains('shots=$dir/android/screens'));`.
  - In the `goldens` test `runs flutter test --tags golden from app/ with a JSON report`, add `expect(e.callLines('dart scripts/e2e-report.dart'), isEmpty);`.
  - Add to `group('runs', …)` after `all: backend once, web then android`:

```dart
    test('all: one UX report after both platforms, from the repo root', () async {
      final r = await e.run(['all', poc]);
      expect(r.exitCode, 0, reason: '${r.stdout}\n${r.stderr}');
      final dir = e.runDir.path;
      expect(e.callLines('dart scripts/e2e-report.dart'), ['dart scripts/e2e-report.dart report --run $dir']);
      final calls = e.calls;
      expect(calls.indexOf('-d emulator-5584'), lessThan(calls.indexOf('dart scripts/e2e-report.dart')));
      expect(calls.indexOf('dart scripts/e2e-report.dart'), lessThan(calls.indexOf('adb -s emulator-5584 emu kill')));
      expect(File('$dir/report.log').existsSync(), isTrue);
      expect(e.callLines('flutter drive').every((l) => l.contains('shots=$dir/web/screens') || l.contains('shots=$dir/android/screens')), isTrue);
    });

    test('a failing suite still gets a report', () async {
      final r = await e.run(['web', poc], env: {'STUB_FLUTTER_EXIT': '1'});
      expect(r.exitCode, 1);
      expect(e.callLines('dart scripts/e2e-report.dart'), hasLength(1));
    });

    test('a failing report only warns', () async {
      final r = await e.run(['web', poc], env: {'STUB_REPORT_EXIT': '1'});
      expect(r.exitCode, 0, reason: '${r.stdout}\n${r.stderr}');
      expect(r.stderr, contains('e2e: WARNING: UX report generation failed'));
    });
```

- [ ] **Step 2: Run it; expect the new/changed tests to FAIL** (`shots=…/screens` missing, no report call)

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/tool/e2e_runner_script_test.dart`

- [ ] **Step 3: Edit `scripts/e2e/run.sh`.**
  - In `run_suite`, change `E2E_SCREENSHOT_DIR="$dir/screenshots"` to `E2E_SCREENSHOT_DIR="$run_dir/$platform/screens"` and add a comment line above the subshell: `# Checkpoint screenshots of every suite share <run>/<platform>/screens (#439).`
  - Between the `case "$target" in … esac` dispatch and `[ "$failed" -eq 0 ] || exit 1`, insert:

```bash
# --- UX review report (issue #439, docs/testing/e2e-screenshots.md) ------------
# Advisory: never changes the exit status (goldens are the gate).
echo "==> UX review report"
if ! (cd "$repo_root" && dart scripts/e2e-report.dart report --run "$run_dir") 2>&1 |
  tee "$run_dir/report.log"; then
  echo "e2e: WARNING: UX report generation failed — see $run_dir/report.log" >&2
fi
```

  - Header comment (line 2–6): append "Afterwards it writes the UX review report (build/e2e/<timestamp>/report.html, #439)." to the description sentence.

- [ ] **Step 4: Run the runner test; expect PASS (all, including the 3 new ones)**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/tool/e2e_runner_script_test.dart`

- [ ] **Step 5: Update `docs/testing/e2e-runner.md`** (only these spots):
  - Commands table: add rows `| \`just e2e-report\` | \`dart scripts/e2e-report.dart report\` |` and `| \`just e2e-approve\` | \`dart scripts/e2e-report.dart approve\` |` after the `just goldens` row.
  - **`web`** steps: replace `7. Teardown.` with `7. \`dart scripts/e2e-report.dart report --run <run>\` writes \`report.html\` (advisory: a failure prints a \`WARNING\` and never changes the exit code; see [e2e-screenshots.md](e2e-screenshots.md)).` and `8. Teardown.`
  - **`android`** step 7: `7. \`adb logcat -d\` into the artifacts, then the UX report (as \`web\` step 7), then teardown.`
  - **`all`** sentence: append ` One UX report covers both platforms.`
  - Artifacts tree: after the `summary.txt` line add `  report.html                                UX review report (#439, e2e-screenshots.md)` and `  report.log                                 output of the report step`; replace the line `  web/<suite>/screenshots/*.png              driver screenshots (E2E_SCREENSHOT_DIR)` with `  web/screens/<checkpoint id>.png            checkpoint screenshots of every web suite (E2E_SCREENSHOT_DIR)`.
  - Tests section: append "It also checks that checkpoint screenshots go to `<run>/<platform>/screens`, that one report runs after the suites (also after a failing suite), and that a failing report only warns."

- [ ] **Step 6: Commit**

```bash
git -C <repo> add scripts/e2e/run.sh app/test/tool/e2e_runner_script_test.dart docs/testing/e2e-runner.md
git -C <repo> commit -m "feat(e2e): runner writes checkpoints to <platform>/screens and the UX report after each run (#439)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 8: Documentation (screenshots guide + UX review checklist)

**Files:**
- Create: `docs/testing/e2e-screenshots.md`, `docs/testing/ux-review-checklist.md`
- Modify: `docs/testing/goldens.md` (line 8), `scripts/README.md` (new section at the end)

No code; the "test" is the link and home-path check in Step 5.

- [ ] **Step 1: Create `docs/testing/e2e-screenshots.md`** with exactly these sections (write the prose; facts below are the decisions):
  1. `# E2E screenshot checkpoints and UX review report (issue #439)` — part of epic #425; complements goldens (`goldens.md`): real rendering engine, fonts/DPI, system insets, browser layout. Advisory, never a gate.
  2. `## Taking a checkpoint` — register in `app/test_fixtures/e2e_checkpoints.dart` (id `<CASE-ID>-<step>`, `screen` = tracker slug from `index.md` §1/§2, one-line English `description`; add next to the suite's group, never duplicate ids), then in the suite: `import '../test_fixtures/e2e_checkpoints.dart'; import 'support/checkpoint.dart';` and `await checkpoint(tester, E2eCheckpoints.pocOnboarding);` (the PoC suite is the live example; #432–#435 add e.g. an `ONB-01-grid` constant). Rules: pump to the state first; never `pumpAndSettle` on SearchScanScreen; the helper converts the Android surface once per test; unregistered or repeated ids throw. Tests that pin the manifest: `app/test/e2e_fixtures/e2e_checkpoints_test.dart`.
  3. `## Where screenshots land` — `build/e2e/<ts>/<platform>/screens/<id>.png` (runner sets `E2E_SCREENSHOT_DIR`); Android = full device pixels (e.g. 1080×2400), web = `E2E_BROWSER_DIMENSION` (412×915). Platforms are never diffed against each other.
  4. `## The report` — `just e2e-report` / `dart scripts/e2e-report.dart report [--run <dir>] [--with-stitch]`; the runner runs it automatically. `report.html` is one self-contained file (inline CSS, `data:` images, no scripts) that opens offline. Row = checkpoint: Android | Web (| Stitch art), spec link, Stitch screen ID. Statuses table: `changed` (red, open), `new` (blue, open), `removed` (amber, open), `unchanged` (green, collapsed). Diff rules: per-channel tolerance 16/255, changed when > 0.1 % of pixels differ or the size differs, red = changed pixel on a faded current frame; undecodable PNG → `changed` with `cannot diff`. Thresholds live in `app/tool/e2e_report/pixel_diff.dart`.
  5. `## Approving a baseline` — `just e2e-approve` / `dart scripts/e2e-report.dart approve [--run <dir>]` promotes the newest run with checkpoint screenshots (goldens-only runs are skipped). **Decision: outside git**, `$HOME/.cache/allergy-detector/e2e-baseline/` (`E2E_BASELINE_DIR`), layout `<platform>/screens/<id>.png` + `baseline.json` (`run`, `approvedAt`, `screenshots`). Why not git / Git LFS: device screenshots are machine-specific (emulator image, GPU, Chrome version), change on every intentional UI change, and are advisory; LFS is not set up in this repo and would add per-PR binary churn; goldens are the committed, reproducible baseline. Consequence: each machine approves its own baseline. Safety: approve stages to a sibling `<baseline>.staging` and refuses to replace a non-empty folder without `baseline.json`.
  6. `## Stitch art column (--with-stitch)` — off by default. Stitch `download_url`s require credentials, so the CLI cannot download art itself. It reads `E2E_STITCH_ART_DIR` (default `$HOME/.cache/allergy-detector/stitch-art/`) for `<screen id>.png|jpg|jpeg|webp` and writes `<run>/stitch-missing.txt` listing missing IDs. To fill the cache, a Claude session with the Stitch MCP runs `get_screen` with `name: projects/16588854804615693446/screens/<id>`, then `download_file` with the returned `screenshot.name`, and saves the base64 `image` bytes as `<cache>/<id>.png`. Reminder: Stitch art carries stale shared chrome (DD-4, DD-8); judge chrome with the checklist.
  7. `## Environment variables` — table: `E2E_ARTIFACTS_ROOT` (`<repo>/build/e2e`), `E2E_BASELINE_DIR`, `E2E_STITCH_ART_DIR` (defaults above).
  8. `## Code and tests` — `app/tool/e2e_report.dart` + `app/tool/e2e_report/` (`dart:` imports only), wrapper `scripts/e2e-report.dart`, tests `app/test/tool/e2e_report_*_test.dart`, `app/test/e2e_fixtures/e2e_checkpoints_test.dart`, `checkpoint_helper_test.dart`; runner hook covered by `e2e_runner_script_test.dart`. All run in plain `flutter test` (CI's blocking Test step).

- [ ] **Step 2: Create `docs/testing/ux-review-checklist.md`** (exact content):

```markdown
# UX review checklist (E2E screenshot report, issue #439)

Use this when you go through `build/e2e/<ts>/report.html` (see [e2e-screenshots.md](e2e-screenshots.md)), as a human or as Claude. Start with the open rows (`changed`, `new`, `removed`); skim the collapsed `unchanged` rows once per release.

**Ground rule.** Judge shared chrome (app bar, bottom nav, drawer, wizard shell, status pills, chips, buttons) against [`_components-glossary.md`](../superpowers/specs/2026-05-19-stitch-screens/_components-glossary.md) and [`_design-decisions.md`](../superpowers/specs/2026-05-19-stitch-screens/_design-decisions.md) (DD-1..DD-19), **never** against a single screen's Stitch art. Per-screen Stitch art carries stale chrome (other bottom-nav tab sets, other brand strings, other wizard steppers). Use the Stitch art column only for screen-specific content, and the screen's spec file (linked in each row) for copy and layout.

The app is RTL-only. Never ask for an LTR variant.

## 1. RTL alignment

- [ ] Text, titles and list rows start at the **right** edge; numbers and Latin words inside Hebrew read naturally (bidi), for example the `mixedBidi` fixture "חטיף Crunchy Bites בטעם BBQ".
- [ ] The first item of grids and chip rows sits at the right (onboarding allergen grid: first card at the right edge).
- [ ] Forward chevrons point **left**, back arrows point **right** (DD-18). The wizard continue button has the RTL-forward chevron (DD-5).
- [ ] Drawers open from the right.

## 2. Truncation and overlap

- [ ] No clipped or overflowing text, no Flutter overflow stripes, no text under icons or badges.
- [ ] Long Hebrew names (`longHebrewName`, brand `longName`) wrap or ellipsize cleanly.
- [ ] Chip rows with many allergens (`everyAllergen`) wrap and do not overlap.
- [ ] Nothing overlaps on the narrow web viewport (412×915) or the Android screen.

## 3. Status colour semantics

- [ ] Safe = green, Caution = amber, Avoid = red, consistently in pills, chips, filter chips and banners (glossary `#status-pill`; DD-16 reuses that palette for `filter-chip`).
- [ ] Pill labels are exactly בטוח / זהירות / להימנע; longer context is separate text next to the pill (DD-3).
- [ ] Product details Safe/Caution use the compact pill; only Avoid uses the full-width red banner (DD-1).
- [ ] The contribution/verified success accent is teal `AppColors.success`, distinct from the "safe for you" green (DD-10).
- [ ] The verdict shown matches the fixture's declared verdict (`scripts/README.md`, Products table).

## 4. Bottom navigation

- [ ] Exactly four tabs, right to left: בית / סריקה / קהילה / מועדפים (DD-2, DD-4). Settings is not a tab; it is reached from the drawer's פרופיל row (DD-11).
- [ ] The active tab has the Material 3 pill indicator (DD-6).
- [ ] No bottom nav on pushed routes and wizard flows (product details, add-product wizard, review flow).

## 5. Brand and app-bar text

- [ ] The brand bar reads "בטוח לאכול" (DD-8), never "בטיחות מזון" or "בדיקת אלרגנים".
- [ ] App bars are one of three variants: brand, detail or wizard (DD-15). The wizard title is "הוספת מוצר חדש" with a step subtitle (DD-5).
- [ ] Drawer footers show only the version string, no tagline (DD-14).

## 6. System insets

- [ ] Android: content clears the status bar at the top and the gesture pill / navigation bar at the bottom. Last buttons and FABs are not under the bottom inset.
- [ ] Web: nothing is cut off at the viewport edges, and scrolling reaches the last element.

## 7. Dark mode

- [ ] For dark checkpoints (for example the `darkMode` persona or SET-01): no light-only surfaces, white cards or black text left over.
- [ ] Status colours stay distinguishable and readable on dark surfaces (DD-19 dark `onAvoid`, `avoidText`, `iconMuted`).
- [ ] Icons and dividers remain visible.

## 8. Contrast and touch targets (quick look)

- [ ] Muted text is readable (DD-19 AA tokens). The automated checks live in `app/test/a11y/ux_guidelines_test.dart` (#438); flag only what they cannot see on a real device.

## Recording findings

- A real divergence from the spec or a DD: open a `bug` issue, link epic #425, attach the screenshot from the report.
- An intended change: approve the run (`just e2e-approve`) so it becomes the new baseline.
- A Stitch-art-only difference in shared chrome: not a finding (see the ground rule).
```

- [ ] **Step 3: Edit `docs/testing/goldens.md` line 8:** `are **not** device screenshots; on-device screenshot capture is #439.` → `are **not** device screenshots; on-device screenshots and the UX review report are [e2e-screenshots.md](e2e-screenshots.md) (#439).`

- [ ] **Step 4: Append to `scripts/README.md`** a section (the outer `~~~` fence is only for this plan; do not copy it):

~~~markdown
## `e2e-report.dart`: UX review report + baseline approval (#439)

Builds `build/e2e/<ts>/report.html` from the checkpoint screenshots of an E2E run and diffs them against an approved baseline kept outside git. `scripts/e2e/run.sh` runs `report` after every web/android run.

```bash
just e2e-report                                 # or: dart scripts/e2e-report.dart report
dart scripts/e2e-report.dart report --run build/e2e/<ts> --with-stitch
just e2e-approve                                # promote the newest run to the baseline
```

The logic lives in `app/tool/e2e_report.dart` and `app/tool/e2e_report/` (unit-tested in `app/test/tool/e2e_report_*_test.dart`). Details: `docs/testing/e2e-screenshots.md`.
~~~

- [ ] **Step 5: Check for absolute home paths; expect no output**

Run: `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs scripts Justfile app/tool app/test app/test_fixtures app/integration_test app/test_driver`

- [ ] **Step 6: Commit**

```bash
git -C <repo> add docs/testing/e2e-screenshots.md docs/testing/ux-review-checklist.md docs/testing/goldens.md scripts/README.md
git -C <repo> commit -m "docs(e2e): screenshot checkpoints, UX report, baseline and UX review checklist (#439)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 9: Full verification + live check (best effort)

- [ ] **Step 1:** `env -C <repo>/app $HOME/development/flutter/bin/flutter pub get` — expect `Got dependencies!` (no pubspec change).
- [ ] **Step 2:** `env -C <repo>/app $HOME/development/flutter/bin/flutter analyze lib test` — expect `No issues found!`
- [ ] **Step 3:** `env -C <repo>/app $HOME/development/flutter/bin/flutter analyze` — expect `No issues found!` (covers `tool/`, `integration_test/`, `test_fixtures/`, `test_driver/`; CI runs this).
- [ ] **Step 4:** `env -C <repo>/app $HOME/development/flutter/bin/flutter test --exclude-tags golden` — expect `All tests passed!`
- [ ] **Step 5:** `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/tool test/e2e_fixtures` — expect `All tests passed!`
- [ ] **Step 6:** `env -C <repo>/app $HOME/development/flutter/bin/flutter test --tags golden` — expect `All tests passed!` (no golden changed; this issue touches no screen). If goldens fail on this host for reasons unrelated to this change, record it and do not regenerate anything.

**Live check (no Supabase needed: `e2e_poc_test.dart` fakes the backend in-process).** Record every result for the PR body. If a tool is missing or a step fails for environment reasons, write it down as "not run: <reason>" and continue to Task 10; the stub-based tests are the gate.

- [ ] **Step 7: Web.** Check port 4499 is free: `ss -ltn 'sport = :4499'` (expect only the header line). Start chromedriver with `run_in_background: true`: `$HOME/.cache/chrome-for-testing/158.0.8127.107/chromedriver-linux64/chromedriver --port=4499`. Then:

`env -C <repo>/app E2E_SCREENSHOT_DIR=<scratch>/e2e-439/runs/20261211T120000Z/web/screens $HOME/development/flutter/bin/flutter drive --driver=test_driver/integration_test.dart --target=integration_test/e2e_poc_test.dart -d web-server --browser-name=chrome --chrome-binary=$HOME/.cache/chrome-for-testing/158.0.8127.107/chrome-linux64/chrome --headless --browser-dimension=412x915 --driver-port=4499`

Expect `All tests passed.` and `E2E screenshot written: …/web/screens/POC-01-onboarding.png`. Stop the chromedriver background task you started (TaskStop / kill its PID only).

- [ ] **Step 8: Android, own emulator only.** Never use or kill an emulator you did not start (`adb devices` may show others). Boot a read-only instance with `run_in_background: true`: `$HOME/Android/Sdk/emulator/emulator -avd pixel -port 5586 -read-only -no-window -no-audio -no-boot-anim -no-snapshot-save -gpu swiftshader_indirect`. Wait: `adb -s emulator-5586 wait-for-device`, then repeat `adb -s emulator-5586 shell getprop sys.boot_completed` (one call at a time, or a Monitor until-loop) until it prints `1`. Then:

`env -C <repo>/app E2E_SCREENSHOT_DIR=<scratch>/e2e-439/runs/20261211T120000Z/android/screens $HOME/development/flutter/bin/flutter drive --driver=test_driver/integration_test.dart --target=integration_test/e2e_poc_test.dart -d emulator-5586`

Expect `All tests passed.` and the Android `POC-01-onboarding.png`. Then `adb -s emulator-5586 emu kill`.

- [ ] **Step 9: Report, approve, report again** (scratch baseline; never your real cache):
  - `env -C <repo> E2E_BASELINE_DIR=<scratch>/e2e-439/baseline $HOME/development/flutter/bin/dart scripts/e2e-report.dart report --run <scratch>/e2e-439/runs/20261211T120000Z` → expect `1 checkpoints: 0 changed, 1 new, 0 removed, 0 unchanged`.
  - `env -C <repo> E2E_BASELINE_DIR=<scratch>/e2e-439/baseline $HOME/development/flutter/bin/dart scripts/e2e-report.dart approve --run <scratch>/e2e-439/runs/20261211T120000Z` → `approved 20261211T120000Z …`.
  - Repeat the `report` command → expect `0 changed, 0 new, 0 removed, 1 unchanged`.
  - `grep -c "data:image/png;base64" <scratch>/e2e-439/runs/20261211T120000Z/report.html` → expect ≥ 2 (both platforms), and look at both PNGs with the Read tool: Hebrew onboarding, RTL, no tofu.
- [ ] **Step 10: Clean up:** `rm -rf <scratch>/e2e-439`.

---

### Task 10: Tracker, drift check, PR, issue (A6–A9)

- [ ] **Step 1 (A6): Spec tracker.** No screen rows are affected: this issue adds test tooling and docs only and changes no screen's code, spec conformance or art conformance. Do **not** edit `docs/superpowers/specs/2026-05-19-stitch-screens/index.md`. State "no screen rows affected" in the PR body.

- [ ] **Step 2 (A7): Drift check, one command per call.**
  - `git -C <repo> fetch origin`
  - `git -C <repo> log origin/master..HEAD --oneline` → expect exactly the 8 commits from Tasks 1–8 (all `(#439)`). Any commit not made for this issue → **STOP**: report `STOPPED foreign commits on branch` and do not push.
  - Re-check hotspot overlap: `gh pr list --repo Maortz/allergy-detector --state open --json number --jq '.[].number'`, then `gh pr diff <n> --repo Maortz/allergy-detector --name-only` for each new number; note any overlap with `Justfile`, `docs/testing/*`, `scripts/e2e/run.sh`, `app/test/tool/e2e_runner_script_test.dart` in the PR body.
  - `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs scripts Justfile app/tool app/test app/test_fixtures app/integration_test app/test_driver` → expect no output.

- [ ] **Step 3 (A8): Push and open the PR.**
  - `git -C <repo> push -u origin agent/issue-439-e2e-screenshot-report`
  - Write the body to `<scratch>/pr-439.md` (Write tool), then `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-439-e2e-screenshot-report --title "[visual] E2E screenshot checkpoints + UX review report (#439)" --body-file <scratch>/pr-439.md`.
  - Body sections: `Closes #439`; **Summary** (checkpoint manifest + helper, report CLI with pixel diff, baseline outside git, runner hook, checklist); **Decisions** (typed `checkpoint(tester, E2eCheckpoints.x)`; baseline in `$HOME/.cache/allergy-detector/e2e-baseline` + why not git/LFS; dependency-free PNG codec; `--with-stitch` reads a local art cache because Stitch download URLs need credentials, with `stitch-missing.txt` instructions); **Spec tracker**: no screen rows affected; **Verification**: results of Task 9 Steps 1–6 (exact pass lines and test counts) and of the live check Steps 7–9, with anything "not run: <reason>"; **Not done / follow-ups**: a full runner run (`scripts/e2e/run.sh all`) was not executed because it resets the shared Supabase stack and only the PoC suite has a checkpoint until #432–#435 land; **Overlaps** with open PRs (none at planning time); last line exactly `🤖 Generated with [Claude Code](https://claude.com/claude-code)`.

- [ ] **Step 4 (A9): Comment and release the claim.**
  - `gh issue comment 439 --repo Maortz/allergy-detector --body "Implementation PR: <PR URL>. Checkpoints land in build/e2e/<ts>/<platform>/screens/, the runner writes report.html after each run, the baseline lives outside git (\$HOME/.cache/allergy-detector/e2e-baseline). --with-stitch reads a local Stitch art cache because Stitch download URLs need credentials; see docs/testing/e2e-screenshots.md."`
  - `gh issue edit 439 --repo Maortz/allergy-detector --remove-label agent-in-progress`
  - Never merge.
