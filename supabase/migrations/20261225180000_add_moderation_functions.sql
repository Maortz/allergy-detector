-- Issue #656: admin moderation from the command line (scripts/moderate.dart)
-- (docs/superpowers/specs/2026-12-24-community-verification-design.md,
-- 4.1-4.3, rule 8).
--
-- Admin functions (EXECUTE for service_role only; the CLI calls them with the
-- service-role key):
--   admin_set_founder       grants or revokes the founder mark by email. A
--     grant sets is_founder and adds 500 reputation (founders start at 500);
--     a revoke is the exact undo (never below 0).
--   admin_merge_products    keeps the target and archives the source with
--     merged_into = target. The barcode moves only if the target has none.
--     Favorites move to the target, the source's pending revisions are
--     superseded (an archived product takes no votes), and products already
--     merged into the source now point to the target (no chains).
--   admin_remove_product    archives the product: hidden from search and
--     barcode lookup. Removing ends the checked state (status 'unchecked',
--     verified false), so a removed product is never green.
--   admin_restore_product   brings a removed product back, unchecked. With
--     p_add_contains it adds allergens as contains (it can only add
--     warnings), rebasing pending allergen corrections onto the new map. A
--     product that was checked gets a re-check.
--   admin_set_discontinued  marks a product discontinued (still found, shown
--     with a note) or clears the mark.
--   admin_revert_revision   puts back the previous values of an accepted
--     correction as a new accepted 'edit' revision built from previous
--     (reasons {revert, revert:<id>}), ends the checked state and opens a
--     re-check: the previous values may never have been checked. Refused when
--     a later accepted revision changed the same fields; a second revert of
--     the same revision changes nothing.
--   admin_open_work         lists open work: credible allergen corrections,
--     products reported as not existing (feedback_type product_not_exists,
--     filed by #652), unresolved allergens_wrong reports.
--
-- A re-check is a pending 'edit' revision with no changes (reasons
-- {recheck}, no proposer). Two trusted confirmations of the product as it is
-- make it checked again through decide_product_revision.
--
-- Every write function takes p_apply (default false). Without it, the
-- function validates and returns the change it would make, and writes
-- nothing. Each product change leaves an accepted revision: kind
-- 'moderation' (reasons = the action: remove, restore, discontinue,
-- undiscontinue, merge, merge_target), or kind 'edit' for a revert.
--
-- Result object: action, product_id (or user_id), name_he, changed, applied,
-- before, after; merge adds target_id, target_name_he, barcode_moved,
-- favorites_moved, revisions_superseded; restore adds recheck and
-- added_contains; revert adds revision_id and recheck. Errors: 22023 invalid
-- input, P0002 not found, 55000 wrong state, 23505 barcode taken.
--
-- Idempotent: add value if not exists, drop/add of the kind constraint,
-- create or replace, revoke before grant. Kept in sync with
-- supabase/schema.sql.

-- 1. Data ---------------------------------------------------------------------

alter type public.feedback_type add value if not exists 'product_not_exists';

alter table public.product_revisions
  drop constraint if exists product_revisions_kind_check;
alter table public.product_revisions
  add constraint product_revisions_kind_check
  check (kind in ('create', 'edit', 'moderation'));

-- 2. Internal helpers (no EXECUTE for clients) -------------------------------

-- An accepted 'moderation' revision: what an admin changed and the values it
-- replaced. reasons holds the action.
create or replace function public.record_moderation_revision(
  p_product_id uuid,
  p_action text,
  p_changes jsonb,
  p_previous jsonb,
  p_note text
)
returns uuid
language sql
set search_path = ''
as $$
  insert into public.product_revisions
    (product_id, kind, changes, previous, reasons, note, state, decided_at)
  values
    (p_product_id, 'moderation', p_changes, p_previous, array[p_action],
     nullif(btrim(p_note), ''), 'accepted', now())
  returning id;
$$;

-- A re-check: a pending 'edit' with no changes. Two trusted confirmations of
-- the product as it is make it checked again (decide_product_revision). At
-- most one open re-check per product.
create or replace function public.open_recheck_revision(p_product_id uuid, p_note text)
returns uuid
language plpgsql
set search_path = ''
as $$
declare
  v_id uuid;
begin
  select r.id into v_id
    from public.product_revisions r
    where r.product_id = p_product_id
      and r.kind = 'edit'
      and r.state = 'pending'
      and r.changes = '{}'::jsonb
    limit 1;
  if v_id is null then
    insert into public.product_revisions (product_id, kind, changes, reasons, note)
    values (p_product_id, 'edit', '{}'::jsonb, array['recheck'], p_note)
    returning id into v_id;
  end if;
  return v_id;
end;
$$;

-- After an admin replaced the product's allergens (p_replaced = the map it
-- had before), rebase every pending revision that sets allergens onto the new
-- map, as decide_product_revision does after an accepted allergen change, so
-- accepting it later cannot silently undo the admin's change. A pending
-- 'create' is rebased too (its acceptance applies its allergens).
create or replace function public.rebase_pending_allergen_edits(
  p_product_id uuid,
  p_replaced jsonb
)
returns void
language plpgsql
set search_path = ''
as $$
declare
  v_allergens jsonb := public.product_allergen_map(p_product_id);
