-- Issue #701: catalog text search by product name and brand name.
--
-- search_products returns the non-archived products whose name and brand
-- name, joined by one space, contain every whitespace-separated word of
-- p_query, ignoring upper and lower case. Words may come in any order and may
-- be split between the name and the brand. strpos compares plain text, so %,
-- _ and \ in the query are ordinary characters (no LIKE pattern is built).
-- An empty or blank query returns every non-archived product.
--
-- SECURITY INVOKER (the default): the caller's RLS applies (products and
-- brands are public read). The client pages and orders the result through
-- PostgREST (order=name_he,id; offset/limit) and embeds brands(name_he),
-- which needs the setof public.products return type. A barcode typed in the
-- search field never reaches this function: the app looks it up like a scan.
-- create or replace + grant are idempotent, so this migration can run again.
create or replace function public.search_products(p_query text)
returns setof public.products
language sql
stable
set search_path = ''
as $$
  select p.*
  from public.products as p
  left join public.brands as b on b.id = p.brand_id
  where not p.is_archived
    and not exists (
      select 1
      from regexp_split_to_table(lower(btrim(coalesce(p_query, ''))), '\s+') as w(word)
      where w.word <> ''
        and strpos(lower(p.name_he || ' ' || coalesce(b.name_he, '')), w.word) = 0
    );
$$;

grant execute on function public.search_products(text) to anon, authenticated;

notify pgrst, 'reload schema';
