# Issue #449 — Admin-gate / profiles insert-guard Migration (schema.sql / migrations drift) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add a timestamped, idempotent migration under `supabase/migrations/` that brings a migrations-only database to parity with `supabase/schema.sql` for the four admin objects named in issue #449: the insert-aware `public.guard_profiles_is_admin()` body, the `profiles_guard_is_admin_insert` trigger, `public.is_admin()`, and the `brands_admin_insert` / `brands_admin_update` / `brands_admin_delete` RLS policies.

**Architecture:** One new SQL migration file in the house drift-fix style (#331 `20260628000000_*`, #350 `20260628000001_*`, #421 `20261203000000_*`): `create or replace function`, `drop trigger if exists` + `create trigger`, guarded `create policy` inside a `do $$` block. It is verified in **two throwaway, isolated** `supabase/postgres` containers: one built from `migrations/` only (RED before the new migration, GREEN after, GREEN again after re-applying), one built from `schema.sql` (the new migration must be a no-op there). A catalog-assertion script, a behavioural RLS/trigger script and an exact `pg_get_functiondef` / `pg_policies` / `pg_get_triggerdef` diff between the two containers prove parity. `schema.sql` gets comment-only cross-references. No Dart changes.

**Tech Stack:** PostgreSQL 17 (Supabase image `public.ecr.aws/supabase/postgres:17.11.0.004`, already pulled locally), Supabase CLI migrations layout, Docker.

**Spec:** GitHub issue #449 (`gh issue view 449 --repo Maortz/allergy-detector`). Source of truth for the DDL: `supabase/schema.sql:353-441` (guard function, both guard triggers, `is_admin()`, the 3 `brands_admin_*` policies). House-pattern precedent: `docs/superpowers/plans/2026-12-03-issue-421-pending-reviews-migration.md`.

**Planning dry-run:** every SQL file below was run during planning against the same image (both containers): RED on master migrations (`FAIL function public.is_admin() missing`), GREEN after the new migration, idempotent re-apply, no-op on a `schema.sql` DB, exact parity diff (empty), and the full `pg_dump --schema-only -n public` diff showed only the pre-existing `products` column-order difference described in Task 1 Step 16.

## Global Constraints

- **Working copy / branch:** work in `R = /home/maortz/code/allergy-detector` on branch `agent/issue-449-admin-objects-migration` (already created from up-to-date `origin/master` by the planner). Before Task 1, run `git -C /home/maortz/code/allergy-detector branch --show-current` and confirm it prints `agent/issue-449-admin-objects-migration`; otherwise run `git -C /home/maortz/code/allergy-detector checkout agent/issue-449-admin-objects-migration`. Never check out other branches mid-task.
- **ONE shell command per Bash call.** No `&&`, `;`, `||`, chaining or subshells. A single output redirection (`> file`) is allowed where a step says so. Use absolute paths, `git -C /home/maortz/code/allergy-detector …`. CWD resets between calls.
- **Shared Supabase stack:** containers named `supabase_*_allergy-detector` (db on host port 54322) belong to other agents. **Never** run `supabase start/stop/db reset/db push`, never `docker stop/rm` those containers, never connect to port 54322 or any remote Supabase. The only containers this plan creates/stops are `pg449-verify-mig` and `pg449-verify-schema` (no `-p`, nothing published to the host, `--rm`).
- **Scratch dir:** `S = /tmp/claude-1000/s/190238241564/scratchpad/issue449`. Verification helpers live in `S/checks/`, outputs in `S/out/`. **Not committed.**
- **Migration filename:** `supabase/migrations/20261208000000_add_admin_gate_and_profiles_insert_guard.sql` — sorts after `20261203000000_add_pending_reviews.sql` (the latest existing migration). It depends on `public.profiles`, `public.brands`, `auth.uid()` (all from `20260101000000_initial_schema.sql`).
- Function bodies (the text between `$$ … $$`) must be **byte-identical** to `schema.sql:368-389` (`guard_profiles_is_admin`) and `schema.sql:422-427` (`is_admin`), so `pg_get_functiondef` matches exactly. Policy names/expressions must match `schema.sql:434-441`; trigger must be `before insert on profiles for each row execute function public.guard_profiles_is_admin()`.
- **Parity only** — no change to admin semantics (issue "Out of Scope").
- Do **not** modify `supabase/seed.sql` (sibling PR #450 / issue #448 owns it), `supabase/config.toml`, any existing migration, or any DDL in `schema.sql` (comments only).
- **No personal data in SQL or GitHub posts.** `is_admin()` is purely data-driven (`profiles.is_admin`); no admin email or user id is hard-coded anywhere and none must be added. Test fixtures use `@example.test` addresses and synthetic UUIDs and live only in scratch.
- The untracked `.claude/jobs/` dir is expected — never stage or commit it.
- Commit footer: `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`. PR body ends with `🤖 Generated with [Claude Code](https://claude.com/claude-code)`. Never force-push, never merge.

## Review Focus

1. **Applying on a DB built from `schema.sql`** (policies/trigger/function already exist) — must be a silent no-op, no "already exists" error, no duplicate policy. Pinned by Task 1 Steps 12-13 (apply on `pg449-verify-schema`, re-run assertions incl. "exactly 4 policies on brands").
2. **Function body drift** — a whitespace/comment difference inside `$$` would pass a "function exists" check but break the parity AC. Pinned by the exact `diff` of `dump_admin_objects.sql` output across the two containers (Task 1 Step 15).
3. **Trusted-backend path still works** — a superuser/`service_role` write with no JWT claims must still be able to set `is_admin = true` (otherwise no admin can ever be created). Pinned by the behaviour script fixture `update … set is_admin = true` followed by `is_admin()` returning true for that user.
4. **Lost-profile re-insert with `is_admin = true`** — the exact escalation the insert trigger exists for. Pinned by the behaviour script "user 3" block (row lands with `is_admin = false`).
5. **Non-admin brand UPDATE/DELETE** — RLS filters these to 0 rows rather than erroring; a mis-written `using` clause would let them through silently. Pinned by the `row_count = 0` assertions for the non-admin and `row_count = 1` for the admin in the behaviour script.

---

## File Structure

- **Create** `supabase/migrations/20261208000000_add_admin_gate_and_profiles_insert_guard.sql` — the fix (4 objects, idempotent).
- **Modify** `supabase/schema.sql` — two comment-only cross-references to the new migration (after line 363 and after line 416).
- **Create (scratch, not committed)** `S/checks/00_test_shim.sql`, `S/checks/verify_admin_objects.sql`, `S/checks/behaviour_admin_objects.sql`, `S/checks/dump_admin_objects.sql`; outputs in `S/out/`.
- **Commit** this plan file with the change.

---

### Task 1: Add the admin-objects migration, verified in throwaway Postgres containers

**Files:**
- Create: `/home/maortz/code/allergy-detector/supabase/migrations/20261208000000_add_admin_gate_and_profiles_insert_guard.sql`
- Modify: `/home/maortz/code/allergy-detector/supabase/schema.sql` (comments only)
- Test (scratch): `S/checks/*.sql`

**Interfaces:**
- Consumes: `public.profiles(id, is_admin)`, `public.brands`, `auth.uid()`, `auth.users` + trigger `on_auth_user_created` (initial migration); Supabase roles `anon` / `authenticated`.
- Produces: `public.is_admin() returns boolean` (sql, stable, security definer, `search_path=''`); insert-aware `public.guard_profiles_is_admin()`; trigger `profiles_guard_is_admin_insert` (BEFORE INSERT on `public.profiles`); policies `brands_admin_insert` (INSERT, with check `is_admin()`), `brands_admin_update` (UPDATE, using+with check `is_admin()`), `brands_admin_delete` (DELETE, using `is_admin()`). Consumed by `app/lib/screens/admin_brands_screen.dart` (brand CRUD) and `app/lib/services/profile_service.dart` (reads `profiles.is_admin`).

- [ ] **Step 1: Create the scratch dirs**

Run: `mkdir -p /tmp/claude-1000/s/190238241564/scratchpad/issue449/checks /tmp/claude-1000/s/190238241564/scratchpad/issue449/out`
Expected: exit 0, no output.

- [ ] **Step 2: Write the test-only auth shim**

Create `S/checks/00_test_shim.sql` (Write tool) with exactly:

```sql
-- TEST-ONLY shim for the throwaway supabase/postgres container (issue #449).
-- The bare supabase/postgres image ships an older auth.users without the
-- GoTrue-managed `is_anonymous` column; purge_abandoned_anonymous_users()
-- (language sql) is validated at create time and references it. A real
-- `supabase start` gets this column from GoTrue. Not committed.
alter table auth.users add column if not exists is_anonymous boolean not null default false;
```

- [ ] **Step 3: Write the catalog-assertion script**

Create `S/checks/verify_admin_objects.sql` with exactly:

```sql
-- Issue #449 catalog assertions: every admin object declared in
-- supabase/schema.sql exists, with the schema.sql shape, after applying
-- supabase/migrations/ only. Raises on the first missing/mismatched object
-- (non-zero psql exit under ON_ERROR_STOP=1); prints ADMIN_OBJECTS_PARITY_OK.
do $$
declare
  _p record;
  _src text;
begin
  -- 1. is_admin(): sql, stable, security definer, search_path='', returns bool
  select p.prosrc, p.provolatile, p.prosecdef, p.proconfig,
         l.lanname, format_type(p.prorettype, null) as rettype
    into _p
  from pg_proc p join pg_language l on l.oid = p.prolang
  where p.oid = to_regprocedure('public.is_admin()');
  if _p is null or _p.lanname is null then
    raise exception 'FAIL function public.is_admin() missing';
  end if;
  if _p.lanname <> 'sql' or _p.provolatile <> 's' or not _p.prosecdef
     or _p.proconfig is distinct from array['search_path=""']
     or _p.rettype <> 'boolean'
     or _p.prosrc not like '%from public.profiles%where id = auth.uid() and is_admin = true%' then
    raise exception 'FAIL public.is_admin() shape mismatch: %', row_to_json(_p);
  end if;

  -- 2. guard_profiles_is_admin(): the insert-aware body (baseline from coalesce)
  select p.prosrc into _src from pg_proc p
  where p.oid = to_regprocedure('public.guard_profiles_is_admin()');
  if _src is null
     or _src not like '%_baseline boolean := coalesce(old.is_admin, false);%'
     or _src not like '%new.is_admin = _baseline;%'
     or _src like '%new.is_admin = old.is_admin%' then
    raise exception 'FAIL guard_profiles_is_admin() has the old UPDATE-only body';
  end if;

  -- 3. both guard triggers on profiles (BEFORE UPDATE and BEFORE INSERT)
  if not exists (
    select 1 from pg_trigger
    where tgrelid = 'public.profiles'::regclass and not tgisinternal
      and tgname = 'profiles_guard_is_admin_insert'
      and pg_get_triggerdef(oid) = 'CREATE TRIGGER profiles_guard_is_admin_insert BEFORE INSERT ON public.profiles FOR EACH ROW EXECUTE FUNCTION guard_profiles_is_admin()'
  ) then
    raise exception 'FAIL trigger profiles_guard_is_admin_insert missing/mismatched';
  end if;
  if not exists (
    select 1 from pg_trigger
    where tgrelid = 'public.profiles'::regclass and not tgisinternal
      and tgname = 'profiles_guard_is_admin'
      and pg_get_triggerdef(oid) = 'CREATE TRIGGER profiles_guard_is_admin BEFORE UPDATE ON public.profiles FOR EACH ROW EXECUTE FUNCTION guard_profiles_is_admin()'
  ) then
    raise exception 'FAIL trigger profiles_guard_is_admin missing/mismatched';
  end if;

  -- 4. the three brands_admin_* policies (cmd / qual / with_check)
  if not exists (
    select 1 from pg_policies
    where schemaname = 'public' and tablename = 'brands'
      and policyname = 'brands_admin_insert' and cmd = 'INSERT'
      and qual is null and with_check = 'is_admin()'
      and roles = '{public}' and permissive = 'PERMISSIVE'
  ) then
    raise exception 'FAIL policy brands_admin_insert missing/mismatched';
  end if;
  if not exists (
    select 1 from pg_policies
    where schemaname = 'public' and tablename = 'brands'
      and policyname = 'brands_admin_update' and cmd = 'UPDATE'
      and qual = 'is_admin()' and with_check = 'is_admin()'
      and roles = '{public}' and permissive = 'PERMISSIVE'
  ) then
    raise exception 'FAIL policy brands_admin_update missing/mismatched';
  end if;
  if not exists (
    select 1 from pg_policies
    where schemaname = 'public' and tablename = 'brands'
      and policyname = 'brands_admin_delete' and cmd = 'DELETE'
      and qual = 'is_admin()' and with_check is null
      and roles = '{public}' and permissive = 'PERMISSIVE'
  ) then
    raise exception 'FAIL policy brands_admin_delete missing/mismatched';
  end if;
  if (select count(*) from pg_policies
      where schemaname = 'public' and tablename = 'brands') <> 4 then
    raise exception 'FAIL expected exactly 4 policies on brands (public_read + 3 admin)';
  end if;

  raise notice 'ADMIN_OBJECTS_PARITY_OK';
end
$$;
```

- [ ] **Step 4: Write the behavioural script**

Create `S/checks/behaviour_admin_objects.sql` with exactly:

```sql
-- Issue #449 behavioural check. Run as supabase_admin (superuser) so the
-- fixtures can write auth.users and `set local role` can impersonate the
-- PostgREST roles. Everything runs in one transaction that is rolled back.
-- Prints ADMIN_BEHAVIOUR_OK; raises (non-zero exit) on the first violation.
--
-- Each actor sets BOTH request.jwt.claim.sub (read by the bare image's older
-- auth.uid()) and request.jwt.claims (read by guard_profiles_is_admin and by
-- the newer auth.uid() a real Supabase stack installs).
\set ON_ERROR_STOP 1
begin;

-- Fixtures (trusted backend): three auth users -> on_auth_user_created
-- provisions their profiles rows.
insert into auth.users (id, email) values
  ('00000000-0000-4000-8000-000000000001', 'member@example.test'),
  ('00000000-0000-4000-8000-000000000002', 'admin@example.test'),
  ('00000000-0000-4000-8000-000000000003', 'reinsert@example.test');

do $$
begin
  if (select count(*) from public.profiles
      where id in ('00000000-0000-4000-8000-000000000001',
                   '00000000-0000-4000-8000-000000000002',
                   '00000000-0000-4000-8000-000000000003')) <> 3 then
    raise exception 'FAIL on_auth_user_created did not provision 3 profiles rows';
  end if;
end
$$;

-- No request.jwt.claims -> trusted path: the guard lets the flag through.
update public.profiles set is_admin = true
  where id = '00000000-0000-4000-8000-000000000002';
-- Simulate a client that lost its auto-provisioned row.
delete from public.profiles where id = '00000000-0000-4000-8000-000000000003';
insert into public.brands (id, name_he)
  values ('00000000-0000-4000-8000-0000000000b1', 'issue449-fixture-brand');

-- ---- anon (no sub): cannot write brands --------------------------------
select set_config('request.jwt.claim.sub', '', true),
       set_config('request.jwt.claims', '{"role":"anon"}', true);
set local role anon;
do $$
begin
  begin
    insert into public.brands (name_he) values ('issue449-anon');
    raise exception 'FAIL anon brand insert was allowed';
  exception when insufficient_privilege then null;
  end;
end
$$;
reset role;

-- ---- authenticated non-admin (user 1) ----------------------------------
select set_config('request.jwt.claim.sub', '00000000-0000-4000-8000-000000000001', true),
       set_config('request.jwt.claims',
         '{"sub":"00000000-0000-4000-8000-000000000001","role":"authenticated"}', true);
set local role authenticated;
do $$
declare
  _n int;
begin
  if public.is_admin() then
    raise exception 'FAIL is_admin() true for non-admin';
  end if;

  begin
    insert into public.brands (name_he) values ('issue449-member');
    raise exception 'FAIL non-admin brand insert was allowed';
  exception when insufficient_privilege then null;
  end;

  update public.brands set name_he = 'hacked'
    where id = '00000000-0000-4000-8000-0000000000b1';
  get diagnostics _n = row_count;
  if _n <> 0 then
    raise exception 'FAIL non-admin brand update affected % rows', _n;
  end if;

  delete from public.brands where id = '00000000-0000-4000-8000-0000000000b1';
  get diagnostics _n = row_count;
  if _n <> 0 then
    raise exception 'FAIL non-admin brand delete affected % rows', _n;
  end if;

  -- UPDATE-path guard: the self-update is allowed by RLS (1 row) but the
  -- trigger silently freezes is_admin.
  update public.profiles set is_admin = true
    where id = '00000000-0000-4000-8000-000000000001';
  get diagnostics _n = row_count;
  if _n <> 1 then
    raise exception 'FAIL own-profile update affected % rows (auth.uid() not wired?)', _n;
  end if;
  if (select is_admin from public.profiles
      where id = '00000000-0000-4000-8000-000000000001') is distinct from false then
    raise exception 'FAIL non-admin self-escalated is_admin via UPDATE';
  end if;
end
$$;
reset role;

-- ---- authenticated user 3 re-inserts its lost profile with is_admin ----
select set_config('request.jwt.claim.sub', '00000000-0000-4000-8000-000000000003', true),
       set_config('request.jwt.claims',
         '{"sub":"00000000-0000-4000-8000-000000000003","role":"authenticated"}', true);
set local role authenticated;
do $$
begin
  insert into public.profiles (id, is_admin)
    values ('00000000-0000-4000-8000-000000000003', true);
  if (select is_admin from public.profiles
      where id = '00000000-0000-4000-8000-000000000003') is distinct from false then
    raise exception 'FAIL client self-escalated is_admin via INSERT';
  end if;
end
$$;
reset role;

-- ---- authenticated admin (user 2): full brand CRUD ---------------------
select set_config('request.jwt.claim.sub', '00000000-0000-4000-8000-000000000002', true),
       set_config('request.jwt.claims',
         '{"sub":"00000000-0000-4000-8000-000000000002","role":"authenticated"}', true);
set local role authenticated;
do $$
declare
  _n int;
begin
  if not public.is_admin() then
    raise exception 'FAIL is_admin() false for admin';
  end if;

  insert into public.brands (name_he) values ('issue449-admin');

  update public.brands set name_he = 'issue449-renamed'
    where id = '00000000-0000-4000-8000-0000000000b1';
  get diagnostics _n = row_count;
  if _n <> 1 then
    raise exception 'FAIL admin brand update affected % rows', _n;
  end if;

  delete from public.brands where id = '00000000-0000-4000-8000-0000000000b1';
  get diagnostics _n = row_count;
  if _n <> 1 then
    raise exception 'FAIL admin brand delete affected % rows', _n;
  end if;
end
$$;
reset role;

do $$ begin raise notice 'ADMIN_BEHAVIOUR_OK'; end $$;
rollback;
```

- [ ] **Step 5: Write the parity-dump script**

Create `S/checks/dump_admin_objects.sql` with exactly:

```sql
-- Issue #449 parity dump: emits the catalog definition of every object the
-- issue names, in a stable order, so the output from a migrations-built DB
-- can be `diff`ed against a schema.sql-built DB. Run with psql -At.
select 'FUNCTION ' || p.proname || E'\n' || pg_get_functiondef(p.oid)
from pg_proc p
where p.pronamespace = 'public'::regnamespace
  and p.proname in ('is_admin', 'guard_profiles_is_admin')
order by p.proname;

select 'POLICY ' || policyname || ' cmd=' || cmd || ' permissive=' || permissive
       || ' roles=' || roles::text || ' qual=' || coalesce(qual, '<null>')
       || ' with_check=' || coalesce(with_check, '<null>')
from pg_policies
where schemaname = 'public' and tablename = 'brands'
order by policyname;

select 'TRIGGER ' || pg_get_triggerdef(t.oid)
from pg_trigger t
where t.tgrelid = 'public.profiles'::regclass and not t.tgisinternal
order by t.tgname;
```

- [ ] **Step 6: Start both isolated throwaway containers**

One command per call, in order:

1. `docker ps -a --format "{{.Names}}" --filter name=pg449` → if anything is listed, `docker rm -f <name>` for each (only `pg449-*` names; never a `supabase_*` name).
2. `docker run -d --rm --name pg449-verify-mig -e POSTGRES_PASSWORD=verify449 -v /home/maortz/code/allergy-detector/supabase:/repo:ro -v /tmp/claude-1000/s/190238241564/scratchpad/issue449/checks:/checks:ro public.ecr.aws/supabase/postgres:17.11.0.004`
3. `docker run -d --rm --name pg449-verify-schema -e POSTGRES_PASSWORD=verify449 -v /home/maortz/code/allergy-detector/supabase:/repo:ro -v /tmp/claude-1000/s/190238241564/scratchpad/issue449/checks:/checks:ro public.ecr.aws/supabase/postgres:17.11.0.004`
4. `docker exec pg449-verify-mig pg_isready -U postgres -h localhost` — repeat (separate calls) until `accepting connections`. Init takes ~5-20 s; `no response` (exit 2) just means not ready yet. If not ready after ~10 attempts: `docker logs --tail 30 pg449-verify-mig`, tear down (Step 17), report FAILED.
5. `docker exec pg449-verify-schema pg_isready -U postgres -h localhost` — same.
6. `docker exec pg449-verify-mig psql -U supabase_admin -d postgres -v ON_ERROR_STOP=1 -f /checks/00_test_shim.sql` → `ALTER TABLE`.
7. `docker exec pg449-verify-schema psql -U supabase_admin -d postgres -v ON_ERROR_STOP=1 -f /checks/00_test_shim.sql` → `ALTER TABLE`.

(No `-p`: nothing published to the host, so no collision with the shared stack on 54322.)

- [ ] **Step 7: Build the migrations-only DB from the EXISTING migrations (as `postgres`, like the Supabase CLI)**

One command per call, each must exit 0:

1. `docker exec pg449-verify-mig psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f /repo/migrations/20260101000000_initial_schema.sql` → ends with `DO`.
2. `docker exec pg449-verify-mig psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f /repo/migrations/20260628000000_add_product_with_allergens_rpc.sql` → `ALTER TABLE / CREATE FUNCTION / GRANT`.
3. `docker exec pg449-verify-mig psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f /repo/migrations/20260628000001_products_verified_and_community_update.sql` → `ALTER TABLE / DO / REVOKE / GRANT`.
4. `docker exec pg449-verify-mig psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f /repo/migrations/20261203000000_add_pending_reviews.sql` → `DO / CREATE TABLE / CREATE INDEX / CREATE INDEX / ALTER TABLE / DO`.

- [ ] **Step 8: Confirm RED (catalog + behaviour)**

1. `docker exec pg449-verify-mig psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f /checks/verify_admin_objects.sql`
   Expected: exit 3, `ERROR:  FAIL function public.is_admin() missing`.
2. `docker exec pg449-verify-mig psql -U supabase_admin -d postgres -q -v ON_ERROR_STOP=1 -f /checks/behaviour_admin_objects.sql`
   Expected: exit 3, `ERROR:  function public.is_admin() does not exist`.

This reproduces the issue.

- [ ] **Step 9: Create the migration**

Create `/home/maortz/code/allergy-detector/supabase/migrations/20261208000000_add_admin_gate_and_profiles_insert_guard.sql` with exactly this content (dry-run verified during planning; the two `$$` bodies are byte-identical to `schema.sql` — do not reformat them):

```sql
-- Issue #449 — bring `migrations/` in line with `schema.sql` for the
-- server-enforced admin gate (issue #47) and the INSERT-path half of the
-- profiles is_admin self-escalation guard.
--
-- `schema.sql` defines four admin-related objects that no migration ever
-- created, so a database built from `migrations/` alone (`supabase start` /
-- `supabase db reset` / `supabase db push`) diverges from one built from
-- `schema.sql`:
--
--   1. the insert-aware body of `public.guard_profiles_is_admin()` — the
--      initial migration still has the UPDATE-only body that compares against
--      `old.is_admin` (null on INSERT);
--   2. the `profiles_guard_is_admin_insert` BEFORE INSERT trigger, so a client
--      that lost its auto-provisioned profile row could re-insert one with
--      `is_admin = true`;
--   3. the `public.is_admin()` helper; and
--   4. the `brands_admin_insert` / `brands_admin_update` / `brands_admin_delete`
--      RLS policies, without which enabled RLS denies every in-app admin brand
--      write.
--
-- Kept byte-for-byte in sync with `schema.sql` (the guard_profiles_is_admin
-- block and the "Server-enforced admin gate (issue #47)" block). Parity only —
-- admin semantics are unchanged.
--
-- All statements are idempotent (`create or replace function` / `drop trigger
-- if exists` + `create trigger` / guarded `create policy`) so re-applying — or
-- applying on a DB already built from `schema.sql` — is a no-op.

-- 1. Insert-aware is_admin guard. Freezes `is_admin` for ordinary client roles
--    (`anon` / `authenticated`) on both UPDATE and INSERT, so it can only be set
--    by a trusted backend (the `service_role` key or a superuser/admin
--    migration). On INSERT the frozen baseline is the column default (`false`);
--    on UPDATE it is the prior value — `coalesce(old.is_admin, false)` covers
--    both since `old` is null on INSERT.
create or replace function public.guard_profiles_is_admin()
returns trigger
language plpgsql
security definer set search_path = ''
as $$
declare
  _claims jsonb;
  _baseline boolean := coalesce(old.is_admin, false);
begin
  -- Tolerate a malformed/non-JSON request.jwt.claims setting: a bad cast here
  -- would otherwise abort an ordinary profile write under security definer.
  begin
    _claims := current_setting('request.jwt.claims', true)::jsonb;
  exception when others then
    _claims := null;
  end;

  if new.is_admin is distinct from _baseline
     and _claims is not null
     and coalesce(_claims ->> 'role', '') <> 'service_role'
  then
    new.is_admin = _baseline;
  end if;
  return new;
end;
$$;

-- 2. Same guard on INSERT: a client that lost its auto-provisioned row cannot
--    re-insert one with `is_admin = true` (baseline is `false` on this path).
--    `create trigger` has no `if not exists`, so drop-then-create.
drop trigger if exists profiles_guard_is_admin_insert on public.profiles;

create trigger profiles_guard_is_admin_insert
  before insert on public.profiles
  for each row execute function public.guard_profiles_is_admin();

-- 3. Server-enforced admin gate (issue #47). Returns true when the calling
--    auth.uid() owns a profiles row with is_admin = true. SECURITY DEFINER so
--    the lookup itself isn't blocked by the profiles owner-RLS, and search_path
--    is pinned to '' per Supabase hardening guidance (every reference is
--    schema-qualified). STABLE: the result is fixed within a statement,
--    letting the planner cache it across rows.
create or replace function public.is_admin()
returns boolean
language sql
stable
security definer set search_path = ''
as $$
  select exists (
    select 1 from public.profiles
    where id = auth.uid() and is_admin = true
  );
$$;

-- 4. Admin-only brand mutations. Catalog reads stay public (brands_public_read);
--    writes are gated to admins. The service_role sync scripts bypass RLS
--    entirely and are unaffected. `create policy` has no `if not exists`, so
--    guard each.
do $$
begin
  if not exists (
    select 1 from pg_policies
    where schemaname = 'public' and tablename = 'brands'
      and policyname = 'brands_admin_insert'
  ) then
    execute 'create policy "brands_admin_insert" on brands
      for insert with check (public.is_admin())';
  end if;

  if not exists (
    select 1 from pg_policies
    where schemaname = 'public' and tablename = 'brands'
      and policyname = 'brands_admin_update'
  ) then
    execute 'create policy "brands_admin_update" on brands
      for update using (public.is_admin()) with check (public.is_admin())';
  end if;

  if not exists (
    select 1 from pg_policies
    where schemaname = 'public' and tablename = 'brands'
      and policyname = 'brands_admin_delete'
  ) then
    execute 'create policy "brands_admin_delete" on brands
      for delete using (public.is_admin())';
  end if;
end
$$;
```

- [ ] **Step 10: Apply the new migration and confirm GREEN**

1. `docker exec pg449-verify-mig psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f /repo/migrations/20261208000000_add_admin_gate_and_profiles_insert_guard.sql`
   Expected: exit 0; `CREATE FUNCTION / NOTICE: trigger "profiles_guard_is_admin_insert" … does not exist, skipping / DROP TRIGGER / CREATE TRIGGER / CREATE FUNCTION / DO`.
2. `docker exec pg449-verify-mig psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f /checks/verify_admin_objects.sql`
   Expected: exit 0, `NOTICE:  ADMIN_OBJECTS_PARITY_OK`.
3. `docker exec pg449-verify-mig psql -U supabase_admin -d postgres -q -v ON_ERROR_STOP=1 -f /checks/behaviour_admin_objects.sql`
   Expected: exit 0, ends with `NOTICE:  ADMIN_BEHAVIOUR_OK` (the `set_config` result tables printed before it are normal).

- [ ] **Step 11: Idempotency — re-apply on the migrations DB, re-verify**

1. Re-run Step 10.1's command → exit 0, `CREATE FUNCTION / DROP TRIGGER / CREATE TRIGGER / CREATE FUNCTION / DO`, no `ERROR`.
2. Re-run Step 10.2's command → `ADMIN_OBJECTS_PARITY_OK`.
3. Re-run Step 10.3's command → `ADMIN_BEHAVIOUR_OK`.

- [ ] **Step 12: Add the `schema.sql` cross-references (comment-only)**

In `/home/maortz/code/allergy-detector/supabase/schema.sql` (Edit tool), insert these two lines:

```sql
--
-- Migration: supabase/migrations/20261208000000_add_admin_gate_and_profiles_insert_guard.sql (issue #449).
```

(a) directly after the line `-- INSERT.` (line 363, the last line of the comment block above `create or replace function public.guard_profiles_is_admin()`), and
(b) directly after the line `-- within a statement, letting the planner cache it across rows.` (line 416, the last line of the comment block above `create or replace function public.is_admin()`).

No DDL in `schema.sql` changes. Then: `git -C /home/maortz/code/allergy-detector diff --stat` → only `supabase/schema.sql | 4 ++++`.

- [ ] **Step 13: Build the schema.sql DB, then apply the new migration on it (must be a no-op)**

1. `docker exec pg449-verify-schema psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f /repo/schema.sql` → exit 0, ends with `CREATE FUNCTION / DO` (the edited schema.sql still applies cleanly).
2. `docker exec pg449-verify-schema psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f /checks/verify_admin_objects.sql` → `ADMIN_OBJECTS_PARITY_OK` (baseline: the assertions accept schema.sql itself).
3. `docker exec pg449-verify-schema psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f /repo/migrations/20261208000000_add_admin_gate_and_profiles_insert_guard.sql` → exit 0, `CREATE FUNCTION / DROP TRIGGER / CREATE TRIGGER / CREATE FUNCTION / DO`, no `ERROR`.
4. Re-run 13.2 → `ADMIN_OBJECTS_PARITY_OK` (still exactly 4 brands policies — no duplicates).
5. `docker exec pg449-verify-schema psql -U supabase_admin -d postgres -q -v ON_ERROR_STOP=1 -f /checks/behaviour_admin_objects.sql` → `ADMIN_BEHAVIOUR_OK`.

- [ ] **Step 14: Dump the four objects from both DBs**

1. `docker exec pg449-verify-mig psql -U postgres -d postgres -At -v ON_ERROR_STOP=1 -f /checks/dump_admin_objects.sql > /tmp/claude-1000/s/190238241564/scratchpad/issue449/out/admin_mig.txt`
2. `docker exec pg449-verify-schema psql -U postgres -d postgres -At -v ON_ERROR_STOP=1 -f /checks/dump_admin_objects.sql > /tmp/claude-1000/s/190238241564/scratchpad/issue449/out/admin_schema.txt`

- [ ] **Step 15: Exact parity diff of the four objects**

1. `diff -u /tmp/claude-1000/s/190238241564/scratchpad/issue449/out/admin_schema.txt /tmp/claude-1000/s/190238241564/scratchpad/issue449/out/admin_mig.txt`
   Expected: **no output, exit 0** (identical `pg_get_functiondef` for both functions, identical cmd/permissive/roles/qual/with_check for all 4 `brands` policies, identical `pg_get_triggerdef` for all 3 `profiles` triggers).
2. `grep -c -E "^(FUNCTION|POLICY|TRIGGER)" /tmp/claude-1000/s/190238241564/scratchpad/issue449/out/admin_mig.txt`
   Expected: `9` (2 functions + 4 policies + 3 triggers: `profiles_guard_is_admin`, `profiles_guard_is_admin_insert`, `profiles_set_updated_at`).

- [ ] **Step 16: Broad drift check — full `public` schema diff (issue AC 4)**

1. `docker exec pg449-verify-mig pg_dump -U postgres -d postgres --schema-only --no-owner -n public > /tmp/claude-1000/s/190238241564/scratchpad/issue449/out/full_mig.sql`
2. `docker exec pg449-verify-schema pg_dump -U postgres -d postgres --schema-only --no-owner -n public > /tmp/claude-1000/s/190238241564/scratchpad/issue449/out/full_schema.sql`
3. `diff -u -I restrict /tmp/claude-1000/s/190238241564/scratchpad/issue449/out/full_schema.sql /tmp/claude-1000/s/190238241564/scratchpad/issue449/out/full_mig.sql`
   Expected (exit 1): exactly one hunk, in `CREATE TABLE public.products`: the migrations DB has `category` and `verified` at the end of the column list (after `created_at`) because #331/#350 added them with `alter table … add column`, whereas `schema.sql` declares them mid-table. Everything else — tables, columns/types/defaults, indexes, constraints, functions, triggers, policies, grants — is identical.
   This column-order difference is **not** fixed here: it has no functional effect (all app/PostgREST access is by column name) and fixing it would require rebuilding `products` (and its dependants) — not trivial. It goes in the PR body under "Remaining drift (not fixed)".
   If the diff shows **anything else**, stop: if it is a trivial missing object (e.g. a missing grant/index), add it to the new migration idempotently, re-run Steps 10-16 and mention it in the PR; otherwise list it in the PR body and do not fix it.

- [ ] **Step 17: Tear down both throwaway containers (always, even after a failure)**

1. `docker stop pg449-verify-mig pg449-verify-schema` → prints both names (`--rm` removes them).
2. `docker ps -a --format "{{.Names}}" --filter name=pg449` → no output.
3. `docker ps --format "{{.Names}}" --filter name=supabase_db_allergy-detector` → still prints `supabase_db_allergy-detector` (shared stack untouched).

- [ ] **Step 18: Static check of the working tree**

`git -C /home/maortz/code/allergy-detector status --short`
Expected exactly: ` M supabase/schema.sql`, `?? .claude/jobs/`, `?? docs/superpowers/plans/2026-12-08-issue-449-admin-objects-migration.md`, `?? supabase/migrations/20261208000000_add_admin_gate_and_profiles_insert_guard.sql`. Nothing else (no `seed.sql`, no `config.toml`, no Dart).

(Commit happens in A8.)

---

### Flutter checks — skipped

No Dart, pubspec or asset file changes (`app/` untouched; `is_admin` consumers in `app/lib/services/profile_service.dart` and `app/lib/screens/admin_brands_screen.dart` are unchanged and keep the same contract). CI has no workflow touching `supabase/`. Therefore `flutter analyze` / `flutter test` are **skipped**; state this in the PR body. If Step 18 ever shows a file under `app/`, stop and run `env -C /home/maortz/code/allergy-detector/app flutter analyze lib test` and `env -C /home/maortz/code/allergy-detector/app flutter test` (one call each) before continuing — but that should not happen.

---

### A6: Spec index update — N/A

DB-only migration; no screen's UI, copy or behaviour changes in this repo's Dart code. `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` tracks screen implementation vs. spec/art; no row is affected. Do not edit it.

---

### A7: Drift check

1. `git -C /home/maortz/code/allergy-detector fetch origin`
2. `git -C /home/maortz/code/allergy-detector log origin/master..HEAD --oneline`

Before the A8 commit this prints nothing; after it, exactly the one A8 commit. Any other (foreign) commit → stop and return `STOPPED foreign commits on branch`. If `origin/master` has moved and its new commits touch `supabase/migrations/` (check with `git -C /home/maortz/code/allergy-detector log HEAD..origin/master --oneline -- supabase/migrations`) — e.g. another migration timestamped ≥ `20261208000000` or one that also creates these objects — stop and report rather than rebasing blindly. Otherwise master moving is fine.

---

### A8: Commit, push, PR

1. `git -C /home/maortz/code/allergy-detector add supabase/migrations/20261208000000_add_admin_gate_and_profiles_insert_guard.sql supabase/schema.sql docs/superpowers/plans/2026-12-08-issue-449-admin-objects-migration.md`
2. `git -C /home/maortz/code/allergy-detector status --short` → exactly those 3 paths staged (`A`, `M`, `A`); `.claude/jobs/` still untracked.
3. Commit (single command, message via multiple `-m`):
   `git -C /home/maortz/code/allergy-detector commit -m "fix(db): add migration for is_admin(), brands_admin_* policies and profiles insert guard (#449)" -m "schema.sql declared public.is_admin(), the brands_admin_insert/update/delete RLS policies, the profiles_guard_is_admin_insert trigger and the insert-aware guard_profiles_is_admin() body, but no migration created them, so a DB built from supabase/migrations alone denied in-app admin brand writes and let a client re-insert its profile with is_admin = true. Add an idempotent migration (20261208000000_add_admin_gate_and_profiles_insert_guard.sql) mirroring schema.sql and cross-reference it from schema.sql. Parity only; admin semantics unchanged." -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`
4. Re-run A7 (both steps) → exactly this one commit.
5. `git -C /home/maortz/code/allergy-detector push -u origin agent/issue-449-admin-objects-migration` (never `--force`).
6. Write the PR body with the Write tool to `/tmp/claude-1000/s/190238241564/scratchpad/issue449/pr-body.md` (adjust only if an actual result differed from the expected one — then report the actual result):

```markdown
Closes #449

## Summary
- Adds `supabase/migrations/20261208000000_add_admin_gate_and_profiles_insert_guard.sql`, bringing a migrations-only DB to parity with `supabase/schema.sql` for:
  - the insert-aware body of `public.guard_profiles_is_admin()` (baseline `coalesce(old.is_admin, false)`),
  - trigger `profiles_guard_is_admin_insert` (BEFORE INSERT on `profiles`),
  - `public.is_admin()` (sql, stable, security definer, `search_path = ''`),
  - RLS policies `brands_admin_insert` / `brands_admin_update` / `brands_admin_delete`.
- Fully idempotent (`create or replace function`, `drop trigger if exists` + `create trigger`, guarded `create policy`), matching the #331/#350/#421 drift-fix migrations. Safe on DBs built from `schema.sql` and from migrations only.
- `schema.sql`: comment-only cross-references to the new migration. Parity only — admin semantics unchanged. No Dart changes; `seed.sql` untouched (that's #448 / PR #450).

## Verification
Two isolated throwaway containers (`public.ecr.aws/supabase/postgres:17.11.0.004`, no published ports; the shared local Supabase stack was not touched). Migrations applied in order as `postgres`, as the Supabase CLI does.
- **Catalog assertions** (function language/volatility/security definer/search_path/body, both guard triggers' `pg_get_triggerdef`, each policy's cmd/permissive/roles/qual/with_check, exactly 4 policies on `brands`):
  - migrations DB before the new migration: `FAIL function public.is_admin() missing` (reproduces the bug)
  - after: `ADMIN_OBJECTS_PARITY_OK`; re-applied a second time: no errors, still OK (idempotent)
  - schema.sql DB, then the new migration applied on top: no errors, still OK, no duplicate policies
- **Behaviour** (one rolled-back transaction, impersonating `anon` / `authenticated` via JWT claims): inserting into `auth.users` provisions a `profiles` row; anon and a non-admin cannot insert brands (RLS error) and their update/delete affect 0 rows; a non-admin's self-`UPDATE … is_admin = true` and a lost-row re-`INSERT … is_admin = true` are both frozen to `false`; a backend-granted admin gets `is_admin() = true` and full brand insert/update/delete. `ADMIN_BEHAVIOUR_OK` on both the migrations DB and the schema.sql DB.
- **Exact parity**: `pg_get_functiondef` (both functions), `pg_policies` (all `brands` policies) and `pg_get_triggerdef` (all `profiles` triggers) dumped from both DBs — `diff` is empty.
- **Broad drift check**: `pg_dump --schema-only -n public` of both DBs — only difference is the one below.
- Flutter `analyze`/`test` skipped: no Dart changes.

A full `supabase db reset` was not run, to avoid resetting the shared local stack. (Test-only shim: `auth.users.is_anonymous` was added in the bare Postgres image, and the behaviour check sets both `request.jwt.claim.sub` and `request.jwt.claims` because the bare image's `auth.uid()` is the older variant; a real stack's GoTrue provides both.)

## Remaining drift (not fixed)
- `products` column **order**: migrations append `category` and `verified` after `created_at` (#331/#350 used `alter table … add column`), while `schema.sql` declares them mid-table. No functional effect (all access is by column name); fixing it would require rebuilding `products`, which isn't trivial. Left as-is.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
```

7. `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-449-admin-objects-migration --title "fix(db): add migration for is_admin(), brands_admin_* policies, profiles insert guard (#449)" --body-file /tmp/claude-1000/s/190238241564/scratchpad/issue449/pr-body.md` → record the PR URL. **Do not merge.**

---

### A9: Link, release claim, return to master

1. `gh issue comment 449 --repo Maortz/allergy-detector --body "Opened <PR URL> — adds an idempotent migration (20261208000000_add_admin_gate_and_profiles_insert_guard.sql) creating is_admin(), the brands_admin_insert/update/delete policies, the profiles_guard_is_admin_insert trigger and the insert-aware guard_profiles_is_admin() body. Verified RED -> GREEN -> idempotent in isolated Postgres containers, no-op on a schema.sql-built DB, exact pg_get_functiondef/pg_policies/trigger parity, plus behavioural RLS/trigger checks. Only remaining schema.sql vs migrations difference is products column order (cosmetic, listed in the PR)."` (substitute the real URL).
2. `gh issue edit 449 --repo Maortz/allergy-detector --remove-label agent-in-progress`
3. `git -C /home/maortz/code/allergy-detector checkout master`
