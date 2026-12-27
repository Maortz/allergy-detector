-- Issue #720: a merge never drops an allergen warning
-- (docs/superpowers/specs/2026-12-24-community-verification-design.md, 4.1
-- and 4.3 rules 4 and 8).
--
-- admin_merge_products (#656) kept the target's allergens as they were and
-- closed the source's pending revisions. A source that listed an allergen,
-- or had an open credible allergen correction, left the target green.
-- Now:
--   * the target takes the higher severity of the two for every allergen
--     (absent < may_contain < contains): a merge only adds warnings;
--   * a target that was checked (or under review) and gains an allergen
--     becomes unchecked with a re-check: two trusted confirmations of the
--     product as it is make it checked again;
--   * the source's pending allergen corrections move to the target with
--     their votes, rebased from the source's map onto the target's, so a
--     credible one keeps a checked target under_review and stays open work.
--     Only the allergen change moves; one that then changes nothing is
--     closed with the source;
--   * the result lists every allergen where the two differ
--     (allergen_differences: name_en, source, target, target_after), the
--     corrections moved (corrections_moved) and the re-check (recheck), in
--     the dry run as well. before/after.target gain status and verified.
--     revisions_superseded counts only the revisions closed without moving.
--   * the target's merge_target revision is recorded when its barcode,
--     allergens or status change.
--
-- Idempotent: create or replace (same signature), revoke before grant.
-- Kept in sync with supabase/schema.sql.

-- Merges the source product into the target: the target is kept. The target
-- takes the higher severity of each allergen and the source's pending
-- allergen corrections (#720).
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
  v_source_map jsonb;
  v_target_map jsonb;
  v_merged_map jsonb;
  v_raise boolean;
  v_differences jsonb;
  v_moves jsonb;
  v_moved integer;
  v_credible_moved boolean;
  v_was_checked boolean;
  v_recheck boolean;
  v_target_status text;
  v_target_changes jsonb;
  v_target_previous jsonb;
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

  -- Allergens: the target takes the higher severity of the two for every
  -- allergen, so a merge only adds warnings and never removes one.
  v_source_map := public.product_allergen_map(s.id);
  v_target_map := public.product_allergen_map(t.id);
  select coalesce(jsonb_object_agg(e.key,
           case when array_position(array['absent', 'may_contain', 'contains'], v_source_map ->> e.key)
                     > array_position(array['absent', 'may_contain', 'contains'], e.value)
                then v_source_map ->> e.key
                else e.value end), '{}'::jsonb)
    into v_merged_map
    from jsonb_each_text(v_target_map) as e;
  v_raise := v_merged_map <> v_target_map;

  select coalesce(jsonb_agg(jsonb_build_object(
           'allergen', a.name_en,
           'source', v_source_map ->> a.id::text,
           'target', v_target_map ->> a.id::text,
           'target_after', v_merged_map ->> a.id::text) order by a.name_en), '[]'::jsonb)
    into v_differences
    from public.allergens a
    where v_source_map ->> a.id::text is distinct from v_target_map ->> a.id::text;

  -- The source's pending allergen corrections, rebased from the source's map
  -- onto the target's merged map as decide_product_revision rebases: an
  -- allergen the correction left as it was takes the target's value, one it
  -- changes keeps its own. One that then changes nothing is not moved.
  select coalesce(jsonb_agg(jsonb_build_object('id', m.id, 'allergens', m.allergens,
           'credible', m.credible) order by m.created_at, m.id), '[]'::jsonb)
    into v_moves
    from (
      select r.id, r.created_at,
             public.revision_is_credible_allergen_correction(r.id) as credible,
             (select jsonb_object_agg(e.key,
                       case when e.value = v_source_map -> e.key
                            then coalesce(v_merged_map -> e.key, e.value)
                            else e.value end)
                from jsonb_each(r.changes -> 'allergens') as e) as allergens
        from public.product_revisions r
        where r.product_id = s.id and r.kind = 'edit' and r.state = 'pending' and r.changes ? 'allergens'
    ) m
    where m.allergens <> v_merged_map;
  v_moved := jsonb_array_length(v_moves);
  v_credible_moved := exists (
    select 1 from jsonb_array_elements(v_moves) as x where (x.value ->> 'credible')::boolean);

  -- The target's status after the merge. An allergen it gains was never
  -- checked on it: a checked target becomes unchecked with a re-check.
  -- Otherwise a checked target is under_review while a credible allergen
  -- correction is pending on it (its own or a moved one).
  v_was_checked := t.status in ('checked', 'under_review');
  v_recheck := v_raise and v_was_checked;
  v_target_status := case
    when v_recheck or not v_was_checked then 'unchecked'
    when v_credible_moved or exists (
           select 1 from public.product_revisions r
           where r.product_id = t.id and r.state = 'pending'
             and public.revision_is_credible_allergen_correction(r.id)) then 'under_review'
    else 'checked' end;

  v_before := jsonb_build_object(
    'source', jsonb_build_object('is_archived', s.is_archived, 'merged_into', s.merged_into,
      'status', s.status, 'verified', s.verified, 'barcode', s.barcode),
    'target', jsonb_build_object('barcode', t.barcode, 'status', t.status,
      'verified', t.verified));
  v_after := jsonb_build_object(
    'source', jsonb_build_object('is_archived', true, 'merged_into', t.id,
      'status', 'unchecked', 'verified', false,
      'barcode', case when v_move_barcode then null else s.barcode end),
    'target', jsonb_build_object('barcode', coalesce(t.barcode, s.barcode),
      'status', v_target_status, 'verified', v_target_status = 'checked'));
  select count(*) into v_favorites from public.favorites f where f.product_id = s.id;
  select count(*) - v_moved into v_superseded from public.product_revisions r
    where r.product_id = s.id and r.state = 'pending';

  -- The target's merge_target revision: what changed on it.
  select coalesce(jsonb_object_agg(e.key, e.value), '{}'::jsonb)
    into v_target_changes
    from jsonb_each(v_after -> 'target') as e
    where e.value is distinct from v_before -> 'target' -> e.key;
  select coalesce(jsonb_object_agg(k, v_before -> 'target' -> k), '{}'::jsonb)
    into v_target_previous
    from jsonb_object_keys(v_target_changes) as k;
  if v_raise then
    v_target_changes := v_target_changes || jsonb_build_object('allergens', v_merged_map);
    v_target_previous := v_target_previous || jsonb_build_object('allergens', v_target_map);
  end if;

  if v_apply then
    update public.products
      set is_archived = true, merged_into = t.id, status = 'unchecked', verified = false,
          barcode = case when v_move_barcode then null else barcode end
      where id = s.id;
    if v_move_barcode then
      update public.products set barcode = s.barcode where id = t.id;
    end if;
    if v_raise then
      delete from public.product_allergens pa where pa.product_id = t.id;
      insert into public.product_allergens (product_id, allergen_id, severity)
        select t.id, e.key::uuid, e.value from jsonb_each_text(v_merged_map) as e
        where e.value in ('contains', 'may_contain');
      -- The target's own pending allergen edits, before the moved ones join
      -- them (those are already rebased onto v_merged_map).
      perform public.rebase_pending_allergen_edits(t.id, v_target_map);
    end if;
    update public.product_revisions r
      set product_id = t.id, changes = jsonb_build_object('allergens', x.value -> 'allergens')
      from jsonb_array_elements(v_moves) as x
      where r.id = (x.value ->> 'id')::uuid;
    -- No chains: products merged into the source now point to the target.
    update public.products set merged_into = t.id where merged_into = s.id;
    insert into public.favorites (user_id, product_id, created_at)
      select f.user_id, t.id, f.created_at from public.favorites f where f.product_id = s.id
      on conflict (user_id, product_id) do nothing;
    delete from public.favorites f where f.product_id = s.id;
    -- An archived product takes no votes, so its other pending revisions are
    -- closed.
    update public.product_revisions r set state = 'superseded', decided_at = now()
      where r.product_id = s.id and r.state = 'pending';
    if v_recheck then
      update public.products set status = 'unchecked', verified = false where id = t.id;
      perform public.open_recheck_revision(t.id, 'בדיקה חוזרת: מוצר כפול מוזג לתוכו');
    else
      perform public.sync_product_check_status(t.id, false);
    end if;
    if v_target_changes <> '{}'::jsonb then
      perform public.record_moderation_revision(t.id, 'merge_target', v_target_changes,
        v_target_previous, p_note);
    end if;
    perform public.record_moderation_revision(s.id, 'merge', v_after -> 'source',
      v_before -> 'source', p_note);
  end if;

  return jsonb_build_object('action', 'merge', 'product_id', s.id, 'name_he', s.name_he,
    'target_id', t.id, 'target_name_he', t.name_he, 'changed', true, 'applied', v_apply,
    'barcode_moved', v_move_barcode, 'favorites_moved', v_favorites,
    'revisions_superseded', v_superseded, 'corrections_moved', v_moved,
    'recheck', v_recheck, 'allergen_differences', v_differences,
    'before', v_before, 'after', v_after);
end;
$$;

revoke execute on function public.admin_merge_products(uuid, uuid, text, boolean) from public, anon, authenticated;
grant execute on function public.admin_merge_products(uuid, uuid, text, boolean) to service_role;

notify pgrst, 'reload schema';
