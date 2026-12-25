-- Allergen catalog: the 14 groups that food labels in Israel must declare
-- (EU regulation 1169/2011, Annex 2, adopted by the Ministry of Health).
-- Issue #644; design notes 2026-12-24 §4.4, decision D11.
--
-- Until now the catalog came only from supabase/seed.sql (8 rows), so a
-- database built from migrations alone had no allergens. This migration
-- inserts all 14: the 8 existing groups with the ids seed.sql has always
-- used, and the 6 that were missing (crustaceans, molluscs, mustard, celery,
-- lupin, sulphites).
--
-- Idempotent and safe on a database that already holds some of them:
-- `on conflict do nothing` skips a row whose id or Hebrew name (unique)
-- already exists, so existing ids and names never change and nothing is
-- duplicated. supabase/seed.sql lists the same rows with the same clause, so
-- `supabase db reset` (migrations, then seed.sql) still works.
--
-- Adding an allergen after products were checked means checking every one
-- of them again: see docs/admin/moderation-guide.md, "Allergen Catalog".

insert into public.allergens (id, name_he, name_en) values
  ('a0000000-0000-0000-0000-000000000001', 'בוטנים', 'Peanuts'),
  ('a0000000-0000-0000-0000-000000000002', 'אגוזים', 'Tree Nuts'),
  ('a0000000-0000-0000-0000-000000000003', 'ביצים', 'Eggs'),
  ('a0000000-0000-0000-0000-000000000004', 'חלב', 'Dairy'),
  ('a0000000-0000-0000-0000-000000000005', 'גלוטן', 'Gluten'),
  ('a0000000-0000-0000-0000-000000000006', 'סויה', 'Soy'),
  ('a0000000-0000-0000-0000-000000000007', 'שומשום', 'Sesame'),
  ('a0000000-0000-0000-0000-000000000008', 'דגים', 'Fish'),
  ('a0000000-0000-0000-0000-000000000009', 'סרטנאים', 'Crustaceans'),
  ('a0000000-0000-0000-0000-000000000010', 'רכיכות', 'Molluscs'),
  ('a0000000-0000-0000-0000-000000000011', 'חרדל', 'Mustard'),
  ('a0000000-0000-0000-0000-000000000012', 'סלרי', 'Celery'),
  ('a0000000-0000-0000-0000-000000000013', 'תורמוס', 'Lupin'),
  ('a0000000-0000-0000-0000-000000000014', 'סולפיטים', 'Sulphites')
on conflict do nothing;
