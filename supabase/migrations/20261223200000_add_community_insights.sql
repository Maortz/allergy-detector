-- Issue #614: the community_insights table behind the community hub insight
-- cards ("טיפ השבוע" and "דיון פעיל", community-hub.md §4.6 / §6.2).
--
-- One row per published card. The hub shows the newest row per type, so the
-- index is (type, published_at desc). target_url is the §6.1 targetUrl; it
-- stays unused while the cards are non-tappable (community-hub.md §7.2).
--
-- RLS: anyone (anon, and the anonymous `authenticated` session every install
-- has) may read. There is no insert, update or delete policy, so client roles
-- cannot write: rows are written with the service role (SQL Editor, admin
-- scripts), which bypasses RLS.
--
-- Kept in sync with schema.sql (the "Community insight cards" block).
-- Idempotent: safe to re-run in the SQL Editor, and a no-op on a database
-- built from schema.sql.

create table if not exists public.community_insights (
  id uuid primary key default gen_random_uuid(),
  type text not null check (type in ('weekly_tip', 'active_discussion')),
  title text not null,
  body text not null,
  target_url text,
  published_at timestamptz not null default now()
);

create index if not exists idx_community_insights_type_published
  on public.community_insights (type, published_at desc);

alter table public.community_insights enable row level security;

drop policy if exists "community_insights_public_read" on public.community_insights;
create policy "community_insights_public_read" on public.community_insights
  for select to anon, authenticated using (true);

-- PostgREST caches the schema; reload it so the new table is served at once.
notify pgrst, 'reload schema';
