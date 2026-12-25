-- Issue #646: community verification, the functions
-- (docs/superpowers/specs/2026-12-24-community-verification-design.md, 4.3).
--
-- Clients change products only through these functions. #645 left clients
-- no write on product_revisions or revision_votes, so every write below runs
-- as the function owner (SECURITY DEFINER) with search_path pinned to '' and
-- every object schema-qualified.
--
-- Client functions (EXECUTE for authenticated; add_product_with_allergens
-- also for anon, which it rejects with 42501 when there is no session):
--   add_product_with_allergens  adds an unchecked product and its pending
--     'create' revision, whose changes list every catalog allergen as
--     contains, may_contain or absent. It now also takes the label photo,
--     country of manufacture, manufacturer and importer. Until #626 it still
--     writes the pending_reviews row.
--   propose_product_correction  files a pending 'edit' revision with only
--     the fields that change, the reasons and a note.
--   vote_on_revision            confirms or rejects a pending revision (a
--     rejection needs a reason), records whether the vote followed a scan,
--     and decides the revision when the rules allow.
--   review_queue                the pending revisions the caller has not
--     voted on whose resulting product has a barcode and a label photo, with
--     the current values and the vote counts, without user ids. Credible
--     allergen corrections come first.
--
-- Rules (design 4.3):
--   * Trusted = reputation >= 100 or admin (is_trusted_account). The
--     proposer's confirm vote is recorded with the revision, so a trusted
--     proposer counts as the first confirmation and nobody votes twice
--     (revision_votes_one_per_account).
--   * Accept: two confirmations from different trusted accounts, and the
--     resulting product has a barcode and a label photo. The changes are
--     applied, previous keeps the replaced values, checked_at is set, and a
--     still-pending 'create' revision of the product is superseded. A
--     revision whose barcode another product took while it was pending is
--     superseded instead, and nothing is applied (products.barcode is
--     unique). After an accepted allergen change, every pending edit that
--     changes allergens is rebased onto the new map, so it cannot undo the
--     change; one left with no change is superseded.
--   * A correction cannot remove the barcode or the label photo: it could
--     never be accepted.
--   * Reject: two rejections from different trusted accounts; nothing is
--     applied. Rejections are counted before confirmations.
--   * Credible allergen correction: an 'edit' that changes allergens and is
--     proposed by a trusted account or confirmed by two registered
--     (non-anonymous) accounts, the proposer included. While one is pending,
--     a product that was checked is 'under_review' and no acceptance makes it
--     'checked'; once none is pending it is 'checked' again.
--   * Votes from accounts that are not trusted are stored and counted for
--     display, and never decide.
--   * Every vote and proposal locks the product row first, so two votes sent
--     at the same moment are decided one after the other.
--   * verified is written together with status: verified = (status =
--     'checked') for every product these functions touch.
--
-- Errors: 42501 no session; 22023 invalid input; P0002 unknown revision, or
-- unknown or archived product (an archived product takes no proposal and no
-- vote, and is left out of the queue); 55000 revision already decided; 23505
-- second vote by one account, or a barcode that belongs to another product.
--
-- add_product_with_allergens gains four parameters, so the old 9-argument
-- function is dropped first: a second overload would make the PostgREST call
-- ambiguous. Idempotent: re-running drops nothing that exists and replaces
-- every function with itself. Kept in sync with supabase/schema.sql.

-- 1. Internal helpers (no EXECUTE for clients) -----------------------------

-- The product's allergens as one object over the whole catalog:
-- { "<allergen id>": "contains" | "may_contain" | "absent" }.
create or replace function public.product_allergen_map(p_product_id uuid)
returns jsonb
language sql
stable
set search_path = ''
as $$
  select coalesce(jsonb_object_agg(
    a.id::text,
    case
      when exists (
        select 1 from public.product_allergens pa
        where pa.product_id = p_product_id
          and pa.allergen_id = a.id
          and pa.severity = 'contains'
      ) then 'contains'
      when exists (
        select 1 from public.product_allergens pa
        where pa.product_id = p_product_id
          and pa.allergen_id = a.id
          and pa.severity = 'may_contain'
      ) then 'may_contain'
      else 'absent'
    end
  ), '{}'::jsonb)
  from public.allergens a;
