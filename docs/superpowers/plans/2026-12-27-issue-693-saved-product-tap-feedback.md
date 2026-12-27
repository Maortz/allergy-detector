# Saved product tap feedback (#693) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking. In this pipeline the execution agent runs the tasks inline (no sub-agents).

**Goal:** Every tap on a saved product (Favorites tab and "מוצרים שמורים") has a visible result: a loading spinner on the row, the product page, a "could not load, try again" toast with retry, or a "no longer in the catalog" toast with "remove from favorites".

**Architecture:** A pure lookup function (`lookUpSavedProduct`, in `services/`) turns the injected `getById` call into a sealed result (found / gone / unavailable) and never throws. A `State` mixin (`SavedProductOpener`, in `screens/`) owns the single "which row is loading" field, blocks further taps while a lookup runs, pushes `ProductDetailsScreen` or shows the matching `AppToast`. `FavoritesScreen` and `SavedProductsScreen` both mix it in and pass `isLoading` to their row tile, which then shows a shared 20 pt spinner. `ProductService` is not touched.

**Tech Stack:** Flutter / Dart, `flutter_test`, `shared_preferences` mock store, existing `AppToast` (`app/lib/utils/app_toast.dart`) and `FavoritesService`.

**Spec:** GitHub issue #693 (acceptance criteria below); `docs/superpowers/specs/2026-05-19-stitch-screens/nav-drawer-user.md` §3 row 3 (`SavedProductsScreen`); `index.md` rows "FavoritesScreen — list variant" and "SavedProductsScreen".

Issue acceptance criteria (verbatim):
- No connection: a message says that the product could not be loaded and to try again
- Product not found: a message says that it is no longer in the catalog, with an option to remove it from the favorites
- While loading, the row shows it, and more taps do not open the page twice
- The favorites tab and "מוצרים שמורים" behave the same
- Widget tests for each case; specs updated

Out of scope (issue): showing a verdict in the favorites list; opening saved products offline.

## Global Constraints

