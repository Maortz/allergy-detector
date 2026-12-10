# Local Supabase E2E Stack (#427) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** One command brings up and resets a local Supabase stack, writes a git-ignored dart-define file (local URL + anon key only), checks that every object declared in `supabase/schema.sql` exists in the migrated DB, and lets the real app reach the stack from web and from the Android emulator (debug-only cleartext + `adb reverse`).

**Architecture:** Small bash scripts under `scripts/e2e/` (one job each) wrap the Supabase CLI and always take the stack location from `SUPABASE_WORKDIR` (default: repo root) and values from `supabase status -o env`. The parity checker is a dependency-free Dart CLI in `app/tool/` with pure, unit-tested parsing/diff functions; it queries `pg_catalog` through `docker exec` into the stack's `supabase_db_<project_id>` container (no host `psql` needed). Android gets a `debug` source-set network security config only. `Justfile` recipes and `docs/testing/local-supabase-e2e.md` tie it together.

> **Revised in review (PR #465):** `scripts/e2e/adb-reverse.sh` and the `e2e-adb-reverse` recipe were dropped because they duplicated the existing `adb-reverse` Justfile recipe. That recipe is now the single reverse helper: `just adb-reverse [device] [port]`. With no device it picks the first real device (as `run-device` does); pass an emulator serial for the E2E flow. The port defaults to `api_port` (54321); pass another one for an isolated stack. Task 3 Step 3 and its `adb-reverse.sh` checks are kept below as history only. For the current text, the committed `Justfile` and `docs/testing/local-supabase-e2e.md` are authoritative.

**Tech Stack:** bash (`set -euo pipefail`), Supabase CLI 2.x, Docker, Dart (`dart:io` only), `flutter_test`, Android manifest merger / network security config, `just`.

**Spec:** GitHub issue #427 (`gh issue view 427 --repo Maortz/allergy-detector`), parent epic #425. Downstream consumers: #428 (seed script reads the service-role key from `supabase status -o env`, never from our file) and #431 (runner calls `scripts/e2e/supabase-up.sh` and uses `--dart-define-from-file=app/e2e.env.json` plus `E2E=true`).

## Placeholders used in commands

- `<repo>` = absolute path of the worktree checked out on branch `agent/issue-427-local-supabase-e2e`.
- `<scratch>` = the scratchpad directory from your dispatch prompt.
- `<flutter>` = absolute path of the Flutter binary from your dispatch prompt. `dart` must resolve to Flutter's bundled Dart on `PATH` (`which dart`); if it does not, prepend Flutter's `bin` dir to `PATH` for the script runs (`env PATH=<flutter-bin-dir>:...`).

## Global Constraints

- ONE shell command per tool call. No `&&`, `;`, `|` chaining. Use `git -C <repo>`, `env -C <repo>/app ...`; never `cd`.
- Never run `supabase db reset`, `supabase stop` or `scripts/e2e/supabase-up.sh` against the default (repo) workdir: a shared stack `allergy-detector` is running on 54321-54327. All live verification uses the throwaway stack in `<scratch>/verify427` (project_id `allergy-detector-verify427`, ports 553xx). Never pass `--all` to `supabase stop`. Never touch the running Android emulator (5554/5555) or other worktrees.
- The dart-define file contains exactly two keys: `SUPABASE_URL` and `SUPABASE_KEY` (the anon key). The service-role key, JWT secret, DB URL and S3 keys are never written to it. It is git-ignored.
- Cleartext HTTP is allowed only in the `debug` Android source set, only for `127.0.0.1`, `localhost`, `10.0.2.2`. `app/android/app/src/main/` and `src/profile/` are not modified.
- Defaults match `supabase/config.toml`: API 54321, DB 54322, shadow 54320, Studio 54323, Mailpit/Inbucket 54324, Analytics 54327, pooler 54329 (disabled), edge inspector 8083.
- No absolute home paths or personal info in any committed file, commit message, PR or issue text.
- No UI is touched, so no theme-token work. `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` (A6) is N/A: no screen changes.
- Commit footer: `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.

## Review Focus

1. **Shared stack clobbered.** Someone runs `just e2e-up` while another agent uses the default stack: the doc and script header must warn that `db reset` wipes data and show the `SUPABASE_WORKDIR` scratch-copy recipe (Task 5 doc; Task 6 runs only against the scratch copy).
2. **Production URL leaks into the dart-define file.** A linked/remote `API_URL` must be refused, not written (Task 2 negative fixture `fixture-remote.env`).
3. **Vacuous parity pass.** A broken parser or unreadable schema yields an empty declared set and "passes": the tool exits 2 on zero declarations (Task 1 `main`), and Task 1's real-`schema.sql` test pins key objects.
4. **Parity check against a stopped/missing DB container** must exit non-zero with a clear message, never "OK" (Task 3 Step 5 negative run).
5. **Release build gaining cleartext.** Verified on the merged release manifest, not just on source files (Task 4 Step 6).

---

## File map

| File | Status | Responsibility |
|---|---|---|
| `app/tool/schema_parity.dart` | create | Parse `schema.sql` declarations, query catalog via `docker exec … psql`, diff, exit 0/1/2 |
| `app/test/tool/schema_parity_test.dart` | create | Unit tests for `parseDeclarations`, `parseCatalogRows`, `missingObjects` + real `schema.sql` |
| `scripts/e2e/write-dart-defines.sh` | create | stdin `supabase status -o env` → `{SUPABASE_URL, SUPABASE_KEY}` JSON, local-only guard |
| `scripts/e2e/supabase-up.sh` | create | The one command: start → `db reset --local` → write dart-define file |
| `scripts/e2e/check-schema-parity.sh` | create | Resolve `supabase_db_<project_id>` from `config.toml`, run the Dart tool |
| `.gitignore` | modify | ignore `app/e2e.env.json` |
| `app/android/app/src/debug/res/xml/network_security_config.xml` | create | debug-only cleartext domains |
| `app/android/app/src/debug/AndroidManifest.xml` | modify | point `<application>` at the config |
| `Justfile` | modify | `e2e-up`, `e2e-parity`, `e2e-run` recipes; existing `adb-reverse` gains a `port` parameter and accepts an emulator serial |
| `docs/testing/local-supabase-e2e.md` | create | usage, ports, emulator connectivity, teardown, isolated stack, manual checks |
| `CLAUDE.md` | modify | one-paragraph pointer under "Commands" |

---

### Task 1: Schema parity checker (Dart, TDD)

**Files:**
- Create: `app/tool/schema_parity.dart`
- Test: `app/test/tool/schema_parity_test.dart`

**Interfaces:**
- Produces: `Set<String> parseDeclarations(String sql)`, `Set<String> parseCatalogRows(String psqlOutput)`, `List<String> missingObjects(Set<String> declared, Set<String> actual)`, `const String catalogQuery`; CLI `dart tool/schema_parity.dart --schema <file> --container <name>` run from `app/`, exit 0 = parity, 1 = missing objects (listed on stderr as `  - <key>`), 2 = usage/setup/query error.
- Key format (shared by parser and catalog query): `table|<name>`, `rls|<table>`, `function|<name>`, `type|<name>`, `trigger|<name>`, `policy|<table>|<policy name>`. Bare identifiers are lower-cased; quoted identifiers are kept verbatim. Only `public` (or unqualified) tables/functions/types/policies count; triggers are keyed by name only (e.g. `on_auth_user_created` sits on `auth.users`).

- [ ] **Step 1: Write the failing test** — create `app/test/tool/schema_parity_test.dart`:

```dart
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/schema_parity.dart';

void main() {
  group('parseDeclarations', () {
    test('collects tables with or without schema / if not exists', () {
      final declared = parseDeclarations('''
create table brands (id uuid primary key);
create table if not exists public.pending_reviews (id uuid);
CREATE TABLE "MixedCase" (id int);
''');

      expect(declared, {
        'table|brands',
        'table|pending_reviews',
        'table|MixedCase',
      });
    });

    test('collects functions, with or without `or replace` and schema', () {
      final declared = parseDeclarations('''
create or replace function add_product_with_allergens(p_name_he text)
returns void language sql as \$\$ select 1 \$\$;
create function public.is_admin() returns boolean language sql as \$\$ select true \$\$;
''');

      expect(declared, {
        'function|add_product_with_allergens',
        'function|is_admin',
      });
    });

    test('keys policies by table and keeps quoted names verbatim', () {
      final declared = parseDeclarations('''
create policy "profiles are self-readable"
  on profiles for select
  using (auth.uid() = id);
create policy brands_public_read on public.brands for select using (true);
''');

      expect(declared, {
        'policy|profiles|profiles are self-readable',
        'policy|brands|brands_public_read',
      });
    });

    test('collects RLS-enabled tables despite aligned whitespace', () {
      final declared = parseDeclarations('''
alter table brands            enable row level security;
alter table public.reviews   enable row level security;
''');

      expect(declared, {'rls|brands', 'rls|reviews'});
    });

    test('collects enum types and triggers (triggers by name only)', () {
      final declared = parseDeclarations('''
create type pending_review_status as enum ('pending', 'approved');
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();
''');

      expect(declared, {
        'type|pending_review_status',
        'trigger|on_auth_user_created',
      });
    });

    test('ignores declarations inside comments', () {
      final declared = parseDeclarations('''
-- create table ghost (id int);
/* create policy "phantom" on brands
   for select using (true); */
create table real_table (id int); -- create function nope()
''');

      expect(declared, {'table|real_table'});
    });

    test('skips tables, functions and policies outside the public schema', () {
      final declared = parseDeclarations('''
create table auth.shadow (id int);
create function cron.helper() returns void language sql as \$\$ \$\$;
create policy "p" on storage.objects for select using (true);
''');

      expect(declared, isEmpty);
    });

    test('ignores grants and other statements that only mention objects', () {
      final declared = parseDeclarations('''
grant execute on function add_product_with_allergens(text) to anon;
revoke update on products from anon, authenticated;
create index idx_products_barcode on products(barcode);
create extension if not exists pg_cron;
''');

      expect(declared, isEmpty);
    });
  });

  group('parseCatalogRows', () {
    test('trims rows and drops blank lines', () {
      expect(parseCatalogRows('table|brands\n\n  policy|brands|x  \n'), {
        'table|brands',
        'policy|brands|x',
      });
    });
  });

  group('missingObjects', () {
    test('returns the sorted declarations absent from the catalog', () {
      expect(
        missingObjects({'table|b', 'table|a', 'function|f'}, {'function|f'}),
        ['table|a', 'table|b'],
      );
    });

    test('ignores objects that exist only in the database', () {
      expect(
        missingObjects({'table|a'}, {'table|a', 'table|supabase_internal'}),
        isEmpty,
      );
    });
  });

  test('supabase/schema.sql parses to the objects the app relies on', () {
    // `flutter test` runs from app/, so the repo's schema is one level up.
    final declared = parseDeclarations(
      File('../supabase/schema.sql').readAsStringSync(),
    );

    expect(
      declared,
      containsAll(<String>[
        'table|pending_reviews',
        'rls|pending_reviews',
        'policy|pending_reviews|pending_reviews readable',
        'table|profiles',
        'policy|profiles|profiles are self-readable',
        'function|add_product_with_allergens',
        'function|is_admin',
        'policy|brands|brands_admin_insert',
        'trigger|on_auth_user_created',
        'trigger|profiles_guard_is_admin_insert',
        'type|pending_review_status',
      ]),
    );
  });
}
```

- [ ] **Step 2: Run it to verify it fails**

Run: `env -C <repo>/app <flutter> pub get` (once), then `env -C <repo>/app <flutter> test test/tool/schema_parity_test.dart`
Expected: FAIL — compilation error, `tool/schema_parity.dart` does not exist.

- [ ] **Step 3: Implement `app/tool/schema_parity.dart`** — this exact content (validated during planning: parses 45 objects from the current `schema.sql`; formatted with `dart format`):

```dart
// Schema parity check for the local Supabase E2E stack (issue #427).
//
// Fails when a table, function, enum/type, trigger, RLS flag or RLS policy
// declared in `supabase/schema.sql` is missing from the migrated local
// database, i.e. when `schema.sql` and `supabase/migrations/` have drifted
// apart (the #421 class of bug, for every object rather than one table).
//
// Run it through `scripts/e2e/check-schema-parity.sh`, which resolves the
// database container from `supabase/config.toml`. From app/:
//
//   dart tool/schema_parity.dart \
//     --schema ../supabase/schema.sql --container supabase_db_allergy-detector
//
// Exit codes: 0 = parity, 1 = objects missing, 2 = usage / query error.
import 'dart:io';

/// One identifier: `"Quoted Name"` (kept verbatim) or a bare word (folded to
/// lower case, as Postgres does).
const _ident = r'("[^"]+"|[A-Za-z_][A-Za-z0-9_$]*)';

/// An optionally schema-qualified identifier: group 1 = schema, group 2 = name.
const _qualified = '(?:$_ident\\s*\\.\\s*)?$_ident';

final _table = RegExp(
  '\\bcreate\\s+(?:unlogged\\s+)?table\\s+(?:if\\s+not\\s+exists\\s+)?'
  '$_qualified',
  caseSensitive: false,
);
final _function = RegExp(
  '\\bcreate\\s+(?:or\\s+replace\\s+)?function\\s+$_qualified\\s*\\(',
  caseSensitive: false,
);
final _type = RegExp(
  '\\bcreate\\s+type\\s+$_qualified\\s+as\\b',
  caseSensitive: false,
);
final _rls = RegExp(
  '\\balter\\s+table\\s+(?:if\\s+exists\\s+)?(?:only\\s+)?$_qualified'
  '\\s+enable\\s+row\\s+level\\s+security\\b',
  caseSensitive: false,
);
final _policy = RegExp(
  '\\bcreate\\s+policy\\s+$_ident\\s+on\\s+$_qualified',
  caseSensitive: false,
);
final _trigger = RegExp(
  '\\bcreate\\s+(?:or\\s+replace\\s+)?(?:constraint\\s+)?trigger\\s+$_ident',
  caseSensitive: false,
);

final _lineComment = RegExp(r'--[^\n]*');
final _blockComment = RegExp(r'/\*[\s\S]*?\*/');

/// Catalog rows in the same `kind|name` (policies: `policy|table|name`) shape
/// [parseDeclarations] emits, so the two sets can be diffed directly.
const catalogQuery = '''
select 'table|' || c.relname
  from pg_catalog.pg_class c
  join pg_catalog.pg_namespace n on n.oid = c.relnamespace
 where n.nspname = 'public' and c.relkind in ('r', 'p')
union all
select 'rls|' || c.relname
  from pg_catalog.pg_class c
  join pg_catalog.pg_namespace n on n.oid = c.relnamespace
 where n.nspname = 'public' and c.relkind in ('r', 'p') and c.relrowsecurity
union all
select 'function|' || p.proname
  from pg_catalog.pg_proc p
  join pg_catalog.pg_namespace n on n.oid = p.pronamespace
 where n.nspname = 'public'
union all
select 'type|' || t.typname
  from pg_catalog.pg_type t
  join pg_catalog.pg_namespace n on n.oid = t.typnamespace
 where n.nspname = 'public'
union all
select 'policy|' || tablename || '|' || policyname
  from pg_catalog.pg_policies
 where schemaname = 'public'
union all
select 'trigger|' || tgname
  from pg_catalog.pg_trigger
 where not tgisinternal;
''';

String _name(String raw) =>
    raw.startsWith('"') ? raw.substring(1, raw.length - 1) : raw.toLowerCase();

/// `true` when [schema] (group 1 of [_qualified]) is absent or `public`.
bool _isPublic(String? schema) => schema == null || _name(schema) == 'public';

/// Every object [sql] declares in the `public` schema, as `kind|name` keys
/// (`policy|<table>|<policy>` for policies). Comments are ignored. Triggers
/// are keyed by name only, because one may sit on a non-public table (e.g.
/// `on_auth_user_created` on `auth.users`).
Set<String> parseDeclarations(String sql) {
  final code = sql.replaceAll(_blockComment, ' ').replaceAll(_lineComment, '');
  final declared = <String>{};

  void collect(RegExp pattern, String kind) {
    for (final m in pattern.allMatches(code)) {
      if (_isPublic(m.group(1))) declared.add('$kind|${_name(m.group(2)!)}');
    }
  }

  collect(_table, 'table');
  collect(_function, 'function');
  collect(_type, 'type');
  collect(_rls, 'rls');
  for (final m in _policy.allMatches(code)) {
    if (_isPublic(m.group(2))) {
      declared.add('policy|${_name(m.group(3)!)}|${_name(m.group(1)!)}');
    }
  }
  for (final m in _trigger.allMatches(code)) {
    declared.add('trigger|${_name(m.group(1)!)}');
  }
  return declared;
}

/// The non-blank, trimmed lines of `psql -At` output.
Set<String> parseCatalogRows(String psqlOutput) => psqlOutput
    .split('\n')
    .map((line) => line.trim())
    .where((line) => line.isNotEmpty)
    .toSet();

/// Declarations absent from [actual], sorted for stable output. Objects that
/// exist only in the database (Supabase internals, extensions) are ignored.
List<String> missingObjects(Set<String> declared, Set<String> actual) =>
    declared.difference(actual).toList()..sort();

const _usage =
    'usage: dart tool/schema_parity.dart '
    '--schema <path/to/schema.sql> --container <supabase_db_container>';

Future<void> main(List<String> args) async {
  String? schemaPath;
  String? container;
  for (var i = 0; i < args.length; i++) {
    final hasValue = i + 1 < args.length;
    switch (args[i]) {
      case '--schema' when hasValue:
        schemaPath = args[++i];
      case '--container' when hasValue:
        container = args[++i];
      default:
        stderr.writeln('Unknown or incomplete argument: ${args[i]}\n$_usage');
        exit(2);
    }
  }
  if (schemaPath == null || container == null) {
    stderr.writeln(_usage);
    exit(2);
  }

  final schemaFile = File(schemaPath);
  if (!schemaFile.existsSync()) {
    stderr.writeln('Schema file not found: $schemaPath');
    exit(2);
  }
  final declared = parseDeclarations(await schemaFile.readAsString());
  if (declared.isEmpty) {
    stderr.writeln(
      'No declarations parsed from $schemaPath; refusing to pass.',
    );
    exit(2);
  }

  final result = await Process.run('docker', [
    'exec',
    container,
    'psql',
    '-U',
    'postgres',
    '-d',
    'postgres',
    '-X',
    '-v',
    'ON_ERROR_STOP=1',
    '-A',
    '-t',
    '-c',
    catalogQuery,
  ]);
  if (result.exitCode != 0) {
    stderr.writeln(
      'Catalog query in $container failed (exit ${result.exitCode}):\n'
      '${result.stderr}',
    );
    exit(2);
  }

  final missing = missingObjects(
    declared,
    parseCatalogRows(result.stdout as String),
  );
  if (missing.isEmpty) {
    stdout.writeln(
      'Schema parity OK: all ${declared.length} objects declared in '
      '$schemaPath exist in $container.',
    );
    return;
  }
  stderr.writeln(
    'Schema parity FAILED: ${missing.length} object(s) declared in '
    '$schemaPath are missing from $container:',
  );
  for (final key in missing) {
    stderr.writeln('  - $key');
  }
  stderr.writeln(
    'Add a migration under supabase/migrations/ that creates them, then '
    're-run scripts/e2e/supabase-up.sh.',
  );
  exit(1);
}
```

- [ ] **Step 4: Run the test to verify it passes**

Run: `env -C <repo>/app <flutter> test test/tool/schema_parity_test.dart`
Expected: `All tests passed!` (12 tests).

- [ ] **Step 5: Analyze + format**

Run: `env -C <repo>/app <flutter> analyze tool test/tool` → `No issues found!`
Run: `env -C <repo>/app dart format --output=none --set-exit-if-changed tool test/tool` → exit 0, `0 changed`.

- [ ] **Step 6: Commit**

`git -C <repo> add app/tool/schema_parity.dart app/test/tool/schema_parity_test.dart`
Write the message to `<scratch>/commit-1.txt`, then `git -C <repo> commit -F <scratch>/commit-1.txt`:

```
feat(e2e): schema parity checker for the local Supabase stack (#427)

Dart CLI that parses the tables, functions, types, triggers, RLS flags
and RLS policies declared in supabase/schema.sql and fails when any is
missing from the migrated local DB (queried via docker exec + psql).

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>
```

---

### Task 2: Dart-define writer (local URL + anon key only)

**Files:**
- Create: `scripts/e2e/write-dart-defines.sh` (mode 755)
- Modify: `.gitignore`
- Test fixtures (not committed): `<scratch>/fixture-ok.env`, `<scratch>/fixture-remote.env`

**Interfaces:**
- Produces: `supabase status -o env | scripts/e2e/write-dart-defines.sh <out.json>` → writes exactly `{"SUPABASE_URL": "<API_URL>", "SUPABASE_KEY": "<ANON_KEY>"}`; exit 1 when either value is missing, the URL is not `http://127.0.0.1:*` / `http://localhost:*`, or a value has characters outside `[A-Za-z0-9._:/+=-]`; exit 2 on usage. Atomic write (temp file + `mv`).

- [ ] **Step 1: Write the test fixtures** (fake values, scratch only)

`<scratch>/fixture-ok.env`:
```
ANON_KEY="eyJhbGciOiJIUzI1NiJ9.eyJyb2xlIjoiYW5vbiJ9.anon-signature"
API_URL="http://127.0.0.1:55321"
DB_URL="postgresql://postgres:postgres@127.0.0.1:55322/postgres"
JWT_SECRET="super-secret-jwt-token-with-at-least-32-characters-long"
SERVICE_ROLE_KEY="eyJhbGciOiJIUzI1NiJ9.eyJyb2xlIjoic2VydmljZV9yb2xlIn0.service-signature"
```
`<scratch>/fixture-remote.env`:
```
ANON_KEY="eyJhbGciOiJIUzI1NiJ9.eyJyb2xlIjoiYW5vbiJ9.anon-signature"
API_URL="https://example-project.supabase.co"
```

- [ ] **Step 2: Run against the missing script to verify it fails**

Run: `bash <repo>/scripts/e2e/write-dart-defines.sh <scratch>/out.json < <scratch>/fixture-ok.env`
Expected: non-zero, `No such file or directory`.

- [ ] **Step 3: Create `scripts/e2e/write-dart-defines.sh`** with this content (validated during planning), then `chmod 755 <repo>/scripts/e2e/write-dart-defines.sh`:

```bash
#!/usr/bin/env bash
# Writes the app's dart-define file (issue #427) from `supabase status -o env`
# output read on stdin. Only the local API URL and the anon key are written;
# the service-role key, JWT secret, DB URL and S3 keys are never copied.
#
# Usage: supabase status -o env | scripts/e2e/write-dart-defines.sh <out.json>
# Then:  flutter run --dart-define-from-file=<out.json> ...
set -euo pipefail

if [ "$#" -ne 1 ]; then
  echo "usage: supabase status -o env | $0 <out.json>" >&2
  exit 2
fi
out="$1"
status_env="$(cat)"

# Value of a KEY="value" line in the status output; empty when absent.
env_value() {
  local line
  line="$(grep -m1 -E "^$1=" <<<"$status_env" || true)"
  line="${line#*=}"
  line="${line#\"}"
  printf '%s' "${line%\"}"
}

api_url="$(env_value API_URL)"
anon_key="$(env_value ANON_KEY)"

if [ -z "$api_url" ] || [ -z "$anon_key" ]; then
  echo "write-dart-defines: API_URL or ANON_KEY missing from 'supabase status -o env' (is the stack running?)" >&2
  exit 1
fi

# Never point the app at anything but a local stack (no production credentials).
case "$api_url" in
  http://127.0.0.1:* | http://localhost:*) ;;
  *)
    echo "write-dart-defines: refusing non-local API_URL '$api_url'" >&2
    exit 1
    ;;
esac

# Both values are written into JSON unescaped, so allow only a safe charset.
safe='^[A-Za-z0-9._:/+=-]+$'
if ! [[ "$api_url" =~ $safe && "$anon_key" =~ $safe ]]; then
  echo "write-dart-defines: unexpected characters in API_URL or ANON_KEY" >&2
  exit 1
fi

tmp="$(mktemp "$out.XXXXXX")"
trap 'rm -f "$tmp"' EXIT
printf '{\n  "SUPABASE_URL": "%s",\n  "SUPABASE_KEY": "%s"\n}\n' \
  "$api_url" "$anon_key" >"$tmp"
mv "$tmp" "$out"
trap - EXIT
echo "Wrote $out (SUPABASE_URL=$api_url)"
```

- [ ] **Step 4: Run the fixture tests (each one command)**

1. `<repo>/scripts/e2e/write-dart-defines.sh <scratch>/out.json < <scratch>/fixture-ok.env` → exit 0, `Wrote … (SUPABASE_URL=http://127.0.0.1:55321)`.
2. `jq -e 'keys == ["SUPABASE_KEY","SUPABASE_URL"] and .SUPABASE_KEY == "eyJhbGciOiJIUzI1NiJ9.eyJyb2xlIjoiYW5vbiJ9.anon-signature"' <scratch>/out.json` → `true`.
3. `grep -c service-signature <scratch>/out.json` → `0` (grep exits 1 — that is the pass condition).
4. `<repo>/scripts/e2e/write-dart-defines.sh <scratch>/out-remote.json < <scratch>/fixture-remote.env` → exit 1, `refusing non-local API_URL`; `<scratch>/out-remote.json` must not exist (`ls <scratch>/out-remote.json` fails).
5. `<repo>/scripts/e2e/write-dart-defines.sh <scratch>/out-empty.json < /dev/null` → exit 1, `API_URL or ANON_KEY missing`.

- [ ] **Step 5: Git-ignore the dart-define file** — in `.gitignore`, directly under the existing `env.*.json` line in the `# Environment` block, add:

```
# Local E2E dart-define file (issue #427): local stack URL + anon key
app/e2e.env.json
```

Verify: `git -C <repo> check-ignore -v app/e2e.env.json` → prints `.gitignore:<line>:app/e2e.env.json	app/e2e.env.json`.

- [ ] **Step 6: Commit** (`git -C <repo> add .gitignore scripts/e2e/write-dart-defines.sh`; message in `<scratch>/commit-2.txt`; `git -C <repo> commit -F <scratch>/commit-2.txt`)

```
feat(e2e): write a git-ignored dart-define file from supabase status (#427)

Copies only API_URL and ANON_KEY into app/e2e.env.json for
--dart-define-from-file; refuses non-local URLs and never writes the
service-role key.

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>
```

---

### Task 3: One-command up/reset, parity wrapper, adb reverse

**Files:**
- Create: `scripts/e2e/supabase-up.sh`, `scripts/e2e/check-schema-parity.sh`, `scripts/e2e/adb-reverse.sh` (all mode 755)

**Interfaces:**
- Consumes: `scripts/e2e/write-dart-defines.sh` (Task 2), `app/tool/schema_parity.dart` CLI (Task 1).
- Produces (for #431): `scripts/e2e/supabase-up.sh` (env `SUPABASE_WORKDIR` default repo root, `E2E_ENV_FILE` default `app/e2e.env.json`); `scripts/e2e/check-schema-parity.sh` (env `SUPABASE_WORKDIR`; exit 0/1/2); Android reverse via the existing `just adb-reverse <serial> [port]` recipe.

- [ ] **Step 1: Create `scripts/e2e/supabase-up.sh`**

```bash
#!/usr/bin/env bash
# One-command local Supabase backend for E2E (issue #427):
#   1. supabase start             no-op when the stack is already running
#   2. supabase db reset --local  re-applies supabase/migrations + seed.sql
#   3. writes the git-ignored dart-define file (local API URL + anon key only)
# Exits non-zero as soon as any step fails.
#
# Usage: scripts/e2e/supabase-up.sh
# Env:
#   SUPABASE_WORKDIR  directory that contains supabase/ (default: repo root)
#   E2E_ENV_FILE      dart-define file to write (default: app/e2e.env.json)
#
# WARNING: step 2 wipes the target stack's data. To leave a shared stack
# alone, point SUPABASE_WORKDIR at a copy of supabase/ whose config.toml has
# its own project_id and ports (see docs/testing/local-supabase-e2e.md).
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
workdir="${SUPABASE_WORKDIR:-$repo_root}"
env_file="${E2E_ENV_FILE:-$repo_root/app/e2e.env.json}"

if ! command -v supabase >/dev/null 2>&1; then
  echo "supabase-up: Supabase CLI not found on PATH" >&2
  exit 1
fi
if ! docker info >/dev/null 2>&1; then
  echo "supabase-up: Docker is not reachable (is the daemon running and are you in the docker group?)" >&2
  exit 1
fi
if [ ! -f "$workdir/supabase/config.toml" ]; then
  echo "supabase-up: $workdir/supabase/config.toml not found" >&2
  exit 1
fi

echo "==> supabase start ($workdir)"
supabase --workdir "$workdir" start

echo "==> supabase db reset --local (migrations + seed.sql)"
supabase --workdir "$workdir" db reset --local --yes

echo "==> writing $env_file"
supabase --workdir "$workdir" status -o env |
  "$repo_root/scripts/e2e/write-dart-defines.sh" "$env_file"

echo "Local Supabase is up. Next: scripts/e2e/check-schema-parity.sh, then"
echo "  flutter run --dart-define-from-file=e2e.env.json -d chrome   (from app/)"
```

- [ ] **Step 2: Create `scripts/e2e/check-schema-parity.sh`**

```bash
#!/usr/bin/env bash
# Schema parity check (issue #427): fails when a table, function, type,
# trigger, RLS flag or RLS policy declared in supabase/schema.sql is missing
# from the migrated local database. Run it after scripts/e2e/supabase-up.sh.
#
# Usage: scripts/e2e/check-schema-parity.sh
# Env:
#   SUPABASE_WORKDIR  directory that contains supabase/ (default: repo root)
# Exit codes: 0 = parity, 1 = objects missing, 2 = setup / query error.
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
workdir="${SUPABASE_WORKDIR:-$repo_root}"
config="$workdir/supabase/config.toml"

if [ ! -f "$config" ]; then
  echo "check-schema-parity: $config not found" >&2
  exit 2
fi
project_id="$(sed -n -E 's/^project_id[[:space:]]*=[[:space:]]*"([^"]+)".*/\1/p' "$config")"
if [ -z "$project_id" ]; then
  echo "check-schema-parity: no project_id in $config" >&2
  exit 2
fi

# The Supabase CLI names the Postgres container supabase_db_<project_id>.
container="supabase_db_${project_id}"
if [ "$(docker inspect -f '{{.State.Running}}' "$container" 2>/dev/null)" != "true" ]; then
  echo "check-schema-parity: container $container is not running (run scripts/e2e/supabase-up.sh first)" >&2
  exit 2
fi

cd "$repo_root/app"
exec dart tool/schema_parity.dart \
  --schema "$workdir/supabase/schema.sql" \
  --container "$container"
```

(`dart tool/…`, not `dart run tool/…`: `dart run` prints "Running build hooks..." for this package's native-asset deps.)

- [ ] **Step 3: Create `scripts/e2e/adb-reverse.sh`** (superseded in review: the script was dropped in favour of the existing `just adb-reverse` recipe; kept here as history)

```bash
#!/usr/bin/env bash
# Makes the local Supabase API reachable from an Android emulator or device
# at http://127.0.0.1:<port> (issue #427), so one dart-define file works for
# both web and Android. The port is read from the dart-define file that
# scripts/e2e/supabase-up.sh wrote. adb reverse does not survive an emulator
# restart or a device reconnect: re-run it after either.
#
# Usage: scripts/e2e/adb-reverse.sh [serial]   (no serial: the only adb device)
# Env:
#   E2E_ENV_FILE  dart-define file to read the port from (default: app/e2e.env.json)
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
env_file="${E2E_ENV_FILE:-$repo_root/app/e2e.env.json}"

if [ ! -f "$env_file" ]; then
  echo "adb-reverse: $env_file not found (run scripts/e2e/supabase-up.sh first)" >&2
  exit 1
fi
port="$(sed -n -E 's#.*"SUPABASE_URL": *"http://[^":/]+:([0-9]+)".*#\1#p' "$env_file")"
if [ -z "$port" ]; then
  echo "adb-reverse: no http://<host>:<port> SUPABASE_URL in $env_file" >&2
  exit 1
fi

adb_args=()
if [ -n "${1:-}" ]; then
  adb_args=(-s "$1")
fi
adb "${adb_args[@]}" reverse "tcp:$port" "tcp:$port"
echo "adb reverse: device tcp:$port -> host tcp:$port"
```

- [ ] **Step 4: Make executable + syntax check** (one command each)

`chmod 755 <repo>/scripts/e2e/supabase-up.sh <repo>/scripts/e2e/check-schema-parity.sh <repo>/scripts/e2e/adb-reverse.sh`
`bash -n <repo>/scripts/e2e/supabase-up.sh` → no output; same for `check-schema-parity.sh` and `adb-reverse.sh`.
`git -C <repo> ls-files -s scripts/e2e` after `git add` (Step 6) must show `100755` for all four scripts.

- [ ] **Step 5: Fast failure-path checks (no stack touched)**

1. `env SUPABASE_WORKDIR=<scratch>/does-not-exist <repo>/scripts/e2e/supabase-up.sh` → exit 1, `config.toml not found`.
2. `env SUPABASE_WORKDIR=<scratch>/does-not-exist <repo>/scripts/e2e/check-schema-parity.sh` → exit 2, `config.toml not found`.
3. Parity against a stopped container: `mkdir -p <scratch>/stopped/supabase`, then write `<scratch>/stopped/supabase/config.toml` containing the single line `project_id = "allergy-detector-not-running"`, then `env SUPABASE_WORKDIR=<scratch>/stopped <repo>/scripts/e2e/check-schema-parity.sh` → exit 2, `container supabase_db_allergy-detector-not-running is not running`.
4. `env E2E_ENV_FILE=<scratch>/missing.json <repo>/scripts/e2e/adb-reverse.sh` → exit 1, `not found (run scripts/e2e/supabase-up.sh first)`.
5. Port parse + adb failure: `env E2E_ENV_FILE=<scratch>/out.json <repo>/scripts/e2e/adb-reverse.sh no-such-serial` → exit 1, `adb: device 'no-such-serial' not found` (proves the port was parsed and adb errors propagate). Do NOT run it against the running emulator.

- [ ] **Step 6: Commit** (`git -C <repo> add scripts/e2e`; message in `<scratch>/commit-3.txt`)

```
feat(e2e): one-command local Supabase up/reset, parity wrapper, adb reverse (#427)

scripts/e2e/supabase-up.sh runs supabase start + db reset --local and
writes app/e2e.env.json; check-schema-parity.sh runs the parity tool
against supabase_db_<project_id>; adb-reverse.sh forwards the API port
so http://127.0.0.1 works on the emulator too. All honour
SUPABASE_WORKDIR so an isolated stack can be targeted.

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>
```

---

### Task 4: Android debug-only cleartext allowance

**Files:**
- Create: `app/android/app/src/debug/res/xml/network_security_config.xml`
- Modify: `app/android/app/src/debug/AndroidManifest.xml`
- Unchanged (verify): `app/android/app/src/main/AndroidManifest.xml`, `app/android/app/src/profile/AndroidManifest.xml`

- [ ] **Step 1: Create the config**

```xml
<?xml version="1.0" encoding="utf-8"?>
<!-- Debug builds only (issue #427): allow plain HTTP to a local Supabase
     stack. 127.0.0.1 / localhost cover web-style URLs used with
     `adb reverse`; 10.0.2.2 is the emulator's alias for the host. Every other
     host keeps Android's default (cleartext blocked on API 28+). -->
<network-security-config>
    <domain-config cleartextTrafficPermitted="true">
        <domain includeSubdomains="false">127.0.0.1</domain>
        <domain includeSubdomains="false">localhost</domain>
        <domain includeSubdomains="false">10.0.2.2</domain>
    </domain-config>
</network-security-config>
```

- [ ] **Step 2: Point the debug manifest at it** — keep the existing comment + INTERNET permission; add after the `<uses-permission>` line:

```xml
    <!-- Local Supabase E2E (issue #427): debug-only cleartext allowance, see
         res/xml/network_security_config.xml. Release/profile builds never
         merge this attribute. -->
    <application android:networkSecurityConfig="@xml/network_security_config" />
```

- [ ] **Step 3: Build debug APK**

Run: `env -C <repo>/app <flutter> build apk --debug` (timeout 600000)
Expected: `✓ Built build/app/outputs/flutter-apk/app-debug.apk`.

- [ ] **Step 4: Verify merged debug manifest has the config**

Run: `grep -c "networkSecurityConfig=\"@xml/network_security_config\"" <repo>/app/build/app/intermediates/merged_manifest/debug/processDebugMainManifest/AndroidManifest.xml`
Expected: `1`. (If the path differs on this AGP version, locate it with `find <repo>/app/build/app/intermediates -path "*merged_manifest*debug*" -name AndroidManifest.xml`.)

- [ ] **Step 5: Build release APK**

Run: `env -C <repo>/app <flutter> build apk --release` (timeout 600000; signs with debug keys per `build.gradle.kts`)
Expected: `✓ Built build/app/outputs/flutter-apk/app-release.apk`.

- [ ] **Step 6: Verify merged release manifest has no cleartext flag**

Run: `grep -c -E "networkSecurityConfig|usesCleartextTraffic" <repo>/app/build/app/intermediates/merged_manifest/release/processReleaseMainManifest/AndroidManifest.xml`
Expected: `0` (grep exit 1 is the pass condition). Locate with `find … -path "*merged_manifest*release*"` if needed.
Run: `git -C <repo> diff --exit-code origin/master -- app/android/app/src/main app/android/app/src/profile` → exit 0, no output.
Observation only (do not fix, out of scope): run `grep -c "android.permission.INTERNET" <same release manifest>` and record the count in the PR body's "Observations" (the main manifest itself declares no INTERNET permission).

- [ ] **Step 7: Commit** (`git -C <repo> add app/android/app/src/debug`; message in `<scratch>/commit-4.txt`)

```
feat(android): debug-only cleartext to local Supabase hosts (#427)

Debug builds may use plain HTTP to 127.0.0.1, localhost and 10.0.2.2 so
the app can reach a local Supabase stack from the emulator. The release
and profile manifests are unchanged; the merged release manifest has no
networkSecurityConfig or usesCleartextTraffic.

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>
```

---

### Task 5: Justfile recipes, docs, CLAUDE.md pointer

**Files:**
- Modify: `Justfile` (new section before `# --- Diagnostics ---`)
- Create: `docs/testing/local-supabase-e2e.md`
- Modify: `CLAUDE.md` (Commands section, after the paragraph that starts "A `Justfile` at the repo root")

**Interfaces:**
- Consumes: the three scripts from Task 3. Existing recipes (`supabase-down`, `run-emulator`) stay unchanged; `adb-reverse` gains a `port` parameter (revised in review).

- [ ] **Step 1: Add the Justfile section** (4-space recipe indent like the rest of the file):

```just
# --- Local E2E backend (issue #427, docs/testing/local-supabase-e2e.md) ---

# Start + reset local Supabase, write app/e2e.env.json, check schema parity.
e2e-up:
    scripts/e2e/supabase-up.sh
    scripts/e2e/check-schema-parity.sh

# Fail if supabase/schema.sql declares an object the local DB lacks.
e2e-parity:
    scripts/e2e/check-schema-parity.sh

# Android: first `just adb-reverse <serial>` so the file's 127.0.0.1 URL works.
# Run the app against the local stack (after e2e-up).
e2e-run device="chrome":
    cd {{app_dir}} && flutter run --dart-define-from-file=e2e.env.json -d {{device}}
```

Verify (no execution): `just --justfile <repo>/Justfile --list` lists the three `e2e-*` recipes with their comments; `just --justfile <repo>/Justfile --dry-run e2e-up` prints the two script lines and exits 0 without running them.

- [ ] **Step 2: Create `docs/testing/local-supabase-e2e.md`** with this content:

~~~~markdown
# Local Supabase stack for E2E (issue #427)

Part of epic #425. Runs the real app (web and Android emulator) against a local Supabase stack, with no production credentials.

## One command

```bash
just e2e-up            # or: scripts/e2e/supabase-up.sh, then scripts/e2e/check-schema-parity.sh
```

`scripts/e2e/supabase-up.sh`:

1. `supabase start`: a no-op when the stack is already running.
2. `supabase db reset --local`: re-applies `supabase/migrations/` and `supabase/seed.sql`. **This wipes the stack's data.**
3. Writes `app/e2e.env.json` (git-ignored) from `supabase status -o env`. The file holds only `SUPABASE_URL` and the anon `SUPABASE_KEY`. It refuses a non-local URL and never contains the service-role key. Tools that need the service-role key (e.g. the seed script, #428) read it from `supabase status -o env` themselves.

Every step exits non-zero on failure.

`scripts/e2e/check-schema-parity.sh` then fails (exit 1) when any table, function, type, trigger, RLS flag or RLS policy declared in `supabase/schema.sql` is missing from the migrated DB. It lists every missing object, e.g. `table|pending_reviews` or `policy|brands|brands_admin_insert`. The fix is a new migration in `supabase/migrations/`. It reads the DB through `docker exec supabase_db_<project_id> psql`, so no host `psql` is needed. The parser is unit-tested in `app/test/tool/schema_parity_test.dart`.

Requirements: Docker, the Supabase CLI, Flutter (its `dart` on `PATH`), and `adb` for Android.

## Run the app

From `app/`:

```bash
flutter run --dart-define-from-file=e2e.env.json -d chrome          # or: just e2e-run chrome
```

### Android emulator

Recommended: `adb reverse`, so the same `http://127.0.0.1:54321` URL works on web and Android.

```bash
just adb-reverse emulator-5554                                       # or: adb -s emulator-5554 reverse tcp:54321 tcp:54321
flutter run --dart-define-from-file=e2e.env.json -d emulator-5554   # from app/
```

`adb reverse` does not survive an emulator restart or a device reconnect, so re-run it after either. Remove it with `adb -s emulator-5554 reverse --remove tcp:54321`.

Alternative without `adb reverse`: the emulator reaches the host at `10.0.2.2`. Pass both defines explicitly instead of the file (this is what `just run-emulator` does):

```bash
flutter run --dart-define=SUPABASE_URL=http://10.0.2.2:54321 --dart-define=SUPABASE_KEY=<anon key from app/e2e.env.json> -d emulator-5554
```

The local stack is plain HTTP, and Android blocks cleartext on API 28+. **Debug builds only** allow cleartext to `127.0.0.1`, `localhost` and `10.0.2.2` (`app/android/app/src/debug/res/xml/network_security_config.xml`). Release and profile builds are unchanged.

## Checking an anonymous session

The app signs in anonymously on start (`AuthService.ensureSession`). Each run should add a row:

```bash
docker exec supabase_db_allergy-detector psql -U postgres -d postgres -c "select id, is_anonymous, created_at from auth.users order by created_at desc limit 5;"
```

## Ports (`supabase/config.toml`)

| Port | Service | Notes |
|---|---|---|
| 54321 | API gateway (Kong): REST `/rest/v1`, Auth `/auth/v1`, Storage, Realtime, GraphQL | The only port the app uses |
| 54322 | Postgres | `postgresql://postgres:postgres@127.0.0.1:54322/postgres` |
| 54320 | Shadow DB | `supabase db diff` only |
| 54323 | Studio | Web UI |
| 54324 | Mailpit (`[inbucket]`) | Email testing UI |
| 54327 | Analytics (Logflare) | |
| 54329 | Connection pooler | Disabled (`[db.pooler] enabled = false`) |
| 8083 | Edge runtime inspector | Only when serving functions with `--inspect` |

## Teardown

```bash
supabase stop                 # from the repo root (or: just supabase-down); data volumes are kept
supabase stop --no-backup     # also deletes the data volumes
```

Never use `supabase stop --all`: it stops every Supabase project on the machine.

## Isolated stack (leave a shared stack alone)

`supabase-up.sh` and `check-schema-parity.sh` take the stack location from `SUPABASE_WORKDIR` (the directory that contains `supabase/`). To run a second, throwaway stack next to a shared one, copy `supabase/` and give it its own `project_id` and ports:

```bash
mkdir -p /tmp/e2e-stack
cp -r supabase /tmp/e2e-stack/supabase
sed -i -E -e 's/^project_id = "allergy-detector"/project_id = "allergy-detector-scratch"/' -e 's/^(port|shadow_port) = 54([0-9]{3})$/\1 = 55\2/' /tmp/e2e-stack/supabase/config.toml
SUPABASE_WORKDIR=/tmp/e2e-stack E2E_ENV_FILE=/tmp/e2e-stack/e2e.env.json scripts/e2e/supabase-up.sh
SUPABASE_WORKDIR=/tmp/e2e-stack scripts/e2e/check-schema-parity.sh
supabase --workdir /tmp/e2e-stack stop --no-backup
```

The copy's API is then on `http://127.0.0.1:55321`, and the parity check targets `supabase_db_allergy-detector-scratch`.
~~~~

- [ ] **Step 3: CLAUDE.md pointer** — insert after the paragraph starting "A `Justfile` at the repo root wraps…":

```markdown
Local E2E backend (issue #427): `just e2e-up` starts and resets the local Supabase stack, writes the git-ignored `app/e2e.env.json` (use it with `flutter run --dart-define-from-file=e2e.env.json`), and runs the schema parity check. `db reset` wipes the stack's data, so point `SUPABASE_WORKDIR` at a scratch copy when a shared stack is running. See `docs/testing/local-supabase-e2e.md` for emulator `adb reverse`, ports and teardown.
```

- [ ] **Step 4: Commit** (`git -C <repo> add Justfile docs/testing/local-supabase-e2e.md CLAUDE.md`; message in `<scratch>/commit-5.txt`)

```
docs(e2e): local Supabase E2E workflow, ports, teardown; just recipes (#427)

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>
```

---

### Task 6: Isolated-stack end-to-end verification (throwaway stack, then teardown)

No files change. Record every output for the PR body. Pre-check: `docker ps --format "{{.Names}}"` and `ss -ltn` — the shared `supabase_*_allergy-detector` containers may be running; ports 55320-55329 must be free. If a 553xx port is taken, pick another free prefix (e.g. 56) and adjust the `sed` and the URLs below.

- [ ] **Step 1: Build the scratch copy** (one command each)

1. `mkdir -p <scratch>/verify427`
2. `cp -r <repo>/supabase <scratch>/verify427/supabase`
3. `rm -rf <scratch>/verify427/supabase/.temp <scratch>/verify427/supabase/.branches` (may not exist; ok)
4. `sed -i -E -e 's/^project_id = "allergy-detector"/project_id = "allergy-detector-verify427"/' -e 's/^(port|shadow_port) = 54([0-9]{3})$/\1 = 55\2/' <scratch>/verify427/supabase/config.toml`
5. `grep -n -E "^(project_id|port|shadow_port) =" <scratch>/verify427/supabase/config.toml` → `project_id = "allergy-detector-verify427"`, ports `55321, 55322, 55320, 55329, 55323, 55324, 55327`, and no `543xx` left.

- [ ] **Step 2: The one command against the scratch stack**

Run: `env SUPABASE_WORKDIR=<scratch>/verify427 E2E_ENV_FILE=<scratch>/verify427/e2e.env.json <repo>/scripts/e2e/supabase-up.sh` (timeout 600000)
Expected: exit 0. The output includes `supabase start`, `Applying migration …` for all 5 migrations, `Seeding data from supabase/seed.sql`, and `Wrote <scratch>/verify427/e2e.env.json (SUPABASE_URL=http://127.0.0.1:55321)`.

- [ ] **Step 3: Dart-define file holds the anon key only**

Run: `python3 -c "import json,subprocess,sys; s=json.loads(subprocess.run(['supabase','--workdir',sys.argv[1],'status','-o','json'],capture_output=True,text=True,check=True).stdout); raw=open(sys.argv[2]).read(); d=json.loads(raw); assert sorted(d)==['SUPABASE_KEY','SUPABASE_URL'], sorted(d); assert d['SUPABASE_KEY']==s['ANON_KEY']; assert d['SUPABASE_URL']==s['API_URL']; assert s['SERVICE_ROLE_KEY'] not in raw; print('dart-define file OK:', d['SUPABASE_URL'])" <scratch>/verify427 <scratch>/verify427/e2e.env.json`
Expected: `dart-define file OK: http://127.0.0.1:55321`.

- [ ] **Step 4: Parity passes on the fresh stack**

Run: `env SUPABASE_WORKDIR=<scratch>/verify427 <repo>/scripts/e2e/check-schema-parity.sh`
Expected: exit 0, `Schema parity OK: all 45 objects declared in …/schema.sql exist in supabase_db_allergy-detector-verify427.`

- [ ] **Step 5: Allergen catalog via REST with the anon key** (what onboarding loads)

Run: `python3 -c "import json,sys,urllib.request as u; d=json.load(open(sys.argv[1])); r=u.Request(d['SUPABASE_URL']+'/rest/v1/allergens?select=name_en&order=name_en', headers={'apikey': d['SUPABASE_KEY']}); rows=json.load(u.urlopen(r)); print(len(rows), [x['name_en'] for x in rows]); sys.exit(0 if len(rows)==8 else 1)" <scratch>/verify427/e2e.env.json`
Expected: `8 ['Dairy', 'Eggs', 'Fish', 'Gluten', 'Peanuts', 'Sesame', 'Soy', 'Tree Nuts']`.

- [ ] **Step 6: Anonymous sign-in creates `auth.users` + `profiles` rows** (the request `AuthService.signInAnonymously()` makes)

Run: `python3 -c "import json,sys,urllib.request as u; d=json.load(open(sys.argv[1])); r=u.Request(d['SUPABASE_URL']+'/auth/v1/signup', data=b'{}', method='POST', headers={'apikey': d['SUPABASE_KEY'], 'Content-Type': 'application/json'}); b=json.load(u.urlopen(r)); print('is_anonymous =', b['user']['is_anonymous']); sys.exit(0 if b['user']['is_anonymous'] else 1)" <scratch>/verify427/e2e.env.json`
Expected: `is_anonymous = True`. (On a KeyError, print the body and investigate. Do not change the assertion.)
Run: `docker exec supabase_db_allergy-detector-verify427 psql -U postgres -d postgres -At -c "select (select count(*) from auth.users where is_anonymous) || ' anon users, ' || (select count(*) from public.profiles) || ' profiles'"`
Expected: `1 anon users, 1 profiles`.

- [ ] **Step 7: Negative test — parity fails when objects are dropped**

1. `docker exec supabase_db_allergy-detector-verify427 psql -U postgres -d postgres -v ON_ERROR_STOP=1 -c "drop table public.feedback_reports"` → `DROP TABLE`
2. `docker exec supabase_db_allergy-detector-verify427 psql -U postgres -d postgres -v ON_ERROR_STOP=1 -c "drop policy brands_admin_insert on public.brands"` → `DROP POLICY`
3. `env SUPABASE_WORKDIR=<scratch>/verify427 <repo>/scripts/e2e/check-schema-parity.sh` → **exit 1**, stderr lists `  - policy|brands|brands_admin_insert` and `  - table|feedback_reports`.

- [ ] **Step 8: Re-running the one command restores parity** (proves the reset is repeatable)

1. `env SUPABASE_WORKDIR=<scratch>/verify427 E2E_ENV_FILE=<scratch>/verify427/e2e.env.json <repo>/scripts/e2e/supabase-up.sh` → exit 0 (`start` reports it is already running, then the reset runs).
2. `env SUPABASE_WORKDIR=<scratch>/verify427 <repo>/scripts/e2e/check-schema-parity.sh` → exit 0, `Schema parity OK: all 45 objects …`.

- [ ] **Step 9: Web build with the dart-define file**

Run: `env -C <repo>/app <flutter> build web --no-tree-shake-icons --dart-define-from-file=<scratch>/verify427/e2e.env.json` (timeout 600000)
Expected: `✓ Built build/web`.

- [ ] **Step 10: Tear down the throwaway stack only**

1. `supabase --workdir <scratch>/verify427 stop --no-backup` → exit 0. (Never pass `--all`, and never use the repo workdir.)
2. `docker ps -a --filter name=verify427 --format "{{.Names}}"` → empty.
3. `docker volume ls --filter name=verify427 -q` → empty.
4. `docker ps --filter name=supabase_db_allergy-detector --format "{{.Names}}"` → the shared `supabase_db_allergy-detector` is still listed if it was running in the pre-check (it must not have been touched).

---

### Task 7: Full verification, hygiene, plan commit

- [ ] **Step 1:** `env -C <repo>/app <flutter> pub get` → exit 0.
- [ ] **Step 2:** `env -C <repo>/app <flutter> analyze lib test tool` → `No issues found!`
- [ ] **Step 3:** `env -C <repo>/app <flutter> analyze` (whole package, as in CI; the baseline was clean) → `No issues found!`
- [ ] **Step 4:** `env -C <repo>/app <flutter> test` (timeout 600000) → `All tests passed!`. Record the count.
- [ ] **Step 5: Home-path self-check:** `git -C <repo> grep --untracked -n -e "/hom[e]/" -- docs/testing/local-supabase-e2e.md docs/superpowers/plans/2026-12-08-issue-427-local-supabase-e2e.md scripts/e2e app/tool app/test/tool app/android/app/src/debug Justfile CLAUDE.md .gitignore` → no output. (A broad `-- docs scripts app supabase` grep has many hits in older plans and in `docs/testing/e2e-framework-decision.md` on master. Those files are not touched here, so ignore them.) Also `git -C <repo> status --short` must not list `app/e2e.env.json`.
- [ ] **Step 6: A6:** N/A. No screen or UI changes, so `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` is untouched.
- [ ] **Step 7: Commit the plan:** `git -C <repo> add docs/superpowers/plans/2026-12-08-issue-427-local-supabase-e2e.md`, message in `<scratch>/commit-6.txt`:

```
docs(plan): implementation plan for local Supabase E2E stack (#427)

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>
```

---

### Task 8: Drift check, push, PR, issue hand-off

- [ ] **Step 1 (A7):** `git -C <repo> fetch origin` then `git -C <repo> log origin/master..HEAD --oneline` → only the 6 commits above. If any foreign commit appears, STOP: do not push, and report `STOPPED foreign commits on branch`.
- [ ] **Step 2 (A8):** `git -C <repo> push -u origin agent/issue-427-local-supabase-e2e` (never force-push).
- [ ] **Step 3:** Write `<scratch>/pr-body.md`, filling the bracketed results with the actual outputs from Tasks 4, 6 and 7:

```markdown
Closes #427

## Summary
- `scripts/e2e/supabase-up.sh` (`just e2e-up`): `supabase start` → `supabase db reset --local` → writes git-ignored `app/e2e.env.json` (`SUPABASE_URL` + anon `SUPABASE_KEY` only; refuses non-local URLs; never the service-role key). Exits non-zero on any failure. Honours `SUPABASE_WORKDIR` / `E2E_ENV_FILE`.
- Schema parity: `scripts/e2e/check-schema-parity.sh` → `app/tool/schema_parity.dart` fails when any table, function, type, trigger, RLS flag or RLS policy declared in `supabase/schema.sql` is absent from the migrated DB (via `docker exec supabase_db_<project_id> psql`). Parser unit-tested in `app/test/tool/schema_parity_test.dart`.
- Android: debug-only `network_security_config.xml` allowing cleartext to `127.0.0.1`, `localhost`, `10.0.2.2`. Main/profile manifests untouched.
- Emulator connectivity: the existing `just adb-reverse <serial> [port]` recipe, so a single `http://127.0.0.1:54321` URL works on web and Android. `10.0.2.2` documented as the alternative.
- Docs: `docs/testing/local-supabase-e2e.md` (usage, ports, teardown, isolated stack); `Justfile` `e2e-*` recipes; CLAUDE.md pointer.

## Verification
- `flutter analyze lib test tool`: [No issues found!]; `flutter analyze`: [No issues found!]
- `flutter test`: [N tests, all passed]
- Isolated throwaway stack (own project_id + 553xx ports; the shared stack was not touched):
  - one-command up/reset: [exit 0]; dart-define file holds only URL + anon key: [OK]
  - parity on the fresh stack: [OK, 45 objects]; after dropping `feedback_reports` + policy `brands_admin_insert`: [exit 1, both listed]; after re-running up: [OK]
  - REST `allergens` with the anon key: [8 seeded allergens]
  - anonymous sign-up via `/auth/v1/signup`: [is_anonymous = true; 1 `auth.users` row, 1 `profiles` row]
  - stack torn down with `supabase stop --no-backup`: [no verify427 containers/volumes left]
- `flutter build apk --debug`: merged debug manifest has `networkSecurityConfig`: [1]
- `flutter build apk --release`: merged release manifest has `networkSecurityConfig|usesCleartextTraffic`: [0]
- `flutter build web --dart-define-from-file=…`: [built]

## Manual checks left for a human
- [ ] `just e2e-up`, then `flutter run --dart-define-from-file=e2e.env.json -d chrome` (from `app/`): onboarding shows the 8-allergen grid from `seed.sql`, and a new anonymous row appears in local `auth.users`.
- [ ] Same on the `pixel` emulator after `just adb-reverse <serial>`: allergen grid loads, and a new anonymous `auth.users` row appears.
- (Automated runs were not done on a real Chrome window or the emulator. The REST and auth probes above exercise the same endpoints.)

## Observations (out of scope)
- [Merged release manifest INTERNET permission count: N]. `src/main/AndroidManifest.xml` declares no INTERNET permission. Worth a separate issue if the count is 0.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
```

Run: `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-427-local-supabase-e2e --title "feat(e2e): local Supabase stack — one-command up/reset, schema parity, emulator + web connectivity (#427)" --body-file <scratch>/pr-body.md` → prints the PR URL. Never merge.

- [ ] **Step 4 (A9):** Write `<scratch>/issue-comment.md` (`Implementation PR: <PR URL>. Manual chrome/emulator checks are listed in the PR body.`), then `gh issue comment 427 --repo Maortz/allergy-detector --body-file <scratch>/issue-comment.md`, then `gh issue edit 427 --repo Maortz/allergy-detector --remove-label agent-in-progress`.
