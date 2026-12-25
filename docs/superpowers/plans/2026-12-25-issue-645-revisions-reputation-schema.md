# Issue #645: product revisions, votes, check status and reputation (tables and access rules) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.
>
> **Pipeline execution agent:** execute inline, task by task, in order; do not spawn sub-agents. `<repo>` stands for the repository root (your checkout). Substitute your real path when you run a command, but never write it into anything committed or published (plan, migration, PR body, issue comment). Run ONE shell command per tool call: no `&&`, `;` or `|` chaining of separate commands (a SQL string passed to `psql -c` may contain `;`). Flutter/Dart commands run with `env -C <repo>/app ...` (never `cd app`).

**Goal:** the database holds the community-verification structure of design §4.2 (product check status and identity columns, reputation and founder flags that clients cannot change, `product_revisions`, `revision_votes`, `is_trusted_reviewer()`) with access rules that let clients read revisions without user ids and only their own votes, and never write either table.

**Architecture:** DB-only change plus one E2E seed line. One new idempotent migration (`add column if not exists`, `create table if not exists`, `create or replace`, `drop ... if exists` then `create`, a guarded backfill, `revoke all` then column `grant select`) and the same definitions in `supabase/schema.sql`. Writes to the two new tables are denied twice: RLS has only `for select` policies, and `anon` / `authenticated` lose every table privilege except `select` (on `product_revisions` a column grant that leaves out `proposer_id`). `reputation` / `is_founder` are frozen by a new trigger `guard_profiles_trust` that keys on `current_user`, so a SECURITY DEFINER function (#646, #662) can change reputation for a caller while a direct client write cannot. The E2E seed derives `status` / `checked_at` from each fixture's `verified`. No `app/lib` change, no UI change.

**Tech Stack:** Postgres / Supabase (migrations, RLS, column privileges, triggers), Dart `flutter_test` text-level schema tests under `app/test/tool/`, the E2E seed CLI (`app/tool/e2e_seed/`), a Supabase CLI scratch stack for DB-level verification.

**Spec:** GitHub issue #645 (its body is the spec; its only comment is the auto-unblock note) and `docs/superpowers/specs/2026-12-24-community-verification-design.md` §4.2 (data) and §4.3 (trusted = `reputation >= 100` or admin; founders start at 500). Out of scope (issue): the functions (#646), client changes, removing `pending_reviews` (#626).

**Branch:** `agent/issue-645-revisions-reputation-schema` is already created from up-to-date `origin/master` (A3 done). Execution starts at Task 1. This plan file is **not committed yet**: the execution agent commits it in Task 1 together with the change.

**Pre-validated:** the planning agent applied the migration in Task 1 Step 3 on an isolated scratch stack (all migrations from scratch, re-apply, backfill) and ran the check script of Task 3 Step 7 against it: every check printed `OK`. The SQL below is that SQL; copy it verbatim.

## Global Constraints

- Migration file name, exactly: `supabase/migrations/20261225130000_add_product_revisions_and_reputation.sql`. It sorts after every migration on master (newest `20261223220000_...`) and in every open PR: #665 `20261225000000_...`, #670 `20261225120000_add_annex2_allergens.sql`, #622 `20261223210000_...` / `20261224000000_...`.
- Column names and states are the design's, verbatim: products `status` (`unchecked` default, `checked`, `under_review`), `checked_at`, `label_photo_path`, `merged_into`, `is_discontinued`, `country_of_manufacture`, `manufacturer_name`, `importer_name`; profiles `reputation integer not null default 0`, `is_founder boolean not null default false`; `product_revisions` `id, product_id, kind (create, edit), changes, previous, reasons, note, proposer_id, state (pending, accepted, rejected, superseded), created_at, decided_at`; `revision_votes` `id, revision_id, voter_id, vote (confirm, reject), reason, via_scan, created_at`.
- Trusted reviewer threshold: `reputation >= 100`, or `is_admin`.
- `verified` is not dropped or renamed; the `products_community_update` policy and `grant update (verified)` stay (the current review flow keeps working until #626). `pending_reviews` and `add_product_with_allergens` are not touched.
- Every SECURITY DEFINER function has `set search_path = ''` and schema-qualifies every object. The guard trigger function is deliberately SECURITY INVOKER (it reads `current_user`) and also pins `search_path = ''`.
- No non-ASCII characters in SQL **code** of `schema.sql` or the migration (comments and string literals may hold them): `app/test/tool/report_images_schema_test.dart` canonicalises every schema file and fails on non-ASCII outside literals/comments, on comment markers (`--`, `/*`) inside string literals, on `E'...'` strings and on dynamic `execute`. The SQL below obeys this.
- Hosted DB: do **not** push the migration and do not touch the hosted project. The maintainer runs `supabase db push` after merge (say so in the PR body).
- DB checks only on the isolated scratch stack of Task 3 (`project_id = "allergy-detector-645"`, ports 58xxx, copy under `/tmp/e2e-stack-645`). Never reset or stop the shared stack (`allergy-detector`, 54xxx), never `supabase stop --all`, never run `scripts/e2e/run.sh` locally. E2E runs in CI via the `run-e2e` PR label.
- No release-mode Flutter builds. No UI, so Hebrew/RTL copy, theme tokens and widget/business-logic separation have nothing to apply to; do not add any UI.
- No absolute local paths in committed or published text. Before the PR: `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs` prints nothing.
- Commit footer: `Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>`.

## Review Focus

1. **A client writing `reputation` / `is_founder` through an upsert** (`insert ... on conflict (id) do update`, the shape supabase-dart `upsert` sends), not only a plain update: the insert-path trigger must reset to the defaults and the update path must keep the stored values. Pinned by check `OK 6` of Task 3 Step 7 (update and upsert) and the guard-body test in Task 1.
2. **A later migration re-granting table-wide privileges on the new tables** (`grant all` / `grant select on product_revisions`) silently exposes `proposer_id` or opens writes. Pinned by the Task 1 tests `no schema file grants client writes on the new tables` and `the select grant is every product_revisions column but proposer_id` (derived from the `create table` column list, so a new column forces a decision).
3. **Deleting an auth user** (account deletion, #654; anonymous purge, #172): revisions and votes must survive without the id, and the profile must go. Pinned by `OK 17` of Task 3 Step 7.
4. **The #646 SECURITY DEFINER functions and the service role must still be able to change reputation** (a guard keyed on the JWT role, like `is_admin`'s, would block a definer function called through PostgREST). Pinned by `OK 16` of Task 3 Step 7 and the Task 1 test that the guard is not SECURITY DEFINER and checks `current_user`.
5. **The current review flow right after the migration**: `add_product_with_allergens` still inserts (status takes the default), `pending_reviews` stays writable, the client `verified` approval still works; and re-running the migration (SQL Editor, partial `db push`) neither fails nor changes data. Pinned by `OK 12` of Task 3 Step 7 and by Task 3 Steps 4 and 5.

---

### Task 1: Migration, schema.sql and schema tests

**Files:**
- Create: `app/test/tool/community_verification_schema_test.dart`
- Create: `supabase/migrations/20261225130000_add_product_revisions_and_reputation.sql`
- Modify: `supabase/schema.sql` (three insertions: inside `create table products` after line 47; inside `create table profiles` after line 332; a new section at the end of the file, after line 813)
- Add: `docs/superpowers/plans/2026-12-25-issue-645-revisions-reputation-schema.md` (this plan)

**Interfaces:**
- Consumes: `parseDeclarations(String sql) -> Set<String>` from `app/tool/schema_parity.dart` (keys `table|<t>`, `rls|<t>`, `policy|<t>|<name>`, `function|<f>`, `trigger|<name>`).
- Produces: DB objects `products.status` / `checked_at` / ..., `profiles.reputation` / `is_founder`, `public.guard_profiles_trust()`, trigger `profiles_guard_trust`, `public.is_trusted_reviewer() returns boolean`, tables `public.product_revisions` / `public.revision_votes`, index `product_revisions_one_pending_create`, constraint `revision_votes_one_per_account`, policies `product_revisions_public_read` / `revision_votes_self_read`. Task 2 relies on `products.status` and `products.checked_at`; Task 3 applies the migration file by name.

- [ ] **Step 1: Write the failing test**

Create `app/test/tool/community_verification_schema_test.dart`. Header comment: issue #645, design §4.2; schema.sql and the #645 migration declare the same structure; the parity script compares only object names, so columns, constraints, grants and function bodies are pinned here. Imports: `dart:io`, `package:flutter_test/flutter_test.dart`, `'../../tool/schema_parity.dart'`.

Constants and helpers (top level):

```dart
// `flutter test` runs from app/, so the repo's supabase/ is one level up.
const _schemaPath = '../supabase/schema.sql';
const _migrationsDir = '../supabase/migrations';
const _migrationPath =
    '$_migrationsDir/20261225130000_add_product_revisions_and_reputation.sql';

String _read(String path) => File(path).readAsStringSync();

/// [sql] without comments, whitespace collapsed to one space, lower case.
String _code(String sql) => sql
    .replaceAll(RegExp(r'/\*[\s\S]*?\*/'), ' ')
    .replaceAll(RegExp(r'--[^\n]*'), '')
    .replaceAll(RegExp(r'\s+'), ' ')
    .toLowerCase();

/// The raw body of `create table [if not exists] [public.]<table> ( ... \n);`.
String _tableBody(String sql, String table) {
  final match = RegExp(
    'create table (?:if not exists )?(?:public\\.)?$table \\((.*?)\\n\\);',
    dotAll: true,
  ).firstMatch(sql);
  if (match == null) throw StateError('no `create table $table` found');
  return match.group(1)!;
}

/// Column names of [table]: the first word of each body line that is not
/// blank, a comment or a table constraint.
Set<String> _columns(String sql, String table) => {
      for (final line in _tableBody(sql, table).split('\n').map((l) => l.trim()))
        if (line.isNotEmpty &&
            !line.startsWith('--') &&
            !line.startsWith('constraint '))
          RegExp(r'^\w+').firstMatch(line)!.group(0)!,
    };

/// The raw `create or replace function public.<name>( ... $$;` statement.
String _function(String sql, String name) {
  final match = RegExp(
    'create or replace function public\\.$name\\(.*?\\\$\\\$;',
    dotAll: true,
  ).firstMatch(sql);
  if (match == null) throw StateError('no function $name found');
  return match.group(0)!;
}

/// Every `.sql` file a database can be built from.
List<File> _schemaFiles() => [
      File(_schemaPath),
      ...Directory(_migrationsDir)
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.sql')),
    ];
```

Expected values (top level, all already in `_code` form: lower case, single spaces):

```dart
const _productColumns = {
  'status': "status text not null default 'unchecked' constraint "
      "products_status_check check (status in ('unchecked', 'checked', "
      "'under_review'))",
  'checked_at': 'checked_at timestamptz',
  'label_photo_path': 'label_photo_path text',
  'merged_into':
      'merged_into uuid references public.products(id) on delete set null',
  'is_discontinued': 'is_discontinued boolean not null default false',
  'country_of_manufacture': 'country_of_manufacture text',
  'manufacturer_name': 'manufacturer_name text',
  'importer_name': 'importer_name text',
};

const _profileColumns = {
  'reputation': 'reputation integer not null default 0',
  'is_founder': 'is_founder boolean not null default false',
};

const _revisionColumns = {
  'id', 'product_id', 'kind', 'changes', 'previous', 'reasons', 'note',
  'proposer_id', 'state', 'created_at', 'decided_at',
};
const _voteColumns = {
  'id', 'revision_id', 'voter_id', 'vote', 'reason', 'via_scan', 'created_at',
};

const _revisionFragments = [
  'product_id uuid not null references public.products(id) on delete cascade',
  "kind text not null constraint product_revisions_kind_check check (kind in ('create', 'edit'))",
  'proposer_id uuid references auth.users(id) on delete set null',
  "state text not null default 'pending' constraint product_revisions_state_check check (state in ('pending', 'accepted', 'rejected', 'superseded'))",
  "constraint product_revisions_decided_check check ((state = 'pending') = (decided_at is null))",
];
const _voteFragments = [
  'revision_id uuid not null references public.product_revisions(id) on delete cascade',
  'voter_id uuid references auth.users(id) on delete set null',
  "vote text not null constraint revision_votes_vote_check check (vote in ('confirm', 'reject'))",
  'via_scan boolean not null default false',
  'constraint revision_votes_one_per_account unique (revision_id, voter_id)',
];

const _indexes = [
  "create unique index if not exists product_revisions_one_pending_create on public.product_revisions (product_id) where kind = 'create' and state = 'pending';",
  'create index if not exists idx_product_revisions_product on public.product_revisions (product_id, created_at desc);',
  'create index if not exists idx_product_revisions_state on public.product_revisions (state, created_at);',
  'create index if not exists idx_product_revisions_proposer on public.product_revisions (proposer_id);',
  'create index if not exists idx_revision_votes_voter on public.revision_votes (voter_id);',
];

const _policies = [
  'create policy "product_revisions_public_read" on public.product_revisions for select to anon, authenticated using (true);',
  'create policy "revision_votes_self_read" on public.revision_votes for select to authenticated using (voter_id = (select auth.uid()));',
];

const _revisionsRevoke =
    'revoke all on table public.product_revisions from anon, authenticated;';
const _revisionsGrant = 'grant select (id, product_id, kind, changes, '
    'previous, reasons, note, state, created_at, decided_at) on table '
    'public.product_revisions to anon, authenticated;';
const _votesRevoke =
    'revoke all on table public.revision_votes from anon, authenticated;';
const _votesGrant =
    'grant select on table public.revision_votes to authenticated;';

const _guardTrigger = 'create trigger profiles_guard_trust before insert or '
    'update on public.profiles for each row execute function '
    'public.guard_profiles_trust();';

const _expectedKeys = {
  'table|product_revisions',
  'table|revision_votes',
  'rls|product_revisions',
  'rls|revision_votes',
  'policy|product_revisions|product_revisions_public_read',
  'policy|revision_votes|revision_votes_self_read',
  'function|guard_profiles_trust',
  'function|is_trusted_reviewer',
  'trigger|profiles_guard_trust',
};
```

Tests inside `main()` (load `schema = _read(_schemaPath)` and `migration = _read(_migrationPath)` in `setUpAll` into `late final String`s):

`group('products (#645)')`:
- `'schema.sql products declares every design §4.2 column'`: `final body = _code(_tableBody(schema, 'products'));` then for each value `def` of `_productColumns`: `expect(body, contains('$def,'), reason: def)`.
- `'the migration adds each products column with the same definition'`: for each `def`: `expect(_code(migration), contains('alter table public.products add column if not exists $def;'))`.
- `'rows verified today become checked, and a re-run changes nothing'`: `expect(_code(migration), contains("update public.products set status = 'checked' where verified and status = 'unchecked';"))`.
- `'clients may still update only verified on products'`: over `_schemaFiles()`, every match of `RegExp(r'grant update \(([^)]*)\) on (?:table )?(?:public\.)?products\b')` in `_code(file)` has `group(1) == 'verified'`, and `RegExp(r'grant (?:all|update)(?: privileges)? on (?:table )?(?:public\.)?products\b')` has no match (reason: file path).

`group('profiles (#645)')`:
- `'schema.sql profiles declares reputation and is_founder'`: body of `profiles` contains `'$def,'` for both `_profileColumns` values.
- `'the migration adds both profiles columns'`: `contains('alter table public.profiles add column if not exists $def;')`.
- `'schema.sql and the migration define the same guard_profiles_trust()'`: `expect(_function(schema, 'guard_profiles_trust'), _function(migration, 'guard_profiles_trust'))`.
- `'the guard freezes both columns for the client roles, keyed on current_user'`: `final g = _code(_function(schema, 'guard_profiles_trust'));` expect contains `"set search_path = ''"`, `"if current_user in ('anon', 'authenticated') then"`, `'new.reputation := 0;'`, `'new.is_founder := false;'`, `'new.reputation := old.reputation;'`, `'new.is_founder := old.is_founder;'`; and `isNot(contains('security definer'))` with reason `'SECURITY DEFINER would make current_user the owner'`.
- `'both attach the guard to insert and update'`: `_code(schema)` and `_code(migration)` contain `_guardTrigger`; in `_code(migration)`, `indexOf('drop trigger if exists profiles_guard_trust on public.profiles;')` is non-negative and less than `indexOf(_guardTrigger)`.

`group('is_trusted_reviewer (#645)')`:
- `'schema.sql and the migration define the same is_trusted_reviewer()'`: raw `_function` equality.
- `'trusted means reputation of at least 100, or an admin'`: `_code(_function(schema, 'is_trusted_reviewer'))` contains `"stable security definer set search_path = ''"` and `'where id = auth.uid() and (reputation >= 100 or is_admin = true)'`.
- `'both grant it to anon and authenticated'`: both `_code`s contain `'grant execute on function public.is_trusted_reviewer() to anon, authenticated;'`.
- `'schema.sql defines it after the profiles table'`: `code.indexOf('create or replace function public.is_trusted_reviewer()')` > `code.indexOf('create table profiles (')` (both non-negative).

`group('product_revisions and revision_votes (#645)')`:
- `'the tables have exactly the design §4.2 columns'`: `_columns(schema, 'product_revisions')` and `_columns(migration, 'product_revisions')` equal `_revisionColumns`; same for `revision_votes` / `_voteColumns`.
- `'schema.sql and the migration define both tables identically'`: for each table, `_code(_tableBody(schema, t)) == _code(_tableBody(migration, t))`.
- `'states, one vote per account and deleted users are encoded in the tables'`: `_code(_tableBody(schema, 'product_revisions'))` contains every `_revisionFragments` entry; votes body contains every `_voteFragments` entry.
- `'both declare the indexes, one pending create per product included'`: both `_code`s contain every `_indexes` entry.
- `'the migration declares exactly the #645 objects and schema.sql has them all'`: `expect(parseDeclarations(migration), _expectedKeys)`; `expect(parseDeclarations(schema), containsAll(_expectedKeys))`.
- `'both declare the two read policies'`: both `_code`s contain each `_policies` entry.
- `'no file declares a write policy on the new tables'`: over `_schemaFiles()`, for every match of `RegExp(r'create policy \S+ on (?:public\.)?(?:product_revisions|revision_votes) ([^;]*);')` in `_code(file)`: `expect(m.group(1), startsWith('for select '), reason: file.path)`.
- `'both revoke every client privilege before granting select'`: in both `_code`s, `indexOf(_revisionsRevoke)` is non-negative and less than `indexOf(_revisionsGrant)`; same for `_votesRevoke` / `_votesGrant`.
- `'the select grant is every product_revisions column but proposer_id'`: parse the column list out of `_revisionsGrant` (`RegExp(r'grant select \(([^)]*)\)')`, split on `', '`) and expect it as a set to equal `_columns(schema, 'product_revisions').difference({'proposer_id'})`.
- `'no schema file grants client writes on the new tables'`: over `_schemaFiles()`, `RegExp(r'grant (?:all|insert|update|delete|truncate)[^;]* on (?:table )?(?:public\.)?(?:product_revisions|revision_votes)\b')` has no match, and `RegExp(r'grant select on (?:table )?(?:public\.)?product_revisions\b')` has no match (a table-wide select would expose `proposer_id`).

`group('the #645 migration can be re-run')`:
- `'tables and columns are created only when missing'`: `_code(migration)` contains `'create table if not exists public.product_revisions ('` and `'create table if not exists public.revision_votes ('`; every match of `RegExp(r'alter table public\.\w+ add column')` is followed by ` if not exists` (assert `RegExp(r'add column (?!if not exists)').hasMatch(code)` is false); every `create (unique )?index` has `if not exists` (assert `RegExp(r'create (?:unique )?index (?!if not exists)').hasMatch(code)` is false).
- `'each policy is dropped if it exists before it is created'`: for names `product_revisions_public_read` (table `public.product_revisions`) and `revision_votes_self_read` (table `public.revision_votes`): `indexOf('drop policy if exists "$name" on $table;')` non-negative and below `indexOf('create policy "$name"')`.
- `'every SECURITY DEFINER function pins an empty search_path'`: in `_code(migration)`, `'security definer'.allMatches(code).length == "security definer set search_path = ''".allMatches(code).length` and that count is `1`.

Run `dart format` on the file after writing it.

- [ ] **Step 2: Run it to see it fail**

Run: `env -C <repo>/app flutter test test/tool/community_verification_schema_test.dart`
Expected: FAIL: `setUpAll` throws `PathNotFoundException` for the migration (every test reported as failed).

- [ ] **Step 3: Create the migration**

Create `supabase/migrations/20261225130000_add_product_revisions_and_reputation.sql` with exactly this content:

```sql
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
```

- [ ] **Step 4: Mirror it in `supabase/schema.sql`**

(a) Inside `create table products`, after line 47 (`verified boolean not null default false,`) and before `created_at`, insert a comment and the eight columns, one per line, each ending in `,`, with the definition text of the migration's `add column if not exists` clauses on one line each:

```sql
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
```

(b) Inside `create table profiles`, after line 332 (`is_admin boolean not null default false,`):

```sql
  -- Trust (issue #645, design 4.3): trusted at reputation >= 100 or as an
  -- admin (is_trusted_reviewer); founders start at 500. Both are frozen for
  -- client roles by guard_profiles_trust, like is_admin.
  -- Migration: supabase/migrations/20261225130000_add_product_revisions_and_reputation.sql (issue #645).
  reputation integer not null default 0,
  is_founder boolean not null default false,
```

(c) At the end of the file (after the `report_images_admin_read` policy, line 813), add one blank line, then this banner:

```sql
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
```

followed by the migration's sections 2 (from the comment `-- Freezes reputation and is_founder ...` to the `create trigger profiles_guard_trust` statement), 3 and 4 **verbatim**, except: leave out the `alter table public.profiles add column ...` lines (the columns are in the table, step b), the `drop trigger if exists ...` line and the two `drop policy if exists ...` lines. Keep the `-- 3. ...` / `-- 4. ...` sub-headers. Section 1 (products columns and the backfill) is not repeated (step a covers the columns; schema.sql builds an empty database).

- [ ] **Step 5: Run the new test to see it pass**

Run: `env -C <repo>/app flutter test test/tool/community_verification_schema_test.dart`
Expected: PASS (all tests).

- [ ] **Step 6: Run the neighbouring schema tests**

Run: `env -C <repo>/app flutter test test/tool/`
Expected: PASS. In particular `report_images_schema_test.dart` (canonicalises every schema file: fails on non-ASCII in SQL code, `E'..'`, dynamic `execute`), `schema_parity_test.dart`, `brands_schema_columns_test.dart`, `feedback_reports_rls_schema_test.dart`, `add_product_pending_review_rpc_test.dart`. If one fails, fix the SQL (never the other test) and re-run.

- [ ] **Step 7: Commit**

```bash
git -C <repo> add docs/superpowers/plans/2026-12-25-issue-645-revisions-reputation-schema.md supabase/migrations/20261225130000_add_product_revisions_and_reputation.sql supabase/schema.sql app/test/tool/community_verification_schema_test.dart
```

```bash
git -C <repo> commit -m "feat(db): product revisions, votes, check status and reputation (#645)" -m "Tables and access rules of the community-verification design 4.2: products.status (unchecked/checked/under_review) with checked_at, label_photo_path, merged_into, is_discontinued and the country/manufacturer/importer columns; profiles.reputation and is_founder frozen for client roles by guard_profiles_trust; is_trusted_reviewer(); product_revisions and revision_votes, readable (revisions without proposer_id, only your own votes) and never writable by clients. Rows verified today become checked. Idempotent migration mirrored in schema.sql, pinned by community_verification_schema_test." -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"
```

---

### Task 2: The E2E seed writes `status` consistently with `verified`

**Files:**
- Modify: `app/tool/e2e_seed/seed_plan.dart:181-195` (`productRow`)
- Modify: `app/test/tool/e2e_seed_plan_test.dart` (a helper after `_rest`, line 9; line 26; a new group after `group('requests', ...)`, before the final `test('the seed CLI sources ...')`)

**Interfaces:**
- Consumes: `products.status` / `products.checked_at` (Task 1); `FixtureProduct.verified`, `E2eTimestamps.catalog` (`'2026-01-01T00:00:00Z'`), `E2eProducts.noAllergens` (verified), `E2eProducts.unverified` (not verified), `E2eProducts.all`.
- Produces: `productRow(FixtureProduct p)` returns two more keys: `'status'` (`'checked'` when `p.verified`, else `'unchecked'`) and `'checked_at'` (`E2eTimestamps.catalog` when `p.verified`, else `null`).

- [ ] **Step 1: Write the failing tests**

In `app/test/tool/e2e_seed_plan_test.dart`:

After `final _rest = ...;` add:

```dart
/// [row] without `status` / `checked_at`: they follow `verified` and are
/// pinned in the 'product check status (#645)' group.
Map<String, Object?> _withoutCheckStatus(Map<String, Object?> row) =>
    Map.of(row)
      ..remove('status')
      ..remove('checked_at');
```

Line 26: `expect(productRow(E2eProducts.mayContainMilk), {` becomes `expect(_withoutCheckStatus(productRow(E2eProducts.mayContainMilk)), {` (the expected map is unchanged; this keeps the line #668 edits untouched).

New group, after the closing `});` of `group('requests', ...)`:

```dart
  group('product check status (#645)', () {
    test('a verified fixture is seeded checked, at the catalog time', () {
      final row = productRow(E2eProducts.noAllergens);
      expect(row['verified'], isTrue);
      expect(row['status'], 'checked');
      expect(row['checked_at'], E2eTimestamps.catalog);
    });

    test('an unverified fixture is seeded unchecked', () {
      final row = productRow(E2eProducts.unverified);
      expect(row['verified'], isFalse);
      expect(row['status'], 'unchecked');
      expect(row['checked_at'], isNull);
    });

    test('status is checked exactly when verified, for every fixture', () {
      for (final p in E2eProducts.all) {
        final row = productRow(p);
        expect(row['status'], p.verified ? 'checked' : 'unchecked',
            reason: p.key);
        expect(row['checked_at'] != null, p.verified, reason: p.key);
      }
    });

    test('productRow writes only columns schema.sql gives products', () {
      final body = RegExp(r'create table products \((.*?)\n\);', dotAll: true)
          .firstMatch(File('../supabase/schema.sql').readAsStringSync())!
          .group(1)!;
      final columns = {
        for (final line in body.split('\n').map((l) => l.trim()))
          if (line.isNotEmpty && !line.startsWith('--'))
            RegExp(r'^\w+').firstMatch(line)!.group(0)!,
      };
      expect(productRow(E2eProducts.noAllergens).keys,
          everyElement(isIn(columns)));
    });
  });
```

- [ ] **Step 2: Run them to see them fail**

Run: `env -C <repo>/app flutter test test/tool/e2e_seed_plan_test.dart`
Expected: FAIL in the three status tests (`row['status']` is `null`); `productRow`, `productRow writes only columns ...` and the rest PASS.

- [ ] **Step 3: Implement**

In `productRow` (`app/tool/e2e_seed/seed_plan.dart`), right after `'verified': p.verified,` add, preceded by the one-line comment `// status / checked_at follow verified (#645): verified == (status == 'checked').`, the two entries `'status': p.verified ? 'checked' : 'unchecked',` and `'checked_at': p.verified ? E2eTimestamps.catalog : null,`. The file header stays as it is.

- [ ] **Step 4: Run them to see them pass**

Run: `env -C <repo>/app flutter test test/tool/e2e_seed_plan_test.dart`
Expected: PASS (all; `bulk rows share one key set` still passes because every row gets both keys).

- [ ] **Step 5: Commit**

```bash
git -C <repo> add app/tool/e2e_seed/seed_plan.dart app/test/tool/e2e_seed_plan_test.dart
```

```bash
git -C <repo> commit -m "test(e2e): the E2E seed writes products.status consistently with verified (#645)" -m "A verified fixture is seeded checked with checked_at at the catalog time, every other fixture unchecked." -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"
```

---

### Task 3: DB-level verification on an isolated scratch stack

Mirrors PRs #611 / #665 / #670: own `project_id` and ports, migrations from scratch, re-apply, parity, then behaviour as `anon` and `authenticated`. Project `allergy-detector-645` on ports 58xxx (#665 used 56xxx, #670 57xxx; the shared stack is 54xxx and must be left alone). **Never run `supabase stop --all`, never reset the shared stack.** If the Supabase CLI or Docker is unavailable (e.g. inside the `docker/` container), skip this task and write "DB-level verification not run: <reason>" in the PR body; never fake results. No repo change in this task unless a check fails.

**Files:** none in the repo (scratch copy under `/tmp/e2e-stack-645`).

**Interfaces:**
- Consumes: the migration (Task 1), the seed change (Task 2), `scripts/e2e/supabase-up.sh`, `scripts/e2e/check-schema-parity.sh`, `scripts/seed-e2e.dart`.
- Produces: verification output for the PR body.

- [ ] **Step 1: Make the scratch copy**

Run: `mkdir -p /tmp/e2e-stack-645`
Run: `cp -r <repo>/supabase /tmp/e2e-stack-645/supabase`
Run: `sed -i -E -e 's/^project_id = "allergy-detector"/project_id = "allergy-detector-645"/' -e 's/^(port|shadow_port) = 54([0-9]{3})$/\1 = 58\2/' /tmp/e2e-stack-645/supabase/config.toml`
Run: `grep -n -E "^(project_id|port|shadow_port) =" /tmp/e2e-stack-645/supabase/config.toml`
Expected: `project_id = "allergy-detector-645"` and every port `58xxx`.

- [ ] **Step 2: Start, reset and seed it (all migrations from scratch)**

Run: `env -C <repo> SUPABASE_WORKDIR=/tmp/e2e-stack-645 E2E_ENV_FILE=/tmp/e2e-stack-645/e2e.env.json scripts/e2e/supabase-up.sh` (timeout 600000 ms)
Expected: `Applying migration 20261225130000_add_product_revisions_and_reputation.sql...`, `Seeding data from supabase/seed.sql...`, ends with `Local Supabase is up.`

- [ ] **Step 3: Schema parity**

Run: `env -C <repo> SUPABASE_WORKDIR=/tmp/e2e-stack-645 scripts/e2e/check-schema-parity.sh`
Expected: `Schema parity OK: all <n> objects` (exit 0).

- [ ] **Step 4: Re-apply the migration (idempotency)**

Run: `docker exec -i supabase_db_allergy-detector-645 psql -U postgres -d postgres -v ON_ERROR_STOP=1 -q -f - < <repo>/supabase/migrations/20261225130000_add_product_revisions_and_reputation.sql`
Expected: exit 0; only `NOTICE: ... already exists, skipping` lines (10 columns, 2 tables, 5 indexes); no `ERROR`.

- [ ] **Step 5: Backfill of rows verified before the migration**

Run: `docker exec supabase_db_allergy-detector-645 psql -U postgres -d postgres -At -c "update public.products set verified = true where id = (select id from public.products order by id limit 1) returning verified, status"`
Expected: `t|unchecked` (the old client approval does not touch status).
Run Step 4's command again. Expected: same as Step 4.
Run: `docker exec supabase_db_allergy-detector-645 psql -U postgres -d postgres -At -c "select count(*) filter (where verified <> (status = 'checked')), count(*) filter (where status = 'checked') from public.products"`
Expected: `0|1`.

- [ ] **Step 6: Function security settings**

Run: `docker exec supabase_db_allergy-detector-645 psql -U postgres -d postgres -At -c "select proname, prosecdef, proconfig from pg_proc where pronamespace = 'public'::regnamespace and proname in ('guard_profiles_trust', 'is_trusted_reviewer') order by proname"`
Expected: two rows: `guard_profiles_trust|f|...search_path=...` and `is_trusted_reviewer|t|...search_path=...`, both with an empty `search_path` in `proconfig`.

- [ ] **Step 7: Behaviour as postgres, anon and authenticated**

Write `/tmp/e2e-stack-645/check_645.sql` (Write tool) with exactly this content (it runs in one transaction and rolls back; every check prints `OK <n>` or aborts):

```sql
-- Issue #645 scratch-stack check. Runs in one transaction and rolls back.
-- Every check prints `OK <n> ...` or aborts with an error.
\set ON_ERROR_STOP on
begin;

-- Setup as postgres (no JWT claims yet). Accounts: normal (reputation 0),
-- founder (500), admin (reputation 0, is_admin).
insert into auth.users (id, aud, role, email) values
  ('64500000-0000-4000-8000-000000000001', 'authenticated', 'authenticated', 'normal-645@example.test'),
  ('64500000-0000-4000-8000-000000000002', 'authenticated', 'authenticated', 'founder-645@example.test'),
  ('64500000-0000-4000-8000-000000000003', 'authenticated', 'authenticated', 'admin-645@example.test');
update public.profiles set reputation = 500, is_founder = true
  where id = '64500000-0000-4000-8000-000000000002';
update public.profiles set is_admin = true
  where id = '64500000-0000-4000-8000-000000000003';
insert into public.products (id, name_he, barcode) values
  ('64500000-0000-4000-8001-000000000001', 'product 645', '6450000000001');
insert into public.product_revisions (id, product_id, kind, changes, proposer_id) values
  ('64500000-0000-4000-8002-000000000001', '64500000-0000-4000-8001-000000000001', 'create',
   '{"name_he": "product 645"}', '64500000-0000-4000-8000-000000000001');
insert into public.revision_votes (revision_id, voter_id, vote, via_scan) values
  ('64500000-0000-4000-8002-000000000001', '64500000-0000-4000-8000-000000000001', 'confirm', true),
  ('64500000-0000-4000-8002-000000000001', '64500000-0000-4000-8000-000000000002', 'confirm', false);

do $$
begin
  assert (select status from public.products where id = '64500000-0000-4000-8001-000000000001') = 'unchecked';
  assert (select not is_discontinued and checked_at is null and merged_into is null
          from public.products where id = '64500000-0000-4000-8001-000000000001');
  assert (select reputation = 0 and not is_founder from public.profiles
          where id = '64500000-0000-4000-8000-000000000001');
  raise notice 'OK 1 defaults: products.status unchecked, profiles.reputation 0, is_founder false';
end $$;

do $$
begin
  begin
    update public.products set status = 'verified' where id = '64500000-0000-4000-8001-000000000001';
    raise exception 'FAIL 2: products.status accepted an unknown value';
  exception when check_violation then
    raise notice 'OK 2 products.status accepts only unchecked, checked, under_review';
  end;
end $$;

do $$
begin
  begin
    insert into public.product_revisions (product_id, kind)
      values ('64500000-0000-4000-8001-000000000001', 'create');
    raise exception 'FAIL 3: a second pending create revision was accepted';
  exception when unique_violation then
    raise notice 'OK 3 at most one pending create revision per product';
  end;
  -- A pending edit and a decided create are fine.
  insert into public.product_revisions (product_id, kind)
    values ('64500000-0000-4000-8001-000000000001', 'edit');
  insert into public.product_revisions (product_id, kind, state, decided_at)
    values ('64500000-0000-4000-8001-000000000001', 'create', 'superseded', now());
  raise notice 'OK 3b a pending edit and a superseded create sit beside it';
end $$;

do $$
begin
  begin
    insert into public.revision_votes (revision_id, voter_id, vote)
      values ('64500000-0000-4000-8002-000000000001', '64500000-0000-4000-8000-000000000001', 'reject');
    raise exception 'FAIL 4: a second vote by one account was accepted';
  exception when unique_violation then
    raise notice 'OK 4 one vote per account and revision';
  end;
end $$;

do $$
begin
  begin
    insert into public.product_revisions (product_id, kind, state)
      values ('64500000-0000-4000-8001-000000000001', 'edit', 'accepted');
    raise exception 'FAIL 5: a decided revision without decided_at was accepted';
  exception when check_violation then
    raise notice 'OK 5 decided_at is set exactly when the revision is decided';
  end;
end $$;

-- Normal account, as the app's PostgREST requests run.
set local role authenticated;
select set_config('request.jwt.claims',
  '{"sub": "64500000-0000-4000-8000-000000000001", "role": "authenticated"}', true);

do $$
declare
  n integer;
begin
  update public.profiles set reputation = 999, is_founder = true where id = auth.uid();
  get diagnostics n = row_count;
  assert n = 1, 'the own-profile update did not run';
  assert (select reputation = 0 and not is_founder from public.profiles where id = auth.uid()),
    'a normal account raised its own reputation';
  insert into public.profiles (id, reputation, is_founder) values (auth.uid(), 777, true)
    on conflict (id) do update set reputation = excluded.reputation, is_founder = excluded.is_founder;
  assert (select reputation = 0 and not is_founder from public.profiles where id = auth.uid()),
    'an upsert raised the reputation';
  raise notice 'OK 6 a normal account cannot raise its own reputation or set is_founder (update and upsert)';
  assert not public.is_trusted_reviewer();
  raise notice 'OK 7 normal account is not a trusted reviewer';
end $$;

do $$
begin
  assert (select count(*) from public.product_revisions) = 3;
  assert (select count(*) from public.revision_votes) = 1;
  assert (select voter_id from public.revision_votes) = auth.uid();
  raise notice 'OK 8 authenticated reads every revision and only its own vote';
  begin
    perform proposer_id from public.product_revisions;
    raise exception 'FAIL 9: authenticated read proposer_id';
  exception when insufficient_privilege then
    raise notice 'OK 9 authenticated cannot read proposer_id';
  end;
  begin
    insert into public.product_revisions (product_id, kind) values ('64500000-0000-4000-8001-000000000001', 'edit');
    raise exception 'FAIL 10: authenticated inserted a revision';
  exception when insufficient_privilege then null;
  end;
  begin
    update public.product_revisions set state = 'accepted';
    raise exception 'FAIL 10: authenticated updated a revision';
  exception when insufficient_privilege then null;
  end;
  begin
    delete from public.product_revisions;
    raise exception 'FAIL 10: authenticated deleted a revision';
  exception when insufficient_privilege then null;
  end;
  begin
    insert into public.revision_votes (revision_id, voter_id, vote)
      values ('64500000-0000-4000-8002-000000000001', auth.uid(), 'reject');
    raise exception 'FAIL 10: authenticated inserted a vote';
  exception when insufficient_privilege then null;
  end;
  begin
    update public.revision_votes set vote = 'reject';
    raise exception 'FAIL 10: authenticated updated a vote';
  exception when insufficient_privilege then null;
  end;
  begin
    delete from public.revision_votes;
    raise exception 'FAIL 10: authenticated deleted a vote';
  exception when insufficient_privilege then null;
  end;
  raise notice 'OK 10 authenticated cannot insert, update or delete revisions or votes';
  begin
    update public.products set status = 'checked' where id = '64500000-0000-4000-8001-000000000001';
    raise exception 'FAIL 11: authenticated set products.status';
  exception when insufficient_privilege then
    raise notice 'OK 11 authenticated cannot set products.status';
  end;
end $$;

-- The current review flow keeps working (removed by #626).
do $$
declare
  new_id uuid;
begin
  select id into new_id from public.add_product_with_allergens('product 645 b', '6450000000002');
  assert (select status from public.products where id = new_id) = 'unchecked';
  assert (select count(*) from public.pending_reviews where product_id = new_id) = 1;
  update public.pending_reviews set status = 'approved' where product_id = new_id;
  update public.products set verified = true where id = new_id;
  assert (select verified from public.products where id = new_id);
  raise notice 'OK 12 add_product_with_allergens, pending_reviews and the verified approval still work';
end $$;

-- Founder.
select set_config('request.jwt.claims',
  '{"sub": "64500000-0000-4000-8000-000000000002", "role": "authenticated"}', true);
do $$
begin
  assert public.is_trusted_reviewer();
  assert (select count(*) from public.revision_votes) = 1;
  assert (select voter_id from public.revision_votes) = auth.uid();
  raise notice 'OK 13 founder (reputation 500) is trusted and reads only its own vote';
end $$;

-- Admin with reputation 0.
select set_config('request.jwt.claims',
  '{"sub": "64500000-0000-4000-8000-000000000003", "role": "authenticated"}', true);
do $$
begin
  assert public.is_trusted_reviewer();
  assert (select count(*) from public.revision_votes) = 0;
  raise notice 'OK 14 admin is trusted whatever its reputation';
end $$;

-- No session (anon).
reset role;
set local role anon;
select set_config('request.jwt.claims', '{"role": "anon"}', true);
do $$
begin
  assert not public.is_trusted_reviewer();
  assert (select count(*) from public.product_revisions) = 3;
  begin
    perform proposer_id from public.product_revisions;
    raise exception 'FAIL 15: anon read proposer_id';
  exception when insufficient_privilege then null;
  end;
  begin
    perform 1 from public.revision_votes;
    raise exception 'FAIL 15: anon read votes';
  exception when insufficient_privilege then null;
  end;
  begin
    insert into public.product_revisions (product_id, kind) values ('64500000-0000-4000-8001-000000000001', 'edit');
    raise exception 'FAIL 15: anon inserted a revision';
  exception when insufficient_privilege then null;
  end;
  begin
    insert into public.revision_votes (revision_id, vote) values ('64500000-0000-4000-8002-000000000001', 'confirm');
    raise exception 'FAIL 15: anon inserted a vote';
  exception when insufficient_privilege then null;
  end;
  raise notice 'OK 15 anon reads revisions without proposer_id, no votes, and writes nothing';
end $$;

-- The service role and a SECURITY DEFINER function may change reputation.
reset role;
select set_config('request.jwt.claims', '{"role": "service_role"}', true);
set local role service_role;
update public.profiles set reputation = 99 where id = '64500000-0000-4000-8000-000000000001';
reset role;
create function public.tmp_645_bump() returns void
  language sql security definer set search_path = ''
  as $$ update public.profiles set reputation = reputation + 1 where id = auth.uid(); $$;
grant execute on function public.tmp_645_bump() to authenticated;
set local role authenticated;
select set_config('request.jwt.claims',
  '{"sub": "64500000-0000-4000-8000-000000000001", "role": "authenticated"}', true);
do $$
begin
  assert (select reputation from public.profiles where id = auth.uid()) = 99;
  assert not public.is_trusted_reviewer();
  perform public.tmp_645_bump();
  assert (select reputation from public.profiles where id = auth.uid()) = 100;
  assert public.is_trusted_reviewer();
  raise notice 'OK 16 service role and a SECURITY DEFINER function change reputation; 99 untrusted, 100 trusted';
end $$;

-- Deleting an auth user keeps its revisions and votes, without the id.
reset role;
select set_config('request.jwt.claims', '', true);
delete from auth.users where id = '64500000-0000-4000-8000-000000000001';
do $$
begin
  assert (select proposer_id is null from public.product_revisions
          where id = '64500000-0000-4000-8002-000000000001');
  assert (select count(*) from public.revision_votes
          where revision_id = '64500000-0000-4000-8002-000000000001') = 2;
  assert (select count(*) from public.revision_votes where voter_id is null) = 1;
  assert not exists (select 1 from public.profiles where id = '64500000-0000-4000-8000-000000000001');
  raise notice 'OK 17 deleting an auth user keeps its revisions and votes with the user id set to null';
end $$;

rollback;
```

Run: `docker exec -i supabase_db_allergy-detector-645 psql -U postgres -d postgres -q -f - < /tmp/e2e-stack-645/check_645.sql`
Expected: the notices `OK 1`, `OK 2`, `OK 3`, `OK 3b`, `OK 4` ... `OK 17` in order (18 lines), a few `set_config` result tables, no `ERROR`, exit 0.

- [ ] **Step 8: The same rules over PostgREST (the path the app uses)**

Run: `jq -r .SUPABASE_KEY /tmp/e2e-stack-645/e2e.env.json` and note the local anon key (never paste it into the PR).
Run: `curl -s -i "http://127.0.0.1:58321/rest/v1/product_revisions?select=*" -H "apikey: <anon key>"`
Expected: `HTTP/1.1 401 Unauthorized`, body with `"code":"42501"` and `permission denied for table product_revisions` (`select=*` includes `proposer_id`).
Run: `curl -s -i "http://127.0.0.1:58321/rest/v1/product_revisions?select=id,product_id,kind,state" -H "apikey: <anon key>"`
Expected: `HTTP/1.1 200 OK`, body `[]`.
Run: `curl -s -i "http://127.0.0.1:58321/rest/v1/revision_votes?select=id" -H "apikey: <anon key>"`
Expected: `401` with `"code":"42501"`.

- [ ] **Step 9: The E2E seed writes status consistently**

Run: `env -C <repo> SUPABASE_WORKDIR=/tmp/e2e-stack-645 dart scripts/seed-e2e.dart`
Expected: `Seeded E2E fixtures into http://127.0.0.1:58321: ...`, exit 0.
Run: `docker exec supabase_db_allergy-detector-645 psql -U postgres -d postgres -At -c "select count(*) filter (where verified <> (status = 'checked')), count(*) filter (where status = 'checked' and checked_at is not null) from public.products where id between 'e2e00000-0000-4000-8000-000000000000' and 'e2e00000-0000-4000-80ff-ffffffffffff'"`
Expected: `0|<k>` where `<k>` is the number of fixtures with `verified: true` (1 on master: `noAllergens`).

- [ ] **Step 10: Stop and remove the scratch stack**

Run: `supabase --workdir /tmp/e2e-stack-645 stop --no-backup`
Expected: `Stopped supabase local development setup.` for `allergy-detector-645` only.
Run: `docker ps --format "{{.Names}}"`
Expected: no `allergy-detector-645` container; any `..._allergy-detector` (shared) containers that were running before are still listed.
Run: `rm -rf /tmp/e2e-stack-645`

If any expectation in Steps 2–9 fails: stop the scratch stack (Step 10), use superpowers:systematic-debugging, fix it in Task 1 or Task 2's files (new commit with the same footer), and re-run this task from Step 1.

---

### Task 4: Full Flutter verification

No code change expected; one command per call.

- [ ] **Step 1:** Run: `env -C <repo>/app flutter pub get` — Expected: ends without error (`Got dependencies!`).
- [ ] **Step 2:** Run: `env -C <repo>/app flutter analyze lib test` — Expected: `No issues found!`
- [ ] **Step 3:** Run: `env -C <repo>/app flutter analyze` — Expected: `No issues found!` (CI analyses the whole package, `tool/` included, and fails on warnings).
- [ ] **Step 4:** Run: `env -C <repo>/app flutter test` — Expected: `All tests passed!` (record the `+N` and skip counts for the PR body).

If anything fails, fix it (superpowers:systematic-debugging) and commit the fix with the same footer before moving on.

---

### Task 5: Index, drift check, PR and claim release (A6–A9)

- [ ] **Step 1 (A6): spec index.** No screen is affected (DB structure and the E2E seed only; no client change), so `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` is **not** edited, no design decision is added and no golden is regenerated. Say so in the PR body.

- [ ] **Step 2: Path hygiene.** Run: `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs supabase app/test/tool app/tool` — Expected: no output.

- [ ] **Step 3 (A7): drift check.**
Run: `git -C <repo> fetch origin`
Run: `git -C <repo> log origin/master..HEAD --oneline`
Expected: only this branch's commits (Task 1, Task 2, plus any fix commits). Any foreign commit → return `STOPPED foreign commits on branch` (do not push).

- [ ] **Step 4 (A8): push.** Run: `git -C <repo> push -u origin agent/issue-645-revisions-reputation-schema`

- [ ] **Step 5 (A8): open the PR.** Write the body to a scratch file outside the repo, then:
Run: `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-645-revisions-reputation-schema --title "feat(db): product revisions, votes, check status and reputation (#645)" --body-file <scratch body file>`

Body contents (fill in the results from Tasks 3–4):
- `Closes #645`
- **Summary:** new idempotent migration `20261225130000_add_product_revisions_and_reputation.sql`, mirrored in `schema.sql`: `products.status` (`unchecked` default / `checked` / `under_review`) plus `checked_at`, `label_photo_path`, `merged_into`, `is_discontinued`, `country_of_manufacture`, `manufacturer_name`, `importer_name`; rows verified today become `checked` (their `checked_at` stays null: never recorded); `profiles.reputation` / `is_founder` frozen for client roles by `guard_profiles_trust`; `is_trusted_reviewer()` (reputation >= 100 or admin); `product_revisions` (at most one pending `create` per product, `decided_at` set exactly when decided) and `revision_votes` (one per account and revision); clients read revisions without `proposer_id`, only their own votes, and write neither (no write policy and no privilege but select); deleting an auth user keeps revisions and votes with the id set to null. E2E seed writes `status` / `checked_at` from `verified`. `pending_reviews`, `add_product_with_allergens` and the `verified` approval are unchanged (#626 removes them).
- **Choices for review:** (1) the guard keys on `current_user` (not the JWT role like `guard_profiles_is_admin`) so the #646 / #662 SECURITY DEFINER functions can change reputation while a direct client write cannot; it is SECURITY INVOKER on purpose. (2) `revision_votes.voter_id` is also `on delete set null` (votes stay countable for display, never count as trusted: a null voter has no profile). (3) Until #626, the old client approval writes only `verified`, so `status` can lag for a product approved that way; #646's functions write both.
- **Notes for follow-ups:** clients must list `product_revisions` columns (`select=*` is 42501 because of `proposer_id`) (#649, #650); `label_photo_path` is publicly readable, so the path must not contain a user id (#648).
- **Tests:** `app/test/tool/community_verification_schema_test.dart` (columns, constraints, indexes, policies, grants, guard and helper bodies, schema.sql/migration parity, re-runnability) and the `product check status (#645)` group in `e2e_seed_plan_test.dart`.
- **Verification:** `flutter pub get` OK; `flutter analyze lib test` and `flutter analyze`: No issues found!; `flutter test`: All tests passed (+N, M skipped); scratch stack (`allergy-detector-645`, ports 58xxx): all migrations from scratch OK, re-apply OK (NOTICEs only), backfill `0|1`, parity "Schema parity OK: all <n> objects", function settings, check script `OK 1`–`OK 17` (incl. "a normal account cannot raise its own reputation" by update and upsert), REST `select=*` 401/42501 vs listed columns 200, votes 401/42501 for anon, E2E seed `0|<k>`. (Or "DB-level verification not run: <reason>".)
- No screen changes: `index.md` unchanged, no goldens, no DD.
- **After merge (maintainer):** apply to the hosted DB with `supabase db push` (if PR #622 merges after this one, its older migrations `20261223210000` / `20261224000000` need `supabase db push --include-all`). No release build was made.
- Ends with: `🤖 Generated with [Claude Code](https://claude.com/claude-code)`

- [ ] **Step 6: E2E in CI.** Run: `gh pr edit <PR number> --repo Maortz/allergy-detector --add-label run-e2e` so the E2E workflow seeds the migrated stack (new `status` / `checked_at` columns) and runs the suites. Do not wait for it.

- [ ] **Step 7 (A9): link and release.**
Run: `gh issue comment 645 --repo Maortz/allergy-detector --body "PR <PR url> adds the community-verification tables and access rules (new migration 20261225130000, mirrored in schema.sql). The maintainer applies it to the hosted DB with supabase db push after merge."`
Run: `gh issue edit 645 --repo Maortz/allergy-detector --remove-label agent-in-progress`
Return `PR_OPENED <PR url>`.

---

## Risks and shared hotspots

- **`supabase/schema.sql`:** #666 edits line 17 (brands comment); #622 adds an index after the brands table (~line 25), edits the `set_brands_last_updated` block (~428–454) and adds a policy after `brands_admin_insert` (~531); #665 inserts after line 565 (`feedback_reports_admin_delete`). This plan inserts after line 47 (products), after line 332 (profiles) and at the end of the file (after 813). No hunk is adjacent: no textual conflict expected. If one merges first, merge master and re-run Task 1 Step 6.
- **Migrations:** ours (`20261225130000`) sorts after #665 (`20261225000000`) and #670 (`20261225120000`). #622's `20261223210000` / `20261224000000` sort before master's newest, so a late #622 merge needs `db push --include-all` (PR body note).
- **`app/test/tool/e2e_seed_plan_test.dart` vs #668:** #668 changes the `'verified'` line of the `productRow` expectation (~line 38) and adds one line after the map (~41). This plan changes line 26 (`_withoutCheckStatus(...)`), adds a helper after line 9 and a group after line 199: no adjacent hunk. Semantically, #668 sets `verified: true` on most fixtures; `status` is derived from `verified`, and the new tests use `noAllergens` (verified on master and in #668) and `unverified` (unverified in both), so they hold whichever merges first.
- **`e2e_fixture_data.dart`, `supabase/seed.sql`, `docs/admin/moderation-guide.md`, `scripts/README.md`:** edited by #668 / #670 / #665 / #622 / #666; not touched here. `seed.sql` products take `verified` false and `status` `unchecked` by default, so they are consistent without a change.
- **`index.md`, `_design-decisions.md` (DD-20 taken by #668), goldens, `ux_guidelines_test.dart`, `ux_known_issues.dart`:** not touched.
- **PR #396:** pipeline/CI/docker files only; no overlap.
- **Hosted DB drift:** until the maintainer runs `supabase db push`, the hosted DB lacks the new columns and tables; no client code reads them yet, so the app works either way.
