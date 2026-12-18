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
-- is_verified and notes are publicly readable (anon) via brands_public_read; do not store private data in notes.
alter table brands add column if not exists is_verified boolean not null default false;
alter table brands add column if not exists last_updated timestamptz not null default now();
alter table brands add column if not exists notes text;

-- The DB owns last_updated: inserts take the column default and every update
-- (admin screen, imports, SQL Editor) is stamped with the DB clock, not the
-- writing device's clock.
create or replace function public.set_brands_last_updated()
returns trigger
language plpgsql
security definer set search_path = ''
as $$
begin
  new.last_updated = now();
  return new;
end;
$$;

drop trigger if exists brands_set_last_updated on brands;
create trigger brands_set_last_updated
  before update on brands
  for each row execute function public.set_brands_last_updated();
