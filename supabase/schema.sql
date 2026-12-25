create extension if not exists "uuid-ossp";

-- Product-report issue types: the report-issue.md §6.3 keys, mirrored by
-- FeedbackType (app/lib/models/feedback_type.dart).
-- Migration: supabase/migrations/20261221000000_replace_feedback_type_values.sql (issue #509).
create type feedback_type as enum ('allergens_wrong', 'ingredients_wrong', 'image_mismatch', 'other');

create table brands (
  id uuid primary key default uuid_generate_v4(),
  name_he text not null,
  name_en text,
  trust_score float not null default 0.5,
  logo_url text,
  external_source_id text,
  created_at timestamptz not null default now(),
  -- Admin-trusted-brands columns (admin-trusted-brands.md §6.1). is_verified is
  -- the admin trust flag, separate from trust_score (not shown in the app, #642).
  -- Migration: supabase/migrations/20261218000000_add_brands_admin_columns.sql (issue #503).
  -- is_verified and notes are publicly readable (anon) via brands_public_read; do not store private data in notes.
  is_verified boolean not null default false,
  last_updated timestamptz not null default now(),
  notes text
);

-- One brand per name (issue #505): the same name with other case or padding
-- spaces is a duplicate. btrim + lower only. A duplicate insert fails 23505;
-- addBrand / addProduct reuse the existing row, the admin form shows "already
-- exists", the importer looks names up the same way.
-- Migration: supabase/migrations/20261224000000_add_brands_name_he_unique_index.sql
-- (stops with a list of existing duplicates; it never merges rows).
create unique index brands_name_he_unique_idx on brands (lower(btrim(name_he)));

create table allergens (
  id uuid primary key default uuid_generate_v4(),
  name_he text not null unique,
  name_en text,
  emoji text,
  created_at timestamptz not null default now()
);

create table products (
  id uuid primary key default uuid_generate_v4(),
  name_he text not null,
  barcode text unique,
  brand_id uuid references brands(id),
  category text,
  ingredients text,
  is_kosher boolean not null default false,
  image_url text,
  external_source_id text,
  last_synced_at timestamptz,
  is_archived boolean not null default false,
  -- Community review approval flag (issue #263).
  -- Migration: supabase/migrations/20260628000001_products_verified_and_community_update.sql (issue #350).
  verified boolean not null default false,
  -- Community verification (issue #645, community-verification design 4.2).
  -- status: 'unchecked' until two trusted people confirm the product, then
  -- 'checked'; 'under_review' while a credible allergen correction is
  -- pending. verified stays equal to status = 'checked' (the #646 functions
  -- write both; the old client approval writes only verified until #626).
  -- Products are public: label_photo_path must not hold a user id (#648).
  -- Migration: supabase/migrations/20261225130000_add_product_revisions_and_reputation.sql (issue #645).
  status text not null default 'unchecked' constraint products_status_check check (status in ('unchecked', 'checked', 'under_review')),
  checked_at timestamptz,
  label_photo_path text,
  merged_into uuid references public.products(id) on delete set null,
  is_discontinued boolean not null default false,
  country_of_manufacture text,
  manufacturer_name text,
  importer_name text,
  created_at timestamptz not null default now()
);

create table product_allergens (
  product_id uuid not null references products(id) on delete cascade,
  allergen_id uuid not null references allergens(id) on delete cascade,
  severity text not null check (severity in ('contains', 'may_contain')),
  primary key (product_id, allergen_id, severity)
);

create table feedback_reports (
  id uuid primary key default uuid_generate_v4(),
  product_id uuid not null references products(id),
  type feedback_type not null default 'other',
  message text,
  -- Object path in the private report-images Storage bucket
  -- (<auth.uid()>/<file>); null when the report has no image (issue #582).
  image_path text,
  submitted_at timestamptz not null default now(),
  resolved boolean not null default false
);

create index idx_products_barcode on products(barcode);
create index idx_products_name_he on products(name_he);
create index idx_products_brand_id on products(brand_id);
create index idx_product_allergens_product on product_allergens(product_id);
create index idx_product_allergens_allergen on product_allergens(allergen_id);
create index idx_feedback_product on feedback_reports(product_id);

-- ---------------------------------------------------------------------------
-- Catalog tables RLS (issue #176).
--
-- brands / allergens / products / product_allergens are public read-only
-- catalog data. They were previously public by omission (no RLS). Enabling RLS
-- with an explicit `for select using (true)` policy makes the access model
-- intentional and documented, and lets policies be tightened per-table later
-- without auditing every read path. No write policies are defined: catalog
-- writes are performed by the service_role (admin sync scripts), which bypasses
-- RLS entirely.
-- ---------------------------------------------------------------------------
alter table brands            enable row level security;
alter table allergens         enable row level security;
alter table products          enable row level security;
alter table product_allergens enable row level security;

create policy "brands_public_read" on brands
  for select using (true);

create policy "allergens_public_read" on allergens
  for select using (true);

create policy "products_public_read" on products
  for select using (true);

-- Community peer-review marks a product verified once approved (issue #263).
-- MVP keeps the row-level gate open to the anon/authenticated roles the app uses;
-- tighten to a reviewer/auth.uid() check once auth + roles land.
-- Migration: supabase/migrations/20260628000001_products_verified_and_community_update.sql (issue #350).
create policy "products_community_update" on products
  for update using (true) with check (true);

-- RLS cannot restrict *which columns* are writable — only column-level privileges
-- can. Without this, the open update policy above would let any anon/authenticated
-- client overwrite product names, allergen data, or barcodes. Restrict the update
-- grant to the `verified` column so a community approval can only flip that flag,
-- matching issue #263's AC (only `verified = true` is affected by an approval).
-- Migration: supabase/migrations/20260628000001_products_verified_and_community_update.sql (issue #350).
revoke update on products from anon, authenticated;
grant update (verified) on products to anon, authenticated;

create policy "product_allergens_public_read" on product_allergens
  for select using (true);

-- Atomically insert a product and its allergen rows (issue #45).
--
-- A plpgsql function body runs inside a single implicit transaction, so the
-- product row and every product_allergens row commit together or not at all —
-- removing the orphaned-product window the old two-step client insert had
-- (product inserted, then allergen rows fail, leaving a childless product).
--
-- `contain_ids` / `may_contain_ids` are arrays of allergen UUIDs. Returns the
-- inserted product row joined with its brand fields, matching the shape the
-- client's `addProduct` already maps. SECURITY DEFINER so the INSERTs bypass
-- RLS: `products` / `product_allergens` only define SELECT policies (catalog
-- writes go through the service_role), so a SECURITY INVOKER call from
-- anon/authenticated would hit a row-level security violation. `set search_path
-- = ''` with every relation schema-qualified (`public.` / `auth.`) blocks the
-- search-path / temp-schema shadowing SECURITY DEFINER functions are otherwise
-- vulnerable to (PR #623 review); the built-ins it uses live in pg_catalog.
--
-- The same transaction also queues the submission for community review
-- (issue #506): one `pending_reviews` row with contributor_id = auth.uid() and
-- allergen_reports from the contains / may-contain picks. A call without a
-- user session (auth.uid() is null) is rejected with SQLSTATE 42501 before
-- anything is written, so no review row is ever stored without a contributor.
-- Migration: supabase/migrations/20261223220000_add_product_queues_pending_review.sql (issue #506).
create or replace function public.add_product_with_allergens(
  p_name_he text,
  p_barcode text default null,
  p_brand_id uuid default null,
  p_category text default null,
  p_ingredients text default null,
  p_is_kosher boolean default false,
  p_image_url text default null,
  contain_ids uuid[] default '{}',
  may_contain_ids uuid[] default '{}'
)
returns table (
  id uuid,
  name_he text,
  barcode text,
  brand_id uuid,
  category text,
  ingredients text,
  is_kosher boolean,
  image_url text,
  is_archived boolean,
  brand_name_he text,
  brand_trust_score float
)
language plpgsql
security definer set search_path = ''
as $$
declare
  new_product_id uuid;
  caller_id uuid := auth.uid();
begin
  -- The review row is attributed to the caller (#506): without a session
  -- there is no one to attribute it to, so refuse before writing anything.
  if caller_id is null then
    raise exception 'add_product_with_allergens requires a signed-in session'
      using errcode = '42501',
            hint = 'Sign in (anonymously) before adding a product.';
  end if;

  insert into public.products (name_he, barcode, brand_id, category, ingredients, is_kosher, image_url)
  values (p_name_he, p_barcode, p_brand_id, p_category, p_ingredients, p_is_kosher, p_image_url)
  returning products.id into new_product_id;

  insert into public.product_allergens (product_id, allergen_id, severity)
  select new_product_id, allergen_id, 'contains'
  from unnest(contain_ids) as allergen_id
  union all
  select new_product_id, allergen_id, 'may_contain'
  from unnest(may_contain_ids) as allergen_id;

  -- Queue the submission for community review (#506): one `pending` row,
  -- authored by the calling session, whose allergen_reports are the
  -- contributor's contains / may-contain picks.
  insert into public.pending_reviews (product_id, contributor_id, allergen_reports)
  values (
    new_product_id,
    caller_id,
    coalesce((
      select jsonb_agg(jsonb_build_object('allergen_id', allergen_id, 'status', 'contains'))
      from unnest(contain_ids) as allergen_id
    ), '[]'::jsonb)
    || coalesce((
      select jsonb_agg(jsonb_build_object('allergen_id', allergen_id, 'status', 'may_contain'))
      from unnest(may_contain_ids) as allergen_id
    ), '[]'::jsonb)
  );

  return query
  select
    p.id, p.name_he, p.barcode, p.brand_id, p.category, p.ingredients,
    p.is_kosher, p.image_url, p.is_archived,
    b.name_he as brand_name_he, b.trust_score as brand_trust_score
  from public.products p
  left join public.brands b on b.id = p.brand_id
  where p.id = new_product_id;
end;
$$;

-- PostgREST calls run as anon/authenticated (no auth in the MVP). Functions
-- default to EXECUTE for PUBLIC, but grant explicitly so a future
-- `REVOKE ... FROM PUBLIC` hardening pass doesn't silently 403 this RPC (#331).
grant execute on function public.add_product_with_allergens(
  text, text, uuid, text, text, boolean, text, uuid[], uuid[]
) to anon, authenticated;

-- Community peer-review queue (issue #54 / CR11).
--
-- Backs `CommunityReviewScreen` + `CommunityReviewController`. Each row is a
-- community-contributed allergen report for an existing product, awaiting a
-- reviewer's approve/reject decision.
--
-- `allergen_reports` is a JSONB array of `{ "allergen_id": uuid, "status":
-- 'contains' | 'may_contain' | 'absent' }` objects — the contributor's per
-- allergen breakdown. It is stored denormalised (rather than a child table)
-- because it is always read/written as one opaque blob alongside the review and
-- never queried by allergen.
--
-- Migration: supabase/migrations/20261203000000_add_pending_reviews.sql (issue #421).
create type pending_review_status as enum ('pending', 'approved', 'rejected');

create table pending_reviews (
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

create index idx_pending_reviews_status on pending_reviews(status, created_at);
create index idx_pending_reviews_contributor on pending_reviews(contributor_id);

-- No auth in the MVP (allergen profiles live client-side), so RLS is opened up
-- to the anon/authenticated roles the app actually uses. The policies are
-- defined now so the table is ready to tighten to `auth.uid()` ownership once
-- auth lands — see issue #54.
alter table pending_reviews enable row level security;

create policy "pending_reviews readable"
  on pending_reviews for select
  using (true);

create policy "pending_reviews insertable"
  on pending_reviews for insert
  with check (true);

create policy "pending_reviews updatable"
  on pending_reviews for update
  using (true)
  with check (true);

-- Community insight cards (issue #614, community-hub.md §4.6 / §6.2).
--
-- One row per published "טיפ השבוע" (weekly_tip) or "דיון פעיל"
-- (active_discussion) card; the hub shows the newest row per type, hence the
-- (type, published_at desc) index. target_url is the §6.1 targetUrl, unused
-- while the cards are non-tappable (§7.2).
--
-- Public read for anon and authenticated. No insert/update/delete policy:
-- rows are written with the service role (SQL Editor), not from the app.
--
-- Migration: supabase/migrations/20261223200000_add_community_insights.sql (issue #614).
create table community_insights (
  id uuid primary key default gen_random_uuid(),
  type text not null check (type in ('weekly_tip', 'active_discussion')),
  title text not null,
  body text not null,
  target_url text,
  published_at timestamptz not null default now()
);

create index idx_community_insights_type_published
  on community_insights (type, published_at desc);

alter table community_insights enable row level security;

create policy "community_insights_public_read"
  on community_insights
  for select to anon, authenticated using (true);

-- ---------------------------------------------------------------------------
-- Auth foundation (issue #79) — user-owned tables + RLS.
--
-- Backend only: no auth UI ships in this issue. The app bootstraps an
-- anonymous Supabase session on startup (see app/lib/services/auth_service.dart),
-- so `auth.uid()` is non-null for every client and these rows are scoped to it.
-- A guest can later be upgraded to an email/OTP account in place — the same
-- `auth.users.id` is retained, so rows written while anonymous survive the
-- upgrade with no migration.
-- ---------------------------------------------------------------------------

-- One profile row per auth user. The local SharedPreferences-only profile
-- (selected allergens, display name, filter level) is the MVP source of truth;
-- this table is the cross-device mirror to migrate it into. `is_admin` lives
-- here (server-trusted) so it can replace the client-mutable SharedPreferences
-- flag referenced in app/lib/models/user_profile.dart.
create table profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  display_name text,
  email text,
  avatar_data text,
  selected_allergen_ids uuid[] not null default '{}',
  product_filter_level text not null default 'caution_and_above',
  has_completed_onboarding boolean not null default false,
  is_admin boolean not null default false,
  -- Trust (issue #645, design 4.3): trusted at reputation >= 100 or as an
  -- admin (is_trusted_reviewer); founders start at 500. Both are frozen for
  -- client roles by guard_profiles_trust, like is_admin.
  -- Migration: supabase/migrations/20261225130000_add_product_revisions_and_reputation.sql (issue #645).
  reputation integer not null default 0,
  is_founder boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table favorites (
  user_id uuid not null references auth.users(id) on delete cascade,
  product_id uuid not null references products(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (user_id, product_id)
);

create table reviews (
  id uuid primary key default uuid_generate_v4(),
  user_id uuid not null references auth.users(id) on delete cascade,
  product_id uuid not null references products(id) on delete cascade,
  decision text not null check (decision in ('approve', 'reject')),
  reason text,
  created_at timestamptz not null default now()
);

create index idx_favorites_user on favorites(user_id);
create index idx_reviews_user on reviews(user_id);
create index idx_reviews_product on reviews(product_id);

-- RLS: every user-owned table is locked to its owner. Without these policies an
-- enabled-RLS table denies all access, so each table gets an explicit
-- owner-only policy keyed on auth.uid().
alter table profiles  enable row level security;
alter table favorites enable row level security;
alter table reviews   enable row level security;

-- Profiles are self-owned, but deletes are NOT client-driven: the row is
-- provisioned by on_auth_user_created and must be removed only via the
-- auth.users lifecycle (cascade). Splitting the policy into select/insert/update
-- withholds the implicit delete grant a "for all" policy would confer.
create policy "profiles are self-readable"
  on profiles for select
  using (auth.uid() = id);

create policy "profiles are self-insertable"
  on profiles for insert
  with check (auth.uid() = id);

create policy "profiles are self-updatable"
  on profiles for update
  using (auth.uid() = id)
  with check (auth.uid() = id);

create policy "favorites are self-owned"
  on favorites for all
  using (auth.uid() = user_id)
  with check (auth.uid() = user_id);

create policy "reviews are self-owned"
  on reviews for all
  using (auth.uid() = user_id)
  with check (auth.uid() = user_id);

-- Auto-provision a profile row when an auth user is created (incl. anonymous
-- sign-in), so the app never has to race a missing-profile insert on startup.
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer set search_path = ''
as $$
begin
  insert into public.profiles (id, email)
  values (new.id, new.email)
  on conflict (id) do nothing;
  return new;
end;
$$;

create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

-- Keep profiles.updated_at in sync with the last modification. Without this the
-- column holds the row's creation time forever, returning stale timestamps once
-- the profile-sync follow-up starts writing to this table.
create or replace function public.set_updated_at()
returns trigger
language plpgsql
security definer set search_path = ''
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

create trigger profiles_set_updated_at
  before update on profiles
  for each row execute function public.set_updated_at();

-- The DB owns brands.last_updated: every insert and update (admin screen,
-- contributors, imports, SQL Editor) is stamped with the DB clock, not the
-- writing device's clock (issue #503). Inserts too since #505, so a client
-- cannot back-date a new row.
-- Migration: supabase/migrations/20261223210000_add_brands_contributor_insert.sql (issue #505).
create or replace function public.set_brands_last_updated()
returns trigger
language plpgsql
security definer set search_path = ''
as $$
begin
  new.last_updated = now();
  return new;
end;
$$;

create trigger brands_set_last_updated
  before insert or update on brands
  for each row execute function public.set_brands_last_updated();

-- Prevent privilege escalation: the owner-only RLS policies let a user write any
-- column on their own row, which would otherwise include self-granting
-- `is_admin = true` — on UPDATE (changing the flag) or on INSERT (the
-- `handle_new_user` row can be deleted or raced, letting the client re-INSERT a
-- profile with `is_admin = true` since the self-insertable policy only checks
-- `auth.uid() = id`). This trigger freezes `is_admin` for ordinary client roles
-- (`anon` / `authenticated`) on both paths, so it can only be set by a trusted
-- backend (the `service_role` key or a superuser/admin migration). On INSERT the
-- frozen baseline is the column default (`false`); on UPDATE it is the prior
-- value — `coalesce(old.is_admin, false)` covers both since `old` is null on
-- INSERT.
--
-- Migration: supabase/migrations/20261208000000_add_admin_gate_and_profiles_insert_guard.sql (issue #449).
create or replace function public.guard_profiles_is_admin()
returns trigger
language plpgsql
security definer set search_path = ''
as $$
declare
  _claims jsonb;
  _baseline boolean := coalesce(old.is_admin, false);
begin
  -- Tolerate a malformed/non-JSON request.jwt.claims setting: a bad cast here
  -- would otherwise abort an ordinary profile write under security definer.
  begin
    _claims := current_setting('request.jwt.claims', true)::jsonb;
  exception when others then
    _claims := null;
  end;

  if new.is_admin is distinct from _baseline
     and _claims is not null
     and coalesce(_claims ->> 'role', '') <> 'service_role'
  then
    new.is_admin = _baseline;
  end if;
  return new;
end;
$$;

create trigger profiles_guard_is_admin
  before update on profiles
  for each row execute function public.guard_profiles_is_admin();

-- Same guard on INSERT: a client that lost its auto-provisioned row cannot
-- re-insert one with `is_admin = true` (baseline is `false` on this path).
create trigger profiles_guard_is_admin_insert
  before insert on profiles
  for each row execute function public.guard_profiles_is_admin();

-- ---------------------------------------------------------------------------
-- Server-enforced admin gate (issue #47).
--
-- `is_admin` is server-trusted: it lives on profiles, is frozen against client
-- self-escalation by guard_profiles_is_admin above, and the client sources it
-- read-only on session load (app/lib/services/profile_service.dart). The client
-- flag drives only *which UI* is shown (the admin drawer); it is NOT an
-- authority for writes. This helper + the policies below make the server the
-- authority, so a tampered client that forges its in-memory isAdmin still
-- cannot perform an admin mutation.
--
-- is_admin() returns true when the calling auth.uid() owns a profiles row with
-- is_admin = true. SECURITY DEFINER so the lookup itself isn't blocked by the
-- profiles owner-RLS, and search_path is pinned to '' per Supabase hardening
-- guidance (every reference is schema-qualified). STABLE: the result is fixed
-- within a statement, letting the planner cache it across rows.
--
-- Migration: supabase/migrations/20261208000000_add_admin_gate_and_profiles_insert_guard.sql (issue #449).
create or replace function public.is_admin()
returns boolean
language sql
stable
security definer set search_path = ''
as $$
  select exists (
    select 1 from public.profiles
    where id = auth.uid() and is_admin = true
  );
$$;

-- Admin-only brand mutations. Catalog reads stay public (brands_public_read);
-- writes are gated to admins. The service_role sync scripts bypass RLS entirely
-- and are unaffected. Without these explicit policies, enabled RLS denies all
-- anon/authenticated writes — so this both *enables* the in-app admin brand
-- management and *enforces* that only admins can use it.
create policy "brands_admin_insert" on brands
  for insert with check (public.is_admin());

-- Contributors add brands unverified (issue #505, add-product-step-1-barcode.md
-- §7.7). Any signed-in client (every install signs in anonymously, so every app
-- user has the `authenticated` role) may insert a brand only unverified; an
-- admin approves it later in the admin brands screen. Unverified pins every
-- column the contributor does not own (PR #622 review): is_verified false,
-- trust_score the 0.5 default (>= 0.7 draws the verified check-mark),
-- logo_url / notes / external_source_id null, created_at the column default
-- (now() is fixed for the transaction). A contributor writes only name_he and
-- name_en; anything else fails with 42501. last_updated is stamped by
-- brands_set_last_updated. Policies are OR'd, so admins still insert any row
-- through brands_admin_insert. `anon` (no session) still cannot insert.
-- Migration: supabase/migrations/20261223210000_add_brands_contributor_insert.sql (issue #505).
create policy "brands_contributor_insert_unverified" on brands
  for insert to authenticated
  with check (
    is_verified = false
    and trust_score = 0.5
    and logo_url is null
    and notes is null
    and external_source_id is null
    and created_at = now()
  );

create policy "brands_admin_update" on brands
  for update using (public.is_admin()) with check (public.is_admin());

create policy "brands_admin_delete" on brands
  for delete using (public.is_admin());

-- ---------------------------------------------------------------------------
-- Product reports RLS (issue #607).
--
-- feedback_reports was public by omission: Supabase's default grants let
-- anyone with the anon key read, rewrite and delete every report. With RLS on,
-- any client (anon, or the anonymous `authenticated` session every install
-- has) may file a report, and only admins (is_admin() above) may read, change
-- or delete one. The service role and the dashboard bypass RLS. The app
-- inserts without asking for the row back (FeedbackService), so the insert
-- needs no select policy.
--
-- Migration: supabase/migrations/20261223100000_enable_feedback_reports_rls.sql (issue #607).
-- ---------------------------------------------------------------------------
alter table feedback_reports enable row level security;

create policy "feedback_reports_public_insert" on feedback_reports
  for insert to anon, authenticated with check (true);

create policy "feedback_reports_admin_select" on feedback_reports
  for select using (public.is_admin());

create policy "feedback_reports_admin_update" on feedback_reports
  for update using (public.is_admin()) with check (public.is_admin());

create policy "feedback_reports_admin_delete" on feedback_reports
  for delete using (public.is_admin());

-- Client inserts are limited to the report's own columns (issue #613). The
-- insert policy above is `with check (true)` and RLS cannot restrict columns,
-- so a column grant keeps clients from setting resolved, submitted_at or id:
-- those always take their defaults. The four columns are what FeedbackService
-- sends (image_path stays checked by feedback_reports_guard_image_path below).
-- A column added later is not client-insertable until it is added here.
-- Migration: supabase/migrations/20261225000000_restrict_feedback_reports_insert_columns.sql (issue #613).
revoke insert on public.feedback_reports from anon, authenticated;
grant insert (product_id, type, message, image_path)
  on public.feedback_reports to anon, authenticated;

-- ---------------------------------------------------------------------------
-- Anonymous user retention policy (issue #172).
--
-- Anonymous sign-ins (AuthService.ensureSession on cold start) accumulate in
-- auth.users. A guest that upgrades to email/OTP keeps the same id but flips
-- is_anonymous -> false, so `is_anonymous = true` is the durable "never
-- upgraded" signal. (The on_auth_user_created trigger gives every anon user a
-- profiles row, so "no profile row" can't identify abandonment.) Deleting the
-- auth user cascade-removes its profiles/favorites/reviews rows via their FKs.
--
-- Retention TTL is the function's `retention` argument (default 30 days) — the
-- single knob to change the window. The pg_cron job runs the purge daily.
-- ---------------------------------------------------------------------------
create or replace function public.purge_abandoned_anonymous_users(
  retention interval default '30 days'
)
returns bigint
language sql
security definer set search_path = ''
as $$
  with deleted as (
    delete from auth.users
    where is_anonymous = true
      and created_at < now() - retention
    returning 1
  )
  select count(*) from deleted;
$$;

-- Schedule the daily purge with pg_cron. Wrapped so the script still applies
-- on a Postgres without pg_cron (e.g. a bare local instance): it logs a notice
-- and skips scheduling instead of aborting. Idempotent — unschedules any prior
-- job of the same name before (re)creating it.
do $$
begin
  create extension if not exists pg_cron;

  if exists (
    select 1 from cron.job where jobname = 'purge-abandoned-anonymous-users'
  ) then
    perform cron.unschedule('purge-abandoned-anonymous-users');
  end if;

  perform cron.schedule(
    'purge-abandoned-anonymous-users',
    '30 3 * * *',
    $cron$ select public.purge_abandoned_anonymous_users(); $cron$
  );
exception
  when undefined_file or insufficient_privilege or feature_not_supported then
    raise notice 'pg_cron unavailable — skipping purge schedule; run public.purge_abandoned_anonymous_users() via an external scheduler';
  when invalid_schema_name or undefined_table then
    raise notice 'cron schema unavailable — skipping purge schedule';
end;
$$;

-- ---------------------------------------------------------------------------
-- Report images (issue #582, report-issue.md §7.3).
--
-- The image a user attaches to a product report is uploaded to the private
-- `report-images` bucket at `<auth.uid()>/<file>`; feedback_reports.image_path
-- holds that path. 5 MB per object, image types only (the app downscales to at
-- most 1600 px, quality 85, before upload).
--
-- Any signed-in user (every install signs in anonymously: the `authenticated`
-- role) may upload into its own folder only, up to report_images_daily_cap()
-- images per UTC day (a soft limit: parallel uploads can overshoot it, see
-- report_image_uploads_today()). Only admins may read the images. No update/delete
-- policy: only the service role can change or remove them. image_path is
-- guarded by a trigger and hidden from client reads by a column grant.
--
-- Migration: supabase/migrations/20261223000000_add_report_images.sql.

-- image_path guard (review of #606). The feedback_reports insert policy (issue
-- #607, above) is `with check (true)`, so without this trigger any client
-- could store a path that points at another reporter's image or at an
-- arbitrary URL (and an admin update could rewrite it). For client requests
-- (a request.jwt.claims setting whose role is not service_role):
--   - INSERT: image_path is null, or exactly `<auth.uid()>/<file>` (one file
--     name of [A-Za-z0-9._-], no `..`, no URL, no subfolder) naming an object
--     this user owns in the report-images bucket;
--   - UPDATE: image_path cannot change at all.
-- Trusted callers (the service role, the SQL editor and migrations, which send
-- no JWT) are not checked. Independent of RLS: a later RLS migration (#607)
-- adds policies on top of this trigger and must not drop it.
create or replace function public.guard_feedback_reports_image_path()
returns trigger
language plpgsql
security definer set search_path = ''
as $$
declare
  _claims jsonb;
  _uid text;
begin
  -- Tolerate a malformed/non-JSON request.jwt.claims setting (same pattern
  -- as guard_profiles_is_admin).
  begin
    _claims := current_setting('request.jwt.claims', true)::jsonb;
  exception when others then
    _claims := null;
  end;

  if _claims is null or coalesce(_claims ->> 'role', '') = 'service_role' then
    return new;
  end if;

  if tg_op = 'UPDATE' then
    if new.image_path is distinct from old.image_path then
      raise exception 'image_path can only be changed by the service role'
        using errcode = '42501';
    end if;
    return new;
  end if;

  if new.image_path is null then
    return new;
  end if;

  _uid := auth.uid()::text;
  if _uid is null
     or split_part(new.image_path, '/', 1) <> _uid
     or new.image_path !~ '^[^/]+/[A-Za-z0-9_-][A-Za-z0-9._-]*$'
     or strpos(new.image_path, '..') > 0
     or not exists (
       select 1 from storage.objects o
       where o.bucket_id = 'report-images'
         and o.name = new.image_path
         and o.owner_id = _uid
     )
  then
    raise exception 'image_path must name an image the reporter uploaded to its own report-images folder'
      using errcode = '42501';
  end if;
  return new;
end;
$$;

create trigger feedback_reports_guard_image_path
  before insert or update on public.feedback_reports
  for each row execute function public.guard_feedback_reports_image_path();

-- image_path holds the reporter's auth uid (the same id as profiles, favorites
-- and reviews), so client roles may not read it: select is granted per column,
-- without image_path. A column added to feedback_reports later is not readable
-- by anon/authenticated until it is added to this grant. Admins read the paths
-- through feedback_report_image_paths() below; the dashboard sees everything.
revoke select on public.feedback_reports from anon, authenticated;
grant select (id, product_id, type, message, submitted_at, resolved)
  on public.feedback_reports to anon, authenticated;

-- The reports that have an image, with its path. Admins only (42501 for
-- everyone else). SECURITY DEFINER so it can read the column the grant above
-- withholds.
create or replace function public.feedback_report_image_paths()
returns table (report_id uuid, image_path text)
language plpgsql
stable
security definer set search_path = ''
as $$
begin
  if not public.is_admin() then
    raise exception 'only admins can read report image paths'
      using errcode = '42501';
  end if;
  return query
    select r.id, r.image_path
    from public.feedback_reports r
    where r.image_path is not null
    order by r.submitted_at desc;
end;
$$;

revoke execute on function public.feedback_report_image_paths() from public, anon;
grant execute on function public.feedback_report_image_paths() to authenticated;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'report-images',
  'report-images',
  false,
  5242880,
  array['image/jpeg', 'image/png', 'image/webp', 'image/heic', 'image/heif']
)
on conflict (id) do update
  set public = excluded.public,
      file_size_limit = excluded.file_size_limit,
      allowed_mime_types = excluded.allowed_mime_types;

-- DAILY UPLOAD CAP: a soft limit on the report images one user may upload per
-- UTC day (see report_image_uploads_today() for how far it can be passed).
-- Default 20. To change it, `create or replace` this function with a new
-- number in a new migration, and here.
create or replace function public.report_images_daily_cap()
returns integer
language sql
immutable
set search_path = ''
as $$
  select 20;
$$;

-- How many report images the calling user uploaded since 00:00 UTC today.
-- SECURITY DEFINER: under RLS a non-admin cannot select storage.objects, so a
-- plain subquery in the policy would always count 0.
--
-- The cap is a SOFT limit. Each upload is counted when its insert is checked,
-- and uploads still in flight are not counted yet, so a burst of parallel
-- uploads can pass the cap by a large factor before the count catches up: in a
-- local test with the cap at 20, one user's 60 parallel uploads had 36 (and,
-- on a second run, 29) accepted, and a per-user advisory lock taken in this
-- function did not prevent it. Hosted Storage is slower, so the window there
-- may be wider. What the cap does bound is sustained abuse: once the uploads
-- of the UTC day are counted, every further upload that day is refused. The
-- other limits are the bucket's 5 MB per object and image type allow-list
-- (which checks the declared Content-Type, not the bytes), the per-IP rate
-- limit Supabase Auth puts on anonymous sign-ins (each user is an anonymous
-- session), and removing unwanted objects, which needs the service role (a
-- cleanup job is tracked in #610).
create or replace function public.report_image_uploads_today()
returns bigint
language sql
stable
security definer set search_path = ''
as $$
  select count(*)
  from storage.objects
  where bucket_id = 'report-images'
    and owner_id = (select auth.uid()::text)
    and created_at >= (date_trunc('day', now() at time zone 'utc') at time zone 'utc');
$$;

revoke execute on function public.report_images_daily_cap() from public, anon;
grant execute on function public.report_images_daily_cap() to authenticated;
revoke execute on function public.report_image_uploads_today() from public, anon;
grant execute on function public.report_image_uploads_today() to authenticated;

create policy "report_images_owner_insert" on storage.objects
  for insert to authenticated
  with check (
    bucket_id = 'report-images'
    and (storage.foldername(name))[1] = (select auth.uid()::text)
    and public.report_image_uploads_today() < public.report_images_daily_cap()
  );

create policy "report_images_admin_read" on storage.objects
  for select to authenticated
  using (bucket_id = 'report-images' and public.is_admin());

-- ---------------------------------------------------------------------------
-- Community verification (issue #645, community-verification design 4.2).
--
-- Structure and access rules; the functions that use them are #646. Clients
-- cannot insert, update or delete product_revisions or revision_votes (no
-- write policy, and no privilege but select). Anyone may read revisions
-- except proposer_id; a signed-in user reads only their own votes. Deleting
-- an auth user keeps its revisions and votes with the user id set to null.
-- pending_reviews stays until #626.
--
-- Migration: supabase/migrations/20261225130000_add_product_revisions_and_reputation.sql (issue #645).
-- ---------------------------------------------------------------------------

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

create policy "product_revisions_public_read" on public.product_revisions
  for select to anon, authenticated using (true);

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
