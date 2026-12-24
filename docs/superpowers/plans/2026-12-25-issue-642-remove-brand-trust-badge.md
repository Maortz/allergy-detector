# Issue #642: Remove the brand-trust check mark from products — Implementation Plan

> **For agentic workers:** execute this plan inline, task by task, with
> superpowers:executing-plans. Do NOT spawn sub-agents. Steps use checkbox
> (`- [ ]`) syntax. Run ONE shell command per tool call (no `&&` chaining).
> `<repo>` stands for the repository root (your checkout). Substitute your real
> path when you run a command, but never write it into anything committed or
> published (code, docs, commit messages, PR body, issue comments).

**Goal:** Products no longer show a ✓ (`Icons.verified`) next to the brand name, on `ProductCard` (search results) or on `ProductDetailsScreen`; `brandTrustScore` leaves the app's `Product` model, `ProductService` and `SearchCache`.

**Architecture:** The ✓ was drawn when `brands.trust_score >= 0.7`. It reads as "this product was checked", but nothing checked the product (community-verification design §2, decision D9: company trust is separate and later, #637). Remove the two UI branches, then remove the now-unused field end to end: the model, the three PostgREST selects (`brands(name_he, trust_score)` → `brands(name_he)`), the `addProduct` RPC-row mapping, and the search cache payload. The database is untouched (see "Database decision").

**Tech Stack:** Flutter 3.47.7 / Dart 3.13, `flutter_test`, `supabase_flutter` (PostgREST), `shared_preferences`, golden tests (`app/test/goldens/`, tag `golden`).

**Spec:**
- Issue #642 (`gh issue view 642 --repo Maortz/allergy-detector`) — acceptance criteria are the spec.
- `docs/superpowers/specs/2026-12-24-community-verification-design.md` §2 (the ✓ comes from `brands.trust_score >= 0.7`), §3 D9, §6 Wave 1 row A3.
- `docs/superpowers/specs/2026-05-19-stitch-screens/product-details-safe.md` §2 "Product identity block"; `_components-glossary.md` `#product-row`; `admin-trusted-brands.md` §6.1.
- #500 (a long brand stays one ellipsized line) must keep holding.

**Branch:** `agent/issue-642-remove-brand-trust-badge` already exists (A3 done, created from up-to-date `master`). Execution starts at Task 1. This plan file is committed with the change (in the Task 1 commit).

## Global Constraints

- All UI text stays Hebrew; RTL-first. Tests are RTL only — never add LTR variants.
- Business logic stays out of widgets; widgets only drop a branch here.
- Use `AppColors`/`AppTypography`/`AppSpacing` for anything new. The brand `Text` styles in `ProductCard` (`fontSize: 13`) and `ProductDetailsScreen` (`AppTypography.bodyMd`) are kept as they are: restyling would change goldens outside this issue's scope.
- `const` constructors wherever possible; nothing new to dispose (no controllers are added).
- **Database decision:** `brands.trust_score` (column), `supabase/migrations/*`, the `add_product_with_allergens` RPC (which still returns `brand_trust_score`), the admin brands screen, `BrandService`/`Brand`, `BrandCard`, and the brand inserts that write `'trust_score': 0.5` all stay unchanged. The issue says "the database column and the admin brands screen stay as they are"; the column also backs E2E fixtures (`E2eBrands.*.trustScore`, `tool/e2e_seed`) and Suite C RLS tests (`SuiteCDb.brandTrustScore`). Only one comment line in `supabase/schema.sql` changes (Task 5), because it calls the column the "product verified badge".
- `SuiteCDb.brandTrustScore(String)` in `app/integration_test/support/suite_c/suite_c_db.dart` is a DB helper with the same name, not the model field. Do not touch it.
- Commit footer on every commit: `Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>`.
- Never `pumpAndSettle` in `search_scan_screen_test.dart` (not touched here). Goldens only through `pumpGolden`.

## Review Focus

1. **A search/barcode cache entry written before this change** (it carries `"brand_trust_score": 4`) must still load, not throw. Test: Task 3 `an entry saved before #642 with a brand trust score still loads`.
2. **A long brand at 320 dp on a search-result row** must stay one ellipsized line with no overflow, now that the badge is gone (#500). Test: Task 1 `a long brand stays on one ellipsized line at 320 dp`.
3. **A product with no brand** must render a card without error and without any mark. Test: Task 1 `a product without a brand renders no brand mark`.
4. **The safe status pill's `check_circle`** must survive: only `Icons.verified` goes. Pinned by the existing `shows "בטוח" status when no allergens match` (expects `Icons.check_circle` `findsOneWidget`), which must stay green in Task 1.
5. **`addProduct`** must still map the RPC row, which still returns `brand_trust_score`. Pinned by the updated `maps the flat add_product_with_allergens RPC row shape` (Task 3), which keeps the key in its input row.

## Shared hotspot files (checked 2026-12-25)

Open PRs: #665, #664, #622, #396.

- `docs/superpowers/specs/2026-05-19-stitch-screens/index.md`: PR #622 rewrites row 6 (`add-product-step-1-barcode`, line 30). This plan edits rows 3 and 4 (lines 27, 28) and the `product-details-caution` row (line 62). Row 5 (`product-details-avoid`, line 29) is deliberately **not** edited, so one unchanged line separates our edit from #622's and git merges cleanly; row 4's note states that the change covers all three product-details states.
- `supabase/schema.sql`: PR #622's hunk starts at line 22 (context `notes text`), PR #665's at line 564. This plan changes only the comment on lines 16–17, four unchanged lines above #622's context. Low risk; if a conflict appears on rebase, keep both sides.
- `app/lib/services/product_service.dart`: PR #622 rewrites the brand lookup/insert in `addProduct` (old lines 95–117) and adds helpers after `addProduct` (hunk from old line 156). This plan changes lines 36, 150, 190, 217. Line 150 is 6 lines before #622's hunk: expect a clean merge, but if #622 lands first and a conflict appears, the resolution is "take #622's code, then delete the `brandTrustScore:` line in the `return Product(...)` of `addProduct`".
- `docs/admin/moderation-guide.md` (changed by #622 and #665): not touched.
- Goldens (`app/test/goldens/images/`): only `active_search__populated__*` (4) and `product_details__{safe,caution}__*` (8) change. No open PR touches goldens.
- `app/test/a11y/ux_guidelines_test.dart`, `ux_known_issues.dart`, DD numbers: not touched.

## File Structure

| File | Change | Responsibility |
|---|---|---|
| `app/lib/widgets/product_card.dart` | Modify `_buildBrandRow` (lines 217–239) | Search-result row: brand line without ✓, explicit `maxLines: 1` |
| `app/lib/screens/product_details.dart` | Modify brand row (lines 200–224) | Product page: brand line without ✓ |
| `app/lib/models/product.dart` | Remove `brandTrustScore` (lines 7, 21, 48; doc line 30) | Model |
| `app/lib/services/product_service.dart` | Selects at lines 36, 190, 217; drop line 150 | Supabase lookups |
| `app/lib/services/search_cache.dart` | Drop lines 221, 242 | Cache payload |
| `app/integration_test/support/fixtures/e2e_fixtures.dart` | Drop line 78 | Fixture → `Product` |
| `app/integration_test/support/fixtures/e2e_fixture_data.dart` | Comments lines 256–257, 266 | Fixture docs |
| Tests (see Task 3 list) | Drop `brandTrustScore` uses; new tests | |
| `app/test/goldens/images/*` | Regenerate 12 images | Task 4 |
| Specs, `index.md`, `scripts/README.md`, `supabase/schema.sql` comment | Text | Task 5 |

---

### Task 1: `ProductCard` draws no ✓ next to the brand

**Files:**
- Modify: `app/lib/widgets/product_card.dart:217-239`
- Test: `app/test/widgets/widgets/product_card_test.dart` (new group inside `group('ProductCard', …)`, after the `image-less row shows the fastfood placeholder` test, before that group's closing `});` at line 262)

**Interfaces:**
- Consumes: `Product(id, nameHe, brandNameHe, brandTrustScore)` (the field still exists in this task; Task 3 removes it and the one test line that sets it).
- Produces: nothing new.

- [ ] **Step 1: Write the failing tests**

Add inside `group('ProductCard', () { … })`:

```dart
    // #642: the brand ✓ came from brands.trust_score, not from a check of the
    // product, so it is gone. #500: a long brand stays one ellipsized line.
    group('brand line (#642)', () {
      const longBrand =
          'החברה המאוחדת לייצור ושיווק מוצרי מזון טבעיים ואורגניים בע״מ';
      const trustedLongBrand = Product(
        id: 'prod-long-brand',
        nameHe: 'חטיף דגנים',
        brandNameHe: longBrand,
        brandTrustScore: 0.95,
      );

      Widget rtlCard(Product p) => MaterialApp(
            home: Directionality(
              textDirection: TextDirection.rtl,
              child: Scaffold(
                body: ProductCard(
                  product: p,
                  userProfile: const UserProfile(selectedAllergenIds: {}),
                ),
              ),
            ),
          );

      testWidgets('no check mark next to a trusted brand', (tester) async {
        await tester.pumpWidget(rtlCard(trustedLongBrand));

        expect(find.text(longBrand), findsOneWidget);
        expect(find.byIcon(Icons.verified), findsNothing);
      });

      testWidgets('a long brand stays on one ellipsized line at 320 dp',
          (tester) async {
        tester.view.physicalSize = const Size(320, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(rtlCard(trustedLongBrand));

        expect(tester.takeException(), isNull);
        final brand = find.text(longBrand);
        final text = tester.widget<Text>(brand);
        expect(text.maxLines, 1);
        expect(text.overflow, TextOverflow.ellipsis);
        expect(tester.getRect(brand).left, greaterThanOrEqualTo(0));
        expect(tester.getRect(brand).right, lessThanOrEqualTo(320));
      });

      testWidgets('a product without a brand renders no brand mark',
          (tester) async {
        await tester.pumpWidget(
          rtlCard(const Product(id: 'prod-no-brand', nameHe: 'מוצר ללא מותג')),
        );

        expect(tester.takeException(), isNull);
        expect(find.byIcon(Icons.verified), findsNothing);
      });
    });
```

- [ ] **Step 2: Run the tests and see them fail**

Run: `env -C <repo>/app flutter test test/widgets/widgets/product_card_test.dart`
Expected: FAIL — `no check mark next to a trusted brand` (`Expected: no matching candidates, Actual: … Icons.verified`) and `a long brand stays on one ellipsized line at 320 dp` (`Expected: <1> Actual: <null>` on `maxLines`). `a product without a brand renders no brand mark` passes (it is a guard). All older tests pass.

- [ ] **Step 3: Change `_buildBrandRow` in `app/lib/widgets/product_card.dart`**

Keep the `Row` + `Flexible` + `Text` structure (it keeps the RTL placement and the pixels of brand-only rows). Delete the whole `if (product.brandTrustScore != null && product.brandTrustScore! >= 0.7) ...[ … ]` block, change `if (product.brandNameHe != null) ...[ Flexible(…) ]` to a plain `if (product.brandNameHe != null) Flexible(…)`, and add `maxLines: 1,` to the brand `Text` (above `overflow: TextOverflow.ellipsis`). Add a one-line doc comment on `_buildBrandRow`: `/// The brand on one ellipsized line (#500), with no mark beside it (#642).`

- [ ] **Step 4: Run the tests and see them pass**

Run: `env -C <repo>/app flutter test test/widgets/widgets/product_card_test.dart`
Expected: PASS (all tests, including `shows "בטוח" status when no allergens match`, which still finds one `Icons.check_circle`).

- [ ] **Step 5: Commit (with this plan file)**

Run each as its own command:
- `git -C <repo> add docs/superpowers/plans/2026-12-25-issue-642-remove-brand-trust-badge.md app/lib/widgets/product_card.dart app/test/widgets/widgets/product_card_test.dart`
- `git -C <repo> commit -m "fix(search): no brand check mark on product rows (#642)" -m "The ✓ next to the brand came from brands.trust_score >= 0.7 and read as 'this product was checked'. The brand stays one ellipsized line (#500)." -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"`

---

### Task 2: `ProductDetailsScreen` draws no ✓ next to the brand

**Files:**
- Modify: `app/lib/screens/product_details.dart:200-224`
- Test: `app/test/widgets/screens/product_details_screen_test.dart` (lines 46–50 area and the `long brand name (#500)` group, lines 70–137)

**Interfaces:**
- Consumes: `TestFixtures.sampleProduct` (brand `'טרה'`, `brandTrustScore: 0.85` until Task 3).
- Produces: nothing new.

- [ ] **Step 1: Write / update the failing tests**

1. After `testWidgets('displays brand name in Hebrew', …)` (ends line 50), add:

```dart
    testWidgets('no check mark next to the brand (#642)', (tester) async {
      // sampleProduct's brand has a high trust score; that is not a check
      // of the product, so nothing is drawn beside the brand.
      await tester.pumpWidget(createWidgetUnderTest());

      expect(find.text('טרה'), findsOneWidget);
      expect(find.byIcon(Icons.verified), findsNothing);
    });
```

2. In `group('long brand name (#500)')`: replace the comment on line 83 (`// Verified badge shown: the tightest brand row.`) with `// A trusted brand: it drew a ✓ before #642.` (keep `brandTrustScore: 0.95` for now; Task 3 deletes both lines). Replace lines 118–122 (the `badgeRect` block, from `final badgeRect = …` through `expect(badgeRect.right, lessThanOrEqualTo(brandRect.left));`) with:

```dart
          // #642: nothing beside the brand.
          expect(find.byIcon(Icons.verified), findsNothing);
```

- [ ] **Step 2: Run the tests and see them fail**

Run: `env -C <repo>/app flutter test test/widgets/screens/product_details_screen_test.dart`
Expected: FAIL — `no check mark next to the brand (#642)` and the three `brand stays on one ellipsized line without overflow at {412,360,320} dp` tests, each on `find.byIcon(Icons.verified)` (`Expected: no matching candidates`).

- [ ] **Step 3: Change the brand row in `app/lib/screens/product_details.dart`**

Keep the `Row(textDirection: TextDirection.rtl, children: [Flexible(child: Text(… maxLines: 1, overflow: TextOverflow.ellipsis …))])` exactly as is (it pins the brand to the right edge in RTL; a bare `Text` under this `CrossAxisAlignment.end` column would move it). Delete the `if (product.brandTrustScore != null && product.brandTrustScore! >= 0.7) ...[ … ]` block (lines 217–222). Replace the comment on lines 200–202 with:

```dart
                    // One secondary line (product-details-safe §2): a long
                    // brand ellipsizes like ProductCard (#500). No mark beside
                    // it: a brand ✓ read as "this product was checked" (#642).
```

- [ ] **Step 4: Run the tests and see them pass**

Run: `env -C <repo>/app flutter test test/widgets/screens/product_details_screen_test.dart`
Expected: PASS (all).

- [ ] **Step 5: Commit**

- `git -C <repo> add app/lib/screens/product_details.dart app/test/widgets/screens/product_details_screen_test.dart`
- `git -C <repo> commit -m "fix(product): no brand check mark on the product page (#642)" -m "The ✓ came from brands.trust_score, not from a check of the product. The brand stays one ellipsized line (#500)." -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"`

---

### Task 3: Remove `brandTrustScore` from `Product`, `ProductService` and `SearchCache`

**Files:**
- Modify: `app/lib/models/product.dart` (lines 7, 21, 30, 48)
- Modify: `app/lib/services/product_service.dart` (lines 36, 150, 190, 217)
- Modify: `app/lib/services/search_cache.dart` (lines 221, 242)
- Modify: `app/integration_test/support/fixtures/e2e_fixtures.dart` (line 78)
- Modify: `app/integration_test/support/fixtures/e2e_fixture_data.dart` (comments, lines 256–257 and 266)
- Modify: `scripts/README.md` (lines 89–90)
- Test: `app/test/unit/services/search_cache_test.dart`, `app/test/unit/services/product_service_barcode_test.dart`, `app/test/unit/services/product_service_test.dart`, `app/test/unit/models/product_test.dart`, `app/test/e2e_fixtures/e2e_fixtures_test.dart`, `app/test/helpers/test_fixtures.dart`, `app/test/goldens/support/golden_fixtures.dart`, `app/test/integration/user_flows_test.dart`, `app/test/search_test.dart`, `app/test/widgets/widgets/product_card_test.dart`, `app/test/widgets/screens/product_details_screen_test.dart`

**Interfaces:**
- Consumes: Tasks 1–2 (no widget reads `brandTrustScore` any more).
- Produces: `Product` without `brandTrustScore`. `Product.fromJson` reads a row selected as `'*, brands(name_he)'`. `SearchCache` payload keys: `id, name_he, barcode, brand_id, brand_name_he, image_url, ingredients, is_kosher, is_archived, allergen_ids, allergens`.

- [ ] **Step 1: Write the failing tests**

1. `app/test/unit/services/search_cache_test.dart`, inside `group('SearchCache product fidelity (#515)')`, **replace** the test `integer trust score loads as double` (lines 90–106) with these two:

```dart
    test('a saved product carries no brand trust score (#642)', () async {
      await SearchCache.save('שוקולד', [_fullProduct()], now: _t0);
      await SearchCache.saveBarcode('7290000000001', _fullProduct(), now: _t0);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('search_cache_v2'),
          isNot(contains('brand_trust_score')));
      expect(prefs.getString('search_cache_barcode_v3'),
          isNot(contains('brand_trust_score')));
    });

    test('an entry saved before #642 with a brand trust score still loads',
        () async {
      SharedPreferences.setMockInitialValues({
        'search_cache_barcode_v3': jsonEncode({
          '111': {
            'saved_at': _t0.toIso8601String(),
            'product': {
              'id': 'p',
              'name_he': 'מוצר',
              'brand_name_he': 'מותג',
              'brand_trust_score': 4,
            },
          },
        }),
      });

      final hit = await SearchCache.loadBarcode('111', now: _t0);
      expect(hit!.nameHe, 'מוצר');
      expect(hit.brandNameHe, 'מותג');
    });
```

2. `app/test/unit/services/product_service_barcode_test.dart`, add a new group at the end of `main()` (after `group('shared row mapping stays in step across lookups (#520)')`):

```dart
  group('no lookup reads the brand trust score (#642)', () {
    Future<String?> selectOf(
        Future<Object?> Function(ProductService service) lookup) async {
      final httpClient = _RecordingHttpClient(
        productsBody: jsonEncode([_kosherTrustedRow()]),
      );
      await lookup(_serviceWith(httpClient));
      return httpClient.requests.first.url.queryParameters['select'];
    }

    test('searchProduct selects only the brand name', () async {
      final select = await selectOf((s) => s.searchProduct('7290000066318'));
      expect(select, contains('brands(name_he)'));
      expect(select, isNot(contains('trust_score')));
    });

    test('getById selects only the brand name', () async {
      final select = await selectOf((s) => s.getById('p-bamba'));
      expect(select, contains('brands(name_he)'));
      expect(select, isNot(contains('trust_score')));
    });

    test('searchProducts selects only the brand name', () async {
      final select = await selectOf((s) => s.searchProducts('במבה'));
      expect(select, contains('brands(name_he)'));
      expect(select, isNot(contains('trust_score')));
    });
  });
```

- [ ] **Step 2: Run the new tests and see them fail**

Run: `env -C <repo>/app flutter test test/unit/services/search_cache_test.dart`
Expected: FAIL — `a saved product carries no brand trust score (#642)` (the stored JSON contains `brand_trust_score`). The other new test passes (guard).

Run: `env -C <repo>/app flutter test test/unit/services/product_service_barcode_test.dart`
Expected: FAIL — the three `… selects only the brand name` tests (`select` is `*,brands(name_he,trust_score)`).

- [ ] **Step 3: Remove the field from the app code**

- `app/lib/models/product.dart`: delete `final double? brandTrustScore;`, the `this.brandTrustScore,` constructor parameter, and the `brandTrustScore: …` line in `Product.fromJson`. Change the doc comment on line 30 to ``/// Maps a `products` row as `select('*, brands(name_he)')` ``.
- `app/lib/services/product_service.dart`: the three selects (lines 36, 190, 217) become `.select('*, brands(name_he)')`. In `addProduct`'s `return Product(…)` delete the `brandTrustScore: (product['brand_trust_score'] as num?)?.toDouble(),` line (the RPC still returns that column; the app ignores it). Leave the `'trust_score': 0.5` brand inserts (lines 111, 174) unchanged (Database decision).
- `app/lib/services/search_cache.dart`: delete `'brand_trust_score': p.brandTrustScore,` from `_productToJson` and `brandTrustScore: …` from `_productFromJson`. No cache-key bump: `_productFromJson` ignores unknown keys, so old entries load (pinned by the Step 1 guard test).
- `app/integration_test/support/fixtures/e2e_fixtures.dart`: delete `brandTrustScore: brand?.trustScore,` (line 78).
- `app/integration_test/support/fixtures/e2e_fixture_data.dart`: replace the doc comment on lines 256–257 with `/// Trusted brand: high trust_score (a DB column the app no longer shows, #642).` and line 266 with `/// Unverified brand (low trust_score).` Do not change any `trustScore:` value (the seed writes them to the DB column).
- `scripts/README.md` brands table: the `trusted` row's Purpose cell becomes `high \`trust_score\` (not shown in the app since #642)`; the `unverified` row's becomes `low \`trust_score\``.

- [ ] **Step 4: Update the tests that used the field**

Run: `env -C <repo>/app flutter analyze lib test`
Expected: errors only at the test sites below (undefined named parameter / getter `brandTrustScore`). Fix exactly these:

- `app/test/helpers/test_fixtures.dart`: delete `brandTrustScore: 0.85,` (line 22).
- `app/test/goldens/support/golden_fixtures.dart`: delete `brandTrustScore: 0.92,` (72), `brandTrustScore: 0.81,` (89), `brandTrustScore: 0.64,` (111).
- `app/test/integration/user_flows_test.dart`: delete both `brandTrustScore: 0.85,` lines (126, 314).
- `app/test/search_test.dart`: delete `brandTrustScore: 0.8,` (13).
- `app/test/widgets/widgets/product_card_test.dart`: in the Task 1 group, delete `brandTrustScore: 0.95,` and rename `trustedLongBrand` to `longBrandProduct` (all uses); rename the test `no check mark next to a trusted brand` to `no check mark next to the brand`.
- `app/test/widgets/screens/product_details_screen_test.dart`: in `long brand name (#500)`, delete the comment `// A trusted brand: it drew a ✓ before #642.` and `brandTrustScore: 0.95,`.
- `app/test/unit/models/product_test.dart`: delete `brandTrustScore: 0.8,` (14) and `expect(product.brandTrustScore, 0.8);` (21); line 30 becomes `'brands': {'name_he': 'מותג'},`; delete `expect(product.brandTrustScore, 0.9);` (38).
- `app/test/unit/services/product_service_test.dart`: line 52 becomes `'brands': {'name_he': 'טרה'},`; delete line 61; delete the whole test `Product model parses whole-number brand trust_score (int over wire)` (lines 64–78). In `maps the flat add_product_with_allergens RPC row shape`: change the comment on lines 94–97 to say the RPC returns brand fields flattened as `brand_name_he` / `brand_trust_score` and that the app reads only `brand_name_he` (#642); replace the comment on line 108 with `// Still returned by the RPC; the app ignores it (#642).` and keep `'brand_trust_score': 1,`; delete `brandTrustScore: …` (118) and `expect(product.brandTrustScore, 1.0);` (128).
- `app/test/unit/services/product_service_barcode_test.dart`:
  - Rename the helper `_kosherTrustedRow` to `_kosherRow` (replace all), drop its `Object? trustScore = 0.9,` parameter, make its `'brands'` entry `{'name_he': 'אסם'}`, and change its doc comment to ``/// A `products` row as `select('*, brands(name_he)')` returns it: a kosher product.``
  - Update the comment on `_scan` to `/// Scans the kosher fixture whose …`.
  - Test `maps is_kosher and the brand trust_score of a kosher, trusted product` → rename to `maps is_kosher and the brand name of a kosher product`; delete `expect(product.brandTrustScore, 0.9);`; the `select` assertion becomes `contains('brands(name_he)')`.
  - Delete the test `coerces a whole-number trust_score (int over the wire) to double`.
  - Test `a brand-less, non-kosher row maps to null trust score and no kosher mark` → rename to `a brand-less, non-kosher row maps to no brand and no kosher mark`; delete `expect(product.brandTrustScore, isNull);`.
  - `getById maps kosher, trust score and allergen severities` → `getById maps kosher, brand name and allergen severities`; delete its `brandTrustScore` expect. Same for `searchProducts maps kosher, trust score and allergen severities` → `searchProducts maps kosher, brand name and allergen severities`.
- `app/test/unit/services/search_cache_test.dart`: in `_fullProduct()` delete `brandTrustScore: 4.5,` (line 17); in `_expectSameProduct` delete `expect(actual.brandTrustScore, expected.brandTrustScore);` (line 39). The Step 1 test `a saved product carries no brand trust score (#642)` still holds: before the fix `_productToJson` wrote the key even for a null value.
- `app/test/e2e_fixtures/e2e_fixtures_test.dart`: delete `expect(p.brandTrustScore, E2eBrands.englishName.trustScore);` (148).
- Leave `app/test/e2e_fixtures/e2e_fixture_data_test.dart` (asserts the DB seed values), `app/test/tool/e2e_seed_plan_test.dart` and `app/test/unit/services/brand_service_test.dart` unchanged.

Run: `env -C <repo>/app flutter analyze lib test`
Expected: `No issues found!`

Run: `env -C <repo>/app flutter analyze integration_test`
Expected: `No issues found!` (baseline on master was 0 issues).

Run: `git -C <repo> grep -n -e "brandTrustScore" -e "brand_trust_score" -- app/lib`
Expected: no output.

- [ ] **Step 5: Run the affected tests and see them pass**

Run each as its own command, expect PASS:
- `env -C <repo>/app flutter test test/unit/services/search_cache_test.dart`
- `env -C <repo>/app flutter test test/unit/services/product_service_barcode_test.dart`
- `env -C <repo>/app flutter test test/unit/services/product_service_test.dart`
- `env -C <repo>/app flutter test test/unit/models/product_test.dart`
- `env -C <repo>/app flutter test test/e2e_fixtures`
- `env -C <repo>/app flutter test test/widgets/widgets/product_card_test.dart`
- `env -C <repo>/app flutter test test/widgets/screens/product_details_screen_test.dart`

- [ ] **Step 6: Commit**

- `git -C <repo> add app/lib app/test app/integration_test/support/fixtures scripts/README.md`
- `git -C <repo> commit -m "refactor(product): drop brandTrustScore from Product, ProductService and SearchCache (#642)" -m "Nothing reads it after the brand check mark was removed. Lookups select brands(name_he) only; cache entries no longer store brand_trust_score and old entries still load. brands.trust_score, the RPC and the admin brands screen are unchanged." -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"`

---

### Task 4: Regenerate the affected goldens

**Files:**
- Modify (regenerate): `app/test/goldens/images/active_search__populated__{light,dark}__{phone,wide}.png`, `app/test/goldens/images/product_details__safe__{light,dark}__{phone,wide}.png`, `app/test/goldens/images/product_details__caution__{light,dark}__{phone,wide}.png` (12 files). Follow `docs/testing/goldens.md` "Updating goldens".

- [ ] **Step 1: Confirm the toolchain**

Run: `flutter --version`
Expected: `Flutter 3.47.7`, on Linux. Otherwise STOP and report (`FAILED golden toolchain mismatch`).

- [ ] **Step 2: Run the goldens and see exactly the expected failures**

Run: `env -C <repo>/app flutter test --tags golden`
Expected: FAIL in exactly 12 cases: `active_search` `populated` (light/dark × phone/wide) and `product details safe` / `product details caution` (light/dark × phone/wide). The diff in each is the removed ✓ beside the brand (`Natural Choice`, `Lindt`) only — check one `*_isolatedDiff.png` per screen in `<repo>/app/test/goldens/failures/`. `product details avoid` passes (its fixture brand had trust 0.64, no ✓). If any other golden fails, STOP and investigate (systematic-debugging) before updating anything.

- [ ] **Step 3: Update the two golden files**

- `env -C <repo>/app flutter test --update-goldens test/goldens/product_details_golden_test.dart`
- `env -C <repo>/app flutter test --update-goldens test/goldens/active_search_golden_test.dart`

- [ ] **Step 4: Check only the 12 images changed**

Run: `git -C <repo> status --short app/test/goldens/images`
Expected: exactly the 12 files listed above as modified. If any other image shows (e.g. `product_details__avoid__*`, `active_search__loading__*`), restore it with `git -C <repo> checkout -- <that file>` and find out why it changed before going on.

- [ ] **Step 5: Run all goldens green**

Run: `env -C <repo>/app flutter test --tags golden`
Expected: PASS (all).

Then remove the git-ignored diff output: `rm -rf <repo>/app/test/goldens/failures`

- [ ] **Step 6: Commit**

- `git -C <repo> add app/test/goldens/images`
- `git -C <repo> commit -m "test(goldens): regenerate search results and product page without the brand check mark (#642)" -m "active_search__populated__* and product_details__{safe,caution}__* (12 images). The avoid fixture's brand never had the mark." -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"`

---

### Task 5: Specs, index (A6) and the schema comment

**Files:**
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/product-details-safe.md` (after line 41, "Product identity block")
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/_components-glossary.md` (after line 328, `#product-row`)
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/admin-trusted-brands.md` (lines 224–227, §6.1)
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` (rows 3 and 4, lines 27–28; `product-details-caution` row, line 62; NOT row 5 — see hotspots)
- Modify: `supabase/schema.sql` (comment lines 16–17 only)

- [ ] **Step 1: Spec text**

- `product-details-safe.md`, after the bullet `- Volume/weight sub-title: …` add:
  `- Brand line: one line, ellipsized when long (#500), with nothing beside it. A ✓ there came from the brand's trust score, read as "this product was checked", and was removed (#642). The product's own check status is a separate element (#651).`
- `_components-glossary.md`, after the paragraph ending `per DD-3 it is NOT part of the pill component.` add a new paragraph:
  `The brand on the secondary line has no mark beside it. A ✓ drawn from the brand's trust score read as "this product was checked" and was removed (#642).`
- `admin-trusted-brands.md` §6.1: replace the sentence `` `is_verified` is the admin trust flag. It is independent of `trust_score`, the 0–1 score behind the product-details verified badge (`BrandCard`, ≥ 0.7), and the two are not synced. `` with `` `is_verified` is the admin trust flag. It is independent of `trust_score`, a 0–1 score the app no longer shows (#642 removed the brand ✓ it drove on product rows and the product page), and the two are not synced. `` Keep the following sentence (`Other brands columns … are not read or written by this screen.`) as is.

- [ ] **Step 2: `index.md` (A6) — only rows this issue touches**

Use exact-substring edits (each anchor is unique):

1. Row 3 V-Spec: replace `in \`onSurface\`, was Material \`titleLarge\` in primary) | ⚠ (DD-4)` with `in \`onSurface\`, was Material \`titleLarge\` in primary; 2026-12-25 #642: result rows no longer draw the brand ✓ (\`Icons.verified\` when \`brands.trust_score >= 0.7\`), which read as "this product was checked"; the brand stays one ellipsized line (#500)) | ⚠ (DD-4)`.
2. Row 3 V-Art: replace `#559 detail-bar title (all \`active_search__*\` goldens regenerated) | \`45d081ae18b143ca8e15b12469468d9a\`` with `#559 detail-bar title (all \`active_search__*\` goldens regenerated); #642 brand ✓ removed (\`active_search__populated__*\` regenerated) | \`45d081ae18b143ca8e15b12469468d9a\``.
3. Row 4 V-Spec: replace `` `product_details__*` goldens regenerated) | ✓ (V-Art 2026-06-15, #208: Batch H landed — compact safe status pill `` with `` `product_details__*` goldens regenerated; 2026-12-25 #642: no ✓ next to the brand in any of the three states (it came from `brands.trust_score`, not from a check of the product); the brand stays one ellipsized line (#500); `product_details__safe__*` and `product_details__caution__*` goldens regenerated, the avoid fixture's brand never had the ✓) | ✓ (V-Art 2026-06-15, #208: Batch H landed — compact safe status pill ``.
4. `product-details-caution` row V-Spec: replace `` `product_details__*` goldens regenerated) | ✓ (V-Art 2026-06-15, #208: Batch H landed — caution status pill `` with `` `product_details__*` goldens regenerated; 2026-12-25 #642: no brand ✓, see row 4) | ✓ (V-Art 2026-06-15, #208: Batch H landed — caution status pill ``.

Code/V-Spec/V-Art status symbols stay as they are (✓/⚠ unchanged).

- [ ] **Step 3: Schema comment**

In `supabase/schema.sql`, the comment lines 16–17 become:

```sql
  -- Admin-trusted-brands columns (admin-trusted-brands.md §6.1). is_verified is
  -- the admin trust flag, separate from trust_score (not shown in the app, #642).
```

Nothing else in the file changes; no migration (a comment is not schema).

- [ ] **Step 4: Check docs for local paths**

Run: `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs`
Expected: no output.

- [ ] **Step 5: Commit**

- `git -C <repo> add docs/superpowers/specs/2026-05-19-stitch-screens supabase/schema.sql`
- `git -C <repo> commit -m "docs(specs): the brand check mark is gone from products (#642)" -m "product-details-safe §2, glossary #product-row, admin-trusted-brands §6.1, index rows 3, 4 and product-details-caution; schema.sql comment on trust_score." -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"`

---

### Task 6: Full verification

- [ ] `env -C <repo>/app flutter pub get` — expected: `Got dependencies!`
- [ ] `env -C <repo>/app flutter analyze lib test` — expected: `No issues found!`
- [ ] `env -C <repo>/app flutter analyze integration_test` — expected: `No issues found!`
- [ ] `env -C <repo>/app flutter test` — expected: `All tests passed!` (includes goldens on this host). Any failure: fix with superpowers:systematic-debugging, never by loosening an assertion this plan added.
- [ ] `env -C <repo>/app flutter build web --debug` — expected: build succeeds (`✓ Built build/web`). Record the result for the PR body.
- [ ] `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs` — expected: no output.

### A7: Drift check

- [ ] `git -C <repo> fetch origin`
- [ ] `git -C <repo> log origin/master..HEAD --oneline` — expected: exactly the five commits of Tasks 1–5. Any other commit → STOP, return `STOPPED foreign commits on branch`.

### A8: Push and open the PR

- [ ] `git -C <repo> push -u origin agent/issue-642-remove-brand-trust-badge`
- [ ] Write the PR body to a file in your session scratchpad (never in the repo), containing:
  - `Closes #642`
  - Summary: the ✓ (`Icons.verified`, `brands.trust_score >= 0.7`) is gone from `ProductCard` and `ProductDetailsScreen`; the brand stays one ellipsized line (#500, now explicit `maxLines: 1` on `ProductCard`); `brandTrustScore` removed from `Product`, `ProductService` (selects are `brands(name_he)`, `addProduct` ignores the RPC's `brand_trust_score`) and `SearchCache` (old cache entries still load; no key bump); specs updated (product-details-safe §2, glossary `#product-row`, admin-trusted-brands §6.1, index rows 3/4/caution, schema.sql comment).
  - Not changed, on purpose: `brands.trust_score`, migrations, the RPC, the admin brands screen, `BrandService`/`BrandCard`, E2E seed trust values.
  - Regenerated goldens (12): `active_search__populated__{light,dark}__{phone,wide}.png`, `product_details__safe__{light,dark}__{phone,wide}.png`, `product_details__caution__{light,dark}__{phone,wide}.png`. Before/after: GitHub's image diff for each PNG in this PR's Files tab; the only change is the ✓ beside "Natural Choice" / "Lindt".
  - Results: `flutter analyze lib test` (0 issues), `flutter analyze integration_test` (0 issues), `flutter test` (all passed, N tests — paste the count), `flutter test --tags golden` (all passed), `flutter build web --debug` (ok).
  - Merge note: rows 3/4 of `index.md` sit next to PR #622's row 6 edit (row 5 left untouched to keep a clean merge).
  - Last line: `🤖 Generated with [Claude Code](https://claude.com/claude-code)`
- [ ] `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-642-remove-brand-trust-badge --title "fix(product): remove the brand-trust check mark from products (#642)" --body-file <scratchpad body file>`

### A9: Report on the issue and release the claim

- [ ] `gh issue comment 642 --repo Maortz/allergy-detector --body "PR: <PR URL>. Removes the brand ✓ from search rows and the product page, drops brandTrustScore from Product/ProductService/SearchCache; the DB column and the admin brands screen are unchanged."`
- [ ] `gh issue edit 642 --repo Maortz/allergy-detector --remove-label agent-in-progress`
