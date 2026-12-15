# Issue #489: e2e-web Inside the docker/ Dev Container Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** `e2e-web` works inside the `docker/` dev container against a Supabase stack the user brought up and seeded on the host (option 2 from #431). The runner gets an `--external-backend` mode, the compose file gets `host.docker.internal`, and the image gets Chrome for Testing, a matching chromedriver and `socat`.

**Architecture:** `scripts/e2e/run.sh` gains `--external-backend`. In that mode it skips `supabase-up.sh`, the parity check and the seed, reads the API port from the existing env file (`app/e2e.env.json`, bind-mounted from the host), and checks `http://127.0.0.1:<port>/auth/v1/health` before chromedriver starts. Inside the dev container, `web` turns this mode on by itself. If nothing listens on `127.0.0.1:<port>`, the runner starts a `socat` forward to `host.docker.internal:<port>` and stops it in the EXIT trap. The localhost-only guards (`write-dart-defines.sh`, `requireLocalApiUrl`, the runner's env-file grep) stay unchanged. `android` and `all` in the container still fail fast with `emulator not available in container`. The image installs a pinned Chrome for Testing plus chromedriver under `/opt/chrome-for-testing/<version>/`, and the runner's Chrome discovery learns that root.

**Tech Stack:** bash (`set -euo pipefail`), `socat`, `curl`, `getent`, Docker Compose (`extra_hosts: host-gateway`, `shm_size`), Dockerfile on `ghcr.io/cirruslabs/flutter:stable` (Ubuntu 24.04 noble), Chrome for Testing 158.0.8127.107, `just`, `flutter_test` (script tests with stub executables).

**Spec:** GitHub issue #489 (body + acceptance criteria), the #431 planning comment it links (option 2), and the #431 runner: `scripts/e2e/run.sh`, `scripts/e2e/run-lib.sh`, `app/test/tool/e2e_runner_script_test.dart`, `docs/testing/e2e-runner.md`.

## Starting state (already done by the orchestrator, do not redo)

- Issue #489 is claimed (`agent-in-progress`).
- The worktree `<repo>/.claude/worktrees/issue-489` exists on branch `agent/issue-489-e2e-web-in-container`, created from `origin/master` (618b17a). This plan is its first commit. **Do not create another branch or worktree.** Execution starts at Task 1, inside the worktree.
- In this plan, `<wt>` = `<repo>/.claude/worktrees/issue-489`. `<repo>` = the main repository root. `<scratchpad>` = your session scratchpad directory. Never write a real absolute path into a committed file, the PR body or a comment.

## Hard rules (verbatim from the orchestrator; they override everything below)

- Do the work in a git worktree under `<repo>/.claude/worktrees/issue-489`, NOT in the main working copy — the main copy must stay on master, clean.
- ONE shell command per Bash call — no chaining with `&&`, `;` or pipes of approval-gated commands. In zsh, never put backtick-quoted text inside a double-quoted command-line argument (e.g. a PR body) — it gets executed; write bodies to a file under the scratchpad and use `--body-file`.
- A shared local Supabase stack runs on port 54321 — never `supabase db reset` or `supabase stop` it; any agent needing a stack must use a scratch copy (`SUPABASE_WORKDIR`) with its own project id/ports, and clean it up. Never touch an already-running emulator.
- Audit `git log origin/master..HEAD` for foreign commits before each PR.
- Do not block waiting on long GitHub Actions runs (including docker image builds that take very long); report what was observed and move on.

Additional project rules:

- Use `git -C <wt> ...` and `env -C <wt>/app flutter ...`; never `cd`.
- Never run `scripts/e2e/run.sh web|android|all` without `--external-backend` on this machine (that path resets the stack on 54321). This plan never needs a live run of those targets.
- Never use the image tag `allergy-detector-dev:latest` (a user container may run from it). The optional build in Task 5 uses `allergy-detector-dev:issue-489` and removes it afterwards.
- Never merge PRs, force-push or rebase shared branches.
- Commit footer: `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`. The PR body ends with `🤖 Generated with [Claude Code](https://claude.com/claude-code)`.
- No spec `index.md` update: this infra issue touches no screen.

## Global Constraints (from the issue)

- Flag name: `--external-backend`. Host flow: `just e2e-up`, then `just e2e-seed`. In the container the runner reuses the bind-mounted `app/e2e.env.json` and skips backend up, reset and seed.
- `docker/docker-compose.yml` adds `extra_hosts: ["host.docker.internal:host-gateway"]`. A local `socat` forward `127.0.0.1:<port>` → `host.docker.internal:<port>` keeps the localhost-only guards unchanged. **Do not edit** `scripts/e2e/write-dart-defines.sh`, `scripts/seed-e2e.dart` or the runner's existing env-file grep.
- The image installs Chrome for Testing, a matching chromedriver, and `socat`.
- In the container, `e2e-web` checks the external backend before chromedriver or any suite starts, and fails with a clear message when the host stack is not up.
- `e2e-android` in the container still exits with a message containing `emulator not available in container`.
- CLAUDE.md's Docker section documents the two-step flow.
- Out of scope: mounting the Docker socket, `network_mode: host`, an emulator in the container, the CI workflow (#440).

### Runner contract changes (shared by every task)

Usage text (`usage()` in `run.sh`), exactly:

```
Usage: scripts/e2e/run.sh <web|android|all|goldens> [--keep] [--external-backend] [suite ...]

Targets:
  web       backend up + reset + seed, then integration_test suites on headless Chrome
  android   backend up + reset + seed, then suites on a running emulator or the pixel AVD
  all       web, then android (one backend reset)
  goldens   golden-image tests (flutter test --tags golden from app/)

Options:
  --keep              leave the Supabase stack and the emulator running afterwards
  --external-backend  use a stack that is already up and seeded (host: just e2e-up,
                      then just e2e-seed) through E2E_ENV_FILE; no up, reset or seed.
                      Implied for web inside the docker/ dev container.
  -h, --help          print this help

Suites: integration_test/<name>_test.dart or <name>_test.dart (relative to
app/). Default: every app/integration_test/*_test.dart.

Exit codes: 0 passed, 1 suite failed, 2 usage error, 3 environment/backend.
Docs: docs/testing/e2e-runner.md
```

New variable: `E2E_BACKEND_HOST` (default `host.docker.internal`), set in `run.sh` right after `source .../run-lib.sh`: `E2E_BACKEND_HOST="${E2E_BACKEND_HOST:-host.docker.internal}"`. New variable `E2E_CFT_SYSTEM_ROOT` (default `/opt/chrome-for-testing`, Task 3).

Messages (stderr through `e2e_die`, so prefixed `e2e: `, exit 3 unless noted), exact text:

| Id | When | Text |
|---|---|---|
| M1 | env file missing (external) | `<env file> not found — bring the backend up on the host first: just e2e-up, then just e2e-seed` |
| M2 | env file URL not local (external) | `<env file> does not point at a local stack` |
| M3 | health check failed | `external Supabase backend not reachable at http://127.0.0.1:<port><via> — on the host run: just e2e-up, then just e2e-seed` where `<via>` is ` (forwarded to <E2E_BACKEND_HOST>:<port>)` inside the container and empty on the host |
| M4 | container, `socat` missing | `socat not found — rebuild the dev image (docker compose build, from docker/)` |
| M5 | container, backend host unresolvable | `<E2E_BACKEND_HOST> does not resolve — recreate the container from the current docker/docker-compose.yml (extra_hosts): docker compose up -d --force-recreate` |
| M6 | container, `android` or `all` | `emulator not available in container — run e2e-android / e2e on the host; e2e-web works here against the host's backend (docs/testing/e2e-runner.md)` |
| M7 | `goldens --external-backend` (usage error, exit 2) | `--external-backend does not apply to goldens` |

Info lines (stdout, plain `echo`):
- `e2e: forwarding 127.0.0.1:<port> -> <E2E_BACKEND_HOST>:<port> (socat)`
- `e2e: using the external backend at http://127.0.0.1:<port> (no up / reset / seed)`

## Conflict risk with open PRs (checked at planning time)

- **PR #491 (#439)** changes `scripts/e2e/run.sh` (the `E2E_SCREENSHOT_DIR` line in `run_suite`, a UX-report step appended before the final exit, the header comment), `app/test/tool/e2e_runner_script_test.dart` (the `dart` stub, one expectation in `android: artifacts land ...`, three tests appended to the end of the `runs` group), `Justfile` (two recipes after `goldens:`) and `docs/testing/e2e-runner.md`. To keep the merge small: do not touch `run_suite`, the script's tail after `case "$target" in ... esac`, the `dart` stub, or the `runs` group; put the new test group between `dev container` and `goldens`; in the `Justfile` change only the comment block above `e2e-web`. The header comment of `run.sh` (lines 1–6) will conflict trivially.
- **PR #492 (#440)** adds a `## CI` section to `docs/testing/e2e-runner.md` directly after the line `Running web E2E inside the container is follow-up #489.`, which Task 4 replaces. Expect a textual conflict there. The resolution keeps both sections.
- Whichever PR lands second resolves. Mention both in the PR body.

## Review Focus

1. Env file with `http://localhost:<port>` (allowed by `write-dart-defines.sh`): the port must still be parsed, and the health check still goes to `127.0.0.1`. Test in Task 1.
2. A failing suite, or a backend that is down, must still stop the `socat` forward. `--keep` must not keep it (it is not "the stack"). Tests in Task 2.
3. A container created before this change (no `extra_hosts`) or an old image (no `socat`): clear messages M5/M4, not a hang. M5 test in Task 2. M4 cannot be tested reliably, because a host may have `/usr/bin/socat`; it is covered by review only.
4. An isolated host stack (port ≠ 54321): forward and health use the env file's port, not `supabase/config.toml`. Covered because the tests use a random port. The docs tell the user that `E2E_ENV_FILE` must point inside the bind mount.
5. Something already listening on `127.0.0.1:<port>` in the container (a manual forward): reuse it, never start a second `socat`, and still run the health check. Test in Task 2.

---

### Task 1: `--external-backend` on the host

**Files:**
- Modify: `scripts/e2e/run.sh` (usage, arg parsing, preflight block, backend block)
- Modify: `scripts/e2e/run-lib.sh` (two new functions)
- Test: `app/test/tool/e2e_runner_script_test.dart`

**Interfaces:**
- Produces (run-lib.sh):
  - `e2e_preflight_external <env_file>`: checks `flutter` and `curl` on PATH, then M1, then M2, and sets `E2E_API_PORT` from the env file's `SUPABASE_URL`. Inside the dev container (`e2e_in_dev_container`) it also checks M4 (`command -v socat`) and M5 (`getent hosts "$E2E_BACKEND_HOST" >/dev/null 2>&1`). Task 2 adds the container half, but write the function whole here.
  - `e2e_backend_healthy <port>`: returns 0 iff `curl` gets an HTTP 2xx from `http://127.0.0.1:<port>/auth/v1/health`.
- Produces (run.sh): variable `external` (0/1). Variables `env_file` and `workdir` are now set **before** preflight.

- [ ] **Step 1: Write the failing tests**

In `RunnerEnv.create()`, replace the `curl` stub so a health probe is logged and answered (chromedriver readiness keeps its old behaviour), and add a `socat` stub (Task 2 uses it; it must exist now so no real `socat` is ever started):

```dart
    env.stub('${env.stubs}/curl', '''
case "\$*" in
  *"/auth/v1/health"*)
    $log
    if [ -n "\${STUB_WAIT_FORWARD:-}" ]; then for i in \$(seq 50); do grep -q "^socat " "\$STUB_STATE/calls.log" 2>/dev/null && break; sleep 0.1; done; fi
    printf '%s' "\${STUB_BACKEND_HTTP:-200}"
    exit 0 ;;
esac
exec grep -q "^chromedriver " "\$STUB_STATE/calls.log"''');
    env.stub('${env.stubs}/socat', '''
$log
echo \$\$ > "\$STUB_STATE/socat.pid"
exec sleep 30''');
```

Add to `RunnerEnv`:

```dart
  /// Writes the env file a host `just e2e-up` would have written.
  void writeEnvFile([String? url]) => File(envFile).writeAsStringSync(
        '{\n  "SUPABASE_URL": "${url ?? 'http://127.0.0.1:$apiPort'}",\n  "SUPABASE_KEY": "anon-key"\n}\n',
      );
```

Change the `--help` expectation to the new first line: `'Usage: scripts/e2e/run.sh <web|android|all|goldens> [--keep] [--external-backend] [suite ...]'`. Add `test('goldens rejects --external-backend', ...)` to the `usage` group: exit 2, stderr contains `--external-backend does not apply to goldens`.

Add a new group `external backend` **between the `dev container` and `goldens` groups**, with `const poc = 'integration_test/e2e_poc_test.dart';` and these tests (no container env, so the host path):

```dart
    test('web skips up, reset and seed and checks the stack first', () async {
      e.writeEnvFile();
      final r = await e.run(['web', '--external-backend', poc]);
      expect(r.exitCode, 0, reason: '${r.stdout}\n${r.stderr}');
      expect(e.callLines('supabase'), isEmpty);
      expect(e.callLines('docker'), isEmpty);
      expect(e.callLines('dart scripts/seed-e2e.dart'), isEmpty);
      expect(e.callLines('socat'), isEmpty);
      expect(e.callLines('curl').single, contains('http://127.0.0.1:${e.apiPort}/auth/v1/health'));
      final calls = e.calls;
      expect(calls.indexOf('curl'), lessThan(calls.indexOf('chromedriver --port')));
      final drive = e.callLines('flutter drive').single;
      expect(drive, contains('--dart-define-from-file=${e.envFile}'));
      expect(drive, contains('--dart-define=E2E=true'));
      expect(r.stdout, contains('e2e: using the external backend at http://127.0.0.1:${e.apiPort} (no up / reset / seed)'));
      expect(File('${e.runDir.path}/summary.txt').readAsStringSync(), contains('PASS web e2e_poc_test'));
    });
    test('a localhost env file works and is probed on 127.0.0.1', () async {
      e.writeEnvFile('http://localhost:${e.apiPort}');
      final r = await e.run(['web', '--external-backend', poc]);
      expect(r.exitCode, 0, reason: '${r.stdout}\n${r.stderr}');
      expect(e.callLines('curl').single, contains('http://127.0.0.1:${e.apiPort}/auth/v1/health'));
    });
    test('missing env file exits 3 before anything runs', () async {
      final r = await e.run(['web', '--external-backend', poc]);
      expect(r.exitCode, 3);
      expect(r.stderr, contains('${e.envFile} not found — bring the backend up on the host first: just e2e-up, then just e2e-seed'));
      expect(e.calls, isEmpty);
    });
    test('a non-local env file is refused', () async {
      e.writeEnvFile('https://prod.example.supabase.co');
      final r = await e.run(['web', '--external-backend', poc]);
      expect(r.exitCode, 3);
      expect(r.stderr, contains('${e.envFile} does not point at a local stack'));
      expect(e.callLines('flutter drive'), isEmpty);
    });
    test('a stack that is down exits 3 before chromedriver', () async {
      e.writeEnvFile();
      final r = await e.run(['web', '--external-backend', poc], env: {'STUB_BACKEND_HTTP': '000'});
      expect(r.exitCode, 3);
      expect(r.stderr, contains('external Supabase backend not reachable at http://127.0.0.1:${e.apiPort} — on the host run: just e2e-up, then just e2e-seed'));
      expect(e.callLines('chromedriver'), isEmpty);
      expect(e.callLines('flutter drive'), isEmpty);
      expect(r.stdout, contains('E2E artifacts:'));
    });
    test('android reverses the env file port and never stops a stack', () async {
      e.writeEnvFile();
      final r = await e.run(['android', '--external-backend', poc]);
      expect(r.exitCode, 0, reason: '${r.stdout}\n${r.stderr}');
      expect(e.calls, contains('adb -s emulator-5584 reverse tcp:${e.apiPort} tcp:${e.apiPort}'));
      expect(e.callLines('supabase'), isEmpty);
    });
```

- [ ] **Step 2: Run the tests to verify they fail**

Run: `env -C <wt>/app flutter test test/tool/e2e_runner_script_test.dart`
Expected: FAIL. The new `external backend` tests and the two `usage` changes fail (`unknown option '--external-backend'`, old usage line). All other tests still pass.

- [ ] **Step 3: Implement**

`run.sh`:
- Replace the `usage()` heredoc with the contract text above.
- Arg loop: `--external-backend) external=1 ;;` (init `external=0` next to `keep=0`). After `[ -n "$target" ] || usage_error ...`: if `target = goldens` and `external = 1` → `usage_error "--external-backend does not apply to goldens"`.
- Move `env_file="${E2E_ENV_FILE:-$repo_root/app/e2e.env.json}"` up next to `workdir=` in the preflight block. The `export SUPABASE_WORKDIR=... E2E_ENV_FILE=...` line stays where it is.
- Preflight: `if [ "$external" -eq 1 ]; then e2e_preflight_external "$env_file"; else e2e_read_stack_config "$workdir"; e2e_preflight_backend; fi`, then the unchanged web/android preflight `case`.
- Backend block: wrap the existing body (the `e2e_stack_running` warning, `backend_step` and its three calls) in the `else` branch of the branch below, and leave the env-file grep guard after it unchanged (it runs in both modes). Task 2 adds the forward:

```bash
if [ "$external" -eq 1 ]; then
  backend_url="http://127.0.0.1:$E2E_API_PORT"
  via=""
  # (Task 2: container forward goes here and sets via)
  e2e_backend_healthy "$E2E_API_PORT" ||
    e2e_die "external Supabase backend not reachable at $backend_url$via — on the host run: just e2e-up, then just e2e-seed"
  echo "e2e: using the external backend at $backend_url (no up / reset / seed)"
else
  # ...existing backend steps, unchanged...
fi
```

`run-lib.sh` (add after `e2e_preflight_backend`, each with a short doc comment like its neighbours):
- `e2e_preflight_external`: parse the URL with `sed -n -E 's/.*"SUPABASE_URL": "(http:\/\/(127\.0\.0\.1|localhost):[0-9]+)".*/\1/p' "$1" | head -n 1`; empty → M2. Port = `${url##*:}` into `E2E_API_PORT`. Then the container-only M4/M5 checks.
- `e2e_backend_healthy`:

```bash
e2e_backend_healthy() {
  local code
  code="$(curl -s -o /dev/null -w '%{http_code}' --max-time 5 --retry 5 --retry-delay 1 \
    --retry-max-time 15 --retry-connrefused "http://127.0.0.1:$1/auth/v1/health" 2>/dev/null || true)"
  case "$code" in 2??) return 0 ;; *) return 1 ;; esac
}
```

(`/auth/v1/health` answers 200 without an `apikey` header on the local stack; this was verified against the shared stack at planning time. `--retry-connrefused` covers a forward that is still binding.)

- [ ] **Step 4: Run the tests to verify they pass**

Run: `env -C <wt>/app flutter test test/tool/e2e_runner_script_test.dart`
Expected: PASS (all tests, including the untouched `dev container` group, which still fails fast for `web` until Task 2).

- [ ] **Step 5: Commit**

`git -C <wt> add scripts/e2e/run.sh scripts/e2e/run-lib.sh app/test/tool/e2e_runner_script_test.dart`
`git -C <wt> commit -m "feat(e2e): --external-backend mode for the runner (#489)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

---

### Task 2: Container path — web uses the host backend through a socat forward

**Files:**
- Modify: `scripts/e2e/run.sh` (dev-container block, teardown, backend external branch)
- Test: `app/test/tool/e2e_runner_script_test.dart` (`dev container` group)

**Interfaces:**
- Consumes: `e2e_preflight_external`, `e2e_backend_healthy`, `external`, the `socat` and `curl` stubs, `writeEnvFile` (Task 1); `e2e_in_dev_container`, `e2e_port_open` (existing).
- Produces: `forward_pid` state variable and `stop_forward()` in `run.sh`.

- [ ] **Step 1: Write the failing tests**

Delete the `webContainerMessage` constant. Rewrite the `dev container` group: keep `android fails fast via the /.dockerenv marker`, `--help still works in the container` and `goldens runs in the container` unchanged. Replace `web fails fast via ALLERGY_DEV_CONTAINER` and `all fails fast with the web message` with the tests below. Helpers at the top of the group:

```dart
    const poc = 'integration_test/e2e_poc_test.dart';
    const container = {'ALLERGY_DEV_CONTAINER': '1', 'E2E_BACKEND_HOST': 'localhost', 'STUB_WAIT_FORWARD': '1'};
    bool alive(String pidFile) => Process.runSync('kill', ['-0', File(pidFile).readAsStringSync().trim()]).exitCode == 0;
```

Tests:

```dart
    test('web uses the host backend through a socat forward', () async {
      e.writeEnvFile();
      final r = await e.run(['web', poc], env: container);
      expect(r.exitCode, 0, reason: '${r.stdout}\n${r.stderr}');
      expect(e.callLines('socat').single,
          'socat TCP-LISTEN:${e.apiPort},bind=127.0.0.1,fork,reuseaddr TCP:localhost:${e.apiPort}');
      expect(r.stdout, contains('e2e: forwarding 127.0.0.1:${e.apiPort} -> localhost:${e.apiPort} (socat)'));
      expect(e.callLines('supabase'), isEmpty);
      expect(e.callLines('docker'), isEmpty);
      expect(e.callLines('dart scripts/seed-e2e.dart'), isEmpty);
      expect(e.callLines('flutter drive').single, contains('--dart-define-from-file=${e.envFile}'));
      expect(alive('${e.state}/socat.pid'), isFalse);
    });
    test('the forward is stopped after a failing suite and with --keep', () async {
      e.writeEnvFile();
      final r = await e.run(['web', '--keep', poc], env: {...container, 'STUB_FLUTTER_EXIT': '1'});
      expect(r.exitCode, 1);
      expect(alive('${e.state}/socat.pid'), isFalse);
    });
    test('web reuses a forward that already listens on the API port', () async {
      e.writeEnvFile();
      final busy = await ServerSocket.bind(InternetAddress.loopbackIPv4, e.apiPort);
      addTearDown(busy.close);
      final r = await e.run(['web', poc], env: {...container, 'STUB_WAIT_FORWARD': ''});
      expect(r.exitCode, 0, reason: '${r.stdout}\n${r.stderr}');
      expect(e.callLines('socat'), isEmpty);
      expect(e.callLines('curl'), hasLength(1));
    });
    test('web fails clearly when the host stack is down', () async {
      e.writeEnvFile();
      final r = await e.run(['web', poc], env: {...container, 'STUB_BACKEND_HTTP': '000'});
      expect(r.exitCode, 3);
      expect(r.stderr, contains(
          'external Supabase backend not reachable at http://127.0.0.1:${e.apiPort} (forwarded to localhost:${e.apiPort}) — on the host run: just e2e-up, then just e2e-seed'));
      expect(e.callLines('chromedriver'), isEmpty);
      expect(e.callLines('flutter drive'), isEmpty);
      expect(alive('${e.state}/socat.pid'), isFalse);
    });
    test('web without the host env file names the host steps', () async {
      final r = await e.run(['web', poc], env: container);
      expect(r.exitCode, 3);
      expect(r.stderr, contains('${e.envFile} not found — bring the backend up on the host first'));
      expect(e.calls, isEmpty);
    });
    test('web in a container without extra_hosts', () async {
      e.writeEnvFile();
      final r = await e.run(['web', poc], env: {...container, 'E2E_BACKEND_HOST': 'no-such-host.invalid'});
      expect(r.exitCode, 3);
      expect(r.stderr, contains('no-such-host.invalid does not resolve — recreate the container'));
      expect(e.calls, isEmpty);
    });
    test('all fails fast with the emulator message', () async {
      final r = await e.run(['all'], env: {'ALLERGY_DEV_CONTAINER': '1'});
      expect(r.exitCode, 3);
      expect(r.stderr, contains(androidContainerMessage));
      expect(e.calls, isEmpty);
    });
```

Also update the file's header comment: the dev-container path is now `web` → external backend (#489).

- [ ] **Step 2: Run the tests to verify they fail**

Run: `env -C <wt>/app flutter test test/tool/e2e_runner_script_test.dart`
Expected: FAIL. The new container `web` tests exit 3 with the old `Docker / Supabase not reachable in container` message. `all` shows the old web message.

- [ ] **Step 3: Implement in `run.sh`**

- Dev-container block becomes:

```bash
if e2e_in_dev_container; then
  case "$target" in
    android | all) e2e_die "emulator not available in container — run e2e-android / e2e on the host; e2e-web works here against the host's backend (docs/testing/e2e-runner.md)" ;;
    web) external=1 ;;
  esac
