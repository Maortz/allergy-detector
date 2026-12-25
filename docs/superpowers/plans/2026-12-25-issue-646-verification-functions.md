# Issue #646: verification functions (submit, correct, vote, apply, review queue) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.
>
> **Pipeline execution agent:** execute inline, task by task, in order; do not spawn sub-agents. `<repo>` stands for the repository root (your checkout). Substitute your real path when you run a command, but never write it into anything committed or published (migration, test, PR body, issue comment). Run ONE shell command per tool call: no `&&`, `;` or `|` chaining of separate commands (a SQL string passed to `psql -c` may contain `;`; a single `>>` or `<` redirection is fine). Flutter/Dart commands run with `env -C <repo>/app ...` (never `cd app`).

**Goal:** clients change products only through SECURITY DEFINER functions that implement the community-verification rules of design §4.3: submit (extended `add_product_with_allergens`), propose a correction, vote (and decide), and list the review queue.

**Architecture:** DB-only change. One new idempotent migration `supabase/migrations/20261225140000_add_verification_functions.sql` with ten functions, mirrored in `supabase/schema.sql`: four client functions (SECURITY DEFINER, `search_path = ''`, every object schema-qualified) and six internal helpers (SECURITY INVOKER, `search_path = ''`, EXECUTE revoked from `public, anon, authenticated`; they run as the owner because only the definer functions call them). The proposer's own `confirm` vote is inserted with every revision, so "a trusted proposer counts as the first confirmation" and "one vote per account" both fall out of `revision_votes_one_per_account`. Every proposal and vote locks the product row (`for update`) first, so concurrent votes are decided one after the other. One function (`sync_product_check_status`) is the only writer of `status` / `verified` / `checked_at`, so `verified = (status = 'checked')` always holds after these functions. No `app/lib` change, no UI change.

**Tech Stack:** Postgres / Supabase (plpgsql + SQL functions, function privileges), Dart `flutter_test` text-level schema tests under `app/test/tool/`, a Supabase CLI scratch stack for behaviour checks.

**Spec:** GitHub issue #646 (its body is the spec; its only comment is the auto-unblock note) and `docs/superpowers/specs/2026-12-24-community-verification-design.md` §4.2–§4.3 (D1, D2, D6). Out of scope (issue): blocking anonymous accounts and daily limits (#653), admin actions (#656), client changes (#648–#652), dropping `pending_reviews` (#626), reputation changes (#662).

**Branch:** `agent/issue-646-verification-functions` is already created from up-to-date `origin/master` (A3 done) and holds one commit: this plan. Execution starts at Task 1.

**Pre-validated:** the planning agent applied the migration below on an isolated scratch stack (all 17 migrations from scratch, then a re-apply), ran the check script of Task 2 Step 6 (`OK 1` … `OK 16`, all passed), the race check of Task 2 Step 7 (session A `pending|unchecked`, session B waited ~5 s then `accepted|checked`), the REST call with the app's exact parameter set (200), schema parity (`Schema parity OK: all 79 objects`), and the new Dart test plus every `app/test/tool` test (all passed) with the schema.sql edits of Task 1 Step 4. The SQL and Dart below are those files; copy them verbatim.

## Global Constraints

