# Issue #436: Golden-Image Test Infra + Pilot Screens Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

> **RTL only.** Goldens render RTL only: there is no text-direction axis, no `direction` field on `GoldenVariant`, no `__ltr` file suffix and no `Directionality` builder in the harness. RTL comes from the production Hebrew locale (`AppLocale`), which makes `MaterialApp` install an RTL `Directionality`. An LTR smoke variant was tried during review and dropped on purpose because the app implements RTL only. Do not add LTR goldens.

**Goal:** Add deterministic golden-image (visual regression) tests that run on the host with `flutter test` (no emulator, no backend), plus a pilot set of 28 goldens for 4 screens across light/dark × phone/wide, all RTL.

**Architecture:** Golden tests live in `app/test/goldens/`, are tagged `golden` (declared in `app/dart_test.yaml`), and have their own `flutter_test_config.dart`. It loads the bundled text fonts from #429 plus every FontManifest family (MaterialIcons), so icons render as glyphs. A small harness (`support/golden_harness.dart`) pumps each screen inside the production themes and the production Hebrew locale config (`AppLocale`, which yields RTL), under the #430 `E2EAppServices`: no camera, a **frozen Scan-tab laser**, and a fixed `ManualClock`. Because the laser is frozen, `pumpAndSettle` is safe. The harness sets the viewport, precaches asset images, renders real shadows, and compares against `test/goldens/images/<screen>__<state>__<theme>__<size>.png` with the stock `matchesGoldenFile` (exact match). CI's blocking `Test` step excludes the tag; #440 adds a non-blocking goldens job.

**Tech Stack:** Flutter 3.47.7 (pinned in CI and installed on the dev box), `flutter_test` `matchesGoldenFile` / `LocalFileComparator`. No new dependencies.

**Spec:** GitHub issue #436 (`gh issue view 436 --repo Maortz/allergy-detector`) and epic #425 decisions. Screen specs: `docs/superpowers/specs/2026-05-19-stitch-screens/` (`home-dashboard.md`, `product-details-*.md`, onboarding, community review).

**Branch (already created and checked out):** `agent/issue-436-golden-infra`

## Global Constraints

- **ONE shell command per Bash tool call.** No `&&`, `;` or chaining. A single simple filtering pipe is OK. Use absolute paths. For git, use `git -C /home/maortz/code/allergy-detector ...`.
- Flutter commands must run with working directory `/home/maortz/code/allergy-detector/app`. Subagent shells reset their cwd between calls, so every Flutter command below uses the single-command form `env -C /home/maortz/code/allergy-detector/app flutter ...`. If your shell's cwd is already `app/`, plain `flutter ...` is equivalent. Never prefix `cd app`.
- Never merge PRs. Never force-push. Never commit `.claude/jobs/` (it is untracked and expected).
- Never use `pumpAndSettle` in `app/test/widgets/screens/search_scan_screen_test.dart`. In golden tests, `pumpAndSettle` is allowed **only** because the harness always installs `E2EAppServices` (`freezeAnimations == true`). Never pump a golden without the harness.
- Use `AppColors` / `AppTypography` / `AppSpacing` tokens in app code. This plan changes **no** `lib/` code.
- Hebrew, RTL only. Every golden renders RTL. Never add LTR variants.
- Goldens are generated **on Linux only** (dev box or the `docker/` container), with Flutter **3.47.7** exactly. Check with `flutter --version` before running `--update-goldens`.
- Commit footer (last line of every commit message): `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`
- PR body ends with: `🤖 Generated with [Claude Code](https://claude.com/claude-code)`
- Keep personal information (emails, names of real people) out of anything posted to GitHub.
- iOS is a blocking CI check. Do not touch the `ios`/`apk` jobs. The only CI edit is adding `--exclude-tags golden` to the existing `Test` step.

## Decisions (already made; record them in `docs/testing/goldens.md`, Task 5)

