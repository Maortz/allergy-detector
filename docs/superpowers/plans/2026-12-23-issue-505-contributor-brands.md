# Issue #505: contributors get the catalog brand list and may add a brand (stored unverified)

> **For the execution agent:** execute this plan task by task, inline, in order.
> Each task is test-first: write the test, run it and see it fail, write the
> code, run it and see it pass, then commit. `<repo>` stands for the repository
> root (your checkout); substitute your real path when you run a command, but
> never write it into anything committed or published.

**Goal:** make add-product step 1 usable for an ordinary (non-admin) contributor:
(1) the brand dropdown lists the catalog brands, and (2) the inline "add a new
brand" flow can create a brand, stored as unverified.

**Spec / decision:**
- `docs/superpowers/specs/2026-05-19-stitch-screens/add-product-step-1-barcode.md`
  §6 (brand list fetched from Supabase `brands`) and §7.7 (a free-text brand
  becomes a new `brands` row with `is_verified = false`).
- Maintainer decision on #505 (2026-12-21) is the spec for part 2:
  authenticated contributors may insert a brand row only with
  `is_verified = false` (the column added by #543 / migration
  `20261218000000_add_brands_admin_columns.sql`); admins approve it later in
  the admin brands screen. New RLS insert policy that rejects
  `is_verified = true`, plus a migration and a policy test. Part 1 (pass brands
  into the wizard from `MainContainer`) goes in the same PR.

**Branch:** `agent/issue-505-contributor-brands` (already created off
`origin/master` at `820b53e`; A3 is done). Execution starts at Task 1.

**Architecture:**
- Data access stays in services: `BrandService.fetchBrandNames()` (new) reads
  the names; `ProductService.addBrand` / `addProduct` send `is_verified: false`
  explicitly on their brand inserts.
- `MainContainer` (the host that already owns the wizard route and passes
  `allergens` / `profile`) loads the names once in `initState`, awaits that
  load when the user opens the wizard (instant in practice), retries once if
  the list is empty (a failed or too-early load), passes the list as
  `AddProductWizard.brands`, and reloads after the wizard route closes so a
  brand added inline is listed next time. The wizard API is unchanged
  (`brands` is already a `List<String>` parameter with `didUpdateWidget`
  handling). Injection seam for tests: optional
  `MainContainer.loadBrandNames`.
- DB: new permissive policy `brands_contributor_insert_unverified`
  `for insert to authenticated with check (is_verified = false)`. Permissive
  policies are OR'd, so admins keep inserting any row via
  `brands_admin_insert`; a non-admin `is_verified = true` insert matches
  neither and fails with `42501`; `anon` (no session) still cannot insert;
  there is no non-admin update policy, so a contributor cannot verify their
  row later. Every install signs in anonymously (`AuthService.ensureSession`),
  so every app user has the `authenticated` role; that is what makes the
  feature work in the MVP (the E2E contributor is such an anonymous session).

**Tech stack:** Flutter 3.47.7 / Dart, `supabase_flutter` (PostgREST),
`flutter_test`, plain SQL migrations, PostgreSQL RLS.

## Environment notes (from the orchestrator)

- Put the Flutter 3.47.7 SDK's `bin` directory on `PATH` in every shell that
  runs `flutter` / `dart` (the orchestrator gives the location).
- `gh` works only through `gh api` (REST) here. `R=Maortz/allergy-detector`.
- No Docker daemon and no Supabase CLI: schema parity
  (`scripts/e2e/check-schema-parity.sh`) and the E2E suites cannot run
  locally. They run in CI / the nightly E2E job. The PR body must say so.
- A local PostgreSQL 16 is installed; Task 7 uses it for an optional,
  uncommitted policy check in a scratch cluster. Install nothing.
- Commit footer: `Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>`.
- Hard rules: never merge or approve a PR, never force-push, never push to
  master, touch no issue other than #505.

## Scope guard

Issue #506 (add-product submit also creates a `pending_reviews` row) is next in
the queue and touches the same area (`ProductService.addProduct`, Suite C's
`ADD-01 (review queue)` / `MYR-01` skips). Do **not** touch the
`pending_reviews` path or those two skipped tests here. Do not change the
wizard's UI (no golden changes expected).

## File structure

