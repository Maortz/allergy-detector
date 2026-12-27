-- Issue #679: only real product barcodes are stored.
--
-- The barcode connects the package in the user's hand to a verdict, so a
-- wrong one shows another product's verdict. Two internal helpers decide
-- what a product barcode is, and the add and correction functions (#646)
-- refuse anything else:
--   canonical_barcode(text)    the barcode's canonical form when it has 8,
--     12, 13 or 14 digits with a correct GS1 check digit, else null. A
--     12-digit UPC-A gains a leading zero and a 14-digit code that starts
--     with 0 loses it, so a UPC-A and the same number with a leading zero
--     are stored (and looked up) as one 13-digit code. The app's
--     Gtin.canonical (app/lib/utils/gtin.dart) is the same rule.
--   is_in_store_barcode(text)  a canonical 13-digit code with a GS1
--     restricted-circulation prefix: 2 (a shop's own codes, printed on
--     weighed goods) or 02 / 04 (the UPC-A forms). Another shop can use the
--     same number for a different product.
--
-- add_product_with_allergens stores the canonical barcode (a blank one is
-- null) and refuses an invalid barcode with SQLSTATE BC001 and an in-store
-- code with BC002, before anything is written. propose_product_correction
-- refuses the same with the same codes, and compares and stores a new
-- barcode in its canonical form. The app shows both codes in Hebrew
-- (BarcodeProblem in app/lib/utils/gtin.dart).
--
-- Existing rows are not rewritten. Idempotent: every statement is a create
-- or replace, a revoke or a grant. Kept in sync with supabase/schema.sql.

-- 1. Internal helpers (no EXECUTE for clients) -----------------------------

create or replace function public.canonical_barcode(p_barcode text)
returns text
language plpgsql
immutable
set search_path = ''
as $$
declare
  v_code text := btrim(p_barcode);
  v_len integer;
  v_sum integer := 0;
  i integer;
begin
  if v_code is null or v_code !~ '^[0-9]+$' then
    return null;
  end if;
  v_len := length(v_code);
  if v_len not in (8, 12, 13, 14) then
    return null;
  end if;
  -- GS1 check digit: from the digit left of the check digit, weights 3, 1, 3, ...
  for i in 1 .. v_len - 1 loop
    v_sum := v_sum
      + substr(v_code, v_len - i, 1)::integer * case when i % 2 = 1 then 3 else 1 end;
  end loop;
  if (10 - v_sum % 10) % 10 <> substr(v_code, v_len, 1)::integer then
    return null;
  end if;
  if v_len = 12 then
    return '0' || v_code;
  end if;
  if v_len = 14 and left(v_code, 1) = '0' then
    return substr(v_code, 2);
  end if;
  return v_code;
end;
$$;

create or replace function public.is_in_store_barcode(p_canonical text)
returns boolean
language sql
immutable
set search_path = ''
as $$
  select coalesce(
    length(p_canonical) = 13
      and (left(p_canonical, 1) = '2' or left(p_canonical, 2) in ('02', '04')),
    false
  );
$$;

revoke execute on function public.canonical_barcode(text) from public, anon, authenticated;
revoke execute on function public.is_in_store_barcode(text) from public, anon, authenticated;

-- 2. add_product_with_allergens ---------------------------------------------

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
  p_importer_name text default null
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
  text, text, uuid, text, text, boolean, text, uuid[], uuid[], text, text, text, text
) to anon, authenticated;

-- 3. propose_product_correction ---------------------------------------------

create or replace function public.propose_product_correction(
  p_product_id uuid,
  p_changes jsonb,
  p_reasons text[] default '{}',
  p_note text default null
)
returns uuid
language plpgsql
security definer set search_path = ''
as $$
declare
  caller_id uuid := auth.uid();
  p public.products%rowtype;
  v_key text;
  v_value jsonb;
  v_changes jsonb;
  v_revision_id uuid;
  v_barcode text;