fi
```

  This must stay **before** `run_dir=` and preflight, exactly where the old block was. Goldens is unaffected.
- State: `forward_pid=""` next to `chromedriver_pid=""`. Add `stop_forward()`, a copy of `stop_chromedriver()` for `forward_pid`. In `teardown`, call `stop_forward` right after `stop_chromedriver`, outside the `--keep` branch (always stopped).
- External backend branch, replacing the Task 2 placeholder comment:

```bash
  if e2e_in_dev_container; then
    via=" (forwarded to $E2E_BACKEND_HOST:$E2E_API_PORT)"
    if ! e2e_port_open "$E2E_API_PORT"; then
      echo "e2e: forwarding 127.0.0.1:$E2E_API_PORT -> $E2E_BACKEND_HOST:$E2E_API_PORT (socat)"
      socat "TCP-LISTEN:$E2E_API_PORT,bind=127.0.0.1,fork,reuseaddr" "TCP:$E2E_BACKEND_HOST:$E2E_API_PORT" \
        >"$run_dir/forward.log" 2>&1 &
      forward_pid=$!
    fi
  fi
```

- Header comment (lines 1–13): add one sentence: `--external-backend` (implied for `web` in the dev container) uses an already seeded stack via `E2E_ENV_FILE`, forwarding to the host's stack from the container (#489). Update the exit-code-3 line to `including android/all in the docker/ dev container and an unreachable external backend`.

- [ ] **Step 4: Run the tests to verify they pass**

Run: `env -C <wt>/app flutter test test/tool/e2e_runner_script_test.dart`
Expected: PASS (all tests).

- [ ] **Step 5: Commit**

`git -C <wt> add scripts/e2e/run.sh app/test/tool/e2e_runner_script_test.dart`
`git -C <wt> commit -m "feat(e2e): e2e-web in the dev container via the host backend + socat forward (#489)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

