-- Issue #506: a product added through the add-product wizard enters the
-- community review queue.
--
-- Maintainer decision on #506 (2026-12-21): a submission also inserts a
-- `pending_reviews` row with product_id, contributor_id = auth.uid() and
-- allergen_reports from the contains / may-contain picks. Before this, the
-- RPC inserted only `products` + `product_allergens`, so a contributed product
-- never reached the review queue (CommunityReviewController.fetchPending) or
-- the contributor's My Reviews (MyReviewsService), and the success screen's
-- "ממתין לאישור" badge had nothing behind it.
--
-- The row is written inside add_product_with_allergens, not by the client:
--   * one function body is one transaction, so the product, its allergen rows
--     and its review row commit together or not at all (a duplicate barcode
--     still fails the whole call, with no review row);
--   * contributor_id comes from the caller's JWT (auth.uid()), never from a
--     client parameter, so a client cannot file a review as someone else.
--     Every install signs in anonymously, so it is the app user's own uid;
--     a call without a session stores null (the column is nullable);
--   * SECURITY DEFINER (unchanged) means the insert does not depend on the
--     pending_reviews insert policy.
--
-- allergen_reports uses the pending_reviews shape (schema.sql, issue #54):
-- `{ "allergen_id": uuid, "status": 'contains' | 'may_contain' }`, contains
-- picks first. `status` takes the column default, 'pending'.
--
-- Same signature and return type, so `create or replace` keeps the existing
-- EXECUTE grants and the client call (ProductService.addProduct) is
-- unchanged. Idempotent: re-applying replaces the function with itself.
-- Kept byte-for-byte in sync with the definition in `schema.sql`.
create or replace function add_product_with_allergens(
  p_name_he text,
  p_barcode text default null,
  p_brand_id uuid default null,
  p_category text default null,
  p_ingredients text default null,
  p_is_kosher boolean default false,
  p_image_url text default null,
  contain_ids uuid[] default '{}',
  may_contain_ids uuid[] default '{}'
)
returns table (
  id uuid,
  name_he text,
  barcode text,
  brand_id uuid,
  category text,
  ingredients text,
  is_kosher boolean,
  image_url text,
  is_archived boolean,
  brand_name_he text,
  brand_trust_score float
)
language plpgsql
security definer set search_path = public
as $$
declare
  new_product_id uuid;
begin
  insert into products (name_he, barcode, brand_id, category, ingredients, is_kosher, image_url)
  values (p_name_he, p_barcode, p_brand_id, p_category, p_ingredients, p_is_kosher, p_image_url)
  returning products.id into new_product_id;

  insert into product_allergens (product_id, allergen_id, severity)
  select new_product_id, allergen_id, 'contains'
  from unnest(contain_ids) as allergen_id
  union all
  select new_product_id, allergen_id, 'may_contain'
  from unnest(may_contain_ids) as allergen_id;

  -- Queue the submission for community review (#506): one `pending` row,
  -- authored by the calling session (auth.uid(); null without one), whose
  -- allergen_reports are the contributor's contains / may-contain picks.
  insert into pending_reviews (product_id, contributor_id, allergen_reports)
  values (
    new_product_id,
    auth.uid(),
    coalesce((
      select jsonb_agg(jsonb_build_object('allergen_id', allergen_id, 'status', 'contains'))
      from unnest(contain_ids) as allergen_id
    ), '[]'::jsonb)
    || coalesce((
      select jsonb_agg(jsonb_build_object('allergen_id', allergen_id, 'status', 'may_contain'))
      from unnest(may_contain_ids) as allergen_id
    ), '[]'::jsonb)
  );

  return query
  select
    p.id, p.name_he, p.barcode, p.brand_id, p.category, p.ingredients,
    p.is_kosher, p.image_url, p.is_archived,
    b.name_he as brand_name_he, b.trust_score as brand_trust_score
  from products p
  left join brands b on b.id = p.brand_id
  where p.id = new_product_id;
end;
$$;

-- Re-state the grant from 20260628000000 (#331) so this file stands alone.
grant execute on function add_product_with_allergens(
  text, text, uuid, text, text, boolean, text, uuid[], uuid[]
) to anon, authenticated;
