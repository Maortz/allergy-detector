# Product Details Long Brand Name Overflow (#500) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A long brand name on Product Details stays on one ellipsized line, with the verified badge still visible, so the brand `Row` no longer overflows (E2E `SRC-12` and `SRC-13 (long name details)`).

**Architecture:** One layout fix in `ProductDetailsScreen`'s identity block: the brand `Text` goes inside a `Flexible` with `maxLines: 1` and `TextOverflow.ellipsis`, the same treatment `ProductCard` already uses for its brand. A widget test pins the fix at 412, 360 and 320 dp. The two E2E cases skipped for #500 are un-skipped and their status in `docs/testing/e2e-suites.md` flips to `run`.

**Tech Stack:** Flutter 3.47.7 / Dart, `flutter_test`, `integration_test` (edited, not run).

**Spec:** GitHub issue #500 (`gh issue view 500 --repo Maortz/allergy-detector`). Design: `<repo>/docs/superpowers/specs/2026-05-19-stitch-screens/product-details-safe.md` §2 "Product identity block" (the name, then one secondary sub-title line, Inter Regular, `#6B7280`). `product-details-avoid.md` uses the same identity block. Precedent: `<repo>/app/lib/widgets/product_card.dart` (brand in `Flexible` + `TextOverflow.ellipsis`).

## Global Constraints

- RTL-only app: test RTL only. Never add an LTR variant.
- Use theme tokens: `AppTypography`, `AppSpacing`, `context.colors` / `colorScheme`. No new hard-coded sizes or colours.
- The brand is **one** secondary line (spec §2). It truncates with an ellipsis and never wraps. The product **name** keeps wrapping, as it does today (`SRC-13 (long name details)` asserts that the name takes more than 2 lines).
- Do not change the brand's text style (`AppTypography.bodyMd`, `onSurfaceVariant`). A style change would alter the product-details goldens.
- Run Flutter from `<repo>/app` with `$HOME/development/flutter/bin/flutter`, written as `env -C <repo>/app $HOME/development/flutter/bin/flutter ...`.
- One shell command per tool call. No `&&`, `;` or pipes.
- Do NOT run `scripts/e2e/run.sh`, `just e2e*`, `just e2e-up`, `just e2e-seed` or `flutter drive`. They reset or need the shared local Supabase stack.
- Never merge, approve, force-push or push to `master`. Never write a bare `@name` in GitHub text.
- Commit footer: `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`. The PR body ends with `🤖 Generated with [Claude Code](https://claude.com/claude-code)`.
- Branch `agent/issue-500-brand-row-overflow` already exists and is checked out (created from an up-to-date `master`).

## Review Focus

1. **Verified badge pushed off-screen.** A trusted brand (`brandTrustScore >= 0.7`) with a long name: the badge must stay fully on-screen, on the brand's leading (left, RTL) side. The Task 1 test uses `brandTrustScore: 0.95` and checks the badge rect and its order.
2. **Narrow phones (320–360 dp).** The overflow grows as the width shrinks: 92 px at 412, 144 px at 360 and 184 px at 320 under the test font, measured with a throwaway probe. No other row on the screen overflows at these widths, so the brand row is the only cause. The Task 1 test covers all three widths.
3. **The fix must not truncate the product name.** `SRC-13 (long name details)` expects the long name to wrap. Task 1 has a name-wrap test at 412 dp.
4. **Short brands must render exactly as before.** A `Flexible` with loose fit sizes a short `Text` to its content, so the existing product-details goldens (brands `Natural Choice`, `Lindt`, `מאפיית השף`) should not change. Task 3 runs the product-details golden file to confirm this.
5. **No brand.** `brandNameHe == null` still renders no brand row. The existing `if` guard is unchanged, and the E2E `SRC-13` no-brand part already covers it. No new test is needed.

---

## File Structure

