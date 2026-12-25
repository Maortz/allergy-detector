-- Issue #505 (maintainer decision on PR #622, option A) - one brand per name.
--
-- Any signed-in client may now insert an unverified brand
-- (20261223210000_add_brands_contributor_insert.sql), so brands.name_he, which
-- had no uniqueness, could fill with copies of a catalog name. The app copes
-- (the dropdown de-duplicates, the lookups pick one row), but a constraint
-- makes "one brand per name" true under concurrent inserts too.
--
-- Normalisation: btrim + lower only. 'Osem', 'osem' and ' Osem ' are one
-- name; no other folding (no collapsed inner spaces, no quote variants).
--
-- Existing data: the migration does NOT merge or delete anything. If two
-- brands already share a normalised name it stops with an error that lists
-- every duplicate group (name, how many rows, their ids, oldest first), and
-- creates no index. Merge them by hand (repoint products.brand_id to the row
-- you keep, delete the rest), then apply the migration again.
--
-- Writers: addBrand / addProduct reuse the existing row when the insert hits
-- 23505; the admin brands form shows a Hebrew "already exists" error; the Open
-- Food Facts importer (scripts/import-openfoodfacts.dart, getOrCreateBrand)
-- looks names up the same way (btrim + lower).
--
-- Idempotent: re-applying, or applying it on a DB built from schema.sql (which
-- already has the index), succeeds.
do $$
declare
  dup_groups text;
begin
  select string_agg(
           format('  %L: %s rows (ids %s)', g.name_key, g.n, g.ids),
           chr(10) order by g.name_key
         )
    into dup_groups
    from (
      select lower(btrim(name_he)) as name_key,
             count(*) as n,
             string_agg(id::text, ', ' order by created_at, id) as ids
        from public.brands
       group by lower(btrim(name_he))
      having count(*) > 1
    ) g;

  if dup_groups is not null then
    raise exception
      'brands has duplicate names (compared with lower(btrim(name_he))); cannot create brands_name_he_unique_idx'
      using detail = 'Duplicate groups (name: rows, ids oldest first):' || chr(10) || dup_groups,
            hint = 'Merge each group by hand: repoint products.brand_id to the row you keep, delete the others, then apply this migration again.';
  end if;
end
$$;

create unique index if not exists brands_name_he_unique_idx
  on public.brands (lower(btrim(name_he)));