| File | Change |
|---|---|
| `supabase/migrations/20261223210000_add_brands_contributor_insert.sql` | **new**: guarded `create policy brands_contributor_insert_unverified` |
| `supabase/schema.sql` | add the same policy right after `brands_admin_insert` (not after `brands_admin_delete`, where open PR #611 inserts) |
| `app/test/tool/brands_contributor_insert_policy_test.dart` | **new**: offline policy test over `schema.sql` + the migration |
| `app/lib/services/brand_service.dart` | add `fetchBrandNames()` |
| `app/test/unit/services/brand_service_test.dart` | add a `fetchBrandNames` group at the end |
| `app/lib/services/product_service.dart` | `is_verified: false` on both brand inserts; doc comment |
| `app/test/unit/services/product_service_brand_insert_test.dart` | **new**: request-body tests for both inserts |
| `app/lib/screens/main_container.dart` | `loadBrandNames` param, `_brandNames` state, async `_navigateToAddProduct` passing `brands:` |
| `app/test/widgets/screens/main_container_add_product_brands_test.dart` | **new**: widget tests for the hand-off |
| `app/integration_test/suite_c_test.dart` | un-skip `ADD-01 (brand list)` / `ADD-01 (new brand)`; new-brand DB assert; ADM-04 RLS updated to the new policy |
| `docs/testing/e2e-suite-c.md` | the three case rows above |
| `docs/superpowers/specs/2026-05-19-stitch-screens/add-product-step-1-barcode.md` | §6 brand list, §7.7, S1-7 row notes |
| `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` | row 6 only (A6) |

Migration timestamp `20261223210000` sorts after every migration on master and
in the open PRs (#606 `20261223000000`, #611 `20261223100000`, #620
`20261223200000`).

---

## Task 0: commit the plan

- [ ] **Step 1:** confirm the branch and a clean tree (the plan file is the only untracked file):

```bash
git -C <repo> branch --show-current
```
Expected: `agent/issue-505-contributor-brands`.

```bash
git -C <repo> status --short
```
Expected: only `?? docs/superpowers/plans/2026-12-23-issue-505-contributor-brands.md`.

- [ ] **Step 2:** commit it:

```bash
git -C <repo> add docs/superpowers/plans/2026-12-23-issue-505-contributor-brands.md
```

```bash
git -C <repo> commit -m "docs(plan): issue #505 contributor brands plan

Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"
```

---

## Task 1: RLS policy test (red)

**Files:** create `app/test/tool/brands_contributor_insert_policy_test.dart`.

- [ ] **Step 1:** write the test:

```dart
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// `flutter test` runs from app/, so the repo's supabase/ is one level up.
const _schemaPath = '../supabase/schema.sql';
const _migrationPath =
    '../supabase/migrations/20261223210000_add_brands_contributor_insert.sql';

/// [sql] without `--` line comments, whitespace collapsed to single spaces,
/// so a statement matches however it is wrapped.
String _normalized(String sql) => sql
    .replaceAll(RegExp(r'--[^\n]*'), '')
    .replaceAll(RegExp(r'\s+'), ' ');

/// Names of the `for insert` policies [sql] creates on `brands`.
Set<String> _brandInsertPolicies(String sql) => {
      for (final m in RegExp(
        r'create policy "([^"]+)" on (?:public\.)?brands for insert\b',
      ).allMatches(_normalized(sql)))
        m.group(1)!,
    };

/// The contributor policy of the maintainer's 2026-12-21 decision on #505:
/// insert only, only for signed-in clients, only unverified rows.
const _contributorPolicy =
    'create policy "brands_contributor_insert_unverified" on brands '
    'for insert to authenticated with check (is_verified = false)';

void main() {
  group('brands contributor insert policy (#505)', () {
    late String schema;
    late String migration;

    setUpAll(() {
      schema = File(_schemaPath).readAsStringSync();
      migration = File(_migrationPath).readAsStringSync();
    });

    test('schema.sql lets authenticated clients insert unverified brands only',
        () {
      expect(_normalized(schema), contains('$_contributorPolicy;'));
    });

    test('the #505 migration creates the same policy, guarded so a re-run is '
        'a no-op', () {
      final sql = _normalized(migration);
      expect(sql, contains(_contributorPolicy));
      expect(
        sql,
        contains("policyname = 'brands_contributor_insert_unverified'"),
      );
      expect(sql, contains('if not exists ( select 1 from pg_policies'));
    });

    test('brands has exactly two insert policies: admins (any row) and '
        'contributors (unverified rows)', () {
      expect(_brandInsertPolicies(schema),
          {'brands_admin_insert', 'brands_contributor_insert_unverified'});
      expect(
        _normalized(schema),
        contains('create policy "brands_admin_insert" on brands '
            'for insert with check (public.is_admin());'),
      );
    });

    test('no update policy lets a non-admin verify a brand', () {
      final updates = {
        for (final m in RegExp(
          r'create policy "([^"]+)" on (?:public\.)?brands for update\b',
        ).allMatches(_normalized(schema)))
          m.group(1)!,
      };
      expect(updates, {'brands_admin_update'});
      expect(
        _normalized(schema),
        contains('create policy "brands_admin_update" on brands for update '
            'using (public.is_admin()) with check (public.is_admin());'),
      );
    });
  });
}
```

- [ ] **Step 2:** run it and see it fail (no policy in `schema.sql`, no migration file):

```bash
env -C <repo>/app flutter test test/tool/brands_contributor_insert_policy_test.dart
```
Expected: FAIL (first test: no match; migration test: `PathNotFoundException`).

## Task 2: migration + schema.sql (green)

**Files:** create `supabase/migrations/20261223210000_add_brands_contributor_insert.sql`; modify `supabase/schema.sql`.

- [ ] **Step 1:** create the migration with exactly this content:

```sql
-- Issue #505 — contributors may add a brand, stored unverified.
--
-- add-product-step-1-barcode.md §7.7: a contributor whose brand is missing
-- adds it from the add-product wizard, and the new name becomes a `brands`
-- row with is_verified = false. Until now brands_admin_insert was the only
-- insert policy, so every non-admin brand insert failed RLS (42501) and a
-- product with a missing brand could not be added at all.
--
-- Maintainer decision (2026-12-21): a signed-in client (role `authenticated`;
-- every install signs in anonymously, so every app user has it) may insert a
-- brand only with is_verified = false; an admin approves it later in the
-- admin brands screen. Permissive policies are OR'd: admins still insert
-- verified rows through brands_admin_insert, a non-admin insert with
-- is_verified = true matches neither policy and is rejected, and the `anon`
-- role (no session) still cannot insert. There is no non-admin update policy,
-- so a contributor cannot verify the row afterwards either.
--
-- Idempotent: `create policy` has no `if not exists`, so the create is guarded
-- and re-applying this migration, or applying it on a DB built from
-- schema.sql, is a no-op.
do $$
begin
  if not exists (
    select 1 from pg_policies
    where schemaname = 'public' and tablename = 'brands'
      and policyname = 'brands_contributor_insert_unverified'
  ) then
    execute 'create policy "brands_contributor_insert_unverified" on brands
      for insert to authenticated with check (is_verified = false)';
  end if;
end
$$;
```

- [ ] **Step 2:** in `supabase/schema.sql`, insert the policy **directly after**
the existing `brands_admin_insert` statement and its blank line, before
`create policy "brands_admin_update"`. Keep this position: open PR #611 adds
its block after `brands_admin_delete`, and a trial merge showed this position
merges cleanly with #611, #606 and #620. Result:

```sql
create policy "brands_admin_insert" on brands
  for insert with check (public.is_admin());

-- Contributors add brands unverified (issue #505, add-product-step-1-barcode.md
-- §7.7). Any signed-in client (every install signs in anonymously, so every app
-- user has the `authenticated` role) may insert a brand only with
-- is_verified = false; an admin approves it later in the admin brands screen.
-- Policies are OR'd, so admins still insert verified rows through
-- brands_admin_insert, and a non-admin insert with is_verified = true is
-- rejected. `anon` (no session) still cannot insert.
-- Migration: supabase/migrations/20261223210000_add_brands_contributor_insert.sql (issue #505).
create policy "brands_contributor_insert_unverified" on brands
  for insert to authenticated with check (is_verified = false);

create policy "brands_admin_update" on brands
  for update using (public.is_admin()) with check (public.is_admin());
```

Do not edit the stale "No write policies are defined" catalog comment near
the top or the "Admin-only brand mutations" comment (out of scope; keeps the
diff away from other PRs).

- [ ] **Step 3:** run the policy test:

```bash
env -C <repo>/app flutter test test/tool/brands_contributor_insert_policy_test.dart
```
Expected: 4 tests pass.

- [ ] **Step 4:** the existing schema tools still pass:

```bash
env -C <repo>/app flutter test test/tool/schema_parity_test.dart test/tool/brands_schema_columns_test.dart
```
Expected: all pass.

- [ ] **Step 5:** commit:

```bash
git -C <repo> add supabase/migrations/20261223210000_add_brands_contributor_insert.sql supabase/schema.sql app/test/tool/brands_contributor_insert_policy_test.dart
```

```bash
git -C <repo> commit -m "feat(db): contributors may insert brands, unverified only (#505)

New RLS policy brands_contributor_insert_unverified: the authenticated
role may insert a brands row only with is_verified = false (maintainer
decision 2026-12-21). Admins keep brands_admin_insert. Migration
20261223210000_add_brands_contributor_insert.sql, offline policy test.

Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"
```

## Task 3: `BrandService.fetchBrandNames` (test first)

**Files:** modify `app/test/unit/services/brand_service_test.dart`, `app/lib/services/brand_service.dart`.

- [ ] **Step 1:** append a new group at the end of `main()` in
`brand_service_test.dart` (after the closing `});` of the `BrandService (#503)`
group, before the final `}`). It reuses the file's `_RecordingHttpClient`,
`_serviceWith` and imports:

```dart
  group('BrandService.fetchBrandNames (#505)', () {
    test('selects only name_he, ordered by name_he, and lists each name once',
        () async {
      final httpClient = _RecordingHttpClient(
        getBody: jsonEncode([
          {'name_he': 'אסם'},
          {'name_he': 'תנובה'},
          {'name_he': 'תנובה'},
        ]),
      );

      final names = await _serviceWith(httpClient).fetchBrandNames();

      final request = httpClient.requests.single;
      expect(request.url.path, endsWith('/rest/v1/brands'));
      expect(request.url.queryParameters['select'], 'name_he');
      expect(request.url.queryParameters['order'], startsWith('name_he.asc'));
      expect(names, ['אסם', 'תנובה']);
    });

    test('surfaces a PostgREST error', () async {
      final httpClient = _RecordingHttpClient(
        getStatus: 400,
        getBody: '{"code":"42703","message":"column brands.name_he does not '
            'exist","details":null,"hint":null}',
      );

      await expectLater(
        _serviceWith(httpClient).fetchBrandNames(),
        throwsA(isA<PostgrestException>()
            .having((e) => e.code, 'code', '42703')),
      );
    });
  });
```

- [ ] **Step 2:** run and see it fail (method does not exist):

```bash
env -C <repo>/app flutter test test/unit/services/brand_service_test.dart
```
Expected: compile error, `fetchBrandNames` isn't defined.

- [ ] **Step 3:** in `brand_service.dart`, add above `saveBrand`:

```dart
  /// Distinct catalog brand names, א→ת, for the add-product wizard's step-1
  /// dropdown (add-product-step-1-barcode.md §6, #505). `name_he` has no
  /// unique constraint and a [DropdownButton] asserts on duplicate item
  /// values, so a repeated name is listed once.
  Future<List<String>> fetchBrandNames() async {
    final response = await _client
        .from('brands')
        .select('name_he')
        .order('name_he', ascending: true);
    return <String>{
      for (final row in response) row['name_he'] as String,
    }.toList();
  }
```

(The set literal keeps insertion order, so the server's order survives.
All brands are listed, verified or not: a contributor's unverified brand must
be pickable by the next contributor instead of being re-created.)

- [ ] **Step 4:** run:

```bash
env -C <repo>/app flutter test test/unit/services/brand_service_test.dart
```
Expected: all pass (10 tests).

- [ ] **Step 5:** commit:

```bash
git -C <repo> add app/lib/services/brand_service.dart app/test/unit/services/brand_service_test.dart
```

```bash
git -C <repo> commit -m "feat(brands): BrandService.fetchBrandNames for the add-product dropdown (#505)

Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"
```

## Task 4: brand inserts say `is_verified: false` (test first)

**Files:** create `app/test/unit/services/product_service_brand_insert_test.dart`; modify `app/lib/services/product_service.dart`.

- [ ] **Step 1:** write the test:

```dart
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:app/services/product_service.dart';

/// Records every PostgREST request. GETs find no existing brand; POSTs answer
/// with [_postBody] for the request's path.
class _RecordingHttpClient extends http.BaseClient {
  final List<http.Request> requests = [];

  static String _postBody(Uri url) {
    if (url.path.endsWith('/rest/v1/rpc/add_product_with_allergens')) {
      return jsonEncode([
        {'id': 'p1', 'name_he': 'מוצר', 'brand_id': 'b-new'},
      ]);
    }
    // `.single()` asks for one JSON object.
    return jsonEncode({'id': 'b-new', 'name_he': 'מותג חדש'});
  }

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    requests.add(request as http.Request);
    final body = request.method == 'GET' ? '[]' : _postBody(request.url);
    return http.StreamedResponse(
      Stream.value(utf8.encode(body)),
      request.method == 'GET' ? 200 : 201,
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

/// The JSON body of the single POST to `/rest/v1/brands`.
Map<String, dynamic> _brandInsert(_RecordingHttpClient httpClient) {
  final insert = httpClient.requests.singleWhere(
      (r) => r.method == 'POST' && r.url.path.endsWith('/rest/v1/brands'));
  return jsonDecode(insert.body) as Map<String, dynamic>;
}

void main() {
  // RLS (brands_contributor_insert_unverified) lets a non-admin insert a
  // brand only with is_verified = false, so the client says so explicitly.
  group('ProductService brand inserts are unverified (#505)', () {
    test('addBrand inserts a new brand with is_verified false', () async {
      final httpClient = _RecordingHttpClient();

      final name = await _serviceWith(httpClient).addBrand('מותג חדש');

      expect(name, 'מותג חדש');
      expect(_brandInsert(httpClient), {
        'name_he': 'מותג חדש',
        'trust_score': 0.5,
        'is_verified': false,
      });
    });

    test('addProduct with an unknown brand name inserts it with is_verified '
        'false', () async {
      final httpClient = _RecordingHttpClient();

      await _serviceWith(httpClient)
          .addProduct(nameHe: 'מוצר', brandName: 'מותג חדש');

      expect(_brandInsert(httpClient), {
        'name_he': 'מותג חדש',
        'trust_score': 0.5,
        'is_verified': false,
      });
    });
  });
}
```

- [ ] **Step 2:** run and see both fail (body lacks `is_verified`):

```bash
env -C <repo>/app flutter test test/unit/services/product_service_brand_insert_test.dart
```
Expected: 2 failures.

- [ ] **Step 3:** in `product_service.dart`:

In `addProduct`, the brand insert becomes:

```dart
        final newBrand = await _client
            .from('brands')
            .insert({
              'name_he': brandName,
              'trust_score': 0.5,
              // RLS lets a non-admin insert only unverified brands (#505).
              'is_verified': false,
            })
            .select()
            .single();
```

In `addBrand`, update the doc comment and the insert:

```dart
  /// Inserts a new vendor/brand by Hebrew name and returns the stored name.
  /// Mirrors the brand auto-create already performed inside [addProduct] so the
  /// add-product wizard can create a vendor inline (#266). Reuses an existing
  /// brand with the same [nameHe] instead of inserting a duplicate row, since
  /// there is no DB-level unique constraint on `name_he`. A new brand is stored
  /// unverified (`is_verified = false`), the only kind RLS lets a non-admin
  /// insert; an admin approves it in the admin brands screen (#505).
  Future<String> addBrand(String nameHe) async {
    final existing = await _client
        .from('brands')
        .select('name_he')
        .eq('name_he', nameHe)
        .maybeSingle();
    if (existing != null) return existing['name_he'] as String;

    final row = await _client
        .from('brands')
        // RLS lets a non-admin insert only unverified brands (#505).
        .insert({'name_he': nameHe, 'trust_score': 0.5, 'is_verified': false})
        .select('name_he')
        .single();
    return row['name_he'] as String;
  }
```

- [ ] **Step 4:** run:

```bash
env -C <repo>/app flutter test test/unit/services/product_service_brand_insert_test.dart test/unit/services/product_service_test.dart test/unit/services/product_service_barcode_test.dart
```
Expected: all pass.

- [ ] **Step 5:** commit:

```bash
git -C <repo> add app/lib/services/product_service.dart app/test/unit/services/product_service_brand_insert_test.dart
```

```bash
git -C <repo> commit -m "fix(add-product): brand inserts are explicitly unverified (#505)

Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"
```

## Task 5: `MainContainer` passes the brand names to the wizard (test first)

**Files:** create `app/test/widgets/screens/main_container_add_product_brands_test.dart`; modify `app/lib/screens/main_container.dart`.

- [ ] **Step 1:** write the widget test (never `pumpAndSettle`: the Scan tab's laser repeats forever):

```dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:app/models/user_profile.dart';
import 'package:app/screens/add_product_screen.dart';
import 'package:app/screens/community_screen.dart';
import 'package:app/screens/main_container.dart';

/// Issue #505 part 1: the add-product entry point in [MainContainer] hands the
/// catalog brand names to the wizard, so the step-1 dropdown lists them
/// (add-product-step-1-barcode.md §6).
// Never pumpAndSettle here: the Scan tab's laser animation repeats forever.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

const _profile = UserProfile(hasCompletedOnboarding: true);

Future<void> _pumpMain(
  WidgetTester tester,
  Future<List<String>> Function() loadBrandNames,
) async {
  await tester.pumpWidget(MaterialApp(
    home: MainContainer(
      userProfile: _profile,
      allergens: const [],
      onProfileUpdated: (_) {},
      loadBrandNames: loadBrandNames,
    ),
  ));
  await tester.pump();
}

Future<void> _openWizard(WidgetTester tester) async {
  final community = tester.widget<CommunityScreen>(
      find.byType(CommunityScreen, skipOffstage: false));
  community.onAddProductTap!();
  await _settle(tester);
}

AddProductWizard _wizard(WidgetTester tester) =>
    tester.widget<AddProductWizard>(find.byType(AddProductWizard));

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('Community "add product" opens the wizard with the catalog '
      'brand names', (tester) async {
    await _pumpMain(tester, () async => ['אסם', 'תנובה']);

    await _openWizard(tester);

    expect(_wizard(tester).brands, ['אסם', 'תנובה']);
  });

  testWidgets('the brand names are reloaded after the wizard closes',
      (tester) async {
    var calls = 0;
    await _pumpMain(tester, () async {
      calls++;
      return calls == 1 ? ['אסם'] : ['אסם', 'מותג חדש'];
    });

    await _openWizard(tester);
    expect(_wizard(tester).brands, ['אסם']);

    Navigator.of(tester.element(find.byType(AddProductWizard))).pop();
    await _settle(tester);
    await _openWizard(tester);

    expect(_wizard(tester).brands, ['אסם', 'מותג חדש']);
  });

  testWidgets('a failed load still opens the wizard, retried once, with an '
      'empty brand list', (tester) async {
    var calls = 0;
    await _pumpMain(tester, () async {
      calls++;
      throw Exception('network down');
    });

    await _openWizard(tester);

    expect(_wizard(tester).brands, isEmpty);
    expect(calls, 2, reason: 'the startup load and one retry on open');
  });

  testWidgets('an empty startup load is retried when the wizard opens',
      (tester) async {
    var calls = 0;
    await _pumpMain(tester, () async {
      calls++;
      return calls == 1 ? <String>[] : ['אסם'];
    });

    await _openWizard(tester);

    expect(_wizard(tester).brands, ['אסם']);
  });
}
```

- [ ] **Step 2:** run and see it fail (`loadBrandNames` is not a parameter):

```bash
env -C <repo>/app flutter test test/widgets/screens/main_container_add_product_brands_test.dart
```
Expected: compile error, no named parameter `loadBrandNames`.

- [ ] **Step 3:** edit `app/lib/screens/main_container.dart`.

Import (keep alphabetical order of the `../services/` imports):

```dart
import '../models/user_profile.dart';
import '../services/brand_service.dart';
import '../services/scan_history_service.dart';
```

Widget field, right after `final ValueChanged<ThemeMode>? onThemeModeChanged;`:

```dart
  /// Loads the catalog brand names the add-product wizard's step-1 dropdown
  /// lists (add-product-step-1-barcode.md §6, #505). Injected for tests; null
  /// uses [BrandService.fetchBrandNames] on the Supabase client. A failed load
  /// (or no Supabase, as in widget tests) gives the wizard an empty list.
  final Future<List<String>> Function()? loadBrandNames;
```

Constructor: add `this.loadBrandNames,` after `this.onThemeModeChanged,`.

State field, right after `bool _communityStatsError = false;`:

```dart
  /// Catalog brand names for the add-product wizard (#505). Loaded in
  /// [initState] so opening the wizard does not wait on the network, and
  /// reloaded each time the wizard closes so a brand added there is listed
  /// the next time.
  late Future<List<String>> _brandNames;
```

In `initState`, right after `_loadScanHistory();`:

```dart
    _brandNames = _loadBrandNames();
```

New method, right before `Future<void> _loadScanHistory() async {`:

```dart
  Future<List<String>> _loadBrandNames() async {
    try {
      final load = widget.loadBrandNames ??
          BrandService(Supabase.instance.client).fetchBrandNames;
      return await load();
    } catch (e) {
      // `Supabase.instance` asserts when uninitialised (widget tests); a
      // network or RLS error lands here too. The wizard still opens, with
      // only the "add a new brand" entry.
      debugPrint('brand names load failed: $e');
      return const [];
    }
  }
```

Replace `_navigateToAddProduct` with:

```dart
  Future<void> _navigateToAddProduct() async {
    var brands = await _brandNames;
    // An empty list means the startup load failed (or the catalog was empty
    // then): try once more before opening the wizard.
    if (brands.isEmpty) brands = await (_brandNames = _loadBrandNames());
    if (!mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => AddProductWizard(
          allergens: widget.allergens,
          brands: brands,
          profile: widget.userProfile,
          onReturnToCommunity: () {
            Navigator.pop(context);
            _onNavIndexChanged(2);
          },
        ),
      ),
    );
    // A brand added in the wizard is listed the next time it opens.
    if (mounted) _brandNames = _loadBrandNames();
  }
```

(`onAddProductTap: _navigateToAddProduct` still type-checks: a
`Future<void> Function()` is a valid `VoidCallback`.)

- [ ] **Step 4:** run the new test and the existing #550 hand-off test:

```bash
env -C <repo>/app flutter test test/widgets/screens/main_container_add_product_brands_test.dart test/widgets/screens/main_container_add_product_profile_test.dart
```
Expected: 5 tests pass. The #550 test prints `brand names load failed: ... You must initialize the supabase instance` twice; that is the intended no-Supabase path, not a failure.

- [ ] **Step 5:** commit:

```bash
git -C <repo> add app/lib/screens/main_container.dart app/test/widgets/screens/main_container_add_product_brands_test.dart
```

```bash
git -C <repo> commit -m "fix(add-product): MainContainer passes the catalog brands to the wizard (#505)

The step-1 dropdown was empty because the wizard route never got brands.
MainContainer loads the names in initState (BrandService.fetchBrandNames),
retries once on an empty list, passes them as AddProductWizard.brands,
and reloads after the wizard closes.

Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"
```

## Task 6: E2E Suite C follows the new behaviour

These run only against a live local stack (nightly E2E / `scripts/e2e/run.sh
web suite_c_test.dart`), which is unavailable here. `flutter analyze` covers
them; the PR body says they were not run.

**Files:** modify `app/integration_test/suite_c_test.dart`, `docs/testing/e2e-suite-c.md`.

- [ ] **Step 1:** un-skip `ADD-01 (brand list)`. Replace:

```dart
    // Skipped: spec divergence, see #505.
    testWidgets('ADD-01 (brand list) step 1 lists the catalog brands (spec §6)', skip: true, (tester) async {
```
with:
```dart
    // #505: MainContainer loads the catalog brands and passes them in.
    testWidgets('ADD-01 (brand list) step 1 lists the catalog brands (spec §6)', (tester) async {
```

- [ ] **Step 2:** un-skip `ADD-01 (new brand)` and assert the row is unverified. Replace:

```dart
    // Skipped: spec divergence, see #505.
    testWidgets('ADD-01 (new brand) a contributor can add a brand that is not in the catalog', skip: true, (tester) async {
```
with:
```dart
    // #505: brands_contributor_insert_unverified lets a non-admin insert an
    // unverified brand.
    testWidgets('ADD-01 (new brand) a contributor can add a brand that is not in the catalog', (tester) async {
```
and, at the end of that test, replace:
```dart
      expect(find.text(AddProductPage.brandAddFailed), findsNothing);
      expect(w.brandShown(name), isTrue);
    });
```
with:
```dart
      expect(find.text(AddProductPage.brandAddFailed), findsNothing);
      expect(w.brandShown(name), isTrue);
      expect(await suiteDb.brandVerified(name), isFalse, reason: 'stored unverified for an admin to approve');
    });
```

Leave `ADD-01 (review queue)` and `MYR-01` skipped (#506).

- [ ] **Step 3:** ADM-04 RLS. Its first assertion (a plain non-admin insert is
denied) is now wrong by design. Do **not** rename the test (open PR #612
inserts a test right above it; the title line is its merge context). Replace:

```dart
      await expectLater(app.from('brands').insert({'name_he': name, 'trust_score': 0.5}), rls());

      await db.setAdmin(uid, isAdmin: true);
```
with:
```dart
      // #505: a non-admin may insert a brand only unverified, and cannot verify it afterwards.
      await expectLater(app.from('brands').insert({'name_he': name, 'trust_score': 0.5, 'is_verified': true}), rls());
      final contributed = SuiteCData.brandName('rls-unverified');
      await app.from('brands').insert({'name_he': contributed, 'trust_score': 0.5});
      expect(await suiteDb.brandVerified(contributed), isFalse);
      final selfVerified = await app.from('brands').update({'is_verified': true}).eq('name_he', contributed).select('id');
      expect(selfVerified, isEmpty, reason: 'only admins verify a brand');
      expect(await suiteDb.brandVerified(contributed), isFalse);

      await db.setAdmin(uid, isAdmin: true);
```
and the post-demotion insert at the end of the test, replace:
```dart
      await expectLater(
          app.from('brands').insert({'name_he': SuiteCData.brandName('rls-2'), 'trust_score': 0.5}), rls());
```
with:
```dart
      await expectLater(
          app.from('brands').insert({'name_he': SuiteCData.brandName('rls-2'), 'trust_score': 0.5, 'is_verified': true}),
          rls());
```

(The verified insert of `name` is denied, so the admin's later insert of
`name` is still the only row with that name and the admin update still
matches exactly one row. `E2E-C rls-unverified` is deleted by
`SuiteCDb.restore` through the reserved `E2E-C ` prefix.)

- [ ] **Step 4:** `docs/testing/e2e-suite-c.md`, three rows. Replace:

```
| ADD-01 (brand list) | Step 1's brand menu lists the catalog brands (spec §6) | skipped → #505 |
| ADD-01 (new brand) | A contributor can add a brand that is not in the catalog | skipped → #505 |
```
with:
```
| ADD-01 (brand list) | Step 1's brand menu lists the catalog brands (spec §6); `MainContainer` loads them and passes them to the wizard (#505) | runs |
| ADD-01 (new brand) | A contributor can add a brand that is not in the catalog; the row is stored with `is_verified = false` (#505) | runs |
```
and replace the ADM-04 row:
```
| ADM-04 | `brands` RLS through the app's session: insert denied (`42501`) as non-admin; insert + update allowed as admin; after a mid-session demotion the update affects no row and a new insert is denied | runs |
```
with:
```
| ADM-04 | `brands` RLS through the app's session: as non-admin, a verified insert is denied (`42501`), an unverified insert is allowed and cannot be verified by its author (#505); insert + update allowed as admin; after a mid-session demotion the update affects no row and a new verified insert is denied | runs |
```

- [ ] **Step 5:** analyze (covers `integration_test/`):

```bash
env -C <repo>/app flutter analyze --no-fatal-infos
```
Expected: `No issues found!`

- [ ] **Step 6:** commit:

```bash
git -C <repo> add app/integration_test/suite_c_test.dart docs/testing/e2e-suite-c.md
```

```bash
git -C <repo> commit -m "test(e2e): un-skip ADD-01 brand cases, ADM-04 follows the contributor policy (#505)

Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"
```

## Task 7: optional policy check on a scratch PostgreSQL (not committed)

Runs the real migration file twice against a minimal stand-in of the `brands`
RLS setup and checks every case of the decision. Skip this task (and say so in
the PR body) if PostgreSQL 16 is not usable; never install anything. The shell
here runs as root, and `initdb` refuses root, so the cluster runs as the
`postgres` OS user in a temporary directory. Run from `<repo>`:

```bash
set -e
PG_BIN=/usr/lib/postgresql/16/bin
T=$(mktemp -d); chown postgres "$T"
AS_PG="runuser -u postgres -- env PATH=$PG_BIN:$PATH"
$AS_PG initdb -D "$T/data" -A trust -U postgres >/dev/null
$AS_PG pg_ctl -D "$T/data" -o "-p 55432 -k $T -c listen_addresses=''" -l "$T/log" start >/dev/null
cp supabase/migrations/20261223210000_add_brands_contributor_insert.sql "$T/mig.sql"; chmod a+r "$T/mig.sql"
P="psql -h $T -p 55432 -U postgres -v ON_ERROR_STOP=1 -q"
$P <<'EOF'
create role anon nologin; create role authenticated nologin;
create table brands (id serial primary key, name_he text not null, trust_score float not null default 0.5, is_verified boolean not null default false);
grant select, insert, update on brands to anon, authenticated; grant usage on sequence brands_id_seq to anon, authenticated;
create table admin_flag (v boolean); insert into admin_flag values (false); grant select on admin_flag to anon, authenticated;
create function public.is_admin() returns boolean language sql stable as $f$ select v from admin_flag $f$;
alter table brands enable row level security;
create policy "brands_public_read" on brands for select using (true);
create policy "brands_admin_insert" on brands for insert with check (public.is_admin());
create policy "brands_admin_update" on brands for update using (public.is_admin()) with check (public.is_admin());
EOF
$P -f "$T/mig.sql"; $P -f "$T/mig.sql"; echo "1 migration applied twice: ok"
$P -c "set role authenticated; insert into brands (name_he) values ('contrib-default');" && echo "2 contributor default insert: ok"
$P -c "set role authenticated; insert into brands (name_he, is_verified) values ('contrib-verified', true);" 2>&1 | grep -q "row-level security" && echo "3 contributor verified insert: denied"
$P -c "set role anon; insert into brands (name_he) values ('anon');" 2>&1 | grep -q "row-level security" && echo "4 anon insert: denied"
$P -c "set role authenticated; update brands set is_verified = true where name_he = 'contrib-default' returning id;" | grep -q "(0 rows)" && echo "5 contributor self-verify: no row"
$P -c "update admin_flag set v = true"
$P -c "set role authenticated; insert into brands (name_he, is_verified) values ('admin-verified', true);" && echo "6 admin verified insert: ok"
$P -At -c "select string_agg(name_he || '=' || is_verified, ', ' order by id) from brands"
$AS_PG pg_ctl -D "$T/data" stop >/dev/null; rm -rf "$T"
```

Expected (the planning agent ran this against the same migration text):

```
1 migration applied twice: ok
2 contributor default insert: ok
3 contributor verified insert: denied
4 anon insert: denied
5 contributor self-verify: no row
6 admin verified insert: ok
contrib-default=false, admin-verified=true
```

Paste the six lines into the PR body. This is a stand-in, not the Supabase
stack: the real stack's parity check and Suite C run in CI / nightly E2E.

## Task 8 (A6): spec and tracker docs

**Files:** `docs/superpowers/specs/2026-05-19-stitch-screens/add-product-step-1-barcode.md`, `docs/superpowers/specs/2026-05-19-stitch-screens/index.md`.

- [ ] **Step 1:** in `add-product-step-1-barcode.md` §6, replace the line

```
- `List<Brand> brandList` — fetched from Supabase `brands` table at wizard start, populates the dropdown. The Stitch design shows five hard-coded options; production must load dynamically.
```
with
```
- `List<Brand> brandList` — fetched from Supabase `brands` table at wizard start, populates the dropdown. The Stitch design shows five hard-coded options; production must load dynamically. Implemented (#505): `MainContainer` loads the names with `BrandService.fetchBrandNames` (all brands, verified or not, א→ת, each name once) when it starts and again after each wizard closes, and passes them as `AddProductWizard.brands`; a failed load opens the wizard with only the "add a new brand" entry.
```

- [ ] **Step 2:** same file, §7 item 7: append to the end of the paragraph
(after `Required when "אחר..." is chosen.`):

```
 RLS (#505, maintainer decision 2026-12-21): any signed-in client may insert a brand only with `is_verified = false` (`brands_contributor_insert_unverified`); admins approve it later in the admin brands screen.
```

- [ ] **Step 3:** same file, §7.10 table row `S1-7`: in its last cell replace
`(passed-in list — acceptable in principle but no Supabase fetch wired) |` with
`(passed-in list — acceptable in principle but no Supabase fetch wired). Options resolved (#505): `MainContainer` passes the Supabase `brands` names |`.

- [ ] **Step 4:** `index.md`, row 6 (`add-product-step-1-barcode`) only. Code
stays ✓, V-Spec stays ✓, V-Art unchanged (no visual change). In the V-Spec
cell replace `the step-4 `23505` banner remains the fallback) |` (the first
occurrence, which is in row 6) with:

```
the step-4 `23505` banner remains the fallback; 2026-12-23 #505: S1-7 options now come from the Supabase `brands` table — `MainContainer` passes the catalog names (`BrandService.fetchBrandNames`) into the wizard — and a contributor's inline new brand is stored with `is_verified = false` under the new `brands_contributor_insert_unverified` RLS policy) |
```

Check that only row 6 changed:

```bash
git -C <repo> diff --stat -- docs/superpowers/specs/2026-05-19-stitch-screens/index.md
```
Expected: `1 file changed, 1 insertion(+), 1 deletion(-)`.

No `DD-<n>`, no a11y skip lists, no goldens are touched by this issue.

- [ ] **Step 5:** commit:

```bash
git -C <repo> add docs/superpowers/specs/2026-05-19-stitch-screens/add-product-step-1-barcode.md docs/superpowers/specs/2026-05-19-stitch-screens/index.md
```

```bash
git -C <repo> commit -m "docs(add-product): step-1 brand list wired, contributor brands unverified (#505)

Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"
```

## Task 9: full verification (one command at a time, from `<repo>/app`)

- [ ] `env -C <repo>/app flutter pub get`
- [ ] `env -C <repo>/app flutter analyze --no-fatal-infos` (0 issues; the skill's `flutter analyze lib test` is a subset of this)
- [ ] `env -C <repo>/app flutter test --exclude-tags golden` (all green)
- [ ] `env -C <repo>/app flutter test --dart-define=E2E=true test/e2e_mode test/unit/e2e test/widgets/e2e_keys_test.dart test/widgets/screens/search_scan_screen_e2e_mode_test.dart` (all green)
- [ ] `env -C <repo>/app flutter test --tags golden` (must pass untouched: no UI change; the MainContainer hosts' brand load fails quietly without Supabase and renders nothing new)
- [ ] `env -C <repo>/app flutter build web --no-tree-shake-icons`
- [ ] No absolute local path in anything committed:

```bash
git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs app supabase
```
Expected: no output.

Record each result (pass counts, "No issues found!", build OK) for the PR body.
If a step cannot be made green after following this plan: comment on #505 with
the failing output, release the claim, return `FAILED <reason>`.

## Task 10 (A7): drift check

```bash
git -C <repo> fetch origin
```

```bash
git -C <repo> log origin/master..HEAD --oneline
```

Expected: only this branch's commits (plan, db, brands, add-product, e2e,
docs). Any commit you did not make → release the claim, return
`STOPPED foreign commits on branch`. (`origin/master` moving ahead is not
drift; do not rebase or force-push.)

## Task 11 (A8): push and open the PR

```bash
git -C <repo> push -u origin agent/issue-505-contributor-brands
```

Write the body to a temp file outside the repo, then:

```bash
gh api -X POST repos/Maortz/allergy-detector/pulls -f title="fix(add-product): contributors get the brand list and may add an unverified brand (#505)" -f head=agent/issue-505-contributor-brands -f base=master -F body=@<body-file>
```

PR body (fill the results from Tasks 7 and 9; no absolute local paths):

```markdown
Closes #505

## What

**Part 1: brand list.** `MainContainer._navigateToAddProduct` never passed
`brands`, so the step-1 dropdown showed only the placeholder and "add a new
brand". `MainContainer` now loads the catalog names with the new
`BrandService.fetchBrandNames()` (all brands, א→ת, each name once: the
dropdown asserts on duplicate values) in `initState`, retries once if the list
is empty, passes them as `AddProductWizard.brands`, and reloads after the
wizard closes so an inline-added brand is listed next time. A failed load
still opens the wizard (only "add a new brand").

**Part 2: contributor brands (maintainer decision 2026-12-21).** New RLS
policy `brands_contributor_insert_unverified`: the `authenticated` role may
insert a `brands` row only with `is_verified = false`. Admins keep
`brands_admin_insert`; a non-admin insert with `is_verified = true` is
rejected (`42501`); `anon` (no session) still cannot insert; no non-admin
update policy exists, so a contributor cannot verify the row later.
Migration `supabase/migrations/20261223210000_add_brands_contributor_insert.sql`
(guarded, idempotent) + the same policy in `schema.sql`.
`ProductService.addBrand` / `addProduct` now send `is_verified: false`
explicitly.

Note: every install signs in anonymously, so "authenticated contributors"
covers every app user with a session, guests included. That is what makes the
inline flow work in the MVP (Suite C's contributor is such a session).

## Tests

- `test/tool/brands_contributor_insert_policy_test.dart` (offline): the policy
  in `schema.sql` and the migration, exactly two brands insert policies, only
  the admin update policy.
- `test/unit/services/brand_service_test.dart`: `fetchBrandNames` query,
  order, de-duplication, error.
- `test/unit/services/product_service_brand_insert_test.dart`: both brand
  inserts send `is_verified: false`.
- `test/widgets/screens/main_container_add_product_brands_test.dart`: hand-off,
  reload after close, failure and empty-list retry.
- E2E Suite C: `ADD-01 (brand list)` and `ADD-01 (new brand)` un-skipped (the
  latter also asserts `is_verified = false` in the DB); ADM-04 now checks that
  a non-admin verified insert is denied, an unverified insert is allowed and
  cannot be self-verified, and a demoted admin's verified insert is denied.
- Policy check on a scratch PostgreSQL 16 (stand-in tables, the real migration
  file applied twice): <paste the six lines from Task 7, or "not run">.

## Results

- `flutter analyze --no-fatal-infos`: <result>
- `flutter test --exclude-tags golden`: <result>
- `flutter test --dart-define=E2E=true …` (CI's E2E-mode set): <result>
- `flutter test --tags golden`: <result> (no golden changed)
- `flutter build web --no-tree-shake-icons`: <result>

**Not run here:** no Docker / Supabase CLI in this environment, so the schema
parity check (`scripts/e2e/check-schema-parity.sh`) and E2E Suite C (including
the two un-skipped cases and ADM-04) were not run locally; they run in CI /
the nightly E2E job.

## For the maintainer

- The policy pins only `is_verified`, as decided. A contributor's insert can
  still choose `trust_score`, `notes`, `logo_url`, `name_en`. The app sends
  `trust_score: 0.5`. If contributor rows should also be held to the default
  trust score, that is a one-line `with check` follow-up; not done here
  because the decision did not cover it.
- Issue #506 (submit also creates a `pending_reviews` row) touches the same
  wizard/service area and is left to its own PR.

## Expected merge conflicts

- `docs/testing/e2e-suite-c.md` with #612: #612 adds an `ADM-03 (avatar)` row
  directly above the ADM-04 row this PR rewrites. Keep both rows.
- `supabase/schema.sql` with #606 / #611 / #620: trial merges were clean (this
  policy sits after `brands_admin_insert`, away from their hunks).

🤖 Generated with [Claude Code](https://claude.com/claude-code)
```

## Task 12 (A9): link and release

```bash
gh api -X POST repos/Maortz/allergy-detector/issues/505/comments -f body="PR opened: <PR url>. Part 1 passes the catalog brand names from MainContainer into the add-product wizard; part 2 adds the brands_contributor_insert_unverified RLS policy (insert only with is_verified = false) per the 2026-12-21 decision, with migration 20261223210000 and policy tests. Suite C ADD-01 brand cases are un-skipped; E2E and schema parity run in CI."
```

```bash
gh api -X DELETE repos/Maortz/allergy-detector/issues/505/labels/agent-in-progress
```

Return `PR_OPENED <url>`.

---

## Risks and expected conflicts

1. **`docs/testing/e2e-suite-c.md` vs open PR #612** (ADM-03 avatar): #612
   inserts a row directly above the ADM-04 row this plan rewrites. A trial
   merge (`git merge-tree`) of the draft change against #612's head conflicts
   in this file only. Resolution: keep both rows. Whichever PR merges second
   resolves it.
2. **`app/integration_test/suite_c_test.dart` vs #612:** #612 inserts a test
   right above ADM-04 and uses the ADM-04 title and first two lines as
   context. This plan leaves those lines untouched (title not renamed); the
   trial merge auto-merged. Do not rename ADM-04.
3. **`supabase/schema.sql` vs #606, #611, #620:** #611 inserts after
   `brands_admin_delete`, #620 near `pending_reviews` (~line 240), #606 at
   `feedback_reports` and at the end of the file. The new policy goes right
   after `brands_admin_insert`; trial merges against all three were clean.
   Their migration timestamps (`20261223000000`, `20261223100000`,
   `20261223200000`) are all earlier than `20261223210000`.
4. **`index.md` vs #621 / #618 / #604 / #606:** they edit other rows (31+ and
   the legend); only row 6 changes here. Trial merges were clean.
5. **E2E not runnable here:** `ADD-01 (brand list)` opens the dropdown right
   after the wizard opens; the brand names are awaited before the route is
   pushed, so they are present on the first frame. With 8 seeded brands plus
   the placeholder and "add" entry, every name should be built in the menu;
   if a nightly run shows an off-screen name not found, that is a test-harness
   scroll issue to file, not a reason to change this design.
6. **Policy scope:** `trust_score` and other columns are not pinned (see PR
   body). Raised to the maintainer, not decided here.
7. **#506** is next in the queue in the same area; nothing here touches the
   `pending_reviews` path.