- Branch `agent/issue-693-saved-product-tap-feedback` already exists (A3 done); this plan file is its first commit. Execution starts at Task 1.
- Plan against master only. Do **not** edit `app/lib/services/product_service.dart` (open PRs #694, #697, #711 edit it).
- Do **not** change the constructors of `FavoritesScreen` or `SavedProductsScreen` (open PR #695 rewrites the `SavedProductsScreen(...)` call in `main_container.dart`).
- Hebrew copy, exact strings (reuse the app's existing wording: "נסה שוב" and "הסר ממועדפים" are already used, "מאגר" is the app's word for the catalog, e.g. "מוצר לא נמצא במאגר"):
  - Unavailable toast: `לא הצלחנו לטעון את המוצר. בדוק את החיבור ונסה שוב.`
  - Unavailable action: `נסה שוב`
  - Gone toast: `המוצר הזה כבר לא נמצא במאגר.`
  - Gone action: `הסר ממועדפים`
  - Row spinner semantics label: `טוען את המוצר`
- Unavailable uses `AppToast.error`; gone uses `AppToast.info`. No new colours, no hardcoded font sizes; spacing via `AppSpacing`.
- The default (not loading) row layout must stay pixel-identical, so no golden changes (`favorites__*`, `saved_products__*` goldens are not regenerated).
- RTL only; no LTR test variants.
- Run every shell command one per tool call, no `&&` chaining. Run `flutter`/`dart` from `<repo>/app` (use `env -C <repo>/app ...`). No release-mode `flutter build`, no local Supabase start/reset.
- Commit footer: `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.
- Never write an absolute local path in anything committed or published; write `<repo>`.

## Review Focus

1. The screen goes away while a lookup is in flight (user pops "מוצרים שמורים", or the tree is rebuilt): no `setState` after dispose, no toast, no push. Test in Task 3 (`'leaving the screen while loading does nothing'`).
2. Tapping a **different** row while one row is loading: ignored (one lookup at a time, for any row). Test in Task 3 (`'a tap on another row while loading is ignored'`).
3. The default lookup throws synchronously (for example `Supabase.instance` not initialised): must still end as "unavailable", never leave the row spinning. Unit test in Task 1 (`'a lookup that throws synchronously is unavailable'`) plus the default lookup is a closure, so the throw happens inside the guarded call.
4. "נסה שוב" tapped after the second attempt also fails: shows the error toast again, row not stuck. Covered by the retry test in Task 3 (first call fails, retry succeeds) and by the guard reset; the unit tests pin that every failure maps to `SavedProductUnavailable`.
5. "הסר ממועדפים" tapped after the user already removed the product with the heart button: `FavoritesService.remove` is idempotent, list reloads, no error. Covered implicitly; no extra test (idempotence is already `FavoritesService`'s contract).

## Shared hotspots and risks

Checked every open PR (`gh pr diff <n> --name-only`, 2026-12-27): #721, #719, #718, #717, #716, #715, #712, #711, #697, #696, #695, #694, #691, #689, #396.

- `app/lib/screens/favorites_screen.dart`, `app/lib/screens/saved_products_screen.dart`, `nav-drawer-user.md`: no open PR edits them.
- `docs/superpowers/specs/2026-05-19-stitch-screens/index.md`: edited by #721, #719, #718, #716, #711, #697, #696, #695, #694, #691, none on the two rows this plan edits (#719 and #697 only carry them as diff context). Expect at most a textual conflict on neighbouring lines; resolve by keeping both sides.
- `app/test/widgets/screens/tier3_user_destinations_test.dart` is edited by #719, so this plan puts all new widget tests in a **new** file and does not touch that one.
- `app/lib/screens/main_container.dart` is edited by #721, #695 and #691; this plan does not touch it.
- `ProductService.getById` behaviour changes under #711 (follows merges; a removed product comes back as an archived product instead of `null`). This plan relies only on the `Future<Product?>` contract, so either behaviour works: `null` → gone toast, a returned product → details page.
- `app/test/a11y/ux_guidelines_test.dart`, `ux_known_issues.dart`, goldens: not touched (default row unchanged; no DD number needed).

## File Structure

- Create `app/lib/services/saved_product_lookup.dart`: `ProductByIdLookup` typedef, sealed `SavedProductLookupResult` (+ 3 subclasses), `lookUpSavedProduct(...)`. Pure Dart + `debugPrint`; no widgets.
- Create `app/lib/screens/saved_product_opener.dart`: `SavedProductOpenerText` (copy constants), `SavedProductOpener` mixin (UI flow), `SavedProductRowSpinner` (the shared 20 pt row spinner).
- Modify `app/lib/screens/favorites_screen.dart`: mix in `SavedProductOpener`, delete `_openProduct`/`_resolveProduct`, `_FavoriteTile` gets `isLoading`.
- Modify `app/lib/screens/saved_products_screen.dart`: same; `_SavedTile` gets `isLoading` (spinner replaces the chevron); class doc updated (removal now offered for a gone product).
- Create `app/test/unit/services/saved_product_lookup_test.dart`.
- Create `app/test/widgets/screens/saved_product_open_test.dart` (both screens, same cases).
- Modify `docs/superpowers/specs/2026-05-19-stitch-screens/nav-drawer-user.md` (new §5.5) and `index.md` (2 rows).

---

### Task 1: Pure lookup result

**Files:**
- Create: `app/lib/services/saved_product_lookup.dart`
- Test: `app/test/unit/services/saved_product_lookup_test.dart`

**Interfaces:**
- Produces:
  - `typedef ProductByIdLookup = Future<Product?> Function(String productId);`
  - `sealed class SavedProductLookupResult { const SavedProductLookupResult(); }`
  - `final class SavedProductFound extends SavedProductLookupResult { const SavedProductFound(this.product); final Product product; }`
  - `final class SavedProductGone extends SavedProductLookupResult { const SavedProductGone(); }`
  - `final class SavedProductUnavailable extends SavedProductLookupResult { const SavedProductUnavailable(); }`
  - `Future<SavedProductLookupResult> lookUpSavedProduct(ProductByIdLookup lookup, String productId)`

- [ ] **Step 1: Write the failing tests** in `app/test/unit/services/saved_product_lookup_test.dart` (`group('lookUpSavedProduct', ...)`), product fixture `const Product(id: 'p1', nameHe: 'חלב סויה')`:
  - `'a product is found'`: lookup returns the fixture → `isA<SavedProductFound>()` and `(result as SavedProductFound).product.id == 'p1'`; also assert the lookup received `'p1'`.
  - `'null means the product is gone'`: lookup returns `null` → `isA<SavedProductGone>()`.
  - `'an async error is unavailable'`: lookup is `(_) async => throw Exception('offline')` → `isA<SavedProductUnavailable>()`.
  - `'a lookup that throws synchronously is unavailable'`: lookup is `(_) => throw StateError('no client')` (non-async closure) → `isA<SavedProductUnavailable>()`.

- [ ] **Step 2: Run and see it fail.** `env -C <repo>/app flutter test test/unit/services/saved_product_lookup_test.dart`. Expected: compile error, `saved_product_lookup.dart` not found.

- [ ] **Step 3: Implement** `app/lib/services/saved_product_lookup.dart` with the interfaces above. `lookUpSavedProduct` wraps `await lookup(productId)` in `try { ... } catch (e, st) { debugPrint('saved product lookup failed: $e\n$st'); return const SavedProductUnavailable(); }` (same style as `DuplicateBarcodeChecker._run`; catch everything, because every tap must have a visible result). `null` → `const SavedProductGone()`, else `SavedProductFound(product)`. Doc comment on the file's public API: why it exists (#693), that it never throws, and that "gone" means `getById` returned `null`.

- [ ] **Step 4: Run and see it pass.** Same command. Expected: 4 tests pass.

- [ ] **Step 5: Commit.**
  `git -C <repo> add app/lib/services/saved_product_lookup.dart app/test/unit/services/saved_product_lookup_test.dart`
  `git -C <repo> commit -m "feat(favorites): a saved product lookup that says found, gone or unavailable (#693)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

### Task 2: Shared opener mixin and row spinner

**Files:**
- Create: `app/lib/screens/saved_product_opener.dart`

**Interfaces:**
- Consumes: Task 1 (`ProductByIdLookup`, `lookUpSavedProduct`, the 3 result classes); `AppToast.error` / `AppToast.info` (`app/lib/utils/app_toast.dart`, both take `SnackBarAction? action`); `FavoritesService.remove(String productId)`; `ProductDetailsScreen(product:, userProfile:, allergenCatalog:)`.
- Produces:
  - `abstract final class SavedProductOpenerText` with `static const String unavailable`, `retry`, `gone`, `remove`, `loading` = the five strings in Global Constraints, in that order.
  - `mixin SavedProductOpener<T extends StatefulWidget> on State<T>` with:
    - abstract `ProductByIdLookup get savedProductLookup;`
    - abstract `UserProfile get savedProductUserProfile;`
    - abstract `List<Allergen> get savedProductAllergens;`
    - abstract `Future<void> reloadSavedProducts();`
    - `String? get openingProductId` (id of the row whose lookup is running, else `null`)
    - `Future<void> openSavedProduct(FavoriteProduct favorite)`
  - `class SavedProductRowSpinner extends StatelessWidget` (`const SavedProductRowSpinner({super.key})`): `SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2, semanticsLabel: SavedProductOpenerText.loading))`.

`openSavedProduct` behaviour (this decides the order; write it as specified):
1. If `openingProductId != null` → return (blocks every row while one lookup runs).
2. `setState` → `openingProductId = favorite.productId`.
3. `final result = await lookUpSavedProduct(savedProductLookup, favorite.productId);`
4. If `!mounted` → return. Else `setState` → `openingProductId = null`.
5. `switch (result)`:
   - `SavedProductFound(:final product)` → `await Navigator.push(context, MaterialPageRoute(builder: (_) => ProductDetailsScreen(product: product, userProfile: savedProductUserProfile, allergenCatalog: savedProductAllergens)))`; then `if (mounted) await reloadSavedProducts();` (details can unfavourite it).
   - `SavedProductGone()` → `AppToast.info(context, SavedProductOpenerText.gone, action: SnackBarAction(label: SavedProductOpenerText.remove, onPressed: () => _removeGone(favorite)))`.
   - `SavedProductUnavailable()` → `AppToast.error(context, SavedProductOpenerText.unavailable, action: SnackBarAction(label: SavedProductOpenerText.retry, onPressed: () => openSavedProduct(favorite)))`.
6. `Future<void> _removeGone(FavoriteProduct favorite)`: `await FavoritesService.remove(favorite.productId); if (mounted) await reloadSavedProducts();`.

The private field is `String? _openingProductId;`. Doc comment on the mixin: one shared flow for the Favorites tab and "מוצרים שמורים" (#693), the three outcomes, and that the host provides the lookup, profile, catalog and reload.

This task has no test of its own; the mixin is exercised through both screens in Task 3.

- [ ] **Step 1: Create the file** with the interfaces above.
- [ ] **Step 2: Analyze.** `env -C <repo>/app flutter analyze lib/screens/saved_product_opener.dart`. Expected: `No issues found!`
- [ ] **Step 3: Commit.**
  `git -C <repo> add app/lib/screens/saved_product_opener.dart`
  `git -C <repo> commit -m "feat(favorites): one opener for saved products with loading, retry and remove (#693)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

### Task 3: Both screens use the opener

**Files:**
- Modify: `app/lib/screens/favorites_screen.dart` (`_FavoritesScreenState`, lines 48-119; `_FavoritesList` 121-148; `_FavoriteTile` 150-212)
- Modify: `app/lib/screens/saved_products_screen.dart` (class doc 14-21; `_SavedProductsScreenState` 46-114; `_SavedList` 116-137; `_SavedTile` 139-192)
- Test: `app/test/widgets/screens/saved_product_open_test.dart` (new)

**Interfaces:**
- Consumes: Task 2 (`SavedProductOpener`, `openingProductId`, `openSavedProduct`, `SavedProductRowSpinner`, `SavedProductOpenerText`), Task 1 (`ProductByIdLookup`).
- Produces: no new public API. Constructors of both screens unchanged.

- [ ] **Step 1: Write the failing widget tests** in `app/test/widgets/screens/saved_product_open_test.dart`.

  Harness: `setUp(() => SharedPreferences.setMockInitialValues({}))`. A small record/class per screen, and a loop that registers the same group for each:
  - `'FavoritesScreen'`: `build(lookup) => MaterialApp(home: Scaffold(body: FavoritesScreen(userProfile: const UserProfile(), currentNavIndex: 3, onNavIndexChanged: (_) {}, productResolver: lookup)))` (the `Scaffold` is needed for the SnackBar; in the app it comes from `MainContainer`), empty text `'לא שמרת מוצרים עדיין'`.
  - `'SavedProductsScreen'`: `build(lookup) => MaterialApp(home: SavedProductsScreen(productResolver: lookup))`, empty text `'אין מוצרים שמורים'`.

  Seed inside each test with `await FavoritesService.add(const Product(id: 'p1', nameHe: 'חלב סויה', brandNameHe: 'מותג א'))` (and `p2` / `'לחם ללא גלוטן'` where noted), then `pumpWidget` + `pumpAndSettle`. Row finder: `find.ancestor(of: find.text('חלב סויה'), matching: find.byType(InkWell)).first`. Success product: `Product(id: id, nameHe: 'חלב סויה', allergens: const [])`. Use `pumpAndSettle` only when no lookup is pending (the row spinner animates forever).

  Tests, per screen (`group(name, ...)`):
  - `'a found product opens its details page'`: lookup returns the product. Tap row, `pumpAndSettle`. Expect `find.byType(ProductDetailsScreen)` findsOneWidget.
  - `'loading: the row shows a spinner and a second tap does not look up again'`: lookup counts calls and returns a `Completer<Product?>` future. Tap row, `pump()`. Expect `find.descendant(of: row, matching: find.byType(CircularProgressIndicator))` findsOneWidget. Tap row again, `pump()`. Expect calls == 1. Complete with the product, `pumpAndSettle`. Expect `ProductDetailsScreen` findsOneWidget and calls == 1.
  - `'a tap on another row while loading is ignored'`: seed p1 and p2; lookup records ids and returns a pending completer. Tap p1 row, `pump()`, tap p2 row, `pump()`. Expect recorded ids == `['p1']`. Complete with `null`, `pumpAndSettle` (ends the test without a pending spinner).
  - `'no connection: says it could not load, and retry opens the product'`: lookup throws `Exception('offline')` on call 1, returns the product on call 2. Tap row, `pumpAndSettle`. Expect `find.text(SavedProductOpenerText.unavailable)` findsOneWidget, `ProductDetailsScreen` findsNothing, `CircularProgressIndicator` findsNothing. Tap `find.widgetWithText(SnackBarAction, 'נסה שוב')`, `pumpAndSettle`. Expect `ProductDetailsScreen` findsOneWidget, calls == 2.
  - `'gone: says it is no longer in the catalog, and remove drops it'`: lookup returns `null`. Tap row, `pumpAndSettle`. Expect `find.text(SavedProductOpenerText.gone)` findsOneWidget. Tap `find.widgetWithText(SnackBarAction, 'הסר ממועדפים')`, `pumpAndSettle`. Expect `find.text('חלב סויה')` findsNothing, the screen's empty text findsOneWidget, and `await FavoritesService.isFavorite('p1')` is `false`.
  - `'leaving the screen while loading does nothing'`: lookup returns a pending completer. Tap row, `pump()`. `await tester.pumpWidget(const SizedBox())`. Complete with `null`, `pump()`. Expect `tester.takeException()` isNull and `find.text(SavedProductOpenerText.gone)` findsNothing.

- [ ] **Step 2: Run and see them fail.** `env -C <repo>/app flutter test test/widgets/screens/saved_product_open_test.dart`. Expected: the found-product tests pass, the others fail (no spinner, no toast text, more than one lookup).

- [ ] **Step 3: Wire `FavoritesScreen`.** `_FavoritesScreenState extends State<FavoritesScreen> with SavedProductOpener<FavoritesScreen>`. Delete `_openProduct` and `_resolveProduct`. Rename `_load` to the mixin's `reloadSavedProducts()` (`@override`, same body) and call it from `initState`, `didUpdateWidget` and `_removeFavorite`. Overrides: `savedProductLookup => widget.productResolver ?? (id) => ProductService(Supabase.instance.client).getById(id)` (a closure, so a missing Supabase client throws inside the guarded call; Review Focus 3), `savedProductUserProfile => widget.userProfile`, `savedProductAllergens => widget.allergens`. `_FavoritesList` gets `final String? openingProductId;` and passes `isLoading: favorite.productId == openingProductId` to `_FavoriteTile`; `onTap: openSavedProduct`. `_FavoriteTile` gets `final bool isLoading;` and, only when `isLoading`, renders `const SavedProductRowSpinner()` followed by `const SizedBox(width: AppSpacing.sm)` between the `Expanded` and the remove `IconButton`. Update the `productResolver` field doc: the lookup of a tapped favorite, defaults to `ProductService.getById`, see `SavedProductOpener`.

- [ ] **Step 4: Wire `SavedProductsScreen`** the same way (`with SavedProductOpener<SavedProductsScreen>`; `_load` → `reloadSavedProducts()`; delete `_openProduct`/`_resolveProduct`; same three overrides with `widget.userProfile` / `widget.allergens`). `_SavedList` gets `openingProductId`; `_SavedTile` gets `isLoading` and renders `const SavedProductRowSpinner()` **instead of** the `chevron_right` icon while loading (the `SizedBox(width: AppSpacing.sm)` before it stays). Replace the last two sentences of the class doc ("Mutations belong to the favorites flow, so this screen never adds or removes.") with: it never adds; it removes only when the user picks "הסר ממועדפים" for a product that is no longer in the catalog (#693, `nav-drawer-user.md` §5.5).

- [ ] **Step 5: Run the new tests.** Same command as Step 2. Expected: all 12 pass.

- [ ] **Step 6: Run the existing tests of both screens.** One call each:
  - `env -C <repo>/app flutter test test/widgets/screens/favorites_screen_test.dart`
  - `env -C <repo>/app flutter test test/widgets/screens/tier3_user_destinations_test.dart`
  - `env -C <repo>/app flutter test test/a11y/forward_chevrons_test.dart`
  Expected: all pass (default rows unchanged; the chevron is still there when not loading).

- [ ] **Step 7: Commit.**
  `git -C <repo> add app/lib/screens/favorites_screen.dart app/lib/screens/saved_products_screen.dart app/test/widgets/screens/saved_product_open_test.dart`
  `git -C <repo> commit -m "fix(favorites): tapping a saved product always shows a result (#693)" -m "Both lists show a spinner on the row while the product loads and ignore more taps. No connection shows a toast with retry; a product no longer in the catalog shows a toast with remove from favorites." -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

### Task 4: Specs and index (A6)

**Files:**
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/nav-drawer-user.md` (insert after §5.4, before `## 6. Data & controller contract`)
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` (row "FavoritesScreen — list variant", row "SavedProductsScreen"; no other rows)

- [ ] **Step 1: Add `### 5.5 Opening a saved product (#693)`** to `nav-drawer-user.md`. Content: applies to `SavedProductsScreen` and the Favorites tab (`FavoritesScreen`), which share `SavedProductOpener`. A table with three outcomes and the exact copy:
  | Outcome | Result |
  |---|---|
  | Loading | 20 pt spinner on the tapped row (in place of the chevron on "מוצרים שמורים", before the heart on the Favorites tab); taps on any row are ignored until the lookup ends |
  | Found | Push `ProductDetailsScreen`; the list reloads on return |
  | Could not load (no connection or any error) | Error toast "לא הצלחנו לטעון את המוצר. בדוק את החיבור ונסה שוב." with action "נסה שוב" (looks it up again) |
  | No longer in the catalog (`getById` returns `null`) | Info toast "המוצר הזה כבר לא נמצא במאגר." with action "הסר ממועדפים" (removes it from `FavoritesService`, list reloads) |
  Add one line: the toasts and the row spinner have no Stitch art and no golden.

- [ ] **Step 2: Update the two `index.md` rows.** In the V-Spec cell of "FavoritesScreen — list variant" and of "SavedProductsScreen", append `; 2026-12-27 #693: a tap shows a row spinner and ignores more taps while loading; no connection → error toast with "נסה שוב"; not in the catalog → info toast with "הסר ממועדפים" (nav-drawer-user.md §5.5); no art, no golden`. In the SavedProductsScreen Screen-ID cell, replace `read-only;` with `read-only except "הסר ממועדפים" for a product no longer in the catalog (#693);`. Leave Code/V-Art symbols as they are (✓ / ⚠ unchanged).

- [ ] **Step 3: Path check.** `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs`. Expected: no output.

- [ ] **Step 4: Commit.**
  `git -C <repo> add docs/superpowers/specs/2026-05-19-stitch-screens/nav-drawer-user.md docs/superpowers/specs/2026-05-19-stitch-screens/index.md`
  `git -C <repo> commit -m "docs(spec): what a tap on a saved product shows (#693)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

### Task 5: Full verification

One command per tool call:

- [ ] `env -C <repo>/app flutter pub get`. Expected: succeeds.
- [ ] `env -C <repo>/app flutter analyze lib test`. Expected: `No issues found!`
- [ ] `env -C <repo>/app flutter test --exclude-tags golden`. Expected: all pass.
- [ ] `env -C <repo>/app flutter test --tags golden`. Expected: all pass with no image changes (no golden is regenerated in this plan). If a `favorites__*` or `saved_products__*` golden fails, the default row layout changed: fix the code so the spinner is only built when `isLoading`, do not regenerate.

If anything is red and cannot be fixed within this plan: comment the failing output on #693, release the claim (`gh issue edit 693 --repo Maortz/allergy-detector --remove-label agent-in-progress`), return `FAILED <reason>`.

### Task 6: A7 drift check, A8 PR, A9 hand-off

- [ ] **A7.** `git -C <repo> fetch origin`, then `git -C <repo> log origin/master..HEAD --oneline`. Expected: only this branch's commits (the plan and Tasks 1-4). Foreign commit → release the claim and return `STOPPED foreign commits on branch`.
- [ ] **A8 push.** `git -C <repo> push -u origin agent/issue-693-saved-product-tap-feedback`.
- [ ] **A8 PR.** Write the body to a scratch file and run `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-693-saved-product-tap-feedback --title "fix(favorites): tapping a saved product always shows a result (#693)" --body-file <file>`. Body:
  - `Closes #693`
  - **Summary:** `lookUpSavedProduct` (found / gone / unavailable, never throws); `SavedProductOpener` mixin shared by the Favorites tab and "מוצרים שמורים" (row spinner, one lookup at a time, error toast with "נסה שוב", info toast with "הסר ממועדפים"); `ProductService` unchanged; spec §5.5 and two index rows.
  - **Results:** analyze output, test counts (non-golden and golden). No goldens regenerated. No release build run locally (CI builds).
  - **Possible conflicts:** index.md neighbours of open PRs; `ProductService.getById` semantics change in #711 is compatible.
  - Last line: `🤖 Generated with [Claude Code](https://claude.com/claude-code)`
- [ ] **A9.** `gh issue comment 693 --repo Maortz/allergy-detector --body "PR: <url>"`, then `gh issue edit 693 --repo Maortz/allergy-detector --remove-label agent-in-progress`.
- [ ] Return `PR_OPENED <url>`. Never merge, never force-push.
