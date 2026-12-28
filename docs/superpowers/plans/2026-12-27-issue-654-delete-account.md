# Delete My Account From Inside the App (#654) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

> **Pipeline execution agent:** execute inline, task by task, in order; do not spawn sub-agents. `<repo>` stands for the repository root (your checkout). Substitute your real path when you run a command, but never write it into anything committed or published (plan, migration, PR body, issue comment). Run ONE shell command per tool call: no `&&`, `;` or `|` chaining of separate commands (a SQL string passed to `psql -c` may contain `;`). Flutter/Dart commands run with `env -C <repo>/app ...` (never `cd app`). The branch `agent/issue-654-delete-account` already exists and holds this plan as its first commit (A3 done); execution starts at Task 1.

**Goal:** A signed-in user deletes their own account from Settings ("מחיקת חשבון"). The server deletes the account and every personal row, keeps products and corrections without a link to the person, and never lets a deletion or a `founder revoke` turn a product under review green.

**Architecture:** One idempotent migration (`20261227210000_add_account_deletion.sql`), mirrored in `supabase/schema.sql`. A new column `product_revisions.credible_at` records when a pending allergen correction was first credible; `sync_product_check_status` stores it and `revision_is_credible_allergen_correction` counts a stored one, so losing the proposer or a supporter (deletion, trust loss) no longer ends credibility. Two `before` triggers (on `auth.users` delete, on a `profiles` trust loss) store it first even when no sync ran. `delete_my_account()` is the only new client RPC. In the app, `AccountAuth.deleteAccount()` (implemented by `AuthService`) and the pure rule `performAccountDeletion` hold the logic; Settings only shows the button, the D-4 dialog and the toasts.

**Tech Stack:** Postgres / Supabase (SECURITY DEFINER functions, triggers on `auth.users`, column defaults), Flutter/Dart (`supabase_flutter` rpc, `flutter_test` widget tests), text-level schema tests under `app/test/tool/`, a Supabase CLI scratch stack for DB-level checks.

**Spec:** issue #654 (body and the two maintainer comments) and `docs/superpowers/specs/2026-12-24-community-verification-design.md` (B10, rules 4.3). Settings spec: `docs/superpowers/specs/2026-05-19-stitch-screens/settings-profile.md`; dialogs: `_dialogs.md`. No Stitch art exists for account deletion.

**Pre-validated:** the planning agent applied the migration below on an isolated scratch stack (all migrations from scratch, re-apply), ran schema parity on the schema.sql edits below ("Schema parity OK: all 99 objects"), ran both check scripts of Task 4 (SQL `OK 1`–`OK 16`, HTTP `OK 1`–`OK 7`), and ran every Dart test of this plan plus the full suite (`flutter test --exclude-tags golden`: all passed; `settings_golden_test.dart` and `dialogs_golden_test.dart`: unchanged). Copy the code below verbatim.

## Global Constraints

