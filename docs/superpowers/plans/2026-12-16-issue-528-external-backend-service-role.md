# Issue #528: service-role key without the supabase CLI in --external-backend mode (Implementation Plan)

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make master CI green again: `scripts/e2e/run.sh --external-backend` (and `web` in the docker/ dev container) must not call the `supabase` CLI. Suites that need the harness service-role key get it from the `E2E_SERVICE_ROLE_KEY` environment variable. Without it, they fail fast with a clear message.

**Architecture:** In default mode nothing changes: the harness define file still comes from `supabase status -o env | write-harness-defines.sh`. In external mode the runner builds the same `KEY="value"` input from the env file's local URL and `$E2E_SERVICE_ROLE_KEY`, and pipes it through the same `write-harness-defines.sh`, so the same local-URL and charset checks apply. If the variable is empty or unset, no harness file is passed and the runner prints a note. `E2eDb` (Suite C) then fails fast with a message that names the route. The runner unsets `E2E_SERVICE_ROLE_KEY` before any `flutter drive` in both modes. The per-suite `--dart-define-from-file=<harness>` becomes an optional bash array.

**Tech Stack:** bash (`scripts/e2e/run.sh`), Dart `flutter_test` script tests that run the real script with stub executables, Markdown docs.

**Spec:** GitHub issue #528 (`gh issue view 528 --repo Maortz/allergy-detector`). Background: #489/#493 (external-backend mode), #434/#508 (harness defines).

## Global Constraints

- Run from `<repo>/app` for Flutter. SDK: `$HOME/development/flutter/bin/flutter`. Run ONE shell command per tool call (no `&&`, `;` or chained commands).
- Do not weaken or delete any existing assertion in `app/test/tool/e2e_runner_script_test.dart`, especially `expect(e.callLines('supabase'), isEmpty)` in the external-backend and dev-container tests. Adding assertions is fine.
- With `--external-backend` (explicit, or implied for `web` in the dev container), the runner makes zero `supabase` CLI calls.
- The service-role key must never reach the app env file (`E2E_ENV_FILE`), anything under the artifacts root, a `flutter drive` command line, or the environment of `flutter`.
- Default (non-external) mode behaves exactly as before. In that mode, an `E2E_SERVICE_ROLE_KEY` in the environment is ignored, and the key still comes from `supabase status`.
- Only `app/integration_test/support/harness/e2e_db.dart` may reference `E2E_SERVICE_ROLE_KEY` under `integration_test/`, and `lib/` must never reference it. `app/test/e2e_fixtures/service_role_isolation_test.dart` enforces both rules.
- The app is RTL-only. This change touches no UI.
- No screen rows in `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` change. Do not edit that file.
- Never write an absolute local path in committed files. Use `<repo>` in docs and plans.

## Review Focus

1. A malformed key in `E2E_SERVICE_ROLE_KEY` (spaces, quotes): the run must exit 3 with `E2E_SERVICE_ROLE_KEY was rejected` before chromedriver or any suite starts, and the bad value must not appear in the artifacts. The test is in Task 1, Step 1, test (c).
2. A key exported in the caller's shell must not be inherited by `flutter drive`. The stub logs `svc-env=set` if it is. Tests (b) and (d) in Task 1 cover this.
3. A user who has `E2E_SERVICE_ROLE_KEY` exported and runs the default (host, non-external) mode must still get the key from `supabase status`, not from the env var. This is test (d) in Task 1.
4. External `web` in the dev container without the key must still pass (the no-key note is printed and the suites run). The assertion is added to the existing container test in Task 1, Step 1.
5. The harness file in external mode must be the exact JSON `{"E2E_SERVICE_ROLE_KEY": "<key>"}`, outside the artifacts, and removed on exit. The flutter stub copies it to the test state dir, and test (b) checks that copy.

---

## File Structure

- Modify `scripts/e2e/run.sh`: the harness-define block (about lines 258-267) gets an external-mode branch, the `harness_args` array and `unset`. `run_suite` uses `harness_args`. The usage text and header comment get one line each.
- Modify `app/test/tool/e2e_runner_script_test.dart`: the flutter stub logs whether `E2E_SERVICE_ROLE_KEY` is in its environment and copies the harness file. Add a `defineFiles` helper and four new tests, plus one added assertion.
- Modify `app/integration_test/support/harness/e2e_db.dart`: the missing-key `StateError` names the external-backend route.
- Modify `app/test/e2e_fixtures/e2e_db_test.dart`: add one test for that message.
- Modify `docs/testing/e2e-runner.md` and `docs/testing/e2e-suite-c.md` to match the new behaviour.
- Create `docs/superpowers/plans/2026-12-16-issue-528-external-backend-service-role.md` (this file). It is committed with Task 1.