begin
  if caller_id is null then
    raise exception 'propose_product_correction requires a signed-in session'
      using errcode = '42501';
  end if;
  if p_changes is null or jsonb_typeof(p_changes) <> 'object' then
    raise exception 'changes must be a JSON object' using errcode = '22023';
  end if;

  -- One decision at a time per product (design 4.3, rule 6).
  select * into p from public.products
    where id = p_product_id and not is_archived
    for update;
  if not found then
    raise exception 'product % not found', p_product_id using errcode = 'P0002';
  end if;

  for v_key, v_value in select e.key, e.value from jsonb_each(p_changes) as e loop
    if v_key = 'allergens' then
      if jsonb_typeof(v_value) <> 'object'
         or exists (
           select 1 from jsonb_each(v_value) as a
           where a.value not in ('"contains"'::jsonb, '"may_contain"'::jsonb, '"absent"'::jsonb)
         )
         or (select count(*) from jsonb_object_keys(v_value))
            <> (select count(*) from public.allergens)
         or exists (
           select 1 from public.allergens al where not v_value ? al.id::text
         )
      then
        raise exception 'allergens must list every catalog allergen as contains, may_contain or absent'
          using errcode = '22023';
      end if;
    elsif v_key = 'is_kosher' then
      if jsonb_typeof(v_value) <> 'boolean' then
        raise exception 'is_kosher must be true or false' using errcode = '22023';
      end if;
    elsif v_key = 'brand_id' then
      if jsonb_typeof(v_value) <> 'null'
         and (jsonb_typeof(v_value) <> 'string'
              or not exists (
                select 1 from public.brands b where b.id::text = v_value #>> '{}'
              ))
      then
        raise exception 'brand_id must be an existing brand or null' using errcode = '22023';
      end if;
    elsif v_key = 'name_he' then
      if jsonb_typeof(v_value) <> 'string' or btrim(v_value #>> '{}') = '' then
        raise exception 'name_he must be a non-empty text' using errcode = '22023';
      end if;
    elsif v_key in ('barcode', 'category', 'ingredients', 'image_url', 'label_photo_path',
                    'country_of_manufacture', 'manufacturer_name', 'importer_name') then
      if jsonb_typeof(v_value) not in ('string', 'null') then
        raise exception '% must be text or null', v_key using errcode = '22023';
      end if;
    else
      raise exception 'unknown product field %', v_key using errcode = '22023';
    end if;
  end loop;

  -- A new barcode must be a real product barcode and is compared and stored
  -- in its canonical form (#679), so a UPC-A equal to the current barcode is
  -- no change. A blank or null barcode is left to the removal check below.
  if nullif(btrim(p_changes ->> 'barcode'), '') is not null then
    v_barcode := public.canonical_barcode(p_changes ->> 'barcode');
    if v_barcode is null then
      raise exception 'the barcode is not a valid product barcode'
        using errcode = 'BC001';
    end if;
    if public.is_in_store_barcode(v_barcode) then
      raise exception 'the barcode is an in-store code'
        using errcode = 'BC002';
    end if;
    p_changes := jsonb_set(p_changes, '{barcode}', to_jsonb(v_barcode));
  end if;

  -- Keep only the fields that change.
  select coalesce(jsonb_object_agg(e.key, e.value), '{}'::jsonb)
    into v_changes
    from jsonb_each(p_changes) as e
    where e.value is distinct from (
      case when e.key = 'allergens' then public.product_allergen_map(p.id)
           else to_jsonb(p) -> e.key end
    );
  if v_changes = '{}'::jsonb then
    raise exception 'the correction changes nothing' using errcode = '22023';
  end if;

  -- A revision is accepted only if the product keeps a barcode and a label
  -- photo (revision_result_complete), and review_queue hides it otherwise.
  -- A correction that removes either could never be decided, and a credible
  -- allergen correction like that would keep a checked product under_review
  -- with no way out, so it is refused.
  if (v_changes ? 'barcode' and nullif(btrim(v_changes ->> 'barcode'), '') is null)
     or (v_changes ? 'label_photo_path'
         and nullif(btrim(v_changes ->> 'label_photo_path'), '') is null)
  then
    raise exception 'a correction cannot remove the barcode or the label photo'
      using errcode = '22023';
  end if;

  if v_changes ? 'barcode'
     and exists (
       select 1 from public.products o
       where o.barcode = v_changes ->> 'barcode' and o.id <> p.id
     )
  then
    raise exception 'barcode % belongs to another product', v_changes ->> 'barcode'
      using errcode = '23505';
  end if;

  insert into public.product_revisions (product_id, kind, changes, reasons, note, proposer_id)
  values (p.id, 'edit', v_changes, coalesce(p_reasons, '{}'), p_note, caller_id)
  returning id into v_revision_id;

  -- The proposer's own confirmation (a trusted proposer is the first one).
  insert into public.revision_votes (revision_id, voter_id, vote)
  values (v_revision_id, caller_id, 'confirm');

  -- A credible allergen correction puts a checked product under review now.
  perform public.sync_product_check_status(p.id, false);
  return v_revision_id;
end;
$$;

revoke execute on function public.propose_product_correction(uuid, jsonb, text[], text) from public, anon;
grant execute on function public.propose_product_correction(uuid, jsonb, text[], text) to authenticated;