$$;

-- is_trusted_reviewer() for any account: reputation >= 100 or admin. A
-- deleted account (null id) is never trusted.
create or replace function public.is_trusted_account(p_user_id uuid)
returns boolean
language sql
stable
set search_path = ''
as $$
  select exists (
    select 1 from public.profiles pr
    where pr.id = p_user_id
      and (pr.reputation >= 100 or pr.is_admin = true)
  );
$$;

-- Whether the product would have a barcode and a label photo after the
-- changes (design D6: both are needed to become checked).
create or replace function public.revision_result_complete(
  p_changes jsonb,
  p_barcode text,
  p_label_photo_path text
)
returns boolean
language sql
immutable
set search_path = ''
as $$
  select nullif(btrim(case when p_changes ? 'barcode'
                           then p_changes ->> 'barcode'
                           else p_barcode end), '') is not null
     and nullif(btrim(case when p_changes ? 'label_photo_path'
                           then p_changes ->> 'label_photo_path'
                           else p_label_photo_path end), '') is not null;
$$;

-- An 'edit' that changes allergens and is proposed by a trusted account or
-- confirmed by two registered (non-anonymous) accounts, the proposer's own
-- confirmation included. The caller checks that the revision is pending.
create or replace function public.revision_is_credible_allergen_correction(
  p_revision_id uuid
)
returns boolean
language sql
stable
set search_path = ''
as $$
  select exists (
    select 1 from public.product_revisions r
    where r.id = p_revision_id
      and r.kind = 'edit'
      and r.changes ? 'allergens'
      and (
        public.is_trusted_account(r.proposer_id)
        or (
          select count(distinct v.voter_id)
          from public.revision_votes v
          join auth.users u on u.id = v.voter_id
          where v.revision_id = r.id
            and v.vote = 'confirm'
            and not u.is_anonymous
        ) >= 2
      )
  );
$$;

-- Sets status (and verified with it) from the product's revisions. A product
-- that was checked, or whose revision was just accepted (p_accepted), is
-- 'under_review' while a credible allergen correction is pending and
-- 'checked' otherwise; any other product stays 'unchecked'. checked_at is
-- set on acceptance only. Returns the new status.
create or replace function public.sync_product_check_status(
  p_product_id uuid,
  p_accepted boolean
)
returns text
language plpgsql
set search_path = ''
as $$
declare
  v_current text;
  v_blocked boolean;
  v_status text;
begin
  select p.status into v_current from public.products p where p.id = p_product_id;
  v_blocked := exists (
    select 1 from public.product_revisions r
    where r.product_id = p_product_id
      and r.state = 'pending'
      and public.revision_is_credible_allergen_correction(r.id)
  );
  if p_accepted or v_current in ('checked', 'under_review') then
    v_status := case when v_blocked then 'under_review' else 'checked' end;
  else
    v_status := 'unchecked';
  end if;
  update public.products
    set status = v_status,
        verified = (v_status = 'checked'),
        checked_at = case when p_accepted then now() else checked_at end
    where id = p_product_id;
  return v_status;
end;
$$;

-- Decides a pending revision from its votes, or leaves it pending. The
-- caller holds the product row lock. Returns the revision's state.
create or replace function public.decide_product_revision(p_revision_id uuid)
returns text
language plpgsql
set search_path = ''
as $$
declare
  r public.product_revisions%rowtype;
  p public.products%rowtype;
  v_confirms integer;
  v_rejects integer;
  v_previous jsonb;
  v_allergens jsonb;
