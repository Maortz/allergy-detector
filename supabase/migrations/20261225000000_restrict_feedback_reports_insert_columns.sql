-- Issue #613: clients may set only the report's own columns.
--
-- The #607 insert policy is `with check (true)`, and anon / authenticated held
-- the default all-column INSERT grant on feedback_reports. Anyone with the
-- public anon key could therefore file a report with resolved = true (hidden
-- from the moderators' `resolved = false` filter), any submitted_at (a
-- far-future date pins it to the top of "newest first") or an id of their
-- choosing. This closes the "Known gap" noted in
-- 20261223100000_enable_feedback_reports_rls.sql.
--
-- RLS cannot restrict columns, so a column grant does (like
-- `grant update (verified)` on products). The four columns are exactly what
-- FeedbackService sends; image_path stays validated by the
-- feedback_reports_guard_image_path trigger. id, submitted_at and resolved
-- always take their defaults. A column added to feedback_reports later is not
-- client-insertable until it is added here. The service role (seed-e2e, admin
-- scripts, the E2E harness client) and the dashboard are unaffected.
--
-- Idempotent: revoking the table privilege also drops any column-level insert
-- grants, so the file is safe to re-run in the SQL Editor.

revoke insert on public.feedback_reports from anon, authenticated;
grant insert (product_id, type, message, image_path)
  on public.feedback_reports to anon, authenticated;