---

### Task 3: Image and compose — Chrome for Testing, chromedriver, socat, just, host-gateway

**Files:**
- Modify: `docker/Dockerfile`
- Modify: `docker/docker-compose.yml`
- Modify: `scripts/e2e/run-lib.sh` (`e2e_preflight_web` Chrome discovery)
- Test: `app/test/tool/e2e_runner_script_test.dart` (one test in `external backend`)

**Interfaces:**
- Produces: Chrome at `/opt/chrome-for-testing/<CFT_VERSION>/chrome-linux64/chrome`, driver at `.../chromedriver-linux64/chromedriver`. The discovery root is overridable with `E2E_CFT_SYSTEM_ROOT` (default `/opt/chrome-for-testing`).

- [ ] **Step 1: Write the failing test** (group `external backend`)

```dart
    test('finds Chrome for Testing under the system root (dev image layout)', () async {
      e.writeEnvFile();
      final cft = '${e.root.path}/opt-cft/158.0.8127.107';
      Directory('$cft/chrome-linux64').createSync(recursive: true);
      Directory('$cft/chromedriver-linux64').createSync(recursive: true);
      File(e.chrome).copySync('$cft/chrome-linux64/chrome');
      File(e.chromedriver).copySync('$cft/chromedriver-linux64/chromedriver');
      Process.runSync('chmod', ['+x', '$cft/chrome-linux64/chrome', '$cft/chromedriver-linux64/chromedriver']);
      final r = await e.run(['web', '--external-backend', poc], env: {
        'CHROME_EXECUTABLE': '',
        'CHROMEDRIVER': '',
        'E2E_CFT_SYSTEM_ROOT': '${e.root.path}/opt-cft',
      });
      expect(r.exitCode, 0, reason: '${r.stdout}\n${r.stderr}');
      expect(e.callLines('flutter drive').single, contains('--chrome-binary=$cft/chrome-linux64/chrome'));
      expect(e.callLines('chromedriver'), hasLength(1));
    });
```

