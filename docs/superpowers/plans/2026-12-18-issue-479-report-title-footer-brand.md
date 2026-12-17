# Issue #479: report-issue title style and report-success footer brand. Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The report-issue detail-bar title renders in the spec's 16 pt Public Sans SemiBold `onSurface` style, and the report-success footer brand line reads the canonical "בטוח לאכול" (DD-8) instead of the Stitch artifact "בדיקת אלרגנים".

**Architecture:** Add one additive typography token, `AppTypography.titleSm` (Public Sans SemiBold 16 pt, 24/16). It implements the spec's `AppTypography.titleMedium` and is named to fit the existing `titleMd` (18) / `titleLg` (22) scale. No existing token, theme entry or shared widget changes, so no other screen renders differently. `FeedbackScreen` uses the token for its app-bar title. `FeedbackSuccessScreen` swaps one string. Goldens for the two screens are regenerated, and the spec, index and golden docs are brought in line.

**Tech Stack:** Flutter 3.47.7 / Dart, `google_fonts` (bundled assets), `flutter_test` golden harness.

**Spec:** `docs/superpowers/specs/2026-05-19-stitch-screens/report-issue.md` §4.1, `docs/superpowers/specs/2026-05-19-stitch-screens/report-success.md` §4.6 + §7.3, `_components-glossary.md#app-bar` (line "Title: `AppTypography.titleMedium` (Public Sans SemiBold 16 pt, `#1F2937`) for wizard/detail"), DD-8 (canonical brand "בטוח לאכול").

**Branch:** `agent/issue-479-report-title-footer-brand` (already created from up-to-date `master`). Execution starts at Task 0.

## Global Constraints