begin
  update public.product_revisions o
    set changes = o.changes || jsonb_build_object('allergens', (
          select jsonb_object_agg(
                   e.key,
                   case when e.value = p_replaced -> e.key
                        then coalesce(v_allergens -> e.key, e.value)
                        else e.value end)
          from jsonb_each(o.changes -> 'allergens') as e))
    where o.product_id = p_product_id
      and o.kind in ('create', 'edit')
      and o.state = 'pending'
      and o.changes ? 'allergens';
  update public.product_revisions o
    set state = 'superseded', decided_at = now()
    where o.product_id = p_product_id
      and o.kind = 'edit'
      and o.state = 'pending'
      and o.changes = jsonb_build_object('allergens', v_allergens);
  update public.product_revisions o
    set changes = o.changes - 'allergens'
    where o.product_id = p_product_id
      and o.kind = 'edit'
      and o.state = 'pending'
      and o.changes -> 'allergens' = v_allergens;
end;
$$;

revoke execute on function public.record_moderation_revision(uuid, text, jsonb, jsonb, text) from public, anon, authenticated;
revoke execute on function public.open_recheck_revision(uuid, text) from public, anon, authenticated;
revoke execute on function public.rebase_pending_allergen_edits(uuid, jsonb) from public, anon, authenticated;

-- 3. Admin functions (EXECUTE for service_role only) -------------------------

-- Grants or revokes the founder mark of the account with this email.
create or replace function public.admin_set_founder(
  p_email text,
  p_is_founder boolean,
  p_apply boolean default false
)
returns jsonb
language plpgsql
security definer set search_path = ''
as $$
declare
  v_apply boolean := coalesce(p_apply, false);
  v_user_id uuid;
  v_profile public.profiles%rowtype;
  v_action text;
  v_before jsonb;
  v_reputation integer;
begin
  if nullif(btrim(p_email), '') is null or p_is_founder is null then
    raise exception 'an email and the founder flag are required' using errcode = '22023';
  end if;
  select u.id into v_user_id from auth.users u
    where lower(u.email) = lower(btrim(p_email)) order by u.created_at limit 1;
  if v_user_id is null then
    raise exception 'no account with the email %', btrim(p_email) using errcode = 'P0002';
  end if;
  select * into v_profile from public.profiles pr where pr.id = v_user_id for update;
  if not found then
    raise exception 'account % has no profile', v_user_id using errcode = 'P0002';
  end if;
  v_action := case when p_is_founder then 'founder grant' else 'founder revoke' end;
  v_before := jsonb_build_object('is_founder', v_profile.is_founder, 'reputation', v_profile.reputation);
  if v_profile.is_founder = p_is_founder then
    return jsonb_build_object('action', v_action, 'user_id', v_user_id, 'changed', false,
      'applied', false, 'before', v_before, 'after', v_before);
  end if;
  v_reputation := case when p_is_founder then v_profile.reputation + 500
                       else greatest(v_profile.reputation - 500, 0) end;
  if v_apply then
    update public.profiles set is_founder = p_is_founder, reputation = v_reputation
      where id = v_user_id;
  end if;
  return jsonb_build_object('action', v_action, 'user_id', v_user_id, 'changed', true,
    'applied', v_apply, 'before', v_before,
    'after', jsonb_build_object('is_founder', p_is_founder, 'reputation', v_reputation));
