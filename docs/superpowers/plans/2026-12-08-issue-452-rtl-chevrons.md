# Issue #452 — RTL forward chevrons Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make every "forward" chevron in the app render pointing **left** in RTL by switching `Icons.chevron_left` → `Icons.chevron_right`, and turn the UX-guideline `rtlChevrons` check back on for every screen it was skipped on.

**Architecture:** `Icons.chevron_left`/`chevron_right` are `matchTextDirection: true` glyphs, so Flutter mirrors them under an RTL `Directionality`. The design canon ("`chevron_left` = RTL forward") describes the glyph the user *sees* in the Stitch art (web Material Symbols, never mirrored). In Flutter that glyph is produced by `Icons.chevron_right`. This is a pure glyph swap at 11 call sites in 10 files — no layout, color, size or behavior change — plus test/spec updates and a new design decision (DD-18) recording the translation rule.

**Tech Stack:** Flutter / Dart, `flutter_test`, the in-repo UX guideline harness (`app/test/helpers/ux_guidelines.dart`).

**Spec:** GitHub issue #452 (body + maintainer decision comment: "switch the forward chevrons to `Icons.chevron_right` (auto-mirrors to point left in RTL). Update the tests that assert `chevron_left` (`settings_screen_test.dart` ST10, `add_product_screen_test.dart` S1-8/S3-9, `review_next_screen_test.dart` RN8) and the design-decision text that names `chevron_left`. Regenerate any goldens that show these chevrons."). Design canon: `docs/superpowers/specs/2026-05-19-stitch-screens/` (`_design-decisions.md` DD-5, `_components-glossary.md`, `index.md`).

**Branch:** `agent/issue-452-rtl-chevrons` is **already created** from an up-to-date `master` and checked out; this plan file is committed on it. Execution starts at Task 1.

## Global Constraints