| File | Action | Responsibility |
|---|---|---|
| `<repo>/app/lib/screens/product_details.dart` (lines 191–208) | Modify | Brand row: `Flexible` + `maxLines: 1` + ellipsis. The gap becomes `AppSpacing.xs` (same 4 px). |
| `<repo>/app/test/widgets/screens/product_details_screen_test.dart` | Modify | New group `long brand name (#500)`. |
| `<repo>/app/integration_test/suite_b_test.dart` (lines 297–301, 360–364) | Modify | Un-skip `SRC-12` and `SRC-13 (long name details)`. |
| `<repo>/docs/testing/e2e-suites.md` (lines 192, 194) | Modify | `skipped → #500` becomes `run`. |
| `<repo>/docs/superpowers/plans/2026-12-18-issue-500-brand-row-overflow.md` | Create (this file) | The plan. |

No golden image and no `index.md` change is expected (see Task 3 and Task 4).

### Open-PR overlap (checked 2026-12-18)

- No open PR touches `product_details.dart`, `product_details_screen_test.dart`, the product-details golden test or its images, or `app/test/a11y/*`.
- **#535** (`agent/issue-495-barcode-severities`) edits `suite_b_test.dart` only around line 470 (`SCN-01 (status)`). Our hunks are at lines 297–301 and 360–364, so there is no textual overlap. #535 also edits `docs/testing/e2e-suites.md`: rows PRF-01/02 (≈ lines 160–161) and row SCN-01 (status) (line 199). Our rows 192 and 194 sit 4 unchanged lines away from line 199, so a clean 3-way merge is expected. If #535 merges first and the push or the PR shows a conflict, rebase onto `origin/master` (never force-push `master`; a `--force-with-lease` push of this agent branch only after a rebase is acceptable) and keep both sides' `run` values.
- **#537** also edits `e2e-suites.md` (Suite A rows only), so there is no overlap.
- `index.md` is edited by #534, #536, #537, #538 and #539. This plan does not touch it.
- No DD numbers change.

---

### Task 0: Commit the plan

**Files:**
- Create: `<repo>/docs/superpowers/plans/2026-12-18-issue-500-brand-row-overflow.md`

- [ ] **Step 1: Confirm the branch**

Run: `git -C <repo> branch --show-current`
Expected: `agent/issue-500-brand-row-overflow`

- [ ] **Step 2: Stage the plan**

Run: `git -C <repo> add docs/superpowers/plans/2026-12-18-issue-500-brand-row-overflow.md`

- [ ] **Step 3: Commit**

Run: `git -C <repo> commit -m "docs(plan): issue #500 product-details brand row overflow" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

---

### Task 1: The brand line ellipsizes instead of overflowing

**Files:**
- Modify: `<repo>/app/lib/screens/product_details.dart:191-208`
- Test: `<repo>/app/test/widgets/screens/product_details_screen_test.dart`

**Interfaces:**
- Consumes: `Product` (const constructor: `id`, `nameHe`, `brandNameHe`, `brandTrustScore`, `isKosher`), `UserProfile` (const: `selectedAllergenIds`, `hasCompletedOnboarding`). Use the file's existing `createWidgetUnderTest({Product? product, UserProfile? profile, ...})` helper.
- Produces: no new public API. Behaviour: the brand `Text` has `maxLines == 1` and `overflow == TextOverflow.ellipsis`, and the brand row never overflows.

- [ ] **Step 1: Write the failing tests**

In `product_details_screen_test.dart`, add this group directly after the test `'renders the no-image placeholder when imageUrl is null'` (inside the top-level `group('ProductDetailsScreen Widget Tests', ...)`):

```dart
    // #500: a long brand stays one ellipsized line (product-details-safe §2,
    // as ProductCard does); the long product name still wraps (SRC-13).
    group('long brand name (#500)', () {
      // The E2E fixtures E2eBrands.longName and E2eProducts.longHebrewName.
      const longBrand =
          'החברה המאוחדת לייצור ושיווק מוצרי מזון טבעיים ואורגניים בע״מ';
      const longName =
          'חטיף דגנים מלאים בציפוי קקאו עם חתיכות פירות יער מיובשים וצימוקים '
          'מתוקים במיוחד לארוחת עשר בבית הספר';
      const longProduct = Product(
        id: 'p-long',
        nameHe: longName,
        brandNameHe: longBrand,
        // Verified badge shown: the tightest brand row.
        brandTrustScore: 0.95,
        isKosher: true,
      );
      const noAllergens = UserProfile(
        selectedAllergenIds: {},
        hasCompletedOnboarding: true,
      );

      Future<void> pumpAt(WidgetTester tester, double width) async {
        tester.view.physicalSize = Size(width, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          createWidgetUnderTest(product: longProduct, profile: noAllergens),
        );
      }

      for (final width in const [412.0, 360.0, 320.0]) {
        testWidgets(
            'brand stays on one ellipsized line without overflow at '
            '${width.toInt()} dp', (tester) async {
          await pumpAt(tester, width);

          expect(tester.takeException(), isNull);

          final brand = find.text(longBrand);
          final brandText = tester.widget<Text>(brand);
          expect(brandText.maxLines, 1);
          expect(brandText.overflow, TextOverflow.ellipsis);

          final brandRect = tester.getRect(brand);
          expect(brandRect.left, greaterThanOrEqualTo(0));
          expect(brandRect.right, lessThanOrEqualTo(width));

          final badgeRect = tester.getRect(find.byIcon(Icons.verified));
          expect(badgeRect.left, greaterThanOrEqualTo(0));
          expect(badgeRect.right, lessThanOrEqualTo(width));
          // RTL: the badge sits on the brand's leading (left) side.
          expect(badgeRect.right, lessThanOrEqualTo(brandRect.left));
        });
      }

      testWidgets('the long product name wraps within the screen (SRC-13)',
          (tester) async {
        await pumpAt(tester, 412);

        expect(tester.takeException(), isNull);
        final name = find.text(longName);
        final style = tester.widget<Text>(name).style!;
        expect(tester.getSize(name).height, greaterThan(style.fontSize! * 2));
        expect(tester.getRect(name).left, greaterThanOrEqualTo(0));
        expect(tester.getRect(name).right, lessThanOrEqualTo(412));
      });
    });