- [ ] **Step 2: Run it to verify it fails**

Run: `env -C <wt>/app flutter test test/tool/e2e_runner_script_test.dart --plain-name "system root"`
Expected: FAIL (`Chrome not found`), unless the machine has `google-chrome`/`chromium` in `/usr/bin`. In that case the `--chrome-binary` expectation fails instead.

- [ ] **Step 3: Implement discovery in `e2e_preflight_web`**

Replace the single `$HOME/.cache/chrome-for-testing` glob with a loop over the roots `"$HOME/.cache/chrome-for-testing"` then `"${E2E_CFT_SYSTEM_ROOT:-/opt/chrome-for-testing}"`. Within one root, take the newest (`sort -V | tail -n 1`, as today). Stop at the first root that yields one (`if [ -n "$E2E_CHROME" ]; then break; fi`, not `&& break`). **Do not** `sort -V` across roots, because full paths with different prefixes do not sort by version. The PATH fallback and the chromedriver sibling logic are unchanged (the sibling rule already matches `*/chrome-linux64/chrome`).

- [ ] **Step 4: Run the test file to verify it passes**

Run: `env -C <wt>/app flutter test test/tool/e2e_runner_script_test.dart`
Expected: PASS (all).

- [ ] **Step 5: Dockerfile**

Add a new root layer **after** the supercronic layer and before `# --- Claude Code CLI ---`. It must be root (before `USER dev`):