end;
$$;

revoke execute on function public.admin_set_founder(text, boolean, boolean) from public, anon, authenticated;
grant execute on function public.admin_set_founder(text, boolean, boolean) to service_role;

-- Merges the source product into the target: the target is kept.
create or replace function public.admin_merge_products(
  p_source_id uuid,
  p_target_id uuid,
  p_note text default null,
  p_apply boolean default false
)
returns jsonb
language plpgsql
security definer set search_path = ''
as $$
declare
  v_apply boolean := coalesce(p_apply, false);
  s public.products%rowtype;
  t public.products%rowtype;
  v_move_barcode boolean;
  v_before jsonb;
  v_after jsonb;
  v_favorites integer;
  v_superseded integer;
begin
  if p_source_id is null or p_target_id is null or p_source_id = p_target_id then
    raise exception 'merge needs two different products' using errcode = '22023';
  end if;
  -- Lock both rows in id order, so two merges cannot deadlock.
  perform 1 from public.products pr where pr.id in (p_source_id, p_target_id)
    order by pr.id for update;
  select * into s from public.products where id = p_source_id;
  if not found then
    raise exception 'product % not found', p_source_id using errcode = 'P0002';
  end if;
  select * into t from public.products where id = p_target_id;
  if not found then
    raise exception 'product % not found', p_target_id using errcode = 'P0002';
  end if;
  if s.merged_into = t.id then
    return jsonb_build_object('action', 'merge', 'product_id', s.id, 'name_he', s.name_he,
      'target_id', t.id, 'target_name_he', t.name_he, 'changed', false, 'applied', false,
      'before', '{}'::jsonb, 'after', '{}'::jsonb);
  end if;
  if s.merged_into is not null then
    raise exception 'product % was already merged into %', s.id, s.merged_into
      using errcode = '55000';
  end if;
  if t.is_archived then
    raise exception 'target % is removed or merged; restore it, or merge into its target', t.id
      using errcode = '55000';
  end if;

  v_move_barcode := s.barcode is not null and t.barcode is null;
  v_before := jsonb_build_object(
    'source', jsonb_build_object('is_archived', s.is_archived, 'merged_into', s.merged_into,
      'status', s.status, 'verified', s.verified, 'barcode', s.barcode),
    'target', jsonb_build_object('barcode', t.barcode));
  v_after := jsonb_build_object(
    'source', jsonb_build_object('is_archived', true, 'merged_into', t.id,
      'status', 'unchecked', 'verified', false,
      'barcode', case when v_move_barcode then null else s.barcode end),
    'target', jsonb_build_object('barcode', coalesce(t.barcode, s.barcode)));
  select count(*) into v_favorites from public.favorites f where f.product_id = s.id;
  select count(*) into v_superseded from public.product_revisions r
    where r.product_id = s.id and r.state = 'pending';

  if v_apply then
    update public.products
      set is_archived = true, merged_into = t.id, status = 'unchecked', verified = false,
          barcode = case when v_move_barcode then null else barcode end
      where id = s.id;
    if v_move_barcode then
      update public.products set barcode = s.barcode where id = t.id;
      perform public.record_moderation_revision(t.id, 'merge_target',
        jsonb_build_object('barcode', s.barcode), jsonb_build_object('barcode', null::text), p_note);
    end if;
    -- No chains: products merged into the source now point to the target.
    update public.products set merged_into = t.id where merged_into = s.id;
    insert into public.favorites (user_id, product_id, created_at)
      select f.user_id, t.id, f.created_at from public.favorites f where f.product_id = s.id
      on conflict (user_id, product_id) do nothing;
    delete from public.favorites f where f.product_id = s.id;
    -- An archived product takes no votes, so its pending revisions are closed.
    update public.product_revisions r set state = 'superseded', decided_at = now()
      where r.product_id = s.id and r.state = 'pending';
    perform public.record_moderation_revision(s.id, 'merge', v_after -> 'source',
      v_before -> 'source', p_note);
  end if;

  return jsonb_build_object('action', 'merge', 'product_id', s.id, 'name_he', s.name_he,
    'target_id', t.id, 'target_name_he', t.name_he, 'changed', true, 'applied', v_apply,
    'barcode_moved', v_move_barcode, 'favorites_moved', v_favorites,
    'revisions_superseded', v_superseded, 'before', v_before, 'after', v_after);
