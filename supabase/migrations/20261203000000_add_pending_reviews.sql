-- Issue #421 — bring `migrations/` in line with `schema.sql` for the community
-- peer-review queue (issue #54 / CR11).
--
-- `schema.sql` defines the `pending_review_status` enum, the `pending_reviews`
-- table, its two indexes, and its three RLS policies, but none of these were
-- ever added to a migration. A database built from `migrations/` alone
-- (`supabase start` / `supabase db reset` / `supabase db push`) therefore has no
-- `pending_reviews` table, and PostgREST answers every Community-tab read with
-- PGRST205 ("Could not find the table 'public.pending_reviews' in the schema
-- cache"). This migration closes that gap. Kept in sync with
-- `schema.sql` (the "Community peer-review queue" block).
--
-- Backs `CommunityReviewScreen` + `CommunityReviewController`. Each row is a
-- community-contributed allergen report for an existing product, awaiting a
-- reviewer's approve/reject decision. `allergen_reports` is a JSONB array of
-- `{ "allergen_id": uuid, "status": 'contains' | 'may_contain' | 'absent' }`
-- objects, stored denormalised because it is always read/written as one opaque
-- blob alongside the review and never queried by allergen.
--
-- All statements are idempotent (guarded `create type` / `create table if not
-- exists` / `create index if not exists` / guarded `create policy`) so
-- re-applying — or applying on a DB already built from `schema.sql`, or one
-- hand-patched with the schema.sql block as the issue's workaround describes —
-- is a no-op.

-- 1. Review status enum. `create type` has no `if not exists`, so guard it.
do $$
begin
  if to_regtype('public.pending_review_status') is null then
    create type public.pending_review_status as enum ('pending', 'approved', 'rejected');
  end if;
end
$$;

-- 2. The review queue table.
create table if not exists pending_reviews (
  id uuid primary key default uuid_generate_v4(),
  product_id uuid not null references products(id) on delete cascade,
  contributor_id uuid,
  allergen_reports jsonb not null default '[]'::jsonb,
  contributor_note text,
  status pending_review_status not null default 'pending',
  rejection_reason text,
  reviewer_id uuid,
  created_at timestamptz not null default now(),
  reviewed_at timestamptz
);

-- 3. Indexes: the queue is read `where status = 'pending' order by created_at`
--    (CommunityReviewController.fetchPending), and per-contributor by
--    MyReviewsService.
create index if not exists idx_pending_reviews_status on pending_reviews(status, created_at);
create index if not exists idx_pending_reviews_contributor on pending_reviews(contributor_id);

-- 4. RLS. No auth in the MVP (allergen profiles live client-side), so RLS is
--    opened up to the anon/authenticated roles the app actually uses. The
--    policies are defined now so the table is ready to tighten to `auth.uid()`
--    ownership once auth lands — see issue #54. `enable row level security` is
--    itself idempotent; `create policy` has no `if not exists`, so guard each.
alter table pending_reviews enable row level security;

do $$
begin
  if not exists (
    select 1 from pg_policies
    where schemaname = 'public' and tablename = 'pending_reviews'
      and policyname = 'pending_reviews readable'
  ) then
    execute 'create policy "pending_reviews readable"
      on pending_reviews for select
      using (true)';
  end if;

  if not exists (
    select 1 from pg_policies
    where schemaname = 'public' and tablename = 'pending_reviews'
      and policyname = 'pending_reviews insertable'
  ) then
    execute 'create policy "pending_reviews insertable"
      on pending_reviews for insert
      with check (true)';
  end if;

  if not exists (
    select 1 from pg_policies
    where schemaname = 'public' and tablename = 'pending_reviews'
      and policyname = 'pending_reviews updatable'
  ) then
    execute 'create policy "pending_reviews updatable"
      on pending_reviews for update
      using (true)
      with check (true)';
  end if;
end
$$;
