# Issue #495: Barcode Lookup Keeps Allergen Severities — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A product opened by barcode scan gets the same Safe / Caution / Avoid verdict as the same product opened through search. Right now a scan always shows Safe.

**Architecture:** `ProductService.searchProduct(barcode)` (`<repo>/app/lib/services/product_service.dart`) fetches the `product_allergens` rows but fills only the legacy `Product.allergenIds`. It never fills `Product.allergens`, which `containsAllergens` / `mayContainAllergens` (and so `UserProfile.statusFor` and `ProductDetailsScreen._computeStatus`) read. The fix adds one shared row mapper, `ProductAllergen.fromJson`, in `<repo>/app/lib/models/product.dart`. All three lookups (`searchProducts`, `searchProduct`, `getById`) use it, so the barcode path can no longer drift from the search path. Barcode results are cached for 30 minutes under `search_cache_barcode_v2`, and entries saved by the buggy code have no severities. So the barcode cache key moves to `v3`, and `v2` joins the legacy keys that are ignored and deleted. Last, the E2E cases skipped for #495 are un-skipped and the E2E docs are updated.

**Tech Stack:** Flutter 3.47.7 / Dart, `supabase_flutter` (PostgREST), `shared_preferences`, `flutter_test`, `integration_test`.

**Spec:** `<repo>/docs/superpowers/specs/2026-05-19-stitch-screens/product-details-avoid.md` §1 ("a **scanned or searched** product … `containsAllergens` set intersects with the user's selected allergens") and §5 (Avoid when `product.containsAllergens ∩ userAllergens ≠ ∅`). `<repo>/docs/superpowers/specs/2026-05-19-stitch-screens/search-scan.md` §5, "Barcode detected": navigates to product detail. Issue: `gh issue view 495 --repo Maortz/allergy-detector`.

**Branch:** `agent/issue-495-barcode-severities` is already created from an up-to-date `master`, and this plan is its first commit. Execution starts at Task 1.

## Global Constraints

- Run ONE shell command per Bash call: no `&&`, `;` or `|`. Use `git -C <repo>` and `env -C <repo>/app` instead of `cd`.
- Flutter binary: `$HOME/development/flutter/bin/flutter` (3.47.7). Run it from `<repo>/app` through `env -C <repo>/app …`.
- Do not change UI code. No widget, theme or golden changes are expected. Do not regenerate goldens.
- Keep the fail-safe severity rule of #105: an unknown severity string resolves to `contains` (`AllergenSeverity.fromWire`). Keep the raw string in `ProductAllergen.severity`. Do not normalise it in the mapper.
- The Hebrew fallback name for a row with no joined `allergens` object stays exactly `'לא ידוע'`.
- The app is RTL-only. Never add LTR test variants.
- Do not edit `<repo>/app/lib/models/user_profile.dart`, `<repo>/docs/superpowers/specs/2026-05-19-stitch-screens/index.md` or any golden. Open PR #534 changes all three (see Risks).
- Leave the untracked `<repo>/.claude/jobs/` alone. Never stage it.
- Never merge, approve, force-push or push to `master`. In GitHub text, never write a bare at-sign before a name (put handles in backticks).
- Commit footer: `Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>`.

## Review Focus

1. **Same allergen in both severities.** The `product_allergens` primary key is `(product_id, allergen_id, severity)`, so peanut can be both `contains` and `may_contain`. Expected: Avoid. Pinned in Task 1 (`an allergen listed as both contains and may_contain stays Avoid`).
2. **Row whose `allergens` join is null** (a deleted catalog allergen, or RLS). Expected: the allergen still counts toward the verdict, under the name `לא ידוע`. Pinned in Task 1 (`a row without a joined allergen name still counts`).
3. **Unknown severity string** (for example `trace`). Expected: treated as `contains`, so Avoid, never Safe. Pinned in Task 1 (`an unknown severity is treated as contains (fail-safe, #105)`).
4. **A barcode entry cached by the buggy build** (fresh `saved_at`, `allergens: []`, `allergen_ids: ['peanut']`). After the upgrade it would show Safe for up to 30 minutes. Expected: a cache miss, so a fresh lookup. Pinned in Task 2 (`a barcode entry cached before #495 (v2) is a miss and is dropped on the next save`).
5. **Contains plus may-contain for different allergens, with both selected.** Expected: Avoid wins over Caution. Pinned in Task 1 (`a scanned product is Avoid / Caution / Safe against the profile`).