end;
$$;

revoke execute on function public.admin_merge_products(uuid, uuid, text, boolean) from public, anon, authenticated;
grant execute on function public.admin_merge_products(uuid, uuid, text, boolean) to service_role;

-- Removes (archives) a product and ends its checked state.
create or replace function public.admin_remove_product(
  p_product_id uuid,
  p_note text default null,
  p_apply boolean default false
)
returns jsonb
language plpgsql
security definer set search_path = ''
as $$
declare
  v_apply boolean := coalesce(p_apply, false);
  p public.products%rowtype;
  v_before jsonb;
  v_after jsonb;
  v_changed boolean;
begin
  select * into p from public.products where id = p_product_id for update;
  if not found then
    raise exception 'product % not found', p_product_id using errcode = 'P0002';
  end if;
  if p.merged_into is not null then
    raise exception 'product % was merged into %', p.id, p.merged_into using errcode = '55000';
  end if;

  v_before := jsonb_build_object('is_archived', p.is_archived, 'status', p.status,
    'verified', p.verified);
  v_after := jsonb_build_object('is_archived', true, 'status', 'unchecked', 'verified', false);
  -- A product archived the old way but still checked is changed.
  v_changed := v_before <> v_after;

  -- Pending revisions stay pending: votes resume after a restore.
  if v_apply and v_changed then
    update public.products set is_archived = true, status = 'unchecked', verified = false
      where id = p.id;
    perform public.record_moderation_revision(p.id, 'remove', v_after, v_before, p_note);
  end if;

  return jsonb_build_object('action', 'remove', 'product_id', p.id, 'name_he', p.name_he,
    'changed', v_changed, 'applied', v_apply and v_changed,
    'before', v_before, 'after', v_after);
end;
$$;

revoke execute on function public.admin_remove_product(uuid, text, boolean) from public, anon, authenticated;
grant execute on function public.admin_remove_product(uuid, text, boolean) to service_role;

-- Restores a removed product, unchecked, optionally adding contains allergens.
create or replace function public.admin_restore_product(
  p_product_id uuid,
  p_add_contains text[] default '{}',
  p_note text default null,
  p_apply boolean default false
)
returns jsonb
language plpgsql
security definer set search_path = ''
as $$
declare
  v_apply boolean := coalesce(p_apply, false);
  p public.products%rowtype;
  v_add uuid[];
  v_unknown text[];
  v_map_before jsonb;
  v_map_after jsonb;
  v_was_checked boolean;
  v_before jsonb;
  v_after jsonb;
