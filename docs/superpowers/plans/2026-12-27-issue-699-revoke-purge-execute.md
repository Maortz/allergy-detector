# Issue #699: Clients Cannot Run the Guest Clean-up Function Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking. In this pipeline the execution agent runs every task inline itself (no sub-agents).

**Goal:** `anon` and `authenticated` can no longer run `public.purge_abandoned_anonymous_users(interval)` (or the five SECURITY DEFINER trigger functions no client calls), the daily `pg_cron` job and the service role still can, and a test pins every SECURITY DEFINER function in `public` that a client role may run to an allow-list.

**Architecture:** One new idempotent migration of six `revoke execute ... from public, anon, authenticated` statements, mirrored in `supabase/schema.sql` next to each function. A text-based Dart test (no database) models Postgres + Supabase default privileges over `schema.sql` and over `supabase/migrations/` replayed in filename order, and compares the client-runnable SECURITY DEFINER functions with an allow-list. The real database is checked once on an isolated scratch Supabase stack (catalog query + REST calls without a session, as a guest and as a registered account), and the result goes in the PR body.

**Tech Stack:** Postgres / Supabase (PostgREST, GoTrue, pg_cron), Dart `flutter_test` (text tests under `app/test/tool/`), bash + curl + jq for the scratch-stack check.

**Spec:** GitHub issue #699 (`gh issue view 699 --repo Maortz/allergy-detector`). Background: #172 (the purge), `docs/testing/local-supabase-e2e.md` ("Isolated stack").

**Branch:** `agent/issue-699-revoke-purge-execute` already exists and is checked out (planning step A3 is done). It holds only the commit of this plan. Execution starts at Task 1.

## Global Constraints