Shared-hotspot check (done while planning): open PRs #527 (`app/lib/services/product_service.dart`, its test, a plan) and #396 (pipeline skills, `.github/workflows/ci.yml`, `docker/*`, `CLAUDE.md`). Neither touches `scripts/e2e/run.sh`, `e2e_runner_script_test.dart` or `docs/testing/e2e-runner.md`, so there is no conflict risk. Do not touch #527.

---

### Task 1: The runner takes the key from `E2E_SERVICE_ROLE_KEY` in external mode

**Files:**
- Modify: `scripts/e2e/run.sh` (header comment lines 9-11, usage lines 40-42, harness block lines 258-267, `run_suite` line 287)
- Test: `app/test/tool/e2e_runner_script_test.dart`

**Interfaces:**
- Produces: the env var `E2E_SERVICE_ROLE_KEY`, read only by `run.sh` and only with `--external-backend`. Two runner messages:
  - stdout, no key: `e2e: E2E_SERVICE_ROLE_KEY is not set — suites that use the harness service-role client (suite_c_test) fail with 'E2E_SERVICE_ROLE_KEY missing'; export it to run them (docs/testing/e2e-runner.md)`
  - stderr, rejected key, exit 3: `e2e: E2E_SERVICE_ROLE_KEY was rejected — see <run>/backend.log`
- Task 3 documents both messages verbatim.

- [ ] **Step 1: Write the failing tests**

In `app/test/tool/e2e_runner_script_test.dart`:

1. Add `import 'dart:convert';` to the imports.

2. Replace the flutter stub (currently `env.stub('${env.stubs}/flutter', ...)`) so that it also logs `svc-env=set` when `E2E_SERVICE_ROLE_KEY` is in its environment, and copies a harness define file into the state dir. The stub line keeps its existing prefix and fields, so existing `contains` and regex checks still match. `svc-env=` goes last.

```dart
    env.stub('${env.stubs}/flutter',
        'echo "flutter \$* | pwd=\$PWD | shots=\${E2E_SCREENSHOT_DIR:-} | outputs=\${FLUTTER_TEST_OUTPUTS_DIR:-} | svc-env=\${E2E_SERVICE_ROLE_KEY+set}" >> "\$STUB_STATE/calls.log"\n'
        'for a in "\$@"; do case "\$a" in --dart-define-from-file=*/harness.env.json) cp "\${a#*=}" "\$STUB_STATE/harness.json" ;; esac; done\n'
        'exit "\${STUB_FLUTTER_EXIT:-0}"');
```

3. Add top-level helpers below `androidContainerMessage`:

```dart
const String noKeyNote = 'e2e: E2E_SERVICE_ROLE_KEY is not set';

/// The `--dart-define-from-file=` paths of one logged `flutter drive` line.
List<String> defineFiles(String drive) => RegExp(r'--dart-define-from-file=(\S+)')
    .allMatches(drive)
    .map((m) => m.group(1)!)
    .toList();
```

4. Add a method to `RunnerEnv`:

```dart
  /// Fails if any file under [artifacts] contains [secret].
  void expectArtifactsFree(String secret) {
    for (final f in Directory(artifacts).listSync(recursive: true).whereType<File>()) {
      expect(f.readAsStringSync(), isNot(contains(secret)), reason: f.path);
    }
  }
```

5. In the `dev container` group's existing test `web uses the host backend through a socat forward`, add one line after the existing `expect(e.callLines('supabase'), isEmpty);`. Keep every existing line.

```dart
      expect(r.stdout, contains(noKeyNote));
```

6. Add these tests at the end of the `external backend` group:

```dart
    test('(a) without E2E_SERVICE_ROLE_KEY: no harness file and a note (#528)', () async {
      e.writeEnvFile();
      final r = await e.run(['web', '--external-backend', poc]);
      expect(r.exitCode, 0, reason: '${r.stdout}\n${r.stderr}');
      expect(e.callLines('supabase'), isEmpty);
      expect(defineFiles(e.callLines('flutter drive').single), [e.envFile]);
      expect(r.stdout, contains(noKeyNote));
      expect(r.stdout, contains('docs/testing/e2e-runner.md'));
    });
    test('(b) E2E_SERVICE_ROLE_KEY becomes a private harness file without the supabase CLI (#528)', () async {
      e.writeEnvFile();
      final r = await e.run(['web', '--external-backend', poc], env: {'E2E_SERVICE_ROLE_KEY': 'service-key'});
      expect(r.exitCode, 0, reason: '${r.stdout}\n${r.stderr}');
      expect(e.callLines('supabase'), isEmpty);
      final drive = e.callLines('flutter drive').single;
      final files = defineFiles(drive);
      expect(files, hasLength(2));
      expect(files.first, e.envFile);
      expect(files.last, endsWith('/harness.env.json'));
      expect(files.last, isNot(startsWith(e.artifacts)));
      expect(File(files.last).existsSync(), isFalse);
      expect(jsonDecode(File('${e.state}/harness.json').readAsStringSync()),
          {'E2E_SERVICE_ROLE_KEY': 'service-key'});
      expect(drive, isNot(contains('service-key')));
      expect(drive, isNot(contains('svc-env=set')));
      expect(r.stdout, isNot(contains(noKeyNote)));
      expect(File(e.envFile).readAsStringSync(), isNot(contains('service-key')));
      e.expectArtifactsFree('service-key');
    });
    test('(c) a malformed E2E_SERVICE_ROLE_KEY exits 3 before any suite (#528)', () async {
      e.writeEnvFile();
      final r = await e.run(['web', '--external-backend', poc], env: {'E2E_SERVICE_ROLE_KEY': 'bad key"x'});
      expect(r.exitCode, 3);
      expect(r.stderr, contains('e2e: E2E_SERVICE_ROLE_KEY was rejected — see '));
      expect(e.callLines('supabase'), isEmpty);
      expect(e.callLines('chromedriver'), isEmpty);
      expect(e.callLines('flutter drive'), isEmpty);
      e.expectArtifactsFree('bad key');
    });
```

7. Add this test at the end of the `runs` group (default mode ignores the env var and does not leak it):

```dart
    test('(d) default mode takes the key from supabase status, never from the environment (#528)', () async {
      final r = await e.run(['web', poc], env: {'E2E_SERVICE_ROLE_KEY': 'env-key'});
      expect(r.exitCode, 0, reason: '${r.stdout}\n${r.stderr}');
      // One call from supabase-up.sh (the app env file), one for the harness file.
      expect(e.callLines('supabase --workdir ${e.workdir} status -o env'), hasLength(2));
      expect(jsonDecode(File('${e.state}/harness.json').readAsStringSync()),
          {'E2E_SERVICE_ROLE_KEY': 'service-key'});
      final drive = e.callLines('flutter drive').single;
      expect(drive, isNot(contains('svc-env=set')));
      expect(drive, isNot(contains('env-key')));
      expect(r.stdout, isNot(contains(noKeyNote)));
    });
```

- [ ] **Step 2: Run the tests to verify they fail**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/tool/e2e_runner_script_test.dart`
Expected: FAIL. The 3 #528 failures are still there (`Expected: empty  Actual: [supabase --workdir … status -o env]`). Tests (a), (b) and (c) fail on the same `supabase` assertion or on the missing note or rejection message. Test (d) fails on `svc-env=set`. Every other test still passes.

- [ ] **Step 3: Implement in `scripts/e2e/run.sh`**

Replace the harness block (from the comment `# Harness-only defines (#434)` through the closing `fi` of the `supabase … status -o env` pipe) with:

```bash
# Harness-only defines (#434): the service-role key that integration_test
# harness code uses for DB assertions and admin promotion. It never goes
# into the app's env file, lives outside the artifacts (CI uploads those)
# and is removed on exit. With --external-backend no supabase CLI runs
# (#489, #528): the key comes from E2E_SERVICE_ROLE_KEY, checked by the same
# script; without it, suites that need it fail fast in E2eDb. The variable is
# unset before any flutter drive, in both modes.
harness_args=()
if [ "$external" -eq 1 ]; then
  if [ -n "${E2E_SERVICE_ROLE_KEY:-}" ]; then
    harness_dir="$(mktemp -d)"
    harness_env="$harness_dir/harness.env.json"
    if ! printf 'API_URL="%s"\nSERVICE_ROLE_KEY="%s"\n' "$backend_url" "$E2E_SERVICE_ROLE_KEY" |
      "$repo_root/scripts/e2e/write-harness-defines.sh" "$harness_env" >>"$run_dir/backend.log" 2>&1; then
      e2e_die "E2E_SERVICE_ROLE_KEY was rejected — see $run_dir/backend.log"
    fi
    harness_args=(--dart-define-from-file="$harness_env")
  else
    echo "e2e: E2E_SERVICE_ROLE_KEY is not set — suites that use the harness service-role client (suite_c_test) fail with 'E2E_SERVICE_ROLE_KEY missing'; export it to run them (docs/testing/e2e-runner.md)"
  fi
else
  harness_dir="$(mktemp -d)"
  harness_env="$harness_dir/harness.env.json"
  if ! supabase --workdir "$workdir" status -o env 2>>"$run_dir/backend.log" |
    "$repo_root/scripts/e2e/write-harness-defines.sh" "$harness_env" >>"$run_dir/backend.log" 2>&1; then
    e2e_die "could not write the harness define file — see $run_dir/backend.log"
  fi
  harness_args=(--dart-define-from-file="$harness_env")
fi
unset E2E_SERVICE_ROLE_KEY
```

`printf` is a bash builtin, so the key never appears in a process argument list. `backend_url` is already set in the external branch of the backend section.

In `run_suite`, replace the line `--dart-define-from-file="$harness_env" \` with:

```bash
        ${harness_args[@]+"${harness_args[@]}"} \
```

This form is safe under `set -u` when the array is empty.

In `usage()`, after the `Implied for web inside the docker/ dev container.` line, add:

```
                      Suites that need the service-role key read it from
                      E2E_SERVICE_ROLE_KEY (never via the supabase CLI).
```

In the header comment, after `# the container (#489).`, add `# There the harness service-role key comes from E2E_SERVICE_ROLE_KEY (#528).`

- [ ] **Step 4: Check the script syntax**

Run: `bash -n <repo>/scripts/e2e/run.sh`
Expected: no output, exit 0.

Run: `shellcheck <repo>/scripts/e2e/run.sh` (only if `command -v shellcheck` finds it; it was not installed on the planning host)
Expected: no new warnings in the changed block.

- [ ] **Step 5: Run the tests to verify they pass**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/tool/e2e_runner_script_test.dart`
Expected: `All tests passed!`, including the 3 tests that #528 lists and the new tests (a) to (d).

- [ ] **Step 6: Commit**

```bash
git -C <repo> add scripts/e2e/run.sh app/test/tool/e2e_runner_script_test.dart docs/superpowers/plans/2026-12-16-issue-528-external-backend-service-role.md
```
```bash
git -C <repo> commit -m "fix(e2e): no supabase CLI in --external-backend; harness key from E2E_SERVICE_ROLE_KEY (#528)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 2: E2eDb's missing-key error names the external-backend route

**Files:**
- Modify: `app/integration_test/support/harness/e2e_db.dart:33-36`
- Test: `app/test/e2e_fixtures/e2e_db_test.dart`

**Interfaces:**
- Consumes: the `E2E_SERVICE_ROLE_KEY` route from Task 1.
- Produces: the `StateError` message `E2E: E2E_SERVICE_ROLE_KEY missing; run via scripts/e2e/run.sh, which passes the harness define file (#434); with --external-backend, export E2E_SERVICE_ROLE_KEY first (docs/testing/e2e-runner.md)`

- [ ] **Step 1: Write the failing test**

Add to the `E2eDb.checkTarget` group in `app/test/e2e_fixtures/e2e_db_test.dart`:

```dart
    test('the missing-key error names the --external-backend route (#528)', () {
      expect(
          () => E2eDb.checkTarget('http://127.0.0.1:54321', ''),
          throwsA(isA<StateError>().having((e) => e.message, 'message',
              allOf(contains('--external-backend'), contains('export E2E_SERVICE_ROLE_KEY'), contains('docs/testing/e2e-runner.md')))));
    });
```

