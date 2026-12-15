# Barcode lookup keeps kosher mark and brand trust score (#520) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** `ProductService.searchProduct(barcode)` returns `isKosher`, `brandTrustScore` and `isArchived` from the row, exactly like `searchProducts` and `getById`, so a scanned kosher product from a trusted brand shows the kosher mark and the trusted-vendor badge on `ProductDetailsScreen`.

**Architecture:** `Product.fromJson` (`app/lib/models/product.dart`) already maps every scalar column of a `products` row selected with `*, brands(name_he, trust_score)`, but it cannot take allergens, so the three `ProductService` lookups each hand-built a `Product(...)` and the barcode one drifted (it skips `is_kosher`, `brands.trust_score`, `is_archived`). Give `Product.fromJson` two optional named params, `allergens` and `allergenIds` (backward compatible, defaults identical to the constructor's), and make `searchProducts`, `searchProduct` and `getById` all return `Product.fromJson(row, ...)`. `searchProduct` keeps its allergen handling exactly as on master: it still fills only the legacy `allergenIds` (allergen severities are issue #495, which is out of scope). `addProduct` keeps its own mapping because the RPC returns a flat row shape (`brand_name_he`, `brand_trust_score`).

**Tech Stack:** Flutter / Dart, `supabase_flutter` (`postgrest` 2.9.2), `package:http`, `flutter_test`.

**Spec:** GitHub issue #520 (`gh issue view 520 --repo Maortz/allergy-detector`). Consumers: `app/lib/screens/product_details.dart:201` (trusted-vendor badge when `brandTrustScore >= 0.7`) and `:209` (kosher mark); `app/lib/widgets/product_card.dart:96` / `:200`. No screen spec changes (see A6).

**Branch / worktree:** Already created by the planner: branch `agent/issue-520-barcode-kosher-trust`, worktree based on `origin/master` at `7eed976`. In this plan `<repo>` means that worktree's root. The plan commit is the only commit on the branch. Execution starts at Task 1; do not create another branch or worktree. Run `env -C <repo>/app flutter pub get` once before Task 1 if `app/.dart_tool` is missing.

## Global Constraints

- Host rules: ONE shell command per Bash call (no `&&` / `;`), absolute paths, `git -C <repo>` instead of `cd`. Flutter commands run from `app/`: `env -C <repo>/app flutter ...` (Flutter is `$HOME/development/flutter/bin/flutter`, on PATH as `flutter`).
- Never merge a PR, never force-push; push only fast-forward. Do not touch the main checkout.
- App is Hebrew RTL-only; this change adds no UI and no LTR anything.
- CI gates: `flutter analyze lib test` must report 0 issues; `flutter test --exclude-tags golden` must pass. The iOS build is a blocking CI check: do not touch CI config.
- Services take a `SupabaseClient` in their constructor; keep it that way. Row mapping lives in the model, not in widgets.
- **Do not change allergen-severity behaviour of `searchProduct`** (#495): it must keep filling only `allergenIds` and leave `allergens` empty. Do not add `allergens:` to its `Product.fromJson` call.
- **Do not edit the `.order(...)` lines of `searchProducts`, the imports of `product_service.dart`, or `app/test/unit/services/product_service_test.dart`.** Open PR #518 edits exactly those; the new tests go in a NEW file.
- Commit footer: `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`. PR body ends with `🤖 Generated with [Claude Code](https://claude.com/claude-code)`.
- No `index.md` / DD / `ux_guidelines_test.dart` / `ux_known_issues.dart` / golden changes (see A6). Every widget/golden test fakes `ProductService.searchProduct` (`app/test/a11y/ux_fixtures.dart:139`, `app/test/goldens/support/golden_fakes.dart:51`, `app/test/widgets/screens/search_scan_screen_test.dart:34`, `app/test/widgets/screens/search_scan_screen_e2e_mode_test.dart:33`), so no rendered output changes.

## Review Focus

1. **Barcode path still missing a field** — covered: Task 2 test 1 asserts every scalar field of a barcode lookup (kosher, trust score, archived, id, name, barcode, brand id/name, image, ingredients).
2. **`trust_score` arriving as an int** (`1` not `1.0`) — `as double?` would throw. Covered: Task 2 test 2.
3. **Refactor regressions in `searchProducts` / `getById`** — both now go through `Product.fromJson`. Covered: Task 2 group 2 (kosher, trust score, allergen severities for each) plus the existing `searchProducts` tests that #518 adds once merged.
4. **Severity scope creep (#495)** — covered: Task 2 test 1 asserts `allergenIds == ['peanut']`; the diff must not add `allergens:` to the barcode path (reviewer: check by eye). No test pins `allergens` as empty, so #495's fix will not have to undo a test.
5. **Unknown barcode** — still returns `null` and does not query `product_allergens`. Covered: Task 2 test 5.
6. **`Product.fromJson` callers elsewhere** — the new params are optional named params with the constructor's defaults, so existing callers (`product_service_test.dart`, `product_test.dart`) are unaffected. Covered: Task 1 tests.

---

## File Structure

| File | Action | Responsibility |
|---|---|---|
| `app/lib/models/product.dart` | Modify `Product.fromJson` | Single row-to-`Product` mapper; accepts caller-fetched `allergens` / `allergenIds` |
| `app/lib/services/product_service.dart` | Modify the three `return Product(...)` blocks of `searchProducts` (row mapping only), `searchProduct`, `getById` | Delegate row mapping to `Product.fromJson` |
| `app/test/unit/models/product_test.dart` | Modify (add 2 tests after `fromJson handles missing optional fields`) | Pins the new `fromJson` params and defaults |
| `app/test/unit/services/product_service_barcode_test.dart` | Create | Barcode lookup field mapping through the real PostgREST chain, plus mapping parity for `getById` / `searchProducts` |
| `docs/superpowers/plans/2026-12-15-issue-520-barcode-kosher-trust.md` | Already committed | This plan |

---

### Task 1: `Product.fromJson` takes the caller's allergens

**Files:**
- Modify: `app/lib/models/product.dart:30-43`
- Test: `app/test/unit/models/product_test.dart`

**Interfaces:**
- Produces: `factory Product.fromJson(Map<String, dynamic> json, {List<ProductAllergen> allergens = const [], List<String>? allergenIds})` — used by Task 2.

- [ ] **Step 1: Write the failing tests**

In `app/test/unit/models/product_test.dart`, directly after the test `'fromJson handles missing optional fields'` (it ends with `expect(product.isKosher, false);` then `});`) and before `'containsAllergens getter filters by severity'`, insert:

```dart
    test('fromJson attaches the allergens and allergenIds the caller passes',
        () {
      final json = {'id': '4', 'name_he': 'מוצר עם אלרגנים', 'is_archived': true};
      final allergens = [
        ProductAllergen(
            allergenId: 'milk', allergenNameHe: 'חלב', severity: 'may_contain'),
      ];
      final product = Product.fromJson(
        json,
        allergens: allergens,
        allergenIds: const ['milk'],
      );
      expect(product.isArchived, isTrue);
      expect(product.mayContainAllergens.single.allergenId, 'milk');
      expect(product.allergenIds, ['milk']);
    });

    test('fromJson defaults to no allergens and null allergenIds', () {
      final product = Product.fromJson({'id': '5', 'name_he': 'מוצר'});
      expect(product.allergens, isEmpty);
      expect(product.allergenIds, isNull);
    });
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `env -C <repo>/app flutter test test/unit/models/product_test.dart`
Expected: FAIL to compile — `No named parameter with the name 'allergens'.` (the file does not load, so no test runs).

- [ ] **Step 3: Implement**

In `app/lib/models/product.dart` replace the line

```dart
  factory Product.fromJson(Map<String, dynamic> json) {
```

with

```dart
  /// Maps a `products` row as `select('*, brands(name_he, trust_score)')`
  /// returns it. Every `ProductService` lookup (search, barcode, by id) builds
  /// its [Product] here so their field mapping cannot drift apart (#520).
  ///
  /// Allergens live in the separate `product_allergens` table, so the caller
  /// passes what it fetched: [allergens] (with severities) and/or the legacy
  /// [allergenIds].
  factory Product.fromJson(
    Map<String, dynamic> json, {
    List<ProductAllergen> allergens = const [],
    List<String>? allergenIds,
  }) {
```

and in the same factory, after `isArchived: json['is_archived'] as bool? ?? false,` add:

```dart
      allergens: allergens,
      allergenIds: allergenIds,
```

Change nothing else in the file.

- [ ] **Step 4: Run the test to verify it passes**

Run: `env -C <repo>/app flutter test test/unit/models/product_test.dart`
Expected: `All tests passed!` (15 tests).

- [ ] **Step 5: Commit**

```bash
git -C <repo> add app/lib/models/product.dart app/test/unit/models/product_test.dart
```
```bash
git -C <repo> commit -m "refactor(product): Product.fromJson takes caller-fetched allergens (#520)" -m "Optional named allergens / allergenIds params with the constructor's defaults, so every ProductService lookup can map its row through one factory." -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 2: Barcode lookup (and the other lookups) map rows through `Product.fromJson`

**Files:**
- Create: `app/test/unit/services/product_service_barcode_test.dart`
- Modify: `app/lib/services/product_service.dart` (the `return productResponse.map(...)` block at lines 50-64, the `return Product(...)` at lines 185-194, the `return Product(...)` at lines 224-236)

**Interfaces:**
- Consumes: `Product.fromJson(json, {allergens, allergenIds})` from Task 1; `ProductService(SupabaseClient)`; `searchProduct(String barcode)`, `getById(String id)`, `searchProducts(String query, {int page, int limit})` — signatures unchanged.

- [ ] **Step 1: Write the failing tests**

Create `app/test/unit/services/product_service_barcode_test.dart` with exactly:

```dart
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:app/services/product_service.dart';

/// Answers every PostgREST request with a canned JSON body chosen by table, so
/// the tests run the real `.from().select().eq().maybeSingle()` chain and the
/// real row mapping. Private to this file on purpose: the same helper name in
/// `product_service_test.dart` (PR #518) must not collide.
class _RecordingHttpClient extends http.BaseClient {
  _RecordingHttpClient({
    required this.productsBody,
    this.productAllergensBody = '[]',
  });

  final String productsBody;
  final String productAllergensBody;
  final List<http.Request> requests = [];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    requests.add(request as http.Request);
    final body = request.url.path.endsWith('/rest/v1/products')
        ? productsBody
        : productAllergensBody;
    return http.StreamedResponse(
      Stream.value(utf8.encode(body)),
      200,
      request: request,
      headers: {'content-type': 'application/json'},
    );
  }
}

ProductService _serviceWith(_RecordingHttpClient httpClient) => ProductService(
      SupabaseClient(
        'http://localhost',
        'anon-key',
        httpClient: httpClient,
        authOptions: const AuthClientOptions(autoRefreshToken: false),
      ),
    );

/// A `products` row as `select('*, brands(name_he, trust_score)')` returns it:
/// a kosher product from a trusted brand (trust_score >= 0.7).
Map<String, dynamic> _kosherTrustedRow({
  Object? trustScore = 0.9,
  Object? isKosher = true,
  Object? isArchived = false,
}) =>
    {
      'id': 'p-bamba',
      'name_he': 'במבה',
      'barcode': '7290000066318',
      'brand_id': 'b-osem',
      'brands': {'name_he': 'אסם', 'trust_score': trustScore},
      'image_url': 'https://example.test/bamba.png',
      'ingredients': 'בוטנים, תירס',
      'is_kosher': isKosher,
      'is_archived': isArchived,
    };

const _peanutRow = {
  'product_id': 'p-bamba',
  'allergen_id': 'peanut',
  'severity': 'contains',
  'allergens': {'name_he': 'בוטנים', 'emoji': '🥜'},
};

void main() {
  group('ProductService.searchProduct (barcode lookup, #520)', () {
    test('maps is_kosher and the brand trust_score of a kosher, trusted product',
        () async {
      final httpClient = _RecordingHttpClient(
        productsBody: jsonEncode([_kosherTrustedRow()]),
        productAllergensBody: jsonEncode([_peanutRow]),
      );

      final product =
          await _serviceWith(httpClient).searchProduct('7290000066318');

      expect(product, isNotNull);
      expect(product!.isKosher, isTrue);
      expect(product.brandTrustScore, 0.9);
      expect(product.isArchived, isFalse);
      expect(product.id, 'p-bamba');
      expect(product.nameHe, 'במבה');
      expect(product.barcode, '7290000066318');
      expect(product.brandId, 'b-osem');
      expect(product.brandNameHe, 'אסם');
      expect(product.imageUrl, 'https://example.test/bamba.png');
      expect(product.ingredients, 'בוטנים, תירס');
      // Allergen handling is unchanged by #520 (severities are #495).
      expect(product.allergenIds, ['peanut']);

      final productsRequest = httpClient.requests.first;
      expect(productsRequest.url.path, endsWith('/rest/v1/products'));
      expect(productsRequest.url.queryParameters['barcode'], 'eq.7290000066318');
      expect(productsRequest.url.queryParameters['select'],
          contains('brands(name_he,trust_score)'));
    });

    test('coerces a whole-number trust_score (int over the wire) to double',
        () async {
      final httpClient = _RecordingHttpClient(
        productsBody: jsonEncode([_kosherTrustedRow(trustScore: 1)]),
      );

      final product =
          await _serviceWith(httpClient).searchProduct('7290000066318');

      expect(product!.brandTrustScore, 1.0);
    });

    test('maps an archived product as archived', () async {
      final httpClient = _RecordingHttpClient(
        productsBody: jsonEncode([_kosherTrustedRow(isArchived: true)]),
      );

      final product =
          await _serviceWith(httpClient).searchProduct('7290000066318');

      expect(product!.isArchived, isTrue);
    });

    test('a brand-less, non-kosher row maps to null trust score and no kosher mark',
        () async {
      final httpClient = _RecordingHttpClient(
        productsBody: jsonEncode([
          {
            'id': 'p-plain',
            'name_he': 'מוצר ללא מותג',
            'barcode': '7290000000002',
            'brand_id': null,
            'brands': null,
            'is_kosher': null,
            'is_archived': false,
          },
        ]),
      );

      final product =
          await _serviceWith(httpClient).searchProduct('7290000000002');

      expect(product!.isKosher, isFalse);
      expect(product.brandTrustScore, isNull);
      expect(product.brandNameHe, isNull);
      expect(product.allergenIds, isEmpty);
    });

    test('an unknown barcode returns null without querying allergens',
        () async {
      final httpClient = _RecordingHttpClient(productsBody: '[]');

      final product = await _serviceWith(httpClient).searchProduct('0000');

      expect(product, isNull);
      expect(httpClient.requests, hasLength(1));
    });
  });

  group('shared row mapping stays in step across lookups (#520)', () {
    test('getById maps kosher, trust score and allergen severities', () async {
      final httpClient = _RecordingHttpClient(
        productsBody: jsonEncode([_kosherTrustedRow()]),
        productAllergensBody: jsonEncode([_peanutRow]),
      );

      final product = await _serviceWith(httpClient).getById('p-bamba');

      expect(product!.isKosher, isTrue);
      expect(product.brandTrustScore, 0.9);
      expect(product.brandNameHe, 'אסם');
      expect(product.ingredients, 'בוטנים, תירס');
      expect(product.containsAllergens.single.allergenId, 'peanut');
      expect(product.containsAllergens.single.allergenNameHe, 'בוטנים');
    });

    test('searchProducts maps kosher, trust score and allergen severities',
        () async {
      final httpClient = _RecordingHttpClient(
        productsBody: jsonEncode([_kosherTrustedRow()]),
        productAllergensBody: jsonEncode([_peanutRow]),
      );

      final results = await _serviceWith(httpClient).searchProducts('במבה');

      final product = results.single;
      expect(product.isKosher, isTrue);
      expect(product.brandTrustScore, 0.9);
      expect(product.brandNameHe, 'אסם');
      expect(product.ingredients, 'בוטנים, תירס');
      expect(product.containsAllergens.single.allergenId, 'peanut');
    });
  });
}
```

Notes verified at planning time: `postgrest` 2.9.2's `maybeSingle()` on a GET sends `Accept: application/json` and reads a JSON array, so the canned `products` body is a one-element array (`[]` means not found). `select()` strips the whitespace, so the `select` query param contains `brands(name_he,trust_score)`.

- [ ] **Step 2: Run the tests to verify they fail**

Run: `env -C <repo>/app flutter test test/unit/services/product_service_barcode_test.dart`
Expected: 3 FAIL, 4 PASS (the planner dry-ran this exact file against master):
- FAIL `maps is_kosher and the brand trust_score ...` — `Expected: true  Actual: <false>` at the `isKosher` line.
- FAIL `coerces a whole-number trust_score ...` — `Expected: <1.0>  Actual: <null>`.
- FAIL `maps an archived product as archived` — `Expected: true  Actual: <false>`.
- PASS the brand-less, unknown-barcode, `getById` and `searchProducts` tests (guards for the refactor).

- [ ] **Step 3: Implement in `app/lib/services/product_service.dart`**

Edit only these three blocks. Do not touch imports, the `.order('name_he')` lines, `addProduct`, `addBrand`, `archiveProduct` or `updateProductAllergens`.

(a) End of `searchProducts` — replace

```dart
    return productResponse.map((map) {
      return Product(
        id: map['id'] as String,
        nameHe: map['name_he'] as String,
        barcode: map['barcode'] as String?,
        brandId: map['brand_id'] as String?,
        brandNameHe: map['brands']?['name_he'] as String?,
        brandTrustScore: (map['brands']?['trust_score'] as num?)?.toDouble(),
        imageUrl: map['image_url'] as String?,
        ingredients: map['ingredients'] as String?,
        isKosher: map['is_kosher'] as bool? ?? false,
        isArchived: map['is_archived'] as bool? ?? false,
        allergens: allergenByProduct[map['id'] as String] ?? [],
      );
    }).toList();
```

with

```dart
    return productResponse
        .map((map) => Product.fromJson(
              map,
              allergens: allergenByProduct[map['id'] as String] ?? const [],
            ))
        .toList();
```

(b) End of `searchProduct` — replace

```dart
    return Product(
      id: response['id'] as String,
      nameHe: response['name_he'] as String,
      barcode: response['barcode'] as String?,
      brandId: response['brand_id'] as String?,
      brandNameHe: response['brands']?['name_he'] as String?,
      imageUrl: response['image_url'] as String?,
      ingredients: response['ingredients'] as String?,
      allergenIds: allergenIds,
    );
```

with

```dart
    // Shared mapper: the barcode lookup used to drop is_kosher, the brand
    // trust_score and is_archived (#520). Allergen handling is unchanged here:
    // only the legacy allergenIds are filled (severities are tracked in #495).
    return Product.fromJson(response, allergenIds: allergenIds);
```

(c) End of `getById` — replace

```dart
    return Product(
      id: response['id'] as String,
      nameHe: response['name_he'] as String,
      barcode: response['barcode'] as String?,
      brandId: response['brand_id'] as String?,
      brandNameHe: response['brands']?['name_he'] as String?,
      brandTrustScore: (response['brands']?['trust_score'] as num?)?.toDouble(),
      imageUrl: response['image_url'] as String?,
      ingredients: response['ingredients'] as String?,
      isKosher: response['is_kosher'] as bool? ?? false,
      isArchived: response['is_archived'] as bool? ?? false,
      allergens: allergens,
    );
```

with

```dart
    return Product.fromJson(response, allergens: allergens);
```

- [ ] **Step 4: Run the tests to verify they pass**

Run: `env -C <repo>/app flutter test test/unit/services/product_service_barcode_test.dart`
Expected: `All tests passed!` (7 tests).

Then: `env -C <repo>/app flutter test test/unit/services/product_service_test.dart`
Expected: `All tests passed!` (5 tests on master; 8 if #518 has merged into the branch).

- [ ] **Step 5: Full verification (one command per call)**

1. `env -C <repo>/app flutter pub get` — expected: `Got dependencies!`
2. `env -C <repo>/app flutter analyze lib test` — expected: `No issues found!`
3. `env -C <repo>/app flutter test --exclude-tags golden` — expected: `All other tests passed!` with 0 failures (the planner's dry run of the full change: `+1941 ~14`, all passed; the count grows if other PRs merged meanwhile).

No golden run is needed (no rendered output changes, see Global Constraints). If any other test fails, stop and diagnose with superpowers:systematic-debugging before changing anything.

- [ ] **Step 6: Commit**

```bash
git -C <repo> add app/lib/services/product_service.dart app/test/unit/services/product_service_barcode_test.dart
```
```bash
git -C <repo> commit -m "fix(scan): barcode lookup keeps kosher mark and brand trust score (#520)" -m "searchProduct hand-built its Product and dropped is_kosher, brands.trust_score and is_archived, so a scanned product lost the kosher mark and trusted-vendor badge. searchProducts, searchProduct and getById now all map their row through Product.fromJson. searchProduct still fills only allergenIds; allergen severities are #495." -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### A6: Screen index

No `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` change. The fix is in the model/service layer; no screen's Code, V-Spec or V-Art status changes (rows 2 `search-scan`, 4 `product-details-safe`, 5 `product-details-avoid` and `product-details-caution` already describe the kosher mark / trusted badge as built; they were simply fed wrong data on the scan path). No DD is added.

### A7: Drift check

1. `git -C <repo> fetch origin`
2. `git -C <repo> log origin/master..HEAD --oneline`

Expected: exactly three commits — the plan commit, Task 1's `refactor(product)` and Task 2's `fix(scan)`. If any other commit appears, stop and return `STOPPED foreign commits on branch`.

### A8: Push and PR

1. `git -C <repo> push -u origin agent/issue-520-barcode-kosher-trust`
2. Write the PR body below to a file in the session scratchpad (fill in the real command results), then:
   `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-520-barcode-kosher-trust --title "fix(scan): barcode lookup keeps kosher mark and brand trust score (#520)" --body-file <body file in the session scratchpad>`

PR body:

```markdown
Closes #520

## Change
- `ProductService.searchProduct(barcode)` now maps `is_kosher`, `brands.trust_score` and `is_archived`, so a scanned kosher product from a trusted brand shows the kosher mark and the trusted-vendor badge on product details, as the search path already did.
- One row mapper: `Product.fromJson` gained optional `allergens` / `allergenIds` params (defaults unchanged), and `searchProducts`, `searchProduct` and `getById` all return `Product.fromJson(row, ...)` instead of hand-built `Product(...)` calls, so the lookups cannot drift again. `addProduct` keeps its own mapping (the RPC returns a flat `brand_name_he` / `brand_trust_score` row).
- Out of scope, unchanged: allergen severities on the barcode path (#495). `searchProduct` still fills only `allergenIds`, so a scanned product's Safe/Caution/Avoid verdict behaves exactly as on master.
- Tests: new `app/test/unit/services/product_service_barcode_test.dart` runs the real PostgREST chain against a recording HTTP client and asserts the barcode lookup's fields (kosher, trust score incl. int-over-the-wire, archived, brand-less row, unknown barcode), plus kosher/trust/severity parity for `getById` and `searchProducts`. Two `Product.fromJson` tests in `app/test/unit/models/product_test.dart`. `product_service_test.dart` is untouched to avoid colliding with #518.
- E2E: no `integration_test/` or `scripts/e2e/` file changed; not re-run live.
- Goldens: none regenerated; every widget/golden test fakes `searchProduct`.

## Verification
- `flutter analyze lib test`: <result>
- `flutter test --exclude-tags golden`: <result>

🤖 Generated with [Claude Code](https://claude.com/claude-code)
```

### A9: Close the loop

1. `gh issue comment 520 --repo Maortz/allergy-detector --body "Implemented in <PR URL>. Allergen severities on the barcode path stay with #495."`
2. `gh issue edit 520 --repo Maortz/allergy-detector --remove-label agent-in-progress`

---

## Risks / open PR interactions

Changed files of every open PR were listed at planning time (#519, #518, #517, #516, #511, #508, #502, #493, #396). None touches `app/lib/models/product.dart`, `app/test/unit/models/product_test.dart` or the new test file.

- **#518 (issue 514):** edits `searchProducts`' two `.order('name_he')` lines (master lines 18 and 26) and `app/test/unit/services/product_service_test.dart`. This plan edits `searchProducts` only at its final `return` (master lines 50-64), a separate hunk. The planner ran `git merge-file` on master / #518 / this change's `product_service.dart`: clean merge, no conflict. `product_service_test.dart` is not touched here.
- **#519 (issue 515):** rewrites `app/lib/services/search_cache.dart` to round-trip every `Product` field. Independent: it serialises `Product`, it does not call `Product.fromJson`. Once both land, a scanned product keeps kosher/trust through the barcode cache too.
- **#495 (not agent-ready):** fixes allergen severities in the same `searchProduct` method. Its fix becomes a one-argument change (`allergens:` in the `Product.fromJson` call, built like `getById`'s list); no test here pins `allergens` as empty, so nothing must be undone. The two E2E cases PRF-01 / PRF-02 in `app/integration_test/suite_a_test.dart` stay skipped for #495.
- **#502 / #508 / #511 (E2E suites B/C/D):** integration tests and docs only. Suite B's scan flow may show the kosher mark / trusted badge for seeded kosher products after this lands; its assertions target the status banner, not these marks. Screenshot checkpoints are review artifacts, not goldens.
- **#516, #517, #493, #396:** search screen, runner script, docker, pipeline files. No overlap.
- `searchProducts` previously used a growable `[]` fallback for products with no allergens; it now uses `const []` (same as the `Product` constructor default). No caller mutates `Product.allergens` (`git grep` shows only reads).