- ONE shell command per Bash tool call. Never chain with `&&`, `;`, or `|`. Every git / gh / flutter command is its own call.
- `flutter` / `dart` commands run with working directory `app/`. Use the Flutter SDK binary configured for this host (`flutter` on PATH or the SDK's `bin/flutter`). If the shell is already in `app/`, do not prefix `cd app`.
- Never `pumpAndSettle` in `app/test/search_scan_screen_test.dart` (not touched by this plan — keep it that way).
- Never merge PRs, never force-push. iOS is a blocking CI check; do not touch `.github/workflows/`.
- Keep personal info (emails, absolute home paths) out of files, commits and PR bodies — repo-relative paths only.
- Every commit message ends with the line: `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`
- PR body ends with: `🤖 Generated with [Claude Code](https://claude.com/claude-code)`
- Only `#452` work. Do **not** touch the `uxContrast*` (#453), `uxTextScale*` (#454) or `uxNarrow320` (#455) skips or their `UxKnownIssues` constants — sibling branches own them.
- Back-navigation glyphs (`Icons.arrow_back_ios` in `community_review_screen.dart`, `feedback_screen.dart`, `feedback_success_screen.dart`) and the home quick-scan `Icons.arrow_forward_ios` (`home_screen.dart`) are **out of scope** — they already render correctly in RTL (back → right, forward → left) and the harness passes them.
- Use existing theme tokens; this change introduces no colors, sizes or spacings. Keep every `const` that exists today.

## Review Focus

1. **Populated Saved Products list / BrandCard** — the UX suite pumps `saved-products` with empty prefs (no rows) and never renders the (currently unused) `BrandCard`, so their chevrons are not exercised by un-skipping. Task 1 adds `app/test/a11y/forward_chevrons_test.dart` covering both.
2. **Dark theme** — a reviewer expects the fix to hold in both themes; the UX suite runs `rtlChevrons` for `light` and `dark`, so un-skipping covers it (no extra test).
3. **Back arrows stay pointing right** — `rtlChevrons` also asserts back arrows render right; screens with `arrow_back_ios` (report-issue, report-success, community-review) already run the check un-skipped and must stay green (verified by the full suite run in Task 1 Step 6).
4. **Avoid banner `Row(textDirection: rtl)`** — `Row.textDirection` does not set ambient `Directionality`; the glyph mirrors off the ambient RTL. Covered by un-skipping `product-details-avoid`.
5. **Sibling-branch merge conflicts** — #453/#454/#455 edit the same `skips:` lines; the PR body must call this out (Task 3).

---

## File Structure

| File | Change |
|---|---|
| `app/lib/screens/product_details.dart` | avoid-banner chevron glyph + doc comment |
| `app/lib/screens/add_product_screen.dart` | 3 continue-button glyphs (steps 1, 2, 3) + S3-9 comment |
| `app/lib/screens/review_next_screen.dart` | "בדוק עכשיו" glyph |
| `app/lib/screens/review_all_clear_screen.dart` | "חזרה לבית" glyph |
| `app/lib/screens/settings_screen.dart` | menu-row trailing glyph |
| `app/lib/screens/drawer_user_screen.dart` | drawer-row trailing glyph |
| `app/lib/screens/admin_navigation_drawer.dart` | drawer-row trailing glyph |
| `app/lib/screens/app_preferences_screen.dart` | row trailing glyph |
| `app/lib/screens/saved_products_screen.dart` | row trailing glyph |
| `app/lib/widgets/brand_card.dart` | trailing glyph |
| `app/test/widgets/screens/settings_screen_test.dart` | ST10 assertion |
| `app/test/widgets/screens/add_product_screen_test.dart` | S1-8, S3-9 assertions |
| `app/test/widgets/screens/review_next_screen_test.dart` | RN8 assertion |
| `app/test/a11y/ux_guidelines_test.dart` | remove every `uxChevrons` skip |
| `app/test/a11y/ux_known_issues.dart` | delete `forwardChevrons` + `uxChevrons` |
| `app/test/a11y/forward_chevrons_test.dart` | **create** — regression for Saved Products rows + BrandCard |
| `app/test/helpers/ux_guidelines.dart` | doc-comment pointer to DD-18 only |
| `docs/superpowers/specs/2026-05-19-stitch-screens/_design-decisions.md` | DD-5 wording, new DD-18, recurring-artifacts paragraph |
| `docs/superpowers/specs/2026-05-19-stitch-screens/_components-glossary.md` | 3 mentions |
| `docs/superpowers/specs/2026-05-19-stitch-screens/nav-drawer-user.md` | §7.4 Flutter snippet |
| `docs/superpowers/specs/2026-05-19-stitch-screens/settings-profile.md` | §4.3 trailing-chevron line |
| `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` | DD range, 4 cell mentions, #452 note |

---

### Task 1: Forward chevrons render left in RTL (code + tests)

**Files:**
- Modify: the 10 `app/lib/**` files in the table above
- Modify: `app/test/widgets/screens/settings_screen_test.dart:230-240`, `app/test/widgets/screens/add_product_screen_test.dart:381-396` and `:499-507`, `app/test/widgets/screens/review_next_screen_test.dart:151-165`
- Modify: `app/test/a11y/ux_guidelines_test.dart`, `app/test/a11y/ux_known_issues.dart`, `app/test/helpers/ux_guidelines.dart:399`
- Create: `app/test/a11y/forward_chevrons_test.dart`

**Interfaces:**
- Consumes (existing, unchanged): `uxViolations(WidgetTester, UxScreen, UxCheck, UxTheme) → Future<List<String>>`, `UxScreen(String name, Widget Function() build, {...})`, `UxCheck.rtlChevrons`, `UxTheme.light`/`.dark` from `app/test/helpers/ux_guidelines.dart`; `UxFixtures.oneFavorite()` from `app/test/a11y/ux_fixtures.dart`; `SavedProductsScreen()` (all params optional); `BrandCard({required String name, double? trustScore, int? productCount, VoidCallback? onTap})`.
- Produces: nothing new for later tasks. After this task `uxChevrons` and `UxKnownIssues.forwardChevrons` no longer exist.

- [ ] **Step 1: Update the four widget-test assertions to the new glyph (red)**

`settings_screen_test.dart` (ST10) — rename and flip:

```dart
    testWidgets(
      'menu rows use chevron_right, which RTL mirrors to point left (ST10)',
      (tester) async {
        testProfile = testProfile.copyWith(isAdmin: false);
        await tester.pumpWidget(createWidgetUnderTest());

        // Default (non-admin) profile renders 5 rows, each with a forward
        // chevron. chevron_right auto-mirrors to point left in RTL (#452).
        expect(find.byIcon(Icons.chevron_right), findsNWidgets(5));
        expect(find.byIcon(Icons.chevron_left), findsNothing);
      },
    );
```

`add_product_screen_test.dart` — S1-8: rename to `'S1-8 continue button has the RTL-forward chevron_right icon'` and change the matcher to `find.byIcon(Icons.chevron_right)` (still `findsOneWidget`). S3-9: rename to `'S3-9 footer has "חזרה" OutlinedButton and "המשך" with chevron_right'` and change the matcher to `find.byIcon(Icons.chevron_right)`.

`review_next_screen_test.dart` — RN8: update the section comment to `// RN8 — "בדוק עכשיו" has RTL-forward chevron_right icon; favourite icon button present`, rename the test to `'"בדוק עכשיו" button includes chevron_right icon'`, matcher `find.byIcon(Icons.chevron_right)`.

- [ ] **Step 2: Un-skip the `rtlChevrons` check and delete the known-issue constants**

In `app/test/a11y/ux_guidelines_test.dart` remove `uxChevrons` from every `skips:` list (10 screens: product-details-avoid, add-product-step-1/2/3, review-next-item, review-all-clear, settings-profile, nav-drawer-user, nav-drawer-admin, app-preferences). Where `uxChevrons` was the only entry (review-all-clear, settings-profile, app-preferences) delete the whole `skips: const [uxChevrons],` line. Leave every other skip exactly as is. Resulting lists:

| Screen | `skips:` after |
|---|---|
| product-details-avoid | `const [uxContrast, uxTextScale200]` |
| add-product-step-1-barcode | `const [uxContrast, uxTextScale200]` |
| add-product-step-2-photos | `const [uxTextScale200]` |
| add-product-step-3-contains | `const [uxTextScale200, uxNarrow320]` |
| review-next-item | `const [uxContrastLight, uxTextScale200]` |
| review-all-clear | *(line removed)* |
| settings-profile | *(line removed)* |
| nav-drawer-user | `const [uxContrast]` |
| nav-drawer-admin | `const [uxContrastLight]` |
| app-preferences | *(line removed)* |

In `app/test/a11y/ux_known_issues.dart` delete the `forwardChevrons` constant (with its 2-line doc comment) and the `const UxSkip uxChevrons = UxSkip(...)` declaration. Do not touch the other three constants or their skips.

In `app/test/helpers/ux_guidelines.dart`, update the doc comment above `_chevronViolations()` to:

```dart
/// RTL convention (`_design-decisions.md` DD-18: the glyph the user SEES
/// points left for forward, right for back — in Flutter, forward is
/// `Icons.chevron_right`, which auto-mirrors under RTL).
```

- [ ] **Step 3: Create the regression test `app/test/a11y/forward_chevrons_test.dart`**

```dart
import 'package:app/screens/saved_products_screen.dart';
import 'package:app/widgets/brand_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/ux_guidelines.dart';
import 'ux_fixtures.dart';

/// Issue #452: forward chevrons the UX suite does not render (the populated
/// Saved Products list and BrandCard) must still point left in RTL.
void main() {
  for (final theme in UxTheme.values) {
    testWidgets('[${theme.name}] saved-products rows: forward chevron points left',
        (tester) async {
      await UxFixtures.oneFavorite();
      final violations = await uxViolations(
        tester,
        UxScreen('saved-products-list', () => const SavedProductsScreen()),
        UxCheck.rtlChevrons,
        theme,
      );
      expect(find.byIcon(Icons.chevron_right), findsOneWidget);
      expect(violations, isEmpty);
    });

    testWidgets('[${theme.name}] BrandCard: forward chevron points left',
        (tester) async {
      final violations = await uxViolations(
        tester,
        UxScreen(
          'brand-card',
          () => Scaffold(
            body: BrandCard(name: 'תנובה', productCount: 3, onTap: () {}),
          ),
        ),
        UxCheck.rtlChevrons,
        theme,
      );
      expect(find.byIcon(Icons.chevron_right), findsOneWidget);
      expect(violations, isEmpty);
    });
  }
}
```

(The `findsOneWidget` assertion guards against a vacuous pass — e.g. the favorite failing to load and no row rendering.)

- [ ] **Step 4: Run the changed tests to verify they fail**

Run each from `app/`, one per call:
- `flutter test test/widgets/screens/settings_screen_test.dart --plain-name ST10`
- `flutter test test/widgets/screens/add_product_screen_test.dart --plain-name chevron_right`
- `flutter test test/widgets/screens/review_next_screen_test.dart --plain-name chevron_right`
- `flutter test test/a11y/forward_chevrons_test.dart`
- `flutter test test/a11y/ux_guidelines_test.dart --plain-name "forward chevrons point left"`

Expected: FAIL in all five — widget tests find 0 `chevron_right`; forward_chevrons and ux suite report `forward icon U+E15E renders pointing right` (and `findsOneWidget` misses). If any of these unexpectedly passes, stop and investigate before continuing.

- [ ] **Step 5: Swap the glyphs in `app/lib`**

Replace `Icons.chevron_left` with `Icons.chevron_right` at exactly these 11 sites (keep `const`, `size`, `color` untouched):

| File | Site |
|---|---|
| `lib/screens/product_details.dart` | `_buildAvoidBanner` trailing icon (~L312) |
| `lib/screens/add_product_screen.dart` | step-1 continue `icon:` (~L757), step-2 continue `icon:` (~L846), step-3 continue `icon:` (~L968) |
| `lib/screens/review_next_screen.dart` | "בדוק עכשיו" icon (~L409) |
| `lib/screens/review_all_clear_screen.dart` | "חזרה לבית" icon (~L208) |
| `lib/screens/settings_screen.dart` | menu-row trailing (~L654) |
| `lib/screens/drawer_user_screen.dart` | `trailing:` (~L191) |
| `lib/screens/admin_navigation_drawer.dart` | `trailing:` (~L187) |
| `lib/screens/app_preferences_screen.dart` | `trailing:` (~L237) |
| `lib/screens/saved_products_screen.dart` | row trailing (~L179) |
| `lib/widgets/brand_card.dart` | trailing (~L108) |

Also update the two comments that name the old glyph:
- `product_details.dart` doc comment on `_buildAvoidBanner`: `/// + decorative forward chevron (RTL trailing; \`Icons.chevron_right\`, which\n/// mirrors to point left in RTL — DD-18). Per product-details-avoid §4.`
- `add_product_screen.dart` (~L934): `// S3-9 — two-button footer: "חזרה" outlined + "המשך" primary w/ forward chevron (chevron_right, renders left in RTL)`

The `review_next_screen.dart` comment `// §7.3: canonical primary-button forward arrow in RTL.` stays as is.

Then confirm nothing remains (one call): `grep -rn "chevron_left" lib` from `app/` — Expected: no output.

- [ ] **Step 6: Run tests to verify they pass**

From `app/`, one per call:
- `flutter test test/widgets/screens/settings_screen_test.dart`
- `flutter test test/widgets/screens/add_product_screen_test.dart`
- `flutter test test/widgets/screens/review_next_screen_test.dart`
- `flutter test test/a11y/forward_chevrons_test.dart`
- `flutter test test/a11y/ux_guidelines_test.dart`
- `flutter test test/a11y/ux_guidelines_harness_test.dart`

Expected: all PASS. In `ux_guidelines_test.dart`, no test name containing `issues/452` remains (skipped count drops by 20 = 10 screens × 2 themes).

- [ ] **Step 7: Commit**

```bash
git add app/lib app/test
git commit -m "fix(a11y): forward chevrons point left in RTL (#452)" -m "Switch forward chevrons from Icons.chevron_left to Icons.chevron_right, which auto-mirrors to point left under RTL. Update ST10/S1-8/S3-9/RN8 assertions, drop the uxChevrons known-issue skips so the rtlChevrons check runs on every screen, and add a regression test for the populated Saved Products list and BrandCard." -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

(`git add` and `git commit` are separate tool calls. Run `git status --short` first and add only the files in this task's list — never `.claude/`.)

---

### Task 2: Record the decision in the design canon (DD-18) and tracker

**Files:**
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/_design-decisions.md` (DD-5 ~L77, new DD-18 after DD-17, recurring-artifacts paragraph ~L241-244)
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/_components-glossary.md` (~L236, ~L259, ~L284-285)
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/nav-drawer-user.md` (§7.4 ~L263)
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/settings-profile.md` (§4.3 ~L184-185)
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` (L15, L175, rows 6/13/15 + SavedProducts row, new note after §1 table)

**Interfaces:** Consumes Task 1's outcome (all forward chevrons are `Icons.chevron_right`). Produces nothing code-facing.

- [ ] **Step 1: Add DD-18 to `_design-decisions.md`** — insert after the DD-17 section, before the `---` that precedes "Cross-screen recurring artifacts":

```markdown
## DD-18 · RTL directional glyphs (Flutter icon mirroring)

- **Element:** every directional chevron/arrow glyph named in these specs
  (forward chevrons on continue/CTA buttons, menu and drawer rows, the avoid banner).
- **Conflict:** specs say "`chevron_left` (RTL forward)" — the glyph as drawn in
  the Stitch art (web Material Symbols, never mirrored). Flutter's
  `Icons.chevron_left`/`chevron_right`/`arrow_*` are `matchTextDirection: true`
  and **mirror under RTL**, so a literal `Icons.chevron_left` renders pointing
  right (= back in Hebrew). Found by the UX guideline suite (#438), issue #452.
- **CHOSEN:** spec glyph names describe what the user **sees**. In Flutter:
  - Forward (points left in RTL) → **`Icons.chevron_right`**.
  - Back (points right in RTL) → `Icons.arrow_back` / `arrow_back_ios`.
  - Never pin `textDirection: TextDirection.ltr` on an `Icon` to fake it.
  Applies to every spec mention of `chevron_left` as "RTL forward", including
  historical §7 delta tables, without re-editing each one. Enforced by the
  `rtlChevrons` check in `app/test/a11y/ux_guidelines_test.dart`.
- **Date:** 2026-12-08.
```

- [ ] **Step 2: Point the other DD text at DD-18**
  - DD-5 bullet `- Continue button: \`chevron_left\` trailing icon (RTL forward).` → `- Continue button: RTL-forward chevron trailing icon — renders pointing left; Flutter \`Icons.chevron_right\` (DD-18).`
  - Recurring-artifacts paragraph: `canonical \`chevron_left\` continue icon` → `canonical RTL-forward chevron continue icon (DD-18)`.

- [ ] **Step 3: Glossary, nav-drawer-user, settings-profile**
  - `_components-glossary.md` primary-button table: `` `chevron_left` (RTL trailing) `` → `` RTL-forward chevron (Flutter `Icons.chevron_right`, DD-18) ``.
  - Props comment: `// RTL trailing (left side) — e.g. chevron_left` → `// RTL trailing (left side) — e.g. Icons.chevron_right (DD-18)`.
  - wizard-chrome footer: `with \`chevron_left\`\n    trailing icon (RTL forward).` → `with the RTL-forward\n    chevron trailing icon (Flutter \`Icons.chevron_right\`, DD-18).`
  - `nav-drawer-user.md` §7.4: `` `Icon(Icons.chevron_left, size: 20, color: #9CA3AF)` `` → `` `Icon(Icons.chevron_right, size: 20, color: #9CA3AF)` (renders pointing left in RTL — DD-18) ``.
  - `settings-profile.md` §4.3: `` `chevron_left` icon 20 pt, `#9CA3AF` (RTL "forward"\n    chevron pointing left). `` → `` forward chevron icon 20 pt, `#9CA3AF` (RTL "forward"\n    chevron pointing left; Flutter `Icons.chevron_right` — DD-18). ``

- [ ] **Step 4: A6 — update `index.md`**
  - L15 and L175: `DD-1..DD-17` → `DD-1..DD-18`.
  - Row 6 V-Art cell: `continue button has \`chevron_left\`;` → `continue button has the RTL-forward chevron (\`Icons.chevron_right\`, renders left — DD-18, #452);`
  - Row 13 V-Art cell: `"בדוק עכשיו" with chevron_left + favourite icon button (RN8)` → `"בדוק עכשיו" with RTL-forward chevron (\`Icons.chevron_right\`, #452) + favourite icon button (RN8)`
  - Row 15 V-Spec cell: `ST10 chevron_left (RTL forward)` → `ST10 RTL-forward chevron (\`Icons.chevron_right\` since #452, DD-18)`
  - SavedProductsScreen row (§5): `a \`chevron_left\` only` → `a forward chevron only`
  - Insert after the §1 table (blank line, then before `## 2. Derived screens`):

```markdown
> **#452 (2026-12-08) — RTL forward chevrons.** Forward chevrons previously used
> `Icons.chevron_left`, which Flutter mirrors under RTL so it rendered pointing
> right (= back). Now `Icons.chevron_right` (renders pointing left) per DD-18 on:
> product-details-avoid (banner), add-product steps 1–3 (continue), review-next-item,
> review-all-clear, settings-profile, nav-drawer-user, nav-drawer-admin, plus the
> Tier-3 AppPreferences and SavedProducts rows. Code/V-Spec/V-Art status unchanged
> (the art always showed a left-pointing chevron); the `rtlChevrons` UX check now
> runs on all of them.
```

- [ ] **Step 5: Verify no stale Flutter-code mention remains** — one call: `grep -rn "Icons.chevron_left" docs/superpowers/specs/2026-05-19-stitch-screens` from repo root. Expected: no output. (Bare `chevron_left` in historical §7 tables / Stitch-art descriptions is intentional and covered by DD-18.)

- [ ] **Step 6: Commit**

```bash
git add docs/superpowers/specs/2026-05-19-stitch-screens
git commit -m "docs(spec): DD-18 RTL directional glyphs; forward chevron = Icons.chevron_right (#452)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

(Separate calls.)

---

### Task 3: Verify, drift check, PR, release claim

- [ ] **Step 1: Full verification** — from `app/`, one per call:
  - `flutter pub get` → exits 0
  - `flutter analyze lib test` → `No issues found!`
  - `flutter test` → `All tests passed!` (record the final `+N ~S` counts for the PR body)

  Any failure → fix within #452 scope (superpowers:systematic-debugging), re-run, amend nothing — add a new commit.

- [ ] **Step 2: A7 drift check** — one per call, from repo root:
  - `git fetch origin`
  - `git log origin/master..HEAD --oneline`

  Expected: exactly three commits — `docs(plan): issue #452 RTL chevrons`, `fix(a11y): forward chevrons point left in RTL (#452)`, `docs(spec): DD-18 …(#452)`. Any other commit (concurrent agents share the working copy) → do not push; comment on #452 describing the foreign commits, run `gh issue edit 452 --repo Maortz/allergy-detector --remove-label agent-in-progress`, and return `STOPPED foreign commits on branch`.

- [ ] **Step 3: A8 push** — `git push -u origin agent/issue-452-rtl-chevrons`

- [ ] **Step 4: A8 open PR** — write the body to a scratch file (outside the repo) then:
  `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-452-rtl-chevrons --title "fix(a11y): forward chevrons point left in RTL (#452)" --body-file <scratch-file>`

  Body content:

```markdown
Closes #452

## Summary
- `Icons.chevron_left` is `matchTextDirection: true`, so under RTL it rendered pointing **right** (= back). Per the maintainer decision, all 11 forward-chevron sites now use `Icons.chevron_right`, which mirrors to point **left**: product-details avoid banner, add-product steps 1–3 continue buttons, review-next "בדוק עכשיו", review-all-clear "חזרה לבית", settings rows, user + admin drawer rows, app-preferences rows, saved-products rows, `BrandCard`.
- Tests: ST10 / S1-8 / S3-9 / RN8 now assert `chevron_right`; every `uxChevrons` skip is removed from `test/a11y/ux_guidelines_test.dart` (and the constant deleted) so the `rtlChevrons` check runs on all screens in both themes; new `test/a11y/forward_chevrons_test.dart` covers the populated Saved Products list and `BrandCard`, which the suite does not render.
- Spec: new **DD-18** (spec glyph names describe what the user sees; forward = `Icons.chevron_right` in Flutter); DD-5, glossary, nav-drawer-user §7.4, settings-profile §4.3 and the `index.md` tracker updated.
- Back arrows (`arrow_back_ios`) and the home quick-scan `arrow_forward_ios` already render correctly and are untouched.

## Verification
- `flutter analyze lib test` — No issues found!
- `flutter test` — All tests passed! (<paste +N ~S>)

## Notes
- **Goldens (#451 / #436):** the open golden-infra PR #451 adds pilot goldens for home-dashboard, onboarding, product-details (safe/caution/avoid) and community-review. Only the **product-details avoid** goldens show an affected chevron (the banner): `product_details__avoid__{light,dark}__{phone,wide}.png` must be regenerated after whichever of the two PRs merges second. No goldens exist on `master` yet, so this PR regenerates none.
- **Sibling a11y fixes:** #453 / #454 / #455 edit the same `skips:` lists in `ux_guidelines_test.dart` and neighbouring constants in `ux_known_issues.dart`; expect trivial merge conflicts — keep the union of removals.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
```

- [ ] **Step 5: A9 issue comment + release claim** — one per call:
  - `gh issue comment 452 --repo Maortz/allergy-detector --body "Implemented in <PR URL>: forward chevrons switched to Icons.chevron_right (renders left in RTL), rtlChevrons UX check un-skipped on all screens, DD-18 added to the design canon. #451 avoid goldens will need regenerating."`
  - `gh issue edit 452 --repo Maortz/allergy-detector --remove-label agent-in-progress`

Do not merge the PR.
