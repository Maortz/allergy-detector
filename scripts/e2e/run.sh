#!/usr/bin/env bash
# One-command E2E runner (issue #431): brings up, resets and seeds the local
# Supabase stack, runs the app/integration_test suites with `flutter drive`
# on headless Chrome and/or an Android emulator, collects artifacts under the
# git-ignored build/e2e/<timestamp>/<platform>/, and tears down only what it
# started. Afterwards it writes the UX review report
# (build/e2e/<timestamp>/report.html, #439). `goldens` runs the golden-image
# tests (flutter test --tags golden).
#
# Usage: scripts/e2e/run.sh <web|android|all|goldens> [--keep] [suite ...]
#
# Exit codes: 0 all suites passed, 1 a suite (or goldens) failed, 2 usage
# error, 3 environment / preflight / backend failure (including the docker/
# dev-container fail-fast).
#
# See docs/testing/e2e-runner.md for targets, env knobs and artifacts.
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
app_dir="$repo_root/app"
# shellcheck source=scripts/e2e/run-lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/run-lib.sh"

usage() {
  cat <<'EOF'
Usage: scripts/e2e/run.sh <web|android|all|goldens> [--keep] [suite ...]

Targets:
  web       backend up + reset + seed, then integration_test suites on headless Chrome
  android   backend up + reset + seed, then suites on a running emulator or the pixel AVD
  all       web, then android (one backend reset)
  goldens   golden-image tests (flutter test --tags golden from app/)

Options:
  --keep     leave the Supabase stack and the emulator running afterwards
  -h, --help print this help

Suites: integration_test/<name>_test.dart or <name>_test.dart (relative to
app/). Default: every app/integration_test/*_test.dart.

Exit codes: 0 passed, 1 suite failed, 2 usage error, 3 environment/backend.
Docs: docs/testing/e2e-runner.md
EOF
}

usage_error() {
  echo "e2e: $*" >&2
  usage >&2
  exit 2
}

# --- Arguments -------------------------------------------------------------
for arg in "$@"; do
  case "$arg" in
    -h | --help)
      usage
      exit 0
      ;;
  esac
done

target=""
keep=0
suite_args=()
for arg in "$@"; do
  case "$arg" in
    --keep) keep=1 ;;
    -*) usage_error "unknown option '$arg'" ;;
    *)
      if [ -z "$target" ]; then
        case "$arg" in
          web | android | all | goldens) target="$arg" ;;
          *) usage_error "unknown target '$arg'" ;;
        esac
      else
        suite_args+=("$arg")
      fi
      ;;
  esac
done
[ -n "$target" ] || usage_error "missing target"

# --- Suites ------------------------------------------------------------------
suites=()
if [ "$target" = goldens ]; then
  [ "${#suite_args[@]}" -eq 0 ] || usage_error "goldens takes no suite arguments"
elif [ "${#suite_args[@]}" -gt 0 ]; then
  for arg in "${suite_args[@]}"; do
    suite="integration_test/$(basename "$arg")"
    [ -f "$app_dir/$suite" ] || usage_error "suite not found: $arg"
    suites+=("$suite")
  done
else
  while IFS= read -r path; do
    suites+=("integration_test/$(basename "$path")")
  done < <(find "$app_dir/integration_test" -maxdepth 1 -name '*_test.dart' -type f | sort)
  [ "${#suites[@]}" -gt 0 ] || e2e_die "no integration_test/*_test.dart suites found"
fi

# --- docker/ dev container ---------------------------------------------------
if e2e_in_dev_container; then
  case "$target" in
    web | all) e2e_die "Docker / Supabase not reachable in container — run E2E on the host (see #489)" ;;
    android) e2e_die "emulator not available in container — run e2e-android on the host (see #489)" ;;
  esac
fi

run_dir="${E2E_ARTIFACTS_ROOT:-$repo_root/build/e2e}/$(date -u +%Y%m%dT%H%M%SZ)"

# --- goldens -----------------------------------------------------------------
if [ "$target" = goldens ]; then
  mkdir -p "$run_dir/goldens"
  status=0
  (cd "$app_dir" && flutter test --tags golden --file-reporter "json:$run_dir/goldens/results.json") 2>&1 |
    tee "$run_dir/goldens/flutter_test.log" || status=$?
  if [ -d "$app_dir/test/goldens/failures" ]; then
    cp -r "$app_dir/test/goldens/failures" "$run_dir/goldens/failures"
  fi
  echo "E2E artifacts: $run_dir"
  [ "$status" -eq 0 ] || exit 1
  exit 0
fi

# --- Preflight (everything is checked before any backend step) --------------
workdir="${SUPABASE_WORKDIR:-$repo_root}"
e2e_read_stack_config "$workdir"
e2e_preflight_backend
case "$target" in
  web) e2e_preflight_web ;;
  android) e2e_preflight_android ;;
  all)
    e2e_preflight_web
    e2e_preflight_android
    ;;
esac

# --- State + teardown --------------------------------------------------------
env_file="${E2E_ENV_FILE:-$repo_root/app/e2e.env.json}"
export SUPABASE_WORKDIR="$workdir" E2E_ENV_FILE="$env_file"
started_supabase=0
booted_emulator=0
reversed=0
chromedriver_pid=""
serial=""
failed=0
harness_dir=""

stop_chromedriver() {
  if [ -n "$chromedriver_pid" ]; then
    kill "$chromedriver_pid" 2>/dev/null || true
    wait "$chromedriver_pid" 2>/dev/null || true
    chromedriver_pid=""
  fi
}

# EXIT trap: stop only what this run started (unless --keep), then print the
# summary and the artifacts path. Keeps the original exit status.
teardown() {
  local status=$?
  set +e
  if [ -n "$harness_dir" ]; then rm -rf "$harness_dir"; fi
  stop_chromedriver
  if [ "$keep" -eq 0 ]; then
    if [ "$reversed" -eq 1 ]; then
      adb -s "$serial" reverse --remove "tcp:$E2E_API_PORT" || true
    fi
    if [ "$booted_emulator" -eq 1 ]; then
      adb -s "$serial" emu kill || true
    fi
    if [ "$started_supabase" -eq 1 ]; then
      supabase --workdir "$workdir" stop || true
    fi
  else
    if [ "$started_supabase" -eq 1 ]; then
      echo "e2e: --keep: Supabase left running (stop it with: supabase --workdir $workdir stop)"
    fi
    if [ "$booted_emulator" -eq 1 ]; then
      echo "e2e: --keep: emulator $serial left running (stop it with: adb -s $serial emu kill)"
    fi
  fi
  if [ -f "$run_dir/summary.txt" ]; then
    echo "==> E2E summary"
    cat "$run_dir/summary.txt"
  fi
  echo "E2E artifacts: $run_dir"
  exit "$status"
}

mkdir -p "$run_dir"
trap teardown EXIT
trap 'exit 130' INT TERM

# --- Backend (once, also for `all`) -------------------------------------------
if e2e_stack_running; then
  echo "e2e: WARNING: Supabase project '$E2E_PROJECT_ID' is already running; db reset will wipe its data and it is left running afterwards"
else
  started_supabase=1
fi

backend_step() {
  (cd "$repo_root" && "$@") 2>&1 | tee -a "$run_dir/backend.log"
}
if ! backend_step scripts/e2e/supabase-up.sh ||
  ! backend_step scripts/e2e/check-schema-parity.sh ||
  ! backend_step dart scripts/seed-e2e.dart; then
  e2e_die "backend setup failed — see $run_dir/backend.log"
fi

# Never run the app against anything but a local stack. Only the env file and
# E2E=true are passed; SUPABASE_URL / SUPABASE_KEY from the environment are
# never read or forwarded.
grep -Eq '"SUPABASE_URL": "http://(127\.0\.0\.1|localhost):[0-9]+"' "$env_file" ||
  e2e_die "$env_file does not point at a local stack"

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

# run_suite <platform> <suite> <device args...>
run_suite() {
  local platform="$1" suite="$2"
  shift 2
  local name dir
  name="$(basename "$suite" .dart)"
  dir="$run_dir/$platform/$name"
  mkdir -p "$dir"
  echo "==> $platform: $suite"
  # Checkpoint screenshots of every suite share <run>/<platform>/screens (#439).
  if (
    cd "$app_dir" &&
      E2E_SCREENSHOT_DIR="$run_dir/$platform/screens" FLUTTER_TEST_OUTPUTS_DIR="$dir" \
        flutter drive \
        --driver=test_driver/integration_test.dart \
        --target="$suite" \
        "$@" \
        --dart-define-from-file="$env_file" \
        --dart-define-from-file="$harness_env" \
        --dart-define=E2E=true \
        --screenshot="$dir/failure_screenshots" \
        --timeout="${E2E_SUITE_TIMEOUT:-900}"
  ) 2>&1 | tee "$dir/flutter_drive.log"; then
    echo "PASS $platform $name" >>"$run_dir/summary.txt"
  else
    echo "FAIL $platform $name" >>"$run_dir/summary.txt"
    failed=1
  fi
}

# --- Web -----------------------------------------------------------------------
run_web() {
  local port="${E2E_CHROMEDRIVER_PORT:-4444}" tries=0
  mkdir -p "$run_dir/web"
  "$E2E_CHROMEDRIVER" --port="$port" >"$run_dir/web/chromedriver.log" 2>&1 &
  chromedriver_pid=$!
  until curl -sf "http://127.0.0.1:$port/status" >/dev/null 2>&1; do
    tries=$((tries + 1))
    [ "$tries" -lt 30 ] || e2e_die "chromedriver did not start — see $run_dir/web/chromedriver.log"
    sleep 1
  done
  local suite
  for suite in "${suites[@]}"; do
    run_suite web "$suite" -d web-server \
      --browser-name=chrome \
      --chrome-binary="$E2E_CHROME" \
      --headless \
      --browser-dimension="${E2E_BROWSER_DIMENSION:-412x915}" \
      --driver-port="$port"
  done
  stop_chromedriver
}

# --- Android -------------------------------------------------------------------
run_android() {
  local boot_timeout="${E2E_BOOT_TIMEOUT:-300}" deadline booted log_hint=""
  mkdir -p "$run_dir/android"
  serial="$(e2e_running_emulator)"
  if [ -z "$serial" ]; then
    local emu_port="${E2E_EMULATOR_PORT:-5584}"
    serial="emulator-$emu_port"
    "$E2E_EMULATOR_BIN" -avd "${E2E_AVD:-pixel}" -port "$emu_port" \
      -no-window -no-audio -no-snapshot-save -no-boot-anim -read-only \
      -gpu swiftshader_indirect >"$run_dir/android/emulator.log" 2>&1 &
    booted_emulator=1
    log_hint=" — see $run_dir/android/emulator.log"
  else
    echo "e2e: reusing running emulator $serial"
  fi

  deadline=$((SECONDS + boot_timeout))
  timeout "$boot_timeout" adb -s "$serial" wait-for-device ||
    e2e_die "emulator $serial did not come up within ${boot_timeout}s$log_hint"
  while :; do
    booted="$(adb -s "$serial" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r' || true)"
    [ "$booted" = 1 ] && break
    [ "$SECONDS" -lt "$deadline" ] ||
      e2e_die "emulator $serial did not finish booting within ${boot_timeout}s$log_hint"
    sleep 2
  done

  adb -s "$serial" reverse "tcp:$E2E_API_PORT" "tcp:$E2E_API_PORT" ||
    e2e_die "adb reverse tcp:$E2E_API_PORT failed on $serial"
  reversed=1

  local suite
  for suite in "${suites[@]}"; do
    run_suite android "$suite" -d "$serial"
  done
  adb -s "$serial" logcat -d >"$run_dir/android/logcat.txt" 2>&1 || true
}

case "$target" in
  web) run_web ;;
  android) run_android ;;
  all)
    run_web
    run_android
    ;;
esac

# --- UX review report (issue #439, docs/testing/e2e-screenshots.md) ------------
# Advisory: never changes the exit status (goldens are the gate).
echo "==> UX review report"
if ! (cd "$repo_root" && dart scripts/e2e-report.dart report --run "$run_dir") 2>&1 |
  tee "$run_dir/report.log"; then
  echo "e2e: WARNING: UX report generation failed — see $run_dir/report.log" >&2
fi

[ "$failed" -eq 0 ] || exit 1
exit 0
