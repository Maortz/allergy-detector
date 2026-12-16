# E2E Suite C (add-product wizard, community review, admin, DB writes + RLS) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add the `flutter drive` Suite C (`app/integration_test/suite_c_test.dart`) for issue #434. It covers ADD-01..05, CMR-01..06, MYR-01 and ADM-01..04. Cases that write to Supabase restore a known DB state before they run. They assert DB state and promote or demote the anonymous session with a harness-only service-role client. The app never receives that key. Spec divergences are filed as issues, and the cases that hit them are skipped and point to those issues.

**Architecture:** The runner writes a second, harness-only dart-define file (`E2E_SERVICE_ROLE_KEY`) to a private temp directory and deletes it on exit. `support/harness/e2e_db.dart` wraps a service-role `SupabaseClient` behind a local-URL guard. `support/suite_c/` holds the pure-Dart test data (`suite_c_data.dart`), the DB restore and query helpers (`suite_c_db.dart`) and the screenshot list (`suite_c_shots.dart`). Three new page objects drive the wizard, the community hub and review flow, and the admin surfaces. No app code changes.

**Tech Stack:** Flutter 3.47.7, `integration_test` + `flutter drive` (headless Chrome 412×915 and an Android emulator), `supabase_flutter` ^2.8.4 (re-exports `supabase` 2.x), the local Supabase stack, bash.

**Spec:** GitHub issue #434: case table, acceptance criteria and out-of-scope list. Every case name below is copied from that table. Supporting screen specs live in `docs/superpowers/specs/2026-05-19-stitch-screens/`: `add-product-step-1-barcode.md` §6, §7.5, §7.6; `community-hub.md`; `community-review.md`; `review-next-item.md`; `review-all-clear.md`; `nav-drawer-admin.md`; `admin-trusted-brands.md` §5.4, §5.5, §5.7, §5.9, §6.1. Harness conventions are in `docs/testing/e2e-suites.md` and `docs/testing/e2e-runner.md`.

## Execution start

- The branch `agent/issue-434-e2e-suite-c` already exists. It sits at `origin/master` `7eed976` in the worktree `<repo>/.claude/worktrees/issue-434`. This plan writes that path as `<wt>`. **Do not create or check out branches.** Start at Task 1.
- Work only inside `<wt>`. Never touch the main checkout `<repo>`; it must stay on clean master. Never touch `<repo>/.claude/jobs/`, which is harness state.
- **One shell command per tool call.** Never chain with `&&`, `;` or `||`. Pipes are fine. Use `git -C <wt> …` and `env -C <wt>/app …` instead of `cd`.
- Flutter runs from `<wt>/app`, e.g. `env -C <wt>/app flutter analyze lib test integration_test`. The E2E runner runs from `<wt>`, e.g. `env -C <wt> … scripts/e2e/run.sh …`.
- Never merge PRs and never force-push.
- Committed text must never contain an absolute local path. Write `<repo>`, `<wt>`, `<scratch>` or `$HOME/...` instead.

## Global Constraints

- RTL only. Never add LTR variants of any case.
- The app never gets the service-role key. `app/lib/` must not mention `E2E_SERVICE_ROLE_KEY`, `SERVICE_ROLE` or `service_role`. `app/e2e.env.json` keeps only `SUPABASE_URL` and `SUPABASE_KEY`. `scripts/e2e/write-dart-defines.sh` is unchanged.
- The harness touches only a local stack: `http://127.0.0.1:<port>` or `http://localhost:<port>`. Anything else throws a `StateError` before any request.
- Web rule: nothing under `app/integration_test/` may import outside it by relative URI, and nothing there may use `dart:io`. `test/e2e_fixtures/integration_test_layout_test.dart` enforces this.
- Screenshot ids match `^[A-Z]{2,4}-\d{2,3}-[a-z0-9]+(?:-[a-z0-9]+)*$`. Each `screen` is a backticked slug in `docs/superpowers/specs/2026-05-19-stitch-screens/index.md`. Use the interim `E2eShot` / `takeShot`, like Suites A and B. The migration to `checkpoint()` is tracked in #497.
- Skipped cases use `skip: true` with the comment `// Skipped: spec divergence, see #NNN.`, where NNN is a real issue number. Placeholder numbers never reach a commit.
- Each suite owns its own folder, `support/suite_c/`. Page objects are new files under `support/pages/`. Shared harness files are added to, never rewritten.
- Hotspot files are **not** edited: `app/test/a11y/ux_guidelines_test.dart`, `app/test/a11y/ux_known_issues.dart`, `docs/superpowers/specs/2026-05-19-stitch-screens/index.md`, DD numbers and `app/test/goldens/images/`. No open PR touches them for this work. Open PRs that touch neighbouring files: #502 (Suite B) touches `docs/testing/e2e-suites.md`, and #493 (#489) touches `scripts/e2e/run.sh`, `docs/testing/e2e-runner.md` and `app/test/tool/e2e_runner_script_test.dart`.
- Use theme tokens and `const` constructors wherever they apply, and dispose what you create: the service-role client and the surface-size override. Keep business logic out of widgets. That is moot here, because no `lib/` file changes.
- Commit footer: `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.

## Review Focus

1. **A crashed case or run leaves Suite C rows behind.** The next case must still start clean. `setUp` restores the DB state, and `tearDownAll` restores it once more for later suites. Task 9 pins this: it runs the suite three times in a row on one stack with `--keep`.
2. **The service-role key leaks into the app env file, the artifacts or the command line.** Nothing that leaves the machine (CI uploads `build/e2e`) may carry it. Pinned by Task 1's runner tests and Task 2's isolation test.
3. **A failing case leaves the backend switch down.** That would make every later case fail. `setUp` calls `E2eBackend.network.comeBack()`, and every case that calls `goDown()` registers `addTearDown(E2eBackend.network.comeBack)`. Pinned in Task 5: ADD-04 and CMR-05.
4. **A viewport override leaks into later cases.** CMR-06 resets the surface size in `addTearDown`. Pinned in Task 5: CMR-06's last assertion checks the restored size.
5. **The suite runs against a shared or hosted stack.** `E2eDb.checkTarget` refuses non-local URLs and an empty key. Pinned by Task 2's `e2e_db_test.dart`. Task 6 and Task 9 run only on a scratch `SUPABASE_WORKDIR`.

---

## File structure

| File | Status | Responsibility |
|---|---|---|
| `scripts/e2e/write-harness-defines.sh` | create | Reads `supabase status -o env` on stdin and writes `{"E2E_SERVICE_ROLE_KEY": …}` with mode 600. Local URL only. |
| `scripts/e2e/run.sh` | modify | Writes the harness file to a `mktemp -d` dir, passes a second `--dart-define-from-file`, and removes the dir in `teardown`. |
| `app/test/tool/e2e_harness_defines_test.dart` | create | Unit tests for the writer script. |
| `app/test/tool/e2e_runner_script_test.dart` | modify | Two runner tests: harness file wiring and no key leak. |
| `app/integration_test/support/harness/e2e_db.dart` | create | Service-role client, local guard, `appUid()`, `setAdmin()`, `dispose()`. |
| `app/test/e2e_fixtures/e2e_db_test.dart` | create | Tests the `E2eDb.checkTarget` guard. |
| `app/test/e2e_fixtures/service_role_isolation_test.dart` | create | Checks that `lib/` never references the key, that the app env file has only URL and anon key, and that only `e2e_db.dart` reads the define. |
| `app/integration_test/support/suite_c/suite_c_data.dart` | create | Pure Dart: reserved barcodes, brand prefix, copy, product-id sets, `pendingReviewRow`. |
| `app/integration_test/support/suite_c/suite_c_db.dart` | create | `SuiteCDb`: `restore(uid)` plus typed DB queries for the assertions. |
| `app/integration_test/support/suite_c/suite_c_shots.dart` | create | `SuiteCShots`: every `E2eShot` for Suite C. |
| `app/test/e2e_fixtures/suite_c_manifest_test.dart` | create | Checks shots, data invariants and `pendingReviewRow` parity with the seed plan. |
| `app/integration_test/support/pages/add_product_page.dart` | create | Wizard page object. |
| `app/integration_test/support/pages/community_page.dart` | create | Community hub, review, review-next, all-clear and viewport page object. |
| `app/integration_test/support/pages/admin_page.dart` | create | Admin drawer, the settings admin row and the admin brands page object. |
| `app/integration_test/suite_c_test.dart` | create | The cases. |
| `docs/testing/e2e-suite-c.md` | create | Suite C doc: harness key, restore, seams, cases and status, how to run it. |
| `docs/testing/e2e-suites.md` | modify | One sentence on line 3 linking the Suite C doc. It stays clear of #502's hunks. |
| `docs/testing/e2e-runner.md` | modify | One sentence in the "What each target does" paragraph (line 65) about the harness define file. |

---

### Task 1: Harness-only define file in the runner

**Files:**
- Create: `scripts/e2e/write-harness-defines.sh`
- Modify: `scripts/e2e/run.sh` (state block ~138-145, `teardown` ~157, after the local-URL check ~210, `run_suite` ~230)
- Test: `app/test/tool/e2e_harness_defines_test.dart` (create), `app/test/tool/e2e_runner_script_test.dart` (modify, group `runs`)

**Interfaces:**
- Produces: the `E2E_SERVICE_ROLE_KEY` dart-define in every `flutter drive` the runner starts. Task 2 reads it with `String.fromEnvironment('E2E_SERVICE_ROLE_KEY')`.
- Produces: the CLI `supabase status -o env | scripts/e2e/write-harness-defines.sh <out.json>`. Exit codes: 0 written, 1 refused, 2 usage.

- [ ] **Step 1: Write the failing writer tests** in `app/test/tool/e2e_harness_defines_test.dart`.

```dart
// Tests for scripts/e2e/write-harness-defines.sh (#434): the harness-only
// dart-define file carries the service-role key for a local stack and nothing
// else.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

final String writer = File('../scripts/e2e/write-harness-defines.sh').absolute.path;

const _local = 'API_URL="http://127.0.0.1:56321"\n'
    'ANON_KEY="anon-key"\n'
    'SERVICE_ROLE_KEY="eyJhbGciOi.service_key-1"\n';

