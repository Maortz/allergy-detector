# Issue #455 — No Layout Overflow at 320 dp Width Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Remove every `uxNarrow320` skip from `app/test/a11y/ux_guidelines_test.dart` and make the UX-guideline suite pass, by fixing the `AllergenCard` sub-pixel bottom overflow and the admin-trusted-brands horizontal overflow at 1.0x text on a 320 dp phone (admin brands also overflows at 360 and 390 dp).

**Architecture:** Two independent fixes. (1) `AllergenCard` padding goes from `EdgeInsets.all(AppSpacing.md)` (16) to `EdgeInsets.all(AppSpacing.sm)` (8), which is exactly what the glossary specifies (`_components-glossary.md` Variant C: "Padding: `EdgeInsets.all(8)`"). The icon + label column is centred, so roomy tiles (390 dp phones, tablets) render pixel-identically; only the narrow tiles gain room. (2) Admin brands: copy open PR #461's (`#454`) `admin_brands_screen.dart` + `utils/text_scale.dart` **verbatim** (plus their two tests). That code stacks the search/stats bento and the brand-row controls below a text-scale-adjusted width threshold and makes the stats label and the brand details `Flexible`/`Expanded`, which fixes 320/360/390 dp at 1.0x. Identical changes on both branches merge cleanly in git.

**Tech Stack:** Flutter / Dart, `flutter_test`, the in-repo UX-guideline harness (`app/test/helpers/ux_guidelines.dart`).

**Spec:** GitHub issue #455 (`gh issue view 455 --repo Maortz/allergy-detector --comments`); `docs/superpowers/specs/2026-05-19-stitch-screens/_components-glossary.md` §"Variant C — Wizard / onboarding selection chip"; `docs/superpowers/specs/2026-05-19-stitch-screens/index.md`.

**Branch:** `agent/issue-455-narrow-320-overflow` already exists (cut from `master` at `5201e27`) and is checked out. It holds one commit: this plan. **Execution starts at Task 1.**

## Global Constraints

