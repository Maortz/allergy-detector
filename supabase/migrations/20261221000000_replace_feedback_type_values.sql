-- Issue #509 — replace the `feedback_type` enum labels with the
-- report-issue.md §6.3 issue-type keys the app sends:
-- allergens_wrong, ingredients_wrong, image_mismatch, other.
--
-- Postgres cannot drop an enum label, so the type is rebuilt: create the new
-- type, convert feedback_reports.type to it with an explicit mapping, drop the
-- old type, and rename the new one into place.
--
-- Mapping (maintainer decision on #509, 2026-12-21):
--   allergen_missing   -> allergens_wrong
--   allergen_wrong     -> allergens_wrong
--   product_info_wrong -> ingredients_wrong
--   other              -> other
--   anything unmapped  -> other
--
-- Data-converting and one-way: allergen_missing and allergen_wrong rows both
-- become allergens_wrong.
--
-- One DO block, so the whole conversion is a single statement and commits or
-- rolls back as one unit (also when pasted into the SQL Editor). An unexpected
-- dependency on the old type makes `drop type` fail and rolls everything back.
-- Idempotent: a DB whose feedback_type already has image_mismatch (built from
-- the updated schema.sql, or already migrated) is left unchanged.
do $$
begin
  if exists (
    select 1
    from pg_type t
    join pg_namespace n on n.oid = t.typnamespace
    join pg_enum e on e.enumtypid = t.oid
    where n.nspname = 'public'
      and t.typname = 'feedback_type'
      and e.enumlabel = 'image_mismatch'
  ) then
    raise notice 'feedback_type already has the report-issue.md labels; nothing to do';
    return;
  end if;

  create type public.feedback_type_new as enum (
    'allergens_wrong', 'ingredients_wrong', 'image_mismatch', 'other'
  );

  -- The column default ('other'::feedback_type) depends on the old type.
  alter table public.feedback_reports alter column "type" drop default;

  alter table public.feedback_reports
    alter column "type" type public.feedback_type_new
    using (
      case "type"::text
        when 'allergen_missing' then 'allergens_wrong'
        when 'allergen_wrong' then 'allergens_wrong'
        when 'product_info_wrong' then 'ingredients_wrong'
        when 'other' then 'other'
        else 'other'
      end
    )::public.feedback_type_new;

  drop type public.feedback_type;

  alter type public.feedback_type_new rename to feedback_type;

  alter table public.feedback_reports alter column "type" set default 'other';
end;
$$;

-- PostgREST caches the schema; reload it so the renamed type is picked up.
notify pgrst, 'reload schema';
