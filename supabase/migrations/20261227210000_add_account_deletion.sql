-- Issue #654: delete my account from inside the app
-- (docs/superpowers/specs/2026-12-24-community-verification-design.md, B10).
--
--   1. product_revisions.credible_at: when a pending allergen correction was
--      first seen to be credible. sync_product_check_status stores it, and
--      revision_is_credible_allergen_correction counts a stored correction
--      as credible until it is accepted, rejected or superseded. Before this,
--      credibility was worked out again on every sync from the proposer's
--      trust and the registered supporters. Deleting one of those accounts,
--      or a founder revoke, made the correction stop counting, and the next
--      sync of the product for any reason turned it green while the allergen
--      report was still open (issue #654 comments).
--   2. keep_credible_corrections_of (internal): stores credible_at for the
--      pending allergen corrections an account proposed or confirmed, and
--      syncs those products, under the product row lock. The two triggers
--      below call it while the account still counts, so a correction that
--      became credible without a sync (e.g. a founder grant after the
--      proposal) is kept too.
--   3. on_auth_user_deleted (before delete on auth.users, whatever deletes
--      the user: this function, the dashboard, the anonymous purge) calls 2,
--      then clears the user id from pending_reviews, whose contributor_id and
--      reviewer_id have no foreign key.
--   4. profiles_trust_lost_keeps_corrections (before an update that ends the
--      account's trusted status: founder revoke, a lower reputation, admin
--      removed) calls 2 before the change.
--   5. delete_my_account() (EXECUTE for authenticated only) deletes the
--      caller's auth user and only the caller's: it takes no argument. The
--      profile (with its email), favorites, reviews, identities and sessions
--      go with it (on delete cascade); product revisions and votes stay, with
--      the user id set to null. It also deletes the auth rows that hold the
--      id or the email without a foreign key: the account's entries in the
--      auth audit log, its sign-in flows and refresh tokens. An account that
--      is already gone is not an error, so a retry after a lost answer
--      succeeds. One transaction: a failure deletes nothing.
--
-- Errors: 42501 no session.
--
-- Idempotent: add column if not exists, create or replace, drop trigger if
-- exists, revoke before grant, a backfill that skips stored rows. Kept in
-- sync with supabase/schema.sql.

-- 1. Data ----------------------------------------------------------------------

alter table public.product_revisions add column if not exists credible_at timestamptz;

-- 2. Credible allergen corrections stay credible -------------------------------

-- An 'edit' that changes allergens and is proposed by a trusted account or
-- confirmed by two registered (non-anonymous) accounts, the proposer's own
-- confirmation included, or that was credible once (credible_at, #654). The
-- caller checks that the revision is pending.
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
        r.credible_at is not null
        or public.is_trusted_account(r.proposer_id)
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
-- set on acceptance only. First stores credible_at on every pending
-- correction that is credible now (#654). Returns the new status.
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
  update public.product_revisions r
    set credible_at = now()
    where r.product_id = p_product_id
      and r.state = 'pending'
      and r.credible_at is null
      and public.revision_is_credible_allergen_correction(r.id);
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

-- Stores credible_at for every pending allergen correction p_user_id proposed
-- or confirmed that is credible now, and syncs those products, one product
-- row lock at a time in id order. Called just before the account stops
-- counting (deleted, or no longer trusted).
create or replace function public.keep_credible_corrections_of(p_user_id uuid)
returns void
language plpgsql
set search_path = ''
as $$
declare
  v_product_id uuid;
begin
  for v_product_id in
    select r.product_id
      from public.product_revisions r
      where r.state = 'pending'
        and r.kind = 'edit'
        and r.changes ? 'allergens'
        and r.credible_at is null
        and (
          r.proposer_id = p_user_id
          or exists (
            select 1 from public.revision_votes v
            where v.revision_id = r.id
              and v.voter_id = p_user_id
              and v.vote = 'confirm'
          )
        )
      group by r.product_id
      order by r.product_id
  loop
    -- One decision at a time per product (design 4.3, rule 6).
    perform 1 from public.products p where p.id = v_product_id for update;
    perform public.sync_product_check_status(v_product_id, false);
  end loop;
end;
$$;

revoke execute on function public.revision_is_credible_allergen_correction(uuid) from public, anon, authenticated;
revoke execute on function public.sync_product_check_status(uuid, boolean) from public, anon, authenticated;
revoke execute on function public.keep_credible_corrections_of(uuid) from public, anon, authenticated;

-- Corrections that are credible today are stored now. A re-run changes
-- nothing.
update public.product_revisions r
  set credible_at = now()
  where r.state = 'pending'
    and r.credible_at is null
    and public.revision_is_credible_allergen_correction(r.id);

-- 3. Deleting an auth user -----------------------------------------------------

-- Before any auth user is deleted: keep its credible corrections credible,
-- and unlink it from pending_reviews (no foreign key there).
create or replace function public.handle_deleted_user()
returns trigger
language plpgsql
security definer set search_path = ''
as $$
begin
  perform public.keep_credible_corrections_of(old.id);
  update public.pending_reviews set contributor_id = null where contributor_id = old.id;
  update public.pending_reviews set reviewer_id = null where reviewer_id = old.id;
  return old;
end;
$$;

revoke execute on function public.handle_deleted_user() from public, anon, authenticated;

drop trigger if exists on_auth_user_deleted on auth.users;
create trigger on_auth_user_deleted
  before delete on auth.users
  for each row execute function public.handle_deleted_user();

-- 4. Losing trusted status -----------------------------------------------------

-- Before the update that ends the account's trust: keep its credible
-- corrections credible. The profile row still holds the old values here.
create or replace function public.handle_trust_lost()
returns trigger
language plpgsql
security definer set search_path = ''
as $$
begin
  perform public.keep_credible_corrections_of(old.id);
  return new;
end;
$$;

revoke execute on function public.handle_trust_lost() from public, anon, authenticated;

drop trigger if exists profiles_trust_lost_keeps_corrections on public.profiles;
create trigger profiles_trust_lost_keeps_corrections
  before update of reputation, is_admin on public.profiles
  for each row
  when ((old.reputation >= 100 or old.is_admin)
        and not (new.reputation >= 100 or new.is_admin))
  execute function public.handle_trust_lost();

-- 5. delete_my_account ---------------------------------------------------------

-- Deletes the calling account. No argument, so nobody can name another one.
create or replace function public.delete_my_account()
returns void
language plpgsql
security definer set search_path = ''
as $$
declare
  caller_id uuid := auth.uid();
begin
  if caller_id is null then
    raise exception 'delete_my_account requires a signed-in session'
      using errcode = '42501';
  end if;
  -- Auth rows that keep the id or the email without a foreign key: the
  -- account's sign-in log entries (actor_id, actor_username), sign-in flows
  -- and refresh tokens.
  delete from auth.audit_log_entries a where a.payload ->> 'actor_id' = caller_id::text;
  delete from auth.flow_state f where f.user_id = caller_id;
  delete from auth.refresh_tokens t where t.user_id = caller_id::text;
  delete from auth.users u where u.id = caller_id;
end;
$$;

revoke execute on function public.delete_my_account() from public, anon;
grant execute on function public.delete_my_account() to authenticated;

notify pgrst, 'reload schema';
