-- Issue #607: row level security on feedback_reports.
--
-- feedback_reports had no RLS, and Supabase's default grants give anon and
-- authenticated SELECT, INSERT, UPDATE and DELETE on it. Anyone holding the
-- public anon key (it ships in the web bundle) could read, rewrite and delete
-- every product report, without a session.
--
-- With RLS on:
--   - insert: anon and authenticated may file a report (every install signs
--     in anonymously, which is the authenticated role; anon covers a client
--     without a session). FeedbackService inserts without asking for the row
--     back (no `Prefer: return=representation`), so the insert needs no select
--     policy;
--   - select / update / delete: admins only (public.is_admin(), issue #449),
--     like the brands_admin_* policies.
-- The service role (seed-e2e, admin scripts, the E2E harness client) and the
-- dashboard's Table Editor / SQL editor bypass RLS: moderators triage as
-- before (docs/admin/moderation-guide.md).
--
-- Known gap, ported to #613: the insert policy is `with check (true)` and
-- anon / authenticated keep the default all-column INSERT grant, so a client
-- can still set resolved, submitted_at and id on a new report. Issue #607
-- allowed `with check (true)`; restricting the inserted columns is #613.
--
-- Idempotent: safe to re-run in the SQL Editor.

alter table public.feedback_reports enable row level security;

drop policy if exists "feedback_reports_public_insert" on public.feedback_reports;
create policy "feedback_reports_public_insert" on public.feedback_reports
  for insert to anon, authenticated with check (true);

drop policy if exists "feedback_reports_admin_select" on public.feedback_reports;
create policy "feedback_reports_admin_select" on public.feedback_reports
  for select using (public.is_admin());

drop policy if exists "feedback_reports_admin_update" on public.feedback_reports;
create policy "feedback_reports_admin_update" on public.feedback_reports
  for update using (public.is_admin()) with check (public.is_admin());

drop policy if exists "feedback_reports_admin_delete" on public.feedback_reports;
create policy "feedback_reports_admin_delete" on public.feedback_reports
  for delete using (public.is_admin());
