-- Issue #503 — add the admin-trusted-brands columns to `brands`.
--
-- `admin-trusted-brands.md` §6.1 reads and writes `is_verified`, `last_updated`
-- and `notes`, and `BrandService` uses them, but `brands` never had them: the
-- admin brands screen failed to load (PostgREST 42703) and could not save.
-- `is_verified` is the admin trust flag. It is independent of `trust_score`
-- (the 0-1 score behind the product-details verified badge); they are not
-- synced.
--
-- Additive and idempotent (`add column if not exists`): existing rows get
-- is_verified = false and last_updated = the time this migration runs.
-- Re-applying it, or applying it on a DB built from schema.sql, is a no-op.
alter table brands add column if not exists is_verified boolean not null default false;
alter table brands add column if not exists last_updated timestamptz not null default now();
alter table brands add column if not exists notes text;
