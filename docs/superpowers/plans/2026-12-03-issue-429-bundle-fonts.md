# Issue #429: Bundle Fonts + Hebrew Fallback Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Ship Public Sans, Inter and a Hebrew fallback (Noto Sans Hebrew) inside the app bundle, turn off `google_fonts` runtime fetching, and load the real fonts in the test bootstrap so text renders the same on every target and in `flutter test`.

**Architecture:** `google_fonts` 6.3.3 checks the asset manifest before it tries HTTP. It matches any asset whose path, minus `.ttf`/`.otf`, ends with `<Family>-<WeightName>`, for example `PublicSans-SemiBold`. So Public Sans and Inter go under `assets:` with the exact file names it expects. Noto Sans Hebrew is a plain pubspec `fonts:` family called `NotoSansHebrew`. Every `AppTypography` style gets it through `fontFamilyFallback`, and so do both `ThemeData`s. A new `AppFonts` holder (`lib/theme/app_fonts.dart`) owns the family name, the asset paths, the OFL license registration and the `allowRuntimeFetching = false` switch. `test/flutter_test_config.dart` preloads every font before each test file runs.

**Tech Stack:** Flutter 3.47.7 stable, Dart ≥3.11, `google_fonts` 6.3.3 (pinned in `app/pubspec.lock`), `flutter_test`.

**Spec:** GitHub issue #429 (sub-issue of epic #425). Read it with `gh issue view 429 --repo Maortz/allergy-detector`. Design system: Stitch "Clinical Clarity RTL" (project `16588854804615693446`, design system `assets/8e79e3ffee874bb7962c21399a863386`, displayName "SafeScan Health"). It specifies Public Sans for headings and Inter for body/labels, and names no Hebrew face.

## Global Constraints

