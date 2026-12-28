-- Issue #703: a retry after a lost answer returns the saved product.
--
-- The add-product wizard makes one random request id per wizard and sends it
-- with every save attempt as p_request_id. add_product_with_allergens claims
-- the id in product_submissions, in the same transaction as the product, so:
--   * a retry after the first attempt committed (its answer lost, or the user
--     stopped waiting) returns that product instead of saving a second one,
--     with or without a barcode, and the app shows the success screen;
--   * a retry that reaches the server while the first attempt still runs
--     waits on the claim's primary key, then returns the first product;
--   * an attempt that failed (BC001, BC002, 23505 someone else's barcode)
--     rolled its claim back, so the next attempt saves normally.
-- A request id claimed by another account is refused with 22023. Without a
-- request id (older apps) nothing changes. product_submissions has RLS and
-- no client privileges: only this SECURITY DEFINER function reads it. Rows go
-- with the account (on delete cascade) and with the product.
--
-- Errors: 42501 no session, BC001 / BC002 barcode, 23505 duplicate barcode,
-- 22023 request id of another account.
--
-- Idempotent: create table if not exists, drop function if exists, create or
-- replace, revoke before grant. Kept in sync with supabase/schema.sql.

create table if not exists public.product_submissions (
  request_id uuid primary key,
  contributor_id uuid not null references auth.users(id) on delete cascade,
  product_id uuid references public.products(id) on delete cascade,
  created_at timestamptz not null default now()
);

-- Both foreign keys cascade (an account delete, #654; a product delete) and
-- the table only grows, so each gets an index: without one every cascade
-- scans the whole table (PR #741 review).
create index if not exists idx_product_submissions_contributor
  on public.product_submissions (contributor_id);
create index if not exists idx_product_submissions_product
  on public.product_submissions (product_id);

alter table public.product_submissions enable row level security;
revoke all on table public.product_submissions from anon, authenticated;

-- A new parameter is a new signature: drop the 13-argument function so no
-- overload is left behind.
drop function if exists public.add_product_with_allergens(
  text, text, uuid, text, text, boolean, text, uuid[], uuid[], text, text, text, text
);

create or replace function public.add_product_with_allergens(
  p_name_he text,
  p_barcode text default null,
  p_brand_id uuid default null,
  p_category text default null,
  p_ingredients text default null,
  p_is_kosher boolean default false,
  p_image_url text default null,
  contain_ids uuid[] default '{}',
  may_contain_ids uuid[] default '{}',
  p_label_photo_path text default null,
  p_country_of_manufacture text default null,
  p_manufacturer_name text default null,
  p_importer_name text default null,
  p_request_id uuid default null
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
  new_revision_id uuid;
  caller_id uuid := auth.uid();
  v_barcode text := nullif(btrim(p_barcode), '');
begin
  -- The review row is attributed to the caller (#506): without a session
  -- there is no one to attribute it to, so refuse before writing anything.
  if caller_id is null then
    raise exception 'add_product_with_allergens requires a signed-in session'
      using errcode = '42501',
            hint = 'Sign in (anonymously) before adding a product.';
  end if;

  -- A retry after a lost answer (#703): the first attempt with this request
  -- id claims it here and links its product below, in this transaction. A
  -- later attempt finds the claim and returns that product instead of saving
  -- it again; a concurrent one waits on the primary key until the first
  -- commits or rolls back.
  if p_request_id is not null then
    insert into public.product_submissions (request_id, contributor_id)
    values (p_request_id, caller_id)
    on conflict on constraint product_submissions_pkey do nothing;
    if not found then
      select s.product_id into new_product_id
      from public.product_submissions s
      where s.request_id = p_request_id and s.contributor_id = caller_id;
      if new_product_id is null then
        raise exception 'the request id belongs to another save'
          using errcode = '22023';
      end if;
    end if;
  end if;

  if new_product_id is null then
    -- Only a real product barcode is stored, in its canonical form (#679): a
    -- UPC-A and the same number with a leading zero are one product. A blank
    -- barcode is no barcode. A shop's in-store code names no product: another
    -- shop can use the same number for a different one.
    if v_barcode is not null then
      v_barcode := public.canonical_barcode(v_barcode);
      if v_barcode is null then
        raise exception 'the barcode is not a valid product barcode'
          using errcode = 'BC001',
                hint = '8, 12, 13 or 14 digits with a correct GS1 check digit.';
      end if;
      if public.is_in_store_barcode(v_barcode) then
        raise exception 'the barcode is an in-store code'
          using errcode = 'BC002',
                hint = 'Shops print these on weighed goods; another shop can use the same number.';
      end if;
    end if;

    insert into public.products (
      name_he, barcode, brand_id, category, ingredients, is_kosher, image_url,
      label_photo_path, country_of_manufacture, manufacturer_name, importer_name
    )
    values (
      p_name_he, v_barcode, p_brand_id, p_category, p_ingredients, p_is_kosher, p_image_url,
      p_label_photo_path, p_country_of_manufacture, p_manufacturer_name, p_importer_name
    )
    returning products.id into new_product_id;

    insert into public.product_allergens (product_id, allergen_id, severity)
    select new_product_id, allergen_id, 'contains'
    from unnest(contain_ids) as allergen_id
    union all
    select new_product_id, allergen_id, 'may_contain'
    from unnest(may_contain_ids) as allergen_id;

    -- The pending 'create' revision (#646): every submitted field, and every
    -- catalog allergen as contains, may_contain or absent. The submitter's
    -- confirmation is recorded with it, so a trusted submitter counts as the
    -- first of the two trusted confirmations.
    insert into public.product_revisions (product_id, kind, changes, proposer_id)
    values (
      new_product_id,
      'create',
      jsonb_strip_nulls(jsonb_build_object(
        'name_he', p_name_he,
        'barcode', v_barcode,
        'brand_id', p_brand_id,
        'category', p_category,
        'ingredients', p_ingredients,
        'is_kosher', p_is_kosher,
        'image_url', p_image_url,
        'label_photo_path', p_label_photo_path,
        'country_of_manufacture', p_country_of_manufacture,
        'manufacturer_name', p_manufacturer_name,
        'importer_name', p_importer_name
      )) || jsonb_build_object('allergens', public.product_allergen_map(new_product_id)),
      caller_id
    )
    returning product_revisions.id into new_revision_id;

    insert into public.revision_votes (revision_id, voter_id, vote)
    values (new_revision_id, caller_id, 'confirm');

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

    -- Link the claim to the product (#703), so a retry returns it.
    if p_request_id is not null then
      update public.product_submissions s
      set product_id = new_product_id
      where s.request_id = p_request_id;
    end if;
  end if;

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

grant execute on function public.add_product_with_allergens(
  text, text, uuid, text, text, boolean, text, uuid[], uuid[], text, text, text, text, uuid
) to anon, authenticated;

notify pgrst, 'reload schema';