## Risks and notes

- **Open PR overlap (checked 2026-12-17).** Two PRs are open. #534 (`agent/issue-469-brand-bar`) changes `app/lib/models/user_profile.dart`, `index.md`, main-shell goldens and widget tests. #396 changes pipeline/docker/CI files only. This plan touches none of those files. No open PR changes `app/test/a11y/ux_guidelines_test.dart`, `app/test/a11y/ux_known_issues.dart`, `app/integration_test/suite_a_test.dart`, `suite_b_test.dart`, `suite_d_test.dart`, `docs/testing/e2e-suites.md` or `docs/testing/e2e-suite-d.md`. No DD numbers change.
- **Integration suites not run locally.** A Supabase stack answers on `127.0.0.1:54321`, but `<repo>/app/e2e.env.json` is absent. `scripts/e2e/run.sh web` resets and reseeds the stack, which wipes a stack another session may share. So the executor must NOT run `run.sh`, `just e2e-up` or `just e2e-seed`. The un-skipped cases are checked by `flutter analyze` here and by the nightly E2E job after merge. Say so in the PR. Evidence that they need only this fix: the issue reports PRF-01 and PRF-02 failing only on the Avoid assertion, and the #435 plan reports HIS-01 (status) failing only on `statusOf`.
- **Scan history keeps old snapshots.** `ScanHistoryEntry` persists the status computed at scan time. Rows recorded by the buggy build stay "Safe" until the product is scanned or opened again (the history dedupes by product id). Fixing persisted history is out of scope. Mention it in the PR as a known limitation.
- `product_allergens.severity` is `text not null check (severity in ('contains', 'may_contain'))` in `supabase/schema.sql`, so the `as String` cast in the mapper matches the schema (as on master).

## File Structure

| File | Change | Responsibility |
|---|---|---|
| `<repo>/app/lib/models/product.dart` | Modify | Add `ProductAllergen.unknownNameHe` and `factory ProductAllergen.fromJson(Map<String, dynamic> row)`, the single `product_allergens` row mapper. |
| `<repo>/app/lib/services/product_service.dart` | Modify | `searchProduct` fills `allergens` (and keeps `allergenIds`, derived from them). `searchProducts` and `getById` use the shared mapper. |
| `<repo>/app/test/unit/services/product_service_barcode_test.dart` | Modify | Regression tests for severities on the barcode path. |
| `<repo>/app/lib/services/search_cache.dart` | Modify | Barcode cache key `v2` → `v3`. `v2` added to `_legacyKeys`. |
| `<repo>/app/test/unit/services/search_cache_test.dart` | Modify | Point barcode-key references at `v3`. New legacy-`v2` test. `clear` covers `v2`. |
| `<repo>/app/test/unit/services/search_cache_barcode_test.dart` | Modify | Key name `v3`. |
| `<repo>/app/integration_test/suite_a_test.dart` | Modify | Un-skip PRF-01, PRF-02. |
| `<repo>/app/integration_test/suite_b_test.dart` | Modify | Un-skip SCN-01 (status). |
| `<repo>/app/integration_test/suite_d_test.dart` | Modify | Un-skip HIS-01 (status). Fix the FDB comment. |
| `<repo>/docs/testing/e2e-suites.md` | Modify | PRF-01, PRF-02, SCN-01 (status) → `run`. |
| `<repo>/docs/testing/e2e-suite-d.md` | Modify | HIS-01 (status) → `run`. Rewrite the "FDB opens the Avoid fixture by barcode" note. |

---

### Task 1: Barcode lookup fills allergen severities through a shared row mapper

**Files:**
- Modify: `<repo>/app/lib/models/product.dart` (class `ProductAllergen`, lines 91-116)
- Modify: `<repo>/app/lib/services/product_service.dart` (`searchProducts` lines 35-45, `searchProduct` lines 154-177, `getById` lines 192-206)
- Test: `<repo>/app/test/unit/services/product_service_barcode_test.dart`

