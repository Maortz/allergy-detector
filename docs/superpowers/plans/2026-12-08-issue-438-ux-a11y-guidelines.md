# Issue #438 — Automated UX/a11y guideline checks per screen — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A reusable test helper that runs tap-target, label, contrast, text-scale, narrow-width and RTL checks on a pumped screen, applied to every implemented screen in the spec tracker (light + dark). Trivial violations are fixed inline. Every other violation is filed as a `bug` issue and recorded as a per-screen `skip:` naming that issue.

**Architecture:** `app/test/helpers/ux_guidelines.dart` pumps a screen the way production does: production themes, the production locale config (extracted to `lib/core/app_locale.dart` so the harness cannot drift from `main.dart`), and `E2EAppServices`, which freezes the Scan laser, disables the camera and fixes the clock. It then evaluates Flutter's built-in `AccessibilityGuideline`s and custom layout and RTL checks, and returns violations as data (`uxViolations`). `uxGuidelineTests(UxScreen)` turns each screen × theme × check into one `testWidgets`. `app/test/a11y/` holds the per-screen catalogue, fixtures, known-issue skips, harness self-tests, and a directory-level `flutter_test_config.dart` that also loads `MaterialIcons`, so the contrast check samples real glyphs.

**Tech Stack:** Flutter 3.47.7 / Dart 3.13 (pinned in CI), `flutter_test` (`meetsGuideline` family: `androidTapTargetGuideline`, `labeledTapTargetGuideline`, `textContrastGuideline`), no new dependencies.

**Spec:** GitHub issue #438 (`gh issue view 438 --repo Maortz/allergy-detector`), part of epic #425. The screen list comes from `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` (every row with Code ✓ in §1, §2, §3 and §5; the §4 state variants are left to the golden rollout #437).

**Branch:** `agent/issue-438-ux-a11y-guidelines` already exists, based on `master` at `b8b8806`. Start at Task 1.

## Global Constraints

- **ONE shell command per Bash tool call.** No `&&`, `;`, `||`, and no second command after a heredoc. A single simple filtering pipe is OK. Use absolute paths: `git -C /home/maortz/code/allergy-detector …` and `env -C /home/maortz/code/allergy-detector/app flutter …`. The working directory resets between calls.
- Never merge PRs. Never force-push. Never commit `.claude/jobs/` (expected to stay untracked).
- Never use `pumpAndSettle` in `app/test/widgets/screens/search_scan_screen_test.dart`. The new suite lives elsewhere and only settles under `E2EAppServices` (`freezeAnimations == true` stops the laser `repeat`). That is the only reason `pumpAndSettle` is safe in the harness.
- **Do NOT run `dart format` on any existing `lib/` file.** The repo is not format-clean, and formatting reflows hundreds of unrelated lines. You may run `dart format` on the NEW files only (`app/test/a11y/`, `app/test/helpers/ux_guidelines.dart`, `app/lib/core/app_locale.dart`). Apply `lib/` edits with the Edit tool exactly as given.
- All new UI strings are Hebrew. No hard-coded colors or font sizes in `lib/` (CLAUDE.md). Test fixtures may use literal colors.
- Never weaken a matcher globally (issue AC). Known violations are skipped **per screen, per check (and per theme where only one theme fails)**, with the tracking issue URL in the test name.
- iOS CI is a blocking check. Do not touch `.github/workflows/`. The new tests run in the existing `flutter test` step: about 814 tests, about 30 s, deterministic on Linux with pinned Flutter and bundled fonts.
- Do not touch `app/dart_test.yaml`, `.github/workflows/ci.yml` or `CLAUDE.md`. Sibling PR #451 (goldens, unmerged) owns them.
- Keep the user's personal info (emails etc.) out of anything posted to GitHub.
- Commit footer (every commit): `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`. The PR body ends with `🤖 Generated with [Claude Code](https://claude.com/claude-code)`.
- Bug-issue body files go under `/home/maortz/code/allergy-detector/.claude/jobs/issue-438/`, which is untracked and never committed. Create them with the Write tool, not a heredoc.

## Review Focus

1. **Stale skips.** A `UxSkip` hides a check permanently, even after its bug is fixed. Mitigation: `UxKnownIssues`' doc tells fixers to delete the skips, and each skipped test's name carries the issue URL (Task 3). A reviewer should check that every skip in the catalogue matches a failure recorded in Task 3 Step 2. No speculative skips.
2. **Overflow masking.** A screen that overflows at 390 dp (e.g. `admin-trusted-brands`) must not fail or mask the semantics, contrast and RTL checks. `_pumpIgnoringOverflow` drops only `overflowed` reports and forwards every other error. The overflow itself must still be caught by the layout checks. Pinned by the harness self-test "a wrapping column passes every layout check" plus the layout-flagging tests (Task 2).
3. **Dialogs and sheets are routes too.** The issue's "every pushed route resolves RTL" must cover overlays, not just `home`. The route recorder sees routes pushed by `arrange`. Pinned by "production locale makes routes and dialogs RTL" and "flags a route forced to LTR" (Task 2).
4. **Rendered vs. code-level chevron direction.** `Icons.chevron_left` has `matchTextDirection: true`, so in RTL it renders pointing **right**. The check must assert the rendered direction, not the `IconData` name. Pinned by "flags chevron_left, which RTL mirrors to point right" (Task 2). This is why `chevron_left` usages are skipped under a filed bug rather than passed.
5. **Network images and camera in tests.** An `Image.network` or a real `MobileScanner` would report errors or hang. Fixtures have no `imageUrl`s, `E2EAppServices.cameraEnabled == false`, and the Supabase-backed services are faked (Task 3). An `active-search-results`, `search-scan` or `product-details-*` failure that mentions HTTP or camera means a fixture regressed.

---

## File Structure

| File | Responsibility |
|---|---|
| `app/lib/core/app_locale.dart` (create) | Single source of the app's locale / supported locales / localization delegates (what makes every route RTL). |
| `app/lib/main.dart` (modify) | Uses `AppLocale` instead of inline locale config. |
| `app/test/helpers/ux_guidelines.dart` (create) | The reusable helper: `UxTheme`, `UxCheck`, `UxSkip`, `UxScreen`, `UxArrange`, `uxHostKey`, `pumpUxScreen`, `uxViolations`, `uxGuidelineTests`. |
| `app/test/a11y/flutter_test_config.dart` (create) | Bootstrap for `test/a11y/`: bundled fonts (#429) + FontManifest families (MaterialIcons). |
| `app/test/a11y/ux_guidelines_harness_test.dart` (create) | Self-tests: each check flags a broken widget and passes a correct one. |
| `app/test/a11y/ux_fixtures.dart` (create) | Deterministic data + offline `ProductService` / `BrandService` fakes. |
| `app/test/a11y/ux_known_issues.dart` (create) | Bug-issue URLs + reusable `UxSkip` constants. |
| `app/test/a11y/ux_guidelines_test.dart` (create) | The catalogue: one `UxScreen` per implemented tracker screen (50 entries). |
| 11 `lib/` screen/widget files (modify) | Inline label / tap-target fixes (Task 4). |

---

### Task 1: Extract the production locale config (`AppLocale`)

**Files:**
- Create: `app/lib/core/app_locale.dart`
- Modify: `app/lib/main.dart` (imports at top; `MaterialApp` locale block around lines 90-96)

**Interfaces:**
- Produces: `abstract final class AppLocale { static const Locale locale; static const List<Locale> supportedLocales; static const List<LocalizationsDelegate<Object>> localizationsDelegates; }`. The Task 2 harness consumes it.

This is a pure refactor with no behavior change. Its regression net is the existing suite plus Task 2's `rtlDirection` self-test, which only passes because `AppLocale` yields RTL.

- [ ] **Step 1: Create `app/lib/core/app_locale.dart`**

```dart
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

/// The app's locale configuration (Hebrew only).
///
/// The Hebrew locale is what makes every route RTL: `MaterialApp` installs
/// `Directionality` from [GlobalWidgetsLocalizations] above its `Navigator`,
/// so dialogs, sheets and pushed routes inherit RTL too. Shared by
/// `MyApp` and the UX-guideline test harness (issue #438) so the tests
/// exercise the production configuration.
abstract final class AppLocale {
  static const Locale locale = Locale('he');

  static const List<Locale> supportedLocales = <Locale>[locale];

  static const List<LocalizationsDelegate<Object>> localizationsDelegates =
      <LocalizationsDelegate<Object>>[
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ];
}
```

- [ ] **Step 2: Edit `app/lib/main.dart`** (Edit tool, three replacements)

1. Delete the line `import 'package:flutter_localizations/flutter_localizations.dart';`. It is unused afterwards.
2. Replace `import 'core/app_services_scope.dart';` with:
```dart
import 'core/app_locale.dart';
import 'core/app_services_scope.dart';
```
3. Replace
```dart
          locale: const Locale('he'),
          supportedLocales: const [Locale('he')],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
```
with
```dart
          locale: AppLocale.locale,
          supportedLocales: AppLocale.supportedLocales,
          localizationsDelegates: AppLocale.localizationsDelegates,
```

- [ ] **Step 3: Analyze**

Run: `env -C /home/maortz/code/allergy-detector/app flutter analyze lib test`
Expected: `No issues found!`

- [ ] **Step 4: Commit** (one command each)

`git -C /home/maortz/code/allergy-detector add app/lib/core/app_locale.dart app/lib/main.dart`

`git -C /home/maortz/code/allergy-detector commit -m "refactor(app): extract AppLocale for reuse by UX-guideline tests (#438)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

---

### Task 2: UX-guideline helper + self-tests (TDD)

**Files:**
- Create: `app/test/a11y/flutter_test_config.dart`
- Create: `app/test/a11y/ux_guidelines_harness_test.dart` (test first)
- Create: `app/test/helpers/ux_guidelines.dart`

**Interfaces:**
- Consumes: `AppLocale` (Task 1); `E2EAppServices({ManualClock? clock})` (`lib/e2e/e2e_app_services.dart`); `ManualClock(DateTime)`; `AppServicesScope(services:, child:)`; `buildAppTheme()` / `buildDarkAppTheme()`; `loadBundledFonts()` (`test/helpers/bundled_fonts.dart`).
- Produces (used by Task 3):
  - `enum UxTheme { light, dark }` (field `ThemeMode mode`)
  - `enum UxCheck { tapTargets, labels, contrast, textScale130, textScale200, narrow320, rtlDirection, rtlChevrons }` (field `String description`)
  - `class UxSkip { const UxSkip(UxCheck check, String issueUrl, {UxTheme? theme}); bool appliesTo(UxCheck, UxTheme); }`
  - `typedef UxArrange = Future<void> Function(WidgetTester tester);`
  - `class UxScreen { const UxScreen(String name, Widget Function() build, {UxArrange? arrange, Future<void> Function()? setUp, List<UxSkip> skips = const []}); }`
  - `const Key uxHostKey`, `final DateTime uxNow`, `const Size uxPhoneSize`
  - `Future<UxRouteRecorder> pumpUxScreen(WidgetTester, UxScreen, {required UxTheme theme, Size size = uxPhoneSize, double textScale = 1.0})`
  - `Future<List<String>> uxViolations(WidgetTester, UxScreen, UxCheck, UxTheme)` (empty list = pass, never throws on a violation)
  - `void uxGuidelineTests(UxScreen screen)`

**Decisions this task fixes (do not change):**

| Check | Viewport | How |
|---|---|---|
| `tapTargets` | 390×844, DPR 1 | `androidTapTargetGuideline.evaluate` |
| `labels` | 390×844 | `labeledTapTargetGuideline.evaluate` (label **or** tooltip passes) |
| `contrast` | 390×844 | `textContrastGuideline.evaluate` |
| `textScale130` | 360×800, `TextScaler.linear(1.3)` | collect all `FlutterError`s during pump |
| `textScale200` | 360×800, `TextScaler.linear(2.0)` | same |
| `narrow320` | 320×800, 1.0 | same |
| `rtlDirection` | 390×844 | every recorded route's `subtreeContext` and every `Scaffold` resolves `TextDirection.rtl`; at least one route |
| `rtlChevrons` | 390×844 | rendered direction (base glyph, flipped when `matchTextDirection` && RTL): forward glyphs must point left, `arrow_back*` must point right |

The semantics and RTL checks pump with overflow reports dropped (`_pumpIgnoringOverflow`). Overflow is owned by the three layout checks. Every check runs in both themes, so 16 tests per screen.

- [ ] **Step 1: Create `app/test/a11y/flutter_test_config.dart`**

```dart
import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';

import '../helpers/bundled_fonts.dart';

/// UX-guideline bootstrap (issue #438). Replaces `test/flutter_test_config.dart`
/// for files under `test/a11y/` (flutter test uses the nearest config only):
/// loads the bundled text fonts (#429) plus every font family in the test
/// bundle's FontManifest.json, notably `MaterialIcons`, so the contrast
/// guideline samples real glyphs instead of placeholder boxes.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  await loadBundledFonts();
  await _loadManifestFonts();
  await testMain();
}

