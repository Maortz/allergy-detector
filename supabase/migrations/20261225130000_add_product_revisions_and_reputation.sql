-- Issue #645: community verification, tables and access rules
-- (docs/superpowers/specs/2026-12-24-community-verification-design.md, 4.2).
--
-- Structure and access rules only. The functions that submit, correct, vote
-- and apply revisions come in #646. Until then only the service role writes
-- the two new tables, and the pending_reviews flow keeps working unchanged
-- (#626 removes it):
--   1. products gains its check status and the identity columns of D8.
--      verified stays equal to status = 'checked': rows verified today become
--      checked here, and the #646 functions write both. The old client
--      approval (grant update (verified), CommunityReviewController) writes
--      only verified until #626, so status can lag behind it for a product
--      approved that way.
--   2. profiles gains reputation and is_founder. guard_profiles_trust freezes
--      both for the client roles on insert and update.
--   3. is_trusted_reviewer(): reputation of at least 100, or an admin (4.3).
--   4. product_revisions (replaces pending_reviews in #626) and
--      revision_votes. Clients cannot insert, update or delete either. Anyone
--      may read revisions except proposer_id; a signed-in user reads only
--      their own votes. Deleting an auth user keeps its revisions and votes
--      with the user id set to null.
--
-- Idempotent: safe to re-run in the SQL Editor (if not exists, or replace,
-- drop ... if exists, a guarded backfill, revoke before grant).

-- 1. products ---------------------------------------------------------------

alter table public.products
  add column if not exists status text not null default 'unchecked'
    constraint products_status_check
    check (status in ('unchecked', 'checked', 'under_review'));
alter table public.products add column if not exists checked_at timestamptz;
alter table public.products add column if not exists label_photo_path text;
alter table public.products
  add column if not exists merged_into uuid
    references public.products(id) on delete set null;
alter table public.products
  add column if not exists is_discontinued boolean not null default false;
alter table public.products
  add column if not exists country_of_manufacture text;
alter table public.products add column if not exists manufacturer_name text;
alter table public.products add column if not exists importer_name text;

-- Rows verified today become checked. When they were checked was never
-- recorded, so checked_at stays null. A re-run changes nothing.
update public.products
  set status = 'checked'
  where verified and status = 'unchecked';

-- 2. profiles ---------------------------------------------------------------

alter table public.profiles
  add column if not exists reputation integer not null default 0;
alter table public.profiles
  add column if not exists is_founder boolean not null default false;

-- Freezes reputation and is_founder for the client roles: a client write
-- (PostgREST as anon or authenticated) keeps the stored values on update and
-- the column defaults on insert, whatever it sends, like is_admin.
-- Unlike guard_profiles_is_admin it keys on current_user, not on the JWT
-- role: a SECURITY DEFINER function owned by postgres (the #646 / #662
-- verification functions) runs as its owner and may change reputation for
-- the caller, while a direct client write cannot. The service role, the SQL
-- Editor and migrations are not client roles. SECURITY INVOKER on purpose:
-- as SECURITY DEFINER, current_user would always be the owner.
create or replace function public.guard_profiles_trust()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if current_user in ('anon', 'authenticated') then
    if tg_op = 'INSERT' then
      new.reputation := 0;
      new.is_founder := false;
    else
      new.reputation := old.reputation;
      new.is_founder := old.is_founder;
    end if;
  end if;
  return new;
end;
$$;

drop trigger if exists profiles_guard_trust on public.profiles;
create trigger profiles_guard_trust
  before insert or update on public.profiles
  for each row execute function public.guard_profiles_trust();

-- 3. is_trusted_reviewer() --------------------------------------------------

-- True when the calling auth.uid() has a reputation of at least 100 or is an
-- admin (design 4.3; founders start at 500). Same shape as is_admin():
-- SECURITY DEFINER so the profiles owner-RLS does not block the lookup,
-- search_path pinned to '' with every name schema-qualified, STABLE.
create or replace function public.is_trusted_reviewer()
returns boolean
language sql
stable
security definer set search_path = ''
as $$
  select exists (
    select 1 from public.profiles
    where id = auth.uid()
      and (reputation >= 100 or is_admin = true)
  );
$$;

grant execute on function public.is_trusted_reviewer() to anon, authenticated;

-- 4. product_revisions and revision_votes -----------------------------------

create table if not exists public.product_revisions (
  id uuid primary key default gen_random_uuid(),
  product_id uuid not null references public.products(id) on delete cascade,
  kind text not null constraint product_revisions_kind_check check (kind in ('create', 'edit')),
  changes jsonb not null default '{}'::jsonb constraint product_revisions_changes_check check (jsonb_typeof(changes) = 'object'),
  previous jsonb constraint product_revisions_previous_check check (jsonb_typeof(previous) = 'object'),
  reasons text[] not null default '{}',
  note text,
  proposer_id uuid references auth.users(id) on delete set null,
  state text not null default 'pending' constraint product_revisions_state_check check (state in ('pending', 'accepted', 'rejected', 'superseded')),
  created_at timestamptz not null default now(),
  decided_at timestamptz,
  constraint product_revisions_decided_check check ((state = 'pending') = (decided_at is null))
);

create unique index if not exists product_revisions_one_pending_create
  on public.product_revisions (product_id)
  where kind = 'create' and state = 'pending';
create index if not exists idx_product_revisions_product
  on public.product_revisions (product_id, created_at desc);
create index if not exists idx_product_revisions_state
  on public.product_revisions (state, created_at);
create index if not exists idx_product_revisions_proposer
  on public.product_revisions (proposer_id);

create table if not exists public.revision_votes (
  id uuid primary key default gen_random_uuid(),
  revision_id uuid not null references public.product_revisions(id) on delete cascade,
  voter_id uuid references auth.users(id) on delete set null,
  vote text not null constraint revision_votes_vote_check check (vote in ('confirm', 'reject')),
  reason text,
  via_scan boolean not null default false,
  created_at timestamptz not null default now(),
  constraint revision_votes_one_per_account unique (revision_id, voter_id)
);

create index if not exists idx_revision_votes_voter
  on public.revision_votes (voter_id);

alter table public.product_revisions enable row level security;
alter table public.revision_votes enable row level security;

drop policy if exists "product_revisions_public_read" on public.product_revisions;
create policy "product_revisions_public_read" on public.product_revisions
  for select to anon, authenticated using (true);

drop policy if exists "revision_votes_self_read" on public.revision_votes;
create policy "revision_votes_self_read" on public.revision_votes
  for select to authenticated using (voter_id = (select auth.uid()));

-- RLS has no write policy for either table, and the client roles lose every
-- privilege but select, so a write fails with 42501 before RLS. proposer_id
-- is withheld by a column grant: a column added later is not readable by
-- clients until it is added here.
revoke all on table public.product_revisions from anon, authenticated;
grant select (id, product_id, kind, changes, previous, reasons, note, state, created_at, decided_at)
  on table public.product_revisions to anon, authenticated;

revoke all on table public.revision_votes from anon, authenticated;
grant select on table public.revision_votes to authenticated;