Future<ProcessResult> runWriter(List<String> args, String stdin) async {
  final p = await Process.start('/bin/bash', [writer, ...args]);
  p.stdin.write(stdin);
  await p.stdin.close();
  final out = await p.stdout.transform(utf8.decoder).join();
  final err = await p.stderr.transform(utf8.decoder).join();
  return ProcessResult(p.pid, await p.exitCode, out, err);
}

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('harness_defines'));
  tearDown(() => dir.deleteSync(recursive: true));

  test('writes only E2E_SERVICE_ROLE_KEY', () async {
    final out = '${dir.path}/harness.env.json';
    final r = await runWriter([out], _local);
    expect(r.exitCode, 0, reason: '${r.stderr}');
    expect(jsonDecode(File(out).readAsStringSync()),
        {'E2E_SERVICE_ROLE_KEY': 'eyJhbGciOi.service_key-1'});
    expect(r.stdout, isNot(contains('service_key')));
  });

  test('the file is private (mode 600)', () async {
    final out = '${dir.path}/harness.env.json';
    await runWriter([out], _local);
    expect((Process.runSync('stat', ['-c', '%a', out]).stdout as String).trim(), '600');
  });

  test('refuses a non-local API_URL and writes nothing', () async {
    final out = '${dir.path}/harness.env.json';
    final r = await runWriter(
        [out], _local.replaceFirst('http://127.0.0.1:56321', 'https://x.supabase.co'));
    expect(r.exitCode, 1);
    expect(r.stderr, contains('refusing non-local API_URL'));
    expect(File(out).existsSync(), isFalse);
  });

  test('a missing SERVICE_ROLE_KEY exits 1', () async {
    final r = await runWriter(['${dir.path}/h.json'],
        'API_URL="http://127.0.0.1:56321"\nANON_KEY="a"\n');
    expect(r.exitCode, 1);
  });

  test('unexpected characters in the key exit 1', () async {
    final r = await runWriter(['${dir.path}/h.json'],
        _local.replaceFirst('service_key-1', 'bad"key'));
    expect(r.exitCode, 1);
  });

  test('wrong argument count exits 2', () async {
    expect((await runWriter([], _local)).exitCode, 2);
  });
}
```

- [ ] **Step 2: Run the tests to verify they fail**

Run: `env -C <wt>/app flutter test test/tool/e2e_harness_defines_test.dart`
Expected: FAIL. bash cannot open the missing script, so the exit codes are 127, not 0 or 1.

- [ ] **Step 3: Create `scripts/e2e/write-harness-defines.sh`** and make it executable (`chmod +x`, one command).

It follows `write-dart-defines.sh` line for line: `set -euo pipefail`, the usage check, and the `env_value` helper reading stdin. It differs in these ways:
- It reads `API_URL` and `SERVICE_ROLE_KEY`.
- If either is empty, it exits 1 with `write-harness-defines: API_URL or SERVICE_ROLE_KEY missing from 'supabase status -o env' (is the stack running?)`.
- If `API_URL` is not local, it exits 1 with `write-harness-defines: refusing non-local API_URL '<url>'`. Use the same `case` as `write-dart-defines.sh`.
- If the key does not match `^[A-Za-z0-9._-]+$`, it exits 1 with `write-harness-defines: unexpected characters in SERVICE_ROLE_KEY`. JWTs and `sb_secret_` keys both use `_`.
- It writes `{\n  "E2E_SERVICE_ROLE_KEY": "%s"\n}\n` through `mktemp "$out.XXXXXX"`, which creates the file as 0600, then `mv`s it into place.
- It prints `Wrote <out> (harness-only service-role define; never pass it to the app's run config)`. Never print the key.

The header comment says that the file is for `integration_test` harness code only (#434), never for `flutter run`, and that `run.sh` keeps it outside the artifacts.

- [ ] **Step 4: Run the writer tests to verify they pass**

Run: `env -C <wt>/app flutter test test/tool/e2e_harness_defines_test.dart`
Expected: PASS (6 tests).

- [ ] **Step 5: Write the failing runner tests.** Append them inside `group('runs', …)` of `app/test/tool/e2e_runner_script_test.dart`, after `'a failing report only warns'`.

```dart
    test('harness defines come from a private temp file that is removed afterwards (#434)', () async {
      final r = await e.run(['web', poc]);
      expect(r.exitCode, 0, reason: '${r.stdout}\n${r.stderr}');
      final drive = e.callLines('flutter drive').single;
      final files = RegExp(r'--dart-define-from-file=(\S+)')
          .allMatches(drive)
          .map((m) => m.group(1)!)
          .toList();
      expect(files, hasLength(2));
      expect(files.first, e.envFile);
      expect(files.last, endsWith('/harness.env.json'));
      expect(files.last, isNot(startsWith(e.artifacts)));
      expect(File(files.last).existsSync(), isFalse);
      expect(drive, isNot(contains('service-key')));
    });

    test('the service-role key never reaches the app env file or the artifacts (#434)', () async {
      final r = await e.run(['web', poc]);
      expect(r.exitCode, 0, reason: '${r.stdout}\n${r.stderr}');
      expect(File(e.envFile).readAsStringSync(), isNot(contains('service-key')));
      for (final f in Directory(e.artifacts).listSync(recursive: true).whereType<File>()) {
        expect(f.readAsStringSync(), isNot(contains('service-key')), reason: f.path);
      }
    });
```

- [ ] **Step 6: Run them to verify they fail**

Run: `env -C <wt>/app flutter test test/tool/e2e_runner_script_test.dart --plain-name "#434"`
Expected: FAIL with `Expected: an object with length of <2>`, because there is only one define file.

- [ ] **Step 7: Modify `scripts/e2e/run.sh`.**
  1. In the state block, after `failed=0`, add `harness_dir=""`.
  2. In `teardown`, right after `set +e`, add `if [ -n "$harness_dir" ]; then rm -rf "$harness_dir"; fi`.
  3. After the local-URL `grep … || e2e_die` check, add:

     ```bash
     # Harness-only defines (#434): the service-role key that integration_test
     # harness code uses for DB assertions and admin promotion. It never goes
     # into the app's env file, lives outside the artifacts (CI uploads those)
     # and is removed on exit.
     harness_dir="$(mktemp -d)"
     harness_env="$harness_dir/harness.env.json"
     if ! supabase --workdir "$workdir" status -o env 2>>"$run_dir/backend.log" |
       "$repo_root/scripts/e2e/write-harness-defines.sh" "$harness_env" >>"$run_dir/backend.log" 2>&1; then
       e2e_die "could not write the harness define file — see $run_dir/backend.log"
     fi
     ```

  4. In `run_suite`, add `--dart-define-from-file="$harness_env" \` on the line after `--dart-define-from-file="$env_file" \`. `flutter drive -h` documents repeating this flag.

- [ ] **Step 8: Run the whole runner test file**

Run: `env -C <wt>/app flutter test test/tool/e2e_runner_script_test.dart`
Expected: PASS, including the existing order and prod-env tests.

- [ ] **Step 9: Commit** (one command each)

`git -C <wt> add scripts/e2e/write-harness-defines.sh scripts/e2e/run.sh app/test/tool/e2e_harness_defines_test.dart app/test/tool/e2e_runner_script_test.dart`
`git -C <wt> commit -m "[e2e] Runner: harness-only service-role define file (#434)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

---

### Task 2: `E2eDb`, the service-role harness client

**Files:**
- Create: `app/integration_test/support/harness/e2e_db.dart`
- Test: `app/test/e2e_fixtures/e2e_db_test.dart`, `app/test/e2e_fixtures/service_role_isolation_test.dart`

**Interfaces:**
- Consumes: `E2eBackend.url` (const `String`) and `AuthService(SupabaseClient).ensureSession()` (`Future<User>`, from `package:app/services/auth_service.dart`).
- Produces:
  - `final class E2eDb`
  - `static const String serviceRoleKey` (`String.fromEnvironment('E2E_SERVICE_ROLE_KEY')`)
  - `static void checkTarget(String url, String key)`
  - `static E2eDb open()`
  - `static Future<String> appUid()`
  - `final SupabaseClient client`
  - `Future<void> setAdmin(String uid, {required bool isAdmin})`
  - `Future<void> dispose()`

- [ ] **Step 1: Write the failing tests**

`app/test/e2e_fixtures/e2e_db_test.dart`:

```dart
import 'package:flutter_test/flutter_test.dart';

import '../../integration_test/support/harness/e2e_db.dart';

void main() {
  group('E2eDb.checkTarget', () {
    test('accepts a local stack', () {
      E2eDb.checkTarget('http://127.0.0.1:54321', 'k');
      E2eDb.checkTarget('http://localhost:56321', 'k');
    });
    test('refuses an empty key, naming the define', () {
      expect(() => E2eDb.checkTarget('http://127.0.0.1:54321', ''),
          throwsA(isA<StateError>().having((e) => e.message, 'message', contains('E2E_SERVICE_ROLE_KEY'))));
    });
    test('refuses hosted and LAN URLs', () {
      for (final url in ['https://x.supabase.co', 'http://10.0.2.2:54321', 'http://127.0.0.1.evil.com:1']) {
        expect(() => E2eDb.checkTarget(url, 'k'), throwsStateError, reason: url);
      }
    });
  });
}
```

`app/test/e2e_fixtures/service_role_isolation_test.dart`:

```dart
// The app must never get the service-role key (#434): only harness code
// under integration_test/ may read it.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

Iterable<File> _dart(String root) => Directory(root)
    .listSync(recursive: true)
    .whereType<File>()
    .where((f) => f.path.endsWith('.dart'));

void main() {
  test('lib/ never references a service-role key', () {
    final pattern = RegExp(r'E2E_SERVICE_ROLE_KEY|SERVICE_ROLE|service_role');
    final offenders = [
      for (final f in _dart('lib'))
        if (pattern.hasMatch(f.readAsStringSync())) f.path,
    ];
    expect(offenders, isEmpty);
  });

  test('only support/harness/e2e_db.dart reads E2E_SERVICE_ROLE_KEY', () {
    final readers = [
      for (final f in _dart('integration_test'))
        if (f.readAsStringSync().contains('E2E_SERVICE_ROLE_KEY')) f.path.replaceAll(r'\', '/'),
    ];
    expect(readers, ['integration_test/support/harness/e2e_db.dart']);
  });

  test("the app's env file gets only SUPABASE_URL and SUPABASE_KEY", () async {
    final dir = Directory.systemTemp.createTempSync('app_env');
    addTearDown(() => dir.deleteSync(recursive: true));
    final out = '${dir.path}/e2e.env.json';
    final p = await Process.start('/bin/bash', ['../scripts/e2e/write-dart-defines.sh', out]);
    p.stdin.write('API_URL="http://127.0.0.1:54321"\nANON_KEY="anon"\nSERVICE_ROLE_KEY="svc"\n');
    await p.stdin.close();
    expect(await p.exitCode, 0);
    expect((jsonDecode(File(out).readAsStringSync()) as Map).keys.toSet(),
        {'SUPABASE_URL', 'SUPABASE_KEY'});
  });
}
```

- [ ] **Step 2: Run them to verify they fail**

Run: `env -C <wt>/app flutter test test/e2e_fixtures/e2e_db_test.dart test/e2e_fixtures/service_role_isolation_test.dart`
Expected: FAIL. `e2e_db.dart` does not exist, and the readers list is `[]`.

- [ ] **Step 3: Implement `app/integration_test/support/harness/e2e_db.dart`.** It imports `package:app/services/auth_service.dart`, `package:supabase_flutter/supabase_flutter.dart` and `e2e_backend.dart`. It must not import `dart:io`.

**Header comment.** The client is for harness code only (#434). It is used to assert DB state and to promote or demote the anonymous session. It must never be handed to the app: widgets and services always use `Supabase.instance.client`. It does not go through `E2eBackend.network`, so DB asserts still work while a case has the app's backend "down".

**`checkTarget(url, key)`.**
- An empty `key` throws `StateError('E2E: E2E_SERVICE_ROLE_KEY missing; run via scripts/e2e/run.sh, which passes the harness define file (#434)')`.
- Otherwise, `Uri.tryParse(url)` must have `scheme == 'http'`, a `host` of `127.0.0.1` or `localhost`, and a port. If not, it throws `StateError('E2E: refusing non-local Supabase URL $url')`. Compare the host exactly, so `127.0.0.1.evil.com` is refused.

**`open()`.** Calls `checkTarget(E2eBackend.url, serviceRoleKey)`, then returns `E2eDb._(SupabaseClient(E2eBackend.url, serviceRoleKey, authOptions: const AuthClientOptions(autoRefreshToken: false)))`.

**`appUid()`.** Returns `(await AuthService(Supabase.instance.client).ensureSession()).id`. This is the app's own anonymous user.

**`setAdmin(uid, isAdmin:)`.** Calls `client.from('profiles').upsert({'id': uid, 'is_admin': isAdmin})`. The upsert creates the row if the anon user has none. The `guard_profiles_is_admin` trigger lets `service_role` change `is_admin`.

**`dispose()`.** Calls `client.dispose()`.

- [ ] **Step 4: Run the tests to verify they pass**

Run: `env -C <wt>/app flutter test test/e2e_fixtures/e2e_db_test.dart test/e2e_fixtures/service_role_isolation_test.dart`
Expected: PASS (6 tests).

- [ ] **Step 5: Commit**

`git -C <wt> add app/integration_test/support/harness/e2e_db.dart app/test/e2e_fixtures/e2e_db_test.dart app/test/e2e_fixtures/service_role_isolation_test.dart`
`git -C <wt> commit -m "[e2e] E2eDb: local-only service-role harness client (#434)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

---

### Task 3: Suite C data, DB restore and queries, shots, manifest test

**Files:**
- Create: `app/integration_test/support/suite_c/suite_c_data.dart`, `suite_c_db.dart`, `suite_c_shots.dart`
- Test: `app/test/e2e_fixtures/suite_c_manifest_test.dart`

**Interfaces:**
- Consumes: `E2eDb` from Task 2; from `support/fixtures/e2e_fixture_data.dart`, `E2eProducts.all`, `E2ePendingReviews.all`, `E2eBaseSeed.pendingReviewIds`, `E2eBarcodes`, `E2eBrands` and `FixturePendingReview`; and `E2eShot`.
- Produces, in `suite_c_data.dart` (pure Dart; imports only `../fixtures/e2e_fixture_data.dart`):
  - `abstract final class SuiteCData` with `static const String barcodePrefix = '${E2eBarcodes.reservedPrefix}7'` (`29904287`).
  - The barcodes `add01Barcode = '2990428700001'`, `add02Barcode = '2990428700002'`, `add03Barcode = '2990428700003'`, `add04Barcode = '2990428700004'` and `myr01Barcode = '2990428700005'`, plus `static const List<String> barcodes` holding all five.
  - `static String productName(String caseId) => 'מוצר בדיקה $caseId'`.
  - `static const String brandPrefix = 'E2E-C '` and `static String brandName(String tag) => '$brandPrefix$tag'`.
  - `static const String rejectionReason = 'רשימת הרכיבים באריזה שונה מהמידע שהוזן'`.
  - `static const List<String> baseProductIds = ['c0000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-000000000003']`.
  - `static List<String> get unverifiedProductIds`, the non-`verified` `E2eProducts.all` ids followed by `baseProductIds`.
  - `static List<String> get verifiedProductIds`, the `verified` `E2eProducts.all` ids.
  - `static Map<String, Object?> pendingReviewRow(FixturePendingReview r)`, the same keys and values as `tool/e2e_seed/seed_plan.dart` `pendingReviewRow`. `tool/` cannot be imported from `integration_test/`, so it is copied, and the manifest test pins the parity.
  - `static const double narrowWidth = 390, wideWidth = 1024, viewportHeight = 915`.
  - `static const int adminRowCount = 6`. `nav-drawer-admin.md` lists six rows; the issue's "7 admin rows" is a miscount.
- Produces, in `suite_c_db.dart`:
  - `typedef SuiteCProduct = ({String id, String? brandId, Set<(String, String)> allergens})`. Each allergen pair is `(allergenId, severity)`.
  - `final class SuiteCDb`, with `SuiteCDb(E2eDb db)` and these methods:
    - `Future<void> restore(String uid)`
    - `Future<SuiteCProduct?> productByBarcode(String barcode)`
    - `Future<int> productsWithBarcode(String barcode)`
    - `Future<int> productCount()`
    - `Future<int> reviewCount(String status)`
    - `Future<({String status, String? reason})> review(String id)`
    - `Future<bool> isVerified(String productId)`
    - `Future<int> reviewsForProduct(String productId)`
    - `Future<double?> brandTrustScore(String nameHe)`, which is null when there is no such brand
- Produces, in `suite_c_shots.dart`: `abstract final class SuiteCShots` with the constants listed in Step 3 and `static const List<E2eShot> all`.

- [ ] **Step 1: Write the failing manifest test** `app/test/e2e_fixtures/suite_c_manifest_test.dart`

```dart
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../integration_test/support/fixtures/e2e_fixture_data.dart';
import '../../integration_test/support/harness/e2e_shot.dart';
import '../../integration_test/support/suite_c/suite_c_data.dart';
import '../../integration_test/support/suite_c/suite_c_shots.dart';
import '../../tool/e2e_seed/seed_plan.dart' as seed;

void main() {
  group('Suite C shots', () {
    final ids = [for (final s in SuiteCShots.all) s.id];

    test('ids match the #439 pattern and are unique', () {
      for (final id in ids) {
        expect(E2eShot.idPattern.hasMatch(id), isTrue, reason: id);
      }
      expect(ids.toSet().length, ids.length);
    });

    test('every Suite C case has at least one shot', () {
      expect(SuiteCShots.all.map((s) => s.caseId).toSet(), {
        'ADD-01', 'ADD-02', 'ADD-03', 'ADD-04', 'ADD-05', //
        'CMR-01', 'CMR-02', 'CMR-03', 'CMR-04', 'CMR-05', 'CMR-06', //
        'MYR-01', //
        'ADM-01', 'ADM-02', 'ADM-03', 'ADM-04',
      });
    });

    test('every screen slug exists in the spec tracker', () {
      final index = File('../docs/superpowers/specs/2026-05-19-stitch-screens/index.md')
          .readAsStringSync();
      for (final shot in SuiteCShots.all) {
        expect(index, contains('`${shot.screen}`'), reason: shot.id);
      }
    });
  });

  group('Suite C data', () {
    test('barcodes are 13 digits inside the reserved prefix, unique, and never a fixture', () {
      final fixture = {for (final p in E2eProducts.all) p.barcode, E2eBarcodes.unknown};
      expect(SuiteCData.barcodePrefix, startsWith(E2eBarcodes.reservedPrefix));
      expect(SuiteCData.barcodes.toSet(), hasLength(SuiteCData.barcodes.length));
      for (final b in SuiteCData.barcodes) {
        expect(b, matches(RegExp(r'^\d{13}$')));
        expect(b, startsWith(SuiteCData.barcodePrefix));
        expect(fixture, isNot(contains(b)));
      }
      for (final b in fixture) {
        expect(b, isNot(startsWith(SuiteCData.barcodePrefix)), reason: 'restore would delete $b');
      }
    });

    test('no fixture brand starts with the Suite C brand prefix', () {
      for (final b in E2eBrands.all) {
        expect(b.nameHe, isNot(startsWith(SuiteCData.brandPrefix)));
      }
    });

    test('verified + unverified ids cover every fixture product exactly once', () {
      final all = {...SuiteCData.verifiedProductIds, ...SuiteCData.unverifiedProductIds};
      expect(all, containsAll(E2eProducts.all.map((p) => p.id)));
      expect(SuiteCData.verifiedProductIds.toSet().intersection(SuiteCData.unverifiedProductIds.toSet()), isEmpty);
    });

    test('pendingReviewRow matches the seed plan for every fixture review', () {
      for (final r in E2ePendingReviews.all) {
        expect(SuiteCData.pendingReviewRow(r), seed.pendingReviewRow(r), reason: r.key);
      }
    });
  });
}
```

- [ ] **Step 2: Run it to verify it fails**

Run: `env -C <wt>/app flutter test test/e2e_fixtures/suite_c_manifest_test.dart`
Expected: FAIL to compile, because `suite_c_data.dart` and `suite_c_shots.dart` are missing.

- [ ] **Step 3: Create `suite_c_data.dart` and `suite_c_shots.dart`** with exactly the Interfaces above. Every shot is `const E2eShot(id:, screen:, description:)`, as in `suite_a_shots.dart`. Use these ids and screens:

| Constant | id | screen |
|---|---|---|
| `add01Step1` | `ADD-01-step-1` | `add-product-step-1-barcode` |
| `add01Step4` | `ADD-01-step-4` | `add-product-step-4-may-contain` |
| `add01Success` | `ADD-01-success` | `add-product-success` |
| `add01BrandList` | `ADD-01-brand-list` | `add-product-step-1-barcode` |
| `add01NewBrand` | `ADD-01-new-brand` | `add-product-step-1-barcode` |
| `add02Pristine` | `ADD-02-pristine` | `add-product-step-1-barcode` |
| `add02Errors` | `ADD-02-errors` | `add-product-step-1-barcode` |
| `add03Step1Kept` | `ADD-03-step-1-kept` | `add-product-step-1-barcode` |
| `add03Step4Kept` | `ADD-03-step-4-kept` | `add-product-step-4-may-contain` |
| `add04OfflineError` | `ADD-04-offline-error` | `add-product-step-4-may-contain` |
| `add04RetrySuccess` | `ADD-04-retry-success` | `add-product-success` |
| `add05DuplicateError` | `ADD-05-duplicate-error` | `add-product-step-4-may-contain` |
| `add05Redirect` | `ADD-05-redirect` | `product-details-avoid` |
| `cmr01Stats` | `CMR-01-stats` | `community-hub` |
| `cmr02ReviewFirst` | `CMR-02-review-first` | `community-review` |
| `cmr02ReviewNext` | `CMR-02-review-next` | `review-next-item` |
| `cmr02AllClear` | `CMR-02-all-clear` | `review-all-clear` |
| `cmr02Home` | `CMR-02-home` | `home-dashboard` |
| `cmr03ReasonRequired` | `CMR-03-reason-required` | `community-review` |
| `cmr03RejectedNext` | `CMR-03-rejected-next` | `review-next-item` |
| `cmr04SingleSession` | `CMR-04-single-session` | `community-review` |
| `cmr05ErrorToast` | `CMR-05-error-toast` | `community-hub` |
| `cmr05Retry` | `CMR-05-retry` | `community-review` |
| `cmr06CommunityNarrow` | `CMR-06-community-narrow` | `community-hub` |
| `cmr06CommunityWide` | `CMR-06-community-wide` | `community-hub` |
| `cmr06ReviewWide` | `CMR-06-review-wide` | `community-review` |
| `cmr06ReviewNarrow` | `CMR-06-review-narrow` | `community-review` |
| `myr01MyReviews` | `MYR-01-my-reviews` | `nav-drawer-user` |
| `adm01UserDrawer` | `ADM-01-user-drawer` | `nav-drawer-user` |
| `adm01Settings` | `ADM-01-settings` | `settings-profile` |
| `adm01Denied` | `ADM-01-denied` | `admin-trusted-brands` |
| `adm02AdminDrawer` | `ADM-02-admin-drawer` | `nav-drawer-admin` |
| `adm03Search` | `ADM-03-search` | `admin-trusted-brands` |
| `adm03Added` | `ADM-03-added` | `admin-trusted-brands` |
| `adm03Toggled` | `ADM-03-toggled` | `admin-trusted-brands` |
| `adm04EditRejected` | `ADM-04-edit-rejected` | `admin-trusted-brands` |

MYR-01's "My reviews" screen has no slug in `index.md`, so it uses the `nav-drawer-user` slug, which is the entry point. Say so in its description.

- [ ] **Step 4: Run the manifest test to verify it passes**

Run: `env -C <wt>/app flutter test test/e2e_fixtures/suite_c_manifest_test.dart`
Expected: PASS (7 tests).

- [ ] **Step 5: Implement `suite_c_db.dart`.** It imports `package:supabase_flutter/supabase_flutter.dart`, `../fixtures/e2e_fixture_data.dart`, `../harness/e2e_db.dart` and `suite_c_data.dart`.

`restore(uid)` runs these steps in order, because of the foreign keys:
1. `products.delete().like('barcode', '${SuiteCData.barcodePrefix}%')`. `product_allergens` cascades.
2. `brands.delete().like('name_he', '${SuiteCData.brandPrefix}%')`. This runs after step 1 because `products.brand_id` has no cascade.
3. `pending_reviews.upsert([for (r in E2ePendingReviews.all) SuiteCData.pendingReviewRow(r)])`.
4. `pending_reviews.update({'status': 'pending', 'rejection_reason': null, 'reviewer_id': null, 'reviewed_at': null}).inFilter('id', E2eBaseSeed.pendingReviewIds)`.
5. `products.update({'verified': false}).inFilter('id', SuiteCData.unverifiedProductIds)`.
6. `products.update({'verified': true}).inFilter('id', SuiteCData.verifiedProductIds)`.
7. `_db.setAdmin(uid, isAdmin: false)`.

The doc comment says that restore makes every Suite C case order-independent (AC 2) without a `db reset`. That reset would also wipe other suites' state and take about a minute per case.

The queries:
- `productByBarcode` selects `id, brand_id, product_allergens(allergen_id, severity)` with `.eq('barcode', b).maybeSingle()`.
- The counts use `.count(CountOption.exact)`.
- `review` selects `status, rejection_reason` by id.
- `reviewsForProduct` counts `pending_reviews` rows by `product_id`.
- `brandTrustScore` selects `trust_score` by `name_he` with `.maybeSingle()`.

`restore` is exercised by Task 5's cases. Its unit-free correctness is pinned by Task 9: three consecutive runs on one stack.

- [ ] **Step 6: Analyze**

Run: `env -C <wt>/app flutter analyze lib test integration_test`
Expected: `No issues found!`

- [ ] **Step 7: Commit**

`git -C <wt> add app/integration_test/support/suite_c app/test/e2e_fixtures/suite_c_manifest_test.dart`
`git -C <wt> commit -m "[e2e] Suite C data, DB restore and shots manifest (#434)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

---

### Task 4: Page objects

**Files:**
- Create: `app/integration_test/support/pages/add_product_page.dart`, `community_page.dart`, `admin_page.dart`

**Interfaces:**
- Consumes:
  - `AppKeys.wizard*`, `AppKeys.reviewApprove`, `AppKeys.reviewReject`, `AppKeys.navMenu` and `AppKeys.adminDrawerRow`.
  - `MainShellPage(tester).selectTab(int)`, `.openDrawer()` and `.openDrawerDestination(DrawerDestination)`.
  - `SettingsPage(tester).open()`.
  - The waits `pumpUntil`, `pumpUntilFound`, `pumpUntilGone` and `settle`.
  - `SuiteCData.viewportHeight`.
- Produces, in `AddProductPage(WidgetTester tester)`:
  - Copy constants `successTitle = 'המוצר נוסף בהצלחה!'`, `pendingLabel = 'ממתין לאישור'`, `nameError = 'נא למלא שם מוצר'`, `brandError = 'נא לבחור מותג'`, `offlineError = 'אין חיבור לאינטרנט. בדוק את החיבור ונסה שוב.'`, `duplicateError = 'מוצר עם הברקוד הזה כבר קיים'`, `duplicateRedirectToast = 'המוצר כבר קיים במאגר. הנה הפרטים שלו.'`, `addBrandItem = '➕ הוסף מותג חדש'` and `brandAddFailed = 'לא ניתן להוסיף מותג, נסו שוב'`.
  - `Finder step(int n)`.
  - `Future<void> openFromCommunity()`: `selectTab(2)`, ensure visible, tap `'הוספת מוצר חדש'`, then `pumpUntilFound(step(1))`.
  - `Future<void> enterBarcode(String text)` and `Future<void> enterName(String text)`: `enterText` into the `TextField` under the key.
  - `String get barcodeText` and `String get nameText`, read from the `EditableText` controller under the key.
  - `Future<void> openBrandMenu()`.
  - `Future<void> addBrandByName(String name)`: open the menu, tap `find.text(addBrandItem).last`, enter the name in the `AlertDialog`'s `TextField`, tap `widgetWithText(FilledButton, 'שמירה')`. It does **not** wait for the dialog to close, so the caller asserts success or failure.
  - `Future<void> waitForDialogClosed()`.
  - `bool brandShown(String name)`.
  - `bool isEnabled(String keyId)`: the `ButtonStyleButton` under the key (`find.bySubtype<ButtonStyleButton>()`) has `.enabled`.
  - `Future<void> tapKey(String keyId)`: `ensureVisible`, `pump`, `tap`, `pump`.
  - `Future<void> continueTo(int nextStep)`.
  - `Future<void> skipPhotos()`: taps `'דילוג והזנה ידנית'` and waits for `step(3)`.
  - `Future<void> toggleContains(String id)` and `Future<void> toggleMayContain(String id)`.
  - `AllergenCard containsCard(String id)` and `AllergenCard mayContainCard(String id)`, read with `tester.widget<AllergenCard>` under the key.
  - `Future<void> back()`: taps `wizardBack` and settles.
  - `Future<void> submit()`: `tapKey(wizardSubmit)`. Never call `settle` here, because the spinner animates.
  - `Future<void> waitForSuccess()`: `pumpUntilFound(find.byType(AddProductSuccessScreen))`, then `settle`.
  - `Future<void> fillToStep4({required String barcode, required String name, required String brand, Set<String> contains = const {}, Set<String> mayContain = const {}})`. It runs step 1 (`addBrandByName` + `waitForDialogClosed`), then `continueTo(2)`, `skipPhotos`, the contains picks, `continueTo(4)` and the may-contain picks.
- Produces, in `CommunityPage(WidgetTester tester)`:
  - Copy constants `addProductLabel = 'הוספת מוצר חדש'`, `startLabel = 'התחל בבדיקה'`, `verifiedLabel = 'אומתו בהצלחה'`, `addedLabel = 'מוצרים נוספו'`, `helpTitle = 'עזרו לקהילה'`, `peerTitle = 'בקרת עמיתים'`, `loadQueueError = 'אירעה שגיאה בטעינת רשימת הבדיקות. נסה שוב.'`, `reasonLabel = 'סיבת הפסילה (במידה ונפסל)'`, `reasonRequired = 'יש להזין סיבת פסילה'`, `checkNow = 'בדוק עכשיו'`, `allClearTitle = 'כל הכבוד!'` and `allClearHome = 'חזרה לבית'`.
  - `Future<void> open()`: `selectTab(2)` and `pumpUntilFound(CommunityScreen)`.
  - `String statValue(String label)`: `tester.widget<StatCard>(find.byWidgetPredicate((w) => w is StatCard && w.label == label)).value`.
  - `Future<void> waitForStats({required int verified, required int added})`.
  - `Finder pendingText(int n)`: `find.textContaining(n == 1 ? 'מוצר אחד' : '$n מוצרים', findRichText: true)`.
  - `Future<void> waitForPending(int n)`. Wait for it, because `kDebugMode` shows a stub queue until `_loadPending` resolves.
  - `Finder get startButton`: `find.widgetWithText(FilledButton, startLabel)`.
  - `bool get startEnabled`.
  - `Future<void> tapStart({bool twice = false})`: ensure visible, tap. When `twice` is set, it taps a second time with `warnIfMissed: false` before any pump. Then `pump()`.
  - `Future<void> waitForReview()`: `pumpUntilFound(CommunityReviewScreen)`, then `settle`.
  - `Finder remaining(int n)`: `find.text('$n נותרו')`.
  - `Future<void> approve()`: tap `reviewApprove`, then `pumpUntil` `ReviewNextScreen` or `ReviewAllClearScreen` is present.
  - `Future<void> enterReason(String text)`.
  - `Future<void> tapReject()`.
  - `Future<void> checkNextNow()`: taps `checkNow` and runs `waitForReview()`.
  - `Future<void> returnHome()`: taps `allClearHome` and waits for `HomeScreen`.
  - `Future<void> setViewportWidth(double w)`: `IntegrationTestWidgetsFlutterBinding.instance.setSurfaceSize(Size(w, SuiteCData.viewportHeight))`, `pump`, `settle`. The **caller** registers `addTearDown(() => binding.setSurfaceSize(null))` once per test.
  - `Rect rectOfText(String text, {Type? within})`: `tester.getRect` of the first match, scoped to `within` when given.
- Produces, in `AdminPage(WidgetTester tester)`:
  - Copy constants `sectionSystem = 'ניהול מערכת'`, `sectionContent = 'ניהול תוכן'`, `greetingDefault = 'שלום, מנהל'`, `settingsBrandsRow = 'נהל מותגים'`, `deniedTitle = 'הגישה מוגבלת למנהלים בלבד'`, `brandsLoadError = 'שגיאה בטעינת המותגים'`, `brandSaved = 'המותג נשמר'`, `brandSaveError = 'שגיאה בשמירת המותג'`, `addBrandButton = 'הוספת מותג חדש'` and `brandSearchHint = 'הקלד שם מותג…'`.
  - `Future<void> openAdminDrawer()`: taps `navMenu`, settles, waits for `AdminNavigationDrawer`.
  - `Finder row(AdminDrawerDestination d)`.
  - `Finder get anyAdminRow`: any widget whose key is a `ValueKey<String>` starting with `AppKeys.adminDrawerRow('')`.
  - `Future<void> openBrandsFromDrawer()`: `openAdminDrawer`, tap `row(AdminDrawerDestination.brandManagement)`, wait for `AdminBrandsScreen`.
  - `Future<void> pushProductionBrandsScreen()`: `Navigator.of(tester.element(find.byType(MainContainer))).push(MaterialPageRoute<void>(builder: (_) => AdminBrandsScreen(client: Supabase.instance.client)))`, `pump`, wait for `AdminBrandsScreen`.
  - `Future<bool> settingsShowsBrandsRow()`: `SettingsPage.open()`, scroll the settings `Scrollable` until `'אודות'` is visible (the row after the admin row), then return whether `'נהל מותגים'` is found.

- [ ] **Step 1: Create the three files** with exactly the members above. Each class is `final class X { X(this.tester); final WidgetTester tester; … }` and carries a doc comment naming its spec files, like `settings_page.dart`. Imports are `package:` only, plus the relative `../harness/…`, `../suite_c/suite_c_data.dart` and `main_shell_page.dart` / `settings_page.dart`. No `dart:io`.
- [ ] **Step 2: Analyze**

Run: `env -C <wt>/app flutter analyze lib test integration_test`
Expected: `No issues found!`

- [ ] **Step 3: Run the layout guard**

Run: `env -C <wt>/app flutter test test/e2e_fixtures/integration_test_layout_test.dart`
Expected: PASS. No new relative import leaves `integration_test/`.

- [ ] **Step 4: Commit**

`git -C <wt> add app/integration_test/support/pages/add_product_page.dart app/integration_test/support/pages/community_page.dart app/integration_test/support/pages/admin_page.dart`
`git -C <wt> commit -m "[e2e] Suite C page objects: wizard, community review, admin (#434)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

---

### Task 5: `suite_c_test.dart`, all cases

**Files:**
- Create: `app/integration_test/suite_c_test.dart`

**Interfaces:**
- Consumes: everything from Tasks 2-4, plus `E2eApp.launch(tester, persona:)`, `app.relaunch()`, `E2ePersona.peanutMilk`, `E2eBackend.network`, `takeShot`, `MainShellPage` and `DrawerDestination`.

In this task, every case is written **without** `skip`, including the ones expected to diverge. Task 6 runs them, and Task 7 skips the confirmed divergences with real issue numbers.

- [ ] **Step 1: Write the file header and harness wiring.** The header comment follows `suite_a_test.dart`:
  1. Cases: the case table of #434. Each test name starts with its id, and shots come from `SuiteCShots`.
  2. Reset policy: `setUp` restores Suite C's DB state through `SuiteCDb.restore` with the service-role harness client. Cases are order-independent and may run alone.
  3. The app never gets the service-role key.
  4. Run: `scripts/e2e/run.sh web suite_c_test.dart` on a scratch `SUPABASE_WORKDIR` (see `docs/testing/e2e-suite-c.md`).

```dart
late E2eDb db;
late SuiteCDb suiteDb;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await E2eBackend.ensureInitialized();
    db = E2eDb.open();
    suiteDb = SuiteCDb(db);
  });
  setUp(() async {
    E2eBackend.network.comeBack();
    await suiteDb.restore(await E2eDb.appUid());
  });
  tearDownAll(() async {
    E2eBackend.network.comeBack();
    await suiteDb.restore(await E2eDb.appUid());
    await db.dispose();
  });
  // groups below
}

