# Issue #563: Admin Trusted Brands Header RTL Alignment Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Right-align the admin-trusted-brands page header (H1 "ניהול מותגים מאושרים" + subtitle) at the RTL content margin, pin it with a widget test, and regenerate only the goldens that change.

**Architecture:** One-widget fix in `_buildPageHeader` of `app/lib/screens/admin_brands_screen.dart`: the header `Column` switches from `CrossAxisAlignment.end` (the left edge under RTL) to `CrossAxisAlignment.start` (the RTL leading, right edge), and both `Text`s switch from `TextAlign.right` to `TextAlign.start`, so wrapped lines also hug the right edge. A widget test in the existing chrome test file measures the H1/subtitle rects at 390 dp and 1024 dp; a second one checks wrapped lines at 2.0x text scale. Goldens for the states that render the header are regenerated on Linux with Flutter 3.47.7.

**Tech Stack:** Flutter 3.47.7 / Dart, `flutter_test` (`matchesGoldenFile` platform goldens), `gh` CLI.

**Spec:** `docs/superpowers/specs/2026-05-19-stitch-screens/admin-trusted-brands.md` §4.1 (title "Alignment: right-aligned (RTL natural)"; gap 4 pt `unit` between title and subtitle; 32 pt `xl` before the bento). Issue: `gh issue view 563 --repo Maortz/allergy-detector`.

`<repo>` below means the root of the git worktree for branch `agent/issue-563-brands-header-rtl` (created by the planner under `.claude/worktrees/issue-563` of the main checkout). Never `cd`; never work in the main checkout.

## Global Constraints