begin
  select * into r from public.product_revisions where id = p_revision_id;
  if r.state <> 'pending' then
    return r.state;
  end if;
  select * into p from public.products where id = r.product_id;

  select count(*) filter (where v.vote = 'confirm'),
         count(*) filter (where v.vote = 'reject')
    into v_confirms, v_rejects
    from public.revision_votes v
    where v.revision_id = r.id
      and public.is_trusted_account(v.voter_id);

  if v_rejects >= 2 then
    update public.product_revisions
      set state = 'rejected', decided_at = now()
      where id = r.id;
    perform public.sync_product_check_status(r.product_id, false);
    return 'rejected';
  end if;

  if v_confirms >= 2
     and public.revision_result_complete(r.changes, p.barcode, p.label_photo_path) then
    -- products.barcode is unique. If another product took this barcode while
    -- the revision was pending, applying it would fail every deciding vote
    -- with 23505 and leave the revision pending forever. Close it as
    -- superseded (the voters did not judge it wrong, so it is not a
    -- rejection) and apply nothing.
    if r.changes ? 'barcode'
       and exists (
         select 1 from public.products o
         where o.barcode = r.changes ->> 'barcode' and o.id <> p.id
       )
    then
      update public.product_revisions
        set state = 'superseded', decided_at = now()
        where id = r.id;
      perform public.sync_product_check_status(p.id, false);
      return 'superseded';
    end if;

    select coalesce(jsonb_object_agg(
             k,
             case when k = 'allergens' then public.product_allergen_map(p.id)
                  else to_jsonb(p) -> k end
           ), '{}'::jsonb)
      into v_previous
      from jsonb_object_keys(r.changes) as k;

    update public.products set
      name_he = case when r.changes ? 'name_he' then r.changes ->> 'name_he' else name_he end,
      barcode = case when r.changes ? 'barcode' then r.changes ->> 'barcode' else barcode end,
      brand_id = case when r.changes ? 'brand_id' then (r.changes ->> 'brand_id')::uuid else brand_id end,
      category = case when r.changes ? 'category' then r.changes ->> 'category' else category end,
      ingredients = case when r.changes ? 'ingredients' then r.changes ->> 'ingredients' else ingredients end,
      is_kosher = case when r.changes ? 'is_kosher' then (r.changes ->> 'is_kosher')::boolean else is_kosher end,
      image_url = case when r.changes ? 'image_url' then r.changes ->> 'image_url' else image_url end,
      label_photo_path = case when r.changes ? 'label_photo_path' then r.changes ->> 'label_photo_path' else label_photo_path end,
      country_of_manufacture = case when r.changes ? 'country_of_manufacture' then r.changes ->> 'country_of_manufacture' else country_of_manufacture end,
      manufacturer_name = case when r.changes ? 'manufacturer_name' then r.changes ->> 'manufacturer_name' else manufacturer_name end,
      importer_name = case when r.changes ? 'importer_name' then r.changes ->> 'importer_name' else importer_name end
      where id = p.id;

    if r.changes ? 'allergens' then
      delete from public.product_allergens where product_id = p.id;
      insert into public.product_allergens (product_id, allergen_id, severity)
        select p.id, e.key::uuid, e.value
        from jsonb_each_text(r.changes -> 'allergens') as e
        where e.value in ('contains', 'may_contain');
    end if;

    update public.product_revisions
      set state = 'accepted', decided_at = now(), previous = v_previous
      where id = r.id;
    update public.product_revisions
      set state = 'superseded', decided_at = now()
      where product_id = p.id
        and kind = 'create'
        and state = 'pending'
        and id <> r.id;

    -- An allergen change is a full map over the catalog, so a pending edit
    -- still carries the values this revision just replaced, and accepting it
    -- later would silently undo this change. Rebase every pending edit that
    -- changes allergens onto the new map: an allergen it left as it was takes
    -- the new value, and one it changes itself keeps its own. An edit whose
    -- map now equals the product's changes no allergen: it loses the key, or
    -- is superseded when allergens were its only change.
    if r.changes ? 'allergens' then
      v_allergens := public.product_allergen_map(p.id);
      update public.product_revisions o
        set changes = o.changes || jsonb_build_object('allergens', (
              select jsonb_object_agg(
                       e.key,
                       case when e.value = v_previous -> 'allergens' -> e.key
                            then coalesce(v_allergens -> e.key, e.value)
                            else e.value end)
              from jsonb_each(o.changes -> 'allergens') as e))
        where o.product_id = p.id
          and o.kind = 'edit'
          and o.state = 'pending'
          and o.changes ? 'allergens';
      update public.product_revisions o
        set state = 'superseded', decided_at = now()
        where o.product_id = p.id
          and o.kind = 'edit'
          and o.state = 'pending'
          and o.changes = jsonb_build_object('allergens', v_allergens);
      update public.product_revisions o
        set changes = o.changes - 'allergens'
        where o.product_id = p.id
          and o.kind = 'edit'
          and o.state = 'pending'
          and o.changes -> 'allergens' = v_allergens;
    end if;

    perform public.sync_product_check_status(p.id, true);
    return 'accepted';
  end if;

  perform public.sync_product_check_status(r.product_id, false);
  return 'pending';