final _peanut = E2eAllergens.peanutsId;
final _milk = E2eAllergens.dairyId;
final _brand = E2eBrands.trusted.nameHe;

/// ADD-01's path: step 1 → skip photos → contains peanut → may-contain milk.
Future<AddProductPage> _wizardToStep4(WidgetTester tester, String barcode, String caseId) async {
  await E2eApp.launch(tester, persona: E2ePersona.peanutMilk);
  final w = AddProductPage(tester);
  await w.openFromCommunity();
  await w.fillToStep4(
    barcode: barcode,
    name: SuiteCData.productName(caseId),
    brand: _brand,
    contains: {_peanut},
    mayContain: {_milk},
  );
  return w;
}
```

- [ ] **Step 2: Write the `Add product` group**

```dart
  group('Add product', () {
    testWidgets('ADD-01 full wizard saves the product with catalog allergen UUIDs (#42)', (tester) async {
      await E2eApp.launch(tester, persona: E2ePersona.peanutMilk);
      final w = AddProductPage(tester);
      await w.openFromCommunity();
      await w.enterBarcode(SuiteCData.add01Barcode);
      await w.enterName(SuiteCData.productName('ADD-01'));
      await w.addBrandByName(_brand);
      await w.waitForDialogClosed();
      expect(w.brandShown(_brand), isTrue);
      await takeShot(tester, SuiteCShots.add01Step1);
      await w.continueTo(2);
      await w.skipPhotos();
      await w.toggleContains(_peanut);
      expect(w.containsCard(_peanut).isSelected, isTrue);
      await w.continueTo(4);
      expect(w.mayContainCard(_peanut).locked, isTrue);
      await w.toggleMayContain(_milk);
      expect(w.mayContainCard(_milk).isSelected, isTrue);
      await takeShot(tester, SuiteCShots.add01Step4);

      await w.submit();
      await w.waitForSuccess();
      expect(find.text(AddProductPage.successTitle), findsOneWidget);
      expect(find.text(AddProductPage.pendingLabel), findsOneWidget);
      await takeShot(tester, SuiteCShots.add01Success);

      final row = await suiteDb.productByBarcode(SuiteCData.add01Barcode);
      expect(row, isNotNull);
      expect(row!.brandId, E2eBrands.trustedId);
      expect(row.allergens, {(_peanut, 'contains'), (_milk, 'may_contain')});
    });

    testWidgets('ADD-01 (review queue) submitting creates one pending_reviews row with catalog UUIDs', (tester) async {
      final w = await _wizardToStep4(tester, SuiteCData.add01Barcode, 'ADD-01');
      await w.submit();
      await w.waitForSuccess();
      final row = await suiteDb.productByBarcode(SuiteCData.add01Barcode);
      expect(await suiteDb.reviewsForProduct(row!.id), 1);
    });

    testWidgets('ADD-01 (brand list) step 1 lists the catalog brands (spec §6)', (tester) async {
      await E2eApp.launch(tester, persona: E2ePersona.peanutMilk);
      final w = AddProductPage(tester);
      await w.openFromCommunity();
      await w.openBrandMenu();
      await takeShot(tester, SuiteCShots.add01BrandList);
      for (final b in E2eBrands.all) {
        expect(find.text(b.nameHe), findsWidgets, reason: b.nameHe);
      }
    });

    testWidgets('ADD-01 (new brand) a contributor can add a brand that is not in the catalog', (tester) async {
      await E2eApp.launch(tester, persona: E2ePersona.peanutMilk);
      final w = AddProductPage(tester);
      await w.openFromCommunity();
      final name = SuiteCData.brandName('new');
      await w.addBrandByName(name);
      await pumpUntil(tester,
          () => find.byType(AlertDialog).evaluate().isEmpty ||
              find.text(AddProductPage.brandAddFailed).evaluate().isNotEmpty,
          reason: 'add-brand dialog to close or fail');
      await takeShot(tester, SuiteCShots.add01NewBrand);
      expect(find.text(AddProductPage.brandAddFailed), findsNothing);
      expect(w.brandShown(name), isTrue);
    });

    testWidgets('ADD-02 step 1 blocks Continue until name and brand are valid; barcode takes digits only', (tester) async {
      await E2eApp.launch(tester, persona: E2ePersona.peanutMilk);
      final w = AddProductPage(tester);
      await w.openFromCommunity();
      expect(w.isEnabled(AppKeys.wizardContinue), isFalse);
      expect(find.text(AddProductPage.nameError), findsNothing);
      expect(find.text(AddProductPage.brandError), findsNothing);
      await takeShot(tester, SuiteCShots.add02Pristine);

      await w.enterBarcode('29a904b28-7c00002');
      expect(w.barcodeText, SuiteCData.add02Barcode);
      await w.enterName(SuiteCData.productName('ADD-02'));
      expect(find.text(AddProductPage.brandError), findsOneWidget);
      expect(w.isEnabled(AppKeys.wizardContinue), isFalse);
      await w.enterName('   ');
      expect(find.text(AddProductPage.nameError), findsOneWidget);
      await takeShot(tester, SuiteCShots.add02Errors);
      await w.addBrandByName(_brand);
      await w.waitForDialogClosed();
      expect(find.text(AddProductPage.brandError), findsNothing);
      expect(find.text(AddProductPage.nameError), findsOneWidget);
      expect(w.isEnabled(AppKeys.wizardContinue), isFalse);

      await tester.tap(find.byKey(const ValueKey<String>(AppKeys.wizardContinue)), warnIfMissed: false);
      await tester.pump();
      expect(w.step(1), findsOneWidget);

      await w.enterName(SuiteCData.productName('ADD-02'));
      expect(w.isEnabled(AppKeys.wizardContinue), isTrue);
    });

    testWidgets('ADD-03 back ×3 and forward keeps every entry', (tester) async {
      final w = await _wizardToStep4(tester, SuiteCData.add03Barcode, 'ADD-03');
      for (var i = 0; i < 3; i++) {
        await w.back();
      }
      expect(w.step(1), findsOneWidget);
      expect(w.barcodeText, SuiteCData.add03Barcode);
      expect(w.nameText, SuiteCData.productName('ADD-03'));
      expect(w.brandShown(_brand), isTrue);
      await takeShot(tester, SuiteCShots.add03Step1Kept);
      await w.continueTo(2);
      await w.skipPhotos();
      expect(w.containsCard(_peanut).isSelected, isTrue);
      await w.continueTo(4);
      expect(w.mayContainCard(_peanut).locked, isTrue);
      expect(w.mayContainCard(_milk).isSelected, isTrue);
      await takeShot(tester, SuiteCShots.add03Step4Kept);
    });

    testWidgets('ADD-04 backend down at submit: inline error, still step 4, retry inserts exactly one row', (tester) async {
      addTearDown(E2eBackend.network.comeBack);
      final w = await _wizardToStep4(tester, SuiteCData.add04Barcode, 'ADD-04');
      E2eBackend.network.goDown();
      await w.submit();
      await pumpUntilFound(tester, find.text(AddProductPage.offlineError));
      expect(w.step(4), findsOneWidget);
      expect(w.isEnabled(AppKeys.wizardSubmit), isTrue);
      expect(await suiteDb.productsWithBarcode(SuiteCData.add04Barcode), 0);
      await takeShot(tester, SuiteCShots.add04OfflineError);

      E2eBackend.network.comeBack();
      await w.submit();
      await w.waitForSuccess();
      await takeShot(tester, SuiteCShots.add04RetrySuccess);
      expect(await suiteDb.productsWithBarcode(SuiteCData.add04Barcode), 1);
    });

    testWidgets('ADD-05 an existing fixture barcode never creates a second product', (tester) async {
      final before = await suiteDb.productCount();
      final w = await _wizardToStep4(tester, E2eBarcodes.known, 'ADD-05');
      await w.submit();
      await pumpUntilFound(tester, find.text(AddProductPage.duplicateError));
      expect(w.step(4), findsOneWidget);
      expect(w.isEnabled(AppKeys.wizardSubmit), isTrue);
      await takeShot(tester, SuiteCShots.add05DuplicateError);
      expect(await suiteDb.productsWithBarcode(E2eBarcodes.known), 1);
      expect(await suiteDb.productCount(), before);
    });

    testWidgets('ADD-05 (redirect) a known barcode in step 1 opens its details with the §7.5 toast', (tester) async {
      await E2eApp.launch(tester, persona: E2ePersona.peanutMilk);
      final w = AddProductPage(tester);
      await w.openFromCommunity();
      await w.enterBarcode(E2eBarcodes.known);
      await pumpUntilFound(tester, find.byType(ProductDetailsScreen));
      expect(find.text(AddProductPage.duplicateRedirectToast), findsOneWidget);
      expect(find.byType(AddProductWizard), findsNothing);
      await takeShot(tester, SuiteCShots.add05Redirect);
    });
  });
