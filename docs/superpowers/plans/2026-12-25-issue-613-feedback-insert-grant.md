# Issue #613: feedback_reports insert column grant Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.
>
> **Pipeline execution agent:** execute inline, task by task, in order; do not spawn sub-agents. `<repo>` stands for the repository root (your checkout). Substitute your real path when you run a command, but never write it into anything committed or published (plan, migration, PR body, issue comment). Run ONE shell command per tool call: no `&&`, `;` or `|` chaining of separate commands (a SQL string passed to `psql -c` may contain `;`).

**Goal:** a client holding the public anon key can file a product report but can no longer set `id`, `submitted_at` or `resolved` on it.

**Architecture:** DB-only change. RLS cannot restrict columns, so (as for `products`, `grant update (verified)`) a new idempotent migration revokes the table-wide `INSERT` privilege from `anon` and `authenticated` and grants `INSERT` on the four columns the app sends: `product_id`, `type`, `message`, `image_path` (`image_path` exists since PR #606 / #582; its `guard_feedback_reports_image_path` trigger keeps validating the value). The same two statements are mirrored in `supabase/schema.sql` inside the #607 block. The `feedback_reports_public_insert` policy (`with check (true)`) stays as it is. No Dart `lib/` change.

**Tech Stack:** Postgres / Supabase (migrations, column privileges), Dart `flutter_test` schema tests under `app/test/tool/`, Supabase CLI scratch stack for DB-level verification.

**Spec:** GitHub issue #613 (body is the spec; no comments). Background: `supabase/migrations/20261223100000_enable_feedback_reports_rls.sql` (#607, "Known gap, ported to #613"), PR #611 (verification pattern), `app/lib/services/feedback_service.dart` (the insert payload).

**Branch:** `agent/issue-613-feedback-insert-grant` is already created from up-to-date `master` (A3 done). Execution starts at Task 1. This plan file is **not committed yet**: the execution agent commits it in Task 1 together with the change.

## Global Constraints

- New migration file name, exactly: `supabase/migrations/20261225000000_restrict_feedback_reports_insert_columns.sql`. It sorts after every migration on master (newest: `20261223220000_...`) and after both migrations of open PR #622 (`20261223210000_...`, `20261224000000_...`), and after `20261223000000_add_report_images.sql`, which adds `image_path`.
- Granted columns, in this order: `product_id, type, message, image_path`. Grantees: `anon, authenticated`. Never touch `service_role` (seed-e2e, admin scripts and the E2E harness use it).
- Migration must be idempotent (re-runnable in the SQL Editor): `revoke insert` (which also drops any column-level insert grants) followed by `grant insert (...)`.
- Do not edit already-applied migrations (`20261223100000_enable_feedback_reports_rls.sql` keeps its "Known gap" comment; the new migration's header says the gap is closed).
- Hard-coded Hebrew UI / RTL, theme tokens, widget/business-logic separation: no UI is touched by this issue, so nothing to apply; do not add any UI change.
- No absolute local paths in committed or published text. Before the PR: `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs` prints nothing.
- Hosted DB: do **not** push the migration. The maintainer runs `supabase db push` after merge (say so in the PR body).

## Review Focus

1. **The app's own insert after the revoke** (app-shaped payload `product_id, type, message`, and with `image_path`): must still succeed as `anon` and `authenticated`, including over PostgREST with the app's `Prefer` header (no `return=representation`). Pinned by Task 2 Steps 6, 7 and 9 (SQL + REST on a scratch stack) and by Suite D FDB-02..04 via the `run-e2e` label (Task 4).
2. **A later migration or schema edit re-granting table-wide insert** (`grant all` / `grant insert on feedback_reports`) silently reopens the hole. Pinned by the Task 1 test `no schema file grants table-wide insert on feedback_reports`.
3. **A column added to `feedback_reports` later**: it must not become client-insertable by default, and the test must force a decision. Pinned by Task 1 test `only id, submitted_at and resolved are withheld from client inserts` (it parses the `create table` column list, so a new column fails it until the grant or the test is updated).
4. **Re-running the migration** (SQL Editor, `db push` after a partial apply): must not fail or widen the grant. Pinned by Task 2 Step 4 (re-apply on scratch stack) and the Task 1 test that checks `revoke` precedes `grant`.
5. **Ordering in `schema.sql`** (fresh install via the SQL Editor): the grant must run after the table exists and next to the #607 policies. Pinned by Task 1 test `schema.sql restricts client inserts inside the #607 block`.

---

### Task 1: Column-level insert grant (test, migration, schema.sql, docs)

**Files:**
- Modify: `app/test/tool/feedback_reports_rls_schema_test.dart` (add constants after `_migrationPath`, a helper after `_policyStatement`, and a second `group` after the `#607` group inside `main`)
- Create: `supabase/migrations/20261225000000_restrict_feedback_reports_insert_columns.sql`
- Modify: `supabase/schema.sql` (insert after line 565, the end of `create policy "feedback_reports_admin_delete"`; before the `-- Anonymous user retention policy (issue #172)` banner)
- Modify: `docs/admin/moderation-guide.md:14` (the "Access:" paragraph)
- Add: `docs/superpowers/plans/2026-12-25-issue-613-feedback-insert-grant.md` (this plan)

**Interfaces:**
- Consumes: existing helpers in the test file: `_read(String path)`, `_code(String sql)` (comments stripped, whitespace collapsed to one space, lower case), `_schemaPath`, `_migrationsDir`.
- Produces: nothing used by later code tasks; Task 2 applies the migration file by name.

- [ ] **Step 1: Write the failing tests**

In `app/test/tool/feedback_reports_rls_schema_test.dart` add, after `_migrationPath`:

```dart
const _insertMigrationPath = '$_migrationsDir/'
    '20261225000000_restrict_feedback_reports_insert_columns.sql';

/// The columns a client may set when filing a report (#613): exactly what
/// FeedbackService sends. Every other column keeps its default.
const _clientInsertColumns = {'product_id', 'type', 'message', 'image_path'};

/// The #613 grant, normalised by [_code].
const _insertGrant =
    'revoke insert on public.feedback_reports from anon, authenticated; '
    'grant insert (product_id, type, message, image_path) '
    'on public.feedback_reports to anon, authenticated;';
```

Add a helper after `_policyStatement`:

```dart
/// The column names of `create table feedback_reports (...)` in [sql].
List<String> _tableColumns(String sql) {
  final match = RegExp(r'create table feedback_reports \((.*?)\);')
      .firstMatch(_code(sql));
  if (match == null) throw StateError('no `create table feedback_reports`');
  return [
    for (final column in match.group(1)!.split(','))
      column.trim().split(' ').first,
  ];
}
```

Add a second group inside `main()`, after the `'feedback_reports RLS (#607)'` group:

```dart
group('feedback_reports insert columns (#613)', () {
  test('schema.sql and the #613 migration grant client inserts on the '
      'report columns only', () {
    expect(_code(_read(_schemaPath)), contains(_insertGrant));
    expect(_code(_read(_insertMigrationPath)), contains(_insertGrant));
  });

  test('only id, submitted_at and resolved are withheld from client '
      'inserts', () {
    final columns = _tableColumns(_read(_schemaPath)).toSet();
    expect(columns, containsAll(_clientInsertColumns));
    expect(columns.difference(_clientInsertColumns),
        {'id', 'submitted_at', 'resolved'});
  });

  test('schema.sql restricts client inserts inside the #607 block', () {
    final code = _code(_read(_schemaPath));
    final grant = code.indexOf(_insertGrant);
    expect(grant, greaterThan(code.indexOf('create table feedback_reports')));
    expect(grant,
        greaterThan(code.indexOf('create policy "feedback_reports_public_insert"')));
    expect(grant,
        greaterThan(code.indexOf('create policy "feedback_reports_admin_delete"')));
  });

  test('no schema file grants table-wide insert on feedback_reports', () {
    // A column grant has `(` before `on`; a table-wide one does not.
    final tableWide = RegExp(
        r'grant [^;(]*\b(?:all|insert)\b[^;(]* on (?:table )?'
        r'(?:public\.)?feedback_reports\b');
    final files = [
      File(_schemaPath),
      ...Directory(_migrationsDir)
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.sql')),
    ];
    for (final file in files) {
      expect(tableWide.hasMatch(_code(file.readAsStringSync())), isFalse,
          reason: file.path);
    }
  });
});
```

(`dart format` the file after editing; keep lines within 80 columns.)

- [ ] **Step 2: Run the tests to see them fail**

Run: `env -C <repo>/app flutter test test/tool/feedback_reports_rls_schema_test.dart`
Expected: FAIL: `schema.sql and the #613 migration ...` (no grant / `PathNotFoundException` for the migration) and `schema.sql restricts client inserts inside the #607 block` (`indexOf` is -1). `only id, submitted_at and resolved ...` and `no schema file grants table-wide insert ...` already PASS (they pin today's table shape and the absence of table-wide grants). The 9 `#607` tests stay green.

- [ ] **Step 3: Create the migration**

`supabase/migrations/20261225000000_restrict_feedback_reports_insert_columns.sql`: a `--` header comment, then exactly:

```sql
revoke insert on public.feedback_reports from anon, authenticated;
grant insert (product_id, type, message, image_path)
  on public.feedback_reports to anon, authenticated;
```

Header comment content (prose, in the style of the #607 migration): `-- Issue #613: clients may set only the report's own columns.`; the #607 insert policy is `with check (true)` and anon/authenticated held the default all-column INSERT grant, so anyone with the anon key could file a report with `resolved = true` (hidden from the moderators' `resolved = false` filter), any `submitted_at` (a far-future date pins it to the top of "newest first") or a chosen `id`; RLS cannot restrict columns, so a column grant does (like `grant update (verified)` on products); the four columns are what `FeedbackService` sends, and `image_path` stays validated by the `feedback_reports_guard_image_path` trigger; `id`, `submitted_at`, `resolved` always take their defaults; a column added later is not client-insertable until added here; the service role and the dashboard are unaffected; revoking the table privilege also drops column insert grants, so the file is idempotent.

- [ ] **Step 4: Mirror it in `supabase/schema.sql`**

Insert after the `feedback_reports_admin_delete` policy (current line 565), before the blank line and the `#172` banner: a short comment (`-- Client inserts are limited to the report's own columns (issue #613). ...` same facts as the migration header, condensed to ~6 lines) ending with `-- Migration: supabase/migrations/20261225000000_restrict_feedback_reports_insert_columns.sql (issue #613).`, then the same three SQL lines as Step 3 (with `public.` qualifiers, exactly as in the migration).

- [ ] **Step 5: Update the moderation guide**

`docs/admin/moderation-guide.md` line 14: after "The app can file reports but cannot read, change or delete them;" keep the sentence, and append at the end of the paragraph: ``A client can set only the product, type, message and image of a new report: `id`, `submitted_at` and `resolved` always start at their defaults (issue #613), so a new report is always open and dated when it arrived.``

- [ ] **Step 6: Run the tests to see them pass**

Run: `env -C <repo>/app flutter test test/tool/feedback_reports_rls_schema_test.dart`
Expected: PASS, 13 tests (9 existing + 4 new).

Run: `env -C <repo>/app flutter test test/tool/report_images_schema_test.dart`
Expected: PASS (its `grant select (...)` pin and statement parser still accept schema.sql).

Run: `env -C <repo>/app flutter test test/tool/schema_parity_test.dart`
Expected: PASS.

- [ ] **Step 7: Commit**

```bash
git -C <repo> add docs/superpowers/plans/2026-12-25-issue-613-feedback-insert-grant.md supabase/migrations/20261225000000_restrict_feedback_reports_insert_columns.sql supabase/schema.sql app/test/tool/feedback_reports_rls_schema_test.dart docs/admin/moderation-guide.md
```

```bash
git -C <repo> commit -m "fix(report): clients may insert only product_id, type, message and image_path (#613)" -m "Revoke the default all-column INSERT grant on feedback_reports from anon and authenticated and grant insert on the four report columns, so a client can no longer set resolved, submitted_at or id on a new report. Mirrored in schema.sql; pinned by feedback_reports_rls_schema_test." -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"
```

---

### Task 2: DB-level verification on an isolated scratch stack

Mirrors PR #611's verification (isolated stack with its own `project_id` and ports, migrations from scratch, re-apply, parity). Uses project `allergy-detector-613` on ports 56xxx so a shared stack on 54xxx (or another scratch on 55xxx) is left alone. **Never run `supabase stop --all`.** If the Supabase CLI or Docker is unavailable (e.g. inside the `docker/` container, which has no Docker socket), skip this task, and write "DB-level verification not run: <reason>" in the PR body; do not fake results. No commit in this task.

**Files:** none in the repo (scratch copy under `/tmp/e2e-stack-613`).

**Interfaces:**
- Consumes: the migration from Task 1, `scripts/e2e/supabase-up.sh`, `scripts/e2e/check-schema-parity.sh`.
- Produces: verification output for the PR body.

- [ ] **Step 1: Make the scratch copy**

Run: `mkdir -p /tmp/e2e-stack-613`
Run: `cp -r <repo>/supabase /tmp/e2e-stack-613/supabase`
Run: `sed -i -E -e 's/^project_id = "allergy-detector"/project_id = "allergy-detector-613"/' -e 's/^(port|shadow_port) = 54([0-9]{3})$/\1 = 56\2/' /tmp/e2e-stack-613/supabase/config.toml`
Run: `grep -n -E "^(project_id|port|shadow_port) =" /tmp/e2e-stack-613/supabase/config.toml`
Expected: `project_id = "allergy-detector-613"` and every port `56xxx`.

- [ ] **Step 2: Start, reset and seed it (all migrations from scratch)**

Run: `env -C <repo> SUPABASE_WORKDIR=/tmp/e2e-stack-613 E2E_ENV_FILE=/tmp/e2e-stack-613/e2e.env.json scripts/e2e/supabase-up.sh`
Expected: ends with `Local Supabase is up.`; the output lists `20261225000000_restrict_feedback_reports_insert_columns.sql` being applied, no error.

- [ ] **Step 3: Schema parity**

Run: `env -C <repo> SUPABASE_WORKDIR=/tmp/e2e-stack-613 scripts/e2e/check-schema-parity.sh`
Expected: `Schema parity OK: all <n> objects` (exit 0).

- [ ] **Step 4: Re-apply the migration (idempotency)**

Run: `docker exec -i supabase_db_allergy-detector-613 psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f - < <repo>/supabase/migrations/20261225000000_restrict_feedback_reports_insert_columns.sql`
Expected: `REVOKE` then `GRANT`, exit 0.

- [ ] **Step 5: Privileges are exactly the four columns**

Run: `docker exec supabase_db_allergy-detector-613 psql -U postgres -d postgres -At -c "select has_table_privilege('anon','public.feedback_reports','INSERT'), has_table_privilege('authenticated','public.feedback_reports','INSERT'), has_column_privilege('anon','public.feedback_reports','resolved','INSERT'), has_column_privilege('anon','public.feedback_reports','submitted_at','INSERT'), has_column_privilege('anon','public.feedback_reports','id','INSERT'), has_column_privilege('authenticated','public.feedback_reports','message','INSERT'), has_column_privilege('anon','public.feedback_reports','image_path','INSERT')"`
Expected: `f|f|f|f|f|t|t`.

- [ ] **Step 6: The issue's forged insert is refused (anon, then authenticated)**

Run: `docker exec supabase_db_allergy-detector-613 psql -U postgres -d postgres -c "begin; set local role anon; insert into public.feedback_reports (id, product_id, type, message, resolved, submitted_at) select '99999999-9999-9999-9999-999999999999', id, 'other', 'anon-forged', true, '2000-01-01' from public.products limit 1; rollback;"`
Expected: `ERROR:  permission denied for table feedback_reports`.

Run the same command three more times, each with one forged column only (`resolved` = `true`; `submitted_at` = `'2999-01-01'`; `id` = the uuid above), and once with `set local role authenticated` and all three.
Expected: each `ERROR:  permission denied for table feedback_reports`.

- [ ] **Step 7: The app-shaped insert still works and gets the defaults**

Run: `docker exec supabase_db_allergy-detector-613 psql -U postgres -d postgres -c "begin; set local role anon; insert into public.feedback_reports (product_id, type, message) select id, 'other', 'ok-613' from public.products limit 1; reset role; select resolved, submitted_at > now() - interval '1 minute' as fresh from public.feedback_reports where message = 'ok-613'; rollback;"`
Expected: `INSERT 0 1`, then one row `f | t`.

Run the same with `set local role authenticated`.
Expected: same output.

- [ ] **Step 8: Read the anon key and a product id for the REST check**

Run: `jq -r .SUPABASE_KEY /tmp/e2e-stack-613/e2e.env.json`
Run: `docker exec supabase_db_allergy-detector-613 psql -U postgres -d postgres -At -c "select id from public.products limit 1"`
Note both values for Step 9 (they are local-only; do not paste the key into the PR).

- [ ] **Step 9: Same checks over PostgREST (the path the app uses)**

Run: `curl -s -i -X POST http://127.0.0.1:56321/rest/v1/feedback_reports -H "apikey: <anon key>" -H "Authorization: Bearer <anon key>" -H "Content-Type: application/json" -d '{"product_id":"<product id>","type":"other","message":"rest-613"}'`
Expected: `HTTP/1.1 201 Created`, empty body.

Run: `curl -s -i -X POST http://127.0.0.1:56321/rest/v1/feedback_reports -H "apikey: <anon key>" -H "Authorization: Bearer <anon key>" -H "Content-Type: application/json" -d '{"product_id":"<product id>","type":"other","message":"rest-forged","resolved":true,"submitted_at":"2999-01-01"}'`
Expected: `401` (or `403`) with `"code":"42501"` and `permission denied for table feedback_reports`.

- [ ] **Step 10: Stop the scratch stack**

Run: `supabase --workdir /tmp/e2e-stack-613 stop --no-backup`
Expected: stopped; only `allergy-detector-613` containers removed.

If any expectation in Steps 2–9 fails: stop, use superpowers:systematic-debugging, fix in Task 1's files (new commit), and re-run Task 2 from Step 2 (`supabase-up.sh` resets the scratch DB).

---

### Task 3: Full Flutter verification

No code change expected; one command per call, all from `app/`.

- [ ] **Step 1:** Run: `env -C <repo>/app flutter pub get` — Expected: `Got dependencies!` (or "Resolving dependencies... " ending without error).
- [ ] **Step 2:** Run: `env -C <repo>/app flutter analyze lib test` — Expected: `No issues found!`
- [ ] **Step 3:** Run: `env -C <repo>/app flutter analyze` — Expected: `No issues found!` (CI analyzes the whole package and fails on warnings).
- [ ] **Step 4:** Run: `env -C <repo>/app flutter test` — Expected: `All tests passed!` (record the `+N` count and skipped count for the PR body).

If anything fails, fix it (superpowers:systematic-debugging) and commit the fix with the same footer before moving on.

---

### Task 4: Index, drift check, PR and claim release (A6–A9)

- [ ] **Step 1 (A6): spec index.** No screen changes (DB privilege + docs only; the Report Issue screen and `FeedbackService` are unchanged), so `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` is **not** edited and no golden is regenerated. State this in the PR body.

- [ ] **Step 2: Path hygiene.** Run: `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs supabase app/test/tool` — Expected: no output.

- [ ] **Step 3 (A7): drift check.**
Run: `git -C <repo> fetch origin`
Run: `git -C <repo> log origin/master..HEAD --oneline`
Expected: only this branch's commits (Task 1's commit, plus any Task 2/3 fix commits). Any foreign commit → return `STOPPED foreign commits on branch` (do not push).

- [ ] **Step 4 (A8): push.** Run: `git -C <repo> push -u origin agent/issue-613-feedback-insert-grant`

- [ ] **Step 5 (A8): open the PR.** Write the body to a scratch file (not in the repo), then:
Run: `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-613-feedback-insert-grant --title "fix(report): clients may insert only product_id, type, message and image_path (#613)" --body-file <scratch body file>`

Body contents (fill the results from Tasks 2–3):
- `Closes #613`
- **Summary:** new idempotent migration `20261225000000_restrict_feedback_reports_insert_columns.sql` (revoke table-wide INSERT from anon/authenticated; `grant insert (product_id, type, message, image_path)`), mirrored in `schema.sql` after the #607 policies; `image_path` included because #606 merged, still validated by `feedback_reports_guard_image_path`; insert policy `with check (true)` unchanged; no app code change (`FeedbackService` sends only those columns, already pinned by `feedback_service_test.dart` / `feedback_service_image_test.dart`); moderation guide note.
- **Tests:** the 4 new tests in `app/test/tool/feedback_reports_rls_schema_test.dart` (grant in schema.sql + migration, withheld columns derived from the table definition, ordering in the #607 block, no table-wide insert grant in any schema file).
- **Verification:** `flutter pub get` OK; `flutter analyze lib test` and `flutter analyze`: No issues found!; `flutter test`: All tests passed (+N, ~M skipped); scratch stack (`allergy-detector-613`, ports 56xxx): migrations from scratch OK, re-apply OK, parity "Schema parity OK: all <n> objects", privileges `f|f|f|f|f|t|t`, forged inserts (issue repro, each column alone, as anon and authenticated) → `permission denied`, app-shaped insert → `INSERT 0 1` with `resolved = f` and a fresh `submitted_at`, REST 201 vs 401/42501. (Or "DB-level verification not run: <reason>".)
- No screen changes: `index.md` unchanged, no goldens.
- **After merge (maintainer):** apply to the hosted DB with `supabase db push` (if PR #622 merges after this one, its older migrations `20261223210000` / `20261224000000` need `supabase db push --include-all`).
- Ends with: `🤖 Generated with [Claude Code](https://claude.com/claude-code)`

- [ ] **Step 6: E2E Suite D (FDB-02..04).** Run: `gh pr edit <PR number> --repo Maortz/allergy-detector --add-label run-e2e` so the E2E workflow runs Suite D against the migrated DB. Do not wait for it; the reviewer and merge-verdict see the result.

- [ ] **Step 7 (A9): link and release.**
Run: `gh issue comment 613 --repo Maortz/allergy-detector --body "PR <PR url> restricts client inserts on feedback_reports to product_id, type, message and image_path with a column grant (new migration 20261225000000). The maintainer applies it to the hosted DB with supabase db push after merge."`
Run: `gh issue edit 613 --repo Maortz/allergy-detector --remove-label agent-in-progress`
Return `PR_OPENED <PR url>`.

---

## Risks and shared hotspots

- **`supabase/schema.sql` vs open PR #622 (#505, contributor brands):** #622 edits schema.sql around the `brands` table (~line 22), the profiles block (~360–377) and the `brands_*_insert` policies (~466–496). This plan inserts after line 565 (end of the #607 block). Hunks are > 60 lines apart: no textual conflict expected. If #622 merges first, rebase/merge master and re-run Task 1 Step 6.
- **Migration numbering vs #622:** #622 adds `20261223210000_add_brands_contributor_insert.sql` and `20261224000000_add_brands_name_he_unique_index.sql`; ours is `20261225000000`, no collision. If #622 merges after this PR, the hosted push needs `--include-all` (noted in the PR body).
- **`docs/admin/moderation-guide.md` vs #622:** #622 edits around line 58 (report-images section); we edit line 14. No overlap expected.
- **PR #396:** touches pipeline/CI/docker files only; no overlap.
- **`index.md`, `ux_guidelines_test.dart`, `ux_known_issues.dart`, DD numbers, goldens:** not touched by this plan.
- **Hosted DB drift:** until the maintainer runs `supabase db push`, the hosted DB keeps the all-column grant; the app works either way (it sends only granted columns).
- **PostgREST return mode:** if a future change makes `FeedbackService` ask for the row back, RLS already blocks it (#607 pin in `feedback_service_test.dart`); the column grant adds no new failure mode for the current `return=minimal` insert (verified in Task 2 Step 9).
