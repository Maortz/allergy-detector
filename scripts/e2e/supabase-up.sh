#!/usr/bin/env bash
# One-command local Supabase backend for E2E (issue #427):
#   1. supabase start             no-op when the stack is already running
#   2. supabase db reset --local  re-applies supabase/migrations + seed.sql
#   3. writes the git-ignored dart-define file (local API URL + anon key only)
# Exits non-zero as soon as any step fails.
#
# Usage: scripts/e2e/supabase-up.sh
# Env:
#   SUPABASE_WORKDIR  directory that contains supabase/ (default: repo root)
#   E2E_ENV_FILE      dart-define file to write (default: app/e2e.env.json)
#
# WARNING: step 2 wipes the target stack's data. To leave a shared stack
# alone, point SUPABASE_WORKDIR at a copy of supabase/ whose config.toml has
# its own project_id and ports (see docs/testing/local-supabase-e2e.md).
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
workdir="${SUPABASE_WORKDIR:-$repo_root}"
env_file="${E2E_ENV_FILE:-$repo_root/app/e2e.env.json}"

if ! command -v supabase >/dev/null 2>&1; then
  echo "supabase-up: Supabase CLI not found on PATH" >&2
  exit 1
fi
if ! docker info >/dev/null 2>&1; then
  echo "supabase-up: Docker is not reachable (is the daemon running and are you in the docker group?)" >&2
  exit 1
fi
if [ ! -f "$workdir/supabase/config.toml" ]; then
  echo "supabase-up: $workdir/supabase/config.toml not found" >&2
  exit 1
fi

echo "==> supabase start ($workdir)"
supabase --workdir "$workdir" start

echo "==> supabase db reset --local (migrations + seed.sql)"
supabase --workdir "$workdir" db reset --local --yes

echo "==> writing $env_file"
supabase --workdir "$workdir" status -o env |
  "$repo_root/scripts/e2e/write-dart-defines.sh" "$env_file"

echo "Local Supabase is up. Next: scripts/e2e/check-schema-parity.sh, then"
echo "  flutter run --dart-define-from-file=e2e.env.json -d chrome   (from app/)"