```

ADD-05's runnable test needs `E2eBarcodes.known`'s product to have no Suite C name. `restore` never deletes it, because its barcode is outside `SuiteCData.barcodePrefix`.

- [ ] **Step 3: Write the `Community review` group**

```dart
  group('Community review', () {
    testWidgets('CMR-01 stat cards match the database', (tester) async {
      final verified = await suiteDb.reviewCount('approved');
      final added = await suiteDb.productCount();
      final pending = await suiteDb.reviewCount('pending');
      expect(pending, E2eBaseSeed.pendingQueueLengthAfterReset);
      await E2eApp.launch(tester, persona: E2ePersona.peanutMilk);
      final c = CommunityPage(tester);
      await c.open();
      await c.waitForStats(verified: verified, added: added);
      await c.waitForPending(pending);
      await takeShot(tester, SuiteCShots.cmr01Stats);
    });

    testWidgets('CMR-02 approve every item: counter decrements, All Clear, home lands on Home (#326)', (tester) async {
      final ids = [
        for (final r in E2ePendingReviews.pendingInQueueOrder) r.id,
        ...E2eBaseSeed.pendingReviewIds,
      ];
      await E2eApp.launch(tester, persona: E2ePersona.peanutMilk);
      final c = CommunityPage(tester);
      await c.open();
      await c.waitForPending(ids.length);
      await c.tapStart();
      await c.waitForReview();
      await takeShot(tester, SuiteCShots.cmr02ReviewFirst);
      for (var left = ids.length; left >= 1; left--) {
        expect(c.remaining(left), findsOneWidget);
        await c.approve();
        if (left > 1) {
          if (left == ids.length) await takeShot(tester, SuiteCShots.cmr02ReviewNext);
          await c.checkNextNow();
        }
      }
      await pumpUntilFound(tester, find.text(CommunityPage.allClearTitle));
      await settle(tester);
      expect(find.byType(ReviewAllClearScreen), findsOneWidget);
      await takeShot(tester, SuiteCShots.cmr02AllClear);
      await c.returnHome();
      expect(MainShellPage(tester).selectedTab, 0);
      await takeShot(tester, SuiteCShots.cmr02Home);
      for (final id in ids) {
        expect((await suiteDb.review(id)).status, 'approved', reason: id);
      }
      for (final r in E2ePendingReviews.pendingInQueueOrder) {
        expect(await suiteDb.isVerified(r.productId), isTrue, reason: r.key);
      }
    });

    testWidgets('CMR-03 reject needs a reason, then stores it', (tester) async {
      final first = E2ePendingReviews.pendingInQueueOrder.first;
      await E2eApp.launch(tester, persona: E2ePersona.peanutMilk);
      final c = CommunityPage(tester);
      await c.open();
      await c.waitForPending(E2eBaseSeed.pendingQueueLengthAfterReset);
      await c.tapStart();
      await c.waitForReview();
      await c.tapReject();
      expect(find.text(CommunityPage.reasonRequired), findsOneWidget);
      expect((await suiteDb.review(first.id)).status, 'pending');
      await takeShot(tester, SuiteCShots.cmr03ReasonRequired);
      await c.enterReason(SuiteCData.rejectionReason);
      await c.tapReject();
      await pumpUntilFound(tester, find.byType(ReviewNextScreen));
      await takeShot(tester, SuiteCShots.cmr03RejectedNext);
      final stored = await suiteDb.review(first.id);
      expect(stored.status, 'rejected');
      expect(stored.reason, SuiteCData.rejectionReason);
    });

    testWidgets('CMR-04 a fast double tap opens exactly one review session (#356)', (tester) async {
      await E2eApp.launch(tester, persona: E2ePersona.peanutMilk);
      final c = CommunityPage(tester);
      await c.open();
      await c.waitForPending(E2eBaseSeed.pendingQueueLengthAfterReset);
      await c.tapStart(twice: true);
      await c.waitForReview();
      expect(find.byType(CommunityReviewScreen), findsOneWidget);
      await takeShot(tester, SuiteCShots.cmr04SingleSession);
      await tester.tap(find.byTooltip('חזרה'));
      await settle(tester);
      expect(find.byType(CommunityReviewScreen), findsNothing);
      expect(find.byType(CommunityScreen), findsOneWidget);
    });

    testWidgets('CMR-05 backend down at start: error toast, no false All Clear, CTA re-enabled (#354)', (tester) async {
      addTearDown(E2eBackend.network.comeBack);
      await E2eApp.launch(tester, persona: E2ePersona.peanutMilk);
      final c = CommunityPage(tester);
      await c.open();
      await c.waitForPending(E2eBaseSeed.pendingQueueLengthAfterReset);
      E2eBackend.network.goDown();
      await c.tapStart();
      await pumpUntilFound(tester, find.text(CommunityPage.loadQueueError));
      expect(find.byType(ReviewAllClearScreen), findsNothing);
      expect(find.byType(CommunityReviewScreen), findsNothing);
      await pumpUntil(tester, () => c.startEnabled, reason: 'start CTA re-enabled');
      await takeShot(tester, SuiteCShots.cmr05ErrorToast);
      E2eBackend.network.comeBack();
      await c.tapStart();
      await c.waitForReview();
      await takeShot(tester, SuiteCShots.cmr05Retry);
    });

    testWidgets('CMR-06 one column below 600 dp, two columns at 1024 (#392/#410)', (tester) async {
      final binding = IntegrationTestWidgetsFlutterBinding.instance;
      addTearDown(() => binding.setSurfaceSize(null));
      final firstName = E2eProducts.all
          .firstWhere((p) => p.id == E2ePendingReviews.pendingInQueueOrder.first.productId)
          .nameHe;
      await E2eApp.launch(tester, persona: E2ePersona.peanutMilk);
      final c = CommunityPage(tester);
      await c.open();
      await c.waitForPending(E2eBaseSeed.pendingQueueLengthAfterReset);

      await c.setViewportWidth(SuiteCData.narrowWidth);
      var help = c.rectOfText(CommunityPage.helpTitle);
      var peer = c.rectOfText(CommunityPage.peerTitle);
      expect(peer.top, greaterThanOrEqualTo(help.bottom), reason: 'stacked');
      await takeShot(tester, SuiteCShots.cmr06CommunityNarrow);

      await c.setViewportWidth(SuiteCData.wideWidth);
      help = c.rectOfText(CommunityPage.helpTitle);
      peer = c.rectOfText(CommunityPage.peerTitle);
      expect(help.left, greaterThan(peer.right), reason: 'RTL: help card on the right');
      await takeShot(tester, SuiteCShots.cmr06CommunityWide);

      await c.tapStart();
      await c.waitForReview();
      var approve = tester.getRect(find.byKey(const ValueKey<String>(AppKeys.reviewApprove)));
      var name = c.rectOfText(firstName, within: CommunityReviewScreen);
      expect(approve.center.dx, greaterThan(name.center.dx), reason: 'decision column on the right');
      await takeShot(tester, SuiteCShots.cmr06ReviewWide);

      await c.setViewportWidth(SuiteCData.narrowWidth);
      approve = tester.getRect(find.byKey(const ValueKey<String>(AppKeys.reviewApprove)));
      name = c.rectOfText(firstName, within: CommunityReviewScreen);
      expect(name.bottom, lessThanOrEqualTo(approve.top), reason: 'product card above the decision');
      await takeShot(tester, SuiteCShots.cmr06ReviewNarrow);

      await binding.setSurfaceSize(null);
      await tester.pump();
      expect(tester.getSize(find.byType(MaterialApp)).width, lessThan(600));
    });
  });
