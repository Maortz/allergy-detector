# Issue #421 — `pending_reviews` Migration (schema.sql / migrations drift) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add a timestamped, idempotent migration under `supabase/migrations/` that creates the `pending_review_status` enum, the `pending_reviews` table, its 2 indexes, RLS and its 3 policies — exactly as declared in `supabase/schema.sql` (the "Community peer-review queue" block, lines 183-229) — so a database built from `migrations/` alone has the table the Community tab needs.

**Architecture:** One new SQL migration file, written in the same idempotent style as the precedent drift-fix migrations `20260628000000_*` (#331) and `20260628000001_*` (#350): guarded `create type`, `create table if not exists`, `create index if not exists`, guarded `create policy`. Verified in a **throwaway, isolated** `supabase/postgres` Docker container (unique name, no published ports, `--rm`) by applying every migration in order and running a catalog-assertion SQL script (RED before the new migration, GREEN after, GREEN again after re-applying = idempotent). One comment line is added to `schema.sql` pointing at the new migration, matching the #350 precedent. No Dart changes.

**Tech Stack:** PostgreSQL 17 (Supabase image `public.ecr.aws/supabase/postgres:17.11.0.004`, already pulled locally), Supabase CLI migrations layout, Docker, Flutter (verification only).

**Spec:** GitHub issue #421 (`gh issue view 421 --repo Maortz/allergy-detector`). Source of truth for the DDL: `supabase/schema.sql:183-229`.

## Global Constraints

- **Worktree:** all work happens in `W = /home/maortz/code/allergy-detector/.claude/worktrees/issue-421` on branch `agent/issue-421-pending-reviews-migration` (already created from `origin/master`). Never check out branches in `/home/maortz/code/allergy-detector`. Execution starts at Task 1.
- **ONE shell command per Bash call.** No `&&`, `;`, `||`, or pipes. Use absolute paths, `git -C W …`, `env -C W/app flutter …`. CWD resets between calls.
- **Shared Supabase stack:** containers named `supabase_*_allergy-detector` (db on host port 54322) are in use by other agents. **Never** run `supabase start/stop/db reset`, never `docker stop/rm` those containers, never connect to port 54322 or any remote Supabase. The only container this plan creates/stops is `issue421-verify-pg`.
- **Scratch dir:** `S = /tmp/claude-1000/s/190238241564/scratchpad`. Verification helpers live in `S/issue421/` and are **not** committed.
- Migration filename: `supabase/migrations/20261203000000_add_pending_reviews.sql` — sorts after `20260628000001_products_verified_and_community_update.sql` (it depends on `products` from `20260101000000_initial_schema.sql` and on `uuid-ossp`).
- DDL must match `schema.sql:194-229` exactly: enum labels `'pending', 'approved', 'rejected'`; policy names `"pending_reviews readable"`, `"pending_reviews insertable"`, `"pending_reviews updatable"`; index names `idx_pending_reviews_status (status, created_at)`, `idx_pending_reviews_contributor (contributor_id)`.
- Do **not** modify `supabase/seed.sql`, `supabase/config.toml` (PR #423 touches it), or any other table's DDL. Other drift is explicitly out of scope per the issue.
- Commit footer: `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`. Never force-push, never merge.

## Review Focus

1. **Re-application / already-patched DB** — the issue's reporter hand-applied the `schema.sql` block to their local DB; a DB built from `schema.sql` also already has every object. Expected: migration is a no-op there (no "already exists" error). Pinned by Task 1 Step 8 (re-apply, then re-verify GREEN).
2. **PostgREST role access** — PGRST205/404 is the user-visible symptom; the table must be reachable by `anon`/`authenticated` (Supabase default privileges grant this when migrations run as `postgres`). Pinned by the `has_table_privilege` assertions in the verify script.
3. **Column/type drift vs schema.sql** — a typo in a default or nullability would pass a "table exists" check but break `MyReviewsService` (`contributor_id`) or `CommunityReviewController` (`status`, `rejection_reason`, `reviewed_at`). Pinned by the exact column-signature assertion in the verify script.
4. **FK cascade** — deleting a product must cascade its reviews (`on delete cascade`). Pinned by the FK assertion in the verify script.
5. **Policy commands/expressions** — a policy with the right name but wrong `cmd`/`qual` would silently block approve/reject UPDATEs. Pinned by the per-policy `cmd`/`qual`/`with_check` assertions and the exactly-3-policies count.

---

## File Structure

- **Create** `supabase/migrations/20261203000000_add_pending_reviews.sql` — the fix: pending_reviews enum/table/indexes/RLS/policies, idempotent.
- **Modify** `supabase/schema.sql` (comment only, in the block at lines 183-193) — cross-reference to the new migration, as #350 did for `verified`.
- **Create (scratch, not committed)** `S/issue421/00_test_shim.sql`, `S/issue421/verify_pending_reviews.sql` — test harness.
- **Create (committed with the change)** this plan file.

---

### Task 1: Add the `pending_reviews` migration, verified in a throwaway Postgres

**Files:**
- Create: `W/supabase/migrations/20261203000000_add_pending_reviews.sql`
- Modify: `W/supabase/schema.sql` (comment block above line 194)
- Test (scratch): `S/issue421/00_test_shim.sql`, `S/issue421/verify_pending_reviews.sql`

**Interfaces:**
- Consumes: `public.products(id)` (initial migration), `uuid_generate_v4()` (uuid-ossp, initial migration), Supabase roles `anon` / `authenticated`.
- Produces: `public.pending_review_status` enum, `public.pending_reviews` table with columns `id, product_id, contributor_id, allergen_reports, contributor_note, status, rejection_reason, reviewer_id, created_at, reviewed_at` — consumed by `app/lib/services/community_review_controller.dart`, `app/lib/services/my_reviews_service.dart`, and `supabase/seed.sql`.

- [ ] **Step 1: Write the test-only auth shim**

Create `/tmp/claude-1000/s/190238241564/scratchpad/issue421/00_test_shim.sql` (Write tool) with exactly:

```sql
-- TEST-ONLY shim for the throwaway supabase/postgres container (issue #421).
-- The bare supabase/postgres image ships an older auth.users without the
-- GoTrue-managed `is_anonymous` column; the initial migration's
-- purge_abandoned_anonymous_users() (language sql) is validated at create time
-- and references it. A real `supabase start` gets this column from GoTrue.
alter table auth.users add column if not exists is_anonymous boolean not null default false;
```

- [ ] **Step 2: Write the verification (test) script**

Create `/tmp/claude-1000/s/190238241564/scratchpad/issue421/verify_pending_reviews.sql` with exactly:

```sql
-- Issue #421 verification: asserts every pending_reviews object declared in
-- supabase/schema.sql exists after applying supabase/migrations/ only.
-- Raises an exception (non-zero psql exit with ON_ERROR_STOP=1) on the first
-- missing/mismatched object; prints 'PENDING_REVIEWS_PARITY_OK' on success.
do $$
declare
  _cols text;
  _enum text;
begin
  -- enum type + labels in order
  select string_agg(e.enumlabel, ',' order by e.enumsortorder) into _enum
  from pg_enum e
  where e.enumtypid = to_regtype('public.pending_review_status');
  if _enum is distinct from 'pending,approved,rejected' then
    raise exception 'FAIL enum public.pending_review_status: got %', _enum;
  end if;

  -- table
  if to_regclass('public.pending_reviews') is null then
    raise exception 'FAIL table public.pending_reviews missing';
  end if;

  -- columns: name:type:not_null:default, in ordinal order
  select string_agg(
           a.attname || ':' || format_type(a.atttypid, a.atttypmod) || ':' ||
           a.attnotnull || ':' ||
           -- pg_get_expr schema-qualifies uuid_generate_v4 only when
           -- `extensions` is off the search_path; normalise it away.
           replace(coalesce(pg_get_expr(d.adbin, d.adrelid), ''), 'extensions.', ''),
           '|' order by a.attnum) into _cols
  from pg_attribute a
  left join pg_attrdef d on d.adrelid = a.attrelid and d.adnum = a.attnum
  where a.attrelid = 'public.pending_reviews'::regclass
    and a.attnum > 0 and not a.attisdropped;
  if _cols is distinct from
       'id:uuid:true:uuid_generate_v4()'
    || '|product_id:uuid:true:'
    || '|contributor_id:uuid:false:'
    || '|allergen_reports:jsonb:true:''[]''::jsonb'
    || '|contributor_note:text:false:'
    || '|status:pending_review_status:true:''pending''::pending_review_status'
    || '|rejection_reason:text:false:'
    || '|reviewer_id:uuid:false:'
    || '|created_at:timestamp with time zone:true:now()'
    || '|reviewed_at:timestamp with time zone:false:'
  then
    raise exception 'FAIL pending_reviews columns: got %', _cols;
  end if;

  -- primary key on id + FK to products(id) on delete cascade
  if not exists (
    select 1 from pg_constraint
    where conrelid = 'public.pending_reviews'::regclass and contype = 'p'
      and pg_get_constraintdef(oid) = 'PRIMARY KEY (id)'
  ) then
    raise exception 'FAIL pending_reviews primary key (id) missing';
  end if;
  if not exists (
    select 1 from pg_constraint
    where conrelid = 'public.pending_reviews'::regclass and contype = 'f'
      and pg_get_constraintdef(oid)
          = 'FOREIGN KEY (product_id) REFERENCES products(id) ON DELETE CASCADE'
  ) then
    raise exception 'FAIL pending_reviews FK product_id -> products(id) on delete cascade missing';
  end if;

  -- indexes
  if not exists (
    select 1 from pg_indexes
    where schemaname = 'public' and tablename = 'pending_reviews'
      and indexname = 'idx_pending_reviews_status'
      and indexdef like '%USING btree (status, created_at)'
  ) then
    raise exception 'FAIL index idx_pending_reviews_status (status, created_at) missing';
  end if;
  if not exists (
    select 1 from pg_indexes
    where schemaname = 'public' and tablename = 'pending_reviews'
      and indexname = 'idx_pending_reviews_contributor'
      and indexdef like '%USING btree (contributor_id)'
  ) then
    raise exception 'FAIL index idx_pending_reviews_contributor (contributor_id) missing';
  end if;

  -- RLS enabled
  if not (select relrowsecurity from pg_class
          where oid = 'public.pending_reviews'::regclass) then
    raise exception 'FAIL RLS not enabled on pending_reviews';
  end if;

  -- the three policies, with their commands and expressions
  if not exists (
    select 1 from pg_policies
    where schemaname = 'public' and tablename = 'pending_reviews'
      and policyname = 'pending_reviews readable' and cmd = 'SELECT'
      and qual = 'true' and with_check is null
  ) then
    raise exception 'FAIL policy "pending_reviews readable" missing/mismatched';
  end if;
  if not exists (
    select 1 from pg_policies
    where schemaname = 'public' and tablename = 'pending_reviews'
      and policyname = 'pending_reviews insertable' and cmd = 'INSERT'
      and qual is null and with_check = 'true'
  ) then
    raise exception 'FAIL policy "pending_reviews insertable" missing/mismatched';
  end if;
  if not exists (
    select 1 from pg_policies
    where schemaname = 'public' and tablename = 'pending_reviews'
      and policyname = 'pending_reviews updatable' and cmd = 'UPDATE'
      and qual = 'true' and with_check = 'true'
  ) then
    raise exception 'FAIL policy "pending_reviews updatable" missing/mismatched';
  end if;
  if (select count(*) from pg_policies
      where schemaname = 'public' and tablename = 'pending_reviews') <> 3 then
    raise exception 'FAIL expected exactly 3 policies on pending_reviews';
  end if;

  -- PostgREST roles can reach the table (Supabase default privileges)
  if not (has_table_privilege('anon', 'public.pending_reviews', 'SELECT')
          and has_table_privilege('anon', 'public.pending_reviews', 'INSERT')
          and has_table_privilege('anon', 'public.pending_reviews', 'UPDATE')
          and has_table_privilege('authenticated', 'public.pending_reviews', 'SELECT')
          and has_table_privilege('authenticated', 'public.pending_reviews', 'INSERT')
          and has_table_privilege('authenticated', 'public.pending_reviews', 'UPDATE')) then
    raise exception 'FAIL anon/authenticated lack SELECT/INSERT/UPDATE on pending_reviews';
  end if;

  raise notice 'PENDING_REVIEWS_PARITY_OK';
end
$$;
```

- [ ] **Step 3: Start the isolated throwaway Postgres and apply the EXISTING migrations**

One command per call, in order:

1. `docker rm -f issue421-verify-pg` — clears a stale container from an earlier attempt (an "No such container" error is fine). This name is unique to this issue; never use any `supabase_*` name.
2. `docker run -d --rm --name issue421-verify-pg -e POSTGRES_PASSWORD=verify421 -v /home/maortz/code/allergy-detector/.claude/worktrees/issue-421/supabase:/repo:ro -v /tmp/claude-1000/s/190238241564/scratchpad/issue421:/checks:ro public.ecr.aws/supabase/postgres:17.11.0.004`
   (No `-p`: nothing is published to the host, so it cannot collide with the shared stack on 54322.)
3. `docker exec issue421-verify-pg pg_isready -U postgres -h localhost` — repeat this exact command (separate calls) until it prints `accepting connections` (exit 0). The image runs an init phase first (~5-15 s); `-h localhost` matters because TCP only opens after init completes. If not ready after ~10 attempts, run `docker logs --tail 30 issue421-verify-pg` and report FAILED.
4. `docker exec issue421-verify-pg psql -U supabase_admin -d postgres -v ON_ERROR_STOP=1 -f /checks/00_test_shim.sql` → expect `ALTER TABLE`.
5. `docker exec issue421-verify-pg psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f /repo/migrations/20260101000000_initial_schema.sql` → exit 0, ends with `DO`.
6. `docker exec issue421-verify-pg psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f /repo/migrations/20260628000000_add_product_with_allergens_rpc.sql` → `ALTER TABLE / CREATE FUNCTION / GRANT`.
7. `docker exec issue421-verify-pg psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f /repo/migrations/20260628000001_products_verified_and_community_update.sql` → `ALTER TABLE / DO / REVOKE / GRANT`.

(Migrations run as `postgres`, as the Supabase CLI does, so default privileges to `anon`/`authenticated` apply.)

- [ ] **Step 4: Run the verify script — confirm RED**

Run: `docker exec issue421-verify-pg psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f /checks/verify_pending_reviews.sql`
Expected: exit code 3 with `ERROR:  FAIL enum public.pending_review_status: got <NULL>` — this reproduces the issue (object absent from migrations).

- [ ] **Step 5: Create the migration**

Create `/home/maortz/code/allergy-detector/.claude/worktrees/issue-421/supabase/migrations/20261203000000_add_pending_reviews.sql` with exactly this content (it was dry-run verified against the same image during planning):

```sql
-- Issue #421 — bring `migrations/` in line with `schema.sql` for the community
-- peer-review queue (issue #54 / CR11).
--
-- `schema.sql` defines the `pending_review_status` enum, the `pending_reviews`
-- table, its two indexes, and its three RLS policies, but none of these were
-- ever added to a migration. A database built from `migrations/` alone
-- (`supabase start` / `supabase db reset` / `supabase db push`) therefore has no
-- `pending_reviews` table, and PostgREST answers every Community-tab read with
-- PGRST205 ("Could not find the table 'public.pending_reviews' in the schema
-- cache"). This migration closes that gap. Kept in sync with
-- `schema.sql` (the "Community peer-review queue" block).
--
-- Backs `CommunityReviewScreen` + `CommunityReviewController`. Each row is a
-- community-contributed allergen report for an existing product, awaiting a
-- reviewer's approve/reject decision. `allergen_reports` is a JSONB array of
-- `{ "allergen_id": uuid, "status": 'contains' | 'may_contain' | 'absent' }`
-- objects, stored denormalised because it is always read/written as one opaque
-- blob alongside the review and never queried by allergen.
--
-- All statements are idempotent (guarded `create type` / `create table if not
-- exists` / `create index if not exists` / guarded `create policy`) so
-- re-applying — or applying on a DB already built from `schema.sql`, or one
-- hand-patched with the schema.sql block as the issue's workaround describes —
-- is a no-op.

-- 1. Review status enum. `create type` has no `if not exists`, so guard it.
do $$
begin
  if to_regtype('public.pending_review_status') is null then
    create type public.pending_review_status as enum ('pending', 'approved', 'rejected');
  end if;
end
$$;

-- 2. The review queue table.
create table if not exists pending_reviews (
  id uuid primary key default uuid_generate_v4(),
  product_id uuid not null references products(id) on delete cascade,
  contributor_id uuid,
  allergen_reports jsonb not null default '[]'::jsonb,
  contributor_note text,
  status pending_review_status not null default 'pending',
  rejection_reason text,
  reviewer_id uuid,
  created_at timestamptz not null default now(),
  reviewed_at timestamptz
);

-- 3. Indexes: the queue is read `where status = 'pending' order by created_at`
--    (CommunityReviewController.fetchPending), and per-contributor by
--    MyReviewsService.
create index if not exists idx_pending_reviews_status on pending_reviews(status, created_at);
create index if not exists idx_pending_reviews_contributor on pending_reviews(contributor_id);

-- 4. RLS. No auth in the MVP (allergen profiles live client-side), so RLS is
--    opened up to the anon/authenticated roles the app actually uses. The
--    policies are defined now so the table is ready to tighten to `auth.uid()`
--    ownership once auth lands — see issue #54. `enable row level security` is
--    itself idempotent; `create policy` has no `if not exists`, so guard each.
alter table pending_reviews enable row level security;

do $$
begin
  if not exists (
    select 1 from pg_policies
    where schemaname = 'public' and tablename = 'pending_reviews'
      and policyname = 'pending_reviews readable'
  ) then
    execute 'create policy "pending_reviews readable"
      on pending_reviews for select
      using (true)';
  end if;

  if not exists (
    select 1 from pg_policies
    where schemaname = 'public' and tablename = 'pending_reviews'
      and policyname = 'pending_reviews insertable'
  ) then
    execute 'create policy "pending_reviews insertable"
      on pending_reviews for insert
      with check (true)';
  end if;

  if not exists (
    select 1 from pg_policies
    where schemaname = 'public' and tablename = 'pending_reviews'
      and policyname = 'pending_reviews updatable'
  ) then
    execute 'create policy "pending_reviews updatable"
      on pending_reviews for update
      using (true)
      with check (true)';
  end if;
end
$$;
```

- [ ] **Step 6: Apply the new migration**

Run: `docker exec issue421-verify-pg psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f /repo/migrations/20261203000000_add_pending_reviews.sql`
Expected: exit 0; output `DO / CREATE TABLE / CREATE INDEX / CREATE INDEX / ALTER TABLE / DO`.

- [ ] **Step 7: Run the verify script — confirm GREEN**

Run: `docker exec issue421-verify-pg psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f /checks/verify_pending_reviews.sql`
Expected: exit 0 with `NOTICE:  PENDING_REVIEWS_PARITY_OK`.

- [ ] **Step 8: Idempotency — re-apply then re-verify**

1. `docker exec issue421-verify-pg psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f /repo/migrations/20261203000000_add_pending_reviews.sql` → exit 0; `NOTICE: relation ... already exists, skipping` lines are expected, no `ERROR`.
2. `docker exec issue421-verify-pg psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f /checks/verify_pending_reviews.sql` → `PENDING_REVIEWS_PARITY_OK` again.

- [ ] **Step 9: Tear down the throwaway container**

Run: `docker stop issue421-verify-pg` → prints `issue421-verify-pg` (`--rm` removes it). Do this even if an earlier step failed. Then `docker ps --format "{{.Names}}"` and confirm the `supabase_*_allergy-detector` containers are still listed (untouched) and `issue421-verify-pg` is gone.

- [ ] **Step 10: Cross-reference the migration from `schema.sql`**

In `W/supabase/schema.sql`, in the comment block that ends with `-- never queried by allergen.` (immediately above `create type pending_review_status ...`, ~line 193), append these two comment lines directly after `-- never queried by allergen.`:

```sql
--
-- Migration: supabase/migrations/20261203000000_add_pending_reviews.sql (issue #421).
```

Comment-only change: no DDL in `schema.sql` changes.

- [ ] **Step 11: Static parity check (schema.sql vs migration)**

Run: `grep -c -E "pending_review_status|idx_pending_reviews_status|idx_pending_reviews_contributor|\"pending_reviews readable\"|\"pending_reviews insertable\"|\"pending_reviews updatable\"|create table if not exists pending_reviews" /home/maortz/code/allergy-detector/.claude/worktrees/issue-421/supabase/migrations/20261203000000_add_pending_reviews.sql`
Expected: a count ≥ 7 (every object name present).

Run: `git -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-421 diff --stat`
Expected: only `supabase/schema.sql` modified (2 insertions); the new migration shows under `git status` as untracked. No other files.

(Commit happens in A8 together with the plan file.)

---

### Task 2: Flutter regression verification (no Dart changes expected)

**Files:** none modified.

- [ ] **Step 1:** `env -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-421/app flutter pub get` → exit 0.
- [ ] **Step 2:** `env -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-421/app flutter analyze lib test` → `No issues found!`
- [ ] **Step 3:** `env -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-421/app flutter test` → ends with `All tests passed!`. Record the pass count for the PR body. (Do not add `pumpAndSettle` anywhere in `search_scan_screen_test.dart`.) If any test fails, check whether it also fails on `origin/master` (pre-existing) before touching anything; this change has no Dart surface, so a failure is almost certainly unrelated — report it, do not "fix" unrelated tests.

---

### A6: Spec index update

**No screens affected — skip.** This is a DB-only migration; no screen's UI, copy, or behaviour changes, and `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` tracks Dart screen implementation vs. spec/art (rows 11 Community Hub, 12 Community Review, MyReviewsScreen, ContributionHistoryScreen are already ✓ for code). Do not edit `index.md`.

---

### A7: Drift check

1. `git -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-421 fetch origin`
2. `git -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-421 log origin/master..HEAD --oneline`

Before the A8 commit this should print nothing; after it, exactly the one commit from A8. Any other (foreign) commit → stop and return `STOPPED foreign commits on branch`. If `origin/master` moved and touched `supabase/migrations/` (e.g. someone else added a `pending_reviews` migration), stop and report rather than rebasing blindly; otherwise moving master is fine (no rebase needed — the PR will be checked by CI).

---

### A8: Commit, push, PR

1. `git -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-421 add supabase/migrations/20261203000000_add_pending_reviews.sql supabase/schema.sql docs/superpowers/plans/2026-12-03-issue-421-pending-reviews-migration.md`
2. `git -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-421 status --short` → exactly those 3 paths staged (`A`, `M`, `A`), nothing else.
3. Commit (single command; message via multiple `-m`):
   `git -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-421 commit -m "fix(db): add pending_reviews migration so supabase start has the table (#421)" -m "schema.sql declared the pending_review_status enum, pending_reviews table, its 2 indexes and 3 RLS policies, but no migration created them, so a DB built from supabase/migrations alone returned PGRST205 on every Community-tab read. Add an idempotent migration (20261203000000_add_pending_reviews.sql) mirroring schema.sql:194-229 and cross-reference it from schema.sql." -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`
4. Re-run A7 step 2 → exactly this one commit.
5. `git -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-421 push -u origin agent/issue-421-pending-reviews-migration` (never `--force`).
6. Write the PR body with the Write tool to `/tmp/claude-1000/s/190238241564/scratchpad/issue421/pr-body.md`, filling the bracketed counts from the actual run output:

```markdown
Closes #421

## Summary
- Adds `supabase/migrations/20261203000000_add_pending_reviews.sql`: creates the `pending_review_status` enum, `pending_reviews` table, `idx_pending_reviews_status` / `idx_pending_reviews_contributor`, enables RLS and the 3 policies (`readable` / `insertable` / `updatable`) — mirroring `supabase/schema.sql:194-229`.
- Fully idempotent (guarded `create type` / `create policy`, `if not exists` table + indexes), matching the #331/#350 drift-fix migrations — safe on DBs built from `schema.sql` or hand-patched per the issue's workaround.
- `schema.sql`: comment-only cross-reference to the new migration.

## Verification
Run in an isolated throwaway container (`public.ecr.aws/supabase/postgres:17.11.0.004`, no published ports; the shared local Supabase stack was not touched), applying all 4 migrations in order as `postgres`, then a catalog-assertion script (enum labels, exact column signatures/defaults, PK, FK `on delete cascade`, both indexes, RLS on, the 3 policies' cmd/qual/with_check, `anon`/`authenticated` SELECT/INSERT/UPDATE privileges):
- Before the new migration: FAIL `enum public.pending_review_status: got <NULL>` (reproduces the bug)
- After: `PENDING_REVIEWS_PARITY_OK`
- Re-applied the migration a second time: no errors, still `PENDING_REVIEWS_PARITY_OK` (idempotent)
- `flutter analyze lib test`: No issues found
- `flutter test`: [N] tests passed

A full `supabase db reset` was not run, to avoid resetting the shared local stack other agents are using. (A test-only shim added `auth.users.is_anonymous` in the bare Postgres image; GoTrue provides it in a real stack.)

## Pre-existing issues found (not fixed here, out of scope)
- `supabase/seed.sql` uses invalid UUID literals (`p0000000-…`, `r0000000-…` — `p`/`r` are not hex), so seeding fails with `invalid input syntax for type uuid` at the `products` insert on any fresh `supabase db reset`/`start`, independent of this change. Worth a follow-up issue. Filed and fixed as #448.
- Other `schema.sql` objects are also absent from `migrations/`: `public.is_admin()`, the `brands_admin_insert/update/delete` policies, the `profiles_guard_is_admin_insert` trigger, and the newer insert-aware `guard_profiles_is_admin()` body. The issue scoped the audit out; worth a follow-up issue.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
```

7. `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-421-pending-reviews-migration --title "fix(db): add pending_reviews migration (schema.sql/migrations drift) (#421)" --body-file /tmp/claude-1000/s/190238241564/scratchpad/issue421/pr-body.md` → record the PR URL. Do not merge.

---

### A9: Link and release claim

1. `gh issue comment 421 --repo Maortz/allergy-detector --body "Opened <PR URL> — adds an idempotent migration (20261203000000_add_pending_reviews.sql) creating pending_review_status, pending_reviews, its 2 indexes and 3 RLS policies, verified RED→GREEN→idempotent in an isolated Postgres. Also noted (out of scope): seed.sql has invalid UUID literals, and is_admin()/brands_admin_* policies/profiles_guard_is_admin_insert are also missing from migrations."` (substitute the real URL).
2. `gh issue edit 421 --repo Maortz/allergy-detector --remove-label agent-in-progress`
