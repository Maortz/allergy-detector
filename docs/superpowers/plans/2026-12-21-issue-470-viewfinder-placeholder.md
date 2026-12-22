# Issue #470: Search-Scan Viewfinder Placeholder, Wide Overflow and SS3-SS7 Implementation Plan

> **For agentic workers:** execute this plan inline, task by task, with superpowers:executing-plans. Do NOT spawn sub-agents. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** On the Scan tab (`SearchScanScreen`), (1) the camera-off viewfinder placeholder paints a dark camera surface instead of collapsing to 0x0, (2) the viewfinder no longer grows with the screen width (1024 dp wide pushed "נסרק לאחרונה" below the fold), and (3) the spec deltas SS3, SS4, SS5 and SS7 that the code still lacks are implemented. Then `search-scan.md` §7 and the `index.md` search-scan row are corrected to match the code.

**Architecture:**
- `SearchScanScreen` keeps its structure. The scroll view loses its horizontal padding so the viewfinder can be full-bleed (SS5). Every other section is wrapped in a `_padded(...)` helper with the same 16 dp gutter.
- The viewfinder becomes a fixed `SearchScanScreen.viewfinderHeight` (320 dp) `SizedBox` with a `Stack(fit: StackFit.expand)`. The tight fit makes the placeholder fill the box (item 1). The fixed height fixes the wide overflow (item 2) and SS5.
- A private `_ViewfinderControls` widget draws the SS3 instruction pill and the SS4 torch and gallery buttons over the feed. The camera logic lives in `ScannerService`: a new `toggleTorch()` and a new `scanFromGallery()` that returns a sealed `GalleryScanResult`. The gallery picker is injectable, like `controllerFactory`.
- A private `_InfoCard` widget draws two tappable cards side by side (SS7). "טיפ בטיחות" pushes the existing `HelpTipsScreen`, and "סריקה מהירה" pushes the existing `ScanInstructionsScreen` (spec §7.3). Both screens were built in #186 and nothing links to them yet.
- Three theme-invariant `AppColorsExt` tokens are added for content over the camera: `viewfinderScrim`, `onViewfinder` and `viewfinderControl`. The viewfinder is dark in both themes, so the placeholder and the camera-error backdrop switch from `colorScheme.inverseSurface` (light in the dark theme) to the existing `cameraSurfaceUnavailable`, the same token Add Product's camera viewport uses.

**Tech Stack:** Flutter 3.47.7 / Dart, `mobile_scanner` 7.5.1 (`toggleTorch`, `analyzeImage`, `MobileScannerState.torchState`), `image_picker` 1.2.4 (already a dependency), `flutter_test` platform goldens, `gh` CLI.

**Spec:** `docs/superpowers/specs/2026-05-19-stitch-screens/search-scan.md` §2 (camera viewfinder), §4.1, §5 (flash toggled), §6 (`ScannerService` exposes `toggleTorch()` / `scanFromGallery()`), §7.3, §7.5, §7.8. Issue: `gh issue view 470 --repo Maortz/allergy-detector --comments`. Maintainer decision (2026-12-21): neither `index.md` nor `search-scan.md` §7 is authoritative. The code and tests are the source of truth: implement what is genuinely missing, then fix the wrong document.

`<repo>` below means the root of the git worktree for branch `agent/issue-470-viewfinder-placeholder`. The planner created it at `.claude/worktrees/issue-470` inside the main checkout, from `origin/master` at `b5e3a4d`. Never `cd`, and never work in the main checkout.

## Global Constraints