Future<void> _loadManifestFonts() async {
  final manifest =
      jsonDecode(await rootBundle.loadString('FontManifest.json'))
          as List<dynamic>;
  for (final entry in manifest.cast<Map<String, dynamic>>()) {
    final loader = FontLoader(entry['family'] as String);
    for (final font
        in (entry['fonts'] as List<dynamic>).cast<Map<String, dynamic>>()) {
      loader.addFont(rootBundle.load(font['asset'] as String));
    }
    await loader.load();
  }
}
```

- [ ] **Step 2: Write the failing self-tests `app/test/a11y/ux_guidelines_harness_test.dart`**

```dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/ux_guidelines.dart';

/// Self-tests for `test/helpers/ux_guidelines.dart` (issue #438): each check
/// must flag a deliberately broken widget and pass a correct one, so a green
/// per-screen run means something.
void main() {
  Future<List<String>> run(
    WidgetTester tester,
    UxCheck check,
    Widget Function() build, {
    UxArrange? arrange,
  }) => uxViolations(
    tester,
    UxScreen('fixture', build, arrange: arrange),
    check,
    UxTheme.light,
  );

  Widget page(Widget child) => Scaffold(body: Center(child: child));

  group('tapTargets', () {
    testWidgets('flags a 24x24 tappable', (tester) async {
      final violations = await run(
        tester,
        UxCheck.tapTargets,
        () => page(
          Semantics(
            label: 'קטן',
            button: true,
            child: GestureDetector(
              onTap: () {},
              child: const SizedBox.square(dimension: 24),
            ),
          ),
        ),
      );
      expect(violations, isNotEmpty);
    });

    testWidgets('passes a default IconButton', (tester) async {
      final violations = await run(
        tester,
        UxCheck.tapTargets,
        () => page(
          IconButton(
            tooltip: 'סגור',
            onPressed: () {},
            icon: const Icon(Icons.close),
          ),
        ),
      );
      expect(violations, isEmpty);
    });
  });

  group('labels', () {
    testWidgets('flags an IconButton without tooltip', (tester) async {
      final violations = await run(
        tester,
        UxCheck.labels,
        () => page(IconButton(onPressed: () {}, icon: const Icon(Icons.close))),
      );
      expect(violations, isNotEmpty);
    });

    testWidgets('passes an IconButton with a tooltip', (tester) async {
      final violations = await run(
        tester,
        UxCheck.labels,
        () => page(
          IconButton(
            tooltip: 'סגור',
            onPressed: () {},
            icon: const Icon(Icons.close),
          ),
        ),
      );
      expect(violations, isEmpty);
    });
  });

  group('contrast', () {
    testWidgets('flags light-grey text on white', (tester) async {
      final violations = await run(
        tester,
        UxCheck.contrast,
        () => const ColoredBox(
          color: Colors.white,
          child: Center(
            child: Text(
              'טקסט חלש',
              style: TextStyle(fontSize: 14, color: Color(0xFFDDDDDD)),
            ),
          ),
        ),
      );
      expect(violations, isNotEmpty);
    });

    testWidgets('passes black text on white', (tester) async {
      final violations = await run(
        tester,
        UxCheck.contrast,
        () => const ColoredBox(
          color: Colors.white,
          child: Center(
            child: Text(
              'טקסט ברור',
              style: TextStyle(fontSize: 14, color: Colors.black),
            ),
          ),
        ),
      );
      expect(violations, isEmpty);
    });
  });

  group('layout', () {
    // 300 dp of fixed content + a short label: fits 360 dp at 1.3x, but not
    // 360 dp at 2.0x nor 320 dp at 1.0x.
    Widget fixedRow(double fixed) => page(
      Row(
        children: [
          SizedBox(width: fixed),
          const Text('תווית'),
        ],
      ),
    );

    testWidgets('textScale200 flags a row that only fits at 1.0x', (
      tester,
    ) async {
      final violations = await run(
        tester,
        UxCheck.textScale200,
        () => fixedRow(300),
      );
      expect(violations, isNotEmpty);
      expect(violations.first, contains('overflowed'));
    });

    testWidgets('narrow320 flags the same row; textScale130 passes it', (
      tester,
    ) async {
      expect(
        await run(tester, UxCheck.narrow320, () => fixedRow(300)),
        isNotEmpty,
      );
      expect(
        await run(tester, UxCheck.textScale130, () => fixedRow(300)),
        isEmpty,
      );
    });

    testWidgets('a wrapping column passes every layout check', (tester) async {
      Widget build() => page(
        const Padding(
          padding: EdgeInsets.all(16),
          child: Text(
            'טקסט ארוך שעובר לשורה הבאה כשאין מספיק מקום, '
            'בכל גודל גופן ובכל רוחב מסך',
          ),
        ),
      );
      for (final check in [
        UxCheck.textScale130,
        UxCheck.textScale200,
        UxCheck.narrow320,
      ]) {
        expect(await run(tester, check, build), isEmpty, reason: '$check');
      }
    });
  });

  group('rtlDirection', () {
    testWidgets('production locale makes routes and dialogs RTL', (
      tester,
    ) async {
      final violations = await run(
        tester,
        UxCheck.rtlDirection,
        () => const Scaffold(body: SizedBox.expand()),
        arrange: (tester) async {
          showDialog<void>(
            context: tester.element(find.byKey(uxHostKey)),
            builder: (_) => const AlertDialog(content: Text('דיאלוג')),
          );
        },
      );
      expect(violations, isEmpty);
    });

    testWidgets('flags a route forced to LTR', (tester) async {
      final violations = await run(
        tester,
        UxCheck.rtlDirection,
        () => const Scaffold(body: SizedBox.expand()),
        arrange: (tester) async {
          Navigator.of(tester.element(find.byKey(uxHostKey))).push(
            MaterialPageRoute<void>(
              builder: (_) => const Directionality(
                textDirection: TextDirection.ltr,
                child: Scaffold(body: SizedBox.expand()),
              ),
            ),
          );
        },
      );
      expect(violations, isNotEmpty);
    });
  });

  group('rtlChevrons', () {
    testWidgets('flags chevron_left, which RTL mirrors to point right', (
      tester,
    ) async {
      final violations = await run(
        tester,
        UxCheck.rtlChevrons,
        () => page(const Icon(Icons.chevron_left)),
      );
      expect(violations, ['forward icon U+E15E renders pointing right']);
    });

    testWidgets('passes chevron_right (renders left) and arrow_back', (
      tester,
    ) async {
      final violations = await run(
        tester,
        UxCheck.rtlChevrons,
        () => page(
          const Row(
            mainAxisSize: MainAxisSize.min,
            children: [Icon(Icons.chevron_right), Icon(Icons.arrow_back)],
          ),
        ),
      );
      expect(violations, isEmpty);
    });
  });

  group('UxSkip', () {
    test('applies to both themes unless one is given', () {
      const both = UxSkip(UxCheck.contrast, 'url');
      const darkOnly = UxSkip(UxCheck.contrast, 'url', theme: UxTheme.dark);

      expect(both.appliesTo(UxCheck.contrast, UxTheme.light), isTrue);
      expect(both.appliesTo(UxCheck.contrast, UxTheme.dark), isTrue);
      expect(both.appliesTo(UxCheck.labels, UxTheme.light), isFalse);
      expect(darkOnly.appliesTo(UxCheck.contrast, UxTheme.light), isFalse);
      expect(darkOnly.appliesTo(UxCheck.contrast, UxTheme.dark), isTrue);
    });
  });
}
```

- [ ] **Step 3: Run it and confirm it fails**

Run: `env -C /home/maortz/code/allergy-detector/app flutter test test/a11y/ux_guidelines_harness_test.dart`
Expected: compilation failure (`ux_guidelines.dart` not found / `uxViolations` undefined).

- [ ] **Step 4: Create `app/test/helpers/ux_guidelines.dart`** (verified in prototyping; use verbatim)

```dart
import 'package:app/core/app_locale.dart';
import 'package:app/core/app_services_scope.dart';
import 'package:app/e2e/e2e_app_services.dart';
import 'package:app/e2e/manual_clock.dart';
import 'package:app/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// Automated UX / accessibility guideline checks, one `testWidgets` per
// screen x theme x check (issue #438). Usage: see
// `test/a11y/ux_guidelines_test.dart`. A known violation is recorded with a
// [UxSkip] naming its tracking bug issue; the matchers are never weakened.

/// Theme axis: every check runs once per theme.
enum UxTheme {
  light(ThemeMode.light),
  dark(ThemeMode.dark);