```

- [ ] **Step 4: Write the `My reviews` and `Admin` groups**

```dart
  group('My reviews', () {
    testWidgets('MYR-01 my reviews lists the submitted product as pending', (tester) async {
      final w = await _wizardToStep4(tester, SuiteCData.myr01Barcode, 'MYR-01');
      await w.submit();
      await w.waitForSuccess();
      await tester.tap(find.text('חזרה לקהילה'));
      await settle(tester);
      await MainShellPage(tester).openDrawerDestination(DrawerDestination.myReviews);
      await pumpUntilFound(tester, find.text(SuiteCData.productName('MYR-01')));
      expect(find.descendant(of: find.byType(MyReviewsScreen), matching: find.textContaining('ממתין')), findsWidgets);
      await takeShot(tester, SuiteCShots.myr01MyReviews);
    });
  });

  group('Admin', () {
    testWidgets('ADM-01 a non-admin sees the user drawer only and no admin row in settings', (tester) async {
      await E2eApp.launch(tester, persona: E2ePersona.peanutMilk);
      final a = AdminPage(tester);
      await MainShellPage(tester).openDrawer();
      expect(find.byType(DrawerUserScreen), findsOneWidget);
      expect(find.byType(AdminNavigationDrawer), findsNothing);
      expect(a.anyAdminRow, findsNothing);
      expect(find.text(AdminPage.sectionSystem), findsNothing);
      await takeShot(tester, SuiteCShots.adm01UserDrawer);
      await pressSystemBack(tester); // close the drawer
      await settle(tester);
      expect(await a.settingsShowsBrandsRow(), isFalse);
      await takeShot(tester, SuiteCShots.adm01Settings);
    });

    testWidgets('ADM-01 (pushed screen) the admin brands screen shows the TB11 denied view to a non-admin', (tester) async {
      await E2eApp.launch(tester, persona: E2ePersona.peanutMilk);
      final a = AdminPage(tester);
      await a.pushProductionBrandsScreen();
      expect(find.text(AdminPage.deniedTitle), findsOneWidget);
      await takeShot(tester, SuiteCShots.adm01Denied);
    });

    testWidgets('ADM-02 a promoted uid gets the admin drawer after relaunch', (tester) async {
      final app = await E2eApp.launch(tester, persona: E2ePersona.peanutMilk);
      await db.setAdmin(await E2eDb.appUid(), isAdmin: true);
      await app.relaunch();
      final a = AdminPage(tester);
      await a.openAdminDrawer();
      expect(find.text(AdminPage.greetingDefault), findsOneWidget);
      expect(find.text(AdminPage.sectionSystem), findsOneWidget);
      expect(find.text(AdminPage.sectionContent), findsOneWidget);
      for (final d in AdminDrawerDestination.values) {
        expect(a.row(d), findsOneWidget, reason: d.name);
      }
      expect(AdminDrawerDestination.values, hasLength(SuiteCData.adminRowCount));
      expect(find.byType(DrawerUserScreen), findsNothing);
      await takeShot(tester, SuiteCShots.adm02AdminDrawer);
    });

    testWidgets('ADM-03 admin brands: search filters, add brand, toggle verified', (tester) async {
      final app = await E2eApp.launch(tester, persona: E2ePersona.peanutMilk);
      await db.setAdmin(await E2eDb.appUid(), isAdmin: true);
      await app.relaunch();
      final a = AdminPage(tester);
      await a.openBrandsFromDrawer();
      await pumpUntilFound(tester, find.text(E2eBrands.trusted.nameHe));
      expect(find.text(AdminPage.brandsLoadError), findsNothing);
      await tester.enterText(find.widgetWithText(TextField, AdminPage.brandSearchHint), E2eBrands.trusted.nameHe);
      await settle(tester);
      expect(find.text(E2eBrands.unverified.nameHe), findsNothing);
      await takeShot(tester, SuiteCShots.adm03Search);

      final added = SuiteCData.brandName('adm03');
      await tester.enterText(find.widgetWithText(TextField, AdminPage.brandSearchHint), '');
      await tester.tap(find.text(AdminPage.addBrandButton));
      await settle(tester);
      await tester.enterText(find.widgetWithText(TextField, 'הזן שם מותג'), added);
      await tester.tap(find.text('שמור שינויים'));
      await pumpUntilFound(tester, find.text(AdminPage.brandSaved));
      expect(await suiteDb.brandTrustScore(added), isNotNull);
      await takeShot(tester, SuiteCShots.adm03Added);

      final toggle = find.byType(Switch).first;
      final before = tester.widget<Switch>(toggle).value;
      await tester.tap(toggle);
      await settle(tester);
      expect(tester.widget<Switch>(find.byType(Switch).first).value, !before);
      await takeShot(tester, SuiteCShots.adm03Toggled);
    });

    testWidgets('ADM-04 brands RLS: writes follow is_admin(), including a mid-session demotion', (tester) async {
      final app = Supabase.instance.client; // the app's own session, never the service role
      final uid = await E2eDb.appUid();
      final name = SuiteCData.brandName('rls');
      Matcher rls() => throwsA(isA<PostgrestException>().having((e) => e.code, 'code', '42501'));

      await expectLater(app.from('brands').insert({'name_he': name, 'trust_score': 0.5}), rls());

      await db.setAdmin(uid, isAdmin: true);
      await app.from('brands').insert({'name_he': name, 'trust_score': 0.5});
      final updated = await app.from('brands').update({'trust_score': 0.9}).eq('name_he', name).select('id');
      expect(updated, hasLength(1));

      await db.setAdmin(uid, isAdmin: false); // demoted mid-session
      final denied = await app.from('brands').update({'trust_score': 0.1}).eq('name_he', name).select('id');
      expect(denied, isEmpty, reason: 'RLS USING hides the row from a non-admin update');
      expect(await suiteDb.brandTrustScore(name), 0.9);
      await expectLater(
          app.from('brands').insert({'name_he': SuiteCData.brandName('rls-2'), 'trust_score': 0.5}), rls());
    });

    testWidgets('ADM-04 (UI) a demoted admin editing a brand sees an error, never false success', (tester) async {
      final app = await E2eApp.launch(tester, persona: E2ePersona.peanutMilk);
      final uid = await E2eDb.appUid();
      await db.setAdmin(uid, isAdmin: true);
      await app.relaunch();
      final a = AdminPage(tester);
      await a.openBrandsFromDrawer();
      await pumpUntilFound(tester, find.text(E2eBrands.trusted.nameHe));
      await db.setAdmin(uid, isAdmin: false);
      await tester.tap(find.byTooltip('עריכת מותג').first);
      await settle(tester);
      await tester.tap(find.text('שמור שינויים'));
      await pumpUntilFound(tester, find.text(AdminPage.brandSaveError));
      expect(find.text(AdminPage.brandSaved), findsNothing);
      await takeShot(tester, SuiteCShots.adm04EditRejected);
    });
  });