- ONE shell command per Bash call: no `&&`, no `;`, no pipes. Use `git -C <repo>` and `env -C <repo>/app ...`.
- Flutter binary: `$HOME/development/flutter/bin/flutter`, run from `<repo>/app`. Golden regeneration is allowed here (Linux, Flutter 3.47.7). Confirm the version first.
- **Never `pumpAndSettle` in `search_scan_screen_test.dart`.** Without an E2E scope the laser `AnimationController` repeats forever. Use `pumpWidget` plus `pump(...)` only. `pumpAndSettle` is allowed only under `E2EAppServices` (frozen laser), as `search_scan_screen_e2e_mode_test.dart` already does.
- RTL only: never add LTR test variants.
- Theme tokens only in `lib/`: `AppColors`/`context.colors`/`colorScheme`, `AppTypography`, `AppSpacing`. No raw `Color(...)`/`Colors.*`. The only literal colour values allowed are the new token definitions in `app_colors.dart`.
- Standards: logic out of widgets (torch and gallery live in `ScannerService`), `const` constructors wherever possible, nothing new to dispose (no new controllers; `ValueListenableBuilder` listens to the scanner's existing controller, which `ScannerService.dispose` already disposes), and Hebrew UI copy.
- Scope fence. Code changes go only in:
  - `app/lib/screens/search_scan_screen.dart`
  - `app/lib/services/scanner_service.dart`
  - `app/lib/theme/app_colors.dart` (additive)
  - their tests
  - `app/test/helpers/fake_scanner_controller.dart` (additive)
  - `app/test/goldens/search_scan_golden_test.dart`
  - the 8 `search_scan__*.png` goldens

  Docs changes go only in `search-scan.md` §7 and `index.md` row 2 (search-scan). Do NOT edit `search_screen.dart`, `product_details.dart`, `add_product_screen.dart`, `main_container.dart`, `help_tips_screen.dart`, `scan_instructions_screen.dart`, `settings_screen.dart`, `onboarding_screen.dart`, or any other screen's goldens: they belong to open PRs #577-#583.
- Out of scope (mention as a follow-up in the PR body only): the web `ManualBarcodeEntry` still uses `AspectRatio(1)`, so it grows the same way on wide web. Spec §2-§6 still disagree with the code in places that §7 already records (for example §4.3/§5 "row hidden when empty" vs §7.4).
- **E2E is skipped.** Do not run `scripts/e2e/run.sh`, `just e2e*`, or anything that touches the local or hosted Supabase stack. The PR body must say "E2E not run (shared local stack off-limits)".
- Every commit message ends with exactly `Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>`. Verify with `git -C <repo> log -1 --format=%B` after each commit and before pushing.
- Never merge, approve, force-push, or push to `master`. Push only with `git -C <repo> push -u origin agent/issue-470-viewfinder-placeholder`. Never write a bare `@name` in GitHub text.
- Never write an absolute local path into committed or published text. Always write `<repo>`.

## SS Verification (code and goldens at `origin/master` `b5e3a4d`)

`index.md` row 2 (search-scan) says "V-Spec 2026-07-01: SS1–SS8 all resolved". That claim came from commit `14bed05` ("M3 UX triage — resolve ⚠ to ✓"). None of the issues it cites (#48, #49, #52, #93, #112, #134, #136, #292, #322, #323) touched SS3, SS4, SS5 or SS7. `search-scan.md` §7.8 lists SS1/SS2/SS3/SS4/SS5/SS6/SS7 as remaining. Each item checked against the code:

| Item | `index.md` row 2 | `search-scan.md` §7.8 | Code (`search_scan_screen.dart`) / goldens | Verdict |
|---|---|---|---|---|
| SS1 corners blue | resolved | remaining | `_CornerPainter` uses `context.colors.scanFrame` (`#1A8CF8` / dark `#3B9EFF`) | Done. §7.8 is wrong: mark fixed. |
| SS2 laser blue | resolved | remaining | laser `Container` uses `appColors.scanFrame` and a glow | Done. §7.8 is wrong: mark fixed. |
| SS3 instruction pill | resolved | open | Only a plain caption "הצמד את הברקוד למצלמה", drawn only when `controller == null`. No pill. Goldens: the caption sits on the page background. | **Genuinely missing: implement.** `index.md` is wrong. |
| SS4 gallery + torch | resolved | open | No buttons. `lib/` has no `toggleTorch` / `analyzeImage` call at all. | **Genuinely missing: implement.** `index.md` is wrong. |
| SS5 full-bleed ~320 pt, no heading | resolved | open | `Text('סריקת ברקוד', h3)` heading plus `AspectRatio(1)` with `ClipRRect(r16)` inside the 16 dp page padding. Wide golden: about 990 dp tall. | **Genuinely missing: implement** (this also fixes item 2). `index.md` is wrong. |
| SS6 recent header/data | resolved | remaining (typo, mock rows) | "נסרק לאחרונה" plus the `history` icon, real `ScanHistoryService` data (#322), and the §7.4 empty state | Done. §7.8 is wrong: mark fixed. |
| SS7 two info cards | resolved | open | Only a full-width, non-tappable "טיפ בטיחות". `HelpTipsScreen` / `ScanInstructionsScreen` exist (#186) but nothing in `lib/` links to them. | **Genuinely missing: implement.** `index.md` is wrong. |
| SS8 passive search | resolved | fixed 2026-06-09 | `SearchInput(readOnly: true, onTap: _openSearch)` | Done. No change. |
| Item 1 placeholder | – | – | `ColoredBox(color: inverseSurface)` with no child, a non-positioned child of a loose `Stack`, so it lays out at 0x0 and never paints | **Bug: fix with TDD.** |
| Item 2 wide overflow | – | – | `AspectRatio(1)` at full width is 992 dp tall at 1024 dp | **Bug: fix with TDD.** |

`index.md` rows 98/99 (denied / recent-empty variants) already describe the pill, the `photo_library`/flash controls and the "סריקה מהירה" card. After this change they are accurate, so leave them alone. No item needs a product decision: spec §2, §4.1, §5, §6, §7.3 and §7.5 prescribe copy, icons, placement and the `ScannerService` API.

## File Structure

| File | Change |
|---|---|
| `app/lib/theme/app_colors.dart` | Add `viewfinderScrim`, `onViewfinder` and `viewfinderControl` to `AppColorsExt`: ctor, fields, `_light`, `_dark`, `copyWith`, `lerp`. |
| `app/lib/services/scanner_service.dart` | Add the sealed `GalleryScanResult` (`GalleryScanCancelled` / `GalleryScanNoBarcode` / `GalleryScanFound`), an injectable `pickGalleryImage`, `toggleTorch()` and `scanFromGallery()`. |
| `app/lib/screens/search_scan_screen.dart` | Add the viewfinder keys and height, a full-bleed layout, a fixed-height painting viewfinder, the SS3/SS4 `_ViewfinderControls`, the SS7 `_InfoCard` row, and the `HelpTipsScreen` / `ScanInstructionsScreen` navigation. |
| `app/test/unit/theme/app_colors_ext_test.dart` | Token tests. |
| `app/test/helpers/fake_scanner_controller.dart` | Fake `toggleTorch` / `analyzeImage`. |
| `app/test/services/scanner_service_gallery_torch_test.dart` (new) | Service tests for the torch and the gallery. |
| `app/test/widgets/screens/search_scan_screen_test.dart` | Item 1/2 and SS3/SS4/SS5/SS7 widget tests. Swap the `'סריקת ברקוד'` finders for the viewfinder key. |
| `app/test/widgets/screens/search_scan_screen_e2e_mode_test.dart` | The placeholder finder switches from the removed caption to the key. |
| `app/test/goldens/search_scan_golden_test.dart` | Drop the `// divergence: #470` marker and update the doc comment. |
| `app/test/goldens/images/search_scan__*.png` (8) | Regenerated. |
| `docs/superpowers/specs/2026-05-19-stitch-screens/search-scan.md` | Update §7.3 and the §7.8 table plus its "Remaining" line. |
| `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` | Row 2 (search-scan) only. |

---

### Task 0: Preconditions

- [ ] **Step 1: Confirm the worktree and branch**

Run: `git -C <repo> status --short --branch`
Expected: `## agent/issue-470-viewfinder-placeholder`. Only this plan file is untracked.

- [ ] **Step 2: Confirm the Flutter version**

Run: `$HOME/development/flutter/bin/flutter --version`
Expected: `Flutter 3.47.7`. If it differs, do NOT regenerate goldens in Task 5. Report and stop.

- [ ] **Step 3: Install dependencies**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter pub get`
Expected: exits 0.

---

### Task 1: Viewfinder overlay colour tokens

**Files:**
- Modify: `app/lib/theme/app_colors.dart`
- Test: `app/test/unit/theme/app_colors_ext_test.dart`

- [ ] **Step 1: Write the failing test.** Append this group inside `main()` of `app/test/unit/theme/app_colors_ext_test.dart`, after the `AppColorsContext.colors` group (before the final `}`):

```dart
  group('AppColorsExt - viewfinder overlay tokens (#470)', () {
    test('are theme-invariant: the camera viewfinder is dark in both themes',
        () {
      for (final ext in [AppColorsExt.light(), AppColorsExt.dark()]) {
        expect(ext.viewfinderScrim, const Color(0x8C000000));
        expect(ext.onViewfinder, const Color(0xFFFFFFFF));
        expect(ext.viewfinderControl, const Color(0x33FFFFFF));
      }
    });

    test('copyWith and lerp carry the viewfinder tokens', () {
      const override = Color(0xFF123456);
      final base = AppColorsExt.light();
      final copy = base.copyWith(onViewfinder: override);

      expect(copy.onViewfinder, override);
      expect(copy.viewfinderScrim, base.viewfinderScrim);
      expect(copy.viewfinderControl, base.viewfinderControl);
      expect(base.lerp(copy, 1.0).onViewfinder, override);
    });
  });
```

- [ ] **Step 2: Run it and watch it fail**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/unit/theme/app_colors_ext_test.dart`
Expected: FAIL at compile time: `The getter 'viewfinderScrim' isn't defined for the type 'AppColorsExt'`.

- [ ] **Step 3: Add the tokens.** Make 7 edits in `app/lib/theme/app_colors.dart`:

(a) Constructor. Replace
```dart
    required this.onDestructiveSubtle,
  });
```
with
```dart
    required this.onDestructiveSubtle,
    required this.viewfinderScrim,
    required this.onViewfinder,
    required this.viewfinderControl,
  });
```

(b) Fields. Replace
```dart
  final Color onDestructiveSubtle;

  static const AppColorsExt _light = AppColorsExt(
```
with
```dart
  final Color onDestructiveSubtle;

  /// 55 % black pill behind text drawn over the camera viewfinder
  /// (search-scan.md §2 instruction label, SS3). Theme-invariant: the
  /// viewfinder is dark in both themes.
  final Color viewfinderScrim;

  /// Text and icons drawn over the camera viewfinder (search-scan.md §2).
  final Color onViewfinder;

  /// 20 % white circle behind the viewfinder's gallery/torch buttons
  /// (search-scan.md §2 viewfinder action buttons, SS4).
  final Color viewfinderControl;

  static const AppColorsExt _light = AppColorsExt(
```

(c) Light palette. Replace
```dart
    destructiveSubtle: Color(0xFFFCE8E6),
    onDestructiveSubtle: Color(0xFFC5221F),
  );
```
with
```dart
    destructiveSubtle: Color(0xFFFCE8E6),
    onDestructiveSubtle: Color(0xFFC5221F),
    viewfinderScrim: Color(0x8C000000),
    onViewfinder: Color(0xFFFFFFFF),
    viewfinderControl: Color(0x33FFFFFF),
  );
```

(d) Dark palette. Replace
```dart
    destructiveSubtle: Color(0xFF3B0F0A),
    onDestructiveSubtle: Color(0xFFFF6B6B),
  );
```
with
```dart
    destructiveSubtle: Color(0xFF3B0F0A),
    onDestructiveSubtle: Color(0xFFFF6B6B),
    viewfinderScrim: Color(0x8C000000),
    onViewfinder: Color(0xFFFFFFFF),
    viewfinderControl: Color(0x33FFFFFF),
  );
```

(e) `copyWith` parameters. Replace
```dart
    Color? onDestructiveSubtle,
  }) {
```
with
```dart
    Color? onDestructiveSubtle,
    Color? viewfinderScrim,
    Color? onViewfinder,
    Color? viewfinderControl,
  }) {
```

(f) `copyWith` body. Replace
```dart
      onDestructiveSubtle: onDestructiveSubtle ?? this.onDestructiveSubtle,
    );
```
with
```dart
      onDestructiveSubtle: onDestructiveSubtle ?? this.onDestructiveSubtle,
      viewfinderScrim: viewfinderScrim ?? this.viewfinderScrim,
      onViewfinder: onViewfinder ?? this.onViewfinder,
      viewfinderControl: viewfinderControl ?? this.viewfinderControl,
    );
```

(g) `lerp`. Replace
```dart
      onDestructiveSubtle:
          Color.lerp(onDestructiveSubtle, other.onDestructiveSubtle, t)!,
    );
```
with
```dart
      onDestructiveSubtle:
          Color.lerp(onDestructiveSubtle, other.onDestructiveSubtle, t)!,
      viewfinderScrim: Color.lerp(viewfinderScrim, other.viewfinderScrim, t)!,
      onViewfinder: Color.lerp(onViewfinder, other.onViewfinder, t)!,
      viewfinderControl:
          Color.lerp(viewfinderControl, other.viewfinderControl, t)!,
    );
```

- [ ] **Step 4: Run the test and watch it pass**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/unit/theme/app_colors_ext_test.dart`
Expected: all tests pass.

---

### Task 2: Items 1 and 2 and SS5: a painting, full-bleed, fixed-height viewfinder (TDD)

**Files:**
- Modify: `app/lib/screens/search_scan_screen.dart`
- Test: `app/test/widgets/screens/search_scan_screen_test.dart`, `app/test/widgets/screens/search_scan_screen_e2e_mode_test.dart`

- [ ] **Step 1: Point the existing tests at the viewfinder key.** In `app/test/widgets/screens/search_scan_screen_test.dart`, use Edit with `replace_all: true` to replace every `find.text('סריקת ברקוד')` with `find.byKey(SearchScanScreen.viewfinderKey)`. There are 6 occurrences: lines 114, 164, 204, 227, 248 and 295. The heading goes away with SS5, and the key is the stable marker for "the viewfinder is shown".

- [ ] **Step 2: Rewrite the barcode-section test.** In the same file, replace
```dart
    testWidgets('displays barcode scanning section with Hebrew text',
        (tester) async {
      await tester.pumpWidget(createWidgetUnderTest());

      expect(find.byKey(SearchScanScreen.viewfinderKey), findsOneWidget);
      // The instruction overlay only shows over the black placeholder
      // (controller == null). With a live controller it is hidden so it
      // isn't stamped over the viewfinder.
      expect(find.text('הצמד את הברקוד למצלמה'), findsNothing);
    });
```
with
```dart
    testWidgets('shows the full-bleed viewfinder without a heading (SS5)',
        (tester) async {
      await tester.pumpWidget(createWidgetUnderTest());

      expect(find.byKey(SearchScanScreen.viewfinderKey), findsOneWidget);
      expect(find.text('סריקת ברקוד'), findsNothing);
      // A live controller exists, so the camera-off placeholder is not drawn.
      expect(
        find.byKey(SearchScanScreen.viewfinderPlaceholderKey),
        findsNothing,
      );
    });
```

- [ ] **Step 3: Let the test host install an `AppServicesScope`.** Add these imports to the top of the file, keeping the `package:app/...` imports together:
```dart
import 'package:app/core/app_services.dart';
import 'package:app/core/app_services_scope.dart';
import 'package:app/e2e/e2e_app_services.dart';
import 'package:app/theme/app_colors.dart';
```
Then replace
```dart
      ProductService? productService,
      ThemeData? theme,
    }) {
      return MaterialApp(
```
with
```dart
      ProductService? productService,
      ThemeData? theme,
      AppServices? services,
    }) {
      final app = MaterialApp(
```
and replace the end of `createWidgetUnderTest`
```dart
            productService: productService,
          ),
        ),
      );
    }
