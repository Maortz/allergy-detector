---
name: claim-issue
description: >
  Use when a parallel agent needs to atomically claim one agent-ready GitHub
  issue in Maortz/allergy-detector before starting implementation, to prevent
  two agents from picking the same issue. Triggers on "claim an issue",
  "pick and claim issue", or at the start of any parallel issue-implementer run.
---

# Claim Issue

## Overview

Adds an `agent-in-progress` label to one unclaimed `agent-ready` issue, acting as a soft lock before implementation starts. Because GitHub has no atomic test-and-set, this is a best-effort claim: add the label immediately, then re-read to verify no collision.

## Steps

### C1 — Ensure label exists (once per session)

```bash
gh label list --repo Maortz/allergy-detector | grep agent-in-progress \
  || gh label create agent-in-progress \
       --repo Maortz/allergy-detector \
       --description "Being implemented by an agent right now" \
       --color "E4E669"
```

### C2 — List available issues

```bash
gh issue list \
  --repo Maortz/allergy-detector \
  --state open \
  --label agent-ready \
  --json number,title,labels,url
```

**Filter out** any issue whose `labels` array contains `agent-in-progress`, `blocked`, or `needs-human-decision` (an earlier agent stopped on a question only the maintainer can answer; it becomes claimable again when the maintainer removes the label).

Also skip any issue with an open PR:
```bash
gh pr list --repo Maortz/allergy-detector --state open --search "issue-<N>"
```

**Priority order** (same as issue-implementer). Three CI tiers come first, in the maintainer's order (2026-12-22), above every other issue. Match on the title prefix and labels only, never on free text in the title or body:

- **Tier 1, E2E failure-filing automation:** title starts with `[ci]` AND the issue carries the label `nightly-e2e-failure` (e.g. #586).
- **Tier 2, failing E2E tests:** title starts with `[e2e]` AND the issue carries the label `nightly-e2e-failure` (e.g. #587, #588).
- **Tier 3, other CI bug fixes:** title starts with `[ci]` without that label, including the `[ci]` issue the pipeline files for a red master job (agent-pipeline, "CI first").

Within a CI tier: lowest issue number first. An `[e2e]` title WITHOUT the `nightly-e2e-failure` label (a product question such as #506, a coverage task such as #497) is not a CI tier.

- **Tier 4, release blockers (maintainer, 2026-12-25):** the issue carries the label `release:blocker`. These come after the CI tiers and before every other issue (`release:internal`, `release:nice-to-have`, `release:post-launch` or no release label).

Within tier 4, and then within all remaining issues, rank by:

1. `phase:2-fix` > `phase:3-build` > `phase:4-verify`
2. `effort:S` > `effort:M` > `effort:L`
3. Tiebreak: lowest issue number

The tiers never override the filters above: a CI issue or a release blocker still needs `agent-ready`, no `agent-in-progress`/`blocked`/`needs-human-decision`, no open PR, and must not be in the caller's `attempted` set. The `nightly-e2e-failure` label alone makes nothing claimable (the nightly tracker issue carries it without `agent-ready`).

Nothing qualifies → output `NONE` and stop.

### C3 — Claim

```bash
gh issue edit <N> \
  --repo Maortz/allergy-detector \
  --add-label agent-in-progress
```

### C4 — Verify claim (collision detection)

Wait ~3 seconds, then re-read:
```bash
gh issue view <N> --repo Maortz/allergy-detector --json labels
```

The label should appear. If the issue somehow disappeared from `agent-ready` (another agent removed it) → go back to C2 and pick the next candidate.

### C5 — Return

Output exactly:
```
CLAIMED <N> <url>
```

or if nothing available:
```
NONE
```

## Release the claim

Remove the label when implementation ends (success or failure):

```bash
gh issue edit <N> \
  --repo Maortz/allergy-detector \
  --remove-label agent-in-progress
```

- **PR opened** → remove `agent-in-progress` (issue stays `agent-ready` until PR merges)
- **STOPPED / FAILED** → remove `agent-in-progress` (another agent can retry)

## Common Mistakes

| Mistake | Fix |
|---------|-----|
| Skipping C4 (verify) | Always re-read; collision is silent without it |
| Not releasing on failure | Always release in the STOPPED/FAILED path or the issue is stuck |
| Racing before label exists | C1 is idempotent — always run it |
