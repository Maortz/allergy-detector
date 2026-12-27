-- Issue #699: clients can no longer run the SECURITY DEFINER functions that
-- no client calls.
--
-- Postgres gives EXECUTE on a new function to PUBLIC, and Supabase's default
-- privileges also grant it to anon and authenticated directly, so every
-- function in `public` is a PostgREST RPC until EXECUTE is revoked from all
-- three. purge_abandoned_anonymous_users(interval) (#172) runs as its owner
-- and takes the age limit as an argument: anyone with the public key could
-- delete every guest account with {"retention": "0 seconds"}. The daily
-- pg_cron job still runs it (a job runs as the role that scheduled it, the
-- owner), and the service role keeps its own grant.
--
-- The trigger functions lose client EXECUTE as well. Postgres checks EXECUTE
-- on a trigger function only when the trigger is created, so sign-ups and
-- profile, brand and report writes still fire them.
--
-- Revoking a privilege that is not held changes nothing, so this migration
-- can run again. schema.sql has the same revokes next to each function, and
-- app/test/tool/security_definer_grants_test.dart pins the SECURITY DEFINER
-- functions clients may still run.
revoke execute on function public.purge_abandoned_anonymous_users(interval) from public, anon, authenticated;
revoke execute on function public.handle_new_user() from public, anon, authenticated;
revoke execute on function public.set_updated_at() from public, anon, authenticated;
revoke execute on function public.set_brands_last_updated() from public, anon, authenticated;
revoke execute on function public.guard_profiles_is_admin() from public, anon, authenticated;
revoke execute on function public.guard_feedback_reports_image_path() from public, anon, authenticated;
