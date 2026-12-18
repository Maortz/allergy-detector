# Issue #499: Active-search row context text, DD-3 Avoid label and fastfood placeholder. Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Active-search result rows (`ProductCard`) show the contextual verdict text below the status pill (`בטוח לצריכה` / `מכיל <allergen>` / `חשש ל<allergen>`). The Avoid pill reads `להימנע` (DD-3), and a row with no image shows an `Icons.fastfood` placeholder. E2E SRC-01 (row copy) and SRC-13 (row placeholder) are un-skipped.

**Architecture:** The verdict and the allergen that decided it are computed in a pure model, `ProductVerdict`, which `UserProfile.verdictFor(Product)` returns. `UserProfile.statusFor` delegates to it, so filtering and row copy cannot drift apart. `ProductCard` only renders: it reads `verdict.contextualText` and maps the status to theme tokens. `ProductCard` is used only by `search_screen.dart`, so no other screen changes.

**Tech Stack:** Flutter 3.47.7 / Dart, `flutter_test`, golden tests (tag `golden`), `integration_test` (analyze only).

**Spec:**
- `docs/superpowers/specs/2026-05-19-stitch-screens/active-search-results.md` §3 (status-pill rows), §4.4, §6.4, §7.1, §7.5
- `docs/superpowers/specs/2026-05-19-stitch-screens/_components-glossary.md#product-row` Variant B
- `docs/superpowers/specs/2026-05-19-stitch-screens/_design-decisions.md` DD-3
- Issue: `gh issue view 499 --repo Maortz/allergy-detector`

## Starting state (already done by the planner)

- The worktree `<repo>/.claude/worktrees/issue-499` exists on branch `agent/issue-499-row-context-text`, created from `origin/master` at `c50cef8`.
- This plan file is uncommitted in the worktree. Task 5 commits it.
- Run every command from the worktree. Never switch branches in `<repo>` itself.
- Execution starts at **Task 0**.

## Global Constraints

- Run exactly ONE shell command per Bash call: no `&&`, no `;`. Use `git -C <path>` and `env -C <path>` instead of `cd`.
- Flutter binary: `$HOME/development/flutter/bin/flutter`. Run it from the worktree's `app/` dir, e.g. `env -C <repo>/.claude/worktrees/issue-499/app $HOME/development/flutter/bin/flutter analyze lib test integration_test`.
- Copy is fixed by the spec. Use it verbatim:
  - Safe context text: `בטוח לצריכה`
  - Avoid context text: `מכיל ` + allergen name, e.g. `מכיל בוטנים` (one space)
  - Caution context text: `חשש ל` + allergen name, e.g. `חשש לחלב` (no space)
  - Pill labels (DD-3): `בטוח` / `זהירות` / `להימנע`
- The allergen named in the text is the **first matched selected allergen** (§6.4), in the product's own list order. For Avoid it comes from `containsAllergens`; for Caution, from `mayContainAllergens`.
- The context text is a **separate `Text` widget** below the pill, in the row's text column. It is NOT part of the pill (DD-3, glossary Variant B).
- No-image placeholder (§7.5, glossary): `Icons.fastfood`, size 24, color `context.colors.iconMuted` (`#9CA3AF`). It sits on a `Theme.of(context).colorScheme.surfaceContainerHigh` fill (`#E7E8E9` light). This is the M3 surface role closest to the spec's `#E5E7EB`. `borderSubtle` is not used because it is a border token, and `ProductThumbnail` and the product-details placeholder use the same `surfaceContainerHigh` role. Use the same placeholder for a null `imageUrl` and in `Image.network`'s `errorBuilder`.
- No hard-coded colors or font sizes in new code. Use `AppColors`/`context.colors`, `AppTypography` and `AppSpacing`. Mark constructors `const` where possible.
- The app is RTL-only. Add no LTR test variants.
- Do NOT run the E2E runner (`scripts/e2e/run.sh`, `just e2e*`). Do NOT touch the local Supabase stack, not even with read queries. Verify `integration_test/` changes with `flutter analyze` only.
- Do NOT edit files owned by open PRs: `app/lib/screens/product_details.dart`, `docs/testing/e2e-suites.md` (#540), `app/lib/widgets/status_badge.dart`, and the scan-history/my-reviews/contribution-history files and goldens (#547). `app/integration_test/suite_b_test.dart` is the exception: Task 3 edits it, see the conflict note there.
- Out of scope (leave as is): `StatusBadge`'s `הימנע` (scan history and home, owned by #547's goldens), the 24 pt leading status icon, the 56 pt thumbnail size (AS7 remainder), AS6 debounce, and the AS8 separator.
- Commit trailer, exactly: `Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>`
- Never write a bare `@name` in GitHub text. Never merge, approve, force-push or push to master.

