#!/usr/bin/env bash
# One-command E2E runner (issue #431): brings up, resets and seeds the local
# Supabase stack, runs the app/integration_test suites with `flutter drive`
# on headless Chrome and/or an Android emulator, collects artifacts under the
# git-ignored build/e2e/<timestamp>/<platform>/, and tears down only what it
# started. `goldens` runs the golden-image tests (flutter test --tags golden).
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

e2e_die "not implemented"