  const UxTheme(this.mode);

  final ThemeMode mode;
}

/// One automated guideline.
enum UxCheck {
  /// Android minimum tap target (48x48 dp), via [androidTapTargetGuideline].
  tapTargets('tap targets are at least 48x48 dp'),

  /// Every tappable semantics node has a label or tooltip.
  labels('tappable widgets have a semantic label'),

  /// WCAG AA text contrast, via [textContrastGuideline].
  contrast('text contrast meets WCAG AA'),

  /// No layout overflow at 1.3x text on a 360 dp wide phone.
  textScale130('no overflow at 1.3x text scale, 360 dp wide'),

  /// No layout overflow at 2.0x text on a 360 dp wide phone.
  textScale200('no overflow at 2.0x text scale, 360 dp wide'),

  /// No layout overflow on a 320 dp wide phone.
  narrow320('no overflow at 320 dp wide'),

  /// Every pushed route and every Scaffold resolves RTL.
  rtlDirection('every route and Scaffold resolves RTL'),

  /// Forward chevrons render pointing left and back arrows pointing right.
  rtlChevrons('forward chevrons point left, back arrows point right');

  const UxCheck(this.description);

  final String description;
}

/// A known, tracked violation: skips [check] (for [theme] only, or both
/// themes when null). [issueUrl] must be the GitHub `bug` issue tracking it.
@immutable
class UxSkip {
  const UxSkip(this.check, this.issueUrl, {this.theme});

  final UxCheck check;
  final String issueUrl;
  final UxTheme? theme;

  bool appliesTo(UxCheck c, UxTheme t) =>
      c == check && (theme == null || theme == t);
}

/// Prepares a pumped screen before the checks run (opens a dialog, advances a
/// wizard...). Runs after the first settle; the harness settles again after.
typedef UxArrange = Future<void> Function(WidgetTester tester);

/// One screen (or one screen state) under test.
@immutable
class UxScreen {
  const UxScreen(
    this.name,
    this.build, {
    this.arrange,
    this.setUp,
    this.skips = const <UxSkip>[],
  });

  /// Stable id; matches the spec-tracker slug where one exists.
  final String name;

  /// Builds the screen. Called once per pump, so no state leaks across tests.
  final Widget Function() build;

  final UxArrange? arrange;

  /// Per-test setup (SharedPreferences / PackageInfo mocks).
  final Future<void> Function()? setUp;

  final List<UxSkip> skips;
}

/// Key on the subtree hosting [UxScreen.build]. [UxArrange] callbacks use
/// `tester.element(find.byKey(uxHostKey))` as the context for `showDialog`.
const Key uxHostKey = ValueKey<String>('ux-host');

/// The fixed "now" every check renders at (greeting, relative times, tips).
final DateTime uxNow = DateTime.utc(2026, 1, 15, 9);

/// Phone viewport for the semantics / RTL checks (390x844 dp, DPR 1).
const Size uxPhoneSize = Size(390, 844);

/// Tracks the routes on the navigator stack for [UxCheck.rtlDirection].
class UxRouteRecorder extends NavigatorObserver {
  final List<Route<dynamic>> routes = <Route<dynamic>>[];

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      routes.add(route);

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      routes.remove(route);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      routes.remove(route);

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    routes.remove(oldRoute);
    if (newRoute != null) routes.add(newRoute);
  }
}

/// Pumps [screen] the way production does: production light/dark themes, the
/// production locale config ([AppLocale], which is what makes every route
/// RTL) and hermetic [E2EAppServices] (no camera, frozen Scan laser, fixed
/// clock).
///
/// `pumpAndSettle` is safe here ONLY because
/// [E2EAppServices.freezeAnimations] stops the `SearchScanScreen` laser.
Future<UxRouteRecorder> pumpUxScreen(
  WidgetTester tester,
  UxScreen screen, {
  required UxTheme theme,
  Size size = uxPhoneSize,
  double textScale = 1.0,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  final recorder = UxRouteRecorder();
  await tester.pumpWidget(
    AppServicesScope(
      services: E2EAppServices(clock: ManualClock(uxNow)),
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        locale: AppLocale.locale,
        supportedLocales: AppLocale.supportedLocales,
        localizationsDelegates: AppLocale.localizationsDelegates,
        navigatorObservers: <NavigatorObserver>[recorder],
        theme: buildAppTheme(),
        darkTheme: buildDarkAppTheme(),
        themeMode: theme.mode,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: KeyedSubtree(key: uxHostKey, child: screen.build()),
      ),
    ),
  );
  await tester.pumpAndSettle();
  final arrange = screen.arrange;
  if (arrange != null) {
    await arrange(tester);
    await tester.pumpAndSettle();
  }
  return recorder;
}

/// Runs [check] for [screen] in [theme] and returns every violation found
/// (empty = pass). Never throws on a violation, so it is unit-testable.
Future<List<String>> uxViolations(
  WidgetTester tester,
  UxScreen screen,
  UxCheck check,
  UxTheme theme,
) async {
  switch (check) {
    case UxCheck.tapTargets:
      return _guidelineViolations(
        tester,
        screen,
        theme,
        androidTapTargetGuideline,
      );
    case UxCheck.labels:
      return _guidelineViolations(
        tester,
        screen,
        theme,
        labeledTapTargetGuideline,
      );
    case UxCheck.contrast:
      return _guidelineViolations(tester, screen, theme, textContrastGuideline);
    case UxCheck.textScale130:
      return _layoutErrors(
        tester,
        screen,
        theme,
        size: const Size(360, 800),
        textScale: 1.3,
      );
    case UxCheck.textScale200:
      return _layoutErrors(
        tester,
        screen,
        theme,
        size: const Size(360, 800),
        textScale: 2.0,
      );
    case UxCheck.narrow320:
      return _layoutErrors(
        tester,
        screen,
        theme,
        size: const Size(320, 800),
        textScale: 1.0,
      );
    case UxCheck.rtlDirection:
      final recorder = await _pumpIgnoringOverflow(tester, screen, theme);
      return _rtlDirectionViolations(recorder);
    case UxCheck.rtlChevrons:
      await _pumpIgnoringOverflow(tester, screen, theme);
      return _chevronViolations();
  }
}

/// Declares one `testWidgets` per theme x [UxCheck] for [screen]. A check
/// covered by [UxScreen.skips] is reported as skipped, with its issue URL in
/// the test name, instead of run.
void uxGuidelineTests(UxScreen screen) {
  group('UX guidelines: ${screen.name}', () {
    final screenSetUp = screen.setUp;
    if (screenSetUp != null) setUp(screenSetUp);

    for (final theme in UxTheme.values) {
      for (final check in UxCheck.values) {
        final skip = screen.skips
            .where((s) => s.appliesTo(check, theme))
            .firstOrNull;
        final name = '[${theme.name}] ${check.description}';
        testWidgets(
          skip == null ? name : '$name (known issue: ${skip.issueUrl})',
          (tester) async {
            final violations = await uxViolations(tester, screen, check, theme);
            expect(
              violations,
              isEmpty,
              reason: '${screen.name} [${theme.name}] ${check.description}',
            );
          },
          skip: skip != null,
        );
      }
    }
  });
}

// ---------------------------------------------------------------------------
// Check implementations
// ---------------------------------------------------------------------------

Future<List<String>> _guidelineViolations(
  WidgetTester tester,
  UxScreen screen,
  UxTheme theme,
  AccessibilityGuideline guideline,
) async {
  final semantics = tester.ensureSemantics();
  try {
    await _pumpIgnoringOverflow(tester, screen, theme);
    final evaluation = await guideline.evaluate(tester);
    return evaluation.passed ? const <String>[] : <String>[evaluation.reason!];
  } finally {
    semantics.dispose();
  }
}

/// Pumps at [size] / [textScale] and returns every error Flutter reported
/// while building and laying out (RenderFlex overflow, etc.).
Future<List<String>> _layoutErrors(
  WidgetTester tester,
  UxScreen screen,
  UxTheme theme, {
  required Size size,
  required double textScale,
}) async {
  final errors = <String>[];
  final original = FlutterError.onError;
  FlutterError.onError = (details) => errors.add(_describe(details));
  try {
    await pumpUxScreen(
      tester,
      screen,
      theme: theme,
      size: size,
      textScale: textScale,
    );
  } finally {
    FlutterError.onError = original;
  }
  return errors;
}

/// Overflow is owned by the three layout checks; the other checks must not
/// fail on it (nor be masked by it), so overflow reports are dropped here and
/// every other error still reaches the test binding.
Future<UxRouteRecorder> _pumpIgnoringOverflow(
  WidgetTester tester,
  UxScreen screen,
  UxTheme theme,
) async {
  final original = FlutterError.onError;
  FlutterError.onError = (details) {
    if (!_isOverflow(details)) original?.call(details);
  };
  try {
    return await pumpUxScreen(tester, screen, theme: theme);
  } finally {
    FlutterError.onError = original;
  }
}

bool _isOverflow(FlutterErrorDetails details) =>
    details.exceptionAsString().contains('overflowed');

/// First line of the error plus the app source location that caused it,
/// e.g. `A RenderFlex overflowed by 62 pixels on the right. at
/// lib/screens/home_screen.dart:212`.
String _describe(FlutterErrorDetails details) {
  final summary = details.exceptionAsString().split('\n').first;
  final source = _appSource.firstMatch(details.toString())?.group(0);
  return source == null ? summary : '$summary at $source';
}

final RegExp _appSource = RegExp(r'lib/[\w/]+\.dart:\d+');

List<String> _rtlDirectionViolations(UxRouteRecorder recorder) {
  final violations = <String>[];
  if (recorder.routes.isEmpty) violations.add('no route was pushed');
  for (final route in recorder.routes) {
    final context = route is ModalRoute ? route.subtreeContext : null;
    if (context != null && Directionality.of(context) != TextDirection.rtl) {
      violations.add('route ${route.settings.name ?? route} resolves LTR');
    }
  }
  for (final element in find.byType(Scaffold).evaluate()) {
    if (Directionality.of(element) != TextDirection.rtl) {
      violations.add('Scaffold ${element.widget.key ?? ''} resolves LTR');
    }
  }
  return violations;
}

enum _Points { left, right }

/// Directional glyphs, keyed to the way their un-mirrored glyph points.
/// Chevrons and `arrow_forward*` are forward affordances.
final Map<IconData, _Points> _forwardGlyphs = <IconData, _Points>{
  Icons.chevron_left: _Points.left,
  Icons.chevron_right: _Points.right,
  Icons.navigate_before: _Points.left,
  Icons.navigate_next: _Points.right,
  Icons.keyboard_arrow_left: _Points.left,
  Icons.keyboard_arrow_right: _Points.right,
  Icons.arrow_forward: _Points.right,
  Icons.arrow_forward_ios: _Points.right,
};