```dockerfile
# --- E2E web inside the container (#489): just, socat (forwards 127.0.0.1:<api
# port> to the host's Supabase; scripts/e2e/run.sh --external-backend), and a
# pinned Chrome for Testing + the same-version chromedriver. run.sh finds them
# under /opt/chrome-for-testing/<version>/. Chrome's runtime libs come from the
# archive's own deb.deps via apt-get satisfy (handles noble's t64 renames).
ARG CFT_VERSION=158.0.8127.107
RUN apt-get update \
    && apt-get install -y --no-install-recommends socat unzip \
    && curl --proto '=https' --tlsv1.2 -sSf https://just.systems/install.sh | bash -s -- --to /usr/local/bin \
    && mkdir -p /opt/chrome-for-testing/${CFT_VERSION} \
    && curl -fsSL -o /tmp/chrome-linux64.zip https://storage.googleapis.com/chrome-for-testing-public/${CFT_VERSION}/linux64/chrome-linux64.zip \
    && curl -fsSL -o /tmp/chromedriver-linux64.zip https://storage.googleapis.com/chrome-for-testing-public/${CFT_VERSION}/linux64/chromedriver-linux64.zip \
    && unzip -q /tmp/chrome-linux64.zip -d /opt/chrome-for-testing/${CFT_VERSION} \
    && unzip -q /tmp/chromedriver-linux64.zip -d /opt/chrome-for-testing/${CFT_VERSION} \
    && rm /tmp/chrome-linux64.zip /tmp/chromedriver-linux64.zip \
    && apt-get satisfy -y --no-install-recommends "$(paste -sd, /opt/chrome-for-testing/${CFT_VERSION}/chrome-linux64/deb.deps)" \
    && chmod -R a+rX /opt/chrome-for-testing \
    && /opt/chrome-for-testing/${CFT_VERSION}/chrome-linux64/chrome --version \
    && /opt/chrome-for-testing/${CFT_VERSION}/chromedriver-linux64/chromedriver --version \
    && rm -rf /var/lib/apt/lists/*
```

