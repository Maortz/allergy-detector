# Issue #701: Search Finds Products by Brand and Barcode Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking. In this pipeline the execution agent runs every task inline itself (no sub-agents).

**Goal:** Text search matches the product name and the brand name together, ignoring upper and lower case, with words in any order and `%`, `_`, `\` taken literally; a valid barcode typed in the search field finds its product (or offers to add it); the field waits 300 ms after the last keystroke; both search hints read "חפש מוצר, מותג או ברקוד"; the camera-denied card says the barcode can be typed in the search field.

**Architecture:** A new SECURITY INVOKER SQL function `public.search_products(p_query text) returns setof public.products` does the word matching on the server (`strpos` on `lower(name || ' ' || brand)`, never `LIKE`), and hides archived rows; the client calls it as an RPC with the same `select('*, brands(name_he)')`, `order(name_he, id)` and `range(...)` chain as before. A pure-Dart `SearchQuery.parse` decides whether the trimmed text is a valid GTIN (#679 `Gtin.canonical`); `ProductService.searchProducts` sends a barcode to the existing `searchProduct` (same lookup as a scan, merge-following) and everything else to the RPC. `SearchScreenContent` debounces its controller listener with a `Timer(searchDebounce)`, pages the query whose rows are shown, and renders a barcode-not-found state with "הוספת המוצר" wired to a new `onAddProduct` callback that `SearchScanScreen` passes through from `MainContainer`.

**Tech Stack:** Flutter / Dart 3 (sealed classes, if-case collection elements), supabase_flutter (postgrest 2.9.1), Postgres / PostgREST, `flutter_test`, `integration_test` (Suite B), bash + curl + jq + psql on a scratch Supabase stack.

**Spec:** GitHub issue #701 (`gh issue view 701 --repo Maortz/allergy-detector`), `docs/superpowers/specs/2026-05-19-stitch-screens/search-scan.md` §2 (search bar), §5 (camera denied), §7.9 (#643 not-found / #679 barcodes); `docs/superpowers/specs/2026-05-19-stitch-screens/active-search-results.md` §5.3, §5.5, §6.3, §7.7, §7.9 (AS6).

**Branch:** `agent/issue-701-search-brand-barcode` already exists and is checked out (planning step A3 is done). It holds only the commit of this plan (the planner committed it). Execution starts at Task 1.

## Global Constraints

- `<repo>` is the repository root in every command below. Never write an absolute local path or anything under the home directory in code, commits, the PR body or comments. Before the PR, `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs` must print nothing.
- ONE shell command per tool call. No `&&` / `;` chaining. A pipe or redirect is used only where a step writes it.
- `flutter` / `dart` run from `<repo>/app` (`env -C <repo>/app flutter ...`). Database scripts run from the repo root.
- NEVER run `supabase db reset`, `supabase stop`, `scripts/e2e/supabase-up.sh` or `scripts/e2e/run.sh` against the shared local stack (project id `allergy-detector`, ports 543xx; it is running). Every database / E2E step uses the scratch copy `/tmp/issue-701-stack` (project id `allergy-detector-issue-701`, ports 573xx) through `SUPABASE_WORKDIR` / `--workdir`, and tears down only that stack. Never `supabase stop --all`. Never push to the hosted Supabase project (left to the maintainer; say so in the PR body).
- Migration file: `supabase/migrations/20261227100000_add_search_products.sql` (sorts after master's `20261227000000` and the open PRs' `20261225160000` / `20261225170000`). Migration and every SQL line added to `schema.sql` are ASCII only, comments included (`report_images_schema_test.dart` lexes every migration). No `E'...'` strings.
- Copy, verbatim:
  - Search hint (Scan tab field and search overlay field): `חפש מוצר, מותג או ברקוד`
  - Camera-denied extra line: `אפשר גם להקליד את מספר הברקוד בשדה החיפוש.`
  - Barcode-not-found state title / body / action: reuse `BarcodeNotFoundSheet.title` (`מוצר לא נמצא במאגר`), `BarcodeNotFoundSheet.body`, `BarcodeNotFoundSheet.addProductLabel` (`הוספת המוצר`); in-store code body: `BarcodeProblem.inStore.message`, no action.
- Debounce: exactly `Duration(milliseconds: 300)` (`active-search-results.md` §7.7).
- Out of scope (issue): ingredient search, typo tolerance, country / importer in rows (#655), brand `name_en`. The server matches `products.name_he` and `brands.name_he` only.
- Theme tokens only (`AppColors` / `context.colors`, `AppTypography`, `AppSpacing`); `const` constructors where possible; every `Timer` cancelled in `dispose`; business logic (query parsing, routing) stays out of widgets.
- RTL only: no LTR test variants.
- Commit footer: `Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>`. PR body ends with `🤖 Generated with [Claude Code](https://claude.com/claude-code)`.

## Review Focus

1. **Scrolling during the 300 ms pause.** The list shows query A's rows while the field already says B: load-more must page A (`_requests.lastQuery`), never append B's page 1 to A's rows or cache the mix under B. Test: Task 4 "load more pages the shown query while a new one waits".
2. **A typed barcode whose product the filter level hides** must show the existing filter state, never "הוספת המוצר" (that would invite a duplicate of an existing product). Test: Task 4 "a barcode hidden by the filter level does not offer to add it".
3. **`%`, `_`, `\` in the text** are ordinary characters: the client sends them verbatim and the server uses `strpos`, not `LIKE`. Tests: Task 1 schema test (no `like` in the body), Task 3 "sends the text verbatim", Task 7 rolled-back SQL checks.
4. **A UPC-A typed with 12 digits** finds the product stored in its 13-digit form; an in-store code (prefix 2 / 02 / 04) sends no request and offers no add. Tests: Task 2 parse tests, Task 3 "a UPC-A is looked up in its 13-digit form", "an in-store code sends no request", Task 4 "an in-store code explains itself".
5. **Leaving the search overlay inside the pause** must send nothing and leave no pending timer. Test: Task 4 "leaving during the pause sends nothing".

## Open-PR Overlap (expect conflicts; whichever PR merges second resolves)

- **PR #718 (#706, search hides products)** edits `app/lib/screens/search_screen.dart` (`_loadMore` guard lines 129-133, `_onSearchChanged` body, build branches), `app/test/search_screen_test.dart` (new group after line 602, `_ControlledProductService` additions), `active-search-results.md` (§5.7 after §5.6) and `index.md` row 3. This plan keeps `_onSearchChanged`'s body and its first two doc lines untouched (the debounce is a new listener `_onFieldChanged` that calls it), adds methods only where #718 has no hunk, and adds its test group after the #509 group (end of `main`). Unavoidable conflicts: (a) `_loadMore` lines 129-132: resolution = #718's guard (`_isLoading || _isLoadingMore || !_hasMore`) plus this plan's `final query = _requests.lastQuery ?? '';` and `query.isEmpty` check; (b) `index.md` row 3: keep both appended notes. If #718 merges first, its new tests type with `enterText` + `pump()`; after the rebase change those pumps to `pump(searchDebounce)` like Task 4 does.
- **PR #697** edits `product_service.dart` imports/`addProduct`, `product_service_test.dart` (addProduct group), `app_keys.dart` (wizard keys), `schema.sql` (around line 1051). This plan touches other regions; no line overlap expected.
- **PR #696** adds to `schema.sql` (end region); no overlap expected. **PR #721** edits `docs/testing/e2e-suites.md` Suite A rows only.
- `index.md`: only rows 2 (`search-scan`), 3 (`active-search-results`) and the `active-search-results — empty` state row change. No DD number is needed. Goldens: only `active_search__loading__*`, `active_search__error__*` and all 8 `search_scan__*` images (no open PR touches them).

---

## File Structure

| File | Action | Responsibility |
|---|---|---|
| `supabase/migrations/20261227100000_add_search_products.sql` | Create | `public.search_products(text)`, grant, PostgREST reload. |
| `supabase/schema.sql` | Modify | Same function + grant, right after the `is_in_store_barcode` revokes (line 198). |
| `app/test/tool/search_products_schema_test.dart` | Create | Pins migration = schema.sql, idempotence, `stable`, pinned `search_path`, invoker, no `LIKE`, archived filter, grant. |
| `app/lib/utils/search_query.dart` | Create | `searchDebounce`, sealed `SearchQuery` (`TextSearch` / `BarcodeSearch`). |
| `app/test/unit/utils/search_query_test.dart` | Create | Parse rules. |
| `app/lib/services/product_service.dart` | Modify | `searchProducts` routes barcode vs text; text goes to the RPC. |
| `app/test/unit/services/product_service_test.dart` | Modify | New request contract (replaces the #514/#522 group's REST-table asserts). |
| `app/test/unit/services/product_service_verified_test.dart`, `app/test/unit/services/product_service_barcode_test.dart` | Modify | Fakes also answer the RPC path. |
| `app/lib/widgets/search_input.dart` | Modify | `static const productSearchHint`; default hint. |
| `app/lib/core/app_keys.dart` | Modify | `searchBarcodeNotFound`. |
| `app/lib/screens/search_screen.dart` | Modify | Debounce, paging the shown query, barcode-not-found state, `onAddProduct`, hint. |
| `app/test/search_screen_test.dart` | Modify | Typed-query pumps wait the debounce; new #701 group. |
| `app/integration_test/support/pages/search_page.dart` | Modify | `search()` waits the debounce; barcode-not-found finders. |
| `app/test/goldens/active_search_golden_test.dart` | Modify | `arrange` waits the debounce. |
| `app/lib/screens/search_scan_screen.dart` | Modify | Hint, camera-denied line, overlay gets `onAddProduct` + `productService`. |
| `app/test/widgets/screens/search_scan_screen_test.dart`, `app/test/widgets/widgets/search_input_test.dart` | Modify | New hint, denied line, overlay wiring. |
| `app/test/goldens/images/active_search__{loading,error}__{light,dark}__phone.png`, `app/test/goldens/images/search_scan__*.png` (8) | Regenerate | Hint / denied-card copy. |
| `app/integration_test/support/suite_b/suite_b_queries.dart`, `.../suite_b_shots.dart`, `app/integration_test/suite_b_test.dart`, `app/test/e2e_fixtures/suite_b_manifest_test.dart`, `docs/testing/e2e-suites.md` | Modify | SRC-17 (brand), SRC-18 (barcode). |
| `docs/superpowers/specs/2026-05-19-stitch-screens/{search-scan,active-search-results,index}.md` | Modify | A6. |

---

### Task 1: The `search_products` database function

**Files:**
- Create: `supabase/migrations/20261227100000_add_search_products.sql`
- Modify: `supabase/schema.sql` (insert after line 198, `revoke execute on function public.is_in_store_barcode(text) ...`)
- Test: `app/test/tool/search_products_schema_test.dart`

**Interfaces:**
- Produces: RPC `search_products` with one parameter `p_query text`, returning `products` rows (so PostgREST can embed `brands(name_he)` and apply `order` / `offset` / `limit`).

- [ ] **Step 1: Write the failing schema test**

Model it on `app/test/tool/barcode_validation_schema_test.dart` (same `_read`, `_code`, `_function` helpers, `parseDeclarations` from `../../tool/schema_parity.dart`). Paths: `../supabase/schema.sql`, `../supabase/migrations/20261227100000_add_search_products.sql`. Tests:
- `'the migration declares exactly search_products'`: `expect(parseDeclarations(migration), {'function|search_products'})`.
- `'schema.sql and the migration define it identically'`: `_function(schema, 'search_products') == _function(migration, 'search_products')`.
- `'the migration is idempotent'`: `_code(migration)` has no `create table`, no `drop `, and no `create function ` (only `create or replace`).
- `'it is a stable SECURITY INVOKER function with an empty search_path'` (for both files): `_code(fn)` contains `returns setof public.products`, `stable set search_path = ''`, and not `security definer`.
- `'it hides archived products and matches every word in name and brand without LIKE'`: `_code(fn)` contains `left join public.brands as b on b.id = p.brand_id`, `where not p.is_archived`, `regexp_split_to_table(lower(btrim(coalesce(p_query, ''))), '\s+')`, `strpos(lower(p.name_he || ' ' || coalesce(b.name_he, '')), w.word) = 0`; and does not contain ` like ` nor `ilike`.
- `'both client roles may call it'` (both files): `_code(sql)` contains `grant execute on function public.search_products(text) to anon, authenticated;`.

- [ ] **Step 2: Run it to verify it fails**

Run: `env -C <repo>/app flutter test test/tool/search_products_schema_test.dart`
Expected: FAIL (`PathNotFoundException` for the migration).

- [ ] **Step 3: Write the migration**

Exact content (ASCII only):

```sql
-- Issue #701: catalog text search by product name and brand name.
--
-- search_products returns the non-archived products whose name and brand
-- name, joined by one space, contain every whitespace-separated word of
-- p_query, ignoring upper and lower case. Words may come in any order and may
-- be split between the name and the brand. strpos compares plain text, so %,
-- _ and \ in the query are ordinary characters (no LIKE pattern is built).
-- An empty or blank query returns every non-archived product.
--
-- SECURITY INVOKER (the default): the caller's RLS applies (products and
-- brands are public read). The client pages and orders the result through
-- PostgREST (order=name_he,id; offset/limit) and embeds brands(name_he),
-- which needs the setof public.products return type. A barcode typed in the
-- search field never reaches this function: the app looks it up like a scan.
-- create or replace + grant are idempotent, so this migration can run again.
create or replace function public.search_products(p_query text)
returns setof public.products
language sql
stable
set search_path = ''
as $$
  select p.*
  from public.products as p
  left join public.brands as b on b.id = p.brand_id
  where not p.is_archived
    and not exists (
      select 1
      from regexp_split_to_table(lower(btrim(coalesce(p_query, ''))), '\s+') as w(word)
      where w.word <> ''
        and strpos(lower(p.name_he || ' ' || coalesce(b.name_he, '')), w.word) = 0
    );