- ONE shell command per Bash tool call. Never chain with `&&`, `;` or `|`.
- Git: run as `git -C <repo-root> <args>` (shown below as `git <args>`).
- Flutter: run from `app/` (e.g. `env -C <repo-root>/app <flutter-bin> test ...`). If the CWD already is `app/`, do not prefix `cd app`.
- Never `pumpAndSettle` in `app/test/search_scan_screen_test.dart` (not touched by this plan).
- Never merge PRs, never force-push, never weaken CI (iOS is a blocking check).
- No personal info (email, absolute home paths) in commits, PR body or issue comments — repo-relative paths only.
- Every commit message ends with a blank line then `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.
- The PR body ends with `🤖 Generated with [Claude Code](https://claude.com/claude-code)`.
- Theme tokens only (`AppSpacing`, `AppTypography`, `colorScheme`) — no literal sizes/colours in production code.
- No text-scale clamping.
- **Do not touch** skips owned by #452 (`uxChevrons`), #453 (`uxContrast*`), #454 (`uxTextScale130`/`uxTextScale200`) — including on admin-trusted-brands.
- **Do not edit `app/test/a11y/ux_known_issues.dart`.** `uxNarrow320` / `UxKnownIssues.narrowOverflow` become unused here (the analyzer does not flag unused public consts — verified), but open PR #460 adds `uxContrastOverflowDark` that references `UxKnownIssues.narrowOverflow`; deleting it would break #460 and conflict with #461's adjacent deletions. Their removal is a follow-up once #460's skip is gone.

## Investigation results (already done by the planner — do not redo)

Measured with all `uxNarrow320` skips removed:

| Screen | master | #461 branch | master + this plan | #461 + this plan |
|---|---|---|---|---|
| add-product-step-3/4 | 5× `0.500 px bottom` at `widgets/allergen_card.dart:71` | same | pass | pass |
| onboarding-allergen-selection | 5× `0.333 px bottom` | same | pass | pass |
| allergen-management | `1.3 px` ×2 (selected), `0.333 px` ×3 | same | pass | pass |
| admin-trusted-brands | `50 px right` (`admin_brands_screen.dart:319`), `32`/`94 px right` (`:466`) | pass | pass | pass |

- Admin brands at 1.0x also overflows on master at 360 dp and 390 dp (stats row `:319` and brand row `:466`, e.g. 24 px right at 390); fixed by the #461 code.
- `AllergenCard` icon/label rects at 106×106, 171×106.9 and 150×150 tiles are identical before/after the padding change (selected and unselected).
- PR #451's 31 golden tests (incl. 8 onboarding goldens, 390 dp and 1024 dp) pass unchanged with `EdgeInsets.all(AppSpacing.sm)` — **no golden needs regenerating**.
- Full `flutter test` on master + this change: green except admin brands before Task 2. On #461 + this change with every `uxNarrow320` skip removed: analyzer clean, full suite green.
- `git merge-tree` of this change vs `origin/agent/issue-454-text-scale-overflow`: the only conflict is `app/test/a11y/ux_guidelines_test.dart` (skip-list lines both PRs edit). The copied files merge cleanly.

## Review Focus

1. **Longest real allergen name in the narrowest tile** — seed catalog names are single words up to 6 letters (`אגוזים`, `שומשום`); at 320 dp each must render on one line with no overflow. Pinned by Task 1's tile tests using `אגוזים`.
2. **Selected card in a narrow tile** (2 pt border eats 1 px more height than unselected — this was the 1.3/1.5 px case). Pinned by Task 1's `selected=true` tile tests; the locked variant reuses the same `card`.
3. **Roomy tiles must not move** (390 dp phones, tablets, #451 goldens). Pinned by Task 1's "content stays vertically centred" test; goldens already verified by the planner.
4. **Admin brands between breakpoints** (360 dp, the common small Android width) — pinned by Task 2's 360 dp case.
5. **Narrow width combined with large text** — not exercised by this branch; covered by #461's `textScale130/200` checks once both merge (planner verified the combination is green).

---

### Task 1: AllergenCard fits narrow fixed-aspect grid tiles

**Files:**
- Modify: `app/lib/widgets/allergen_card.dart` (the `Container` `padding:` at line 62)
- Modify: `app/test/a11y/ux_guidelines_test.dart` (skip lists of 4 screens)
- Test: `app/test/widgets/allergen_card_test.dart` (append a group)

**Interfaces:**
- Consumes: nothing.
- Produces: no API change; `AllergenCard` keeps its constructor.

- [ ] **Step 1: Remove the `uxNarrow320` skips for the four AllergenCard screens**

In `app/test/a11y/ux_guidelines_test.dart` change exactly these lines (leave everything else, including admin-trusted-brands, untouched):

```dart
// 'add-product-step-3-contains'
    skips: const [uxTextScale200, uxChevrons],
// 'add-product-step-4-may-contain'
    skips: const [uxTextScale200],
// 'onboarding-allergen-selection'
    skips: const [uxTextScale200],
// 'allergen-management'
    skips: const [uxTextScale200],
```

- [ ] **Step 2: Append the failing widget tests** to `app/test/widgets/allergen_card_test.dart`, as a second group inside `main()` after the existing `'AllergenCard DD-13 selected style'` group:

```dart
  group('AllergenCard fits narrow grid tiles (#455)', () {
    // Longest seed-catalog name (supabase/seed.sql).
    const allergen = Allergen(id: 'id-nuts', nameHe: 'אגוזים', nameEn: 'Nuts');

    Future<void> pumpTile(
      WidgetTester tester,
      Size tile, {
      bool isSelected = false,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: Scaffold(
            body: Directionality(
              textDirection: TextDirection.rtl,
              child: Center(
                child: SizedBox.fromSize(
                  size: tile,
                  child: AllergenCard(
                    allergen: allergen,
                    isSelected: isSelected,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    // Tile sizes the grids hand out on a 320 dp phone at 1.0x text:
    // onboarding / manage-allergens (3 cols, ratio 1) and add-product
    // steps 3-4 (2 cols, ratio 1.6).
    const squareTile = Size(82.67, 82.67);
    const wizardTile = Size(132, 82.5);

    for (final isSelected in <bool>[false, true]) {
      testWidgets('square 320 dp tile, selected=$isSelected', (tester) async {
        await pumpTile(tester, squareTile, isSelected: isSelected);
        expect(tester.takeException(), isNull);
      });

      testWidgets('wizard 320 dp tile, selected=$isSelected', (tester) async {
        await pumpTile(tester, wizardTile, isSelected: isSelected);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('content stays vertically centred in a roomy tile',
        (tester) async {
      await pumpTile(tester, const Size(106, 106));
      final card = tester.getRect(find.byType(AllergenCard));
      final icon = tester.getRect(find.byType(Icon).first);
      final label = tester.getRect(find.text('אגוזים'));
      expect(icon.top - card.top, closeTo(card.bottom - label.bottom, 0.01));
    });
  });
```

- [ ] **Step 3: Run the new tests — verify they fail**

Run (from `app/`): `flutter test test/widgets/allergen_card_test.dart --plain-name "#455"`
Expected: 4 FAIL — `A RenderFlex overflowed by 0.330 pixels on the bottom.` (square, unselected), `0.500` (wizard, unselected), `1.3` (square, selected), `1.5` (wizard, selected). The "vertically centred" test PASSES (it is a guard, not a red test).

- [ ] **Step 4: Run the UX suite's 320 dp check — verify the four screens fail**

Run (from `app/`): `flutter test test/a11y/ux_guidelines_test.dart --plain-name "320 dp"`
Expected: 8 FAIL (light+dark × add-product-step-3-contains, add-product-step-4-may-contain, onboarding-allergen-selection, allergen-management), each listing `RenderFlex overflowed by … pixels on the bottom. at lib/widgets/allergen_card.dart:71`. Admin brands is still skipped.

- [ ] **Step 5: Change the padding in `app/lib/widgets/allergen_card.dart`**

Replace `padding: const EdgeInsets.all(AppSpacing.md),` in the `card` `Container` with:

```dart
      // Glossary `#allergen-chip` Variant C: `EdgeInsets.all(8)`. The icon +
      // label column is centred, so roomy tiles render identically at any
      // padding; `md` (16) left the fixed-aspect grid tiles of a 320 dp phone
      // up to 1.5 px short (#455).
      padding: const EdgeInsets.all(AppSpacing.sm),
```

Nothing else in the widget changes.

- [ ] **Step 6: Re-run both — verify they pass**

Run (from `app/`): `flutter test test/widgets/allergen_card_test.dart`
Expected: all PASS (3 existing + 5 new).

Run (from `app/`): `flutter test test/a11y/ux_guidelines_test.dart --plain-name "320 dp"`
Expected: all PASS; admin-trusted-brands 320 dp still reported as skipped.

- [ ] **Step 7: Commit**

```
git add app/lib/widgets/allergen_card.dart app/test/widgets/allergen_card_test.dart app/test/a11y/ux_guidelines_test.dart
```
```
git commit -m "fix(a11y): allergen tiles fit 320 dp grids (#455)" -m "AllergenCard padding md -> sm, matching glossary Variant C (EdgeInsets.all(8)). Content is centred, so roomy tiles render identically; 320 dp grid tiles no longer overflow by 0.3-1.5 px. Removes uxNarrow320 from add-product steps 3-4, onboarding and allergen-management." -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 2: Admin brands bento and brand rows fit narrow phones (code mirrored from #461)

**Files:**
- Create: `app/test/widgets/screens/admin_brands_narrow_width_test.dart`
- Modify: `app/test/a11y/ux_guidelines_test.dart` (admin-trusted-brands skip list)
- Copied verbatim from `origin/agent/issue-454-text-scale-overflow` (PR #461):
  - Modify: `app/lib/screens/admin_brands_screen.dart`
  - Create: `app/lib/utils/text_scale.dart`
  - Create: `app/test/utils/text_scale_test.dart`
  - Modify: `app/test/widgets/screens/admin_brands_screen_test.dart` (adds group `'AdminBrandsScreen — large text (#454)'`)

**Interfaces:**
- Consumes: `UxScreen`, `UxTheme`, `pumpUxScreen` (`app/test/helpers/ux_guidelines.dart`); `UxFakeBrandService` (`app/test/a11y/ux_fixtures.dart`, returns brands `תנובה` verified + `שטראוס`).
- Produces (from #461, verbatim): `double textScaleOf(BuildContext context)` in `app/lib/utils/text_scale.dart`; private consts `_kBentoMinWidth = 300`, `_kBrandRowInlineMinWidth = 260` in `admin_brands_screen.dart`.

- [ ] **Step 1: Write the failing regression test** `app/test/widgets/screens/admin_brands_narrow_width_test.dart`:

```dart
import 'package:app/screens/admin_brands_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../a11y/ux_fixtures.dart';
import '../../helpers/ux_guidelines.dart';

/// Issue #455: the admin brands bento (search + stats) and brand rows
/// overflowed horizontally at 1.0x text on 320, 360 and even 390 dp phones.
/// The UX suite only checks 320 dp at 1.0x, so the wider phones are pinned
/// here.
void main() {
  const screen = UxScreen('admin-trusted-brands', _build);

  for (final width in <double>[320, 360, 390]) {
    testWidgets('no overflow at ${width.toInt()} dp wide, 1.0x text',
        (tester) async {
      await pumpUxScreen(
        tester,
        screen,
        theme: UxTheme.light,
        size: Size(width, 800),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('תנובה'), findsOneWidget);
      expect(find.byType(Switch), findsNWidgets(2));
    });
  }
}

Widget _build() => AdminBrandsScreen.testable(brandService: UxFakeBrandService());
```

- [ ] **Step 2: Remove admin-trusted-brands' `uxNarrow320` skip** in `app/test/a11y/ux_guidelines_test.dart`:

```dart
    skips: const [uxContrast, uxTextScale130, uxTextScale200],
```

- [ ] **Step 3: Run — verify it fails**

Run (from `app/`): `flutter test test/widgets/screens/admin_brands_narrow_width_test.dart`
Expected: 3 FAIL (320, 360, 390); logs show `A RenderFlex overflowed by 50 pixels on the right` (`admin_brands_screen.dart:319`) and `32`/`94 pixels on the right` (`:466`) at 320 dp, and further `:319` / `:466` overflows (e.g. `24 pixels on the right` at `:466`) at 390 dp.

- [ ] **Step 4: Check whether #461 is still unmerged and unchanged in the copied files**

Run: `git fetch origin`
Run: `git merge-base --is-ancestor origin/agent/issue-454-text-scale-overflow origin/master`
- Exit 0 (already merged into master): STOP this task — rebase is not allowed and the branch would be stale; report `STOPPED #461 merged mid-execution; recut branch from master`.
- Exit 1 (not merged): continue.

Run: `git diff --stat master origin/agent/issue-454-text-scale-overflow -- app/lib/screens/admin_brands_screen.dart app/lib/utils/text_scale.dart app/test/utils/text_scale_test.dart app/test/widgets/screens/admin_brands_screen_test.dart`
Expected (as planned): `admin_brands_screen.dart | 193`, `text_scale.dart | 15`, `text_scale_test.dart | 33`, `admin_brands_screen_test.dart | 30`. If the numbers differ, #461 was updated: that is fine (the newest #461 version is what must be mirrored) — continue, and mention the updated #461 head SHA in the PR body.

Run: `git merge-base master origin/agent/issue-454-text-scale-overflow` — note the printed SHA (`<base>`; `5201e27…` at planning time).
Run: `git diff --stat <base> master -- app/lib/screens/admin_brands_screen.dart app/test/widgets/screens/admin_brands_screen_test.dart`
Expected: empty output (master has not changed these files since #461 branched, so checking them out loses nothing from master). If not empty: STOP and report `FAILED master changed admin_brands files after #461 branched; manual merge needed`.

- [ ] **Step 5: Copy #461's code verbatim**

Run: `git checkout origin/agent/issue-454-text-scale-overflow -- app/lib/screens/admin_brands_screen.dart app/lib/utils/text_scale.dart app/test/utils/text_scale_test.dart app/test/widgets/screens/admin_brands_screen_test.dart`

Do NOT edit these four files afterwards (not even formatting or comment wording such as their `(#454)` references) — byte-identical content is what makes the later merge with #461 conflict-free. What the copy brings in (for the reviewer):
- `app/lib/utils/text_scale.dart`: `textScaleOf(context)` = `MediaQuery.textScalerOf(context).scale(14) / 14`.
- `_buildBentoRow()`: `LayoutBuilder`; if `constraints.maxWidth / textScaleOf(context) < _kBentoMinWidth` (300) → `Column(stretch)[search, SizedBox(height: md), stats]`, else the original `Row` of `Expanded(flex 2)` / `Expanded(flex 1)`.
- `_buildStatsCard()`: "מותגים רשומים" label wrapped in `Flexible`, plus `SizedBox(width: AppSpacing.sm)` before the count.
- `_BrandRowCard`: `LayoutBuilder`; details become `Expanded(child: _buildDetails(context, cs))`; if `maxWidth / textScaleOf(context) >= _kBrandRowInlineMinWidth` (260) → single `Row([...controls, ...details])`, else `Column(stretch)[Row(details), SizedBox(height: sm), Row(controls)]`. At 1.0x: 320 dp stacks (row width 230), 360/390 dp stay single-row.

- [ ] **Step 6: Run — verify it passes**

Run (from `app/`): `flutter test test/widgets/screens/admin_brands_narrow_width_test.dart test/widgets/screens/admin_brands_screen_test.dart test/utils/text_scale_test.dart`
Expected: all PASS (3 + 17 + 2).

Run (from `app/`): `flutter test test/a11y/ux_guidelines_test.dart --plain-name "admin-trusted-brands"`
Expected: all non-skipped PASS, incl. `[light]`/`[dark] no overflow at 320 dp wide`.

- [ ] **Step 7: Commit**

```
git add app/lib/screens/admin_brands_screen.dart app/lib/utils/text_scale.dart app/test/utils/text_scale_test.dart app/test/widgets/screens/admin_brands_screen_test.dart app/test/widgets/screens/admin_brands_narrow_width_test.dart app/test/a11y/ux_guidelines_test.dart
```
```
git commit -m "fix(a11y): admin brands fit 320-390 dp phones (#455)" -m "Mirrors PR #461 (#454) verbatim for admin_brands_screen.dart, utils/text_scale.dart and their tests, so both PRs merge cleanly: the search/stats bento and brand-row controls stack below a text-scale-adjusted width, and the stats label / brand details flex. Adds a 1.0x regression test at 320/360/390 dp and removes admin-trusted-brands' uxNarrow320 skip." -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 3 (A6): Spec tracker note

**Files:**
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/index.md`

Placement matters: #460 and #461 both insert bullets after the `- **Next:** …` line (~line 145) of `## Status summary`, and #452 edits table rows 6/13/15 and inserts after row 22. To stay conflict-free with all three, insert the new bullet **directly after the `- **Implementation:** …` bullet (~line 140)** and touch no other line.

- [ ] **Step 1: Insert this bullet after the `- **Implementation:**` line**

```markdown
- **Narrow phones (320 dp, 1.0×):** #455 — every screen passes the UX-suite `narrow320` check. `AllergenCard` padding now matches glossary Variant C (`EdgeInsets.all(8)`, was 16) so the fixed-aspect allergen tiles of onboarding, allergen-management and add-product steps 3–4 fit (roomy tiles render identically); admin-trusted-brands stacks its search/stats bento below 300 dp and its brand-row controls below 260 dp of text-scale-adjusted width (code shared verbatim with #454), fixing 320/360/390 dp.
```

- [ ] **Step 2: Commit**

```
git add docs/superpowers/specs/2026-05-19-stitch-screens/index.md
```
```
git commit -m "docs(specs): note #455 narrow-phone fixes in spec tracker" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 4: Verify

- [ ] **Step 1:** Run (from `app/`): `flutter pub get` — Expected: `Got dependencies!` or `Changed N dependencies!`, exit 0.
- [ ] **Step 2:** Run (from `app/`): `flutter analyze lib test` — Expected: `No issues found!`
- [ ] **Step 3:** Run (from `app/`): `flutter test` — Expected: exit 0, `All tests passed!` (skips allowed; the console prints expected `… failed: Exception: boom`-style log lines from error-path tests — these are not failures).
- [ ] **Step 4:** Run: `git grep -n "uxNarrow320" -- app/test/a11y/ux_guidelines_test.dart` — Expected: no output (exit 1).
- [ ] **Step 5:** Run: `git status --short` — Expected: only `?? .claude/jobs/` (pre-existing, not ours; never commit it).

If any step fails, fix within this plan's files and re-run from Step 2; never weaken a test or add a skip.

---

### Task 5: Merge-compatibility check vs #461 (read-only)

- [ ] **Step 1:** Run: `git fetch origin`
- [ ] **Step 2:** Run: `git merge-tree --write-tree --name-only origin/agent/issue-454-text-scale-overflow HEAD`
  Expected: exit 1 with exactly one conflicted path: `app/test/a11y/ux_guidelines_test.dart` (skip-list lines both PRs edit; resolution = drop both `uxTextScale*` and `uxNarrow320` from the affected lists). `admin_brands_screen.dart`, `text_scale.dart`, the two copied tests and `index.md` must NOT appear. If anything else conflicts, investigate (most likely #461 was updated after Task 2 — re-copy the files per Task 2 Step 5 in a new commit and re-run Task 4).
- [ ] **Step 3:** For the PR body, also run (informational): `git merge-tree --write-tree --name-only origin/agent/issue-453-contrast-tokens HEAD` and `git merge-tree --write-tree --name-only origin/agent/issue-452-rtl-chevrons HEAD`. Expected: each conflicts only in `app/test/a11y/ux_guidelines_test.dart`. Record all three results.

---

### Task 6 (A7): Drift check

- [ ] **Step 1:** Run: `git fetch origin`
- [ ] **Step 2:** Run: `git log origin/master..HEAD --oneline`
  Expected: exactly our commits — `docs(plan): issue #455 narrow 320dp overflow`, `fix(a11y): allergen tiles fit 320 dp grids (#455)`, `fix(a11y): admin brands fit 320-390 dp phones (#455)`, `docs(specs): note #455 narrow-phone fixes in spec tracker` (plus any fix-up commit you made in Task 4/5). If any foreign commit appears (another agent committed on this working copy), STOP: do not push; report `STOPPED foreign commits on branch`.

---

### Task 7 (A8): Push and open the PR

- [ ] **Step 1:** Run: `git push -u origin agent/issue-455-narrow-320-overflow`
- [ ] **Step 2:** Create the PR (one command; write the body to a scratch file first with the Write tool, then pass `--body-file`):

Run: `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-455-narrow-320-overflow --title "fix(a11y): no layout overflow at 320 dp width (#455)" --body-file <scratch>/pr-455.md`

Body (fill the bracketed results from Tasks 4–5 with the real output):

```markdown
Closes #455

## What changed, per screen
- **add-product-step-3-contains / step-4-may-contain, onboarding-allergen-selection, allergen-management** — `AllergenCard` padding `EdgeInsets.all(AppSpacing.md)` (16) → `EdgeInsets.all(AppSpacing.sm)` (8), which is what glossary Variant C specifies. The icon + label column is centred, so roomy tiles are pixel-identical; the 320 dp tiles (82.67² / 132×82.5) no longer overflow by 0.33–1.5 px.
- **admin-trusted-brands** — the search/stats bento stacks below 300 dp and the brand-row toggle/edit controls drop under the details below 260 dp (text-scale-adjusted width); the stats label and brand details flex. Fixes the 50/32/94 px overflow at 320 dp and the stats/brand-row overflows that remained at 360 and 390 dp.
- `uxNarrow320` removed from all 5 screens. New tests: `allergen_card_test.dart` group "fits narrow grid tiles (#455)"; `admin_brands_narrow_width_test.dart` (1.0x at 320/360/390 dp).

## Shared code with #461 (#454)
`app/lib/screens/admin_brands_screen.dart`, `app/lib/utils/text_scale.dart`, `app/test/utils/text_scale_test.dart` and `app/test/widgets/screens/admin_brands_screen_test.dart` are byte-identical copies of #461's versions (`git checkout origin/agent/issue-454-text-scale-overflow -- …`), so whichever PR merges second sees no conflict in them. `AllergenCard` is not touched by #461; at 1.0x `allergenTileAspectRatio` returns the base ratio, so #461 alone does not fix the tile overflow.

## Merge compatibility
- vs #461: `git merge-tree` → [result; expected: only `app/test/a11y/ux_guidelines_test.dart` conflicts]
- vs #460: [result] · vs #459: [result]
The `ux_guidelines_test.dart` conflicts are small skip-list edits on the same lines (resolution: drop every skip each PR removes). `app/test/a11y/ux_known_issues.dart` is intentionally untouched: `uxNarrow320` / `UxKnownIssues.narrowOverflow` stay because #460 references `narrowOverflow`.

## Follow-up for #460
#460 adds `uxContrastOverflowDark` on admin-trusted-brands (linked to #455) because the overflow stripes polluted the dark contrast check. Once both PRs are merged, delete `uxContrastOverflowDark` from that screen's skips and from `ux_known_issues.dart` (and then `uxNarrow320` / `narrowOverflow` if unused).

## Goldens (#451)
Pilot goldens (home-dashboard, onboarding, product-details, community-review) were run with this `AllergenCard` change: all 31 pass unchanged (onboarding is the only pilot using `AllergenCard`; at 390/1024 dp its tiles are roomy). **No golden needs regenerating.**

## Verification
- `flutter analyze lib test`: [No issues found!]
- `flutter test`: [N passed, M skipped, 0 failed]
- Planner also verified #461 + this change with every `uxNarrow320` skip removed: analyzer clean, full suite green.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
```

---

### Task 8 (A9): Comment on the issue and release the claim

- [ ] **Step 1:** Run: `gh issue comment 455 --repo Maortz/allergy-detector --body "Fix is up in <PR URL>. All five uxNarrow320 skips removed. Admin brands reuses #461's code verbatim (clean merge in those files; only small skip-list conflicts in ux_guidelines_test.dart). Once #460 is also merged, delete its uxContrastOverflowDark skip on admin-trusted-brands — the overflow it worked around is gone."`
- [ ] **Step 2:** Run: `gh issue edit 455 --repo Maortz/allergy-detector --remove-label agent-in-progress`
