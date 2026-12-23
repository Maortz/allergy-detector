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