- ONE shell command per Bash call: no `&&`, no `;`, no pipes. Use `git -C <repo>` and `env -C <repo>/app ...`.
- Flutter binary: `$HOME/development/flutter/bin/flutter` (dart alongside it). Must report Flutter 3.47.7 before any golden regeneration.
- RTL only: never add LTR test variants.
- Theme tokens only (`AppSpacing`, `AppTypography`, `AppColors`/`colorScheme`); no hard-coded sizes or colours in `lib/` (the test may use `390`/`1024` viewport literals).
- Do not change the copy, styles (`AppTypography.h1` + `cs.primary`, `AppTypography.bodyMd` + `cs.onSurfaceVariant`) or the `AppSpacing.unit` gap of the header.
- Scope fence: only `_buildPageHeader` changes in `lib/`. The search card and stats card also use `CrossAxisAlignment.end`; they are NOT in #563's scope. Do not touch them (mention them in the PR body as a possible follow-up).
- Do not touch `app/lib/screens/add_product_screen.dart` (open PRs #568/#569) or `app/lib/screens/admin_destination_screen.dart` (open PR #570).
- Every commit message ends with exactly `Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>` (not an Opus trailer). After each commit, verify with `git -C <repo> log -1 --format=%B`.
- Never merge, approve, force-push, or push to `master`. Never write a bare `@name` in GitHub text (wrap in backticks).
- Do not run the E2E runner and do not touch the local Supabase stack.

## Review Focus

- Wide layout (1024 dp): the header must hug the right content edge (1024 − 20 = 1004), not just on phones. Pinned by the 1024 case of the Task 1 alignment test and the `*__wide` goldens.
- Large text (2.0x): the H1 wraps; every wrapped line must end at the right edge, not ragged-left. Pinned by the Task 1 text-scale test.
- Subtitle wrapping at 390 dp: whether or not it wraps, its right edge must sit at 370. Pinned by the Task 1 alignment test.
- Loading / load-error / empty states also render the header; their goldens must change with it, and the denied view (no header) must NOT change. Checked in Task 2 by the pre-update failure set and `git status`.
- The brand-delete dialog renders over this screen, so its scrim-dimmed header moves too. Checked in Task 2 (`dialog_brand_delete__*` regenerate; `dialog_logout__*` / `dialog_wizard_exit__*` must stay byte-identical).

## File Structure

- Modify: `app/lib/screens/admin_brands_screen.dart` (`_buildPageHeader`, around lines 263-282): alignment only.
- Modify: `app/test/widgets/screens/admin_brands_chrome_test.dart`: two new tests + the file doc comment mentions #563.
- Modify (regenerated): the 14 PNGs listed in Task 2 under `app/test/goldens/images/`.
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/index.md`: row 22 (`admin-trusted-brands`) only.
- Add: this plan file (committed with the docs change).

## Shared hotspots (open PRs at planning time)

- #570 (issue #562): `admin_destination_screen.dart`, its test, and the index.md admin Tier-3 rows (`AdminDashboardScreen` … `CommunityManagementScreen`). No overlap with row 22, but both edit `index.md`; a textual conflict is unlikely (different rows), resolve by keeping both if it occurs.
- #568 / #569: `add_product_screen.dart` and index.md add-product rows. Same note for `index.md`.
- #396: pipeline/docker/CI files. No overlap.
- No open PR touches `admin_brands_screen.dart`, the `admin_brands__*` / `dialog_brand_delete__*` goldens, `ux_guidelines_test.dart` or `ux_known_issues.dart`.

---

### Task 0: Environment

- [ ] **Step 1: Check the Flutter version**

Run: `$HOME/development/flutter/bin/flutter --version`
Expected: `Flutter 3.47.7`. If not, STOP: goldens must not be regenerated on another version.

- [ ] **Step 2: Install dependencies**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter pub get`
Expected: `Got dependencies!` (or "Resolving dependencies… Got dependencies").

### Task 1: Right-align the page header (§4.1) with a pinning test

**Files:**
- Modify: `app/lib/screens/admin_brands_screen.dart` (`_buildPageHeader`)
- Test: `app/test/widgets/screens/admin_brands_chrome_test.dart`

**Interfaces:**
- Consumes: existing `_pump(WidgetTester, {List<Brand> brands, bool isAdmin})` helper in the test file (RTL `Directionality`, `AdminBrandsScreen.testable`, admin gate open); `AppSpacing.margin` (= 20) from `package:app/theme/app_spacing.dart`.
- Produces: nothing used by later tasks besides the changed layout (which Task 2's goldens capture).

- [ ] **Step 1: Write the failing tests**

In `app/test/widgets/screens/admin_brands_chrome_test.dart`:
- add import `package:app/theme/app_spacing.dart`, and `package:flutter/rendering.dart` for `RenderParagraph` only if `material.dart` does not already provide it (Task 1 Step 5's analyze must show neither `undefined_class` nor `unnecessary_import`);
- extend the file doc comment: `/// Issue #563 (§4.1): the page header H1 + subtitle sit at the RTL content margin (right edge).`;
- add top-level `const _title = 'ניהול מותגים מאושרים';` and `const _subtitle = 'עדכן ואמת מותגים במאגר הנתונים של הקליניקה';`;
- append inside `main()`:

```dart
  for (final size in const <Size>[Size(390, 844), Size(1024, 768)]) {
    testWidgets(
        'page header is right-aligned at the content margin at '
        '${size.width.toInt()} dp (§4.1, #563)', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await _pump(tester);

      final contentRight = size.width - AppSpacing.margin;
      final title = tester.getRect(find.text(_title));
      final subtitle = tester.getRect(find.text(_subtitle));

      // Precondition: the H1 fits on one line, so its box hugs the glyphs
      // and a left-aligned header leaves its right edge short of the margin.
      expect(title.width, lessThan(size.width - 2 * AppSpacing.margin));
      expect(title.right, moreOrLessEquals(contentRight, epsilon: 0.5));
      expect(subtitle.right, moreOrLessEquals(contentRight, epsilon: 0.5));
    });
  }

  testWidgets('wrapped header lines end at the right edge at 2.0x (#563)',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await _pump(tester);

    const contentRight = 390 - AppSpacing.margin;
    final finder = find.text(_title);
    final paragraph = tester.renderObject<RenderParagraph>(finder);
    final origin = tester.getTopLeft(finder);
    final boxes = paragraph.getBoxesForSelection(
      const TextSelection(baseOffset: 0, extentOffset: _title.length),
    );
    // Rightmost glyph edge of every visual line, in global coordinates.
    final lineRights = <double, double>{};
    for (final box in boxes) {
      final r = origin.dx + box.right;
      lineRights.update(box.top, (v) => r > v ? r : v, ifAbsent: () => r);
    }
    expect(lineRights.length, greaterThan(1), reason: 'H1 should wrap at 2.0x');
    for (final right in lineRights.values) {
      expect(right, moreOrLessEquals(contentRight, epsilon: 0.5));
    }
    expect(tester.takeException(), isNull);
  });
```

If the 2.0x precondition `lineRights.length > 1` does not hold (H1 still on one line), raise the scale to `3.0` rather than dropping the test.

- [ ] **Step 2: Run the tests to verify they fail**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/widgets/screens/admin_brands_chrome_test.dart`
Expected: the two `page header is right-aligned …` tests FAIL on `title.right` (actual ≈ 20 + title width, well short of 370 / 1004); the existing 7 tests pass. The 2.0x test may pass already (`TextAlign.right` aligns lines inside a full-width wrapped box); that is fine, it guards against a `TextAlign.left` regression.

- [ ] **Step 3: Fix `_buildPageHeader()` in `app/lib/screens/admin_brands_screen.dart`**

- Header `Column`: `crossAxisAlignment: CrossAxisAlignment.start` (was `.end`).
- Both header `Text`s: `textAlign: TextAlign.start` (was `TextAlign.right`).
- Replace the section comment with `// ── Page-header block (TB1 / TB3, §4.1) ──…` keeping the existing rule length, and add one line inside the method: `// §4.1 (#563): RTL start = the right content margin.`
- Do NOT use `CrossAxisAlignment.stretch`: it makes the H1 box full-width, which the test precondition rejects and which hides glyph alignment from rect-based checks.

- [ ] **Step 4: Run the tests to verify they pass**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/widgets/screens/admin_brands_chrome_test.dart`
Expected: all tests pass (`+10: All tests passed!`).

- [ ] **Step 5: Analyze**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter analyze lib test`
Expected: `No issues found!`

- [ ] **Step 6: Full non-golden suite**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test --exclude-tags golden`
Expected: `All tests passed!` (includes `admin_brands_screen_test.dart`, `admin_brands_narrow_width_test.dart`, `a11y/ux_guidelines_test.dart`).

- [ ] **Step 7: Commit**

Run: `git -C <repo> add app/lib/screens/admin_brands_screen.dart app/test/widgets/screens/admin_brands_chrome_test.dart`

Run: `git -C <repo> commit -m "fix(admin-brands): right-align the page header under RTL (#563)" -m "The admin-trusted-brands page header Column used CrossAxisAlignment.end, the left edge under RTL, so the H1 and subtitle sat flush left. It now uses CrossAxisAlignment.start with TextAlign.start, putting both at the 20 pt content margin on the right (admin-trusted-brands.md section 4.1). Widget tests pin the right edge at 390 and 1024 dp and the wrapped lines at 2.0x text scale." -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"`

Run: `git -C <repo> log -1 --format=%B`
Expected: last line is exactly `Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>`. If not, `git -C <repo> commit --amend` (local, unpushed) to fix it.

### Task 2: Regenerate only the changed goldens

**Files:**
- Modify (expected, 14): `app/test/goldens/images/`
  - `admin_brands__populated__light__phone.png`, `admin_brands__populated__dark__phone.png`, `admin_brands__populated__light__wide.png`, `admin_brands__populated__dark__wide.png`
  - `admin_brands__empty__light__phone.png`, `admin_brands__empty__dark__phone.png`
  - `admin_brands__loading__light__phone.png`, `admin_brands__loading__dark__phone.png`
  - `admin_brands__load_error__light__phone.png`, `admin_brands__load_error__dark__phone.png`
  - `dialog_brand_delete__open__light__phone.png`, `dialog_brand_delete__open__dark__phone.png`, `dialog_brand_delete__open__light__wide.png`, `dialog_brand_delete__open__dark__wide.png`
- Must NOT change: `admin_brands__denied__*` (no header in the denied view), every `dialog_logout__*` / `dialog_wizard_exit__*`, and every other PNG.

**Interfaces:**
- Consumes: Task 1's layout change.
- Produces: the PNG list the PR body names (Task 4).

- [ ] **Step 1: Run the golden suite before updating to confirm the failure set**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test --tags golden`
Expected: exactly the 14 goldens above FAIL (diff images in `app/test/goldens/failures/`, git-ignored); all other golden tests pass. If any other golden fails, STOP and investigate (systematic-debugging) before updating; never update to hide an unexplained diff. Inspect one `*_isolatedDiff.png` (e.g. `admin_brands__populated__light__phone`) with the Read tool: the diff must be confined to the header rows (title + subtitle), nothing below.

- [ ] **Step 2: Update only the two affected golden files**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test --update-goldens test/goldens/admin_brands_golden_test.dart test/goldens/dialogs_golden_test.dart`
Expected: `All tests passed!`

- [ ] **Step 3: List what changed**

Run: `git -C <repo> status --porcelain`
Expected: the 14 PNGs above as ` M`, plus nothing else besides the untracked plan file. Revert any other modified PNG with `git -C <repo> checkout -- app/test/goldens/images/<name>.png` (one per call) and note why it changed.

- [ ] **Step 4: Golden suite green**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test --tags golden`
Expected: `All tests passed!` (205 tests).

- [ ] **Step 5: Clean up diff output**

Run: `rm -r <repo>/app/test/goldens/failures`
Expected: no output (the directory is git-ignored; skip if it does not exist).

- [ ] **Step 6: Commit**

Run: `git -C <repo> add app/test/goldens/images`

Run: `git -C <repo> commit -m "test(goldens): regenerate admin brands and brand-delete dialog for the right-aligned header (#563)" -m "The page header now sits at the right content margin, so the admin_brands populated/empty/loading/load_error goldens and the dialog_brand_delete goldens (screen under the scrim) change. Each diff is confined to the header title and subtitle rows; admin_brands denied and the other dialogs are byte-identical. Regenerated on Linux with Flutter 3.47.7." -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"`

Run: `git -C <repo> log -1 --format=%B`
Expected: last line is exactly `Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>`.

### Task 3: Tracker row + plan

**Files:**
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` (row 22, `admin-trusted-brands`, only)
- Add: `docs/superpowers/plans/2026-12-21-issue-563-brands-header-rtl.md` (this file)

- [ ] **Step 1: Edit row 22**

In row 22, replace the unique text `#557: regenerated for the white brand bar + hairline |` with
`#557: regenerated for the white brand bar + hairline; #563: page-header H1 + subtitle (TB1/TB3) now right-aligned at the 20 pt content margin (§4.1, \`CrossAxisAlignment.start\`), goldens regenerated |`.
No other row changes.

- [ ] **Step 2: Path hygiene check**

Run: `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs`
Expected: no output.

- [ ] **Step 3: Commit**

Run: `git -C <repo> add docs/superpowers/specs/2026-05-19-stitch-screens/index.md docs/superpowers/plans/2026-12-21-issue-563-brands-header-rtl.md`

Run: `git -C <repo> commit -m "docs(tracker): admin-trusted-brands header right-aligned (#563)" -m "Records the section 4.1 header fix on the admin-trusted-brands row and adds the implementation plan." -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"`

Run: `git -C <repo> log -1 --format=%B`
Expected: last line is exactly `Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>`.

### Task 4: Audit, push, PR, hand back the issue

- [ ] **Step 1: Fetch**

Run: `git -C <repo> fetch origin`

- [ ] **Step 2: Foreign-commit audit**

Run: `git -C <repo> log origin/master..HEAD --oneline`
Expected: exactly the 3 commits from Tasks 1-3. Any other commit → STOP, report `STOPPED foreign commits on branch`.

- [ ] **Step 3: Verify every trailer on the branch**

Run: `git -C <repo> log origin/master..HEAD --format=%B`
Expected: each message ends with `Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>`.

- [ ] **Step 4: Push**

Run: `git -C <repo> push -u origin agent/issue-563-brands-header-rtl`

- [ ] **Step 5: Write the PR body**

With the Write tool, write the body to a scratch file (session scratchpad, not the repo):

```markdown
Closes #563

## Summary
- `admin_brands_screen.dart` `_buildPageHeader`: the header `Column` uses `CrossAxisAlignment.start` (RTL leading = right) instead of `.end` (left under RTL), and both texts use `TextAlign.start`. The H1 "ניהול מותגים מאושרים" and its subtitle now sit at the 20 pt content margin, per `admin-trusted-brands.md` §4.1.
- `admin_brands_chrome_test.dart`: pins the H1/subtitle right edge at the content margin at 390 dp and 1024 dp, and checks that wrapped H1 lines end at the right edge at 2.0x text scale.
- `index.md`: row 22 (admin-trusted-brands) notes the fix.

Not changed (out of scope, possible follow-up): the search and stats bento cards also use `CrossAxisAlignment.end` for their labels.

## Regenerated goldens (14, Linux, Flutter 3.47.7)
Before/after: GitHub's image diff for each PNG in the Files changed tab. Each diff is confined to the header title + subtitle rows.
- `admin_brands__populated__{light,dark}__{phone,wide}.png` (4)
- `admin_brands__empty__{light,dark}__phone.png` (2)
- `admin_brands__loading__{light,dark}__phone.png` (2)
- `admin_brands__load_error__{light,dark}__phone.png` (2)
- `dialog_brand_delete__open__{light,dark}__{phone,wide}.png` (4)

Unchanged: `admin_brands__denied__*` (no header in the denied view) and all other goldens.

## Verification
- `flutter analyze lib test`: <paste result, expected "No issues found!">
- `flutter test --exclude-tags golden`: <paste pass count>
- `flutter test --tags golden`: <paste pass count, expected 205>
- E2E was not run (local Supabase stack not touched).

🤖 Generated with [Claude Code](https://claude.com/claude-code)
```

Replace the three `<paste …>` markers with the real results from Tasks 1-2 before creating the PR; if the actual regenerated set differs from the 14 listed, list the actual files.

- [ ] **Step 6: Create the PR**

Run: `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-563-brands-header-rtl --title "fix(admin-brands): right-align the page header under RTL (#563)" --body-file <scratch-file>`
Expected: a PR URL.

- [ ] **Step 7: Comment on the issue**

Run: `gh issue comment 563 --repo Maortz/allergy-detector --body "Implemented in <PR URL>: page header right-aligned at the content margin (§4.1), widget tests at 390/1024 dp and 2.0x, 14 goldens regenerated."`

- [ ] **Step 8: Release the claim**

Run: `gh issue edit 563 --repo Maortz/allergy-detector --remove-label agent-in-progress`