```

Before Step 5, check two copy strings:
- MYR-01 waits for `'חזרה לקהילה'` on the success screen. The admin form uses `'הזן שם מותג'` as its name hint and `'שמור שינויים'` as its save label. Both come from `add_product_success_screen.dart` and `widgets/admin_brand_form_sheet.dart`.
- If a string differs, fix the test so it uses the app's copy, not the other way round.

- [ ] **Step 5: Analyze**

Run: `env -C <wt>/app flutter analyze lib test integration_test`
Expected: `No issues found!`

- [ ] **Step 6: Commit**

`git -C <wt> add app/integration_test/suite_c_test.dart`
`git -C <wt> commit -m "[e2e] Suite C cases: add product, community review, my reviews, admin (#434)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

---

### Task 6: First web run on a scratch stack (confirm divergences)

Never reset the shared `allergy-detector` stack on ports 54321-54327: `db reset` wipes it. Every run uses a scratch copy.

- [ ] **Step 1: Make the scratch stack.** Use the Bash tool to `cp -r <wt>/supabase <scratch>/stack/supabase`. First `mkdir -p <scratch>/stack`, as a separate call.
- [ ] **Step 2: Edit the scratch `config.toml`** with the Edit tool, **not** the repo copy:
  - `project_id = "allergy-e2e-434"`
  - API `56321`, DB `56322`, shadow `56320`, pooler `56329`, studio `56323`, inbucket `56324`, analytics `56327`, edge inspector `58083`
