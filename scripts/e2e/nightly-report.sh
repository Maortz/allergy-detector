#!/usr/bin/env bash
# Nightly E2E reporter (issue #529). The last job of a scheduled e2e.yml run
# runs it. Job-level continue-on-error makes the run (and needs.<job>.result)
# report success even when a job failed, so this reads each job's own
# conclusion from the Actions Jobs API. It opens one issue labelled
# nightly-e2e-failure, or comments on the open one; on a pass it only comments
# on an open issue. It never closes an issue and adds no other label.
#
# Env: GH_REPO, E2E_RUN_ID, E2E_HEAD_SHA (required); E2E_SERVER_URL,
# E2E_ARTIFACTS_DIR, E2E_HISTORY_LIMIT (optional); GH_TOKEN (for gh).
# Every `gh api` call passes only the endpoint (the test stub keys on it).
# Tests: app/test/tool/e2e_nightly_report_test.dart. Docs: docs/testing/e2e-ci.md
set -euo pipefail

label="nightly-e2e-failure"
title="[nightly-e2e] Nightly E2E run failed"
watched=("Goldens (non-blocking)" "E2E web (non-blocking)" "E2E Android (non-blocking)")

for v in GH_REPO E2E_RUN_ID E2E_HEAD_SHA; do
  if [ -z "${!v:-}" ]; then
    echo "nightly-report: $v is not set" >&2
    exit 2
  fi
done
repo="$GH_REPO"
run_id="$E2E_RUN_ID"
head="$E2E_HEAD_SHA"
server="${E2E_SERVER_URL:-https://github.com}"
artifacts="${E2E_ARTIFACTS_DIR:-}"
limit="${E2E_HISTORY_LIMIT:-30}"
run_url="$server/$repo/actions/runs/$run_id"

# conclusion <jobs json> <job name>: the job's conclusion, or "no result".
conclusion() {
  jq -r --arg n "$2" '[.jobs[] | select(.name == $n)][0].conclusion // "no result"' <<<"$1"
}

# failed_steps <jobs json> <job name>: comma-separated failed step names.
failed_steps() {
  jq -r --arg n "$2" '([.jobs[] | select(.name == $n)][0].steps // []) | map(select(.conclusion == "failure") | .name) | join(", ")' <<<"$1"
}

# FAIL lines of every artifact's summary.txt (run.sh) and failing golden tests.
failing_tests() {
  [ -n "$artifacts" ] && [ -d "$artifacts" ] || return 0
  local f
  for f in "$artifacts"/*/*/summary.txt; do
    [ -f "$f" ] || continue
    grep '^FAIL ' "$f" | sed 's/^/- /' || true
  done
  for f in "$artifacts"/*/*/goldens/results.json; do
    [ -f "$f" ] || continue
    jq -rs '(map(select(.type == "testStart")) | map({key: (.test.id | tostring), value: .test.name}) | from_entries) as $names
      | .[] | select(.type == "testDone" and .result != "success" and (.hidden | not))
      | "- FAIL goldens " + $names[.testID | tostring]' "$f"
  done
}

jobs_json="$(gh api "repos/$repo/actions/runs/$run_id/jobs")"
failed=()
for name in "${watched[@]}"; do
  if [ "$(conclusion "$jobs_json" "$name")" != success ]; then failed+=("$name"); fi
done

open_issue="$(gh api "repos/$repo/issues?labels=$label&state=open&per_page=1" | jq -r '.[0].number // empty')"
body="$(mktemp)"
trap 'rm -f "$body"' EXIT

if [ "${#failed[@]}" -eq 0 ]; then
  if [ -z "$open_issue" ]; then
    echo "nightly-report: every job passed; no open $label issue"
    exit 0
  fi
  printf 'Nightly run %s on %s passed every job. Leaving this issue open: a flake can pass by itself.\n' \
    "$run_url" "$head" >"$body"
  gh issue comment "$open_issue" --repo "$repo" --body-file "$body"
  exit 0
fi

# Newest completed scheduled run (not this one) where every failed job passed.
base_run=""
base_sha=""
runs="$(gh api "repos/$repo/actions/workflows/e2e.yml/runs?event=schedule&status=completed&per_page=$limit")"
while read -r -u 3 id sha; do
  [ -n "$id" ] && [ "$id" != "$run_id" ] || continue
  prev="$(gh api "repos/$repo/actions/runs/$id/jobs")"
  ok=1
  for name in "${failed[@]}"; do
    if [ "$(conclusion "$prev" "$name")" != success ]; then ok=0; break; fi
  done
  if [ "$ok" -eq 1 ]; then base_run="$id"; base_sha="$sha"; break; fi
done 3< <(jq -r '.workflow_runs[] | "\(.id) \(.head_sha)"' <<<"$runs")

tests="$(failing_tests)"
{
  echo "## Nightly E2E failed"
  echo
  echo "Run: $run_url"
  echo "Commit: $server/$repo/commit/$head"
  echo
  echo "### Failed jobs"
  echo
  for name in "${failed[@]}"; do
    steps="$(failed_steps "$jobs_json" "$name")"
    if [ -n "$steps" ]; then
      echo "- $name ($(conclusion "$jobs_json" "$name"); failed step: $steps)"
    else
      echo "- $name ($(conclusion "$jobs_json" "$name"))"
    fi
  done
  echo
  echo "### Failing suites and tests"
  echo
  echo "${tests:-None listed in the artifacts; see the job logs of the run.}"
  echo
  echo "### Commits"
  echo
  if [ -z "$base_sha" ]; then
    echo "No nightly in the last $limit scheduled runs passed these jobs."
  else
    echo "Last nightly where these jobs passed: $server/$repo/actions/runs/$base_run (commit ${base_sha:0:7})."
    if [ "$base_sha" = "$head" ]; then
      echo "No new commits since then: likely a flake or a runner change."
    else
      echo "Range: $server/$repo/compare/$base_sha...$head"
      echo
      gh api "repos/$repo/compare/$base_sha...$head" |
        jq -r '.commits[] | "- \(.sha[0:7]) \(.commit.message | split("\n")[0])"'
    fi
  fi
  echo
  echo "Triage: a flake, or work for the pipeline? The maintainer decides and labels it."
} >"$body"

if [ -n "$open_issue" ]; then
  gh issue comment "$open_issue" --repo "$repo" --body-file "$body"
else
  gh label create "$label" --repo "$repo" --color B60205 \
    --description "A nightly E2E job failed (e2e.yml, #529)" >/dev/null 2>&1 || true
  gh issue create --repo "$repo" --title "$title" --label "$label" --body-file "$body"
fi