- **Worktree only.** All work happens in `W = /home/maortz/code/allergy-detector/.claude/worktrees/issue-429` on branch `agent/issue-429-bundle-fonts`. That branch already exists and is based on `origin/master` @ `7066d05`. Never check out a branch in `/home/maortz/code/allergy-detector`, because other agents share it.
- **One shell command per Bash call.** No `&&`, `;`, `||` or pipes. Use absolute paths, `git -C W …` and `env -C W/app flutter …`. CWD resets between calls.
- `flutter`/`dart` run from `W/app`, as in `env -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-429/app flutter test`.
- Never `pumpAndSettle` in `test/search_scan_screen_test.dart`. This plan does not touch that file.
- Font files come only from the official repos below: `uswds/public-sans`, the `rsms/inter` release, and `notofonts/notofonts.github.io` plus `google/fonts` for the Noto OFL. Every URL is pinned to a tag or commit SHA. The SIL OFL 1.1 text is committed next to each family. Downloads go to a **new empty** scratch dir and are only copied into the repo after the checksums match.
- Bundle only the weights `AppTypography` uses. **Public Sans:** 600, 700. **Inter:** 400, 500, 600. **Noto Sans Hebrew:** 400, 500, 600, 700, which covers every weight any style uses.
- Do not change the type scale, the weights or the visual design (issue: Out of Scope). Golden tests are out of scope too.
- No hard-coded colors or font sizes in `lib/` (CLAUDE.md). Use `const` wherever possible.
- Never merge PRs. Never force-push. Do not touch the `blocked` labels on #436 or #438.
- Scratch dir: `S = /tmp/claude-1000/s/190238241564/scratchpad`.
- Commit footer on every commit: `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.

## Review Focus

1. **A new or changed `AppTypography` token whose weight is not bundled** (for example Inter w700). With fetching disabled, google_fonts throws, logs an error and silently falls back. Task 2's asset test names the token that has no bundled file, and the test bootstrap's `pendingFonts()` fails loudly in every test file.
2. **A style added to `AppTypography` but not to `AppTypography.all`.** It would escape the fallback and asset assertions. The `all` map's doc comment says to add new tokens there too. Task 1 pins the count (17) so a reviewer sees the list change.
3. **Renaming a bundled file**, for example to `PublicSans_SemiBold.ttf`. google_fonts matching would silently miss it. Task 2's asset test asserts the exact `assets/fonts/google_fonts/<Family>-<Weight>.ttf` paths.
4. **Material text not styled through `AppTypography`**, such as default `Text`, AppBar titles and `main.dart`'s error screen `TextStyle(fontSize: 20)`. It must still get the Hebrew fallback. Task 3 pins `ThemeData.fontFamilyFallback` on `textTheme.bodySmall`, a slot the app never sets, for both themes.
5. **Fonts loading late in tests**, which would make layout depend on timing. Task 2's bootstrap awaits every load before `testMain()`. The real-glyph width tests measure synchronously with no pump, so they fail if any family were still loading lazily.

---

## Planning findings (verified 2026-12-03, do not re-derive)

- **Baseline.** On `origin/master` in W, `flutter test` reports **727 passed**. No `test/flutter_test_config.dart` exists yet. `google_fonts` is used only in `lib/theme/app_typography.dart`.
- **Test fonts.** Pubspec `fonts:` families are **not** loaded automatically by `flutter test`. Probe: `'שלום עולם'` at 20 px measured **180.0** wide (9 box glyphs × 20) both with `fontFamily: 'NotoSansHebrew'` and with an unknown family. After an explicit `FontLoader` load it measured **91.94**. With `AppTypography.bodyMd` (Inter → Noto fallback) it measured **92.16**. Latin `'Hello'` in Inter measured **48.2** against **100.0** in box glyphs.
- **Full suite with the bundled fonts.** With fonts bundled, the bootstrap below and `ThemeData.fontFamilyFallback` added, all 727 existing tests **still pass**. No overflow or width-assertion regressions, and `flutter analyze lib test` reports 0 issues. Layout changes are therefore not expected to break tests. If one does fail, use superpowers:systematic-debugging and fix the assertion, not the fonts.
- **Do not write a negative test** of the form "an unbundled family fails while fetching is disabled", e.g. `GoogleFonts.lato()` plus `expectLater(pendingFonts(), throws)`. google_fonts attaches a `.then` to the failing future, and that escapes as an uncaught zone error that fails the test. The probe confirmed this.
- **License registration works.** `LicenseRegistry.addLicense` plus `rootBundle.loadString` of the OFL assets is readable from a `testWidgets` test via `tester.runAsync`. The probe confirmed this.
- **Release signing.** Release APKs are signed with the debug config (`android/app/build.gradle.kts:33`), so `flutter build apk --release` works locally.
- **Concurrent PR #444** (e2e spike) adds `flutter_driver` to `dev_dependencies` in `app/pubspec.yaml`. That is a different hunk from this plan's `flutter:` section, so no conflict is expected. Its `integration_test` pumps `MyApp` without calling `main()`. That still works: google_fonts reads bundled assets first even when fetching is enabled. No other open PR touches `lib/theme`, `main.dart` or `flutter_test_config.dart`.

### Hebrew font choice: Noto Sans Hebrew (put this justification in the PR)

Clinical Clarity RTL specifies only Public Sans (headings) and Inter (body/labels) and gives no Hebrew face. Its typography principles are "clarity and legibility", "clinical authority", "exceptional legibility at small sizes" and a hierarchy built on weight steps (Regular→Bold) rather than size jumps.

- **Noto Sans Hebrew (chosen).** It is a neutral humanist sans built as a harmonized companion to Latin grotesques like Inter and Public Sans. It ships every weight the token set uses (400/500/600/700), so the weight-driven hierarchy carries over to Hebrew. It is also what Hebrew already renders in today: Android's system Hebrew font is Noto Sans Hebrew, and Flutter web (CanvasKit) fetches Noto Sans Hebrew from Google at runtime as its glyph fallback. Bundling it pins the current look and adds no visual redesign, which the issue lists as Out of Scope. It also removes the last runtime font fetch on web. The Hebrew-only static files are about 17 KB per weight. OFL 1.1, from the official Noto distribution.
- **Heebo.** Roboto-derived and fine, but a slightly more geometric and compact feel than Inter. It would visibly change Android/web Hebrew text compared with today.
- **Rubik.** Rounded terminals read as playful or friendly. That conflicts with the clinical tone, and its rounded glyphs clash with Public Sans and Inter.
- **Assistant.** Based on Source Sans and lighter in color. It has no 500 weight in older releases and is less harmonized with Inter's metrics.

### Font sources (pinned, checksums verified during planning)

| File (repo name) | Source URL | sha256 |
|---|---|---|
| `Inter-4.1.zip` → `extras/ttf/Inter-Regular.ttf` | https://github.com/rsms/inter/releases/download/v4.1/Inter-4.1.zip (zip sha256 `9883fdd4a49d4fb66bd8177ba6625ef9a64aa45899767dde3d36aa425756b11e`) | `40d692fce188e4471e2b3cba937be967878f631ad3ebbbdcd587687c7ebe0c82` |
| `Inter-Medium.ttf` | same zip, `extras/ttf/Inter-Medium.ttf` | `97ad806f526e41546d46365bb3a393145f75b7b1568913db74549ad8b8dba872` |
| `Inter-SemiBold.ttf` | same zip, `extras/ttf/Inter-SemiBold.ttf` | `78a843fade9d4612a5567302fb595b56976eb5fcebf4fea5a5912d638bafcde3` |
| `Inter-OFL.txt` | same zip, `LICENSE.txt` (renamed) | `262481e844521b326f5ecd053e59b98c8b2da78c8ee1bdbb6e8174305e54935a` |
| `PublicSans-SemiBold.ttf` | https://raw.githubusercontent.com/uswds/public-sans/v2.001/fonts/ttf/PublicSans-SemiBold.ttf | `9f537d607dc78450841dc31c401e3c4ba7a0ba7217e8b34c1be684a983806399` |
| `PublicSans-Bold.ttf` | https://raw.githubusercontent.com/uswds/public-sans/v2.001/fonts/ttf/PublicSans-Bold.ttf | `bddd96a0bcd49b292524b4beff57d770ce97482fb3f84b788959422e06b863a6` |
| `PublicSans-OFL.txt` | https://raw.githubusercontent.com/uswds/public-sans/v2.001/OFL.txt | `157a9e77f7580246e97c769490e2e977ae94399f9d30f4556015c41fe8c28bac` |
| `NotoSansHebrew-Regular.ttf` | https://raw.githubusercontent.com/notofonts/notofonts.github.io/2a83f656053d14731e6b5b1596639bffe67c5ef3/fonts/NotoSansHebrew/unhinted/ttf/NotoSansHebrew-Regular.ttf | `04272f5600d0ec816d31d0df73b23aa8d3501ea359ebe820da31c11ffcf00853` |
| `NotoSansHebrew-Medium.ttf` | …same base…`/NotoSansHebrew-Medium.ttf` | `fe7bcc05fd42905e824d07092c059d380dcd89b6fd733cca2688749a05f635a7` |
| `NotoSansHebrew-SemiBold.ttf` | …same base…`/NotoSansHebrew-SemiBold.ttf` | `e6d0059bef465781da0258d9b7631cf63c18963a016be0987e50611a1db4aa90` |
| `NotoSansHebrew-Bold.ttf` | …same base…`/NotoSansHebrew-Bold.ttf` | `dfdb3056de1f4542b888c77a1a8a750548a802e271479f56e52152423b64dde8` |
| `noto_sans_hebrew/OFL.txt` | https://raw.githubusercontent.com/google/fonts/a3ce071dcb9e6fee84b92523b8064a9eee8742ad/ofl/notosanshebrew/OFL.txt | `9b9fe028b5ba74d231659a1bbaf0ed09b11e759d1ca6a070999e16d151616b47` |

## File Structure

| Path (under `W/app/`) | Change | Responsibility |
|---|---|---|
| `assets/fonts/google_fonts/` | Create | Public Sans 600/700 and Inter 400/500/600 static TTFs with google_fonts naming, plus `PublicSans-OFL.txt` and `Inter-OFL.txt` |
| `assets/fonts/noto_sans_hebrew/` | Create | Noto Sans Hebrew 400/500/600/700 static TTFs plus `OFL.txt` |
| `pubspec.yaml` (`flutter:` section, currently lines 71–79) | Modify | Declare the google_fonts asset dir, the Noto OFL asset and the `NotoSansHebrew` `fonts:` family |
| `lib/theme/app_fonts.dart` | Create | `AppFonts`: Hebrew family name, fallback list, asset paths, license assets, `configure()` |
| `lib/theme/app_typography.dart` | Modify | Route every style through `_publicSans`/`_inter` helpers that add the Hebrew fallback; add `AppTypography.all` |
| `lib/theme/app_theme.dart` (lines 8, 134) | Modify | `fontFamilyFallback: AppFonts.fallback` on both `ThemeData`s |
| `lib/main.dart` (line 18) | Modify | Call `AppFonts.configure()` right after `ensureInitialized()` |
| `test/helpers/bundled_fonts.dart` | Create | `Future<void> loadBundledFonts()` preloads every bundled font into the test engine |
| `test/flutter_test_config.dart` | Create | Global bootstrap that awaits `loadBundledFonts()` |
| `test/unit/theme/app_fonts_test.dart` | Create | Fallback, bundled-asset, real-glyph, configure and license tests |
| `test/unit/theme/app_theme_test.dart` | Modify | Theme-level Hebrew fallback assertion |
| `docs/superpowers/plans/2026-12-03-issue-429-bundle-fonts.md` | Commit | This plan |

---

### Task 0: Baseline measurements (before any change)

**Files:** none changed.

- [ ] **Step 1: Confirm worktree state.** Run `git -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-429 status --short`. Expected: only `?? docs/superpowers/plans/2026-12-03-issue-429-bundle-fonts.md`. Then run `git -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-429 rev-parse --abbrev-ref HEAD`. Expected: `agent/issue-429-bundle-fonts`.
- [ ] **Step 2: Install dependencies.** Run `env -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-429/app flutter pub get`. Expected: `Got dependencies!`
- [ ] **Step 3: Build web (before).** Run `env -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-429/app flutter build web --release` (timeout 600000). Expected: `✓ Built build/web`.
- [ ] **Step 4: Record web size (before).** Run `du -sb /home/maortz/code/allergy-detector/.claude/worktrees/issue-429/app/build/web` and write the bytes down as `WEB_BEFORE`.
- [ ] **Step 5: Build APK (before).** Run `env -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-429/app flutter build apk --release` with `run_in_background: true`, because it can take more than 10 minutes. Wait for the completion notification. Expected: `✓ Built build/app/outputs/flutter-apk/app-release.apk`. If release fails for an environment reason, use `--debug` for both the before and after builds and say so in the PR.
- [ ] **Step 6: Record APK size (before).** Run `stat -c %s /home/maortz/code/allergy-detector/.claude/worktrees/issue-429/app/build/app/outputs/flutter-apk/app-release.apk` and write it down as `APK_BEFORE`.

### Task 1: `AppFonts` constants + Hebrew fallback on every `AppTypography` style

**Files:**
- Create: `app/lib/theme/app_fonts.dart`
- Modify: `app/lib/theme/app_typography.dart` (whole file, 72 lines)
- Test: `app/test/unit/theme/app_fonts_test.dart`

**Interfaces:**
- Produces, in `lib/theme/app_fonts.dart`, `abstract final class AppFonts` with:
  - `static const String hebrewFamily = 'NotoSansHebrew';`
  - `static const List<String> fallback = <String>[hebrewFamily];`
  - `static const List<String> hebrewFontAssets` with exactly the four entries `'assets/fonts/noto_sans_hebrew/NotoSansHebrew-Regular.ttf'`, `…-Medium.ttf`, `…-SemiBold.ttf` and `…-Bold.ttf`, in that order.
- Produces, in `lib/theme/app_typography.dart`, `static Map<String, TextStyle> get all`. It has 17 entries, keyed by getter name: `h1, h2, h3, titleMd, titleStrong, titleLg, bodyLg, bodyMd, labelMd, bodySm, labelBold, bodyMdBold, bodyXs, labelSm, labelSmBold, labelSmRegular, brandInitial`.

- [ ] **Step 1: Write the failing test** in `app/test/unit/theme/app_fonts_test.dart`. Later tasks add more groups to this file.

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:app/theme/app_fonts.dart';
import 'package:app/theme/app_typography.dart';

void main() {
  group('Hebrew fallback (issue #429)', () {
    testWidgets('AppTypography.all lists every token', (tester) async {
      expect(AppTypography.all.keys, <String>[
        'h1', 'h2', 'h3', 'titleMd', 'titleStrong', 'titleLg', 'bodyLg',
        'bodyMd', 'labelMd', 'bodySm', 'labelBold', 'bodyMdBold', 'bodyXs',
        'labelSm', 'labelSmBold', 'labelSmRegular', 'brandInitial',
      ]);
    });

    testWidgets('every AppTypography style falls back to Noto Sans Hebrew',
        (tester) async {
      for (final MapEntry(key: name, value: style)
          in AppTypography.all.entries) {
        expect(style.fontFamilyFallback, AppFonts.fallback, reason: name);
      }
      expect(AppFonts.fallback, <String>['NotoSansHebrew']);
    });

    testWidgets('copyWith keeps the Hebrew fallback', (tester) async {
      expect(
        AppTypography.bodyMd.copyWith(fontSize: 40).fontFamilyFallback,
        AppFonts.fallback,
      );
    });
  });
}
```