```

No new imports are needed. `Product`, `UserProfile` and `material.dart` are already imported.

- [ ] **Step 2: Run the new tests and confirm they fail**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/widgets/screens/product_details_screen_test.dart --plain-name "long brand name (#500)"`
Expected: the three `brand stays on one ellipsized line ...` tests FAIL at `expect(tester.takeException(), isNull)`. The exception is `A RenderFlex overflowed by 92 pixels on the right.` (412), 144 (360) and 184 (320). `the long product name wraps within the screen (SRC-13)` PASSES, because the name already wraps on `master`. It is a guard, not a red test.

- [ ] **Step 3: Fix the brand row in `product_details.dart`**

Replace the `if (product.brandNameHe != null) Row(...)` block (lines 191–208) with:

```dart
                    // One secondary line (product-details-safe §2): a long
                    // brand ellipsizes like ProductCard and keeps the
                    // verified badge on-screen (#500).
                    if (product.brandNameHe != null)
                      Row(
                        textDirection: TextDirection.rtl,
                        children: [
                          Flexible(
                            child: Text(
                              product.brandNameHe!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTypography.bodyMd.copyWith(
                                color: colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                          if (product.brandTrustScore != null &&
                              product.brandTrustScore! >= 0.7) ...[
                            const SizedBox(width: AppSpacing.xs),
                            Icon(Icons.verified,
                                size: 16, color: colorScheme.primary),
                          ],
                        ],
                      ),
```

Use `Flexible`, not `Expanded`. `Flexible` uses a loose fit, so a short brand keeps its natural width and the badge stays right next to it, as before. `Expanded` would push the badge to the far left edge. `AppSpacing.xs` is 4, the same value as the old literal.

- [ ] **Step 4: Run the whole test file and confirm it passes**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/widgets/screens/product_details_screen_test.dart`
Expected: `All tests passed!` This includes the 4 new tests and the existing `displays brand name in Hebrew`.

- [ ] **Step 5: Analyze the changed files**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter analyze lib/screens/product_details.dart test/widgets/screens/product_details_screen_test.dart`
Expected: `No issues found!`

- [ ] **Step 6: Stage**

Run: `git -C <repo> add app/lib/screens/product_details.dart app/test/widgets/screens/product_details_screen_test.dart`