- Migration file name, exactly: `supabase/migrations/20261225140000_add_verification_functions.sql`. It sorts after master's newest (`20261225130000_add_product_revisions_and_reputation.sql`). No open PR (#672, #669, #396) adds a migration.
- Trusted = `reputation >= 100` or `is_admin` (design §4.3). Registered = `auth.users.is_anonymous = false` (D1: guests are anonymous sessions).
- Accept = two `confirm` votes from different trusted accounts **and** the resulting product has a non-blank barcode and label photo (D2, D6). Reject = two trusted `reject` votes. Untrusted votes are stored and counted for display, never decide.
- `verified` is written only together with `status` (`verified = (status = 'checked')`).
- `pending_reviews` is still written by `add_product_with_allergens` (until #626). The client call (`ProductService.addProduct`, 8 named params) keeps working unchanged: the four new parameters have defaults, and the old 9-argument overload is dropped so PostgREST is never ambiguous.
- Every SECURITY DEFINER function has `set search_path = ''` and schema-qualifies every object (helpers too).
- No non-ASCII characters, no `E'...'` strings, no `--` / `/*` inside string literals and no dynamic `execute` in SQL code of `schema.sql` or the migration (`app/test/tool/report_images_schema_test.dart` canonicalises every schema file). The SQL below obeys this.
- `add_product_pending_review_rpc_test.dart` compares the RPC in schema.sql byte-for-byte with the newest migration that defines it, and counts exactly two `'[]'::jsonb` in it; the SQL below keeps both true.
- Hosted DB: do **not** push the migration and do not touch the hosted project. The maintainer runs `supabase db push` after merge (say so in the PR body).
- DB checks only on the isolated scratch stack of Task 2 (`project_id = "allergy-detector-646"`, ports 59xxx, copy under `/tmp/e2e-stack-646`). Never reset or stop the shared stack (`allergy-detector`, 54xxx), never `supabase stop --all`, never run `scripts/e2e/run.sh` locally. E2E runs in CI via the `run-e2e` PR label.
- No release-mode Flutter builds. No UI: Hebrew/RTL copy, theme tokens and widget/business-logic separation have nothing to apply to; do not add any UI or `app/lib` change.
- No absolute local paths in committed or published text. Before the PR: `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs supabase app/test/tool` prints nothing.
- Commit footer: `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`. PR body ends with `🤖 Generated with [Claude Code](https://claude.com/claude-code)`.

## Interpretations (state them in the PR body under "Choices for review")

1. **The proposer's confirmation is a stored vote.** `add_product_with_allergens` and `propose_product_correction` insert a `confirm` vote for the caller. A trusted proposer is therefore the first trusted confirmation, every proposer is excluded from their own queue, and a proposer cannot vote twice. Display counts include it.
2. **"Supported by two registered accounts"** counts distinct non-anonymous accounts with a `confirm` vote on the correction, the proposer included.
3. **A rejection needs a non-blank reason** (22023 otherwise); a confirmation's reason is optional.
4. **Rejections are evaluated before confirmations** (only matters when both reach two, e.g. after a wait for the label photo).
5. **An acceptance while a credible allergen correction is pending applies its changes but leaves the product `under_review`** ("no other revision can make it checked"); once no credible correction is pending the product is `checked`. A never-checked product is not put `under_review` by a correction, only kept from becoming checked.
6. **Two trusted confirmations without barcode or label photo leave the revision pending**; it is re-evaluated on its next vote. A later accepted edit that adds the photo supersedes a pending `create`.
7. **`checked_at` is the time of the last acceptance**; a product returning to `checked` after a rejected correction keeps it.
8. **A product approved only by the old client flow** (`verified = true`, `status = 'unchecked'`, #645 choice 3) is treated as unchecked: the first of these functions that touches it writes `verified = false`.
9. **Fields equal to the current values are dropped from a correction**; a correction that changes nothing is refused (22023). An allergen change is a full map over the catalog, keyed by allergen id.
10. **Errors:** 42501 no session; 22023 invalid input; P0002 unknown or archived product, unknown revision; 55000 revision already decided; 23505 second vote by one account, or a barcode that belongs to another product (checked at proposal; a collision created later makes the accepting vote fail with 23505).

## Review Focus

1. **Two votes at the same moment** (two founders tapping ✓ together): exactly one decision, no lost vote. Pinned by the race check of Task 2 Step 7 and the Task 1 test `a vote locks the product row before it reads or writes votes`.
2. **Many untrusted or anonymous accounts confirming** (fake-account flood): stored and counted, never decide, and anonymous confirmations never make an allergen correction credible. Pinned by `OK 5` and `OK 13` of Task 2 Step 6.
3. **The app's existing add-product call after the migration** (8 named params, no new ones): must still return the same row shape, with no "could not choose the best candidate function" error. Pinned by Task 2 Step 8 (REST) and the Task 1 test `the migration drops the 9-argument overload first`.
4. **A malformed allergen map** (missing an allergen, unknown value, not an object) must be refused, never stored, because "not mentioned" would read as "absent". Pinned by `OK 11` of Task 2 Step 6.
5. **Clients calling the internal helpers directly** (`decide_product_revision`, `sync_product_check_status`) would let anyone force a decision. Pinned by `OK 1`, `OK 2` and `OK 16` of Task 2 Step 6 and the Task 1 test `clients cannot call the helpers`.

---

### Task 1: Migration, schema.sql mirror and schema tests

**Files:**
- Create: `app/test/tool/verification_functions_schema_test.dart`
- Create: `supabase/migrations/20261225140000_add_verification_functions.sql`
- Modify: `supabase/schema.sql` (the `add_product_with_allergens` block around lines 161–250; append a section at the end of the file)

**Interfaces:**
- Produces (client functions, what #648–#652 call):
  - `public.add_product_with_allergens(p_name_he text, p_barcode text default null, p_brand_id uuid default null, p_category text default null, p_ingredients text default null, p_is_kosher boolean default false, p_image_url text default null, contain_ids uuid[] default '{}', may_contain_ids uuid[] default '{}', p_label_photo_path text default null, p_country_of_manufacture text default null, p_manufacturer_name text default null, p_importer_name text default null) returns table (id, name_he, barcode, brand_id, category, ingredients, is_kosher, image_url, is_archived, brand_name_he, brand_trust_score)` — unchanged return shape. EXECUTE: anon, authenticated.
  - `public.propose_product_correction(p_product_id uuid, p_changes jsonb, p_reasons text[] default '{}', p_note text default null) returns uuid` — EXECUTE: authenticated.
  - `public.vote_on_revision(p_revision_id uuid, p_vote text, p_reason text default null, p_via_scan boolean default false) returns table (revision_state text, product_status text)` — EXECUTE: authenticated.
  - `public.review_queue(p_limit integer default 50) returns table (revision_id uuid, product_id uuid, kind text, changes jsonb, reasons text[], note text, created_at timestamptz, current_values jsonb, confirmations integer, trusted_confirmations integer, rejections integer, credible_allergen_correction boolean)` — EXECUTE: authenticated.
  - `changes` / `current_values` format: product field names as keys; `allergens` is `{ "<allergen uuid>": "contains" | "may_contain" | "absent" }` over the whole catalog.
- Produces (internal, no client EXECUTE): `product_allergen_map(uuid) returns jsonb`, `is_trusted_account(uuid) returns boolean`, `revision_result_complete(jsonb, text, text) returns boolean`, `revision_is_credible_allergen_correction(uuid) returns boolean`, `sync_product_check_status(uuid, boolean) returns text`, `decide_product_revision(uuid) returns text`.

- [ ] **Step 1: Write the failing schema test**

Create `app/test/tool/verification_functions_schema_test.dart` with exactly:

```dart
// Issue #646, community-verification design 4.3
// (docs/superpowers/specs/2026-12-24-community-verification-design.md).
//
// schema.sql and the #646 migration define the same verification functions:
// add_product_with_allergens files a pending 'create' revision,
// propose_product_correction an 'edit', vote_on_revision decides revisions,
// review_queue lists them without user ids, and six internal helpers that
// clients cannot call. The parity script compares only object names, so the
// function bodies, grants and the rules that are visible in the text are
// pinned here. Behaviour is checked on a scratch stack (PR body).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/schema_parity.dart';

// `flutter test` runs from app/, so the repo's supabase/ is one level up.
const _schemaPath = '../supabase/schema.sql';
const _migrationPath =
    '../supabase/migrations/20261225140000_add_verification_functions.sql';

String _read(String path) => File(path).readAsStringSync();

/// [sql] without comments, whitespace collapsed to one space, lower case.
String _code(String sql) => sql
    .replaceAll(RegExp(r'/\*[\s\S]*?\*/'), ' ')
    .replaceAll(RegExp(r'--[^\n]*'), '')
    .replaceAll(RegExp(r'\s+'), ' ')
    .toLowerCase();

/// The raw `create or replace function public.<name>( ... $$;` statement.
String _function(String sql, String name) {
  final match = RegExp(
    'create or replace function public\\.$name\\(.*?\\\$\\\$;',
    dotAll: true,
  ).firstMatch(sql);
  if (match == null) throw StateError('no function $name found');
  return match.group(0)!;
}

const _clientFunctions = {
  'add_product_with_allergens',
  'propose_product_correction',
  'vote_on_revision',
  'review_queue',
};

/// Internal helper -> its argument types, as the revoke statements name it.
const _helpers = {
  'product_allergen_map': 'uuid',
  'is_trusted_account': 'uuid',
  'revision_result_complete': 'jsonb, text, text',
  'revision_is_credible_allergen_correction': 'uuid',
  'sync_product_check_status': 'uuid, boolean',
  'decide_product_revision': 'uuid',
};

const _clientSignatures = {
  'propose_product_correction': 'uuid, jsonb, text[], text',
  'vote_on_revision': 'uuid, text, text, boolean',
  'review_queue': 'integer',
};

const _tables = [
  'products',
  'product_allergens',
  'product_revisions',
  'revision_votes',
  'profiles',
  'allergens',
  'brands',
  'pending_reviews',
  'users',
];

void main() {
  late final String schema;
  late final String migration;

  setUpAll(() {
    schema = _read(_schemaPath);
    migration = _read(_migrationPath);
  });

  group('the #646 functions in schema.sql and the migration', () {
    test('the migration declares exactly the ten functions', () {
      expect(parseDeclarations(migration), {
        for (final name in {..._clientFunctions, ..._helpers.keys})
          'function|$name',
      });
    });

    test('schema.sql and the migration define each function identically', () {
      for (final name in {..._clientFunctions, ..._helpers.keys}) {
        expect(
          _function(schema, name),
          _function(migration, name),
          reason: name,
        );
      }
    });

    test('schema.sql defines the SQL helpers after the tables they read', () {
      // language sql bodies are checked when they are created.
      final code = _code(schema);
      final votes = code.indexOf(
        'create table if not exists public.revision_votes (',
      );
      expect(votes, isNonNegative);
      for (final name in [
        'product_allergen_map',
        'is_trusted_account',
        'revision_is_credible_allergen_correction',
        'review_queue',
      ]) {
        expect(
          code.indexOf('create or replace function public.$name('),
          greaterThan(votes),
          reason: name,
        );
      }
    });

    test('every function pins an empty search_path', () {
      for (final name in {..._clientFunctions, ..._helpers.keys}) {
        expect(
          _code(_function(migration, name)),
          contains("set search_path = ''"),
          reason: name,
        );
      }
    });

    test('exactly the four client functions are SECURITY DEFINER', () {
      for (final name in _clientFunctions) {
        expect(
          _code(_function(migration, name)),
          contains("security definer set search_path = ''"),
          reason: name,
        );
      }
      for (final name in _helpers.keys) {
        expect(
          _code(_function(migration, name)),
          isNot(contains('security definer')),
          reason: name,
        );
      }
    });

    test('every relation is schema-qualified', () {
      for (final name in {..._clientFunctions, ..._helpers.keys}) {
        final fn = _code(_function(migration, name));
        final body = fn.substring(fn.indexOf(r'as $$'));
        for (final table in _tables) {
          expect(
            RegExp('(?:into|from|join|update) $table\\b').hasMatch(body),
            isFalse,
            reason: '$name: $table must be schema-qualified',
          );
        }
        expect(body, isNot(matches(RegExp(r'(?<![.\w])uid\('))), reason: name);
      }
    });
  });

  group('grants (#646)', () {
    test('clients cannot call the helpers', () {
      for (final sql in [schema, migration]) {
        final code = _code(sql);
        _helpers.forEach((name, args) {
          expect(
            code,
            contains(
              'revoke execute on function public.$name($args) '
              'from public, anon, authenticated;',
            ),
            reason: name,
          );
          expect(
            RegExp(
              'grant execute on function public\\.$name\\(',
            ).hasMatch(code),
            isFalse,
            reason: name,
          );
        });
      }
    });

    test('propose, vote and the queue are for signed-in sessions only', () {
      for (final sql in [schema, migration]) {
        final code = _code(sql);
        _clientSignatures.forEach((name, args) {
          final revoke = code.indexOf(
            'revoke execute on function public.$name($args) from public, anon;',
          );
          final grant = code.indexOf(
            'grant execute on function public.$name($args) to authenticated;',
          );
          expect(revoke, isNonNegative, reason: name);
          expect(grant, greaterThan(revoke), reason: name);
        });
      }
    });

    test('add_product_with_allergens keeps EXECUTE for the app roles', () {
      const grant =
          'grant execute on function public.add_product_with_allergens( '
          'text, text, uuid, text, text, boolean, text, uuid[], uuid[], '
          'text, text, text, text ) to anon, authenticated;';
      expect(_code(schema), contains(grant));
      expect(_code(migration), contains(grant));
    });

    test('the migration drops the 9-argument overload first', () {
      final code = _code(migration);
      final drop = code.indexOf(
        'drop function if exists public.add_product_with_allergens( '
        'text, text, uuid, text, text, boolean, text, uuid[], uuid[] );',
      );
      expect(drop, isNonNegative);
      expect(
        drop,
        lessThan(
          code.indexOf(
            'create or replace function public.add_product_with_allergens(',
          ),
        ),
      );
    });
  });

  group('rules visible in the text (#646)', () {
    test('add_product_with_allergens takes the new fields and files a '
        'create revision with the submitter confirmation', () {
      final fn = _code(_function(schema, 'add_product_with_allergens'));
      for (final param in [
        'p_label_photo_path text default null',
        'p_country_of_manufacture text default null',
        'p_manufacturer_name text default null',
        'p_importer_name text default null',
      ]) {
        expect(fn, contains(param));
      }
      expect(
        fn,
        contains(
          'insert into public.product_revisions '
          '(product_id, kind, changes, proposer_id)',
        ),
      );
      expect(
        fn,
        contains(
          "jsonb_build_object('allergens', "
          'public.product_allergen_map(new_product_id))',
        ),
      );
      expect(
        fn,
        contains(
          'insert into public.revision_votes (revision_id, voter_id, vote) '
          "values (new_revision_id, caller_id, 'confirm');",
        ),
      );
      // The create revision reads the allergen rows, so it comes after them.
      expect(
        fn.indexOf('insert into public.product_revisions'),
        greaterThan(fn.indexOf('insert into public.product_allergens')),
      );
    });

    test('a correction records the proposer confirmation', () {
      final fn = _code(_function(schema, 'propose_product_correction'));
      expect(
        fn,
        contains(
          'insert into public.revision_votes (revision_id, voter_id, vote) '
          "values (v_revision_id, caller_id, 'confirm');",
        ),
      );
      expect(fn, contains("values (p.id, 'edit', v_changes,"));
      expect(fn, contains('for update;'));
    });

    test('a vote locks the product row before it reads or writes votes', () {
      final fn = _code(_function(schema, 'vote_on_revision'));
      final lock = fn.indexOf(
        'perform 1 from public.products pr where pr.id = v_product_id for update;',
      );
      expect(lock, isNonNegative);
      expect(lock, lessThan(fn.indexOf('insert into public.revision_votes')));
      expect(
        fn,
        contains(
          'on conflict on constraint revision_votes_one_per_account do nothing;',
        ),
      );
    });

    test('only trusted votes decide: two rejections, then two confirmations '
        'with a barcode and a label photo', () {
      final fn = _code(_function(schema, 'decide_product_revision'));
      expect(fn, contains('and public.is_trusted_account(v.voter_id);'));
      final reject = fn.indexOf('if v_rejects >= 2 then');
      final accept = fn.indexOf(
        'if v_confirms >= 2 and public.revision_result_complete('
        'r.changes, p.barcode, p.label_photo_path) then',
      );
      expect(reject, isNonNegative);
      expect(accept, greaterThan(reject));
      expect(fn, contains("set state = 'superseded', decided_at = now()"));
      expect(
        fn,
        contains(
          "set state = 'accepted', decided_at = now(), previous = v_previous",
        ),
      );
    });

    test('trusted means reputation of at least 100, or an admin', () {
      expect(
        _code(_function(schema, 'is_trusted_account')),
        contains('and (pr.reputation >= 100 or pr.is_admin = true)'),
      );
    });

    test('a credible allergen correction: trusted proposer or two '
        'registered supporters', () {
      final fn = _code(
        _function(schema, 'revision_is_credible_allergen_correction'),
      );
      expect(fn, contains("and r.kind = 'edit' and r.changes ? 'allergens'"));
      expect(fn, contains('public.is_trusted_account(r.proposer_id)'));
      expect(fn, contains('and not u.is_anonymous ) >= 2'));
    });

    test('verified is written together with status', () {
      expect(
        _code(_function(schema, 'sync_product_check_status')),
        contains("verified = (v_status = 'checked')"),
      );
    });

    test('the review queue returns no user ids and skips own votes', () {
      final fn = _code(_function(schema, 'review_queue'));
      final returns = fn.substring(0, fn.indexOf(' language sql'));
      expect(returns, isNot(contains('proposer')));
      expect(returns, isNot(contains('voter')));
      expect(
        fn,
        contains('where v.revision_id = r.id and v.voter_id = auth.uid()'),
      );
      expect(
        fn,
        contains(
          'order by public.revision_is_credible_allergen_correction(r.id) desc',
        ),
      );
      expect(
        fn,
        contains(
          'and public.revision_result_complete('
          'r.changes, p.barcode, p.label_photo_path)',
        ),
      );
    });
  });
}
```

- [ ] **Step 2: Run it to verify it fails**

Run: `env -C <repo>/app flutter test test/tool/verification_functions_schema_test.dart`
Expected: FAIL (`setUpAll` throws `PathNotFoundException` for `20261225140000_add_verification_functions.sql`).

- [ ] **Step 3: Create the migration**

Create `supabase/migrations/20261225140000_add_verification_functions.sql` with exactly:

```sql
-- Issue #646: community verification, the functions
-- (docs/superpowers/specs/2026-12-24-community-verification-design.md, 4.3).
--
-- Clients change products only through these functions. #645 left clients
-- no write on product_revisions or revision_votes, so every write below runs
-- as the function owner (SECURITY DEFINER) with search_path pinned to '' and
-- every object schema-qualified.
--
-- Client functions (EXECUTE for authenticated; add_product_with_allergens
-- also for anon, which it rejects with 42501 when there is no session):
--   add_product_with_allergens  adds an unchecked product and its pending
--     'create' revision, whose changes list every catalog allergen as
--     contains, may_contain or absent. It now also takes the label photo,
--     country of manufacture, manufacturer and importer. Until #626 it still
--     writes the pending_reviews row.
--   propose_product_correction  files a pending 'edit' revision with only
--     the fields that change, the reasons and a note.
--   vote_on_revision            confirms or rejects a pending revision (a
--     rejection needs a reason), records whether the vote followed a scan,
--     and decides the revision when the rules allow.
--   review_queue                the pending revisions the caller has not
--     voted on whose resulting product has a barcode and a label photo, with
--     the current values and the vote counts, without user ids. Credible
--     allergen corrections come first.
--
-- Rules (design 4.3):
--   * Trusted = reputation >= 100 or admin (is_trusted_account). The
--     proposer's confirm vote is recorded with the revision, so a trusted
--     proposer counts as the first confirmation and nobody votes twice
--     (revision_votes_one_per_account).
--   * Accept: two confirmations from different trusted accounts, and the
--     resulting product has a barcode and a label photo. The changes are
--     applied, previous keeps the replaced values, checked_at is set, and a
--     still-pending 'create' revision of the product is superseded.
--   * Reject: two rejections from different trusted accounts; nothing is
--     applied. Rejections are counted before confirmations.
--   * Credible allergen correction: an 'edit' that changes allergens and is
--     proposed by a trusted account or confirmed by two registered
--     (non-anonymous) accounts, the proposer included. While one is pending,
--     a product that was checked is 'under_review' and no acceptance makes it
--     'checked'; once none is pending it is 'checked' again.
--   * Votes from accounts that are not trusted are stored and counted for
--     display, and never decide.
--   * Every vote and proposal locks the product row first, so two votes sent
--     at the same moment are decided one after the other.
--   * verified is written together with status: verified = (status =
--     'checked') for every product these functions touch.
--
-- Errors: 42501 no session; 22023 invalid input; P0002 unknown revision or
-- product; 55000 revision already decided; 23505 second vote by one account,
-- or a barcode that belongs to another product.
--
-- add_product_with_allergens gains four parameters, so the old 9-argument
-- function is dropped first: a second overload would make the PostgREST call
-- ambiguous. Idempotent: re-running drops nothing that exists and replaces
-- every function with itself. Kept in sync with supabase/schema.sql.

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
-- confirmation included. The caller checks that the revision is pending.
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
        public.is_trusted_account(r.proposer_id)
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
-- set on acceptance only. Returns the new status.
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

-- 2. add_product_with_allergens ---------------------------------------------

drop function if exists public.add_product_with_allergens(
  text, text, uuid, text, text, boolean, text, uuid[], uuid[]
);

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
  p_importer_name text default null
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
begin
  -- The review row is attributed to the caller (#506): without a session
  -- there is no one to attribute it to, so refuse before writing anything.
  if caller_id is null then
    raise exception 'add_product_with_allergens requires a signed-in session'
      using errcode = '42501',
            hint = 'Sign in (anonymously) before adding a product.';
  end if;

  insert into public.products (
    name_he, barcode, brand_id, category, ingredients, is_kosher, image_url,
    label_photo_path, country_of_manufacture, manufacturer_name, importer_name
  )
  values (
    p_name_he, p_barcode, p_brand_id, p_category, p_ingredients, p_is_kosher, p_image_url,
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
      'barcode', p_barcode,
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

grant execute on function public.add_product_with_allergens(
  text, text, uuid, text, text, boolean, text, uuid[], uuid[], text, text, text, text
) to anon, authenticated;

-- 3. propose_product_correction ---------------------------------------------

-- p_changes holds only product fields: name_he (non-blank text), barcode,
-- category, ingredients, image_url, label_photo_path,
-- country_of_manufacture, manufacturer_name, importer_name (text or null),
-- brand_id (an existing brand id or null), is_kosher (boolean) and allergens
-- (every catalog allergen id mapped to contains, may_contain or absent).
-- Fields equal to the current values are dropped; nothing left is an error.
-- Returns the new revision id.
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
  perform 1 from public.products pr where pr.id = v_product_id for update;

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
```

Run: `grep -n "^-- [0-9]\. " <repo>/supabase/migrations/20261225140000_add_verification_functions.sql`
Expected: section 1 at line 58, section 2 at 285, section 3 at 412, section 4 at 537, section 5 at 605 (Step 4c relies on 58–284 and 412–end; if the numbers differ, the copy is not verbatim: fix it).

- [ ] **Step 4: Mirror the functions in `supabase/schema.sql`**

**4a. `add_product_with_allergens` block** (Edit tool, five exact replacements; the function text from `create or replace function public.add_product_with_allergens(` to `$$;` must end up byte-identical to the migration's):

1. After the line `-- Migration: supabase/migrations/20261223220000_add_product_queues_pending_review.sql (issue #506).` (directly above `create or replace function public.add_product_with_allergens(`) insert:

```sql
--
-- Community verification (issue #646, design 4.3): the call also takes the
-- label photo, country of manufacture, manufacturer and importer, and files
-- the product's pending 'create' revision, whose changes list every catalog
-- allergen as contains, may_contain or absent, with the submitter's own
-- confirmation. The product starts unchecked. The revision functions are at
-- the end of this file.
-- Migration: supabase/migrations/20261225140000_add_verification_functions.sql (issue #646).
```

2. Replace the parameter tail `  may_contain_ids uuid[] default '{}'\n)\nreturns table (` with:

```sql
  may_contain_ids uuid[] default '{}',
  p_label_photo_path text default null,
  p_country_of_manufacture text default null,
  p_manufacturer_name text default null,
  p_importer_name text default null
)
returns table (
```

3. In `declare`, add `  new_revision_id uuid;` between `  new_product_id uuid;` and `  caller_id uuid := auth.uid();`.

4. Replace everything from `  insert into public.products (name_he, barcode, brand_id, category, ingredients, is_kosher, image_url)` through the end of the `product_allergens` insert (`  from unnest(may_contain_ids) as allergen_id;`) with the migration's text for the same span: from `  insert into public.products (` through `  values (new_revision_id, caller_id, 'confirm');` (migration section 2: the multi-line products insert, the unchanged `product_allergens` insert, the `-- The pending 'create' revision (#646)` comment, the `product_revisions` insert and the `revision_votes` insert). The `pending_reviews` insert and `return query` that follow stay as they are.

5. Replace the grant's argument line `  text, text, uuid, text, text, boolean, text, uuid[], uuid[]` (in `grant execute on function public.add_product_with_allergens(`) with `  text, text, uuid, text, text, boolean, text, uuid[], uuid[], text, text, text, text`.

**4b. Section header at the end of the file.** Append (one `>>` redirection from a scratch file written with the Write tool, or the Edit tool at the end of the file; the file currently ends with `grant select on table public.revision_votes to authenticated;`):

```sql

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

```

**4c. Copy sections 1, 3, 4 and 5 of the migration verbatim** (helpers with their revokes, then propose, vote and queue with their grants; section 2 is already mirrored in 4a):

Run: `sed -n '58,284p' <repo>/supabase/migrations/20261225140000_add_verification_functions.sql >> <repo>/supabase/schema.sql`
Run: `sed -n '412,$p' <repo>/supabase/migrations/20261225140000_add_verification_functions.sql >> <repo>/supabase/schema.sql`
Run: `git -C <repo> diff --stat`
Expected: `supabase/schema.sql | 569 +++-` (565 insertions, 4 deletions).

- [ ] **Step 5: Run the schema tests**

Run: `env -C <repo>/app flutter test test/tool/verification_functions_schema_test.dart test/tool/add_product_pending_review_rpc_test.dart test/tool/community_verification_schema_test.dart test/tool/report_images_schema_test.dart test/tool/schema_parity_test.dart`
Expected: `All tests passed!` (the new file contributes 18 tests; `schema.sql matches the newest migration that defines the RPC` now compares against the #646 migration).

- [ ] **Step 6: Commit**

Run: `git -C <repo> add app/test/tool/verification_functions_schema_test.dart supabase/migrations/20261225140000_add_verification_functions.sql supabase/schema.sql`
Run: `git -C <repo> commit -m "feat(db): verification functions: submit, correct, vote, apply and review queue (#646)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

---

### Task 2: Behaviour on an isolated scratch stack

Mirrors PRs #665 / #670 / #671: own `project_id` and ports, migrations from scratch, re-apply, parity, then every rule with separate accounts (founder, second founder, admin, two registered normal accounts, one anonymous account, no session). Project `allergy-detector-646` on ports 59xxx (the shared stack is 54xxx and must be left alone). **Never run `supabase stop --all`, never reset the shared stack.** If the Supabase CLI or Docker is unavailable (e.g. inside the `docker/` container), skip this task and write "DB-level verification not run: <reason>" in the PR body; never fake results. No repo change in this task unless a check fails.

**Files:** none in the repo (scratch copy and scripts under `/tmp/e2e-stack-646`).

**Interfaces:**
- Consumes: Task 1's migration and schema.sql, `scripts/e2e/supabase-up.sh`, `scripts/e2e/check-schema-parity.sh`.
- Produces: verification output for the PR body.

- [ ] **Step 1: Make the scratch copy**

Run: `mkdir -p /tmp/e2e-stack-646`
Run: `cp -r <repo>/supabase /tmp/e2e-stack-646/supabase`
Run: `sed -i -E -e 's/^project_id = "allergy-detector"/project_id = "allergy-detector-646"/' -e 's/^(port|shadow_port) = 54([0-9]{3})$/\1 = 59\2/' /tmp/e2e-stack-646/supabase/config.toml`
Run: `grep -n -E "^(project_id|port|shadow_port) =" /tmp/e2e-stack-646/supabase/config.toml`
Expected: `project_id = "allergy-detector-646"` and ports `59321`, `59322`, `59320`, `59329`, `59323`, `59324`, `59327`.

- [ ] **Step 2: Start, reset and seed it (all migrations from scratch)**

Run (timeout 600000 ms): `env -C <repo> SUPABASE_WORKDIR=/tmp/e2e-stack-646 E2E_ENV_FILE=/tmp/e2e-stack-646/e2e.env.json scripts/e2e/supabase-up.sh`
Expected: `Applying migration 20261225140000_add_verification_functions.sql...`, `Seeding data from supabase/seed.sql...`, ends with `Local Supabase is up.`

- [ ] **Step 3: Schema parity**

Run: `env -C <repo> SUPABASE_WORKDIR=/tmp/e2e-stack-646 scripts/e2e/check-schema-parity.sh`
Expected: `Schema parity OK: all 79 objects declared in ...` (exit 0).

- [ ] **Step 4: Re-apply the migration (idempotency)**

Run: `docker exec -i supabase_db_allergy-detector-646 psql -U postgres -d postgres -v ON_ERROR_STOP=1 -q -f - < <repo>/supabase/migrations/20261225140000_add_verification_functions.sql`
Expected: exit 0; the only output is `NOTICE:  function public.add_product_with_allergens(text,text,uuid,text,text,pg_catalog.bool,text,uuid[],uuid[]) does not exist, skipping`.

- [ ] **Step 5: Catalog size**

Run: `docker exec supabase_db_allergy-detector-646 psql -U postgres -d postgres -At -c "select count(*) from public.allergens"`
Expected: `14`.

- [ ] **Step 6: Every rule, one transaction, rolled back**

Write `/tmp/e2e-stack-646/check_646.sql` (Write tool) with exactly this content:

```sql
-- Issue #646 scratch-stack check. Runs in one transaction and rolls back.
-- Every check prints `OK <n> ...` or aborts with an error.
\set ON_ERROR_STOP on
\o /dev/null
begin;

-- Accounts (as postgres): two founders (500), an admin (reputation 0), two
-- registered normal accounts and one anonymous account.
insert into auth.users (id, aud, role, email, is_anonymous) values
  ('64600000-0000-4000-8000-000000000001', 'authenticated', 'authenticated', 'founder1-646@example.test', false),
  ('64600000-0000-4000-8000-000000000002', 'authenticated', 'authenticated', 'founder2-646@example.test', false),
  ('64600000-0000-4000-8000-000000000003', 'authenticated', 'authenticated', 'admin-646@example.test', false),
  ('64600000-0000-4000-8000-000000000004', 'authenticated', 'authenticated', 'normal1-646@example.test', false),
  ('64600000-0000-4000-8000-000000000005', 'authenticated', 'authenticated', 'normal2-646@example.test', false),
  ('64600000-0000-4000-8000-000000000006', 'authenticated', 'authenticated', null, true);
update public.profiles set reputation = 500, is_founder = true
  where id in ('64600000-0000-4000-8000-000000000001', '64600000-0000-4000-8000-000000000002');
update public.profiles set is_admin = true
  where id = '64600000-0000-4000-8000-000000000003';

-- No session: the anon role without a user.
set local role anon;
select set_config('request.jwt.claims', '{"role": "anon"}', true);
do $$
begin
  begin
    perform public.add_product_with_allergens(p_name_he => 'no session', p_barcode => '6460000000099');
    raise exception 'FAIL 1: add_product_with_allergens without a session';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.propose_product_correction('64600000-0000-4000-8000-000000000099', '{"name_he": "x"}');
    raise exception 'FAIL 1: propose_product_correction without a session';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.vote_on_revision('64600000-0000-4000-8000-000000000099', 'confirm');
    raise exception 'FAIL 1: vote_on_revision without a session';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.review_queue();
    raise exception 'FAIL 1: review_queue without a session';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.decide_product_revision('64600000-0000-4000-8000-000000000099');
    raise exception 'FAIL 1: anon called an internal helper';
  exception when insufficient_privilege then null;
  end;
  raise notice 'OK 1 no session: every function is refused with 42501';
end $$;

reset role;
set local role authenticated;

-- Founder 1 adds product A with barcode and label photo.
select set_config('request.jwt.claims', '{"sub": "64600000-0000-4000-8000-000000000001", "role": "authenticated"}', true);
do $$
declare
  a1 uuid := (select id from public.allergens order by id limit 1);
  a2 uuid := (select id from public.allergens order by id offset 1 limit 1);
  pid uuid;
  rid uuid;
  ch jsonb;
begin
  begin
    perform public.decide_product_revision('64600000-0000-4000-8000-000000000099');
    raise exception 'FAIL 2: authenticated called an internal helper';
  exception when insufficient_privilege then null;
  end;
  select id into pid from public.add_product_with_allergens(
    p_name_he => 'product 646 A', p_barcode => '6460000000001',
    p_ingredients => 'water', contain_ids => array[a1], may_contain_ids => array[a2],
    p_label_photo_path => 'labels/646-a.jpg', p_country_of_manufacture => 'Israel',
    p_manufacturer_name => 'Maker', p_importer_name => 'Importer');
  assert (select status = 'unchecked' and not verified and checked_at is null
            and label_photo_path = 'labels/646-a.jpg' and country_of_manufacture = 'Israel'
            and manufacturer_name = 'Maker' and importer_name = 'Importer'
          from public.products where id = pid), 'product A columns';
  select r.id, r.changes into rid, ch from public.product_revisions r
    where r.product_id = pid and r.kind = 'create' and r.state = 'pending';
  assert rid is not null, 'no pending create revision';
  assert ch ->> 'label_photo_path' = 'labels/646-a.jpg' and ch ->> 'country_of_manufacture' = 'Israel'
     and ch ->> 'manufacturer_name' = 'Maker' and ch ->> 'importer_name' = 'Importer'
     and ch ->> 'barcode' = '6460000000001', 'create changes fields';
  assert (select count(*) from jsonb_object_keys(ch -> 'allergens')) = (select count(*) from public.allergens),
    'create lists every catalog allergen';
  assert ch -> 'allergens' ->> a1::text = 'contains' and ch -> 'allergens' ->> a2::text = 'may_contain', 'picks';
  assert (select count(*) from jsonb_each_text(ch -> 'allergens') e where e.value = 'absent')
         = (select count(*) from public.allergens) - 2, 'the rest absent';
  assert (select count(*) from public.revision_votes v
          where v.revision_id = rid and v.voter_id = auth.uid() and v.vote = 'confirm') = 1,
    'submitter confirmation recorded';
  assert (select count(*) from public.pending_reviews where product_id = pid) = 1, 'pending_reviews row';
  perform set_config('t646.prod_a', pid::text, true);
  perform set_config('t646.rev_a', rid::text, true);
  raise notice 'OK 2 add_product_with_allergens: unchecked product, pending create listing all % allergens, submitter confirmation, pending_reviews row',
    (select count(*) from public.allergens);

  begin
    perform public.vote_on_revision(rid, 'confirm');
    raise exception 'FAIL 3: the submitter voted twice';
  exception when unique_violation then null;
  end;
  raise notice 'OK 3 one vote per account: the submitter cannot vote again';

  begin
    perform public.vote_on_revision(rid, 'reject');
    raise exception 'FAIL 4: a rejection without a reason';
  exception when invalid_parameter_value then null;
  end;
  begin
    perform public.vote_on_revision(rid, 'maybe');
    raise exception 'FAIL 4: an unknown vote';
  exception when invalid_parameter_value then null;
  end;
  begin
    perform public.vote_on_revision('64600000-0000-4000-8000-000000000099', 'confirm');
    raise exception 'FAIL 4: a vote on an unknown revision';
  exception when no_data_found then null;
  end;
  raise notice 'OK 4 votes: a rejection needs a reason, only confirm/reject, unknown revision is P0002';
end $$;

-- Untrusted votes (two registered, one anonymous) never decide.
select set_config('request.jwt.claims', '{"sub": "64600000-0000-4000-8000-000000000004", "role": "authenticated"}', true);
select public.vote_on_revision(current_setting('t646.rev_a')::uuid, 'confirm');
select set_config('request.jwt.claims', '{"sub": "64600000-0000-4000-8000-000000000005", "role": "authenticated"}', true);
select public.vote_on_revision(current_setting('t646.rev_a')::uuid, 'confirm');
select set_config('request.jwt.claims', '{"sub": "64600000-0000-4000-8000-000000000006", "role": "authenticated"}', true);
do $$
declare
  st text;
  ps text;
begin
  select revision_state, product_status into st, ps
    from public.vote_on_revision(current_setting('t646.rev_a')::uuid, 'confirm', null, true);
  assert st = 'pending' and ps = 'unchecked', 'untrusted votes decided';
  assert (select state from public.product_revisions where id = current_setting('t646.rev_a')::uuid) = 'pending';
  raise notice 'OK 5 three untrusted confirmations (one anonymous) are stored and decide nothing';
end $$;

-- The admin's queue shows revision A with the counts; normal 1's does not.
select set_config('request.jwt.claims', '{"sub": "64600000-0000-4000-8000-000000000003", "role": "authenticated"}', true);
do $$
declare
  q record;
begin
  select * into q from public.review_queue() where revision_id = current_setting('t646.rev_a')::uuid;
  assert q.revision_id is not null, 'revision A missing from the queue';
  assert q.confirmations = 4 and q.trusted_confirmations = 1 and q.rejections = 0, 'counts';
  assert q.kind = 'create' and not q.credible_allergen_correction;
  assert q.current_values ->> 'barcode' = '6460000000001'
     and q.current_values ->> 'label_photo_path' = 'labels/646-a.jpg'
     and q.current_values ->> 'status' = 'unchecked'
     and (select count(*) from jsonb_object_keys(q.current_values -> 'allergens')) = (select count(*) from public.allergens),
    'current values';
  raise notice 'OK 6 review_queue: current values, 4 confirmations of which 1 trusted, 0 rejections';
end $$;
select set_config('request.jwt.claims', '{"sub": "64600000-0000-4000-8000-000000000004", "role": "authenticated"}', true);
do $$
begin
  assert not exists (select 1 from public.review_queue() where revision_id = current_setting('t646.rev_a')::uuid),
    'the queue lists a revision the caller voted on';
  raise notice 'OK 6b review_queue leaves out revisions the caller voted on';
end $$;

-- Founder 2 confirms after a scan: two trusted confirmations accept.
select set_config('request.jwt.claims', '{"sub": "64600000-0000-4000-8000-000000000002", "role": "authenticated"}', true);
do $$
declare
  st text;
  ps text;
  rev record;
begin
  select revision_state, product_status into st, ps
    from public.vote_on_revision(current_setting('t646.rev_a')::uuid, 'confirm', null, true);
  assert st = 'accepted' and ps = 'checked', format('accept: %s %s', st, ps);
  assert (select status = 'checked' and verified and checked_at is not null
          from public.products where id = current_setting('t646.prod_a')::uuid), 'product A checked';
  select id, state, decided_at, changes, previous into rev
    from public.product_revisions where id = current_setting('t646.rev_a')::uuid;
  assert rev.state = 'accepted' and rev.decided_at is not null and rev.previous is not null, 'revision accepted';
  assert (select array_agg(k order by k) from jsonb_object_keys(rev.previous) k)
       = (select array_agg(k order by k) from jsonb_object_keys(rev.changes) k), 'previous keys';
  assert (select via_scan from public.revision_votes where revision_id = rev.id and voter_id = auth.uid()), 'via_scan';
  raise notice 'OK 7 two trusted confirmations (submitter + founder 2) accept: checked, verified, checked_at, previous';
  begin
    perform public.vote_on_revision(current_setting('t646.rev_a')::uuid, 'reject', 'late');
    raise exception 'FAIL 8: a vote on a decided revision';
  exception when object_not_in_prerequisite_state then null;
  end;
  raise notice 'OK 8 a decided revision takes no more votes (55000)';
end $$;

-- Product B: no label photo yet. Two trusted confirmations do not accept.
select set_config('request.jwt.claims', '{"sub": "64600000-0000-4000-8000-000000000001", "role": "authenticated"}', true);
do $$
declare
  pid uuid;
begin
  select id into pid from public.add_product_with_allergens(p_name_he => 'product 646 B', p_barcode => '6460000000002');
  perform set_config('t646.prod_b', pid::text, true);
  perform set_config('t646.rev_b', (select id from public.product_revisions where product_id = pid)::text, true);
end $$;
select set_config('request.jwt.claims', '{"sub": "64600000-0000-4000-8000-000000000002", "role": "authenticated"}', true);
do $$
declare
  st text;
  ps text;
  rid uuid;
begin
  select revision_state, product_status into st, ps
    from public.vote_on_revision(current_setting('t646.rev_b')::uuid, 'confirm');
  assert st = 'pending' and ps = 'unchecked', 'accepted without a label photo';
  rid := public.propose_product_correction(current_setting('t646.prod_b')::uuid,
           '{"label_photo_path": "labels/646-b.jpg"}', array['label_photo'], 'photo added');
  perform set_config('t646.rev_b_edit', rid::text, true);
  assert (select status from public.products where id = current_setting('t646.prod_b')::uuid) = 'unchecked';
end $$;
select set_config('request.jwt.claims', '{"sub": "64600000-0000-4000-8000-000000000003", "role": "authenticated"}', true);
do $$
declare
  st text;
  ps text;
begin
  assert not exists (select 1 from public.review_queue() where revision_id = current_setting('t646.rev_b')::uuid),
    'the queue lists a revision without a label photo';
  assert exists (select 1 from public.review_queue() where revision_id = current_setting('t646.rev_b_edit')::uuid),
    'the queue misses the edit that adds the photo';
  select revision_state, product_status into st, ps
    from public.vote_on_revision(current_setting('t646.rev_b_edit')::uuid, 'confirm');
  assert st = 'accepted' and ps = 'checked', format('edit B: %s %s', st, ps);
  assert (select label_photo_path from public.products where id = current_setting('t646.prod_b')::uuid) = 'labels/646-b.jpg';
  assert (select state from public.product_revisions where id = current_setting('t646.rev_b')::uuid) = 'superseded';
  raise notice 'OK 9 no label photo: 2 trusted confirmations wait; an accepted edit adding it checks the product and supersedes the create';
end $$;

-- A rejected name change (normal 1) applies nothing.
select set_config('request.jwt.claims', '{"sub": "64600000-0000-4000-8000-000000000004", "role": "authenticated"}', true);
do $$
declare
  rid uuid;
begin
  rid := public.propose_product_correction(current_setting('t646.prod_a')::uuid,
           '{"name_he": "renamed 646", "ingredients": "water"}', array['name_wrong'], 'typo');
  perform set_config('t646.rev_a_name', rid::text, true);
  assert (select changes = '{"name_he": "renamed 646"}'::jsonb from public.product_revisions where id = rid),
    'unchanged fields are dropped';
  assert (select status from public.products where id = current_setting('t646.prod_a')::uuid) = 'checked';
end $$;
select set_config('request.jwt.claims', '{"sub": "64600000-0000-4000-8000-000000000001", "role": "authenticated"}', true);
select public.vote_on_revision(current_setting('t646.rev_a_name')::uuid, 'reject', 'the label says otherwise');
select set_config('request.jwt.claims', '{"sub": "64600000-0000-4000-8000-000000000002", "role": "authenticated"}', true);
do $$
declare
  st text;
  ps text;
begin
  select revision_state, product_status into st, ps
    from public.vote_on_revision(current_setting('t646.rev_a_name')::uuid, 'reject', 'same as the package');
  assert st = 'rejected' and ps = 'checked', format('reject: %s %s', st, ps);
  assert (select name_he from public.products where id = current_setting('t646.prod_a')::uuid) = 'product 646 A';
  raise notice 'OK 10 two trusted rejections reject and apply nothing';
end $$;

-- Input checks (normal 1).
select set_config('request.jwt.claims', '{"sub": "64600000-0000-4000-8000-000000000004", "role": "authenticated"}', true);
do $$
declare
  pa uuid := current_setting('t646.prod_a')::uuid;
  short_map jsonb := (select jsonb_object_agg(a.id::text, 'absent') from (select id from public.allergens order by id offset 1) a);
  bad_map jsonb := (select jsonb_object_agg(a.id::text, 'maybe') from public.allergens a);
begin
  begin perform public.propose_product_correction(pa, '{"price": 1}');
    raise exception 'FAIL 11: unknown field'; exception when invalid_parameter_value then null; end;
  begin perform public.propose_product_correction(pa, jsonb_build_object('allergens', short_map));
    raise exception 'FAIL 11: allergens missing one'; exception when invalid_parameter_value then null; end;
  begin perform public.propose_product_correction(pa, jsonb_build_object('allergens', bad_map));
    raise exception 'FAIL 11: allergen value'; exception when invalid_parameter_value then null; end;
  begin perform public.propose_product_correction(pa, '{"name_he": "product 646 A"}');
    raise exception 'FAIL 11: no change'; exception when invalid_parameter_value then null; end;
  begin perform public.propose_product_correction(pa, '{"name_he": "  "}');
    raise exception 'FAIL 11: blank name'; exception when invalid_parameter_value then null; end;
  begin perform public.propose_product_correction(pa, '{"is_kosher": "yes"}');
    raise exception 'FAIL 11: is_kosher text'; exception when invalid_parameter_value then null; end;
  begin perform public.propose_product_correction(pa, '{"brand_id": "64600000-0000-4000-8000-000000000099"}');
    raise exception 'FAIL 11: unknown brand'; exception when invalid_parameter_value then null; end;
  begin perform public.propose_product_correction(pa, '["name_he"]');
    raise exception 'FAIL 11: not an object'; exception when invalid_parameter_value then null; end;
  begin perform public.propose_product_correction(pa, '{"barcode": "6460000000002"}');
    raise exception 'FAIL 11: barcode of product B'; exception when unique_violation then null; end;
  begin perform public.propose_product_correction('64600000-0000-4000-8000-000000000099', '{"name_he": "x"}');
    raise exception 'FAIL 11: unknown product'; exception when no_data_found then null; end;
  raise notice 'OK 11 corrections: unknown field, incomplete or invalid allergens, no change, blank name, types, unknown brand, taken barcode, unknown product are refused';
end $$;

-- Credible allergen correction from a trusted account (founder 1).
select set_config('request.jwt.claims', '{"sub": "64600000-0000-4000-8000-000000000001", "role": "authenticated"}', true);
do $$
declare
  a1 uuid := (select id from public.allergens order by id limit 1);
  a2 uuid := (select id from public.allergens order by id offset 1 limit 1);
  a3 uuid := (select id from public.allergens order by id offset 2 limit 1);
  rid uuid;
begin
  rid := public.propose_product_correction(current_setting('t646.prod_a')::uuid,
    jsonb_build_object('allergens', (select jsonb_object_agg(a.id::text,
      case when a.id in (a1, a3) then 'contains' when a.id = a2 then 'may_contain' else 'absent' end)
      from public.allergens a)),
    array['allergens_wrong'], null);
  perform set_config('t646.rev_a_allergen1', rid::text, true);
  assert (select status = 'under_review' and not verified from public.products
          where id = current_setting('t646.prod_a')::uuid), 'trusted allergen correction did not start a review';
end $$;
select set_config('request.jwt.claims', '{"sub": "64600000-0000-4000-8000-000000000002", "role": "authenticated"}', true);
do $$
begin
  perform set_config('t646.rev_a_maker',
    public.propose_product_correction(current_setting('t646.prod_a')::uuid, '{"manufacturer_name": "Maker 2"}')::text, true);
end $$;
select set_config('request.jwt.claims', '{"sub": "64600000-0000-4000-8000-000000000003", "role": "authenticated"}', true);
do $$
declare
  st text;
  ps text;
begin
  select revision_id::text into st from public.review_queue() limit 1;
  assert st = current_setting('t646.rev_a_allergen1'), 'credible correction is not first in the queue';
  select revision_state, product_status into st, ps
    from public.vote_on_revision(current_setting('t646.rev_a_maker')::uuid, 'confirm');
  assert st = 'accepted' and ps = 'under_review', format('other revision during review: %s %s', st, ps);
  assert (select manufacturer_name = 'Maker 2' and not verified from public.products
          where id = current_setting('t646.prod_a')::uuid);
  raise notice 'OK 12 a trusted allergen correction puts a checked product under review at once; it is first in the queue; another accepted revision does not check the product';
  select revision_state, product_status into st, ps
    from public.vote_on_revision(current_setting('t646.rev_a_allergen1')::uuid, 'reject', 'label shows no such allergen');
  assert st = 'pending' and ps = 'under_review';
end $$;
select set_config('request.jwt.claims', '{"sub": "64600000-0000-4000-8000-000000000002", "role": "authenticated"}', true);
do $$
declare
  a3 uuid := (select id from public.allergens order by id offset 2 limit 1);
  st text;
  ps text;
begin
  select revision_state, product_status into st, ps
    from public.vote_on_revision(current_setting('t646.rev_a_allergen1')::uuid, 'reject', 'checked the package');
  assert st = 'rejected' and ps = 'checked', format('rejected correction: %s %s', st, ps);
  assert (select verified from public.products where id = current_setting('t646.prod_a')::uuid);
  assert not exists (select 1 from public.product_allergens
                     where product_id = current_setting('t646.prod_a')::uuid and allergen_id = a3);
  raise notice 'OK 12b the rejected correction returns the product to checked with its allergens unchanged';
end $$;

-- Credible allergen correction supported by two registered accounts.
select set_config('request.jwt.claims', '{"sub": "64600000-0000-4000-8000-000000000004", "role": "authenticated"}', true);
do $$
declare
  a1 uuid := (select id from public.allergens order by id limit 1);
  a2 uuid := (select id from public.allergens order by id offset 1 limit 1);
  a3 uuid := (select id from public.allergens order by id offset 2 limit 1);
begin
  perform set_config('t646.rev_a_allergen2', public.propose_product_correction(current_setting('t646.prod_a')::uuid,
    jsonb_build_object('allergens', (select jsonb_object_agg(a.id::text,
      case when a.id in (a1, a3) then 'contains' when a.id = a2 then 'may_contain' else 'absent' end)
      from public.allergens a)),
    array['allergens_wrong'], 'the label lists it')::text, true);
  assert (select status from public.products where id = current_setting('t646.prod_a')::uuid) = 'checked',
    'one registered account made it credible';
end $$;
select set_config('request.jwt.claims', '{"sub": "64600000-0000-4000-8000-000000000006", "role": "authenticated"}', true);
do $$
begin
  perform public.vote_on_revision(current_setting('t646.rev_a_allergen2')::uuid, 'confirm');
  assert (select status from public.products where id = current_setting('t646.prod_a')::uuid) = 'checked',
    'an anonymous confirmation made it credible';
end $$;
select set_config('request.jwt.claims', '{"sub": "64600000-0000-4000-8000-000000000005", "role": "authenticated"}', true);
do $$
begin
  perform public.vote_on_revision(current_setting('t646.rev_a_allergen2')::uuid, 'confirm');
  assert (select status = 'under_review' and not verified from public.products
          where id = current_setting('t646.prod_a')::uuid), 'two registered accounts did not start a review';
  raise notice 'OK 13 an allergen correction becomes credible with two registered supporters (an anonymous one does not count)';
end $$;
select set_config('request.jwt.claims', '{"sub": "64600000-0000-4000-8000-000000000001", "role": "authenticated"}', true);
select public.vote_on_revision(current_setting('t646.rev_a_allergen2')::uuid, 'confirm');
select set_config('request.jwt.claims', '{"sub": "64600000-0000-4000-8000-000000000002", "role": "authenticated"}', true);
do $$
declare
  a3 uuid := (select id from public.allergens order by id offset 2 limit 1);
  st text;
  ps text;
begin
  select revision_state, product_status into st, ps
    from public.vote_on_revision(current_setting('t646.rev_a_allergen2')::uuid, 'confirm');
  assert st = 'accepted' and ps = 'checked', format('accepted correction: %s %s', st, ps);
  assert exists (select 1 from public.product_allergens
                 where product_id = current_setting('t646.prod_a')::uuid and allergen_id = a3 and severity = 'contains');
  assert (select previous -> 'allergens' ->> a3::text = 'absent' and changes -> 'allergens' ->> a3::text = 'contains'
          from public.product_revisions where id = current_setting('t646.rev_a_allergen2')::uuid), 'previous allergens';
  raise notice 'OK 13b the accepted correction applies the allergens and keeps the previous map';
end $$;

-- Product C, never checked: a credible correction blocks its create.
select set_config('request.jwt.claims', '{"sub": "64600000-0000-4000-8000-000000000001", "role": "authenticated"}', true);
do $$
declare
  pid uuid;
begin
  select id into pid from public.add_product_with_allergens(p_name_he => 'product 646 C', p_barcode => '6460000000003',
    p_label_photo_path => 'labels/646-c.jpg');
  perform set_config('t646.prod_c', pid::text, true);
  perform set_config('t646.rev_c', (select id from public.product_revisions where product_id = pid)::text, true);
end $$;
select set_config('request.jwt.claims', '{"sub": "64600000-0000-4000-8000-000000000002", "role": "authenticated"}', true);
do $$
declare
  a1 uuid := (select id from public.allergens order by id limit 1);
begin
  perform set_config('t646.rev_c_allergen', public.propose_product_correction(current_setting('t646.prod_c')::uuid,
    jsonb_build_object('allergens', (select jsonb_object_agg(a.id::text,
      case when a.id = a1 then 'contains' else 'absent' end) from public.allergens a)))::text, true);
  assert (select status from public.products where id = current_setting('t646.prod_c')::uuid) = 'unchecked',
    'an unchecked product went under review';
end $$;
select set_config('request.jwt.claims', '{"sub": "64600000-0000-4000-8000-000000000003", "role": "authenticated"}', true);
do $$
declare
  st text;
  ps text;
begin
  select revision_state, product_status into st, ps
    from public.vote_on_revision(current_setting('t646.rev_c')::uuid, 'confirm');
  assert st = 'accepted' and ps = 'under_review', format('create during a correction: %s %s', st, ps);
  select revision_state, product_status into st, ps
    from public.vote_on_revision(current_setting('t646.rev_c_allergen')::uuid, 'reject', 'no such allergen');
  assert st = 'pending' and ps = 'under_review';
end $$;
select set_config('request.jwt.claims', '{"sub": "64600000-0000-4000-8000-000000000001", "role": "authenticated"}', true);
do $$
declare
  st text;
  ps text;
begin
  select revision_state, product_status into st, ps
    from public.vote_on_revision(current_setting('t646.rev_c_allergen')::uuid, 'reject', 'no such allergen');
  assert st = 'rejected' and ps = 'checked', format('after the correction: %s %s', st, ps);
  raise notice 'OK 14 a pending credible correction keeps an accepted create from checking the product until it is decided';
end $$;

-- As postgres: invariants and function settings.
reset role;
select set_config('request.jwt.claims', '', true);
do $$
begin
  assert (select count(*) from public.products where barcode like '646000000000%') = 3;
  assert (select count(*) from public.products where barcode like '646000000000%' and verified <> (status = 'checked')) = 0,
    'verified differs from status';
  raise notice 'OK 15 verified = (status = checked) on every product the functions touched';
  assert (select bool_and(proconfig = array['search_path=""'])
          from pg_proc where pronamespace = 'public'::regnamespace
            and proname in ('add_product_with_allergens', 'propose_product_correction', 'vote_on_revision',
                            'review_queue', 'product_allergen_map', 'is_trusted_account',
                            'revision_result_complete', 'revision_is_credible_allergen_correction',
                            'sync_product_check_status', 'decide_product_revision')), 'search_path';
  assert (select count(*) from pg_proc where pronamespace = 'public'::regnamespace and prosecdef
            and proname in ('add_product_with_allergens', 'propose_product_correction', 'vote_on_revision', 'review_queue')) = 4;
  assert (select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname = 'add_product_with_allergens') = 1,
    'one add_product_with_allergens overload';
  assert not exists (select 1 from pg_proc p, unnest(p.proargnames) n
                     where p.proname = 'review_queue' and (n like '%proposer%' or n like '%voter%'));
  assert not has_function_privilege('authenticated', 'public.decide_product_revision(uuid)', 'execute');
  assert not has_function_privilege('anon', 'public.vote_on_revision(uuid, text, text, boolean)', 'execute');
  assert has_function_privilege('authenticated', 'public.review_queue(integer)', 'execute');
  raise notice 'OK 16 search_path pinned on all 10 functions, 4 SECURITY DEFINER, one add_product overload, no user ids in the queue, helpers closed to clients';
end $$;

rollback;
```

Run: `docker exec -i supabase_db_allergy-detector-646 psql -U postgres -d postgres -q -f - < /tmp/e2e-stack-646/check_646.sql`
Expected: exit 0, no `ERROR`, and these 20 notices in order: `OK 1` (no session: every function refused with 42501), `OK 2` (add_product: unchecked product, pending create listing all 14 allergens, submitter confirmation, pending_reviews row), `OK 3`, `OK 4`, `OK 5` (three untrusted confirmations, one anonymous, decide nothing), `OK 6`, `OK 6b`, `OK 7` (two trusted confirmations accept: checked, verified, checked_at, previous), `OK 8`, `OK 9` (no label photo: waits; an edit adding it checks the product and supersedes the create), `OK 10` (two trusted rejections apply nothing), `OK 11` (input checks), `OK 12` (trusted allergen correction: under_review at once, first in the queue, another accepted revision does not check the product), `OK 12b` (rejected: back to checked, allergens unchanged), `OK 13` (two registered supporters make it credible, anonymous does not count), `OK 13b` (accepted: allergens applied, previous map kept), `OK 14` (a pending credible correction keeps an accepted create from checking a never-checked product), `OK 15` (verified = status checked), `OK 16` (search_path on all 10, 4 SECURITY DEFINER, one add_product overload, no user ids in the queue, helpers closed to clients). Copy the notice lines into the PR body.

- [ ] **Step 7: Two votes sent at the same moment (committed data, scratch stack only)**

Write these three files (Write tool), exactly:

`/tmp/e2e-stack-646/race_setup.sql`:

```sql
-- Issue #646 race check, setup (commits; scratch stack only).
\set ON_ERROR_STOP on
insert into auth.users (id, aud, role, email, is_anonymous) values
  ('64600000-0000-4000-8000-0000000000a1', 'authenticated', 'authenticated', 'race-f1-646@example.test', false),
  ('64600000-0000-4000-8000-0000000000a2', 'authenticated', 'authenticated', 'race-f2-646@example.test', false),
  ('64600000-0000-4000-8000-0000000000a3', 'authenticated', 'authenticated', 'race-n-646@example.test', false);
update public.profiles set reputation = 500, is_founder = true
  where id in ('64600000-0000-4000-8000-0000000000a1', '64600000-0000-4000-8000-0000000000a2');
begin;
set local role authenticated;
select set_config('request.jwt.claims', '{"sub": "64600000-0000-4000-8000-0000000000a3", "role": "authenticated"}', true);
select id from public.add_product_with_allergens(p_name_he => 'race 646', p_barcode => '6460000000077',
  p_label_photo_path => 'labels/646-race.jpg');
commit;
```

`/tmp/e2e-stack-646/race_a.sql`:

```sql
-- Issue #646 race check, session A: founder 1 votes and holds its
-- transaction open for 5 seconds.
\set ON_ERROR_STOP on
begin;
set local role authenticated;
select set_config('request.jwt.claims', '{"sub": "64600000-0000-4000-8000-0000000000a1", "role": "authenticated"}', true) is not null as as_founder1;
select 'A' as session, * from public.vote_on_revision(
  (select r.id from public.product_revisions r join public.products p on p.id = r.product_id
   where p.barcode = '6460000000077' and r.kind = 'create'), 'confirm');
select pg_sleep(5);
commit;
```

`/tmp/e2e-stack-646/race_b.sql`:

```sql
-- Issue #646 race check, session B: founder 2 votes while session A still
-- holds its transaction open.
\set ON_ERROR_STOP on
begin;
set local role authenticated;
select set_config('request.jwt.claims', '{"sub": "64600000-0000-4000-8000-0000000000a2", "role": "authenticated"}', true) is not null as as_founder2;
select 'B' as session, clock_timestamp() as started;
select 'B' as session, * from public.vote_on_revision(
  (select r.id from public.product_revisions r join public.products p on p.id = r.product_id
   where p.barcode = '6460000000077' and r.kind = 'create'), 'confirm');
select 'B' as session, clock_timestamp() as finished;
commit;
```

Run: `docker exec -i supabase_db_allergy-detector-646 psql -U postgres -d postgres -At -f - < /tmp/e2e-stack-646/race_setup.sql`
Expected: ends with a product uuid and `COMMIT`. The product has barcode and label photo; its create revision has one untrusted confirmation (the normal submitter).

Run **in the background** (`run_in_background: true`): `docker exec -i supabase_db_allergy-detector-646 psql -U postgres -d postgres -At -f - < /tmp/e2e-stack-646/race_a.sql`
Then immediately, in the foreground: `docker exec -i supabase_db_allergy-detector-646 psql -U postgres -d postgres -At -f - < /tmp/e2e-stack-646/race_b.sql`
Expected (B): `B|<started>`, then `B|accepted|checked`, then `B|<finished>` about 5 s after `<started>` (B waited for A's product lock), `COMMIT`.
When A's background task completes, read its output. Expected (A): `A|pending|unchecked`, `COMMIT`.
Run: `docker exec supabase_db_allergy-detector-646 psql -U postgres -d postgres -At -c "select r.state, p.status, p.verified, (select count(*) from public.revision_votes v where v.revision_id = r.id) from public.product_revisions r join public.products p on p.id = r.product_id where p.barcode = '6460000000077'"`
Expected: `accepted|checked|t|3` (one decision, no lost vote).

- [ ] **Step 8: Over PostgREST, as the app calls it**

Run: `jq -r .SUPABASE_KEY /tmp/e2e-stack-646/e2e.env.json` and note the local anon key (never paste keys or tokens into the PR).
Run: `curl -s -X POST "http://127.0.0.1:59321/auth/v1/signup" -H "apikey: <anon key>" -H "Content-Type: application/json" -d "{}" -o /tmp/e2e-stack-646/session.json -w "%{http_code}"`
Expected: `200` (an anonymous session, like every install).
Run: `jq -r .access_token /tmp/e2e-stack-646/session.json` and note the token.
Run: `docker exec supabase_db_allergy-detector-646 psql -U postgres -d postgres -At -c "select id from public.allergens order by id limit 2"` and note the two ids.
Run (the exact parameter set `ProductService.addProduct` sends): `curl -s -X POST "http://127.0.0.1:59321/rest/v1/rpc/add_product_with_allergens" -H "apikey: <anon key>" -H "Authorization: Bearer <token>" -H "Content-Type: application/json" -d "{\"p_name_he\":\"rest 646\",\"p_barcode\":\"6460000000088\",\"p_brand_id\":null,\"p_ingredients\":null,\"p_is_kosher\":false,\"p_image_url\":null,\"contain_ids\":[\"<id 1>\"],\"may_contain_ids\":[\"<id 2>\"]}" -w "\n%{http_code}"`
Expected: a one-row JSON array with `"name_he":"rest 646"` and the 11 usual keys, then `200`.
Run: `curl -s -X POST "http://127.0.0.1:59321/rest/v1/rpc/review_queue" -H "apikey: <anon key>" -H "Content-Type: application/json" -d "{}" -w "\n%{http_code}"`
Expected: `"code":"42501"` and `401` (no session: no EXECUTE for anon).
Run: `curl -s -X POST "http://127.0.0.1:59321/rest/v1/rpc/review_queue" -H "apikey: <anon key>" -H "Authorization: Bearer <token>" -H "Content-Type: application/json" -d "{}" -w "\n%{http_code}"`
Expected: `[]` and `200` (the race revision is decided, "rest 646" has no label photo, and the session voted on its own create).
Run: `curl -s -X POST "http://127.0.0.1:59321/rest/v1/rpc/decide_product_revision" -H "apikey: <anon key>" -H "Authorization: Bearer <token>" -H "Content-Type: application/json" -d "{\"p_revision_id\":\"00000000-0000-4000-8000-000000000000\"}" -w "\n%{http_code}"`
Expected: an error with `"code":"42501"` (permission denied for function) and a 4xx status.

- [ ] **Step 9: Stop and remove the scratch stack**

Run: `supabase --workdir /tmp/e2e-stack-646 stop --no-backup`
Expected: `Stopped supabase local development setup.` for `allergy-detector-646` only.
Run: `docker ps --format "{{.Names}}"`
Expected: no `allergy-detector-646` container; any `..._allergy-detector` (shared) containers that were running before are still listed.
Run: `rm -rf /tmp/e2e-stack-646`

If any expectation in Steps 2–8 fails: stop the scratch stack (Step 9), use superpowers:systematic-debugging, fix the migration and the schema.sql mirror (Task 1 tests must stay green), commit the fix with the same footer, and re-run this task from Step 1.

---

### Task 3: Full Flutter verification

No code change expected; one command per call.

- [ ] **Step 1:** Run: `env -C <repo>/app flutter pub get` — Expected: `Got dependencies!`
- [ ] **Step 2:** Run: `env -C <repo>/app flutter analyze lib test` — Expected: `No issues found!`
- [ ] **Step 3:** Run: `env -C <repo>/app flutter analyze` — Expected: `No issues found!` (CI analyses the whole package, `tool/` included, and fails on warnings).
- [ ] **Step 4:** Run: `env -C <repo>/app flutter test` — Expected: `All tests passed!` (record the `+N` and skip counts for the PR body).

If anything fails, fix it (superpowers:systematic-debugging) and commit the fix with the same footer before moving on.

---

### Task 4: Index, drift check, PR and claim release (A6–A9)

- [ ] **Step 1 (A6): spec index.** No screen is affected (database functions only; no client change), so `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` is **not** edited, no design decision is added and no golden is regenerated. Say so in the PR body.

- [ ] **Step 2: Path hygiene.** Run: `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs supabase app/test/tool` — Expected: no output.

- [ ] **Step 3 (A7): drift check.**
Run: `git -C <repo> fetch origin`
Run: `git -C <repo> log origin/master..HEAD --oneline`
Expected: only this branch's commits (the plan commit, Task 1, plus any fix commits). Any foreign commit → return `STOPPED foreign commits on branch` (do not push).

- [ ] **Step 4 (A8): push.** Run: `git -C <repo> push -u origin agent/issue-646-verification-functions`

- [ ] **Step 5 (A8): open the PR.** Write the body to a scratch file outside the repo (Write tool), then:
Run: `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-646-verification-functions --title "feat(db): verification functions: submit, correct, vote, apply and review queue (#646)" --body-file <scratch body file>`

Body contents (fill in the results from Tasks 2–3):
- `Closes #646`
- **Summary:** new idempotent migration `20261225140000_add_verification_functions.sql`, mirrored in `schema.sql`. Client functions (SECURITY DEFINER, `search_path = ''`, schema-qualified): `add_product_with_allergens` (four new optional params: label photo, country, manufacturer, importer; files a pending `create` revision listing every catalog allergen as contains / may_contain / absent; still writes `pending_reviews` until #626; old 9-arg overload dropped, the app's call is unchanged), `propose_product_correction`, `vote_on_revision` (confirm / reject with reason, `via_scan`), `review_queue` (pending revisions with barcode + label photo the caller has not voted on, current values, vote counts, no user ids, credible allergen corrections first). Six internal helpers without client EXECUTE. Every proposal and vote locks the product row; `verified` is written with `status`.
- **Choices for review:** the ten interpretations from this plan's "Interpretations" section, one line each.
- **Notes for follow-ups:** #648 must store `label_photo_path` without a user id (products are public) — the functions do not validate the path; #653 blocks anonymous accounts and adds daily limits (anonymous votes are stored today and only fail to count as registered support); #649 / #651 / #652 call `review_queue`, `vote_on_revision`, `propose_product_correction` with the `changes` format above; #662 changes reputation (trust is read at each decision).
- **Tests:** `app/test/tool/verification_functions_schema_test.dart` (18 tests: the ten functions identical in schema.sql and the migration, search_path and SECURITY DEFINER per function, schema-qualified relations, grants and revokes, the 9-arg drop, the rules visible in the text).
- **Verification:** `flutter pub get` OK; `flutter analyze lib test` and `flutter analyze`: No issues found!; `flutter test`: All tests passed (+N, M skipped). Scratch stack (`allergy-detector-646`, ports 59xxx): all migrations from scratch OK; re-apply OK (one "does not exist, skipping" NOTICE); parity "Schema parity OK: all 79 objects"; check script `OK 1`–`OK 16` (paste the notice lines); race: A `pending|unchecked`, B waited ~5 s then `accepted|checked`, final `accepted|checked|t|3`; REST: the app's add-product call 200, `review_queue` 401/42501 without a session and 200 with one, `decide_product_revision` 42501. (Or "DB-level verification not run: <reason>".)
- No screen changes: `index.md` unchanged, no goldens, no DD.
- **After merge (maintainer):** apply to the hosted DB with `supabase db push`. No release build was made.
- Ends with: `🤖 Generated with [Claude Code](https://claude.com/claude-code)`

- [ ] **Step 6: E2E in CI.** Run: `gh pr edit <PR number> --repo Maortz/allergy-detector --add-label run-e2e` (suite C's ADD-01 calls the changed RPC against the migrated stack). Do not wait for it.

- [ ] **Step 7 (A9): link and release.**
Run: `gh issue comment 646 --repo Maortz/allergy-detector --body "PR <PR url> adds the verification functions (submit, correct, vote and decide, review queue) in migration 20261225140000, mirrored in schema.sql, with every rule exercised on a scratch stack (results in the PR). The maintainer applies it to the hosted DB with supabase db push after merge."`
Run: `gh issue edit 646 --repo Maortz/allergy-detector --remove-label agent-in-progress`
Return `PR_OPENED <PR url>`.

---

## Risks and shared hotspots

- **Open PRs (checked 2026-12-25):** #672 (email sign-in) changes `supabase/config.toml` and app/auth files; #669 (scan → add product) changes `add_product_screen.dart` and `index.md`; #396 changes pipeline/CI/docker files. None touches `supabase/schema.sql`, `supabase/migrations/` or `app/test/tool/`, so no textual conflict is expected. #669's wizard still calls `add_product_with_allergens` with the same 8 params, which keep working (Task 2 Step 8). If #672 merges first, the scratch copy simply carries its auth config.
- **Migration order:** `20261225140000` sorts after every migration on master; if another PR adds a later-timestamped migration that redefines `add_product_with_allergens`, `add_product_pending_review_rpc_test.dart` will compare schema.sql against that one instead.
- **Legacy verified products:** a product verified only by the old client approval (status still `unchecked`) loses `verified` the first time one of these functions touches it (Interpretation 8). The hosted DB has 3 demo products and no users, so nothing real is affected.
- **Barcode collisions after proposal:** two pending edits may propose the same new barcode; the second acceptance fails with 23505 and the vote is rolled back (Interpretation 10). Admin tools (#656) resolve such cases.
- **Allergen catalog growth:** a correction must list every catalog allergen at proposal time; a pending correction whose map predates a new allergen still applies (the new allergen stays absent). Design §4.4 fixes the catalog before founders start.
- **`index.md`, `_design-decisions.md`, goldens, `ux_guidelines_test.dart`, `ux_known_issues.dart`:** not touched.
- **Hosted DB drift:** until the maintainer runs `supabase db push`, the hosted RPC keeps its 9-arg form; the app's call works against both.
