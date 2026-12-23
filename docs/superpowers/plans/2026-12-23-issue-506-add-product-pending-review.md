# Issue #506 — Add-product submission queues a `pending_reviews` row Implementation Plan

> **For agentic workers:** Execute this plan task-by-task, inline, without sub-agents (superpowers:executing-plans style). Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Submitting the add-product wizard also creates one `pending_reviews` row for the new product (`product_id`, `contributor_id = auth.uid()`, `allergen_reports` from the contains / may-contain picks, `status = 'pending'`), so a contributed product reaches the community review queue and the contributor's My Reviews. Then un-skip E2E Suite C cases `ADD-01 (review queue)` and `MYR-01`.

**Spec (maintainer decision on #506, 2026-12-21, the whole comment):** "yes, create the review row. Extend the add_product_with_allergens RPC (or ProductService.addProduct) so a submission also inserts a pending_reviews row (product_id, contributor_id = auth.uid(), allergen_reports from the contains / may-contain picks). Update add-product-step-1-barcode.md section 6, add a migration and a policy/RPC test, and un-skip ADD-01 (review queue) and MYR-01 in app/integration_test/suite_c_test.dart."

**Architecture:** The row is written **inside the `add_product_with_allergens` RPC**, not by the client:

- One plpgsql function body is one transaction: product, `product_allergens` rows and the review row commit together or not at all (a duplicate barcode still fails the whole call with no review row; ADD-04 / ADD-05 keep their "exactly one row" assertions).
- `contributor_id` comes from the caller's JWT (`auth.uid()`), never from a client parameter, so a client cannot file a review as someone else. Every install signs in anonymously (`AuthService.ensureSession`), so it is the app user's own uid, the same id `MyReviewsService` filters on. A call without a session stores `null` (the column is nullable).
- The function stays `SECURITY DEFINER set search_path = public`, so the insert does not depend on the `pending_reviews` insert policy (which stays as it is).
- Same signature and return type: `create or replace` keeps the grants and **no Dart call changes**. `ProductService.addProduct` only gets a comment update.

`allergen_reports` uses the existing `pending_reviews` shape (`schema.sql`, issue #54): `[{"allergen_id": <uuid>, "status": "contains" | "may_contain"}]`, contains picks first, `[]` when nothing was picked. This is exactly what `PendingReview.fromJson` (review queue) parses and what Suite C's `SuiteCDb.reviewsForProduct` asserts.

**Tech Stack:** PostgreSQL / Supabase (plpgsql RPC + migration), Flutter 3.47.7 / Dart, `flutter_test` (offline SQL-text test), `integration_test` (E2E Suite C, run by CI only).

**Files:**

| File | Change |
|---|---|
| `supabase/migrations/20261223220000_add_product_queues_pending_review.sql` | **new**: `create or replace` of the RPC with the review insert + re-stated grant |
| `supabase/schema.sql` | same function body, byte-for-byte; comment points at the migration |
| `app/test/tool/add_product_pending_review_rpc_test.dart` | **new**: offline RPC test (schema.sql == newest migration's definition; insert shape; session-sourced contributor; SECURITY DEFINER; grant) |
| `app/integration_test/suite_c_test.dart` | un-skip `ADD-01 (review queue)` and `MYR-01` (2 lines each) |
| `docs/testing/e2e-suite-c.md` | the two case rows: `skipped → #506` → runs |
| `docs/superpowers/specs/2026-05-19-stitch-screens/add-product-step-1-barcode.md` | §6 "On final submit" bullet |
| `docs/superpowers/specs/2026-05-19-stitch-screens/add-product-step-4-may-contain.md` | §6 "On submission" gets item 3 |
| `docs/superpowers/specs/2026-05-19-stitch-screens/add-product-success.md` | §6 data note: the badge is backed by the row |
| `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` | row 9 (step 4, where submit happens) only |
| `app/lib/services/product_service.dart` | comment above the RPC call only |

## Conventions for this plan

- `<repo>` is the repository root. The planning agent already created branch `agent/issue-506-add-product-pending-review` from up-to-date `master` (820b53e) and checked it out in `<repo>`. The plan file itself is untracked; Task 0 commits it.
- One shell command per tool call: no `&&` chaining. Flutter is 3.47.7: put `$HOME/sdk/flutter/bin` first on `PATH` in each shell that runs `flutter` / `dart` (for example `export PATH=$HOME/sdk/flutter/bin:$PATH` as its own command where the shell keeps state, or prefix the command). Run Flutter as `env -C <repo>/app flutter ...`.
- `gh` works here only through `gh api` (REST). `R=Maortz/allergy-detector`.
- Never merge, approve, force-push or push to `master`. Don't touch any issue other than #506. Never write a bare `@name` in commits, PR body or comments. Never write an absolute local path into anything committed or published (write `<repo>`).
- Do not install packages. No Docker daemon and no Supabase CLI here: schema parity (`scripts/e2e/check-schema-parity.sh`) and E2E Suite C are **left to CI** (E2E runs nightly and on PRs labelled `run-e2e`); the PR body must say so.
- Commit trailer, exactly: `Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>`.

## Global Constraints

- Migration timestamp `20261223220000` is later than every open PR's migration: #606 `20261223000000`, #611 `20261223100000`, #620 `20261223200000`, #622 `20261223210000`.
- The function definition in the migration and in `schema.sql` must be identical text from `create or replace function add_product_with_allergens(` through the closing `$$;` (the new test enforces it).
- Do **not** change the RPC signature, return type, `SECURITY DEFINER`, `search_path`, or the `pending_reviews` policies.
- `ProductService.addProduct`: comment-only change, and only in the comment block directly above `_client.rpc(` (open PR #622 edits the brand-insert lines just above it; keeping to the comment avoids a conflict, verified by `git merge-tree`).
- `index.md`: change row 9 only. Row 6 (step 1) is edited by #622 and row 10/11 neighbour #618's row 11 edit; row 9 merges cleanly with every open PR (verified).
- No golden, widget or screen code changes: zero goldens regenerated.

## Review Focus

- **Atomicity:** the review insert sits between the `product_allergens` insert and `return query`, inside the same function, so a failed product insert (e.g. duplicate barcode, `23505`) leaves no review row. Verified on PostgreSQL 16 during planning (see Task 1 Step 6).
- **Spoofing:** the contributor is `auth.uid()`; the RPC has no contributor parameter (test asserts it).
- **Empty picks:** `jsonb_agg` over zero rows is `null`; both halves are `coalesce(..., '[]'::jsonb)` so the `not null` column gets `[]`.
- **Name resolution in plpgsql:** `allergen_id`, `product_id`, `status` are not `returns table` output names, so no ambiguity (the existing body already uses `unnest(...) as allergen_id`).
- **E2E side effects:** every Suite C product submission now also creates a review row. `SuiteCDb.restore` deletes Suite C products (reserved barcode prefix) and `pending_reviews` cascades (`on delete cascade`), so CMR-01's `pendingQueueLengthAfterReset` and CMR-02's queue are unchanged. No other suite submits the wizard (checked: only `suite_c_test.dart` calls `fillToStep4` / the wizard `submit`).
- **Out of scope, note in the PR body only:** the review queue does not exclude the contributor's own submissions, so a contributor could approve their own product. The maintainer's decision does not ask for a filter; mention it for a possible follow-up, file nothing.

## Risks / expected merge conflicts (trial merges with `git merge-tree` against every open PR, on a scratch commit with exactly this plan's changes)

| Open PR | Result |
|---|---|
| #622 (issue #505) | **one conflict: `docs/testing/e2e-suite-c.md`**. Our `ADD-01 (review queue)` row (line 47) is adjacent to #622's `ADD-01 (brand list)` / `ADD-01 (new brand)` rows (lines 48–49). Resolution: keep both sides, i.e. our row 47 + #622's rows 48–49. `suite_c_test.dart`, `product_service.dart`, `schema.sql`, the step-1 spec and `index.md` merge cleanly. |
| #621, #620, #618, #612, #611, #608, #606, #604 | clean |
| #396 | conflicts in `.claude/skills/*` only; it already conflicts with `master` itself, unrelated to this change |

Whichever of #622 / this PR merges second must resolve the one-row conflict above. `schema.sql` is also edited by #606, #611, #620 and #622 in other places; all trial merges were clean.

---

### Task 0: Commit the plan

- [ ] **Step 1: Confirm branch and clean tree (except the plan)**

Run: `git -C <repo> status --short`
Expected: only `?? docs/superpowers/plans/2026-12-23-issue-506-add-product-pending-review.md`.

Run: `git -C <repo> branch --show-current`
Expected: `agent/issue-506-add-product-pending-review`.

- [ ] **Step 2: Commit**

Run: `git -C <repo> add docs/superpowers/plans/2026-12-23-issue-506-add-product-pending-review.md`

Run:
```bash
git -C <repo> commit -m "docs(plan): issue #506 add-product submission queues a pending review

Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"
```

---

### Task 1: The RPC queues a `pending_reviews` row (test first)

**Files:**
- Create: `app/test/tool/add_product_pending_review_rpc_test.dart`
- Create: `supabase/migrations/20261223220000_add_product_queues_pending_review.sql`
- Modify: `supabase/schema.sql` (the `add_product_with_allergens` block, ~lines 118–191)

- [ ] **Step 1: Write the failing test**

Create `app/test/tool/add_product_pending_review_rpc_test.dart` with exactly:

```dart
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// `flutter test` runs from app/, so the repo's supabase/ is one level up.
const _schemaPath = '../supabase/schema.sql';
const _migrationsDir = '../supabase/migrations';
const _migrationName = '20261223220000_add_product_queues_pending_review.sql';

/// The `create or replace function add_product_with_allergens(...) ... $$;`
/// statement in [sql], or null when [sql] does not define it.
String? _rpcDefinition(String sql) => RegExp(
  r'create or replace function add_product_with_allergens\(.*?\$\$;',
  dotAll: true,
).firstMatch(sql)?.group(0);

/// The newest migration (by its timestamp file name) that defines the RPC.
File _latestRpcMigration() {
  final files =
      Directory(_migrationsDir)
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.sql'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));
  return files.lastWhere((f) => _rpcDefinition(f.readAsStringSync()) != null);
}

void main() {
  final schemaRpc = _rpcDefinition(File(_schemaPath).readAsStringSync())!;
  final migration = File('$_migrationsDir/$_migrationName').readAsStringSync();

  group('add_product_with_allergens queues a pending review (#506)', () {
    test('the #506 migration redefines the RPC', () {
      expect(_rpcDefinition(migration), isNotNull);
    });

    test('schema.sql matches the newest migration that defines the RPC', () {
      final latest = _latestRpcMigration();
      expect(
        schemaRpc,
        _rpcDefinition(latest.readAsStringSync()),
        reason: '${latest.path} and schema.sql must stay byte-for-byte alike',
      );
    });

    test(
      'a submission inserts one pending_reviews row for the new product',
      () {
        final insert = RegExp(
          r'insert into pending_reviews \(product_id, contributor_id, '
          r'allergen_reports\)\s+values \(\s+new_product_id,\s+auth\.uid\(\),',
        );
        expect(insert.allMatches(schemaRpc), hasLength(1));
        // `status` is left to the column default, 'pending'.
        expect(schemaRpc, isNot(contains('pending_review_status')));
      },
    );

    test('allergen_reports carries the contains and may-contain picks', () {
      expect(
        schemaRpc,
        contains(
          RegExp(
            r"jsonb_build_object\('allergen_id', allergen_id, 'status', "
            r"'contains'\)\)\s+from unnest\(contain_ids\) as allergen_id",
          ),
        ),
      );
      expect(
        schemaRpc,
        contains(
          RegExp(
            r"jsonb_build_object\('allergen_id', allergen_id, 'status', "
            r"'may_contain'\)\)\s+from unnest\(may_contain_ids\) as allergen_id",
          ),
        ),
      );
      // No picks yields an empty array, never null (the column is not null).
      expect("'[]'::jsonb".allMatches(schemaRpc), hasLength(2));
    });

    test('the review is written in the same call, after the allergen rows', () {
      final allergens = schemaRpc.indexOf('insert into product_allergens');
      final review = schemaRpc.indexOf('insert into pending_reviews');
      final result = schemaRpc.indexOf('return query');
      expect(allergens, isNonNegative);
      expect(review, greaterThan(allergens));
      expect(result, greaterThan(review));
    });

    test('contributor_id comes from the session, not from a parameter', () {
      final params = RegExp(
        r'add_product_with_allergens\((.*?)\)\s+returns table',
        dotAll: true,
      ).firstMatch(schemaRpc)!.group(1)!;
      expect(params, isNot(contains('contributor')));
    });

    test('the RPC stays SECURITY DEFINER with a pinned search_path', () {
      // The insert therefore does not depend on the pending_reviews policies.
      expect(schemaRpc, contains('security definer set search_path = public'));
    });

    test('the migration keeps EXECUTE for the app roles', () {
      expect(
        migration,
        contains(
          'grant execute on function add_product_with_allergens(\n'
          '  text, text, uuid, text, text, boolean, text, uuid[], uuid[]\n'
          ') to anon, authenticated;',
        ),
      );
    });
  });
}
```

It is the "policy/RPC test" the decision asks for, in the style of the other offline SQL-text tests in `app/test/tool/` (e.g. `feedback_type_schema_test.dart`): `flutter test` runs from `app/`, so it reads `../supabase/...`. The "newest migration" test keeps `schema.sql` in step with whichever migration last redefined the RPC, so a later redefinition does not need to touch this file. The live behaviour (row really written, through the app's anonymous session) is covered by the un-skipped E2E cases in Task 2 and by the optional PostgreSQL check in Step 6.

- [ ] **Step 2: Run it, expect FAIL**

Run: `env -C <repo>/app flutter test test/tool/add_product_pending_review_rpc_test.dart`
Expected: FAIL. The migration file does not exist yet (`PathNotFoundException` while loading `main`). (During planning, with the migration present but `schema.sql` still at master, 4 of the 8 tests failed, which shows the content assertions bite.)

- [ ] **Step 3: Create the migration**

Create `supabase/migrations/20261223220000_add_product_queues_pending_review.sql` with exactly:

```sql
-- Issue #506: a product added through the add-product wizard enters the
-- community review queue.
--
-- Maintainer decision on #506 (2026-12-21): a submission also inserts a
-- `pending_reviews` row with product_id, contributor_id = auth.uid() and
-- allergen_reports from the contains / may-contain picks. Before this, the
-- RPC inserted only `products` + `product_allergens`, so a contributed product
-- never reached the review queue (CommunityReviewController.fetchPending) or
-- the contributor's My Reviews (MyReviewsService), and the success screen's
-- "ממתין לאישור" badge had nothing behind it.
--
-- The row is written inside add_product_with_allergens, not by the client:
--   * one function body is one transaction, so the product, its allergen rows
--     and its review row commit together or not at all (a duplicate barcode
--     still fails the whole call, with no review row);
--   * contributor_id comes from the caller's JWT (auth.uid()), never from a
--     client parameter, so a client cannot file a review as someone else.
--     Every install signs in anonymously, so it is the app user's own uid;
--     a call without a session stores null (the column is nullable);
--   * SECURITY DEFINER (unchanged) means the insert does not depend on the
--     pending_reviews insert policy.
--
-- allergen_reports uses the pending_reviews shape (schema.sql, issue #54):
-- `{ "allergen_id": uuid, "status": 'contains' | 'may_contain' }`, contains
-- picks first. `status` takes the column default, 'pending'.
--
-- Same signature and return type, so `create or replace` keeps the existing
-- EXECUTE grants and the client call (ProductService.addProduct) is
-- unchanged. Idempotent: re-applying replaces the function with itself.
-- Kept byte-for-byte in sync with the definition in `schema.sql`.
create or replace function add_product_with_allergens(
  p_name_he text,
  p_barcode text default null,
  p_brand_id uuid default null,
  p_category text default null,
  p_ingredients text default null,
  p_is_kosher boolean default false,
  p_image_url text default null,
  contain_ids uuid[] default '{}',
  may_contain_ids uuid[] default '{}'
)
returns table (
  id uuid,
  name_he text,
  barcode text,
  brand_id uuid,
  category text,
  ingredients text,
  is_kosher boolean,
  image_url text,
  is_archived boolean,
  brand_name_he text,
  brand_trust_score float
)
language plpgsql
security definer set search_path = public
as $$
declare
  new_product_id uuid;
begin
  insert into products (name_he, barcode, brand_id, category, ingredients, is_kosher, image_url)
  values (p_name_he, p_barcode, p_brand_id, p_category, p_ingredients, p_is_kosher, p_image_url)
  returning products.id into new_product_id;

  insert into product_allergens (product_id, allergen_id, severity)
  select new_product_id, allergen_id, 'contains'
  from unnest(contain_ids) as allergen_id
  union all
  select new_product_id, allergen_id, 'may_contain'
  from unnest(may_contain_ids) as allergen_id;

  -- Queue the submission for community review (#506): one `pending` row,
  -- authored by the calling session (auth.uid(); null without one), whose
  -- allergen_reports are the contributor's contains / may-contain picks.
  insert into pending_reviews (product_id, contributor_id, allergen_reports)
  values (
    new_product_id,
    auth.uid(),
    coalesce((
      select jsonb_agg(jsonb_build_object('allergen_id', allergen_id, 'status', 'contains'))
      from unnest(contain_ids) as allergen_id
    ), '[]'::jsonb)
    || coalesce((
      select jsonb_agg(jsonb_build_object('allergen_id', allergen_id, 'status', 'may_contain'))
      from unnest(may_contain_ids) as allergen_id
    ), '[]'::jsonb)
  );

  return query
  select
    p.id, p.name_he, p.barcode, p.brand_id, p.category, p.ingredients,
    p.is_kosher, p.image_url, p.is_archived,
    b.name_he as brand_name_he, b.trust_score as brand_trust_score
  from products p
  left join brands b on b.id = p.brand_id
  where p.id = new_product_id;
end;
$$;

-- Re-state the grant from 20260628000000 (#331) so this file stands alone.
grant execute on function add_product_with_allergens(
  text, text, uuid, text, text, boolean, text, uuid[], uuid[]
) to anon, authenticated;
```

- [ ] **Step 4: Mirror the function in `schema.sql`**

Two edits in `supabase/schema.sql`.

Edit A — the comment above the function. Replace:

```sql
-- blocks the search-path injection SECURITY DEFINER functions are otherwise
-- vulnerable to.
create or replace function add_product_with_allergens(
```

with:

```sql
-- blocks the search-path injection SECURITY DEFINER functions are otherwise
-- vulnerable to.
--
-- The same transaction also queues the submission for community review
-- (issue #506): one `pending_reviews` row with contributor_id = auth.uid() and
-- allergen_reports from the contains / may-contain picks.
-- Migration: supabase/migrations/20261223220000_add_product_queues_pending_review.sql (issue #506).
create or replace function add_product_with_allergens(
```

(That `-- blocks the search-path …` pair of lines occurs once in `schema.sql` followed by `create or replace function add_product_with_allergens(`.)

Edit B — the body. Replace:

```sql
  select new_product_id, allergen_id, 'may_contain'
  from unnest(may_contain_ids) as allergen_id;

  return query
```

with:

```sql
  select new_product_id, allergen_id, 'may_contain'
  from unnest(may_contain_ids) as allergen_id;

  -- Queue the submission for community review (#506): one `pending` row,
  -- authored by the calling session (auth.uid(); null without one), whose
  -- allergen_reports are the contributor's contains / may-contain picks.
  insert into pending_reviews (product_id, contributor_id, allergen_reports)
  values (
    new_product_id,
    auth.uid(),
    coalesce((
      select jsonb_agg(jsonb_build_object('allergen_id', allergen_id, 'status', 'contains'))
      from unnest(contain_ids) as allergen_id
    ), '[]'::jsonb)
    || coalesce((
      select jsonb_agg(jsonb_build_object('allergen_id', allergen_id, 'status', 'may_contain'))
      from unnest(may_contain_ids) as allergen_id
    ), '[]'::jsonb)
  );

  return query
```

`pending_reviews` is created later in `schema.sql` than this function; that is fine, plpgsql bodies resolve tables at call time (verified: `schema.sql` applies on a fresh PostgreSQL 16).

- [ ] **Step 5: Run the test, expect PASS**

Run: `env -C <repo>/app flutter test test/tool/add_product_pending_review_rpc_test.dart`
Expected: `+8: All tests passed!`

Run: `env -C <repo>/app flutter test test/tool/schema_parity_test.dart test/unit/services/product_service_test.dart`
Expected: all pass (declarations are unchanged; the client mapping is unchanged).

- [ ] **Step 6 (optional, local only): behaviour check on a scratch PostgreSQL 16**

Done once during planning with the exact SQL above; all results were as expected (listed below). Re-run only if the SQL was changed. No package is installed; the stand-ins live only in a throwaway cluster. PostgreSQL refuses to run as root: if `id -u` prints `0`, prefix `initdb` / `pg_ctl` with `runuser -u postgres --` and `chown postgres` the scratch directory first. Use a scratch directory outside `<repo>`, e.g. `<scratch>` = `${TMPDIR:-/tmp}/pg506`, port 55432, and never touch the system cluster or port 54321.

Stand-ins (`<scratch>/stub.sql`):

```sql
-- Scratch stand-ins for the Supabase pieces the migrations reference.
do $r$ begin if not exists (select 1 from pg_roles where rolname = 'anon') then create role anon nologin; end if; end $r$;
do $r$ begin if not exists (select 1 from pg_roles where rolname = 'authenticated') then create role authenticated nologin; end if; end $r$;
do $r$ begin if not exists (select 1 from pg_roles where rolname = 'service_role') then create role service_role nologin bypassrls; end if; end $r$;
create schema auth;
create table auth.users (id uuid primary key, email text, is_anonymous boolean default false, created_at timestamptz default now());
-- the real auth.uid() returns uuid; cast:
create function auth.uid() returns uuid language sql stable as $$
  select (nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'sub')::uuid
$$;
grant usage on schema auth to anon, authenticated;
grant usage on schema public to anon, authenticated;
```

Checks (`<scratch>/check.sql`):

```sql
\set ON_ERROR_STOP 1
\pset tuples_only on
\pset format unaligned
insert into allergens (id, name_he) values
  ('00000000-0000-0000-0000-0000000000a1', 'בוטנים'),
  ('00000000-0000-0000-0000-0000000000a2', 'חלב'),
  ('00000000-0000-0000-0000-0000000000a3', 'ביצים');
insert into brands (id, name_he) values ('00000000-0000-0000-0000-0000000000b1', 'מותג');

-- 1 contributor session: one pending row, contributor = auth.uid(), picks as reports
begin;
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"11111111-1111-1111-1111-111111111111","role":"authenticated"}', true);
select 'rpc returns ' || count(*) from add_product_with_allergens(
  p_name_he => 'מוצר 1', p_barcode => '111', p_brand_id => '00000000-0000-0000-0000-0000000000b1',
  contain_ids => array['00000000-0000-0000-0000-0000000000a1']::uuid[],
  may_contain_ids => array['00000000-0000-0000-0000-0000000000a2']::uuid[]);
commit;
select '1 rows=' || count(*) || ' status=' || min(r.status::text) || ' contributor=' || min(r.contributor_id::text)
  || ' reports=' || min(r.allergen_reports::text)
from pending_reviews r join products p on p.id = r.product_id where p.barcode = '111';

-- 2 no picks: allergen_reports = []
begin;
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"11111111-1111-1111-1111-111111111111","role":"authenticated"}', true);
select count(*) from add_product_with_allergens(p_name_he => 'מוצר 2', p_barcode => '222');
commit;
select '2 reports=' || r.allergen_reports::text from pending_reviews r join products p on p.id = r.product_id where p.barcode = '222';

-- 3 no session (anon, no claims): contributor_id null
begin;
set local role anon;
select count(*) from add_product_with_allergens(p_name_he => 'מוצר 3', p_barcode => '333',
  contain_ids => array['00000000-0000-0000-0000-0000000000a3']::uuid[]);
commit;
select '3 contributor_is_null=' || (r.contributor_id is null) from pending_reviews r join products p on p.id = r.product_id where p.barcode = '333';

-- 4 duplicate barcode: whole call fails, no new product / allergen / review row
select '4 before reviews=' || (select count(*) from pending_reviews) || ' products=' || (select count(*) from products);
\set ON_ERROR_STOP 0
begin;
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"11111111-1111-1111-1111-111111111111","role":"authenticated"}', true);
select count(*) from add_product_with_allergens(p_name_he => 'כפול', p_barcode => '111',
  contain_ids => array['00000000-0000-0000-0000-0000000000a1']::uuid[]);
rollback;
\set ON_ERROR_STOP 1
select '4 after reviews=' || (select count(*) from pending_reviews) || ' products=' || (select count(*) from products);

-- 5 the RPC takes no contributor parameter (cannot be spoofed)
select '5 args=' || pg_get_function_identity_arguments('add_product_with_allergens'::regproc);
-- 6 still security definer with pinned search_path
select '6 secdef=' || prosecdef || ' config=' || array_to_string(proconfig, ',') from pg_proc where proname = 'add_product_with_allergens';
-- 7 grants
select '7 anon=' || has_function_privilege('anon', 'add_product_with_allergens(text,text,uuid,text,text,boolean,text,uuid[],uuid[])', 'execute')
  || ' authenticated=' || has_function_privilege('authenticated', 'add_product_with_allergens(text,text,uuid,text,text,boolean,text,uuid[],uuid[])', 'execute');
-- 8 the queue reads it the way CommunityReviewController.fetchPending / MyReviewsService do
select '8 queue=' || count(*) from pending_reviews where status = 'pending';
select '8 mine=' || count(*) from pending_reviews where contributor_id = '11111111-1111-1111-1111-111111111111';
```

Commands (one per call): `initdb -D <scratch>/data -U postgres -A trust`; `pg_ctl -D <scratch>/data -o "-p 55432 -k <scratch> -c listen_addresses=''" -l <scratch>/log start`; `psql -h <scratch> -p 55432 -U postgres -c "create database m506"`; apply `stub.sql`, then every file in `<repo>/supabase/migrations/` in name order with `psql ... -d m506 -v ON_ERROR_STOP=1 -f <file>`; re-apply the #506 migration once (idempotency); run `check.sql`. Optionally apply `stub.sql` + `<repo>/supabase/schema.sql` to a second database and compare `select md5(prosrc) from pg_proc where proname = 'add_product_with_allergens'` across both. Finally `pg_ctl -D <scratch>/data stop` and delete `<scratch>`.

Planning results (expected output):

```text
all migrations apply; #506 migration re-applies cleanly
1 rows=1 status=pending contributor=11111111-1111-1111-1111-111111111111 reports=[{"status": "contains", "allergen_id": "…a1"}, {"status": "may_contain", "allergen_id": "…a2"}]
2 reports=[]
3 contributor_is_null=true
4 before reviews=3 products=3   (duplicate barcode -> 23505 products_barcode_key)
4 after reviews=3 products=3
5 args=p_name_he text, p_barcode text, p_brand_id uuid, p_category text, p_ingredients text, p_is_kosher boolean, p_image_url text, contain_ids uuid[], may_contain_ids uuid[]
6 secdef=true config=search_path=public
7 anon=true authenticated=true
8 queue=3 / 8 mine=2
md5(prosrc) migrations DB == schema.sql DB
```

- [ ] **Step 7: Format and commit**

Run: `env -C <repo>/app dart format --output=none --set-exit-if-changed test/tool/add_product_pending_review_rpc_test.dart`
Expected: exit 0 (`0 changed`).

Run: `git -C <repo> add supabase/migrations/20261223220000_add_product_queues_pending_review.sql supabase/schema.sql app/test/tool/add_product_pending_review_rpc_test.dart`

Run:
```bash
git -C <repo> commit -m "feat(db): add_product_with_allergens queues a pending_reviews row (#506)

A wizard submission now also inserts one pending_reviews row in the same
transaction: contributor_id = auth.uid(), allergen_reports from the
contains / may-contain picks, status pending. Maintainer decision on #506
(2026-12-21). Migration 20261223220000, schema.sql in sync, offline RPC test.

Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"
```

---

### Task 2: Un-skip ADD-01 (review queue) and MYR-01

**Files:**
- Modify: `app/integration_test/suite_c_test.dart` (~lines 123–124 and ~435–436)
- Modify: `docs/testing/e2e-suite-c.md` (§5 case table, two rows)

The test bodies already assert the decision (`SuiteCDb.reviewsForProduct` → one `pending` row with `{(peanut, contains), (milk, may_contain)}`; My Reviews lists `מוצר בדיקה MYR-01` with `ממתין`). Only the skip flags and comments change.

- [ ] **Step 1: Un-skip ADD-01 (review queue)**

Replace:

```dart
    // Skipped: spec divergence, see #506.
    testWidgets('ADD-01 (review queue) submitting creates one pending_reviews row with catalog UUIDs', skip: true, (tester) async {
```

with:

```dart
    // #506: add_product_with_allergens queues the submission for review.
    testWidgets('ADD-01 (review queue) submitting creates one pending_reviews row with catalog UUIDs', (tester) async {
```

- [ ] **Step 2: Un-skip MYR-01**

Replace:

```dart
    // Skipped: spec divergence, see #506.
    testWidgets('MYR-01 my reviews lists the submitted product as pending', skip: true, (tester) async {
```

with:

```dart
    // #506: the review row's contributor_id is the app's own session uid.
    testWidgets('MYR-01 my reviews lists the submitted product as pending', (tester) async {
```

Do not touch the `ADD-01 (brand list)` / `ADD-01 (new brand)` skips (#505, open PR #622) or anything else in the file.

- [ ] **Step 3: Update the Suite C case table**

In `docs/testing/e2e-suite-c.md`, replace the row

```text
| ADD-01 (review queue) | The submission creates one `pending_reviews` row: `pending`, `allergen_reports` = exactly {peanut contains, milk may_contain} with catalog UUIDs (#42) | skipped → #506 |
```

with

```text
| ADD-01 (review queue) | The submission creates one `pending_reviews` row: `pending`, `allergen_reports` = exactly {peanut contains, milk may_contain} with catalog UUIDs (#42); written by `add_product_with_allergens` (#506) | runs (unskipped by #506; first run against a live stack pending) |
```

and the row

```text
| MYR-01 | My Reviews lists the submitted product as pending | skipped → #506 |
```

with

```text
| MYR-01 | My Reviews lists the submitted product as pending; the review row's `contributor_id` is the app's session uid (#506) | runs (unskipped by #506; first run against a live stack pending) |
```

(The "first run against a live stack pending" wording follows the existing ADD-05 (redirect) row.)

- [ ] **Step 4: Analyze the integration tests**

Run: `env -C <repo>/app flutter analyze integration_test/suite_c_test.dart`
Expected: `No issues found!`

E2E itself is not run here (no Docker / Supabase CLI); CI runs Suite C nightly and on `run-e2e` PRs.

- [ ] **Step 5: Commit**

Run: `git -C <repo> add app/integration_test/suite_c_test.dart docs/testing/e2e-suite-c.md`

Run:
```bash
git -C <repo> commit -m "test(e2e): un-skip ADD-01 (review queue) and MYR-01 (#506)

Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"
```

---

### Task 3: Specs, index row and the service comment (A6)

**Files:**
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/add-product-step-1-barcode.md` (§6, ~line 296)
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/add-product-step-4-may-contain.md` (§6 "On submission", ~line 214)
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/add-product-success.md` (§6, ~line 171)
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` (row 9 only)
- Modify: `app/lib/services/product_service.dart` (comment above `_client.rpc(`)

- [ ] **Step 1: Step-1 spec §6 (the decision's named doc)**

Replace the line

```text
- On final submit (step 4): `ProductService.addProduct(...)` writes to Supabase `products` + `product_allergens`.
```

with

```text
- On final submit (step 4): `ProductService.addProduct(...)` calls the `add_product_with_allergens` RPC, which writes to Supabase `products` + `product_allergens` and, in the same transaction, queues the submission for community review: one `pending_reviews` row with `product_id` = the new product, `contributor_id = auth.uid()` (the session's own uid, set by the database, never sent by the client), `status = 'pending'` and `allergen_reports` = the contains picks (`status: 'contains'`) followed by the may-contain picks (`status: 'may_contain'`). The row puts the product in the review queue (`CommunityReviewController.fetchPending`) and in the contributor's My Reviews (`MyReviewsService`), and backs the success screen's "ממתין לאישור" badge. Maintainer decision on #506 (2026-12-21); migration `supabase/migrations/20261223220000_add_product_queues_pending_review.sql`.
```

(#622 edits lines ~283 and ~316 of this file, not this one; trial merge clean.)

- [ ] **Step 2: Step-4 spec "On submission"**

After the line

```text
  2. `product_allergens` table: one row per allergen ID with `relation_type = 'contains'` (from step 3) and one row per with `relation_type = 'may_contain'` (from step 4).
```

insert the line

```text
  3. `pending_reviews` table (#506): one `pending` row for the new product, `contributor_id = auth.uid()`, `allergen_reports` = the step-3 and step-4 picks. All three writes happen in one `add_product_with_allergens` call (see `add-product-step-1-barcode.md` §6).
```

- [ ] **Step 3: Success spec data note**

Replace

```text
- The wizard controller is responsible for the actual product save (Supabase `products` table insert + `product_allergens` inserts); the success screen is shown only after all inserts succeed.
```

with

```text
- The wizard controller is responsible for the actual product save (Supabase `products` table insert + `product_allergens` inserts + one `pending_reviews` row, #506); the success screen is shown only after all inserts succeed. The `pending_reviews` row is what the "ממתין לאישור" badge refers to: the product waits in the community review queue and in the contributor's My Reviews.
```

- [ ] **Step 4: index.md row 9 (A6)**

Row 9 (`add-product-step-4-may-contain`) is where the submit happens; the Code / V-Spec / V-Art status symbols stay as they are (`✓ ✓ ✓ | ✓ … | ⚠ …`): the change is backend behaviour behind an already-shipped screen and keeps it aligned with the updated specs. Only append the note. In that row replace the substring (it occurs once in the file)

```text
S4-10/S4-11 submit wired #13: persists + navigates to success + loading/error;
```

with

```text
S4-10/S4-11 submit wired #13: persists + navigates to success + loading/error; #506: the submit RPC also queues one `pending_reviews` row (contributor = session uid, reports = the picks), so the product reaches the review queue and My Reviews;
```

Do not edit row 6 (#622 edits it) or rows 10–12 (#618 / #604 edit rows 11–12; row 10 would sit next to #618's line).

- [ ] **Step 5: Service comment**

In `app/lib/services/product_service.dart`, replace

```dart
    // rollback dance, and no orphaned-product window if the process dies
    // mid-call.
    final rows = await _client.rpc(
```

with

```dart
    // rollback dance, and no orphaned-product window if the process dies
    // mid-call. The same call queues the product for community review: one
    // `pending_reviews` row whose contributor_id is the session's auth.uid()
    // and whose allergen_reports are these picks (#506).
    final rows = await _client.rpc(
```

No code change: the RPC signature is unchanged.

- [ ] **Step 6: Commit**

Run: `git -C <repo> add docs/superpowers/specs/2026-05-19-stitch-screens/add-product-step-1-barcode.md docs/superpowers/specs/2026-05-19-stitch-screens/add-product-step-4-may-contain.md docs/superpowers/specs/2026-05-19-stitch-screens/add-product-success.md docs/superpowers/specs/2026-05-19-stitch-screens/index.md app/lib/services/product_service.dart`

Run:
```bash
git -C <repo> commit -m "docs(add-product): a submission queues a pending review (#506)

Step-1 spec section 6 (maintainer decision 2026-12-21), step-4 and success
data notes, index row 9, and the ProductService.addProduct comment.

Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"
```

---

### Task 4: Verify

One command per call, from `<repo>/app`:

- [ ] Run: `env -C <repo>/app flutter pub get` — Expected: `Got dependencies!`
- [ ] Run: `env -C <repo>/app flutter analyze lib test` — Expected: `No issues found!`
- [ ] Run: `env -C <repo>/app flutter analyze --no-fatal-infos` — Expected: `No issues found!` (what CI runs; covers `integration_test/`)
- [ ] Run: `env -C <repo>/app dart format --output=none --set-exit-if-changed test/tool/add_product_pending_review_rpc_test.dart` — Expected: exit 0
- [ ] Run: `env -C <repo>/app flutter test` — Expected: all green (planning saw the new file pass 8/8; master's suite was green). If only golden tests fail for host-rendering reasons, re-run `env -C <repo>/app flutter test --exclude-tags golden` (CI's blocking step) and say so in the PR body; this change touches no screen, so no golden can legitimately change.
- [ ] Run: `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs` — Expected: no output.
- [ ] Run: `git -C <repo> diff master --stat` — Expected: exactly the 10 files in the table at the top plus the plan file.

If analyze/test cannot be made green within this plan: comment on #506 with the failing output (`gh api -X POST repos/$R/issues/506/comments -f body=...`), release the claim (`gh api -X DELETE repos/$R/issues/506/labels/agent-in-progress`) and return `FAILED <reason>`.

---

### Task 5 (A7): Drift check

- [ ] Run: `git -C <repo> fetch origin`
- [ ] Run: `git -C <repo> log origin/master..HEAD --oneline`
Expected: exactly the 4 commits of Tasks 0–3. Any other commit → release the claim and return `STOPPED foreign commits on branch`.

(If `origin/master` moved meanwhile, do not rebase or force-push; GitHub reports conflicts on the PR. The only expected one is the #622 row in `docs/testing/e2e-suite-c.md`, see Risks.)

---

### Task 6 (A8): Push and open the PR

- [ ] Run: `git -C <repo> push -u origin agent/issue-506-add-product-pending-review`

- [ ] Write the PR body to a scratch file outside `<repo>` (e.g. `<scratch>/pr-506-body.md`; never commit it) with exactly the text below, after replacing the `<result>` / `<N passed, M skipped>` placeholders with the real Task 4 output:

```markdown
Closes #506

## What

Maintainer decision on #506 (2026-12-21): **yes, create the review row.**

`add_product_with_allergens` now also inserts one `pending_reviews` row in the
same transaction as the product and its `product_allergens` rows:

- `product_id` = the new product, `status` = `pending` (column default);
- `contributor_id = auth.uid()`: taken from the caller's session by the
  database, never from a client parameter (the RPC has none), so it is the
  app's own anonymous uid, the one My Reviews filters on;
- `allergen_reports` = the contains picks then the may-contain picks, in the
  existing `{allergen_id, status}` shape; `[]` with no picks.

A failed submit (e.g. duplicate barcode) rolls back everything, review row
included. The RPC keeps its signature, return type, `SECURITY DEFINER` and
grants, so `ProductService.addProduct` is unchanged (comment only) and the
`pending_reviews` policies are untouched.

- Migration `supabase/migrations/20261223220000_add_product_queues_pending_review.sql`
  (`create or replace`, idempotent) + the same body in `supabase/schema.sql`.
- Specs: `add-product-step-1-barcode.md` §6 (as the decision asks), plus the
  step-4 and success data notes; `index.md` row 9.
- E2E Suite C: `ADD-01 (review queue)` and `MYR-01` un-skipped;
  `docs/testing/e2e-suite-c.md` updated.

## Tests

- `app/test/tool/add_product_pending_review_rpc_test.dart` (offline): the
  function in `schema.sql` equals the newest migration's definition; one
  `pending_reviews` insert with `auth.uid()` and both pick lists; written after
  the allergen rows and before the result; no contributor parameter; still
  `SECURITY DEFINER` with pinned `search_path`; EXECUTE for `anon`,
  `authenticated`.
- RPC check on a scratch PostgreSQL 16 (stand-in `auth.uid()` and roles, every
  migration applied in order, the new one twice): one pending row with the
  session uid and both picks; `[]` with no picks; null contributor without a
  session; duplicate barcode fails with no extra product or review row;
  `schema.sql` and the migrations produce the same function body.
- Not run here (no Docker / Supabase CLI in this environment), left to CI:
  schema parity and E2E Suite C (nightly, or the `run-e2e` label).

## Results

- `flutter analyze lib test`: <result>
- `flutter analyze --no-fatal-infos`: <result>
- `flutter test`: <N passed, M skipped>

## Notes

- Expected conflict with #622 (issue #505) in `docs/testing/e2e-suite-c.md`:
  adjacent rows of the §5 case table; resolve by keeping both sides.
- Not in scope: the review queue does not exclude the contributor's own
  submissions, so a contributor could approve their own product. The decision
  did not ask for a filter; flagging it for a possible follow-up.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
```

- [ ] Open the PR (one command):

```bash
gh api -X POST repos/Maortz/allergy-detector/pulls -f title="feat(add-product): a submission queues a pending_reviews row (#506)" -f head=agent/issue-506-add-product-pending-review -f base=master -F body=@<scratch>/pr-506-body.md --jq .html_url
```

Record the printed `html_url`.

---

### Task 7 (A9): Comment on the issue and release the claim

- [ ] Run: `gh api -X POST repos/Maortz/allergy-detector/issues/506/comments -f body="PR <html_url> implements the 2026-12-21 decision: add_product_with_allergens now also inserts the pending_reviews row (contributor_id = auth.uid(), allergen_reports from the picks), with a migration, schema.sql, an offline RPC test, spec section 6, and ADD-01 (review queue) + MYR-01 un-skipped. E2E runs in CI."`
- [ ] Run: `gh api -X DELETE repos/Maortz/allergy-detector/issues/506/labels/agent-in-progress`
- [ ] Return `PR_OPENED <html_url>`.