- [ ] **Step 2: Run it to verify it fails**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/e2e_fixtures/e2e_db_test.dart`
Expected: FAIL on the new test, because the message lacks `--external-backend`.

- [ ] **Step 3: Implement**

In `E2eDb.checkTarget`, set the empty-key `StateError` message to the exact string in **Produces** above, split across adjacent string literals. Update the class doc comment (lines 16-18) so it says the key comes from the harness define file that `scripts/e2e/run.sh` writes, from `supabase status` by default or from `E2E_SERVICE_ROLE_KEY` with `--external-backend` (#528).

- [ ] **Step 4: Run the tests to verify they pass**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/e2e_fixtures`
Expected: `All tests passed!` (`e2e_db_test.dart` and `service_role_isolation_test.dart`).

- [ ] **Step 5: Commit**

```bash
git -C <repo> add app/integration_test/support/harness/e2e_db.dart app/test/e2e_fixtures/e2e_db_test.dart
```
```bash
git -C <repo> commit -m "fix(e2e): E2eDb missing-key error names the --external-backend route (#528)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 3: Docs match the behaviour

**Files:**
- Modify: `docs/testing/e2e-runner.md`
- Modify: `docs/testing/e2e-suite-c.md:15`

- [ ] **Step 1: Edit `docs/testing/e2e-runner.md`**

1. In the `**--external-backend**` step list, change step 4 to: `4. The harness key: from E2E_SERVICE_ROLE_KEY when set, otherwise a note (see [The service-role key](#the-service-role-key-harness-only)). Then the suites, as for web / android.`
2. In the paragraph after it (`No supabase-up.sh, parity check or seed runs. …`), add the sentence `No supabase CLI call is made at all (#528).`
3. In the `Every flutter drive gets …` paragraph, replace the last sentence (`It also gets a second --dart-define-from-file: …`) with: `Harness code also gets the service-role key through a second --dart-define-from-file; see the next section.`
4. Insert a new section before `## Shared stack warning`:

````markdown
## The service-role key (harness only)

Suites that assert DB state or promote the app's session need the local stack's service-role key as the `E2E_SERVICE_ROLE_KEY` define. Today that is `suite_c_test`, through `E2eDb`. The runner passes the key as a second `--dart-define-from-file`. `scripts/e2e/write-harness-defines.sh` writes that file (mode 600) to a private `mktemp -d` directory outside the artifacts, and the runner removes it on exit (#434). The app's env file never holds the key.

- Default mode: the key comes from `supabase --workdir <workdir> status -o env`. An `E2E_SERVICE_ROLE_KEY` in the environment is ignored.
- `--external-backend` (and `web` in the dev container): the runner never calls the `supabase` CLI (#528). It takes the key from the `E2E_SERVICE_ROLE_KEY` environment variable and checks it with the same script: the URL must be local and the key may contain only `A-Z a-z 0-9 . _ -`. A bad key stops the run with `E2E_SERVICE_ROLE_KEY was rejected …` (exit 3). Without the variable, the runner prints `e2e: E2E_SERVICE_ROLE_KEY is not set …` and runs every suite without the harness file. Suites that need the key then fail fast with `E2E: E2E_SERVICE_ROLE_KEY missing …`. The other suites are unaffected.
- In both modes the runner unsets `E2E_SERVICE_ROLE_KEY` before `flutter drive`.

On the host, the key is the local stack's default, printed by `supabase status`:

```bash
export E2E_SERVICE_ROLE_KEY="$(supabase --workdir . status -o env | sed -n 's/^SERVICE_ROLE_KEY="\(.*\)"$/\1/p')"
scripts/e2e/run.sh web --external-backend
```

In the dev container, print it on the host with `supabase status -o env | grep '^SERVICE_ROLE_KEY='`. Then run `export E2E_SERVICE_ROLE_KEY=<value>` in the container before `just e2e-web`. Never put it in `docker/.env` or any committed file.
````

5. Container section, step 2: append `To run suite_c_test there too, export E2E_SERVICE_ROLE_KEY first (see [The service-role key](#the-service-role-key-harness-only)).`
6. Artifacts tree: change the `backend.log` comment to `supabase-up + parity + seed output (external backend: harness key check only)`.
7. Failure modes table: add the row `| E2E_SERVICE_ROLE_KEY was rejected — see <run>/backend.log | --external-backend: the variable holds more than the key (quotes, spaces) or the env file is not local. Re-export the bare SERVICE_ROLE_KEY value. |`
8. Environment variables table: add the row `| E2E_SERVICE_ROLE_KEY | unset | --external-backend only: the local stack's service-role key for harness code (suite_c_test). Ignored in default mode; unset before flutter drive |`
9. Tests paragraph: add the sentence `It also checks that external-backend mode takes the harness key from E2E_SERVICE_ROLE_KEY (or prints a note without it), never calls the supabase CLI, and keeps the key out of the env file, the artifacts and flutter's environment (#528).`

Format the table rows and inline names in backticks, the same way the surrounding rows do.

- [ ] **Step 2: Edit `docs/testing/e2e-suite-c.md` line 15**

Replace the bullet with:

```markdown
- #493's `--external-backend` mode never calls the `supabase` CLI (#528). There, export `E2E_SERVICE_ROLE_KEY` before the run (see [e2e-runner.md](e2e-runner.md#the-service-role-key-harness-only)). Without it, the runner prints a note and Suite C fails fast with `E2E: E2E_SERVICE_ROLE_KEY missing; … with --external-backend, export E2E_SERVICE_ROLE_KEY first …`.
```

- [ ] **Step 3: Check the docs for local paths**

Run: `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs`
Expected: no output.

- [ ] **Step 4: Commit**

```bash
git -C <repo> add docs/testing/e2e-runner.md docs/testing/e2e-suite-c.md
```
```bash
git -C <repo> commit -m "docs(e2e): service-role key route for --external-backend (#528)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 4: Verify, drift check, PR, issue hand-off

- [ ] **Step 1:** `env -C <repo>/app $HOME/development/flutter/bin/flutter pub get`. Expected: exit 0.
- [ ] **Step 2:** `env -C <repo>/app $HOME/development/flutter/bin/flutter analyze lib test`. Expected: `No issues found!`
- [ ] **Step 3:** `env -C <repo>/app $HOME/development/flutter/bin/flutter analyze integration_test`. Expected: `No issues found!`
- [ ] **Step 4:** `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/tool/e2e_runner_script_test.dart`. Expected: `All tests passed!`
- [ ] **Step 5:** `env -C <repo>/app $HOME/development/flutter/bin/flutter test --exclude-tags golden`. Expected: `All tests passed!` If anything outside this change fails, check it against `origin/master` before touching it.
- [ ] **Step 6:** `bash -n <repo>/scripts/e2e/run.sh`. Expected: no output. Run `shellcheck <repo>/scripts/e2e/run.sh` only if shellcheck is installed.
- [ ] **Step 7 (A6, specs):** This is infra only. No screen rows in `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` change. Do not edit it.
- [ ] **Step 8 (A7, drift):** `git -C <repo> fetch origin`, then `git -C <repo> log origin/master..HEAD --oneline`. Expected: only the 3 commits from Tasks 1-3. If there is a foreign commit, return `STOPPED foreign commits on branch`.
- [ ] **Step 9:** `git -C <repo> grep -n -e "/hom[e]/" -- docs scripts app/test app/integration_test`. Expected: no output.
- [ ] **Step 10 (A8):** `git -C <repo> push -u origin agent/issue-528-external-backend-service-role`. Never force-push, never push master.
- [ ] **Step 11 (A8):** Run `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-528-external-backend-service-role --title "[infra] e2e runner: no supabase CLI in --external-backend; harness key from E2E_SERVICE_ROLE_KEY (#528)" --body-file <scratch body file>`. The body contains:
  - `Closes #528`
  - A change summary: run.sh external branch plus `harness_args`, the env-var route and its note, `unset` before flutter, the E2eDb message, docs.
  - Results: the analyze output (`No issues found!` for `lib test` and `integration_test`), the targeted test file passing (including the 3 tests that were failing), the full `--exclude-tags golden` suite count, and `bash -n` clean.
  - A last line that is exactly `🤖 Generated with [Claude Code](https://claude.com/claude-code)`.
- [ ] **Step 12 (A9):** `gh issue comment 528 --repo Maortz/allergy-detector --body "PR: <url> — --external-backend no longer calls the supabase CLI; harness key via E2E_SERVICE_ROLE_KEY (docs/testing/e2e-runner.md)."`
- [ ] **Step 13 (A9):** `gh issue edit 528 --repo Maortz/allergy-detector --remove-label agent-in-progress`