| Topic | Decision | Why |
|---|---|---|
| Tooling | Plain `matchesGoldenFile` (platform goldens, exact pixel match). No `alchemist`. | Baselines and comparisons both run on Linux x64 with the same pinned Flutter 3.47.7. The bundled fonts (#429) render real Hebrew/Latin glyphs, so platform goldens are reproducible. Alchemist "CI goldens" replace text with blocks, which is useless for UX review, and it would add a dependency. Verified: 31/31 tagged tests pass across repeated and shuffled runs. |
| Location | `app/test/goldens/*_golden_test.dart`; PNGs in `app/test/goldens/images/` | One folder. The nearest `flutter_test_config.dart` applies only to goldens. |
| Naming | `<screen>__<state>__<theme>__<size>.png`, e.g. `product_details__avoid__dark__wide.png` | Issue naming `<screen>__<variant>__<theme>__<size>`. |
| Tag | `golden`, declared in `app/dart_test.yaml`. Every golden file starts with `@Tags(<String>['golden'])` + `library;` | `flutter test --tags golden` runs only goldens. |
| Default `flutter test` | Locally, plain `flutter test` **includes** goldens (they pass on the dev box). CI's blocking `Test` step runs `flutter test --exclude-tags golden`. #440 adds goldens to CI as a non-blocking job. | Epic #425: "CI: Local first. CI wiring is a separate, initially non-blocking follow-up". |
| Direction | RTL only. No LTR variants. | The app implements RTL only. `pumpGolden` uses the production Hebrew locale (`AppLocale`), which makes `MaterialApp` install an RTL `Directionality`. |
| Pixel ratio | `devicePixelRatio = 1.0`; phone 390×844, wide 1024×768 logical px | Small PNGs (about 1.2 MB for all 28). Wide crosses `AppBreakpoints.twoColumn` (600). |
| Shadows | Real shadows (`debugDisableShadows = false` inside the `goldenTest` wrapper, restored in `finally`) | The flutter_test default draws elevation as solid black outlines. That looks like a bug in review. Linux-only baselines keep real shadows deterministic. |
| Animations / clock | `E2EAppServices(clock: ManualClock(DateTime.utc(2026, 1, 15, 9)))` | Uses the #430 seams: frozen laser (the AC for `SearchScanScreen`), no camera, and a deterministic greeting and relative times. |
| Data | `GoldenFixtures` (test-side), with no network images | Fixture manifest #428 is not landed yet. `GoldenFixtures` is the host-side stand-in, with a long Hebrew name, bidi names and many allergens. |
| Failures | `app/test/goldens/failures/` (written by `LocalFileComparator`), git-ignored | Easy to find. Path printed in the failure message. |

## Review Focus

1. **The executor's Flutter version differs from 3.47.7** → `--update-goldens` would produce baselines that fail elsewhere. Task 1 Step 1 checks `flutter --version` first and STOPs on mismatch.
2. **A golden failing mid-test leaves `debugDisableShadows == false`**, which makes later tests in the same file fail the binding invariant. The `finally` in `goldenTest` restores it. Task 4 Step 5 proves it with a deliberate mismatch run: only the corrupted golden fails, and its siblings pass.
3. **A fixture product resolving to the wrong verdict** would make e.g. the `avoid` golden silently show Safe. Task 2 adds a `fixture … resolves to …` unit test per product.
4. **A future change starting a perpetual animation** (e.g. a skeleton shimmer left running) → `pumpAndSettle` throws "timed out". The failure is loud, never a hang. Documented in goldens.md troubleshooting.
5. **Running goldens on macOS/Windows or in another Flutter version** produces diffs that look like regressions. goldens.md "Who may update" restricts `--update-goldens` to Linux + 3.47.7.

---

## File Structure

| Path | Action | Responsibility |
|---|---|---|
| `app/dart_test.yaml` | Create | Declares the `golden` tag |
| `app/.gitignore` | Modify | Ignore `test/goldens/failures/` |
| `app/test/goldens/flutter_test_config.dart` | Create | Golden bootstrap: bundled fonts (#429) + FontManifest fonts (MaterialIcons) |
| `app/test/goldens/support/golden_harness.dart` | Create | `GoldenTheme`, `GoldenSize`, `GoldenVariant`, `goldenNow`, `goldenTest`, `pumpGolden`, `expectGolden`, `goldenPath` |
| `app/test/goldens/support/golden_fixtures.dart` | Create | `GoldenFixtures`: allergen catalog, profiles, safe/caution/avoid products, scan-history seeding, review queue |
| `app/test/goldens/home_dashboard_golden_test.dart` | Create | Home inside `MainContainer` (4 goldens) |
| `app/test/goldens/product_details_golden_test.dart` | Create | Product details safe/caution/avoid (12 goldens + 3 fixture checks) |
| `app/test/goldens/onboarding_golden_test.dart` | Create | Onboarding step 1, 0 and 2 selected (8 goldens) |
| `app/test/goldens/community_review_golden_test.dart` | Create | Community review phone/wide (4 goldens) |
| `app/test/goldens/images/*.png` | Generate | 28 baselines |
| `.github/workflows/ci.yml` | Modify | `Test` step → `flutter test --exclude-tags golden` |
| `docs/testing/goldens.md` | Create | Decisions, how to run/update, who may update, PR before/after rule, CI decision, troubleshooting |
| `CLAUDE.md` | Modify | Golden commands + pointer to goldens.md |
| `docs/superpowers/plans/2026-12-08-issue-436-golden-infra.md` | Commit | This plan |

---

### Task 1: Golden infrastructure + Home dashboard goldens

Home is the first consumer. It pumps the real `MainContainer`, whose `IndexedStack` mounts `SearchScanScreen`, so this task also proves the frozen-laser AC.

**Files:**
- Create: `app/dart_test.yaml`, `app/test/goldens/flutter_test_config.dart`, `app/test/goldens/support/golden_harness.dart`, `app/test/goldens/support/golden_fixtures.dart`, `app/test/goldens/home_dashboard_golden_test.dart`
- Modify: `app/.gitignore` (append)

**Interfaces:**
- Consumes: `E2EAppServices({ManualClock? clock})` (`app/lib/e2e/e2e_app_services.dart`), `ManualClock(DateTime)` (`app/lib/e2e/manual_clock.dart`), `AppServicesScope({required services, required child})`, `buildAppTheme()` / `buildDarkAppTheme()` (`app/lib/theme/app_theme.dart`), `AppLocale.locale` / `supportedLocales` / `localizationsDelegates` (`app/lib/core/app_locale.dart`, the production Hebrew locale config shared with `MyApp`), `loadBundledFonts()` (`app/test/helpers/bundled_fonts.dart`), `ScanHistoryService.record(Product, UserProfile, {DateTime? now})`.
- Produces (used by Tasks 2–4):
  - `enum GoldenTheme { light, dark }` (field `ThemeMode mode`)
  - `enum GoldenSize { phone, wide }` (field `Size logicalSize`)
  - `class GoldenVariant { const GoldenVariant({required GoldenTheme theme, required GoldenSize size}); static const List<GoldenVariant> matrix; String get suffix; }` (no text-direction field: goldens are RTL only)
  - `String goldenPath(String screen, String state, GoldenVariant variant)`
  - `final DateTime goldenNow` (= `DateTime.utc(2026, 1, 15, 9)`)
  - `void goldenTest(String description, Future<void> Function(WidgetTester tester) body)`
  - `Future<void> pumpGolden(WidgetTester tester, Widget child, {required GoldenVariant variant})`
  - `Future<void> expectGolden(String screen, String state, GoldenVariant variant)`
  - `abstract final class GoldenFixtures` with: `catalog`, `gluten`/`milk`/`eggs`/`peanuts`/`treeNuts`/`soy`/`sesame`/`fish`, `newUser`, `twoSelected`, `activeUser`, `safeProduct`, `cautionProduct`, `avoidProduct`, `seedScanHistory(DateTime now)`, `pendingReview`, `reviewQueue`, `pastContributions`

- [ ] **Step 1: Confirm toolchain (STOP if mismatched)**

Run: `flutter --version`
Expected: first line `Flutter 3.47.7 • channel stable`. If it is any other version, STOP and report `STOPPED flutter version mismatch (goldens must be generated with 3.47.7)`.

- [ ] **Step 2: Install dependencies**

Run: `env -C /home/maortz/code/allergy-detector/app flutter pub get`
Expected: exits 0. `pubspec.lock` is git-ignored, so `git status` shows no change for it.

- [ ] **Step 3: Declare the tag and ignore failure output**

Create `app/dart_test.yaml`:

```yaml
# package:test configuration, read by `flutter test` (issue #436).
tags:
  # Golden-image (visual regression) tests under test/goldens/. Linux-only
  # baselines: see docs/testing/goldens.md. Run just these with
  # `flutter test --tags golden`; CI's blocking Test step excludes them with
  # `--exclude-tags golden` until #440 wires a non-blocking goldens job.
  golden:
```

Append to `app/.gitignore`:

```gitignore

# Golden-test failure output (diff images), see docs/testing/goldens.md
test/goldens/failures/
```

- [ ] **Step 4: Create the golden bootstrap `app/test/goldens/flutter_test_config.dart`**

`flutter test` uses only the **nearest** `flutter_test_config.dart`. This file therefore replaces `test/flutter_test_config.dart` for goldens and must call `loadBundledFonts()` itself. Do **not** import `package:flutter_test/flutter_test.dart` here: the analyzer reports `unnecessary_import`.

```dart
import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';

import '../helpers/bundled_fonts.dart';

/// Golden-test bootstrap (issue #436). Replaces `test/flutter_test_config.dart`
/// for files under `test/goldens/` (flutter test uses the nearest config only):
/// loads the bundled text fonts (#429) plus every font family in the test
/// bundle's FontManifest.json — notably `MaterialIcons` — so icons render as
/// real glyphs instead of placeholder boxes.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  await loadBundledFonts();
  await _loadManifestFonts();
  await testMain();
}

Future<void> _loadManifestFonts() async {
  final manifest = jsonDecode(await rootBundle.loadString('FontManifest.json'))
      as List<dynamic>;
  for (final entry in manifest.cast<Map<String, dynamic>>()) {
    final loader = FontLoader(entry['family'] as String);
    for (final font in (entry['fonts'] as List<dynamic>)
        .cast<Map<String, dynamic>>()) {
      loader.addFont(rootBundle.load(font['asset'] as String));
    }
    await loader.load();
  }
}
```

- [ ] **Step 5: Create the harness `app/test/goldens/support/golden_harness.dart`**

Copy this verbatim. It matches the committed harness, and every line is load-bearing: the `RepaintBoundary` key, the production `AppLocale` config (the Hebrew locale is what makes `MaterialApp` render RTL, so there is no `Directionality` builder), settling twice around `runAsync` precaching, and `finally` restoring shadows.

```dart
import 'package:app/core/app_locale.dart';
import 'package:app/core/app_services_scope.dart';
import 'package:app/e2e/e2e_app_services.dart';
import 'package:app/e2e/manual_clock.dart';
import 'package:app/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Theme axis of the golden matrix (issue #436).
enum GoldenTheme {
  light(ThemeMode.light),
  dark(ThemeMode.dark);

  const GoldenTheme(this.mode);

  final ThemeMode mode;
}

/// Viewport axis of the golden matrix (issue #436). `wide` crosses
/// `AppBreakpoints.twoColumn` (600 dp).
enum GoldenSize {
  phone(Size(390, 844)),
  wide(Size(1024, 768));

  const GoldenSize(this.logicalSize);

  final Size logicalSize;
}

/// One cell of the golden matrix.
///
/// There is no text-direction axis: the app is RTL only, and every golden
/// renders RTL from the Hebrew locale (see [AppLocale]).
@immutable
class GoldenVariant {
  const GoldenVariant({required this.theme, required this.size});

  final GoldenTheme theme;
  final GoldenSize size;

  /// Every theme × size combination.
  static const List<GoldenVariant> matrix = <GoldenVariant>[
    GoldenVariant(theme: GoldenTheme.light, size: GoldenSize.phone),
    GoldenVariant(theme: GoldenTheme.dark, size: GoldenSize.phone),
    GoldenVariant(theme: GoldenTheme.light, size: GoldenSize.wide),
    GoldenVariant(theme: GoldenTheme.dark, size: GoldenSize.wide),
  ];

  /// `<theme>__<size>`.
  String get suffix => '${theme.name}__${size.name}';
}

/// Golden PNG path, relative to the calling test file in `test/goldens/`:
/// `images/<screen>__<state>__<theme>__<size>.png`.
String goldenPath(String screen, String state, GoldenVariant variant) =>
    'images/${screen}__${state}__${variant.suffix}.png';

/// Pins "now" for every golden (greeting, relative times, tips).
final DateTime goldenNow = DateTime.utc(2026, 1, 15, 9);

const Key _goldenBoundaryKey = ValueKey<String>('golden-boundary');

/// `testWidgets` for goldens: renders real elevation shadows.
///
/// flutter_test defaults `debugDisableShadows` to true (shadows become solid
/// black outlines) for cross-platform stability. Goldens here are Linux-only
/// (docs/testing/goldens.md), so real shadows stay deterministic. The flag is
/// restored before the test ends: the binding's invariant check requires it.
void goldenTest(
  String description,
  Future<void> Function(WidgetTester tester) body,
) {
  testWidgets(description, (tester) async {
    debugDisableShadows = false;
    try {
      await body(tester);
    } finally {
      debugDisableShadows = true;
    }
  });
}

/// Pumps [child] inside the production theme + Hebrew localizations, under
/// hermetic [E2EAppServices] (no camera, frozen laser, fixed clock), at the
/// variant's viewport, then waits for images and settles.
///
/// `pumpAndSettle` is safe here ONLY because [E2EAppServices.freezeAnimations]
/// stops the Scan-tab laser (`SearchScanScreen`) from repeating.
Future<void> pumpGolden(
  WidgetTester tester,
  Widget child, {
  required GoldenVariant variant,
}) async {
  tester.view.physicalSize = variant.size.logicalSize;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    AppServicesScope(
      services: E2EAppServices(clock: ManualClock(goldenNow)),
      child: RepaintBoundary(
        key: _goldenBoundaryKey,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          // The Hebrew locale makes MaterialApp install an RTL
          // Directionality above its Navigator, as in production.
          locale: AppLocale.locale,
          supportedLocales: AppLocale.supportedLocales,
          localizationsDelegates: AppLocale.localizationsDelegates,
          theme: buildAppTheme(),
          darkTheme: buildDarkAppTheme(),
          themeMode: variant.theme.mode,
          home: child,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await _precacheImages(tester);
  await tester.pumpAndSettle();
}

/// Asset images decode on real I/O, which never completes inside the test's
/// fake-async zone; resolve them for real so they render in the golden.
Future<void> _precacheImages(WidgetTester tester) async {
  final elements = find.byType(Image).evaluate().toList();
  if (elements.isEmpty) return;
  await tester.runAsync(() async {
    for (final element in elements) {
      final image = element.widget as Image;
      await precacheImage(image.image, element);
    }
  });
}

/// Compares the pumped screen against `images/<screen>__<state>__…png`.
Future<void> expectGolden(
  String screen,
  String state,
  GoldenVariant variant,
) {
  return expectLater(
    find.byKey(_goldenBoundaryKey),
    matchesGoldenFile(goldenPath(screen, state, variant)),
  );
}
```

- [ ] **Step 6: Create the fixtures `app/test/goldens/support/golden_fixtures.dart`**

Copy verbatim. Exact data is the point of the file. `ProductAllergen` has no `const` constructor, so the three products are `static final`. No `imageUrl` anywhere: network images would hit the test HttpClient and render nondeterministically. No emoji: no emoji font is bundled.

```dart
import 'package:app/models/allergen.dart';
import 'package:app/models/pending_review.dart';
import 'package:app/models/product.dart';
import 'package:app/models/user_profile.dart';
import 'package:app/services/scan_history_service.dart';

/// Deterministic, realistic data for golden tests (issue #436): a long Hebrew
/// user name, mixed Hebrew/Latin (bidi) product names, many allergens and no
/// network images. Host-side stand-in for the seed fixture manifest (#428).
abstract final class GoldenFixtures {
  static const Allergen gluten =
      Allergen(id: 'a-gluten', nameHe: 'גלוטן', nameEn: 'Gluten');
  static const Allergen milk =
      Allergen(id: 'a-milk', nameHe: 'חלב', nameEn: 'Milk');
  static const Allergen eggs =
      Allergen(id: 'a-eggs', nameHe: 'ביצים', nameEn: 'Eggs');
  static const Allergen peanuts =
      Allergen(id: 'a-peanuts', nameHe: 'בוטנים', nameEn: 'Peanuts');
  static const Allergen treeNuts =
      Allergen(id: 'a-tree-nuts', nameHe: 'אגוזי עץ', nameEn: 'Tree nuts');
  static const Allergen soy =
      Allergen(id: 'a-soy', nameHe: 'סויה', nameEn: 'Soy');
  static const Allergen sesame =
      Allergen(id: 'a-sesame', nameHe: 'שומשום', nameEn: 'Sesame');
  static const Allergen fish =
      Allergen(id: 'a-fish', nameHe: 'דגים', nameEn: 'Fish');

  static const List<Allergen> catalog = <Allergen>[
    gluten,
    milk,
    eggs,
    peanuts,
    treeNuts,
    soy,
    sesame,
    fish,
  ];

  /// Onboarding starts with nothing selected.
  static const UserProfile newUser = UserProfile();

  /// Onboarding with two allergens already toggled on.
  static const UserProfile twoSelected = UserProfile(
    selectedAllergenIds: <String>{'a-gluten', 'a-peanuts'},
  );

  /// Active user: long Hebrew name, five monitored allergens, every status
  /// visible on the home feed.
  static const UserProfile activeUser = UserProfile(
    selectedAllergenIds: <String>{
      'a-gluten',
      'a-milk',
      'a-peanuts',
      'a-tree-nuts',
      'a-sesame',
    },
    hasCompletedOnboarding: true,
    displayName: 'אביגיל בן-דוד כהן',
    productFilterLevel: ProductFilterLevel.showAll,
  );

  static final Product safeProduct = Product(
    id: 'p-safe',
    nameHe: 'חטיף אורז מלא Organic Rice Cakes בטעם מלח ים',
    barcode: '7290000000011',
    brandNameHe: 'Natural Choice',
    brandTrustScore: 0.92,
    ingredients: 'אורז מלא (98%), מלח ים, שמן חמניות',
    isKosher: true,
    allergens: <ProductAllergen>[
      ProductAllergen(
        allergenId: 'a-soy',
        allergenNameHe: 'סויה',
        severity: 'may_contain',
      ),
    ],
  );

  static final Product cautionProduct = Product(
    id: 'p-caution',
    nameHe: 'שוקולד מריר 70% Lindt Excellence עם שקדים קלויים',
    barcode: '7290000000028',
    brandNameHe: 'Lindt',
    brandTrustScore: 0.81,
    ingredients: 'מסת קקאו, סוכר, שקדים (8%), חמאת קקאו, תמצית וניל',
    isKosher: true,
    allergens: <ProductAllergen>[
      ProductAllergen(
        allergenId: 'a-milk',
        allergenNameHe: 'חלב',
        severity: 'may_contain',
      ),
      ProductAllergen(
        allergenId: 'a-peanuts',
        allergenNameHe: 'בוטנים',
        severity: 'may_contain',
      ),
    ],
  );

  static final Product avoidProduct = Product(
    id: 'p-avoid',
    nameHe: 'עוגיות חמאה Butter Cookies במילוי קרם בוטנים וטחינה',
    barcode: '7290000000035',
    brandNameHe: 'מאפיית השף',
    brandTrustScore: 0.64,
    ingredients: 'קמח חיטה, חמאה (20%), סוכר, חמאת בוטנים, טחינה, ביצים',
    allergens: <ProductAllergen>[
      ProductAllergen(
        allergenId: 'a-gluten',
        allergenNameHe: 'גלוטן',
        severity: 'contains',
      ),
      ProductAllergen(
        allergenId: 'a-milk',
        allergenNameHe: 'חלב',
        severity: 'contains',
      ),
      ProductAllergen(
        allergenId: 'a-peanuts',
        allergenNameHe: 'בוטנים',
        severity: 'contains',
      ),
      ProductAllergen(
        allergenId: 'a-sesame',
        allergenNameHe: 'שומשום',
        severity: 'contains',
      ),
      ProductAllergen(
        allergenId: 'a-eggs',
        allergenNameHe: 'ביצים',
        severity: 'contains',
      ),
    ],
  );

  /// Seeds the home feed: avoid (newest), caution, safe — 20 min, 3 h and
  /// 1 day before [now].
  static Future<void> seedScanHistory(DateTime now) async {
    await ScanHistoryService.record(
      safeProduct,
      activeUser,
      now: now.subtract(const Duration(days: 1)),
    );
    await ScanHistoryService.record(
      cautionProduct,
      activeUser,
      now: now.subtract(const Duration(hours: 3)),
    );
    await ScanHistoryService.record(
      avoidProduct,
      activeUser,
      now: now.subtract(const Duration(minutes: 20)),
    );
  }

  static const PendingReview pendingReview = PendingReview(
    id: 'r-1',
    productId: 'p-review',
    productName: 'משקה שיבולת שועל Oatly Barista ללא תוספת סוכר',
    brandName: 'Oatly',
    categoryLabel: 'חלב ומשקאות',
    contributorNote:
        'צילמתי את רשימת הרכיבים בסניף. כתוב "עלול להכיל אגוזים" בתחתית האריזה.',
    allergenReports: <AllergenReport>[
      AllergenReport(allergen: gluten, status: AllergenReportStatus.contains),
      AllergenReport(
        allergen: treeNuts,
        status: AllergenReportStatus.mayContain,
      ),
      AllergenReport(allergen: milk, status: AllergenReportStatus.absent),
      AllergenReport(allergen: soy, status: AllergenReportStatus.absent),
    ],
  );

  static const List<PendingReview> reviewQueue = <PendingReview>[
    pendingReview,
    PendingReview(
      id: 'r-2',
      productId: 'p-review-2',
      productName: 'חומוס אסלי',
      brandName: 'צבר',
      categoryLabel: 'ממרחים',
    ),
  ];

  static const List<PastContribution> pastContributions = <PastContribution>[
    PastContribution(
      productId: 'p-c1',
      productName: 'יוגורט יווני 5%',
      outcome: ContributionOutcome.approved,
    ),
    PastContribution(
      productId: 'p-c2',
      productName: 'גרנולה Crunchy Nuts',
      outcome: ContributionOutcome.pending,
    ),
    PastContribution(
      productId: 'p-c3',
      productName: 'טחינה גולמית',
      outcome: ContributionOutcome.rejected,
    ),
  ];
}
```

- [ ] **Step 7: Write the Home golden test `app/test/goldens/home_dashboard_golden_test.dart`**

```dart
@Tags(<String>['golden'])
library;

import 'package:app/screens/main_container.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/golden_fixtures.dart';
import 'support/golden_harness.dart';

/// Home dashboard (`home-dashboard.md`) inside the real [MainContainer]
/// chrome. The Scan tab's `SearchScanScreen` is mounted (IndexedStack) — its
/// laser is frozen by the harness's E2E services, so settling never hangs.
void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    PackageInfo.setMockInitialValues(
      appName: 'app',
      packageName: 'com.example.app',
      version: '1.0.0',
      buildNumber: '1',
      buildSignature: '',
    );
    await GoldenFixtures.seedScanHistory(goldenNow);
  });

  Widget home() => MainContainer(
        userProfile: GoldenFixtures.activeUser,
        allergens: GoldenFixtures.catalog,
        onProfileUpdated: (_) {},
      );

  for (final variant in GoldenVariant.matrix) {
    goldenTest('home dashboard ${variant.suffix}', (tester) async {
      await pumpGolden(tester, home(), variant: variant);
      await expectGolden('home', 'populated', variant);
    });
  }
}
```

- [ ] **Step 8: Run it to verify it fails (no baselines yet)**

Run: `env -C /home/maortz/code/allergy-detector/app flutter test test/goldens/home_dashboard_golden_test.dart`
Expected: FAIL, 4 tests, each with a message containing `Could not be compared against non-existent file` for `images/home__populated__…png`. There must be **no** "A tag was used that wasn't specified in dart_test.yaml" warning, which proves Step 3 took effect. A `pumpAndSettle timed out` error means the harness is not installing `E2EAppServices`; fix that and do not proceed.

- [ ] **Step 9: Generate the baselines**

Run: `env -C /home/maortz/code/allergy-detector/app flutter test --update-goldens test/goldens/home_dashboard_golden_test.dart`
Expected: `+4: All tests passed!`, and 4 PNGs in `app/test/goldens/images/`: `home__populated__{light,dark}__{phone,wide}.png`.

- [ ] **Step 10: Eyeball one baseline**

Open `/home/maortz/code/allergy-detector/app/test/goldens/images/home__populated__light__phone.png` with the Read tool. Expected:
- Hebrew greeting `בוקר טוב,` and the name `אביגיל בן-דוד כהן` render in real glyphs, not boxes.
- Material icons render (shield, scanner, bottom-nav icons).
- Five allergen chips appear.
- Activity rows show the status badges `הימנע` / `זהירות` / `בטוח` with `לפני 20 דקות` / `לפני 3 שעות`.
- The FAB `סריקה` has a soft shadow, not a black outline.

If any of these is wrong, fix the harness/bootstrap before continuing.

- [ ] **Step 11: Re-run without the flag to verify it passes**

Run: `env -C /home/maortz/code/allergy-detector/app flutter test test/goldens/home_dashboard_golden_test.dart`
Expected: `+4: All tests passed!`

- [ ] **Step 12: Analyze**

Run: `env -C /home/maortz/code/allergy-detector/app flutter analyze lib test`
Expected: `No issues found!`

- [ ] **Step 13: Commit (plan + infra + home goldens)**

Run, one command per call:
- `git -C /home/maortz/code/allergy-detector add app/dart_test.yaml app/.gitignore app/test/goldens docs/superpowers/plans/2026-12-08-issue-436-golden-infra.md`
- `git -C /home/maortz/code/allergy-detector status --short`: confirm `.claude/jobs/` is **not** staged and no `failures/` path is staged.
- `git -C /home/maortz/code/allergy-detector commit -m "test(goldens): golden-image harness, fixtures and Home dashboard goldens (#436)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

---

### Task 2: Product details goldens (Safe / Caution / Avoid)

**Files:**
- Create: `app/test/goldens/product_details_golden_test.dart`

**Interfaces:**
- Consumes: `goldenTest`, `pumpGolden`, `expectGolden`, `GoldenVariant.matrix` (Task 1); `GoldenFixtures.safeProduct/cautionProduct/avoidProduct/activeUser/catalog`; `ProductDetailsScreen({required Product product, required UserProfile userProfile, List<Allergen> allergenCatalog})`; `UserProfile.statusFor(Product) → AllergenStatus`.

- [ ] **Step 1: Write the test**

```dart
@Tags(<String>['golden'])
library;

import 'package:app/models/allergen.dart';
import 'package:app/models/product.dart';
import 'package:app/screens/product_details.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/golden_fixtures.dart';
import 'support/golden_harness.dart';

/// Product details in each verdict state (`product-details-safe.md`,
/// `product-details-caution.md`, `product-details-avoid.md`).
void main() {
  setUp(() {
    // The favorite toggle reads SharedPreferences on mount.
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  final products = <AllergenStatus, Product>{
    AllergenStatus.safe: GoldenFixtures.safeProduct,
    AllergenStatus.caution: GoldenFixtures.cautionProduct,
    AllergenStatus.avoid: GoldenFixtures.avoidProduct,
  };

  for (final MapEntry(key: status, value: product) in products.entries) {
    test('fixture ${product.id} resolves to ${status.name}', () {
      expect(GoldenFixtures.activeUser.statusFor(product), status);
    });

    for (final variant in GoldenVariant.matrix) {
      goldenTest('product details ${status.name} ${variant.suffix}',
          (tester) async {
        await pumpGolden(
          tester,
          ProductDetailsScreen(
            product: product,
            userProfile: GoldenFixtures.activeUser,
            allergenCatalog: GoldenFixtures.catalog,
          ),
          variant: variant,
        );
        await expectGolden('product_details', status.name, variant);
      });
    }
  }
}
```

- [ ] **Step 2: Run it to verify the goldens fail and the fixture checks pass**

Run: `env -C /home/maortz/code/allergy-detector/app flutter test test/goldens/product_details_golden_test.dart`
Expected: 3 `fixture … resolves to …` tests PASS. 12 golden tests FAIL with `Could not be compared against non-existent file`.

- [ ] **Step 3: Generate the baselines**

Run: `env -C /home/maortz/code/allergy-detector/app flutter test --update-goldens test/goldens/product_details_golden_test.dart`
Expected: `+15: All tests passed!`, and 12 PNGs `product_details__{safe,caution,avoid}__{light,dark}__{phone,wide}.png`.

- [ ] **Step 4: Eyeball `product_details__avoid__light__phone.png`**

Expected: a red `הימנע – מכיל אלרגנים` banner, the no-image placeholder `אין תמונה זמינה`, the bidi name `עוגיות חמאה Butter Cookies במילוי קרם בוטנים וטחינה`, and the `אלרגנים שזוהו` chips.

- [ ] **Step 5: Re-run without the flag**

Run: `env -C /home/maortz/code/allergy-detector/app flutter test test/goldens/product_details_golden_test.dart`
Expected: `+15: All tests passed!`

- [ ] **Step 6: Commit**

- `git -C /home/maortz/code/allergy-detector add app/test/goldens`
- `git -C /home/maortz/code/allergy-detector commit -m "test(goldens): product details Safe/Caution/Avoid goldens (#436)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

---

### Task 3: Onboarding allergen-selection goldens (0 and 2 selected)

**Files:**
- Create: `app/test/goldens/onboarding_golden_test.dart`

**Interfaces:**
- Consumes: harness (Task 1); `GoldenFixtures.newUser/twoSelected/catalog`; `OnboardingScreen({required List<Allergen> allergens, required UserProfile userProfile, required ValueChanged<UserProfile> onProfileUpdated})`.

- [ ] **Step 1: Write the test**

```dart
@Tags(<String>['golden'])
library;

import 'package:app/models/user_profile.dart';
import 'package:app/screens/onboarding_screen.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/golden_fixtures.dart';
import 'support/golden_harness.dart';

/// Onboarding step 1, allergen selection, with 0 and 2 allergens selected.
void main() {
  const states = <String, UserProfile>{
    'none_selected': GoldenFixtures.newUser,
    'two_selected': GoldenFixtures.twoSelected,
  };

  for (final MapEntry(key: state, value: profile) in states.entries) {
    for (final variant in GoldenVariant.matrix) {
      goldenTest('onboarding $state ${variant.suffix}', (tester) async {
        await pumpGolden(
          tester,
          OnboardingScreen(
            allergens: GoldenFixtures.catalog,
            userProfile: profile,
            onProfileUpdated: (_) {},
          ),
          variant: variant,
        );
        await expectGolden('onboarding', state, variant);
      });
    }
  }
}
```

- [ ] **Step 2: Run it to verify it fails**

Run: `env -C /home/maortz/code/allergy-detector/app flutter test test/goldens/onboarding_golden_test.dart`
Expected: 8 FAIL with `Could not be compared against non-existent file`. A `RenderFlex overflowed` error at 1024×768 would be a real layout bug. In that case STOP and report it; do not change app code in this issue.

- [ ] **Step 3: Generate the baselines**

Run: `env -C /home/maortz/code/allergy-detector/app flutter test --update-goldens test/goldens/onboarding_golden_test.dart`
Expected: `+8: All tests passed!`, and 8 PNGs `onboarding__{none_selected,two_selected}__{light,dark}__{phone,wide}.png`.

- [ ] **Step 4: Eyeball `onboarding__two_selected__light__phone.png`**

Expected: `בחרו אלרגנים (2 נבחרו)`; the `גלוטן` and `בוטנים` cards are selected (check badge); `המשך` is enabled (primary fill). The 192-px hero renders as a **solid black block**. This is correct: `assets/images/onboarding_hero.jpg` is a 1×1 black JPEG placeholder, and precaching proves the asset really rendered. Record it as an observation for the PR (Task 6). Do not fix it.

- [ ] **Step 5: Re-run without the flag**

Run: `env -C /home/maortz/code/allergy-detector/app flutter test test/goldens/onboarding_golden_test.dart`
Expected: `+8: All tests passed!`

- [ ] **Step 6: Commit**

- `git -C /home/maortz/code/allergy-detector add app/test/goldens`
- `git -C /home/maortz/code/allergy-detector commit -m "test(goldens): onboarding allergen-selection goldens (#436)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

---

### Task 4: Community review goldens (phone single column, wide two-column bento)

**Files:**
- Create: `app/test/goldens/community_review_golden_test.dart`

**Interfaces:**
- Consumes: harness (Task 1); `GoldenFixtures.reviewQueue/pastContributions`; `CommunityReviewScreen({required List<PendingReview> queue, List<PastContribution> pastContributions})` (const constructor).

- [ ] **Step 1: Write the test**

```dart
@Tags(<String>['golden'])
library;

import 'package:app/screens/community_review_screen.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/golden_fixtures.dart';
import 'support/golden_harness.dart';

/// Community review: single column on phone, the two-column bento at wide
/// (≥ `AppBreakpoints.twoColumn`).
void main() {
  for (final variant in GoldenVariant.matrix) {
    goldenTest('community review ${variant.suffix}', (tester) async {
      await pumpGolden(
        tester,
        const CommunityReviewScreen(
          queue: GoldenFixtures.reviewQueue,
          pastContributions: GoldenFixtures.pastContributions,
        ),
        variant: variant,
      );
      await expectGolden('community_review', 'queue', variant);
    });
  }
}
```

- [ ] **Step 2: Run it to verify it fails**

Run: `env -C /home/maortz/code/allergy-detector/app flutter test test/goldens/community_review_golden_test.dart`
Expected: 4 FAIL with `Could not be compared against non-existent file`.

- [ ] **Step 3: Generate the baselines**

Run: `env -C /home/maortz/code/allergy-detector/app flutter test --update-goldens test/goldens/community_review_golden_test.dart`
Expected: `+4: All tests passed!`, and 4 PNGs `community_review__queue__{light,dark}__{phone,wide}.png`.

- [ ] **Step 4: Eyeball `community_review__queue__dark__wide.png`**

Expected: two columns (product card on the visual left, allergen tiles `מכיל בוודאות` / `עשוי להכיל` / `לא מכיל` on the right), `2 נותרו`, and the contributor note in italic Hebrew. The phone variants are single column.

- [ ] **Step 5: Prove failure output is findable and shadows are restored after a failure (Review Focus #2)**

Run, one per call:
- `cp /home/maortz/code/allergy-detector/app/test/goldens/images/community_review__queue__light__phone.png /home/maortz/code/allergy-detector/app/test/goldens/images/community_review__queue__dark__phone.png`
- `env -C /home/maortz/code/allergy-detector/app flutter test test/goldens/community_review_golden_test.dart`. Expected: exit 1. **Only** `community review dark__phone` fails, with `Pixel test failed` and `Failure feedback can be found at /home/maortz/code/allergy-detector/app/test/goldens/failures`. The other 3 pass. A `debugDisableShadows` invariant error in later tests would mean the `finally` is broken.
- `ls /home/maortz/code/allergy-detector/app/test/goldens/failures`. Expected: `community_review__queue__dark__phone_{isolatedDiff,maskedDiff,masterImage,testImage}.png`.
- `git -C /home/maortz/code/allergy-detector status --short --ignored app/test/goldens/failures`. Expected: the line starts with `!!` (ignored).
- `rm -r /home/maortz/code/allergy-detector/app/test/goldens/failures`
- `env -C /home/maortz/code/allergy-detector/app flutter test --update-goldens test/goldens/community_review_golden_test.dart`. This restores the correct baseline; rendering is deterministic.

- [ ] **Step 6: Re-run without the flag**

Run: `env -C /home/maortz/code/allergy-detector/app flutter test test/goldens/community_review_golden_test.dart`
Expected: `+4: All tests passed!`
Then: `git -C /home/maortz/code/allergy-detector status --short app/test/goldens`. Expected: only the new test file and the 4 new PNGs are untracked, with no modified PNGs.

- [ ] **Step 7: Commit**

- `git -C /home/maortz/code/allergy-detector add app/test/goldens`
- `git -C /home/maortz/code/allergy-detector commit -m "test(goldens): community review phone/wide goldens (#436)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

---

### Task 5: CI exclusion, docs and CLAUDE.md

**Files:**
- Modify: `.github/workflows/ci.yml` (the `Test` step in job `build`, currently `run: flutter test`)
- Create: `docs/testing/goldens.md`
- Modify: `CLAUDE.md` (the `## Commands` code block, plus one bullet in `## Operational notes`)

- [ ] **Step 1: Exclude goldens from the blocking CI Test step**

In `.github/workflows/ci.yml`, replace:

```yaml
      - name: Test
        run: flutter test
```

with:

```yaml
      # Golden-image tests (tag `golden`, issue #436) are Linux-baseline
      # visual regressions; they run locally and get their own non-blocking
      # job in #440. Every other test stays blocking here.
      - name: Test
        run: flutter test --exclude-tags golden
```

Change nothing else in the workflow: the `E2E mode` step, `ios` and `apk` jobs stay as they are.

- [ ] **Step 2: Verify the exclusion locally**

Run: `env -C /home/maortz/code/allergy-detector/app flutter test --exclude-tags golden --reporter=failures-only`
Expected: ends with `All other tests passed!`. The pass count equals the full-suite count minus the 31 golden-tagged tests (28 goldens + 3 fixture checks).

- [ ] **Step 3: Write `docs/testing/goldens.md`**

Required sections and content. The values are fixed; the wording is yours.
1. **Purpose**: host-side visual regression for screens (#436, epic #425). Not device screenshots (#439).
2. **Decisions**: the full "Decisions" table from this plan, including the tooling justification (plain `matchesGoldenFile` vs `alchemist`) and the "Direction: RTL only" row.
3. **Layout & naming**: `app/test/goldens/*_golden_test.dart`, `support/golden_harness.dart`, `support/golden_fixtures.dart`, PNGs `images/<screen>__<state>__<theme>__<size>.png`, tag `golden` in `app/dart_test.yaml`, and a list of the 28 pilot goldens grouped by screen (`flutter test --tags golden` reports 31 tests: 28 goldens + 3 fixture checks).
4. **Running** (from `app/`): `flutter test --tags golden` runs goldens only; `flutter test` runs everything including goldens; `flutter test --exclude-tags golden` matches CI.
5. **Writing a new golden**: use `goldenTest` + `pumpGolden` + `expectGolden`, iterate over `GoldenVariant.matrix`, use fixtures from `GoldenFixtures` only. No `imageUrl` (network) and no emoji. Never bypass `pumpGolden`: it installs `E2EAppServices`, which freezes the `SearchScanScreen` laser, so `pumpAndSettle` cannot hang.
6. **Updating goldens**: command `flutter test --update-goldens test/goldens/<file>` (or `--tags golden --update-goldens`).
   - **Who may update:** anyone (human or pipeline agent), only when the visual change is intended and in the PR's scope.
   - Only on Linux (dev box or the `docker/` container) with Flutter 3.47.7. Check with `flutter --version`.
   - Never update to make an unexplained diff go away.
   - **PRs that update existing goldens must show before/after images in the PR description.** Use the `*_masterImage.png` (before) and `*_testImage.png` (after) from `failures/` produced by the failing run before updating, or link GitHub's image diff for each changed PNG.
7. **Failures**: diff images in `app/test/goldens/failures/` (`_masterImage`, `_testImage`, `_isolatedDiff`, `_maskedDiff`). The directory is git-ignored. Delete it after inspecting.
8. **CI**: excluded from the blocking `Test` step via `--exclude-tags golden`. #440 adds a non-blocking goldens job on `ubuntu-latest` with the same pinned Flutter.
9. **Stability**: verified with 5 consecutive `flutter test --tags golden` runs and zero diffs (this PR).
10. **Troubleshooting**:
    - Boxes instead of glyphs: a font is not loaded; check `test/goldens/flutter_test_config.dart`.
    - `pumpAndSettle timed out`: a perpetual animation that the E2E seams do not freeze.
    - Many tiny diffs everywhere: wrong Flutter version or OS.

- [ ] **Step 4: Update `CLAUDE.md`**

In the `## Commands` bash block, after the `flutter test test/allergen_card_test.dart` line, add:

```bash
flutter test --tags golden                    # golden-image tests only (Linux + Flutter 3.47.7)
flutter test --update-goldens test/goldens/   # regenerate goldens (see docs/testing/goldens.md)
```

In `## Operational notes (learned the hard way)`, append this bullet:

```markdown
- **Golden tests (`app/test/goldens/`, tag `golden`) have their own `flutter_test_config.dart` and must go through `pumpGolden`** — it installs `E2EAppServices` (frozen Scan laser, fixed clock), which is the only reason `pumpAndSettle` is safe there. Regenerate baselines only on Linux with Flutter 3.47.7; CI's blocking Test step runs `--exclude-tags golden`. Full procedure: `docs/testing/goldens.md`.
```

- [ ] **Step 5: Commit**

- `git -C /home/maortz/code/allergy-detector add .github/workflows/ci.yml docs/testing/goldens.md CLAUDE.md`
- `git -C /home/maortz/code/allergy-detector commit -m "docs(goldens): golden procedure, CI exclusion until #440 (#436)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

---

### Task 6: Full verification and stability (5 consecutive runs)

- [ ] **Step 1:** `env -C /home/maortz/code/allergy-detector/app flutter pub get`. Expected: exit 0.
- [ ] **Step 2:** `env -C /home/maortz/code/allergy-detector/app flutter analyze lib test`. Expected: `No issues found!` (0 issues).
- [ ] **Step 3:** `env -C /home/maortz/code/allergy-detector/app flutter test --reporter=failures-only`. Expected: `All other tests passed!` (838 + 5 skipped at planning time). The expected stack traces printed by existing error-path tests are normal.
- [ ] **Steps 4–8 (stability, 5 separate calls):** run `env -C /home/maortz/code/allergy-detector/app flutter test --tags golden --reporter=failures-only` five times, each as its own tool call. Expected each time: `+31: All tests passed!`
- [ ] **Step 9:** `env -C /home/maortz/code/allergy-detector/app flutter test --tags golden --reporter=failures-only --test-randomize-ordering-seed=random`. Expected: `+31: All tests passed!` (order independence).
- [ ] **Step 10:** `git -C /home/maortz/code/allergy-detector status --short`. Expected: only `?? .claude/jobs/`. No modified PNGs and no `failures/`.
- [ ] **Step 11:** `ls /home/maortz/code/allergy-detector/app/test/goldens/images`. Expected: exactly 28 PNGs (4 home + 12 product_details + 8 onboarding + 4 community_review), none with an `__ltr` suffix.

---

### A6: Spec tracker update

**N/A.** Goldens are regression guards for the current implementation. They do not change any screen's Code, V-Spec or V-Art status in `docs/superpowers/specs/2026-05-19-stitch-screens/index.md`, because V-Art is defined as a comparison against the Stitch art via `get_screen`, which this issue does not do. Make no edit. State "A6 N/A" in the PR body.

### A7: Drift check

- [ ] `git -C /home/maortz/code/allergy-detector fetch origin`
- [ ] `git -C /home/maortz/code/allergy-detector log origin/master..HEAD --oneline`. Expected: only the 5 commits from Tasks 1–5 (subjects containing `(#436)`). If any other commit appears (concurrent agents share this working copy), STOP and return `STOPPED foreign commits on branch`. Do not push.

### A8: Push and open the PR

- [ ] `git -C /home/maortz/code/allergy-detector push -u origin agent/issue-436-golden-infra`
- [ ] Write the PR body to a scratch file **outside the repo** (e.g. your session scratchpad) with the Write tool, then run `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-436-golden-infra --title "[visual] Golden-image test infra + pilot screens (#436)" --body-file <that path>`. The body must contain:
  - `Closes #436`
  - **Summary**: harness/bootstrap/fixtures; 28 pilot goldens, all RTL (list per screen); tag `golden`; decisions table (short); CI `Test` step now `--exclude-tags golden` (non-blocking job → #440); docs at `docs/testing/goldens.md`.
  - **AC checklist**: each issue AC with how it is met. Frozen laser: Home pumps `MainContainer` with `SearchScanScreen` mounted under `E2EAppServices`. Failures: `app/test/goldens/failures/`, git-ignored. Stability: 5 consecutive runs + 1 shuffled, zero diffs. Decision: goldens run in local `flutter test`, excluded in CI.
  - **Images**: all goldens are new (no "before"). Reviewers can view them in the Files tab (GitHub renders PNGs).
  - **Observations (not fixed here; candidates for separate `bug` issues per epic #425)**:
    - `assets/images/onboarding_hero.jpg` (and `community_hero.jpg`) are 1×1 black JPEG placeholders, so onboarding shows a black 192-px block.
    - The product-details AppBar title `פרטי מוצר` renders with a wide inter-word gap.
  - **Verification**: `flutter analyze lib test`: 0 issues; `flutter test`: all passed (paste the counts); `flutter test --tags golden` ×5: 31/31 each; A6 N/A.
  - Last line: `🤖 Generated with [Claude Code](https://claude.com/claude-code)`
  - No emails or personal names.

### A9: Close out

- [ ] `gh issue comment 436 --repo Maortz/allergy-detector --body "Implementation PR: <PR URL> — golden infra + 28 pilot goldens (RTL only); CI Test step excludes the golden tag until #440."`
- [ ] `gh issue edit 436 --repo Maortz/allergy-detector --remove-label agent-in-progress`
- [ ] `git -C /home/maortz/code/allergy-detector checkout master`