- [ ] **Step 3: Pick a free chromedriver port** (e.g. `4455`). Check it with `ss -ltn` and look for the port in the output.
- [ ] **Step 4: Run Suite C on web**

Run (one command):
`env -C <wt> SUPABASE_WORKDIR=<scratch>/stack E2E_ENV_FILE=<scratch>/stack/e2e.env.json E2E_ARTIFACTS_ROOT=<scratch>/artifacts E2E_CHROMEDRIVER_PORT=4455 scripts/e2e/run.sh web --keep suite_c_test.dart`

Use a 600000 ms timeout. If needed, run it in the background and wait for the notification.

Expected: every runnable case passes. These cases **fail**, each on the assertion named here:

| Test | Expected failure (predicted divergence) |
|---|---|
| ADD-01 (review queue) | `reviewsForProduct` is `0`. The app inserts only `products` + `product_allergens`; the success screen says ממתין לאישור. |
| ADD-01 (brand list) | Catalog brand names are missing. `MainContainer._navigateToAddProduct` passes no `brands`. |
| ADD-01 (new brand) | `brandAddFailed` is shown. `brands_admin_insert` RLS denies non-admins. |
| ADD-05 (redirect) | `ProductDetailsScreen` is never found. Spec §7.5 redirect is not implemented (S1-12). |
| MYR-01 | The product name is never listed, because no `pending_reviews` row is created. |
| ADM-01 (pushed screen) | `deniedTitle` is not found. The production constructor hardwires `_isAdminOverride = true`. |
| ADM-03 | `brandsLoadError` appears. `BrandService.fetchBrands` orders by `name`, a column that does not exist, and it writes `is_verified` / `last_updated`. |
| ADM-04 (UI) | Times out on the brands list, for the same cause as ADM-03. |

- [ ] **Step 5: Read every failure** in `<scratch>/artifacts/<ts>/web/suite_c_test/flutter_drive.log`. Classify each one:
  - **Predicted divergence.** It failed on the predicted assertion. Go to Task 7.
  - **Test bug.** It is a wrong finder, wrong copy or timing problem. Fix the test, re-run, and commit with `[e2e] Suite C: fix <case> (#434)`.
  - **New app divergence.** Treat it like a predicted divergence in Task 7, with its own issue.

  A runnable case that fails on an app bug is a divergence too. Do not weaken its assertion; skip it in Task 7. If a predicted divergence **passes**, keep the case runnable and drop its row from Task 7.
- [ ] **Step 6: Keep the stack up for Task 9.** Stop it only after Task 9.

---

### Task 7: File divergence issues and skip the affected cases

- [ ] **Step 1: Check for existing issues.** For each divergence, run one search command and reuse a matching open issue instead of filing a duplicate:
  - `gh issue list --repo Maortz/allergy-detector --state open --search "brands is_verified"`
  - `… --search "add product pending_reviews"`
  - `… --search "wizard brand dropdown"`
  - `… --search "duplicate barcode redirect"`
  - `… --search "TB11"`
- [ ] **Step 2: File the issues.** Use one `gh issue create --repo Maortz/allergy-detector --title … --label … --body-file <scratch>/issue-N.md` per issue. Write each body file first with the Write tool. Follow the #495 layout, with the sections Found by / Spec / Actual / Repro / Out of scope for #434:

| Key | Title | Labels | Cases skipped |
|---|---|---|---|
| N1 | `[e2e] admin-trusted-brands: BrandService reads/writes brand columns the schema does not have (ADM-03, ADM-04)` | `bug` | ADM-03, ADM-04 (UI) |
| N2 | `[e2e] admin-trusted-brands: TB11 denied view unreachable, production constructor hardwires admin (ADM-01)` | `bug` | ADM-01 (pushed screen) |
| N3 | `[e2e] add-product step 1: brand list empty and inline "add brand" denied by RLS for contributors (ADD-01)` | `bug` | ADD-01 (brand list), ADD-01 (new brand) |
| N4 | `[e2e] add-product: should a submission create a pending_reviews row? (ADD-01, MYR-01)` | `question,needs-human-decision` | ADD-01 (review queue), MYR-01 |
| N5 | `[e2e] add-product step 1: duplicate barcode does not redirect to details per §7.5 (ADD-05)` | `bug` | ADD-05 (redirect) |

Facts each body must cite:
- **N1.**
  - `app/lib/services/brand_service.dart`: `fetchBrands` orders by `name`, and `updateVerification` writes `is_verified` and `last_updated`.
  - `app/lib/models/brand.dart` is the model.
  - `supabase/schema.sql` `brands` has id, name_he, name_en, trust_score, logo_url, external_source_id and created_at.
  - Spec `admin-trusted-brands.md` §6.1.
  - Quote the toast `שגיאה בטעינת המותגים` from the run.
- **N2.**
  - `AdminBrandsScreen` sets `_isAdminOverride = true` in its production constructor.
  - Only the `.testable` constructor can show `הגישה מוגבלת למנהלים בלבד`.
  - Spec §5.9.