These use `testWidgets`, not `test`, for the same reason as `app_theme_test.dart`: google_fonts starts async loads, and those must stay inside the test zone.

- [ ] **Step 2: Run it to verify it fails.** Run `env -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-429/app flutter test test/unit/theme/app_fonts_test.dart`. Expected: compile errors saying `app_fonts.dart` and `AppTypography.all` do not exist.

- [ ] **Step 3: Implement.**
  - Create `lib/theme/app_fonts.dart` with the constants in the Interfaces block. Use a class doc comment that explains why the fallback is needed (Public Sans and Inter have no Hebrew glyphs) and that the family is declared under pubspec `fonts:`. Write `AppTypography` in backticks, not `[AppTypography]`, so there is no import just for the doc.
  - In `app_typography.dart`, add `import 'app_fonts.dart';` and two private helpers:
    - `static TextStyle _publicSans({required double fontSize, required FontWeight fontWeight, required double height})`
    - `static TextStyle _inter({…same…})`

    Each returns `GoogleFonts.publicSans(...)` or `GoogleFonts.inter(...)` followed by `.copyWith(fontFamilyFallback: AppFonts.fallback)`. **The `copyWith` must come after the call.** `googleFontsTextStyle` overwrites `fontFamilyFallback` with `[fontFamily]`, so passing the fallback in through `textStyle:` does not work.
  - Replace each `GoogleFonts.publicSans(`/`GoogleFonts.inter(` call in the 17 getters with `_publicSans(`/`_inter(`, keeping every existing size, weight, height and comment unchanged.
  - Add the `all` getter after `brandInitial`, with a doc comment saying it is used by theme-wide tests and test-bootstrap font preloading, and that new tokens must be added there too. Add a short comment above the helpers about bundled assets plus the fallback.

