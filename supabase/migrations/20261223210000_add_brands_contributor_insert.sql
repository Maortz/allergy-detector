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
-- brand only unverified; an admin approves it later in the admin brands
-- screen. Permissive policies are OR'd: admins still insert any row through
-- brands_admin_insert, and the `anon` role (no session) still cannot insert.
-- There is no non-admin update policy, so a contributor cannot change the row
-- afterwards either.
--
-- "Unverified" covers every column a contributor does not own, not only
-- is_verified (PR #622 review): trust_score >= 0.7 draws the verified
-- check-mark on product cards and details, so a contributor row must keep the
-- column default 0.5; logo_url, notes and external_source_id are admin / sync
-- data and stay null; created_at must be the column default (now() is fixed
-- for the transaction, so a defaulted value equals it and a back-dated one
-- does not). A contributor writes only name_he (and name_en). Any other value
-- fails the check: 42501.
--
-- Idempotent: the policy is dropped and re-created, so re-applying this
-- migration, applying it on a DB built from schema.sql, or applying it over
-- the first version of this policy (is_verified only) all end with the
-- definition below.
drop policy if exists "brands_contributor_insert_unverified" on brands;
create policy "brands_contributor_insert_unverified" on brands
  for insert to authenticated
  with check (
    is_verified = false
    and trust_score = 0.5
    and logo_url is null
    and notes is null
    and external_source_id is null
    and created_at = now()
  );

-- The DB owns brands.last_updated (issue #503): stamp it on insert as well as
-- on update, so no client (contributor or other) can back-date a new row.
drop trigger if exists brands_set_last_updated on brands;
create trigger brands_set_last_updated
  before insert or update on brands
  for each row execute function public.set_brands_last_updated();
