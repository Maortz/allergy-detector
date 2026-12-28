create extension if not exists "uuid-ossp";

-- Product-report issue types: the report-issue.md §6.3 keys, mirrored by
-- FeedbackType (app/lib/models/feedback_type.dart).
-- Migration: supabase/migrations/20261221000000_replace_feedback_type_values.sql (issue #509).
-- product_not_exists: issue #656 (filed by #652's correction flow).
create type feedback_type as enum ('allergens_wrong', 'ingredients_wrong', 'image_mismatch', 'other', 'product_not_exists');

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
  -- Stored in the canonical form (canonical_barcode, issue #679). Rows stored
  -- before #679 are rewritten, and the ones that cannot be are reported, by
  -- supabase/migrations/20261228000000_backfill_canonical_barcodes.sql (issue #714).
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

-- Product barcodes (issue #679): canonical_barcode and is_in_store_barcode decide what a product barcode is; add_product_with_allergens and propose_product_correction refuse anything else (BC001 invalid, BC002 in-store).
-- Migration: supabase/migrations/20261225150000_validate_product_barcodes.sql (issue #679).
-- is_in_store_barcode also refuses 8-digit codes that start with 0 or 2 (RCN-8): supabase/migrations/20261227230000_refuse_8_digit_in_store_barcodes.sql (issue #700).
-- canonical_barcode also turns an EAN-8 padded with zeros (13-digit form starting with 00000) into its 8 digits: supabase/migrations/20261228100000_canonical_padded_ean8_barcodes.sql (issue #732).
create or replace function public.canonical_barcode(p_barcode text)
returns text
language plpgsql
immutable
set search_path = ''
as $$
declare
  v_code text := btrim(p_barcode);
  v_len integer;
  v_sum integer := 0;
  i integer;
begin
  if v_code is null or v_code !~ '^[0-9]+$' then
    return null;
  end if;
  v_len := length(v_code);
  if v_len not in (8, 12, 13, 14) then
    return null;
  end if;
  -- GS1 check digit: from the digit left of the check digit, weights 3, 1, 3, ...
  for i in 1 .. v_len - 1 loop
    v_sum := v_sum
      + substr(v_code, v_len - i, 1)::integer * case when i % 2 = 1 then 3 else 1 end;
  end loop;
  if (10 - v_sum % 10) % 10 <> substr(v_code, v_len, 1)::integer then
    return null;
  end if;
  if v_len = 12 then
    v_code := '0' || v_code;
  elsif v_len = 14 and left(v_code, 1) = '0' then
    v_code := substr(v_code, 2);
  end if;
  -- A 13-digit form that starts with 00000 is an EAN-8 padded with zeros (GS1 keeps that range for GTIN-8): keep its 8 digits (issue #732).
  if length(v_code) = 13 and left(v_code, 5) = '00000' then
    return substr(v_code, 6);
  end if;
  return v_code;
end;
$$;

create or replace function public.is_in_store_barcode(p_canonical text)
returns boolean
language sql
immutable
set search_path = ''
as $$
  select coalesce(
    (length(p_canonical) = 13
      and (left(p_canonical, 1) = '2' or left(p_canonical, 2) in ('02', '04')))
    or (length(p_canonical) = 8 and left(p_canonical, 1) in ('0', '2')),
    false
  );
$$;

revoke execute on function public.canonical_barcode(text) from public, anon, authenticated;
revoke execute on function public.is_in_store_barcode(text) from public, anon, authenticated;

-- Catalog search (issue #701): the non-archived products whose name and brand
-- name contain every word of p_query, ignoring case, in any order. strpos, not
-- LIKE, so %, _ and \ are literal. SECURITY INVOKER; the client pages it.
-- Migration: supabase/migrations/20261227100000_add_search_products.sql (issue #701).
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
--
-- Community verification (issue #646, design 4.3): the call also takes the
-- label photo, country of manufacture, manufacturer and importer, and files
-- the product's pending 'create' revision, whose changes list every catalog
-- allergen as contains, may_contain or absent, with the submitter's own
-- confirmation. The product starts unchecked. The revision functions are at
-- the end of this file.
-- Migration: supabase/migrations/20261225140000_add_verification_functions.sql (issue #646).
-- Barcode validation (issue #679): the barcode is stored canonical; an invalid one is refused with BC001 and an in-store code with BC002.
-- Migration: supabase/migrations/20261225150000_validate_product_barcodes.sql (issue #679).
-- Request ids (issue #703): p_request_id is claimed in product_submissions in the same transaction; a later attempt with the same id returns the saved product instead of saving it again (22023 when another account claimed it).
-- Migration: supabase/migrations/20261228200000_add_product_request_ids.sql (issue #703).
create or replace function public.add_product_with_allergens(
  p_name_he text,
  p_barcode text default null,
  p_brand_id uuid default null,
  p_category text default null,
  p_ingredients text default null,
  p_is_kosher boolean default false,
  p_image_url text default null,
  contain_ids uuid[] default '{}',
  may_contain_ids uuid[] default '{}',
  p_label_photo_path text default null,
  p_country_of_manufacture text default null,
  p_manufacturer_name text default null,
  p_importer_name text default null,
  p_request_id uuid default null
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
  new_revision_id uuid;
  caller_id uuid := auth.uid();
  v_barcode text := nullif(btrim(p_barcode), '');
begin
  -- The review row is attributed to the caller (#506): without a session
  -- there is no one to attribute it to, so refuse before writing anything.
  if caller_id is null then
    raise exception 'add_product_with_allergens requires a signed-in session'
      using errcode = '42501',
            hint = 'Sign in (anonymously) before adding a product.';
  end if;

  -- A retry after a lost answer (#703): the first attempt with this request
  -- id claims it here and links its product below, in this transaction. A
  -- later attempt finds the claim and returns that product instead of saving
  -- it again; a concurrent one waits on the primary key until the first
  -- commits or rolls back.
  if p_request_id is not null then
    insert into public.product_submissions (request_id, contributor_id)
    values (p_request_id, caller_id)
    on conflict on constraint product_submissions_pkey do nothing;
    if not found then
      select s.product_id into new_product_id
      from public.product_submissions s
      where s.request_id = p_request_id and s.contributor_id = caller_id;
      if new_product_id is null then
        raise exception 'the request id belongs to another save'
          using errcode = '22023';
      end if;
    end if;
  end if;

  if new_product_id is null then
    -- Only a real product barcode is stored, in its canonical form (#679): a
    -- UPC-A and the same number with a leading zero are one product. A blank
    -- barcode is no barcode. A shop's in-store code names no product: another
    -- shop can use the same number for a different one.
    if v_barcode is not null then
      v_barcode := public.canonical_barcode(v_barcode);
      if v_barcode is null then
        raise exception 'the barcode is not a valid product barcode'
          using errcode = 'BC001',
                hint = '8, 12, 13 or 14 digits with a correct GS1 check digit.';
      end if;
      if public.is_in_store_barcode(v_barcode) then
        raise exception 'the barcode is an in-store code'
          using errcode = 'BC002',
                hint = 'Shops print these on weighed goods; another shop can use the same number.';
      end if;
    end if;

    insert into public.products (
      name_he, barcode, brand_id, category, ingredients, is_kosher, image_url,
      label_photo_path, country_of_manufacture, manufacturer_name, importer_name
    )
    values (
      p_name_he, v_barcode, p_brand_id, p_category, p_ingredients, p_is_kosher, p_image_url,
      p_label_photo_path, p_country_of_manufacture, p_manufacturer_name, p_importer_name
    )
    returning products.id into new_product_id;

    insert into public.product_allergens (product_id, allergen_id, severity)
    select new_product_id, allergen_id, 'contains'
    from unnest(contain_ids) as allergen_id
    union all
    select new_product_id, allergen_id, 'may_contain'
    from unnest(may_contain_ids) as allergen_id;

    -- The pending 'create' revision (#646): every submitted field, and every
    -- catalog allergen as contains, may_contain or absent. The submitter's
    -- confirmation is recorded with it, so a trusted submitter counts as the
    -- first of the two trusted confirmations.
    insert into public.product_revisions (product_id, kind, changes, proposer_id)
    values (
      new_product_id,
      'create',
      jsonb_strip_nulls(jsonb_build_object(
        'name_he', p_name_he,
        'barcode', v_barcode,
        'brand_id', p_brand_id,
        'category', p_category,
        'ingredients', p_ingredients,
        'is_kosher', p_is_kosher,
        'image_url', p_image_url,
        'label_photo_path', p_label_photo_path,
        'country_of_manufacture', p_country_of_manufacture,
        'manufacturer_name', p_manufacturer_name,
        'importer_name', p_importer_name
      )) || jsonb_build_object('allergens', public.product_allergen_map(new_product_id)),
      caller_id
    )
    returning product_revisions.id into new_revision_id;

    insert into public.revision_votes (revision_id, voter_id, vote)
    values (new_revision_id, caller_id, 'confirm');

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

    -- Link the claim to the product (#703), so a retry returns it.
    if p_request_id is not null then
      update public.product_submissions s
      set product_id = new_product_id
      where s.request_id = p_request_id;
    end if;
  end if;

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
  text, text, uuid, text, text, boolean, text, uuid[], uuid[], text, text, text, text, uuid
) to anon, authenticated;

-- Add-product request ids (issue #703): one row per claimed request id; written and read only by add_product_with_allergens. RLS on, no policies, no client privileges.
-- Migration: supabase/migrations/20261228200000_add_product_request_ids.sql (issue #703).
create table if not exists public.product_submissions (
  request_id uuid primary key,
  contributor_id uuid not null references auth.users(id) on delete cascade,
  product_id uuid references public.products(id) on delete cascade,
  created_at timestamptz not null default now()
);

-- Both foreign keys cascade (account delete #654, product delete) and the table only grows: index each (PR #741 review).
create index if not exists idx_product_submissions_contributor
  on public.product_submissions (contributor_id);
create index if not exists idx_product_submissions_product
  on public.product_submissions (product_id);

alter table public.product_submissions enable row level security;
revoke all on table public.product_submissions from anon, authenticated;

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

-- Trigger and cron functions are not client RPCs (issue #699).
-- Migration: supabase/migrations/20261227000000_revoke_client_execute_on_internal_functions.sql (issue #699).
revoke execute on function public.handle_new_user() from public, anon, authenticated;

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

revoke execute on function public.set_updated_at() from public, anon, authenticated;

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

revoke execute on function public.set_brands_last_updated() from public, anon, authenticated;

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

revoke execute on function public.guard_profiles_is_admin() from public, anon, authenticated;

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

-- Only pg_cron (as the owner) and the service role run the purge: as a
-- client RPC it let anyone delete every guest account (issue #699).
revoke execute on function public.purge_abandoned_anonymous_users(interval) from public, anon, authenticated;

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

revoke execute on function public.guard_feedback_reports_image_path() from public, anon, authenticated;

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

-- When a pending allergen correction was first seen to be credible (issue
-- #654). sync_product_check_status stores it, and the correction then stays
-- credible until it is decided, also when the account that filed or
-- supported it is deleted or loses trusted status. Not readable by clients
-- (not in the column grant below).
-- Migration: supabase/migrations/20261227210000_add_account_deletion.sql (issue #654).
alter table public.product_revisions add column if not exists credible_at timestamptz;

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

-- ---------------------------------------------------------------------------
-- Product photos (issue #648, community-verification design D6).
--
-- The add-product wizard uploads the front photo and the label photo to the
-- public `product-photos` bucket: anyone with a photo's link can open it (the
-- product page shows it), nobody can list the bucket (no select policy), 5 MB
-- per object, image types only (the app downscales and strips metadata first).
-- Products are public, so a photo path must not hold a user id: each account
-- uploads into its own folder, named by a random uuid in
-- product_photo_folders (no client access), which product_photo_folder()
-- returns and creates on first use. A signed-in user may upload one level deep
-- into its own folder only, up to product_photos_daily_cap() photos per UTC
-- day (a soft limit, like report_images_daily_cap()). No update or delete
-- policy: only the service role can replace or remove a photo.
--
-- The photo path guard: for client requests, products.image_url and
-- products.label_photo_path on insert, and image_url / label_photo_path in a
-- new revision's changes, must be null or `<folder>/<file>` naming an object
-- the caller uploaded to its own folder (like the report-image guard). The
-- service role, the SQL editor and migrations are not checked; an accepted
-- correction was checked when it was filed. image_url keeps full URLs for rows
-- the service role wrote; the app turns a stored path into the public URL.
--
-- Migration: supabase/migrations/20261225170000_add_product_photos.sql (issue #648).
-- ---------------------------------------------------------------------------

create table if not exists public.product_photo_folders (
  user_id uuid primary key references auth.users(id) on delete cascade,
  folder uuid not null unique default gen_random_uuid(),
  created_at timestamptz not null default now()
);

alter table public.product_photo_folders enable row level security;
revoke all on table public.product_photo_folders from anon, authenticated;

-- The caller's photo folder, created on first use. 42501 without a session.
create or replace function public.product_photo_folder()
returns uuid
language plpgsql
security definer set search_path = ''
as $$
declare
  caller_id uuid := auth.uid();
  v_folder uuid;
begin
  if caller_id is null then
    raise exception 'product_photo_folder requires a signed-in session'
      using errcode = '42501';
  end if;
  insert into public.product_photo_folders (user_id)
  values (caller_id)
  on conflict (user_id) do nothing;
  select f.folder into v_folder
    from public.product_photo_folders f
    where f.user_id = caller_id;
  return v_folder;
end;
$$;

revoke execute on function public.product_photo_folder() from public, anon;
grant execute on function public.product_photo_folder() to authenticated;

-- The caller's folder as text, or null before product_photo_folder() made
-- it. For the storage insert policy: SECURITY DEFINER because clients cannot
-- read product_photo_folders.
create or replace function public.current_product_photo_folder()
returns text
language sql
stable
security definer set search_path = ''
as $$
  select f.folder::text
  from public.product_photo_folders f
  where f.user_id = (select auth.uid());
$$;

revoke execute on function public.current_product_photo_folder() from public, anon;
grant execute on function public.current_product_photo_folder() to authenticated;

-- DAILY UPLOAD CAP: the product photos one user may upload per UTC day
-- (design 4.3 rule 9). To change it, `create or replace` this function with
-- a new number in a new migration, and here.
create or replace function public.product_photos_daily_cap()
returns integer
language sql
immutable
set search_path = ''
as $$
  select 100;
$$;

-- How many product photos the calling user uploaded since 00:00 UTC today.
-- SECURITY DEFINER: a client cannot select storage.objects of this bucket,
-- so a plain subquery in the policy would always count 0. A soft limit, as
-- report_image_uploads_today() explains.
create or replace function public.product_photo_uploads_today()
returns bigint
language sql
stable
security definer set search_path = ''
as $$
  select count(*)
  from storage.objects
  where bucket_id = 'product-photos'
    and owner_id = (select auth.uid()::text)
    and created_at >= (date_trunc('day', now() at time zone 'utc') at time zone 'utc');
$$;

revoke execute on function public.product_photos_daily_cap() from public, anon;
grant execute on function public.product_photos_daily_cap() to authenticated;
revoke execute on function public.product_photo_uploads_today() from public, anon;
grant execute on function public.product_photo_uploads_today() to authenticated;

-- Raises 42501 unless p_path is null, the request is not a client's, or
-- p_path is `<the caller's folder>/<file>` (one file name of [A-Za-z0-9._-],
-- no `..`, no URL, no subfolder) naming an object the caller owns in the
-- product-photos bucket. Internal: no EXECUTE for clients.
create or replace function public.assert_own_product_photo(p_path text)
returns void
language plpgsql
stable
set search_path = ''
as $$
declare
  _claims jsonb;
  _uid text;
begin
  if p_path is null then
    return;
  end if;
  -- Tolerate a malformed request.jwt.claims setting (as
  -- guard_feedback_reports_image_path does).
  begin
    _claims := current_setting('request.jwt.claims', true)::jsonb;
  exception when others then
    _claims := null;
  end;
  if _claims is null or coalesce(_claims ->> 'role', '') = 'service_role' then
    return;
  end if;

  _uid := auth.uid()::text;
  if _uid is null
     or p_path !~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/[A-Za-z0-9_-][A-Za-z0-9._-]*$'
     or strpos(p_path, '..') > 0
     or not exists (
       select 1 from public.product_photo_folders f
       where f.user_id::text = _uid
         and f.folder::text = split_part(p_path, '/', 1)
     )
     or not exists (
       select 1 from storage.objects o
       where o.bucket_id = 'product-photos'
         and o.name = p_path
         and o.owner_id = _uid
     )
  then
    raise exception 'a photo path must name a photo the caller uploaded to its own product-photos folder'
      using errcode = '42501';
  end if;
end;
$$;

revoke execute on function public.assert_own_product_photo(text) from public, anon, authenticated;

create or replace function public.guard_products_photo_paths()
returns trigger
language plpgsql
security definer set search_path = ''
as $$
begin
  perform public.assert_own_product_photo(new.image_url);
  perform public.assert_own_product_photo(new.label_photo_path);
  return new;
end;
$$;

create or replace function public.guard_product_revisions_photo_paths()
returns trigger
language plpgsql
security definer set search_path = ''
as $$
begin
  perform public.assert_own_product_photo(new.changes ->> 'image_url');
  perform public.assert_own_product_photo(new.changes ->> 'label_photo_path');
  return new;
end;
$$;

revoke execute on function public.guard_products_photo_paths() from public, anon, authenticated;
revoke execute on function public.guard_product_revisions_photo_paths() from public, anon, authenticated;

create trigger products_guard_photo_paths
  before insert on public.products
  for each row execute function public.guard_products_photo_paths();

create trigger product_revisions_guard_photo_paths
  before insert on public.product_revisions
  for each row execute function public.guard_product_revisions_photo_paths();

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'product-photos',
  'product-photos',
  true,
  5242880,
  array['image/jpeg', 'image/png', 'image/webp', 'image/heic', 'image/heif']
)
on conflict (id) do update
  set public = excluded.public,
      file_size_limit = excluded.file_size_limit,
      allowed_mime_types = excluded.allowed_mime_types;

create policy "product_photos_owner_insert" on storage.objects
  for insert to authenticated
  with check (
    bucket_id = 'product-photos'
    and (storage.foldername(name))[1] = (select public.current_product_photo_folder())
    and array_length(storage.foldername(name), 1) = 1
    and public.product_photo_uploads_today() < public.product_photos_daily_cap()
  );

-- ---------------------------------------------------------------------------
-- Community verification functions (issue #646, community-verification
-- design 4.3).
--
-- Clients change products only through SECURITY DEFINER functions:
-- add_product_with_allergens (above) files a pending 'create' revision,
-- propose_product_correction a pending 'edit', vote_on_revision confirms or
-- rejects one and decides it when the rules allow, and review_queue lists
-- the revisions the caller can vote on, without user ids. Trusted =
-- reputation >= 100 or admin; two trusted confirmations accept (the product
-- then needs a barcode and a label photo), two trusted rejections reject;
-- a pending credible allergen correction keeps a checked product
-- 'under_review'; every decision locks the product row; verified is written
-- with status. The helpers in section 1 have no EXECUTE for clients.
--
-- Migration: supabase/migrations/20261225140000_add_verification_functions.sql (issue #646).
-- ---------------------------------------------------------------------------

-- 1. Internal helpers (no EXECUTE for clients) -----------------------------

-- The product's allergens as one object over the whole catalog:
-- { "<allergen id>": "contains" | "may_contain" | "absent" }.
create or replace function public.product_allergen_map(p_product_id uuid)
returns jsonb
language sql
stable
set search_path = ''
as $$
  select coalesce(jsonb_object_agg(
    a.id::text,
    case
      when exists (
        select 1 from public.product_allergens pa
        where pa.product_id = p_product_id
          and pa.allergen_id = a.id
          and pa.severity = 'contains'
      ) then 'contains'
      when exists (
        select 1 from public.product_allergens pa
        where pa.product_id = p_product_id
          and pa.allergen_id = a.id
          and pa.severity = 'may_contain'
      ) then 'may_contain'
      else 'absent'
    end
  ), '{}'::jsonb)
  from public.allergens a;
$$;

-- is_trusted_reviewer() for any account: reputation >= 100 or admin. A
-- deleted account (null id) is never trusted.
create or replace function public.is_trusted_account(p_user_id uuid)
returns boolean
language sql
stable
set search_path = ''
as $$
  select exists (
    select 1 from public.profiles pr
    where pr.id = p_user_id
      and (pr.reputation >= 100 or pr.is_admin = true)
  );
$$;

-- Whether the product would have a barcode and a label photo after the
-- changes (design D6: both are needed to become checked).
create or replace function public.revision_result_complete(
  p_changes jsonb,
  p_barcode text,
  p_label_photo_path text
)
returns boolean
language sql
immutable
set search_path = ''
as $$
  select nullif(btrim(case when p_changes ? 'barcode'
                           then p_changes ->> 'barcode'
                           else p_barcode end), '') is not null
     and nullif(btrim(case when p_changes ? 'label_photo_path'
                           then p_changes ->> 'label_photo_path'
                           else p_label_photo_path end), '') is not null;
$$;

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

-- Decides a pending revision from its votes, or leaves it pending. The
-- caller holds the product row lock. Returns the revision's state.
create or replace function public.decide_product_revision(p_revision_id uuid)
returns text
language plpgsql
set search_path = ''
as $$
declare
  r public.product_revisions%rowtype;
  p public.products%rowtype;
  v_confirms integer;
  v_rejects integer;
  v_previous jsonb;
  v_allergens jsonb;
begin
  select * into r from public.product_revisions where id = p_revision_id;
  if r.state <> 'pending' then
    return r.state;
  end if;
  select * into p from public.products where id = r.product_id;

  select count(*) filter (where v.vote = 'confirm'),
         count(*) filter (where v.vote = 'reject')
    into v_confirms, v_rejects
    from public.revision_votes v
    where v.revision_id = r.id
      and public.is_trusted_account(v.voter_id);

  if v_rejects >= 2 then
    update public.product_revisions
      set state = 'rejected', decided_at = now()
      where id = r.id;
    perform public.sync_product_check_status(r.product_id, false);
    return 'rejected';
  end if;

  if v_confirms >= 2
     and public.revision_result_complete(r.changes, p.barcode, p.label_photo_path) then
    -- products.barcode is unique. If another product took this barcode while
    -- the revision was pending, applying it would fail every deciding vote
    -- with 23505 and leave the revision pending forever. Close it as
    -- superseded (the voters did not judge it wrong, so it is not a
    -- rejection) and apply nothing.
    if r.changes ? 'barcode'
       and exists (
         select 1 from public.products o
         where o.barcode = r.changes ->> 'barcode' and o.id <> p.id
       )
    then
      update public.product_revisions
        set state = 'superseded', decided_at = now()
        where id = r.id;
      perform public.sync_product_check_status(p.id, false);
      return 'superseded';
    end if;

    select coalesce(jsonb_object_agg(
             k,
             case when k = 'allergens' then public.product_allergen_map(p.id)
                  else to_jsonb(p) -> k end
           ), '{}'::jsonb)
      into v_previous
      from jsonb_object_keys(r.changes) as k;

    update public.products set
      name_he = case when r.changes ? 'name_he' then r.changes ->> 'name_he' else name_he end,
      barcode = case when r.changes ? 'barcode' then r.changes ->> 'barcode' else barcode end,
      brand_id = case when r.changes ? 'brand_id' then (r.changes ->> 'brand_id')::uuid else brand_id end,
      category = case when r.changes ? 'category' then r.changes ->> 'category' else category end,
      ingredients = case when r.changes ? 'ingredients' then r.changes ->> 'ingredients' else ingredients end,
      is_kosher = case when r.changes ? 'is_kosher' then (r.changes ->> 'is_kosher')::boolean else is_kosher end,
      image_url = case when r.changes ? 'image_url' then r.changes ->> 'image_url' else image_url end,
      label_photo_path = case when r.changes ? 'label_photo_path' then r.changes ->> 'label_photo_path' else label_photo_path end,
      country_of_manufacture = case when r.changes ? 'country_of_manufacture' then r.changes ->> 'country_of_manufacture' else country_of_manufacture end,
      manufacturer_name = case when r.changes ? 'manufacturer_name' then r.changes ->> 'manufacturer_name' else manufacturer_name end,
      importer_name = case when r.changes ? 'importer_name' then r.changes ->> 'importer_name' else importer_name end
      where id = p.id;

    if r.changes ? 'allergens' then
      delete from public.product_allergens where product_id = p.id;
      insert into public.product_allergens (product_id, allergen_id, severity)
        select p.id, e.key::uuid, e.value
        from jsonb_each_text(r.changes -> 'allergens') as e
        where e.value in ('contains', 'may_contain');
    end if;

    update public.product_revisions
      set state = 'accepted', decided_at = now(), previous = v_previous
      where id = r.id;
    update public.product_revisions
      set state = 'superseded', decided_at = now()
      where product_id = p.id
        and kind = 'create'
        and state = 'pending'
        and id <> r.id;

    -- An allergen change is a full map over the catalog, so a pending edit
    -- still carries the values this revision just replaced, and accepting it
    -- later would silently undo this change. Rebase every pending edit that
    -- changes allergens onto the new map: an allergen it left as it was takes
    -- the new value, and one it changes itself keeps its own. An edit whose
    -- map now equals the product's changes no allergen: it loses the key, or
    -- is superseded when allergens were its only change.
    if r.changes ? 'allergens' then
      v_allergens := public.product_allergen_map(p.id);
      update public.product_revisions o
        set changes = o.changes || jsonb_build_object('allergens', (
              select jsonb_object_agg(
                       e.key,
                       case when e.value = v_previous -> 'allergens' -> e.key
                            then coalesce(v_allergens -> e.key, e.value)
                            else e.value end)
              from jsonb_each(o.changes -> 'allergens') as e))
        where o.product_id = p.id
          and o.kind = 'edit'
          and o.state = 'pending'
          and o.changes ? 'allergens';
      update public.product_revisions o
        set state = 'superseded', decided_at = now()
        where o.product_id = p.id
          and o.kind = 'edit'
          and o.state = 'pending'
          and o.changes = jsonb_build_object('allergens', v_allergens);
      update public.product_revisions o
        set changes = o.changes - 'allergens'
        where o.product_id = p.id
          and o.kind = 'edit'
          and o.state = 'pending'
          and o.changes -> 'allergens' = v_allergens;
    end if;

    perform public.sync_product_check_status(p.id, true);
    return 'accepted';
  end if;

  perform public.sync_product_check_status(r.product_id, false);
  return 'pending';
end;
$$;

revoke execute on function public.product_allergen_map(uuid) from public, anon, authenticated;
revoke execute on function public.is_trusted_account(uuid) from public, anon, authenticated;
revoke execute on function public.revision_result_complete(jsonb, text, text) from public, anon, authenticated;
revoke execute on function public.revision_is_credible_allergen_correction(uuid) from public, anon, authenticated;
revoke execute on function public.sync_product_check_status(uuid, boolean) from public, anon, authenticated;
revoke execute on function public.decide_product_revision(uuid) from public, anon, authenticated;

-- 3. propose_product_correction ---------------------------------------------

-- p_changes holds only product fields: name_he (non-blank text), barcode,
-- category, ingredients, image_url, label_photo_path,
-- country_of_manufacture, manufacturer_name, importer_name (text or null),
-- brand_id (an existing brand id or null), is_kosher (boolean) and allergens
-- (every catalog allergen id mapped to contains, may_contain or absent).
-- Fields equal to the current values are dropped; nothing left is an error,
-- and so is a blank barcode or label photo (the product could never become
-- checked). Returns the new revision id.
create or replace function public.propose_product_correction(
  p_product_id uuid,
  p_changes jsonb,
  p_reasons text[] default '{}',
  p_note text default null
)
returns uuid
language plpgsql
security definer set search_path = ''
as $$
declare
  caller_id uuid := auth.uid();
  p public.products%rowtype;
  v_key text;
  v_value jsonb;
  v_changes jsonb;
  v_revision_id uuid;
  v_barcode text;
begin
  if caller_id is null then
    raise exception 'propose_product_correction requires a signed-in session'
      using errcode = '42501';
  end if;
  if p_changes is null or jsonb_typeof(p_changes) <> 'object' then
    raise exception 'changes must be a JSON object' using errcode = '22023';
  end if;

  -- One decision at a time per product (design 4.3, rule 6).
  select * into p from public.products
    where id = p_product_id and not is_archived
    for update;
  if not found then
    raise exception 'product % not found', p_product_id using errcode = 'P0002';
  end if;

  for v_key, v_value in select e.key, e.value from jsonb_each(p_changes) as e loop
    if v_key = 'allergens' then
      if jsonb_typeof(v_value) <> 'object'
         or exists (
           select 1 from jsonb_each(v_value) as a
           where a.value not in ('"contains"'::jsonb, '"may_contain"'::jsonb, '"absent"'::jsonb)
         )
         or (select count(*) from jsonb_object_keys(v_value))
            <> (select count(*) from public.allergens)
         or exists (
           select 1 from public.allergens al where not v_value ? al.id::text
         )
      then
        raise exception 'allergens must list every catalog allergen as contains, may_contain or absent'
          using errcode = '22023';
      end if;
    elsif v_key = 'is_kosher' then
      if jsonb_typeof(v_value) <> 'boolean' then
        raise exception 'is_kosher must be true or false' using errcode = '22023';
      end if;
    elsif v_key = 'brand_id' then
      if jsonb_typeof(v_value) <> 'null'
         and (jsonb_typeof(v_value) <> 'string'
              or not exists (
                select 1 from public.brands b where b.id::text = v_value #>> '{}'
              ))
      then
        raise exception 'brand_id must be an existing brand or null' using errcode = '22023';
      end if;
    elsif v_key = 'name_he' then
      if jsonb_typeof(v_value) <> 'string' or btrim(v_value #>> '{}') = '' then
        raise exception 'name_he must be a non-empty text' using errcode = '22023';
      end if;
    elsif v_key in ('barcode', 'category', 'ingredients', 'image_url', 'label_photo_path',
                    'country_of_manufacture', 'manufacturer_name', 'importer_name') then
      if jsonb_typeof(v_value) not in ('string', 'null') then
        raise exception '% must be text or null', v_key using errcode = '22023';
      end if;
    else
      raise exception 'unknown product field %', v_key using errcode = '22023';
    end if;
  end loop;

  -- A new barcode must be a real product barcode and is compared and stored
  -- in its canonical form (#679), so a UPC-A equal to the current barcode is
  -- no change. A blank or null barcode is left to the removal check below.
  if nullif(btrim(p_changes ->> 'barcode'), '') is not null then
    v_barcode := public.canonical_barcode(p_changes ->> 'barcode');
    if v_barcode is null then
      raise exception 'the barcode is not a valid product barcode'
        using errcode = 'BC001';
    end if;
    if public.is_in_store_barcode(v_barcode) then
      raise exception 'the barcode is an in-store code'
        using errcode = 'BC002';
    end if;
    p_changes := jsonb_set(p_changes, '{barcode}', to_jsonb(v_barcode));
  end if;

  -- Keep only the fields that change.
  select coalesce(jsonb_object_agg(e.key, e.value), '{}'::jsonb)
    into v_changes
    from jsonb_each(p_changes) as e
    where e.value is distinct from (
      case when e.key = 'allergens' then public.product_allergen_map(p.id)
           else to_jsonb(p) -> e.key end
    );
  if v_changes = '{}'::jsonb then
    raise exception 'the correction changes nothing' using errcode = '22023';
  end if;

  -- A revision is accepted only if the product keeps a barcode and a label
  -- photo (revision_result_complete), and review_queue hides it otherwise.
  -- A correction that removes either could never be decided, and a credible
  -- allergen correction like that would keep a checked product under_review
  -- with no way out, so it is refused.
  if (v_changes ? 'barcode' and nullif(btrim(v_changes ->> 'barcode'), '') is null)
     or (v_changes ? 'label_photo_path'
         and nullif(btrim(v_changes ->> 'label_photo_path'), '') is null)
  then
    raise exception 'a correction cannot remove the barcode or the label photo'
      using errcode = '22023';
  end if;

  if v_changes ? 'barcode'
     and exists (
       select 1 from public.products o
       where o.barcode = v_changes ->> 'barcode' and o.id <> p.id
     )
  then
    raise exception 'barcode % belongs to another product', v_changes ->> 'barcode'
      using errcode = '23505';
  end if;

  insert into public.product_revisions (product_id, kind, changes, reasons, note, proposer_id)
  values (p.id, 'edit', v_changes, coalesce(p_reasons, '{}'), p_note, caller_id)
  returning id into v_revision_id;

  -- The proposer's own confirmation (a trusted proposer is the first one).
  insert into public.revision_votes (revision_id, voter_id, vote)
  values (v_revision_id, caller_id, 'confirm');

  -- A credible allergen correction puts a checked product under review now.
  perform public.sync_product_check_status(p.id, false);
  return v_revision_id;
end;
$$;

revoke execute on function public.propose_product_correction(uuid, jsonb, text[], text) from public, anon;
grant execute on function public.propose_product_correction(uuid, jsonb, text[], text) to authenticated;

-- 4. vote_on_revision -------------------------------------------------------

create or replace function public.vote_on_revision(
  p_revision_id uuid,
  p_vote text,
  p_reason text default null,
  p_via_scan boolean default false
)
returns table (revision_state text, product_status text)
language plpgsql
security definer set search_path = ''
as $$
declare
  caller_id uuid := auth.uid();
  v_product_id uuid;
  v_archived boolean;
  v_state text;
begin
  if caller_id is null then
    raise exception 'vote_on_revision requires a signed-in session'
      using errcode = '42501';
  end if;
  if p_vote is null or p_vote not in ('confirm', 'reject') then
    raise exception 'vote must be confirm or reject' using errcode = '22023';
  end if;
  if p_vote = 'reject' and nullif(btrim(p_reason), '') is null then
    raise exception 'a rejection needs a reason' using errcode = '22023';
  end if;

  select r.product_id into v_product_id
    from public.product_revisions r
    where r.id = p_revision_id;
  if not found then
    raise exception 'revision % not found', p_revision_id using errcode = 'P0002';
  end if;

  -- One decision at a time per product (design 4.3, rule 6): a second vote
  -- waits here until the first one commits, then sees it.
  select pr.is_archived into v_archived
    from public.products pr
    where pr.id = v_product_id
    for update;
  -- An archived product takes no votes, like propose_product_correction and
  -- review_queue: a revision filed before the archive must not apply its
  -- changes and bring the product back as checked.
  if v_archived then
    raise exception 'product % not found', v_product_id using errcode = 'P0002';
  end if;

  select r.state into v_state
    from public.product_revisions r
    where r.id = p_revision_id
    for update;
  if v_state <> 'pending' then
    raise exception 'revision % is already %', p_revision_id, v_state
      using errcode = '55000';
  end if;

  insert into public.revision_votes (revision_id, voter_id, vote, reason, via_scan)
  values (p_revision_id, caller_id, p_vote, nullif(btrim(p_reason), ''), coalesce(p_via_scan, false))
  on conflict on constraint revision_votes_one_per_account do nothing;
  if not found then
    raise exception 'this account already voted on revision %', p_revision_id
      using errcode = '23505';
  end if;

  v_state := public.decide_product_revision(p_revision_id);

  return query
    select v_state, pr.status
    from public.products pr
    where pr.id = v_product_id;
end;
$$;

revoke execute on function public.vote_on_revision(uuid, text, text, boolean) from public, anon;
grant execute on function public.vote_on_revision(uuid, text, text, boolean) to authenticated;

-- 5. review_queue -----------------------------------------------------------

-- At most p_limit (1 to 100, default 50) pending revisions, credible
-- allergen corrections first, then oldest first. current_values is the
-- product as it is now (allergens over the whole catalog, like changes).
-- confirmations and rejections count every vote; trusted_confirmations only
-- those that can decide. No proposer or voter ids.
create or replace function public.review_queue(p_limit integer default 50)
returns table (
  revision_id uuid,
  product_id uuid,
  kind text,
  changes jsonb,
  reasons text[],
  note text,
  created_at timestamptz,
  current_values jsonb,
  confirmations integer,
  trusted_confirmations integer,
  rejections integer,
  credible_allergen_correction boolean
)
language sql
stable
security definer set search_path = ''
as $$
  select
    r.id,
    r.product_id,
    r.kind,
    r.changes,
    r.reasons,
    r.note,
    r.created_at,
    jsonb_build_object(
      'name_he', p.name_he,
      'barcode', p.barcode,
      'brand_id', p.brand_id,
      'brand_name_he', b.name_he,
      'category', p.category,
      'ingredients', p.ingredients,
      'is_kosher', p.is_kosher,
      'image_url', p.image_url,
      'label_photo_path', p.label_photo_path,
      'country_of_manufacture', p.country_of_manufacture,
      'manufacturer_name', p.manufacturer_name,
      'importer_name', p.importer_name,
      'status', p.status,
      'allergens', public.product_allergen_map(p.id)
    ),
    (select count(*) from public.revision_votes v
      where v.revision_id = r.id and v.vote = 'confirm')::integer,
    (select count(*) from public.revision_votes v
      where v.revision_id = r.id and v.vote = 'confirm'
        and public.is_trusted_account(v.voter_id))::integer,
    (select count(*) from public.revision_votes v
      where v.revision_id = r.id and v.vote = 'reject')::integer,
    public.revision_is_credible_allergen_correction(r.id)
  from public.product_revisions r
  join public.products p on p.id = r.product_id
  left join public.brands b on b.id = p.brand_id
  where auth.uid() is not null
    and r.state = 'pending'
    and not p.is_archived
    and public.revision_result_complete(r.changes, p.barcode, p.label_photo_path)
    and not exists (
      select 1 from public.revision_votes v
      where v.revision_id = r.id and v.voter_id = auth.uid()
    )
  order by public.revision_is_credible_allergen_correction(r.id) desc, r.created_at, r.id
  limit least(greatest(coalesce(p_limit, 50), 1), 100);
$$;

revoke execute on function public.review_queue(integer) from public, anon;
grant execute on function public.review_queue(integer) to authenticated;

-- ---------------------------------------------------------------------------
-- The caller's own contributions and votes (issue #650).
--
-- my_contributions() backs "היסטוריית תרומות": every revision the caller
-- proposed, with what a waiting one still needs. my_votes() backs "ביקורות
-- שלי": the caller's votes on other people's revisions. Own rows only,
-- enforced here (clients cannot read proposer_id); no user id is returned.
--
-- Migration: supabase/migrations/20261225160000_add_my_contributions_functions.sql (issue #650).
-- ---------------------------------------------------------------------------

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

-- ---------------------------------------------------------------------------
-- Admin moderation (issue #656). Migration: supabase/migrations/20261225180000_add_moderation_functions.sql.
-- admin_merge_products: issue #720, supabase/migrations/20261227200000_merge_keeps_allergen_warnings.sql.
-- The functions behind scripts/moderate.dart: founders, merge, remove,
-- restore, discontinue, revert and the open-work list. EXECUTE for
-- service_role only; the helpers are not callable by clients. Every write
-- function is a dry run unless p_apply. See the migration header.
-- ---------------------------------------------------------------------------

alter table public.product_revisions
  drop constraint if exists product_revisions_kind_check;
alter table public.product_revisions
  add constraint product_revisions_kind_check
  check (kind in ('create', 'edit', 'moderation'));

-- 2. Internal helpers (no EXECUTE for clients) -------------------------------

-- An accepted 'moderation' revision: what an admin changed and the values it
-- replaced. reasons holds the action.
create or replace function public.record_moderation_revision(
  p_product_id uuid,
  p_action text,
  p_changes jsonb,
  p_previous jsonb,
  p_note text
)
returns uuid
language sql
set search_path = ''
as $$
  insert into public.product_revisions
    (product_id, kind, changes, previous, reasons, note, state, decided_at)
  values
    (p_product_id, 'moderation', p_changes, p_previous, array[p_action],
     nullif(btrim(p_note), ''), 'accepted', now())
  returning id;
$$;

-- A re-check: a pending 'edit' with no changes. Two trusted confirmations of
-- the product as it is make it checked again (decide_product_revision). At
-- most one open re-check per product.
create or replace function public.open_recheck_revision(p_product_id uuid, p_note text)
returns uuid
language plpgsql
set search_path = ''
as $$
declare
  v_id uuid;
begin
  select r.id into v_id
    from public.product_revisions r
    where r.product_id = p_product_id
      and r.kind = 'edit'
      and r.state = 'pending'
      and r.changes = '{}'::jsonb
    limit 1;
  if v_id is null then
    insert into public.product_revisions (product_id, kind, changes, reasons, note)
    values (p_product_id, 'edit', '{}'::jsonb, array['recheck'], p_note)
    returning id into v_id;
  end if;
  return v_id;
end;
$$;

-- After an admin replaced the product's allergens (p_replaced = the map it
-- had before), rebase every pending revision that sets allergens onto the new
-- map, as decide_product_revision does after an accepted allergen change, so
-- accepting it later cannot silently undo the admin's change. A pending
-- 'create' is rebased too (its acceptance applies its allergens).
create or replace function public.rebase_pending_allergen_edits(
  p_product_id uuid,
  p_replaced jsonb
)
returns void
language plpgsql
set search_path = ''
as $$
declare
  v_allergens jsonb := public.product_allergen_map(p_product_id);
begin
  update public.product_revisions o
    set changes = o.changes || jsonb_build_object('allergens', (
          select jsonb_object_agg(
                   e.key,
                   case when e.value = p_replaced -> e.key
                        then coalesce(v_allergens -> e.key, e.value)
                        else e.value end)
          from jsonb_each(o.changes -> 'allergens') as e))
    where o.product_id = p_product_id
      and o.kind in ('create', 'edit')
      and o.state = 'pending'
      and o.changes ? 'allergens';
  update public.product_revisions o
    set state = 'superseded', decided_at = now()
    where o.product_id = p_product_id
      and o.kind = 'edit'
      and o.state = 'pending'
      and o.changes = jsonb_build_object('allergens', v_allergens);
  update public.product_revisions o
    set changes = o.changes - 'allergens'
    where o.product_id = p_product_id
      and o.kind = 'edit'
      and o.state = 'pending'
      and o.changes -> 'allergens' = v_allergens;
end;
$$;

revoke execute on function public.record_moderation_revision(uuid, text, jsonb, jsonb, text) from public, anon, authenticated;
revoke execute on function public.open_recheck_revision(uuid, text) from public, anon, authenticated;
revoke execute on function public.rebase_pending_allergen_edits(uuid, jsonb) from public, anon, authenticated;

-- 3. Admin functions (EXECUTE for service_role only) -------------------------

-- Grants or revokes the founder mark of the account with this email.
create or replace function public.admin_set_founder(
  p_email text,
  p_is_founder boolean,
  p_apply boolean default false
)
returns jsonb
language plpgsql
security definer set search_path = ''
as $$
declare
  v_apply boolean := coalesce(p_apply, false);
  v_user_id uuid;
  v_profile public.profiles%rowtype;
  v_action text;
  v_before jsonb;
  v_reputation integer;
begin
  if nullif(btrim(p_email), '') is null or p_is_founder is null then
    raise exception 'an email and the founder flag are required' using errcode = '22023';
  end if;
  select u.id into v_user_id from auth.users u
    where lower(u.email) = lower(btrim(p_email)) order by u.created_at limit 1;
  if v_user_id is null then
    raise exception 'no account with the email %', btrim(p_email) using errcode = 'P0002';
  end if;
  select * into v_profile from public.profiles pr where pr.id = v_user_id for update;
  if not found then
    raise exception 'account % has no profile', v_user_id using errcode = 'P0002';
  end if;
  v_action := case when p_is_founder then 'founder grant' else 'founder revoke' end;
  v_before := jsonb_build_object('is_founder', v_profile.is_founder, 'reputation', v_profile.reputation);
  if v_profile.is_founder = p_is_founder then
    return jsonb_build_object('action', v_action, 'user_id', v_user_id, 'changed', false,
      'applied', false, 'before', v_before, 'after', v_before);
  end if;
  v_reputation := case when p_is_founder then v_profile.reputation + 500
                       else greatest(v_profile.reputation - 500, 0) end;
  if v_apply then
    update public.profiles set is_founder = p_is_founder, reputation = v_reputation
      where id = v_user_id;
  end if;
  return jsonb_build_object('action', v_action, 'user_id', v_user_id, 'changed', true,
    'applied', v_apply, 'before', v_before,
    'after', jsonb_build_object('is_founder', p_is_founder, 'reputation', v_reputation));
end;
$$;

revoke execute on function public.admin_set_founder(text, boolean, boolean) from public, anon, authenticated;
grant execute on function public.admin_set_founder(text, boolean, boolean) to service_role;

-- Merges the source product into the target: the target is kept. The target
-- takes the higher severity of each allergen and the source's pending
-- allergen corrections (#720).
create or replace function public.admin_merge_products(
  p_source_id uuid,
  p_target_id uuid,
  p_note text default null,
  p_apply boolean default false
)
returns jsonb
language plpgsql
security definer set search_path = ''
as $$
declare
  v_apply boolean := coalesce(p_apply, false);
  s public.products%rowtype;
  t public.products%rowtype;
  v_move_barcode boolean;
  v_source_map jsonb;
  v_target_map jsonb;
  v_merged_map jsonb;
  v_raise boolean;
  v_differences jsonb;
  v_moves jsonb;
  v_moved integer;
  v_credible_moved boolean;
  v_was_checked boolean;
  v_recheck boolean;
  v_target_status text;
  v_target_changes jsonb;
  v_target_previous jsonb;
  v_before jsonb;
  v_after jsonb;
  v_favorites integer;
  v_superseded integer;
begin
  if p_source_id is null or p_target_id is null or p_source_id = p_target_id then
    raise exception 'merge needs two different products' using errcode = '22023';
  end if;
  -- Lock both rows in id order, so two merges cannot deadlock.
  perform 1 from public.products pr where pr.id in (p_source_id, p_target_id)
    order by pr.id for update;
  select * into s from public.products where id = p_source_id;
  if not found then
    raise exception 'product % not found', p_source_id using errcode = 'P0002';
  end if;
  select * into t from public.products where id = p_target_id;
  if not found then
    raise exception 'product % not found', p_target_id using errcode = 'P0002';
  end if;
  if s.merged_into = t.id then
    return jsonb_build_object('action', 'merge', 'product_id', s.id, 'name_he', s.name_he,
      'target_id', t.id, 'target_name_he', t.name_he, 'changed', false, 'applied', false,
      'before', '{}'::jsonb, 'after', '{}'::jsonb);
  end if;
  if s.merged_into is not null then
    raise exception 'product % was already merged into %', s.id, s.merged_into
      using errcode = '55000';
  end if;
  if t.is_archived then
    raise exception 'target % is removed or merged; restore it, or merge into its target', t.id
      using errcode = '55000';
  end if;

  v_move_barcode := s.barcode is not null and t.barcode is null;

  -- Allergens: the target takes the higher severity of the two for every
  -- allergen, so a merge only adds warnings and never removes one.
  v_source_map := public.product_allergen_map(s.id);
  v_target_map := public.product_allergen_map(t.id);
  select coalesce(jsonb_object_agg(e.key,
           case when array_position(array['absent', 'may_contain', 'contains'], v_source_map ->> e.key)
                     > array_position(array['absent', 'may_contain', 'contains'], e.value)
                then v_source_map ->> e.key
                else e.value end), '{}'::jsonb)
    into v_merged_map
    from jsonb_each_text(v_target_map) as e;
  v_raise := v_merged_map <> v_target_map;

  select coalesce(jsonb_agg(jsonb_build_object(
           'allergen', a.name_en,
           'source', v_source_map ->> a.id::text,
           'target', v_target_map ->> a.id::text,
           'target_after', v_merged_map ->> a.id::text) order by a.name_en), '[]'::jsonb)
    into v_differences
    from public.allergens a
    where v_source_map ->> a.id::text is distinct from v_target_map ->> a.id::text;

  -- The source's pending allergen corrections, rebased from the source's map
  -- onto the target's merged map as decide_product_revision rebases: an
  -- allergen the correction left as it was takes the target's value, one it
  -- changes keeps its own. One that then changes nothing is not moved.
  select coalesce(jsonb_agg(jsonb_build_object('id', m.id, 'allergens', m.allergens,
           'credible', m.credible) order by m.created_at, m.id), '[]'::jsonb)
    into v_moves
    from (
      select r.id, r.created_at,
             public.revision_is_credible_allergen_correction(r.id) as credible,
             (select jsonb_object_agg(e.key,
                       case when e.value = v_source_map -> e.key
                            then coalesce(v_merged_map -> e.key, e.value)
                            else e.value end)
                from jsonb_each(r.changes -> 'allergens') as e) as allergens
        from public.product_revisions r
        where r.product_id = s.id and r.kind = 'edit' and r.state = 'pending' and r.changes ? 'allergens'
    ) m
    where m.allergens <> v_merged_map;
  v_moved := jsonb_array_length(v_moves);
  v_credible_moved := exists (
    select 1 from jsonb_array_elements(v_moves) as x where (x.value ->> 'credible')::boolean);

  -- The target's status after the merge. An allergen it gains was never
  -- checked on it: a checked target becomes unchecked with a re-check.
  -- Otherwise a checked target is under_review while a credible allergen
  -- correction is pending on it (its own or a moved one).
  v_was_checked := t.status in ('checked', 'under_review');
  v_recheck := v_raise and v_was_checked;
  v_target_status := case
    when v_recheck or not v_was_checked then 'unchecked'
    when v_credible_moved or exists (
           select 1 from public.product_revisions r
           where r.product_id = t.id and r.state = 'pending'
             and public.revision_is_credible_allergen_correction(r.id)) then 'under_review'
    else 'checked' end;

  v_before := jsonb_build_object(
    'source', jsonb_build_object('is_archived', s.is_archived, 'merged_into', s.merged_into,
      'status', s.status, 'verified', s.verified, 'barcode', s.barcode),
    'target', jsonb_build_object('barcode', t.barcode, 'status', t.status,
      'verified', t.verified));
  v_after := jsonb_build_object(
    'source', jsonb_build_object('is_archived', true, 'merged_into', t.id,
      'status', 'unchecked', 'verified', false,
      'barcode', case when v_move_barcode then null else s.barcode end),
    'target', jsonb_build_object('barcode', coalesce(t.barcode, s.barcode),
      'status', v_target_status, 'verified', v_target_status = 'checked'));
  select count(*) into v_favorites from public.favorites f where f.product_id = s.id;
  select count(*) - v_moved into v_superseded from public.product_revisions r
    where r.product_id = s.id and r.state = 'pending';

  -- The target's merge_target revision: what changed on it.
  select coalesce(jsonb_object_agg(e.key, e.value), '{}'::jsonb)
    into v_target_changes
    from jsonb_each(v_after -> 'target') as e
    where e.value is distinct from v_before -> 'target' -> e.key;
  select coalesce(jsonb_object_agg(k, v_before -> 'target' -> k), '{}'::jsonb)
    into v_target_previous
    from jsonb_object_keys(v_target_changes) as k;
  if v_raise then
    v_target_changes := v_target_changes || jsonb_build_object('allergens', v_merged_map);
    v_target_previous := v_target_previous || jsonb_build_object('allergens', v_target_map);
  end if;

  if v_apply then
    update public.products
      set is_archived = true, merged_into = t.id, status = 'unchecked', verified = false,
          barcode = case when v_move_barcode then null else barcode end
      where id = s.id;
    if v_move_barcode then
      update public.products set barcode = s.barcode where id = t.id;
    end if;
    if v_raise then
      delete from public.product_allergens pa where pa.product_id = t.id;
      insert into public.product_allergens (product_id, allergen_id, severity)
        select t.id, e.key::uuid, e.value from jsonb_each_text(v_merged_map) as e
        where e.value in ('contains', 'may_contain');
      -- The target's own pending allergen edits, before the moved ones join
      -- them (those are already rebased onto v_merged_map).
      perform public.rebase_pending_allergen_edits(t.id, v_target_map);
    end if;
    update public.product_revisions r
      set product_id = t.id, changes = jsonb_build_object('allergens', x.value -> 'allergens')
      from jsonb_array_elements(v_moves) as x
      where r.id = (x.value ->> 'id')::uuid;
    -- No chains: products merged into the source now point to the target.
    update public.products set merged_into = t.id where merged_into = s.id;
    insert into public.favorites (user_id, product_id, created_at)
      select f.user_id, t.id, f.created_at from public.favorites f where f.product_id = s.id
      on conflict (user_id, product_id) do nothing;
    delete from public.favorites f where f.product_id = s.id;
    -- An archived product takes no votes, so its other pending revisions are
    -- closed.
    update public.product_revisions r set state = 'superseded', decided_at = now()
      where r.product_id = s.id and r.state = 'pending';
    if v_recheck then
      update public.products set status = 'unchecked', verified = false where id = t.id;
      perform public.open_recheck_revision(t.id, 'בדיקה חוזרת: מוצר כפול מוזג לתוכו');
    else
      perform public.sync_product_check_status(t.id, false);
    end if;
    if v_target_changes <> '{}'::jsonb then
      perform public.record_moderation_revision(t.id, 'merge_target', v_target_changes,
        v_target_previous, p_note);
    end if;
    perform public.record_moderation_revision(s.id, 'merge', v_after -> 'source',
      v_before -> 'source', p_note);
  end if;

  return jsonb_build_object('action', 'merge', 'product_id', s.id, 'name_he', s.name_he,
    'target_id', t.id, 'target_name_he', t.name_he, 'changed', true, 'applied', v_apply,
    'barcode_moved', v_move_barcode, 'favorites_moved', v_favorites,
    'revisions_superseded', v_superseded, 'corrections_moved', v_moved,
    'recheck', v_recheck, 'allergen_differences', v_differences,
    'before', v_before, 'after', v_after);
end;
$$;

revoke execute on function public.admin_merge_products(uuid, uuid, text, boolean) from public, anon, authenticated;
grant execute on function public.admin_merge_products(uuid, uuid, text, boolean) to service_role;

-- Removes (archives) a product and ends its checked state.
create or replace function public.admin_remove_product(
  p_product_id uuid,
  p_note text default null,
  p_apply boolean default false
)
returns jsonb
language plpgsql
security definer set search_path = ''
as $$
declare
  v_apply boolean := coalesce(p_apply, false);
  p public.products%rowtype;
  v_before jsonb;
  v_after jsonb;
  v_changed boolean;
begin
  select * into p from public.products where id = p_product_id for update;
  if not found then
    raise exception 'product % not found', p_product_id using errcode = 'P0002';
  end if;
  if p.merged_into is not null then
    raise exception 'product % was merged into %', p.id, p.merged_into using errcode = '55000';
  end if;

  v_before := jsonb_build_object('is_archived', p.is_archived, 'status', p.status,
    'verified', p.verified);
  v_after := jsonb_build_object('is_archived', true, 'status', 'unchecked', 'verified', false);
  -- A product archived the old way but still checked is changed.
  v_changed := v_before <> v_after;

  -- Pending revisions stay pending: votes resume after a restore.
  if v_apply and v_changed then
    update public.products set is_archived = true, status = 'unchecked', verified = false
      where id = p.id;
    perform public.record_moderation_revision(p.id, 'remove', v_after, v_before, p_note);
  end if;

  return jsonb_build_object('action', 'remove', 'product_id', p.id, 'name_he', p.name_he,
    'changed', v_changed, 'applied', v_apply and v_changed,
    'before', v_before, 'after', v_after);
end;
$$;

revoke execute on function public.admin_remove_product(uuid, text, boolean) from public, anon, authenticated;
grant execute on function public.admin_remove_product(uuid, text, boolean) to service_role;

-- Restores a removed product, unchecked, optionally adding contains allergens.
create or replace function public.admin_restore_product(
  p_product_id uuid,
  p_add_contains text[] default '{}',
  p_note text default null,
  p_apply boolean default false
)
returns jsonb
language plpgsql
security definer set search_path = ''
as $$
declare
  v_apply boolean := coalesce(p_apply, false);
  p public.products%rowtype;
  v_add uuid[];
  v_unknown text[];
  v_map_before jsonb;
  v_map_after jsonb;
  v_was_checked boolean;
  v_before jsonb;
  v_after jsonb;
begin
  select * into p from public.products where id = p_product_id for update;
  if not found then
    raise exception 'product % not found', p_product_id using errcode = 'P0002';
  end if;
  if p.merged_into is not null then
    raise exception 'product % was merged into %; open that product instead', p.id, p.merged_into
      using errcode = '55000';
  end if;

  -- Allergens to add as contains: catalog id, English or Hebrew name.
  select coalesce(array_agg(x.v), '{}') into v_unknown
    from unnest(coalesce(p_add_contains, '{}')) as x(v)
    where not exists (
      select 1 from public.allergens a
      where btrim(x.v) in (a.id::text, a.name_he) or lower(btrim(x.v)) = lower(a.name_en));
  if cardinality(v_unknown) > 0 then
    raise exception 'unknown allergen(s): %', array_to_string(v_unknown, ', ')
      using errcode = '22023';
  end if;
  select coalesce(array_agg(a.id), '{}') into v_add
    from public.allergens a
    where exists (
      select 1 from unnest(coalesce(p_add_contains, '{}')) as x(v)
      where btrim(x.v) in (a.id::text, a.name_he) or lower(btrim(x.v)) = lower(a.name_en));

  if not p.is_archived then
    if cardinality(v_add) > 0 then
      raise exception 'product % is not removed; file a correction instead', p.id
        using errcode = '55000';
    end if;
    v_before := jsonb_build_object('is_archived', false, 'status', p.status, 'verified', p.verified);
    return jsonb_build_object('action', 'restore', 'product_id', p.id, 'name_he', p.name_he,
      'changed', false, 'applied', false, 'before', v_before, 'after', v_before);
  end if;

  v_map_before := public.product_allergen_map(p.id);
  select v_map_before || coalesce(jsonb_object_agg(a::text, 'contains'::text), '{}'::jsonb)
    into v_map_after
    from unnest(v_add) as a;

  -- Checked before it was removed (or archived the old way while checked).
  v_was_checked := p.status in ('checked', 'under_review')
    or coalesce((
      select r.previous ->> 'status' in ('checked', 'under_review')
      from public.product_revisions r
      where r.product_id = p.id and r.kind = 'moderation' and r.state = 'accepted'
        and 'remove' = any(r.reasons)
      order by r.created_at desc
      limit 1), false);

  v_before := jsonb_build_object('is_archived', true, 'status', p.status, 'verified', p.verified);
  v_after := jsonb_build_object('is_archived', false, 'status', 'unchecked', 'verified', false);
  if v_map_after <> v_map_before then
    v_before := v_before || jsonb_build_object('allergens', v_map_before);
    v_after := v_after || jsonb_build_object('allergens', v_map_after);
  end if;

  if v_apply then
    update public.products set is_archived = false, status = 'unchecked', verified = false
      where id = p.id;
    if v_map_after <> v_map_before then
      delete from public.product_allergens pa
        where pa.product_id = p.id and pa.allergen_id = any(v_add);
      insert into public.product_allergens (product_id, allergen_id, severity)
        select p.id, a, 'contains' from unnest(v_add) as a;
      perform public.rebase_pending_allergen_edits(p.id, v_map_before);
    end if;
    perform public.record_moderation_revision(p.id, 'restore', v_after, v_before, p_note);
    if v_was_checked then
      perform public.open_recheck_revision(p.id, 'בדיקה חוזרת: המוצר הוחזר למאגר');
    end if;
  end if;

  return jsonb_build_object('action', 'restore', 'product_id', p.id, 'name_he', p.name_he,
    'changed', true, 'applied', v_apply, 'before', v_before, 'after', v_after,
    'recheck', v_was_checked,
    'added_contains', (select coalesce(jsonb_agg(a.name_en order by a.name_en), '[]'::jsonb)
                       from public.allergens a where a.id = any(v_add)));
end;
$$;

revoke execute on function public.admin_restore_product(uuid, text[], text, boolean) from public, anon, authenticated;
grant execute on function public.admin_restore_product(uuid, text[], text, boolean) to service_role;

-- Marks a product discontinued (still found, shown with a note) or clears it.
create or replace function public.admin_set_discontinued(
  p_product_id uuid,
  p_discontinued boolean,
  p_note text default null,
  p_apply boolean default false
)
returns jsonb
language plpgsql
security definer set search_path = ''
as $$
declare
  v_apply boolean := coalesce(p_apply, false);
  p public.products%rowtype;
  v_before jsonb;
  v_after jsonb;
  v_changed boolean;
begin
  if p_discontinued is null then
    raise exception 'the discontinued flag is required' using errcode = '22023';
  end if;
  select * into p from public.products where id = p_product_id for update;
  if not found then
    raise exception 'product % not found', p_product_id using errcode = 'P0002';
  end if;

  v_before := jsonb_build_object('is_discontinued', p.is_discontinued);
  v_after := jsonb_build_object('is_discontinued', p_discontinued);
  v_changed := v_before <> v_after;

  if v_apply and v_changed then
    update public.products set is_discontinued = p_discontinued where id = p.id;
    perform public.record_moderation_revision(p.id,
      case when p_discontinued then 'discontinue' else 'undiscontinue' end,
      v_after, v_before, p_note);
  end if;

  return jsonb_build_object(
    'action', case when p_discontinued then 'discontinue' else 'undiscontinue' end,
    'product_id', p.id, 'name_he', p.name_he,
    'changed', v_changed, 'applied', v_apply and v_changed,
    'before', v_before, 'after', v_after);
end;
$$;

revoke execute on function public.admin_set_discontinued(uuid, boolean, text, boolean) from public, anon, authenticated;
grant execute on function public.admin_set_discontinued(uuid, boolean, text, boolean) to service_role;

-- Puts back the previous values of an accepted correction (design 4.3 rule 8).
create or replace function public.admin_revert_revision(
  p_revision_id uuid,
  p_note text default null,
  p_apply boolean default false
)
returns jsonb
language plpgsql
security definer set search_path = ''
as $$
declare
  v_apply boolean := coalesce(p_apply, false);
  r public.product_revisions%rowtype;
  p public.products%rowtype;
  v_marker text;
  v_changes jsonb;
  v_previous jsonb;
begin
  select * into r from public.product_revisions where id = p_revision_id;
  if not found then
    raise exception 'revision % not found', p_revision_id using errcode = 'P0002';
  end if;
  if r.kind <> 'edit' or r.state <> 'accepted' or coalesce(r.previous, '{}'::jsonb) = '{}'::jsonb then
    raise exception 'revision % is not an accepted correction with previous values', r.id
      using errcode = '22023';
  end if;
  select * into p from public.products where id = r.product_id for update;
  if p.is_archived then
    raise exception 'product % is removed or merged; restore it first', p.id using errcode = '55000';
  end if;

  v_marker := 'revert:' || r.id::text;
  if exists (select 1 from public.product_revisions o
             where o.product_id = p.id and o.state = 'accepted' and v_marker = any(o.reasons)) then
    return jsonb_build_object('action', 'revert', 'revision_id', r.id, 'product_id', p.id,
      'name_he', p.name_he, 'changed', false, 'applied', false,
      'before', '{}'::jsonb, 'after', '{}'::jsonb);
  end if;
  if exists (
    select 1 from public.product_revisions o
    where o.product_id = p.id and o.id <> r.id and o.state = 'accepted'
      and o.decided_at > r.decided_at
      and exists (select 1 from jsonb_object_keys(o.changes) as k where r.changes ? k)
  ) then
    raise exception 'a later accepted revision changed the same fields; revert that one first'
      using errcode = '55000';
  end if;

  select coalesce(jsonb_object_agg(e.key, e.value), '{}'::jsonb) into v_changes
    from jsonb_each(r.previous) as e
    where e.value is distinct from (
      case when e.key = 'allergens' then public.product_allergen_map(p.id)
           else to_jsonb(p) -> e.key end);
  if v_changes = '{}'::jsonb then
    return jsonb_build_object('action', 'revert', 'revision_id', r.id, 'product_id', p.id,
      'name_he', p.name_he, 'changed', false, 'applied', false,
      'before', '{}'::jsonb, 'after', '{}'::jsonb);
  end if;
  select coalesce(jsonb_object_agg(k,
           case when k = 'allergens' then public.product_allergen_map(p.id)
                else to_jsonb(p) -> k end), '{}'::jsonb)
    into v_previous
    from jsonb_object_keys(v_changes) as k;
  if nullif(btrim(v_changes ->> 'barcode'), '') is not null
     and exists (select 1 from public.products o
                 where o.barcode = v_changes ->> 'barcode' and o.id <> p.id) then
    raise exception 'barcode % belongs to another product', v_changes ->> 'barcode'
      using errcode = '23505';
  end if;

  if v_apply then
    -- Same field list as decide_product_revision, from v_changes.
    update public.products set
      name_he = case when v_changes ? 'name_he' then v_changes ->> 'name_he' else name_he end,
      barcode = case when v_changes ? 'barcode' then v_changes ->> 'barcode' else barcode end,
      brand_id = case when v_changes ? 'brand_id' then (v_changes ->> 'brand_id')::uuid else brand_id end,
      category = case when v_changes ? 'category' then v_changes ->> 'category' else category end,
      ingredients = case when v_changes ? 'ingredients' then v_changes ->> 'ingredients' else ingredients end,
      is_kosher = case when v_changes ? 'is_kosher' then (v_changes ->> 'is_kosher')::boolean else is_kosher end,
      image_url = case when v_changes ? 'image_url' then v_changes ->> 'image_url' else image_url end,
      label_photo_path = case when v_changes ? 'label_photo_path' then v_changes ->> 'label_photo_path' else label_photo_path end,
      country_of_manufacture = case when v_changes ? 'country_of_manufacture' then v_changes ->> 'country_of_manufacture' else country_of_manufacture end,
      manufacturer_name = case when v_changes ? 'manufacturer_name' then v_changes ->> 'manufacturer_name' else manufacturer_name end,
      importer_name = case when v_changes ? 'importer_name' then v_changes ->> 'importer_name' else importer_name end
      where id = p.id;
    if v_changes ? 'allergens' then
      delete from public.product_allergens where product_id = p.id;
      insert into public.product_allergens (product_id, allergen_id, severity)
        select p.id, e.key::uuid, e.value
        from jsonb_each_text(v_changes -> 'allergens') as e
        where e.value in ('contains', 'may_contain');
      perform public.rebase_pending_allergen_edits(p.id, v_previous -> 'allergens');
    end if;
    insert into public.product_revisions
      (product_id, kind, changes, previous, reasons, note, state, decided_at)
    values (p.id, 'edit', v_changes, v_previous, array['revert', v_marker],
            nullif(btrim(p_note), ''), 'accepted', now());
    -- The previous values may never have been checked: check again.
    update public.products set status = 'unchecked', verified = false where id = p.id;
    perform public.open_recheck_revision(p.id, 'בדיקה חוזרת: תיקון בוטל');
  end if;

  return jsonb_build_object('action', 'revert', 'revision_id', r.id, 'product_id', p.id,
    'name_he', p.name_he, 'changed', true, 'applied', v_apply,
    'before', v_previous, 'after', v_changes, 'recheck', true);
end;
$$;

revoke execute on function public.admin_revert_revision(uuid, text, boolean) from public, anon, authenticated;
grant execute on function public.admin_revert_revision(uuid, text, boolean) to service_role;

-- Open work for the admins, oldest first within each category.
create or replace function public.admin_open_work(p_limit integer default 100)
returns table (
  category text,
  product_id uuid,
  product_name_he text,
  barcode text,
  product_archived boolean,
  item_id uuid,
  created_at timestamptz,
  detail text
)
language sql
stable
security definer set search_path = ''
as $$
  select w.category, w.product_id, p.name_he, p.barcode, p.is_archived,
         w.item_id, w.created_at, w.detail
  from (
    select 'credible_allergen_correction'::text as category, 1 as rank,
           r.product_id, r.id as item_id, r.created_at,
           concat_ws(' | ', nullif(array_to_string(r.reasons, ', '), ''), r.note) as detail
      from public.product_revisions r
      where r.state = 'pending'
        and public.revision_is_credible_allergen_correction(r.id)
    union all
    select 'product_not_exists', 2, f.product_id, f.id, f.submitted_at, f.message
      from public.feedback_reports f
      where not f.resolved and f.type::text = 'product_not_exists'
    union all
    select 'allergen_report', 3, f.product_id, f.id, f.submitted_at, f.message
      from public.feedback_reports f
      where not f.resolved and f.type::text = 'allergens_wrong'
  ) w
  join public.products p on p.id = w.product_id
  order by w.rank, w.created_at, w.item_id
  limit least(greatest(coalesce(p_limit, 100), 1), 500);
$$;

revoke execute on function public.admin_open_work(integer) from public, anon, authenticated;
grant execute on function public.admin_open_work(integer) to service_role;

-- ---------------------------------------------------------------------------
-- Account deletion (issue #654, community-verification design B10).
--
-- delete_my_account() deletes the caller's auth user, and only the caller's
-- (it takes no argument). The profile, favorites, reviews, identities and
-- sessions go by cascade; product revisions and votes stay with the user id
-- set to null; the account's auth audit log entries, sign-in flows and
-- refresh tokens are deleted with it. Before any auth user is deleted (this
-- function, the dashboard, the anonymous purge), on_auth_user_deleted keeps
-- its credible allergen corrections credible (credible_at, above) and clears
-- its id from pending_reviews. profiles_trust_lost_keeps_corrections does
-- the same before an account stops being trusted (founder revoke), so
-- neither can turn a product under review green.
--
-- Migration: supabase/migrations/20261227210000_add_account_deletion.sql (issue #654).
-- ---------------------------------------------------------------------------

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

revoke execute on function public.keep_credible_corrections_of(uuid) from public, anon, authenticated;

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

create trigger on_auth_user_deleted
  before delete on auth.users
  for each row execute function public.handle_deleted_user();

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

create trigger profiles_trust_lost_keeps_corrections
  before update of reputation, is_admin on public.profiles
  for each row
  when ((old.reputation >= 100 or old.is_admin)
        and not (new.reputation >= 100 or new.is_admin))
  execute function public.handle_trust_lost();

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
