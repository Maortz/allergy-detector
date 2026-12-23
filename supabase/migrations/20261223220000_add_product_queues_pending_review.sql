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
--     client parameter, so a client cannot file a review as someone else;
--   * a call without a user session (bare anon key, or a service_role key
--     with no `sub`) is rejected with SQLSTATE 42501 before anything is
--     written, so a review row can never be stored with a null contributor
--     and drop out of the contributor's My Reviews (PR #623 review, #175).
--     The app pre-flights AuthService.ensureSession() before the call;
--   * SECURITY DEFINER (unchanged) means the insert does not depend on the
--     pending_reviews insert policy. `search_path` is pinned to '' and every
--     relation is schema-qualified (`public.` / `auth.`), like the other
--     SECURITY DEFINER functions in schema.sql, so no temp-schema relation
--     can shadow the tables this function writes. The built-ins it uses
--     (unnest, jsonb_agg, jsonb_build_object, coalesce, `||`, `::jsonb`) live
--     in pg_catalog, which is always searched.
--
-- allergen_reports uses the pending_reviews shape (schema.sql, issue #54):
-- `{ "allergen_id": uuid, "status": 'contains' | 'may_contain' }`, contains
-- picks first. `status` takes the column default, 'pending'.
--
-- Same signature and return type, so `create or replace` keeps the existing
-- EXECUTE grants and the client call (ProductService.addProduct) is
-- unchanged. Idempotent: re-applying replaces the function with itself.
-- Kept byte-for-byte in sync with the definition in `schema.sql`.
create or replace function public.add_product_with_allergens(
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
security definer set search_path = ''
as $$
declare
  new_product_id uuid;
  caller_id uuid := auth.uid();
begin
  -- The review row is attributed to the caller (#506): without a session
  -- there is no one to attribute it to, so refuse before writing anything.
  if caller_id is null then
    raise exception 'add_product_with_allergens requires a signed-in session'
      using errcode = '42501',
            hint = 'Sign in (anonymously) before adding a product.';
  end if;

  insert into public.products (name_he, barcode, brand_id, category, ingredients, is_kosher, image_url)
  values (p_name_he, p_barcode, p_brand_id, p_category, p_ingredients, p_is_kosher, p_image_url)
  returning products.id into new_product_id;

  insert into public.product_allergens (product_id, allergen_id, severity)
  select new_product_id, allergen_id, 'contains'
  from unnest(contain_ids) as allergen_id
  union all
  select new_product_id, allergen_id, 'may_contain'
  from unnest(may_contain_ids) as allergen_id;

  -- Queue the submission for community review (#506): one `pending` row,
  -- authored by the calling session, whose allergen_reports are the
  -- contributor's contains / may-contain picks.
  insert into public.pending_reviews (product_id, contributor_id, allergen_reports)
  values (
    new_product_id,
    caller_id,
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
  from public.products p
  left join public.brands b on b.id = p.brand_id
  where p.id = new_product_id;
end;
$$;

-- Re-state the grant from 20260628000000 (#331) so this file stands alone.
grant execute on function public.add_product_with_allergens(
  text, text, uuid, text, text, boolean, text, uuid[], uuid[]
) to anon, authenticated;
