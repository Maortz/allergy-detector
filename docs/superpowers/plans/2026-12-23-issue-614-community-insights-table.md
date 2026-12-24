# Issue #614 — `community_insights` table (migration, RLS, seed) Implementation Plan

> **For agentic workers:** execute this plan task by task, inline, in order. Steps use checkbox (`- [ ]`) syntax for tracking. Do not improvise beyond it; if a step's expected output does not match, stop and follow that step's instructions.

**Goal:** Add the `community_insights` table that backs the community hub insight cards ("טיפ השבוע", "דיון פעיל"): a migration, the matching `supabase/schema.sql` block, public-read RLS (one `select` policy for `anon` and `authenticated`, no write policy), two seed rows with the spec copy, and the community-hub.md §6.2 / §7.6 spec text.

**Architecture:** Database and docs only — no `app/lib/**` change (model, service, screen wiring and E2E are the three follow-up issues #615, #616, #617). The table is declared twice, as in every earlier schema issue: an idempotent migration under `supabase/migrations/` (what `supabase db reset` and the E2E stack apply) and a plain block in `supabase/schema.sql` (the reference schema the parity check reads). The `schema.sql` block goes right after the `pending_reviews` block (the other community table), a region no open PR touches. One new offline test, `app/test/tool/community_insights_schema_test.dart`, pins both declarations to each other through the parity tool's own `parseDeclarations`, plus columns, check constraint, index, the single read policy, and the seed rows — the same offline pattern as `brands_schema_columns_test.dart` and `feedback_type_schema_test.dart`.

**Tech Stack:** PostgreSQL 17 (Supabase local stack per `supabase/config.toml`), Flutter 3.47.7 / Dart `flutter_test`, `gh api` (REST) for GitHub.

**Spec / decisions:** Issue #614 (split from #475; maintainer decision 2026-12-21: "build a data source for the community insight cards … a `community_insights` table per community-hub.md section 6.2 … split into its own planned issue(s) (schema + RLS + seed, service, screen wiring, golden/E2E)"). The issue's "Proposed shape" table is followed exactly (no renames). Design refs: `docs/superpowers/specs/2026-05-19-stitch-screens/community-hub.md` §4.6, §6.1, §6.2, §7.2, §7.6. §6.2's prose paragraph on insight cards is being rewritten by open PR #618 (issue #475); this plan does not touch that paragraph (see Risks).

## Global Constraints

- Branch `agent/issue-614-community-insights-table` already exists and is checked out (A3 done). This plan file is untracked on it; the first commit (Task 2) adds it.
- `<repo>` below is the repository root. Run Flutter/Dart from `<repo>/app` (`env -C <repo>/app …`). Flutter 3.47.7 must be on `PATH` (the orchestrator's environment notes say where the SDK lives); prepend it in every shell command that runs `flutter` or `dart`.
- Do NOT edit `app/lib/**`, `app/tool/**`, `scripts/**`, `app/integration_test/**`, any golden image, `app/test/a11y/**`, `_design-decisions.md`, or `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` (the issue says: no index.md change, no screen change yet).
- In community-hub.md edit only the §6.2 SQL code block and §7.6. Never edit the §6.2 prose paragraph that starts "Insight cards may come from" (PR #618 rewrites it).
- Migration file name is fixed: `supabase/migrations/20261223200000_add_community_insights.sql` (later than open PR #606's `20261223000000_…` and PR #611's `20261223100000_…`).
- Seed UUID prefix is `d0000000-…` (free; a/b/c/e are taken, and the E2E fixture range is `e2e00000-…`). Do not start it with `e`: `e2e_fixture_data_test.dart` matches every `('e0000000-…` literal in seed.sql as a pending review.
- No Docker daemon and no Supabase CLI here: `scripts/e2e/check-schema-parity.sh`, `supabase db reset` and E2E are left to CI (the E2E workflow runs on a PR only with the `run-e2e` label, and in the nightly). Say so in the PR body. Task 4 is an optional local Postgres smoke test of the SQL.
- Every commit message ends with exactly this one trailer line and no other `Co-Authored-By` line: `Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>`
- Never merge, approve, force-push or push to master. Touch no issue other than #614. Never write a bare `@name` in GitHub text. Committed and published text uses `<repo>`, never an absolute local path.
- Verify commands run one at a time, never chained with `&&`.

## Staff-level standards

No app code ships here, but the SQL follows the repo's conventions: idempotent migrations (`if not exists`, `drop policy if exists` + `create policy`, like `20261223100000_enable_feedback_reports_rls.sql` in #611), schema-qualified names in the migration, a header comment on every schema.sql block pointing at its migration, least privilege (read-only for client roles; writes only through the service role, which bypasses RLS), deterministic seed data (fixed UUIDs and timestamps), and Hebrew copy byte-identical to community-hub.md §6.2. The test is offline, reads files relative to `app/` (the `flutter test` CWD), and reuses `parseDeclarations` from `app/tool/schema_parity.dart` instead of re-implementing parity rules.

## Review Focus

1. **Parity.** `schema.sql` and the migration declare the same table, RLS flag and policy (the test compares `parseDeclarations` output; CI's E2E parity step does the same against a live DB when it runs).
2. **RLS.** Exactly one policy, `for select to anon, authenticated using (true)`; no insert/update/delete/all policy.
3. **Seed.** Two rows, `d0000000-…-01` weekly tip and `…-02` active discussion, copy identical to §6.2, fixed `published_at`; header comment lists `d… community_insights`.
4. **Conflict hygiene.** No edit to the §6.2 paragraph PR #618 rewrites; schema block placed away from #606 (end of file) and #611 (after `brands_admin_delete`).

## File Structure

| Path | Change |
|---|---|
| `docs/superpowers/plans/2026-12-23-issue-614-community-insights-table.md` | This plan (committed in Task 2) |
| `app/test/tool/community_insights_schema_test.dart` | New offline test (Task 1) |
| `supabase/migrations/20261223200000_add_community_insights.sql` | New idempotent migration (Task 2) |
| `supabase/schema.sql` | New block after the `pending_reviews` policies, before "Auth foundation" (Task 2) |
| `supabase/seed.sql` | Header comment prefix list; two `community_insights` rows appended at the end (Task 3) |
| `docs/superpowers/specs/2026-05-19-stitch-screens/community-hub.md` | §6.2 SQL block query; §7.6 heading and table description (Task 5) |

## Risks / expected conflicts

- **PR #618 (issue #475, open)** rewrites the community-hub.md §6.2 paragraph right below the SQL block (it names #614–#617) and §7.7 right below §7.6. This plan inserts the §6.2 query *inside* the SQL fence and the §7.6 text right *after the §7.6 heading* (above the existing paragraph), so at least one unchanged line separates every hunk from #618's. Checked at planning time with `git merge-file` against #618's head: 0 conflicts. Appending text at the *end* of §7.6 instead was tried and **does** conflict with #618's §7.7 hunk — do not move it there. If #618 merges first and a rebase conflicts anyway, keep both sides: #618's §6.2 paragraph and §7.7 text verbatim plus this plan's §6.2 query and §7.6 block.
- **PR #611 (issue #607, open)** edits `supabase/schema.sql` after the `brands_admin_delete` policy and adds `20261223100000_enable_feedback_reports_rls.sql`. **PR #606 (issue #582, open)** edits the `feedback_reports` columns, appends a block at the end of `schema.sql`, and adds `20261223000000_add_report_images.sql`. This plan's schema block sits after `pending_reviews` (around line 243 on master 820b53e); `git merge-file` against #611, #606 and both together: 0 conflicts. Migration timestamp `20261223200000` sorts after both.
- **seed.sql:** no open PR edits it. `scripts/README.md` says "Never edit `supabase/seed.sql` for E2E data"; these rows are base catalog content the issue requires in `seed.sql`, not E2E fixtures, so this is allowed.
- **E2E seed (`app/tool/seed_e2e.dart`):** its plan (`app/tool/e2e_seed/seed_plan.dart`, `SeedTables`) only touches brands, products, product_allergens, pending_reviews, feedback_reports and profiles; it never clears `community_insights`, so the two rows survive a seed run and no change is needed there (Task 6 re-checks).
- **`gen_random_uuid()`** is core Postgres since 13 (local stack is 17); the issue's proposed shape uses it, so it is kept even though older tables use `uuid_generate_v4()`.

---

### Task 1: Failing offline test for table, RLS, parity and seed

**Files:**
- Create: `app/test/tool/community_insights_schema_test.dart`

- [ ] **Step 1: Write the test**

Create `<repo>/app/test/tool/community_insights_schema_test.dart` with exactly:

```dart
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/schema_parity.dart';

// `flutter test` runs from app/, so the repo's supabase/ is one level up.
const _schemaPath = '../supabase/schema.sql';
const _migrationPath =
    '../supabase/migrations/20261223200000_add_community_insights.sql';
const _seedPath = '../supabase/seed.sql';

const _table = 'community_insights';
const _columns = {
  'id',
  'type',
  'title',
  'body',
  'target_url',
  'published_at',
};

String _read(String path) => File(path).readAsStringSync();

/// SQL with `--` line comments removed, so commented-out text never counts.
String _code(String sql) => sql.replaceAll(RegExp(r'--[^\n]*'), '');

/// Column names of `create table [if not exists] [public.]<table> ( ... );`.
Set<String> _createTableColumns(String sql) {
  final body = RegExp(
    'create table (?:if not exists )?(?:public\\.)?$_table \\((.*?)\\n\\);',
    dotAll: true,
  ).firstMatch(_code(sql))?.group(1);
  if (body == null) throw StateError('no `create table $_table` found');
  return {
    for (final line in body.split('\n').map((l) => l.trim()))
      if (line.isNotEmpty) RegExp(r'^\w+').firstMatch(line)!.group(0)!,
  };
}

/// The `community_insights` objects the schema parity check compares.
Set<String> _insightDeclarations(String sql) => {
      for (final d in parseDeclarations(sql))
        if (d.split('|').contains(_table)) d,
    };

void main() {
  group('community_insights (#614)', () {
    late String schema;
    late String migration;

    setUpAll(() {
      schema = _read(_schemaPath);
      migration = _read(_migrationPath);
    });

    test('schema.sql declares the table, RLS and the public read policy', () {
      expect(_insightDeclarations(schema), {
        'table|$_table',
        'rls|$_table',
        'policy|$_table|community_insights_public_read',
      });
    });

    test('the migration declares exactly what schema.sql declares', () {
      expect(_insightDeclarations(migration), _insightDeclarations(schema));
    });

    test('schema.sql and the migration create the same six columns', () {
      expect(_createTableColumns(schema), _columns);
      expect(_createTableColumns(migration), _columns);
    });

    for (final (name, path) in [
      ('schema.sql', _schemaPath),
      ('the migration', _migrationPath),
    ]) {
      group(name, () {
        late String code;
        setUpAll(() => code = _code(_read(path)));

        test('limits type to weekly_tip and active_discussion', () {
          expect(
            code,
            contains(RegExp(
              r"type text not null check \(type in "
              r"\('weekly_tip', 'active_discussion'\)\)",
            )),
          );
        });

        test('defaults id and published_at, leaves target_url nullable', () {
          expect(code,
              contains('id uuid primary key default gen_random_uuid()'));
          expect(code,
              contains('published_at timestamptz not null default now()'));
          expect(code, contains(RegExp(r'target_url text,?\n')));
        });

        test('indexes (type, published_at desc)', () {
          expect(
            code,
            contains(RegExp(
              r'create index (?:if not exists )?idx_community_insights_type_published'
              r'\s+on (?:public\.)?community_insights\s*'
              r'\(type, published_at desc\);',
            )),
          );
        });

        test('lets anon and authenticated select, and nothing else', () {
          expect(
            code,
            contains(RegExp(
              r'create policy "community_insights_public_read"\s+'
              r'on (?:public\.)?community_insights\s+'
              r'for select to anon, authenticated using \(true\);',
            )),
          );
          expect(
            RegExp(r'create policy "[^"]+"\s+on (?:public\.)?community_insights\b')
                .allMatches(code),
            hasLength(1),
          );
        });
      });
    }

    test('the migration is idempotent (re-runnable in the SQL Editor)', () {
      final code = _code(migration);
      expect(code, contains('create table if not exists public.$_table ('));
      expect(code, contains('create index if not exists'));
      expect(
        code,
        contains('drop policy if exists "community_insights_public_read" '
            'on public.$_table;'),
      );
    });

    test('schema.sql points at the migration', () {
      expect(
        schema,
        contains('-- Migration: supabase/migrations/'
            '20261223200000_add_community_insights.sql (issue #614).'),
      );
    });
  });

  group('seed.sql community_insights rows (#614)', () {
    late String seed;
    setUpAll(() => seed = _read(_seedPath));

    test('the header lists the d… prefix next to the other tables', () {
      expect(
        seed,
        contains('a… allergens, b… brands, c… products, d… community_insights,'),
      );
      expect(seed, contains('e… pending_reviews.'));
    });

    test('inserts the weekly tip and the active discussion with the spec copy',
        () {
      final rows = RegExp(
        r"\(\s*'(d0000000-0000-0000-0000-[0-9a-f]{12})',\s*'(\w+)',\s*"
        r"'([^']+)',\s*'([^']+)',\s*'([^']+)'\s*\)",
      ).allMatches(seed).map((m) => [
            for (var i = 1; i <= 5; i++) m.group(i)!,
          ]);
      expect(rows, [
        [
          'd0000000-0000-0000-0000-000000000001',
          'weekly_tip',
          'טיפ השבוע',
          'איך לקרוא תוויות של יצרנים בינלאומיים בצורה בטוחה ומדויקת.',
          '2026-12-21T00:00:00Z',
        ],
        [
          'd0000000-0000-0000-0000-000000000002',
          'active_discussion',
          'דיון פעיל',
          'תחליפי חלב חדשים בשוק - האם הם בטוחים לאלרגיים לחלבון חלב?',
          '2026-12-21T00:00:00Z',
        ],
      ]);
    });

    test('names the inserted columns explicitly', () {
      expect(
        seed,
        contains('insert into community_insights '
            '(id, type, title, body, published_at) values'),
      );
    });
  });
}
```

- [ ] **Step 2: Run it and watch it fail**

Run: `env -C <repo>/app flutter test test/tool/community_insights_schema_test.dart`

Expected: FAIL. The first group's `setUpAll` fails (the migration file does not exist yet), and the three seed tests fail (`+0 -4: Some tests failed.`).

- [ ] **Step 3: Analyze the test file**

Run: `env -C <repo>/app flutter analyze test/tool/community_insights_schema_test.dart`

Expected: `No issues found!`

---

### Task 2: Migration and the `schema.sql` block

**Files:**
- Create: `supabase/migrations/20261223200000_add_community_insights.sql`
- Modify: `supabase/schema.sql` (after the `pending_reviews updatable` policy)

- [ ] **Step 1: Write the migration**

Create `<repo>/supabase/migrations/20261223200000_add_community_insights.sql` with exactly:

```sql
-- Issue #614: the community_insights table behind the community hub insight
-- cards ("טיפ השבוע" and "דיון פעיל", community-hub.md §4.6 / §6.2).
--
-- One row per published card. The hub shows the newest row per type, so the
-- index is (type, published_at desc). target_url is the §6.1 targetUrl; it
-- stays unused while the cards are non-tappable (community-hub.md §7.2).
--
-- RLS: anyone (anon, and the anonymous `authenticated` session every install
-- has) may read. There is no insert, update or delete policy, so client roles
-- cannot write: rows are written with the service role (SQL Editor, admin
-- scripts), which bypasses RLS.
--
-- Kept in sync with schema.sql (the "Community insight cards" block).
-- Idempotent: safe to re-run in the SQL Editor, and a no-op on a database
-- built from schema.sql.

create table if not exists public.community_insights (
  id uuid primary key default gen_random_uuid(),
  type text not null check (type in ('weekly_tip', 'active_discussion')),
  title text not null,
  body text not null,
  target_url text,
  published_at timestamptz not null default now()
);

create index if not exists idx_community_insights_type_published
  on public.community_insights (type, published_at desc);

alter table public.community_insights enable row level security;

drop policy if exists "community_insights_public_read" on public.community_insights;
create policy "community_insights_public_read" on public.community_insights
  for select to anon, authenticated using (true);

-- PostgREST caches the schema; reload it so the new table is served at once.
notify pgrst, 'reload schema';
```

- [ ] **Step 2: Add the `schema.sql` block**

In `<repo>/supabase/schema.sql`, find this exact block (the end of the community peer-review queue section; it occurs once):

```sql
create policy "pending_reviews updatable"
  on pending_reviews for update
  using (true)
  with check (true);
```

and replace it with:

```sql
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
```

The blank line and the `-- ----…` "Auth foundation (issue #79)" banner that followed the `pending_reviews` policy must still follow the new block, unchanged.

- [ ] **Step 3: Run the test**

Run: `env -C <repo>/app flutter test test/tool/community_insights_schema_test.dart`

Expected: the 13 `community_insights (#614)` tests pass; the 3 `seed.sql community_insights rows (#614)` tests still fail (`+13 -3`).

- [ ] **Step 4: Existing schema tests still pass**

Run: `env -C <repo>/app flutter test test/tool/schema_parity_test.dart`

Expected: `All tests passed!`

- [ ] **Step 5: Commit (adds this plan too)**

Run: `git -C <repo> add docs/superpowers/plans/2026-12-23-issue-614-community-insights-table.md app/test/tool/community_insights_schema_test.dart supabase/migrations/20261223200000_add_community_insights.sql supabase/schema.sql`

Run: `git -C <repo> commit -m "feat(db): community_insights table with public-read RLS (#614)" -m "Adds the table behind the community hub insight cards (community-hub.md §4.6 / §6.2): migration 20261223200000_add_community_insights.sql and the matching schema.sql block. RLS is on with one select policy for anon and authenticated; no write policy, so rows are written with the service role. An offline test pins schema.sql and the migration to each other through the schema parity parser. Adds the issue #614 implementation plan." -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"`

Expected: one commit, 4 files.

---

### Task 3: Seed rows

**Files:**
- Modify: `supabase/seed.sql` (header comment; append at end of file)

- [ ] **Step 1: Header comment**

In `<repo>/supabase/seed.sql`, replace the line

```sql
-- hex — issue #448): a… allergens, b… brands, c… products, e… pending_reviews.
```

with the two lines

```sql
-- hex — issue #448): a… allergens, b… brands, c… products, d… community_insights,
-- e… pending_reviews.
```

- [ ] **Step 2: Append the rows**

At the end of `<repo>/supabase/seed.sql` (after the `pending_reviews` insert's closing `);`), append a blank line and then exactly:

```sql
-- Community hub insight cards (no foreign keys) — issue #614, copy from
-- community-hub.md §6.2. Fixed timestamps keep goldens and E2E deterministic.
insert into community_insights (id, type, title, body, published_at) values
  ('d0000000-0000-0000-0000-000000000001', 'weekly_tip', 'טיפ השבוע', 'איך לקרוא תוויות של יצרנים בינלאומיים בצורה בטוחה ומדויקת.', '2026-12-21T00:00:00Z'),
  ('d0000000-0000-0000-0000-000000000002', 'active_discussion', 'דיון פעיל', 'תחליפי חלב חדשים בשוק - האם הם בטוחים לאלרגיים לחלבון חלב?', '2026-12-21T00:00:00Z');
```

The file must end with a single newline after the last `;`.

- [ ] **Step 3: Run the new test**

Run: `env -C <repo>/app flutter test test/tool/community_insights_schema_test.dart`

Expected: `+16: All tests passed!`

- [ ] **Step 4: Seed-pinned fixture tests still pass**

Run: `env -C <repo>/app flutter test test/e2e_fixtures/e2e_fixture_data_test.dart`

Expected: `All tests passed!` (it parses `seed.sql` for `a…`, `c…` and `e…` rows; the `d…` rows must not disturb it).

- [ ] **Step 5: Commit**

Run: `git -C <repo> add supabase/seed.sql`

Run: `git -C <repo> commit -m "feat(db): seed the weekly tip and active discussion insights (#614)" -m "Two community_insights rows with the community-hub.md §6.2 copy, fixed ids under a new d… prefix (listed in the header) and a fixed published_at, so supabase db reset gives the local and E2E stacks both cards." -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"`

---

### Task 4 (optional): Local Postgres smoke test of the SQL

Run only if a PostgreSQL server binary is installed (`ls -d /usr/lib/postgresql/*/bin` prints a directory). If not, skip this task and say in the PR body that the SQL was checked only offline. The planning dry run did this against PostgreSQL 16: the migration applied twice without error (second run: "already exists, skipping" notices), the seed insert succeeded, the single SELECT policy for `{anon,authenticated}` and the `(type, published_at DESC)` index were present, an `anon` insert was refused by RLS, and a `bogus` type was refused by the check constraint.

- [ ] **Step 1: Start a scratch cluster and apply the SQL**

`initdb`/`pg_ctl` refuse to run as root, so run them as the `postgres` OS user. Run this as one shell block (it is one logical step; it creates and removes its own temp directory):

```bash
B=$(ls -d /usr/lib/postgresql/*/bin | head -1)
D=$(mktemp -d); chmod 777 "$D"
runuser -u postgres -- "$B/initdb" -D "$D/data" -U postgres -A trust >/dev/null
runuser -u postgres -- "$B/pg_ctl" -D "$D/data" -o "-p 55432 -k $D -c listen_addresses=''" -l "$D/log" start >/dev/null
sleep 2
cp <repo>/supabase/migrations/20261223200000_add_community_insights.sql "$D/m.sql"
sed -n '/insert into community_insights/,$p' <repo>/supabase/seed.sql > "$D/s.sql"
P="psql -h $D -p 55432 -U postgres -q"
$P -v ON_ERROR_STOP=1 -c "create role anon" -c "create role authenticated" -c "grant usage on schema public to anon, authenticated"
$P -v ON_ERROR_STOP=1 -f "$D/m.sql"
$P -v ON_ERROR_STOP=1 -f "$D/m.sql"
$P -v ON_ERROR_STOP=1 -c "grant all on community_insights to anon, authenticated"
$P -v ON_ERROR_STOP=1 -f "$D/s.sql"
$P -c "select type, title from community_insights order by type" -c "select policyname, roles, cmd from pg_policies where tablename = 'community_insights'"
$P -c "set role anon" -c "select count(*) from community_insights" -c "insert into community_insights (type, title, body) values ('weekly_tip', 'a', 'b')"
runuser -u postgres -- "$B/pg_ctl" -D "$D/data" stop >/dev/null
rm -rf "$D"
```

(`grant all` mimics Supabase's default grants, so the `anon` insert is refused by RLS, not by a missing grant.)

Expected: no `ERROR` before the last `psql` call; two rows (`active_discussion | דיון פעיל`, `weekly_tip | טיפ השבוע`); one policy `community_insights_public_read | {anon,authenticated} | SELECT`; `count` 2 as `anon`; then `ERROR: new row violates row-level security policy for table "community_insights"`. Any other error: fix the SQL in Task 2/3 so the offline test still passes, amend nothing (new commit), and re-run.

---

### Task 5: community-hub.md §6.2 and §7.6

**Files:**
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/community-hub.md`

Use exact string replacements. Do not touch the §6.2 paragraph that starts "Insight cards may come from" (PR #618 owns it).

- [ ] **Step 1: §6.2 SQL block — add the insight query inside the fence**

Replace

```
-- Pending peer-review queue (global)
SELECT COUNT(*) FROM products WHERE status = 'pending_review';
```

with

```
-- Pending peer-review queue (global)
SELECT COUNT(*) FROM products WHERE status = 'pending_review';

-- Insight cards (#614): table community_insights, public read (§7.6).
-- The hub shows the newest row per type.
SELECT type, title, body, target_url, published_at
FROM community_insights
ORDER BY type, published_at DESC;
```

The closing ```` ``` ```` of the SQL block stays on the line right after `ORDER BY …;`.

- [ ] **Step 2: §7.6 — heading and table description right below it**

Replace the single line

```
### 7.6 `CommunityStats` schema — no Supabase tables confirmed
```

with (the old paragraph that followed the heading stays where it is, now prefixed by `**Stats:** ` — see Step 3)

```
### 7.6 Community schema — `community_insights` exists; `CommunityStats` tables not confirmed
**Insight cards — `community_insights` exists (#614).** Unlike the stats
columns below, the insight-card table is in `supabase/schema.sql` (migration
`supabase/migrations/20261223200000_add_community_insights.sql`):

| Column | Type | Notes |
|---|---|---|
| `id` | `uuid` primary key, default `gen_random_uuid()` | |
| `type` | `text not null`, check in (`weekly_tip`, `active_discussion`) | §6.1 `InsightType` |
| `title` | `text not null` | e.g. "טיפ השבוע" |
| `body` | `text not null` | |
| `target_url` | `text`, nullable | §6.1 `targetUrl`; unused while the cards are non-tappable (§7.2) |
| `published_at` | `timestamptz not null default now()` | the hub shows the newest row per type |

Index `idx_community_insights_type_published` on `(type, published_at desc)`.
RLS is on with one policy, `community_insights_public_read`: `select` for
`anon` and `authenticated`. There is no insert, update or delete policy, so the
app cannot write; rows are written with the service role (SQL Editor).
`supabase/seed.sql` inserts the two §6.2 rows (`d0000000-…-000000000001`
weekly tip, `…-000000000002` active discussion). The model, service, screen
wiring and E2E are separate follow-up issues.

```

(ends with one blank line).

- [ ] **Step 3: Prefix the old §7.6 paragraph**

Replace

```
The `product_reviews`, `products.added_by`, and `products.status` columns suggested in §6.2
```

with

```
**Stats:** The `product_reviews`, `products.added_by`, and `products.status` columns suggested in §6.2
```

(the rest of that line is unchanged).

- [ ] **Step 4: Check the section reads right**

Run: `sed -n '/^### 7.6/,/^### 7.7/p' <repo>/docs/superpowers/specs/2026-05-19-stitch-screens/community-hub.md`

Expected: heading; the bold "Insight cards" paragraph; blank; the 8-line column table; blank; the index/RLS/seed paragraph; blank; the `**Stats:** The \`product_reviews\`…` paragraph; blank; `### 7.7 …`.

- [ ] **Step 5: Conflict check against PR #618 (it must stay mergeable)**

Run: `mkdir -p <repo>/build`

Run: `git -C <repo> fetch origin pull/618/head:refs/remotes/pr/618`

Run: `git -C <repo> show pr/618:docs/superpowers/specs/2026-05-19-stitch-screens/community-hub.md > <repo>/build/issue-614-theirs.md`

Run: `git -C <repo> show origin/master:docs/superpowers/specs/2026-05-19-stitch-screens/community-hub.md > <repo>/build/issue-614-base.md`

Run: `git -C <repo> merge-file -p <repo>/docs/superpowers/specs/2026-05-19-stitch-screens/community-hub.md <repo>/build/issue-614-base.md <repo>/build/issue-614-theirs.md > <repo>/build/issue-614-merged.md`

Expected: exit status 0 (no conflict). If #618 has already merged (the fetch fails or `pr/618` is gone), skip this step. If it conflicts, you edited outside the two spots above; redo Steps 1–3 exactly. (`<repo>/build/` is git-ignored by `/build/`.)

- [ ] **Step 6: Commit**

Run: `git -C <repo> add docs/superpowers/specs/2026-05-19-stitch-screens/community-hub.md`

Run: `git -C <repo> commit -m "docs(community-hub): name the community_insights table, columns and RLS (#614)" -m "§6.2 gains the newest-per-type insight query; §7.6 documents the table, its index, its single public-read policy and the two seed rows. The §6.2 prose paragraph is left to PR #618." -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"`

---

### Task 6: E2E seed check (no change expected)

- [ ] **Step 1: Confirm the E2E seed never clears the table**

Run: `git -C <repo> grep -n "community_insights" -- app/tool app/integration_test scripts`

Expected: no output. Then the issue's "if `app/tool/seed_e2e.dart` clears this table, it re-inserts them" needs nothing: `supabase db reset` (run by `scripts/e2e/supabase-up.sh`) applies `seed.sql`, and the seed CLI only writes brands, products, product_allergens, pending_reviews, feedback_reports and profiles (`SeedTables` in `app/tool/e2e_seed/seed_plan.dart`). If it does print a match (another PR merged meanwhile), STOP and report: the scope changed.

---

### Task 7: Full verification (one command at a time)

- [ ] **Step 1:** Run: `env -C <repo>/app flutter pub get` — Expected: `Got dependencies!` (or "Changed N dependencies"), exit 0.
- [ ] **Step 2:** Run: `env -C <repo>/app flutter analyze lib test` — Expected: `No issues found!`
- [ ] **Step 3:** Run: `env -C <repo>/app flutter test --exclude-tags golden` — Expected: `All tests passed!` (planning dry run on master 820b53e + this change: `+2576 ~14: All tests passed!`, about 5 minutes; use a generous timeout).
- [ ] **Step 4:** Run: `env -C <repo>/app flutter test --tags golden` — Expected: all pass (planning dry run: `+205: All tests passed!`; no screen changed, so no golden may change). Never pass `--update-goldens`.
- [ ] **Step 5:** Run: `git -C <repo> status --short` — Expected: nothing to commit (clean tree; `build/` files are ignored).
- [ ] **Step 6:** Run: `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs supabase app/test/tool` — Expected: no output.

---

### Task 8 (A6): Spec tracker

`docs/superpowers/specs/2026-05-19-stitch-screens/index.md` is **not** changed: the issue's acceptance criteria say "No index.md change (no screen change yet)". Nothing to do; state it in the PR body.

---

### Task 9 (A7): Drift check

- [ ] **Step 1:** Run: `git -C <repo> fetch origin`
- [ ] **Step 2:** Run: `git -C <repo> log origin/master..HEAD --oneline`

Expected: exactly this branch's three commits (Tasks 2, 3, 5). Any other commit → release the claim (Task 10 Step 4 command) and return `STOPPED foreign commits on branch`.

If `origin/master` has moved since 820b53e, that is fine (do not rebase unless the PR later shows a conflict; never force-push).

---

### Task 10 (A8 + A9): Push, PR, comment, release

- [ ] **Step 1: Push**

Run: `git -C <repo> push -u origin agent/issue-614-community-insights-table`

- [ ] **Step 2: Open the PR**

Run: `mkdir -p <repo>/build`

Write the body to `<repo>/build/issue-614-pr-body.md` (git-ignored) with exactly this text, filling the three bracketed results from Task 7 (and Task 4 if run) with the real outcome lines:

````markdown
Closes #614

## Summary

Adds the `community_insights` table behind the community hub insight cards ("טיפ השבוע", "דיון פעיל"), per community-hub.md §6.2 (split from #475).

- `supabase/migrations/20261223200000_add_community_insights.sql`: idempotent `create table if not exists`, index on `(type, published_at desc)`, RLS on, one policy `community_insights_public_read` (`select` for `anon`, `authenticated`). No insert, update or delete policy: rows are written with the service role.
- `supabase/schema.sql`: the same table, index, RLS flag and policy, after the `pending_reviews` block.
- `supabase/seed.sql`: two rows with fixed ids under the new `d…` prefix (listed in the header) and the §6.2 copy, fixed `published_at`.
- `app/test/tool/community_insights_schema_test.dart`: offline test that pins the migration to `schema.sql` through the schema parity parser (`parseDeclarations`), plus columns, check, index, the single read policy and the seed rows.
- community-hub.md §6.2 (query inside the SQL block) and §7.6 (table, columns, RLS, seed). The §6.2 prose paragraph is untouched so PR #618 merges cleanly (checked with `git merge-file`).

No app code: model/service, screen wiring and E2E are #615, #616, #617. No index.md change (no screen change yet). The E2E seed CLI never clears this table, so `supabase db reset` leaves both rows in place.

## Verification

- `flutter analyze lib test`: [result]
- `flutter test --exclude-tags golden`: [result]
- `flutter test --tags golden`: [result]
- Local PostgreSQL smoke test of the migration + seed: [result, or "not run (no local Postgres)"]
- Not run here (no Docker daemon, no Supabase CLI): `scripts/e2e/check-schema-parity.sh`, `supabase db reset`, E2E. The E2E workflow's schema parity step covers them when it runs (PR label `run-e2e`, or the nightly).

## Merge notes

Open PRs #606 and #611 also edit `supabase/schema.sql` in other regions and add migrations `20261223000000_…` / `20261223100000_…`; this migration sorts after both. `git merge-file` showed no conflict with either, or with #618's community-hub.md.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
````

Run: `jq -n --arg title "feat(db): community_insights table for the community hub insight cards (#614)" --arg head "agent/issue-614-community-insights-table" --rawfile body <repo>/build/issue-614-pr-body.md '{title: $title, head: $head, base: "master", body: $body}' > <repo>/build/issue-614-pr.json`

Run: `gh api -X POST repos/Maortz/allergy-detector/pulls --input <repo>/build/issue-614-pr.json --jq .html_url`

Expected: the PR URL. Keep it for Step 3 and the return line.

- [ ] **Step 3: Comment on #614**

Run: `gh api -X POST repos/Maortz/allergy-detector/issues/614/comments -f body="Opened <PR URL>: community_insights migration, schema.sql block with public-read RLS, two seed rows and the community-hub.md §6.2 / §7.6 text. Schema parity and E2E are left to CI (no Docker or Supabase CLI in the agent environment)."` (substitute the real URL).

- [ ] **Step 4: Release the claim**

Run: `gh api -X DELETE repos/Maortz/allergy-detector/issues/614/labels/agent-in-progress`

- [ ] **Step 5: Return**

Last line: `PR_OPENED <PR URL>`