- [ ] **Step 7: Commit**

Run: `git -C <repo> commit -m "fix(product-details): ellipsize a long brand name instead of overflowing (#500)" -m "The brand Row put its Text in a plain Row child, so a long brand overflowed at 412 dp (SRC-12, SRC-13). The brand is now one Flexible, ellipsized line, as ProductCard renders it, and the verified badge stays visible." -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

---

### Task 2: Un-skip the #500 E2E cases

**Files:**
- Modify: `<repo>/app/integration_test/suite_b_test.dart:297-301,360-364`
- Modify: `<repo>/docs/testing/e2e-suites.md:192,194`

**Interfaces:**
- Consumes: the Task 1 behaviour (no brand-row overflow).
- Produces: none (tests and docs only).

- [ ] **Step 1: Un-skip `SRC-12`**

In `suite_b_test.dart`, delete the line `    // Skipped: spec divergence, see #500.` above the test `'SRC-12 with no allergens selected even the every-allergen product is '`. In that test's declaration, delete `skip: true, ` so the line reads `        (tester) async {`. Result:

```dart
    testWidgets(
        'SRC-12 with no allergens selected even the every-allergen product is '
        'Safe',
        (tester) async {
```

- [ ] **Step 2: Un-skip `SRC-13 (long name details)`**

In the same way, delete the line `    // Skipped: spec divergence, see #500.` above `'SRC-13 (long name details) the long name wraps on details without '`, and delete `skip: true, ` from its declaration. Leave the `SRC-13 (row placeholder)` skip (`see #499`) and every other skip unchanged.

- [ ] **Step 3: Update the case table**

In `docs/testing/e2e-suites.md`, in the Status column, replace `skipped → #500` with `run` in these two rows only:
- `| SRC-12 | \`noAllergens\` | Every-allergen details: Safe pill, eight blue chips | ... |`
- `| SRC-13 (long name details) | \`peanutMilkShowAll\` | Long name wraps on details without overflow | ... |`

- [ ] **Step 4: Confirm no live #500 skip pointer remains**

Run: `git -C <repo> grep -n "#500" -- app docs/testing`
Expected: only the comment and group name added in Task 1 (`app/lib/screens/product_details.dart` and `app/test/widgets/screens/product_details_screen_test.dart`). No `see #500`, no `skipped → #500`.

- [ ] **Step 5: Analyze the integration tests**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter analyze integration_test`
Expected: `No issues found!`

Do NOT run the suite: `scripts/e2e/run.sh` resets the shared local Supabase stack. The PR body says so (Task 6).

- [ ] **Step 6: Stage**

Run: `git -C <repo> add app/integration_test/suite_b_test.dart docs/testing/e2e-suites.md`

- [ ] **Step 7: Commit**

Run: `git -C <repo> commit -m "test(e2e): un-skip SRC-12 and SRC-13 (long name details) now that #500 is fixed" -m "Both failed only on the product-details brand-row overflow." -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

---

### Task 3: Full verification

Run each command as its own tool call and record each result for the PR body.

- [ ] **Step 1:** `env -C <repo>/app $HOME/development/flutter/bin/flutter pub get`. Expected: `Got dependencies!`
- [ ] **Step 2:** `env -C <repo>/app $HOME/development/flutter/bin/flutter analyze lib test integration_test`. Expected: `No issues found!`
- [ ] **Step 3:** `env -C <repo>/app $HOME/development/flutter/bin/flutter test --exclude-tags golden`. Expected: `All tests passed!` Record the `+N` count.
- [ ] **Step 4:** `env -C <repo>/app $HOME/development/flutter/bin/flutter test --tags golden test/goldens/product_details_golden_test.dart`. Expected: `All tests passed!` with no image regenerated (the golden fixtures have short brands, see Review Focus 4).
  - If a product-details golden fails, open the failure images under `<repo>/app/test/goldens/failures/`. If the diff is confined to the brand line, regenerate this file only, with `env -C <repo>/app $HOME/development/flutter/bin/flutter test --update-goldens --tags golden test/goldens/product_details_golden_test.dart`. Then rerun Step 4, stage and commit the changed `app/test/goldens/images/product_details__*.png` (`fix(goldens): refresh product-details baselines for the brand line (#500)` + footer), and name every regenerated image in the PR body. If the diff is anywhere else, stop and report `FAILED unexpected product-details golden diff`.