- `<repo>` is the repository root in every command below. Never write an absolute local path or anything under the home directory in code, commits, the PR body or comments.
- ONE shell command per tool call. No `&&`, `;` or `|` chaining except where a step's command is written with a pipe on purpose.
- `flutter` / `dart` run from `<repo>/app` (use `env -C <repo>/app ...` or a tool whose working directory is `app/`; never prefix `cd app` when already there).
- NEVER run `supabase db reset`, `supabase stop` or `scripts/e2e/supabase-up.sh` against the shared local stack (project id `allergy-detector`, ports 543xx). Every database step uses the scratch copy at `/tmp/issue-699-stack` (project id `allergy-detector-issue-699`, ports 563xx) through `SUPABASE_WORKDIR` / `--workdir`, and tears down only that stack. Never `supabase stop --all`.
- Never push to the hosted Supabase project. The hosted push is left to the maintainer.
- Migration file name: `supabase/migrations/20261227000000_revoke_client_execute_on_internal_functions.sql`. It sorts after every migration on master (`20261225140000`) and in open PRs (`20261225150000`, `...160000`, `...170000`, `...180000`).
- The migration and every SQL line added to `schema.sql` are ASCII only (`report_images_schema_test.dart` lexes every migration and rejects non-ASCII outside comments; keep comments ASCII too).
- The six functions and their exact signatures: `purge_abandoned_anonymous_users(interval)`, `handle_new_user()`, `set_updated_at()`, `set_brands_last_updated()`, `guard_profiles_is_admin()`, `guard_feedback_reports_image_path()`. The issue names four; `set_updated_at()` and `set_brands_last_updated()` are the two other SECURITY DEFINER trigger functions on master that no client calls, so they are revoked too (the issue's criterion is "the other SECURITY DEFINER functions in public that no client calls"). Say so in the PR body.
- Do not change the grants of any other function (`is_admin`, `is_trusted_reviewer`, `add_product_with_allergens`, ... stay as they are).
- Commit footer: `Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>`.

## Review Focus

1. **A trigger must keep firing for a client write after its function loses client EXECUTE.** Postgres checks EXECUTE on a trigger function only at `CREATE TRIGGER`, not when it fires. Task 4's REST checks 6-10 prove it for all five trigger functions (guest sign-up, profile update, brand insert, report insert). If any fails, stop and report BLOCKED; do not re-grant.
2. **The cron job must still be able to run the purge.** Task 4 step 6-7 check `has_function_privilege(<job user>, ..., 'execute')` and run the job's command as that user.
3. **The service role must still be able to run the purge** (the issue: "Only the scheduled job and the service role can"). REST check 5.
4. **A future migration that adds a SECURITY DEFINER function without revoking it** must fail `flutter test`. The model test "a new SECURITY DEFINER function is open to both client roles" plus the two real-file tests cover it; the model throws on SQL it does not follow instead of passing.
5. **Open PRs merging after this one** (#696, #697 add client-callable SECURITY DEFINER functions) must not turn master red: `_openPrAllowList` admits exactly their functions with exactly their roles while they are missing or present. Covered by the real-file tests; re-checked in Task 6.

---

## File Structure

| File | Action | Responsibility |
|---|---|---|
| `app/test/tool/function_grants_support.dart` | Create | SQL statement splitter + privilege model: `sqlStatements`, `clientExecutableSecurityDefiners`. Test support only (not a `_test.dart` file, so `flutter test` does not run it, and `flutter analyze lib test` analyzes it). |
| `app/test/tool/security_definer_grants_test.dart` | Create | Unit tests of the model + the allow-list tests on `schema.sql` and the replayed migrations + the #699 migration content. |
| `supabase/migrations/20261227000000_revoke_client_execute_on_internal_functions.sql` | Create | The six revokes. |
| `supabase/schema.sql` | Modify | The same six revokes, each right after its function's `$$;` (around lines 480, 498, 518, 562, 706, 814 on master). |
| `/tmp/issue-699-stack/...` | Scratch, never committed | Isolated Supabase stack + `rest-check.sh`. |

No Flutter `lib/` code, screen, golden or spec doc changes.

---

### Task 1: The privilege model (test support) with its unit tests

**Files:**
- Create: `app/test/tool/function_grants_support.dart`
- Create: `app/test/tool/security_definer_grants_test.dart` (model group only in this task)

**Interfaces:**
- Produces (used by Task 3):
  - `const clientRoles = ['anon', 'authenticated'];`
  - `List<String> sqlStatements(String sql)`: the statements of `sql`, comments dropped, every string literal written as `''`, every dollar-quoted body written as `$$`, whitespace collapsed to one space, trimmed, lower case; empty statements skipped.
  - `Map<String, String> clientExecutableSecurityDefiners(String sql)`: function name -> client roles that may run it, sorted and joined with `', '` (`'anon, authenticated'` or `'authenticated'` or `'anon'`). Only SECURITY DEFINER functions in `public` with at least one client role are present.

- [ ] **Step 1: Write the failing model tests**

Create `app/test/tool/security_definer_grants_test.dart`:

```dart
// Issue #699. A SECURITY DEFINER function runs with its owner's rights, and
// one in `public` that anon or authenticated may run is a PostgREST RPC
// (purge_abandoned_anonymous_users let anyone delete every guest account).
// This pins every such function, in supabase/schema.sql and in
// supabase/migrations/ replayed in order, to an allow-list: a new SECURITY
// DEFINER function fails here until EXECUTE is revoked from public, anon
// and authenticated, or it is added to the allow-list on purpose. The
// database itself was checked on a scratch stack (PR #699's body).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'function_grants_support.dart';

/// A plpgsql function in `public` that does nothing.
String _fn(String name, {bool definer = true, String args = ''}) => '''
create or replace function public.$name($args)
returns void
language plpgsql
${definer ? "security definer " : ""}set search_path = ''
as \$\$ begin null; end; \$\$;
''';

Map<String, String> _run(String sql) => clientExecutableSecurityDefiners(sql);

void main() {
  group('sqlStatements', () {
    test('drops comments, blanks literals and collapses whitespace', () {
      expect(
        sqlStatements(
          "Revoke  EXECUTE on function public.f()\n  from anon; -- a note\n"
          "/* a; block */ select ';' ;",
        ),
        ['revoke execute on function public.f() from anon', "select ''"],
      );
    });
  });

  group('clientExecutableSecurityDefiners', () {
    test('a new SECURITY DEFINER function is open to both client roles', () {
      expect(_run(_fn('f')), {'f': 'anon, authenticated'});
    });

    test('a SECURITY INVOKER function is never listed', () {
      expect(_run(_fn('f', definer: false)), isEmpty);
    });

    test('revoking from public alone leaves the direct client grants', () {
      expect(
        _run('${_fn('f')}revoke execute on function public.f() from public;'),
        {'f': 'anon, authenticated'},
      );
    });

    test('revoke from public and anon, grant to authenticated', () {
      expect(
        _run('${_fn('f')}'
            'revoke execute on function public.f() from public, anon;\n'
            'grant execute on function public.f() to authenticated;'),
        {'f': 'authenticated'},
      );
    });

    test('revoking ALL PRIVILEGES from all three closes it, schema or not',
        () {
      expect(
        _run('${_fn('f')}'
            'revoke all privileges on function f() from public, anon, authenticated;'),
        isEmpty,
      );
    });

    test('CREATE OR REPLACE keeps the privileges, takes the SECURITY clause',
        () {
      const revoke = 'revoke execute on function public.f() '
          'from public, anon, authenticated;\n';
      expect(_run('${_fn('f')}$revoke${_fn('f')}'), isEmpty);
      expect(_run('${_fn('f')}${_fn('f', definer: false)}'), isEmpty);
      expect(
        _run('${_fn('f', definer: false)}${_fn('f')}'),
        {'f': 'anon, authenticated'},
      );
    });

    test('DROP FUNCTION forgets the privileges', () {
      expect(
        _run('${_fn('f')}'
            'revoke execute on function public.f() from public, anon, authenticated;\n'
            'drop function if exists public.f();\n'
            '${_fn('f')}'),
        {'f': 'anon, authenticated'},
      );
    });

    test('overloads are told apart by their number of input arguments', () {
      final both = _fn('f') +
          _fn('f', args: "p_id uuid, p_note text default 'a, b', out total bigint");
      const revokeTwo = 'revoke execute on function public.f(uuid, text) '
          'from public, anon, authenticated;\n';
      const revokeNone = 'revoke execute on function public.f() '
          'from public, anon, authenticated;\n';
      expect(_run('$both$revokeTwo'), {'f': 'anon, authenticated'});
      expect(_run('$both$revokeTwo$revokeNone'), isEmpty);
    });

    test('a multi-line revoke on an unqualified name is read', () {
      expect(
        _run('${_fn('f', args: 'a text, b uuid[]')}'
            'revoke execute on function f(\n  text, uuid[]\n) from public, anon;'),
        {'f': 'authenticated'},
      );
    });

    test('comments and function bodies are not statements', () {
      expect(
        _run('${_fn('f')}'
            '-- revoke execute on function public.f() from public, anon, authenticated;\n'
            '/* revoke all on function public.f() from public, anon, authenticated; */'),
        {'f': 'anon, authenticated'},
      );
      expect(
        _run("create or replace function public.g() returns text language sql\n"
            "as \$body\$ select 'security definer' \$body\$;"),
        isEmpty,
      );
    });

    test('functions outside public are ignored', () {
      expect(
        _run('create or replace function private.f() returns void '
            'language sql security definer as \$\$ select 1 \$\$;'),
        isEmpty,
      );
    });

    test('SQL the model does not follow throws', () {
      for (final sql in [
        'alter default privileges in schema public revoke execute on functions from anon;',
        'grant execute on all functions in schema public to anon;',
        '${_fn('f')}alter function public.f() security invoker;',
        '${_fn('f')}revoke execute on function public.f(), public.f() from anon;',
        '${_fn('f')}revoke execute on function public.f() from anon cascade;',
        "${_fn('f')}do \$\$ begin execute 'revoke execute on function public.f() from anon'; end \$\$;",
      ]) {
        expect(() => _run(sql), throwsUnsupportedError, reason: sql);
      }
    });
  });
}
```

- [ ] **Step 2: Run it to verify it fails**

Run (from `app/`): `flutter test test/tool/security_definer_grants_test.dart`
Expected: FAIL to load: `function_grants_support.dart` does not exist.

- [ ] **Step 3: Implement `app/test/tool/function_grants_support.dart`**

File header comment (ASCII), stating the model:

```dart
// Which SECURITY DEFINER functions in `public` the client roles may run,
// read from SQL text (issue #699). security_definer_grants_test.dart runs it
// on supabase/schema.sql and on supabase/migrations/ replayed in order.
//
// The model, after Postgres and Supabase defaults:
//   - a new function is executable by PUBLIC (Postgres) and directly by anon
//     and authenticated (Supabase's default privileges in `public`);
//   - a role may run a function when it holds EXECUTE itself or via PUBLIC;
//   - GRANT / REVOKE {EXECUTE | ALL [PRIVILEGES]} ON FUNCTION change that in
//     statement order; CREATE OR REPLACE keeps an existing function's
//     privileges and takes its new SECURITY clause; DROP FUNCTION removes it;
//   - functions are told apart by name and number of input arguments.
// SQL the model does not follow throws UnsupportedError, so a test fails
// instead of trusting a wrong answer: ALTER DEFAULT PRIVILEGES, ALTER
// FUNCTION ... SECURITY, a grant naming several functions or all functions,
// a grant with CASCADE / GRANT OPTION, and function grants in a DO block.
```

Pieces (private unless listed in Interfaces):

1. `class _Statement { final String text; final List<String> bodies; }` and `List<_Statement> _split(String sql)`: one left-to-right scan, in this order at each position:
   - `--` up to the next `\n` -> write one space;
   - `/*` up to the next `*/` -> one space (throw `UnsupportedError` if unterminated);
   - `'` -> skip the literal (a doubled `''` stays inside it) and write `''`;
   - `$` not preceded by `[A-Za-z0-9_$]` and matching `\$(?:[A-Za-z_][A-Za-z0-9_]*)?\$` as a prefix -> find the same delimiter after it (throw if missing), add the raw text between them to `bodies`, write ` $$ `;
   - `;` -> end the statement;
   - anything else -> copy.

   Each statement's `text` = collapse `\s+` to one space, trim, lower case; skip empty ones. `sqlStatements` returns the `text`s.

2. The model, applied to each statement in order with `final functions = <String, _Function>{}` keyed `'<name>/<input-arg count>'`, where `class _Function { bool securityDefiner; final Set<String> grantees = {'public', 'anon', 'authenticated'}; }`. Patterns, matched against `text` (whitespace is already single spaces):

   ```dart
   final _create = RegExp(r'^create (?:or replace )?function (?:(\w+) ?\. ?)?(\w+) ?\(');
   final _drop = RegExp(r'^drop function (?:if exists )?(?:(\w+) ?\. ?)?(\w+) ?(?:\(([^)]*)\))?');
   final _privilege = RegExp(
       r'^(grant|revoke) (?:execute|all(?: privileges)?) on function '
       r'(?:(\w+) ?\. ?)?(\w+) ?\(([^)]*)\) (?:to|from) ([\w ,]+)$');
   final _functionPrivilege = RegExp(
       r'\b(?:grant|revoke)\b.*?\bon (?:all )?(?:functions?|routines?|procedures?)\b');
   final _securityDefiner = RegExp(r'\bsecurity definer\b');
   ```

   Rules, first match wins (a schema group that is null or `public` counts as `public`; other schemas are ignored):
   - `text` starts with `do `: if any body, whitespace-collapsed and lower-cased, matches `_functionPrivilege` or contains `alter default privileges` -> throw. Otherwise ignore.
   - starts with `alter default privileges`, or starts with `alter function` and contains ` security ` -> throw.
   - `_create`: the input-arg count is the number of top-level comma-separated parts of the balanced `( ... )` that starts at `match.end - 1` (track `(`/`[` depth; literals are already `''`), not counting parts that start with `out `. `(functions[key] ??= _Function(definer)).securityDefiner = definer` where `definer = _securityDefiner.hasMatch(text)`.
   - `_drop`: with a type list, remove `'<name>/<count>'`; without one, remove every key of that name.
   - `_privilege`: split group 5 on `,` and trim; if any role does not match `^\w+$` -> throw (this catches `cascade`, `with grant option`). Key `'<name>/<count of group 4>'`; unknown key -> ignore; `grant` adds the roles to `grantees`, `revoke` removes them.
   - otherwise, `text` starts with `grant ` or `revoke ` and matches `_functionPrivilege` -> throw.

3. `clientExecutableSecurityDefiners`: run the model, then for every `securityDefiner` function take the `clientRoles` that are in `grantees` or whose `grantees` contain `public`; merge overloads by name (the part before `/`); return name -> sorted roles joined with `', '`, skipping empty ones.

- [ ] **Step 4: Run the model tests to verify they pass**

Run (from `app/`): `flutter test test/tool/security_definer_grants_test.dart`
Expected: all tests pass (13).

- [ ] **Step 5: Analyze the two files**

Run (from `app/`): `flutter analyze test/tool/function_grants_support.dart test/tool/security_definer_grants_test.dart`
Expected: `No issues found!`

- [ ] **Step 6: Commit**

```bash
git -C <repo> add app/test/tool/function_grants_support.dart app/test/tool/security_definer_grants_test.dart
git -C <repo> commit -m "test(db): model which SECURITY DEFINER functions clients may run (#699)" -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"
```
(Two commands, one per tool call.)

---

### Task 2: Reproduce the bug on a scratch stack (red, nothing committed)

**Files:** scratch only: `/tmp/issue-699-stack/` (a copy of `supabase/` from the branch, which has no fix yet) and `/tmp/issue-699-stack/rest-check.sh`.

**Interfaces:**
- Produces (used by Task 4): a running scratch stack, project id `allergy-detector-issue-699`, API on `http://127.0.0.1:56321`, DB container `supabase_db_allergy-detector-issue-699`; the script `/tmp/issue-699-stack/rest-check.sh` (prints `OK   <n> ...` / `FAIL <n> ...` lines, then `ALL OK` and exit 0, or `<k> check(s) failed` and exit 1; exit 2 on setup errors).

If `supabase`, `docker` or `jq` is missing, or Docker is not reachable, stop and return BLOCKED: the issue's acceptance criteria need this check.

- [ ] **Step 1: Check the tools**

Run, one per call: `supabase --version`, `docker info --format '{{.ServerVersion}}'`, `jq --version`.
Expected: each prints a version.

- [ ] **Step 2: Make sure the scratch name and port are free**

Run: `docker ps -a --filter name=allergy-detector-issue-699 --format '{{.Names}}'`
Expected: empty. If not empty, a previous run left it: run `supabase --workdir /tmp/issue-699-stack stop --no-backup` (only if `/tmp/issue-699-stack/supabase/config.toml` exists and names `allergy-detector-issue-699`), else stop and report.

Run: `ss -ltn sport = :56321`
Expected: no listener line.

- [ ] **Step 3: Copy `supabase/` into the scratch directory**

Run, one per call:
- `mkdir -p /tmp/issue-699-stack`
- `cp -r <repo>/supabase /tmp/issue-699-stack/supabase`
- `rm -rf /tmp/issue-699-stack/supabase/.temp /tmp/issue-699-stack/supabase/.branches` (drops any link to the hosted project from the copy)
- `sed -i -E -e 's/^project_id = "allergy-detector"/project_id = "allergy-detector-issue-699"/' -e 's/^(port|shadow_port) = 54([0-9]{3})$/\1 = 56\2/' /tmp/issue-699-stack/supabase/config.toml`
- `grep -n -E '^(project_id|port|shadow_port) ' /tmp/issue-699-stack/supabase/config.toml`

Expected from the grep: `project_id = "allergy-detector-issue-699"` and every port `56xxx` (56321, 56322, 56320, 56329, 56323, 56324, 56327). No `54xxx` line.

- [ ] **Step 4: Start the scratch stack (applies every master migration from scratch)**

Run (from `<repo>`, timeout 600000): `SUPABASE_WORKDIR=/tmp/issue-699-stack E2E_ENV_FILE=/tmp/issue-699-stack/e2e.env.json <repo>/scripts/e2e/supabase-up.sh`
Expected: ends with `Local Supabase is up.` and `Wrote /tmp/issue-699-stack/e2e.env.json (SUPABASE_URL=http://127.0.0.1:56321)`. `<repo>/app/e2e.env.json` is not touched.

- [ ] **Step 5: Write `/tmp/issue-699-stack/rest-check.sh`** (Write tool; never committed)

```bash
#!/usr/bin/env bash
# Issue #699 REST check, against the scratch stack only. Not committed.
set -uo pipefail
workdir=/tmp/issue-699-stack
status_env="$(supabase --workdir "$workdir" status -o env 2>/dev/null)" || {
  echo "the scratch stack is not running" >&2; exit 2; }
env_value() {
  local line
  line="$(grep -m1 -E "^$1=" <<<"$status_env" || true)"
  line="${line#*=}"; line="${line#\"}"
  printf '%s' "${line%\"}"
}
api="$(env_value API_URL)"
anon="$(env_value ANON_KEY)"; [ -n "$anon" ] || anon="$(env_value PUBLISHABLE_KEY)"
service="$(env_value SERVICE_ROLE_KEY)"; [ -n "$service" ] || service="$(env_value SECRET_KEY)"
case "$api" in
  http://127.0.0.1:56321 | http://localhost:56321) ;;
  *) echo "refusing API_URL '$api': the scratch stack is on port 56321" >&2; exit 2 ;;
esac
if [ -z "$anon" ] || [ -z "$service" ]; then echo "keys missing from supabase status" >&2; exit 2; fi

tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
failures=0
ok() { echo "OK   $1"; }
fail() { echo "FAIL $1"; failures=$((failures + 1)); }

# call <method> <path> <bearer> [json body] [extra header]: sets $code, body in $tmp/body.
call() {
  local key="$anon"
  [ "$3" = "$service" ] && key="$service"
  local args=(-s -o "$tmp/body" -w '%{http_code}' -X "$1" "$api$2"
    -H "apikey: $key" -H "Authorization: Bearer $3" -H 'Content-Type: application/json')
  [ -n "${4:-}" ] && args+=(-d "$4")
  [ -n "${5:-}" ] && args+=(-H "$5")
  code="$(curl "${args[@]}")"
}
body() { jq -r "$1" "$tmp/body" 2>/dev/null; }
seen() { head -c 200 "$tmp/body"; }

guest_token() {
  call POST /auth/v1/signup "$anon" '{}'
  [ "$code" = 200 ] && body '.access_token // empty'
}
g1="$(guest_token)"
g2="$(guest_token)"
email="issue699-$(date +%s)-$RANDOM@example.com"
password="Issue699-$RANDOM-pw"
call POST /auth/v1/admin/users "$service" \
  "$(jq -nc --arg e "$email" --arg p "$password" '{email:$e,password:$p,email_confirm:true}')"
case "$code" in 200 | 201) ;; *) echo "could not create the registered account (HTTP $code): $(seen)" >&2; exit 2 ;; esac
call POST '/auth/v1/token?grant_type=password' "$anon" \
  "$(jq -nc --arg e "$email" --arg p "$password" '{email:$e,password:$p}')"
registered="$(body '.access_token // empty')"
if [ -z "$g1" ] || [ -z "$g2" ] || [ -z "$registered" ]; then
  echo "could not sign in the test accounts" >&2; exit 2
fi

purge=/rest/v1/rpc/purge_abandoned_anonymous_users
refused() {
  call POST "$purge" "$2" '{"retention":"0 seconds"}'
  if { [ "$code" = 401 ] || [ "$code" = 403 ]; } && [ "$(body .code)" = 42501 ]; then
    ok "$1 (HTTP $code, 42501)"
  else
    fail "$1 (got HTTP $code: $(seen))"
  fi
}
refused '1 without a session the purge is refused' "$anon"
refused '2 a guest cannot run the purge' "$g1"
refused '3 a registered account cannot run the purge' "$registered"

call GET /auth/v1/user "$g1"
if [ "$code" = 200 ] && [ "$(body .is_anonymous)" = true ]; then ok '4 the guest still exists'
else fail "4 the guest still exists (got HTTP $code: $(seen))"; fi

call POST "$purge" "$service" '{"retention":"100 years"}'
if [ "$code" = 200 ] && [ "$(cat "$tmp/body")" = 0 ]; then ok '5 the service role still runs the purge (0 deleted)'
else fail "5 the service role still runs the purge (got HTTP $code: $(seen))"; fi

call GET /auth/v1/user "$g2"
g2_id="$(body '.id // empty')"
call GET "/rest/v1/profiles?select=id,is_admin,updated_at&id=eq.$g2_id" "$g2"
before="$(body '.[0].updated_at // empty')"
if [ "$code" = 200 ] && [ "$(body length)" = 1 ]; then ok '6 a guest sign-up still creates its profile (handle_new_user)'
else fail "6 a guest sign-up still creates its profile (got HTTP $code: $(seen))"; fi

call PATCH "/rest/v1/profiles?id=eq.$g2_id" "$g2" '{"display_name":"issue 699","is_admin":true}' 'Prefer: return=representation'
if [ "$code" = 200 ] && [ "$(body '.[0].is_admin')" = false ] && [ -n "$before" ] && [ "$(body '.[0].updated_at')" != "$before" ]; then
  ok '7 a profile update keeps is_admin false and stamps updated_at (guard_profiles_is_admin, set_updated_at)'
else fail "7 profile update triggers (got HTTP $code: $(seen))"; fi

call POST /rest/v1/brands "$g1" "$(jq -nc --arg n "issue 699 brand $RANDOM$RANDOM" '{name_he:$n}')" 'Prefer: return=representation'
if [ "$code" = 201 ] && [ -n "$(body '.[0].last_updated // empty')" ]; then ok '8 a contributor brand insert is stamped (set_brands_last_updated)'
else fail "8 contributor brand insert (got HTTP $code: $(seen))"; fi

call GET '/rest/v1/products?select=id&limit=1' "$anon"
product="$(body '.[0].id // empty')"
call POST /rest/v1/feedback_reports "$g1" \
  "$(jq -nc --arg p "$product" '{product_id:$p,message:"issue 699",image_path:"00000000-0000-0000-0000-000000000000/x.jpg"}')"
if [ "$(body .code)" = 42501 ] && [[ "$(body .message)" == *"image_path must name"* ]]; then
  ok '9 a report naming an image of another account is refused (guard_feedback_reports_image_path)'
else fail "9 report image guard (got HTTP $code: $(seen))"; fi

call POST /rest/v1/feedback_reports "$g1" "$(jq -nc --arg p "$product" '{product_id:$p,message:"issue 699"}')"
if [ "$code" = 201 ]; then ok '10 a report without an image is accepted'
else fail "10 report without an image (got HTTP $code: $(seen))"; fi

call GET /auth/v1/user "$registered"
if [ "$code" = 200 ] && [ "$(body .is_anonymous)" = false ]; then ok '11 the registered account still exists'
else fail "11 the registered account still exists (got HTTP $code: $(seen))"; fi

if [ "$failures" -eq 0 ]; then echo 'ALL OK'; else echo "$failures check(s) failed"; exit 1; fi
```

- [ ] **Step 6: Run it on the unfixed stack**

Run: `bash /tmp/issue-699-stack/rest-check.sh`
Expected (the bug reproduced): exit 1; line `FAIL 1 without a session the purge is refused (got HTTP 200: <n>)` with `<n>` >= 2 (the guests were deleted). Checks 2-4 and others may FAIL too, because the guests are gone. Copy line 1 for the PR body. Leave the stack running for Task 4.

If line 1 is `OK`, the bug does not reproduce: stop, tear down (Task 4 step 9), and report what you saw.

---

### Task 3: The migration, `schema.sql`, and the allow-list tests

**Files:**
- Modify: `app/test/tool/security_definer_grants_test.dart` (add the real-file group)
- Create: `supabase/migrations/20261227000000_revoke_client_execute_on_internal_functions.sql`
- Modify: `supabase/schema.sql` (six insertions)

**Interfaces:**
- Consumes: `sqlStatements`, `clientExecutableSecurityDefiners` (Task 1).

- [ ] **Step 1: Add the failing real-file tests**

In `security_definer_grants_test.dart`, add above `void main()`:

```dart
// `flutter test` runs from app/, so the repo's supabase/ is one level up.
const _schemaPath = '../supabase/schema.sql';
const _migrationsDir = '../supabase/migrations';
const _migrationPath = '$_migrationsDir/'
    '20261227000000_revoke_client_execute_on_internal_functions.sql';

/// The SECURITY DEFINER functions in `public` that clients may run, and who.
/// The app calls them, or RLS and storage policies call them as the client
/// role. Adding one here is a security decision: say why in the PR.
const _allowList = <String, String>{
  'add_product_with_allergens': 'anon, authenticated',
  'feedback_report_image_paths': 'authenticated',
  'is_admin': 'anon, authenticated',
  'is_trusted_reviewer': 'anon, authenticated',
  'propose_product_correction': 'authenticated',
  'report_image_uploads_today': 'authenticated',
  'review_queue': 'authenticated',
  'vote_on_revision': 'authenticated',
};

/// Client functions of PRs that were still open when #699 merged. Each may
/// be missing; when present it must have exactly these roles. Move an entry
/// into [_allowList] once its PR has merged.
const _openPrAllowList = <String, String>{
  'my_contributions': 'authenticated', // PR #696
  'my_votes': 'authenticated', // PR #696
  'current_product_photo_folder': 'authenticated', // PR #697
  'product_photo_folder': 'authenticated', // PR #697
  'product_photo_uploads_today': 'authenticated', // PR #697
};

/// No client calls these: the purge runs from pg_cron, the rest are triggers.
const _revoked = [
  'purge_abandoned_anonymous_users(interval)',
  'handle_new_user()',
  'set_updated_at()',
  'set_brands_last_updated()',
  'guard_profiles_is_admin()',
  'guard_feedback_reports_image_path()',
];

String _revoke(String signature) => 'revoke execute on function '
    'public.$signature from public, anon, authenticated';

Map<String, String> _expected(Map<String, String> actual) => {
      ..._allowList,
      for (final MapEntry(:key, :value) in _openPrAllowList.entries)
        if (actual.containsKey(key)) key: value,
    };

const _howToFix = 'a SECURITY DEFINER function in public is an RPC for every '
    'client: revoke execute on it from public, anon, authenticated, or add '
    'it to _allowList on purpose';
```

and inside `main()`, after the model group:

```dart
  group('SECURITY DEFINER functions clients may run (#699)', () {
    test('schema.sql opens only the allow-listed ones', () {
      final actual =
          clientExecutableSecurityDefiners(File(_schemaPath).readAsStringSync());
      expect(actual, _expected(actual), reason: _howToFix);
    });

    test('the migrations, replayed in order, open only the allow-listed ones',
        () {
      final files = Directory(_migrationsDir)
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.sql'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));
      final actual = clientExecutableSecurityDefiners(
        files.map((f) => f.readAsStringSync()).join('\n;\n'),
      );
      expect(actual, _expected(actual), reason: _howToFix);
    });

    test('the #699 migration only revokes client EXECUTE, so it can re-run',
        () {
      expect(
        sqlStatements(File(_migrationPath).readAsStringSync()),
        unorderedEquals(_revoked.map(_revoke)),
      );
    });

    test('schema.sql carries the same revokes', () {
      expect(
        sqlStatements(File(_schemaPath).readAsStringSync()),
        containsAll(_revoked.map(_revoke)),
      );
    });
  });
```

- [ ] **Step 2: Run them to verify they fail for the right reason**

Run (from `app/`): `flutter test test/tool/security_definer_grants_test.dart`
Expected: the 13 model tests pass; the two allow-list tests FAIL, and in both the actual map is the allow-list plus exactly these six extra entries, each `'anon, authenticated'`: `purge_abandoned_anonymous_users`, `handle_new_user`, `set_updated_at`, `set_brands_last_updated`, `guard_profiles_is_admin`, `guard_feedback_reports_image_path`; the migration test FAILS with `PathNotFoundException`; the schema test FAILS (revokes missing).
If the actual map has any other difference, or a test throws `UnsupportedError`, the model or the allow-list is wrong: use superpowers:systematic-debugging before going on (do not widen the allow-list to make it pass).

- [ ] **Step 3: Create the migration**

`supabase/migrations/20261227000000_revoke_client_execute_on_internal_functions.sql` (ASCII only):

```sql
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
```

- [ ] **Step 4: Add the revokes to `supabase/schema.sql`**

Six Edit-tool insertions, each anchored on the function's closing `$$;` plus the unique line that follows it on master. Insert, between `$$;` + blank line and that line, the revoke and a blank line:

| Anchor (old_string) | Insert before the second line |
|---|---|
| `$$;\n\ncreate trigger on_auth_user_created` | `-- Trigger and cron functions are not client RPCs (issue #699).\n-- Migration: supabase/migrations/20261227000000_revoke_client_execute_on_internal_functions.sql (issue #699).\nrevoke execute on function public.handle_new_user() from public, anon, authenticated;\n\n` |
| `$$;\n\ncreate trigger profiles_set_updated_at` | `revoke execute on function public.set_updated_at() from public, anon, authenticated;\n\n` |
| `$$;\n\ncreate trigger brands_set_last_updated` | `revoke execute on function public.set_brands_last_updated() from public, anon, authenticated;\n\n` |
| `$$;\n\ncreate trigger profiles_guard_is_admin\n` | `revoke execute on function public.guard_profiles_is_admin() from public, anon, authenticated;\n\n` |
| `$$;\n\n-- Schedule the daily purge with pg_cron.` | `-- Only pg_cron (as the owner) and the service role run the purge: as a\n-- client RPC it let anyone delete every guest account (issue #699).\nrevoke execute on function public.purge_abandoned_anonymous_users(interval) from public, anon, authenticated;\n\n` |
| `$$;\n\ncreate trigger feedback_reports_guard_image_path` | `revoke execute on function public.guard_feedback_reports_image_path() from public, anon, authenticated;\n\n` |

Each `revoke` line must read exactly as in the migration (the schema test compares normalized statements).

- [ ] **Step 5: Run the file's tests to verify they pass**

Run (from `app/`): `flutter test test/tool/security_definer_grants_test.dart`
Expected: all 17 tests pass.

- [ ] **Step 6: Run the other schema text tests**

Run (from `app/`): `flutter test test/tool`
Expected: all pass (in particular `report_images_schema_test.dart`, `brands_*_test.dart`, `feedback_reports_rls_schema_test.dart`, `add_product_pending_review_rpc_test.dart`, `schema_parity_test.dart`).

- [ ] **Step 7: Commit**

```bash
git -C <repo> add supabase/migrations/20261227000000_revoke_client_execute_on_internal_functions.sql supabase/schema.sql app/test/tool/security_definer_grants_test.dart
git -C <repo> commit -m "fix(security): clients can no longer run the guest clean-up function (#699)" -m "Revoke EXECUTE from public, anon and authenticated on purge_abandoned_anonymous_users(interval) and the five SECURITY DEFINER trigger functions; pin the client-runnable SECURITY DEFINER functions to an allow-list." -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"
```
(Two commands, one per tool call.)

---

### Task 4: Verify the fix on the scratch stack, then tear it down (nothing committed)

**Interfaces:**
- Consumes: the scratch stack and `rest-check.sh` from Task 2.

- [ ] **Step 1: Copy the fix into the scratch copy**

Run, one per call:
- `cp <repo>/supabase/migrations/20261227000000_revoke_client_execute_on_internal_functions.sql /tmp/issue-699-stack/supabase/migrations/`
- `cp <repo>/supabase/schema.sql /tmp/issue-699-stack/supabase/schema.sql`

- [ ] **Step 2: Re-apply every migration from scratch on the scratch stack**

Run (timeout 600000): `SUPABASE_WORKDIR=/tmp/issue-699-stack E2E_ENV_FILE=/tmp/issue-699-stack/e2e.env.json <repo>/scripts/e2e/supabase-up.sh`
Expected: `Local Supabase is up.`, no migration error ("all migrations apply from scratch").

- [ ] **Step 3: Schema parity**

Run: `SUPABASE_WORKDIR=/tmp/issue-699-stack <repo>/scripts/e2e/check-schema-parity.sh`
Expected: `Schema parity OK: all <n> objects declared in ... exist in supabase_db_allergy-detector-issue-699.`

- [ ] **Step 4: The client-runnable SECURITY DEFINER functions in the database**

Run:
`docker exec supabase_db_allergy-detector-issue-699 psql -U postgres -d postgres -X -A -t -c "select p.proname, string_agg(r.rolname, ',' order by r.rolname) from pg_proc p join pg_namespace n on n.oid = p.pronamespace cross join (values ('anon'), ('authenticated')) as r(rolname) where n.nspname = 'public' and p.prosecdef and has_function_privilege(r.rolname, p.oid, 'execute') group by p.proname order by 1;"`

Expected, exactly (the allow-list):
```
add_product_with_allergens|anon,authenticated
feedback_report_image_paths|authenticated
is_admin|anon,authenticated
is_trusted_reviewer|anon,authenticated
propose_product_correction|authenticated
report_image_uploads_today|authenticated
review_queue|authenticated
vote_on_revision|authenticated
```
Any other line means the text model and the database disagree: stop and debug (superpowers:systematic-debugging).

- [ ] **Step 5: The six functions, per role**

Run:
`docker exec supabase_db_allergy-detector-issue-699 psql -U postgres -d postgres -X -A -t -c "select p.proname, has_function_privilege('anon', p.oid, 'execute'), has_function_privilege('authenticated', p.oid, 'execute'), has_function_privilege('service_role', p.oid, 'execute') from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname in ('purge_abandoned_anonymous_users', 'handle_new_user', 'set_updated_at', 'set_brands_last_updated', 'guard_profiles_is_admin', 'guard_feedback_reports_image_path') order by 1;"`

Expected: six lines; the 2nd and 3rd fields are `f` on every line; `purge_abandoned_anonymous_users|f|f|t`. Record the output for the PR body.

- [ ] **Step 6: The cron job can still run the purge**

Run:
`docker exec supabase_db_allergy-detector-issue-699 psql -U postgres -d postgres -X -A -t -c "select j.username, has_function_privilege(j.username, 'public.purge_abandoned_anonymous_users(interval)', 'execute'), j.command from cron.job j where j.jobname = 'purge-abandoned-anonymous-users';"`

Expected: one line `<job user>|t| select public.purge_abandoned_anonymous_users(); ` (`<job user>` is `postgres` on a local stack).

- [ ] **Step 7: Run the job's command as the job's user**

Run (if the job user is `postgres`):
`docker exec supabase_db_allergy-detector-issue-699 psql -U postgres -d postgres -X -A -t -c "select public.purge_abandoned_anonymous_users('100 years');"`
If the job user is another role `R`, use `-c "set role R; select public.purge_abandoned_anonymous_users('100 years');"` instead.
Expected: `0` (ran, deleted nothing).

- [ ] **Step 8: REST check on the fixed stack**

Run: `bash /tmp/issue-699-stack/rest-check.sh`
Expected: eleven `OK` lines (1-3 read `(HTTP 401, 42501)` or `(HTTP 403, 42501)`), then `ALL OK`, exit 0. Copy the output for the PR body.
If 1-3 refuse with another code (for example `PGRST202`), record it, stop and report: the issue expects `42501`.
If any of 6-10 fails, a trigger stopped firing: stop and report BLOCKED with the output; do not re-grant.

- [ ] **Step 9: Tear down only the scratch stack**

Run, one per call:
- `supabase --workdir /tmp/issue-699-stack stop --no-backup`
- `docker ps -a --filter name=allergy-detector-issue-699 --format '{{.Names}}'` -> expected empty
- `rm -rf /tmp/issue-699-stack`

Also run this step if any earlier step of Task 2 or 4 stopped the run after the stack was started.

---

### Task 5: Full verification

- [ ] **Step 1:** Run (from `app/`): `flutter pub get` -> exits 0.
- [ ] **Step 2:** Run (from `app/`): `flutter analyze lib test` -> `No issues found!`
- [ ] **Step 3:** Run (from `app/`, timeout 600000): `flutter test` -> `All tests passed!` (golden tests run under their own config; if a golden fails on this host for reasons unrelated to this change, re-run with `flutter test --exclude-tags golden`, as CI's blocking step does, and note it in the PR body).
- [ ] **Step 4:** Run: `git -C <repo> status --short` -> empty (nothing uncommitted; no `app/e2e.env.json` change).

---

### Task 6: A6 spec index, A7 drift check and open-PR re-check

- [ ] **Step 1 (A6):** No screen is affected (backend-only change), so `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` is NOT edited. Say so in the PR body.

- [ ] **Step 2:** Run: `git -C <repo> fetch origin`

- [ ] **Step 3:** Run: `git -C <repo> log origin/master..HEAD --oneline`
Expected: only this branch's commits (the plan commit and the Task 1 and Task 3 commits). Any other commit -> return `STOPPED foreign commits on the branch`.

- [ ] **Step 4:** Run: `git -C <repo> log HEAD..origin/master --oneline`
If empty, skip to Task 7. If master moved, run `git -C <repo> rebase origin/master` (allowed before the first push), then:
- Run: `git -C <repo> ls-tree --name-only origin/master supabase/migrations/` and check whether `20261225160000_add_my_contributions_functions.sql` (#696) or `20261225170000_add_product_photos.sql` (#697) is now on master. For each that is, move its entries from `_openPrAllowList` into `_allowList` in `security_definer_grants_test.dart`, and commit (`test(db): allow-list the merged #<n> client functions (#699)` + the footer).
- Re-run (from `app/`): `flutter test test/tool` -> all pass. A new failing entry means a newly merged migration opened a SECURITY DEFINER function: if it is meant for clients (its migration grants it on purpose), add it to `_allowList` with its roles; otherwise stop and report it.

---

### Task 7: A8 push and open the PR

- [ ] **Step 1:** Run: `git -C <repo> push -u origin agent/issue-699-revoke-purge-execute`

- [ ] **Step 2:** Write the PR body to a file outside the repo (Write tool, e.g. the session scratchpad), then run `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-699-revoke-purge-execute --title "fix(security): clients can no longer run the guest clean-up function (#699)" --body-file <that file>`.

Body (fill the bracketed parts with the real outputs from Tasks 2, 4 and 5; no local absolute paths):

```markdown
Closes #699

## What changed
- New migration `supabase/migrations/20261227000000_revoke_client_execute_on_internal_functions.sql` (idempotent: revokes only), mirrored in `supabase/schema.sql` next to each function: EXECUTE revoked from `public`, `anon`, `authenticated` on
  - `purge_abandoned_anonymous_users(interval)`: was a client RPC (anyone with the public key could delete every guest account);
  - the SECURITY DEFINER trigger functions `handle_new_user()`, `guard_profiles_is_admin()`, `guard_feedback_reports_image_path()`, plus `set_updated_at()` and `set_brands_last_updated()`, the two other trigger functions of the same kind that the issue's list did not name.
- `app/test/tool/security_definer_grants_test.dart` + `function_grants_support.dart`: models Postgres/Supabase default privileges over `schema.sql` and over the migrations replayed in order, and compares every SECURITY DEFINER function in `public` that `anon`/`authenticated` may run with an allow-list. SQL the model does not follow makes the test fail, not pass.
- The pg_cron job still runs the purge (as the owner) and the service role keeps its grant.

## Open PRs
`_openPrAllowList` admits the client functions of #696 (`my_contributions`, `my_votes`) and #697 (`product_photo_folder`, `current_product_photo_folder`, `product_photo_uploads_today`), with their exact roles, so either merge order keeps master green. #694 and #711 add no client-runnable SECURITY DEFINER function. A PR that adds a new one must revoke it or allow-list it.

## Verification
- `flutter analyze lib test`: [result]
- `flutter test`: [result]
- Scratch stack (isolated copy, own project id and ports, torn down afterwards):
  - before the fix: `[FAIL 1 line from Task 2]`
  - after the fix, all migrations applied from scratch; `check-schema-parity.sh`: [result]
  - client-runnable SECURITY DEFINER functions in the database: [Task 4 step 4 output] (= the allow-list)
  - the six functions (anon / authenticated / service_role): [Task 4 step 5 output]
  - cron job: [Task 4 step 6 output]; its command as the job user returned `0`
  - REST: [the eleven OK lines + ALL OK]
- No screen affected: the stitch-screens index is unchanged.

## Not done here
The hosted database still has the exposure (anon and authenticated have EXECUTE there, no users yet). Pushing this migration to the hosted project is left to the maintainer.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
```

Expected: `gh` prints the PR URL. Record it.

---

### Task 8: A9 link, release the claim, leave the tree clean

- [ ] **Step 1:** Run: `gh issue comment 699 --repo Maortz/allergy-detector --body "Fix in <PR URL>: EXECUTE revoked from public, anon and authenticated on purge_abandoned_anonymous_users(interval) and the five SECURITY DEFINER trigger functions, plus an allow-list test. Checked on a scratch stack over REST (no session, guest, registered: 42501). The hosted push is left to the maintainer."`
- [ ] **Step 2:** Run: `gh issue edit 699 --repo Maortz/allergy-detector --remove-label agent-in-progress`
- [ ] **Step 3:** Run: `git -C <repo> checkout master`
- [ ] **Step 4:** Run: `git -C <repo> status --short` -> empty (an untracked `.claude/jobs/` that was already there before this run is not ours; leave it).

---

## Risks

- **Shared hotspot files.** Open PRs #694 (`20261225150000`), #696 (`20261225160000`), #697 (`20261225170000`) and #711 (`20261225180000`) all edit `supabase/schema.sql` and add migrations. Their schema hunks are around lines 6, 143-330, 1053, 1380-1530 and after 1645; this PR's six insertions are at lines 480-815, so no textual conflict is expected. Their migrations sort before this one's, which is fine for a fresh `db reset`; on the hosted project the maintainer may need `supabase db push --include-all` for whichever lands later.
- **Allow-list vs. PRs merging later.** GitHub does not re-run a PR's CI when master moves, so a PR merged after this one that adds an unlisted client-runnable SECURITY DEFINER function would turn master's `flutter test` red. #696 and #697 are pre-admitted through `_openPrAllowList`; any other later PR must revoke or allow-list its function. If #696/#697 merge first, Task 6 moves their entries into `_allowList`.
- **Text model vs. database.** The Dart test reads SQL text. Task 4 step 4 is the authoritative database check and must equal the allow-list; a difference blocks the PR.
- **Trigger functions without client EXECUTE.** Relies on Postgres checking EXECUTE only at `CREATE TRIGGER`; REST checks 6-10 prove the five triggers still fire for client writes. PR #697 already uses the same pattern for its guard triggers.
- **Scratch stack ports.** 563xx is chosen to avoid the shared stack (543xx) and the documented scratch example (553xx). Task 2 step 2 checks they are free.