**Interfaces:**
- Produces: `static const String ProductAllergen.unknownNameHe = 'לא ידוע';`
- Produces: `factory ProductAllergen.fromJson(Map<String, dynamic> row)`. It reads `row['allergen_id'] as String`, `row['severity'] as String`, and the name from `(row['allergens'] as Map<String, dynamic>?)?['name_he'] as String?`, falling back to `unknownNameHe`. Other keys (`product_id`, `allergens.emoji`) are ignored.
- Produces: `ProductService.searchProduct(String barcode) → Future<Product?>` now returns `Product.fromJson(response, allergens: allergens, allergenIds: [for (final a in allergens) a.allergenId])`.

- [ ] **Step 1: Write the failing tests**

In `<repo>/app/test/unit/services/product_service_barcode_test.dart`:

1. Add imports `package:app/models/allergen.dart` (for `AllergenStatus`), `package:app/models/product.dart` and `package:app/models/user_profile.dart`.
2. Next to `_peanutRow`, add:

```dart
const _milkMayContainRow = {
  'product_id': 'p-bamba',
  'allergen_id': 'milk',
  'severity': 'may_contain',
  'allergens': {'name_he': 'חלב', 'emoji': '🥛'},
};

/// Scans the kosher/trusted fixture whose `product_allergens` rows are
/// [allergenRows].
Future<Product> _scan(List<Map<String, Object?>> allergenRows) async {
  final product = await _serviceWith(_RecordingHttpClient(
    productsBody: jsonEncode([_kosherTrustedRow()]),
    productAllergensBody: jsonEncode(allergenRows),
  )).searchProduct('7290000066318');
  return product!;
}

AllergenStatus _statusFor(Set<String> selected, Product product) =>
    UserProfile(selectedAllergenIds: selected).statusFor(product);
```

3. In the existing test `maps is_kosher and the brand trust_score …`, replace the comment `// Allergen handling is unchanged by #520 (severities are #495).` with `// The legacy id list is still filled alongside the severities (#495).` Keep `expect(product.allergenIds, ['peanut']);`.
4. In the existing test `a brand-less, non-kosher row maps …`, add `expect(product.allergens, isEmpty);` after the `allergenIds` expectation.
5. Add a new group after the `#520` group:

```dart
group('ProductService.searchProduct allergen severities (#495)', () {
  test('fills allergens with each row severity', () async {
    final product = await _scan([_peanutRow, _milkMayContainRow]);

    expect(product.containsAllergens.map((a) => a.allergenId), ['peanut']);
    expect(product.containsAllergens.single.allergenNameHe, 'בוטנים');
    expect(product.mayContainAllergens.map((a) => a.allergenId), ['milk']);
    expect(product.mayContainAllergens.single.allergenNameHe, 'חלב');
    expect(product.allergenIds, ['peanut', 'milk']);
  });

  test('a scanned product is Avoid / Caution / Safe against the profile',
      () async {
    final product = await _scan([_peanutRow, _milkMayContainRow]);

    expect(_statusFor({'peanut'}, product), AllergenStatus.avoid);
    expect(_statusFor({'milk'}, product), AllergenStatus.caution);
    expect(_statusFor({'peanut', 'milk'}, product), AllergenStatus.avoid);
    expect(_statusFor({'sesame'}, product), AllergenStatus.safe);
  });

  test('an allergen listed as both contains and may_contain stays Avoid',
      () async {
    final product = await _scan([
      _peanutRow,
      {..._peanutRow, 'severity': 'may_contain'},
    ]);

    expect(_statusFor({'peanut'}, product), AllergenStatus.avoid);
  });

  test('a row without a joined allergen name still counts', () async {
    final product = await _scan([
      {
        'product_id': 'p-bamba',
        'allergen_id': 'sesame',
        'severity': 'contains',
        'allergens': null,
      },
    ]);

    expect(product.containsAllergens.single.allergenNameHe, 'לא ידוע');
    expect(_statusFor({'sesame'}, product), AllergenStatus.avoid);
  });

  test('an unknown severity is treated as contains (fail-safe, #105)',
      () async {
    final product = await _scan([
      {..._peanutRow, 'severity': 'trace'},
    ]);

    expect(product.containsAllergens.single.severity, 'trace');
    expect(_statusFor({'peanut'}, product), AllergenStatus.avoid);
  });
});
```

