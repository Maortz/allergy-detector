# Issue #607 — Row level security on `feedback_reports` Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans (if installed) to implement this plan task-by-task, inline, without sub-agents. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** `public.feedback_reports` gets row level security. Any client (the `anon` role, or the anonymous `authenticated` session every install has) may still file a report, but only admins (`public.is_admin()`) may read, change or delete one through the API. E2E Suite D's report cases read the table through the service-role harness client (`E2eDb`) instead of the app's anonymous session.

**Architecture:** One new idempotent migration, mirrored in `supabase/schema.sql` right after the `brands_admin_*` policies (so `public.is_admin()` already exists there). No app code changes: `FeedbackService` inserts without asking for the row back, so the insert needs no select policy; a new unit test pins that. A new offline Dart test (reusing `tool/schema_parity.dart`'s `parseDeclarations`) pins the RLS flag, the four policies and their clauses in both files. `SuiteDDb` becomes an instance class over `E2eDb` (the #434 harness client the issue calls "#508's harness DB client"; it is on master in `app/integration_test/support/harness/e2e_db.dart`), and FDB-03 gains a check that the app's own session reads no report back. Docs follow.

**Tech Stack:** Postgres / Supabase SQL, Flutter 3.47.7 / Dart 3, `flutter_test`, `integration_test`, `supabase_flutter` / `postgrest`.

**Spec / references:** issue #607 (spun off from PR #606's review); `supabase/schema.sql` (`is_admin()`, `brands_admin_*` policies, issue #449); `scripts/e2e/check-schema-parity.sh` + `app/tool/schema_parity.dart`; `app/integration_test/support/suite_d/suite_d_db.dart`; `docs/testing/e2e-suite-d.md` §5; `docs/admin/moderation-guide.md`. No Stitch screen spec applies: no screen's UI or behaviour changes.

## Conventions for this plan

- `<repo>` is the repository root (your checkout). The planning agent already created branch `agent/issue-607-feedback-reports-rls` from `origin/master` (`820b53e`) in `<repo>` and left this plan file untracked on it. Work in `<repo>` on that branch.
- One shell command per tool call: no `&&`, `;` or pipes in the verify commands. Run Flutter as `env -C <repo>/app flutter ...`. Flutter on `PATH` must be 3.47.7 (the orchestrator tells you where the SDK is).
- GitHub: in this environment `gh` works only through `gh api` (REST). `gh issue ...`, `gh pr ...` and GraphQL are refused. `R=Maortz/allergy-detector`.
- Never merge, approve, force-push or push to `master`. Push only with `git -C <repo> push -u origin agent/issue-607-feedback-reports-rls`. Do not touch the hosted Supabase project (the maintainer runs `supabase db push` after merge). Touch no issue other than #607.
- Never write an absolute local path into anything committed or published (plan, code comments, docs, commit message, PR body, issue comment). Write `<repo>` instead.
- Never write a bare `@name` in commit messages, PR body or issue comments.
- Commit trailer, exactly: `Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>`.

## Global Constraints (decided, do not re-open)

- Policies (names, roles and clauses are fixed; the tests pin them):
  - `feedback_reports_public_insert`: `for insert to anon, authenticated with check (true)` (issue #607 step 1, first option; PR #606 is not merged, so there is no `image_path` check to keep on master).
  - `feedback_reports_admin_select`: `for select using (public.is_admin())`
  - `feedback_reports_admin_update`: `for update using (public.is_admin()) with check (public.is_admin())`
  - `feedback_reports_admin_delete`: `for delete using (public.is_admin())`
  - No other policy on `feedback_reports` (policies are OR-ed; a stray permissive select would undo the fix).
- Migration file: `supabase/migrations/20261223100000_enable_feedback_reports_rls.sql` (sorts after PR #606's `20261223000000_add_report_images.sql`). Idempotent: `drop policy if exists` before each `create policy`.
- `schema.sql`: do **not** touch the `create table feedback_reports` block (PR #606 edits it) or the end of the file (PR #606 appends there). Insert the new block directly after `create policy "brands_admin_delete" ...`.
- No change to `app/lib/` (PR #606 rewrites `feedback_service.dart`). No change to `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` (no screen changes; PRs #604 and #606 edit it).
- Staff-level standards: business logic stays out of widgets (none touched here), idiomatic Dart, `final class` + const-able fields, `dispose()` for the harness client, no hard-coded secrets. Hebrew RTL UI is untouched.

## File Structure

| File | Change |
|---|---|
| `app/test/tool/feedback_reports_rls_schema_test.dart` | **New.** Offline pins for the RLS flag, the four policies, their clauses, order in `schema.sql`, migration idempotency, and that every `feedback_reports` RLS object in `schema.sql` is declared by some migration |
| `app/test/unit/services/feedback_service_test.dart` | Add one test: the insert does not send `Prefer: return=representation` |
| `supabase/migrations/20261223100000_enable_feedback_reports_rls.sql` | **New.** Enable RLS + four policies |
| `supabase/schema.sql` | New "Product reports RLS (issue #607)" block after `brands_admin_delete` |
| `app/integration_test/support/suite_d/suite_d_db.dart` | `SuiteDDb` reads through `E2eDb` (service role); new `rowsVisibleToApp` |
| `app/integration_test/suite_d_test.dart` | Group-level `E2eDb` open/demote/dispose in "Product report"; `reports.feedbackRows`; FDB-03 RLS check; header note |
| `docs/testing/e2e-suite-d.md` | §5 and the file table: harness client, RLS |
| `docs/testing/e2e-runner.md` | Name Suite D's report cases next to `suite_c_test` as key users |
| `scripts/e2e/run.sh` | The no-key note names Suite D's report cases too |
| `docs/admin/moderation-guide.md` | One "Access" line under "Viewing Feedback Reports" |
| `docs/superpowers/plans/2026-12-23-issue-607-feedback-reports-rls.md` | This plan (commit it with the change) |

## Risks

1. **PR #606 conflicts (expected).** #606 (report image storage, open, not merged) also changes:
   - `app/integration_test/support/suite_d/suite_d_db.dart` header comment, the same lines this plan rewrites → **certain textual conflict** for whichever PR rebases second. Resolution: keep this PR's service-role reader, and keep #606's rule "never `select('*')`; select explicit columns" (this plan's reader already selects `product_id, type, message`).
   - `supabase/schema.sql`: #606 edits the `feedback_reports` table block and appends at the end of the file. This plan inserts in the middle (after `brands_admin_delete`), so no textual conflict is expected.
   - `docs/admin/moderation-guide.md`: #606 inserts after "2. Review the `type` ..." and later; this plan inserts after "3. Sort by `submitted_at` ...", with unchanged lines in between, so no textual conflict is expected.
   - Semantics: #606's column grant (`revoke select ... grant select (id, product_id, type, message, submitted_at, resolved)`) and its `guard_feedback_reports_image_path` trigger are independent of RLS and stay valid. Its comments ("feedback_reports has no row level security yet (issue #607)") become stale once both land. Do not edit #606's files here. Name this in the PR body.
   - Migration order: this file sorts after #606's. If this PR merges **first**, #606's migration becomes older than an applied one and `supabase db push` on the hosted DB needs `--include-all`. Say so in the PR body.
2. **No local Supabase.** This environment has no Docker daemon and no Supabase CLI, so `scripts/e2e/check-schema-parity.sh` and E2E Suite D cannot run here. The offline test in Task 1 checks the same declarations parity checks (RLS flag + policies) between `schema.sql` and the migrations; the real parity check and Suite D run in the E2E workflow (`.github/workflows/e2e.yml`: nightly on master, or on this PR when the maintainer adds `run-e2e`). Say so in the PR body. Do not add labels yourself.
3. **Suite D now needs the harness key for its report group.** With `--external-backend` and no `E2E_SERVICE_ROLE_KEY`, the "Product report" group's `setUpAll` fails fast with `E2E: E2E_SERVICE_ROLE_KEY missing …` (FDB-01..04). Default `run.sh` mode and CI always pass the key. Documented in Task 6.
4. **Hosted DB.** Until the maintainer applies the migration, production is unchanged. The app keeps working after it is applied because it never reads `feedback_reports` (only `FeedbackService.submitFeedback` inserts, without `.select()`). Moderators triage in the dashboard, which bypasses RLS.

---

## Task 1: Offline pins for the RLS migration and schema (TDD red)

**Files:**
- Create: `app/test/tool/feedback_reports_rls_schema_test.dart`

- [ ] **Step 1: Write the failing test**

Create `app/test/tool/feedback_reports_rls_schema_test.dart` with exactly:

```dart
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/schema_parity.dart';

// `flutter test` runs from app/, so the repo's supabase/ is one level up.
const _schemaPath = '../supabase/schema.sql';
const _migrationsDir = '../supabase/migrations';
const _migrationPath =
    '$_migrationsDir/20261223100000_enable_feedback_reports_rls.sql';

/// The #607 policies on `feedback_reports`, each with the clauses it must
/// carry (comments stripped, whitespace collapsed, lower case).
const _policies = {
  'feedback_reports_public_insert':
      'for insert to anon, authenticated with check (true)',
  'feedback_reports_admin_select': 'for select using (public.is_admin())',
  'feedback_reports_admin_update':
      'for update using (public.is_admin()) with check (public.is_admin())',
  'feedback_reports_admin_delete': 'for delete using (public.is_admin())',
};

final _expectedKeys = {
  'rls|feedback_reports',
  for (final name in _policies.keys) 'policy|feedback_reports|$name',
};

String _read(String path) => File(path).readAsStringSync();

/// The `feedback_reports` RLS flag and policies [sql] declares, in the
/// schema-parity key shape (`rls|<table>`, `policy|<table>|<name>`).
Set<String> _rlsKeys(String sql) => parseDeclarations(sql)
    .where((key) =>
        key == 'rls|feedback_reports' ||
        key.startsWith('policy|feedback_reports|'))
    .toSet();

/// [sql] without comments, whitespace collapsed to one space, lower case.
String _code(String sql) => sql
    .replaceAll(RegExp(r'/\*[\s\S]*?\*/'), ' ')
    .replaceAll(RegExp(r'--[^\n]*'), '')
    .replaceAll(RegExp(r'\s+'), ' ')
    .toLowerCase();

/// The normalised `create policy "<name>" on ... ;` statement in [sql].
String _policyStatement(String sql, String name) {
  final match = RegExp(
    'create policy "$name" on (?:public\\.)?feedback_reports [^;]*;',
  ).firstMatch(_code(sql));
  if (match == null) throw StateError('no `create policy "$name"` found');
  return match.group(0)!;
}

void main() {
  group('feedback_reports RLS (#607)', () {
    test('schema.sql enables RLS and declares exactly the four policies', () {
      expect(_rlsKeys(_read(_schemaPath)), _expectedKeys);
    });

    test('the #607 migration declares the same RLS flag and policies', () {
      expect(_rlsKeys(_read(_migrationPath)), _expectedKeys);
    });

    test('every feedback_reports RLS object in schema.sql is declared by a '
        'migration (the offline half of check-schema-parity.sh)', () {
      final migrated = <String>{
        for (final file in Directory(_migrationsDir)
            .listSync()
            .whereType<File>()
            .where((f) => f.path.endsWith('.sql')))
          ..._rlsKeys(file.readAsStringSync()),
      };
      expect(migrated, containsAll(_rlsKeys(_read(_schemaPath))));
    });

    for (final MapEntry(key: name, value: clauses) in _policies.entries) {
      test('$name carries `$clauses` in schema.sql and the migration', () {
        expect(_policyStatement(_read(_schemaPath), name), contains(clauses));
        expect(
            _policyStatement(_read(_migrationPath), name), contains(clauses));
      });
    }

    test('schema.sql creates the policies after public.is_admin()', () {
      final code = _code(_read(_schemaPath));
      final isAdmin =
          code.indexOf('create or replace function public.is_admin()');
      expect(isAdmin, isNonNegative);
      for (final name in _policies.keys) {
        expect(code.indexOf('create policy "$name"'), greaterThan(isAdmin),
            reason: name);
      }
    });

    test('the migration can be re-run: each policy is dropped if it exists '
        'before it is created', () {
      final code = _code(_read(_migrationPath));
      for (final name in _policies.keys) {
        final drop = code.indexOf(
            'drop policy if exists "$name" on public.feedback_reports;');
        expect(drop, isNonNegative, reason: name);
        expect(code.indexOf('create policy "$name"'), greaterThan(drop),
            reason: name);
      }
    });
  });
}
```

- [ ] **Step 2: Run it and confirm it fails**

Run: `env -C <repo>/app flutter test test/tool/feedback_reports_rls_schema_test.dart`
Expected: FAIL. The schema test reports an empty set instead of the five keys; the migration, policy-clause and re-run tests fail with `PathNotFoundException` (the migration does not exist yet) or `StateError: no create policy ...`. The "declared by a migration" test passes (nothing to check yet); that is expected.

## Task 2: Pin that the report insert never asks for the row back

RLS gives client roles no select on `feedback_reports`. An insert with `Prefer: return=representation` (what `.insert(...).select()` sends) would then fail with 42501, so pin the current behaviour.

**Files:**
- Modify: `app/test/unit/services/feedback_service_test.dart` (inside `group('FeedbackService (#509)', ...)`, after the `'submitFeedback inserts one feedback_reports row with the spec key'` test)

- [ ] **Step 1: Add the test**

Insert after the closing `});` of the `'submitFeedback inserts one feedback_reports row with the spec key'` test:

```dart

    test('submitFeedback does not ask for the stored row back: client roles '
        'cannot select feedback_reports (#607)', () async {
      final httpClient = _RecordingHttpClient();

      await _serviceWith(httpClient).submitFeedback(
        productId: 'p1',
        type: 'other',
        message: '',
      );

      final prefer = httpClient.requests.single.headers['Prefer'] ?? '';
      expect(prefer, isNot(contains('return=representation')));
    });
```

- [ ] **Step 2: Run it**

Run: `env -C <repo>/app flutter test test/unit/services/feedback_service_test.dart`
Expected: PASS (all 4 tests). This test is a regression pin: today's code already behaves correctly.

- [ ] **Step 3: Prove the pin can fail, then revert**

Temporarily change `app/lib/services/feedback_service.dart` line `    });` that closes the `.insert({...})` map to `    }).select('id');`.
Run: `env -C <repo>/app flutter test test/unit/services/feedback_service_test.dart`
Expected: the new test FAILS (the request carries `return=representation`, or the empty recorded body fails to parse).
Revert: `git -C <repo> checkout -- app/lib/services/feedback_service.dart`
Run: `git -C <repo> status --short app/lib`
Expected: no output (no change left in `app/lib/`).

## Task 3: The migration (TDD green, part 1)

**Files:**
- Create: `supabase/migrations/20261223100000_enable_feedback_reports_rls.sql`

- [ ] **Step 1: Write the migration**

Create `supabase/migrations/20261223100000_enable_feedback_reports_rls.sql` with exactly:

```sql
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
```

- [ ] **Step 2: Run the test**

Run: `env -C <repo>/app flutter test test/tool/feedback_reports_rls_schema_test.dart`
Expected: the migration test and the re-run test PASS; the schema test, the four policy-clause tests (schema half) and the `is_admin()` order test still FAIL. The "declared by a migration" test passes.

## Task 4: Mirror it in `schema.sql` (TDD green, part 2)

**Files:**
- Modify: `supabase/schema.sql` (directly after the `brands_admin_delete` policy, before the `-- Anonymous user retention policy (issue #172).` banner)

- [ ] **Step 1: Insert the block**

Replace this exact text in `supabase/schema.sql`:

```sql
create policy "brands_admin_delete" on brands
  for delete using (public.is_admin());
```

with:

```sql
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
```

- [ ] **Step 2: Run the new test**

Run: `env -C <repo>/app flutter test test/tool/feedback_reports_rls_schema_test.dart`
Expected: PASS (all 9 tests).

- [ ] **Step 3: Run the neighbouring schema tests**

Run: `env -C <repo>/app flutter test test/tool/schema_parity_test.dart test/tool/feedback_type_schema_test.dart test/tool/brands_schema_columns_test.dart`
Expected: PASS.

- [ ] **Step 4: Commit**

```
git -C <repo> add app/test/tool/feedback_reports_rls_schema_test.dart app/test/unit/services/feedback_service_test.dart supabase/migrations/20261223100000_enable_feedback_reports_rls.sql supabase/schema.sql
```
```
git -C <repo> commit -m "fix(db): row level security on feedback_reports (#607)" -m "Enable RLS on public.feedback_reports. Any client may still insert a report; only admins (public.is_admin()) may select, update or delete. New idempotent migration 20261223100000_enable_feedback_reports_rls.sql, mirrored in supabase/schema.sql after the brands_admin_* policies. Offline tests pin the flag, the four policies and their clauses, and that the report insert never asks for the row back." -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"
```

## Task 5: E2E Suite D reads reports with the service-role harness client

**Files:**
- Modify: `app/integration_test/support/suite_d/suite_d_db.dart` (whole file)
- Modify: `app/integration_test/suite_d_test.dart` (header item 2, imports, "Product report" group)

- [ ] **Step 1: Rewrite `suite_d_db.dart`**

Replace the whole content of `app/integration_test/support/suite_d/suite_d_db.dart` with:

```dart
// Suite D (#435) database access for the product-report cases (FDB-02..04,
// report-issue.md §5.5 / §7.2): reads, FDB-03's positive-control write, and
// FDB-03's row level security check (#607).
//
// `feedback_reports` has row level security (#607): any client may insert a
// report, but only admins may read one. So [SuiteDDb.feedbackRows] reads with
// the service-role harness client ([E2eDb], #434), which bypasses RLS and
// does not go through `E2eBackend.network`. Select explicit columns, never
// `*`. FDB-03's positive-control write still goes through the app's own
// [FeedbackService], the path a user's report takes. Callers compare counts
// before and after (deltas), so a DB that was not reset between runs still
// passes.
import 'package:app/services/feedback_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../harness/e2e_db.dart';

/// Suite D's `feedback_reports` access. Harness code only.
final class SuiteDDb {
  SuiteDDb(this._db);

  final E2eDb _db;

  /// Stores one `other` report for [productId] through the app's own
  /// [FeedbackService]: FDB-03's positive control, which shows that
  /// [feedbackRows] sees a stored row.
  static Future<void> insertControlRow(String productId, String message) =>
      FeedbackService(Supabase.instance.client).submitFeedback(
        productId: productId,
        type: 'other',
        message: message,
      );

  /// The rows of [productId] that the app's own anonymous session can read.
  /// Row level security (#607) leaves a non-admin session none.
  static Future<List<Map<String, dynamic>>> rowsVisibleToApp(
    String productId,
  ) async {
    final rows = await Supabase.instance.client
        .from('feedback_reports')
        .select('id')
        .eq('product_id', productId);
    return List<Map<String, dynamic>>.from(rows);
  }

  /// The `feedback_reports` rows for [productId] (`product_id, type, message`),
  /// read with the service-role client.
  Future<List<Map<String, dynamic>>> feedbackRows(String productId) async {
    final rows = await _db.client
        .from('feedback_reports')
        .select('product_id, type, message')
        .eq('product_id', productId);
    return List<Map<String, dynamic>>.from(rows);
  }
}
```

- [ ] **Step 2: Header note in `suite_d_test.dart`**

Replace this exact text:

```dart
//    report cases write `feedback_reports` rows, so they assert deltas, never
//    absolute counts, and a re-run on a DB that was not reset still passes.
```

with:

```dart
//    report cases write `feedback_reports` rows, so they assert deltas, never
//    absolute counts, and a re-run on a DB that was not reset still passes.
//    They read those rows with the service-role harness client (`E2eDb`):
//    row level security (#607) hides reports from the app's own session.
```

- [ ] **Step 3: Import the harness client**

Replace this exact text:

```dart
import 'support/harness/e2e_backend.dart';
import 'support/harness/e2e_screenshots.dart';
```

with:

```dart
import 'support/harness/e2e_backend.dart';
import 'support/harness/e2e_db.dart';
import 'support/harness/e2e_screenshots.dart';
```

- [ ] **Step 4: Open, demote and dispose the harness client in the "Product report" group**

Replace this exact text:

```dart
    // filter hides Avoid from lists. The FDB cases assert the report flow only.
    const product = E2eProducts.containsPeanut;
```

with:

```dart
    // filter hides Avoid from lists. The FDB cases assert the report flow only.
    const product = E2eProducts.containsPeanut;

    // Only admins may read reports (#607), so the cases read feedback_reports
    // with the service-role harness client. It needs the E2E_SERVICE_ROLE_KEY
    // define that scripts/e2e/run.sh passes (docs/testing/e2e-runner.md).
    late E2eDb db;
    late SuiteDDb reports;

    setUpAll(() async {
      db = E2eDb.open();
      reports = SuiteDDb(db);
      // An admin session could read reports; FDB-03's RLS check needs a
      // plain one.
      await db.setAdmin(await E2eDb.appUid(), isAdmin: false);
    });
    tearDownAll(() => db.dispose());
```

- [ ] **Step 5: Read through the instance**

Run: `sed -i 's/SuiteDDb\.feedbackRows(/reports.feedbackRows(/g' <repo>/app/integration_test/suite_d_test.dart`
Run: `grep -c "reports.feedbackRows(" <repo>/app/integration_test/suite_d_test.dart`
Expected: `7`
Run: `grep -c "SuiteDDb.feedbackRows" <repo>/app/integration_test/suite_d_test.dart`
Expected: `0` (exit code 1 is fine here)

- [ ] **Step 6: FDB-03 checks that the app's session reads no report**

Replace this exact text:

```dart
      final before = await reports.feedbackRows(product.id);
      expect(before, hasLength(control + 1));
```

with:

```dart
      final before = await reports.feedbackRows(product.id);
      expect(before, hasLength(control + 1));
      // #607: the app's anonymous session stored that row but cannot read
      // any report back.
      expect(await SuiteDDb.rowsVisibleToApp(product.id), isEmpty);
```

- [ ] **Step 7: Analyze the integration tests**

Run: `env -C <repo>/app flutter analyze integration_test`
Expected: `No issues found!`

Suite D itself cannot run here (no Docker daemon, no Supabase CLI). It runs in the E2E workflow; see Risks 2.

- [ ] **Step 8: Commit**

```
git -C <repo> add app/integration_test/support/suite_d/suite_d_db.dart app/integration_test/suite_d_test.dart
```
```
git -C <repo> commit -m "test(e2e): Suite D reads feedback_reports with the harness client (#607)" -m "Row level security leaves the app's anonymous session no read access to feedback_reports, so SuiteDDb.feedbackRows now reads with the service-role E2eDb client (#434), opened, demoted and disposed by the Product report group. FDB-03 also checks that the app's own session reads no report back." -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"
```

## Task 6: Docs and the runner note

**Files:**
- Modify: `docs/testing/e2e-suite-d.md` (file table row, §5)
- Modify: `docs/testing/e2e-runner.md` (lines about who needs the key)
- Modify: `scripts/e2e/run.sh` (the no-key note)
- Modify: `docs/admin/moderation-guide.md` ("Viewing Feedback Reports")

- [ ] **Step 1: `e2e-suite-d.md` file table**

Replace this exact text:

```
| `integration_test/support/suite_d/suite_d_db.dart` | `SuiteDDb.feedbackRows` and FDB-03's `insertControlRow` (the app's anonymous client) |
```

with:

```
| `integration_test/support/suite_d/suite_d_db.dart` | `SuiteDDb.feedbackRows` (service-role `E2eDb`), FDB-03's `insertControlRow` and `rowsVisibleToApp` (the app's anonymous client) |
```

- [ ] **Step 2: `e2e-suite-d.md` §5**

Replace the whole paragraph that starts with ``SuiteDDb.feedbackRows` reads `feedback_reports` through `Supabase.instance.client`: `` (the only paragraph under `## 5. Database access`) with:

```
`feedback_reports` has row level security (#607): any client may file a report, but only admins may read, change or delete one. So `SuiteDDb.feedbackRows` reads it with the service-role harness client (`E2eDb`, #434), which bypasses RLS and does not go through `E2eBackend.network`. The "Product report" group opens that client in `setUpAll`, demotes the app's anonymous user (`profiles.is_admin = false`) and disposes the client in `tearDownAll`. It needs the `E2E_SERVICE_ROLE_KEY` define that `scripts/e2e/run.sh` passes; with `--external-backend`, export the key first (see [e2e-runner.md](e2e-runner.md#the-service-role-key-harness-only)), or FDB-01..04 fail with `E2E: E2E_SERVICE_ROLE_KEY missing …`. FDB-03's positive control still inserts through the app's `FeedbackService`, and then checks that the app's own session reads no report back (`SuiteDDb.rowsVisibleToApp`). The report cases compare row counts before and after (deltas), never absolute counts, so a re-run on a stack that was not reset still passes.
```

Also update the FDB-03 row of the case table. Replace this exact text:

```
A positive control first stores one `other` row through the app's `FeedbackService` and checks that `SuiteDDb.feedbackRows` sees it, so the "no row" check can fail | run |
```

with:

```
A positive control first stores one `other` row through the app's `FeedbackService` and checks that `SuiteDDb.feedbackRows` sees it, so the "no row" check can fail, and that the app's own session cannot read it (RLS, #607) | run |
```

- [ ] **Step 3: `e2e-runner.md`**

Replace this exact text:

```
Today that is `suite_c_test`, through `E2eDb`.
```

with:

```
Today that is `suite_c_test` and Suite D's product-report cases (`suite_d_test`, FDB-01..04, #607), through `E2eDb`.
```

Replace this exact text:

```
To run `suite_c_test` there too, export `E2E_SERVICE_ROLE_KEY` first
```

with:

```
To run `suite_c_test` and Suite D's report cases there too, export `E2E_SERVICE_ROLE_KEY` first
```

Replace this exact text:

```
the local stack's service-role key for harness code (`suite_c_test`).
```

with:

```
the local stack's service-role key for harness code (`suite_c_test`, Suite D's report cases).
```

Run: `grep -n "suite_c_test" <repo>/docs/testing/e2e-runner.md`
Expected: the three edited lines read as above; no other line claims `suite_c_test` is the only key user.

- [ ] **Step 4: `run.sh` note**

Replace this exact text in `scripts/e2e/run.sh`:

```
suites that use the harness service-role client (suite_c_test) fail with
```

with:

```
suites that use the harness service-role client (suite_c_test, suite_d_test's report cases) fail with
```

Run: `env -C <repo>/app flutter test test/tool/e2e_runner_script_test.dart`
Expected: PASS (the test matches only the note's prefix `e2e: E2E_SERVICE_ROLE_KEY is not set`).

- [ ] **Step 5: Moderation guide**

Replace this exact text in `docs/admin/moderation-guide.md`:

```
3. Sort by `submitted_at` to see newest first
```

with:

```
3. Sort by `submitted_at` to see newest first

Access: `feedback_reports` has row level security (issue #607). The app can file reports but cannot read, change or delete them; through the API only admins (`profiles.is_admin`) can. The dashboard's Table Editor and SQL editor bypass RLS, so triage here works as before.
```

- [ ] **Step 6: Commit**

```
git -C <repo> add docs/testing/e2e-suite-d.md docs/testing/e2e-runner.md scripts/e2e/run.sh docs/admin/moderation-guide.md
```
```
git -C <repo> commit -m "docs: feedback_reports RLS in the Suite D, runner and moderation docs (#607)" -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"
```

## Task 7: Full verification

One command per call.

- [ ] **Step 1:** `env -C <repo>/app flutter pub get` → exit 0.
- [ ] **Step 2:** `env -C <repo>/app flutter analyze lib test` → `No issues found!`
- [ ] **Step 3:** `env -C <repo>/app flutter analyze` (whole package, as CI runs it: also `integration_test/` and `tool/`) → `No issues found!`
- [ ] **Step 4:** `env -C <repo>/app flutter test` → all green. If only `golden`-tagged tests fail, check whether they fail the same way on `origin/master` (this change touches no widget); if so, record that, run `env -C <repo>/app flutter test --exclude-tags golden` (CI's blocking step) and report both results in the PR body. Any other failure: fix within this plan's scope or stop as the skill says.
- [ ] **Step 5:** `env -C <repo>/app flutter test test/tool/feedback_reports_rls_schema_test.dart` → 9 tests pass (record the count for the PR body).
- [ ] **Step 6: Schema parity.** Run: `command -v supabase`. If it prints a path **and** `docker info` succeeds, run `<repo>/scripts/e2e/supabase-up.sh` (point `SUPABASE_WORKDIR` at a scratch copy if a shared stack is up) then `<repo>/scripts/e2e/check-schema-parity.sh` and expect `OK`. Otherwise (the planning environment had a Docker client but no daemon, and no Supabase CLI) record "parity check not run locally: no Docker daemon / Supabase CLI; left to the E2E workflow" for the PR body.

## A6: Spec index

No screen's UI or behaviour changes (no `app/lib/` edits), so `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` is **not** edited (PRs #604 and #606 also edit it). Say so in the PR body.

## Path hygiene check

- [ ] Run: `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs`
Expected: no output.
- [ ] Run: `git -C <repo> grep -n -e "/hom[e]/" -e "/roo[t]/" -- app/integration_test app/test/tool supabase scripts/e2e/run.sh`
Expected: no output.

## Commit the plan

- [ ] `git -C <repo> add docs/superpowers/plans/2026-12-23-issue-607-feedback-reports-rls.md`
- [ ] `git -C <repo> commit -m "docs(plan): issue #607 feedback_reports RLS" -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"`

## A7: Drift check

- [ ] `git -C <repo> fetch origin`
- [ ] `git -C <repo> log origin/master..HEAD --oneline`
Expected: exactly this branch's four commits (Tasks 4, 5, 6 and the plan). Any other commit → release the claim (A9's release command) and return `STOPPED foreign commits on the branch`.
- [ ] `git -C <repo> log HEAD..origin/master --oneline -- supabase app/integration_test/suite_d_test.dart app/integration_test/support/suite_d docs/admin/moderation-guide.md docs/testing scripts/e2e/run.sh`
If this prints commits (for example PR #606 merged meanwhile), rebase: `git -C <repo> rebase origin/master`, resolve as Risks 1 says, then re-run Task 7 Steps 2–5. Never force-push (the branch is not pushed yet, so a rebase before the first push is safe).

## A8: Push and open the PR

- [ ] `git -C <repo> push -u origin agent/issue-607-feedback-reports-rls`
- [ ] Write the PR body to a temp file outside the repo (for example `mktemp`), with this content, filling the bracketed results from Task 7 (no absolute paths, no bare `@name`):

```
Closes #607

## Summary
- **Row level security on `feedback_reports`.** New idempotent migration `supabase/migrations/20261223100000_enable_feedback_reports_rls.sql`, mirrored in `supabase/schema.sql` after the `brands_admin_*` policies:
  - `feedback_reports_public_insert`: `for insert to anon, authenticated with check (true)`; the app can still file reports.
  - `feedback_reports_admin_select` / `_admin_update` / `_admin_delete`: `public.is_admin()` only, like `brands_admin_*`.
  - Anyone with the anon key can no longer read, rewrite or delete reports. The service role and the dashboard bypass RLS, so moderation is unchanged.
- **No app code change.** `FeedbackService` inserts without asking for the row back, so the insert needs no select policy; a new unit test pins that (no `Prefer: return=representation`).
- **E2E Suite D** (`app/integration_test/support/suite_d/suite_d_db.dart`, `suite_d_test.dart`): the report cases read `feedback_reports` with the service-role harness client `E2eDb` (#434; the issue's "#508 harness DB client"). The "Product report" group opens it, demotes the app's anonymous user and disposes it. FDB-03 now also checks that the app's own session reads no report back.
- **Tests:** `app/test/tool/feedback_reports_rls_schema_test.dart` pins the RLS flag, the four policies and their clauses in `schema.sql` and the migration, their order after `is_admin()`, the migration's re-runnability, and that every `feedback_reports` RLS object in `schema.sql` is declared by a migration (the offline half of `check-schema-parity.sh`).
- **Docs:** `docs/testing/e2e-suite-d.md`, `docs/testing/e2e-runner.md`, the `scripts/e2e/run.sh` no-key note, `docs/admin/moderation-guide.md`.
- No screen changes, so `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` is unchanged and no golden is regenerated.

## Verification
- `flutter analyze lib test`: [result]
- `flutter analyze` (whole package): [result]
- `flutter test`: [result, with counts; golden note if any]
- `flutter test test/tool/feedback_reports_rls_schema_test.dart`: [9 passed]
- `scripts/e2e/check-schema-parity.sh` and E2E Suite D: [not run locally: the agent environment has no Docker daemon or Supabase CLI. Both run in the E2E workflow (nightly on master, or here with the `run-e2e` label).] (or the real result if Task 7 Step 6 ran them)

## After merge (maintainer)
- Apply the migration to the hosted DB: `supabase db push`.
- PR #606 (report image storage) overlaps: it rewrites the header of `suite_d_db.dart` (expected conflict; keep the harness reader and the explicit column list), and its comments saying `feedback_reports` has no RLS (#607) become stale. Its column grant and `image_path` guard trigger stay valid under RLS. If this PR merges first, #606's migration (`20261223000000`) is older than this one, so `supabase db push` needs `--include-all`.
- With `--external-backend`, Suite D's report cases now need `E2E_SERVICE_ROLE_KEY`, like `suite_c_test`.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
```

- [ ] Create the PR (REST):
`gh api -X POST repos/Maortz/allergy-detector/pulls -f title="fix(db): row level security on feedback_reports (#607)" -f head=agent/issue-607-feedback-reports-rls -f base=master -F body=@<body-file> --jq .html_url`
Record the printed URL.

## A9: Comment on the issue and release the claim

- [ ] `gh api -X POST repos/Maortz/allergy-detector/issues/607/comments -f body="PR opened: <PR URL>. It enables RLS on feedback_reports (insert open to anon/authenticated; select, update and delete admin-only via public.is_admin()) and moves E2E Suite D's report reads to the service-role harness client. The hosted DB needs supabase db push after merge."`
- [ ] `gh api -X DELETE repos/Maortz/allergy-detector/issues/607/labels/agent-in-progress`
- [ ] Return `PR_OPENED <PR URL>`.

**Early exit at any point:** release the claim with `gh api -X DELETE repos/Maortz/allergy-detector/issues/607/labels/agent-in-progress`, then return `STOPPED <reason>` or `FAILED <reason>` as the skill says (for a red verify that cannot be fixed, first comment the failing output on issue #607 with `gh api -X POST repos/Maortz/allergy-detector/issues/607/comments -f body=...`).