/// `arrow_back*` are back affordances.
final Map<IconData, _Points> _backGlyphs = <IconData, _Points>{
  Icons.arrow_back: _Points.left,
  Icons.arrow_back_ios: _Points.left,
  Icons.arrow_back_ios_new: _Points.left,
};

/// [Icon] mirrors a `matchTextDirection` glyph in RTL, so what the user sees
/// is the glyph's base direction flipped.
_Points _renderedDirection(Element element, _Points base) {
  final icon = element.widget as Icon;
  final direction = icon.textDirection ?? Directionality.of(element);
  final mirrored =
      icon.icon!.matchTextDirection && direction == TextDirection.rtl;
  if (!mirrored) return base;
  return base == _Points.left ? _Points.right : _Points.left;
}

/// RTL convention (design decision "chevron_left = RTL forward", i.e. the
/// glyph the user SEES points left): forward points left, back points right.
List<String> _chevronViolations() {
  final violations = <String>[];
  for (final element in find.byType(Icon).evaluate()) {
    final data = (element.widget as Icon).icon;
    if (data == null) continue;
    final forward = _forwardGlyphs[data];
    final back = _backGlyphs[data];
    if (forward != null &&
        _renderedDirection(element, forward) != _Points.left) {
      violations.add('forward icon U+${_hex(data)} renders pointing right');
    } else if (back != null &&
        _renderedDirection(element, back) != _Points.right) {
      violations.add('back icon U+${_hex(data)} renders pointing left');
    }
  }
  return violations;
}

String _hex(IconData data) =>
    data.codePoint.toRadixString(16).toUpperCase().padLeft(4, '0');
```

- [ ] **Step 5: Run the self-tests and confirm they pass**

Run: `env -C /home/maortz/code/allergy-detector/app flutter test test/a11y/ux_guidelines_harness_test.dart`
Expected: `+14: All tests passed!`

- [ ] **Step 6: Analyze**

Run: `env -C /home/maortz/code/allergy-detector/app flutter analyze lib test`
Expected: `No issues found!`

- [ ] **Step 7: Commit** (one command each)

`git -C /home/maortz/code/allergy-detector add app/test/a11y/flutter_test_config.dart app/test/a11y/ux_guidelines_harness_test.dart app/test/helpers/ux_guidelines.dart`

`git -C /home/maortz/code/allergy-detector commit -m "test(a11y): reusable UX/a11y guideline helper + self-tests (#438)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

---

### Task 3: Per-screen catalogue (fixtures, known-issue skips) — RED

**Files:**
- Create: `app/test/a11y/ux_fixtures.dart`
- Create: `app/test/a11y/ux_known_issues.dart` (issue URLs are tokens until Task 5)
- Create: `app/test/a11y/ux_guidelines_test.dart`

**Interfaces:**
- Consumes: everything Task 2 produces; `AddProductWizardState.goToStepForTest(int)` (existing `@visibleForTesting` in `lib/screens/add_product_screen.dart`); `AdminBrandsScreen.testable(brandService:)`; `TestFixtures.sampleAllergens`.
- Produces: `UxFixtures`, `UxFakeProductService`, `UxFakeBrandService`, `UxKnownIssues` (4 URL constants) and `UxSkip` constants `uxChevrons`, `uxContrast`, `uxContrastLight`, `uxContrastDark`, `uxTextScale130`, `uxTextScale200`, `uxNarrow320`.

The skips below were measured on this branch (Flutter 3.47.7, Linux) and each matches a real failure. They are the non-trivial violations: design tokens, layout, or a design-decision conflict. The 26 tap-target/label failures are **not** skipped. Task 4 fixes them inline. So this task ends RED with exactly those 26 failures.

- [ ] **Step 1: Create the three files**

`app/test/a11y/ux_fixtures.dart`:

```dart
import 'dart:convert';

import 'package:app/models/allergen.dart';
import 'package:app/models/brand.dart';
import 'package:app/models/pending_review.dart';
import 'package:app/models/product.dart';
import 'package:app/models/review_queue_item.dart';
import 'package:app/models/user_profile.dart';
import 'package:app/services/brand_service.dart';
import 'package:app/services/product_service.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../helpers/test_fixtures.dart';

/// Deterministic, network-free data for the UX-guideline suite (issue #438).
/// No network images: an `Image.network` failure would be reported as a
/// Flutter error and pollute the layout checks.
abstract final class UxFixtures {
  static const UserProfile profile = UserProfile(
    selectedAllergenIds: {'1', '2'},
    hasCompletedOnboarding: true,
  );

  static const UserProfile newUser = UserProfile();

  static const List<Allergen> allergens = TestFixtures.sampleAllergens;

  static const List<String> brandNames = <String>['תנובה', 'שטראוס'];

  static final Product safeProduct = Product(
    id: 'p-safe',
    nameHe: 'משקה סויה',
    brandNameHe: 'אלפרו',
    allergens: const [],
  );

  static final Product cautionProduct = Product(
    id: 'p-caution',
    nameHe: 'שוקולד מריר',
    brandNameHe: 'פרלינה',
    allergens: [
      ProductAllergen(
        allergenId: '2',
        allergenNameHe: 'חלב',
        severity: 'may_contain',
      ),
    ],
  );

  static final Product avoidProduct = Product(
    id: 'p-avoid',
    nameHe: 'עוגיות חמאה',
    brandNameHe: 'מאפיית השף',
    barcode: '7290000000001',
    allergens: [
      ProductAllergen(
        allergenId: '1',
        allergenNameHe: 'גלוטן',
        severity: 'contains',
      ),
    ],
  );

  static final PendingReview pendingReview = PendingReview(
    id: 'r1',
    productId: 'p1',
    productName: 'חטיף אנרגיה',
    brandName: 'נייצ׳ר',
    categoryLabel: 'חטיפים',
    allergenReports: [
      AllergenReport(
        allergen: allergens[0],
        status: AllergenReportStatus.contains,
      ),
      AllergenReport(
        allergen: allergens[1],
        status: AllergenReportStatus.mayContain,
      ),
    ],
    contributorNote: 'כתוב על האריזה',
  );

  static const ReviewQueueItem queueItem = ReviewQueueItem(
    id: 'q1',
    name: 'חטיף אנרגיה',
    categoryLabel: 'חטיפים',
    description: 'נא לאמת את רשימת האלרגנים',
    imageUrl: '',
    alertLabel: 'מכיל בוטנים',
  );

  /// Empty SharedPreferences store (scan history, favorites, caches).
  static Future<void> emptyPrefs() async =>
      SharedPreferences.setMockInitialValues(<String, Object>{});

  /// One saved favorite, for the favorites list variant.
  static Future<void> oneFavorite() async =>
      SharedPreferences.setMockInitialValues(<String, Object>{
        'favorite_products': jsonEncode([
          {
            'product_id': 'p-safe',
            'name_he': 'משקה סויה',
            'brand_name_he': 'אלפרו',
            'image_url': null,
            'added_at': '2026-01-14T10:00:00.000Z',
          },
        ]),
      });

  static Future<void> packageInfo() async => PackageInfo.setMockInitialValues(
    appName: 'app',
    packageName: 'com.example.app',
    version: '1.0.0',
    buildNumber: '1',
    buildSignature: '',
  );
}

SupabaseClient _offlineClient() => SupabaseClient(
  'http://localhost',
  'anon-key',
  authOptions: const AuthClientOptions(autoRefreshToken: false),
);

/// [ProductService] that never touches the network.
class UxFakeProductService extends ProductService {
  UxFakeProductService() : super(_offlineClient());

  @override
  Future<List<Product>> searchProducts(
    String query, {
    int page = 0,
    int limit = 20,
  }) async => const [];

  @override
  Future<Product?> searchProduct(String barcode) async => null;
}

/// [BrandService] with two fixed brands (one verified).
class UxFakeBrandService extends BrandService {
  UxFakeBrandService() : super(_offlineClient());

  @override
  Future<List<Brand>> fetchBrands() async => const [
    Brand(id: 'b1', name: 'תנובה', isVerified: true),
    Brand(id: 'b2', name: 'שטראוס'),
  ];

  @override
  Future<void> updateVerification(String brandId, bool isVerified) async {}
}
```

`app/test/a11y/ux_known_issues.dart`. `ISSUE_CHEVRONS`, `ISSUE_CONTRAST`, `ISSUE_TEXT_SCALE` and `ISSUE_NARROW` are substitution tokens that Task 5 replaces with the real issue numbers:

```dart
import '../helpers/ux_guidelines.dart';

/// Tracking `bug` issues for known UX-guideline violations (issue #438,
/// epic #425). Each is non-trivial to fix (design-token, layout or
/// design-decision change), so the affected checks are skipped per screen
/// in `ux_guidelines_test.dart` until the issue is fixed. When fixing one,
/// delete its `UxSkip`s and the suite enforces the guideline from then on.
abstract final class UxKnownIssues {
  /// `Icons.chevron_left` auto-mirrors in RTL, so "forward" chevrons render
  /// pointing right (= back in RTL).
  static const String forwardChevrons =
      'https://github.com/Maortz/allergy-detector/issues/ISSUE_CHEVRONS';

  /// Text below WCAG AA contrast (4.5:1 normal, 3:1 large).
  static const String textContrast =
      'https://github.com/Maortz/allergy-detector/issues/ISSUE_CONTRAST';

  /// RenderFlex overflow at 1.3x / 2.0x text scale on a 360 dp phone.
  static const String largeTextOverflow =
      'https://github.com/Maortz/allergy-detector/issues/ISSUE_TEXT_SCALE';

  /// RenderFlex overflow on a 320 dp wide phone.
  static const String narrowOverflow =
      'https://github.com/Maortz/allergy-detector/issues/ISSUE_NARROW';
}

const UxSkip uxChevrons = UxSkip(
  UxCheck.rtlChevrons,
  UxKnownIssues.forwardChevrons,
);

const UxSkip uxContrast = UxSkip(UxCheck.contrast, UxKnownIssues.textContrast);

const UxSkip uxContrastLight = UxSkip(
  UxCheck.contrast,
  UxKnownIssues.textContrast,
  theme: UxTheme.light,
);

const UxSkip uxContrastDark = UxSkip(
  UxCheck.contrast,
  UxKnownIssues.textContrast,
  theme: UxTheme.dark,
);

const UxSkip uxTextScale130 = UxSkip(
  UxCheck.textScale130,
  UxKnownIssues.largeTextOverflow,
);

const UxSkip uxTextScale200 = UxSkip(
  UxCheck.textScale200,
  UxKnownIssues.largeTextOverflow,
);

const UxSkip uxNarrow320 = UxSkip(
  UxCheck.narrow320,
  UxKnownIssues.narrowOverflow,
);
```

`app/test/a11y/ux_guidelines_test.dart` (50 `UxScreen` entries):

