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
