#!/usr/bin/env bash
# Writes the HARNESS-ONLY dart-define file (issue #434) from
# `supabase status -o env` output read on stdin. It holds exactly one key,
# E2E_SERVICE_ROLE_KEY, which only integration_test harness code
# (app/integration_test/support/harness/e2e_db.dart) reads to assert DB state
# and to promote/demote the app's anonymous session. Never pass this file to
# `flutter run` or to the app's own run config; scripts/e2e/run.sh keeps it in
# a private temp dir outside the artifacts and removes it on exit.
#
# Usage: supabase status -o env | scripts/e2e/write-harness-defines.sh <out.json>
# Then:  flutter drive ... --dart-define-from-file=<app env> --dart-define-from-file=<out.json>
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
service_key="$(env_value SERVICE_ROLE_KEY)"

if [ -z "$api_url" ] || [ -z "$service_key" ]; then
  echo "write-harness-defines: API_URL or SERVICE_ROLE_KEY missing from 'supabase status -o env' (is the stack running?)" >&2
  exit 1
fi

# The service-role key is only ever handed out for a local stack.
case "$api_url" in
  http://127.0.0.1:* | http://localhost:*) ;;
  *)
    echo "write-harness-defines: refusing non-local API_URL '$api_url'" >&2
    exit 1
    ;;
esac

# Written into JSON unescaped, so allow only a safe charset (JWTs and
# sb_secret_ keys both fit).
if ! [[ "$service_key" =~ ^[A-Za-z0-9._-]+$ ]]; then
  echo "write-harness-defines: unexpected characters in SERVICE_ROLE_KEY" >&2
  exit 1
fi

# mktemp creates the file with mode 0600; mv keeps it.
tmp="$(mktemp "$out.XXXXXX")"
trap 'rm -f "$tmp"' EXIT
printf '{\n  "E2E_SERVICE_ROLE_KEY": "%s"\n}\n' "$service_key" >"$tmp"
mv "$tmp" "$out"
trap - EXIT
echo "Wrote $out (harness-only service-role define; never pass it to the app's run config)"
