-- Issue #700: 8-digit store codes are refused like the 13-digit ones.
--
-- An 8-digit code that starts with 0 or 2 (RCN-8, GS1 General Specifications
-- 2.1.6.1) is a number a company assigns for use inside it, so another shop
-- can use it for a different product. is_in_store_barcode (migration
-- 20261225150000_validate_product_barcodes.sql, #679) now covers it, so
-- add_product_with_allergens and propose_product_correction refuse it with
-- BC002. A scanned UPC-E reaches the server already expanded to its 13-digit
-- UPC-A form (00... / 01...), so it stays accepted. Existing rows are not
-- rewritten.
--
-- Idempotent: a create or replace and a revoke. Kept in sync with
-- supabase/schema.sql and the app's Gtin.isInStore (app/lib/utils/gtin.dart).

create or replace function public.is_in_store_barcode(p_canonical text)
returns boolean
language sql
immutable
set search_path = ''
as $$
  select coalesce(
    (length(p_canonical) = 13
      and (left(p_canonical, 1) = '2' or left(p_canonical, 2) in ('02', '04')))
    or (length(p_canonical) = 8 and left(p_canonical, 1) in ('0', '2')),
    false
  );
$$;

revoke execute on function public.is_in_store_barcode(text) from public, anon, authenticated;