## Review Focus

1. **Several selected allergens match.** The text names the first selected allergen in the product's list order, not the first in the catalog or the profile set. Covered by Task 1 `first matched selected allergen in product order`.
2. **Unknown severity string** (e.g. `trace`). It resolves fail-safe to contains, so the row is Avoid with `מכיל <name>`. Covered by Task 1 `unknown severity is treated as contains`.
3. **Allergen with a missing catalog join** (`ProductAllergen.unknownNameHe` = `לא ידוע`). It still counts, giving `מכיל לא ידוע`. Covered by Task 1 `missing allergen name still names the fallback`.
4. **`imageUrl` set but the image fails to load.** The row must show the same fastfood placeholder, not the old basket. Widget tests cannot load network images without `runAsync`, so the reviewer checks that `errorBuilder` returns `const _ThumbnailPlaceholder()`. The null-URL path is covered by Task 2 `image-less row shows the fastfood placeholder`.
5. **Dark mode and contrast of the new line.** The text uses `safeText`/`cautionText`/`avoidText` (AA per DD-19) and must resolve to the dark tokens. Covered by Task 2 `contextual text uses the dark caution token`. 320 dp and 2.0× text-scale overflow are covered by the existing `active-search-results` entry in `test/a11y/ux_guidelines_test.dart`, which runs in Task 4.

---

## File Structure

| File | Action | Responsibility |
|---|---|---|
| `app/lib/models/product_verdict.dart` | Create | Pure value: status + matched allergen name + `contextualText` copy |
| `app/lib/models/user_profile.dart` | Modify (`statusFor`, ~L118-133) | `verdictFor(Product)` computes the verdict; `statusFor` delegates |
| `app/test/unit/models/product_verdict_test.dart` | Create | Unit tests for verdict computation and copy |
| `app/lib/widgets/product_card.dart` | Modify | DD-3 Avoid label, context text line, fastfood placeholder |
| `app/test/widgets/widgets/product_card_test.dart` | Modify | New widget tests; `הימנע` → `להימנע` |
| `app/test/search_test.dart` | Modify (L39) | `הימנע` → `להימנע` |
| `app/test/integration/user_flows_test.dart` | Modify (L394) | `הימנע` → `להימנע` |
| `app/integration_test/support/pages/search_page.dart` | Modify | Drop the legacy `הימנע` label; assert the Avoid label too |
| `app/integration_test/suite_b_test.dart` | Modify (L81-86, L377-382) | Un-skip SRC-01 (row copy) and SRC-13 (row placeholder) |
| `app/test/goldens/images/active_search__populated__{light,dark}__{phone,wide}.png` | Regenerate | The 4 expected golden changes |
| `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` | Modify (row 3 only) | Tracker update |

---

### Task 0: Baseline

- [ ] **Step 1:** `env -C <repo>/.claude/worktrees/issue-499/app $HOME/development/flutter/bin/flutter pub get`. Expected: `Got dependencies!` (or `Resolving dependencies...` with exit 0).
- [ ] **Step 2:** `env -C <repo>/.claude/worktrees/issue-499/app $HOME/development/flutter/bin/flutter --version`. Expected: `Flutter 3.47.7`. If it differs, STOP: golden baselines need 3.47.7 on Linux. Release the claim (A9 Step 2) and report `FAILED flutter version`.

---

### Task 1: `ProductVerdict` model + `UserProfile.verdictFor`

**Files:**
- Create: `app/lib/models/product_verdict.dart`
- Modify: `app/lib/models/user_profile.dart` (the `statusFor` method, ~L118-133)
- Test: `app/test/unit/models/product_verdict_test.dart`

**Interfaces:**
- Produces:
  - `final class ProductVerdict` in `package:app/models/product_verdict.dart`:
    - `const ProductVerdict.safe()`: `status == AllergenStatus.safe`, `matchedAllergenNameHe == null`
    - `const ProductVerdict.caution(String this.matchedAllergenNameHe)`: `status == AllergenStatus.caution`
    - `const ProductVerdict.avoid(String this.matchedAllergenNameHe)`: `status == AllergenStatus.avoid`
    - `final AllergenStatus status;` and `final String? matchedAllergenNameHe;`
    - `String get contextualText`
    - `static const String safeContextText = 'בטוח לצריכה';`, `static const String avoidContextPrefix = 'מכיל ';`, `static const String cautionContextPrefix = 'חשש ל';`
  - `ProductVerdict UserProfile.verdictFor(Product product)`
  - `AllergenStatus UserProfile.statusFor(Product product)`: unchanged signature, now `=> verdictFor(product).status`