(158.0.8127.107 is the version validated on the host in `docs/testing/e2e-framework-decision.md`. Its `deb.deps` was checked at planning time: 30 Debian deps such as `libasound2 (>= 1.0.17)` and `libgtk-3-0 (>= 3.9.10) | libgtk-4-1`.) Do not install under the `dev` user's home directory: the `claude-home` volume is mounted over it and hides anything baked in there.

- [ ] **Step 6: docker-compose.yml**

In the `claude` service, add after `ports:`:

```yaml
    # in-container e2e-web (#489): the host's Supabase stack (just e2e-up). run.sh
    # forwards 127.0.0.1:<api port> to host.docker.internal:<api port> with socat,
    # so the localhost-only guards stay as they are. No Docker socket is mounted.
    extra_hosts:
      - "host.docker.internal:host-gateway"
    # headless Chrome (e2e-web) crashes with Docker's default 64 MB /dev/shm
    shm_size: "1gb"
```

Replace the comment above `- ALLERGY_DEV_CONTAINER=1` with: `marks the dev container: scripts/e2e/run.sh runs web against the host's backend (--external-backend, #489) and refuses android/all (no emulator). The runner also checks /.dockerenv, so older containers are covered too.`

- [ ] **Step 7: Validate compose (prints nothing on success; `--quiet` keeps interpolated secrets off the screen)**