- `<repo>` = the repository root. Flutter binary: `$HOME/development/flutter/bin/flutter`. Every Flutter command runs from `<repo>/app` via `env -C <repo>/app ...`.
- ONE shell command per tool call: no `&&`, `;`, or pipes chaining several commands.
- Hebrew/RTL only. Never add LTR test variants.
- Theme tokens only (`AppTypography`, `AppSpacing`, `colorScheme.*`, `context.colors.*`). No hardcoded font sizes or colours in screens.
- Spec colour `#1F2937` maps to `Theme.of(context).colorScheme.onSurface` (the app's established mapping for "#1F2937" titles, e.g. `community_review_screen.dart`). Do not add a colour token.
- Detail-bar title copy stays exactly `'דיווח על שגיאה'`. Footer brand copy becomes exactly `'בטוח לאכול'`. Footer line 1 `'תודה על תרומתך לבטיחות המזון בישראל'` is unchanged.
- **Out of scope (do NOT touch):** title alignment / `centerTitle` (#477); app-bar titles of any other screen (#484); `appBarTheme` in `app_theme.dart`; the report-success app-bar title style (`AppTypography.h3`, not named by #479); any shared app-bar widget.
- **E2E is skipped.** Do not run `scripts/e2e/run.sh` or `just e2e*`: it wipes the shared local Supabase stack. Say so in the PR body.
- Never merge, approve, force-push, or push to `master`. Never write a bare `@name` in GitHub text.
- Commit footer: `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`. PR body ends with `🤖 Generated with [Claude Code](https://claude.com/claude-code)`.
- Never write an absolute local path into a committed file. Use `<repo>` / `$HOME/...`.

## Review Focus

1. **Dark theme:** the new title colour must come from `colorScheme.onSurface`, so it is light on the dark app bar. Pinned by Task 2's dark-theme assertion.
2. **Hebrew glyphs in the new token:** Public Sans has no Hebrew, so `titleSm` must keep the `NotoSansHebrew` fallback (built through `_publicSans`), or the title renders as tofu boxes or wide gaps again. Pinned by `app_fonts_test.dart`, which iterates `AppTypography.all`, once Task 1 registers the token there.
3. **Stale brand anywhere on the success screen:** "בדיקת אלרגנים" must not render at all, not only be joined by the new text. Pinned by Task 3's `findsNothing`.
4. **Footer contrast (#453):** line 1 (12 pt) must stay outside the `Opacity(0.6)`. Only the brand row is faded. Task 3 changes only the brand `Text` string, and `ux_guidelines_test.dart` (report-success entry) re-checks contrast in Task 5.
5. **Golden blast radius:** only the 10 `report_issue__*` / `report_success__*` PNGs may change. Task 4 compares the failing set against that list before updating.

## File Structure

| File | Change |
|---|---|
| `app/lib/theme/app_typography.dart` | Add the `titleSm` getter and its `all` entry |
| `app/test/unit/theme/app_typography_test.dart` | Test the `titleSm` values |
| `app/test/unit/theme/app_fonts_test.dart` | Add `'titleSm'` to the expected `all` key list |
| `app/lib/screens/feedback_screen.dart` | Style the app-bar title with `AppTypography.titleSm` + `onSurface` |
| `app/test/feedback_test.dart` | Title-style tests (light + dark) |
| `app/lib/screens/feedback_success_screen.dart` | Footer brand `'בטוח לאכול'`, fix the stale comment |
| `app/test/widgets/screens/feedback_success_screen_test.dart` | Footer brand test |
| `app/test/goldens/report_issue_golden_test.dart` | Drop the `#479` divergence comment |
| `app/test/goldens/report_success_golden_test.dart` | Drop the `#479` divergence comment (keep `#477`) |
| `app/test/goldens/images/report_issue__*.png` (6), `report_success__*.png` (4) | Regenerated |
| `docs/superpowers/specs/2026-05-19-stitch-screens/report-issue.md` | §4.1 token note |
| `docs/superpowers/specs/2026-05-19-stitch-screens/report-success.md` | §4.6 copy + §7.3 marked resolved |
| `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` | Rows 18 and 19 only (V-Spec / V-Art cells) |
| `docs/testing/goldens.md` | Drop `#479` from the font-artefact list |

No a11y skip constants exist for `report-issue` / `report-success` in `app/test/a11y/ux_known_issues.dart` or `ux_guidelines_test.dart`, so neither file is edited. No DD is added.

---

### Task 0: Commit the plan

**Files:** `docs/superpowers/plans/2026-12-18-issue-479-report-title-footer-brand.md`

- [ ] **Step 1: Confirm branch**

Run: `git -C <repo> branch --show-current`
Expected: `agent/issue-479-report-title-footer-brand`

- [ ] **Step 2: Commit**

Run: `git -C <repo> add docs/superpowers/plans/2026-12-18-issue-479-report-title-footer-brand.md`
Run: `git -C <repo> commit -m "docs(plan): issue #479 report title style + footer brand" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

---

### Task 1: `AppTypography.titleSm` token

**Files:**
- Modify: `app/lib/theme/app_typography.dart` (getter above `titleMd`, line ~18; `all` map)
- Test: `app/test/unit/theme/app_typography_test.dart`, `app/test/unit/theme/app_fonts_test.dart:12-16`

**Interfaces:**
- Produces: `static TextStyle get titleSm` on `AppTypography`, which Tasks 2 and 5 rely on: Public Sans, `FontWeight.w600`, `fontSize: 16`, `height: 24 / 16`, `fontFamilyFallback == AppFonts.fallback`.

- [ ] **Step 1: Write the failing tests**

In `app_typography_test.dart`, inside the existing group, after the `titleLg` test:

```dart
    testWidgets('titleSm is Public Sans SemiBold 16pt with 24/16 line-height '
        '(detail-bar title, specs\' AppTypography.titleMedium, #479)',
        (tester) async {
      final style = AppTypography.titleSm;
      expect(style.fontSize, 16);
      expect(style.fontWeight, FontWeight.w600);
      expect(style.height, 24 / 16);
      expect(style.fontFamily, startsWith('PublicSans'));
    });
```

In `app_fonts_test.dart`, change the expected key list to insert `'titleSm'` right after `'h3'`:

```dart
      expect(AppTypography.all.keys, <String>[
        'h1', 'h2', 'h3', 'titleSm', 'titleMd', 'titleStrong', 'titleLg',
        'bodyLg', 'bodyMd', 'labelMd', 'bodySm', 'labelBold', 'bodyMdBold',
        'bodyXs', 'labelSm', 'labelSmBold', 'labelSmRegular', 'brandInitial',
      ]);
```

- [ ] **Step 2: Run to verify failure**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/unit/theme/app_typography_test.dart`
Expected: compile error, `titleSm` isn't defined for `AppTypography`.

- [ ] **Step 3: Implement**

Add the getter directly above `titleMd`, built with `_publicSans(fontSize: 16, fontWeight: FontWeight.w600, height: 24 / 16)`. Give it a `//` comment in the file's style: "SemiBold 16 pt Public Sans — detail-bar / wizard app-bar title. This is the token the specs call `AppTypography.titleMedium` (_components-glossary #app-bar); named `titleSm` to sit below [titleMd] (18) and [titleLg] (22). Issue #479." Add `'titleSm': titleSm,` to `all` directly after `'h3': h3,`.

- [ ] **Step 4: Run to verify pass**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/unit/theme/app_typography_test.dart`
Expected: all pass.
Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/unit/theme/app_fonts_test.dart`
Expected: all pass. This includes the Hebrew-fallback, Hebrew-glyph and bundled-`PublicSans-SemiBold.ttf` checks, which now iterate `titleSm` too.

- [ ] **Step 5: Commit**

Run: `git -C <repo> add app/lib/theme/app_typography.dart app/test/unit/theme/app_typography_test.dart app/test/unit/theme/app_fonts_test.dart`
Run: `git -C <repo> commit -m "feat(theme): add AppTypography.titleSm (16pt Public Sans SemiBold) (#479)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

---

### Task 2: report-issue app-bar title style

**Files:**
- Modify: `app/lib/screens/feedback_screen.dart:148` (`title: const Text('דיווח על שגיאה')`)
- Test: `app/test/feedback_test.dart`

**Interfaces:**
- Consumes: `AppTypography.titleSm` (Task 1). `buildAppTheme()` / `buildDarkAppTheme()` from `package:app/theme/app_theme.dart` (already imported for the dark test, together with `buildDarkAppTheme`).

- [ ] **Step 1: Write the failing tests**

Add to `feedback_test.dart` after the first test (`renders new AppBar title ...`). Add `import 'package:app/theme/app_typography.dart';` if it is missing.

```dart
  testWidgets(
      'AppBar title uses AppTypography.titleSm in onSurface (spec §4.1, #479)',
      (tester) async {
    await tester.pumpWidget(_wrap(_defaultScreen(), theme: buildAppTheme()));
    final title = tester.widget<Text>(find.text('דיווח על שגיאה'));
    final onSurface = Theme.of(tester.element(find.byType(FeedbackScreen)))
        .colorScheme
        .onSurface;
    expect(title.style?.fontSize, 16);
    expect(title.style?.fontWeight, FontWeight.w600);
    expect(title.style?.height, 24 / 16);
    expect(title.style?.fontFamily, AppTypography.titleSm.fontFamily);
    expect(title.style?.color, onSurface);
  });

  testWidgets('AppBar title follows the dark-theme onSurface (#479)',
      (tester) async {
    await tester.pumpWidget(
        _wrap(_defaultScreen(), theme: buildDarkAppTheme()));
    final title = tester.widget<Text>(find.text('דיווח על שגיאה'));
    final scheme = Theme.of(tester.element(find.byType(FeedbackScreen)))
        .colorScheme;
    expect(title.style?.color, scheme.onSurface);
    expect(title.style?.color, isNot(scheme.primary));
  });
```

- [ ] **Step 2: Run to verify failure**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/feedback_test.dart`
Expected: the two new tests FAIL (`title.style` is null), and every other test passes.

- [ ] **Step 3: Implement**

Replace the `const Text('דיווח על שגיאה')` title with a `Text('דיווח על שגיאה', style: AppTypography.titleSm.copyWith(color: colorScheme.onSurface))`. `colorScheme` is already in scope in `build`. Add a one-line comment: `// Spec §4.1: detail-bar title, Public Sans SemiBold 16 pt (#479).` Leave `centerTitle`, `leading` and `backgroundColor` untouched (#477 is out of scope).

- [ ] **Step 4: Run to verify pass**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/feedback_test.dart`
Expected: all pass.

- [ ] **Step 5: Commit**

Run: `git -C <repo> add app/lib/screens/feedback_screen.dart app/test/feedback_test.dart`
Run: `git -C <repo> commit -m "fix(report-issue): detail-bar title in AppTypography.titleSm/onSurface (#479)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

---

### Task 3: report-success footer brand (DD-8)

**Files:**
- Modify: `app/lib/screens/feedback_success_screen.dart:235-239` (comment + `'בדיקת אלרגנים'` literal in `_buildFooter`)
- Test: `app/test/widgets/screens/feedback_success_screen_test.dart`

- [ ] **Step 1: Write the failing test**

Add to the group, after `renders the success/community badge pair`:

```dart
    testWidgets(
        'footer shows the canonical brand "בטוח לאכול", not the Stitch '
        'artifact "בדיקת אלרגנים" (spec §7.3, DD-8, #479)', (tester) async {
      await tester.pumpWidget(buildSubject());

      expect(find.text('תודה על תרומתך לבטיחות המזון בישראל'), findsOneWidget);
      expect(find.text('בטוח לאכול'), findsOneWidget);
      expect(find.text('בדיקת אלרגנים'), findsNothing);
      // Only the brand row is faded (#453): line 1 must stay at full opacity.
      expect(
        find.ancestor(
            of: find.text('בטוח לאכול'), matching: find.byType(Opacity)),
        findsOneWidget,
      );
      expect(
        find.ancestor(
            of: find.text('תודה על תרומתך לבטיחות המזון בישראל'),
            matching: find.byType(Opacity)),
        findsNothing,
      );
    });
```

- [ ] **Step 2: Run to verify failure**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/widgets/screens/feedback_success_screen_test.dart`
Expected: the new test FAILS on `find.text('בטוח לאכול')` (found 0).

Note: if the `Opacity` ancestor assertion for line 1 fails because some ancestor of the whole screen is an `Opacity` (for example a route transition), report it and do not weaken the test. At rest after `pumpWidget` the only `Opacity` is the brand row's.

- [ ] **Step 3: Implement**

In `_buildFooter`, change the brand `Text` literal to `'בטוח לאכול'`. Replace the stale three-line comment above it with: `// Spec §7.3 / DD-8: canonical brand "בטוח לאכול"; the art's "בדיקת אלרגנים" is a Stitch artifact (#479).` Keep the style (`AppTypography.h3` in `colorScheme.primary`), the icon and the `Opacity(0.6)` as they are.

- [ ] **Step 4: Run to verify pass**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/widgets/screens/feedback_success_screen_test.dart`
Expected: all pass.

- [ ] **Step 5: Commit**

Run: `git -C <repo> add app/lib/screens/feedback_success_screen.dart app/test/widgets/screens/feedback_success_screen_test.dart`
Run: `git -C <repo> commit -m "fix(report-success): footer brand uses canonical \"בטוח לאכול\" (DD-8, #479)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

---

### Task 4: Regenerate the two screens' goldens

**Files:**
- Modify: `app/test/goldens/report_issue_golden_test.dart:31`. Delete the line `// divergence: #479 title not AppTypography.titleMedium.`
- Modify: `app/test/goldens/report_success_golden_test.dart:17`. Delete the line `// divergence: #479 footer brand "בדיקת אלרגנים" (DD-8).` and keep the `#477` line.
- Regenerate: `app/test/goldens/images/report_issue__{default__light__phone,default__light__wide,default__dark__phone,default__dark__wide,submit_error__light__phone,submit_error__dark__phone}.png` and `app/test/goldens/images/report_success__default__{light,dark}__{phone,wide}.png` (10 total)

- [ ] **Step 1: Check the toolchain**

Run: `$HOME/development/flutter/bin/flutter --version`
Expected: `Flutter 3.47.7`, on Linux. If not, STOP and do not regenerate (see `docs/testing/goldens.md`).

- [ ] **Step 2: Edit the two divergence comments** (as listed under Files).

- [ ] **Step 3: Run the goldens to see the intended diffs**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/goldens/report_issue_golden_test.dart`
Expected: all 6 cases FAIL with pixel diffs.
Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/goldens/report_success_golden_test.dart`
Expected: all 4 cases FAIL with pixel diffs.
Open `app/test/goldens/failures/*_testImage.png` for `report_issue__default__light__phone` and `report_success__default__light__phone`. Confirm that the title reads "דיווח על שגיאה" in dark 16 pt text with normal word spacing, and that the footer reads "בטוח לאכול". Nothing else may differ.

- [ ] **Step 4: Update the baselines (one file per command)**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test --update-goldens test/goldens/report_issue_golden_test.dart`
Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test --update-goldens test/goldens/report_success_golden_test.dart`

- [ ] **Step 5: Verify only the expected PNGs changed**

Run: `git -C <repo> status --short app/test/goldens/images`
Expected: exactly the 10 `report_issue__*` / `report_success__*` files listed above, all `M`. Any other PNG → investigate and do not commit it.

- [ ] **Step 6: Re-run and clean up**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/goldens/report_issue_golden_test.dart`
Expected: all pass.
Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/goldens/report_success_golden_test.dart`
Expected: all pass.
Run: `rm -rf <repo>/app/test/goldens/failures`

- [ ] **Step 7: Commit**

Run: `git -C <repo> add app/test/goldens/report_issue_golden_test.dart app/test/goldens/report_success_golden_test.dart app/test/goldens/images`
Run: `git -C <repo> commit -m "test(goldens): regenerate report_issue/report_success for #479" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

---

### Task 5: Docs (spec, index rows 18/19, goldens.md) + full verification

**Files:**
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/report-issue.md:73`
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/report-success.md:137` and the `### 7.3` heading/body (lines 221-223)
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/index.md`, rows `| 18 | Report Issue |` and `| 19 | דיווח נשלח בהצלחה ...` **only** (PRs #534, #536, #537 and #538 edit other rows of this file)
- Modify: `docs/testing/goldens.md:28`

- [ ] **Step 1: Spec edits**

- `report-issue.md` §4.1 title bullet: append ` Implemented as \`AppTypography.titleSm\` in \`colorScheme.onSurface\` (#479).`
- `report-success.md` §4.6 line 2 bullet: change `"בדיקת אלרגנים"` to `"בטוח לאכול" (canonical brand per §7.3 / DD-8; the art shows the artifact "בדיקת אלרגנים")`.
- `report-success.md` §7.3: change the heading to `### 7.3 Footer brand name: "בדיקת אלרגנים" vs. "בטוח לאכול" — resolved (#479)` (drop the `<!-- DELTA -->` marker) and append the sentence: `Resolved in #479: the footer brand line renders "בטוח לאכול".`

- [ ] **Step 2: index.md rows 18 and 19**

- Row 18 V-Spec cell: insert `; #479: §4.1 title now \`AppTypography.titleSm\` (the spec's \`titleMedium\`, Public Sans SemiBold 16 pt) in \`onSurface\`` just before the cell's closing `)` (after `...with no code change pending`).
- Row 18 V-Art cell: replace `· golden (#437): \`report_issue_golden_test.dart\`, divergence #479` with `· golden (#437): \`report_issue_golden_test.dart\`; #479 resolved (title style; goldens regenerated)`.
- Row 19 V-Spec cell: insert `; #479: §7.3 footer brand now "בטוח לאכול" (DD-8)` before the closing `)` (after `\`MainContainer.switchToTab\` #58`).
- Row 19 V-Art cell: replace `· golden (#437): \`report_success_golden_test.dart\`, divergence #479` with `· golden (#437): \`report_success_golden_test.dart\`, divergence #477; #479 resolved (footer brand "בטוח לאכול"; goldens regenerated)`.
- Leave the Code column `✓` and both `⚠` markers unchanged (the ⚠ predates #479, and the #477 title alignment is still open).

- [ ] **Step 3: goldens.md**

In line 28 change `(#473, #479, #482, #484)` to `(#473, #482, #484)`.

- [ ] **Step 4: Path hygiene**

Run: `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs`
Expected: no output.

- [ ] **Step 5: Full verification (one command each)**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter pub get`
Expected: exits 0.
Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter analyze lib test`
Expected: `No issues found!`
Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test --exclude-tags golden`
Expected: `All tests passed!` (this includes `test/a11y/ux_guidelines_test.dart` for report-issue / report-success).
Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/goldens/report_issue_golden_test.dart`
Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/goldens/report_success_golden_test.dart`
Expected: both pass.
Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test`
Expected: `All tests passed!` (goldens included). If an unrelated golden fails, check that it also fails on `master` before going on. Never update it.
E2E: skipped. The runner wipes the shared local Supabase stack.

- [ ] **Step 6: Commit**

Run: `git -C <repo> add docs/superpowers/specs/2026-05-19-stitch-screens/report-issue.md docs/superpowers/specs/2026-05-19-stitch-screens/report-success.md docs/superpowers/specs/2026-05-19-stitch-screens/index.md docs/testing/goldens.md`
Run: `git -C <repo> commit -m "docs: mark #479 resolved in report-issue/report-success specs, index rows 18-19, goldens.md" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

---

### Task 6 (A7): Drift check

- [ ] Run: `git -C <repo> fetch origin`
- [ ] Run: `git -C <repo> log origin/master..HEAD --oneline`
Expected: only the 6 commits from Tasks 0-5. Any foreign commit → STOP: report `STOPPED foreign commits on branch` and release the claim (Task 8 Step 2).

### Task 7 (A8): Push + PR

- [ ] Run: `git -C <repo> push -u origin agent/issue-479-report-title-footer-brand`
- [ ] Write the PR body to a file in your scratchpad directory (not in the repo) containing:
  - `Closes #479`
  - Summary: new additive `AppTypography.titleSm` token (spec `titleMedium`, no other screen uses it yet); report-issue title in `titleSm`/`onSurface`; report-success footer brand "בטוח לאכול" (DD-8); spec/index rows 18-19/goldens.md updates. Out of scope: centred titles (#477), other screens' titles (#484).
  - Regenerated goldens (name all 10): `report_issue__default__light__phone.png`, `report_issue__default__light__wide.png`, `report_issue__default__dark__phone.png`, `report_issue__default__dark__wide.png`, `report_issue__submit_error__light__phone.png`, `report_issue__submit_error__dark__phone.png`, `report_success__default__light__phone.png`, `report_success__default__light__wide.png`, `report_success__default__dark__phone.png`, `report_success__default__dark__wide.png`. Before/after: see GitHub's image diff for each PNG in "Files changed".
  - Results: analyze (0 issues), `test --exclude-tags golden`, the two golden files, full `flutter test`, with the pass counts from Task 5.
  - `E2E skipped: the runner wipes the shared local Supabase stack.`
  - Last line: `🤖 Generated with [Claude Code](https://claude.com/claude-code)`
- [ ] Run: `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-479-report-title-footer-brand --title "fix(report): report-issue title style + report-success footer brand (#479)" --body-file <scratchpad>/pr-479.md`

### Task 8 (A9): Close out

- [ ] **Step 1:** Run: `gh issue comment 479 --repo Maortz/allergy-detector --body "Implemented in <PR URL>: report-issue title now uses AppTypography.titleSm (16 pt Public Sans SemiBold, onSurface); report-success footer brand is \"בטוח לאכול\" (DD-8). Goldens regenerated for both screens."`
- [ ] **Step 2:** Run: `gh issue edit 479 --repo Maortz/allergy-detector --remove-label agent-in-progress`
- [ ] **Step 3:** Run: `git -C <repo> checkout master`

---

## Risks / overlaps

- **index.md** is also edited by open PRs #534, #536, #537 and #538. They touch other rows. This plan edits only rows 18 and 19, so at worst a trivial textual rebase.
- **`app_typography.dart` / `app_fonts_test.dart`**: no open PR touches them. A later fix for #484 should reuse `titleSm`, not add a second 16 pt token. The token's doc comment names the spec's `titleMedium` so a grep finds it.
- **#477 overlap:** both screens' titles stay centred (theme `centerTitle: true`). That is #477's scope. `report_success` keeps its `#477` divergence comment. `report-issue` is a detail bar too but is not listed in #477; mention it in the PR body as a note for #477 and do not change it.
- **Golden churn:** if any PNG beyond the 10 listed changes, the token leaked into a shared style. Stop and investigate.
- **No a11y hotspot edits:** `ux_known_issues.dart` / `ux_guidelines_test.dart` have no skips for these screens. No DD number is used.