- [ ] **Step 2: Run the tests and confirm the new group fails**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/unit/services/product_service_barcode_test.dart`
Expected: FAIL. All 5 tests in `… allergen severities (#495)` fail, for example `Expected: ['peanut'] Actual: []` and `Expected: AllergenStatus:<AllergenStatus.avoid> Actual: AllergenStatus:<AllergenStatus.safe>`. The `#520` tests still pass.

- [ ] **Step 3: Add the shared mapper to `ProductAllergen`**

In `<repo>/app/lib/models/product.dart`, add to `ProductAllergen` the constant `unknownNameHe` and `factory ProductAllergen.fromJson(Map<String, dynamic> row)`, exactly as in Interfaces. Give it a doc comment: it maps one `product_allergens` row as selected with `allergen_id, severity, allergens(name_he …)`, every `ProductService` lookup uses it so the barcode path cannot drop severities again (#495), and the severity string is kept raw (see `severityLevel`, #105).

- [ ] **Step 4: Use the mapper in all three lookups**

In `<repo>/app/lib/services/product_service.dart`:
- `searchProducts`: in the loop, replace the hand-built `ProductAllergen(...)` (and the now-unused `allergenData` local) with `ProductAllergen.fromJson(pa)`. Keep the grouping by `product_id` and the row order exactly as they are.
- `searchProduct`: replace the `allergenIds` loop and the `#520`/`#495` comment with `final allergens = allergenResponse.map(ProductAllergen.fromJson).toList();`, then return the `Product.fromJson` call given in Interfaces. Leave both `select(...)` strings unchanged.
- `getById`: replace the mapping closure with `allergenResponse.map(ProductAllergen.fromJson).toList()`.

After this edit no `'לא ידוע'` literal is left in `product_service.dart`. Check with `git -C <repo> grep -n "לא ידוע" -- app/lib/services/product_service.dart` (expected: no output).

- [ ] **Step 5: Run the service tests and confirm they pass**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/unit/services/product_service_barcode_test.dart`
Expected: PASS (all tests).

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/unit/services/product_service_test.dart`
Expected: PASS. The search-path ordering and allergen tests are unchanged.

- [ ] **Step 6: Commit**

```bash
git -C <repo> add app/lib/models/product.dart app/lib/services/product_service.dart app/test/unit/services/product_service_barcode_test.dart
```
```bash
git -C <repo> commit -m "fix(scan): barcode lookup keeps allergen severities (#495)" -m "searchProduct filled only the legacy allergenIds, so containsAllergens and mayContainAllergens were empty and every scanned product showed Safe. A shared ProductAllergen.fromJson now maps product_allergens rows for searchProducts, searchProduct and getById." -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"
```

---

### Task 2: Ignore barcode-cache entries saved without severities

**Files:**
- Modify: `<repo>/app/lib/services/search_cache.dart` (lines 10-24)
- Test: `<repo>/app/test/unit/services/search_cache_test.dart` (lines 92, 205-218, 245-256, 279-293, plus one new test)
- Test: `<repo>/app/test/unit/services/search_cache_barcode_test.dart` (line 93)

**Interfaces:**
- Consumes: nothing from Task 1. The cache's JSON shape is unchanged.
- Produces: barcode store key `'search_cache_barcode_v3'`. `'search_cache_barcode_v2'` is a legacy key: it is never read, and it is deleted on every `_writeEntry` and in `clear()`.

- [ ] **Step 1: Write the failing tests**

In `<repo>/app/test/unit/services/search_cache_test.dart`:
1. Change the barcode key in these three places from `'search_cache_barcode_v2'` to `'search_cache_barcode_v3'`: the `integer trust score loads as double` setup (line 92), the `stores a per-entry saved_at …` read (line 212), and the `corrupt v2 payload reads as a miss` setup (line 248). Rename the test `stores a per-entry saved_at under the v2 keys` to `stores a per-entry saved_at under the current keys`. Leave every `'search_cache_v2'` (text cache) reference unchanged.
2. In `clear removes v2 and legacy keys`, add `'search_cache_barcode_v2': '{}',` to the `setMockInitialValues` map. Keep `expect(prefs.getKeys(), isEmpty);`.
3. Add this test inside the `SearchCache per-entry freshness (#515)` group, after `legacy keys are ignored and dropped on the next save`:

```dart
test('a barcode entry cached before #495 (v2) is a miss and is dropped on '
    'the next save', () async {
  // Saved by the build whose barcode lookup dropped severities: fresh, but
  // `allergens` is empty, so it would render a peanut product as Safe.
  SharedPreferences.setMockInitialValues({
    'search_cache_barcode_v2': jsonEncode({
      '111': {
        'saved_at': _t0.toIso8601String(),
        'product': {
          'id': 'p',
          'name_he': 'במבה',
          'allergen_ids': ['peanut'],
          'allergens': [],
        },
      },
    }),
  });

  expect(await SearchCache.loadBarcode('111', now: _t0), isNull);

  await SearchCache.saveBarcode('222', b, now: _t0);
  final prefs = await SharedPreferences.getInstance();
  expect(prefs.getString('search_cache_barcode_v2'), isNull);
  expect((await SearchCache.loadBarcode('222', now: _t0))?.id, 'b');
});
```

In `<repo>/app/test/unit/services/search_cache_barcode_test.dart` line 93, change `'search_cache_barcode_v2'` to `'search_cache_barcode_v3'`.

- [ ] **Step 2: Run the cache tests and confirm they fail**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/unit/services/search_cache_test.dart`
Expected: FAIL. The new `… before #495 (v2) …` test fails (`Expected: null`, the stale product is returned), and so do the tests that now read `v3` (`integer trust score loads as double`, `stores a per-entry saved_at under the current keys`).

- [ ] **Step 3: Bump the barcode cache key**

In `<repo>/app/lib/services/search_cache.dart`, set `_barcodeCacheKey = 'search_cache_barcode_v3'`. Add `'search_cache_barcode_v2'` to `_legacyKeys`. Extend the comment above the key: v3 (#495) drops v2 entries because the barcode lookup used to save products without allergen severities, which rendered as Safe until the entry expired. Do not change `_cacheKey` (the text-search path always saved severities).

- [ ] **Step 4: Run the cache tests and confirm they pass**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/unit/services/search_cache_test.dart`
Expected: PASS.

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/unit/services/search_cache_barcode_test.dart`
Expected: PASS.

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/unit/services/search_cache_clock_test.dart`
Expected: PASS.

- [ ] **Step 5: Confirm no other reference to the old key remains**

Run: `git -C <repo> grep -n "search_cache_barcode_v2" -- app`
Expected: only `app/lib/services/search_cache.dart` (the `_legacyKeys` entry) and the two `search_cache_test.dart` tests from Step 1 (items 2 and 3).

- [ ] **Step 6: Commit**

```bash
git -C <repo> add app/lib/services/search_cache.dart app/test/unit/services/search_cache_test.dart app/test/unit/services/search_cache_barcode_test.dart
```
```bash
git -C <repo> commit -m "fix(cache): drop barcode entries cached without severities (#495)" -m "Barcode results cached by the old lookup have no allergen severities and would keep rendering as Safe for up to 30 minutes after the upgrade. The barcode cache moves to search_cache_barcode_v3, and v2 becomes a legacy key that is ignored and removed." -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"
```

---

### Task 3: Un-skip the E2E cases blocked on #495 and update the E2E docs

**Files:**
- Modify: `<repo>/app/integration_test/suite_a_test.dart` (lines 217-220, 262-266)
- Modify: `<repo>/app/integration_test/suite_b_test.dart` (lines 473-477)
- Modify: `<repo>/app/integration_test/suite_d_test.dart` (lines 229-231, 335-337)
- Modify: `<repo>/docs/testing/e2e-suites.md` (lines 160, 161, 199)
- Modify: `<repo>/docs/testing/e2e-suite-d.md` (lines 45, 68)

**Interfaces:**
- Consumes: Task 1 behaviour. A barcode-opened product has `containsAllergens` / `mayContainAllergens`.
- Produces: none (tests and docs only).

- [ ] **Step 1: Un-skip the four cases**

For each case below, delete the `// Skipped: spec divergence, see #495…` comment line directly above the case, and delete the `skip: true,` argument. Change nothing else in the test bodies.
- `suite_a_test.dart`: `PRF-01 adding sesame turns the sesame-only fixture from Safe to Avoid` and `PRF-02 removing peanut means the peanut-only fixture is no longer Avoid`.
- `suite_b_test.dart`: `SCN-01 (status) a scanned contains-peanut product is Avoid on details and in recent scans`.
- `suite_d_test.dart`: `HIS-01 (status) each injected scan keeps its product status` (it uses `_case(…, skip: true, …)`, so remove that named argument).

- [ ] **Step 2: Fix the stale FDB comment in `suite_d_test.dart`**

Replace the three-line comment above `const product = E2eProducts.containsPeanut;` in the `Product report` group with:

```dart
    // The Avoid fixture, opened through the scan path: peanutMilk's default
    // filter hides Avoid from lists. The FDB cases assert the report flow only.
```

- [ ] **Step 3: Update the E2E docs**

- `<repo>/docs/testing/e2e-suites.md`: in the Status column of rows PRF-01, PRF-02 and SCN-01 (status), replace `skipped → #495` with `run`.
- `<repo>/docs/testing/e2e-suite-d.md`: in row HIS-01 (status), replace `skipped → #495` with `run`. Replace the bullet `- **FDB opens the Avoid fixture by barcode.** …` with `- **FDB opens the Avoid fixture by barcode.** \`peanutMilk\`'s default filter hides Avoid products from lists, so the FDB cases reach the product through the scan path; they assert the report flow only.`

- [ ] **Step 4: Confirm no live #495 skip pointer remains**

Run: `git -C <repo> grep -n "#495" -- app docs/testing`
Expected: only `app/integration_test/support/suite_d/suite_d_shots.dart` (the screenshot description `Scan history statuses after barcode scans (#495)`, which stays), the new doc comments in `app/lib/models/product.dart` and `app/lib/services/search_cache.dart`, and the Task 1 and Task 2 test names and comments in `app/test/unit/services/`. No `skip`, no `skipped → #495`, no `until #495`.

- [ ] **Step 5: Analyze the integration suites**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter analyze integration_test`
Expected: `No issues found!`

Do NOT run `scripts/e2e/run.sh`, `just e2e-up`, `just e2e-seed` or `just e2e-web`: they reset and reseed a possibly shared local stack, and `app/e2e.env.json` is absent (see Risks).

- [ ] **Step 6: Commit**

```bash
git -C <repo> add app/integration_test/suite_a_test.dart app/integration_test/suite_b_test.dart app/integration_test/suite_d_test.dart docs/testing/e2e-suites.md docs/testing/e2e-suite-d.md
```
```bash
git -C <repo> commit -m "test(e2e): un-skip the scan status cases now that #495 is fixed" -m "PRF-01, PRF-02, SCN-01 (status) and HIS-01 (status) were skipped because a scanned product always showed Safe." -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"
```

---

### A5: Full verification (one command per call)

- [ ] **Step 1:** `env -C <repo>/app $HOME/development/flutter/bin/flutter pub get`. Expected: `Got dependencies!` (or `Resolving dependencies…` ending without error).
- [ ] **Step 2:** `env -C <repo>/app $HOME/development/flutter/bin/flutter analyze lib test`. Expected: `No issues found!`
- [ ] **Step 3:** `env -C <repo>/app $HOME/development/flutter/bin/flutter analyze integration_test`. Expected: `No issues found!`
- [ ] **Step 4:** `env -C <repo>/app $HOME/development/flutter/bin/flutter test --exclude-tags golden`. Expected: ends with `All tests passed!`. Record the final `+N` count (and any `~M` skipped) for the PR body.
- [ ] **Step 5:** Goldens: not run. No widget, theme or layout code changes. State this in the PR.

If any step fails, fix the cause inside this task's scope and re-run that step. If a failure is unrelated to this change (it also fails on `origin/master`), note it in the PR body, then continue.

### A6: Spec tracker (`index.md`): no change

`<repo>/docs/superpowers/specs/2026-05-19-stitch-screens/index.md` is **not** edited. This is a data-layer bug. The product-details-avoid (row 5) and search-scan (row 2) Code / V-Spec / V-Art cells describe the rendered screens, which already match the spec when given a correct `Product`. No status flips. Not editing the file also avoids a conflict with open PR #534, which edits it. State this in the PR.

### A7: Drift check

- [ ] **Step 1:** `git -C <repo> fetch origin`
- [ ] **Step 2:** `git -C <repo> log origin/master..HEAD --oneline`. Expected: exactly 4 commits: the plan commit (`docs(plan): …#495…`) plus the three task commits from this plan. If any other commit appears, STOP. Do not push. Report `STOPPED foreign commits on branch` with the list.
- [ ] **Step 3:** `git -C <repo> status --short`. Expected: only `?? .claude/jobs/`.

### A8: Push and open the PR

- [ ] **Step 1:** `git -C <repo> push -u origin agent/issue-495-barcode-severities`
- [ ] **Step 2:** Write the PR body with the Write tool to `<scratch>/pr-495.md` (the session scratchpad, not the repo). Content:

```markdown
Closes #495

## What was wrong
`ProductService.searchProduct(barcode)` filled only the legacy `Product.allergenIds`, never `Product.allergens` with each `product_allergens` severity. `containsAllergens` / `mayContainAllergens` were empty, so every scanned product showed **Safe**, even one that contains the user's allergen. Safety-critical.

## Changes
- `ProductAllergen.fromJson` (`app/lib/models/product.dart`): one `product_allergens` row mapper, used by `searchProducts`, `searchProduct` and `getById`. The barcode path now fills `allergens` (and still fills `allergenIds`). Unknown severities still resolve fail-safe to `contains` (#105). A row without a joined name keeps the `לא ידוע` fallback.
- `SearchCache`: the barcode cache moves to `search_cache_barcode_v3`. `v2` entries were saved without severities and would keep rendering as Safe for up to 30 minutes after the upgrade, so they are now ignored and removed.
- Un-skipped E2E cases PRF-01, PRF-02 (Suite A), SCN-01 (status) (Suite B) and HIS-01 (status) (Suite D). Updated `docs/testing/e2e-suites.md` and `docs/testing/e2e-suite-d.md`.

## Verification
- `flutter analyze lib test`: <result>
- `flutter analyze integration_test`: <result>
- `flutter test --exclude-tags golden`: <result, with the +N count>
- New regression tests: `test/unit/services/product_service_barcode_test.dart` (group `… allergen severities (#495)`), `test/unit/services/search_cache_test.dart` (v2 barcode entry is a miss).
- Integration suites were **not run locally**. Running them resets and reseeds the shared local Supabase stack. The un-skipped cases pass `flutter analyze`. The nightly E2E job covers them.
- Goldens not run: no UI change.
- `index.md` not edited: no screen status changes (data-layer fix). This also avoids a conflict with #534.

## Known limitation
Scan-history rows store the status from scan time. Rows recorded by the buggy build stay "Safe" until the product is scanned or opened again.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
```

Fill each `<result>` from A5 before creating the PR.

- [ ] **Step 3:** `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-495-barcode-severities --title "fix(scan): a scanned product keeps its allergen severities (#495)" --body-file <scratch>/pr-495.md`. Record the PR URL.

### A9: Close the loop

- [ ] **Step 1:** `gh issue comment 495 --repo Maortz/allergy-detector --body "Implementation PR: <PR URL>. The barcode lookup now maps allergen severities through a shared ProductAllergen.fromJson; PRF-01/PRF-02, SCN-01 (status) and HIS-01 (status) are un-skipped."`
- [ ] **Step 2:** `gh issue edit 495 --repo Maortz/allergy-detector --remove-label agent-in-progress`
- [ ] **Step 3:** `git -C <repo> checkout master`
