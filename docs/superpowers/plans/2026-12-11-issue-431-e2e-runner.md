# Issue #431: One-Command E2E Runner Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** One command per target (`web`, `android`, `all`, `goldens`). Each brings up and seeds the local Supabase stack, runs the `integration_test` suites with `flutter drive` (headless Chrome or the `pixel` AVD), collects artifacts under a git-ignored `build/e2e/<timestamp>/<platform>/`, and tears down only what it started. Inside the `docker/` dev container, `web` and `android` fail fast with a clear message.

**Architecture:** `scripts/e2e/run.sh` is the CLI and orchestrator: argument parsing, backend, chromedriver/emulator lifecycle, suites, artifacts and an EXIT-trap teardown. It sources `scripts/e2e/run-lib.sh`, which holds container detection, stack-config parsing and per-target preflight checks. It reuses the existing #427/#428 pieces (`supabase-up.sh`, `check-schema-parity.sh`, `dart scripts/seed-e2e.dart`) unchanged. Thin `just` recipes wrap it. A Dart test (`app/test/tool/e2e_runner_script_test.dart`) drives the real script with stub executables (docker, supabase, flutter, dart, adb, emulator, chrome, chromedriver, curl) on `PATH`. Every branch (usage, container fail-fast, preflight failures, full fake runs and teardown) is therefore verified in `flutter test` and CI without Docker, an emulator or Chrome.

**Tech Stack:** bash (`set -euo pipefail`), `just` 1.45 (`[positional-arguments]`), Flutter 3.47.7 `flutter drive` + `integration_test`, the Supabase CLI, Android SDK `emulator`/`adb`, Chrome for Testing + chromedriver, and `flutter_test` for the script tests.

**Spec:** GitHub issue #431 (updated body plus the maintainer's latest comment choosing **option 3**). Also `docs/testing/e2e-framework-decision.md` (the PoC commands this runner wraps), `docs/testing/local-supabase-e2e.md` (#427 backend) and `scripts/README.md` (#428 seed).

## Starting state (already done by the orchestrator, do not redo)

- Issue #431 is claimed (`agent-in-progress`).
- The worktree `<repo>` is on branch `agent/issue-431-e2e-runner`, created from `origin/master` (74d3f8b). **Do not create another branch.** Execution starts at Task 1.
- `<repo>` = the worktree root. Every path and command in this plan uses `<repo>`. Never write the real absolute path into a committed file, PR body or comment.

## Hard constraints (maintainer rules)

- ONE shell command per Bash tool call: no `&&`, `;` or shell loops. A pipe into `grep`/`jq` to filter one command's output is OK. Use `git -C <repo>` / `env -C <dir>`, never `cd`.
- Flutter: `env -C <repo>/app $HOME/development/flutter/bin/flutter <args>`.
- Never merge PRs, never force-push, never rebase shared branches.
- Before pushing, audit `git -C <repo> log origin/master..HEAD --oneline` for foreign commits.
- Never `pumpAndSettle` in `search_scan_screen_test.dart` (this plan does not touch it). RTL-only testing; never add LTR variants.
- Never `supabase db reset` (or run `scripts/e2e/run.sh web|android|all` without `SUPABASE_WORKDIR`) against the shared host stack on port 54321. Live runs use only an isolated scratch copy (Task 5).
- No absolute home-directory paths and no maintainer email in committed files, the PR body or comments. Before the PR: `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs scripts Justfile CLAUDE.md` must print nothing.
- Commit footer: `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`. The PR body ends with `🤖 Generated with [Claude Code](https://claude.com/claude-code)`.

## Global Constraints (from the issue)