- [ ] **Step 1: Write the failing tests** in `app/test/unit/models/product_verdict_test.dart`:

```dart
import 'package:app/models/allergen.dart';
import 'package:app/models/product.dart';
import 'package:app/models/product_verdict.dart';
import 'package:app/models/user_profile.dart';
import 'package:flutter_test/flutter_test.dart';

ProductAllergen _a(String id, String name, String severity) =>
    ProductAllergen(allergenId: id, allergenNameHe: name, severity: severity);

void main() {
  // active-search-results §6.4, glossary #product-row Variant B, DD-3.
  group('UserProfile.verdictFor', () {
    const profile = UserProfile(selectedAllergenIds: {'peanut', 'milk'});

    test('safe when no selected allergen matches', () {
      final p = Product(id: 'p', nameHe: 'חלווה', allergens: [
        _a('sesame', 'שומשום', 'contains'),
      ]);
      final v = profile.verdictFor(p);
      expect(v.status, AllergenStatus.safe);
      expect(v.matchedAllergenNameHe, isNull);
      expect(v.contextualText, 'בטוח לצריכה');
    });

    test('avoid names the contained allergen', () {
      final p = Product(id: 'p', nameHe: 'x', allergens: [
        _a('peanut', 'בוטנים', 'contains'),
      ]);
      final v = profile.verdictFor(p);
      expect(v.status, AllergenStatus.avoid);
      expect(v.contextualText, 'מכיל בוטנים');
    });

    test('caution names the may-contain allergen', () {
      final p = Product(id: 'p', nameHe: 'x', allergens: [
        _a('milk', 'חלב', 'may_contain'),
      ]);
      final v = profile.verdictFor(p);
      expect(v.status, AllergenStatus.caution);
      expect(v.contextualText, 'חשש לחלב');
    });

    test('contains wins over may-contain and names the contained allergen', () {
      final p = Product(id: 'p', nameHe: 'x', allergens: [
        _a('milk', 'חלב', 'may_contain'),
        _a('peanut', 'בוטנים', 'contains'),
      ]);
      expect(profile.verdictFor(p).contextualText, 'מכיל בוטנים');
    });

    test('first matched selected allergen in product order', () {
      final p = Product(id: 'p', nameHe: 'x', allergens: [
        _a('sesame', 'שומשום', 'contains'),
        _a('milk', 'חלב', 'contains'),
        _a('peanut', 'בוטנים', 'contains'),
      ]);
      expect(profile.verdictFor(p).contextualText, 'מכיל חלב');
    });

    test('unknown severity is treated as contains', () {
      final p = Product(id: 'p', nameHe: 'x', allergens: [
        _a('peanut', 'בוטנים', 'trace'),
      ]);
      expect(profile.verdictFor(p).status, AllergenStatus.avoid);
      expect(profile.verdictFor(p).contextualText, 'מכיל בוטנים');
    });

    test('missing allergen name still names the fallback', () {
      final p = Product(id: 'p', nameHe: 'x', allergens: [
        _a('peanut', ProductAllergen.unknownNameHe, 'contains'),
      ]);
      expect(profile.verdictFor(p).contextualText, 'מכיל לא ידוע');
    });

    test('statusFor agrees with verdictFor', () {
      for (final allergens in [
        <ProductAllergen>[],
        [_a('peanut', 'בוטנים', 'contains')],
        [_a('milk', 'חלב', 'may_contain')],
        [_a('sesame', 'שומשום', 'contains')],
      ]) {
        final p = Product(id: 'p', nameHe: 'x', allergens: allergens);
        expect(profile.statusFor(p), profile.verdictFor(p).status);
      }
    });
  });

  group('ProductVerdict constructors', () {
    test('const safe carries no allergen', () {
      const v = ProductVerdict.safe();
      expect(v.status, AllergenStatus.safe);
      expect(v.matchedAllergenNameHe, isNull);
    });
  });
}
```

- [ ] **Step 2: Run the tests and check they fail.** `env -C <repo>/.claude/worktrees/issue-499/app $HOME/development/flutter/bin/flutter test test/unit/models/product_verdict_test.dart`. Expected: compile error, `product_verdict.dart` not found / `verdictFor` not defined.

- [ ] **Step 3: Create `app/lib/models/product_verdict.dart`.** It imports only `allergen.dart`. Add a doc comment citing active-search-results §6.4 and DD-3: the context text is a separate element, never the pill label. Use the three constructors and three copy constants from Interfaces. `contextualText` is exactly:

```dart
  String get contextualText => switch (status) {
        AllergenStatus.safe => safeContextText,
        AllergenStatus.avoid => '$avoidContextPrefix$matchedAllergenNameHe',
        AllergenStatus.caution => '$cautionContextPrefix$matchedAllergenNameHe',
      };
```

- [ ] **Step 4: Modify `app/lib/models/user_profile.dart`.** Add `import 'product_verdict.dart';`. Add `ProductVerdict verdictFor(Product product)` with the same loop order as today's `statusFor`: `containsAllergens` first, then `mayContainAllergens`, then `const ProductVerdict.safe()`. Return `ProductVerdict.avoid(a.allergenNameHe)` or `ProductVerdict.caution(a.allergenNameHe)` for the first selected match. Replace the body of `statusFor` with `=> verdictFor(product).status`. Keep its doc comment, and add that `verdictFor` also names the deciding allergen.

- [ ] **Step 5: Run the tests and check they pass.** `env -C <repo>/.claude/worktrees/issue-499/app $HOME/development/flutter/bin/flutter test test/unit/models/product_verdict_test.dart test/unit/models/user_profile_test.dart`. Expected: `All tests passed!`

- [ ] **Step 6: Stage.** `git -C <repo>/.claude/worktrees/issue-499 add app/lib/models/product_verdict.dart app/lib/models/user_profile.dart app/test/unit/models/product_verdict_test.dart`

- [ ] **Step 7: Commit.** `git -C <repo>/.claude/worktrees/issue-499 commit -m "feat(models): ProductVerdict names the allergen that decides a product's status (#499)" -m "UserProfile.verdictFor returns the status plus the first matched selected allergen, and the active-search contextual text (בטוח לצריכה / מכיל <allergen> / חשש ל<allergen>, active-search-results §6.4). statusFor delegates to it." -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"`

---

### Task 2: `ProductCard`: DD-3 label, context text, fastfood placeholder

**Files:**
- Modify: `app/lib/widgets/product_card.dart`
- Test: `app/test/widgets/widgets/product_card_test.dart`, `app/test/search_test.dart:39`, `app/test/integration/user_flows_test.dart:394`

**Interfaces:**
- Consumes: `UserProfile.verdictFor(Product) → ProductVerdict` and `ProductVerdict.contextualText` from Task 1.
- Produces (must stay public: `integration_test/support/pages/search_page.dart` reads `ProductCard.status` and `ProductCard.product`):
  - `ProductVerdict get verdict => userProfile.verdictFor(product);`
  - `AllergenStatus get status => verdict.status;` (replaces the direct `statusFor` call)
  - `String get statusLabel`: Avoid now returns `'להימנע'`. Safe and caution are unchanged.

- [ ] **Step 1: Update the stale assertions** (they must now fail against the old label):
  - `app/test/widgets/widgets/product_card_test.dart`: in the test at L86, rename the title to `'shows DD-3 "להימנע" status when product contains user allergen'`. Change `find.text('הימנע')` to `find.text('להימנע')` and add `expect(find.text('הימנע'), findsNothing);`. In the dark test at L264, change `'הימנע'` to `'להימנע'`.
  - `app/test/search_test.dart` L39: `'הימנע'` → `'להימנע'`.
  - `app/test/integration/user_flows_test.dart` L394: `'הימנע'` → `'להימנע'`.

- [ ] **Step 2: Add the new widget tests** to the `group('ProductCard', …)` in `product_card_test.dart`. They reuse that group's `safeProduct` / `avoidProduct` / `cautionProduct` (allergen id `'1'` = `גלוטן`). Add `Widget card(Product p, Set<String> ids) => MaterialApp(home: Scaffold(body: ProductCard(product: p, userProfile: UserProfile(selectedAllergenIds: ids))));` as a local helper at the top of the group.