begin
  select * into p from public.products where id = p_product_id for update;
  if not found then
    raise exception 'product % not found', p_product_id using errcode = 'P0002';
  end if;
  if p.merged_into is not null then
    raise exception 'product % was merged into %; open that product instead', p.id, p.merged_into
      using errcode = '55000';
  end if;

  -- Allergens to add as contains: catalog id, English or Hebrew name.
  select coalesce(array_agg(x.v), '{}') into v_unknown
    from unnest(coalesce(p_add_contains, '{}')) as x(v)
    where not exists (
      select 1 from public.allergens a
      where btrim(x.v) in (a.id::text, a.name_he) or lower(btrim(x.v)) = lower(a.name_en));
  if cardinality(v_unknown) > 0 then
    raise exception 'unknown allergen(s): %', array_to_string(v_unknown, ', ')
      using errcode = '22023';
  end if;
  select coalesce(array_agg(a.id), '{}') into v_add
    from public.allergens a
    where exists (
      select 1 from unnest(coalesce(p_add_contains, '{}')) as x(v)
      where btrim(x.v) in (a.id::text, a.name_he) or lower(btrim(x.v)) = lower(a.name_en));

  if not p.is_archived then
    if cardinality(v_add) > 0 then
      raise exception 'product % is not removed; file a correction instead', p.id
        using errcode = '55000';
    end if;
    v_before := jsonb_build_object('is_archived', false, 'status', p.status, 'verified', p.verified);
    return jsonb_build_object('action', 'restore', 'product_id', p.id, 'name_he', p.name_he,
      'changed', false, 'applied', false, 'before', v_before, 'after', v_before);
  end if;

  v_map_before := public.product_allergen_map(p.id);
  select v_map_before || coalesce(jsonb_object_agg(a::text, 'contains'::text), '{}'::jsonb)
    into v_map_after
    from unnest(v_add) as a;

  -- Checked before it was removed (or archived the old way while checked).
  v_was_checked := p.status in ('checked', 'under_review')
    or coalesce((
      select r.previous ->> 'status' in ('checked', 'under_review')
      from public.product_revisions r
      where r.product_id = p.id and r.kind = 'moderation' and r.state = 'accepted'
        and 'remove' = any(r.reasons)
      order by r.created_at desc
      limit 1), false);

  v_before := jsonb_build_object('is_archived', true, 'status', p.status, 'verified', p.verified);
  v_after := jsonb_build_object('is_archived', false, 'status', 'unchecked', 'verified', false);
  if v_map_after <> v_map_before then
    v_before := v_before || jsonb_build_object('allergens', v_map_before);
    v_after := v_after || jsonb_build_object('allergens', v_map_after);
  end if;

  if v_apply then
    update public.products set is_archived = false, status = 'unchecked', verified = false
      where id = p.id;
    if v_map_after <> v_map_before then
      delete from public.product_allergens pa
        where pa.product_id = p.id and pa.allergen_id = any(v_add);
      insert into public.product_allergens (product_id, allergen_id, severity)
        select p.id, a, 'contains' from unnest(v_add) as a;
      perform public.rebase_pending_allergen_edits(p.id, v_map_before);
    end if;
    perform public.record_moderation_revision(p.id, 'restore', v_after, v_before, p_note);
    if v_was_checked then
      perform public.open_recheck_revision(p.id, 'בדיקה חוזרת: המוצר הוחזר למאגר');
    end if;
  end if;

  return jsonb_build_object('action', 'restore', 'product_id', p.id, 'name_he', p.name_he,
    'changed', true, 'applied', v_apply, 'before', v_before, 'after', v_after,
    'recheck', v_was_checked,
    'added_contains', (select coalesce(jsonb_agg(a.name_en order by a.name_en), '[]'::jsonb)
                       from public.allergens a where a.id = any(v_add)));
end;
$$;

revoke execute on function public.admin_restore_product(uuid, text[], text, boolean) from public, anon, authenticated;
grant execute on function public.admin_restore_product(uuid, text[], text, boolean) to service_role;

-- Marks a product discontinued (still found, shown with a note) or clears it.
create or replace function public.admin_set_discontinued(
  p_product_id uuid,
  p_discontinued boolean,
  p_note text default null,
  p_apply boolean default false
)
returns jsonb
language plpgsql
security definer set search_path = ''
as $$
declare
  v_apply boolean := coalesce(p_apply, false);
  p public.products%rowtype;
  v_before jsonb;
  v_after jsonb;
  v_changed boolean;
