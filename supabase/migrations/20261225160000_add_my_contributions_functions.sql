-- Issue #650: the caller's own contributions and votes
-- (docs/superpowers/specs/2026-12-24-community-verification-design.md, 4.2/4.3).
--
-- "היסטוריית תרומות" (contribution history) and "ביקורות שלי" (my reviews)
-- now read product_revisions and revision_votes (#645/#646) instead of
-- pending_reviews.
--
--   my_contributions()  every revision the caller proposed, newest first,
--     with what a waiting one still needs.
--   my_votes()          the caller's votes on other people's revisions,
--     newest first. The proposer's own confirmation of their revision is
--     left out: that revision is a contribution, not a review.
--
-- SECURITY DEFINER because clients cannot read proposer_id (column grant,
-- #645), so the own-rows filter has to run here, on the server. Neither
-- function returns a user id. search_path is pinned to '' and every object
-- is schema-qualified.
--
-- has_barcode / has_label_photo are the values of the product after the
-- revision's changes, as in revision_result_complete. trusted_confirmations
-- counts only the confirmations that can decide the revision (trusted
-- accounts, is_trusted_account).
--
-- Idempotent (create or replace, revoke before grant). Kept in sync with
-- supabase/schema.sql.

create or replace function public.my_contributions()
returns table (
  revision_id uuid,
  product_id uuid,
  kind text,
  state text,
  created_at timestamptz,
  product_name_he text,
  brand_name_he text,
  image_url text,
  has_barcode boolean,
  has_label_photo boolean,
  trusted_confirmations integer
)
language sql
stable
security definer set search_path = ''
as $$
  select
    r.id,
    r.product_id,
    r.kind,
    r.state,
    r.created_at,
    p.name_he,
    b.name_he,
    p.image_url,
    nullif(btrim(case when r.changes ? 'barcode'
                      then r.changes ->> 'barcode'
                      else p.barcode end), '') is not null,
    nullif(btrim(case when r.changes ? 'label_photo_path'
                      then r.changes ->> 'label_photo_path'
                      else p.label_photo_path end), '') is not null,
    (select count(*) from public.revision_votes v
      where v.revision_id = r.id and v.vote = 'confirm'
        and public.is_trusted_account(v.voter_id))::integer
  from public.product_revisions r
  join public.products p on p.id = r.product_id
  left join public.brands b on b.id = p.brand_id
  where auth.uid() is not null
    and r.proposer_id = auth.uid()
  order by r.created_at desc, r.id desc;
$$;

revoke execute on function public.my_contributions() from public, anon;
grant execute on function public.my_contributions() to authenticated;

create or replace function public.my_votes()
returns table (
  vote_id uuid,
  revision_id uuid,
  product_id uuid,
  kind text,
  revision_state text,
  vote text,
  reason text,
  voted_at timestamptz,
  product_name_he text,
  brand_name_he text,
  image_url text
)
language sql
stable
security definer set search_path = ''
as $$
  select
    v.id,
    r.id,
    r.product_id,
    r.kind,
    r.state,
    v.vote,
    v.reason,
    v.created_at,
    p.name_he,
    b.name_he,
    p.image_url
  from public.revision_votes v
  join public.product_revisions r on r.id = v.revision_id
  join public.products p on p.id = r.product_id
  left join public.brands b on b.id = p.brand_id
  where auth.uid() is not null
    and v.voter_id = auth.uid()
    and r.proposer_id is distinct from auth.uid()
  order by v.created_at desc, v.id desc;
$$;

revoke execute on function public.my_votes() from public, anon;
grant execute on function public.my_votes() to authenticated;
