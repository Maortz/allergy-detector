-- Issue #732: a zero-padded EAN-8 is canonicalised to its 8 digits.
--
-- A 12-, 13- or 14-digit code that is an EAN-8 padded with zeros (a 13-digit
-- form starting with 00000, a range GS1 keeps for GTIN-8) has the same check
-- digit as the EAN-8, so canonical_barcode now returns the 8 digits.
-- is_in_store_barcode (#700) then refuses a padded RCN-8 (0000020000004) with
-- BC002, and a padded EAN-8 is the same product as the 8-digit code.
-- Existing rows are not rewritten.
--
-- Idempotent: a create or replace and a revoke. Kept in sync with
-- supabase/schema.sql and the app's Gtin.canonical (app/lib/utils/gtin.dart).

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
    v_code := '0' || v_code;
  elsif v_len = 14 and left(v_code, 1) = '0' then
    v_code := substr(v_code, 2);
  end if;
  -- A 13-digit form that starts with 00000 is an EAN-8 padded with zeros (GS1 keeps that range for GTIN-8): keep its 8 digits (issue #732).
  if length(v_code) = 13 and left(v_code, 5) = '00000' then
    return substr(v_code, 6);
  end if;
  return v_code;
end;
$$;

revoke execute on function public.canonical_barcode(text) from public, anon, authenticated;
