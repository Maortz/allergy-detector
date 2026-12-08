#!/usr/bin/env bash
# Writes the app's dart-define file (issue #427) from `supabase status -o env`
# output read on stdin. Only the local API URL and the anon key are written;
# the service-role key, JWT secret, DB URL and S3 keys are never copied.
#
# Usage: supabase status -o env | scripts/e2e/write-dart-defines.sh <out.json>
# Then:  flutter run --dart-define-from-file=<out.json> ...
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
anon_key="$(env_value ANON_KEY)"

if [ -z "$api_url" ] || [ -z "$anon_key" ]; then
  echo "write-dart-defines: API_URL or ANON_KEY missing from 'supabase status -o env' (is the stack running?)" >&2
  exit 1
fi

# Never point the app at anything but a local stack (no production credentials).
case "$api_url" in
  http://127.0.0.1:* | http://localhost:*) ;;
  *)
    echo "write-dart-defines: refusing non-local API_URL '$api_url'" >&2
    exit 1
    ;;
esac

# Both values are written into JSON unescaped, so allow only a safe charset.
safe='^[A-Za-z0-9._:/+=-]+$'
if ! [[ "$api_url" =~ $safe && "$anon_key" =~ $safe ]]; then
  echo "write-dart-defines: unexpected characters in API_URL or ANON_KEY" >&2
  exit 1
fi

tmp="$(mktemp "$out.XXXXXX")"
trap 'rm -f "$tmp"' EXIT
printf '{\n  "SUPABASE_URL": "%s",\n  "SUPABASE_KEY": "%s"\n}\n' \
  "$api_url" "$anon_key" >"$tmp"
mv "$tmp" "$out"
trap - EXIT
echo "Wrote $out (SUPABASE_URL=$api_url)"
