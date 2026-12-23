#!/usr/bin/env bash
# Nightly E2E reporter (issues #529, #586, #593). The last job of a scheduled e2e.yml
# run runs it. Job-level continue-on-error makes the run (and needs.<job>.result)
# report success even when a job failed, so this reads each job's own
# conclusion from the Actions Jobs API.
#
# Two layers:
# - Per test (#586, goldens #593): scripts/ci/nightly-e2e-tests.sh files or
#   updates one "[e2e] …" issue per failing web or Android test and per
#   golden test file with failing goldens, and comments "passed" on open
#   per-test issues. It
#   runs on every nightly, also when every job passed.
# - The tracker (#529): one issue titled "[nightly-e2e] Nightly E2E run
#   failed", labelled nightly-e2e-failure. On a failure it is opened, or
#   commented on, with the failed jobs, suites, the per-test issue links and
#   the last green nightly; on a pass it only gets a comment if it is open.
#   It never closes an issue and adds no label but nightly-e2e-failure.
#
# Env: GH_REPO, E2E_RUN_ID, E2E_HEAD_SHA (required); E2E_SERVER_URL,
# E2E_ARTIFACTS_DIR, E2E_HISTORY_LIMIT, E2E_TEST_FILER (optional; tests point
# it at a stub); GH_TOKEN (for gh).
# Every `gh api` call passes only the endpoint (the test stub keys on it).
# Tests: app/test/tool/e2e_nightly_report_test.dart. Docs: docs/testing/e2e-ci.md
set -euo pipefail

label="nightly-e2e-failure"
title="[nightly-e2e] Nightly E2E run failed"
tracker_marker="<!-- nightly-e2e-tracker -->"
watched=("Goldens (non-blocking)" "E2E web (non-blocking)" "E2E Android (non-blocking)")
filer="${E2E_TEST_FILER:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../ci" && pwd)/nightly-e2e-tests.sh}"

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
# Best effort: a goldens run killed mid-write (e.g. by its job timeout) leaves
# a truncated results.json; that file gets a note instead of stopping the
# report. Test names are rendered as code spans so an @name in one notifies
# nobody.
failing_tests() {
  [ -n "$artifacts" ] && [ -d "$artifacts" ] || return 0
  local f out
  for f in "$artifacts"/*/*/summary.txt; do
    [ -f "$f" ] || continue
    grep '^FAIL ' "$f" | sed 's/^/- /' || true
  done
  for f in "$artifacts"/*/*/goldens/results.json; do
    [ -f "$f" ] || continue
    if out="$(jq -rs '(map(select(.type == "testStart")) | map({key: (.test.id | tostring), value: .test.name}) | from_entries) as $names
      | .[] | select(.type == "testDone" and .result != "success" and (.hidden | not))
      | "- FAIL goldens `" + (($names[.testID | tostring] // "unknown test") | tostring | gsub("`"; "") | gsub("[\r\n]+"; " ")) + "`"' "$f")"; then
      [ -z "$out" ] || printf '%s\n' "$out"
    else
      echo "nightly-report: could not parse $f" >&2
      echo "- Could not parse ${f#"$artifacts"/}; see the goldens job log."
    fi
  done
}

jobs_json="$(gh api "repos/$repo/actions/runs/$run_id/jobs")"
failed=()
failed_platforms=()
for name in "${watched[@]}"; do
  if [ "$(conclusion "$jobs_json" "$name")" != success ]; then
    failed+=("$name")
    case "$name" in
      "Goldens (non-blocking)") failed_platforms+=(goldens) ;;
      "E2E web (non-blocking)") failed_platforms+=(web) ;;
      "E2E Android (non-blocking)") failed_platforms+=(android) ;;
    esac
  fi
done

