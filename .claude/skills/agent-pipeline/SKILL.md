---
name: agent-pipeline
description: >
  Use when running the full autonomous development pipeline on the allergy-detector
  repo in an endless loop: unblock issues whose blockers closed, implement issues,
  review PRs, address review comments, then merge-verdict (re-trigger CI, auto-merge
  PRs that stayed ready through the quiet window) — in that order, each drained to
  completion before moving to the next. Triggers on /agent-pipeline, "run full
  pipeline", "run all orchestrators", or when invoked from the cron watchdog. Loops
  forever, waiting for a repo change between cycles.
---

# Agent Pipeline

## Overview

Endless pipeline loop. Each stage runs until it has nothing left to do, then the next stage starts. After all stages are drained, block on `scripts/pipeline/wait-for-change.sh` until the repo changes (or a heartbeat timeout), then restart from stage 0.

**Stage order:** unblock → implement → review → address comments → merge-verdict (incl. auto-merge)

Runs as a persistent window in the tmux `claude` session. Cron is a watchdog only — if the window dies, cron recreates it within the hour. `flock` prevents duplicate instances.

---

## Pipeline Loop

```
loop forever:
  stage 0: scripts/pipeline/promote-unblocked.sh  (blocked → agent-ready when blockers are done)
  stage 1: drain issue-implementer
  stage 2: drain review-orchestrator
  stage 3: drain review-response-orchestrator
  stage 4: merge-verdict (audit gates, re-trigger CI, auto-merge at most one PR)
  wait:    scripts/pipeline/wait-for-change.sh  (exits on change or heartbeat)
```

**Skip stages with nothing to do.** Before dispatching stages 1–4, take one cheap look: open PRs (`gh pr list --json number,headRefOid,mergeable,isDraft`) and open `agent-ready` issues. Dispatch stage 1 only if an `agent-ready` issue without `needs-human-decision` has no open PR; stages 2–4 only if a non-draft PR is open. Dispatching an agent that finds nothing costs a full agent start-up.

**CI first.** In the same look, check for CI work:

1. **Master CI, decided per JOB, never by the run's `conclusion`.** GitHub marks a whole run `failure` when any job did not succeed, a cancelled runner flake included (e.g. run 51165179108: both Android and web jobs `success`, `Build iOS (no codesign)` `cancelled`, run `failure`). List the latest completed runs with `gh run list --repo Maortz/allergy-detector --branch master --workflow ci.yml --status completed --limit 5 --json databaseId,headSha,url`, then read the newest one's jobs with `gh run view <id> --repo Maortz/allergy-detector --json jobs --jq '[.jobs[] | {name, conclusion}]'`.
   - **Red:** some job has conclusion `failure`. Only this counts as a red master.
   - **Runner flake:** the only non-`success` jobs are `cancelled` (or `timed_out`, treated the same: a runner problem, not a test failure). File nothing and do not dispatch stage 1 for it. Put one line in the cycle summary for the maintainer (run URL, job, conclusion): the iOS check still gates and needs a re-run, but the pipeline cannot push to master or re-run a master workflow. To decide red or green, skip such a run and read the next older run in the list whose jobs all concluded `success` or `failure`. If every listed run is a flake (no cleanly finished run to read), master is unknown: do not file anything, do not force stage 1, and report it to the maintainer once in the cycle summary (not again on later cycles while nothing newer finishes).
   - **Red master, file once per failing job.** The marker is `<!-- master-ci-red:<run id>:<marker name> -->`, where `<marker name>` is the job name exactly as `gh run view` prints it with each newline and each `--` replaced by `_` (the same replacement on both sides of every marker comparison; the issue title keeps the real job name). Before filing, search open AND recently closed issues: `gh issue list --repo Maortz/allergy-detector --state all --search "\"master CI red\" in:title" --limit 50 --json number,state,closedAt,title,body`, and treat a failing job as tracked when an issue's body has that exact marker (this run id and this job) as its FIRST line (trailing whitespace or CRLF tolerated; a marker quoted anywhere else in a body, or for another job of the same run, does not count) and the issue is open or was closed in the last 24 h, or when an OPEN issue is titled `[ci] master CI red: <failing job name>` (a newer run failing the same job is the same bug). Tracked → file nothing for that job. Otherwise file one issue for it, so two failing jobs of one run each get their own: title `[ci] master CI red: <job name>`, labels `agent-ready`, `area:infra`, `phase:2-fix` and an `effort:` label (issue-writer default for CI failures), and a body whose FIRST line is that marker, followed by the job name, run URL, head SHA and a short excerpt of `gh run view <id> --repo Maortz/allergy-detector --log-failed`.
2. **Claimable CI issue.** An open issue in one of the claim-issue C2 CI tiers that claim-issue could pick now: `agent-ready`, not `needs-human-decision`, not `blocked`, not `agent-in-progress`, and no open PR for it.

CI work forces a stage 1 dispatch, whatever work stages 2–4 have, only when (2) holds, counting an issue just filed in (1); otherwise the skip rule above decides stage 1 as usual. A red master whose tracking issue is not claimable (escalated, blocked, claimed, or its fix PR is already open) does not force stage 1: mention it in the cycle summary instead of spending an agent start-up on it every cycle.

### Stage 0 — Unblock issues

Run `scripts/pipeline/promote-unblocked.sh` (one command, no agent). It swaps `blocked` for `agent-ready` on every open issue whose `Blocked by #…` line lists only done blockers (issues closed as completed, merged PRs), and comments which blockers closed. It never touches `needs-human-decision` issues or issues without a `Blocked by` line, and it reports — does not promote — an issue whose blocker was closed as not planned. Copy any `NEEDS HUMAN` line into the cycle summary.