begin
  if p_discontinued is null then
    raise exception 'the discontinued flag is required' using errcode = '22023';
  end if;
  select * into p from public.products where id = p_product_id for update;
  if not found then
    raise exception 'product % not found', p_product_id using errcode = 'P0002';
  end if;

  v_before := jsonb_build_object('is_discontinued', p.is_discontinued);
  v_after := jsonb_build_object('is_discontinued', p_discontinued);
  v_changed := v_before <> v_after;

  if v_apply and v_changed then
    update public.products set is_discontinued = p_discontinued where id = p.id;
    perform public.record_moderation_revision(p.id,
      case when p_discontinued then 'discontinue' else 'undiscontinue' end,
      v_after, v_before, p_note);
  end if;

  return jsonb_build_object(
    'action', case when p_discontinued then 'discontinue' else 'undiscontinue' end,
    'product_id', p.id, 'name_he', p.name_he,
    'changed', v_changed, 'applied', v_apply and v_changed,
    'before', v_before, 'after', v_after);
end;
$$;

revoke execute on function public.admin_set_discontinued(uuid, boolean, text, boolean) from public, anon, authenticated;
grant execute on function public.admin_set_discontinued(uuid, boolean, text, boolean) to service_role;

-- Puts back the previous values of an accepted correction (design 4.3 rule 8).
create or replace function public.admin_revert_revision(
  p_revision_id uuid,
  p_note text default null,
  p_apply boolean default false
)
returns jsonb
language plpgsql
security definer set search_path = ''
as $$
declare
  v_apply boolean := coalesce(p_apply, false);
  r public.product_revisions%rowtype;
  p public.products%rowtype;
  v_marker text;
  v_changes jsonb;
  v_previous jsonb;
begin
  select * into r from public.product_revisions where id = p_revision_id;
  if not found then
    raise exception 'revision % not found', p_revision_id using errcode = 'P0002';
  end if;
  if r.kind <> 'edit' or r.state <> 'accepted' or coalesce(r.previous, '{}'::jsonb) = '{}'::jsonb then
    raise exception 'revision % is not an accepted correction with previous values', r.id
      using errcode = '22023';
  end if;
  select * into p from public.products where id = r.product_id for update;
  if p.is_archived then
    raise exception 'product % is removed or merged; restore it first', p.id using errcode = '55000';
  end if;

  v_marker := 'revert:' || r.id::text;
  if exists (select 1 from public.product_revisions o
             where o.product_id = p.id and o.state = 'accepted' and v_marker = any(o.reasons)) then
    return jsonb_build_object('action', 'revert', 'revision_id', r.id, 'product_id', p.id,
      'name_he', p.name_he, 'changed', false, 'applied', false,
      'before', '{}'::jsonb, 'after', '{}'::jsonb);
  end if;
  if exists (
    select 1 from public.product_revisions o
    where o.product_id = p.id and o.id <> r.id and o.state = 'accepted'
      and o.decided_at > r.decided_at
      and exists (select 1 from jsonb_object_keys(o.changes) as k where r.changes ? k)
  ) then
    raise exception 'a later accepted revision changed the same fields; revert that one first'
      using errcode = '55000';
  end if;

  select coalesce(jsonb_object_agg(e.key, e.value), '{}'::jsonb) into v_changes
    from jsonb_each(r.previous) as e
    where e.value is distinct from (
      case when e.key = 'allergens' then public.product_allergen_map(p.id)
           else to_jsonb(p) -> e.key end);
  if v_changes = '{}'::jsonb then
    return jsonb_build_object('action', 'revert', 'revision_id', r.id, 'product_id', p.id,
      'name_he', p.name_he, 'changed', false, 'applied', false,
      'before', '{}'::jsonb, 'after', '{}'::jsonb);
  end if;
  select coalesce(jsonb_object_agg(k,
           case when k = 'allergens' then public.product_allergen_map(p.id)
                else to_jsonb(p) -> k end), '{}'::jsonb)
    into v_previous
    from jsonb_object_keys(v_changes) as k;
  if nullif(btrim(v_changes ->> 'barcode'), '') is not null
     and exists (select 1 from public.products o
                 where o.barcode = v_changes ->> 'barcode' and o.id <> p.id) then
    raise exception 'barcode % belongs to another product', v_changes ->> 'barcode'
      using errcode = '23505';
  end if;

  if v_apply then
    -- Same field list as decide_product_revision, from v_changes.
    update public.products set
      name_he = case when v_changes ? 'name_he' then v_changes ->> 'name_he' else name_he end,
      barcode = case when v_changes ? 'barcode' then v_changes ->> 'barcode' else barcode end,
      brand_id = case when v_changes ? 'brand_id' then (v_changes ->> 'brand_id')::uuid else brand_id end,
      category = case when v_changes ? 'category' then v_changes ->> 'category' else category end,
      ingredients = case when v_changes ? 'ingredients' then v_changes ->> 'ingredients' else ingredients end,
      is_kosher = case when v_changes ? 'is_kosher' then (v_changes ->> 'is_kosher')::boolean else is_kosher end,
      image_url = case when v_changes ? 'image_url' then v_changes ->> 'image_url' else image_url end,
      label_photo_path = case when v_changes ? 'label_photo_path' then v_changes ->> 'label_photo_path' else label_photo_path end,
      country_of_manufacture = case when v_changes ? 'country_of_manufacture' then v_changes ->> 'country_of_manufacture' else country_of_manufacture end,
      manufacturer_name = case when v_changes ? 'manufacturer_name' then v_changes ->> 'manufacturer_name' else manufacturer_name end,
      importer_name = case when v_changes ? 'importer_name' then v_changes ->> 'importer_name' else importer_name end
      where id = p.id;
    if v_changes ? 'allergens' then
      delete from public.product_allergens where product_id = p.id;
      insert into public.product_allergens (product_id, allergen_id, severity)
        select p.id, e.key::uuid, e.value
        from jsonb_each_text(v_changes -> 'allergens') as e
        where e.value in ('contains', 'may_contain');
      perform public.rebase_pending_allergen_edits(p.id, v_previous -> 'allergens');
    end if;
    insert into public.product_revisions
      (product_id, kind, changes, previous, reasons, note, state, decided_at)
    values (p.id, 'edit', v_changes, v_previous, array['revert', v_marker],
            nullif(btrim(p_note), ''), 'accepted', now());
    -- The previous values may never have been checked: check again.
    update public.products set status = 'unchecked', verified = false where id = p.id;
    perform public.open_recheck_revision(p.id, 'בדיקה חוזרת: תיקון בוטל');
  end if;

  return jsonb_build_object('action', 'revert', 'revision_id', r.id, 'product_id', p.id,
    'name_he', p.name_he, 'changed', true, 'applied', v_apply,
    'before', v_previous, 'after', v_changes, 'recheck', true);
