-- Seed IDs use readable, hex-safe UUID prefixes (every literal must be valid
-- hex — issue #448): a… allergens, b… brands, c… products, d… community_insights,
-- e… pending_reviews.

-- Brands must come first (no foreign keys)
insert into brands (id, name_he, name_en, trust_score) values
  ('b0000000-0000-0000-0000-000000000001', 'סניקרס', 'Snickers', 0.8),
  ('b0000000-0000-0000-0000-000000000002', 'מאפיית א.א.', 'A.A. Bakery', 0.4),
  ('b0000000-0000-0000-0000-000000000003', 'אסם', 'Osem', 0.9);

-- Allergens (no foreign keys): the 14 Annex 2 groups, the same rows as
-- migration 20261225120000_add_annex2_allergens.sql (#644). on conflict:
-- after db reset the migration has already inserted them.
insert into allergens (id, name_he, name_en) values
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

-- Products (references brands)
-- Barcodes are valid EAN-13 product barcodes (#679 rule; were 72900001..3, issue #714).
insert into products (id, name_he, barcode, brand_id, category, is_kosher) values
  ('c0000000-0000-0000-0000-000000000001', 'חטיף בוטנים', '7290000000015', 'b0000000-0000-0000-0000-000000000001', 'חטיפים', true),
  ('c0000000-0000-0000-0000-000000000002', 'רוגלך שוקולד', '7290000000022', 'b0000000-0000-0000-0000-000000000002', 'מאפים', true),
  ('c0000000-0000-0000-0000-000000000003', 'קרקר גלוטן פרי', '7290000000039', 'b0000000-0000-0000-0000-000000000003', 'קרקרים', true);

-- Product allergens (references products and allergens)
insert into product_allergens (product_id, allergen_id, severity) values
  ('c0000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000001', 'contains'),
  ('c0000000-0000-0000-0000-000000000001', 'a0000000-0000-0000-0000-000000000002', 'may_contain'),
  ('c0000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-000000000003', 'contains'),
  ('c0000000-0000-0000-0000-000000000002', 'a0000000-0000-0000-0000-000000000004', 'may_contain'),
  ('c0000000-0000-0000-0000-000000000003', 'a0000000-0000-0000-0000-000000000005', 'contains');

-- Pending community reviews (references products and allergens) — issue #54.
insert into pending_reviews (id, product_id, contributor_note, allergen_reports) values
  (
    'e0000000-0000-0000-0000-000000000001',
    'c0000000-0000-0000-0000-000000000001',
    'צילמתי את גב האריזה, המידע מעודכן לסדרת הייצור החדשה.',
    '[{"allergen_id":"a0000000-0000-0000-0000-000000000001","status":"contains"},{"allergen_id":"a0000000-0000-0000-0000-000000000002","status":"may_contain"},{"allergen_id":"a0000000-0000-0000-0000-000000000004","status":"absent"}]'::jsonb
  ),
  (
    'e0000000-0000-0000-0000-000000000002',
    'c0000000-0000-0000-0000-000000000002',
    null,
    '[{"allergen_id":"a0000000-0000-0000-0000-000000000003","status":"contains"},{"allergen_id":"a0000000-0000-0000-0000-000000000005","status":"may_contain"}]'::jsonb
  );

-- Community hub insight cards (no foreign keys) — issue #614, copy from
-- community-hub.md §6.2. Fixed timestamps keep goldens and E2E deterministic.
insert into community_insights (id, type, title, body, published_at) values
  ('d0000000-0000-0000-0000-000000000001', 'weekly_tip', 'טיפ השבוע', 'איך לקרוא תוויות של יצרנים בינלאומיים בצורה בטוחה ומדויקת.', '2026-12-21T00:00:00Z'),
  ('d0000000-0000-0000-0000-000000000002', 'active_discussion', 'דיון פעיל', 'תחליפי חלב חדשים בשוק - האם הם בטוחים לאלרגיים לחלבון חלב?', '2026-12-21T00:00:00Z');
