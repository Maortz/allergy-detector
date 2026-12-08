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
