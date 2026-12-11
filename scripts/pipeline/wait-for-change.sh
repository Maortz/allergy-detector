#!/usr/bin/env bash
# Block until the pipeline has something new to look at, so the outer loop
# wakes on change instead of on a fixed timer. Polls GitHub cheaply (three
# gh calls) and costs no model tokens while it waits.
#
# Watches: open PRs (head, mergeability, draft flag, last update, CI check
# results), open agent-ready issues (labels, last update), and the master head
# (a merge also closes issues, which may unblock others).
#
# Prints one line and exits 0:
#   changed     the state differs from when the script started
#   timeout     --max seconds passed with no change (heartbeat; the caller
#               uses it for time-based work such as the auto-merge quiet window)
# Never exits while the pause file exists; prints "paused — waiting..." instead.
#
# Usage: scripts/pipeline/wait-for-change.sh [--interval SECS] [--max SECS]
#   defaults: --interval 300 (5 min), --max 14400 (4 h)
set -euo pipefail

repo=${PIPELINE_REPO:-Maortz/allergy-detector}
pause_file=${PIPELINE_PAUSE_FILE:-/tmp/cron-paused}
interval=300
max=14400

while [ $# -gt 0 ]; do
    case "$1" in
        --interval) interval=$2; shift 2 ;;
        --max) max=$2; shift 2 ;;
        *) echo "usage: $0 [--interval SECS] [--max SECS]" >&2; exit 2 ;;
    esac
done
for v in "$interval" "$max"; do
    if ! [[ "$v" =~ ^[0-9]+$ ]] || [ "$v" -eq 0 ]; then
        echo "wait-for-change: --interval and --max must be positive integers" >&2
        exit 2
    fi
done

# Each call carries its own `|| return 1`: set -e is off inside the `if`/`until`
# conditions that call this, so a failed first call would otherwise be masked.
snapshot() {
    gh pr list --repo "$repo" --state open --limit 100 \
        --json number,headRefOid,mergeable,isDraft,updatedAt,statusCheckRollup \
        --jq '[.[] | {n: .number, h: .headRefOid, m: .mergeable, d: .isDraft,
               u: .updatedAt,
               c: ([.statusCheckRollup[]? | (.conclusion // .status // .state // "")] | sort)}]
              | sort_by(.n)' || return 1
    # Labels and updatedAt too: a maintainer reply or a removed
    # needs-human-decision label on an agent-ready issue makes it workable.
    gh issue list --repo "$repo" --state open --label agent-ready --limit 100 \
        --json number,labels,updatedAt \
        --jq '[.[] | {n: .number, u: .updatedAt, l: ([.labels[].name] | sort)}] | sort_by(.n)' || return 1
    gh api "repos/$repo/commits/master" --jq .sha || return 1
}

# A transient gh/network failure must not look like a change: retry the
# baseline, and skip a failed poll instead of comparing it.
until baseline=$(snapshot); do
    sleep "$interval"
done

start=$SECONDS
while true; do
    sleep "$interval"
    if [ -e "$pause_file" ]; then
        echo "paused — waiting..."
        continue
    fi
    if current=$(snapshot) && [ "$current" != "$baseline" ]; then
        echo "changed"
        exit 0
    fi
    if [ $((SECONDS - start)) -ge "$max" ]; then
        echo "timeout"
        exit 0
    fi
done
