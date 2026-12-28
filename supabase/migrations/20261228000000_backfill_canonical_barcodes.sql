-- Issue #714: product barcodes stored before #679 take the canonical form.
--
-- Since #679 (migration 20261225150000_validate_product_barcodes.sql) every
-- lookup, add and correction uses the canonical form of a barcode
-- (public.canonical_barcode): a 12-digit UPC-A gains a leading zero, a
-- 14-digit code that starts with 0 loses it, and an invalid code is refused.
-- Rows stored before #679 were not rewritten, so a UPC-A row is not found by
-- the 13-digit lookup, and the duplicate checks (the unique products.barcode
-- in add_product_with_allergens, o.barcode = <canonical> in
-- propose_product_correction) let the same product in a second time.
--
-- One DO block, in this order:
--   1. The three seed.sql demo products (c0000000-...-01..03) get the valid
--      EAN-13 barcodes seed.sql now has, when they still hold the old
--      8-digit ones (72900001..3, wrong check digit) and no other product
--      has the new one.
--   2. A blank barcode (empty or only spaces) becomes null, as
--      add_product_with_allergens stores it.
--   3. Every barcode becomes canonical_barcode(barcode) when that is not
--      null, differs, and no other product has the same canonical form.
--   4. One WARNING per product that keeps a barcode an admin must look at:
--      not a valid product barcode, an in-store code (is_in_store_barcode),
--      or the same product barcode as other products (decide which one
--      stays, e.g. scripts/moderate.dart merge). Nothing is deleted. A
--      NOTICE gives the counts.
--
-- Idempotent: a second run changes nothing and reports the same products,
-- so running this DO block again (SQL Editor) lists them again. No objects
-- are created. supabase/schema.sql builds an empty database, where there is
-- nothing to rewrite; it only notes the rule on products.barcode.

do $$
declare
  v_seed integer;
  v_blank integer;
  v_rewritten integer;
  v_reported integer := 0;
  r record;
begin
  lock table public.products in share row exclusive mode;

  -- 1. The old seed.sql barcodes.
  update public.products p
     set barcode = s.new_barcode
    from (values
      ('c0000000-0000-0000-0000-000000000001'::uuid, '72900001', '7290000000015'),
      ('c0000000-0000-0000-0000-000000000002'::uuid, '72900002', '7290000000022'),
      ('c0000000-0000-0000-0000-000000000003'::uuid, '72900003', '7290000000039')
    ) as s(id, old_barcode, new_barcode)
   where p.id = s.id
     and p.barcode = s.old_barcode
     and not exists (select 1 from public.products o where o.barcode = s.new_barcode);
  get diagnostics v_seed = row_count;

  -- 2. Blank is no barcode.
  update public.products set barcode = null where barcode is not null and btrim(barcode) = '';
  get diagnostics v_blank = row_count;

  -- 3. The canonical form, unless another product shares it (same > 1): the
  -- unique index would refuse it, and an admin decides which one stays.
  update public.products p
     set barcode = k.canonical
    from (
      select id, barcode, canonical,
             case when canonical is null then 1 else count(*) over (partition by canonical) end as same
        from (
          select id, barcode, public.canonical_barcode(barcode) as canonical
            from public.products
           where barcode is not null
        ) b
    ) k
   where p.id = k.id
     and k.canonical is not null and k.canonical <> k.barcode and k.same = 1;
  get diagnostics v_rewritten = row_count;

  -- 4. What is left for an admin. Reported, never deleted.
  for r in
    select k.id, k.name_he, k.barcode,
           array_to_string(array_remove(array[
             case when k.canonical is null then 'not a valid product barcode' end,
             case when public.is_in_store_barcode(k.canonical) then 'an in-store code' end,
             case when k.same > 1 then 'the same product barcode as product(s) ' || (
               select string_agg(o.id::text, ', ' order by o.id)
                 from public.products o
                where o.barcode is not null and o.id <> k.id
                  and public.canonical_barcode(o.barcode) = k.canonical
             ) end
           ], null), '; ') as problem
      from (
        select id, name_he, barcode, canonical,
               case when canonical is null then 1 else count(*) over (partition by canonical) end as same
          from (
            select id, name_he, barcode, public.canonical_barcode(barcode) as canonical
              from public.products
             where barcode is not null
          ) b
      ) k
     where k.canonical is null
        or public.is_in_store_barcode(k.canonical)
        or k.same > 1
     order by k.canonical nulls first, k.barcode
  loop
    v_reported := v_reported + 1;
    raise warning 'barcode backfill (#714): product % (%) keeps barcode "%": %',
      r.id, r.name_he, r.barcode, r.problem;
  end loop;

  raise notice 'barcode backfill (#714): % seed barcode(s) fixed, % blank set to null, % rewritten to the canonical form, % product(s) to review',
    v_seed, v_blank, v_rewritten, v_reported;
end;
$$;
