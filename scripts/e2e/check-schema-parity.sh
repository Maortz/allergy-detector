#!/usr/bin/env bash
# Schema parity check (issue #427): fails when a table, function, type,
# trigger, RLS flag or RLS policy declared in supabase/schema.sql is missing
# from the migrated local database. Run it after scripts/e2e/supabase-up.sh.
#
# Usage: scripts/e2e/check-schema-parity.sh
# Env:
#   SUPABASE_WORKDIR  directory that contains supabase/ (default: repo root)
# Exit codes: 0 = parity, 1 = objects missing, 2 = setup / query error.
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
workdir="${SUPABASE_WORKDIR:-$repo_root}"
config="$workdir/supabase/config.toml"

if [ ! -f "$config" ]; then
  echo "check-schema-parity: $config not found" >&2
  exit 2
fi
project_id="$(sed -n -E 's/^project_id[[:space:]]*=[[:space:]]*"([^"]+)".*/\1/p' "$config")"
if [ -z "$project_id" ]; then
  echo "check-schema-parity: no project_id in $config" >&2
  exit 2
fi

# The Supabase CLI names the Postgres container supabase_db_<project_id>.
container="supabase_db_${project_id}"
if [ "$(docker inspect -f '{{.State.Running}}' "$container" 2>/dev/null)" != "true" ]; then
  echo "check-schema-parity: container $container is not running (run scripts/e2e/supabase-up.sh first)" >&2
  exit 2
fi

cd "$repo_root/app"
exec dart tool/schema_parity.dart \
  --schema "$workdir/supabase/schema.sql" \
  --container "$container"