- [ ] **Step 4: Run the tests to verify they pass.** Run `env -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-429/app flutter test test/unit/theme/app_fonts_test.dart test/unit/theme/app_typography_test.dart`. Expected: `All tests passed!`

- [ ] **Step 5: Commit.** This commit also carries the plan file.
  - `git -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-429 add app/lib/theme/app_fonts.dart app/lib/theme/app_typography.dart app/test/unit/theme/app_fonts_test.dart docs/superpowers/plans/2026-12-03-issue-429-bundle-fonts.md`
  - `git -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-429 commit -m "feat(theme): Hebrew fontFamilyFallback on every AppTypography style (#429)" -m "Adds AppFonts (NotoSansHebrew fallback family) and AppTypography.all; every Public Sans / Inter token now chains to Noto Sans Hebrew." -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

### Task 2: Bundle the font files + test bootstrap that loads them

**Files:**
- Create: `app/assets/fonts/google_fonts/{PublicSans-SemiBold.ttf, PublicSans-Bold.ttf, Inter-Regular.ttf, Inter-Medium.ttf, Inter-SemiBold.ttf, PublicSans-OFL.txt, Inter-OFL.txt}`
- Create: `app/assets/fonts/noto_sans_hebrew/{NotoSansHebrew-Regular.ttf, NotoSansHebrew-Medium.ttf, NotoSansHebrew-SemiBold.ttf, NotoSansHebrew-Bold.ttf, OFL.txt}`
- Modify: `app/pubspec.yaml` (`flutter:` → `assets:`, lines 78–79; add a `fonts:` block)
- Create: `app/test/helpers/bundled_fonts.dart`, `app/test/flutter_test_config.dart`
- Test: `app/test/unit/theme/app_fonts_test.dart` (add a group)

**Interfaces:**
- Consumes `AppFonts.hebrewFamily`, `AppFonts.hebrewFontAssets` and `AppTypography.all` (Task 1).
- Produces `Future<void> loadBundledFonts()` in `test/helpers/bundled_fonts.dart`.

- [ ] **Step 1: Write the failing tests.** Add this group to `app_fonts_test.dart`, with imports `package:flutter/material.dart`, `package:flutter/services.dart` and `package:google_fonts/google_fonts.dart`:

```dart
  group('bundled fonts (issue #429)', () {
    // Measures synchronously with no pump: passes only if the bootstrap
    // already awaited every font load.
    testWidgets('Hebrew renders with real glyphs in every style',
        (tester) async {
      const hebrew = 'שלום עולם'; // 9 chars; FlutterTest boxes are 1em each
      for (final MapEntry(key: name, value: style)
          in AppTypography.all.entries) {
        final boxWidth = hebrew.length * style.fontSize!;
        expect(_width(hebrew, style), lessThan(boxWidth * 0.75), reason: name);
      }
    });

    testWidgets('Latin renders in the bundled Public Sans / Inter',
        (tester) async {
      for (final MapEntry(key: name, value: style)
          in AppTypography.all.entries) {
        final boxWidth = 'Hello'.length * style.fontSize!;
        expect(_width('Hello', style), lessThan(boxWidth * 0.75),
            reason: name);
      }
    });

    testWidgets('test bootstrap disables google_fonts runtime fetching',
        (tester) async {
      expect(GoogleFonts.config.allowRuntimeFetching, isFalse);
    });

    testWidgets('every AppTypography variant has a bundled google_fonts file',
        (tester) async {
      const weightNames = <int, String>{
        400: 'Regular', 500: 'Medium', 600: 'SemiBold', 700: 'Bold',
      };
      final assets = (await tester.runAsync(
        () => AssetManifest.loadFromAssetBundle(rootBundle),
      ))!.listAssets();
      for (final MapEntry(key: name, value: style)
          in AppTypography.all.entries) {
        // google_fonts names the loaded family `<Family>_<variant>`.
        final family = style.fontFamily!.split('_').first;
        final weight = weightNames[style.fontWeight!.value];
        expect(assets,
            contains('assets/fonts/google_fonts/$family-$weight.ttf'),
            reason: name);
      }
    });

    testWidgets('Hebrew fallback and OFL license files are bundled',
        (tester) async {
      final assets = (await tester.runAsync(
        () => AssetManifest.loadFromAssetBundle(rootBundle),
      ))!.listAssets();
      expect(assets, containsAll(AppFonts.hebrewFontAssets));
      expect(assets, containsAll(<String>[
        'assets/fonts/google_fonts/PublicSans-OFL.txt',
        'assets/fonts/google_fonts/Inter-OFL.txt',
        'assets/fonts/noto_sans_hebrew/OFL.txt',
      ]));
    });
  });