The maintainer approved this rule (2026-12-10): a `blocked` epic sub-issue whose blockers are all done may be made `agent-ready` without asking.

### Stage 1 — Implement issues

The implementer drains the CI tiers before feature and visual issues, in the maintainer's order (2026-12-22, claim-issue C2): (1) automation that files failed E2E tests (`[ci]` title + `nightly-e2e-failure` label), (2) failing E2E tests (`[e2e]` title + `nightly-e2e-failure` label), (3) other CI bug fixes (`[ci]` title without that label, red-master issues included), then (4) issues labelled `release:blocker` (maintainer, 2026-12-25), then everything else. An `[e2e]` title without the label is not a CI issue. Tier 4 sets the order only: unlike a claimable CI issue, it does not force a stage 1 dispatch.

Dispatch a **fresh general-purpose (opus) agent** with this brief:
> You are running the `issue-implementer` skill in Maortz/allergy-detector. Read `.claude/skills/issue-implementer/SKILL.md`. Execute it in **single-pass mode**: run the orchestrator loop (O1→O4) picking and implementing issues one at a time until O2 finds nothing qualifying. Then STOP — do NOT loop back. The outer pipeline handles cycling. Return exactly: `DONE` (nothing left), `STOPPED <reason>`, or `FAILED <reason>` as your last line.

On `FAILED`: log, proceed to stage 2.

### Stage 2 — Review PRs

Dispatch a **fresh general-purpose (sonnet) agent** with this brief:
> You are running the `review-orchestrator` skill in Maortz/allergy-detector. Read `.claude/skills/review-orchestrator/SKILL.md`. Execute it in **single-pass mode**: dispatch reviewer agents for every currently-open PR that lacks an up-to-date `<!-- staff-review:<HEAD_SHA> -->` marker. Once all open PRs are covered, STOP — do NOT loop back to check for new PRs. The outer pipeline handles cycling. Return `DONE`, `STOPPED <reason>`, or `FAILED <reason>` as your last line.

On `FAILED` twice in a row: log, proceed to stage 3.

### Stage 3 — Address review comments

Dispatch a **fresh general-purpose (opus) agent** with this brief:
> You are running the `review-response-orchestrator` skill in Maortz/allergy-detector. Read `.claude/skills/review-response-orchestrator/SKILL.md`. Execute it in **single-pass mode**: run the orchestrator loop (O1→O4) walking the whole open-PR backlog from the lowest number upward — a per-PR `BLOCKED_NEEDS_DECISION`/`STOPPED`/`FAILED` skips that PR and continues to the next; only a global fault halts. Continue until O2 finds nothing qualifying. Then STOP — do NOT loop back. The outer pipeline handles cycling. End your output with the **blocked report** (every PR returning `BLOCKED_NEEDS_DECISION` + reason), then `DONE` (nothing left), `STOPPED <reason>`, or `FAILED <reason>` as your last line.

On `FAILED`: log, continue to stage 4. **Surface the blocked report** (PRs labeled `needs-human-decision`) to the maintainer in the cycle summary.

### Stage 4 — Merge verdict (CI re-trigger + auto-merge)

Dispatch a **fresh general-purpose (sonnet) agent** with this brief:
> You are running the `merge-verdict` skill in Maortz/allergy-detector. Read `.claude/skills/merge-verdict/SKILL.md`. Execute it **once** over all currently-open non-draft PRs: audit the review and conflict gates, re-run the failed or cancelled CI jobs (`gh run rerun --failed` or `--job <id>`, current head's run only; an empty commit only when no re-run is possible) on review-passing PRs lacking a green run on their current head, post verdict comments, then run Phase D (auto-merge): merge **at most one** PR, and only one that meets every Phase D condition, including the quiet window. Never approve or request-changes, never merge outside Phase D. This is a single pass — do NOT loop. The outer pipeline handles cycling. Return exactly: `DONE`, `STOPPED <reason>`, or `FAILED <reason>` as your last line, preceded by `MERGED #<n>` if Phase D merged a PR.

On `FAILED`: log, continue to the wait. After a `MERGED #<n>`, the next cycle's stage 0 may unblock issues and stage 3 resolves conflicts the merge caused in the other open PRs.

### Wait for change + pause check

After all stages complete (or are skipped), run the watcher **in the background** and act only when it exits:

```
scripts/pipeline/wait-for-change.sh --interval 300 --max <MAX>
```

- `MAX` = **2100** (35 min, `QUIET_MINUTES` + 5) when a PR is READY and waiting out the Phase D quiet window, so the merge happens soon after the window ends; otherwise **14400** (4 h heartbeat).
- It polls every 5 minutes with three `gh` calls and prints `changed` or `timeout`. Either way, start the next cycle at stage 0.
- It honours the pause gate itself: while `/tmp/cron-paused` exists it never exits and prints `paused — waiting...` every 5 minutes. A change made during the pause is picked up as soon as the file is removed.

Rationale: the cycle starts within 5 minutes of a merge, push, review, CI result or new `agent-ready` issue, and costs no model turns while nothing happens. The heartbeat catches anything the watcher does not track, such as the end of the quiet window.

**Report only on change.** When a cycle did nothing (every stage skipped or found no work), do not message the maintainer; just start the watcher again. When something happened, summarise what changed and what still needs the maintainer.

---

## Failure handling

| Situation | Action |
|-----------|--------|
| Stage 0 script fails | Log, continue to stage 1 |
| Stage 1 FAILED | Log, continue to stage 2 |
| Stage 2 FAILED ×2 consecutive | Log, continue to stage 3 |
| Stage 3 FAILED | Log, continue to stage 4 |
| Stage 4 FAILED | Log, continue to the wait |
| Any stage STOPPED | Normal — move to next stage |
| 5+ consecutive full-cycle failures | STOP and report — something systemic is broken |