```dart
    testWidgets('avoid row shows the contextual text below the pill',
        (tester) async {
      await tester.pumpWidget(card(avoidProduct, {'1'}));
      final text = find.text('מכיל גלוטן');
      expect(text, findsOneWidget);
      expect(tester.widget<Text>(text).style!.color,
          AppColorsExt.light().avoidText);
      expect(tester.getTopLeft(text).dy,
          greaterThan(tester.getBottomLeft(find.text('להימנע')).dy));
    });

    testWidgets('caution row shows the contextual text', (tester) async {
      await tester.pumpWidget(card(cautionProduct, {'1'}));
      final text = find.text('חשש לגלוטן');
      expect(text, findsOneWidget);
      expect(tester.widget<Text>(text).style!.color,
          AppColorsExt.light().cautionText);
    });

    testWidgets('safe row shows the contextual text', (tester) async {
      await tester.pumpWidget(card(safeProduct, {'1'}));
      final text = find.text('בטוח לצריכה');
      expect(text, findsOneWidget);
      expect(tester.widget<Text>(text).style!.color,
          AppColorsExt.light().safeText);
      expect(find.text('בטוח'), findsOneWidget); // pill unchanged (DD-3)
    });

    testWidgets('image-less row shows the fastfood placeholder',
        (tester) async {
      await tester.pumpWidget(card(avoidProduct, {}));
      expect(find.byIcon(Icons.fastfood), findsOneWidget);
      expect(find.byIcon(Icons.shopping_basket), findsNothing);
      final icon = tester.widget<Icon>(find.byIcon(Icons.fastfood));
      expect(icon.size, 24);
      expect(icon.color, AppColorsExt.light().iconMuted);
      final fill = tester.widget<ColoredBox>(find
          .ancestor(
              of: find.byIcon(Icons.fastfood),
              matching: find.byType(ColoredBox))
          .first);
      final ctx = tester.element(find.byType(ProductCard));
      expect(fill.color, Theme.of(ctx).colorScheme.surfaceContainerHigh);
    });
```

Add this to `group('ProductCard dark mode', …)`, using its `buildDark` helper:

```dart
    testWidgets('contextual text uses the dark caution token', (tester) async {
      await tester.pumpWidget(buildDark(
        cautionProduct,
        const UserProfile(selectedAllergenIds: {'1'}),
      ));
      expect(tester.widget<Text>(find.text('חשש לגלוטן')).style!.color,
          AppColorsExt.dark().cautionText);
    });
```

- [ ] **Step 3: Run the tests and check they fail.** `env -C <repo>/.claude/worktrees/issue-499/app $HOME/development/flutter/bin/flutter test test/widgets/widgets/product_card_test.dart test/search_test.dart test/integration/user_flows_test.dart`. Expected: FAIL. The `להימנע`, context-text and fastfood tests fail; the others pass.

- [ ] **Step 4: Implement in `app/lib/widgets/product_card.dart`:**
  1. Import `../models/product_verdict.dart`, `../theme/app_spacing.dart` and `../theme/app_typography.dart`. Add the `verdict` getter and redefine `status` as in Interfaces.
  2. `statusLabel`: Avoid → `'להימנע'`.
  3. In the text column (the inner `Column` after `_buildBrandRow(context)`), add `const SizedBox(height: AppSpacing.xs)` and then `_buildContextualText(context)`. It returns `Text(verdict.contextualText, style: AppTypography.labelSm.copyWith(color: _contextualTextColor(context)))`, with no `maxLines`, so long allergen names wrap.
  4. Add `Color _contextualTextColor(BuildContext context)`: safe → `context.colors.safeText`, caution → `context.colors.cautionText`, avoid → `context.colors.avoidText`. Leave the pill's `statusColor` (`avoid`/`cautionText`/`safeText`) unchanged, because E2E `expectRowStatus` asserts it.
  5. In `_buildImage`, replace both `Icon(Icons.shopping_basket, …)` uses with `const _ThumbnailPlaceholder()`: once for the null URL and once in `errorBuilder: (_, _, _) => const _ThumbnailPlaceholder()`. Keep the 65×65 container, radius 10 and `Clip.antiAlias`. Resizing is out of scope.
  6. Add a private widget at the end of the file:

```dart
/// No-image thumbnail (active-search-results §7.5, glossary #product-row):
/// fastfood on the closest M3 surface role to the spec's #E5E7EB.
class _ThumbnailPlaceholder extends StatelessWidget {
  const _ThumbnailPlaceholder();

  @override
  Widget build(BuildContext context) => ColoredBox(
        color: Theme.of(context).colorScheme.surfaceContainerHigh,
        child: Center(
          child: Icon(Icons.fastfood, size: 24, color: context.colors.iconMuted),
        ),
      );
}
```

  Note: `ColoredBox` has no size of its own. It fills the parent `Container`'s fixed 65×65 box, which already gives it tight constraints.

- [ ] **Step 5: Run the tests and check they pass.** `env -C <repo>/.claude/worktrees/issue-499/app $HOME/development/flutter/bin/flutter test test/widgets/widgets/product_card_test.dart test/search_test.dart test/integration/user_flows_test.dart test/search_screen_test.dart`. Expected: `All tests passed!`