```

Add a top-level helper at the bottom of the file:

```dart
double _width(String text, TextStyle style) {
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: TextDirection.rtl,
  )..layout();
  final width = painter.width;
  painter.dispose();
  return width;
}
```

The measured values from planning were about 92 px against a 180 px box width at 20 px, so the `0.75` ratio has wide margin. The new tests must not use `pumpAndSettle`.

- [ ] **Step 2: Run it to verify it fails.** Run `env -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-429/app flutter test test/unit/theme/app_fonts_test.dart`. Expected: FAIL. The width tests fail because widths equal the box width, the bootstrap test fails because fetching is still `true`, and the asset tests fail because the files are not in the manifest.

- [ ] **Step 3: Download the fonts into a new empty scratch dir.** Run each command separately.
  1. `mkdir /tmp/claude-1000/s/190238241564/scratchpad/fonts-429` (it must not exist yet; if it does, pick `fonts-429-b` and use that path below).
  2. `curl -fsSL -o /tmp/claude-1000/s/190238241564/scratchpad/fonts-429/Inter-4.1.zip https://github.com/rsms/inter/releases/download/v4.1/Inter-4.1.zip` (about 34 MB, timeout 300000).
  3. `unzip -j -o /tmp/claude-1000/s/190238241564/scratchpad/fonts-429/Inter-4.1.zip extras/ttf/Inter-Regular.ttf extras/ttf/Inter-Medium.ttf extras/ttf/Inter-SemiBold.ttf LICENSE.txt -d /tmp/claude-1000/s/190238241564/scratchpad/fonts-429/inter`
  4. `curl -fsSL -o /tmp/claude-1000/s/190238241564/scratchpad/fonts-429/PublicSans-SemiBold.ttf https://raw.githubusercontent.com/uswds/public-sans/v2.001/fonts/ttf/PublicSans-SemiBold.ttf`
  5. `curl -fsSL -o /tmp/claude-1000/s/190238241564/scratchpad/fonts-429/PublicSans-Bold.ttf https://raw.githubusercontent.com/uswds/public-sans/v2.001/fonts/ttf/PublicSans-Bold.ttf`
  6. `curl -fsSL -o /tmp/claude-1000/s/190238241564/scratchpad/fonts-429/PublicSans-OFL.txt https://raw.githubusercontent.com/uswds/public-sans/v2.001/OFL.txt`
  7. `curl -fsSL -o /tmp/claude-1000/s/190238241564/scratchpad/fonts-429/NotoSansHebrew-Regular.ttf https://raw.githubusercontent.com/notofonts/notofonts.github.io/2a83f656053d14731e6b5b1596639bffe67c5ef3/fonts/NotoSansHebrew/unhinted/ttf/NotoSansHebrew-Regular.ttf`
  8. `curl -fsSL -o /tmp/claude-1000/s/190238241564/scratchpad/fonts-429/NotoSansHebrew-Medium.ttf https://raw.githubusercontent.com/notofonts/notofonts.github.io/2a83f656053d14731e6b5b1596639bffe67c5ef3/fonts/NotoSansHebrew/unhinted/ttf/NotoSansHebrew-Medium.ttf`
  9. `curl -fsSL -o /tmp/claude-1000/s/190238241564/scratchpad/fonts-429/NotoSansHebrew-SemiBold.ttf https://raw.githubusercontent.com/notofonts/notofonts.github.io/2a83f656053d14731e6b5b1596639bffe67c5ef3/fonts/NotoSansHebrew/unhinted/ttf/NotoSansHebrew-SemiBold.ttf`
  10. `curl -fsSL -o /tmp/claude-1000/s/190238241564/scratchpad/fonts-429/NotoSansHebrew-Bold.ttf https://raw.githubusercontent.com/notofonts/notofonts.github.io/2a83f656053d14731e6b5b1596639bffe67c5ef3/fonts/NotoSansHebrew/unhinted/ttf/NotoSansHebrew-Bold.ttf`
  11. `curl -fsSL -o /tmp/claude-1000/s/190238241564/scratchpad/fonts-429/NotoSansHebrew-OFL.txt https://raw.githubusercontent.com/google/fonts/a3ce071dcb9e6fee84b92523b8064a9eee8742ad/ofl/notosanshebrew/OFL.txt`