```
with
```dart
            productService: productService,
          ),
        ),
      );
      // E2EAppServices has no camera (controller == null → placeholder) and
      // freezes the laser.
      return services == null
          ? app
          : AppServicesScope(services: services, child: app);
    }
```

- [ ] **Step 4: Write the failing item 1, item 2 and SS5 tests.** Insert this group right after the `'search input is read-only (taps open the search screen)'` test (before the `// Camera-permission-denied path (issue #52)` banner):

```dart
    // -------------------------------------------------------------------
    // Viewfinder layout (issue #470: items 1-2, SS5)
    // -------------------------------------------------------------------

    group('viewfinder layout (#470)', () {
      testWidgets('camera-off placeholder fills and paints the viewfinder',
          (tester) async {
        await tester.pumpWidget(
          createWidgetUnderTest(services: E2EAppServices()),
        );

        final viewfinder = find.byKey(SearchScanScreen.viewfinderKey);
        final placeholder =
            find.byKey(SearchScanScreen.viewfinderPlaceholderKey);
        expect(placeholder, findsOneWidget);
        // Before #470 the placeholder was a childless ColoredBox in a loose
        // Stack: it laid out at 0x0 and never painted.
        expect(tester.getSize(placeholder).isEmpty, isFalse);
        expect(tester.getSize(placeholder), tester.getSize(viewfinder));
      });

      testWidgets('placeholder is the dark camera surface in the dark theme',
          (tester) async {
        await tester.pumpWidget(createWidgetUnderTest(
          services: E2EAppServices(),
          theme: buildDarkAppTheme(),
        ));

        final box = tester.widget<ColoredBox>(
          find.byKey(SearchScanScreen.viewfinderPlaceholderKey),
        );
        expect(box.color, AppColorsExt.dark().cameraSurfaceUnavailable);
      });

      testWidgets('phone: full-bleed 320 dp viewfinder, no heading (SS5)',
          (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          createWidgetUnderTest(services: E2EAppServices()),
        );

        expect(
          tester.getSize(find.byKey(SearchScanScreen.viewfinderKey)),
          const Size(390, SearchScanScreen.viewfinderHeight),
        );
        expect(find.text('סריקת ברקוד'), findsNothing);
      });

      testWidgets(
          'wide: viewfinder stays 320 dp and the sections below stay in view',
          (tester) async {
        tester.view.physicalSize = const Size(1024, 768);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(createWidgetUnderTest(
          services: E2EAppServices(),
          recentScans: const [],
        ));

        expect(tester.takeException(), isNull);
        final size =
            tester.getSize(find.byKey(SearchScanScreen.viewfinderKey));
        expect(size.height, SearchScanScreen.viewfinderHeight);
        expect(size.width, 1024);
        // Before #470 the 1:1 viewfinder was ~990 dp tall here and pushed
        // the recently-scanned section below the 768 dp fold.
        expect(
          tester.getBottomLeft(find.text('נסרק לאחרונה')).dy,
          lessThan(768),
        );
        expect(
          tester.getBottomLeft(find.text('אין סריקות אחרונות')).dy,
          lessThan(768),
        );
      });
    });
```