- [ ] **Step 6: Stage.** `git -C <repo>/.claude/worktrees/issue-499 add app/lib/widgets/product_card.dart app/test/widgets/widgets/product_card_test.dart app/test/search_test.dart app/test/integration/user_flows_test.dart`

- [ ] **Step 7: Commit.** `git -C <repo>/.claude/worktrees/issue-499 commit -m "fix(search): result rows show contextual text, DD-3 Avoid label and fastfood placeholder (#499)" -m "ProductCard renders ProductVerdict.contextualText as a separate line below the status pill (glossary #product-row Variant B), labels Avoid להימנע (DD-3), and shows Icons.fastfood on surfaceContainerHigh for a missing or failed image (active-search-results §7.5)." -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"`

---

### Task 3: Un-skip E2E SRC-01 (row copy) and SRC-13 (row placeholder) (analyze only)

**Files:**
- Modify: `app/integration_test/suite_b_test.dart` (~L81-86 and ~L377-382)
- Modify: `app/integration_test/support/pages/search_page.dart` (L46-48, L194-204)

**Interfaces:**
- Consumes: `ProductCard.status` and the `להימנע` label from Task 2.

**Conflict note (#540):** #540 un-skips SRC-12 (~L297-301) and SRC-13 (long name details) (~L360-364) in the same file. Our hunks (~L81-86 and ~L377-382) do not overlap them: the nearest are 13 lines apart, so git should merge cleanly. Edit only the lines below. Do not touch the #500 lines, and do not edit `docs/testing/e2e-suites.md`: its SRC-13 (row placeholder) row (L195) is adjacent to #540's hunk.

- [ ] **Step 1: `suite_b_test.dart`, SRC-01 (row copy).** Delete the line `    // Skipped: spec divergence, see #499.` (keep the `// active-search-results §4.4/§6.4, …` comment above it). Delete the line `        skip: true, (tester) async {` and replace it with `        (tester) async {`.
- [ ] **Step 2: `suite_b_test.dart`, SRC-13 (row placeholder).** Do the same: delete `    // Skipped: spec divergence, see #499.` (keep `// Glossary #product-row: the no-image thumbnail is Icons.fastfood.`) and change `        skip: true, (tester) async {` to `        (tester) async {`.
- [ ] **Step 3: `search_page.dart`.**
  - Replace `_anyPillLabel` and its doc comment with `/// DD-3's fixed labels, so a row's badge text is found whichever status it shows.` and `static const _anyPillLabel = {'בטוח', 'זהירות', 'להימנע'};`.
  - In `expectRowStatus`, drop the `if (s != AllergenStatus.avoid)` guard so the label is asserted for every status. Its doc comment becomes: `/// [p]'s row shows status [s]: the badge colour is [s]'s token and the label is DD-3's.`
- [ ] **Step 4: Check that no #499 skip markers remain.** `git -C <repo>/.claude/worktrees/issue-499 grep -n -e "see #499" -- app/integration_test`. Expected: no output (exit 1).
- [ ] **Step 5: Analyze.** `env -C <repo>/.claude/worktrees/issue-499/app $HOME/development/flutter/bin/flutter analyze lib test integration_test`. Expected: `No issues found!`
- [ ] **Step 6: Run the e2e-fixture host tests** (pure host tests, no backend). `env -C <repo>/.claude/worktrees/issue-499/app $HOME/development/flutter/bin/flutter test test/e2e_fixtures`. Expected: `All tests passed!`
- [ ] **Step 7: Stage.** `git -C <repo>/.claude/worktrees/issue-499 add app/integration_test/suite_b_test.dart app/integration_test/support/pages/search_page.dart`
- [ ] **Step 8: Commit.** `git -C <repo>/.claude/worktrees/issue-499 commit -m "test(e2e): un-skip SRC-01 (row copy) and SRC-13 (row placeholder) (#499)" -m "SearchPage drops the legacy הימנע label and asserts the DD-3 label for every status. Verified with flutter analyze only; the E2E runner was not run." -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"`

---

### Task 4: Full verification + golden regeneration

**Expected golden changes (exactly these 4, all from `test/goldens/active_search_golden_test.dart` case `populated`):**
- `app/test/goldens/images/active_search__populated__light__phone.png`
- `app/test/goldens/images/active_search__populated__dark__phone.png`
- `app/test/goldens/images/active_search__populated__light__wide.png`
- `app/test/goldens/images/active_search__populated__dark__wide.png`

The `loading` / `no_results` / `error` cases render no `ProductCard` and must stay byte-identical. No other screen uses `ProductCard`.

- [ ] **Step 1: Analyze.** `env -C <repo>/.claude/worktrees/issue-499/app $HOME/development/flutter/bin/flutter analyze lib test integration_test`. Expected: `No issues found!`
- [ ] **Step 2: Run the full non-golden suite** (it includes the `ux_guidelines_test` 320 dp / text-scale / contrast checks for `active-search-results`). `env -C <repo>/.claude/worktrees/issue-499/app $HOME/development/flutter/bin/flutter test --exclude-tags golden`. Expected: `All tests passed!` If a UX check fails on the new line, fix `product_card.dart`. Do NOT add a skip to `ux_known_issues.dart`.
- [ ] **Step 3: Confirm the goldens fail before regeneration.** `env -C <repo>/.claude/worktrees/issue-499/app $HOME/development/flutter/bin/flutter test --tags golden test/goldens/active_search_golden_test.dart`. Expected: FAIL on the 4 `populated` variants only.
- [ ] **Step 4: Regenerate.** `env -C <repo>/.claude/worktrees/issue-499/app $HOME/development/flutter/bin/flutter test --update-goldens --tags golden test/goldens/active_search_golden_test.dart`
- [ ] **Step 5: Check the changed image set.** `git -C <repo>/.claude/worktrees/issue-499 status --porcelain -- app/test/goldens`. Expected: exactly the 4 files listed above as ` M`. Restore any other changed image with `git -C <repo>/.claude/worktrees/issue-499 checkout -- <path>` (one per call), then investigate why it changed before continuing.
- [ ] **Step 6: Inspect the images.** Open `app/test/goldens/images/active_search__populated__light__phone.png` with the Read tool. Confirm: the avoid row shows pill `להימנע` and, below the brand line, `מכיל <allergen>` in red; the caution row shows `חשש ל<allergen>` in amber; the safe row shows `בטוח לצריכה` in green; image-less rows show the fastfood glyph; no overflow stripes.
- [ ] **Step 7: Run the full golden suite.** `env -C <repo>/.claude/worktrees/issue-499/app $HOME/development/flutter/bin/flutter test --tags golden`. Expected: `All tests passed!`
- [ ] **Step 8: Stage the 4 images.** `git -C <repo>/.claude/worktrees/issue-499 add app/test/goldens/images/active_search__populated__light__phone.png app/test/goldens/images/active_search__populated__dark__phone.png app/test/goldens/images/active_search__populated__light__wide.png app/test/goldens/images/active_search__populated__dark__wide.png`
- [ ] **Step 9: Commit.** `git -C <repo>/.claude/worktrees/issue-499 commit -m "test(goldens): regenerate active_search populated for row context text (#499)" -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"`

---

### Task 5 (A6): Tracker update, `index.md` row 3 only

**Files:** `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` (row 3 `active-search-results`), and this plan file.

Code stays ✓ and V-Spec stays ⚠, because AS6, AS8 and part of AS7 are still open. V-Art stays `⚠ (DD-4)`. Use the Edit tool. Each old string below occurs once in the file.

- [ ] **Step 1: V-Spec cell.** Replace `still open: AS6 no 300 ms debounce, AS8 \`ListView.builder\` without the 8 pt separator)` with:
  `still open: AS6 no 300 ms debounce, AS8 \`ListView.builder\` without the 8 pt separator; 2026-12-18 #499: AS7 partly fixed — result rows show the §6.4 contextual text as a separate line below the status pill (בטוח לצריכה / מכיל <allergen> / חשש ל<allergen>, first matched selected allergen in product order, via \`UserProfile.verdictFor\` → \`ProductVerdict\`), the DD-3 Avoid pill label "להימנע", and the §7.5 \`Icons.fastfood\` no-image placeholder (\`surfaceContainerHigh\` ≈ #E5E7EB, \`iconMuted\`); AS7 still open: 24 pt leading status icon, 56 pt thumbnail)`
- [ ] **Step 2: V-Art cell.** Replace `#471 title/FAB/switch/scan badge/subtitle fixed |` with `#471 title/FAB/switch/scan badge/subtitle fixed; #499 row contextual text, DD-3 "להימנע" pill and fastfood placeholder (populated goldens regenerated) |`
- [ ] **Step 3: Check that no absolute local paths are in the docs.** `git -C <repo>/.claude/worktrees/issue-499 grep -n --untracked -e "/hom[e]/" -- docs`. Expected: no output.
- [ ] **Step 4: Stage.** `git -C <repo>/.claude/worktrees/issue-499 add docs/superpowers/specs/2026-05-19-stitch-screens/index.md docs/superpowers/plans/2026-12-18-issue-499-row-context-text.md`
- [ ] **Step 5: Commit.** `git -C <repo>/.claude/worktrees/issue-499 commit -m "docs(index): active-search row context text, DD-3 label and placeholder (#499)" -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"`

---

### A7: Drift check

- [ ] **Step 1:** `git -C <repo>/.claude/worktrees/issue-499 fetch origin`
- [ ] **Step 2:** `git -C <repo>/.claude/worktrees/issue-499 log origin/master..HEAD --oneline`. Expected: exactly the 5 commits from Tasks 1-5. If any other commit appears, STOP: release the claim (A9 Step 2) and report `STOPPED foreign commits on branch`.
- [ ] **Step 3:** `git -C <repo>/.claude/worktrees/issue-499 log -5 --format=%B`. Every message must end with `Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>` (no Opus trailer).

### A8: Push + PR

- [ ] **Step 1:** `git -C <repo>/.claude/worktrees/issue-499 push -u origin agent/issue-499-row-context-text`
- [ ] **Step 2:** Create the PR. Fill `<…>` in the body with the real results from Task 4 (test counts). Then run:

`gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-499-row-context-text --title "fix(search): result rows show contextual text, DD-3 Avoid label and fastfood placeholder (#499)" --body "<body>"`

Body:

```
Closes #499

## Summary
- New pure model `ProductVerdict` (`app/lib/models/product_verdict.dart`): `UserProfile.verdictFor` returns the status plus the first matched selected allergen (product order) and the contextual text `בטוח לצריכה` / `מכיל <allergen>` / `חשש ל<allergen>` (active-search-results §6.4). `statusFor` delegates to it, so filtering and row copy agree.
- `ProductCard` (active-search result rows; its only user):
  - shows the contextual text as a separate line below the status pill (glossary `#product-row` Variant B, DD-3), colored with `safeText` / `cautionText` / `avoidText`;
  - the Avoid pill reads `להימנע` (DD-3);
  - the no-image / failed-image thumbnail is `Icons.fastfood` 24 pt `iconMuted` on `colorScheme.surfaceContainerHigh` (the closest M3 surface role to the spec's #E5E7EB; §7.5).
- E2E: SRC-01 (row copy) and SRC-13 (row placeholder) are un-skipped in `app/integration_test/suite_b_test.dart`. `SearchPage` drops the legacy `הימנע` label and now asserts the DD-3 label for every status.
- `index.md` row 3 updated (V-Spec stays ⚠: AS6, AS8 and the AS7 leading icon / 56 pt thumbnail are still open).

## Golden images changed
- `app/test/goldens/images/active_search__populated__light__phone.png`
- `app/test/goldens/images/active_search__populated__dark__phone.png`
- `app/test/goldens/images/active_search__populated__light__wide.png`
- `app/test/goldens/images/active_search__populated__dark__wide.png`

No other golden changed.

## Verification
- `flutter analyze lib test integration_test`: No issues found
- `flutter test --exclude-tags golden`: <N> passed, 0 failed
- `flutter test --tags golden`: <N> passed, 0 failed (Flutter 3.47.7, Linux)
- **E2E was not run.** The runner resets the shared local Supabase stack. The integration-test changes were verified with `flutter analyze` only.

## Conflict risk
- #540 also edits `app/integration_test/suite_b_test.dart` (SRC-12 and SRC-13 (long name details) skips, ~L297 / ~L360). This PR touches only ~L81-86 and ~L377-382, so the hunks do not overlap and a clean merge is expected.
- Follow-up after both merge: flip `SRC-01 (row copy)` and `SRC-13 (row placeholder)` in `docs/testing/e2e-suites.md` from `skipped → #499` to `run`. That file is left untouched here because #540 edits the adjacent rows.
- Not changed: `StatusBadge` (scan history / home) still says `הימנע`. Aligning it with DD-3 would touch #547's goldens, so it should be a separate issue.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
```

### A9: Report on the issue + release the claim

- [ ] **Step 1:** `gh issue comment 499 --repo Maortz/allergy-detector --body "Fix in PR #<pr-number>: active-search rows show the contextual text (בטוח לצריכה / מכיל <allergen> / חשש ל<allergen>) below the pill, the DD-3 Avoid label להימנע and the Icons.fastfood placeholder. SRC-01 (row copy) and SRC-13 (row placeholder) are un-skipped; E2E was not run locally (the runner resets the shared stack), only flutter analyze."`
- [ ] **Step 2:** `gh issue edit 499 --repo Maortz/allergy-detector --remove-label agent-in-progress`

On any STOPPED or FAILED exit before A9, still run A9 Step 2 to release the claim.