- [ ] **Step 4: Verify the checksums.**
  - Run `sha256sum` once with all 12 paths as arguments: `…/inter/Inter-Regular.ttf`, `…/inter/Inter-Medium.ttf`, `…/inter/Inter-SemiBold.ttf`, `…/inter/LICENSE.txt`, `…/PublicSans-SemiBold.ttf`, `…/PublicSans-Bold.ttf`, `…/PublicSans-OFL.txt`, the four `…/NotoSansHebrew-*.ttf` and `…/NotoSansHebrew-OFL.txt`, each under `/tmp/claude-1000/s/190238241564/scratchpad/fonts-429/`.
  - Every hash must equal the "Font sources" table above. **If any hash differs → STOP** and report it. Do not commit unverified files.
  - Then run `file` with the 9 `.ttf` paths. Each must be `TrueType Font data`.

- [ ] **Step 5: Copy into the repo.** Run each command separately.
  1. `mkdir -p /home/maortz/code/allergy-detector/.claude/worktrees/issue-429/app/assets/fonts/google_fonts`
  2. `mkdir -p /home/maortz/code/allergy-detector/.claude/worktrees/issue-429/app/assets/fonts/noto_sans_hebrew`
  3. `cp` the 3 Inter TTFs, the 2 Public Sans TTFs and `PublicSans-OFL.txt` (6 source paths) into `…/app/assets/fonts/google_fonts/`.
  4. `cp /tmp/claude-1000/s/190238241564/scratchpad/fonts-429/inter/LICENSE.txt /home/maortz/code/allergy-detector/.claude/worktrees/issue-429/app/assets/fonts/google_fonts/Inter-OFL.txt`
  5. `cp` the 4 `NotoSansHebrew-*.ttf` files into `…/app/assets/fonts/noto_sans_hebrew/`.
  6. `cp /tmp/claude-1000/s/190238241564/scratchpad/fonts-429/NotoSansHebrew-OFL.txt /home/maortz/code/allergy-detector/.claude/worktrees/issue-429/app/assets/fonts/noto_sans_hebrew/OFL.txt`

  **Do not rename the TTFs.** google_fonts matches on `<Family>-<Weight>` and Flutter `fonts:` refers to the exact paths.

- [ ] **Step 6: Declare the assets in `app/pubspec.yaml`.** Replace the `assets:` block at lines 78–79 so the `flutter:` section reads:

```yaml
  assets:
    - assets/images/
    # Public Sans + Inter for google_fonts (runtime fetching is disabled; see
    # lib/theme/app_fonts.dart). File names must stay `<Family>-<Weight>.ttf`.
    - assets/fonts/google_fonts/
    - assets/fonts/noto_sans_hebrew/OFL.txt

  # Hebrew fallback for every AppTypography style (issue #429).
  fonts:
    - family: NotoSansHebrew
      fonts:
        - asset: assets/fonts/noto_sans_hebrew/NotoSansHebrew-Regular.ttf
          weight: 400
        - asset: assets/fonts/noto_sans_hebrew/NotoSansHebrew-Medium.ttf
          weight: 500
        - asset: assets/fonts/noto_sans_hebrew/NotoSansHebrew-SemiBold.ttf
          weight: 600
        - asset: assets/fonts/noto_sans_hebrew/NotoSansHebrew-Bold.ttf
          weight: 700
```

Leave the commented-out template block below it alone.

The Noto TTFs are deliberately **not** in the `assets:` dir list. They are declared once, under `fonts:`. Its `OFL.txt` is listed as a single file so `LicenseRegistry` can read it.

- [ ] **Step 7: Create the test bootstrap.**
  - In `test/helpers/bundled_fonts.dart`, write `Future<void> loadBundledFonts()`. Its doc comment explains three things: `flutter test` does not load pubspec `fonts:` families (without them text renders in the box-glyph "FlutterTest" font), google_fonts loads lazily, and loading everything up front, outside any fake-async zone, makes metrics deterministic from the first frame. The body runs in this order:
    1. `TestWidgetsFlutterBinding.ensureInitialized();`
    2. `GoogleFonts.config.allowRuntimeFetching = false;`
    3. `AppTypography.all;` This touch starts each google_fonts variant load from the bundle.
    4. `await GoogleFonts.pendingFonts();` This throws if a variant is not bundled.
    5. Load the Hebrew family with a `FontLoader(AppFonts.hebrewFamily)`. Call `addFont(rootBundle.load(asset))` for each of `AppFonts.hebrewFontAssets`, then `await loader.load()`.
  - In `test/flutter_test_config.dart`, write `Future<void> testExecutable(FutureOr<void> Function() testMain) async { await loadBundledFonts(); await testMain(); }`. Import `dart:async` and `helpers/bundled_fonts.dart`, and add a doc comment saying it is the global bootstrap for every file under `test/`.

- [ ] **Step 8: Fetch packages and run the new tests.**
  1. `env -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-429/app flutter pub get`
  2. `env -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-429/app flutter test test/unit/theme/app_fonts_test.dart`

  Expected: `All tests passed!` with no `google_fonts was unable to load` lines in the output.