- Targets: `web`, `android`, `all` (both, sequentially), `goldens`. Chosen form: **`scripts/e2e/run.sh <target>`** plus `just e2e-web` / `just e2e-android` / `just e2e` / `just goldens`, documented in `docs/testing/e2e-runner.md` and CLAUDE.md.
- `goldens` runs `flutter test --tags golden` from `app/`.
- Every `flutter drive` uses `--dart-define-from-file=<env file>` **and** `--dart-define=E2E=true`. It never reads production credentials: `SUPABASE_URL`/`SUPABASE_KEY` from the parent environment (docker-compose sets them) are never passed.
- Artifacts go to the git-ignored `build/e2e/<timestamp>/<platform>/` (repo root). They contain the test logs, screenshots and `flutter` machine-readable output (`integration_response_data.json`; `results.json` for goldens). The path is printed at the end.
- Clean failure messages for: Docker not running, KVM unavailable, AVD missing, Chrome/chromedriver missing or version-mismatched, port 54321 (the stack's API port) busy.
- `--keep` leaves Supabase and the emulator running. The default tears down only what the script started.
- Host: both targets work. In the `docker/` dev container: `android` → message containing `emulator not available in container`; `web` (and `all`) → message containing `Docker / Supabase not reachable in container — run E2E on the host (see #489)`. In-container `e2e-web` is follow-up #489: **do not implement it.**
- Out of scope: the CI workflow (#440), the test cases themselves (#432–#435), and in-container web (#489).

### Runner contract (shared by every task)

```
Usage: scripts/e2e/run.sh <web|android|all|goldens> [--keep] [suite ...]
```

- `-h`/`--help` anywhere → print the usage text (first line exactly as above) to stdout, exit 0. This works inside the container too.
- `suite` = `integration_test/<name>_test.dart` or bare `<name>_test.dart` (relative to `app/`). Default: every `app/integration_test/*_test.dart`, sorted. An unknown suite → exit 2 before anything else runs.
- Exit codes: `0` all suites passed; `1` at least one suite (or goldens) failed; `2` usage error; `3` environment, preflight or backend failure (including the container fail-fast).
- Error lines go to stderr as `e2e: <message>`.
- Env knobs (documented in `docs/testing/e2e-runner.md`):

| Variable | Default | Meaning |
|---|---|---|
| `SUPABASE_WORKDIR` | `<repo>` | Directory containing `supabase/` (exported to the #427/#428 scripts) |
| `E2E_ENV_FILE` | `<repo>/app/e2e.env.json` | dart-define file written by `supabase-up.sh` (exported) |
| `E2E_ARTIFACTS_ROOT` | `<repo>/build/e2e` | Artifacts root |
| `CHROME_EXECUTABLE` / `CHROMEDRIVER` | auto (see Task 2) | Chrome / chromedriver binaries |
| `E2E_CHROMEDRIVER_PORT` | `4444` | chromedriver + `--driver-port` |
| `E2E_BROWSER_DIMENSION` | `412x915` | `--browser-dimension` |
| `E2E_AVD` | `pixel` | AVD to boot |
| `E2E_EMULATOR_PORT` | `5584` | Console port of a booted AVD → serial `emulator-<port>` |
| `E2E_BOOT_TIMEOUT` | `300` | Seconds to wait for `sys.boot_completed` |
| `E2E_KVM_DEVICE` | `/dev/kvm` | KVM device checked before booting |
| `E2E_SUITE_TIMEOUT` | `900` | `flutter drive --timeout` |
| `ALLERGY_DEV_CONTAINER` | unset | `1` = in the docker/ dev container (set by `docker/docker-compose.yml`) |
| `E2E_DOCKERENV` | `/.dockerenv` | Docker's container marker file |

## Review Focus

1. **A shared stack is already running at the target workdir.** The runner must reset and seed it (the issue's flow), print a `WARNING` that its data is wiped, and must **not** stop it at teardown. Test: `reuses a running stack and emulator without stopping them` (Task 3).
2. **Production `SUPABASE_URL`/`SUPABASE_KEY` are in the parent environment** (docker-compose exports them), or `supabase status` reports a non-local `API_URL`. No `flutter` call may carry them, and a non-local URL must abort before any suite runs. Tests: `production SUPABASE_* in the environment never reach flutter` and `refuses a non-local API URL before running suites` (Task 3).
3. **A suite fails or the backend step fails mid-run.** Teardown of what was started still runs, the artifacts path is still printed, and the exit code is 1 (suite) or 3 (backend). Tests: `failing suite exits 1 and still tears down` and the non-local URL test (Task 3).
4. **The developer's own emulator is already running.** It is reused (no second AVD, no KVM/AVD checks) and never killed, but the `adb reverse` the runner added is removed. Test: `reuses a running stack and emulator without stopping them` (Task 3).
5. **`flutter test` itself runs inside the docker container** (pipeline agents do this), where `ALLERGY_DEV_CONTAINER=1` and `/.dockerenv` exist. The script tests must not inherit them, so the harness uses `includeParentEnvironment: false` and points `E2E_DOCKERENV` at a missing file. Pinned by the harness in Task 1, and exercised by every host-path test.

## Shared-file conflict check (done while planning, 2026-12-11)

Open PRs: only **#396** (`feat/pipeline-efficiency-hardening`). It touches `CLAUDE.md` (Docker section, the `make pipeline-log` line), `docker/docker-compose.yml` (adds an `agent-logs` volume mount after `gradle-cache` and an `agent-logs:` named volume), `docker/Dockerfile`, `.github/workflows/ci.yml` and others.

- `CLAUDE.md`: this plan edits the **Commands** section and adds one bullet under Docker **Key facts**. Different hunks from #396. Low risk.
- `docker/docker-compose.yml`: this plan adds one `environment:` entry after `ENABLE_CRON`. #396 edits `volumes:`. Separate hunks. Low risk.
- `Justfile`, `.gitignore`, `docs/testing/*`: no open PR touches them. No risk.
- No edits to `.github/workflows/ci.yml` (CI is #440).

Re-run the check right before pushing (Task 6, Step 4).

## File Structure

| File | Action | Responsibility |
|---|---|---|
| `scripts/e2e/run.sh` | Create | CLI, suite resolution, backend, chromedriver/emulator lifecycle, suites, artifacts, summary, EXIT-trap teardown, goldens |
| `scripts/e2e/run-lib.sh` | Create | Sourced helpers: `e2e_die`, container detection, stack-config parsing, port probe, preflight per target, Chrome/chromedriver/emulator resolution |
| `app/test/tool/e2e_runner_script_test.dart` | Create | Drives `run.sh` with stub executables: usage, container fail-fast, preflight, full fake runs, teardown, artifacts |
| `app/test_driver/integration_test.dart` | Modify | Screenshots go to `$E2E_SCREENSHOT_DIR` (default unchanged), and the response JSON is also written on failure |
| `.gitignore` | Modify | Ignore repo-root `/build/` |
| `Justfile` | Modify | `e2e-web`, `e2e-android`, `e2e`, `goldens` recipes |
| `docker/docker-compose.yml` | Modify | `ALLERGY_DEV_CONTAINER=1` |
| `docs/testing/e2e-runner.md` | Create | Runner usage, prerequisites, env knobs, artifacts layout, failure modes, container behaviour |
| `docs/testing/local-supabase-e2e.md` | Modify | One link to the runner doc |
| `CLAUDE.md` | Modify | Commands section + Docker key-facts bullet |
| `docs/superpowers/plans/2026-12-11-issue-431-e2e-runner.md` | Add (this file) | Committed with Task 1 |

`docs/superpowers/specs/2026-05-19-stitch-screens/index.md` is **not** touched. This is an infra issue with no screen rows, so step A6 is a no-op (Task 6, Step 1).

---

### Task 1: Runner skeleton: usage, suite resolution, container fail-fast, goldens, test harness

**Files:**
- Create: `scripts/e2e/run.sh`, `scripts/e2e/run-lib.sh`
- Create: `app/test/tool/e2e_runner_script_test.dart`
- Modify: `.gitignore` (append `/build/`)

**Interfaces:**
- Produces (`run-lib.sh`, sourced by `run.sh` via `source "$(dirname "${BASH_SOURCE[0]}")/run-lib.sh"`):
  - `e2e_die <message...>`: `echo "e2e: $*" >&2; exit 3`.
  - `e2e_in_dev_container`: returns 0 iff `${ALLERGY_DEV_CONTAINER:-}` is `1` **or** the file `${E2E_DOCKERENV:-/.dockerenv}` exists.
- Produces (`run.sh` globals used by Tasks 2–3): `repo_root`, `app_dir="$repo_root/app"`, `target` (`web|android|all|goldens`), `keep` (`0|1`), `suites` (bash array of `integration_test/<name>_test.dart`), `run_dir` (`${E2E_ARTIFACTS_ROOT:-$repo_root/build/e2e}/$(date -u +%Y%m%dT%H%M%SZ)`, created only when work starts), and `usage_error <msg>` (prints `e2e: <msg>` plus the usage text to stderr, exits 2).
- Produces the test harness `RunnerEnv` (in the test file), reused by Tasks 2–3.

- [ ] **Step 1: Write the harness and the failing tests**

Create `app/test/tool/e2e_runner_script_test.dart`. The harness is load-bearing, so write it as given here. Stubs must keep these exact behaviours: later tasks assert on `calls.log` lines.

```dart
// Tests for scripts/e2e/run.sh (issue #431). They run the REAL script with
// stub executables first on PATH, so no Docker, emulator, Chrome or Supabase
// is ever touched. includeParentEnvironment is false so a run inside the
// docker/ dev container (ALLERGY_DEV_CONTAINER=1, /.dockerenv) still tests
// the host path.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

final String runnerPath = File('../scripts/e2e/run.sh').absolute.path;

const String webContainerMessage =
    'Docker / Supabase not reachable in container — run E2E on the host (see #489)';
const String androidContainerMessage = 'emulator not available in container';

Future<int> freePort() async {
  final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final port = socket.port;
  await socket.close();
  return port;
}

class RunnerEnv {
  RunnerEnv._(this.root, this.apiPort, this.driverPort);

  final Directory root;
  final int apiPort;
  final int driverPort;

  String get stubs => '${root.path}/stubs';
  String get state => '${root.path}/state';
  String get artifacts => '${root.path}/artifacts';
  String get workdir => '${root.path}/stack';
  String get envFile => '${root.path}/e2e.env.json';
  String get chrome => '${root.path}/chrome';
  String get chromedriver => '${root.path}/chromedriver';
  String get kvm => '${root.path}/kvm';
  String get sdk => '${root.path}/sdk';

  static Future<RunnerEnv> create() async {
    final root = await Directory.systemTemp.createTemp('e2e_runner_test');
    final env = RunnerEnv._(root, await freePort(), await freePort());
    for (final dir in [env.stubs, env.state, '${env.workdir}/supabase', '${env.sdk}/emulator']) {
      Directory(dir).createSync(recursive: true);
    }
    File('${env.workdir}/supabase/config.toml').writeAsStringSync(
      'project_id = "e2e-runner-test"\n\n[api]\nenabled = true\nport = ${env.apiPort}\n\n[db]\nport = 1\n',
    );
    File(env.kvm).writeAsStringSync('');
    const log = r'echo "$(basename "$0") $*" >> "$STUB_STATE/calls.log"';
    env.stub('${env.stubs}/docker', '''
$log
case "\$1" in
  info) exit "\${STUB_DOCKER_INFO_EXIT:-0}" ;;
  inspect) if [ -e "\$STUB_STATE/running" ]; then echo true; else echo false; fi ;;
esac
exit 0''');
    env.stub('${env.stubs}/supabase', '''
$log
case " \$* " in
  *" start "*) touch "\$STUB_STATE/running" ;;
  *" stop "*) rm -f "\$STUB_STATE/running" ;;
  *" status "*) printf 'API_URL="%s"\\nANON_KEY="anon-key"\\nSERVICE_ROLE_KEY="service-key"\\n' "\${STUB_API_URL:-http://127.0.0.1:\$STUB_API_PORT}" ;;
esac
exit 0''');
    env.stub('${env.stubs}/flutter',
        'echo "flutter \$* | pwd=\$PWD | shots=\${E2E_SCREENSHOT_DIR:-} | outputs=\${FLUTTER_TEST_OUTPUTS_DIR:-}" >> "\$STUB_STATE/calls.log"\n'
        'exit "\${STUB_FLUTTER_EXIT:-0}"');
    env.stub('${env.stubs}/dart', '$log\nexit 0');
    // "Ready" only once the chromedriver stub has logged, so a fast run can
    // never kill it before its calls.log line exists.
    env.stub('${env.stubs}/curl', r'exec grep -q "^chromedriver " "$STUB_STATE/calls.log"');
    env.stub('${env.stubs}/adb', '''
$log
case "\$*" in
  devices) printf 'List of devices attached\\n'; if [ -n "\${STUB_ADB_DEVICES:-}" ]; then printf '%b\\n' "\$STUB_ADB_DEVICES"; fi ;;
  *"emulator-5584 wait-for-device"*) for i in \$(seq 50); do grep -q "^emulator -avd" "\$STUB_STATE/calls.log" 2>/dev/null && break; sleep 0.1; done ;;
  *"getprop sys.boot_completed"*) echo 1 ;;
esac
exit 0''');
    env.stub('${env.sdk}/emulator/emulator', '''
$log
if [ "\$1" = "-list-avds" ]; then printf '%s\\n' "\${STUB_AVDS:-pixel}"; fi
exit 0''');
    env.stub(env.chrome, 'echo "Google Chrome for Testing \${STUB_CHROME_VERSION:-158.0.8127.107}"');
    env.stub(env.chromedriver, '''
if [ "\$1" = "--version" ]; then echo "ChromeDriver \${STUB_DRIVER_VERSION:-158.0.8127.107} (deadbeef)"; exit 0; fi
$log
exec sleep 30''');
    return env;
  }

  void stub(String path, String body) {
    File(path).writeAsStringSync('#!/bin/bash\n$body\n');
    Process.runSync('chmod', ['+x', path]);
  }

  String get calls {
    final f = File('$state/calls.log');
    return f.existsSync() ? f.readAsStringSync() : '';
  }

  List<String> callLines(String prefix) =>
      calls.split('\n').where((l) => l.startsWith(prefix)).toList();

  /// The single timestamped run directory under [artifacts].
  Directory get runDir {
    final dirs = Directory(artifacts).listSync().whereType<Directory>().toList();
    expect(dirs, hasLength(1));
    expect(dirs.single.path.split('/').last, matches(RegExp(r'^\d{8}T\d{6}Z$')));
    return dirs.single;
  }

  Future<ProcessResult> run(List<String> args, {Map<String, String> env = const {}}) {
    return Process.run(
      '/bin/bash',
      [runnerPath, ...args],
      includeParentEnvironment: false,
      environment: {
        'PATH': '$stubs:/usr/bin:/bin',
        'HOME': root.path,
        'STUB_STATE': state,
        'STUB_API_PORT': '$apiPort',
        'E2E_DOCKERENV': '${root.path}/no-dockerenv',
        'E2E_ARTIFACTS_ROOT': artifacts,
        'SUPABASE_WORKDIR': workdir,
        'E2E_ENV_FILE': envFile,
        'CHROME_EXECUTABLE': chrome,
        'CHROMEDRIVER': chromedriver,
        'E2E_CHROMEDRIVER_PORT': '$driverPort',
        'ANDROID_HOME': sdk,
        'E2E_KVM_DEVICE': kvm,
        'E2E_BOOT_TIMEOUT': '10',
        ...env,
      },
    );
  }

  void dispose() => root.deleteSync(recursive: true);
}
```

> **Implementer note:** stub bodies are bash. Keep the `\$` escapes inside non-raw Dart strings so Dart does not interpolate them; `$log` is the one intended Dart interpolation. The `curl` and `adb wait-for-device` stubs wait on `calls.log`, so the background chromedriver/emulator stubs have always logged before the run ends; do not simplify them away. Stub contract: every stub except `curl` and `chrome` appends `<name> <args>` to `$STUB_STATE/calls.log`. The `flutter` line additionally carries `| pwd=… | shots=… | outputs=…`.

Then the Task 1 tests. Use `late RunnerEnv e; setUp(() async => e = await RunnerEnv.create()); tearDown(() => e.dispose());`.

```dart
group('usage', () {
  test('--help prints usage and exits 0', () async {
    final r = await e.run(['--help']);
    expect(r.exitCode, 0);
    expect(r.stdout, contains('Usage: scripts/e2e/run.sh <web|android|all|goldens> [--keep] [suite ...]'));
  });
  test('no target exits 2', () async {
    expect((await e.run([])).exitCode, 2);
  });
  test('unknown target exits 2', () async {
    final r = await e.run(['bogus']);
    expect(r.exitCode, 2);
    expect(r.stderr, contains("unknown target 'bogus'"));
  });
  test('unknown option exits 2', () async {
    final r = await e.run(['web', '--bogus']);
    expect(r.exitCode, 2);
    expect(r.stderr, contains("unknown option '--bogus'"));
  });
  test('missing suite exits 2 before touching the backend', () async {
    final r = await e.run(['web', 'nope_test.dart']);
    expect(r.exitCode, 2);
    expect(r.stderr, contains('suite not found: nope_test.dart'));
    expect(e.calls, isNot(contains('supabase')));
  });
  test('goldens rejects suite arguments', () async {
    expect((await e.run(['goldens', 'e2e_poc_test.dart'])).exitCode, 2);
  });
});

group('dev container', () {
  test('web fails fast via ALLERGY_DEV_CONTAINER', () async {
    final r = await e.run(['web'], env: {'ALLERGY_DEV_CONTAINER': '1'});
    expect(r.exitCode, 3);
    expect(r.stderr, contains(webContainerMessage));
    expect(e.calls, isEmpty);
  });
  test('android fails fast via the /.dockerenv marker', () async {
    final marker = File('${e.root.path}/dockerenv')..writeAsStringSync('');
    final r = await e.run(['android'], env: {'E2E_DOCKERENV': marker.path});
    expect(r.exitCode, 3);
    expect(r.stderr, contains(androidContainerMessage));
    expect(e.calls, isEmpty);
  });
  test('all fails fast with the web message', () async {
    final r = await e.run(['all'], env: {'ALLERGY_DEV_CONTAINER': '1'});
    expect(r.exitCode, 3);
    expect(r.stderr, contains(webContainerMessage));
  });
  test('--help still works in the container', () async {
    expect((await e.run(['web', '--help'], env: {'ALLERGY_DEV_CONTAINER': '1'})).exitCode, 0);
  });
  test('goldens runs in the container', () async {
    final r = await e.run(['goldens'], env: {'ALLERGY_DEV_CONTAINER': '1'});
    expect(r.exitCode, 0);
    expect(e.callLines('flutter test --tags golden'), hasLength(1));
  });
});

group('goldens', () {
  test('runs flutter test --tags golden from app/ with a JSON report', () async {
    final r = await e.run(['goldens']);
    expect(r.exitCode, 0);
    final dir = e.runDir.path;
    final line = e.callLines('flutter ').single;
    expect(line, contains('flutter test --tags golden --file-reporter json:$dir/goldens/results.json'));
    expect(line, matches(RegExp(r'pwd=\S+/app ')));
    expect(File('$dir/goldens/flutter_test.log').existsSync(), isTrue);
    expect(r.stdout, contains('E2E artifacts: $dir'));
    expect(e.calls, isNot(contains('docker')));
  });
  test('a golden failure exits 1', () async {
    expect((await e.run(['goldens'], env: {'STUB_FLUTTER_EXIT': '1'})).exitCode, 1);
  });
});
```

- [ ] **Step 2: Run the tests to verify they fail**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/tool/e2e_runner_script_test.dart`
Expected: FAIL (bash: `run.sh`: No such file or directory → wrong exit codes).

- [ ] **Step 3: Implement `run-lib.sh` (`e2e_die`, `e2e_in_dev_container`) and `run.sh` skeleton**

`run.sh` (`#!/usr/bin/env bash`, `set -euo pipefail`). After creating it, run `chmod +x <repo>/scripts/e2e/run.sh` (one call). The `just` recipes execute it directly, and git records mode 100755 like the sibling scripts. `run-lib.sh` is only sourced, so it stays 100644. Behaviour, in order:
1. Header comment: purpose, usage line, exit codes, pointer to `docs/testing/e2e-runner.md`.
2. `repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"`, then source `run-lib.sh`.
3. Parse args: `-h|--help` → usage to stdout, exit 0 (check all args first, so `web --help` works). The first non-option arg is the target (`web|android|all|goldens`, else `usage_error "unknown target '<x>'"`). `--keep` → `keep=1`. Any other `-*` → `usage_error "unknown option '<x>'"`. The remaining args are suites. No target → `usage_error "missing target"`.
4. Resolve suites (not for goldens; goldens with suites → `usage_error "goldens takes no suite arguments"`): each arg → `integration_test/$(basename "$arg")`; must exist under `app/`, else `usage_error "suite not found: <arg>"`. With no args → `app/integration_test/*_test.dart` sorted (`e2e_die "no integration_test/*_test.dart suites found"` if none).
5. Container check: if `e2e_in_dev_container`: `web|all` → `e2e_die "Docker / Supabase not reachable in container — run E2E on the host (see #489)"`; `android` → `e2e_die "emulator not available in container — run e2e-android on the host (see #489)"`; `goldens` proceeds.
6. `goldens`: `mkdir -p "$run_dir/goldens"`. Run `(cd "$app_dir" && flutter test --tags golden --file-reporter "json:$run_dir/goldens/results.json") 2>&1 | tee "$run_dir/goldens/flutter_test.log"`, keeping the status (pipefail). If `app/test/goldens/failures` exists, copy it to `$run_dir/goldens/failures`. Print `E2E artifacts: $run_dir`. Exit 0 on pass, else 1.
7. `web|android|all`: stub out with `e2e_die "not implemented"` for now (Task 2/3 replace it).

Append to `<repo>/.gitignore` (after the `# Flutter` block):

```
# E2E runner artifacts (issue #431): build/e2e/<timestamp>/<platform>/
/build/
```

- [ ] **Step 4: Run the tests to verify they pass**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/tool/e2e_runner_script_test.dart`
Expected: PASS (all `usage`, `dev container` and `goldens` tests).

- [ ] **Step 5: Syntax-check both scripts**

Run: `bash -n <repo>/scripts/e2e/run.sh` → no output, exit 0.
Run: `bash -n <repo>/scripts/e2e/run-lib.sh` → no output, exit 0.
Run: `shellcheck <repo>/scripts/e2e/run.sh <repo>/scripts/e2e/run-lib.sh`. It is not installed on the dev host as of planning. If the shell reports `command not found`, note "shellcheck unavailable" for the PR body and continue. If it runs, fix every warning.

- [ ] **Step 6: Verify the ignore rule**

Run: `git -C <repo> check-ignore -v build/e2e/x/web/log.txt`
Expected: prints `.gitignore:<n>:/build/	build/e2e/x/web/log.txt`.

- [ ] **Step 7: Commit (includes this plan)**

Run, one per call:
- `git -C <repo> add scripts/e2e/run.sh scripts/e2e/run-lib.sh app/test/tool/e2e_runner_script_test.dart .gitignore docs/superpowers/plans/2026-12-11-issue-431-e2e-runner.md`
- `git -C <repo> ls-files -s scripts/e2e/run.sh` → mode `100755` (if `100644`, run `git -C <repo> update-index --chmod=+x scripts/e2e/run.sh`)
- `git -C <repo> commit -m "feat(e2e): runner skeleton, container fail-fast and goldens target (#431)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

---

### Task 2: Preflight checks with clear failure messages

**Files:**
- Modify: `scripts/e2e/run-lib.sh`, `scripts/e2e/run.sh`
- Test: `app/test/tool/e2e_runner_script_test.dart` (new `group('preflight', …)`)

**Interfaces:**
- Consumes: `e2e_die`, `target`, `repo_root` (Task 1).
- Produces (`run-lib.sh`), all calling `e2e_die` (exit 3) on failure:
  - `e2e_read_stack_config <workdir>`: sets `E2E_PROJECT_ID` (the `project_id = "…"` line, same sed as `check-schema-parity.sh`) and `E2E_API_PORT` (the first `port = N` after `[api]`: `awk '/^\[api\]$/{f=1;next} /^\[/{f=0} f && /^port[[:space:]]*=/{gsub(/[^0-9]/,"");print;exit}'`). Dies with `<workdir>/supabase/config.toml not found` or `cannot read project_id / [api] port from <config>`.
  - `e2e_port_open <port>`: `(exec 3<>"/dev/tcp/127.0.0.1/$1") 2>/dev/null`.
  - `e2e_stack_running`: `[ "$(docker inspect -f '{{.State.Running}}' "supabase_db_$E2E_PROJECT_ID" 2>/dev/null)" = true ]`.
  - `e2e_preflight_backend`: in order, `flutter` on PATH, then `dart`, `docker` (`Docker not found on PATH — install Docker`), `docker info` (`Docker is not running (docker info failed) — start the daemon; if you were just added to the docker group, open a new login shell`), `supabase` (`Supabase CLI not found on PATH`). Then, if not `e2e_stack_running` and `e2e_port_open $E2E_API_PORT`: `port $E2E_API_PORT is busy but Supabase project '$E2E_PROJECT_ID' is not running — stop whatever holds it (another Supabase project? run 'supabase stop' in its directory) or use an isolated stack (SUPABASE_WORKDIR, see docs/testing/local-supabase-e2e.md)`.
  - `e2e_preflight_web`: sets `E2E_CHROME`, `E2E_CHROMEDRIVER`, `E2E_CHROME_VERSION`, `E2E_DRIVER_VERSION`. Rules are in Step 3.
  - `e2e_running_emulator`: prints the first serial from `adb devices | awk 'NR>1 && $1 ~ /^emulator-/ && $2=="device" {print $1; exit}'`, or nothing.
  - `e2e_preflight_android`: sets `E2E_EMULATOR_BIN` (only when booting). Rules are in Step 3.
- `run.sh` calls, for `web`: `e2e_read_stack_config`, `e2e_preflight_backend`, `e2e_preflight_web`; for `android`: config, backend, android; for `all`: config, backend, web, android. **All preflight runs before any backend step.** After preflight, still `e2e_die "not implemented"` until Task 3.

- [ ] **Step 1: Write the failing tests**

```dart
group('preflight', () {
  test('Docker not running', () async {
    final r = await e.run(['web'], env: {'STUB_DOCKER_INFO_EXIT': '1'});
    expect(r.exitCode, 3);
    expect(r.stderr, contains('Docker is not running'));
    expect(e.calls, isNot(contains('supabase --workdir')));
  });
  test('API port busy while the stack is down', () async {
    final busy = await ServerSocket.bind(InternetAddress.loopbackIPv4, e.apiPort);
    addTearDown(busy.close);
    final r = await e.run(['web']);
    expect(r.exitCode, 3);
    expect(r.stderr, contains('port ${e.apiPort} is busy'));
  });
  test("a running stack's own port is not reported busy", () async {
    File('${e.state}/running').writeAsStringSync('');
    final busy = await ServerSocket.bind(InternetAddress.loopbackIPv4, e.apiPort);
    addTearDown(busy.close);
    final r = await e.run(['web'], env: {'STUB_DRIVER_VERSION': '157.0.1.2'});
    expect(r.exitCode, 3);
    expect(r.stderr, isNot(contains('is busy')));
    expect(r.stderr, contains('different major versions'));
  });
  test('CHROME_EXECUTABLE that is not executable', () async {
    final r = await e.run(['web'], env: {'CHROME_EXECUTABLE': '${e.root.path}/missing-chrome'});
    expect(r.exitCode, 3);
    expect(r.stderr, contains('CHROME_EXECUTABLE=${e.root.path}/missing-chrome is not an executable file'));
  });
  test('Chrome / chromedriver major version mismatch', () async {
    final r = await e.run(['web'], env: {'STUB_DRIVER_VERSION': '157.0.1.2'});
    expect(r.exitCode, 3);
    expect(r.stderr, contains('Chrome 158.0.8127.107 and chromedriver 157.0.1.2 have different major versions'));
  });
  test('chromedriver port busy', () async {
    final busy = await ServerSocket.bind(InternetAddress.loopbackIPv4, e.driverPort);
    addTearDown(busy.close);
    final r = await e.run(['web']);
    expect(r.exitCode, 3);
    expect(r.stderr, contains('chromedriver port ${e.driverPort} is busy'));
  });
  test('KVM unavailable', () async {
    final r = await e.run(['android'], env: {'E2E_KVM_DEVICE': '${e.root.path}/no-kvm'});
    expect(r.exitCode, 3);
    expect(r.stderr, contains('KVM unavailable: ${e.root.path}/no-kvm does not exist'));
  });
  test('AVD missing', () async {
    final r = await e.run(['android'], env: {'STUB_AVDS': 'other_avd'});
    expect(r.exitCode, 3);
    expect(r.stderr, contains("AVD 'pixel' not found"));
  });
  test('emulator binary missing', () async {
    final r = await e.run(['android'], env: {'ANDROID_HOME': '${e.root.path}/no-sdk'});
    expect(r.exitCode, 3);
    expect(r.stderr, contains('Android emulator binary not found'));
  });
  test('all checks android preflight before starting anything', () async {
    final r = await e.run(['all'], env: {'STUB_AVDS': 'other_avd'});
    expect(r.exitCode, 3);
    expect(e.calls, isNot(contains('supabase --workdir')));
  });
});
```

- [ ] **Step 2: Run the tests to verify they fail**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/tool/e2e_runner_script_test.dart`
Expected: the `preflight` tests FAIL (stderr is `not implemented`). Task 1 tests still PASS.

- [ ] **Step 3: Implement the preflight functions in `run-lib.sh` and call them from `run.sh`**

Web rules (`e2e_preflight_web`):
- `curl` on PATH (`curl not found on PATH`), used for the chromedriver readiness probe.
- Chrome: if `CHROME_EXECUTABLE` is set, it must be an executable file (`[ -x ] && [ -f ]`), else `CHROME_EXECUTABLE=<value> is not an executable file`. No fallback. Otherwise, take the newest `$HOME/.cache/chrome-for-testing/*/chrome-linux64/chrome` (`sort -V | tail -1`), else the first of `google-chrome google-chrome-stable chromium chromium-browser` on PATH, else `Chrome not found — set CHROME_EXECUTABLE or install Chrome for Testing (docs/testing/e2e-framework-decision.md)`.
- chromedriver: `CHROMEDRIVER` if set (same executable check, message `CHROMEDRIVER=<value> is not an executable file`). Else, when Chrome is `<dir>/chrome-linux64/chrome`, use `<dir>/chromedriver-linux64/chromedriver` if executable. Else `chromedriver` on PATH, else `$CHROMEWEBDRIVER/chromedriver` (GitHub runners), else `chromedriver not found — set CHROMEDRIVER or install it next to Chrome for Testing`.
- Versions: the first `grep -oE '[0-9]+(\.[0-9]+){3}'` match of each `--version`. If either is empty: `cannot read the version of <path>`. Majors (`${v%%.*}`) differ → `Chrome <cv> and chromedriver <dv> have different major versions — install matching versions (docs/testing/e2e-framework-decision.md)`.
- `e2e_port_open ${E2E_CHROMEDRIVER_PORT:-4444}` → `chromedriver port <p> is busy — stop the process holding it or set E2E_CHROMEDRIVER_PORT`.

Android rules (`e2e_preflight_android`):
- `adb` on PATH (`adb not found on PATH (Android SDK platform-tools)`).
- If `e2e_running_emulator` prints a serial, stop here. It will be reused, so the KVM/AVD checks are skipped.
- Emulator binary: the first executable of `$ANDROID_HOME/emulator/emulator`, `$ANDROID_SDK_ROOT/emulator/emulator`, `$HOME/Android/Sdk/emulator/emulator`, then `command -v emulator`. Skip unset vars. Otherwise `Android emulator binary not found (looked in $ANDROID_HOME/emulator, $ANDROID_SDK_ROOT/emulator, $HOME/Android/Sdk/emulator and PATH)`.
- KVM (`${E2E_KVM_DEVICE:-/dev/kvm}`): missing → `KVM unavailable: <dev> does not exist — enable virtualization (VT-x/AMD-V) in the BIOS and load the kvm module`. Not both readable and writable → `KVM unavailable: no read/write access to <dev> — add yourself to the kvm group and log in again`.
- AVD: `"$E2E_EMULATOR_BIN" -list-avds | grep -Fxq "${E2E_AVD:-pixel}"`, else `AVD '<avd>' not found (emulator -list-avds) — create it in Android Studio or set E2E_AVD`.

- [ ] **Step 4: Run the tests to verify they pass**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/tool/e2e_runner_script_test.dart`
Expected: PASS (all groups so far).

- [ ] **Step 5: Syntax check**

Run: `bash -n <repo>/scripts/e2e/run-lib.sh` → exit 0. Run: `bash -n <repo>/scripts/e2e/run.sh` → exit 0. Run shellcheck as in Task 1 Step 5, if available.

- [ ] **Step 6: Commit**

- `git -C <repo> add scripts/e2e/run.sh scripts/e2e/run-lib.sh app/test/tool/e2e_runner_script_test.dart`
- `git -C <repo> commit -m "feat(e2e): runner preflight checks with clear failure messages (#431)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

---

### Task 3: Backend, web/android execution, artifacts, teardown, driver output dir

**Files:**
- Modify: `scripts/e2e/run.sh`
- Modify: `app/test_driver/integration_test.dart`
- Test: `app/test/tool/e2e_runner_script_test.dart` (new `group('runs', …)`)

**Interfaces:**
- Consumes: Task 1 globals and Task 2 functions/variables (`E2E_PROJECT_ID`, `E2E_API_PORT`, `E2E_CHROME`, `E2E_CHROMEDRIVER`, `E2E_EMULATOR_BIN`, `e2e_stack_running`, `e2e_running_emulator`, `e2e_die`).
- Produces: the artifacts layout (documented in Task 4):

```
build/e2e/<UTC yyyymmddThhmmssZ>/
  backend.log                       supabase-up + parity + seed output
  summary.txt                       one "PASS|FAIL <platform> <suite>" line per suite
  web/chromedriver.log
  web/<suite>/flutter_drive.log
  web/<suite>/screenshots/*.png             (driver, E2E_SCREENSHOT_DIR)
  web/<suite>/failure_screenshots/          (flutter drive --screenshot)
  web/<suite>/integration_response_data.json (FLUTTER_TEST_OUTPUTS_DIR)
  android/emulator.log              only when the runner booted the AVD
  android/logcat.txt
  android/<suite>/...               same as web
  goldens/flutter_test.log, goldens/results.json, goldens/failures/
```

- Driver contract: `app/test_driver/integration_test.dart` writes screenshots to `${E2E_SCREENSHOT_DIR:-build/e2e_screenshots}/<name>.png` and passes `writeResponseOnFailure: true`. The default path is unchanged, so the PoC docs stay valid.

- [ ] **Step 1: Write the failing tests**

The helper `final poc = 'integration_test/e2e_poc_test.dart';` is used in every test below (the suite exists on master).

```dart
group('runs', () {
  test('android: starts, runs and tears down what it started', () async {
    final r = await e.run(['android', poc]);
    expect(r.exitCode, 0, reason: '${r.stdout}\n${r.stderr}');
    final calls = e.calls;
    final emu = e.callLines('emulator -avd').single;
    for (final flag in ['-avd pixel', '-port 5584', '-no-window', '-no-audio', '-no-snapshot-save']) {
      expect(emu, contains(flag));
    }
    expect(calls, contains('adb -s emulator-5584 reverse tcp:${e.apiPort} tcp:${e.apiPort}'));
    final drive = e.callLines('flutter drive').single;
    expect(drive, contains('--driver=test_driver/integration_test.dart --target=$poc -d emulator-5584'));
    expect(drive, contains('--dart-define-from-file=${e.envFile}'));
    expect(drive, contains('--dart-define=E2E=true'));
    final order = [
      'supabase --workdir ${e.workdir} start',
      'supabase --workdir ${e.workdir} db reset --local --yes',
      'dart tool/schema_parity.dart',
      'dart scripts/seed-e2e.dart',
      'flutter drive',
      'adb -s emulator-5584 reverse --remove tcp:${e.apiPort}',
      'adb -s emulator-5584 emu kill',
      'supabase --workdir ${e.workdir} stop',
    ].map(calls.indexOf).toList();
    expect(order, everyElement(greaterThanOrEqualTo(0)));
    expect(order, orderedEquals([...order]..sort()));
  });

  test('android: artifacts land in build/e2e/<ts>/android/<suite>', () async {
    final r = await e.run(['android', poc]);
    final dir = e.runDir.path;
    expect(File('$dir/android/e2e_poc_test/flutter_drive.log').existsSync(), isTrue);
    expect(File('$dir/backend.log').existsSync(), isTrue);
    expect(File('$dir/summary.txt').readAsStringSync(), contains('PASS android e2e_poc_test'));
    final drive = e.callLines('flutter drive').single;
    expect(drive, contains('shots=$dir/android/e2e_poc_test/screenshots'));
    expect(drive, contains('outputs=$dir/android/e2e_poc_test'));
    expect(r.stdout, contains('E2E artifacts: $dir'));
  });

  test('--keep leaves the started stack and emulator running', () async {
    final r = await e.run(['android', '--keep', poc]);
    expect(r.exitCode, 0);
    expect(e.calls, isNot(contains(' stop')));
    expect(e.calls, isNot(contains('emu kill')));
    expect(e.calls, isNot(contains('reverse --remove')));
  });

  test('reuses a running stack and emulator without stopping them', () async {
    File('${e.state}/running').writeAsStringSync('');
    final r = await e.run(['android', poc], env: {
      'STUB_ADB_DEVICES': r'emulator-5554\tdevice',
      'E2E_KVM_DEVICE': '${e.root.path}/no-kvm', // not checked when reusing
    });
    expect(r.exitCode, 0, reason: '${r.stdout}\n${r.stderr}');
    expect(r.stdout, contains('WARNING'));
    expect(e.callLines('emulator -avd'), isEmpty);
    expect(e.callLines('flutter drive').single, contains('-d emulator-5554'));
    expect(e.calls, contains('adb -s emulator-5554 reverse --remove tcp:${e.apiPort}'));
    expect(e.calls, isNot(contains('emu kill')));
    expect(e.calls, isNot(contains('supabase --workdir ${e.workdir} stop')));
  });

  test('production SUPABASE_* in the environment never reach flutter', () async {
    final r = await e.run(['android', poc], env: {
      'SUPABASE_URL': 'https://prod.example.supabase.co',
      'SUPABASE_KEY': 'prod-key',
    });
    expect(r.exitCode, 0);
    for (final line in e.callLines('flutter')) {
      expect(line, isNot(contains('prod.example')));
      expect(line, isNot(contains('prod-key')));
      expect(line, isNot(contains('SUPABASE_URL=')));
    }
  });

  test('refuses a non-local API URL before running suites', () async {
    final r = await e.run(['android', poc], env: {'STUB_API_URL': 'https://prod.example.supabase.co'});
    expect(r.exitCode, 3);
    expect(e.callLines('flutter drive'), isEmpty);
    expect(e.calls, contains('supabase --workdir ${e.workdir} stop'));
    expect(r.stdout, contains('E2E artifacts:'));
  });

  test('failing suite exits 1 and still tears down', () async {
    final r = await e.run(['android', poc], env: {'STUB_FLUTTER_EXIT': '1'});
    expect(r.exitCode, 1);
    expect(File('${e.runDir.path}/summary.txt').readAsStringSync(), contains('FAIL android e2e_poc_test'));
    expect(e.calls, contains('adb -s emulator-5584 emu kill'));
    expect(e.calls, contains('supabase --workdir ${e.workdir} stop'));
    expect(r.stdout, contains('E2E artifacts:'));
  });

  test('web: chromedriver + headless Chrome drive', () async {
    final r = await e.run(['web', poc]);
    expect(r.exitCode, 0, reason: '${r.stdout}\n${r.stderr}');
    expect(e.calls, contains('chromedriver --port=${e.driverPort}'));
    final drive = e.callLines('flutter drive').single;
    for (final part in [
      '--target=$poc -d web-server',
      '--browser-name=chrome',
      '--chrome-binary=${e.chrome}',
      '--headless',
      '--browser-dimension=412x915',
      '--driver-port=${e.driverPort}',
      '--dart-define-from-file=${e.envFile}',
      '--dart-define=E2E=true',
    ]) {
      expect(drive, contains(part));
    }
    expect(File('${e.runDir.path}/web/e2e_poc_test/flutter_drive.log').existsSync(), isTrue);
    expect(e.callLines('adb'), isEmpty);
  });

  test('all: backend once, web then android', () async {
    final r = await e.run(['all', poc]);
    expect(r.exitCode, 0, reason: '${r.stdout}\n${r.stderr}');
    expect(e.callLines('supabase --workdir ${e.workdir} db reset'), hasLength(1));
    final calls = e.calls;
    expect(calls.indexOf('-d web-server'), lessThan(calls.indexOf('-d emulator-5584')));
    expect(Directory('${e.runDir.path}/web').existsSync(), isTrue);
    expect(Directory('${e.runDir.path}/android').existsSync(), isTrue);
  });
});
```

- [ ] **Step 2: Run the tests to verify they fail**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/tool/e2e_runner_script_test.dart`
Expected: the `runs` tests FAIL (`not implemented`, exit 3). The earlier groups PASS.

- [ ] **Step 3: Implement execution in `run.sh`**

Replace the `not implemented` stub. The order after preflight:

1. **State + trap.** Set `workdir="${SUPABASE_WORKDIR:-$repo_root}"`, `env_file="${E2E_ENV_FILE:-$repo_root/app/e2e.env.json}"`, and `export SUPABASE_WORKDIR="$workdir" E2E_ENV_FILE="$env_file"`. Flags `started_supabase=0`, `booted_emulator=0`, `reversed=0`, `chromedriver_pid=""`, `serial=""`. Then `mkdir -p "$run_dir"`, `trap teardown EXIT` and `trap 'exit 130' INT TERM`.
2. **Backend (once, also for `all`).** If `e2e_stack_running`, print `e2e: WARNING: Supabase project '<id>' is already running; db reset will wipe its data and it is left running afterwards`. Otherwise set `started_supabase=1`. Then, from `$repo_root`, run `scripts/e2e/supabase-up.sh`, then `scripts/e2e/check-schema-parity.sh`, then `dart scripts/seed-e2e.dart`, all appended to `$run_dir/backend.log` via `2>&1 | tee -a`. Any failure → `e2e_die "backend setup failed — see $run_dir/backend.log"`.
3. **Env-file guard.** `grep -Eq '"SUPABASE_URL": "http://(127\.0\.0\.1|localhost):[0-9]+"' "$env_file"`, else `e2e_die "$env_file does not point at a local stack"`. The runner never reads `$SUPABASE_URL`/`$SUPABASE_KEY` and passes no `SUPABASE_*` define. Only `--dart-define-from-file="$env_file"` and `--dart-define=E2E=true`.
4. **`run_suite <platform> <suite> <device args...>`.** `name=$(basename "$suite" .dart)` and `dir="$run_dir/$platform/$name"`, then `mkdir -p "$dir"`. Run, from `$app_dir`, with `E2E_SCREENSHOT_DIR="$dir/screenshots" FLUTTER_TEST_OUTPUTS_DIR="$dir"`:
   `flutter drive --driver=test_driver/integration_test.dart --target="$suite" <device args> --dart-define-from-file="$env_file" --dart-define=E2E=true --screenshot="$dir/failure_screenshots" --timeout="${E2E_SUITE_TIMEOUT:-900}"`
   piped `2>&1 | tee "$dir/flutter_drive.log"`. Append `PASS|FAIL <platform> <name>` to `$run_dir/summary.txt`. On failure set `failed=1` and keep going with the next suite (and the next platform for `all`).
5. **Web.** Start `"$E2E_CHROMEDRIVER" --port="$port" >"$run_dir/web/chromedriver.log" 2>&1 &` and record the pid. Poll `curl -sf "http://127.0.0.1:$port/status"` up to 30 times, 1 s apart, else `e2e_die "chromedriver did not start — see …/chromedriver.log"`. For each suite, call `run_suite web "$suite" -d web-server --browser-name=chrome --chrome-binary="$E2E_CHROME" --headless --browser-dimension="${E2E_BROWSER_DIMENSION:-412x915}" --driver-port="$port"`. Kill chromedriver after the web suites (`kill "$chromedriver_pid" 2>/dev/null || true; chromedriver_pid=""`).
6. **Android.** `serial=$(e2e_running_emulator)`. If it is empty, boot: `serial="emulator-${E2E_EMULATOR_PORT:-5584}"`, then `"$E2E_EMULATOR_BIN" -avd "${E2E_AVD:-pixel}" -port "${E2E_EMULATOR_PORT:-5584}" -no-window -no-audio -no-snapshot-save -no-boot-anim -read-only -gpu swiftshader_indirect >"$run_dir/android/emulator.log" 2>&1 &` and `booted_emulator=1`. Then `timeout "${E2E_BOOT_TIMEOUT:-300}" adb -s "$serial" wait-for-device`, and poll `adb -s "$serial" shell getprop sys.boot_completed` (strip `\r`) until `1`, 2 s apart, until the same deadline (`e2e_die "emulator $serial did not finish booting within …s — see …/emulator.log"`). Run `adb -s "$serial" reverse "tcp:$E2E_API_PORT" "tcp:$E2E_API_PORT"`, then `reversed=1`. For each suite, `run_suite android "$suite" -d "$serial"`. Then `adb -s "$serial" logcat -d >"$run_dir/android/logcat.txt" 2>&1 || true`.
7. **`teardown`** (EXIT trap; keep the original exit status with `status=$?` … `exit "$status"`):
   - always: kill `chromedriver_pid` if set.
   - if `keep=0`: `reversed=1` → `adb -s "$serial" reverse --remove "tcp:$E2E_API_PORT" || true`; `booted_emulator=1` → `adb -s "$serial" emu kill || true`; `started_supabase=1` → `supabase --workdir "$workdir" stop || true`.
   - if `keep=1`: print what was left running (`supabase --workdir … stop` / `adb -s … emu kill` hints).
   - always: if `summary.txt` exists, print it; then print `E2E artifacts: $run_dir`.
8. Exit `1` if `failed=1`, else `0`.

**Background processes must redirect stdout/stderr to their log files.** If they inherit the script's pipes, callers that capture output (the Dart tests, CI) hang until the process exits.

Modify `app/test_driver/integration_test.dart`. Read the directory from `Platform.environment['E2E_SCREENSHOT_DIR'] ?? 'build/e2e_screenshots'`, write `'$dir/$name.png'`, and pass `writeResponseOnFailure: true` to `integrationDriver`. Update the header comment: the runner sets `E2E_SCREENSHOT_DIR` and `FLUTTER_TEST_OUTPUTS_DIR` (where `integration_response_data.json` goes, read by `flutter_driver`'s `testOutputsDirectory`).

- [ ] **Step 4: Run the tests to verify they pass**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/tool/e2e_runner_script_test.dart`
Expected: PASS (all groups). The file should finish in well under a minute; the stubs return immediately.

- [ ] **Step 5: Analyze the driver and the new test**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter analyze test_driver test/tool/e2e_runner_script_test.dart`
Expected: `No issues found!`

- [ ] **Step 6: Syntax check**

Run: `bash -n <repo>/scripts/e2e/run.sh` → exit 0. Run shellcheck as in Task 1 Step 5, if available.

- [ ] **Step 7: Commit**

- `git -C <repo> add scripts/e2e/run.sh app/test_driver/integration_test.dart app/test/tool/e2e_runner_script_test.dart`
- `git -C <repo> commit -m "feat(e2e): run web/android suites with artifacts and scoped teardown (#431)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

---

### Task 4: `just` recipes, container marker, docs

**Files:**
- Modify: `Justfile`, `docker/docker-compose.yml`, `CLAUDE.md`, `docs/testing/local-supabase-e2e.md`
- Create: `docs/testing/e2e-runner.md`

**Interfaces:**
- Consumes: the runner contract (Global Constraints) and the artifacts layout (Task 3).

- [ ] **Step 1: Add the Justfile recipes**

Append after the `e2e-admin` recipe in the `# --- Local E2E backend …` section:

```just
# --- One-command E2E runner (issue #431, docs/testing/e2e-runner.md) ---
# Flags: --keep (leave Supabase + emulator running), then optional suites.
# Fails fast inside the docker/ dev container (run on the host, see #489).

# Backend up + reset + seed, then run integration_test suites on headless Chrome.
[positional-arguments]
e2e-web *args:
    scripts/e2e/run.sh web "$@"

# Backend up + reset + seed, boot/reuse the pixel AVD, run integration_test suites.
[positional-arguments]
e2e-android *args:
    scripts/e2e/run.sh android "$@"

# e2e-web, then e2e-android (one backend reset).
[positional-arguments]
e2e *args:
    scripts/e2e/run.sh all "$@"

# Golden-image tests (flutter test --tags golden from app/), with artifacts.
goldens:
    scripts/e2e/run.sh goldens
```

`$`-positional args keep user input out of the recipe text, the same convention as `adb-reverse`.

- [ ] **Step 2: Verify the recipes**

Run: `just --justfile <repo>/Justfile --list`
Expected: lists `e2e`, `e2e-android`, `e2e-web` and `goldens`, each with its doc comment. If a doc comment is missing because of the attribute placement, move the comment line directly above `[positional-arguments]`, or put the attribute first. Pick whichever makes `--list` show it.

Run: `env -C <repo> just e2e-web --help`
Expected: exit 0, prints `Usage: scripts/e2e/run.sh <web|android|all|goldens> [--keep] [suite ...]`.

Run: `env -C <repo> ALLERGY_DEV_CONTAINER=1 just e2e-web`
Expected: non-zero, stderr `e2e: Docker / Supabase not reachable in container — run E2E on the host (see #489)`.

Run: `env -C <repo> ALLERGY_DEV_CONTAINER=1 just e2e-android`
Expected: non-zero, stderr contains `emulator not available in container`.

- [ ] **Step 3: Mark the dev container**

In `docker/docker-compose.yml`, after the `- ENABLE_CRON=${ENABLE_CRON:-0}` entry, add:

```yaml
      # marks the dev container: scripts/e2e/run.sh web|android fail fast here
      # (no Docker socket / emulator; in-container web E2E is #489). The
      # runner also checks /.dockerenv, so older containers are covered too.
      - ALLERGY_DEV_CONTAINER=1
```

- [ ] **Step 4: Write `docs/testing/e2e-runner.md`**

Sections, in this order, with these facts:
1. `# One-command E2E runner (issue #431)`: part of epic #425. It wraps #427 (backend), #428 (seed) and the #426 `flutter drive` commands.
2. `## Commands`: a table mapping `just e2e-web` / `just e2e-android` / `just e2e` / `just goldens` to `scripts/e2e/run.sh web|android|all|goldens`. Run from the repo root; the script `cd`s into `app/` for `flutter`. The usage line. `--keep`. Suite arguments (`integration_test/x_test.dart` or `x_test.dart`; default: all `app/integration_test/*_test.dart`). Exit codes 0/1/2/3.
3. `## What each target does`: `web` (preflight → `supabase-up.sh` → `check-schema-parity.sh` → `dart scripts/seed-e2e.dart` → chromedriver on 4444 → one `flutter drive -d web-server --headless …` per suite → teardown); `android` (same backend → reuse a running emulator or boot `pixel` with `-no-window -no-audio -no-snapshot-save -no-boot-anim -read-only` on port 5584 → wait for `sys.boot_completed` → `adb reverse tcp:54321` → one `flutter drive -d <serial>` per suite → `logcat` → teardown); `all`; `goldens`. Every drive gets `--dart-define-from-file=<E2E_ENV_FILE>` + `--dart-define=E2E=true`, never `SUPABASE_*` from the environment.
4. `## Shared stack warning`: the backend step runs `supabase db reset`, which wipes the stack at `SUPABASE_WORKDIR` (default: the repo's stack on 54321). A stack that is already running is reset, then left running. To keep a shared stack, use the isolated-stack recipe in `local-supabase-e2e.md` (`SUPABASE_WORKDIR=<scratch> E2E_ENV_FILE=<scratch>/e2e.env.json scripts/e2e/run.sh web`).
5. `## Teardown and --keep`: what is stopped by default (only what the run started: the Supabase stack, the AVD it booted, its `adb reverse`; chromedriver always); `--keep`.
6. `## Artifacts`: the tree from Task 3, `summary.txt`, `integration_response_data.json` as the machine-readable result, and the `E2E artifacts: <path>` line. `build/` is git-ignored.
7. `## Failure modes`: a table of each preflight message → fix (Docker not running, port busy, Chrome/chromedriver missing or mismatched, chromedriver port busy, KVM, AVD, emulator binary, backend failure → `backend.log`).
8. `## Inside the docker/ dev container`: detection (`ALLERGY_DEV_CONTAINER=1` from `docker/docker-compose.yml`, or Docker's `/.dockerenv`). `web`/`all` → `Docker / Supabase not reachable in container — run E2E on the host (see #489)`; `android` → `emulator not available in container — run e2e-android on the host (see #489)`; `goldens` works. In-container web E2E is #489.
9. `## Environment variables`: the env-knob table from Global Constraints.
10. `## Tests`: `app/test/tool/e2e_runner_script_test.dart` runs the real script with stub executables (part of `flutter test`, and of CI's blocking Test step).

Use `<repo>`-relative paths only. Write no absolute home paths; use `$HOME/...` or `~/.cache/...` where a user-local path is needed.

- [ ] **Step 5: Link it from `docs/testing/local-supabase-e2e.md`**

Under `## One command`, after the first code block, add one line:
`To bring the backend up **and** run the E2E suites (web, Android, or both) in one go, use the runner: [e2e-runner.md](e2e-runner.md) (\`just e2e-web\`, \`just e2e-android\`, \`just e2e\`).`

- [ ] **Step 6: Update CLAUDE.md**

In **Commands**, after the "Local E2E backend (issue #427)" paragraph, add:

```markdown
One-command E2E runner (issue #431): `scripts/e2e/run.sh <web|android|all|goldens> [--keep] [suite ...]`, or `just e2e-web` / `just e2e-android` / `just e2e` / `just goldens`. Run it from the **repo root**, not `app/` (it `cd`s into `app/` itself for `flutter drive` / `flutter test`). It brings up, resets and seeds the local stack (a shared stack's data is wiped, so use `SUPABASE_WORKDIR` for a scratch copy), runs the `integration_test` suites with `--dart-define-from-file` + `E2E=true`, writes artifacts to the git-ignored `build/e2e/<timestamp>/<platform>/`, and stops only what it started (`--keep` leaves Supabase and the emulator up). Inside the `docker/` container, `web`/`android` fail fast (run them on the host, #489); `goldens` works there. See `docs/testing/e2e-runner.md`.
```

In **Docker → Key facts**, after the `No Android emulator; …` bullet, add:
`- \`ALLERGY_DEV_CONTAINER=1\` (set in \`docker-compose.yml\`) marks the container; the E2E runner refuses \`web\`/\`android\` there (host only until #489).`

- [ ] **Step 7: Path hygiene check**

Run: `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs scripts Justfile CLAUDE.md`
Expected: no output.

- [ ] **Step 8: Commit**

- `git -C <repo> add Justfile docker/docker-compose.yml CLAUDE.md docs/testing/e2e-runner.md docs/testing/local-supabase-e2e.md`
- `git -C <repo> commit -m "docs(e2e): just recipes, container marker and runner docs (#431)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

---

### Task 5: Full verification (+ optional live web run on an isolated stack)

**Files:** none changed, unless a check fails (then fix it in the owning task's files and commit with a `fix(e2e): …` message).

- [ ] **Step 1:** `env -C <repo>/app $HOME/development/flutter/bin/flutter pub get` → `Got dependencies!` (or "no changes").
- [ ] **Step 2:** `env -C <repo>/app $HOME/development/flutter/bin/flutter analyze lib test` → `No issues found!`
- [ ] **Step 3:** `env -C <repo>/app $HOME/development/flutter/bin/flutter analyze --no-fatal-infos` (what CI runs, including `test_driver/`) → exit 0, with no warnings or errors.
- [ ] **Step 4:** `env -C <repo>/app $HOME/development/flutter/bin/flutter test` → `All tests passed!`. Record the count for the PR body.
- [ ] **Step 5:** `env -C <repo>/app $HOME/development/flutter/bin/flutter test --exclude-tags golden` (CI's step) → `All tests passed!`
- [ ] **Step 6:** `bash -n <repo>/scripts/e2e/run.sh` and `bash -n <repo>/scripts/e2e/run-lib.sh` (two calls) → exit 0.
- [ ] **Step 7:** `env -C <repo> bash scripts/e2e/run.sh goldens` → exit 0, ends with `E2E artifacts: <repo>/build/e2e/<ts>`. Then `git -C <repo> status --short` → no `build/` entry. This proves the ignore rule.
- [ ] **Step 8 (optional live web run, isolated stack only).** Only if `docker info` succeeds, `supabase --version` works and `ls $HOME/.cache/chrome-for-testing` lists a version (one command each). Otherwise skip and record why for the PR body. **Never** run it without `SUPABASE_WORKDIR` (the shared stack on 54321 would be reset). Let `<scratch>` be the session scratchpad (outside the repo). One call each:
  - `mkdir -p <scratch>/e2e-stack`
  - `cp -r <repo>/supabase <scratch>/e2e-stack/supabase`
  - `sed -i -E -e 's/^project_id = "allergy-detector"/project_id = "allergy-detector-scratch"/' -e 's/^(port|shadow_port) = 54([0-9]{3})$/\1 = 55\2/' <scratch>/e2e-stack/supabase/config.toml`
  - `env -C <repo> SUPABASE_WORKDIR=<scratch>/e2e-stack E2E_ENV_FILE=<scratch>/e2e-stack/e2e.env.json PATH=$HOME/development/flutter/bin:$PATH bash scripts/e2e/run.sh web integration_test/e2e_poc_test.dart` (timeout 600000 ms)
  - Expected: exit 0, `PASS web e2e_poc_test`, `E2E artifacts: …`, and `web/e2e_poc_test/screenshots/onboarding_web.png` plus `integration_response_data.json` in the run dir. The runner stops the scratch stack because it started it.
  - Cleanup: `supabase --workdir <scratch>/e2e-stack stop --no-backup`.
  - If the run fails inside the suite (not in the runner), record it verbatim for the PR body. Fix only runner bugs.
- **Not run locally, by design:** a live `android` run, which would boot or reuse an AVD on the shared host, and any run inside the docker/ container (checked only via the `ALLERGY_DEV_CONTAINER` / `E2E_DOCKERENV` simulation). State both in the PR body.

---

### Task 6: Index (A6), drift check (A7), PR (A8), issue handoff (A9)

- [ ] **Step 1 (A6):** No `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` change. #431 is infra and touches no screen row. Say this in the PR body.
- [ ] **Step 2 (A7):** `git -C <repo> fetch origin`, then `git -C <repo> log origin/master..HEAD --oneline`. Expected: only this branch's commits (Tasks 1–5). If any foreign commit shows up, **STOP**. Do not push, and report `STOPPED foreign commits on branch`.
- [ ] **Step 3:** `git -C <repo> status --short` → clean (only ignored `build/` artifacts exist).
- [ ] **Step 4 (conflict re-check):** `gh pr list --repo Maortz/allergy-detector --state open --json number --jq '.[].number'`. Then, for each number, run `gh pr diff <n> --repo Maortz/allergy-detector --name-only` (one call each). Note in the PR body any open PR that touches `Justfile`, `.gitignore`, `CLAUDE.md`, `docker/docker-compose.yml`, `docs/testing/*` or `scripts/e2e/*`.
- [ ] **Step 5 (A8 push):** `git -C <repo> push -u origin agent/issue-431-e2e-runner` (never `--force`).
- [ ] **Step 6 (A8 PR):** Write the body to `<scratch>/pr-431.md`, then run `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-431-e2e-runner --title "[infra] One-command E2E runner for web + Android emulator (#431)" --body-file <scratch>/pr-431.md`. The body:
  - `Closes #431`
  - Summary: the runner (`scripts/e2e/run.sh` + `run-lib.sh`), `just e2e-web|e2e-android|e2e|goldens`, preflight failure modes, `--keep`/scoped teardown, artifacts layout, `E2E=true` + `--dart-define-from-file`, the driver's `E2E_SCREENSHOT_DIR` and `writeResponseOnFailure`, `/build/` ignore, `ALLERGY_DEV_CONTAINER=1` + `/.dockerenv` container fail-fast (option 3; in-container web → #489), docs + CLAUDE.md.
  - Verification: the analyze results (Task 5 Steps 2–3), the `flutter test` count, the new script-test count, `bash -n`, shellcheck (ran / unavailable), the `just` checks, the in-container simulation output, and the goldens run.
  - **Not verified locally** (precise): live Android emulator run (no AVD boot on the shared host); runs inside the real docker/ container (simulated with `ALLERGY_DEV_CONTAINER=1` / `E2E_DOCKERENV`); the live web run (result from Task 5 Step 8, or the exact reason it was skipped); `docker-compose.yml` change not exercised with `docker compose`; the real Chrome/chromedriver and KVM/AVD detection paths beyond the stubbed tests.
  - A6 no-op note; conflict notes from Step 4.
  - Last line: `🤖 Generated with [Claude Code](https://claude.com/claude-code)`
  - Use `<repo>` for any path. No absolute home paths, no email.
- [ ] **Step 7 (A9):** `gh issue comment 431 --repo Maortz/allergy-detector --body "Implementation PR: <PR URL>. Runner: scripts/e2e/run.sh (just e2e-web / e2e-android / e2e / goldens); in-container web/android fail fast per option 3 (follow-up #489)."`
- [ ] **Step 8 (A9 release claim):** `gh issue edit 431 --repo Maortz/allergy-detector --remove-label agent-in-progress`
