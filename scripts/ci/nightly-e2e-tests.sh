#!/usr/bin/env bash
# One issue per failing nightly E2E test (issue #586). scripts/e2e/nightly-report.sh
# (#529) runs `file` from the report-nightly job of .github/workflows/e2e.yml.
#
#   nightly-e2e-tests.sh parse <artifacts dir> [failed platform ...]
#     Offline. Prints {"failures": [...], "ran": [...]} as JSON. A failure is
#     one "Failure in method:" block of a suite's flutter_drive.log
#     (nightly-e2e-parse.jq), one failing test of goldens/results.json
#     (nightly-goldens-parse.jq, platform "goldens", #593; every failing test
#     of one golden test file shares the key golden:<file>), or a fallback when
#     a FAIL suite has no such block (kind "suite"), a failed web or android
#     platform has no summary.txt, or a failed goldens job lists no failing
#     test (kind "job"). Failed platforms: web, android, goldens.
#   nightly-e2e-tests.sh file
#     Per failure key (test id such as ADM-03; marker <!-- nightly-e2e-test:<key> -->
#     on the FIRST line of the issue body): comment on the open issue, reopen a
#     closed one, or open a new one titled "[e2e] …" (claim-issue tier 2),
#     labelled agent-ready, nightly-e2e-failure, area:infra. The golden:<file>
#     keys are filed last, with their own cap of new issues per run.
#     Comments "passed" on open per-test issues whose test passed
#     (never closes). Every comment starts with <!-- nightly-e2e-run:<run id>:<key> -->,
#     so a re-run of the report job skips what it already reported. Prints one
#     markdown line per issue for the nightly tracker. Exits 1 if a gh write
#     failed (the rest is still filed).
#
# Env for `file`: GH_REPO, E2E_RUN_ID, E2E_HEAD_SHA (required); E2E_ARTIFACTS_DIR,
# E2E_SERVER_URL, E2E_FAILED_PLATFORMS ("web android goldens"), E2E_RANGE_MD_FILE,
# E2E_COMMITS_MD_FILE, E2E_MAX_NEW_ISSUES (default 10; web, Android, suite: and
# job: keys), E2E_MAX_NEW_GOLDEN_ISSUES (default 3; golden:<file> keys)
# (optional); GH_TOKEN.
# Every `gh api` call passes only the endpoint (the test stub keys on it).
# Tests: app/test/tool/nightly_e2e_tests_test.dart. Docs: docs/testing/e2e-ci.md
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
label="nightly-e2e-failure"
tracker_title="[nightly-e2e] Nightly E2E run failed"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# A per-test issue's markers are its header: the leading lines of its body
# that are a <!-- nightly-e2e-<kind>:<value> --> marker, the test marker first.
# A marker quoted further down (a spec, a log excerpt) belongs to no issue.
# shellcheck disable=SC2016 # jq source, expanded by jq
jq_header='
  def header:
    (.body // "") | split("\n") | .[0:10] | map(sub("\\s+$"; "")) | . as $l
    | $l[0:(first(range($l | length) | select($l[.] | test("^<!-- nightly-e2e-[a-z]+:[^ ]+ -->$") | not))
            // ($l | length))];
  def test_key: [header[0] // "" | capture("^<!-- nightly-e2e-test:(?<k>[^ ]+) -->$") | .k][0];
  def suite_key: [header[] | capture("^<!-- nightly-e2e-suite:(?<s>[^ ]+) -->$") | .s][0];
'

usage() {
  echo "usage: nightly-e2e-tests.sh parse <artifacts dir> [failed platform ...] | file" >&2
  exit 2
}

# fallback <kind> <platform> <suite or ""> <artifact or ""> <log or "">
fallback() {
  local tail_text="" exception have_log=false
  if [ -n "$5" ] && [ -f "$5" ]; then
    have_log=true
    tail_text="$(grep -v '^[[:space:]]*$' "$5" | tail -n 20 || true)"
  fi
  if [ "$2" = goldens ]; then
    if [ "$have_log" = true ]; then
      exception='goldens/results.json lists no failing test (the run crashed, timed out or did not compile); the last lines of flutter_test.log are in the details.'
    else
      exception="No goldens/flutter_test.log in the artifacts: the goldens job failed before or outside the tests. See the job log."
    fi
  elif [ "$have_log" = true ]; then
    exception='flutter_drive.log has no "Failure in method:" block (the suite crashed, timed out or did not build); its last lines are in the details.'
  elif [ "$1" = suite ]; then
    exception="flutter_drive.log is missing from the artifact."
  else
    exception="No summary.txt for $2 in the artifacts: the job failed before or outside the suites (backend setup, emulator boot, build or upload). See the job log."
  fi
  jq -n -c --arg kind "$1" --arg platform "$2" --arg suite "$3" --arg artifact "$4" \
    --arg exception "$exception" --arg details "$tail_text" '{
      kind: $kind,
      key: (if $kind == "suite" then "suite:" + $suite else "job:" + $platform end),
      id: null,
      method: (if $kind == "suite" then "\($suite) (\($platform)) failed without a per-test result"
               elif $platform == "goldens" then "Goldens job failed without a per-test result"
               else "E2E \($platform) job failed before any suite result" end),
      platform: $platform,
      suite: (if $suite == "" then null else $suite end),
      artifact: (if $artifact == "" then null else $artifact end),
      exception: [$exception], source: null, suite_line: null, details: $details
    }'
}

# parse_artifacts <dir> [failed platform ...]: prints the parse JSON.
parse_artifacts() {
  local dir="$1" summary run_dir artifact status platform suite rest log parsed ok p a
  local results goldens_dir diffs f
  shift
  : >"$tmp/failures.jsonl"
  : >"$tmp/ran.jsonl"
  if [ -n "$dir" ] && [ -d "$dir" ]; then
    for summary in "$dir"/*/*/summary.txt; do
      [ -f "$summary" ] || continue
      run_dir="$(dirname "$summary")"
      artifact="$(basename "$(dirname "$run_dir")")"
      while read -r status platform suite rest || [ -n "$status" ]; do
        case "$status/$platform" in
          PASS/web | PASS/android | FAIL/web | FAIL/android) ;;
          *) continue ;;
        esac
        [[ "$suite" =~ ^[A-Za-z0-9_]+$ ]] || continue
        parsed=""
        if [ "$status" = FAIL ]; then
          log="$run_dir/$platform/$suite/flutter_drive.log"
          if [ -f "$log" ]; then
            parsed="$(jq -R -s -c --arg platform "$platform" --arg suite "$suite" \
              --arg artifact "$artifact" -f "$here/nightly-e2e-parse.jq" "$log")" || parsed=""
          fi
          if [ -n "$parsed" ]; then
            printf '%s\n' "$parsed" >>"$tmp/failures.jsonl"
          else
            fallback suite "$platform" "$suite" "$artifact" "$log" >>"$tmp/failures.jsonl"
          fi
        fi
        ok=false
        if [ "$status" = PASS ] || [ -n "$parsed" ]; then ok=true; fi
        jq -n -c --arg platform "$platform" --arg suite "$suite" --arg status "$status" \
          --argjson parsed "$ok" \
          '{platform: $platform, suite: $suite, status: $status, parsed: $parsed}' >>"$tmp/ran.jsonl"
      done <"$summary"
    done
    # Goldens (#593): <artifact>/<timestamp>/goldens/results.json, with the
    # diff images of a failing golden in goldens/failures/.
    for results in "$dir"/*/*/goldens/results.json; do
      [ -f "$results" ] || continue
      goldens_dir="$(dirname "$results")"
      run_dir="$(dirname "$goldens_dir")"
      artifact="$(basename "$(dirname "$run_dir")")"
      diffs=""
      for f in "$goldens_dir"/failures/*; do
        if [ -f "$f" ]; then diffs+="${f##*/}"$'\n'; fi
      done
      if parsed="$(jq -n -R -c --arg artifact "$artifact" --arg run_dir "$(basename "$run_dir")" \
        --arg diffs "$diffs" -f "$here/nightly-goldens-parse.jq" "$results")"; then
        jq -c '.failures[]' <<<"$parsed" >>"$tmp/failures.jsonl"
        jq -c '.ran[]' <<<"$parsed" >>"$tmp/ran.jsonl"
      else
        echo "nightly-e2e-tests: could not parse $results" >&2
      fi
    done
  fi
  for p in "$@"; do
    case "$p" in
      web | android) ;;
      goldens)
        # A failed goldens job with no failing test in any results.json
        # (missing, cut off, or a crash outside the tests) files job:goldens
        # with the last lines of flutter_test.log.
        if ! jq -e -s 'any(.[]; .platform == "goldens")' "$tmp/failures.jsonl" >/dev/null; then
          a=""
          log=""
          if [ -n "$dir" ] && [ -d "$dir" ]; then
            for log in "$dir"/goldens-*/*/goldens/flutter_test.log; do [ -f "$log" ] && break; log=""; done
            for a in "$dir"/goldens-*; do [ -d "$a" ] && break; a=""; done
            [ -z "$a" ] || a="$(basename "$a")"
          fi
          fallback job goldens "" "$a" "$log" >>"$tmp/failures.jsonl"
        fi
        continue
        ;;
      *) continue ;;
    esac
    if ! jq -e -s --arg p "$p" 'any(.[]; .platform == $p)' "$tmp/ran.jsonl" >/dev/null; then
      a=""
      if [ -n "$dir" ] && [ -d "$dir" ]; then
        for a in "$dir"/e2e-"$p"-*; do [ -d "$a" ] && break; a=""; done
        [ -z "$a" ] || a="$(basename "$a")"
      fi
      fallback job "$p" "" "$a" "" >>"$tmp/failures.jsonl"
    fi
  done
  jq -n -c --slurpfile f "$tmp/failures.jsonl" --slurpfile r "$tmp/ran.jsonl" '{failures: $f, ran: $r}'
}

cmd_parse() {
  [ "$#" -ge 1 ] || usage
  parse_artifacts "$@"
}

# list_issues: every issue (open and closed, no PRs) labelled $label, as a JSON
# array of {number, state, title, body} in $tmp/issues.json.
list_issues() {
  local page=1
  echo '[]' >"$tmp/issues.json"
  while :; do
    # Called from an `if`, where set -e is off: every step checks itself.
    gh api "repos/$repo/issues?labels=$label&state=all&per_page=100&page=$page" >"$tmp/page.json" || return 1
    jq -s '.[0] + [.[1][] | select(has("pull_request") | not)
      | {number, state, title: (.title // ""), body: (.body // "")}]' \
      "$tmp/issues.json" "$tmp/page.json" >"$tmp/issues.next.json" || return 1
    mv "$tmp/issues.next.json" "$tmp/issues.json" || return 1
    [ "$(jq 'length' "$tmp/page.json")" -ge 100 ] && [ "$page" -lt 10 ] || break
    page=$((page + 1))
  done
}

# find_issue <key> <id or "">: "<number> <state> <reported>" of the issue for
# this key, or nothing. The test marker on the first line of the body wins (an
# open issue over a closed one, then the newest); else an open issue without a
# test marker whose title names the test id (filed by hand before #586).
# <reported> is true when the body's header already holds this run's marker
# (the issue was opened by this run, e.g. before a re-run of the report job).
find_issue() {
  jq -r --arg k "$1" --arg id "$2" --arg t "$tracker_title" --arg r "$(run_marker "$1")" "$jq_header"'
    ([.[] | select(test_key == $k)]
      | (map(select(.state == "open")) | max_by(.number)) // max_by(.number))
    // (if $id == "" then null else
         [.[] | select(.state == "open" and .title != $t and test_key == null
                       and (.title | test("(^|[^A-Za-z0-9-])" + $id + "([^A-Za-z0-9]|$)")))]
         | min_by(.number) end)
    | if . == null then empty else "\(.number) \(.state) \(header | any(.[]; . == $r))" end' "$tmp/issues.json"
}

# run_marker <key>: the first line of every comment this run posts for <key>,
# and a header line of an issue it opens.
run_marker() {
  printf '<!-- nightly-e2e-run:%s:%s -->' "$run_id" "$1"
}

# reported <number> <key>: returns 0 if a comment of the issue starts with this
# run's marker for <key> (the report job was re-run), 1 if none does, 2 if the
# comments could not be read.
reported() {
  local page=1 n
  while :; do
    gh api "repos/$repo/issues/$1/comments?per_page=100&page=$page" >"$tmp/comments.json" 2>"$tmp/gh.err" || return 2
    jq -e --arg r "$(run_marker "$2")" \
      'any(.[]; (.body // "") | split("\n")[0] // "" | sub("\\s+$"; "") == $r)' \
      "$tmp/comments.json" >/dev/null && return 0
    n="$(jq 'length' "$tmp/comments.json")" || return 2
    [ "$n" -ge 100 ] && [ "$page" -lt 30 ] || return 1
    page=$((page + 1))
  done
}

# already_reported <number> <key>: true if this run already commented on the
# issue for <key>. If the comments cannot be read, says so and returns false:
# a duplicate comment is better than a lost one.
already_reported() {
  local status=0
  reported "$1" "$2" || status=$?
  [ "$status" -eq 0 ] && return 0
  [ "$status" -eq 1 ] ||
    echo "nightly-e2e-tests: could not read the comments of #$1, commenting anyway: $(cat "$tmp/gh.err")" >&2
  return 1
}

# gh_write <gh args...>: runs gh; on failure prints its error, marks the run
# failed and returns 1. Its stdout is in $tmp/gh.out.
gh_write() {
  if gh "$@" >"$tmp/gh.out" 2>"$tmp/gh.err"; then return 0; fi
  echo "nightly-e2e-tests: gh $1 $2 failed: $(cat "$tmp/gh.err")" >&2
  write_failed=1
  return 1
}

# render <mode> <group file>
render() {
  jq -r --arg mode "$1" --arg repo "$repo" --arg run_id "$run_id" --arg run_url "$run_url" \
    --arg commit_url "$commit_url" --arg head "$head" --rawfile range "$range_file" \
    --rawfile commits "$commits_file" -f "$here/nightly-e2e-render.jq" "$2"
}

cmd_file() {
  local v
  for v in GH_REPO E2E_RUN_ID E2E_HEAD_SHA; do
    if [ -z "${!v:-}" ]; then
      echo "nightly-e2e-tests: $v is not set" >&2
      exit 2
    fi
  done
  repo="$GH_REPO"
  run_id="$E2E_RUN_ID"
  head="$E2E_HEAD_SHA"
  local server="${E2E_SERVER_URL:-https://github.com}"
  run_url="$server/$repo/actions/runs/$run_id"
  commit_url="$server/$repo/commit/$head"
  range_file="${E2E_RANGE_MD_FILE:-}"
  commits_file="${E2E_COMMITS_MD_FILE:-}"
  [ -n "$range_file" ] && [ -f "$range_file" ] || { range_file="$tmp/empty"; : >"$range_file"; }
  [ -n "$commits_file" ] && [ -f "$commits_file" ] || { commits_file="$tmp/empty"; : >"$commits_file"; }
  local max_new="${E2E_MAX_NEW_ISSUES:-10}" created=0
  local max_golden="${E2E_MAX_NEW_GOLDEN_ISSUES:-3}" created_golden=0
  write_failed=0

  local platforms=()
  read -r -a platforms <<<"${E2E_FAILED_PLATFORMS:-}"
  parse_artifacts "${E2E_ARTIFACTS_DIR:-}" ${platforms[@]+"${platforms[@]}"} >"$tmp/result.json"

  if ! list_issues; then
    echo "- Could not list the $label issues, so no per-test issue was filed or updated; see the report job log."
    exit 1
  fi

  # One group per failure key: a test id that failed on two platforms (or in
  # two tests of one id) is one issue, and so is every failing test of one
  # golden test file (golden:<file>). The golden:<file> groups come last and
  # have their own cap, so a golden flood (a theme change) can neither use up
  # the cap of the web, Android, suite: and job: keys nor be filed before them.
  jq -c '.failures | group_by(.key) | map({
      key: .[0].key, kind: .[0].kind, id: .[0].id, suite: .[0].suite,
      platforms: (map(.platform) | unique),
      artifacts: (map(.artifact | select(. != null)) | unique),
      records: .}) | sort_by([(.key | startswith("golden:")), .key])[]' "$tmp/result.json" >"$tmp/groups.jsonl"

  local group key id found number state opened_here platforms_csv url golden
  while IFS= read -r -u 3 group; do
    printf '%s\n' "$group" >"$tmp/group.json"
    key="$(jq -r '.key' "$tmp/group.json")"
    id="$(jq -r '.id // ""' "$tmp/group.json")"
    platforms_csv="$(jq -r '.platforms | join(", ")' "$tmp/group.json")"
    found="$(find_issue "$key" "$id")"
    if [ -n "$found" ]; then
      read -r number state opened_here <<<"$found"
      # A re-run of the report job (same run id) reports each key once.
      if [ "$opened_here" = true ] || already_reported "$number" "$key"; then
        echo "- #$number \`$key\` ($platforms_csv): already reported for this run"
        continue
      fi
      if [ "$state" = closed ]; then
        render reopen "$tmp/group.json" >"$tmp/body.md"
        if gh_write issue reopen "$number" --repo "$repo" &&
          gh_write issue comment "$number" --repo "$repo" --body-file "$tmp/body.md"; then
          gh_write issue edit "$number" --repo "$repo" --add-label agent-ready || true
          echo "- #$number \`$key\` ($platforms_csv): failed again, reopened"
        else
          echo "- #$number \`$key\` ($platforms_csv): could not reopen or comment; see the report job log"
        fi
      else
        render comment "$tmp/group.json" >"$tmp/body.md"
        if gh_write issue comment "$number" --repo "$repo" --body-file "$tmp/body.md"; then
          echo "- #$number \`$key\` ($platforms_csv): failed again, commented"
        else
          echo "- #$number \`$key\` ($platforms_csv): could not comment; see the report job log"
        fi
      fi
      continue
    fi
    golden=false
    [[ "$key" == golden:* ]] && golden=true
    if [ "$golden" = true ] && [ "$created_golden" -ge "$max_golden" ]; then
      echo "- \`$key\` ($platforms_csv): not filed, over the limit of $max_golden new golden test file issues per run"
      continue
    fi
    if [ "$golden" = false ] && [ "$created" -ge "$max_new" ]; then
      echo "- \`$key\` ($platforms_csv): not filed, over the limit of $max_new new issues per run"
      continue
    fi
    if [ "$created" -eq 0 ] && [ "$created_golden" -eq 0 ]; then
      gh label create "$label" --repo "$repo" --color B60205 \
        --description "A nightly E2E job failed (e2e.yml, #529)" >/dev/null 2>&1 || true
    fi
    render new "$tmp/group.json" >"$tmp/body.md"
    if gh_write issue create --repo "$repo" --title "$(render title "$tmp/group.json")" \
      --label agent-ready --label "$label" --label area:infra --body-file "$tmp/body.md"; then
      if [ "$golden" = true ]; then
        created_golden=$((created_golden + 1))
      else
        created=$((created + 1))
      fi
      url="$(tail -n 1 "$tmp/gh.out")"
      echo "- #${url##*/} \`$key\` ($platforms_csv): new issue"
    else
      echo "- \`$key\` ($platforms_csv): could not open the issue; see the report job log"
    fi
  done 3<"$tmp/groups.jsonl"

  # Open per-test issues whose test passed: its key did not fail and its suite
  # produced a parsed result on some platform (a job key: the platform has a
  # summary.txt). Comment only; the fix PR closes the issue.
  jq -r --slurpfile r "$tmp/result.json" "$jq_header"'
    ($r[0].failures | map(.key)) as $failing
    | ($r[0].ran) as $ran
    | .[] | select(.state == "open")
    | test_key as $key
    | select($key != null and ($failing | index([$key]) | not))
    | (suite_key
        // (if ($key | startswith("suite:")) then $key | ltrimstr("suite:") else null end)) as $suite
    | (if ($key | startswith("job:")) then
         [$ran[] | select(.platform == ($key | ltrimstr("job:"))) | .platform]
       elif $suite == null then []
       else [$ran[] | select(.suite == $suite and .parsed) | .platform] end | unique) as $on
    | select(($on | length) > 0)
    | "\(.number)\t\($key)\t\($on | join(", "))"' "$tmp/issues.json" >"$tmp/passed.tsv"

  local pkey pon
  while IFS=$'\t' read -r -u 3 number pkey pon; do
    if already_reported "$number" "$pkey"; then
      echo "- #$number \`$pkey\` ($pon): already reported for this run"
      continue
    fi
    printf '%s\n`%s` passed in nightly run %s (commit `%s`) on %s. Leaving this issue open: the fix PR closes it, and a flaky test can pass by itself.\n' \
      "$(run_marker "$pkey")" "$pkey" "$run_url" "${head:0:7}" "$pon" >"$tmp/body.md"
    if gh_write issue comment "$number" --repo "$repo" --body-file "$tmp/body.md"; then
      echo "- #$number \`$pkey\` ($pon): passed in this run"
    else
      echo "- #$number \`$pkey\` ($pon): passed, could not comment; see the report job log"
    fi
  done 3<"$tmp/passed.tsv"

  [ "$write_failed" -eq 0 ] || exit 1
}

case "${1:-}" in
  parse)
    shift
    cmd_parse "$@"
    ;;
  file) cmd_file ;;
  *) usage ;;
esac