```dart
import 'package:app/models/allergen.dart';
import 'package:app/screens/about_screen.dart';
import 'package:app/screens/active_discussion_screen.dart';
import 'package:app/screens/add_product_screen.dart';
import 'package:app/screens/add_product_success_screen.dart';
import 'package:app/screens/admin_brands_screen.dart';
import 'package:app/screens/admin_destination_screen.dart';
import 'package:app/screens/admin_navigation_drawer.dart';
import 'package:app/screens/ai_feedback_screen.dart';
import 'package:app/screens/allergen_management_screen.dart';
import 'package:app/screens/app_preferences_screen.dart';
import 'package:app/screens/community_review_screen.dart';
import 'package:app/screens/community_screen.dart';
import 'package:app/screens/contact_screen.dart';
import 'package:app/screens/contribution_history_screen.dart';
import 'package:app/screens/drawer_user_screen.dart';
import 'package:app/screens/favorites_screen.dart';
import 'package:app/screens/feedback_screen.dart';
import 'package:app/screens/feedback_success_screen.dart';
import 'package:app/screens/help_center_screen.dart';
import 'package:app/screens/help_tips_screen.dart';
import 'package:app/screens/home_screen.dart';
import 'package:app/screens/my_reviews_screen.dart';
import 'package:app/screens/onboarding_screen.dart';
import 'package:app/screens/onboarding_step_2_screen.dart';
import 'package:app/screens/product_details.dart';
import 'package:app/screens/review_all_clear_screen.dart';
import 'package:app/screens/review_next_screen.dart';
import 'package:app/screens/saved_products_screen.dart';
import 'package:app/screens/scan_history_screen.dart';
import 'package:app/screens/scan_instructions_screen.dart';
import 'package:app/screens/search_scan_screen.dart';
import 'package:app/screens/search_screen.dart';
import 'package:app/screens/settings_screen.dart';
import 'package:app/screens/weekly_tip_screen.dart';
import 'package:app/utils/app_dialogs.dart';
import 'package:app/utils/photo_source_picker.dart';
import 'package:app/widgets/admin_brand_form_sheet.dart';
import 'package:app/widgets/profile_edit_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/ux_guidelines.dart';
import 'ux_fixtures.dart';
import 'ux_known_issues.dart';

/// Issue #438: UX/a11y guideline checks for every implemented screen in
/// `docs/superpowers/specs/2026-05-19-stitch-screens/index.md`.
///
/// Out of scope here: per-screen state variants (loading / error / empty),
/// which the golden rollout (#437) covers.
void main() {
  for (final screen in _screens) {
    uxGuidelineTests(screen);
  }
}

BuildContext _host(WidgetTester tester) =>
    tester.element(find.byKey(uxHostKey));

/// Opens an overlay (dialog / sheet) from the host. Its future only completes
/// when the overlay closes, so it must not be awaited.
UxArrange _open(void Function(BuildContext context) show) => (tester) async {
  show(_host(tester));
};

UxArrange _wizardStep(int step) => (tester) async {
  tester
      .state<AddProductWizardState>(find.byType(AddProductWizard))
      .goToStepForTest(step);
};

Widget _overlayHost() => const Scaffold(body: SizedBox.expand());

Widget _wizard() => AddProductWizard(
  allergens: UxFixtures.allergens,
  brands: UxFixtures.brandNames,
  productService: UxFakeProductService(),
);

final List<UxScreen> _screens = <UxScreen>[
  // ---- §1 Primary screens ------------------------------------------------
  UxScreen(
    'home-dashboard',
    () => Scaffold(
      body: HomeScreen(
        userProfile: UxFixtures.profile,
        allergens: UxFixtures.allergens,
        onProfileUpdated: (_) {},
        onScanTap: () {},
        currentNavIndex: 0,
        onNavIndexChanged: (_) {},
        recentActivity: const [
          RecentActivity(
            name: 'חלב 3%',
            brand: 'תנובה',
            time: 'לפני שעתיים',
            status: AllergenStatus.safe,
          ),
        ],
      ),
    ),
    skips: const [uxContrastLight, uxTextScale200],
  ),
  UxScreen(
    'search-scan',
    () => Scaffold(
      body: SearchScanScreen(
        userProfile: UxFixtures.profile,
        allergens: UxFixtures.allergens,
        currentNavIndex: 1,
        onNavIndexChanged: (_) {},
        productService: UxFakeProductService(),
      ),
    ),
    setUp: UxFixtures.emptyPrefs,
    skips: const [uxContrast],
  ),
  UxScreen(
    'active-search-results',
    () => Scaffold(
      body: SearchScreenContent(
        userProfile: UxFixtures.profile,
        allergens: UxFixtures.allergens,
        onProfileUpdated: (_) {},
        onAddProductTap: () {},
        productService: UxFakeProductService(),
      ),
    ),
    setUp: UxFixtures.emptyPrefs,
  ),
  UxScreen(
    'product-details-safe',
    () => ProductDetailsScreen(
      product: UxFixtures.safeProduct,
      userProfile: UxFixtures.profile,
      allergenCatalog: UxFixtures.allergens,
      onReport: () {},
    ),
    setUp: UxFixtures.emptyPrefs,
    skips: const [uxContrast, uxTextScale200],
  ),
  UxScreen(
    'product-details-caution',
    () => ProductDetailsScreen(
      product: UxFixtures.cautionProduct,
      userProfile: UxFixtures.profile,
      allergenCatalog: UxFixtures.allergens,
      onReport: () {},
    ),
    setUp: UxFixtures.emptyPrefs,
    skips: const [uxContrast, uxTextScale200],
  ),
  UxScreen(
    'product-details-avoid',
    () => ProductDetailsScreen(
      product: UxFixtures.avoidProduct,
      userProfile: UxFixtures.profile,
      allergenCatalog: UxFixtures.allergens,
      onReport: () {},
    ),
    setUp: UxFixtures.emptyPrefs,
    skips: const [uxContrast, uxTextScale200, uxChevrons],
  ),
  UxScreen(
    'add-product-step-1-barcode',
    _wizard,
    skips: const [uxContrast, uxTextScale200, uxChevrons],
  ),
  UxScreen(
    'add-product-step-2-photos',
    _wizard,
    arrange: _wizardStep(2),
    skips: const [uxTextScale200, uxChevrons],
  ),
  UxScreen(
    'add-product-step-3-contains',
    _wizard,
    arrange: _wizardStep(3),
    skips: const [uxTextScale200, uxNarrow320, uxChevrons],
  ),
  UxScreen(
    'add-product-step-4-may-contain',
    _wizard,
    arrange: _wizardStep(4),
    skips: const [uxTextScale200, uxNarrow320],
  ),
  UxScreen(
    'add-product-success',
    () => AddProductSuccessScreen(onReturnToCommunity: () {}),
    skips: const [uxContrastLight, uxTextScale200],
  ),
  UxScreen(
    'community-hub',
    () => Scaffold(
      body: CommunityScreen(
        currentNavIndex: 2,
        onNavIndexChanged: (_) {},
        pendingReviews: [UxFixtures.pendingReview],
        allergens: UxFixtures.allergens,
        verifiedCount: 8,
        addedCount: 3,
        onAddProductTap: () {},
        onStartReview: () {},
      ),
    ),
    skips: const [uxContrastDark],
  ),
  UxScreen(
    'community-review',
    () => CommunityReviewScreen(queue: [UxFixtures.pendingReview]),
    skips: const [uxContrastLight],
  ),
  UxScreen(
    'review-next-item',
    () => ReviewNextScreen(
      pointsEarned: 10,
      newWeeklyRank: 3,
      nextItem: UxFixtures.queueItem,
      onCheckNow: () {},
      onSkip: () {},
      onGoHome: () {},
    ),
    skips: const [uxContrastLight, uxTextScale200, uxChevrons],
  ),
  UxScreen(
    'review-all-clear',
    () => ReviewAllClearScreen(
      totalPointsEarned: 30,
      productsScanned: 3,
      onReturnHome: () {},
    ),
    skips: const [uxChevrons],
  ),
  UxScreen(
    'settings-profile',
    () => Scaffold(
      body: SettingsScreen(
        userProfile: UxFixtures.profile,
        allergens: UxFixtures.allergens,
        onProfileUpdated: (_) {},
        currentNavIndex: 3,
        onNavIndexChanged: (_) {},
        onContactTap: () {},
      ),
    ),
    setUp: UxFixtures.emptyPrefs,
    skips: const [uxChevrons],
  ),
  UxScreen(
    'onboarding-allergen-selection',
    () => OnboardingScreen(
      allergens: UxFixtures.allergens,
      userProfile: UxFixtures.newUser,
      onProfileUpdated: (_) {},
    ),
    skips: const [uxTextScale200, uxNarrow320],
  ),
  UxScreen(
    'contact-us',
    () => const ContactScreen(),
    skips: const [uxTextScale130, uxTextScale200],
  ),
  UxScreen(
    'report-issue',
    () => FeedbackScreen(
      productId: 'p-avoid',
      productName: 'עוגיות חמאה',
      productBarcode: '7290000000001',
      productImageUrl: null,
      onSubmit: (_, _, _) async {},
    ),
    skips: const [uxTextScale130, uxTextScale200],
  ),
  UxScreen(
    'report-success',
    () => FeedbackSuccessScreen(onHome: () {}),
    skips: const [uxContrast, uxTextScale200],
  ),
  UxScreen(
    'nav-drawer-user',
    () =>
        DrawerUserScreen(userName: 'דנה', onLogout: () {}, appVersion: '1.0.0'),
    skips: const [uxContrast, uxChevrons],
  ),
  UxScreen(
    'nav-drawer-admin',
    () => AdminNavigationDrawer(
      adminName: 'מנהל',
      onDestinationSelected: (_) {},
      onLogout: () {},
      appVersion: '1.0.0',
    ),
    skips: const [uxContrastLight, uxChevrons],
  ),
  UxScreen(
    'admin-trusted-brands',
    () => AdminBrandsScreen.testable(brandService: UxFakeBrandService()),
    skips: const [uxContrast, uxTextScale130, uxTextScale200, uxNarrow320],
  ),

  // ---- §2 Derived screens -----------------------------------------------
  UxScreen(
    'onboarding-step-2-notifications',
    () => OnboardingStep2Screen(
      userProfile: UxFixtures.newUser,
      onProfileUpdated: (_) {},
    ),
  ),
  UxScreen(
    'allergen-management',
    () => AllergenManagementScreen(
      allergens: UxFixtures.allergens,
      userProfile: UxFixtures.profile,
      onProfileUpdated: (_) {},
    ),
    skips: const [uxTextScale200, uxNarrow320],
  ),
  UxScreen(
    'profile-edit',
    _overlayHost,
    arrange: _open((c) => showProfileEditSheet(c, UxFixtures.profile)),
    skips: const [uxContrastDark],
  ),
  UxScreen(
    'admin-brand-form',
    _overlayHost,
    arrange: _open(
      (c) => showBrandFormSheet(c, brandService: UxFakeBrandService()),
    ),
    skips: const [uxContrast, uxTextScale200],
  ),
  UxScreen(
    'dialog-d1-wizard-exit',
    _overlayHost,
    arrange: _open((c) => showWizardExitDialog(c)),
    skips: const [uxContrast],
  ),
  UxScreen(
    'dialog-d2-logout',
    _overlayHost,
    arrange: _open((c) => showLogoutDialog(c, onConfirmed: () {})),
    skips: const [uxContrast],
  ),
  UxScreen(
    'dialog-d3-brand-delete',
    _overlayHost,
    arrange: _open((c) => showBrandDeleteDialog(c)),
    skips: const [uxContrast],
  ),
  UxScreen(
    'photo-source-picker',
    _overlayHost,
    arrange: _open((c) => showPhotoSourcePicker(c)),
  ),

  // ---- §3 Tier 1 ---------------------------------------------------------
  UxScreen(
    'favorites-empty',
    () => Scaffold(
      body: FavoritesScreen(
        userProfile: UxFixtures.profile,
        currentNavIndex: 4,
        onNavIndexChanged: (_) {},
      ),
    ),
    setUp: UxFixtures.emptyPrefs,
  ),
  UxScreen(
    'favorites-list',
    () => Scaffold(
      body: FavoritesScreen(
        userProfile: UxFixtures.profile,
        currentNavIndex: 4,
        onNavIndexChanged: (_) {},
      ),
    ),
    setUp: UxFixtures.oneFavorite,
  ),
  UxScreen('ai-feedback', () => const AiFeedbackScreen()),

  // ---- §5 Tier 3 destinations -------------------------------------------
  UxScreen(
    'scan-history',
    () => const ScanHistoryScreen(),
    setUp: UxFixtures.emptyPrefs,
  ),
  UxScreen(
    'saved-products',
    () => const SavedProductsScreen(),
    setUp: UxFixtures.emptyPrefs,
  ),
  UxScreen(
    'my-reviews',
    () => MyReviewsScreen(loadReviews: () async => const []),
  ),
  UxScreen('help-center', () => const HelpCenterScreen()),
  UxScreen('about', () => const AboutScreen(), setUp: UxFixtures.packageInfo),
  UxScreen(
    'app-preferences',
    () => const AppPreferencesScreen(),
    setUp: UxFixtures.emptyPrefs,
    skips: const [uxChevrons],
  ),
  UxScreen(
    'contribution-history',
    () => ContributionHistoryScreen(loadContributions: () async => const []),
  ),
  UxScreen(
    'admin-dashboard',
    () => AdminDashboardScreen(onDestinationSelected: (_) {}, onLogout: () {}),
  ),
  UxScreen(
    'admin-reports',
    () => ReportsScreen(onDestinationSelected: (_) {}, onLogout: () {}),
  ),
  UxScreen(
    'admin-system-settings',
    () => SystemSettingsScreen(onDestinationSelected: (_) {}, onLogout: () {}),
  ),
  UxScreen(
    'admin-product-scans',
    () => ProductScansScreen(onDestinationSelected: (_) {}, onLogout: () {}),
  ),
  UxScreen(
    'admin-community-management',
    () => CommunityManagementScreen(
      onDestinationSelected: (_) {},
      onLogout: () {},
    ),
  ),
  UxScreen('help-tips', () => const HelpTipsScreen()),
  UxScreen('scan-instructions', () => const ScanInstructionsScreen()),
  UxScreen(
    'active-discussion',
    () => const ActiveDiscussionScreen(),
    skips: const [uxContrastDark],
  ),
  UxScreen('weekly-tip', () => const WeeklyTipScreen()),
];
```