- [ ] **Step 5:** `env -C <repo>/app $HOME/development/flutter/bin/flutter test`. Expected: `All tests passed!` (full suite, goldens included; the host is Linux + Flutter 3.47.7).
- [ ] **Step 6:** `git -C <repo> status --short`. Expected: no tracked modifications. Untracked `.claude/jobs/` may appear; leave it alone.

---

### Task 4 (A6): Spec index

No change. Rows 4 and 5 of `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` (product-details safe/avoid) are already ✓ in every column. This is a robustness fix inside an already-aligned identity block, and `index.md` is a conflict hotspot (open PRs #534, #536, #537, #538, #539). Do not edit it.

---

### Task 5 (A7): Drift check

- [ ] **Step 1:** `git -C <repo> fetch origin`
- [ ] **Step 2:** `git -C <repo> log origin/master..HEAD --oneline`. Expected: only this plan's commits (the Task 0 plan commit, the Task 1 fix, the Task 2 un-skip, and the optional Task 3 golden commit). If any other commit appears, stop and report `STOPPED foreign commits on branch`, after releasing the claim (Task 7 Step 2).

---

### Task 6 (A8): Push and open the PR

- [ ] **Step 1:** `git -C <repo> push -u origin agent/issue-500-brand-row-overflow`
- [ ] **Step 2: Write the PR body** to a file in your session scratchpad directory (not in the repo), filling in the recorded results:

```markdown
Closes #500

## Change
- `app/lib/screens/product_details.dart`: the brand line is one `Flexible`, ellipsized `Text` (`maxLines: 1`), like `ProductCard`'s brand. A long brand no longer overflows the brand `Row`, and the verified badge stays visible on its leading side. Short brands render as before. The product name still wraps.
- `app/test/widgets/screens/product_details_screen_test.dart`: new group `long brand name (#500)`. It uses the E2E long-brand and long-name fixtures, with the verified badge shown, at 412, 360 and 320 dp. It checks for no overflow exception, a single ellipsized line, the brand and badge on-screen in RTL order, and the long name wrapping. Before the fix it failed with `A RenderFlex overflowed by 92/144/184 pixels`.
- `app/integration_test/suite_b_test.dart`: un-skipped `SRC-12` and `SRC-13 (long name details)`. `docs/testing/e2e-suites.md`: both rows are now `run`.

## Verification
- `flutter analyze lib test integration_test`: <result>
- `flutter test --exclude-tags golden`: <result, +N>
- `flutter test --tags golden test/goldens/product_details_golden_test.dart`: <result; "no golden images changed" or the list of regenerated images>
- `flutter test` (full): <result>

## E2E note
`SRC-12` and `SRC-13 (long name details)` were un-skipped but not run locally: the E2E runner (`scripts/e2e/run.sh`) resets and reseeds the shared local Supabase stack. The widget test above covers the same layout at the E2E width (412 dp) and narrower. The nightly E2E job runs them after merge.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
```

- [ ] **Step 3:** `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-500-brand-row-overflow --title "[fix] Product details: a long brand name ellipsizes instead of overflowing (#500)" --body-file <scratchpad>/pr-500-body.md`. Expected: the PR URL is printed. Record the PR number.

---

### Task 7 (A9): Hand-off

- [ ] **Step 1:** `gh issue comment 500 --repo Maortz/allergy-detector --body "Fix in PR #<pr-number>: the product-details brand line is now one ellipsized line (like ProductCard), covered by a widget test at 412/360/320 dp. SRC-12 and SRC-13 (long name details) are un-skipped (not run locally, because the E2E runner resets the shared stack)."`
- [ ] **Step 2:** `gh issue edit 500 --repo Maortz/allergy-detector --remove-label agent-in-progress`
- [ ] **Step 3:** `git -C <repo> checkout master`

On any STOPPED or FAILED exit before this task, still run Step 2 to release the claim.