# The tracker is the open labelled issue with the tracker title (or the marker
# as the first line of its body: a body that merely quotes the marker further
# down, like a spec, is not the tracker; an empty or null body has no first
# line, which `split("\n")[0] // ""` turns into ""). Per-test issues carry the same label,
# and the issues endpoint also lists pull requests: neither is the tracker.
open_issue="$(gh api "repos/$repo/issues?labels=$label&state=open&per_page=100" |
  jq -r --arg t "$title" --arg m "$tracker_marker" \
    '[.[] | select((has("pull_request") | not)
        and (.title == $t or ((.body // "") | split("\n")[0] // "" | sub("\\s+$"; "")) == $m))]
     | min_by(.number) | .number // empty')"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
body="$work/body.md"
range_md="$work/range.md"
commits_md="$work/commits.md"
: >"$range_md"
: >"$commits_md"

# Newest completed scheduled run older than this one where every failed job
# passed. Run ids grow over time, so `id < run_id` keeps a re-run of an old
# nightly from taking a newer run as its base. The history and the compare
# below are enrichment only: if the API fails, the report says so and is still
# filed.
if [ "${#failed[@]}" -gt 0 ]; then
  base_run=""
  base_sha=""
  history_ok=1
  if runs="$(gh api "repos/$repo/actions/workflows/e2e.yml/runs?event=schedule&status=completed&per_page=$limit")"; then
    while read -r -u 3 id sha; do
      [ -n "$id" ] && [ "$id" -lt "$run_id" ] || continue
      if ! prev="$(gh api "repos/$repo/actions/runs/$id/jobs")"; then history_ok=0; break; fi
      ok=1
      for name in "${failed[@]}"; do
        if [ "$(conclusion "$prev" "$name")" != success ]; then ok=0; break; fi
      done
      if [ "$ok" -eq 1 ]; then base_run="$id"; base_sha="$sha"; break; fi
    done 3< <(jq -r '.workflow_runs[] | "\(.id) \(.head_sha)"' <<<"$runs")
  else
    history_ok=0
  fi
  [ "$history_ok" -eq 1 ] || echo "nightly-report: could not read the nightly history" >&2

  # Commit subjects are rendered as code spans so an @name in one notifies nobody.
  # An empty message splits to [], so the subject defaults to "" before gsub.
  commits=""
  compare_ok=1
  if [ -n "$base_sha" ] && [ "$base_sha" != "$head" ]; then
    if ! commits="$(gh api "repos/$repo/compare/$base_sha...$head" |
      jq -r '.commits[] | ((.commit.message // "") | split("\n")[0] // "" | gsub("`"; "")) as $s
        | "- \(.sha[0:7]) " + (if $s == "" then "(no commit message)" else "`" + $s + "`" end)')"; then
      compare_ok=0
      echo "nightly-report: could not list the commits since $base_sha" >&2
    fi
  fi

  # range.md: the last green nightly and the compare link (tracker and
  # per-test comments). commits.md: the same plus one line per commit (new
  # per-test issues only).
  {
    if [ "$history_ok" -eq 0 ]; then
      echo "Could not read the earlier nightly runs, so the last nightly where these jobs passed is unknown; see the Actions history."
    elif [ -z "$base_sha" ]; then
      echo "No nightly in the last $limit scheduled runs passed these jobs."
    else
      echo "Last nightly where these jobs passed: $server/$repo/actions/runs/$base_run (commit ${base_sha:0:7})."
      if [ "$base_sha" = "$head" ]; then
        echo "No new commits since then: likely a flake or a runner change."
      else
        echo "Range: $server/$repo/compare/$base_sha...$head"
      fi
    fi
  } >"$range_md"
  {
    cat "$range_md"
    if [ -n "$base_sha" ] && [ "$base_sha" != "$head" ]; then
      echo
      if [ "$compare_ok" -eq 1 ]; then
        [ -z "$commits" ] || echo "$commits"
      else
        echo "Commit list unavailable; see the range link."
      fi
    fi
  } >"$commits_md"
fi

# Per-test issues (#586). A failure here must not cost the tracker its
# report: the output is still posted, then this script exits 1.
filer_status=0
per_test="$(E2E_FAILED_PLATFORMS="${failed_platforms[*]}" E2E_RANGE_MD_FILE="$range_md" \
  E2E_COMMITS_MD_FILE="$commits_md" "$filer" file)" || filer_status=$?
if [ "$filer_status" -ne 0 ]; then
  echo "nightly-report: the per-test filer failed (exit $filer_status)" >&2
fi

if [ "${#failed[@]}" -eq 0 ]; then
  if [ -n "$open_issue" ]; then
    {
      printf 'Nightly run %s on %s passed every job. Leaving this issue open: a flake can pass by itself.\n' "$run_url" "$head"
      if [ -n "$per_test" ]; then
        printf '\n### Per-test issues\n\n%s\n' "$per_test"
      fi
    } >"$body"
    gh issue comment "$open_issue" --repo "$repo" --body-file "$body"
  else
    echo "nightly-report: every job passed; no open $label tracker issue"
  fi
  exit "$filer_status"
fi

tests="$(failing_tests)"
{
  [ -n "$open_issue" ] || echo "$tracker_marker"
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
  echo "### Per-test issues"
  echo
  if [ -n "$per_test" ]; then
    echo "$per_test"
  else
    echo "None filed: no failing web, Android or golden test was found in the artifacts."
  fi
  if [ "$filer_status" -ne 0 ]; then
    echo
    echo "The per-test filer failed (exit $filer_status); see the report job log."
  fi
  echo
  echo "### Last green nightly"
  echo
  cat "$range_md"
  echo
  echo "The per-test issues (web, Android and goldens) carry the failure details, the commits since the last green nightly and the pipeline labels."
} >"$body"

if [ -n "$open_issue" ]; then
  gh issue comment "$open_issue" --repo "$repo" --body-file "$body"
else
  gh label create "$label" --repo "$repo" --color B60205 \
    --description "A nightly E2E job failed (e2e.yml, #529)" >/dev/null 2>&1 || true
  gh issue create --repo "$repo" --title "$title" --label "$label" --body-file "$body"
fi
exit "$filer_status"