Run: `docker compose -f <wt>/docker/docker-compose.yml config --quiet`
Expected: exit 0. Warnings about unset variables are fine.

- [ ] **Step 8: Commit**

`git -C <wt> add docker/Dockerfile docker/docker-compose.yml scripts/e2e/run-lib.sh app/test/tool/e2e_runner_script_test.dart`
`git -C <wt> commit -m "feat(docker): Chrome for Testing, chromedriver, socat, just and host-gateway for in-container e2e-web (#489)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

---

### Task 4: Documentation

**Files:**
- Modify: `CLAUDE.md` (Docker section; acceptance criterion)
- Modify: `docs/testing/e2e-runner.md`
- Modify: `docker/README.md`
- Modify: `Justfile` (comment block above `e2e-web` only)

- [ ] **Step 1: CLAUDE.md.** In `## Docker (dangerous mode)`, add a block after the "Pipeline control" block and before "Remote SSH access". Use this text:

```markdown
**Web E2E inside the container (two steps, #489):** the container has no Docker socket, so the Supabase backend runs on the host.
1. On the host, from the repo root: `just e2e-up`, then `just e2e-seed`. This writes the bind-mounted `app/e2e.env.json`.
2. In the container: `just e2e-web` (or `scripts/e2e/run.sh web`). It skips backend up/reset/seed, forwards `127.0.0.1:54321` to the host's stack (`host.docker.internal`, via `socat`), and fails with a clear message when the host stack is not up. `e2e-android` / `e2e` still refuse with "emulator not available in container".

This needs an image rebuilt after #489 (`docker compose build`) and a recreated container (`docker compose up -d --force-recreate`) for `extra_hosts`. On the host, `scripts/e2e/run.sh web --external-backend` runs the same way against an already-seeded stack. Details: `docs/testing/e2e-runner.md`.
```

In "Key facts", change `- No Android emulator; image builds APKs and runs tests/analyze only.` to `- No Android emulator; the image builds APKs, runs tests/analyze/goldens, and runs web E2E against the host's backend (above).`

- [ ] **Step 2: docs/testing/e2e-runner.md.**
  - Usage block: the new first line. Options list: add `--external-backend` (same meaning as the usage text) and note `goldens` rejects it.
  - "What each target does": add an **`--external-backend`** paragraph. Preflight is `flutter`, `curl`, the env file (M1/M2) and, in the container, `socat` + `host.docker.internal`. Then the forward (container only, when nothing listens on the port), then `GET /auth/v1/health` (2xx required) before chromedriver. No `supabase-up.sh`, parity check or seed. Nothing is reset, so data written by earlier runs stays. Re-run `just e2e-up` + `just e2e-seed` on the host for a clean state.
  - "Teardown and --keep": add `the socat forward, if the runner started it: always stopped (also with --keep)`.
  - Artifacts tree: add `forward.log    socat output (container, external backend)`.
  - Failure modes table: add rows for M1, M3, M4, M5 and M6 with their fixes (host: `just e2e-up` + `just e2e-seed`; rebuild the image; recreate the container).
  - Replace the whole "Inside the docker/ dev container" section body: detection is unchanged; `web` implies `--external-backend` (two-step flow, as in CLAUDE.md); `android` / `all` → M6, exit 3; `goldens` works. The image ships Chrome for Testing 158.0.8127.107 + chromedriver in `/opt/chrome-for-testing` (Dockerfile `ARG CFT_VERSION`) plus `socat` and `just`. The compose file adds `extra_hosts: host.docker.internal:host-gateway` and `shm_size: 1gb`. For an isolated host stack, `E2E_ENV_FILE` must point inside the repo (the bind mount), e.g. `E2E_ENV_FILE=app/e2e.scratch.env.json`; the forward follows the file's port. Remove the sentence `Running web E2E inside the container is follow-up #489.`
  - Environment variables table: add `E2E_BACKEND_HOST` (`host.docker.internal`, the host the container forward targets) and `E2E_CFT_SYSTEM_ROOT` (`/opt/chrome-for-testing`). Extend the `CHROME_EXECUTABLE` auto text to `... chrome-linux64/chrome, else the newest under E2E_CFT_SYSTEM_ROOT, else google-chrome ...`.
  - Tests paragraph: add `the external-backend mode on the host and in the container (socat forward, health check, teardown)`.