- [ ] **Step 2: Run the catalogue and confirm the expected RED set**

Run: `env -C /home/maortz/code/allergy-detector/app flutter test test/a11y/ux_guidelines_test.dart`
Expected: `+672 ~102 -26: Some tests failed.` The 26 failures, each failing in **both** `[light]` and `[dark]`, must be exactly:
- `tap targets are at least 48x48 dp` (8): `review-next-item` ("דלג" 37×28), `settings-profile` (avatar edit badge 34×34), `onboarding-allergen-selection` (close ✕ 40×40), `contact-us` (contact rows 40 dp tall).
- `tappable widgets have a semantic label` (18): `community-review`, `review-next-item`, `settings-profile`, `onboarding-step-2-notifications`, `report-issue`, `report-success`, `admin-trusted-brands`, `profile-edit`, `admin-brand-form`.

If any **other** test fails, stop. A fixture or environment differs from the prototype. Debug with superpowers:systematic-debugging, and do not add a skip to hide it.

- [ ] **Step 3: Commit (RED catalogue)** (one command each)

`git -C /home/maortz/code/allergy-detector add app/test/a11y/ux_fixtures.dart app/test/a11y/ux_known_issues.dart app/test/a11y/ux_guidelines_test.dart`

`git -C /home/maortz/code/allergy-detector commit -m "test(a11y): UX guideline checks for all 50 implemented tracker screens (#438)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

---

### Task 4: Inline fixes for the trivial violations (labels + tap targets) — GREEN

**Files (Edit tool only; do NOT `dart format` these files):**
- Modify: `app/lib/screens/community_review_screen.dart`, `feedback_screen.dart`, `feedback_success_screen.dart`, `onboarding_step_2_screen.dart`, `onboarding_screen.dart`, `review_next_screen.dart`, `settings_screen.dart`, `contact_screen.dart`, `admin_brands_screen.dart` (all under `app/lib/screens/`)
- Modify: `app/lib/widgets/profile_edit_sheet.dart`, `app/lib/widgets/admin_brand_form_sheet.dart`

Each fix changes only a label, size or hit area, at most about 10 lines per screen (issue AC). Each `old_string` below occurs exactly once in its file.

- [ ] **Step 1: Add Hebrew tooltips to the unlabeled icon buttons**

| File | old_string | new_string |
|---|---|---|
| `screens/community_review_screen.dart` | `            IconButton(\n              icon: const Icon(Icons.arrow_back_ios, size: 20),` | `            IconButton(\n              tooltip: 'חזרה',\n              icon: const Icon(Icons.arrow_back_ios, size: 20),` |
| `screens/feedback_screen.dart` | `          leading: IconButton(\n            icon: const Icon(Icons.arrow_back_ios),` | `          leading: IconButton(\n            tooltip: 'חזרה',\n            icon: const Icon(Icons.arrow_back_ios),` |
| `screens/feedback_success_screen.dart` | `          leading: IconButton(\n            icon: Icon(Icons.arrow_back_ios, color: colorScheme.onSurface),` | `          leading: IconButton(\n            tooltip: 'חזרה',\n            icon: Icon(Icons.arrow_back_ios, color: colorScheme.onSurface),` |
| `screens/onboarding_step_2_screen.dart` | `                    IconButton(\n                      icon: const Icon(Icons.close),` | `                    IconButton(\n                      tooltip: 'סגור',\n                      icon: const Icon(Icons.close),` |
| `widgets/profile_edit_sheet.dart` | `                    IconButton(\n                      icon: const Icon(Icons.close),` | `                    IconButton(\n                      tooltip: 'סגור',\n                      icon: const Icon(Icons.close),` |
| `widgets/admin_brand_form_sheet.dart` | `                    IconButton(\n                      icon: const Icon(Icons.close),` | `                    IconButton(\n                      tooltip: 'סגור',\n                      icon: const Icon(Icons.close),` |
| `screens/admin_brands_screen.dart` | `          builder: (ctx) => IconButton(\n            icon: const Icon(Icons.menu),` | `          builder: (ctx) => IconButton(\n            tooltip: 'תפריט',\n            icon: const Icon(Icons.menu),` |
| `screens/admin_brands_screen.dart` | `            IconButton(\n              icon: const Icon(Icons.edit),` | `            IconButton(\n              tooltip: 'עריכת מותג',\n              icon: const Icon(Icons.edit),` |

(`\n` = newline; keep the exact leading spaces shown.)

- [ ] **Step 2: Label the two verification `Switch`es with `MergeSemantics`**

In `app/lib/screens/admin_brands_screen.dart` (`_BrandRow`), replace

```dart
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'סטטוס אימות',
                  style: AppTypography.labelSm
                      .copyWith(color: cs.outline),
                ),
                Switch(
                  value: brand.isVerified,
                  onChanged: onToggle,
                  activeThumbColor: cs.primary,
                ),
              ],
            ),
```

with

```dart
            // Merged so the Switch is announced with its label.
            MergeSemantics(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'סטטוס אימות',
                    style: AppTypography.labelSm
                        .copyWith(color: cs.outline),
                  ),
                  Switch(
                    value: brand.isVerified,
                    onChanged: onToggle,
                    activeThumbColor: cs.primary,
                  ),
                ],
              ),
            ),
```

In `app/lib/widgets/admin_brand_form_sheet.dart`, replace

```dart
                    Row(
                      children: [
                        Switch(
                          value: _isVerified,
                          onChanged: (v) => setState(() => _isVerified = v),
                          activeThumbColor: cs.primary,
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Text(
                          _isVerified ? 'מותג מאומת' : 'לא מאומת',
                          style: AppTypography.labelBold.copyWith(
                            color: _isVerified
                                ? cs.primary
                                : cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
```

with

```dart
                    // Merged so the Switch is announced with its label.
                    MergeSemantics(
                      child: Row(
                        children: [
                          Switch(
                            value: _isVerified,
                            onChanged: (v) => setState(() => _isVerified = v),
                            activeThumbColor: cs.primary,
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Text(
                            _isVerified ? 'מותג מאומת' : 'לא מאומת',
                            style: AppTypography.labelBold.copyWith(
                              color: _isVerified
                                  ? cs.primary
                                  : cs.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
```

- [ ] **Step 3: `review_next_screen.dart`: 48 dp "דלג" hit area + favourite label**

Replace
```dart
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
```
with
```dart
                  // Visual padding stays compact; the hit area is 48x48.
                  minimumSize: const Size.square(kMinInteractiveDimension),
```

Replace
```dart
              color: _isFavourited ? colorScheme.primary : appColors.iconMuted,
              size: 22,
```
with
```dart
              color: _isFavourited ? colorScheme.primary : appColors.iconMuted,
              size: 22,
              semanticLabel: _isFavourited ? 'הסר ממועדפים' : 'הוסף למועדפים',
```
(A `Tooltip` around the `OutlinedButton` does NOT satisfy the guideline. The button keeps its own unlabeled node. `Icon.semanticLabel` merges into the button's label, as verified.)

- [ ] **Step 4: `onboarding_screen.dart`: default 48 dp close button**

Replace
```dart
                      tooltip: 'סגור',
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(),
```
with
```dart
                      tooltip: 'סגור',
```
(The spec's brand header is "~56 pt", so a 48 dp button fits.)

- [ ] **Step 5: `settings_screen.dart`: labelled 48 dp hit area around the 34 dp avatar edit badge (visual unchanged)**

Replace
```dart
              Positioned(
                bottom: 0,
                left: 0,
                child: GestureDetector(
                  onTap: _openProfileEdit,
                  child: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: colorScheme.primary,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.edit,
                      size: 18,
                      color: colorScheme.onPrimary,
                    ),
                  ),
                ),
              ),
```
with
```dart
              // The visible badge stays 34x34; the labelled hit area is
              // 48x48 (it fits inside the 96x96 avatar Stack).
              Positioned(
                bottom: 0,
                left: 0,
                child: Semantics(
                  button: true,
                  label: 'עריכת פרופיל',
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: _openProfileEdit,
                    child: SizedBox.square(
                      dimension: kMinInteractiveDimension,
                      child: Align(
                        alignment: Alignment.bottomLeft,
                        child: Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: colorScheme.primary,
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            Icons.edit,
                            size: 18,
                            color: colorScheme.onPrimary,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
```

- [ ] **Step 6: `contact_screen.dart`: 48 dp minimum row height in `_buildContactRow`**

Replace the whole `final content = Padding(` … `);` statement:
```dart
    final content = Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm,
      ),
      child: Row(
        children: [
          Icon(icon, size: 24, color: cs.primary),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              label,
              style: AppTypography.labelBold
                  .copyWith(color: cs.onSurface),
            ),
          ),
          Text(
            value,
            style: AppTypography.bodyMd
                .copyWith(color: cs.onSurfaceVariant),
          ),
        ],
      ),
    );
```
with
```dart
    // minHeight keeps every row (tappable or not) at the 48 dp tap target.
    final content = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: kMinInteractiveDimension),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.sm,
        ),
        child: Row(
          children: [
            Icon(icon, size: 24, color: cs.primary),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Text(
                label,
                style: AppTypography.labelBold
                    .copyWith(color: cs.onSurface),
              ),
            ),
            Text(
              value,
              style: AppTypography.bodyMd
                  .copyWith(color: cs.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
```

- [ ] **Step 7: Run the catalogue and confirm GREEN**

Run: `env -C /home/maortz/code/allergy-detector/app flutter test test/a11y`
Expected: `+712 ~102: All tests passed!` (698 catalogue + 14 harness pass, 102 skipped)

- [ ] **Step 8: Run the existing suite to confirm no regression**

Run: `env -C /home/maortz/code/allergy-detector/app flutter test`
Expected: `All tests passed!` with about `+1518 ~107`. The 5 pre-existing skips plus 102 new ones.

- [ ] **Step 9: Commit** (one command each)

`git -C /home/maortz/code/allergy-detector add app/lib/screens/community_review_screen.dart app/lib/screens/feedback_screen.dart app/lib/screens/feedback_success_screen.dart app/lib/screens/onboarding_step_2_screen.dart app/lib/screens/onboarding_screen.dart app/lib/screens/review_next_screen.dart app/lib/screens/settings_screen.dart app/lib/screens/contact_screen.dart app/lib/screens/admin_brands_screen.dart app/lib/widgets/profile_edit_sheet.dart app/lib/widgets/admin_brand_form_sheet.dart`

`git -C /home/maortz/code/allergy-detector commit -m "fix(a11y): label icon buttons/switches and enlarge sub-48dp tap targets (#438)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

---

### Task 5: File the four bug issues and wire their URLs into the skips

**Files:**
- Create (untracked, never committed): `/home/maortz/code/allergy-detector/.claude/jobs/issue-438/bug-chevrons.md`, `bug-contrast.md`, `bug-text-scale.md`, `bug-narrow.md`
- Modify: `app/test/a11y/ux_known_issues.dart` (replace the 4 tokens)

Labels: chevrons and contrast need a design decision → `bug,area:bug,needs-human-decision`. The two overflow issues → `bug,area:bug`. **Do not** add `agent-ready`.

- [ ] **Step 1: Write `bug-chevrons.md`** (Write tool)

```markdown
Part of #425 · Found by the UX guideline suite (#438)

## Problem
`Icons.chevron_left` is declared with `matchTextDirection: true`, so Flutter **mirrors** it in RTL: every "forward" chevron that the design decisions specify as `chevron_left` ("RTL forward", `_design-decisions.md`) actually renders pointing **right**, which reads as *back* in Hebrew. The Stitch art (web Material Symbols, not mirrored) shows it pointing left. Confirmed in the #451 golden `product_details__avoid__light__phone.png` (banner chevron renders `>`).

## Affected screens (check `rtlChevrons`, skipped in `app/test/a11y/ux_guidelines_test.dart`)
product-details-avoid (banner) · add-product steps 1–3 (continue buttons) · review-next-item ("בדוק עכשיו") · review-all-clear · settings-profile (5 menu rows) · nav-drawer-user (6 rows) · nav-drawer-admin (6 rows) · app-preferences. Code: `Icons.chevron_left` in `product_details.dart`, `add_product_screen.dart`, `review_next_screen.dart`, `review_all_clear_screen.dart`, `settings_screen.dart`, `drawer_user_screen.dart`, `admin_navigation_drawer.dart`, `app_preferences_screen.dart`, `saved_products_screen.dart`, `widgets/brand_card.dart`.

## Decision needed
Either use `Icons.chevron_right` (auto-mirrors to point left in RTL), or keep `chevron_left` with `textDirection: TextDirection.ltr` on the `Icon`. Existing tests assert `chevron_left` (`settings_screen_test.dart` ST10, `add_product_screen_test.dart` S1-8/S3-9, `review_next_screen_test.dart` RN8) and the DD text names `chevron_left`, so they must be updated together. Goldens from #436/#451 that show these chevrons will change.

## Done when
The `uxChevrons` skips are removed from `ux_guidelines_test.dart` and the suite passes.
```

- [ ] **Step 2: Write `bug-contrast.md`** (Write tool)

```markdown
Part of #425 · Found by the UX guideline suite (#438)

## Problem
`textContrastGuideline` (WCAG AA: 4.5:1 normal text, 3:1 for ≥18 pt / ≥14 pt bold) fails on 20 screens. Measured on Flutter 3.47.7 with bundled fonts, 390×844 dp:

| Screen | Theme | Text | Ratio |
|---|---|---|---|
| home-dashboard | light | "בטוח" status pill | 3.70 |
| search-scan | light / dark | "הצמד את הברקוד למצלמה" (no-camera placeholder) | 1.05 / 1.25 |
| product-details-safe | light | "בטוח" pill; "ללא אלרגנים עבורך" | 3.70; 1.16 |
| product-details-safe | dark | "ללא אלרגנים עבורך" | 1.28 |
| product-details-caution | light / dark | "עלול להכיל אלרגנים" | 1.16 / 1.28 |
| product-details-avoid | light | "גלוטן" chip | 4.05 |
| product-details-avoid | dark | "הימנע – מכיל אלרגנים" banner | 3.76 |
| add-product step 1 | light | "שלב 1 מתוך 4" | 2.21 |
| add-product step 1 | dark | "המצלמה לא זמינה" | 3.67 |
| add-product-success | light | "סטטוס בדיקה" | 1.44 |
| community-hub | dark | "מצאתם מוצר חדש? הוסיפו אותו…" | 1.35 |
| community-review | light | "חטיפים"; "תרומת הקהילה לאימות נתונים"; "מותג: נייצ׳ר" | 1.29; 4.26; 4.49 |
| review-next-item | light | "נקודות קהילה", "דירוג שבועי", "חטיפים" | 4.49 |
| report-success | light | "קהילה בטוחה"; "נבדק ע״י מערכת"; "תודה על תרומתך…"; "בדיקת אלרגנים" (20 pt) | 1.02; 3.70; 4.47; 2.79 |
| report-success | dark | "בדיקת אלרגנים" (20 pt) | 1.43 |
| nav-drawer-user | light | version "1.0.0"; "התנתקות" | 2.54; 4.05 |
| nav-drawer-user | dark | version "1.0.0" | 3.98 |
| nav-drawer-admin | light | "התנתקות" | 4.05 |
| admin-trusted-brands | light | "סטטוס אימות" | 4.49 |
| admin-trusted-brands | dark | "מותגים רשומים", "סטטוס אימות" | 2.00 |
| profile-edit (sheet) | dark | avatar initial "?" (24 pt) | 1.32 |
| admin-brand-form (sheet) | light | "המותג טרם עבר תהליך אימות" | 4.49 |
| admin-brand-form (sheet) | dark | logo initial "?" (20 pt) | 1.32 |
| dialogs D-1 / D-2 / D-3 | light / dark | destructive button "צא" / "התנתק" / "מחק" | 3.89 / 4.45 |
| active-discussion | dark | "דיון פעיל" badge | 1.32 |

Very low ratios (< 1.5) are usually text on a tinted chip/badge whose token pair collapses in that theme; a few may be measurement artefacts of text over a gradient/placeholder, so triage each before changing tokens.

## Decision needed
Most fixes are `AppColors` / dark-theme token changes in the "Clinical Clarity RTL" palette (shared across screens), so they need a design call rather than per-screen tweaks.

## Done when
Each fixed screen's `uxContrast*` skip is removed from `app/test/a11y/ux_guidelines_test.dart` and the suite passes.
```

- [ ] **Step 3: Write `bug-text-scale.md`** (Write tool)

```markdown
Part of #425 · Found by the UX guideline suite (#438)

## Problem
`RenderFlex` overflow when the system font size is raised (360 dp wide phone). Source lines as reported by the suite at filing time:

| Screen | 1.3× | 2.0× | Source |
|---|---|---|---|
| home-dashboard | — | 62 px right | `home_screen.dart:156` |
| product-details safe/caution/avoid | — | 51 px right | `product_details.dart:519` |
| add-product steps 1–4 | — | 78 px right (+8 px bottom in steps 3–4) | `add_product_screen.dart:702`, `widgets/allergen_card.dart:71` |
| add-product-success | — | 93 px right | `add_product_success_screen.dart:121` |
| review-next-item | — | 145 px right | `review_next_screen.dart:216` |
| onboarding-allergen-selection | — | 74 px right, 121 px bottom | `onboarding_screen.dart:129`, `:65` |
| contact-us | 9.7 px right | 145 / 44 px right | `contact_screen.dart:400` |
| report-issue | 15 px bottom | 46–50 px bottom | `feedback_screen.dart:385`, `:482` |
| report-success | — | 87 px right | `feedback_success_screen.dart:128` |
| admin-trusted-brands | 29–108 px right | 114–234 px right | `admin_brands_screen.dart:319`, `:466` |
| allergen-management | — | 7–48 px bottom | `widgets/allergen_card.dart:71` |
| admin-brand-form (sheet) | — | 25 / 40 px right | `widgets/admin_brand_form_sheet.dart:201`, `:287` |

## Fix direction
Make the rows flexible (`Expanded`/`Flexible`/`Wrap`, `maxLines` + ellipsis where truncation is acceptable) and let fixed-height tiles grow with text scale. Layout changes, not style-only, so out of #438's inline-fix scope.

## Done when
Each fixed screen's `uxTextScale130` / `uxTextScale200` skip is removed from `app/test/a11y/ux_guidelines_test.dart` and the suite passes.
```

- [ ] **Step 4: Write `bug-narrow.md`** (Write tool)

```markdown
Part of #425 · Found by the UX guideline suite (#438)

## Problem
`RenderFlex` overflow on a 320 dp wide phone at 1.0× text:

| Screen | Overflow | Source |
|---|---|---|
| admin-trusted-brands | 32–94 px right (also overflows at 390 dp) | `admin_brands_screen.dart:319` (stats row), `:466` (brand row) |
| add-product steps 3–4 | 0.5 px bottom | `widgets/allergen_card.dart:71` |
| onboarding-allergen-selection | 0.333 px bottom | `widgets/allergen_card.dart:71` |
| allergen-management | 0.333–1.3 px bottom | `widgets/allergen_card.dart:71` |

The `AllergenCard` cases are sub-pixel overflows of a fixed-aspect grid tile; the admin brands rows don't fit even a standard 390 dp phone.

## Done when
Each fixed screen's `uxNarrow320` skip is removed from `app/test/a11y/ux_guidelines_test.dart` and the suite passes.
```

- [ ] **Step 5: Create the issues** (one command each; record the URL each prints)

`gh issue create --repo Maortz/allergy-detector --title "[a11y] Forward chevrons render pointing right in RTL (Icons.chevron_left auto-mirrors)" --label bug --label area:bug --label needs-human-decision --body-file /home/maortz/code/allergy-detector/.claude/jobs/issue-438/bug-chevrons.md`

`gh issue create --repo Maortz/allergy-detector --title "[a11y] Text contrast below WCAG AA on 20 screens (light/dark)" --label bug --label area:bug --label needs-human-decision --body-file /home/maortz/code/allergy-detector/.claude/jobs/issue-438/bug-contrast.md`

`gh issue create --repo Maortz/allergy-detector --title "[a11y] Layout overflow at 1.3x/2.0x text scale on 17 screens" --label bug --label area:bug --body-file /home/maortz/code/allergy-detector/.claude/jobs/issue-438/bug-text-scale.md`

`gh issue create --repo Maortz/allergy-detector --title "[a11y] Layout overflow at 320 dp width (admin brands, allergen grid tiles)" --label bug --label area:bug --body-file /home/maortz/code/allergy-detector/.claude/jobs/issue-438/bug-narrow.md`

- [ ] **Step 6: Replace the tokens in `app/test/a11y/ux_known_issues.dart`** (Edit tool)

`ISSUE_CHEVRONS`, `ISSUE_CONTRAST`, `ISSUE_TEXT_SCALE` and `ISSUE_NARROW` become the numbers from Step 5, in that order. Example: `…/issues/ISSUE_CHEVRONS` becomes `…/issues/460`.

- [ ] **Step 7: Verify no token remains**

Run: `grep -c "ISSUE_" /home/maortz/code/allergy-detector/app/test/a11y/ux_known_issues.dart`
Expected: `0` (grep exits 1. That is the pass condition here.)

- [ ] **Step 8: Link the bugs from the epic**

`gh issue comment 425 --repo Maortz/allergy-detector --body "Bugs found by the #438 UX/a11y guideline suite (checks are skipped per screen until fixed): #<chevrons> #<contrast> #<text-scale> #<narrow>"`. Substitute the four numbers from Step 5 before running.

- [ ] **Step 9: Commit** (one command each)

`git -C /home/maortz/code/allergy-detector add app/test/a11y/ux_known_issues.dart`

`git -C /home/maortz/code/allergy-detector commit -m "test(a11y): link known UX violations to their bug issues (#438)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

---

### Task 6: Full verification (one command per call)

- [ ] `env -C /home/maortz/code/allergy-detector/app flutter pub get`. Expected: `Got dependencies!` (no pubspec change).
- [ ] `env -C /home/maortz/code/allergy-detector/app flutter analyze lib test`. Expected: `No issues found!`
- [ ] `env -C /home/maortz/code/allergy-detector/app flutter test`. Expected: `All tests passed!` (about `+1518 ~107`). Record the exact final counter line for the PR body.
- [ ] `env -C /home/maortz/code/allergy-detector/app flutter test --dart-define=E2E=true test/e2e_mode test/unit/e2e test/widgets/e2e_keys_test.dart test/widgets/screens/search_scan_screen_e2e_mode_test.dart`. Expected: `All tests passed!` (CI's E2E-mode step; `main.dart` changed).

If anything fails, use superpowers:systematic-debugging. Never skip or loosen a check to get green.

---

### A6: Spec tracker update — N/A

`docs/superpowers/specs/2026-05-19-stitch-screens/index.md` tracks Stitch / Spec / Code / V-Spec / V-Art status. This issue adds automated checks and makes label and hit-area fixes only. No screen's code, spec-alignment or art-alignment status changes, so no column update. State "A6: N/A" in the PR body.

### A7: Drift check (one command each)

- [ ] `git -C /home/maortz/code/allergy-detector fetch origin`
- [ ] `git -C /home/maortz/code/allergy-detector log origin/master..HEAD --oneline`. Expected: only this branch's 5 commits (Tasks 1–5). If any foreign commit appears, **STOP** and report `STOPPED foreign commits on branch`.

### A8: Commit the plan, push, open the PR (one command each)

- [ ] `git -C /home/maortz/code/allergy-detector add docs/superpowers/plans/2026-12-08-issue-438-ux-a11y-guidelines.md`
- [ ] `git -C /home/maortz/code/allergy-detector commit -m "docs(plan): issue #438 UX/a11y guideline checks" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`
- [ ] `git -C /home/maortz/code/allergy-detector status --short`. Expected: only `?? .claude/jobs/`.
- [ ] `git -C /home/maortz/code/allergy-detector push -u origin agent/issue-438-ux-a11y-guidelines`
- [ ] Write the PR body with the Write tool to `/home/maortz/code/allergy-detector/.claude/jobs/issue-438/pr-body.md`. Fill in the four bug numbers from Task 5 and the exact test counter line from Task 6:

```markdown
Closes #438

## Summary
- **Helper** `app/test/helpers/ux_guidelines.dart`: `UxScreen` + `uxGuidelineTests()` run 8 checks × light/dark per screen — `androidTapTargetGuideline`, `labeledTapTargetGuideline`, `textContrastGuideline`, no overflow at 1.3×/2.0× text (360 dp) and at 320 dp, every route/Scaffold RTL, forward chevrons *render* pointing left. `uxViolations()` returns violations as data; `test/a11y/ux_guidelines_harness_test.dart` proves each check flags a broken widget and passes a correct one.
- **Production parity:** screens are pumped with the production themes, the production locale config (extracted to `lib/core/app_locale.dart`, now used by `main.dart`) and `E2EAppServices` (frozen Scan laser — `pumpAndSettle` is safe; no camera; fixed clock). `test/a11y/flutter_test_config.dart` also loads MaterialIcons so contrast samples real glyphs.
- **Coverage:** 50 entries in `test/a11y/ux_guidelines_test.dart` — every Code ✓ screen in tracker §1, §2 (incl. sheets/dialogs/photo picker, opened via `arrange`), §3 and §5. §4 state variants are left to #437. Runs in the normal `flutter test` (~30 s, no backend).
- **Inline fixes (label/size only):** tooltips on 8 icon buttons, `MergeSemantics` on 2 verification switches, favourite `semanticLabel`, 48 dp hit areas for "דלג", the settings avatar edit badge (visual unchanged), the onboarding ✕ and the contact rows.

## Findings (tests per check = 50 screens × 2 themes = 100)
| Check | Failing before | Fixed inline | Skipped (bug) |
|---|---|---|---|
| Tap targets ≥ 48 dp | 8 (4 screens) | 8 | 0 |
| Labels | 18 (9 screens) | 18 | 0 |
| Text contrast | 32 (20 screens) | 0 | 32 → #<contrast> |
| Overflow 1.3× @360 dp | 6 (3 screens) | 0 | 6 → #<text-scale> |
| Overflow 2.0× @360 dp | 34 (17 screens) | 0 | 34 → #<text-scale> |
| Overflow @320 dp | 10 (5 screens) | 0 | 10 → #<narrow> |
| Routes/Scaffolds RTL | 0 | — | 0 |
| Forward chevrons point left | 20 (10 screens) | 0 | 20 → #<chevrons> |

Notable: `Icons.chevron_left` auto-mirrors in RTL, so every "RTL-forward" chevron renders pointing **right** (#<chevrons>, needs a design decision — existing tests and the DD text pin `chevron_left`). Skips are per screen/check(/theme) with the issue URL in the test name; no matcher is weakened.

## Verification (Linux, Flutter 3.47.7)
- `flutter analyze lib test`: No issues found!
- `flutter test`: <paste counter line>, all tests passed
- `flutter test --dart-define=E2E=true …` (CI E2E-mode step): all tests passed
- A6 (spec index): N/A — no Code/V-Spec/V-Art status changes.

## Interplay with #451 (goldens, unmerged)
No shared files (this PR does not touch `ci.yml`, `dart_test.yaml`, `CLAUDE.md`). Behavioural overlap: the onboarding ✕ grows from 40 to 48 dp, so whichever of #451/#438 merges second must regenerate the 8 `onboarding__*` goldens. Both PRs carry a FontManifest loader in a directory `flutter_test_config.dart`; a follow-up can share it via `test/helpers/bundled_fonts.dart`.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
```

- [ ] `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-438-ux-a11y-guidelines --title "[ux] Automated UX/a11y guideline checks per screen (#438)" --body-file /home/maortz/code/allergy-detector/.claude/jobs/issue-438/pr-body.md`

### A9: Close the loop (one command each)

- [ ] `gh issue comment 438 --repo Maortz/allergy-detector --body "Implementation PR: <PR URL from A8>. Known violations are filed as #<chevrons> #<contrast> #<text-scale> #<narrow> and skipped per screen until fixed."`
- [ ] `gh issue edit 438 --repo Maortz/allergy-detector --remove-label agent-in-progress`
- [ ] `git -C /home/maortz/code/allergy-detector checkout master`