end;
$$;

revoke execute on function public.product_allergen_map(uuid) from public, anon, authenticated;
revoke execute on function public.is_trusted_account(uuid) from public, anon, authenticated;
revoke execute on function public.revision_result_complete(jsonb, text, text) from public, anon, authenticated;
revoke execute on function public.revision_is_credible_allergen_correction(uuid) from public, anon, authenticated;
revoke execute on function public.sync_product_check_status(uuid, boolean) from public, anon, authenticated;
revoke execute on function public.decide_product_revision(uuid) from public, anon, authenticated;

-- 2. add_product_with_allergens ---------------------------------------------

drop function if exists public.add_product_with_allergens(
  text, text, uuid, text, text, boolean, text, uuid[], uuid[]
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
begin
  -- The review row is attributed to the caller (#506): without a session
  -- there is no one to attribute it to, so refuse before writing anything.
  if caller_id is null then
    raise exception 'add_product_with_allergens requires a signed-in session'
      using errcode = '42501',
            hint = 'Sign in (anonymously) before adding a product.';
  end if;

  insert into public.products (
    name_he, barcode, brand_id, category, ingredients, is_kosher, image_url,
    label_photo_path, country_of_manufacture, manufacturer_name, importer_name
  )
  values (
    p_name_he, p_barcode, p_brand_id, p_category, p_ingredients, p_is_kosher, p_image_url,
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
      'barcode', p_barcode,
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

-- p_changes holds only product fields: name_he (non-blank text), barcode,
-- category, ingredients, image_url, label_photo_path,
-- country_of_manufacture, manufacturer_name, importer_name (text or null),
-- brand_id (an existing brand id or null), is_kosher (boolean) and allergens
-- (every catalog allergen id mapped to contains, may_contain or absent).
-- Fields equal to the current values are dropped; nothing left is an error,
-- and so is a blank barcode or label photo (the product could never become
-- checked). Returns the new revision id.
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

-- 4. vote_on_revision -------------------------------------------------------

create or replace function public.vote_on_revision(
  p_revision_id uuid,
  p_vote text,
  p_reason text default null,
  p_via_scan boolean default false
)
returns table (revision_state text, product_status text)
language plpgsql
security definer set search_path = ''
as $$
declare
  caller_id uuid := auth.uid();
  v_product_id uuid;
  v_archived boolean;
  v_state text;
begin
  if caller_id is null then
    raise exception 'vote_on_revision requires a signed-in session'
      using errcode = '42501';
  end if;
  if p_vote is null or p_vote not in ('confirm', 'reject') then
    raise exception 'vote must be confirm or reject' using errcode = '22023';
  end if;
  if p_vote = 'reject' and nullif(btrim(p_reason), '') is null then
    raise exception 'a rejection needs a reason' using errcode = '22023';
  end if;

  select r.product_id into v_product_id
    from public.product_revisions r
    where r.id = p_revision_id;
  if not found then
    raise exception 'revision % not found', p_revision_id using errcode = 'P0002';
  end if;

  -- One decision at a time per product (design 4.3, rule 6): a second vote
  -- waits here until the first one commits, then sees it.
  select pr.is_archived into v_archived
    from public.products pr
    where pr.id = v_product_id
    for update;
  -- An archived product takes no votes, like propose_product_correction and
  -- review_queue: a revision filed before the archive must not apply its
  -- changes and bring the product back as checked.
  if v_archived then
    raise exception 'product % not found', v_product_id using errcode = 'P0002';
  end if;

  select r.state into v_state
    from public.product_revisions r
    where r.id = p_revision_id
    for update;
  if v_state <> 'pending' then
    raise exception 'revision % is already %', p_revision_id, v_state
      using errcode = '55000';
  end if;

  insert into public.revision_votes (revision_id, voter_id, vote, reason, via_scan)
  values (p_revision_id, caller_id, p_vote, nullif(btrim(p_reason), ''), coalesce(p_via_scan, false))
  on conflict on constraint revision_votes_one_per_account do nothing;
  if not found then
    raise exception 'this account already voted on revision %', p_revision_id
      using errcode = '23505';
  end if;

  v_state := public.decide_product_revision(p_revision_id);

  return query
    select v_state, pr.status
    from public.products pr
    where pr.id = v_product_id;
end;
$$;

revoke execute on function public.vote_on_revision(uuid, text, text, boolean) from public, anon;
grant execute on function public.vote_on_revision(uuid, text, text, boolean) to authenticated;

-- 5. review_queue -----------------------------------------------------------

-- At most p_limit (1 to 100, default 50) pending revisions, credible
-- allergen corrections first, then oldest first. current_values is the
-- product as it is now (allergens over the whole catalog, like changes).
-- confirmations and rejections count every vote; trusted_confirmations only
-- those that can decide. No proposer or voter ids.
create or replace function public.review_queue(p_limit integer default 50)
returns table (
  revision_id uuid,
  product_id uuid,
  kind text,
  changes jsonb,
  reasons text[],
  note text,
  created_at timestamptz,
  current_values jsonb,
  confirmations integer,
  trusted_confirmations integer,
  rejections integer,
  credible_allergen_correction boolean
)
language sql
stable
security definer set search_path = ''
as $$
  select
    r.id,
    r.product_id,
    r.kind,
    r.changes,
    r.reasons,
    r.note,
    r.created_at,
    jsonb_build_object(
      'name_he', p.name_he,
      'barcode', p.barcode,
      'brand_id', p.brand_id,
      'brand_name_he', b.name_he,
      'category', p.category,
      'ingredients', p.ingredients,
      'is_kosher', p.is_kosher,
      'image_url', p.image_url,
      'label_photo_path', p.label_photo_path,
      'country_of_manufacture', p.country_of_manufacture,
      'manufacturer_name', p.manufacturer_name,
      'importer_name', p.importer_name,
      'status', p.status,
      'allergens', public.product_allergen_map(p.id)
    ),
    (select count(*) from public.revision_votes v
      where v.revision_id = r.id and v.vote = 'confirm')::integer,
    (select count(*) from public.revision_votes v
      where v.revision_id = r.id and v.vote = 'confirm'
        and public.is_trusted_account(v.voter_id))::integer,
    (select count(*) from public.revision_votes v
      where v.revision_id = r.id and v.vote = 'reject')::integer,
    public.revision_is_credible_allergen_correction(r.id)
  from public.product_revisions r
  join public.products p on p.id = r.product_id
  left join public.brands b on b.id = p.brand_id
  where auth.uid() is not null
    and r.state = 'pending'
    and not p.is_archived
    and public.revision_result_complete(r.changes, p.barcode, p.label_photo_path)
    and not exists (
      select 1 from public.revision_votes v
      where v.revision_id = r.id and v.voter_id = auth.uid()
    )
  order by public.revision_is_credible_allergen_correction(r.id) desc, r.created_at, r.id
  limit least(greatest(coalesce(p_limit, 50), 1), 100);
$$;

revoke execute on function public.review_queue(integer) from public, anon;
grant execute on function public.review_queue(integer) to authenticated;