- [ ] **Step 5: Run and watch the tests fail to compile**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/widgets/screens/search_scan_screen_test.dart`
Expected: FAIL at compile time: `Member not found: 'viewfinderKey'` / `'viewfinderPlaceholderKey'` / `'viewfinderHeight'`.

- [ ] **Step 6: Add only the keys and the height constant, so the tests fail for the right reason.** In `app/lib/screens/search_scan_screen.dart`, replace
```dart
  final ValueChanged<UserProfile>? onProfileUpdated;

  const SearchScanScreen({
```
with
```dart
  final ValueChanged<UserProfile>? onProfileUpdated;

  /// Height of the full-bleed camera viewfinder (search-scan.md §2 "~320 pt",
  /// SS5). Fixed, so wide screens keep the sections below in view (#470).
  static const double viewfinderHeight = 320;

  /// The camera viewfinder box.
  static const Key viewfinderKey = ValueKey<String>('searchScan.viewfinder');

  /// The dark placeholder painted while no camera feed exists.
  static const Key viewfinderPlaceholderKey =
      ValueKey<String>('searchScan.viewfinderPlaceholder');

  const SearchScanScreen({
```
Then attach the keys to the current widgets. Replace
```dart
        AspectRatio(
          aspectRatio: 1,
          child: ClipRRect(
```
with
```dart
        AspectRatio(
          key: SearchScanScreen.viewfinderKey,
          aspectRatio: 1,
          child: ClipRRect(
```
and replace
```dart
                else
                  ColoredBox(color: colorScheme.inverseSurface),
```
with
```dart
                else
                  ColoredBox(
                    key: SearchScanScreen.viewfinderPlaceholderKey,
                    color: colorScheme.inverseSurface,
                  ),
```

- [ ] **Step 7: Run and watch the new tests fail for the right reasons**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/widgets/screens/search_scan_screen_test.dart`
Expected: these 5 tests fail, and every older test passes:
- "camera-off placeholder fills and paints": `Size(0.0, 0.0)`.
- "dark camera surface": `Color(0xffe1e3e4)` vs `0xff111827`.
- "phone": `Size(358.0, 358.0)`.
- "wide": height `992.0`.
- "shows the full-bleed viewfinder without a heading": the `סריקת ברקוד` heading is found.

- [ ] **Step 8: Implement the layout.** In `app/lib/screens/search_scan_screen.dart`:

(a) Add the laser inset next to the laser fields. Replace
```dart
  late AnimationController _laserController;
  late Animation<double> _laserAnimation;
```
with
```dart
  late AnimationController _laserController;
  late Animation<double> _laserAnimation;

  /// Inset of the laser sweep from the viewfinder edges.
  static const double _laserInset = 20;
```

(b) Replace the whole `build` method (from `  @override\n  Widget build(BuildContext context) {` through its closing `  }` just before `  Widget _buildSearchSection() {`) with:
```dart
  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: SafeArea(
        child: SingleChildScrollView(
          // Vertical padding only: the viewfinder is full-bleed (SS5); every
          // other section applies the horizontal gutter via [_padded].
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _padded(_buildSearchSection()),
              const SizedBox(height: AppSpacing.md),
              _buildScannerSection(),
              const SizedBox(height: AppSpacing.lg),
              _padded(_buildRecentScansSection()),
              const SizedBox(height: AppSpacing.lg),
              _padded(_buildSafetyTipSection()),
              const SizedBox(height: 100),
            ],
          ),
        ),
      ),
    );
  }

  /// Applies the screen's horizontal gutter to a non-full-bleed section.
  static Widget _padded(Widget child) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
        child: child,
      );
```

(c) Replace the whole `_buildScannerSection` method (from `  Widget _buildScannerSection() {` through its closing `  }` just before the `/// Shown inside the viewfinder when [MobileScanner] reports a non-permission` doc comment) with:
```dart
  Widget _buildScannerSection() {
    if (kIsWeb) {
      return _padded(_buildManualBarcodeEntry());
    }

    if (_cameraDenied) {
      return _padded(_buildCameraPermissionDenied());
    }

    final controller = _scannerService?.controller;
    final appColors = context.colors;

    // Full-bleed, fixed-height viewfinder (search-scan.md §2/§4.1, SS5). The
    // fixed height keeps the sections below in view on wide screens, and
    // StackFit.expand makes the placeholder fill the box so it paints (#470).
    return SizedBox(
      key: SearchScanScreen.viewfinderKey,
      width: double.infinity,
      height: SearchScanScreen.viewfinderHeight,
      child: ClipRect(
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (controller != null)
              widget.mobileScannerBuilder != null
                  ? widget.mobileScannerBuilder!(
                      controller,
                      (ctx, error) {
                        onScannerError(error);
                        return _buildCameraError();
                      },
                    )
                  : MobileScanner(
                      controller: controller,
                      onDetect: _handleBarcodeScan,
                      errorBuilder: (context, error) {
                        onScannerError(error);
                        return _buildCameraError();
                      },
                      placeholderBuilder: (_) => ColoredBox(
                        color: appColors.cameraSurfaceUnavailable,
                      ),
                    )
            else
              // No camera (E2E / goldens): the dark camera surface, the same
              // in both themes, so the page never shows through.
              ColoredBox(
                key: SearchScanScreen.viewfinderPlaceholderKey,
                color: appColors.cameraSurfaceUnavailable,
                child: Center(
                  child: Icon(
                    Icons.qr_code_scanner,
                    size: 64,
                    color: appColors.iconMuted,
                  ),
                ),
              ),
            _buildCornerAccents(),
            AnimatedBuilder(
              animation: _laserAnimation,
              builder: (context, child) {
                return Positioned(
                  top: _laserInset +
                      _laserAnimation.value *
                          (SearchScanScreen.viewfinderHeight - 2 * _laserInset),
                  left: _laserInset,
                  right: _laserInset,
                  child: Container(
                    height: 2,
                    decoration: BoxDecoration(
                      color: appColors.scanFrame,
                      boxShadow: [
                        BoxShadow(
                          color: appColors.scanFrame.withValues(alpha: 0.8),
                          blurRadius: 8,
                          spreadRadius: 2,
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
```

(d) The camera-error backdrop must match the dark viewfinder. Replace the whole `_buildCameraError` method body:
```dart
  Widget _buildCameraError() {
    final colorScheme = Theme.of(context).colorScheme;
    return ColoredBox(
      color: colorScheme.inverseSurface,
      child: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.error_outline,
              color: colorScheme.onInverseSurface,
              size: 48,
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              'שגיאת מצלמה',
              style: AppTypography.bodyMd.copyWith(
                color: colorScheme.onInverseSurface,
              ),
            ),
          ],
        ),
      ),
    );
  }
```
with
```dart
  Widget _buildCameraError() {
    final appColors = context.colors;
    return ColoredBox(
      color: appColors.cameraSurfaceUnavailable,
      child: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.error_outline,
              color: appColors.onViewfinder,
              size: 48,
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              'שגיאת מצלמה',
              style: AppTypography.bodyMd.copyWith(
                color: appColors.onViewfinder,
              ),
            ),
          ],
        ),
      ),
    );
  }
```

The old caption "הצמד את הברקוד למצלמה" is gone. The SS3 pill replaces it in Task 3.

- [ ] **Step 9: Update the E2E-mode marker.** In `app/test/widgets/screens/search_scan_screen_e2e_mode_test.dart`, replace
```dart
    // The placeholder text shows only when no scanner controller exists.
    expect(find.text('הצמד את הברקוד למצלמה'), findsOneWidget);
```
with
```dart
    // The dark placeholder is drawn only when no scanner controller exists.
    expect(
      find.byKey(SearchScanScreen.viewfinderPlaceholderKey),
      findsOneWidget,
    );
```

- [ ] **Step 10: Run both files and watch them pass**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/widgets/screens/search_scan_screen_test.dart test/widgets/screens/search_scan_screen_e2e_mode_test.dart`
Expected: all tests pass.

---

### Task 3: SS3 instruction pill and SS4 gallery and torch buttons (TDD)

**Files:**
- Modify: `app/lib/services/scanner_service.dart`, `app/lib/screens/search_scan_screen.dart`, `app/test/helpers/fake_scanner_controller.dart`
- Create: `app/test/services/scanner_service_gallery_torch_test.dart`
- Test: `app/test/widgets/screens/search_scan_screen_test.dart`

- [ ] **Step 1: Teach the fake controller the torch and image analysis.** In `app/test/helpers/fake_scanner_controller.dart`, replace
```dart
  int startCalls = 0;
  int stopCalls = 0;
  bool disposed = false;
```
with
```dart
  int startCalls = 0;
  int stopCalls = 0;
  bool disposed = false;

  /// [toggleTorch] calls; [toggleTorchError] is thrown when set.
  int toggleTorchCalls = 0;
  Object? toggleTorchError;

  /// [analyzeImage] records [analyzedPath], throws [analyzeError] when set,
  /// else returns [analyzeResult].
  String? analyzedPath;
  BarcodeCapture? analyzeResult;
  Object? analyzeError;

  @override
  Future<void> toggleTorch() async {
    toggleTorchCalls++;
    final error = toggleTorchError;
    if (error != null) throw error;
  }

  @override
  Future<BarcodeCapture?> analyzeImage(
    String path, {
    List<BarcodeFormat> formats = const <BarcodeFormat>[],
  }) async {
    analyzedPath = path;
    final error = analyzeError;
    if (error != null) throw error;
    return analyzeResult;
  }
```

- [ ] **Step 2: Write the failing service tests.** Create `app/test/services/scanner_service_gallery_torch_test.dart`:
```dart
import 'package:app/services/camera_session_coordinator.dart';
import 'package:app/services/scanner_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../helpers/fake_scanner_controller.dart';

/// Issue #470 (search-scan SS4): the viewfinder's torch and gallery buttons
/// delegate to [ScannerService]; the widget holds no camera logic.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeScannerController controller;
  setUp(() => controller = FakeScannerController());

  ScannerService serviceWith({Future<String?> Function()? pick}) =>
      ScannerService(
        coordinator: CameraSessionCoordinator(),
        controllerFactory: () => controller,
        pickGalleryImage: pick ?? () async => null,
      );

  group('toggleTorch', () {
    test('is a no-op before initialize (no controller)', () async {
      await serviceWith().toggleTorch();
      expect(controller.toggleTorchCalls, 0);
    });

    test('forwards to the controller', () async {
      final service = serviceWith();
      await service.initialize();
      await service.toggleTorch();
      expect(controller.toggleTorchCalls, 1);
    });

    test('swallows controller errors (e.g. not attached yet)', () async {
      controller.toggleTorchError = const MobileScannerException(
        errorCode: MobileScannerErrorCode.controllerUninitialized,
      );
      final service = serviceWith();
      await service.initialize();
      await expectLater(service.toggleTorch(), completes);
      expect(controller.toggleTorchCalls, 1);
    });
  });

  group('scanFromGallery', () {
    test('without a camera session it never opens the picker', () async {
      var picks = 0;
      final service = serviceWith(pick: () async {
        picks++;
        return 'gallery/barcode.jpg';
      });
      expect(await service.scanFromGallery(), isA<GalleryScanCancelled>());
      expect(picks, 0);
    });

    test('a cancelled pick is GalleryScanCancelled', () async {
      final service = serviceWith(pick: () async => null);
      await service.initialize();
      expect(await service.scanFromGallery(), isA<GalleryScanCancelled>());
      expect(controller.analyzedPath, isNull);
    });

    test('reads the barcode from the picked image', () async {
      controller.analyzeResult = const BarcodeCapture(
        barcodes: [Barcode(rawValue: '7290000000001')],
      );
      final service = serviceWith(pick: () async => 'gallery/barcode.jpg');
      await service.initialize();

      final result = await service.scanFromGallery();

      expect(
        result,
        isA<GalleryScanFound>()
            .having((r) => r.barcode, 'barcode', '7290000000001'),
      );
      expect(controller.analyzedPath, 'gallery/barcode.jpg');
    });

    test('an image without a barcode is GalleryScanNoBarcode', () async {
      final service = serviceWith(pick: () async => 'gallery/barcode.jpg');
      await service.initialize();
      expect(await service.scanFromGallery(), isA<GalleryScanNoBarcode>());
    });

    test('an unsupported analysis is GalleryScanNoBarcode, not a crash',
        () async {
      controller.analyzeError = UnsupportedError('no image analysis');
      final service = serviceWith(pick: () async => 'gallery/barcode.jpg');
      await service.initialize();
      expect(await service.scanFromGallery(), isA<GalleryScanNoBarcode>());
    });
  });
}
```

- [ ] **Step 3: Run it and watch it fail**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/services/scanner_service_gallery_torch_test.dart`
Expected: FAIL at compile time: `No named parameter with the name 'pickGalleryImage'` / `GalleryScanCancelled` isn't a type.

- [ ] **Step 4: Implement the service API.** In `app/lib/services/scanner_service.dart`:

(a) Replace the imports
```dart
import 'package:flutter/foundation.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:permission_handler/permission_handler.dart';

import 'camera_session_coordinator.dart';
```
with
```dart
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:image_picker/image_picker.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:permission_handler/permission_handler.dart';

import 'camera_session_coordinator.dart';

/// Outcome of [ScannerService.scanFromGallery] (search-scan.md §2, SS4).
sealed class GalleryScanResult {
  const GalleryScanResult();
}

/// The user closed the picker, or there is no camera session.
final class GalleryScanCancelled extends GalleryScanResult {
  const GalleryScanCancelled();
}

/// The picked image holds no readable barcode, or this device cannot analyse
/// images (e.g. the iOS Simulator).
final class GalleryScanNoBarcode extends GalleryScanResult {
  const GalleryScanNoBarcode();
}

/// A barcode was read from the picked image.
final class GalleryScanFound extends GalleryScanResult {
  const GalleryScanFound(this.barcode);

  final String barcode;
}
```

(b) Replace the constructor and the factory field
```dart
  ScannerService({
    CameraSessionCoordinator? coordinator,
    MobileScannerController Function()? controllerFactory,
  })  : _coordinator = coordinator ?? CameraSessionCoordinator.instance,
        _controllerFactory = controllerFactory ?? _defaultControllerFactory;

  final CameraSessionCoordinator _coordinator;
  final MobileScannerController Function() _controllerFactory;
```
with
```dart
  ScannerService({
    CameraSessionCoordinator? coordinator,
    MobileScannerController Function()? controllerFactory,
    Future<String?> Function()? pickGalleryImage,
  })  : _coordinator = coordinator ?? CameraSessionCoordinator.instance,
        _controllerFactory = controllerFactory ?? _defaultControllerFactory,
        _pickGalleryImage = pickGalleryImage ?? _defaultPickGalleryImage;

  final CameraSessionCoordinator _coordinator;
  final MobileScannerController Function() _controllerFactory;

  /// Returns the file path of a gallery photo, or null when cancelled.
  /// Injectable so tests never open the platform picker.
  final Future<String?> Function() _pickGalleryImage;

  static Future<String?> _defaultPickGalleryImage() async =>
      (await ImagePicker().pickImage(source: ImageSource.gallery))?.path;
```

(c) Insert these two methods right before the `/// Initialises the [MobileScannerController] and claims the camera.` doc comment:
```dart
  /// Toggles the live camera's torch (search-scan.md §5 "Flash toggled on").
  /// A no-op without a controller; controller errors (not attached yet,
  /// disposed) are logged, never surfaced to the button.
  Future<void> toggleTorch() async {
    final controller = _controller;
    if (controller == null) return;
    try {
      await controller.toggleTorch();
    } on MobileScannerException catch (e) {
      debugPrint('ScannerService: torch toggle failed: $e');
    }
  }

  /// Lets the user pick a gallery photo and reads a barcode from it
  /// (search-scan.md §2 gallery button, SS4). Never throws: picker and
  /// analysis failures map to [GalleryScanCancelled] / [GalleryScanNoBarcode].
  Future<GalleryScanResult> scanFromGallery() async {
    final controller = _controller;
    if (controller == null) return const GalleryScanCancelled();
    final String? path;
    try {
      path = await _pickGalleryImage();
    } on PlatformException catch (e) {
      debugPrint('ScannerService: gallery pick failed: $e');
      return const GalleryScanCancelled();
    }
    if (path == null) return const GalleryScanCancelled();
    try {
      final capture = await controller.analyzeImage(path);
      final barcode = capture?.barcodes.firstOrNull?.rawValue;
      return barcode == null
          ? const GalleryScanNoBarcode()
          : GalleryScanFound(barcode);
    } on MobileScannerBarcodeException catch (e) {
      debugPrint('ScannerService: gallery image analysis failed: $e');
      return const GalleryScanNoBarcode();
    } on UnsupportedError catch (e) {
      debugPrint('ScannerService: gallery image analysis unsupported: $e');
      return const GalleryScanNoBarcode();
    }
  }

```

- [ ] **Step 5: Run the service tests and watch them pass**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/services/scanner_service_gallery_torch_test.dart`
Expected: all 8 tests pass.

- [ ] **Step 6: Write the failing widget tests.** In `app/test/widgets/screens/search_scan_screen_test.dart`, add the imports
```dart
import 'package:app/services/camera_session_coordinator.dart';
import '../../helpers/fake_scanner_controller.dart';
```
(the second next to the existing `../../helpers/test_fixtures.dart` import). Then insert this group right after the `viewfinder layout (#470)` group:

```dart
    // -------------------------------------------------------------------
    // Viewfinder controls (issue #470: SS3 pill, SS4 gallery + torch)
    // -------------------------------------------------------------------

    group('viewfinder controls (SS3/SS4)', () {
      setUp(() => SharedPreferences.setMockInitialValues({}));

      late FakeScannerController controller;

      ScannerService controlsService() {
        controller = FakeScannerController();
        return ScannerService(
          coordinator: CameraSessionCoordinator(),
          controllerFactory: () => controller,
          pickGalleryImage: () async => 'gallery/barcode.jpg',
        );
      }

      testWidgets('instruction pill sits inside the viewfinder (SS3)',
          (tester) async {
        await tester.pumpWidget(
          createWidgetUnderTest(scannerService: controlsService()),
        );

        final pill = find.text('יש ליישר את הברקוד בתוך המסגרת');
        expect(
          find.descendant(
            of: find.byKey(SearchScanScreen.viewfinderKey),
            matching: pill,
          ),
          findsOneWidget,
        );
        expect(find.text('הצמד את הברקוד למצלמה'), findsNothing);
      });

      testWidgets('pill also shows over the camera-off placeholder',
          (tester) async {
        await tester.pumpWidget(
          createWidgetUnderTest(services: E2EAppServices()),
        );

        expect(find.text('יש ליישר את הברקוד בתוך המסגרת'), findsOneWidget);
      });

      testWidgets('torch button toggles the torch and flips its icon (SS4)',
          (tester) async {
        await tester.pumpWidget(
          createWidgetUnderTest(scannerService: controlsService()),
        );

        await tester.tap(find.byTooltip('הדלקת פנס'));
        await tester.pump();
        expect(controller.toggleTorchCalls, 1);

        // The platform reports the torch on → the button offers "off".
        controller.value =
            controller.value.copyWith(torchState: TorchState.on);
        await tester.pump();
        expect(find.byTooltip('כיבוי פנס'), findsOneWidget);
        expect(find.byIcon(Icons.flash_off), findsOneWidget);
      });

      testWidgets('a gallery barcode runs the scan lookup (SS4)',
          (tester) async {
        final productService = _FakeProductService(product: null);
        await tester.pumpWidget(createWidgetUnderTest(
          scannerService: controlsService(),
          productService: productService,
        ));
        controller.analyzeResult = const BarcodeCapture(
          barcodes: [Barcode(rawValue: '7290000000001')],
        );

        await tester.tap(find.byTooltip('סריקה מתמונה'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(controller.analyzedPath, 'gallery/barcode.jpg');
        expect(productService.lastBarcode, '7290000000001');
        expect(find.text('מוצר לא נמצא במאגר'), findsOneWidget);
      });

      testWidgets('a gallery image without a barcode shows a toast (SS4)',
          (tester) async {
        await tester.pumpWidget(
          createWidgetUnderTest(scannerService: controlsService()),
        );

        await tester.tap(find.byTooltip('סריקה מתמונה'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        expect(find.text('לא נמצא ברקוד בתמונה'), findsOneWidget);
      });
    });
```

If a gallery assertion sees the async chain unfinished, add one more `await tester.pump(const Duration(milliseconds: 100));`. Never use `pumpAndSettle` here.

- [ ] **Step 7: Run and watch the new tests fail**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/widgets/screens/search_scan_screen_test.dart`
Expected: the 5 new controls tests fail (pill text not found; `find.byTooltip('הדלקת פנס')` / `'סריקה מתמונה'` find nothing). All other tests pass.

- [ ] **Step 8: Implement the handlers.** In `app/lib/screens/search_scan_screen.dart`, insert right before the `/// Called by [MobileScanner.errorBuilder] for every camera error.` doc comment:
```dart
  /// SS4 torch button: delegates to [ScannerService.toggleTorch].
  void _toggleTorch() {
    final service = _scannerService;
    if (service != null) unawaited(service.toggleTorch());
  }

  /// SS4 gallery button: reads a barcode from a picked photo and runs it
  /// through the same lookup as a camera scan.
  Future<void> _scanFromGallery() async {
    final service = _scannerService;
    if (service == null || _scanBusy) return;
    final result = await service.scanFromGallery();
    if (!mounted) return;
    switch (result) {
      case GalleryScanFound(:final barcode):
        await _handleBarcodeScan(
          BarcodeCapture(barcodes: [Barcode(rawValue: barcode)]),
        );
      case GalleryScanNoBarcode():
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('לא נמצא ברקוד בתמונה')),
        );
      case GalleryScanCancelled():
        break;
    }
  }

```

- [ ] **Step 9: Put the controls on top of the viewfinder stack.** In `_buildScannerSection`, replace the end of the `AnimatedBuilder` and the stack
```dart
              },
            ),
          ],
        ),
      ),
    );
  }

  /// Shown inside the viewfinder when [MobileScanner] reports a non-permission
```
with
```dart
              },
            ),
            // SS3 instruction pill + SS4 gallery/torch buttons, painted over
            // the feed, the frame and the laser.
            Positioned(
              left: 0,
              right: 0,
              bottom: AppSpacing.md,
              child: _ViewfinderControls(
                controller: controller,
                onGallery: () => unawaited(_scanFromGallery()),
                onTorch: _toggleTorch,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Shown inside the viewfinder when [MobileScanner] reports a non-permission
```

- [ ] **Step 10: Add the controls widgets.** Insert these classes right before `class _CornerPainter extends CustomPainter {`:
```dart
/// SS3 instruction pill and SS4 gallery/torch buttons, drawn inside the
/// viewfinder near its bottom edge (search-scan.md §2, §4.1). Stateless: the
/// actions are the screen's, the camera logic is [ScannerService]'s.
class _ViewfinderControls extends StatelessWidget {
  const _ViewfinderControls({
    required this.controller,
    required this.onGallery,
    required this.onTorch,
  });

  /// Live controller (drives the torch icon), or null when no camera exists.
  final MobileScannerController? controller;
  final VoidCallback onGallery;
  final VoidCallback onTorch;

  @override
  Widget build(BuildContext context) {
    final appColors = context.colors;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            color: appColors.viewfinderScrim,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.pillH,
              vertical: AppSpacing.chipV,
            ),
            child: Text(
              'יש ליישר את הברקוד בתוך המסגרת',
              textAlign: TextAlign.center,
              style: AppTypography.bodyXs.copyWith(
                color: appColors.onViewfinder,
              ),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        // RTL: the first child is on the right, so torch right, gallery left
        // (search-scan.md §2).
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _buildTorchButton(),
            const SizedBox(width: AppSpacing.md),
            _ViewfinderButton(
              icon: Icons.photo_library,
              tooltip: 'סריקה מתמונה',
              onPressed: onGallery,
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildTorchButton() {
    final controller = this.controller;
    if (controller == null) {
      return _ViewfinderButton(
        icon: Icons.flash_on,
        tooltip: 'הדלקת פנס',
        onPressed: onTorch,
      );
    }
    return ValueListenableBuilder<MobileScannerState>(
      valueListenable: controller,
      builder: (context, state, _) {
        final on = state.torchState == TorchState.on;
        return _ViewfinderButton(
          icon: on ? Icons.flash_off : Icons.flash_on,
          tooltip: on ? 'כיבוי פנס' : 'הדלקת פנס',
          onPressed: onTorch,
        );
      },
    );
  }
}

/// 40 pt translucent circle button over the viewfinder (48 dp tap target).
class _ViewfinderButton extends StatelessWidget {
  const _ViewfinderButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final appColors = context.colors;
    return IconButton(
      onPressed: onPressed,
      tooltip: tooltip,
      iconSize: 24,
      icon: Icon(icon),
      style: IconButton.styleFrom(
        backgroundColor: appColors.viewfinderControl,
        foregroundColor: appColors.onViewfinder,
      ),
    );
  }
}

```

- [ ] **Step 11: Run and watch the tests pass**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/widgets/screens/search_scan_screen_test.dart test/widgets/screens/search_scan_screen_e2e_mode_test.dart test/services/scanner_service_gallery_torch_test.dart`
Expected: all tests pass. The E2E-mode test "reaches an idle frame" must still pass: the controls add no animation.

---

### Task 4: SS7 two tappable info cards (TDD)

**Files:**
- Modify: `app/lib/screens/search_scan_screen.dart`
- Test: `app/test/widgets/screens/search_scan_screen_test.dart`

- [ ] **Step 1: Write the failing tests.** Add the imports
```dart
import 'package:app/screens/help_tips_screen.dart';
import 'package:app/screens/scan_instructions_screen.dart';
```
Then insert this group right after the `viewfinder controls (SS3/SS4)` group:
```dart
    // -------------------------------------------------------------------
    // Info cards (issue #470: SS7, spec §7.3/§7.5)
    // -------------------------------------------------------------------

    group('info cards (SS7)', () {
      testWidgets('safety-tip and quick-scan cards sit side by side',
          (tester) async {
        await tester.pumpWidget(createWidgetUnderTest());

        expect(find.text('טיפ בטיחות'), findsOneWidget);
        expect(find.text('סריקה מהירה'), findsOneWidget);
        expect(find.text('החזק את הטלפון במרחק 15 ס״מ'), findsOneWidget);
        // One row; under RTL the safety tip is the right-hand card.
        final tip = tester.getTopRight(find.text('טיפ בטיחות'));
        final quick = tester.getTopRight(find.text('סריקה מהירה'));
        expect(tip.dy, quick.dy);
        expect(tip.dx, greaterThan(quick.dx));
      });

      testWidgets('safety-tip card opens HelpTipsScreen (§7.3)',
          (tester) async {
        await tester.pumpWidget(createWidgetUnderTest());

        await tester.ensureVisible(find.text('טיפ בטיחות'));
        await tester.pump();
        await tester.tap(find.text('טיפ בטיחות'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        expect(find.byType(HelpTipsScreen), findsOneWidget);
      });

      testWidgets('quick-scan card opens ScanInstructionsScreen (§7.3)',
          (tester) async {
        await tester.pumpWidget(createWidgetUnderTest());

        await tester.ensureVisible(find.text('סריקה מהירה'));
        await tester.pump();
        await tester.tap(find.text('סריקה מהירה'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        expect(find.byType(ScanInstructionsScreen), findsOneWidget);
      });
    });
```

- [ ] **Step 2: Run and watch them fail**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/widgets/screens/search_scan_screen_test.dart`
Expected: the 3 new tests fail (`סריקה מהירה` not found). All other tests pass.

- [ ] **Step 3: Implement.** In `app/lib/screens/search_scan_screen.dart`:

(a) Imports. Replace
```dart
import 'product_details.dart';
import 'search_screen.dart';
```
with
```dart
import 'help_tips_screen.dart';
import 'product_details.dart';
import 'scan_instructions_screen.dart';
import 'search_screen.dart';
```

(b) In `build`, replace `              _padded(_buildSafetyTipSection()),` with `              _padded(_buildInfoCardsSection()),`.

(c) Replace the whole `_buildSafetyTipSection` method (from `  Widget _buildSafetyTipSection() {` through its closing `  }`, the last member of `SearchScanScreenState`) with:
```dart
  /// SS7: "טיפ בטיחות" (rotating tip) and "סריקה מהירה" side by side, both
  /// tappable (search-scan.md §4.4, §7.3, §7.5).
  Widget _buildInfoCardsSection() {
    final tip = _safetyTips[_services.clock.now().day % _safetyTips.length];
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: _InfoCard(
              icon: Icons.lightbulb_outline,
              title: 'טיפ בטיחות',
              body: tip,
              onTap: () => _openInfo(const HelpTipsScreen()),
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: _InfoCard(
              icon: Icons.qr_code_scanner,
              title: 'סריקה מהירה',
              body: 'החזק את הטלפון במרחק 15 ס״מ',
              onTap: () => _openInfo(const ScanInstructionsScreen()),
            ),
          ),
        ],
      ),
    );
  }

  void _openInfo(Widget screen) {
    Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => screen),
    );
  }
```

(d) Insert the card widget right before `class _CornerPainter extends CustomPainter {`:
```dart
/// One SS7 info card: icon tile, heading and body, tappable. Keeps the
/// pre-#470 safety-tip styling (primaryContainer tint, primary icon tile).
class _InfoCard extends StatelessWidget {
  const _InfoCard({
    required this.icon,
    required this.title,
    required this.body,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String body;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(12);
    return Material(
      color: colorScheme.primaryContainer.withValues(alpha: 0.3),
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(color: colorScheme.primaryContainer),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        borderRadius: radius,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(AppSpacing.sm),
                decoration: BoxDecoration(
                  color: colorScheme.primary,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(icon, color: colorScheme.onPrimary, size: 20),
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                title,
                style: AppTypography.labelBold.copyWith(
                  color: colorScheme.primary,
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                body,
                style: AppTypography.bodySm.copyWith(
                  color: colorScheme.onSurface,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

```

- [ ] **Step 4: Run and watch the tests pass**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/widgets/screens/search_scan_screen_test.dart test/widgets/screens/search_scan_screen_e2e_mode_test.dart`
Expected: all tests pass, including "safety tip is chosen from the injected clock" (the rotating tip copy is unchanged).

- [ ] **Step 5: Run the UX/a11y guideline suite.** It mounts `SearchScanScreen` and checks 48 dp tap targets and semantic labels (the new `IconButton`s carry tooltips; the cards carry text).

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/a11y/ux_guidelines_test.dart`
Expected: all tests pass. If a search-scan check fails, fix the widget (for example, a missing tooltip). Do not add a skip.

---

### Task 5: Goldens (search-scan only)

**Files:**
- Modify: `app/test/goldens/search_scan_golden_test.dart`
- Regenerate: `app/test/goldens/images/search_scan__{populated__light__phone,populated__light__wide,populated__dark__phone,populated__dark__wide,recent_empty__light__phone,recent_empty__dark__phone,camera_denied__light__phone,camera_denied__dark__phone}.png`

- [ ] **Step 1: Drop the divergence marker and fix the doc comment.** In `app/test/goldens/search_scan_golden_test.dart`, delete the line
```dart
    // divergence: #470 viewfinder placeholder unpainted; wide viewfinder overflows; SS3-SS7.
```
and replace
```dart
/// (index 1). The camera is off on host, so the viewfinder shows the
/// inverse-surface placeholder with the frozen laser.
```
with
```dart
/// (index 1). The camera is off on host, so the full-bleed 320 dp viewfinder
/// shows the dark camera-surface placeholder, the frozen laser, the
/// instruction pill and the gallery/torch buttons (#470).
```

- [ ] **Step 2: Run the search-scan goldens before updating (expect 8 failures)**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test --tags golden test/goldens/search_scan_golden_test.dart`
Expected: all 8 cases fail with pixel diffs, because every variant shows the new viewfinder and the info-card row. The diff images go to `<repo>/app/test/goldens/failures/`.

- [ ] **Step 3: Inspect the new renders.** With the Read tool, open at least `search_scan__populated__light__phone_testImage.png`, `search_scan__populated__light__wide_testImage.png`, `search_scan__populated__dark__phone_testImage.png` and `search_scan__camera_denied__light__phone_testImage.png` in `<repo>/app/test/goldens/failures/`. Confirm:
  - The viewfinder is a dark, edge-to-edge 320 dp band with no heading.
  - The blue corners, the laser near the top, the centred QR icon, the "יש ליישר את הברקוד בתוך המסגרת" pill, and the flash (right) and gallery (left) buttons are visible.
  - On the wide render, "נסרק לאחרונה" and both cards are above the fold.
  - The cards sit side by side, and "15 ס״מ" renders with no tofu.
  - The denied render has the denied card plus both info cards.

  If anything is wrong, fix the code and repeat Step 2. Do not update.

- [ ] **Step 4: Regenerate only the search-scan goldens**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test --update-goldens test/goldens/search_scan_golden_test.dart`
Expected: exits 0.

- [ ] **Step 5: Confirm only search-scan images changed**

Run: `git -C <repo> status --short app/test/goldens/images`
Expected: exactly the 8 `search_scan__*.png` files listed above as `M`. If any other image changed, restore it with `git -C <repo> checkout -- <that file>` and find out why.

- [ ] **Step 6: Re-run without updating**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test --tags golden test/goldens/search_scan_golden_test.dart`
Expected: all pass.

- [ ] **Step 7: Delete the git-ignored diff output**

Run: `rm -r <repo>/app/test/goldens/failures`

---

### Task 6: Full verification (one command per step)

- [ ] **Step 1:** `env -C <repo>/app $HOME/development/flutter/bin/flutter pub get`. Expected: exit 0.
- [ ] **Step 2:** `env -C <repo>/app $HOME/development/flutter/bin/flutter analyze lib test integration_test`. Expected: `No issues found!`. Fix any warning (for example an unused `colorScheme` local or import) and re-run.
- [ ] **Step 3:** `env -C <repo>/app $HOME/development/flutter/bin/flutter test --exclude-tags golden`. Expected: `All tests passed!`. Record the pass count for the PR body.
- [ ] **Step 4:** `env -C <repo>/app $HOME/development/flutter/bin/flutter test --tags golden test/goldens/search_scan_golden_test.dart`. Expected: all 8 golden cases pass. Record the count.
- [ ] **Step 5:** E2E is **skipped on purpose**. Do not run the E2E runner (the shared local Supabase stack is off-limits).

---

### Task 7: Doc corrections (search-scan §7, index.md row 2)

**Files:**
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/search-scan.md`
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/index.md`

- [ ] **Step 1: §7.3.** In `search-scan.md`, replace
```markdown
### 7.3 Info-card tappability — resolved (tappable; destinations deferred)
Both info cards ("טיפ בטיחות" + "סריקה מהירה") are tappable. On tap they push a
`HelpTipsScreen` (new sub-screen, not specced in this batch — out of scope).
Until that screen exists, the cards `onTap` shows a "בקרוב" `SnackBar` toast.
```
with
```markdown
### 7.3 Info-card tappability — resolved (tappable)
Both info cards ("טיפ בטיחות" + "סריקה מהירה") are tappable. Since #470,
"טיפ בטיחות" pushes `HelpTipsScreen` and "סריקה מהירה" pushes
`ScanInstructionsScreen` (both built in #186). No "בקרוב" toast.
```

- [ ] **Step 2: §7.8 table.** Replace this block:
```markdown
| SS1 | Scan-frame corners `#1A8CF8` (blue) | `Colors.red` corners |
| SS2 | Laser line blue `#1A8CF8` gradient | red bar + red glow |
| SS3 | Instruction pill "יש ליישר את הברקוד בתוך המסגרת" on `rgba(0,0,0,0.55)` | centered plain text "הצמד את הברקוד למצלמה", no pill |
| SS4 | Two in-viewfinder buttons: `photo_library` (gallery) + `flash_on` (torch) | both absent |
| SS5 | Full-bleed viewfinder ~320 pt, no heading above it | 1:1 rounded black box with a "סריקת ברקוד" heading above |
| SS6 | Recently-scanned: single row from `SearchCache.lastScannedProduct`, `history` icon, 2-line, `chevron_left`, hidden when empty (§7.4) | header **typo "נסרק לארכונה"** (should be "נסרק לאחרונה"), `archive_outlined` icon, **2 mock rows** (`_mockRecentScans`), no chevron, always shown |
| SS7 | Two info cards side-by-side: "טיפ בטיחות" + "סריקה מהירה", tappable → "בקרוב" toast (§7.3/§7.5) | only "טיפ בטיחות" (full-width, rotating tip); "סריקה מהירה" card missing; not tappable |
```
with:
```markdown
| SS1 | Scan-frame corners `#1A8CF8` (blue) | ✅ **FIXED** — corners use `context.colors.scanFrame` (`#1A8CF8` light / `#3B9EFF` dark); confirmed in code + goldens 2026-12-21 (#470) |
| SS2 | Laser line blue `#1A8CF8` gradient | ✅ **FIXED** — laser bar + glow use `context.colors.scanFrame`; confirmed 2026-12-21 (#470) |
| SS3 | Instruction pill "יש ליישר את הברקוד בתוך המסגרת" on `rgba(0,0,0,0.55)` | ✅ **FIXED 2026-12-21 (#470)** — pill (`viewfinderScrim`, `bodyXs` in `onViewfinder`, 12×6 padding, radius 20) near the viewfinder bottom, over the live feed and the camera-off placeholder; the old "הצמד את הברקוד למצלמה" caption is gone |
| SS4 | Two in-viewfinder buttons: `photo_library` (gallery) + `flash_on` (torch) | ✅ **FIXED 2026-12-21 (#470)** — `flash_on`/`flash_off` torch button (`ScannerService.toggleTorch`, icon follows `torchState`) and `photo_library` gallery button (`ScannerService.scanFromGallery` → `analyzeImage` → same lookup as a camera scan; "לא נמצא ברקוד בתמונה" toast when the photo has no barcode); 40 pt `viewfinderControl` circles below the pill |
| SS5 | Full-bleed viewfinder ~320 pt, no heading above it | ✅ **FIXED 2026-12-21 (#470)** — full-bleed 320 dp viewfinder, no heading; the fixed height keeps "נסרק לאחרונה" in view on wide screens; with no camera it paints the dark `cameraSurfaceUnavailable` placeholder |
| SS6 | Recently-scanned: single row from `SearchCache.lastScannedProduct`, `history` icon, 2-line, `chevron_left`, hidden when empty (§7.4) | ✅ **FIXED** — header "נסרק לאחרונה" with the `history` icon, real `ScanHistoryService` data (#322), §7.4 empty state instead of hiding; confirmed 2026-12-21 (#470) |
| SS7 | Two info cards side-by-side: "טיפ בטיחות" + "סריקה מהירה", tappable → "בקרוב" toast (§7.3/§7.5) | ✅ **FIXED 2026-12-21 (#470)** — "טיפ בטיחות" (rotating tip) and "סריקה מהירה" ("החזק את הטלפון במרחק 15 ס״מ", `qr_code_scanner`) side by side, tappable per §7.3 |
```

- [ ] **Step 3: §7.8 "Remaining" line.** Replace
```markdown
**Remaining:** SS6 header typo "לארכונה"→"לאחרונה" (user-facing Hebrew bug), SS1/SS2 red→blue, SS4 (gallery + torch buttons missing), SS5 (viewfinder not full-bleed), SS7 ("סריקה מהירה" card missing). `onDetect` barcode → product lookup wired 2026-06-09 (SS spec §5 "Barcode detected" path now implemented).
```
with
```markdown
**Remaining (re-verified against code + goldens 2026-12-21, #470):** none. SS8's hint copy ("מרכיב" vs "מותג") stays a cosmetic delta. `onDetect` barcode → product lookup wired 2026-06-09 (SS spec §5 "Barcode detected" path implemented).
```

- [ ] **Step 4: `index.md` row 2, V-Spec cell.** Replace
```markdown
✓ (V-Spec 2026-07-01: SS1–SS8 all resolved — #48, #49, #52, #93, #112, #134, #136, #292, #322, #323; V-Art ✓ 2026-06-14 independently confirmed; 2026-12-03 #420:
```
with
```markdown
✓ (V-Spec 2026-07-01 marked SS1–SS8 resolved, but SS3/SS4/SS5/SS7 were still open in code; re-verified against code + goldens 2026-12-21 and implemented in #470: instruction pill, gallery + torch buttons, full-bleed 320 dp viewfinder without heading, two tappable info cards; SS1/SS2/SS6/SS8 confirmed resolved — #48, #49, #52, #93, #112, #134, #136, #292, #322, #323; 2026-12-03 #420:
```

- [ ] **Step 5: `index.md` row 2, V-Art cell.** Replace
```markdown
· golden (#437): `search_scan_golden_test.dart`, divergence #470 (#469 shell brand bar fixed; #557 brand bar white + 1 pt hairline, goldens regenerated)
```
with
```markdown
· golden (#437): `search_scan_golden_test.dart`; #470 resolved (camera-off placeholder paints the dark camera surface, wide viewfinder fixed at 320 dp, SS3/SS4/SS5/SS7; goldens regenerated); #469 shell brand bar fixed; #557 brand bar white + 1 pt hairline, goldens regenerated
```

- [ ] **Step 6: Check the docs for local paths**

Run: `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs`
Expected: no output.

---

### Task 8: Drift check, commit, push, PR, hand-off

- [ ] **Step 1:** `git -C <repo> fetch origin`
- [ ] **Step 2:** `git -C <repo> log origin/master..HEAD --oneline`. Expected: empty (nothing committed yet). Any commit that is not from this plan is a foreign commit: STOP and report `STOPPED foreign commits on branch`.
- [ ] **Step 3:** `git -C <repo> log HEAD..origin/master --oneline -- app/lib/screens/search_scan_screen.dart app/lib/services/scanner_service.dart app/lib/theme/app_colors.dart app/test/widgets/screens/search_scan_screen_test.dart app/test/goldens docs/superpowers/specs/2026-05-19-stitch-screens/search-scan.md docs/superpowers/specs/2026-05-19-stitch-screens/index.md`.
  - If it lists commits, master changed files this plan touches. Stash with `git -C <repo> stash`, then `git -C <repo> rebase origin/master`, then `git -C <repo> stash pop`.
  - Resolve any conflicts. For `index.md`, keep both sides' row edits.
  - Re-run Task 6 Steps 2-4.
  - Nothing is pushed yet, so no force-push is needed.
- [ ] **Step 4: Stage the code.** `git -C <repo> add app/lib/theme/app_colors.dart app/lib/services/scanner_service.dart app/lib/screens/search_scan_screen.dart app/test/unit/theme/app_colors_ext_test.dart app/test/helpers/fake_scanner_controller.dart app/test/services/scanner_service_gallery_torch_test.dart app/test/widgets/screens/search_scan_screen_test.dart app/test/widgets/screens/search_scan_screen_e2e_mode_test.dart app/test/goldens/search_scan_golden_test.dart app/test/goldens/images`
- [ ] **Step 5:** `git -C <repo> status --short`. Expected staged: the 10 code/test files and the 8 `search_scan__*.png`. Unstaged: the 2 spec docs. Untracked: the plan file.
- [ ] **Step 6: Commit the code.** `git -C <repo> commit -m "fix(search-scan): paint the viewfinder placeholder, keep it 320 dp wide-safe, add SS3-SS7 (#470)" -m "The camera-off placeholder now fills the viewfinder (StackFit.expand) in the dark cameraSurfaceUnavailable colour, and the full-bleed viewfinder is a fixed 320 dp, so wide screens keep the recent scans in view. Adds the instruction pill (SS3), torch and gallery buttons backed by ScannerService.toggleTorch/scanFromGallery (SS4), drops the heading (SS5) and shows the tappable safety-tip and quick-scan cards (SS7). Search-scan goldens regenerated." -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"`
- [ ] **Step 7:** `git -C <repo> log -1 --format=%B`. Expected: the last line is exactly `Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>`.
- [ ] **Step 8: Stage the docs.** `git -C <repo> add docs/superpowers/specs/2026-05-19-stitch-screens/search-scan.md docs/superpowers/specs/2026-05-19-stitch-screens/index.md docs/superpowers/plans/2026-12-21-issue-470-viewfinder-placeholder.md`
- [ ] **Step 9: Commit the docs.** `git -C <repo> commit -m "docs(search-scan): record SS1-SS8 as verified against code (#470)" -m "search-scan.md 7.3 names the info-card destinations and the 7.8 table marks SS1-SS7 fixed; index.md row 2 corrects the premature 2026-07-01 'SS1-SS8 resolved' claim and drops the #470 divergence note. Adds the #470 implementation plan." -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"`
- [ ] **Step 10:** `git -C <repo> log -1 --format=%B`. Expected: the trailer is the last line, as above.
- [ ] **Step 11: Drift check again.** First `git -C <repo> fetch origin`, then `git -C <repo> log origin/master..HEAD --oneline`. Expected: exactly the 2 commits above. Anything else: STOP and report `STOPPED foreign commits on branch`.
- [ ] **Step 12: Push.** `git -C <repo> push -u origin agent/issue-470-viewfinder-placeholder`
- [ ] **Step 13: Write the PR body.** Use the Write tool to put it in a scratchpad file (not in the repo). Content:

```markdown
Closes #470

## What changed
- **Item 1, placeholder never painted:** the camera-off `ColoredBox` sat in a loose `Stack` with no child and laid out at 0x0. The viewfinder `Stack` now uses `StackFit.expand`. The placeholder is the theme-invariant dark `cameraSurfaceUnavailable` (the same token as Add Product's camera viewport). Before, it was `inverseSurface`, which is light in the dark theme.
- **Item 2, wide overflow:** the viewfinder is a fixed 320 dp (`SearchScanScreen.viewfinderHeight`) instead of `AspectRatio(1)`, so at 1024 dp "נסרק לאחרונה" and the cards stay above the fold.
- **SS3:** the "יש ליישר את הברקוד בתוך המסגרת" pill sits over the feed and over the placeholder.
- **SS4:** the torch button (`ScannerService.toggleTorch`, `flash_on`/`flash_off` follows `torchState`) and the gallery button (`ScannerService.scanFromGallery` → `analyzeImage` → the same lookup as a camera scan; toast "לא נמצא ברקוד בתמונה").
- **SS5:** full-bleed viewfinder, with the "סריקת ברקוד" heading removed.
- **SS7:** "טיפ בטיחות" and "סריקה מהירה" side by side. Tapping them opens `HelpTipsScreen` / `ScanInstructionsScreen` (spec §7.3).
- New `AppColorsExt` tokens: `viewfinderScrim`, `onViewfinder` and `viewfinderControl`.

## SS verification (maintainer decision: code + tests are the source of truth)
| Item | Code before | Verdict |
|---|---|---|
| SS1/SS2 | `context.colors.scanFrame` | already done; §7.8 corrected |
| SS3 | plain caption, no pill | implemented |
| SS4 | no torch/gallery anywhere | implemented |
| SS5 | heading + 1:1 box | implemented |
| SS6 | real history + §7.4 empty state | already done; §7.8 corrected |
| SS7 | one non-tappable card | implemented |
| SS8 | passive search field | already done |

`index.md` row 2 claimed "SS1–SS8 all resolved" since 2026-07-01, but none of the cited issues touched SS3/4/5/7. The row and `search-scan.md` §7.3/§7.8 are corrected.

## Verification
- `flutter analyze lib test integration_test`: No issues found
- `flutter test --exclude-tags golden`: <N> passed
- `flutter test --tags golden test/goldens/search_scan_golden_test.dart`: 8/8 passed
- E2E not run (shared local stack off-limits). The torch and the gallery picker need a real device; they are covered by service and widget tests with a fake controller.

## Goldens regenerated (Linux, Flutter 3.47.7), search-scan only
`search_scan__populated__light__phone.png`, `search_scan__populated__light__wide.png`, `search_scan__populated__dark__phone.png`, `search_scan__populated__dark__wide.png`, `search_scan__recent_empty__light__phone.png`, `search_scan__recent_empty__dark__phone.png`, `search_scan__camera_denied__light__phone.png`, `search_scan__camera_denied__dark__phone.png`. Before and after: GitHub's image diff for each PNG in the "Files changed" tab.

## Follow-ups (not in this PR)
- The web `ManualBarcodeEntry` still uses `AspectRatio(1)` and grows the same way on wide web.
- `search-scan.md` §2-§6 still carry some pre-§7 wording (for example "row hidden when empty").

🤖 Generated with [Claude Code](https://claude.com/claude-code)
```
  Before saving, replace `<N>` with the real count from Task 6 Step 3.

- [ ] **Step 14: Open the PR.** `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-470-viewfinder-placeholder --title "fix(search-scan): paint the viewfinder placeholder, fix wide overflow, add SS3-SS7 (#470)" --body-file <scratch body file>`
- [ ] **Step 15: Comment on the issue.** `gh issue comment 470 --repo Maortz/allergy-detector --body "Implementation PR: <PR URL>. Verified SS3/SS4/SS5/SS7 against the code and goldens: all four were missing and are implemented there, with the placeholder and wide-overflow fixes. index.md row 2 and search-scan.md §7.3/§7.8 are corrected. E2E not run."`
- [ ] **Step 16: Release the claim.** `gh issue edit 470 --repo Maortz/allergy-detector --remove-label agent-in-progress`
- [ ] **Step 17:** Report the PR URL. Never merge or approve.

## Risks and Overlaps

- **`index.md` is edited by all of #577, #578, #579, #580 and #583.** They change other rows: settings, the 8 app-bar screens including the HelpTips/ScanInstructions rows 130/131, onboarding, row 18 (report-issue) and row 20 (nav drawer). This plan edits only row 2 (file line 26). If a sibling PR edits an adjacent line (25 or 27), git may report a conflict. Resolve it by keeping both rows' edits.
- **#580** changes `search_screen.dart` (the `SearchScreenContent` report seam) and `product_details.dart` (an optional `feedbackService` constructor parameter). This screen only constructs `SearchScreenContent(userProfile:, allergens:, onProfileUpdated:)` and `ProductDetailsScreen(product:, userProfile:, allergenCatalog:)`, and edits neither file. Optional parameters do not break these calls.
- **#578** edits `help_tips_screen.dart` and `scan_instructions_screen.dart` (app-bar titles). This plan only imports and pushes them, and the tests match by `byType`, so there is no conflict.
- **#583** edits `main_container.dart`, the host of this screen. Not touched here.
- **Device-only behaviour:** the torch and `analyzeImage` cannot run in tests. `analyzeImage` is unsupported on the iOS Simulator; it maps to the "לא נמצא ברקוד בתמונה" toast. iOS already declares `NSPhotoLibraryUsageDescription`.
- **All 8 search-scan goldens change**, including `camera_denied` (new section gap and the two-card row). No other screen's golden should change: `home_dashboard` mounts the Scan tab offstage only. Task 5 Step 5 guards this.