- [ ] **Step 9: Run the full suite** to catch layout changes from real metrics. Run `env -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-429/app flutter test` (timeout 600000). Expected: `All tests passed!` with a count of 727 plus the new tests. Planning probed this exact setup and all 727 existing tests passed. If something does fail, follow superpowers:systematic-debugging. Fix the brittle assertion, and do not weaken the fonts or the bootstrap.

- [ ] **Step 10: Commit.**
  - `git -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-429 add app/assets/fonts app/pubspec.yaml app/test/helpers/bundled_fonts.dart app/test/flutter_test_config.dart app/test/unit/theme/app_fonts_test.dart`
  - `git -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-429 commit -m "feat(fonts): bundle Public Sans, Inter and Noto Sans Hebrew; load them in test bootstrap (#429)" -m "Static TTFs for only the weights AppTypography uses, with OFL 1.1 licenses, from pinned official sources (uswds/public-sans v2.001, rsms/inter v4.1, notofonts @2a83f65). flutter_test_config.dart preloads every font with google_fonts runtime fetching disabled so tests render real glyphs." -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`
  - If `app/pubspec.lock` changed, check it with `git -C … diff --stat app/pubspec.lock`. It should not change, since no dependency changed. If it did, include it only if the diff is font-unrelated noise from `pub get`; otherwise revert it with `git -C … checkout -- app/pubspec.lock`.

### Task 3: Production startup: disable fetching, register licenses, theme-wide fallback

**Files:**
- Modify: `app/lib/theme/app_fonts.dart` (add `licenseAssets`, `configure()`)
- Modify: `app/lib/main.dart:14-18` (import and call)
- Modify: `app/lib/theme/app_theme.dart:2-3, 8, 134`
- Test: `app/test/unit/theme/app_fonts_test.dart` (add a group), `app/test/unit/theme/app_theme_test.dart`

**Interfaces:**
- Produces `static const Map<String, String> licenseAssets` with `{'Public Sans': 'assets/fonts/google_fonts/PublicSans-OFL.txt', 'Inter': 'assets/fonts/google_fonts/Inter-OFL.txt', 'Noto Sans Hebrew': 'assets/fonts/noto_sans_hebrew/OFL.txt'}`.
- Produces `static void configure()`. It sets `GoogleFonts.config.allowRuntimeFetching = false` and calls `LicenseRegistry.addLicense(...)`, which yields one `LicenseEntryWithLineBreaks([package], await rootBundle.loadString(asset))` per `licenseAssets` entry.

- [ ] **Step 1: Write the failing tests.**

In `app_fonts_test.dart`, add this group (it needs `import 'package:flutter/foundation.dart';`):

```dart
  group('AppFonts.configure (issue #429)', () {
    testWidgets('disables google_fonts runtime fetching', (tester) async {
      GoogleFonts.config.allowRuntimeFetching = true;
      addTearDown(() => GoogleFonts.config.allowRuntimeFetching = false);
      AppFonts.configure();
      expect(GoogleFonts.config.allowRuntimeFetching, isFalse);
    });

    testWidgets('registers the OFL license of every bundled family',
        (tester) async {
      AppFonts.configure();
      final entries = (await tester.runAsync(
        () => LicenseRegistry.licenses.toList(),
      ))!;
      final packages = {for (final e in entries) ...e.packages};
      expect(packages,
          containsAll(<String>['Public Sans', 'Inter', 'Noto Sans Hebrew']));
      final noto = entries.firstWhere(
          (e) => e.packages.contains('Noto Sans Hebrew'));
      expect(noto.paragraphs.map((p) => p.text).join('\n'),
          contains('SIL Open Font License'));
    });
  });
```

In `app_theme_test.dart`, add this group (it needs `import 'package:app/theme/app_fonts.dart';`):

```dart
  group('theme-wide Hebrew fallback (issue #429)', () {
    for (final entry in {
      'light': buildAppTheme,
      'dark': buildDarkAppTheme,
    }.entries) {
      testWidgets('${entry.key} default text styles fall back to Hebrew',
          (tester) async {
        final textTheme = entry.value().textTheme;
        // bodySmall is never set by the app, so it proves the default text
        // theme (unstyled Text, AppBar titles…) carries the fallback too.
        expect(textTheme.bodySmall!.fontFamilyFallback, AppFonts.fallback);
        expect(textTheme.bodyMedium!.fontFamilyFallback, AppFonts.fallback);
      });
    }
  });
```

- [ ] **Step 2: Run them to verify they fail.** Run `env -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-429/app flutter test test/unit/theme/app_fonts_test.dart test/unit/theme/app_theme_test.dart`. Expected: a compile error, because `AppFonts.configure` is undefined. Once that is added, the theme test still fails on `bodySmall` (its fallback is `null`).

- [ ] **Step 3: Implement.**
  - In `app_fonts.dart`, import `package:flutter/foundation.dart` (`LicenseRegistry`, `LicenseEntryWithLineBreaks`), `package:flutter/services.dart` (`rootBundle`) and `package:google_fonts/google_fonts.dart`. Add `licenseAssets` and `configure()` as described in Interfaces. Doc comment for `configure()`: "call once at startup, before the first frame". Put the license stream in a private `static Stream<LicenseEntry> _fontLicenses() async*` that iterates `licenseAssets.entries`.
  - In `main.dart`, add `import 'theme/app_fonts.dart';` after `import 'theme/app_colors.dart';`. Directly after `WidgetsFlutterBinding.ensureInitialized();`, add the comment `// Fonts ship in the bundle (issue #429): never fetch them over the network.` followed by `AppFonts.configure();`.
  - In `app_theme.dart`, add `import 'app_fonts.dart';` and put `fontFamilyFallback: AppFonts.fallback,` right after `useMaterial3: true,` in **both** `buildAppTheme()` and `buildDarkAppTheme()`. `ThemeData` applies it to the default typography, which is then merged with the existing `textTheme`.