- [ ] **Step 3: docker/README.md.** In "Bundled tools" add `just`, `socat`, and Chrome for Testing + chromedriver (pinned, `/opt/chrome-for-testing`). In "Notes", replace the emulator bullet's first sentence with `No Android emulator / device — this image builds APKs, runs tests/analyze/goldens, and runs web E2E against the host's Supabase (two steps: host just e2e-up + just e2e-seed, then just e2e-web in the container; see CLAUDE.md).`

- [ ] **Step 4: Justfile.** Change only the comment lines above `e2e-web`:

```
# --- One-command E2E runner (issue #431, docs/testing/e2e-runner.md) ---
# Flags: --keep (leave Supabase + emulator running), --external-backend (use a
# stack already up + seeded: just e2e-up, just e2e-seed), then optional suites.
# In the docker/ dev container e2e-web uses the host's backend (#489);
# e2e-android / e2e refuse there (no emulator).
```

- [ ] **Step 5: Path hygiene**

Run: `git -C <wt> grep -n --untracked -e "/hom[e]/" -- docs scripts Justfile CLAUDE.md`
Expected: no output. (`docker/` is excluded because its existing container paths under the `dev` user's home are legitimate. Check `git -C <wt> diff origin/master -- docker` by eye: no host path may be added.)

- [ ] **Step 6: Commit**

`git -C <wt> add CLAUDE.md docs/testing/e2e-runner.md docker/README.md Justfile`
`git -C <wt> commit -m "docs(e2e): two-step in-container e2e-web flow (#489)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

---

### Task 5: Full verification

One command per call. Record every result for the PR body.

- [ ] `env -C <wt>/app flutter pub get` → exit 0.
- [ ] `env -C <wt>/app flutter analyze lib test` → `No issues found!`
- [ ] `env -C <wt>/app flutter test --exclude-tags golden` → `All tests passed!`
- [ ] `bash -n <wt>/scripts/e2e/run.sh` → no output.
- [ ] `bash -n <wt>/scripts/e2e/run-lib.sh` → no output.
- [ ] `command -v shellcheck` → if it prints a path, run `shellcheck -x <wt>/scripts/e2e/run.sh <wt>/scripts/e2e/run-lib.sh` and fix any new findings. Otherwise record "shellcheck not available".
- [ ] `docker compose -f <wt>/docker/docker-compose.yml config --quiet` → exit 0.
- [ ] `just --justfile <wt>/Justfile --list` → lists `e2e-web` (Justfile still parses).
- [ ] **Optional, time-boxed image build (do not block on it).** Start it in the background (Bash `run_in_background: true`, timeout 600000): `docker build -t allergy-detector-dev:issue-489 <wt>/docker`. The base image (`ghcr.io/cirruslabs/flutter:stable`) is not cached locally, so expect a multi-GB pull. Do the PR steps (Task 6) meanwhile. If the build finishes before the PR body is written:
  - `docker run --rm --entrypoint /bin/bash allergy-detector-dev:issue-489 -c "socat -V | head -n 2; just --version; ls /opt/chrome-for-testing"` → versions and `158.0.8127.107`.
  - Write `<scratchpad>/probe.sh` containing `/opt/chrome-for-testing/*/chrome-linux64/chrome --version`, `/opt/chrome-for-testing/*/chromedriver-linux64/chromedriver --version`, `socat TCP-LISTEN:54321,bind=127.0.0.1,fork,reuseaddr TCP:host.docker.internal:54321 &`, `sleep 1`, `curl -s -o /dev/null -w "%{http_code}\n" http://127.0.0.1:54321/auth/v1/health`. Then: `docker run --rm --add-host host.docker.internal:host-gateway -v <scratchpad>/probe.sh:/probe.sh:ro --entrypoint /bin/bash allergy-detector-dev:issue-489 /probe.sh` → both versions `158.0.8127.107`, then `200`. This is a read-only GET against the shared stack's health endpoint; it never resets or writes anything.
  - `docker image rm allergy-detector-dev:issue-489` afterwards.
  - If the build is still running when the PR is created, stop only that background task (by its task id) or let it finish. Say so in the PR body.
- [ ] **Not done (state this in the PR body):** a full in-container `e2e-web` suite run. It needs the rebuilt image, a recreated dev container and a seeded host stack, and running suites against the shared 54321 stack would write to it.

---

### Task 6: Drift check, PR, issue, cleanup

- [ ] `git -C <wt> fetch origin`
- [ ] `git -C <wt> log origin/master..HEAD --oneline` → exactly the plan commit plus the four task commits. **Any other commit → STOP and report `STOPPED foreign commits on branch`.** If `origin/master` moved, still do not rebase. Just note it; conflicts are resolved by the review-response flow.
- [ ] `git -C <wt> push -u origin agent/issue-489-e2e-web-in-container`
- [ ] Write `<scratchpad>/pr-489.md` (Write tool) containing: `Closes #489`; a summary (`--external-backend`; container `web` implies it plus the `socat` forward and health check; `android`/`all` still refuse; image: CfT 158.0.8127.107 + chromedriver + socat + just; compose: `extra_hosts` + `shm_size`; CLAUDE.md/docs); the guards left unchanged (`write-dart-defines.sh`, `requireLocalApiUrl`); verification results from Task 5, including what was **not** verified (full in-container suite run; the image build, if not completed); the conflict note for PRs #491 and #492; the last line exactly `🤖 Generated with [Claude Code](https://claude.com/claude-code)`. No absolute local paths.
- [ ] `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-489-e2e-web-in-container --title "[infra] Run e2e-web inside the docker/ dev container (host backend) (#489)" --body-file <scratchpad>/pr-489.md`
- [ ] Write `<scratchpad>/issue-489-comment.md`: one paragraph linking the PR, plus the two-step flow. It ends with the same 🤖 line. Then `gh issue comment 489 --repo Maortz/allergy-detector --body-file <scratchpad>/issue-489-comment.md`
- [ ] `gh issue edit 489 --repo Maortz/allergy-detector --remove-label agent-in-progress`
- [ ] `git -C <repo> worktree remove <repo>/.claude/worktrees/issue-489` (after the push. If it refuses because of untracked files, report it; do not use `--force` on uncommitted work).