- All UI text is hard-coded Hebrew; RTL only (no LTR test variants). Use `AppTypography` / `AppSpacing` / `context.colors` / `colorScheme` tokens only.
- Business logic stays out of widgets: the deletion rule lives in `app/lib/services/account_auth.dart`, the server call in `AuthService`.
- Every SECURITY DEFINER function pins `set search_path = ''` and schema-qualifies every object (`public.`, `auth.`).
- The migration is idempotent and `supabase/schema.sql` holds byte-identical function definitions (pinned by `account_deletion_schema_test.dart`).
- Migration timestamp `20261227210000`: later than master (`20261227000000`) and the open PRs (#726 `20261227100000`, #727 `20261227200000`, #697 `20261225170000`).
- `scripts/e2e/check-schema-parity.sh` must print `Schema parity OK`.
- Never reset or stop the shared stack (`allergy-detector`, 54xxx); never `supabase stop --all`; stop only the scratch stack you started.
- Commit footer: `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.

## Decisions (copy into the PR body)

1. **Credibility is stored, not recomputed** (maintainer's suggested fix): `product_revisions.credible_at`, set by `sync_product_check_status` the first time a pending allergen correction is credible; a stored correction stays credible until accepted, rejected or superseded. The migration backfills today's credible corrections (it does not re-sync products, so legacy `verified` values are untouched). Not readable by clients (not in the column grant).
2. **Belt and braces for corrections that became credible without a sync** (e.g. a founder grant after the proposal): `on_auth_user_deleted` (before delete on `auth.users`, every deletion path incl. the dashboard and the anonymous purge) and `profiles_trust_lost_keeps_corrections` (before an update that ends trust) store `credible_at` and sync the affected products under the product row lock first. A trust *gain* still waits for the next sync of the product (unchanged, out of scope).
3. **`delete_my_account()` takes no argument**, so it can only delete the caller. Any session (also an anonymous guest) may delete itself; the app offers it to registered accounts only. Deleting an already-deleted account is not an error (a retry after a lost answer succeeds). One transaction: a failure deletes nothing.
4. **What is deleted:** the auth user (cascade: identities, sessions, refresh tokens, one-time tokens, MFA), `profiles` (incl. its `email`), `favorites`, `reviews`; plus the rows that hold the id or email without a foreign key: the account's `auth.audit_log_entries` (by `actor_id`), `auth.flow_state`, `auth.refresh_tokens`, and the id in `pending_reviews.contributor_id` / `reviewer_id` (set null). **What stays:** products, `product_revisions` and `revision_votes` (user id set null), `feedback_reports` (no user column), and Storage objects (report images in `report-images/<old user id>/...`; SQL cannot delete them, #610), documented in `docs/admin/moderation-guide.md`.
5. **Device data:** the local allergen profile (and the rest of the device-only data: favorites list, scan history) stays unless the user ticks "למחוק גם את פרופיל האלרגיות מהמכשיר" in the dialog; ticking it clears the profile exactly like a guest logout (back to onboarding). The box starts unticked.
6. **Placement:** "מחיקת חשבון" is a full-width destructive `TextButton` under "התנתק מהחשבון", for registered accounts only. It sits below the phone fold, so no golden changes (verified: `settings__*` and `dialog_*` goldens pass unchanged).
7. **After success** the app is a guest: `AuthService.deleteAccount` calls the existing `signOut()` (drops the dead session — gotrue ignores the 403/404 — and starts a new anonymous session). Settings stays open with the toast "החשבון נמחק. פרופיל האלרגיות נשמר במכשיר.", or pops to onboarding when the profile was cleared. **On failure** nothing changes and the toast "מחיקת החשבון נכשלה. החשבון לא נמחק, אפשר לנסות שוב." appears.
8. The hosted DB is not migrated by this PR (pushing the migration is left to the maintainer).

## Review Focus

1. A correction whose proposer/supporter is deleted or loses trust while a product is `under_review` → the product stays `under_review` and the correction stays in `open-work` (Task 4 checks `OK 3`, `OK 4`, `OK 6`, `OK 7`).
2. The server fails (500, offline, timeout) → account, session and local profile are unchanged and the user is told (Task 2 `a refused deletion…`, `a deletion offline…`; Task 3 `a failure keeps…`).
3. Double tap / tap while deleting → the button is disabled and shows "מוחקים את החשבון…" (Task 3 `the button is busy…`).
4. Registering again with the same email → a new id with an empty profile (Task 4 SQL `OK 12`, HTTP `OK 7`).
5. A guest or a call without a user id → no button for a guest; the RPC refuses anon (401) and a session without `sub` (42501) (Task 3 `guest: no delete button`; Task 4 `OK 13`, `OK 14`, HTTP `OK 3`).

## File Structure

| File | Change | Responsibility |
|---|---|---|
| `supabase/migrations/20261227210000_add_account_deletion.sql` | Create | Column, the two redefined helpers, helper, two triggers, `delete_my_account` |
| `supabase/schema.sql` | Modify | Same definitions (column after the `product_revisions` indexes, helpers replaced in place, new section at the end) |
| `app/test/tool/account_deletion_schema_test.dart` | Create | Pins the migration/schema text, grants and rules |
| `app/test/tool/security_definer_grants_test.dart` | Modify | Allow-list `delete_my_account` for `authenticated` |
| `app/lib/services/account_auth.dart` | Modify | `AccountAuth.deleteAccount()`, `performAccountDeletion` |
| `app/lib/services/auth_service.dart` | Modify | `deleteAccount()` → rpc + `signOut()` |
| `app/test/helpers/fake_account_auth.dart` | Modify | Fake `deleteAccount` with `deleteError`, `deleteGate`, `deleteCalls` |
| `app/test/unit/services/account_auth_test.dart` | Modify | `performAccountDeletion` tests |
| `app/test/unit/services/auth_service_email_code_test.dart` | Modify | Stub rpc route + `deleteAccount` tests |
| `app/lib/core/app_keys.dart` | Modify | Three ids |
| `app/lib/utils/app_dialogs.dart` | Modify | D-4 `showDeleteAccountDialog` |
| `app/lib/screens/settings_screen.dart` | Modify | Button, flow, toasts |
| `app/test/widgets/screens/settings_delete_account_test.dart` | Create | Widget tests |
| `docs/admin/moderation-guide.md` | Modify | "Deleted accounts" section (photos note for #634) |
| `docs/superpowers/specs/2026-05-19-stitch-screens/settings-profile.md`, `_dialogs.md`, `index.md` | Modify | §4.6, D-4, Settings row |

---

### Task 1: Database — credible corrections stay credible, `delete_my_account`

**Files:**
- Create: `supabase/migrations/20261227210000_add_account_deletion.sql`
- Modify: `supabase/schema.sql` (three places, Step 4)
- Create: `app/test/tool/account_deletion_schema_test.dart`
- Modify: `app/test/tool/security_definer_grants_test.dart:35-44`

**Interfaces:**
- Produces: RPC `public.delete_my_account()` returning `void`, EXECUTE for `authenticated` only; errors `42501` without a user id. Used by Task 2 as `_client.rpc<void>('delete_my_account')`.

- [ ] **Step 1: Write the failing schema test** — create `app/test/tool/account_deletion_schema_test.dart` with exactly:

```dart
// Issue #654: delete my account from inside the app, and a deletion or a
// founder revoke never turns a product under review green.
//
// schema.sql and the #654 migration define delete_my_account (the only
// client function), two trigger functions, an internal helper and the two
// #646 helpers it redefines, so that a pending allergen correction stays
// credible once it is (product_revisions.credible_at). The parity script
// compares only object names, so the function bodies, the grants, the
// triggers and the rules that are visible in the text are pinned here.
// Behaviour is checked on a scratch stack (PR body).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/schema_parity.dart';

// `flutter test` runs from app/, so the repo's supabase/ is one level up.
const _schemaPath = '../supabase/schema.sql';
const _migrationPath =
    '../supabase/migrations/20261227210000_add_account_deletion.sql';
const _migrationsDir = '../supabase/migrations';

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

/// The definition of [name] in the newest migration that defines it.
String _latestDefinition(String name) {
  final files = Directory(_migrationsDir)
      .listSync()
      .whereType<File>()
      .where((f) => f.path.endsWith('.sql'))
      .toList()
    ..sort((a, b) => a.path.compareTo(b.path));
  final defines = RegExp('create or replace function public\\.$name\\(');
  final latest = files.lastWhere(
    (f) => defines.hasMatch(f.readAsStringSync()),
  );
  return _function(latest.readAsStringSync(), name);
}

/// SECURITY DEFINER functions of #654 -> their argument types.
const _definers = {
  'delete_my_account': '',
  'handle_deleted_user': '',
  'handle_trust_lost': '',
};

/// Internal helpers (SECURITY INVOKER, no client EXECUTE) -> argument types.
const _helpers = {
  'keep_credible_corrections_of': 'uuid',
  'revision_is_credible_allergen_correction': 'uuid',
  'sync_product_check_status': 'uuid, boolean',
};

const _tables = [
  'products',
  'product_revisions',
  'revision_votes',
  'pending_reviews',
  'profiles',
  'users',
  'audit_log_entries',
  'flow_state',
  'refresh_tokens',
];

const _deleteTrigger = 'create trigger on_auth_user_deleted '
    'before delete on auth.users '
    'for each row execute function public.handle_deleted_user();';

const _trustTrigger = 'create trigger profiles_trust_lost_keeps_corrections '
    'before update of reputation, is_admin on public.profiles '
    'for each row '
    'when ((old.reputation >= 100 or old.is_admin) '
    'and not (new.reputation >= 100 or new.is_admin)) '
    'execute function public.handle_trust_lost();';

const _credibleColumn = 'alter table public.product_revisions '
    'add column if not exists credible_at timestamptz;';

void main() {
  late final String schema;
  late final String migration;
  final allFunctions = {..._definers.keys, ..._helpers.keys};

  setUpAll(() {
    schema = _read(_schemaPath);
    migration = _read(_migrationPath);
  });

  group('#654 objects in schema.sql and the migration', () {
    test('the migration declares exactly the six functions and two triggers',
        () {
      expect(parseDeclarations(migration), {
        for (final name in allFunctions) 'function|$name',
        'trigger|on_auth_user_deleted',
        'trigger|profiles_trust_lost_keeps_corrections',
      });
    });

    test('schema.sql defines each function as the newest migration that '
        'defines it', () {
      for (final name in allFunctions) {
        expect(_function(schema, name), _latestDefinition(name), reason: name);
      }
    });

    test('the #654 migration is the newest definition of each function', () {
      for (final name in allFunctions) {
        expect(
          _latestDefinition(name),
          _function(migration, name),
          reason: name,
        );
      }
    });

    test('every function pins an empty search_path', () {
      for (final name in allFunctions) {
        expect(
          _code(_function(migration, name)),
          contains("set search_path = ''"),
          reason: name,
        );
      }
    });

    test('the client function and the trigger functions are SECURITY '
        'DEFINER, the helpers are not', () {
      for (final name in _definers.keys) {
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
      for (final name in allFunctions) {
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

    test('credible_at is added before the helpers that read it', () {
      for (final sql in [schema, migration]) {
        final code = _code(sql);
        final column = code.indexOf(_credibleColumn);
        expect(column, isNonNegative);
        expect(
          column,
          lessThan(
            code.indexOf(
              'create or replace function '
              'public.revision_is_credible_allergen_correction(',
            ),
          ),
        );
      }
    });
  });

  group('grants (#654)', () {
    test('only signed-in sessions can call delete_my_account', () {
      for (final sql in [schema, migration]) {
        final code = _code(sql);
        final revoke = code.indexOf(
          'revoke execute on function public.delete_my_account() '
          'from public, anon;',
        );
        final grant = code.indexOf(
          'grant execute on function public.delete_my_account() '
          'to authenticated;',
        );
        expect(revoke, isNonNegative);
        expect(grant, greaterThan(revoke));
        expect(
          RegExp(
            r'grant execute on function public\.delete_my_account\(\) '
            r'to [^;]*anon',
          ).hasMatch(code),
          isFalse,
        );
      }
    });

    test('clients cannot call the helpers or the trigger functions', () {
      final internal = {
        ..._helpers,
        'handle_deleted_user': '',
        'handle_trust_lost': '',
      };
      for (final sql in [schema, migration]) {
        final code = _code(sql);
        internal.forEach((name, args) {
          expect(
            code,
            contains(
              'revoke execute on function public.$name($args) '
              'from public, anon, authenticated;',
            ),
            reason: name,
          );
          expect(
            RegExp('grant execute on function public\\.$name\\(')
                .hasMatch(code),
            isFalse,
            reason: name,
          );
        });
      }
    });
  });

  group('rules visible in the text (#654)', () {
    test('delete_my_account takes no argument and deletes only the caller',
        () {
      for (final sql in [schema, migration]) {
        final fn = _code(_function(sql, 'delete_my_account'));
        expect(fn, startsWith('create or replace function public.delete_my_account() '));
        final refuse = fn.indexOf(
          'if caller_id is null then raise exception '
          "'delete_my_account requires a signed-in session' "
          "using errcode = '42501'; end if;",
        );
        final delete = fn.indexOf(
          'delete from auth.users u where u.id = caller_id;',
        );
        expect(fn, contains('caller_id uuid := auth.uid();'));
        expect(refuse, isNonNegative);
        expect(delete, greaterThan(refuse));
        // Every delete is keyed on the caller.
        expect(
          RegExp(r'delete from [^;]*;').allMatches(fn).map((m) => m[0]),
          everyElement(contains('caller_id')),
        );
      }
    });

    test('delete_my_account also removes the auth rows without a foreign '
        'key', () {
      final fn = _code(_function(migration, 'delete_my_account'));
      expect(
        fn,
        contains(
          'delete from auth.audit_log_entries a '
          "where a.payload ->> 'actor_id' = caller_id::text;",
        ),
      );
      expect(
        fn,
        contains('delete from auth.flow_state f where f.user_id = caller_id;'),
      );
      expect(
        fn,
        contains(
          'delete from auth.refresh_tokens t '
          'where t.user_id = caller_id::text;',
        ),
      );
    });

    test('a stored credible correction stays credible', () {
      final fn = _code(
        _function(schema, 'revision_is_credible_allergen_correction'),
      );
      expect(
        fn,
        contains(
          "and r.kind = 'edit' and r.changes ? 'allergens' and ( "
          'r.credible_at is not null '
          'or public.is_trusted_account(r.proposer_id) or (',
        ),
      );
      expect(fn, contains('and not u.is_anonymous ) >= 2'));
    });

    test('sync stores credible_at before it decides the status', () {
      final fn = _code(_function(schema, 'sync_product_check_status'));
      final store = fn.indexOf(
        'update public.product_revisions r set credible_at = now() '
        'where r.product_id = p_product_id and r.state = \'pending\' '
        'and r.credible_at is null '
        'and public.revision_is_credible_allergen_correction(r.id);',
      );
      expect(store, isNonNegative);
      expect(store, lessThan(fn.indexOf('v_blocked := exists (')));
      expect(fn, contains("verified = (v_status = 'checked')"));
    });

    test('the helper locks each product and syncs it', () {
      final fn = _code(_function(schema, 'keep_credible_corrections_of'));
      expect(
        fn,
        contains(
          'perform 1 from public.products p '
          'where p.id = v_product_id for update; '
          'perform public.sync_product_check_status(v_product_id, false);',
        ),
      );
      expect(fn, contains('r.proposer_id = p_user_id'));
      expect(fn, contains('and v.voter_id = p_user_id'));
      expect(fn, contains('order by r.product_id'));
    });

    test('a deleted user keeps its corrections credible first, then leaves '
        'pending_reviews', () {
      final fn = _code(_function(schema, 'handle_deleted_user'));
      final keep = fn.indexOf('perform public.keep_credible_corrections_of(old.id);');
      expect(keep, isNonNegative);
      expect(
        fn.indexOf(
          'update public.pending_reviews set contributor_id = null '
          'where contributor_id = old.id;',
        ),
        greaterThan(keep),
      );
      expect(
        fn,
        contains(
          'update public.pending_reviews set reviewer_id = null '
          'where reviewer_id = old.id;',
        ),
      );
      expect(fn, contains('return old;'));
    });

    test('losing trust keeps the corrections credible first', () {
      final fn = _code(_function(schema, 'handle_trust_lost'));
      expect(
        fn,
        contains(
          'perform public.keep_credible_corrections_of(old.id); return new;',
        ),
      );
    });

    test('the triggers fire before the delete and before the trust change',
        () {
      for (final sql in [schema, migration]) {
        expect(_code(sql), contains(_deleteTrigger));
        expect(_code(sql), contains(_trustTrigger));
      }
      final code = _code(migration);
      expect(
        code.indexOf('drop trigger if exists on_auth_user_deleted on auth.users;'),
        allOf(isNonNegative, lessThan(code.indexOf(_deleteTrigger))),
      );
      expect(
        code.indexOf(
          'drop trigger if exists profiles_trust_lost_keeps_corrections '
          'on public.profiles;',
        ),
        allOf(isNonNegative, lessThan(code.indexOf(_trustTrigger))),
      );
    });

    test('the trust trigger fires after the profile guards', () {
      // Before triggers fire in name order; the guards reset client writes
      // to reputation and is_admin first.
      expect(
        'profiles_trust_lost_keeps_corrections'.compareTo('profiles_guard_trust'),
        isPositive,
      );
      expect(
        'profiles_trust_lost_keeps_corrections'
            .compareTo('profiles_guard_is_admin'),
        isPositive,
      );
    });

    test('the migration stores today\'s credible corrections', () {
      expect(
        _code(migration),
        contains(
          'update public.product_revisions r set credible_at = now() '
          "where r.state = 'pending' and r.credible_at is null "
          'and public.revision_is_credible_allergen_correction(r.id);',
        ),
      );
    });
  });
}
```

- [ ] **Step 2: Run it to see it fail**

Run: `env -C <repo>/app flutter test test/tool/account_deletion_schema_test.dart`
Expected: FAIL (`PathNotFoundException` for the migration file).

- [ ] **Step 3: Create the migration** `supabase/migrations/20261227210000_add_account_deletion.sql` with exactly:

```sql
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
```

- [ ] **Step 4: Mirror it in `supabase/schema.sql`** (three edits; function texts must be byte-identical to the migration):

(a) Right after the block

```sql
create index if not exists idx_product_revisions_proposer
  on public.product_revisions (proposer_id);
```

(about line 1110) insert a blank line and:

```sql
-- When a pending allergen correction was first seen to be credible (issue
-- #654). sync_product_check_status stores it, and the correction then stays
-- credible until it is decided, also when the account that filed or
-- supported it is deleted or loses trusted status. Not readable by clients
-- (not in the column grant below).
-- Migration: supabase/migrations/20261227210000_add_account_deletion.sql (issue #654).
alter table public.product_revisions add column if not exists credible_at timestamptz;
```

(b) Replace, in place, the comment above and the whole `create or replace function public.revision_is_credible_allergen_correction( ... $$;` (about lines 1231-1259) and the comment above and the whole `create or replace function public.sync_product_check_status( ... $$;` (about lines 1261-1298) with the migration's section-2 text for these two functions (their comments plus definitions, verbatim). Leave the existing `revoke` lines of the #646 section as they are.

(c) At the very end of the file (after `grant execute on function public.admin_open_work(integer) to service_role;`) append a blank line and:

```sql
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
```

followed by, copied verbatim from the migration: the comment + `keep_credible_corrections_of` definition and `revoke execute on function public.keep_credible_corrections_of(uuid) from public, anon, authenticated;`; the comment + `handle_deleted_user` definition, its revoke, and the `create trigger on_auth_user_deleted ...;` statement (**without** the `drop trigger if exists` line, as schema.sql does for its other triggers); the comment + `handle_trust_lost` definition, its revoke and `create trigger profiles_trust_lost_keeps_corrections ...;` (no drop line); the comment + `delete_my_account` definition, its revoke and grant. Do not copy the backfill `update`, the section dividers or `notify pgrst`.

- [ ] **Step 5: Allow-list the RPC** — in `app/test/tool/security_definer_grants_test.dart`, inside `_allowList`, between `'add_product_with_allergens': 'anon, authenticated',` and `'feedback_report_image_paths': 'authenticated',` add:

```dart
  // #654: the Settings "מחיקת חשבון" button; deletes only the caller.
  'delete_my_account': 'authenticated',
```

- [ ] **Step 6: Run the tool tests**

Run: `env -C <repo>/app flutter test test/tool/ --reporter failures-only`
Expected: `All tests passed!` (incl. `verification_functions_schema_test.dart`, which compares schema.sql with the newest migration defining each #646 helper, and `moderation_schema_test.dart`, untouched).

- [ ] **Step 7: Commit**

```bash
git -C <repo> add supabase/migrations/20261227210000_add_account_deletion.sql supabase/schema.sql app/test/tool/account_deletion_schema_test.dart app/test/tool/security_definer_grants_test.dart
git -C <repo> commit -m "feat(db): delete_my_account; credible corrections stay credible (#654)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 2: Account service — `deleteAccount` and the deletion rule

**Files:**
- Modify: `app/lib/services/account_auth.dart`
- Modify: `app/lib/services/auth_service.dart` (after `signOut()`, about line 199)
- Modify: `app/test/helpers/fake_account_auth.dart`
- Test: `app/test/unit/services/account_auth_test.dart`, `app/test/unit/services/auth_service_email_code_test.dart`

**Interfaces:**
- Consumes: RPC `delete_my_account` (Task 1).
- Produces:
  - `AccountAuth.deleteAccount() → Future<void>`: deletes on the server, then ends as a guest; throws when the server refused or could not be reached (account intact); never touches the local profile.
  - `Future<bool> performAccountDeletion({required AccountAuth account, required bool clearLocalProfile, required VoidCallback onClearLocalProfile})` in `account_auth.dart`: returns `false` on any `Exception` from `deleteAccount` (logged with `debugPrint`, nothing cleared); on success calls `onClearLocalProfile` only when `clearLocalProfile`, returns `true`.
  - `FakeAccountAuth`: `Object? deleteError`, `Completer<void>? deleteGate`, `int deleteCalls`; `deleteAccount()` increments `deleteCalls`, awaits `deleteGate`, throws `deleteError`, else sets the account to guest and emits a change.

- [ ] **Step 1: Write the failing unit tests.**

In `app/test/unit/services/account_auth_test.dart`, add before `group('logoutKeepsProfile (#674)', ...)`:

```dart
  group('performAccountDeletion (#654)', () {
    test('deletes the account and keeps the local profile', () async {
      final account = FakeAccountAuth(registeredEmail: 'dana@example.com');
      var cleared = 0;

      final deleted = await performAccountDeletion(
        account: account,
        clearLocalProfile: false,
        onClearLocalProfile: () => cleared++,
      );

      expect(deleted, isTrue);
      expect(account.deleteCalls, 1);
      expect(account.isRegistered, isFalse);
      expect(cleared, 0);
    });

    test('clears the local profile only when asked', () async {
      final account = FakeAccountAuth(registeredEmail: 'dana@example.com');
      var cleared = 0;

      final deleted = await performAccountDeletion(
        account: account,
        clearLocalProfile: true,
        onClearLocalProfile: () => cleared++,
      );

      expect(deleted, isTrue);
      expect(cleared, 1);
    });

    test('a failure keeps the account and the local profile', () async {
      final account = FakeAccountAuth(registeredEmail: 'dana@example.com')
        ..deleteError = const PostgrestException(message: 'down', code: '500');
      var cleared = 0;

      final deleted = await performAccountDeletion(
        account: account,
        clearLocalProfile: true,
        onClearLocalProfile: () => cleared++,
      );

      expect(deleted, isFalse);
      expect(account.isRegistered, isTrue);
      expect(cleared, 0);
    });

    test('a timeout is a failure too', () async {
      final account = FakeAccountAuth(registeredEmail: 'dana@example.com')
        ..deleteError = TimeoutException('no answer');

      expect(
        await performAccountDeletion(
          account: account,
          clearLocalProfile: false,
          onClearLocalProfile: () {},
        ),
        isFalse,
      );
      expect(account.isRegistered, isTrue);
    });
  });
```

In `app/test/unit/services/auth_service_email_code_test.dart`:
- In `_GotrueStub`, after the `verify` field add `/// POST /rest/v1/rpc/delete_my_account answers this status (#654).` `int deleteStatus = 204;`
- Replace the body parsing in `send` (an rpc without params sends the JSON `null`):

```dart
    final raw = typed.body;
    // An rpc() without params sends the JSON `null` (#654).
    final decoded = raw.isEmpty ? null : jsonDecode(raw);
    final body = decoded is Map
        ? decoded.cast<String, dynamic>()
        : <String, dynamic>{};
```

- After the `/logout` route add:

```dart
    if (method == 'POST' && path.endsWith('/rpc/delete_my_account')) {
      if (deleteStatus >= 400) {
        return answer(deleteStatus, {
          'code': '42501',
          'message': 'refused',
          'details': null,
          'hint': null,
        });
      }
      return answer(deleteStatus, null);
    }
```

- Before `test('a network failure surfaces as network', ...)` add:

```dart
    test('deleteAccount deletes on the server, then leaves a new guest '
        '(#654)', () async {
      final stub = _GotrueStub();
      final service = _service(stub);
      await service.ensureSession();
      await _upgradeGuest(service, stub);

      await service.deleteAccount();

      final rpc = stub.calls.indexWhere(
        (c) => c.method == 'POST' && c.path.endsWith('/rpc/delete_my_account'),
      );
      final logout = stub.calls.indexWhere(
        (c) => c.method == 'POST' && c.path.endsWith('/logout'),
      );
      expect(rpc, isNonNegative);
      expect(logout, greaterThan(rpc));
      expect(service.isRegistered, isFalse);
      expect(service.currentUserId, 'guest-2');
    });

    test('a refused deletion throws and keeps the account (#654)', () async {
      final stub = _GotrueStub()..deleteStatus = 500;
      final service = _service(stub);
      await service.ensureSession();
      await _upgradeGuest(service, stub);

      await expectLater(
        service.deleteAccount(),
        throwsA(isA<PostgrestException>()),
      );

      expect(stub.where('POST', '/logout'), isEmpty);
      expect(service.isRegistered, isTrue);
      expect(service.currentUserId, 'guest-1');
    });

    test('a deletion offline throws and keeps the account (#654)', () async {
      final stub = _GotrueStub();
      final service = _service(stub);
      await service.ensureSession();
      await _upgradeGuest(service, stub);
      stub.networkDown = true;

      await expectLater(service.deleteAccount(), throwsA(isA<Exception>()));

      expect(service.isRegistered, isTrue);
    });
```

- [ ] **Step 2: Run them to see them fail**

Run: `env -C <repo>/app flutter test test/unit/services/account_auth_test.dart test/unit/services/auth_service_email_code_test.dart`
Expected: compile errors (`deleteError`, `deleteCalls`, `performAccountDeletion`, `deleteAccount` not defined).

- [ ] **Step 3: Implement.**
- `account_auth.dart`: add to `AccountAuth`, after `signOut()`:

```dart
  /// Deletes this account on the server (#654), then ends as a guest (best
  /// effort, like [signOut]). Throws when the server refused or could not be
  /// reached; the account is then intact. Never touches the local profile.
  Future<void> deleteAccount();
```

  and at the end of the file:

```dart
/// The one account-deletion rule (#654): the server deletes the account and
/// the app goes on as a guest. The allergen profile on the device stays
/// unless [clearLocalProfile] is true; then [onClearLocalProfile] clears it,
/// as a guest logout does. Returns false when the deletion failed: the
/// account and the local profile are then left as they were.
Future<bool> performAccountDeletion({
  required AccountAuth account,
  required bool clearLocalProfile,
  required VoidCallback onClearLocalProfile,
}) async {
  try {
    await account.deleteAccount();
  } on Exception catch (error, stackTrace) {
    debugPrint('Account deletion failed: $error\n$stackTrace');
    return false;
  }
  if (clearLocalProfile) onClearLocalProfile();
  return true;
}
```

- `auth_service.dart`, after `signOut()`:

```dart
  /// `delete_my_account` deletes the caller's account in one transaction
  /// (`supabase/migrations/20261227210000_add_account_deletion.sql`): if it
  /// throws, nothing was deleted and the session is kept. Afterwards the
  /// session belongs to a deleted user, so [signOut] drops it (the server
  /// answers 403/404, which gotrue ignores) and starts a new guest.
  @override
  Future<void> deleteAccount() async {
    await _client.rpc<void>('delete_my_account');
    await signOut();
  }
```

- `fake_account_auth.dart`: add the fields of the Interfaces block (`deleteError` after `verifyError` with doc `/// Thrown by [deleteAccount] (#654); the account then stays registered.`, `deleteGate` after `requestGate` with doc `/// When set, [deleteAccount] waits for it before answering (#654).`, `int deleteCalls = 0;` after `signOutCalls`) and, after `signOut()`:

```dart
  @override
  Future<void> deleteAccount() async {
    deleteCalls++;
    final gate = deleteGate;
    if (gate != null) await gate.future;
    final error = deleteError;
    if (error != null) throw error;
    _email = null;
    _changes.add(null);
  }
```

- [ ] **Step 4: Run them to see them pass**

Run: `env -C <repo>/app flutter test test/unit/services/account_auth_test.dart test/unit/services/auth_service_email_code_test.dart`
Expected: `All tests passed!` (the `Account deletion failed:` debug prints are expected).

- [ ] **Step 5: Commit**

```bash
git -C <repo> add app/lib/services/account_auth.dart app/lib/services/auth_service.dart app/test/helpers/fake_account_auth.dart app/test/unit/services/account_auth_test.dart app/test/unit/services/auth_service_email_code_test.dart
git -C <repo> commit -m "feat(auth): AccountAuth.deleteAccount and the deletion rule (#654)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 3: Settings — "מחיקת חשבון" and the D-4 dialog

**Files:**
- Modify: `app/lib/core/app_keys.dart` (after `signInResend`, about line 28)
- Modify: `app/lib/utils/app_dialogs.dart`
- Modify: `app/lib/screens/settings_screen.dart`
- Create: `app/test/widgets/screens/settings_delete_account_test.dart`

**Interfaces:**
- Consumes: `performAccountDeletion`, `AccountAuth.deleteAccount`, `FakeAccountAuth.deleteError/deleteGate/deleteCalls` (Task 2).
- Produces:
  - `AppKeys.settingsDeleteAccount = 'settings.deleteAccount'`, `AppKeys.deleteAccountClearProfile = 'deleteAccount.clearProfile'`, `AppKeys.deleteAccountConfirm = 'deleteAccount.confirm'` (new block `// ── Account deletion (#654) ──...` after the sign-in block, same divider style).
  - In `app_dialogs.dart`: `const deleteAccountBody`, `const deleteAccountClearProfileLabel`, `typedef DeleteAccountChoice = ({bool clearLocalProfile});`, `Future<DeleteAccountChoice?> showDeleteAccountDialog(BuildContext context)` (null = cancelled).
  - In `settings_screen.dart` (top level, above `SettingsScreen`): `const deleteAccountFailedMessage = 'מחיקת החשבון נכשלה. החשבון לא נמחק, אפשר לנסות שוב.';` and `const deleteAccountDoneMessage = 'החשבון נמחק. פרופיל האלרגיות נשמר במכשיר.';`

- [ ] **Step 1: Write the failing widget test** — create `app/test/widgets/screens/settings_delete_account_test.dart` with exactly:

```dart
import 'dart:async';

import 'package:app/core/app_keys.dart';
import 'package:app/core/app_locale.dart';
import 'package:app/core/app_services_scope.dart';
import 'package:app/e2e/e2e_app_services.dart';
import 'package:app/models/user_profile.dart';
import 'package:app/screens/settings_screen.dart';
import 'package:app/services/account_auth.dart';
import 'package:app/utils/app_dialogs.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../helpers/fake_account_auth.dart';
import '../../helpers/test_fixtures.dart';

const _email = 'dana@example.com';
const _guestSubtitle =
    'גולשים כאורח. התחברות עם קוד במייל שומרת את התרומות שלך בכל מכשיר.';

Finder _key(String id) => find.byKey(ValueKey<String>(id));

/// Pushes Settings above a plain home route, as the user drawer does.
Future<void> _pumpSettings(
  WidgetTester tester, {
  required AccountAuth? account,
  required List<UserProfile> emitted,
}) async {
  await tester.binding.setSurfaceSize(const Size(440, 950));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    AppServicesScope(
      services: E2EAppServices(),
      child: MaterialApp(
        locale: AppLocale.locale,
        supportedLocales: AppLocale.supportedLocales,
        localizationsDelegates: AppLocale.localizationsDelegates,
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => SettingsScreen(
                      userProfile: TestFixtures.sampleProfile,
                      allergens: TestFixtures.sampleAllergens,
                      onProfileUpdated: emitted.add,
                      currentNavIndex: 0,
                      onNavIndexChanged: (_) {},
                      account: account,
                    ),
                  ),
                ),
                child: const Text('open settings'),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open settings'));
  await tester.pumpAndSettle();
}

Future<void> _openDialog(WidgetTester tester) async {
  await tester.ensureVisible(_key(AppKeys.settingsDeleteAccount));
  await tester.pumpAndSettle();
  await tester.tap(_key(AppKeys.settingsDeleteAccount));
  await tester.pumpAndSettle();
}

Future<void> _confirm(WidgetTester tester, {bool clearProfile = false}) async {
  if (clearProfile) {
    await tester.tap(_key(AppKeys.deleteAccountClearProfile));
    await tester.pumpAndSettle();
  }
  await tester.tap(_key(AppKeys.deleteAccountConfirm));
  await tester.pumpAndSettle();
}

void main() {
  group('Settings account deletion (#654)', () {
    testWidgets('no account: no delete button', (tester) async {
      await _pumpSettings(tester, account: null, emitted: []);
      expect(_key(AppKeys.settingsDeleteAccount), findsNothing);
    });

    testWidgets('guest: no delete button', (tester) async {
      await _pumpSettings(tester, account: FakeAccountAuth(), emitted: []);
      expect(_key(AppKeys.settingsDeleteAccount), findsNothing);
      expect(find.text('מחיקת חשבון'), findsNothing);
    });

    testWidgets('registered: the button opens D-4, which says what is '
        'deleted and what stays', (tester) async {
      await _pumpSettings(
        tester,
        account: FakeAccountAuth(registeredEmail: _email),
        emitted: [],
      );
      expect(find.text('מחיקת חשבון'), findsOneWidget);

      await _openDialog(tester);

      expect(find.text('למחוק את החשבון?'), findsOneWidget);
      expect(find.text(deleteAccountBody), findsOneWidget);
      expect(find.text(deleteAccountClearProfileLabel), findsOneWidget);
      final box = tester.widget<CheckboxListTile>(
        _key(AppKeys.deleteAccountClearProfile),
      );
      expect(box.value, isFalse);
      expect(
        Directionality.of(tester.element(find.text('למחוק את החשבון?'))),
        TextDirection.rtl,
      );
    });

    testWidgets('cancel deletes nothing', (tester) async {
      final account = FakeAccountAuth(registeredEmail: _email);
      final emitted = <UserProfile>[];
      await _pumpSettings(tester, account: account, emitted: emitted);
      await _openDialog(tester);

      await tester.tap(find.widgetWithText(TextButton, 'ביטול'));
      await tester.pumpAndSettle();

      expect(account.deleteCalls, 0);
      expect(account.isRegistered, isTrue);
      expect(emitted, isEmpty);
    });

    testWidgets('confirm deletes the account, keeps the profile and stays a '
        'guest on Settings', (tester) async {
      final account = FakeAccountAuth(registeredEmail: _email);
      final emitted = <UserProfile>[];
      await _pumpSettings(tester, account: account, emitted: emitted);
      await _openDialog(tester);

      await _confirm(tester);

      expect(account.deleteCalls, 1);
      expect(emitted, isEmpty);
      expect(find.byType(SettingsScreen), findsOneWidget);
      expect(find.text(deleteAccountDoneMessage), findsOneWidget);
      expect(find.text(_guestSubtitle), findsOneWidget);
      expect(find.text(_email), findsNothing);
      expect(_key(AppKeys.settingsDeleteAccount), findsNothing);
    });

    testWidgets('ticking the box also clears the profile and pops to the '
        'root', (tester) async {
      final account = FakeAccountAuth(registeredEmail: _email);
      final emitted = <UserProfile>[];
      await _pumpSettings(tester, account: account, emitted: emitted);
      await _openDialog(tester);

      await _confirm(tester, clearProfile: true);

      expect(account.deleteCalls, 1);
      expect(emitted.single.hasCompletedOnboarding, isFalse);
      expect(emitted.single.selectedAllergenIds, isEmpty);
      expect(find.byType(SettingsScreen), findsNothing);
    });

    testWidgets('a failure keeps the account and the profile and says so', (
      tester,
    ) async {
      final account = FakeAccountAuth(registeredEmail: _email)
        ..deleteError = const PostgrestException(message: 'down', code: '500');
      final emitted = <UserProfile>[];
      await _pumpSettings(tester, account: account, emitted: emitted);
      await _openDialog(tester);

      await _confirm(tester, clearProfile: true);

      expect(account.deleteCalls, 1);
      expect(account.isRegistered, isTrue);
      expect(emitted, isEmpty);
      expect(find.byType(SettingsScreen), findsOneWidget);
      expect(find.text(deleteAccountFailedMessage), findsOneWidget);
      expect(find.text(_email), findsOneWidget);
      final button = tester.widget<TextButton>(
        find.descendant(
          of: _key(AppKeys.settingsDeleteAccount),
          matching: find.byWidgetPredicate((w) => w is TextButton),
        ),
      );
      expect(button.onPressed, isNotNull);
    });

    testWidgets('the button is busy while the server deletes', (tester) async {
      final gate = Completer<void>();
      final account = FakeAccountAuth(registeredEmail: _email)
        ..deleteGate = gate;
      await _pumpSettings(tester, account: account, emitted: []);
      await _openDialog(tester);

      await tester.tap(_key(AppKeys.deleteAccountConfirm));
      // The progress indicator never settles: pump frames, not pumpAndSettle.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('מוחקים את החשבון…'), findsOneWidget);
      final button = tester.widget<TextButton>(
        find.descendant(
          of: _key(AppKeys.settingsDeleteAccount),
          matching: find.byWidgetPredicate((w) => w is TextButton),
        ),
      );
      expect(button.onPressed, isNull);

      gate.complete();
      await tester.pumpAndSettle();
      expect(find.text(deleteAccountDoneMessage), findsOneWidget);
    });
  });
}
```

- [ ] **Step 2: Run it to see it fail**

Run: `env -C <repo>/app flutter test test/widgets/screens/settings_delete_account_test.dart`
Expected: compile errors (`AppKeys.settingsDeleteAccount`, `deleteAccountBody`, ... not defined).

- [ ] **Step 3: Add the ids** to `app_keys.dart` (Interfaces block).

- [ ] **Step 4: Add D-4 to `app_dialogs.dart`.** Add imports `'../core/app_keys.dart'` and `'../theme/app_spacing.dart'`. Insert above the `/// The shared D-1/D-2/D-3 layout` doc comment (exact copy):

```dart
/// D-4 body: what account deletion deletes and what stays (#654).
const deleteAccountBody =
    'החשבון, כתובת המייל, הפרופיל בשרת, המועדפים והביקורות האישיות יימחקו '
    'לצמיתות. מוצרים, תיקונים ותמונות ששלחת יישארו במאגר בלי קישור אליך. '
    'פרופיל האלרגיות במכשיר נשמר, אלא אם מסמנים למטה.';

/// D-4 checkbox label: also clear the allergen profile on this device.
const deleteAccountClearProfileLabel = 'למחוק גם את פרופיל האלרגיות מהמכשיר';

/// What the user chose in D-4: null when cancelled.
typedef DeleteAccountChoice = ({bool clearLocalProfile});

/// D-4 · account deletion confirmation (#654, settings-profile §4.6).
/// Resolves to the choice on "מחיקת החשבון", or null when cancelled. The
/// checkbox starts unchecked: the device's allergen profile stays unless the
/// user ticks it.
Future<DeleteAccountChoice?> showDeleteAccountDialog(BuildContext context) =>
    showDialog<DeleteAccountChoice>(
      context: context,
      barrierDismissible: true,
      builder: (_) => const _DeleteAccountDialog(),
    );
```

and a private `StatefulWidget` `_DeleteAccountDialog` (`const` constructor) whose state holds `bool _clearLocalProfile = false` and builds, inside `Directionality(textDirection: TextDirection.rtl)`, an `AlertDialog` with the shared `_shape`, `_ConfirmDialog._surfaceOf(scheme)`, `_titlePadding`, `_contentPadding`, `_actionsPadding`, `actionsAlignment: MainAxisAlignment.start`; title `'למחוק את החשבון?'` (`AppTypography.titleSm`, `scheme.onSurface`); content `SingleChildScrollView` → `Column(mainAxisSize: min, crossAxisAlignment: stretch)` of: `Text(deleteAccountBody)` (`bodySm`, `onSurfaceVariant`), `SizedBox(height: AppSpacing.sm)`, `CheckboxListTile(key: ValueKey<String>(AppKeys.deleteAccountClearProfile), value: _clearLocalProfile, onChanged: (v) => setState(() => _clearLocalProfile = v ?? false), controlAffinity: ListTileControlAffinity.leading, contentPadding: EdgeInsets.zero, title: Text(deleteAccountClearProfileLabel, style: bodySm in onSurface))`; actions: `TextButton` "ביטול" (foreground `scheme.onSurfaceVariant`, `Navigator.pop(context)`) then `TextButton(key: ValueKey<String>(AppKeys.deleteAccountConfirm))` "מחיקת החשבון" (foreground `context.colors.avoidText`, `Navigator.pop<DeleteAccountChoice>(context, (clearLocalProfile: _clearLocalProfile))`).

- [ ] **Step 5: Wire Settings** (`settings_screen.dart`):
  - Top-level constants of the Interfaces block, each with a one-line doc comment.
  - State field `bool _deletingAccount = false;` (doc: `/// True while the server deletes the account (#654): the button is busy.`).
  - `Future<void> _deleteAccount(AccountAuth account)` (doc: D-4 confirm, settings-profile §4.6, via performAccountDeletion): `final choice = await showDeleteAccountDialog(context); if (choice == null || !mounted) return; setState(() => _deletingAccount = true);` then `performAccountDeletion(account: account, clearLocalProfile: choice.clearLocalProfile, onClearLocalProfile: () { if (mounted) Navigator.of(context).popUntil((route) => route.isFirst); widget.onProfileUpdated(const UserProfile()); })`; then `if (!mounted) return; setState(() => _deletingAccount = false);` and `AppToast.error(context, deleteAccountFailedMessage)` when it returned false, else `AppToast.success(context, deleteAccountDoneMessage)` when `!choice.clearLocalProfile`.
  - In `build`, right after `_buildLogoutButton(),`:

```dart
              if (widget.account case final account?
                  when account.isRegistered) ...[
                const SizedBox(height: AppSpacing.sm),
                _buildDeleteAccountButton(account),
              ],
```

  - `Widget _buildDeleteAccountButton(AccountAuth account)` after `_buildLogoutButton` (doc: `"מחיקת חשבון" (settings-profile §4.6, #654), for a registered account only, under the logout button. Busy while the server deletes.`):

```dart
    final appColors = context.colors;
    return E2ETarget(
      id: AppKeys.settingsDeleteAccount,
      child: TextButton.icon(
        onPressed: _deletingAccount ? null : () => _deleteAccount(account),
        style: TextButton.styleFrom(
          foregroundColor: appColors.avoidText,
          minimumSize: const Size.fromHeight(48),
        ),
        icon: _deletingAccount
            ? const SizedBox.square(
                dimension: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.delete_forever),
        label: Text(
          _deletingAccount ? 'מוחקים את החשבון…' : 'מחיקת חשבון',
          style: AppTypography.labelBold.copyWith(
            color: _deletingAccount ? null : appColors.avoidText,
          ),
        ),
      ),
    );
```

- [ ] **Step 6: Run the widget tests and the neighbours**

Run: `env -C <repo>/app flutter test test/widgets/screens/settings_delete_account_test.dart test/widgets/screens/settings_account_test.dart test/a11y/ux_guidelines_test.dart`
Expected: `All tests passed!` (`ux_guidelines_test.dart` already renders `settings-profile-signed-in`, so it checks the new button's tap target and contrast; do not edit it).

- [ ] **Step 7: Goldens unchanged** (the button is below the phone fold and only for registered accounts)

Run: `env -C <repo>/app flutter test --tags golden test/goldens/settings_golden_test.dart test/goldens/dialogs_golden_test.dart`
Expected: `All tests passed!`. If one fails, the layout moved: stop and fix the layout; do not regenerate goldens.

- [ ] **Step 8: Commit**

```bash
git -C <repo> add app/lib/core/app_keys.dart app/lib/utils/app_dialogs.dart app/lib/screens/settings_screen.dart app/test/widgets/screens/settings_delete_account_test.dart
git -C <repo> commit -m "feat(settings): delete my account from Settings (#654)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 4: Scratch-stack verification (no repo change unless a check fails)

Project `allergy-detector-654` on ports 59xxx (shared stack is 54xxx and must be left alone). If the Supabase CLI or Docker is unavailable (e.g. inside the `docker/` container), skip this task and write "DB-level verification not run: <reason>" in the PR body; never fake results.

- [ ] **Step 1: Scratch copy.** Run each as its own command:
  - `mkdir -p /tmp/e2e-stack-654`
  - `cp -r <repo>/supabase /tmp/e2e-stack-654/supabase`
  - `sed -i -E -e 's/^project_id = "allergy-detector"/project_id = "allergy-detector-654"/' -e 's/^(port|shadow_port) = 54([0-9]{3})$/\1 = 59\2/' -e 's/^email_sent = 2$/email_sent = 100/' /tmp/e2e-stack-654/supabase/config.toml`

- [ ] **Step 2: Start, reset, all migrations from scratch**

Run: `SUPABASE_WORKDIR=/tmp/e2e-stack-654 E2E_ENV_FILE=/tmp/e2e-stack-654/e2e.env.json <repo>/scripts/e2e/supabase-up.sh` (timeout 10 min)
Expected: every migration up to `20261227210000_add_account_deletion.sql` applied, ends with "Local Supabase is up".

- [ ] **Step 3: Re-apply (idempotence)**

Run: `docker exec -i supabase_db_allergy-detector-654 psql -U postgres -d postgres -v ON_ERROR_STOP=1 -q -f - < <repo>/supabase/migrations/20261227210000_add_account_deletion.sql`
Expected: exit 0; only `NOTICE: column "credible_at" of relation "product_revisions" already exists, skipping`.

- [ ] **Step 4: Parity**

Run: `SUPABASE_WORKDIR=/tmp/e2e-stack-654 <repo>/scripts/e2e/check-schema-parity.sh`
Expected: `Schema parity OK: all <n> objects ...` (99 at planning time). The parity script reads the copy's `schema.sql`, which is the branch's since Step 1 copied it after Task 1.

- [ ] **Step 5: SQL behaviour check.** Write `/tmp/e2e-stack-654/check_654.sql` (Write tool) with exactly:

```sql
-- Issue #654 scratch-stack check. Runs in one transaction and rolls back.
-- Every check prints `OK <n> ...` or aborts with an error.
\set ON_ERROR_STOP on
begin;

-- Setup as postgres (no JWT claims). Accounts: trusted T (reputation 500),
-- founder F (granted below), registered R1 and R2, the account D that is
-- deleted, and an old anonymous guest G.
insert into auth.users (id, aud, role, email) values
  ('65400000-0000-4000-8000-000000000001', 'authenticated', 'authenticated', 'trusted-654@example.test'),
  ('65400000-0000-4000-8000-000000000002', 'authenticated', 'authenticated', 'founder-654@example.test'),
  ('65400000-0000-4000-8000-000000000003', 'authenticated', 'authenticated', 'r1-654@example.test'),
  ('65400000-0000-4000-8000-000000000004', 'authenticated', 'authenticated', 'r2-654@example.test'),
  ('65400000-0000-4000-8000-000000000005', 'authenticated', 'authenticated', 'd-654@example.test');
insert into auth.users (id, aud, role, is_anonymous, created_at) values
  ('65400000-0000-4000-8000-000000000006', 'authenticated', 'authenticated', true, now() - interval '40 days');
update public.profiles set reputation = 500
  where id = '65400000-0000-4000-8000-000000000001';
select public.admin_set_founder('founder-654@example.test', true, true);
update public.profiles set display_name = 'Dana 654'
  where id = '65400000-0000-4000-8000-000000000005';

-- Four checked products with no allergens.
insert into public.products (id, name_he, status, verified, checked_at) values
  ('65400000-0000-4000-8001-000000000001', 'product 654 a', 'checked', true, now()),
  ('65400000-0000-4000-8001-000000000002', 'product 654 b', 'checked', true, now()),
  ('65400000-0000-4000-8001-000000000003', 'product 654 c', 'checked', true, now()),
  ('65400000-0000-4000-8001-000000000004', 'product 654 d', 'checked', true, now());

-- D's personal rows: a favorite, a review, pending_reviews as contributor and
-- as reviewer, an auth audit log entry.
insert into public.favorites (user_id, product_id) values
  ('65400000-0000-4000-8000-000000000005', '65400000-0000-4000-8001-000000000001');
insert into public.reviews (user_id, product_id, decision, reason) values
  ('65400000-0000-4000-8000-000000000005', '65400000-0000-4000-8001-000000000001', 'reject', 'my reason');
insert into public.pending_reviews (product_id, contributor_id, reviewer_id) values
  ('65400000-0000-4000-8001-000000000001', '65400000-0000-4000-8000-000000000005', null),
  ('65400000-0000-4000-8001-000000000002', null, '65400000-0000-4000-8000-000000000005');
insert into auth.audit_log_entries (id, payload) values
  (gen_random_uuid(), json_build_object('action', 'login',
     'actor_id', '65400000-0000-4000-8000-000000000005',
     'actor_username', 'd-654@example.test'));

-- An allergen map over the whole catalog with one allergen as contains.
select set_config('check654.milk', (
  select jsonb_object_agg(a.id::text,
           case when a.id = (select id from public.allergens order by name_en, id limit 1)
                then 'contains' else 'absent' end)
  from public.allergens a)::text, false);

do $$
begin
  assert exists (select 1 from information_schema.columns
                 where table_schema = 'public' and table_name = 'product_revisions'
                   and column_name = 'credible_at' and data_type = 'timestamp with time zone');
  assert (select is_founder and reputation = 500 from public.profiles
          where id = '65400000-0000-4000-8000-000000000002');
  raise notice 'OK 1 setup: product_revisions.credible_at exists, F is a founder';
end $$;

-- Scenario A (issue comment 1): trusted T files an allergen correction on
-- product a, then deletes the account; R1 files a category-only correction.
set local role authenticated;
select set_config('request.jwt.claims',
  '{"sub": "65400000-0000-4000-8000-000000000001", "role": "authenticated"}', true);
select set_config('check654.rev_a', public.propose_product_correction(
  '65400000-0000-4000-8001-000000000001',
  jsonb_build_object('allergens', current_setting('check654.milk')::jsonb),
  array['allergens'], 'contains milk')::text, false);
reset role;

do $$
begin
  assert (select status from public.products where id = '65400000-0000-4000-8001-000000000001') = 'under_review';
  assert (select credible_at is not null from public.product_revisions
          where id = current_setting('check654.rev_a')::uuid);
  raise notice 'OK 2 a trusted allergen correction puts a checked product under review and is stored as credible';
end $$;

set local role authenticated;
select set_config('request.jwt.claims',
  '{"sub": "65400000-0000-4000-8000-000000000001", "role": "authenticated"}', true);
select public.delete_my_account();
select set_config('request.jwt.claims',
  '{"sub": "65400000-0000-4000-8000-000000000003", "role": "authenticated"}', true);
select public.propose_product_correction(
  '65400000-0000-4000-8001-000000000001', '{"category": "snacks"}'::jsonb, array['category'], null);
reset role;

do $$
begin
  assert not exists (select 1 from auth.users where id = '65400000-0000-4000-8000-000000000001');
  assert (select proposer_id is null and state = 'pending' from public.product_revisions
          where id = current_setting('check654.rev_a')::uuid);
  assert (select status from public.products where id = '65400000-0000-4000-8001-000000000001') = 'under_review',
    'product a turned green after the proposer deleted the account';
  assert exists (select 1 from public.admin_open_work(500) w
                 where w.item_id = current_setting('check654.rev_a')::uuid
                   and w.category = 'credible_allergen_correction');
  raise notice 'OK 3 deleting the proposer keeps the product under review and the correction in open-work';
end $$;

-- Scenario B (issue comment 2): founder F files an allergen correction on
-- product b, then founder revoke; R1 files a category-only correction.
set local role authenticated;
select set_config('request.jwt.claims',
  '{"sub": "65400000-0000-4000-8000-000000000002", "role": "authenticated"}', true);
select set_config('check654.rev_b', public.propose_product_correction(
  '65400000-0000-4000-8001-000000000002',
  jsonb_build_object('allergens', current_setting('check654.milk')::jsonb),
  array['allergens'], 'contains milk')::text, false);
reset role;
select set_config('request.jwt.claims', '', true);
select public.admin_set_founder('founder-654@example.test', false, true);
set local role authenticated;
select set_config('request.jwt.claims',
  '{"sub": "65400000-0000-4000-8000-000000000003", "role": "authenticated"}', true);
select public.propose_product_correction(
  '65400000-0000-4000-8001-000000000002', '{"category": "snacks"}'::jsonb, array['category'], null);
reset role;

do $$
begin
  assert (select not is_founder and reputation = 0 from public.profiles
          where id = '65400000-0000-4000-8000-000000000002');
  assert (select status from public.products where id = '65400000-0000-4000-8001-000000000002') = 'under_review',
    'product b turned green after founder revoke';
  assert exists (select 1 from public.admin_open_work(500) w
                 where w.item_id = current_setting('check654.rev_b')::uuid);
  raise notice 'OK 4 founder revoke keeps the product under review and the correction in open-work';
end $$;

-- Scenario C: R1 files an allergen correction on product c, R2 confirms it
-- (two registered supporters), then R2 deletes the account.
set local role authenticated;
select set_config('request.jwt.claims',
  '{"sub": "65400000-0000-4000-8000-000000000003", "role": "authenticated"}', true);
select set_config('check654.rev_c', public.propose_product_correction(
  '65400000-0000-4000-8001-000000000003',
  jsonb_build_object('allergens', current_setting('check654.milk')::jsonb),
  array['allergens'], null)::text, false);
reset role;

do $$
begin
  assert (select status from public.products where id = '65400000-0000-4000-8001-000000000003') = 'checked';
  assert (select credible_at is null from public.product_revisions
          where id = current_setting('check654.rev_c')::uuid);
  raise notice 'OK 5 one registered supporter is not credible yet: the product stays checked';
end $$;

set local role authenticated;
select set_config('request.jwt.claims',
  '{"sub": "65400000-0000-4000-8000-000000000004", "role": "authenticated"}', true);
select * from public.vote_on_revision(current_setting('check654.rev_c')::uuid, 'confirm', null, true);
select public.delete_my_account();
select set_config('request.jwt.claims',
  '{"sub": "65400000-0000-4000-8000-000000000003", "role": "authenticated"}', true);
select public.propose_product_correction(
  '65400000-0000-4000-8001-000000000003', '{"category": "snacks"}'::jsonb, array['category'], null);
reset role;

do $$
begin
  assert (select credible_at is not null from public.product_revisions
          where id = current_setting('check654.rev_c')::uuid);
  assert (select count(*) from public.revision_votes
          where revision_id = current_setting('check654.rev_c')::uuid and voter_id is null) = 1;
  assert (select status from public.products where id = '65400000-0000-4000-8001-000000000003') = 'under_review',
    'product c turned green after a supporter deleted the account';
  raise notice 'OK 6 deleting a supporter keeps a two-supporter correction credible';
end $$;

-- Scenario D: credible without a sync. R1 files an allergen correction on
-- product d, R1 becomes trusted by a direct update (no sync), then loses it.
set local role authenticated;
select set_config('request.jwt.claims',
  '{"sub": "65400000-0000-4000-8000-000000000003", "role": "authenticated"}', true);
select set_config('check654.rev_d', public.propose_product_correction(
  '65400000-0000-4000-8001-000000000004',
  jsonb_build_object('allergens', current_setting('check654.milk')::jsonb),
  array['allergens'], null)::text, false);
reset role;
select set_config('request.jwt.claims', '', true);
update public.profiles set reputation = 500 where id = '65400000-0000-4000-8000-000000000003';
update public.profiles set reputation = 0 where id = '65400000-0000-4000-8000-000000000003';

do $$
begin
  assert (select credible_at is not null from public.product_revisions
          where id = current_setting('check654.rev_d')::uuid);
  assert (select status from public.products where id = '65400000-0000-4000-8001-000000000004') = 'under_review';
  assert exists (select 1 from public.admin_open_work(500) w
                 where w.item_id = current_setting('check654.rev_d')::uuid);
  raise notice 'OK 7 losing trusted status stores a credible correction first and puts the product under review';
end $$;

-- Scenario E: D adds a product (create revision + vote), then deletes the
-- account. No row may keep D's id or email.
set local role authenticated;
select set_config('request.jwt.claims',
  '{"sub": "65400000-0000-4000-8000-000000000005", "role": "authenticated"}', true);
select set_config('check654.product_e',
  (select id::text from public.add_product_with_allergens('product 654 e')), false);
reset role;

do $$
begin
  assert (select count(*) from public.product_revisions
          where proposer_id = '65400000-0000-4000-8000-000000000005') = 1;
  assert (select count(*) from public.revision_votes
          where voter_id = '65400000-0000-4000-8000-000000000005') = 1;
  raise notice 'OK 8 D has a profile, a favorite, a review, pending_reviews rows, a revision and a vote';
end $$;

-- A failing delete leaves everything as it was (one transaction).
create function pg_temp.fail_654() returns trigger language plpgsql as $f$
begin
  raise exception 'simulated failure';
end;
$f$;
create trigger fail_654 before delete on public.favorites
  for each row execute function pg_temp.fail_654();
set local role authenticated;
select set_config('request.jwt.claims',
  '{"sub": "65400000-0000-4000-8000-000000000005", "role": "authenticated"}', true);
do $$
begin
  begin
    perform public.delete_my_account();
    raise exception 'FAIL 9: the delete did not fail';
  exception when raise_exception then
    if sqlerrm <> 'simulated failure' then raise; end if;
  end;
end $$;
reset role;
drop trigger fail_654 on public.favorites;

do $$
begin
  assert exists (select 1 from auth.users where id = '65400000-0000-4000-8000-000000000005');
  assert exists (select 1 from public.profiles where id = '65400000-0000-4000-8000-000000000005');
  assert exists (select 1 from public.favorites where user_id = '65400000-0000-4000-8000-000000000005');
  assert exists (select 1 from public.pending_reviews where contributor_id = '65400000-0000-4000-8000-000000000005');
  assert (select count(*) from public.product_revisions
          where proposer_id = '65400000-0000-4000-8000-000000000005') = 1;
  raise notice 'OK 9 a failed deletion leaves the account and its rows intact';
end $$;

set local role authenticated;
select set_config('request.jwt.claims',
  '{"sub": "65400000-0000-4000-8000-000000000005", "role": "authenticated"}', true);
select public.delete_my_account();
-- A retry after a lost answer succeeds and changes nothing.
select public.delete_my_account();
reset role;

do $$
declare
  c record;
  n bigint;
  total bigint := 0;
begin
  -- Every uuid, text and json column in public and auth: no value holds D's
  -- id or email.
  for c in
    select table_schema, table_name, column_name, data_type
      from information_schema.columns
      where table_schema in ('public', 'auth')
        and data_type in ('uuid', 'text', 'character varying', 'json', 'jsonb', 'ARRAY')
        and (table_schema, table_name) in (
          select table_schema, table_name from information_schema.tables
          where table_type = 'BASE TABLE')
  loop
    execute format('select count(*) from %I.%I where strpos(%I::text, %L) > 0 or strpos(%I::text, %L) > 0',
                   c.table_schema, c.table_name, c.column_name,
                   '65400000-0000-4000-8000-000000000005', c.column_name, 'd-654@example.test')
      into n;
    if n > 0 then
      raise notice 'left: %.%.% (% rows)', c.table_schema, c.table_name, c.column_name, n;
      total := total + n;
    end if;
  end loop;
  assert total = 0, 'personal data left after the deletion';
  raise notice 'OK 10 no column in public or auth holds the deleted id or email';
end $$;

do $$
begin
  assert exists (select 1 from public.products where id = current_setting('check654.product_e')::uuid);
  assert (select count(*) from public.product_revisions
          where product_id = current_setting('check654.product_e')::uuid and proposer_id is null) = 1;
  assert (select count(*) from public.revision_votes v
          join public.product_revisions r on r.id = v.revision_id
          where r.product_id = current_setting('check654.product_e')::uuid and v.voter_id is null) = 1;
  assert (select count(*) from public.pending_reviews where contributor_id is null and reviewer_id is null) >= 2;
  assert exists (select 1 from auth.users where id = '65400000-0000-4000-8000-000000000003');
  assert exists (select 1 from auth.users where id = '65400000-0000-4000-8000-000000000002');
  raise notice 'OK 11 the product, its revision and vote stay without the person; other accounts stay';
end $$;

-- Registering again with the same email creates a new, empty account.
insert into auth.users (id, aud, role, email) values
  ('65400000-0000-4000-8000-000000000015', 'authenticated', 'authenticated', 'd-654@example.test');

do $$
begin
  assert (select reputation = 0 and not is_founder and display_name is null
          from public.profiles where id = '65400000-0000-4000-8000-000000000015');
  assert not exists (select 1 from public.favorites where user_id = '65400000-0000-4000-8000-000000000015');
  assert not exists (select 1 from public.product_revisions where proposer_id = '65400000-0000-4000-8000-000000000015');
  raise notice 'OK 12 the same email registers again as a new, empty account';
end $$;

-- Access: anon cannot call it; a session without a user id is refused.
set local role anon;
select set_config('request.jwt.claims', '{"role": "anon"}', true);
do $$
begin
  begin
    perform public.delete_my_account();
    raise exception 'FAIL 13: anon ran delete_my_account';
  exception when insufficient_privilege then
    raise notice 'OK 13 anon cannot run delete_my_account';
  end;
end $$;
reset role;
set local role authenticated;
select set_config('request.jwt.claims', '{"role": "authenticated"}', true);
do $$
begin
  begin
    perform public.delete_my_account();
    raise exception 'FAIL 14: no session deleted something';
  exception when insufficient_privilege then
    raise notice 'OK 14 a call without a user id is refused with 42501';
  end;
end $$;
do $$
begin
  begin
    perform public.keep_credible_corrections_of('65400000-0000-4000-8000-000000000003');
    raise exception 'FAIL 15: a client ran keep_credible_corrections_of';
  exception when insufficient_privilege then
    raise notice 'OK 15 clients cannot run the internal helper';
  end;
end $$;
reset role;
select set_config('request.jwt.claims', '', true);

-- The anonymous purge still works with the delete trigger.
do $$
begin
  assert public.purge_abandoned_anonymous_users() >= 1;
  assert not exists (select 1 from auth.users where id = '65400000-0000-4000-8000-000000000006');
  raise notice 'OK 16 the anonymous purge still deletes old guests';
end $$;

rollback;
```

Run: `docker exec -i supabase_db_allergy-detector-654 psql -U postgres -d postgres -q -f - < /tmp/e2e-stack-654/check_654.sql`
Expected: notices `OK 1` … `OK 16` in order, some result tables, no `ERROR`, no `left:` line.

- [ ] **Step 6: HTTP check through the real auth and REST APIs.** Write `/tmp/e2e-stack-654/check_654_http.sh` (Write tool) with exactly:

```bash
#!/usr/bin/env bash
# Issue #654 scratch-stack check through the real auth and REST APIs: a guest
# registers with an email code, writes personal rows, deletes the account
# with delete_my_account, and no table in public or auth keeps its id or
# email; the same email then registers as a new, empty account.
# Usage: DB_CONTAINER=supabase_db_<project_id> bash check_654_http.sh < status.env
set -euo pipefail

status_env="$(cat)"
env_value() {
  local line
  line="$(grep -m1 -E "^$1=" <<<"$status_env" || true)"
  line="${line#*=}"; line="${line#\"}"
  printf '%s' "${line%\"}"
}
api="$(env_value API_URL)"
key="$(env_value ANON_KEY)"
mail="$(env_value MAILPIT_URL)"; [ -n "$mail" ] || mail="$(env_value INBUCKET_URL)"
db="${DB_CONTAINER:?set DB_CONTAINER=supabase_db_<project_id>}"
for url in "$api" "$mail"; do
  case "$url" in
    http://127.0.0.1:* | http://localhost:*) ;;
    *) echo "refusing non-local URL '$url'" >&2; exit 2 ;;
  esac
done

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
fail() { echo "FAIL: $*" >&2; exit 1; }
ok() { echo "OK $*"; }
challenge() { head -c 32 /dev/urandom | base64 | tr '+/' '-_' | tr -d '=\n'; }

# auth/rest METHOD PATH [TOKEN] [JSON] -> $status, body in $tmp/body
auth() {
  local args=(-sS -o "$tmp/body" -w '%{http_code}' -X "$1" "$api/auth/v1$2"
    -H "apikey: $key" -H 'Content-Type: application/json')
  if [ -n "${3:-}" ]; then args+=(-H "Authorization: Bearer $3"); fi
  if [ -n "${4:-}" ]; then args+=(--data "$4"); fi
  status="$(curl "${args[@]}")"
}
rest() {
  local args=(-sS -o "$tmp/body" -w '%{http_code}' -X "$1" "$api/rest/v1$2"
    -H "apikey: $key" -H 'Content-Type: application/json' -H 'Prefer: return=representation')
  if [ -n "${3:-}" ]; then args+=(-H "Authorization: Bearer $3"); fi
  if [ -n "${4:-}" ]; then args+=(--data "$4"); fi
  status="$(curl "${args[@]}")"
}
field() { jq -r "($1) | select(. != null)" "$tmp/body"; }

fetch_latest() {
  curl -sf -G "$mail/api/v1/search" --data-urlencode "query=to:$1" -o "$tmp/list" || return 1
  msg_id="$(jq -r '.messages[0].ID // empty' "$tmp/list")"
  [ -n "$msg_id" ] || return 1
  curl -sf "$mail/api/v1/message/$msg_id" | jq -r '.HTML' >"$tmp/html"
}
wait_code() {
  local i
  for i in $(seq 1 20); do
    if fetch_latest "$1" && [ "$msg_id" != "$2" ]; then
      code="$(grep -oE '>[[:space:]]*[0-9]{6}[[:space:]]*<' "$tmp/html" | head -n1 | tr -dc '0-9')"
      [ "${#code}" = 6 ] || fail "no 6-digit code in the email to $1"
      return 0
    fi
    sleep 0.5
  done
  fail "no new email to $1 within 10 s"
}

# register EMAIL PREVIOUS_MSG_ID -> $user_id, $token, $refresh, $msg_id
register() {
  auth POST /signup "" '{}'
  [ "$status" = 200 ] || fail "anonymous sign-in: HTTP $status"
  local guest_token; guest_token="$(field .access_token)"
  auth PUT /user "$guest_token" "$(jq -nc --arg e "$1" --arg c "$(challenge)" '{email:$e,code_challenge:$c,code_challenge_method:"s256"}')"
  [ "$status" = 200 ] || fail "email change request for $1: HTTP $status ($(cat "$tmp/body"))"
  wait_code "$1" "$2"
  auth POST /verify "" "$(jq -nc --arg e "$1" --arg t "$code" '{type:"email_change",email:$e,token:$t}')"
  [ "$status" = 200 ] && [ "$(field .user.is_anonymous)" = false ] || fail "verify for $1: HTTP $status"
  user_id="$(field .user.id)"; token="$(field .access_token)"; refresh="$(field .refresh_token)"
}

email="delete-check-$(date +%s)-$RANDOM@example.com"
register "$email" ""
first_id="$user_id"; first_token="$token"; first_refresh="$refresh"; first_msg="$msg_id"
ok "1 a guest registered with an email code"

rest GET '/products?select=id&limit=1' "$first_token"
product_id="$(field '.[0].id')"
[ -n "$product_id" ] || fail "no seeded product"
rest PATCH "/profiles?id=eq.$first_id" "$first_token" '{"display_name":"Dana 654"}'
[ "$status" = 200 ] || fail "profile update: HTTP $status"
rest POST /favorites "$first_token" "$(jq -nc --arg u "$first_id" --arg p "$product_id" '{user_id:$u,product_id:$p}')"
[ "$status" = 201 ] || fail "favorite: HTTP $status"
rest POST /reviews "$first_token" "$(jq -nc --arg u "$first_id" --arg p "$product_id" '{user_id:$u,product_id:$p,decision:"approve"}')"
[ "$status" = 201 ] || fail "review: HTTP $status"
rest POST /rpc/propose_product_correction "$first_token" "$(jq -nc --arg p "$product_id" '{p_product_id:$p,p_changes:{category:"delete-check"},p_reasons:["category"]}')"
[ "$status" = 200 ] || fail "correction: HTTP $status ($(cat "$tmp/body"))"
revision_id="$(jq -r '.' "$tmp/body")"
ok "2 the account wrote a profile name, a favorite, a review and a correction"

rest POST /rpc/delete_my_account "" '{}'
[ "$status" = 401 ] || [ "$status" = 403 ] || fail "delete_my_account without a session: HTTP $status"
ok "3 delete_my_account without a session is refused (HTTP $status)"

rest POST /rpc/delete_my_account "$first_token" '{}'
[ "$status" = 200 ] || [ "$status" = 204 ] || fail "delete_my_account: HTTP $status ($(cat "$tmp/body"))"
ok "4 delete_my_account answered HTTP $status"

auth POST '/token?grant_type=refresh_token' "" "$(jq -nc --arg r "$first_refresh" '{refresh_token:$r}')"
[ "$status" != 200 ] || fail "the deleted account's refresh token still works"
ok "5 the deleted account cannot refresh its session (HTTP $status)"

cat >"$tmp/sweep.sql" <<SQL
select set_config('check654.uid', '$first_id', false);
select set_config('check654.email', '$email', false);
do \$\$
declare
  c record;
  n bigint;
begin
  for c in
    select table_schema, table_name, column_name
      from information_schema.columns
      where table_schema in ('public', 'auth')
        and data_type in ('uuid', 'text', 'character varying', 'json', 'jsonb', 'ARRAY')
        and (table_schema, table_name) in (
          select table_schema, table_name from information_schema.tables
          where table_type = 'BASE TABLE')
  loop
    execute format('select count(*) from %I.%I where strpos(%I::text, %L) > 0 or strpos(%I::text, %L) > 0',
                   c.table_schema, c.table_name, c.column_name, current_setting('check654.uid'),
                   c.column_name, current_setting('check654.email'))
      into n;
    if n > 0 then
      raise notice 'left: %.%.% (% rows)', c.table_schema, c.table_name, c.column_name, n;
    end if;
  end loop;
end \$\$;
select 'revision ' || state || ' proposer ' || coalesce(proposer_id::text, 'null')
  from public.product_revisions where id = '$revision_id';
SQL
left="$(docker exec -i "$db" psql -U postgres -d postgres -At -v ON_ERROR_STOP=1 -q -f - <"$tmp/sweep.sql" 2>"$tmp/notices")" ||
  fail "sweep query failed: $(cat "$tmp/notices")"
if grep -q 'left:' "$tmp/notices"; then
  cat "$tmp/notices" >&2
  fail "personal data left after the deletion"
fi
grep -q "revision pending proposer null" <<<"$left" || fail "the correction did not stay without the person: $left"
ok "6 no column in public or auth holds the deleted id or email; the correction stays, proposer null"

register "$email" "$first_msg"
[ "$user_id" != "$first_id" ] || fail "the same id came back"
rest GET "/profiles?id=eq.$user_id&select=display_name,reputation,is_founder" "$token"
[ "$(field '.[0].reputation')" = 0 ] && [ -z "$(field '.[0].display_name')" ] || fail "the new profile is not empty"
rest GET '/favorites?select=product_id' "$token"
[ "$(jq 'length' "$tmp/body")" = 0 ] || fail "the new account has favorites"
ok "7 the same email registers again as a new, empty account"
```

Run: `supabase status -o env --workdir /tmp/e2e-stack-654 > /tmp/e2e-stack-654/status.env`
Then: `DB_CONTAINER=supabase_db_allergy-detector-654 bash /tmp/e2e-stack-654/check_654_http.sh < /tmp/e2e-stack-654/status.env`
Expected: `OK 1` … `OK 7` (step 4 answers HTTP 204, step 5 HTTP 400), exit 0.

- [ ] **Step 7: Stop and remove only the scratch stack**

Run: `supabase --workdir /tmp/e2e-stack-654 stop --no-backup`
Then: `rm -rf /tmp/e2e-stack-654`

If any expectation in Steps 2–6 fails: stop the scratch stack (Step 7), use superpowers:systematic-debugging, fix it in Task 1's files (new commit with the same footer), and re-run this task from Step 1.

---

### Task 5: Docs — moderation guide, Settings and dialog specs, screen index (A6)

**Files:**
- Modify: `docs/admin/moderation-guide.md` (new section before `## Product Management`)
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/settings-profile.md` (new §4.6 after §4.5; one line in §6.4)
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/_dialogs.md` (new D-4 after D-3)
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` (only the row `| 15 | Settings & Profile |`)

- [ ] **Step 1: `moderation-guide.md`** — insert before `## Product Management` (after the Report Images bullets):

```markdown
## Deleted accounts

A signed-in user deletes their account in the app: Settings > "מחיקת חשבון" (issue #654). The app calls `delete_my_account()` (`supabase/migrations/20261227210000_add_account_deletion.sql`), which deletes only the caller's account, in one transaction (a failure deletes nothing).

- **Deleted:** the auth user with its email, identities and sessions; the server profile (`profiles`, incl. its `email`); `favorites`; `reviews`; the account's entries in the auth audit log, its sign-in flows and refresh tokens. The user id is cleared from `pending_reviews`.
- **Kept, without a link to the person:** products, `product_revisions` (`proposer_id` becomes null) and `revision_votes` (`voter_id` becomes null), `feedback_reports` (they never held a user id). A label photo path on a product (`products.label_photo_path`) is catalog data and stays with the product.
- **Photos in Storage stay.** SQL cannot delete Storage objects (`storage.protect_delete()`, see [Report Images](#report-images)), and automatic cleanup is #610. A report image stays in `report-images/<deleted user id>/...`, with `owner_id` set to the deleted id. That id no longer leads to an email or a profile. To remove the photos of a deleted account on request, delete that folder in **Storage**. The privacy policy (#634) should state this.
- **Open allergen corrections are not affected.** A credible allergen correction keeps its product under review and stays in `open-work` until founders decide it, also when the person who filed or supported it deletes the account or loses trusted status (`founder revoke`). The database stores when the correction became credible (`product_revisions.credible_at`).
- The same email can register again later; it gets a new, empty account (reputation 0, no founder mark).
- Deleting a user in the dashboard (Authentication > Users) also keeps the corrections credible and clears `pending_reviews`, but leaves its audit log entries.
```

- [ ] **Step 2: `settings-profile.md`** — after §4.5 (before the `---` that precedes `## 5.`), add:

```markdown
### 4.6 Delete account (#654)

For a signed-in (registered) account only, under the logout button (§4.4), 8 pt gap. No Stitch art: built from existing tokens.

- Full-width `TextButton.icon`, min height 48, foreground `context.colors.avoidText`; icon `Icons.delete_forever`; label "מחיקת חשבון" (`labelBold`). Id `AppKeys.settingsDeleteAccount`.
- Tap → D-4 (`_dialogs.md`). On "מחיקת החשבון" the button is disabled and reads "מוחקים את החשבון…" with a small progress indicator until the server answers.
- Success, box not ticked: the app goes on as a guest, Settings stays open (the account card shows the guest state) and the toast "החשבון נמחק. פרופיל האלרגיות נשמר במכשיר." appears. Box ticked: the local profile is cleared and Settings pops to onboarding, as a guest logout does.
- Failure: nothing changes (account, session, local profile) and the error toast "מחיקת החשבון נכשלה. החשבון לא נמחק, אפשר לנסות שוב." appears.
- Logic lives in `performAccountDeletion` / `AccountAuth.deleteAccount` (`services/account_auth.dart`), not in the widget.
```

and in §6.4 after `- Logout per §5.6.` add `- Account deletion per §4.6: the server deletes the account; the profile on the device stays unless the user ticks the box in D-4.`

- [ ] **Step 3: `_dialogs.md`** — after the D-3 section's `**Used by:** ...` line and its `---`, add:

```markdown
## D-4 · Account deletion confirmation (#654)

Shown when a signed-in user taps "מחיקת חשבון" in Settings (`settings-profile §4.6`). No Stitch art; same visual conventions.

- **Title:** "למחוק את החשבון?"
- **Body:** "החשבון, כתובת המייל, הפרופיל בשרת, המועדפים והביקורות האישיות יימחקו לצמיתות. מוצרים, תיקונים ותמונות ששלחת יישארו במאגר בלי קישור אליך. פרופיל האלרגיות במכשיר נשמר, אלא אם מסמנים למטה."
- **Checkbox** (leading, starts unticked): "למחוק גם את פרופיל האלרגיות מהמכשיר".
- **Actions:**
  - **"ביטול"** — `TextButton`, foreground `#374151`; nothing is deleted.
  - **"מחיקת החשבון"** — `TextButton`, foreground `#DC2626` (`avoidText`, see Visual conventions). Resolves to the checkbox value; Settings then deletes the account.

**Used by:** `settings-profile §4.6`.

---
```

and in "Visual conventions" change `written in D-1/D-2/D-3 above` to `written in D-1/D-2/D-3/D-4 above`.

- [ ] **Step 4: `index.md` (A6), Settings row only.** Code stays ✓. In the V-Spec cell, replace the text `covered through the real MainContainer by \`settings_same_visit_edits_test.dart\`)` with `covered through the real MainContainer by \`settings_same_visit_edits_test.dart\`; #654: §4.6 "מחיקת חשבון" under the logout button for a signed-in account, D-4 confirmation (\`_dialogs.md\`) with an unticked "clear the profile on this device" box; success → guest + toast (or onboarding when ticked), failure → nothing changes + error toast; covered by \`settings_delete_account_test.dart\`)`. In the V-Art cell, replace `\`settings__*\` goldens regenerated, \`settings__signed_in\` added)` with `\`settings__*\` goldens regenerated, \`settings__signed_in\` added; #654 delete-account button and D-4 have no Stitch art (built from existing tokens, settings-profile §4.6); below the phone fold, so no golden changed)`. Use the Edit tool with those exact strings (each occurs once); change nothing else in the file.

- [ ] **Step 5: Path hygiene**

Run: `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs`
Expected: no output.

- [ ] **Step 6: Commit**

```bash
git -C <repo> add docs/admin/moderation-guide.md docs/superpowers/specs/2026-05-19-stitch-screens/settings-profile.md docs/superpowers/specs/2026-05-19-stitch-screens/_dialogs.md docs/superpowers/specs/2026-05-19-stitch-screens/index.md
git -C <repo> commit -m "docs: account deletion in Settings, D-4 and the moderation guide (#654)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 6: Full verification

- [ ] **Step 1:** Run: `env -C <repo>/app flutter pub get` — Expected: `Got dependencies!`
- [ ] **Step 2:** Run: `env -C <repo>/app flutter analyze lib test` — Expected: `No issues found!`
- [ ] **Step 3:** Run: `env -C <repo>/app flutter test --exclude-tags golden` — Expected: `All other tests passed!` / `All tests passed!` (record the `+N ~M` counts for the PR body).
- [ ] **Step 4:** Run: `env -C <repo>/app flutter test --tags golden` — Expected: all passed (no golden regenerated by this change).

If any fails: superpowers:systematic-debugging, fix in the owning task's files, commit with the same footer, re-run Task 6.

---

### Task 7 (A7): Drift check

- [ ] **Step 1:** Run: `git -C <repo> fetch origin`
- [ ] **Step 2:** Run: `git -C <repo> log origin/master..HEAD --oneline`
Expected: only this branch's commits (plan, Tasks 1, 2, 3, 5, plus any fix commits). If any commit you did not make appears, STOP and return `STOPPED foreign commits on the branch`.

---

### Task 8 (A8): Push and open the PR

- [ ] **Step 1:** Run: `git -C <repo> push -u origin agent/issue-654-delete-account`
- [ ] **Step 2:** Write the PR body to a scratch file outside the repo (Write tool), containing:
  - `Closes #654`
  - **Summary:** the migration and schema.sql (credible_at, the two triggers, `delete_my_account`), the app (Settings button, D-4, `AccountAuth.deleteAccount`, `performAccountDeletion`), the docs.
  - **Decisions:** the eight items of this plan's "Decisions" section.
  - **Verification:** `flutter pub get` OK; `flutter analyze lib test`: No issues found!; `flutter test --exclude-tags golden`: <counts>; `flutter test --tags golden`: all passed, no golden changed; scratch stack (`allergy-detector-654`, 59xxx): all migrations from scratch OK, re-apply OK, parity "<line>", SQL check `OK 1`–`OK 16` (incl. "deleting the proposer keeps the product under review and the correction in open-work", "founder revoke keeps…", "no column in public or auth holds the deleted id or email"), HTTP check `OK 1`–`OK 7`. (Or "DB-level verification not run: <reason>".)
  - **Notes / risks:** hosted DB not migrated; expected rebase conflicts with open PRs: `supabase/schema.sql` (#726, #727, #697 — different regions; keep every block, keep exactly one definition of each function), `app/test/tool/security_definer_grants_test.dart` (#697 edits the allow-lists next to the new `delete_my_account` line: keep both), `app/lib/core/app_keys.dart` (#726, #697: different blocks), `docs/admin/moderation-guide.md` (#727: different sections), `index.md` (#726, #722, #719, #697: other rows only). If #727 merges first, its merge re-runs `sync_product_check_status`, which now also stores `credible_at` — no change needed.
  - Last line: `🤖 Generated with [Claude Code](https://claude.com/claude-code)`
- [ ] **Step 3:** Run: `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-654-delete-account --title "feat(auth): delete my account from inside the app (#654)" --body-file <scratch body file>`
Expected: the PR URL.

---

### Task 9 (A9): Hand back

- [ ] **Step 1:** Run: `gh issue comment 654 --repo Maortz/allergy-detector --body "Implementation in <PR URL>: Settings > מחיקת חשבון, delete_my_account, and credible allergen corrections now stay credible after a deletion or founder revoke (scratch-stack checks in the PR body)."`
- [ ] **Step 2:** Run: `gh issue edit 654 --repo Maortz/allergy-detector --remove-label agent-in-progress`
- [ ] **Step 3:** Run: `git -C <repo> checkout master`

## Risks

- **Same-line conflicts:** `security_definer_grants_test.dart` `_allowList` (#697 moves `current_product_photo_folder` etc. into it; alphabetical neighbours of `delete_my_account`). `supabase/schema.sql` end of file (any PR that also appends there). Both are trivial: keep all lines.
- **Deadlock between a deletion and a vote on the same product by the same account** (the delete holds the auth row, the vote holds the product row and checks the voter's foreign key): Postgres aborts one; a failed deletion changes nothing and the app says so.
- **Auth internals** (`auth.audit_log_entries`, `auth.flow_state`, `auth.refresh_tokens`) exist in the current GoTrue (local stack verified); if a future GoTrue drops one, `delete_my_account` fails cleanly and the schema test still passes — the scratch HTTP check would catch it.