- [ ] **Step 4: Run the tests to verify they pass.** Run `env -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-429/app flutter test test/unit/theme`. Expected: `All tests passed!`

- [ ] **Step 5: Commit.**
  - `git -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-429 add app/lib/theme/app_fonts.dart app/lib/main.dart app/lib/theme/app_theme.dart app/test/unit/theme/app_fonts_test.dart app/test/unit/theme/app_theme_test.dart`
  - `git -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-429 commit -m "feat(fonts): disable google_fonts runtime fetching at startup, register OFL licenses, theme-wide Hebrew fallback (#429)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

### Task 4: Verify, measure, docs check, PR

**Files:** none, beyond what earlier tasks committed. The index.md check below decides whether `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` changes, and the expected answer is no.

- [ ] **Step 1: Analyze.** Run `env -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-429/app flutter analyze lib test`. Expected: `No issues found!` Also run `env -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-429/app flutter analyze --no-fatal-infos`, which is CI's command. Expected: `No issues found!`
- [ ] **Step 2: Full test suite.** Run `env -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-429/app flutter test` (timeout 600000). Expected: `All tests passed!` Record the final count, N.
- [ ] **Step 3: Build web (after).** Run `env -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-429/app flutter build web --release`. Then run `du -sb /home/maortz/code/allergy-detector/.claude/worktrees/issue-429/app/build/web` and record `WEB_AFTER`. Also run `grep -c NotoSansHebrew /home/maortz/code/allergy-detector/.claude/worktrees/issue-429/app/build/web/assets/FontManifest.json`. Expected: ≥1.
- [ ] **Step 4: Build APK (after).** Run `env -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-429/app flutter build apk --release` in the background, using the same mode as Task 0. Then run `stat -c %s /home/maortz/code/allergy-detector/.claude/worktrees/issue-429/app/build/app/outputs/flutter-apk/app-release.apk` and record `APK_AFTER`. Compute the deltas in bytes and KiB. For reference, the raw TTF payload is about 1.49 MB: Inter is about 1.25 MB of it, Public Sans about 169 KB and Noto Sans Hebrew about 68 KB.
- [ ] **Step 5: Decide on index.md (A6).** No screen's Stitch, Spec, Code, V-Spec or V-Art status changes: the type scale, weights and colors are unchanged, and Hebrew already rendered in Noto Sans Hebrew on Android and web. **Do not edit `index.md`.** Say so in the PR body.
- [ ] **Step 6: Check for drift (A7).**
  1. `git -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-429 fetch origin`
  2. `git -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-429 log origin/master..HEAD --oneline`

  Expected: exactly this issue's 3 commits, with `(#429)` in each subject. **Any foreign commit → STOP**, and report `STOPPED foreign commits on branch`. If `origin/master` moved but HEAD contains only our commits, that is fine. Do not rebase unless the PR later shows conflicts.
- [ ] **Step 7: Push.** Run `git -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-429 push -u origin agent/issue-429-bundle-fonts`.
- [ ] **Step 8: Write the PR body** to `/tmp/claude-1000/s/190238241564/scratchpad/pr-429-body.md` with the Write tool, filling in the measured numbers. Sections, in order:
  - `Closes #429` and `Part of #425`
  - **Summary:** what is bundled (families, weights, file sizes) and where; `allowRuntimeFetching = false` in `main()` and in the test bootstrap; the Noto Sans Hebrew `fontFamilyFallback` on all 17 `AppTypography` tokens and both `ThemeData`s; the OFL licenses registered in `LicenseRegistry`.
  - **Hebrew font choice vs Clinical Clarity RTL:** the justification section from this plan.
  - **Font sources:** pinned URLs, the OFL 1.1 license, and a note that the sha256 checksums were verified.
  - **App size:** a table with Web (`build/web`, `du -sb`) before, after and delta, and APK (release, or debug if that fallback was used) before, after and delta.
  - **Tests:** the `flutter analyze lib test` result, the `flutter test` count N, and the new tests listed by name. Add one line explaining that `flutter_test_config.dart` now loads real fonts, so existing widget tests render real glyph metrics, and that all pre-existing tests passed unchanged.
  - **Docs:** "index.md unchanged: no screen status column changes (typography tokens/weights/colors unchanged)".
  - Last line: `🤖 Generated with [Claude Code](https://claude.com/claude-code)`
- [ ] **Step 9: Create the PR.** Run `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-429-bundle-fonts --title "feat(fonts): bundle Public Sans/Inter + Noto Sans Hebrew fallback; disable google_fonts runtime fetching (#429)" --body-file /tmp/claude-1000/s/190238241564/scratchpad/pr-429-body.md`. Record the PR URL.
- [ ] **Step 10: Comment on the issue and release the claim (A9).**
  1. `gh issue comment 429 --repo Maortz/allergy-detector --body "Implemented in <PR URL>: bundled Public Sans/Inter (google_fonts asset naming) + Noto Sans Hebrew fallback on every AppTypography style, runtime fetching disabled in main() and test bootstrap. Size deltas and font-choice justification in the PR."`
  2. `gh issue edit 429 --repo Maortz/allergy-detector --remove-label agent-in-progress`

  Do **not** touch labels on #436 or #438.
