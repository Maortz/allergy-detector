#!/usr/bin/env bash
# Promote `blocked` issues whose blockers are all done: swap the `blocked`
# label for `agent-ready` and comment which blockers closed.
#
# An issue lists its blockers on one line, e.g.
#   Part of #425 · Blocked by #426, #427, #428
# A blocker is done when it is an issue closed as completed, or a merged PR.
# Issues closed as "not planned" and closed-unmerged PRs do NOT count: such an
# issue is reported, not promoted, because its plan needs a human look.
#
# Skipped: issues labelled needs-human-decision, and issues with no
# "Blocked by" line (nothing to evaluate automatically).
#
# Usage: scripts/pipeline/promote-unblocked.sh [--dry-run]
set -euo pipefail

repo=${PIPELINE_REPO:-Maortz/allergy-detector}
dry_run=0
case "${1:-}" in
    "") ;;
    --dry-run) dry_run=1 ;;
    *) echo "usage: $0 [--dry-run]" >&2; exit 2 ;;
esac

issues=$(gh issue list --repo "$repo" --state open --label blocked --limit 200 \
    --json number,body,labels)
count=$(jq 'length' <<<"$issues")
promoted=0

# Prints "done", "open" or "dropped" for issue or PR number $1.
blocker_state() {
    gh api "repos/$repo/issues/$1" --jq '
        if .pull_request then
            (if .pull_request.merged_at then "done"
             elif .state == "closed" then "dropped" else "open" end)
        elif .state == "open" then "open"
        elif .state_reason == "not_planned" then "dropped"
        else "done" end'
}

for ((i = 0; i < count; i++)); do
    n=$(jq -r ".[$i].number" <<<"$issues")
    if jq -e ".[$i].labels | map(.name) | index(\"needs-human-decision\")" \
        <<<"$issues" >/dev/null; then
        echo "#$n: skipped (needs-human-decision)"
        continue
    fi

    # Only the issue-writer forms count: "Blocked by …" at the start of a line
    # or after a "·" separator ("Part of #425 · Blocked by #426"). Keep just
    # the text after the phrase, so the epic reference is never a blocker.
    blockers=$(jq -r ".[$i].body // \"\"" <<<"$issues" \
        | grep -i -m1 -o -E '(^|·)[[:space:]]*(\*\*)?blocked by.*' \
        | sed -E 's/^.*[Bb][Ll][Oo][Cc][Kk][Ee][Dd] [Bb][Yy]//' \
        | grep -o -E '#[0-9]+' \
        | tr -d '#' || true)
    if [ -z "$blockers" ]; then
        echo "#$n: skipped (no 'Blocked by' line)"
        continue
    fi

    open=()
    dropped=()
    # Only an explicit "done" counts as done: a failed lookup (rate limit,
    # network, 404) or an unexpected value skips the issue, never promotes it.
    for b in $blockers; do
        if ! state=$(blocker_state "$b"); then
            echo "#$n: skipped (lookup of #$b failed)"
            continue 2
        fi
        case "$state" in
            done) ;;
            open) open+=("#$b") ;;
            dropped) dropped+=("#$b") ;;
            *)
                echo "#$n: skipped (unexpected state '$state' for #$b)"
                continue 2
                ;;
        esac
    done

    if [ ${#dropped[@]} -gt 0 ]; then
        echo "#$n: NEEDS HUMAN (blocker closed without completing: ${dropped[*]})"
        continue
    fi
    if [ ${#open[@]} -gt 0 ]; then
        echo "#$n: still blocked by ${open[*]}"
        continue
    fi

    list=$(sed -E 's/([0-9]+)/#\1/g' <<<"$blockers" | paste -sd, - | sed 's/,/, /g')
    if [ "$dry_run" -eq 1 ]; then
        echo "#$n: would promote (blockers done: $list)"
        continue
    fi
    gh issue edit "$n" --repo "$repo" --add-label agent-ready --remove-label blocked >/dev/null
    gh issue comment "$n" --repo "$repo" \
        --body "Unblocked automatically: every blocker is done ($list). Labelled \`agent-ready\`." >/dev/null
    echo "#$n: promoted (blockers done: $list)"
    promoted=$((promoted + 1))
done

echo "promoted=$promoted"
