# One-command E2E runner (issue #431)

Part of epic #425. One command per target brings up, resets and seeds the local Supabase stack, runs the `app/integration_test` suites with `flutter drive` (headless Chrome or an Android emulator), collects artifacts and tears down only what it started. It wraps the #427 backend ([local-supabase-e2e.md](local-supabase-e2e.md)), the #428 seed ([`scripts/README.md`](../../scripts/README.md)) and the #426 `flutter drive` commands ([e2e-framework-decision.md](e2e-framework-decision.md)).

## Commands

| `just` recipe | Script |
|---|---|
| `just e2e-web` | `scripts/e2e/run.sh web` |
| `just e2e-android` | `scripts/e2e/run.sh android` |
| `just e2e` | `scripts/e2e/run.sh all` |
| `just goldens` | `scripts/e2e/run.sh goldens` |
| `just e2e-report` | `dart scripts/e2e-report.dart report` |
| `just e2e-approve` | `dart scripts/e2e-report.dart approve` |

Run from the repo root. The script `cd`s into `app/` itself for `flutter drive` / `flutter test`.

```
Usage: scripts/e2e/run.sh <web|android|all|goldens> [--keep] [--external-backend] [suite ...]
```

- `--keep`: leave the Supabase stack and the emulator running afterwards (see [Teardown and --keep](#teardown-and---keep)).
- `--external-backend`: use a stack that is already up and seeded (host: `just e2e-up`, then `just e2e-seed`) through `E2E_ENV_FILE`; no up, reset or seed. Implied for `web` inside the docker/ dev container (see [Inside the docker/ dev container](#inside-the-docker-dev-container)). `goldens` rejects it (exit 2).
- Suites: `integration_test/x_test.dart` or bare `x_test.dart`, relative to `app/`. Default: every `app/integration_test/*_test.dart`, sorted. An unknown suite exits 2 before anything runs. `goldens` takes no suites.
- `-h` / `--help` prints the usage (also inside the container).
- Recipe arguments are passed through: `just e2e-web --keep e2e_poc_test.dart`.

Exit codes:

| Code | Meaning |
|---|---|
| 0 | All suites (or goldens) passed |
| 1 | At least one suite (or goldens) failed |
| 2 | Usage error (unknown target/option, missing suite) |
| 3 | Environment, preflight or backend failure, including the dev-container fail-fast |

Errors go to stderr as `e2e: <message>`.

## What each target does

**`web`**

1. Preflight: `flutter`, `dart`, Docker (installed and running), the Supabase CLI, the stack's API port, `curl`, Chrome + chromedriver (found, same major version), the chromedriver port.
2. `scripts/e2e/supabase-up.sh` (start, `db reset --local`, write the env file).
3. `scripts/e2e/check-schema-parity.sh`.
4. `dart scripts/seed-e2e.dart`.
5. Start chromedriver on port 4444 and wait for `/status`.
6. One `flutter drive -d web-server --browser-name=chrome --chrome-binary=<chrome> --headless --browser-dimension=412x915 --driver-port=4444 …` per suite.
7. `dart scripts/e2e-report.dart report --run <run>` writes `report.html` (advisory: a failure prints a `WARNING` and never changes the exit code; see [e2e-screenshots.md](e2e-screenshots.md)).
8. Teardown.

**`android`**

1. Preflight: the same backend checks, then `adb`. If an emulator is already running (`adb devices`), it is reused and the remaining checks are skipped. Otherwise: the emulator binary, KVM and the AVD.
2. The same backend steps as `web`.
3. Reuse the running emulator, or boot `pixel` on console port 5584 with `-no-window -no-audio -no-snapshot-save -no-boot-anim -read-only -gpu swiftshader_indirect`.
4. Wait for `sys.boot_completed`.
5. `adb reverse tcp:54321 tcp:54321` (the stack's API port), so the env file's `127.0.0.1` URL works on the device.
6. One `flutter drive -d <serial>` per suite.
7. `adb logcat -d` into the artifacts, then the UX report (as `web` step 7), then teardown.

**`all`**: preflight for both targets first, the backend once, then the `web` suites, then the `android` suites. A failing web suite does not stop the Android run. One UX report covers both platforms.

**`--external-backend`** (`web` / `android` / `all` on the host; implied for `web` in the dev container):

1. Preflight: `flutter`, `curl`, and the env file (`E2E_ENV_FILE`): it must exist and point at `http://127.0.0.1:<port>` or `http://localhost:<port>`; the port is read from it. Inside the container also `socat` and that `host.docker.internal` resolves. Then the usual web / android preflight.
2. Inside the container only, when nothing listens on `127.0.0.1:<port>`: start a `socat` forward `127.0.0.1:<port>` → `host.docker.internal:<port>`. An existing listener (e.g. a manual forward) is reused.
3. `GET http://127.0.0.1:<port>/auth/v1/health` must answer 2xx, before chromedriver or any suite starts.
4. The harness key: from `E2E_SERVICE_ROLE_KEY` when set, otherwise a note (see [The service-role key](#the-service-role-key-harness-only)). Then the suites, as for `web` / `android`.

No `supabase-up.sh`, parity check or seed runs. No `supabase` CLI call is made at all (#528). Nothing is reset, so data written by earlier runs stays; re-run `just e2e-up` + `just e2e-seed` on the host for a clean state.

**`goldens`**: `flutter test --tags golden` from `app/`, with a JSON report and the log in the artifacts. It needs no backend and also runs inside the dev container. See [goldens.md](goldens.md).

Every `flutter drive` gets `--dart-define-from-file=<E2E_ENV_FILE>` and `--dart-define=E2E=true`. The runner never reads or forwards `SUPABASE_URL` / `SUPABASE_KEY` from the environment (docker-compose sets them), and it aborts before any suite if the env file does not point at `http://127.0.0.1:<port>` or `http://localhost:<port>`. Harness code also gets the service-role key through a second `--dart-define-from-file`; see the next section.

## The service-role key (harness only)

Suites that assert DB state or promote the app's session need the local stack's service-role key as the `E2E_SERVICE_ROLE_KEY` define. Today that is `suite_c_test` and Suite D's product-report cases (`suite_d_test`, FDB-01..04, #607), through `E2eDb`. The runner passes the key as a second `--dart-define-from-file`. `scripts/e2e/write-harness-defines.sh` writes that file (mode 600) to a private `mktemp -d` directory outside the artifacts, and the runner removes it on exit (#434). The app's env file never holds the key.

- Default mode: the key comes from `supabase --workdir <workdir> status -o env`. An `E2E_SERVICE_ROLE_KEY` in the environment is ignored.
- `--external-backend` (and `web` in the dev container): the runner never calls the `supabase` CLI (#528). It takes the key from the `E2E_SERVICE_ROLE_KEY` environment variable, which must be a single line of only `A-Z a-z 0-9 . _ -`, and then writes the file with the same script. A bad key stops the run with `E2E_SERVICE_ROLE_KEY was rejected …` (exit 3). Without the variable, the runner prints `e2e: E2E_SERVICE_ROLE_KEY is not set …` and runs every suite without the harness file. Suites that need the key then fail fast with `E2E: E2E_SERVICE_ROLE_KEY missing …`. The other suites are unaffected.
- In both modes the runner unsets `E2E_SERVICE_ROLE_KEY` before `flutter drive`.

On the host, the key is the local stack's default, printed by `supabase status`:

```bash
export E2E_SERVICE_ROLE_KEY="$(supabase --workdir . status -o env | sed -n 's/^SERVICE_ROLE_KEY="\(.*\)"$/\1/p')"
scripts/e2e/run.sh web --external-backend
```

In the dev container, print it on the host with `supabase status -o env | grep '^SERVICE_ROLE_KEY='`. Then run `export E2E_SERVICE_ROLE_KEY=<value>` in the container before `just e2e-web`. Never put it in `docker/.env` or any committed file.

## Shared stack warning

The backend step runs `supabase db reset`, which **wipes** the stack at `SUPABASE_WORKDIR` (default: the repo's stack on 54321). A stack that is already running is reset (the runner prints a `WARNING`) and is left running afterwards.

To keep a shared stack's data, use the isolated-stack recipe from [local-supabase-e2e.md](local-supabase-e2e.md#isolated-stack-leave-a-shared-stack-alone) and point the runner at it:

```bash
SUPABASE_WORKDIR=<scratch> E2E_ENV_FILE=<scratch>/e2e.env.json scripts/e2e/run.sh web
```

## Teardown and --keep

By default, the EXIT trap stops only what this run started, even after a failing suite, a backend failure or Ctrl-C:

- chromedriver: always stopped.
- the socat forward, if the runner started it: always stopped (also with `--keep`).
- the `adb reverse` the runner added: removed (also on a reused emulator).
- the AVD, if the runner booted it: `adb emu kill`. A reused emulator is never killed.
- the Supabase stack, if the runner started it: `supabase --workdir <workdir> stop`. A stack that was already running is left running.

With `--keep`, the stack, the emulator and the `adb reverse` stay up, and the runner prints the commands to stop them. chromedriver is still stopped.

## Artifacts

Every run (except usage errors and fail-fast) writes to the git-ignored `build/e2e/<UTC yyyymmddThhmmssZ>/` at the repo root (`/build/` in `.gitignore`):

```
build/e2e/<UTC yyyymmddThhmmssZ>/
  backend.log                                supabase-up + parity + seed output (external backend: harness key check only)
  summary.txt                                one "PASS|FAIL <platform> <suite>" line per suite
  forward.log                                socat output (container, external backend)
  report.html                                UX review report (#439, e2e-screenshots.md)
  report.log                                 output of the report step
  web/chromedriver.log
  web/<suite>/flutter_drive.log
  web/screens/<checkpoint id>.png            checkpoint screenshots of every web suite (E2E_SCREENSHOT_DIR)
  web/<suite>/failure_screenshots/           flutter drive --screenshot (on failure / timeout)
  web/<suite>/integration_response_data.json (FLUTTER_TEST_OUTPUTS_DIR)
  android/emulator.log                       only when the runner booted the AVD
  android/logcat.txt
  android/<suite>/...                        same as web
  goldens/flutter_test.log
  goldens/results.json                       flutter test --file-reporter json
  goldens/failures/                          copied from app/test/goldens/failures when present
```

`integration_response_data.json` is the machine-readable result of a suite. The driver (`app/test_driver/integration_test.dart`) writes it on failure too. The run ends by printing `summary.txt` and the line `E2E artifacts: <path>`.

## Failure modes

| Message (stderr, `e2e: …`) | Fix |
|---|---|
| `Docker not found on PATH — install Docker` | Install Docker. |
| `Docker is not running (docker info failed) …` | Start the daemon. If you were just added to the `docker` group, open a new login shell. |
| `Supabase CLI not found on PATH` | Install the Supabase CLI. |
| `port 54321 is busy but Supabase project '<id>' is not running …` | Another process (often another Supabase project) holds the API port. Run `supabase stop` in its directory, or use an isolated stack (`SUPABASE_WORKDIR`). |
| `Chrome not found …` / `CHROME_EXECUTABLE=… is not an executable file` | Install Chrome for Testing (see [e2e-framework-decision.md](e2e-framework-decision.md)) or set `CHROME_EXECUTABLE`. |
| `chromedriver not found …` / `CHROMEDRIVER=… is not an executable file` | Install chromedriver next to Chrome for Testing, or set `CHROMEDRIVER`. |
| `Chrome <v> and chromedriver <v> have different major versions …` | Install matching versions. |
| `chromedriver port 4444 is busy …` | Stop the process holding it, or set `E2E_CHROMEDRIVER_PORT`. |
| `KVM unavailable: /dev/kvm does not exist …` | Enable VT-x/AMD-V in the BIOS and load the `kvm` module. |
| `KVM unavailable: no read/write access to /dev/kvm …` | Add yourself to the `kvm` group and log in again. |
| `AVD 'pixel' not found …` | Create it in Android Studio, or set `E2E_AVD`. |
| `Android emulator binary not found …` | Install the Android SDK emulator, or set `ANDROID_HOME` / `ANDROID_SDK_ROOT`. |
| `adb not found on PATH …` | Install the Android SDK platform-tools. |
| `emulator <serial> did not finish booting within <n>s …` | See `android/emulator.log`; raise `E2E_BOOT_TIMEOUT`. |
| `backend setup failed — see <run>/backend.log` | Read `backend.log` (start, reset, parity or seed failed). |
| `<env file> does not point at a local stack` | The env file is not a local URL; re-run `scripts/e2e/supabase-up.sh`. |
| `<env file> not found — bring the backend up on the host first: just e2e-up, then just e2e-seed` | `--external-backend` / container: on the host run `just e2e-up`, then `just e2e-seed`. |
| `external Supabase backend not reachable at http://127.0.0.1:<port> …` | The stack is down (or not forwarded). On the host run `just e2e-up`, then `just e2e-seed`. In the container see `forward.log`. |
| `E2E_SERVICE_ROLE_KEY was rejected — see <run>/backend.log` | `--external-backend`: the variable holds more than the key (quotes, spaces, more than one line). Re-export the bare `SERVICE_ROLE_KEY` value. |
| `socat not found — rebuild the dev image …` | The image predates #489: `docker compose build` from `docker/`. |
| `host.docker.internal does not resolve — recreate the container …` | The container predates `extra_hosts`: `docker compose up -d --force-recreate` from `docker/`. |
| `emulator not available in container — run e2e-android / e2e on the host …` | `android` / `all` need an emulator: run them on the host. `e2e-web` works in the container. |

## Inside the docker/ dev container

The runner detects the container through `ALLERGY_DEV_CONTAINER=1` (set by `docker/docker-compose.yml`) or Docker's `/.dockerenv` marker. There is no Docker socket and no emulator there, so the Supabase backend runs on the host (#489):

- `web` implies `--external-backend`. Two steps:
  1. On the host, from the repo root: `just e2e-up`, then `just e2e-seed`. This writes the bind-mounted `app/e2e.env.json`.
  2. In the container: `just e2e-web` (or `scripts/e2e/run.sh web`). It skips backend up/reset/seed, forwards `127.0.0.1:<port>` to the host's stack (`host.docker.internal`, via `socat`), checks `/auth/v1/health`, and fails with a clear message when the host stack is not up. To run `suite_c_test` and Suite D's report cases there too, export `E2E_SERVICE_ROLE_KEY` first (see [The service-role key](#the-service-role-key-harness-only)).
- `android` / `all` → `emulator not available in container — run e2e-android / e2e on the host; e2e-web works here against the host's backend (docs/testing/e2e-runner.md)`, exit 3.
- `goldens` works.

The image ships Chrome for Testing 158.0.8127.107 + the matching chromedriver under `/opt/chrome-for-testing` (Dockerfile `ARG CFT_VERSION`), plus `socat` and `just` 1.59.0 (Dockerfile `ARG JUST_VERSION`). The compose file adds `extra_hosts: host.docker.internal:host-gateway` and `shm_size: 1gb` (headless Chrome crashes with the default 64 MB `/dev/shm`). This needs an image rebuilt after #489 (`docker compose build`) and a recreated container (`docker compose up -d --force-recreate`).

For an isolated host stack, `E2E_ENV_FILE` must point inside the repo (the bind mount), e.g. `E2E_ENV_FILE=app/e2e.scratch.env.json`; the forward follows the file's port.

## CI

`.github/workflows/e2e.yml` (#440) runs the `goldens`, `web` and `android` targets on GitHub Actions, non-blocking: nightly, on demand, and on PRs with the `run-e2e` label. See [e2e-ci.md](e2e-ci.md).

## Environment variables

| Variable | Default | Meaning |
|---|---|---|
| `SUPABASE_WORKDIR` | `<repo>` | Directory containing `supabase/` (exported to the #427/#428 scripts) |
| `E2E_ENV_FILE` | `<repo>/app/e2e.env.json` | dart-define file written by `supabase-up.sh` (exported) |
| `E2E_ARTIFACTS_ROOT` | `<repo>/build/e2e` | Artifacts root |
| `CHROME_EXECUTABLE` | auto | Chrome binary. Auto: the newest `~/.cache/chrome-for-testing/*/chrome-linux64/chrome`, else the newest under `E2E_CFT_SYSTEM_ROOT`, else `google-chrome`, `google-chrome-stable`, `chromium`, `chromium-browser` on `PATH` |
| `CHROMEDRIVER` | auto | chromedriver binary. Auto: `chromedriver-linux64/chromedriver` next to Chrome for Testing, else `chromedriver` on `PATH`, else `$CHROMEWEBDRIVER/chromedriver` |
| `E2E_CHROMEDRIVER_PORT` | `4444` | chromedriver port and `--driver-port` |
| `E2E_BROWSER_DIMENSION` | `412x915` | `--browser-dimension` |
| `E2E_AVD` | `pixel` | AVD to boot |
| `E2E_EMULATOR_PORT` | `5584` | Console port of a booted AVD → serial `emulator-<port>` |
| `E2E_BOOT_TIMEOUT` | `300` | Seconds to wait for `sys.boot_completed` |
| `E2E_KVM_DEVICE` | `/dev/kvm` | KVM device checked before booting |
| `E2E_SUITE_TIMEOUT` | `900` | `flutter drive --timeout` |
| `ALLERGY_DEV_CONTAINER` | unset | `1` = in the docker/ dev container (set by `docker/docker-compose.yml`) |
| `E2E_DOCKERENV` | `/.dockerenv` | Docker's container marker file |
| `E2E_BACKEND_HOST` | `host.docker.internal` | The host the container's socat forward targets (`--external-backend` in the container) |
| `E2E_CFT_SYSTEM_ROOT` | `/opt/chrome-for-testing` | System Chrome for Testing root (`<version>/chrome-linux64/chrome`), used by the dev image |
| `E2E_SERVICE_ROLE_KEY` | unset | `--external-backend` only: the local stack's service-role key for harness code (`suite_c_test`, Suite D's report cases). Ignored in default mode; unset before `flutter drive` |

## Tests

`app/test/tool/e2e_runner_script_test.dart` runs the real script with stub executables (docker, supabase, flutter, dart, adb, emulator, chrome, chromedriver, curl, socat) first on `PATH`. It covers usage, the container fail-fast, every preflight failure, full fake web/android/all runs, the external-backend mode on the host and in the container (socat forward, health check, teardown), artifacts and teardown, with no Docker, emulator or Chrome. It is part of `flutter test`, and so of CI's blocking Test step. It also checks that checkpoint screenshots go to `<run>/<platform>/screens`, that one report runs after the suites (also after a failing suite), and that a failing report only warns. It also checks that external-backend mode takes the harness key from `E2E_SERVICE_ROLE_KEY` (or prints a note without it), never calls the `supabase` CLI, and keeps the key out of the env file, the artifacts and `flutter`'s environment (#528).