end;
$$;

revoke execute on function public.admin_revert_revision(uuid, text, boolean) from public, anon, authenticated;
grant execute on function public.admin_revert_revision(uuid, text, boolean) to service_role;

-- Open work for the admins, oldest first within each category.
create or replace function public.admin_open_work(p_limit integer default 100)
returns table (
  category text,
  product_id uuid,
  product_name_he text,
  barcode text,
  product_archived boolean,
  item_id uuid,
  created_at timestamptz,
  detail text
)
language sql
stable
security definer set search_path = ''
as $$
  select w.category, w.product_id, p.name_he, p.barcode, p.is_archived,
         w.item_id, w.created_at, w.detail
  from (
    select 'credible_allergen_correction'::text as category, 1 as rank,
           r.product_id, r.id as item_id, r.created_at,
           concat_ws(' | ', nullif(array_to_string(r.reasons, ', '), ''), r.note) as detail
      from public.product_revisions r
      where r.state = 'pending'
        and public.revision_is_credible_allergen_correction(r.id)
    union all
    select 'product_not_exists', 2, f.product_id, f.id, f.submitted_at, f.message
      from public.feedback_reports f
      where not f.resolved and f.type::text = 'product_not_exists'
    union all
    select 'allergen_report', 3, f.product_id, f.id, f.submitted_at, f.message
      from public.feedback_reports f
      where not f.resolved and f.type::text = 'allergens_wrong'
  ) w
  join public.products p on p.id = w.product_id
  order by w.rank, w.created_at, w.item_id
  limit least(greatest(coalesce(p_limit, 100), 1), 500);
$$;

revoke execute on function public.admin_open_work(integer) from public, anon, authenticated;
grant execute on function public.admin_open_work(integer) to service_role;

notify pgrst, 'reload schema';