- **N3.**
  - `MainContainer._navigateToAddProduct` builds `AddProductWizard` without `brands`.
  - `ProductService.addBrand` inserts into `brands`, and `brands_admin_insert` requires `is_admin()`.
  - Spec `add-product-step-1-barcode.md` §6 and §7.6.
- **N4.**
  - Spec §6 says submit writes products + product_allergens. The success screen says `ממתין לאישור`. My Reviews and contribution history read `pending_reviews` by `contributor_id`.
  - #434 expects a row. Ask which is intended.
- **N5.** Spec §7.5, the tracker row S1-12 "Not implemented", and the current submit-time `מוצר עם הברקוד הזה כבר קיים` banner that ADD-05 pins.

- [ ] **Step 3: Skip the affected cases.** In `suite_c_test.dart`, add `skip: true` to each test in the last column and put this comment on the line above it:
  `// Skipped: spec divergence, see #<N>.`
  Use the real issue number. Do not change any assertion.
- [ ] **Step 4: Link the issues from the epic.** Post one command:
  `gh issue comment 425 --repo Maortz/allergy-detector --body "Suite C (#434) divergences: #N1, #N2, #N3, #N4, #N5"`
  Use the real numbers.
- [ ] **Step 5: Analyze**

Run: `env -C <wt>/app flutter analyze lib test integration_test`
Expected: `No issues found!`

- [ ] **Step 6: Commit**

`git -C <wt> add app/integration_test/suite_c_test.dart`
`git -C <wt> commit -m "[e2e] Suite C: skip cases blocked by filed divergences (#434)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

---

### Task 8: Docs

**Files:**
- Create: `docs/testing/e2e-suite-c.md`
- Modify: `docs/testing/e2e-suites.md:3`, `docs/testing/e2e-runner.md:65`

- [ ] **Step 1: Write `docs/testing/e2e-suite-c.md`** with these sections:
  1. **What Suite C covers.** One paragraph, linking #434 and epic #425.
  2. **The harness service-role key.**
     - `write-harness-defines.sh` writes a private temp file that `run.sh` passes as a second `--dart-define-from-file` and deletes on exit.
     - Only `support/harness/e2e_db.dart` reads it. `lib/` never does, and `service_role_isolation_test.dart` enforces both.
     - On web the key is compiled into the locally served test bundle. That is acceptable only because the URL guard limits it to a local stack.
     - With #493's `--external-backend` mode there is no `supabase status`, so Suite C needs the key passed by hand or it fails fast with the `E2E_SERVICE_ROLE_KEY missing` message.
  3. **Per-case restore.** The seven `SuiteCDb.restore` steps, and why there is no `db reset`. Reserved data: barcodes `29904287xxxxx` and brands named `E2E-C …`.
  4. **Seams.** A table: `E2eBackend.network` (ADD-04, CMR-05); `binding.setSurfaceSize` (CMR-06); harness promote/demote with `E2eDb.setAdmin` (ADM-02, ADM-04); the app's own `Supabase.instance.client` for RLS writes (ADM-04).
  5. **Cases.** One row per test: id, what it checks, and status (`runs` or `skipped → #N`). Include the note that ADM-02 asserts six rows per `nav-drawer-admin.md`; the issue's "7" is a miscount.
  6. **Running it.**
     - Web: the scratch-stack command from Task 6, written with `<repo>` / `<scratch>` placeholders.
     - Android on your own AVD: `docs/testing/e2e-suites.md` §7, plus `supabase --workdir <scratch>/stack status -o env | scripts/e2e/write-harness-defines.sh <scratch>/harness.env.json` and a second `--dart-define-from-file=<scratch>/harness.env.json`.
     - Never run it against a shared stack.
- [ ] **Step 2: Edit `docs/testing/e2e-suites.md` line 3.** After the sentence ending `…follow the same layout.`, add: `Suite C (#434) adds a harness-only service-role client for DB assertions and admin promotion; see [e2e-suite-c.md](e2e-suite-c.md).` Change nothing else in that file, because #502 edits other parts of it.
- [ ] **Step 3: Edit `docs/testing/e2e-runner.md` line 65.** Append to the paragraph: `It also gets a second --dart-define-from-file: a harness-only file with E2E_SERVICE_ROLE_KEY (written by scripts/e2e/write-harness-defines.sh to a private temp dir outside the artifacts and removed on exit) that only integration_test harness code reads (#434).` Wrap the flag and the path in backticks the way the paragraph already does.
- [ ] **Step 4: Run the path check**

Run: `git -C <wt> grep -n --untracked -e "/hom[e]/" -- docs`
Expected: no output.

- [ ] **Step 5: Commit**

`git -C <wt> add docs/testing/e2e-suite-c.md docs/testing/e2e-suites.md docs/testing/e2e-runner.md`
`git -C <wt> commit -m "[e2e] Docs: Suite C harness, restore and cases (#434)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

---

### Task 9: Verification

Run each step as its own command. Record each result for the PR body.

- [ ] **Step 1:** `env -C <wt>/app flutter pub get`. Expected: `Got dependencies!`
- [ ] **Step 2:** `env -C <wt>/app flutter analyze lib test integration_test`. Expected: `No issues found!`
- [ ] **Step 3:** `env -C <wt>/app flutter analyze --no-fatal-infos`. This is CI's command. Expected: exit 0.
- [ ] **Step 4:** `env -C <wt>/app flutter test --exclude-tags golden`. Expected: all pass, including the new `test/tool/e2e_harness_defines_test.dart`, `test/e2e_fixtures/{e2e_db,service_role_isolation,suite_c_manifest}_test.dart` and the runner tests.
- [ ] **Step 5:** `env -C <wt>/app flutter test --dart-define=E2E=true test/e2e_mode test/unit/e2e test/widgets/e2e_keys_test.dart test/widgets/screens/search_scan_screen_e2e_mode_test.dart`. This is CI's E2E-mode step. Expected: all pass.
- [ ] **Step 6:** Run web Suite C three times in a row on the scratch stack from Task 6, with the Task 6 Step 4 command (`--keep`). This is AC "3 consecutive runs". Expected each time: `PASS web suite_c_test` in the summary, with the skipped cases reported as skipped. Because the stack is kept, runs 2 and 3 also prove `restore` cleans up after a previous run.
- [ ] **Step 7:** Run Suite A on the same stack with the Task 6 command, replacing `suite_c_test.dart` with `suite_a_test.dart`. Suite C leaves the DB restored. Expected: `PASS web suite_a_test`.
- [ ] **Step 8: Android, three runs.** Boot your own AVD as in `docs/testing/e2e-suites.md` §7: an isolated `ANDROID_AVD_HOME` under `<scratch>/avd` and a free console port. Never use a running emulator you did not start. Then, one command each:
  - `supabase --workdir <scratch>/stack status -o env | <wt>/scripts/e2e/write-harness-defines.sh <scratch>/harness.env.json`
  - `adb -s emulator-<port> reverse tcp:56321 tcp:56321`
  - Three times: `env -C <wt>/app E2E_SCREENSHOT_DIR=<scratch>/android flutter drive --driver=test_driver/integration_test.dart --target=integration_test/suite_c_test.dart -d emulator-<port> --dart-define-from-file=<scratch>/stack/e2e.env.json --dart-define-from-file=<scratch>/harness.env.json --dart-define=E2E=true`

  Expected: `All tests passed.` three times. If the emulator cannot boot on this host, say so in the PR body under "Not verified". Do not claim Android passes.
- [ ] **Step 9: Teardown**, one command each:
  - `adb -s emulator-<port> reverse --remove tcp:56321`
  - `adb -s emulator-<port> emu kill`
  - `supabase --workdir <scratch>/stack stop --no-backup`
  - delete `<scratch>/stack`, `<scratch>/avd` and `<scratch>/harness.env.json`

  Stop only what you started.

---

### Task 10: A6-A9, wrap-up

- [ ] **A6 — index.md: no change.** This issue adds tests, harness and docs only. No screen's code, V-Spec or V-Art changes, so `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` stays as it is. The divergences are tracked in the new issues, not in tracker rows. None of the hotspot files are edited.
- [ ] **A7 — Drift check**, one command each:
  - `git -C <wt> fetch origin`
  - `git -C <wt> log origin/master..HEAD --oneline`

  Expected: only this plan's commits, all with `(#434)` in the subject. If any foreign commit appears, stop and report `STOPPED foreign commits on branch`.
- [ ] **A8 — Push and open the PR**, one command each:
  - `git -C <wt> push -u origin agent/issue-434-e2e-suite-c`. Never force.
  - Write `<scratch>/pr-434.md` with the Write tool, then run `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-434-e2e-suite-c --title "[e2e] Suite C: add-product wizard, community review & admin (#434)" --body-file <scratch>/pr-434.md`.

  The body contains, in order:
  1. `Closes #434`
  2. A summary of the changes: the runner's harness define file, `E2eDb`, Suite C support, pages and cases, and the docs.
  3. A case table with status, where skipped cases read `→ #N`.
  4. The results of Task 9 steps 2-8: analyze, unit tests, E2E-mode tests, the three web runs and the three Android runs, or "Not verified" with the reason.
  5. A "Conflicts to expect" note: #493 rewrites `scripts/e2e/run.sh` and the runner test, and its `--external-backend` mode has no `supabase status`, so it needs the harness key passed in; #502 also edits `docs/testing/e2e-suites.md`.
  6. Last line: `🤖 Generated with [Claude Code](https://claude.com/claude-code)`

  Never merge.
- [ ] **A9 — Close the loop**, one command each:
  - `gh issue comment 434 --repo Maortz/allergy-detector --body "PR: <url>. Divergences filed: #N1 #N2 #N3 #N4 #N5 (cases skipped and pointing to them)."`
  - `gh issue edit 434 --repo Maortz/allergy-detector --remove-label agent-in-progress`

## Risks

- **#493 conflict.** Whichever of #493 and this PR merges second must rebase its `run.sh` / runner-test hunks; it must not force-push a shared branch. The harness block sits right after the local-URL check, so keep it there. In #493's `--external-backend` mode, write the harness file from the same status source, or document passing `E2E_SERVICE_ROLE_KEY` by hand.
- **`setSurfaceSize` on a live binding.** `IntegrationTestWidgetsFlutterBinding` implements it: it overrides `createViewConfigurationFor` with `_surfaceSize`. On web the 1024 layout is scaled into the 412-wide window, which is fine for geometry asserts but gives scaled screenshots. If layout does not follow, fall back to `tester.view.physicalSize = Size(w * dpr, 915 * dpr)` with `addTearDown(tester.view.reset)`.
- **Approving the last review.** It calls `_onReviewCompleted` twice: once from `service.approve`, once from `onQueueExhausted` via `_advance`. Both `pushReplacement` an All Clear, and CMR-02 asserts exactly one remains. If two show up, that is a new divergence (Task 6 Step 5).
- **Shared stack.** Always use the scratch `SUPABASE_WORKDIR`. `restore` only writes Suite C-reserved rows and fixture review/verified state, but `run.sh` itself runs `db reset`.
- **The `kDebugMode` stub queue on the community hub.** Always `waitForPending(n)` before tapping start.
