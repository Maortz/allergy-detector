# Issue #640: products nobody has checked show grey "לא נבדק", never green

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task, inline (do not spawn sub-agents). Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A product with `products.verified = false` and no matching selected allergen shows a grey "לא נבדק" state on the product card, the product page and `StatusBadge`, never green "בטוח". Warnings (red/orange) never depend on checking.

**Architecture:** `Product` gains `verified` (default `false`), mapped by `Product.fromJson`, `ProductService.addProduct` and `SearchCache`. `AllergenStatus` gains a fourth value `unchecked`, and `UserProfile.verdictFor` is the only place that decides it (no match + `!product.verified` → `ProductVerdict.unchecked()`). `ProductDetailsScreen._computeStatus` is deleted. Widgets only map the status to theme tokens and copy. Two new theme tokens (`uncheckedBackground`, `uncheckedText`) carry the grey, pinned by the WCAG contrast test.

**Tech Stack:** Flutter 3.47.7 / Dart 3, `flutter_test`, `shared_preferences`, `supabase_flutter` (PostgREST faked with a recording `http.BaseClient`).

**Spec:** issue #640 (`gh issue view 640 --repo Maortz/allergy-detector`) and `docs/superpowers/specs/2026-12-24-community-verification-design.md` §4.1 (wave 1, key A1). #640 does **not** depend on #645: the `products.verified` column already exists (migration `20260628000001_products_verified_and_community_update.sql`, `supabase/schema.sql`). No DB change, no migration, no hosted DB access.