$$;

grant execute on function public.search_products(text) to anon, authenticated;

notify pgrst, 'reload schema';
```

- [ ] **Step 4: Mirror it in `schema.sql`**

After line 198 insert a blank line, then the comment block `-- Catalog search (issue #701): ...` (two or three ASCII lines summarising the migration comment) ending with `-- Migration: supabase/migrations/20261227100000_add_search_products.sql (issue #701).`, then the identical `create or replace function ... $$;` statement and the identical `grant` line. No `notify` in `schema.sql`.

- [ ] **Step 5: Run the schema tests**

Run: `env -C <repo>/app flutter test test/tool/search_products_schema_test.dart`
Expected: PASS.
Run: `env -C <repo>/app flutter test test/tool`
Expected: PASS (the #699 grants test ignores SECURITY INVOKER functions; `report_images_schema_test` accepts the migration).

- [ ] **Step 6: Commit**

```bash
git -C <repo> add supabase/migrations/20261227100000_add_search_products.sql supabase/schema.sql app/test/tool/search_products_schema_test.dart
git -C <repo> commit -m "feat(search): search_products matches every word in name and brand (#701)"
```
(Commit message body ends with the Global Constraints footer; same for every commit below.)

---

### Task 2: `SearchQuery` and `searchDebounce`

**Files:**
- Create: `app/lib/utils/search_query.dart`
- Test: `app/test/unit/utils/search_query_test.dart`

**Interfaces:**
- Produces:
  - `const Duration searchDebounce = Duration(milliseconds: 300);`
  - `sealed class SearchQuery { const SearchQuery(); factory SearchQuery.parse(String raw); }`
  - `final class TextSearch extends SearchQuery { const TextSearch(this.text); final String text; }` (trimmed text, may be empty)
  - `final class BarcodeSearch extends SearchQuery { const BarcodeSearch(this.barcode); final String barcode; bool get isInStore; }` (`barcode` is canonical; `isInStore` = `Gtin.isInStore(barcode)`)

- [ ] **Step 1: Write the failing tests** (group `'SearchQuery.parse (#701)'`; use `isA<...>().having(...)`):
- `'  במבה אסם '` → `TextSearch` with `text == 'במבה אסם'`.
- `''` and `'   '` → `TextSearch` with `text == ''`.
- `'7290000066318'` → `BarcodeSearch('7290000066318')`, `isInStore` false.
- `' 036000291452 '` (UPC-A) → `BarcodeSearch` with `barcode == '0036000291452'`.
- `'7290000066319'` (wrong check digit) → `TextSearch('7290000066319')`.
- `'2000000000008'` → `BarcodeSearch`, `isInStore` true.
- `'במבה 7290000066318'` → `TextSearch`.
- `'searchDebounce is 300 ms (active-search-results §7.7)'`: `expect(searchDebounce, const Duration(milliseconds: 300))`.

- [ ] **Step 2: Run to verify failure**

Run: `env -C <repo>/app flutter test test/unit/utils/search_query_test.dart`
Expected: FAIL (`search_query.dart` not found).

- [ ] **Step 3: Implement `app/lib/utils/search_query.dart`**

`parse` trims, returns `BarcodeSearch(code)` when `Gtin.canonical(text)` is non-null, else `TextSearch(text)`. Doc comments cite #701, #679 and §7.7.

- [ ] **Step 4: Run to verify pass**

Run: `env -C <repo>/app flutter test test/unit/utils/search_query_test.dart`
Expected: PASS.

- [ ] **Step 5: Commit** — `git -C <repo> add app/lib/utils/search_query.dart app/test/unit/utils/search_query_test.dart`, then `git -C <repo> commit -m "feat(search): parse a typed barcode out of the search text (#701)"`.

---

### Task 3: `ProductService.searchProducts` routes barcode and text

**Files:**
- Modify: `app/lib/services/product_service.dart:40-79` (+ import `../utils/search_query.dart` after the `gtin.dart` import)
- Test: `app/test/unit/services/product_service_test.dart` (group `ProductService.searchProducts ordering (#514, #522)`, lines 132-198)
- Modify (fakes only): `app/test/unit/services/product_service_verified_test.dart:22`, `app/test/unit/services/product_service_barcode_test.dart:28`

**Interfaces:**
- Consumes: Task 1 RPC `search_products(p_query)`; Task 2 `SearchQuery.parse`.
- Produces: unchanged signature `Future<List<Product>> searchProducts(String query, {int page = 0, int limit = 20})`. Contract: barcode → at most one product on page 0, `[]` for later pages and for in-store codes (no request); text → `POST /rest/v1/rpc/search_products` with body `{"p_query": <trimmed text>}`, `select=*,brands(name_he)`, `order=name_he.asc.nullslast,id.asc.nullslast`, `offset`/`limit`. Always returns a growable list.

- [ ] **Step 1: Rewrite the request-contract tests** in `product_service_test.dart`. Add `const _searchRpcPath = '/rest/v1/rpc/search_products';` and `bool _isSearch(http.BaseRequest r) => r.url.path.endsWith(_searchRpcPath);`. Rename the group to `'ProductService.searchProducts (#514, #522, #701)'`. Replace the three ordering tests with:
- `'an empty query asks the search function for every product, ordered by name_he then id'`: single request; `path` ends with `_searchRpcPath`; `method == 'POST'`; `jsonDecode(body) == {'p_query': ''}`; `order == _searchOrder`; `select` contains `brands(name_he)`; no `is_archived` / `name_he` query parameter (the function filters).
- `'a whitespace-only query is sent as empty'`: body `{'p_query': ''}`.
- `'a typed query sends the trimmed text and pages with a total order'`: `searchProducts('  במבה אסם ', page: 1)` → body `{'p_query': 'במבה אסם'}`, `order == _searchOrder`, `offset == '20'`, `limit == '20'`.
- `'sends %, _ and \\ verbatim'`: `searchProducts(r'50%_a\b')` → body `{'p_query': r'50%_a\b'}`.
- Keep `'keeps the server row order when attaching allergens'` but route with `_isSearch(req)` instead of `_isProducts(req)`.
- New group `'a typed barcode is looked up like a scan (#701)'`:
  - `'a known barcode returns its product without calling the search function'`: products body `[{'id': 'p1', 'name_he': 'במבה', 'barcode': '7290000066318', 'is_archived': false, 'brands': null}]`, other paths `'[]'`; `searchProducts('7290000066318')` → one product `p1`; first request path ends with `/rest/v1/products`, `barcode == 'eq.7290000066318'`; no request path ends with `_searchRpcPath`.
  - `'a UPC-A is looked up in its 13-digit form'`: `searchProducts('036000291452')` → first request `barcode == 'eq.0036000291452'`.
  - `'an unknown barcode returns an empty list'`: every body `'[]'` → `isEmpty`.
  - `'an in-store code sends no request'`: `searchProducts('2000000000008')` → `isEmpty`, `requests` empty.
  - `'later pages of a barcode are empty and send no request'`: `searchProducts('7290000066318', page: 1)` → `isEmpty`, `requests` empty.
- In the two sibling files change only the fake's routing condition to `request.url.path.endsWith('/rest/v1/products') || request.url.path.endsWith('/rest/v1/rpc/search_products')`.

- [ ] **Step 2: Run to verify failure**

Run: `env -C <repo>/app flutter test test/unit/services/product_service_test.dart`
Expected: FAIL (requests still go to `/rest/v1/products` with `name_he=like...`).

- [ ] **Step 3: Implement** in `product_service.dart`:
- `searchProducts` becomes a `switch (SearchQuery.parse(query))`: `BarcodeSearch(:final barcode, :final isInStore)` → `if (page > 0 || isInStore) return <Product>[];` then `final product = await searchProduct(barcode); return [?product];` (or `product == null ? <Product>[] : [product]`); `TextSearch(:final text)` → `_searchByText(text, page: page, limit: limit)`.
- `Future<List<Product>> _searchByText(String text, {required int page, required int limit})` holds the old body with the request replaced by:
  ```dart
  final productResponse = await _client
      .rpc('search_products', params: {'p_query': text})
      .select('*, brands(name_he)')
      .order('name_he', ascending: true)
      .order('id', ascending: true)
      .range(page * limit, (page + 1) * limit - 1);
  ```
  keep the #514/#522 ordering comments, note that the function hides archived rows and matches name + brand (#701); the allergen second query and mapping stay as they are; return `<Product>[]` (growable) when empty.
- Doc comment on `searchProducts` states the contract from the Interfaces block.

- [ ] **Step 4: Run to verify pass**

Run: `env -C <repo>/app flutter test test/unit/services`
Expected: PASS (all three product-service files).

- [ ] **Step 5: Commit** — add the four files; `git -C <repo> commit -m "feat(search): search by name and brand on the server, barcode like a scan (#701)"`.

---

### Task 4: The search overlay: debounce, barcode-not-found, hint

**Files:**
- Modify: `app/lib/widgets/search_input.dart` (constant + default)
- Modify: `app/lib/core/app_keys.dart` (after `searchResultRow`, line 43)
- Modify: `app/lib/screens/search_screen.dart`
- Modify: `app/integration_test/support/pages/search_page.dart` (`search()`, finders)
- Modify: `app/test/goldens/active_search_golden_test.dart` (`arrange` of `populated` and `no_results`)
- Test: `app/test/search_screen_test.dart`, `app/test/widgets/widgets/search_input_test.dart`, existing pin `app/test/e2e_fixtures/search_page_wait_test.dart`

**Interfaces:**
- Consumes: Task 2 `searchDebounce`, `SearchQuery`, `BarcodeSearch`.
- Produces:
  - `SearchInput.productSearchHint` = `'חפש מוצר, מותג או ברקוד'` (and the default `hintText`).
  - `AppKeys.searchBarcodeNotFound = 'search.barcodeNotFound'`.
  - `SearchScreenContent({..., this.onAddProduct})` with `final Future<void> Function(String barcode)? onAddProduct;` (doc: opens the add-product wizard for a typed barcode the catalog lacks, like the scan's #643 sheet; null hides "הוספת המוצר").
  - `SearchPage.barcodeNotFound` (`find.byKey(ValueKey(AppKeys.searchBarcodeNotFound))`) and `SearchPage.addProductAction` (`FilledButton` with `BarcodeNotFoundSheet.addProductLabel` inside it).

- [ ] **Step 1: Make the existing typed-query tests wait the pause, and write the new failing tests**

1. Add `import 'package:app/utils/search_query.dart';` to `search_screen_test.dart`, then run exactly:
   `perl -0pi -e 's/(await tester\.enterText\(field, [^;]*\);\n\s*await tester\.pump\()\);/$1searchDebounce);/g' <repo>/app/test/search_screen_test.dart`
   Then `grep -c "pump(searchDebounce)" <repo>/app/test/search_screen_test.dart` must print `20`.
2. `search_input_test.dart:16`: expect `SearchInput.productSearchHint` (`'חפש מוצר, מותג או ברקוד'`).
3. Append a group `'search by brand or barcode (#701)'` at the end of `main()` (after the `#509` group, before the closing `}` at line 846; not near line 602, see Open-PR Overlap). Its `host(ProductService service, {UserProfile profile = const UserProfile(), Future<void> Function(String)? onAddProduct})` mirrors the other groups' `MaterialApp` and passes `onAddProduct`; reuse a local `flush` (5 pumps) and `_ControlledProductService`. Each test pumps the host, answers `''` and flushes first. Tests:
   - `'the hint is "חפש מוצר, מותג או ברקוד"'`: `find.text('חפש מוצר, מותג או ברקוד')` findsOneWidget.
   - `'a request goes out 300 ms after the last keystroke, not for every letter'`: enterText `'a'`, pump 100 ms, `'ab'`, pump 100 ms, `'abc'`, pump 299 ms → `service.queries == ['']`; pump 1 ms → `['', 'abc']`.
   - `'leaving during the pause sends nothing'`: enterText `'abc'`, pump 100 ms, `pumpWidget(const SizedBox())`, pump `searchDebounce` → `queries == ['']`, `tester.takeException()` null.
   - `'load more pages the shown query while a new one waits for the pause'`: enterText `'abc'`, pump `searchDebounce`, answer `'abc'` with 20 `_product('מוצר $i')`, flush; enterText `'abcd'`, `pump()`; drag `ListView` by `Offset(0, -5000)`, `pump()` → `service.calls.singleWhere((c) => c.page == 1).query == 'abc'`.
   - `'a typed unknown barcode offers to add the product with that barcode'`: `added = <String>[]`, `onAddProduct: (b) async => added.add(b)`; enterText `' 7290000066318 '`, pump `searchDebounce`, answer `'7290000066318'` with `const []`, flush → finds `BarcodeNotFoundSheet.title`, `BarcodeNotFoundSheet.body`, `find.widgetWithText(FilledButton, BarcodeNotFoundSheet.addProductLabel)`, and not `'לא נמצאו תוצאות'`; tap the button, flush → `added == ['7290000066318']` and `service.queries.where((q) => q == '7290000066318')` has length 2 (searched again after the wizard).
   - `'an in-store code explains itself and offers no add'`: query `'2000000000008'`, answer `const []` → finds `BarcodeProblem.inStore.message`, no `BarcodeNotFoundSheet.addProductLabel`.
   - `'without onAddProduct the barcode state has no add button'`: host without callback, unknown valid barcode → title found, no add button.
   - `'a found barcode lists its product'`: answer `'7290000066318'` with `[_product('במבה')]` → `find.text('במבה')`, no title.
   - `'text that is not a valid barcode keeps the generic empty state'`: `'7290000066319'`, answer `const []` → `'לא נמצאו תוצאות'`, no `BarcodeNotFoundSheet.title`.
   - `'a barcode hidden by the filter level does not offer to add it'`: `profile: const UserProfile(selectedAllergenIds: {'a-peanuts'})`; answer the barcode with `[Product(id: 'p', nameHe: 'במבה', allergens: [ProductAllergen(allergenId: 'a-peanuts', allergenNameHe: 'בוטנים', severity: 'contains')])]` → finds `'אין מוצרים העונים על המסנן'`, no add button.

- [ ] **Step 2: Run to verify failure**

Run: `env -C <repo>/app flutter test test/search_screen_test.dart`
Expected: FAIL (the new group; `onAddProduct` undefined).

- [ ] **Step 3: Implement**

`search_input.dart`: `static const String productSearchHint = 'חפש מוצר, מותג או ברקוד';` and `this.hintText = productSearchHint`.

`app_keys.dart`: `static const String searchBarcodeNotFound = 'search.barcodeNotFound';` right after `searchResultRow`.

`search_screen.dart` (keep every edit inside the regions named, see Open-PR Overlap):
- Imports: `dart:async`, `../utils/gtin.dart`, `../utils/search_query.dart`, `../widgets/barcode_not_found_sheet.dart`, `../widgets/search_input.dart`.
- Widget: add `onAddProduct` field + constructor parameter after `feedbackService`.
- State: `Timer? _debounce;`. `initState`/`dispose` register / remove `_onFieldChanged` instead of `_onSearchChanged`; `dispose` calls `_debounce?.cancel()` first.
- New method placed directly after `_onSearchChanged` (after line 172), not before it:
  ```dart
  /// Controller listener: restarts a [searchDebounce] timer on every change,
  /// so [_onSearchChanged] runs once the user pauses typing, not for every
  /// letter (`active-search-results.md` §7.7, AS6, #701).
  void _onFieldChanged() {
    _debounce?.cancel();
    _debounce = Timer(searchDebounce, _onSearchChanged);
  }
  ```
  Leave `_onSearchChanged`'s body and its first two doc lines as they are; change only its third doc line to `/// (#512). It runs from [_onFieldChanged]'s debounce timer (#701).`
- `_loadMore`: page the query whose rows are shown: `final query = _requests.lastQuery ?? '';` and the guard returns when `query.isEmpty` (instead of reading the controller), with a one-line comment (the field may already hold a newer query that waits for the pause, #701).
- After `_returnToScanner` (line 258) add:
  - `Future<void> _addProduct(String barcode)`: awaits `widget.onAddProduct?.call(barcode)`, then `if (mounted) _retrySearch();` (a product just added is listed).
  - `Widget _barcodeNotFound(BarcodeSearch search)`: `E2ETarget(id: AppKeys.searchBarcodeNotFound, child: StateView(icon: Icons.search_off, title: BarcodeNotFoundSheet.title, message: search.isInStore ? BarcodeProblem.inStore.message : BarcodeNotFoundSheet.body, actionLabel: canAdd ? BarcodeNotFoundSheet.addProductLabel : null, onAction: canAdd ? () => _addProduct(search.barcode) : null))` with `canAdd = !search.isInStore && widget.onAddProduct != null`.
- `hintText: SearchInput.productSearchHint` (line 288).
- Build chain: insert one branch immediately before `else if (_searchController.text.isNotEmpty && filteredResults.isEmpty)` (line 372):
  ```dart
  else if (SearchQuery.parse(query) case final BarcodeSearch search
      when _results.isEmpty && filteredResults.isEmpty)
    Expanded(child: _barcodeNotFound(search))
  ```

`search_page.dart`: `search()` becomes `enterText` → `await tester.pump(searchDebounce);` → `await tester.pump(const Duration(milliseconds: 100));` → `_waitForLoad`; update its doc comment (the field waits `searchDebounce` before it asks the server, #701; without the wait the old rows would pass the check). Add the two finders from Interfaces (import `package:app/widgets/barcode_not_found_sheet.dart`, `package:app/utils/search_query.dart`).

`active_search_golden_test.dart`: in both `arrange` closures add `await t.pump(searchDebounce);` right after `enterText` (import `package:app/utils/search_query.dart`).

- [ ] **Step 4: Run to verify pass**

Run: `env -C <repo>/app flutter test test/search_screen_test.dart`
Expected: PASS.
Run: `env -C <repo>/app flutter test test/e2e_fixtures/search_page_wait_test.dart`
Expected: PASS (`answered == ['', <target>]`).
Run: `env -C <repo>/app flutter test test/widgets/widgets/search_input_test.dart`
Expected: PASS.

- [ ] **Step 5: Commit** — add the seven files; `git -C <repo> commit -m "feat(search): wait 300 ms, offer to add a typed unknown barcode (#701)"`.

---

### Task 5: The Scan tab: hint, camera-denied line, overlay wiring

**Files:**
- Modify: `app/lib/screens/search_scan_screen.dart` (`_openSearch` 261-272, `_buildSearchSection` 410-419, `_buildCameraPermissionDenied` 652-701, statics near line 95)
- Test: `app/test/widgets/screens/search_scan_screen_test.dart`

**Interfaces:**
- Consumes: Task 4 `SearchInput.productSearchHint`, `SearchScreenContent.onAddProduct`.
- Produces: `static const String typeBarcodeHint = 'אפשר גם להקליד את מספר הברקוד בשדה החיפוש.';` on `SearchScanScreen`.

- [ ] **Step 1: Failing tests**
- Lines 149 and 1150: expect `SearchInput.productSearchHint`.
- In `'onScannerError with permissionDenied replaces viewfinder ...'` add after line 525: `expect(find.text(SearchScanScreen.typeBarcodeHint), findsOneWidget);`.
- `_FakeProductService`: override `searchProducts(String query, {int page = 0, int limit = 20}) async => <Product>[]` (the overlay must not hit the network).
- New test `'the search overlay gets onAddProduct and the product service (#701)'`: `final service = _FakeProductService(); Future<void> onAdd(String b) async {}`; `pumpWidget(createWidgetUnderTest(productService: service, onAddProduct: onAdd, services: E2EAppServices()))`; tap `find.byType(TextField)`; `pump()`, `pump(const Duration(milliseconds: 400))`; `final overlay = tester.widget<SearchScreenContent>(find.byType(SearchScreenContent));` → `overlay.onAddProduct` is `same(onAdd)`, `overlay.productService` is `same(service)`. No `pumpAndSettle`.

- [ ] **Step 2: Run to verify failure**

Run: `env -C <repo>/app flutter test test/widgets/screens/search_scan_screen_test.dart`
Expected: FAIL (old hint; no denied line; overlay without callback).

- [ ] **Step 3: Implement**
- `_buildSearchSection`: `hintText: SearchInput.productSearchHint`.
- `_openSearch`: pass `productService: widget.productService` and `onAddProduct: widget.onAddProduct` (doc: a typed unknown barcode opens the same wizard as the not-found sheet, #701).
- `_buildCameraPermissionDenied`: after the existing body `Text`, add `const SizedBox(height: AppSpacing.sm)` and `Text(SearchScanScreen.typeBarcodeHint, style: AppTypography.bodyMd.copyWith(color: colorScheme.onSurfaceVariant), textAlign: TextAlign.center)`.

- [ ] **Step 4: Run to verify pass**

Run: `env -C <repo>/app flutter test test/widgets/screens/search_scan_screen_test.dart`
Expected: PASS.

- [ ] **Step 5: Commit** — `git -C <repo> commit -m "feat(scan): new search hint, say a barcode can be typed when the camera is refused (#701)"` (after `git add` of both files).

---

### Task 6: Regenerate the affected goldens

**Files:** `app/test/goldens/images/active_search__loading__{light,dark}__phone.png`, `active_search__error__{light,dark}__phone.png`, `search_scan__{populated,recent_empty,camera_denied}__*.png` (8).

- [ ] **Step 1:** Run: `env -C <repo>/app flutter test --update-goldens --tags golden test/goldens/active_search_golden_test.dart test/goldens/search_scan_golden_test.dart` (Linux, Flutter 3.47.7 — check with `flutter --version`; see `docs/testing/goldens.md`). Expected: exit 0.
- [ ] **Step 2:** Run: `git -C <repo> status --short app/test/goldens/images`. Expected: exactly the 12 files above modified. If any `active_search__populated__*` or `active_search__no_results__*` image changed, the debounce changed the settled state: investigate (do not commit it).
- [ ] **Step 3:** Read 2 of the new images (`search_scan__camera_denied__light__phone.png`, `active_search__loading__light__phone.png`) with the Read tool and check the new copy renders right-aligned, unclipped.
- [ ] **Step 4:** Run: `env -C <repo>/app flutter test --tags golden`. Expected: PASS.
- [ ] **Step 5: Commit** — `git -C <repo> add app/test/goldens/images`, `git -C <repo> commit -m "test(goldens): search hint and camera-denied line (#701)"`.

---

### Task 7: Suite B cases SRC-17 (brand) and SRC-18 (barcode)

**Files:**
- Modify: `app/integration_test/support/suite_b/suite_b_queries.dart`, `app/integration_test/support/suite_b/suite_b_shots.dart`, `app/integration_test/suite_b_test.dart`, `app/test/e2e_fixtures/suite_b_manifest_test.dart`, `docs/testing/e2e-suites.md` (after the SRC-16 row, line 198)

**Interfaces:**
- Consumes: Task 4 `SearchPage.barcodeNotFound`, `SearchPage.addProductAction`, `SearchPage.search`.
- Produces (`SuiteBQueries`): `brand = 'מאפיית הכפר'`, `brandFixtures = [E2eProducts.unselectedOnly, E2eProducts.noImage]`, `nameAndBrand = ['קרקר הכפר', 'הכפר קרקר']` (both match only `E2eProducts.noImage`), `latinBrandLower = 'northwind'`, `latinBrandFixtures = [E2eProducts.containsPeanutMayContainMilk, E2eProducts.mixedBidi]`. Shots: `src17Brand` (`SRC-17-brand`), `src17NameAndBrand` (`SRC-17-name-and-brand`), `src17LowerCase` (`SRC-17-lower-case`), `src18Barcode` (`SRC-18-barcode`), `src18Unknown` (`SRC-18-unknown-barcode`), all `screen: 'active-search-results'`, appended to `all` after `src16Unchecked`.

- [ ] **Step 1: Failing manifest tests** in `suite_b_manifest_test.dart`:
- Case-id set: `i <= 18`.
- Replace `matching(q)` with the server rule (Task 1): `bool matches(String name, String? brand, String q)` = every non-empty word of `q.toLowerCase().split(RegExp(r'\s+'))` is contained in `'$name ${brand ?? ''}'.toLowerCase()`; fixtures use `E2eBrands.byId(p.brandId)?.nameHe`. Base seed brands as a test-local map mirroring `supabase/seed.sql`: `{'חטיף בוטנים': 'סניקרס', 'רוגלך שוקולד': 'מאפיית א.א.', 'קרקר גלוטן פרי': 'אסם'}`, plus a test that `../supabase/seed.sql` contains every key and value.
- Existing status-mix / Latin / series tests keep their expectations under the new rule.
- New: brand query matches exactly `brandFixtures` and no base-seed product; each `nameAndBrand` query matches exactly `[noImage]`; `latinBrandLower` matches exactly `latinBrandFixtures`; `E2eBarcodes.known` equals `E2eProducts.containsPeanut.barcode`.
- Update the `latin` doc comment ("search matches the name and the brand, #701; no other fixture or brand has these words").

Run: `env -C <repo>/app flutter test test/e2e_fixtures/suite_b_manifest_test.dart` → FAIL (missing queries / shots). Add the queries and shots, rerun → PASS.

- [ ] **Step 2: The two E2E cases** in `suite_b_test.dart`, group `'Search'`, after SRC-06 (update the header comment: "plus SRC-16 (#640), SRC-17 and SRC-18 (#701)"):
- `'SRC-17 the brand name, alone or with a word of the name in any order, finds its products, ignoring case (#701)'` — persona `peanutMilkShowAll`; `search.open()`; `search.search(SuiteBQueries.brand)`; `(await search.collectRows()).keys.toSet()` equals `{for p in brandFixtures p.id}`; shot `src17Brand`; for each `nameAndBrand` query: `search.builtNames == [E2eProducts.noImage.nameHe]` (reason: query); shot `src17NameAndBrand`; `search.search(SuiteBQueries.latinBrandLower)`; collected ids equal `latinBrandFixtures` ids; shot `src17LowerCase`.
- `'SRC-18 a typed barcode finds its product, and an unknown one offers to add it (#701)'` — persona `peanutMilkShowAll`; search `E2eBarcodes.known` → `builtNames == [E2eProducts.containsPeanut.nameHe]`, `expectRowStatus(containsPeanut, AllergenStatus.avoid)`; shot `src18Barcode`; search `E2eBarcodes.unknown` → `barcodeNotFound` findsOneWidget, `cards` findsNothing; shot `src18Unknown`; tap `addProductAction`; `AddProductPage` step 1 appears, `wizard.barcodeText == E2eBarcodes.unknown`; tap `wizard.closeButton`, `pumpUntilGone(step(1))`, `settle` → `search.screen` findsOneWidget. Nothing is written to the database.

- [ ] **Step 3: Docs** — add two rows after SRC-16 in `docs/testing/e2e-suites.md` §9, same columns: SRC-17 `peanutMilkShowAll` "Brand `מאפיית הכפר` lists both its products; `קרקר הכפר` and `הכפר קרקר` list only `קרקר מלוח`; `northwind` lists the two `Northwind Snacks` products (#701)" `run`; SRC-18 `peanutMilkShowAll` "Typed `E2eBarcodes.known` lists only `חטיף תירס בוטנים` (Avoid); typed `E2eBarcodes.unknown` shows `מוצר לא נמצא במאגר` with `הוספת המוצר`, which opens the wizard with the barcode filled in; ✕ returns to search (#701)" `run`.

- [ ] **Step 4:** Run: `env -C <repo>/app flutter analyze lib test integration_test`. Expected: `No issues found!`.
- [ ] **Step 5: Commit** — add the five files; `git -C <repo> commit -m "test(e2e): Suite B searches by brand and by barcode (#701)"`.

---

### Task 8: Check the database and Suite B on a scratch stack

**Files:** scratch only (`/tmp/issue-701-stack`), never committed. Results go in the PR body.

- [ ] **Step 1: Scratch copy.** One command each:
  - `mkdir -p /tmp/issue-701-stack`
  - `cp -r <repo>/supabase /tmp/issue-701-stack/supabase`
  - `sed -i -E -e 's/^project_id = "allergy-detector"/project_id = "allergy-detector-issue-701"/' -e 's/^(port|shadow_port) = 54([0-9]{3})$/\1 = 57\2/' /tmp/issue-701-stack/supabase/config.toml`
  - `grep -n "^project_id\|^port\|^shadow_port" /tmp/issue-701-stack/supabase/config.toml` → project id `allergy-detector-issue-701`, every port 573xx.
- [ ] **Step 2: Up + parity.** Run from `<repo>`: `SUPABASE_WORKDIR=/tmp/issue-701-stack E2E_ENV_FILE=/tmp/issue-701-stack/e2e.env.json scripts/e2e/supabase-up.sh` → exit 0. Then `SUPABASE_WORKDIR=/tmp/issue-701-stack scripts/e2e/check-schema-parity.sh` → exit 0 (parity).
- [ ] **Step 3: SQL behaviour (rolled back).** Write `/tmp/issue-701-stack/check.sql`: `\set ON_ERROR_STOP on`; `begin;`; the `pg_proc` row for `search_products` (`prosecdef` false, `provolatile` `s`, `proconfig` `{search_path=""}`); insert brand `('f7010000-0000-4000-8000-000000000001', 'Coca Cola')` and products `...0011 'Zero 100%'`, `...0012 'Zero 100x'` (that brand), `...0013 'a_b\c'` (no brand), `...0014 'Coca archived'` (that brand, `is_archived` true); then `select name_he from public.search_products(<q>) order by 1` for `'coca zero'` and `'ZERO COCA'` (both: `Zero 100%`, `Zero 100x`), `'100%'` (`Zero 100%`), `'_'` and `'\'` (`a_b\c`), `'archived'` (no row); `set local role anon;` `select count(*) > 0 from public.search_products('');` (`t`); `rollback;`. Run: `docker exec -i supabase_db_allergy-detector-issue-701 psql -U postgres -v ON_ERROR_STOP=1 < /tmp/issue-701-stack/check.sql`. Expected: the rows above, ends with `ROLLBACK`.
- [ ] **Step 4: PostgREST contract.** Write `/tmp/issue-701-stack/rest-check.sh` (bash, `set -euo pipefail`): read `API_URL` and `ANON_KEY` from `supabase status -o env --workdir /tmp/issue-701-stack`; function `rpc <query> [offset] [limit]` = `curl -sS -X POST "$API_URL/rest/v1/rpc/search_products?select=name_he,brands(name_he)&order=name_he.asc,id.asc&offset=$2&limit=$3"` with `apikey` + `Authorization: Bearer` headers and body `jq -cn --arg q "$1" '{p_query:$q}'`. Calls: `'אסם'` (only `קרקר גלוטן פרי` with `brands.name_he` `אסם`), `'קרקר אסם'` and `'אסם קרקר'` (same one row), `'' 0 2` then `'' 2 2` (no row repeated or skipped, ascending `name_he`), `'במבה'` (`[]`). Run: `bash /tmp/issue-701-stack/rest-check.sh`. If the embed or the order fails (PostgREST error JSON), STOP and report BLOCKED with the error: the client chain in Task 3 depends on it.
- [ ] **Step 5: Suite B on web.** From `<repo>`: `SUPABASE_WORKDIR=/tmp/issue-701-stack E2E_ENV_FILE=/tmp/issue-701-stack/e2e.env.json scripts/e2e/run.sh web suite_b_test.dart` → exit 0, SRC-17 and SRC-18 pass. If it exits 3 for a missing Chrome/chromedriver, record "Suite B web: not run here (<reason>), runs nightly" for the PR body; any test failure is a real failure: fix it.
- [ ] **Step 6: Tear down only the scratch stack:** `supabase --workdir /tmp/issue-701-stack stop --no-backup`.

---

### Task 9: Spec docs and the index (A6)

**Files:** `docs/superpowers/specs/2026-05-19-stitch-screens/search-scan.md`, `active-search-results.md`, `index.md`.

- [ ] **Step 1: `search-scan.md`:** line 35 placeholder → `"חפש מוצר, מותג או ברקוד" (#701; ingredients are not searched)`; the §3 component row (line 92) placeholder the same; the "Camera permission denied" state row (line 141): add that the card also says "אפשר גם להקליד את מספר הברקוד בשדה החיפוש." (#701); SS8 row (line 245): the hint now matches (#701), drop "hint text diverges"; §7.9: one sentence that a valid barcode typed in the search field is looked up the same way and, when unknown, the search overlay offers "הוספת המוצר" with that barcode (no sheet; `active-search-results.md` §5.3).
- [ ] **Step 2: `active-search-results.md`:** §2.2 add bullet `**Hint (empty field):** "חפש מוצר, מותג או ברקוד" — same as the Scan tab (#701).`; §5.3 add paragraph **Barcode not found (#701)** (valid GTIN, no product: `search_off`, "מוצר לא נמצא במאגר", the #643 body, primary "הוספת המוצר" → the wizard with the canonical barcode, then the query runs again; in-store code: the in-store explanation, no action; a product the filter hides keeps the filter state); §5.5 Typing bullet: "implemented, `searchDebounce` (#701)"; §6.3: the text goes to RPC `search_products` (every word in name + brand, case-insensitive, any order, `%` `_` `\` literal, archived hidden), a valid barcode to `ProductService.searchProduct` (canonical form, merge-following, in-store not looked up); §7.7: append "Implemented in #701 (`app/lib/utils/search_query.dart`)."; §7.9 AS6 row current-code cell: `✅ FIXED (#701) — 300 ms Timer in the controller listener; load-more pages the shown query`. Do not edit §5.6/§5.7 (PR #718).
- [ ] **Step 3: `index.md`:**
  - Row 2 (`search-scan`): V-Spec column, before ` | ⚠ (V-Art 2026-06-14: viewfinder`, append `; 2026-12-27 #701: hint "חפש מוצר, מותג או ברקוד" (SS8 copy now matches, ingredients not searched), the camera-denied card adds "אפשר גם להקליד את מספר הברקוד בשדה החיפוש.", and the search overlay gets the Scan tab's \`onAddProduct\` for a typed unknown barcode` inside the closing parenthesis; V-Art column, before ` | \`b075f5753b7948a9bb115786f1b922ed\``, append `; #701 hint + denied-card line (all 8 \`search_scan__*\` goldens regenerated)`.
  - Row 3 (`active-search-results`): in V-Spec replace `still open: AS6 no 300 ms debounce, AS8` with `still open: AS8`, and append (inside the closing parenthesis, before ` | ⚠ (DD-4)`) `; 2026-12-27 #701: AS6 fixed (300 ms \`searchDebounce\`, load-more pages the shown query); search matches every word in product + brand name, case-insensitive, any order (\`search_products\` RPC); a typed valid barcode is looked up like a scan, and an unknown one shows "מוצר לא נמצא במאגר" with "הוספת המוצר"; hint "חפש מוצר, מותג או ברקוד"`; in V-Art, before ` | \`45d081ae18b143ca8e15b12469468d9a\``, append `; #701 hint (\`active_search__loading__*\`, \`active_search__error__*\` regenerated)`.
  - Row `active-search-results — empty`: in its V-Spec cell, before `) | ⚠ (V-Art 2026-07-01, #376: audited \`SearchScreenContent\` no-results`, append `; 2026-12-27 #701: a typed valid barcode with no product shows "מוצר לא נמצא במאגר" + "הוספת המוצר" instead (in-store code: explanation, no action)`.
  - Touch no other row. Code/V-Spec/V-Art status marks stay as they are (no mark changes: AS7/AS8 remain open).
- [ ] **Step 4:** Run: `env -C <repo>/app flutter test test/e2e_fixtures/suite_b_manifest_test.dart` (screen slugs still in the index) → PASS. Run: `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs` → no output.
- [ ] **Step 5: Commit** — `git -C <repo> add docs`, `git -C <repo> commit -m "docs(specs): search by brand and barcode, hint, debounce (#701)"`.

---

### Task 10: Verify, drift check, PR, release (A7-A9)

- [ ] **Step 1:** `env -C <repo>/app flutter pub get` → exit 0.
- [ ] **Step 2:** `env -C <repo>/app flutter analyze lib test` → `No issues found!`.
- [ ] **Step 3:** `env -C <repo>/app flutter test` → all green (goldens included on this Linux host; CI's blocking step uses `--exclude-tags golden`).
- [ ] **Step 4 (A7 drift):** `git -C <repo> fetch origin`, then `git -C <repo> log origin/master..HEAD --oneline` → only this branch's commits (the plan commit + Tasks 1-9). Any commit not from this branch → STOP, report `STOPPED foreign commits on branch`.
- [ ] **Step 5 (A8):** `git -C <repo> status --short` must show nothing but untracked `.claude/jobs/`. `git -C <repo> push -u origin agent/issue-701-search-brand-barcode`. Then `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-701-search-brand-barcode --title "fix(search): find products by brand or barcode (#701)" --body-file <file>` where the body (written to a scratch file first) holds: `Closes #701`; summary (RPC `search_products` + migration `20261227100000_add_search_products.sql`, `SearchQuery`, barcode path, debounce, barcode-not-found state with "הוספת המוצר", hints, camera-denied line, SRC-17/18); **the hosted Supabase project needs this migration (`supabase db push`) before a build with this change ships; search fails against a database without `search_products`**; results of `flutter analyze lib test`, `flutter test`, golden run, the scratch-stack parity / SQL / REST checks and Suite B web (or why not run); regenerated goldens listed by name (the 12 files); conflict notes for PR #718 (`_loadMore` guard, `index.md` row 3) from Open-PR Overlap; last line `🤖 Generated with [Claude Code](https://claude.com/claude-code)`.
- [ ] **Step 6 (A9):** `gh issue comment 701 --repo Maortz/allergy-detector --body "Implemented in <PR URL>."`, then `gh issue edit 701 --repo Maortz/allergy-detector --remove-label agent-in-progress`.