**Branch:** `agent/issue-640-unchecked-grey-status` already exists (A3 done). Execution starts at Task 1. This plan file is committed with the change (Task 1's commit adds it).

## Global Constraints

- Truth table (issue #640): `verified = true` → contains match red / may_contain match orange / no match green. `verified = false` → red / orange / **grey "לא נבדק"**. "Warnings never depend on checking. Only green does."
- Copy (draft, design doc §8): pill label `לא נבדק`; product-page text next to the pill `המידע עוד לא אומת. בדקו את התווית`; search-row contextual line `המידע עוד לא אומת`. Nothing on an unchecked product may contain the string `בטוח`.
- A missing `verified` (old cache entry, RPC row without the column, null) counts as **not verified**. Do not bump the `SearchCache` keys.
- An unknown stored scan-history status still falls back to `avoid` (`ScanHistoryEntry.fromJson`).
- "Safe only" filter (`ProductFilterLevel.safeOnly`) hides unchecked; `cautionAndAbove` and `showAll` show it. `ProductFilterLevel.allows` already does this (`status == safe` / `status != avoid`); do not change its logic.
- "אלרגנים שנבדקו" never appears on an unverified product (any status).
- Colours only from `context.colors` (`AppColorsExt`). New tokens, light: `uncheckedBackground = Color(0xFFF1F3F4)`, `uncheckedText = Color(0xFF5F6368)`; dark: `uncheckedBackground = Color(0xFF2A2D30)`, `uncheckedText = Color(0xFFBDC1C6)`. Icon for unchecked everywhere: `Icons.help`.
- Out of scope: who may set `verified` (#626), the "בבדיקה" / under-review wording (#645), recomputing stored scan-history verdicts (#641).
- Staff-level standards: business logic stays in models (`UserProfile.verdictFor`), widgets only map status → token/copy; idiomatic Dart 3 (exhaustive `switch` expressions); `const` constructors wherever possible; no new controllers (nothing to dispose); theme tokens only (`AppColors`/`AppTypography`/`AppSpacing`/`context.colors`), no hex in widgets; Hebrew, RTL-first; **RTL-only testing** — never add an LTR variant of any test or golden.
- Commands: one shell command per tool call, never chained with `&&`. `flutter`/`dart` run in `<repo>/app` (use `env -C <repo>/app flutter ...`). Debug only: no release builds. Never touch the hosted Supabase DB.
- Every commit message ends with the footer line `Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>`.
- Never write an absolute local path in any committed or published text; write `<repo>` for the repository root.

### Merge-conflict rules (open PR #666, issue #642, removes `brandTrustScore`)

PR #666 edits the same files: `product.dart`, `product_service.dart`, `search_cache.dart`, `product_card.dart` (brand row), `product_details.dart` (brand row), `golden_fixtures.dart`, `test_fixtures.dart` (`sampleProduct`), `e2e_fixtures.dart` (`toProduct`), `e2e_fixture_data.dart` (brand comments), `search_test.dart`, `user_flows_test.dart`, `product_test.dart` (top tests), `product_service_barcode_test.dart`, `product_service_test.dart`, `search_cache_test.dart`, `product_details_screen_test.dart` (brand tests), `product_card_test.dart` (end of first group), `e2e_fixtures_test.dart` (toProduct test), `_components-glossary.md` (product-row paragraph), `product-details-safe.md` (identity block), `scripts/README.md` (brand table), `index.md` rows 3, 4 and `product-details-caution`, and the `active_search__populated__*` and `product_details__{safe,caution}__*__phone` goldens. To keep this PR mergeable in either order:

1. **Never reference `brandTrustScore`** in new code or new fixtures (it stops compiling once #666 merges), and never edit a line that mentions it.
2. When adding `verified:` to an existing `Product(...)` literal, put it as the **last named argument** (after `allergens: [...]`), away from any `brandTrustScore:` line.
3. New tests for `ProductService` / `SearchCache` go in **new files** (Task 1), not in the files #666 rewrites.
4. In `product_card_test.dart`, new tests go in a **new group at the end of the file** (after the dark-mode group), never at the end of the first group.
5. Regenerate only `product_details__unchecked__*` goldens (new files). Do not touch any golden #666 regenerates.
6. `index.md` rows 3, 4 and `product-details-caution` **will** conflict with #666 (both append to the same V-Spec cell). If #666 merges first, rebase and keep both notes, #642's then #640's.

## Review Focus

1. A search/barcode cache entry written before this change (no `verified` key) must render grey, not green → Task 1 `search_cache_verified_test.dart` "entry saved before #640".
2. An unverified product that contains / may contain a selected allergen must still show red / orange (no grey masking a warning) → Task 3 "warnings never depend on checking", Task 4 card test, Task 5 caution test.
3. A brand-new user with no allergens selected (empty profile) opening an unverified product must see grey, not green → Task 6 `unchecked_never_safe_test.dart` loops the empty profile.
4. The grey must stay readable in dark mode → Task 2 dark contrast pairs.
5. The long page note must wrap at 320 dp without overflow in RTL → Task 5 "unchecked note wraps at 320 dp".

---

## File structure

| File | Change |
|---|---|
| `app/lib/models/product.dart` | `final bool verified` (default `false`), mapped in `fromJson` |
| `app/lib/services/product_service.dart` | `addProduct` maps `verified` (lookups already go through `Product.fromJson` with `select('*, ...')`) |
| `app/lib/services/search_cache.dart` | `verified` in `_productToJson` / `_productFromJson` |
| `app/lib/theme/app_colors.dart` | `AppColorsExt.uncheckedBackground` / `uncheckedText` |
| `app/lib/models/allergen.dart` | `enum AllergenStatus { safe, caution, avoid, unchecked }` |
| `app/lib/models/product_verdict.dart` | `ProductVerdict.unchecked()` + copy constants |
| `app/lib/models/user_profile.dart` | `verdictFor` decides unchecked; doc for `ProductFilterLevel` |
| `app/lib/widgets/status_badge.dart`, `app/lib/widgets/product_card.dart` | grey variant |
| `app/lib/screens/product_details.dart` | `_computeStatus` removed; grey pill + note; "אלרגנים שנבדקו" hidden when unverified |
| `app/lib/core/app_keys.dart` | doc of `productStatus` lists `unchecked` |
| `app/test/unit/services/product_service_verified_test.dart` | new |
| `app/test/unit/services/search_cache_verified_test.dart` | new |
| `app/test/widgets/unchecked_never_safe_test.dart` | new: no surface renders "בטוח" for an unverified product |
| existing tests (Tasks 2–6) | checked fixtures get `verified: true`; new cases |
| `app/test/goldens/support/golden_fixtures.dart`, `app/test/goldens/product_details_golden_test.dart` | `verified: true` fixtures, new `uncheckedProduct`; 4 new goldens |
| `app/integration_test/...` | `FixtureStatus.unchecked`, all fixtures except `unverified` seeded `verified: true`, page objects, new case SRC-16 |
| docs | glossary, DD-20, `product-details-safe.md`, `active-search-results.md`, `index.md`, `goldens.md`, `e2e-suites.md`, `scripts/README.md` |

---

### Task 1: `Product.verified` through every lookup and the cache

**Files:**
- Modify: `app/lib/models/product.dart`, `app/lib/services/product_service.dart` (`addProduct` only), `app/lib/services/search_cache.dart`
- Modify (tests): `app/test/unit/models/product_test.dart`
- Create: `app/test/unit/services/product_service_verified_test.dart`, `app/test/unit/services/search_cache_verified_test.dart`

**Interfaces:**
- Produces: `Product.verified` (`bool`, constructor param `this.verified = false`, `const`-compatible); JSON key `'verified'` in both the PostgREST row and the cache payload.

- [ ] **Step 1: Write the failing model tests.** In `product_test.dart`, insert right after the `'default isArchived is false'` test (far from the top tests #666 edits):

```dart
    test('default verified is false (#640)', () {
      expect(const Product(id: '1', nameHe: 'Test').verified, isFalse);
    });

    test('fromJson reads verified (#640)', () {
      expect(
          Product.fromJson({'id': '6', 'name_he': 'x', 'verified': true})
              .verified,
          isTrue);
      expect(
          Product.fromJson({'id': '7', 'name_he': 'x', 'verified': false})
              .verified,
          isFalse);
    });

    test('fromJson treats a missing or null verified as not checked (#640)',
        () {
      expect(Product.fromJson({'id': '8', 'name_he': 'x'}).verified, isFalse);
      expect(
          Product.fromJson({'id': '9', 'name_he': 'x', 'verified': null})
              .verified,
          isFalse);
    });
```

- [ ] **Step 2: Write `product_service_verified_test.dart`.** Copy the private `_RecordingHttpClient` class and `_serviceWith` helper verbatim from `app/test/unit/services/product_service_barcode_test.dart` (file-private by design, see its doc comment). Row helper:

```dart
/// A `products` row as `select('*, brands(...)')` returns it, plus [extra].
Map<String, dynamic> _row(String id, [Map<String, dynamic> extra = const {}]) =>
    {
      'id': id,
      'name_he': 'מוצר $id',
      'barcode': '7290000066318',
      'brand_id': null,
      'brands': null,
      'is_kosher': false,
      'is_archived': false,
      ...extra,
    };
```

Tests, in `group('ProductService maps products.verified (#640)', ...)`:
  - `'searchProduct: verified = true'` — `productsBody: jsonEncode([_row('p-1', {'verified': true})])`, `searchProduct('7290000066318')` → `product!.verified` `isTrue`.
  - `'searchProduct: a row without verified is not checked'` — `_row('p-1')` → `isFalse`.
  - `'getById: verified = true'` — `getById('p-1')` → `isTrue`.
  - `'searchProducts: verified per row'` — body `[_row('p-1', {'verified': true}), _row('p-2')]`, `searchProducts('מוצר')` → `results.map((p) => p.verified).toList()` equals `[true, false]`.

(`addProduct` needs an auth session; it is covered by reading the code: the RPC row has no `verified` column, so it maps to `false`.)

- [ ] **Step 3: Write `search_cache_verified_test.dart`.** `final _t0 = DateTime.utc(2026, 1, 15, 9);`, `setUp(() => SharedPreferences.setMockInitialValues({}));`, `TestWidgetsFlutterBinding.ensureInitialized();`, `const _checked = Product(id: 'p-ok', nameHe: 'מוצר', barcode: '111', verified: true);`. Tests in `group('SearchCache keeps products.verified (#640)', ...)`:
  - `'text cache round-trips verified'` — `SearchCache.save('q', [_checked], now: _t0)`; `(await SearchCache.load('q', now: _t0))!.single.verified` `isTrue`.
  - `'barcode cache round-trips verified'` — `saveBarcode('111', _checked, now: _t0)`; `loadBarcode('111', now: _t0)!.verified` `isTrue`.
  - `'an entry saved before #640 (no verified key) loads as not checked'`:

```dart
      SharedPreferences.setMockInitialValues({
        'search_cache_v2': jsonEncode({
          'q': {
            'saved_at': _t0.toIso8601String(),
            'products': [
              {'id': 'p', 'name_he': 'מוצר'},
            ],
          },
        }),
        'search_cache_barcode_v3': jsonEncode({
          '111': {
            'saved_at': _t0.toIso8601String(),
            'product': {'id': 'p', 'name_he': 'מוצר'},
          },
        }),
      });

      expect((await SearchCache.load('q', now: _t0))!.single.verified, isFalse);
      expect((await SearchCache.loadBarcode('111', now: _t0))!.verified,
          isFalse);
```

- [ ] **Step 4: Run the three files, expect compile failure** (`verified` is not defined).
  Run: `env -C <repo>/app flutter test test/unit/models/product_test.dart test/unit/services/product_service_verified_test.dart test/unit/services/search_cache_verified_test.dart`
  Expected: FAIL, "No named parameter with the name 'verified'" / "The getter 'verified' isn't defined".

- [ ] **Step 5: Implement.**
  - `product.dart`: field `final bool verified;` declared after `final List<String>? allergenIds;`, with a doc comment: `products.verified` — true only after the community checked the product; `false` (also when absent) means "not checked", which can never render Safe (#640, `UserProfile.verdictFor`). Constructor: `this.verified = false,` after `this.allergenIds,`. `fromJson`: `verified: json['verified'] as bool? ?? false,` as the **last** argument (after `allergenIds: allergenIds,`).
  - `product_service.dart` `addProduct`: in the returned `Product(...)`, add `verified: product['verified'] as bool? ?? false,` as the last argument (after `allergens: [],`), with a one-line comment that a new product is never checked and the RPC row has no `verified` column. The three lookups need no change: `select('*, ...')` already returns `verified`.
  - `search_cache.dart`: `_productToJson` add `'verified': p.verified,` right after `'is_archived': p.isArchived,`; `_productFromJson` add `verified: json['verified'] as bool? ?? false,` right after the `isArchived:` line, with the comment `// An entry written before #640 has no verified: it loads as not checked (fail-safe).` Do not change the cache keys.

- [ ] **Step 6: Run the three files again.** Same command. Expected: all PASS.

- [ ] **Step 7: Commit** (adds this plan too).
  - `git -C <repo> add app/lib/models/product.dart app/lib/services/product_service.dart app/lib/services/search_cache.dart app/test/unit/models/product_test.dart app/test/unit/services/product_service_verified_test.dart app/test/unit/services/search_cache_verified_test.dart docs/superpowers/plans/2026-12-25-issue-640-unchecked-grey-status.md`
  - `git -C <repo> commit -m "feat(product): carry products.verified through lookups and the search cache (#640)" -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"`

---

### Task 2: grey theme tokens, WCAG AA in light and dark

**Files:**
- Modify: `app/lib/theme/app_colors.dart`
- Modify (tests): `app/test/unit/theme/app_colors_contrast_test.dart`, `app/test/unit/theme/app_colors_ext_test.dart`

**Interfaces:**
- Produces: `AppColorsExt.uncheckedBackground`, `AppColorsExt.uncheckedText` (`Color`), via `context.colors`.

- [ ] **Step 1: Write the failing tests.**
  - Contrast test, light list: add after the `'avoidText on avoidBackground (avoid status badge)'` pair:

```dart
    _TokenPair(
      'uncheckedText on uncheckedBackground (unchecked status pill, #640)',
      text: (cs, c) => c.uncheckedText,
      background: (cs, c) => c.uncheckedBackground,
    ),
    _TokenPair(
      'uncheckedText on surface (product-details unchecked note, #640)',
      text: (cs, c) => c.uncheckedText,
      background: (cs, c) => cs.surface,
    ),
    _TokenPair(
      'uncheckedText on surfaceContainerLow (product card row text, #640)',
      text: (cs, c) => c.uncheckedText,
      background: (cs, c) => cs.surfaceContainerLow,
    ),
```
  Dark list: the same three pairs, inserted after the `'cautionText on surface (product-details caution status text)'` pair.
  - `app_colors_ext_test.dart`: new group at the end of `main()`:

```dart
  group('AppColorsExt - unchecked tokens (#640)', () {
    test('grey never equals the safe green', () {
      for (final ext in [AppColorsExt.light(), AppColorsExt.dark()]) {
        expect(ext.uncheckedText, isNot(ext.safeText));
        expect(ext.uncheckedBackground, isNot(ext.safeBackground));
      }
    });

    test('copyWith and lerp carry the unchecked tokens', () {
      const override = Color(0xFF123456);
      final base = AppColorsExt.light();
      final copy = base.copyWith(uncheckedText: override);

      expect(copy.uncheckedText, override);
      expect(copy.uncheckedBackground, base.uncheckedBackground);
      expect(base.lerp(copy, 1.0).uncheckedText, override);
      expect(AppColorsExt.dark().uncheckedText, const Color(0xFFBDC1C6));
    });
  });
```

- [ ] **Step 2: Run, expect compile failure.** `env -C <repo>/app flutter test test/unit/theme/app_colors_contrast_test.dart test/unit/theme/app_colors_ext_test.dart` → FAIL (`uncheckedText` undefined).

- [ ] **Step 3: Implement** in `AppColorsExt`: add `uncheckedBackground` and `uncheckedText` right after `avoidBackground`/`avoidText` in every place they appear — constructor params, fields (doc: "Grey pair for a product nobody has checked: the 'לא נבדק' pill and its text (#640). Not a warning colour and never green."), `_light` (`0xFFF1F3F4` / `0xFF5F6368`), `_dark` (`0xFF2A2D30` / `0xFFBDC1C6`), `copyWith`, `lerp`. No deprecated `AppColors.*` static (new tokens are `context.colors` only).

- [ ] **Step 4: Run again.** Same command → PASS. Expected ratios ≈ light 5.4 / 5.7 / 5.5, dark 7.6 / 10.3 / 9.5; if any pair fails, darken (light) / lighten (dark) `uncheckedText` in steps of `0x08` per channel and re-run — do not change other tokens.

- [ ] **Step 5: Commit.** `git -C <repo> add app/lib/theme/app_colors.dart app/test/unit/theme/app_colors_contrast_test.dart app/test/unit/theme/app_colors_ext_test.dart`, then `git -C <repo> commit -m "feat(theme): grey unchecked status tokens, WCAG AA in light and dark (#640)" -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"`

---

### Task 3: `AllergenStatus.unchecked`, decided only by `UserProfile.verdictFor`

**Files:**
- Modify: `app/lib/models/allergen.dart`, `app/lib/models/product_verdict.dart`, `app/lib/models/user_profile.dart`, `app/lib/core/app_keys.dart` (doc only)
- Modify (tests): `app/test/unit/models/allergen_test.dart`, `app/test/unit/models/product_verdict_test.dart`, `app/test/unit/models/user_profile_test.dart`, `app/test/unit/utils/search_results_test.dart`

**Interfaces:**
- Consumes: `Product.verified` (Task 1).
- Produces: `enum AllergenStatus { safe, caution, avoid, unchecked }` (append; persisted by `.name`, so order does not matter); `const ProductVerdict.unchecked()` (status `unchecked`, `matchedAllergenNameHe == null`); `static const String ProductVerdict.uncheckedLabel = 'לא נבדק'`, `uncheckedContextText = 'המידע עוד לא אומת'`, `uncheckedPageNote = 'המידע עוד לא אומת. בדקו את התווית'`; `contextualText` returns `uncheckedContextText` for unchecked.

Note: after this task `lib/` widgets have non-exhaustive switches and do not compile; Tasks 4–5 fix them and the commit for Tasks 3–5 is at the end of Task 5. The model test files below import no widgets, so they run on their own.

- [ ] **Step 1: Write the failing tests.**
  - `allergen_test.dart`: rename the test to `'AllergenStatus enum has four values'`; `expect(AllergenStatus.values.length, 4);` and add `expect(AllergenStatus.values.contains(AllergenStatus.unchecked), true);`.
  - `product_verdict_test.dart`: in `'safe when no selected allergen matches'` add `verified: true` as the last `Product` argument. Add:

```dart
    test('unchecked when no selected allergen matches and nobody checked it '
        '(#640)', () {
      final p = Product(id: 'p', nameHe: 'חלווה', allergens: [
        _a('sesame', 'שומשום', 'contains'),
      ]);
      final v = profile.verdictFor(p);
      expect(v.status, AllergenStatus.unchecked);
      expect(v.matchedAllergenNameHe, isNull);
      expect(v.contextualText, 'המידע עוד לא אומת');
      expect(v.contextualText, isNot(contains('בטוח')));
    });

    test('warnings never depend on checking (#640)', () {
      for (final verified in [true, false]) {
        final avoid = Product(id: 'p', nameHe: 'x', allergens: [
          _a('peanut', 'בוטנים', 'contains'),
        ], verified: verified);
        final caution = Product(id: 'p', nameHe: 'x', allergens: [
          _a('milk', 'חלב', 'may_contain'),
        ], verified: verified);
        expect(profile.verdictFor(avoid).status, AllergenStatus.avoid);
        expect(profile.verdictFor(caution).status, AllergenStatus.caution);
      }
    });

    test('with no allergens selected, only a checked product is safe (#640)',
        () {
      const empty = UserProfile();
      expect(empty.statusFor(const Product(id: 'p', nameHe: 'x')),
          AllergenStatus.unchecked);
      expect(
          empty.statusFor(const Product(id: 'p', nameHe: 'x', verified: true)),
          AllergenStatus.safe);
    });
```
  In `'statusFor agrees with verdictFor'`, wrap the body in `for (final verified in [true, false])` and pass `verified: verified`. In the constructors group add:

```dart
    test('const unchecked carries no allergen (#640)', () {
      const v = ProductVerdict.unchecked();
      expect(v.status, AllergenStatus.unchecked);
      expect(v.matchedAllergenNameHe, isNull);
      expect(ProductVerdict.uncheckedLabel, 'לא נבדק');
      expect(ProductVerdict.uncheckedPageNote,
          'המידע עוד לא אומת. בדקו את התווית');
    });
```
  - `user_profile_test.dart` `ProductFilterLevel.allows` group: add `expect(level.allows(AllergenStatus.unchecked), true);` to `showAll` and `cautionAndAbove`, and `expect(level.allows(AllergenStatus.unchecked), false);` to `safeOnly`; rename the safeOnly test `'safeOnly admits only safe (hides unchecked, #640)'`.
  - `search_results_test.dart`: add `verified: true` as the last argument of the `caution`, `avoid` and `safe` products of the `productsVisibleTo` group (the `safe` literal becomes `Product(id: 'p1', nameHe: 'מים', verified: true)`). Add `final unchecked = Product(id: 'p4', nameHe: 'חלווה');` and:

```dart
    test('safeOnly hides an unchecked product; cautionAndAbove shows it (#640)',
        () {
      const safeOnly = UserProfile(
        selectedAllergenIds: {'a2'},
        productFilterLevel: ProductFilterLevel.safeOnly,
      );
      const cautionAndAbove = UserProfile(
        selectedAllergenIds: {'a2'},
        productFilterLevel: ProductFilterLevel.cautionAndAbove,
      );
      expect(safeOnly.statusFor(unchecked), AllergenStatus.unchecked);
      expect(productsVisibleTo(safeOnly, [safe, unchecked]), [safe]);
      expect(productsVisibleTo(cautionAndAbove, [safe, unchecked]),
          [safe, unchecked]);
    });
```

- [ ] **Step 2: Run, expect failure.** `env -C <repo>/app flutter test test/unit/models/allergen_test.dart test/unit/models/product_verdict_test.dart test/unit/models/user_profile_test.dart test/unit/utils/search_results_test.dart` → FAIL (`unchecked` undefined).

- [ ] **Step 3: Implement.**
  - `allergen.dart`: append `unchecked` with a doc comment: no selected allergen matched but nobody has checked the product (`Product.verified == false`), so it must not read as Safe (#640).
  - `product_verdict.dart`: add the `unchecked()` constructor and the three constants next to `safeContextText`; add the `AllergenStatus.unchecked => uncheckedContextText` arm. Update the class doc's §6.4 copy list.
  - `user_profile.dart` `verdictFor`: after the two loops, `return product.verified ? const ProductVerdict.safe() : const ProductVerdict.unchecked();` with the comment `// Warnings never depend on checking; only green does (#640).` Update its doc ("the only place that decides the verdict, including unchecked"). `ProductFilterLevel` docs: `safeOnly` "Show only checked, fully-safe products; hides caution, avoid and unchecked."; `cautionAndAbove` "...hide avoid; unchecked stays visible."
  - `app_keys.dart`: doc becomes ``/// [status] is an `AllergenStatus.name` (`safe` / `caution` / `avoid` / `unchecked`).``

- [ ] **Step 4: Run the four model files again.** Same command → PASS. (Do not run the full suite yet; widgets do not compile until Task 5.)

---

### Task 4: grey on `StatusBadge` and `ProductCard`

**Files:**
- Modify: `app/lib/widgets/status_badge.dart`, `app/lib/widgets/product_card.dart`
- Modify (tests): `app/test/widgets/widgets/status_badge_test.dart`, `app/test/widgets/widgets/product_card_test.dart`

**Interfaces:**
- Consumes: `AllergenStatus.unchecked`, `ProductVerdict.uncheckedLabel`, `context.colors.uncheckedBackground` / `uncheckedText`.

- [ ] **Step 1: Write the failing tests.**
  - `status_badge_test.dart` (add `import 'package:app/theme/app_colors.dart';`):

```dart
    testWidgets('displays grey "לא נבדק" with help icon for unchecked (#640)',
        (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: StatusBadge(status: AllergenStatus.unchecked)),
        ),
      );

      final colors = AppColorsExt.light();
      expect(find.text('לא נבדק'), findsOneWidget);
      expect(find.byIcon(Icons.help), findsOneWidget);
      expect(find.textContaining('בטוח'), findsNothing);
      expect(tester.widget<Text>(find.text('לא נבדק')).style!.color,
          colors.uncheckedText);
      final box = tester.widget<Container>(find
          .ancestor(of: find.text('לא נבדק'), matching: find.byType(Container))
          .first);
      expect((box.decoration! as BoxDecoration).color,
          colors.uncheckedBackground);
    });
```
  - `product_card_test.dart`: add `verified: true` as the last argument of **both** `safeProduct` literals (first group and dark group). Add a new group at the **end of the file** (after `'ProductCard dark mode'`):

```dart
  group('ProductCard unchecked (#640)', () {
    final unchecked = Product(
      id: 'prod-unchecked',
      nameHe: 'חלווה',
      brandNameHe: 'טרה',
      allergens: [
        ProductAllergen(
            allergenId: '99', allergenNameHe: 'לא רלוונטי', severity: 'contains'),
      ],
    );
    final uncheckedCaution = Product(
      id: 'prod-unchecked-caution',
      nameHe: 'עוגיות',
      allergens: [
        ProductAllergen(
            allergenId: '1', allergenNameHe: 'גלוטן', severity: 'may_contain'),
      ],
    );

    Widget rtl(Product p, Set<String> ids, {ThemeData? theme}) => MaterialApp(
          theme: theme,
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
              body: ProductCard(
                product: p,
                userProfile: UserProfile(selectedAllergenIds: ids),
              ),
            ),
          ),
        );

    testWidgets('no match on an unverified product is grey, never "בטוח"',
        (tester) async {
      await tester.pumpWidget(rtl(unchecked, {'1'}));
      final colors = AppColorsExt.light();

      expect(find.text('לא נבדק'), findsOneWidget);
      expect(find.byIcon(Icons.help), findsOneWidget);
      expect(find.byIcon(Icons.check_circle), findsNothing);
      expect(find.textContaining('בטוח'), findsNothing);
      expect(tester.widget<Text>(find.text('לא נבדק')).style!.color,
          colors.uncheckedText);
      final line = find.text('המידע עוד לא אומת');
      expect(line, findsOneWidget);
      expect(tester.widget<Text>(line).style!.color, colors.uncheckedText);
    });

    testWidgets('an unverified product still warns (caution)', (tester) async {
      await tester.pumpWidget(rtl(uncheckedCaution, {'1'}));
      expect(find.text('זהירות'), findsOneWidget);
      expect(find.text('חשש לגלוטן'), findsOneWidget);
      expect(find.text('לא נבדק'), findsNothing);
    });

    testWidgets('dark theme uses the dark unchecked token', (tester) async {
      await tester.pumpWidget(
          rtl(unchecked, {'1'}, theme: buildDarkAppTheme()));
      expect(tester.widget<Text>(find.text('לא נבדק')).style!.color,
          AppColorsExt.dark().uncheckedText);
    });
  });
```

- [ ] **Step 2: Implement.**
  - `StatusBadge`: arm `AllergenStatus.unchecked => (context.colors.uncheckedBackground, context.colors.uncheckedText, Icons.help, ProductVerdict.uncheckedLabel)` (import `../models/product_verdict.dart`).
  - `ProductCard`: add the `unchecked` case to `statusColor` (`uncheckedText`), `statusLabel` (`ProductVerdict.uncheckedLabel`), `statusIcon` (`Icons.help`) and `_contextualTextColor` (`uncheckedText`). Do not touch `_buildBrandRow` (#666).

- [ ] **Step 3:** Run after Task 5 (the test files import screens/widgets that compile only once `product_details.dart` is exhaustive): see Task 5 Step 4.

---

### Task 5: product page — grey pill + note, one verdict source, no "אלרגנים שנבדקו" when unverified

**Files:**
- Modify: `app/lib/screens/product_details.dart`
- Modify (tests): `app/test/widgets/screens/product_details_screen_test.dart`

**Interfaces:**
- Consumes: `UserProfile.statusFor`, `ProductVerdict.uncheckedLabel` / `uncheckedPageNote`, the Task 2 tokens.

- [ ] **Step 1: Write the failing tests.** In `product_details_screen_test.dart`:
  - `'safe: compact pill "בטוח" ...'`: add `verified: true` as the last argument of its `safeProduct`.
  - SF5 group: add `verified: true` as the last argument to the products of `'safe product with a catalog shows ...'` and `'caution product renders the monitored allergen chip'`.
  - In `group('status indicator')`, after the safe test:

```dart
      testWidgets('unchecked: grey pill "לא נבדק" + label note, never "בטוח" '
          '(#640)', (tester) async {
        final unchecked = Product(
          id: 'test-1',
          nameHe: 'מוצר שלא נבדק',
          allergens: [
            ProductAllergen(
              allergenId: '99',
              allergenNameHe: 'אלרגן אחר',
              severity: 'contains',
            ),
          ],
        );
        await tester.pumpWidget(createWidgetUnderTest(
          product: unchecked,
          profile: const UserProfile(
            selectedAllergenIds: {},
            hasCompletedOnboarding: true,
          ),
        ));

        final colors = AppColorsExt.light();
        const note = 'המידע עוד לא אומת. בדקו את התווית';
        expect(find.byKey(const ValueKey<String>('product.status.unchecked')),
            findsOneWidget);
        expect(find.text('לא נבדק'), findsOneWidget);
        expect(find.text(note), findsOneWidget);
        expect(find.byIcon(Icons.help), findsOneWidget);
        expect(find.textContaining('בטוח'), findsNothing);
        expect(tester.widget<Text>(find.text('לא נבדק')).style!.color,
            colors.uncheckedText);
        expect(tester.widget<Text>(find.text(note)).style!.color,
            colors.uncheckedText);
      });

      testWidgets('unchecked note wraps at 320 dp without overflow (#640)',
          (tester) async {
        tester.view.physicalSize = const Size(320, 915);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(createWidgetUnderTest(
          product: TestFixtures.createProduct(),
          profile: const UserProfile(hasCompletedOnboarding: true),
        ));

        expect(tester.takeException(), isNull);
        final rect =
            tester.getRect(find.text('המידע עוד לא אומת. בדקו את התווית'));
        expect(rect.left, greaterThanOrEqualTo(0));
        expect(rect.right, lessThanOrEqualTo(320));
      });

      testWidgets('an unverified caution product still shows "זהירות" (#640)',
          (tester) async {
        final cautionProduct = Product(
          id: 'test-2',
          nameHe: 'מוצר בדיקה',
          allergens: [
            ProductAllergen(
              allergenId: '1',
              allergenNameHe: 'גלוטן',
              severity: 'may_contain',
            ),
          ],
        );
        await tester.pumpWidget(createWidgetUnderTest(product: cautionProduct));
        expect(find.text('זהירות'), findsOneWidget);
        expect(find.text('לא נבדק'), findsNothing);
      });
```
  - In the SF5 group:

```dart
      testWidgets('section is hidden on an unchecked product (#640)',
          (tester) async {
        await tester.pumpWidget(createWidgetUnderTest(
          product: TestFixtures.createProduct(),
          profile: const UserProfile(
            selectedAllergenIds: {'3', '4'},
            hasCompletedOnboarding: true,
          ),
          allergenCatalog: TestFixtures.sampleAllergens,
        ));
        expect(find.text('אלרגנים שנבדקו'), findsNothing);
      });

      testWidgets('section is hidden on an unchecked caution product (#640)',
          (tester) async {
        final cautionProduct = Product(
          id: 'p-caution-unchecked',
          nameHe: 'מוצר',
          allergens: [
            ProductAllergen(
              allergenId: '3',
              allergenNameHe: 'ביצים',
              severity: 'may_contain',
            ),
          ],
        );
        await tester.pumpWidget(createWidgetUnderTest(
          product: cautionProduct,
          profile: const UserProfile(
            selectedAllergenIds: {'3'},
            hasCompletedOnboarding: true,
          ),
          allergenCatalog: TestFixtures.sampleAllergens,
        ));
        expect(find.text('זהירות'), findsOneWidget);
        expect(find.text('אלרגנים שנבדקו'), findsNothing);
      });
```

- [ ] **Step 2: Implement in `product_details.dart`.**
  - Delete `_computeStatus`. In `build`, `final status = userProfile.statusFor(product);` (the only verdict source) and pass `status` to `_monitoredAllergens(status)` and `_buildIngredientsSection(status)`; drop their own status computation.
  - `_monitoredAllergens(AllergenStatus status)`: return `const []` when the catalog is empty, `!product.verified`, or `status == AllergenStatus.avoid`. Doc: the heading claims a check, so it appears only on a verified product (#640).
  - `_buildStatusIndicator`: the record switch gains a text colour: `(label, adjacent, adjacentColor)`; safe → `('בטוח', 'ללא אלרגנים עבורך', appColors.safeText)`, caution → `('זהירות', 'עלול להכיל אלרגנים', appColors.cautionText)`, unchecked → `(ProductVerdict.uncheckedLabel, ProductVerdict.uncheckedPageNote, appColors.uncheckedText)`, avoid stays the unreachable arm. Use `adjacentColor` for the adjacent `Text` (it stays in its `Flexible`, so it wraps).
  - `_highlightIngredients`: return the plain span unless `status` is `avoid` or `caution`.
  - `_StatusPill`: arm `AllergenStatus.unchecked => (appColors.uncheckedBackground, appColors.uncheckedText, Icons.help)`; update its doc ("Safe/caution/unchecked variants").
  - Do not touch the brand row (#666).

- [ ] **Step 3: Analyze lib.** `env -C <repo>/app flutter analyze lib` → `No issues found!`

- [ ] **Step 4: Run Tasks 4–5 tests.** `env -C <repo>/app flutter test test/widgets/widgets/status_badge_test.dart test/widgets/widgets/product_card_test.dart test/widgets/screens/product_details_screen_test.dart` → all PASS.

- [ ] **Step 5: Commit Tasks 3–5.**
  - `git -C <repo> add app/lib/models/allergen.dart app/lib/models/product_verdict.dart app/lib/models/user_profile.dart app/lib/core/app_keys.dart app/lib/widgets/status_badge.dart app/lib/widgets/product_card.dart app/lib/screens/product_details.dart app/test/unit/models/allergen_test.dart app/test/unit/models/product_verdict_test.dart app/test/unit/models/user_profile_test.dart app/test/unit/utils/search_results_test.dart app/test/widgets/widgets/status_badge_test.dart app/test/widgets/widgets/product_card_test.dart app/test/widgets/screens/product_details_screen_test.dart`
  - `git -C <repo> commit -m "fix(safety): products nobody checked show grey 'לא נבדק', never green (#640)" -m "AllergenStatus gains unchecked; UserProfile.verdictFor is the only place that decides it, ProductDetailsScreen._computeStatus is gone." -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"`

---

### Task 6: existing fixtures, scan history, and the never-"בטוח" proof

**Files:**
- Create: `app/test/widgets/unchecked_never_safe_test.dart`
- Modify (tests): `app/test/helpers/test_fixtures.dart` (`createProduct` only), `app/test/widgets/e2e_keys_test.dart`, `app/test/search_test.dart`, `app/test/integration/user_flows_test.dart`, `app/test/unit/services/product_service_barcode_test.dart`, `app/test/unit/services/scan_history_service_test.dart`, `app/test/a11y/ux_fixtures.dart`

- [ ] **Step 1: Update fixtures that mean "checked".** Each `verified: true` goes last in its literal:
  - `test_fixtures.dart` `createProduct`: new optional param `bool verified = false`, forwarded as the last `Product` argument. Do not touch `sampleProduct` (#666 edits it; it is an avoid product anyway).
  - `e2e_keys_test.dart` (~line 216): `TestFixtures.createProduct(verified: true)` for the `'safe'` key; after its `expect`, pump `TestFixtures.createProduct()` the same way and `expect(k(AppKeys.productStatus('unchecked')), findsOneWidget);`.
  - `search_test.dart`: `testProduct` gets `verified: true` after its `allergens` list.
  - `user_flows_test.dart`: `verified: true` on the products of `'Product details shows safe status when no matching allergens'` and `'Product card shows safe badge when no matching allergens'`.
  - `product_service_barcode_test.dart`: in `'a scanned product is Avoid / Caution / Safe against the profile'`, rename to `'a scanned product is Avoid / Caution / Unchecked against the profile'` and change the last line to `expect(_statusFor({'sesame'}, product), AllergenStatus.unchecked);` with the comment `// The row has no verified column, so no match is "not checked" (#640).` Edit nothing else in this file (#666).
  - `ux_fixtures.dart`: `verified: true` on `safeProduct` and `cautionProduct` (they back the product-details-safe / -caution UX screens).

- [ ] **Step 2: Scan history tests** in `scan_history_service_test.dart`. Give `_product` an optional `bool verified = false` forwarded to `Product`. Add to the `ScanHistoryService` group:

```dart
    test('stores unchecked for an unverified product with no match (#640)',
        () async {
      await ScanHistoryService.record(_product('a'), emptyProfile);
      await ScanHistoryService.record(
          _product('b', verified: true), emptyProfile);

      final byId = {
        for (final e in await ScanHistoryService.recentScans())
          e.productId: e.status,
      };
      expect(byId, {'a': AllergenStatus.unchecked, 'b': AllergenStatus.safe});
    });
```
  And a new group before `'ScanHistoryEntry.relativeTime'`:

```dart
  group('ScanHistoryEntry status persistence (#640)', () {
    Map<String, dynamic> json(Object? status) => {
          'product_id': 'p',
          'name_he': 'מוצר',
          'status': status,
          'scanned_at': '2026-01-01T12:00:00.000Z',
        };

    test('unchecked round-trips', () {
      final entry = ScanHistoryEntry(
        productId: 'p',
        nameHe: 'מוצר',
        status: AllergenStatus.unchecked,
        scannedAt: DateTime.utc(2026, 1, 1, 12),
      );
      expect(entry.toJson()['status'], 'unchecked');
      expect(ScanHistoryEntry.fromJson(entry.toJson()).status,
          AllergenStatus.unchecked);
    });

    test('an unknown stored status still falls back to avoid', () {
      expect(ScanHistoryEntry.fromJson(json('under_review')).status,
          AllergenStatus.avoid);
      expect(ScanHistoryEntry.fromJson(json(null)).status,
          AllergenStatus.avoid);
    });
  });
```
  (import `package:app/models/scan_history_entry.dart`). No production change: `ScanHistoryEntry` persists `status.name` and reads it back with the avoid fallback.

- [ ] **Step 3: Write `unchecked_never_safe_test.dart`** — the AC "a test proves an unverified product never renders בטוח on any of these surfaces". RTL only, light and dark themes:

```dart
/// #640: a product nobody has checked never says "בטוח" — not on the product
/// card (search results), the product page, or the StatusBadge used by the
/// home feed, the Scan tab's recent row and scan history.
void main() {
  final unverified = Product(
    id: 'p-unverified',
    nameHe: 'חלווה',
    brandNameHe: 'טרה',
    ingredients: 'טחינה, סוכר',
    isKosher: true,
    allergens: [
      ProductAllergen(
          allergenId: 'sesame', allergenNameHe: 'שומשום', severity: 'contains'),
    ],
  );
  const profiles = <String, UserProfile>{
    'no allergens selected': UserProfile(hasCompletedOnboarding: true),
    'non-matching allergens': UserProfile(
        selectedAllergenIds: {'peanut', 'milk'}, hasCompletedOnboarding: true),
  };
  final themes = <String, ThemeData Function()>{
    'light': buildAppTheme,
    'dark': buildDarkAppTheme,
  };

  setUp(() => SharedPreferences.setMockInitialValues({}));

  Widget host(ThemeData theme, Widget child) => MaterialApp(
        theme: theme,
        home: Directionality(textDirection: TextDirection.rtl, child: child),
      );

  for (final MapEntry(key: who, value: profile) in profiles.entries) {
    for (final MapEntry(key: themeName, value: theme) in themes.entries) {
      testWidgets('$who, $themeName: product card', (tester) async {
        await tester.pumpWidget(host(theme(),
            Scaffold(body: ProductCard(product: unverified, userProfile: profile))));
        expect(find.text('לא נבדק'), findsOneWidget);
        expect(find.textContaining('בטוח'), findsNothing);
      });

      testWidgets('$who, $themeName: product page', (tester) async {
        await tester.pumpWidget(host(theme(),
            ProductDetailsScreen(product: unverified, userProfile: profile)));
        await tester.pump();
        expect(find.text('לא נבדק'), findsOneWidget);
        expect(find.textContaining('בטוח'), findsNothing);
      });

      testWidgets('$who, $themeName: recorded scan badge', (tester) async {
        await ScanHistoryService.record(unverified, profile);
        final entry = (await ScanHistoryService.recentScans()).single;
        await tester.pumpWidget(
            host(theme(), Scaffold(body: StatusBadge(status: entry.status))));
        expect(entry.status, AllergenStatus.unchecked);
        expect(find.text('לא נבדק'), findsOneWidget);
        expect(find.textContaining('בטוח'), findsNothing);
      });
    }
  }
}
```
  If `ScanHistoryService.record` inside `testWidgets` hangs on SharedPreferences, wrap the two awaits in `tester.runAsync(() async { ... })`.

- [ ] **Step 4: Run the whole non-golden suite.** `env -C <repo>/app flutter test --exclude-tags golden` → all PASS. Decision rule for any other failure: a test that builds its own `Product` and expects Safe/"בטוח"/`AllergenStatus.safe`/`product.status.safe`/"אלרגנים שנבדקו" gets `verified: true` as the last argument (it meant a checked product); anything else is a real regression — stop and use superpowers:systematic-debugging, never weaken an assertion.

- [ ] **Step 5: Commit.** `git -C <repo> add app/test` then `git -C <repo> commit -m "test(safety): checked fixtures are verified; no surface renders 'בטוח' for an unchecked product (#640)" -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"`

---

### Task 7: goldens — checked fixtures, new unchecked product page

**Files:**
- Modify: `app/test/goldens/support/golden_fixtures.dart`, `app/test/goldens/product_details_golden_test.dart`, `docs/testing/goldens.md`
- Create: `app/test/goldens/images/product_details__unchecked__{light,dark}__{phone,wide}.png` (4 files)

- [ ] **Step 1: Check the toolchain.** `env -C <repo>/app flutter --version` → must say `Flutter 3.47.7` on Linux; otherwise STOP the golden part and report.

- [ ] **Step 2: Fixtures.** In `golden_fixtures.dart` add `verified: true` as the last argument of `safeProduct`, `cautionProduct` and `avoidProduct` (after their `allergens` lists). After `avoidProduct`, add (no `brandTrustScore`, no image, no emoji):

```dart
  /// Nobody has checked it (`verified` false) and none of [activeUser]'s
  /// allergens match: grey "לא נבדק", never green (#640).
  static final Product uncheckedProduct = Product(
    id: 'p-unchecked',
    nameHe: 'משקה סויה Alpro Soya ללא תוספת סוכר',
    barcode: '7290000000042',
    brandNameHe: 'Alpro',
    ingredients: 'מים, פולי סויה (8%), סידן, מלח ים',
    allergens: <ProductAllergen>[
      ProductAllergen(
        allergenId: 'a-soy',
        allergenNameHe: 'סויה',
        severity: 'contains',
      ),
    ],
  );
```
  In `product_details_golden_test.dart` add `AllergenStatus.unchecked: GoldenFixtures.uncheckedProduct,` to the map (full `GoldenVariant.matrix`: at launch most products are unchecked, so it is a primary state). Update the file doc comment: "...each verdict state, including the #640 unchecked state (spec `product-details-safe.md` §5 'Unchecked state')".

- [ ] **Step 3: Run all goldens to see exactly what fails.** `env -C <repo>/app flutter test --tags golden`
  Expected: only the 4 `product details unchecked ...` goldens fail (no baseline); the new `fixture p-unchecked resolves to unchecked` check passes; every other golden passes (fixtures now verified, so home/search-scan/scan-history/favorites/active-search render as before). Any other failure → inspect `app/test/goldens/failures/` and fix the cause; do not regenerate it.

- [ ] **Step 4: Generate the new baselines.** `env -C <repo>/app flutter test --update-goldens test/goldens/product_details_golden_test.dart`

- [ ] **Step 5: Check only 4 new PNGs appeared.** `git -C <repo> status --porcelain app/test/goldens/images` → exactly 4 `??` lines `product_details__unchecked__{light,dark}__{phone,wide}.png`. If an existing `product_details__*` PNG shows `M`, run `git -C <repo> checkout -- <that file>` and re-run `env -C <repo>/app flutter test test/goldens/product_details_golden_test.dart`; it must pass (encoder noise), otherwise investigate. Open one new phone image with the Read tool and confirm: grey "לא נבדק" pill with `help` icon and the note, no "אלרגנים שנבדקו" section, soy chip in the display style.

- [ ] **Step 6: Re-run goldens.** `env -C <repo>/app flutter test --tags golden` → all PASS; note the reported test count (expected 210).

- [ ] **Step 7: `docs/testing/goldens.md`.** "Inventory (202)" → "Inventory (206)"; "Pilots (#436, 28):" → "Pilots (#436, 28; #640 added 4):"; Product details entry → `(product_details_golden_test.dart, 16): product_details__{safe,caution,avoid,unchecked}__{light,dark}__{phone,wide}` (unchecked added by #640) and "4 non-golden `fixture … resolves to …` checks"; last line → "`flutter test --tags golden` therefore reports 210 tests (206 goldens + 4 fixture checks)." If Step 6 reported a different total, write the reported numbers.

- [ ] **Step 8: Commit.** `git -C <repo> add app/test/goldens docs/testing/goldens.md` then `git -C <repo> commit -m "test(goldens): product details unchecked state (#640)" -m "New: product_details__unchecked__{light,dark}__{phone,wide}. Existing goldens unchanged (fixtures marked verified)." -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"`

---

### Task 8: E2E fixtures and suites

Seeding already writes `verified` from the fixture (`app/tool/e2e_seed/seed_plan.dart`), so the manifest is the only change for the seed.

**Files:**
- Modify: `app/integration_test/support/fixtures/e2e_fixture_data.dart`, `app/integration_test/support/fixtures/e2e_fixtures.dart`, `app/integration_test/support/pages/search_page.dart`, `app/integration_test/support/pages/product_details_page.dart`, `app/integration_test/support/suite_b/suite_b_shots.dart`, `app/integration_test/suite_b_test.dart`
- Modify (tests): `app/test/e2e_fixtures/e2e_fixtures_test.dart`, `app/test/e2e_fixtures/suite_b_manifest_test.dart`
- Modify (docs): `docs/testing/e2e-suites.md` (§9), `scripts/README.md` (products table)

- [ ] **Step 1: Failing manifest tests.**
  - `e2e_fixtures_test.dart`: replace `'noAllergens and fresh see every product as safe'` with:

```dart
    test('noAllergens and fresh see checked products as safe and the '
        'unverified one as unchecked (#640)', () {
      for (final p in E2eProducts.all) {
        final expected =
            p.verified ? FixtureStatus.safe : FixtureStatus.unchecked;
        expect(E2ePersona.noAllergens.expectedStatus(p), expected,
            reason: p.key);
        expect(E2ePersona.fresh.expectedStatus(p), expected, reason: p.key);
      }
    });

    test('only checked fixtures are declared safe (#640)', () {
      for (final p in E2eProducts.all) {
        if (p.expectedWithPeanutMilk == FixtureStatus.safe) {
          expect(p.verified, isTrue, reason: p.key);
        }
        if (p.expectedWithPeanutMilk == FixtureStatus.unchecked) {
          expect(p.verified, isFalse, reason: p.key);
        }
      }
      expect(E2eProducts.all.where((p) => !p.verified).map((p) => p.key),
          ['unverified']);
    });
```
  and add `expect(s(E2eProducts.unverified), FixtureStatus.unchecked);` to `'peanutMilk verdicts match the #428 AC table'`.
  - `suite_b_manifest_test.dart`: `FixtureStatus.values.toSet()` → `{FixtureStatus.safe, FixtureStatus.caution, FixtureStatus.avoid}`; the case-coverage range `i <= 15` → `i <= 16`.

- [ ] **Step 2: Run, expect failure.** `env -C <repo>/app flutter test test/e2e_fixtures` → FAIL (`FixtureStatus.unchecked` undefined).

- [ ] **Step 3: Implement the manifest.**
  - `e2e_fixture_data.dart`: `enum FixtureStatus { safe, caution, avoid, unchecked }` (doc: "mirrors `AllergenStatus`; `unchecked` = no match on an unverified product, #640"). Add `verified: true,` to every product **except** `unverified` (noAllergens already has it), placed right before `expectedWithPeanutMilk:` in each literal, including the `searchSeries` generator. `unverified`: `expectedWithPeanutMilk: FixtureStatus.unchecked` and doc "AC: unverified product: grey 'לא נבדק' for any persona it does not warn (#640)". Do not edit the brand comments (#666).
  - `e2e_fixtures.dart`: `expectedStatusFor` empty-set branch → `return product.verified ? FixtureStatus.safe : FixtureStatus.unchecked;` (update its doc); `appStatus` gains `FixtureStatus.unchecked => AllergenStatus.unchecked`; `toProduct()` adds `verified: verified,` as the **last** argument (after `allergens: [...]`).
  - `search_page.dart`: `pillLabels` adds `AllergenStatus.unchecked: 'לא נבדק'`; `_anyPillLabel` adds `'לא נבדק'`; `statusToken` adds `AllergenStatus.unchecked => colors.uncheckedText`.
  - `product_details_page.dart`: `static const uncheckedAdjacent = 'המידע עוד לא אומת. בדקו את התווית';` next to `cautionAdjacent`; `expectPill` arm `AllergenStatus.unchecked => (colors.uncheckedText, colors.uncheckedBackground, uncheckedAdjacent)`.
  - `suite_b_shots.dart`: after `src15Recovered` define

```dart
  static const src16Unchecked = E2eShot(
    id: 'SRC-16-unchecked',
    screen: 'product-details-safe',
    description: 'Unverified product: grey "לא נבדק", no checked allergens',
  );
```
  and add it to `all` after `src15Recovered`.
  - `suite_b_test.dart`: SRC-05 `hasLength(3)` → `hasLength(AllergenStatus.values.length)` and its name "…in distinct colours" stays. In `group('Product details')`, after the `'SRC-12 with no allergens selected even the every-allergen product is Safe'` test:

```dart
    testWidgets(
        'SRC-16 a product nobody has checked is grey "לא נבדק", never Safe '
        '(#640)', (tester) async {
      const p = E2eProducts.unverified;
      expect(p.verified, isFalse);
      expect(persona.expectedStatus(p), FixtureStatus.unchecked);
      final d = await _openDetails(tester, persona, p);

      _expectOnlyStatus(d, AllergenStatus.unchecked);
      d.expectPill(AllergenStatus.unchecked);
      expect(d.text(ProductDetailsPage.checkedHeading), findsNothing);
      expect(
        find.descendant(of: d.screen, matching: find.textContaining('בטוח')),
        findsNothing,
      );
      await takeShot(tester, SuiteBShots.src16Unchecked);
    });
```
  Also update the header comment item 2 to "…otherwise Safe if the product is verified, else Unchecked (#640)."

- [ ] **Step 4: Run.** `env -C <repo>/app flutter test test/e2e_fixtures test/tool` → PASS.

- [ ] **Step 5: Analyze the integration code.** `env -C <repo>/app flutter analyze integration_test` → `No issues found!` (the E2E suites themselves are not run locally: the runner resets the Supabase stack and needs Chrome/an emulator; CI runs them via the `run-e2e` label in A8).

- [ ] **Step 6: Docs.**
  - `docs/testing/e2e-suites.md` §9: SRC-05 row "…the three tokens are distinct" → "…the status tokens are distinct"; add after the SRC-15 row: `| SRC-16 | \`peanutMilkShowAll\` | Unverified product (\`unverified\`): row and details show the grey \`לא נבדק\` pill (\`uncheckedText\` / \`uncheckedBackground\`) with \`המידע עוד לא אומת. בדקו את התווית\`; no \`אלרגנים שנבדקו\`; no \`בטוח\` anywhere (#640) | run |`. In the intro sentence after "The status rule…" if present, add "Safe needs a verified product; otherwise the verdict is Unchecked (#640)."
  - `scripts/README.md` products section: after the sentence ending "Verdict = what the `peanutMilk` persona sees." add "Every product except `unverified` is seeded `verified: true`: only a checked product can be Safe (#640)."; the `unverified` row's Verdict `Safe` → `Unchecked`, Purpose → `unverified product: grey "לא נבדק"`. Do not touch the brands table (#666).

- [ ] **Step 7: Commit.** `git -C <repo> add app/integration_test app/test/e2e_fixtures docs/testing/e2e-suites.md scripts/README.md` then `git -C <repo> commit -m "test(e2e): checked fixtures seeded verified; SRC-16 unchecked product is grey (#640)" -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"`

---

### Task 9: specs, glossary, DD-20 and the status table (A6)

**Files:** `docs/superpowers/specs/2026-05-19-stitch-screens/_components-glossary.md`, `_design-decisions.md`, `product-details-safe.md`, `active-search-results.md`, `index.md`

In the replacement strings below, `\`` stands for a literal backtick in the target file (the backslash is not written).

DD-20 is the next free number: master ends at DD-19 and no open PR (#666, #665, #667, #664, #622, #396) adds a `DD-` entry. Re-check before committing: `git -C <repo> fetch origin`, then `git -C <repo> grep -n "## DD-20" origin/master -- docs`; for each open PR, `gh pr diff <n> --repo Maortz/allergy-detector` and look for `DD-20`. If taken, use the next free number everywhere below.

- [ ] **Step 1: Glossary `#status-pill`** (not the product-row section, which #666 edits):
  - Variant table: add row `| Unchecked / לא נבדק (#640) | uncheckedBackground (light #F1F3F4, dark #2A2D30) | \`help\` | uncheckedText | "לא נבדק" | uncheckedText (light #5F6368, dark #BDC1C6) | \`context.colors.uncheckedBackground\` / \`uncheckedText\` |`.
  - "Label copy is FIXED": the list becomes "בטוח" / "זהירות" / "להימנע" / "לא נבדק".
  - Props comment: `// safe | caution | avoid | unchecked`.
  - New subsection after "Label copy is FIXED": `### Unchecked state (see _design-decisions.md#dd-20)` — a product nobody has checked (`products.verified = false`) with no matching selected allergen; red and orange never depend on checking; contextual row text "המידע עוד לא אומת"; product-page adjacent text "המידע עוד לא אומת. בדקו את התווית"; the "safe only" filter hides it; decided only by `UserProfile.verdictFor`.
- [ ] **Step 2: `_design-decisions.md`**: in DD-3's CHOSEN add "(extended to a fourth label, לא נבדק, by DD-20)". Append before the closing `---`:

```markdown
## DD-20 · Unchecked verdict ("לא נבדק")

- **Element:** product safety verdict (status-pill, product-details status indicator, StatusBadge).
- **Conflict:** the verdict had three states; an unchecked product with no matching allergen showed green "בטוח" exactly like a checked one (issue #640).
- **CHOSEN:** a fourth state, `AllergenStatus.unchecked`, grey pill "לא נבדק" (`help` icon, `uncheckedBackground` / `uncheckedText`). Green needs `products.verified = true`; red and orange never depend on checking. A missing `verified` counts as not checked. "Safe only" hides unchecked products. "אלרגנים שנבדקו" never appears on an unverified product. Copy is a draft (community-verification design §8).
- **Rationale:** in an allergy app a product with possibly missing allergens must not look checked (community-verification design §4.1).
- **Date:** 2026-12-25.
```
- [ ] **Step 3: `product-details-safe.md`**: insert `### Unchecked state (#640, DD-20)` right before `### Relationship to the Avoid screen`: trigger (no contains/may_contain match and `product.verified == false`), visual (grey compact pill "לא נבדק" + adjacent text "המידע עוד לא אומת. בדקו את התווית" in `uncheckedText`, no "אלרגנים שנבדקו" section, no ingredient highlighting, detected-allergen chips unchanged), and that caution/avoid on an unverified product render exactly as on a verified one except that the "אלרגנים שנבדקו" section is hidden. Do not edit the identity block (#666).
- [ ] **Step 4: `active-search-results.md` §6.4**: the verdict line becomes "`containsMatch` → **Avoid**; else `mayContainMatch` → **Caution**; else `product.verified` → **Safe**, otherwise **Unchecked** (DD-20)", and `detailText` adds "if Unchecked → "המידע עוד לא אומת"".
- [ ] **Step 5: `index.md` (A6)** — change only these three cells (V-Spec column; Code stays ✓, V-Art unchanged):
  - Row 3: replace `was Material \`titleLarge\` in primary) | ⚠ (DD-4)` with `was Material \`titleLarge\` in primary; 2026-12-25 #640: an unverified product with no matched allergen shows the grey DD-20 pill "לא נבדק" and the row text "המידע עוד לא אומת", never green; \`ProductService\` / \`SearchCache\` carry \`products.verified\` (missing = not checked); "safe only" hides it) | ⚠ (DD-4)`.
  - Row 4: replace `goldens regenerated) | ✓ (V-Art 2026-06-15, #208: Batch H landed — compact safe status pill` with `goldens regenerated; 2026-12-25 #640: fourth state Unchecked (DD-20) — grey pill "לא נבדק" + "המידע עוד לא אומת. בדקו את התווית" when \`products.verified\` is false and nothing matched; "אלרגנים שנבדקו" only on verified products; \`_computeStatus\` removed (\`UserProfile.verdictFor\` decides); goldens \`product_details__unchecked__*\` added) | ✓ (V-Art 2026-06-15, #208: Batch H landed — compact safe status pill`.
  - `product-details-caution`: replace `goldens regenerated) | ✓ (V-Art 2026-06-15, #208: Batch H landed — caution status pill` with `goldens regenerated; 2026-12-25 #640: an unverified caution product keeps the caution pill but hides "אלרגנים שנבדקו", see row 4) | ✓ (V-Art 2026-06-15, #208: Batch H landed — caution status pill`.
- [ ] **Step 6: Path check.** `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs` → prints nothing.
- [ ] **Step 7: Commit.** `git -C <repo> add docs/superpowers/specs/2026-05-19-stitch-screens` then `git -C <repo> commit -m "docs(specs): unchecked verdict DD-20 in glossary, product details, active search (#640)" -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"`

---

### Task 10: full verification

Each is one command; all must pass before A7.

- [ ] `env -C <repo>/app flutter pub get` → exits 0.
- [ ] `env -C <repo>/app flutter analyze lib test` → `No issues found!`
- [ ] `env -C <repo>/app flutter analyze` → no errors or warnings (CI runs this with `--no-fatal-infos`; it also covers `integration_test/`).
- [ ] `env -C <repo>/app flutter test` → all green, goldens included (Linux + 3.47.7).
- [ ] `env -C <repo>/app flutter test --tags golden` → all green.
- [ ] `git -C <repo> grep -n "brandTrustScore" -- app/test/widgets/unchecked_never_safe_test.dart app/test/unit/services/product_service_verified_test.dart app/test/unit/services/search_cache_verified_test.dart` → prints nothing (rule 1).
- [ ] `git -C <repo> grep -n "_computeStatus" -- app/lib` → prints nothing.
- [ ] Optional debug-only smoke: no release builds. (No device step is required; widget tests and goldens cover all three surfaces.)

---

### A7: drift check

- [ ] `git -C <repo> fetch origin`
- [ ] `git -C <repo> log origin/master..HEAD --oneline` → only the commits of Tasks 1–9. Any commit you did not make → STOP, release the claim (`gh issue edit 640 --repo Maortz/allergy-detector --remove-label agent-in-progress`) and return `STOPPED foreign commits on branch`.
- [ ] If `origin/master` moved (for example #666 merged): `git -C <repo> rebase origin/master`; resolve conflicts per the merge-conflict rules above (drop every `brandTrustScore` line, keep `verified` lines, keep both index.md notes), then re-run Task 10.

### A8: push and PR

- [ ] `git -C <repo> push -u origin agent/issue-640-unchecked-grey-status`
- [ ] `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-640-unchecked-grey-status --title "fix(safety): products nobody has checked show grey 'לא נבדק', never green (#640)" --body-file <file>` where the body file (written with the Write tool to the session scratchpad, not the repo) contains:
  - `Closes #640`
  - Summary: `Product.verified` mapped in every `ProductService` lookup and `SearchCache` (missing = not checked); `AllergenStatus.unchecked` decided only by `UserProfile.verdictFor` (`_computeStatus` removed); grey "לא נבדק" on `ProductCard`, product page (+ "המידע עוד לא אומת. בדקו את התווית") and `StatusBadge`; "אלרגנים שנבדקו" only on verified products; "safe only" hides unchecked; scan history stores/reads `unchecked`, unknown still → avoid; new `uncheckedBackground` / `uncheckedText` tokens pinned AA light + dark; DD-20 + glossary + specs; E2E fixtures seeded `verified: true` except `unverified`, new SRC-16.
  - Results: the exact outcome lines of `flutter analyze lib test`, `flutter analyze`, `flutter test` (pass count), `flutter test --tags golden` (pass count). No release build was run (debug-only policy).
  - Goldens: new `product_details__unchecked__{light,dark}__{phone,wide}.png`; no existing golden changed.
  - Conflict note: overlaps #666 (#642) in `product.dart`, `search_cache.dart`, `product_card.dart`, `product_details.dart`, fixtures and index.md rows 3/4/caution; whichever merges second rebases (drop `brandTrustScore`, keep `verified`, keep both index notes).
  - Last line: `🤖 Generated with [Claude Code](https://claude.com/claude-code)`
- [ ] `gh pr edit <number> --repo Maortz/allergy-detector --add-label run-e2e` (runs the non-blocking goldens + web/Android E2E jobs, including SRC-16, in CI).

### A9: hand back the issue

- [ ] `gh issue comment 640 --repo Maortz/allergy-detector --body "PR opened: <PR url>. Unverified products with no matching allergen now show grey 'לא נבדק' on the card, the product page and StatusBadge; warnings are unchanged. Hebrew copy is the draft from the design notes."`
- [ ] `gh issue edit 640 --repo Maortz/allergy-detector --remove-label agent-in-progress`
