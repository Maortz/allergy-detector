---
name: merge-verdict
description: >
  Use when checking which open PRs in the allergy-detector repo are ready to
  merge. Triggers on /merge-verdict, "which PRs are ready to merge", "check
  merge readiness", "give merge verdict", or when asked to audit open PRs for
  merge eligibility. First audits the review gate (reviewed + threads resolved)
  for every PR; then, for review-passing PRs lacking a green CI run, re-runs the
  failed or cancelled CI jobs (an empty commit only when no re-run is possible);
  finally auto-merges at most one pipeline PR that has stayed READY through a
  30-minute quiet window. Never approves.
---

# Merge Verdict

## Overview

Three phases:

1. **Audit the review gate** for every open PR (read-only).
2. **Re-trigger CI** for PRs that pass review but have no current green CI run.
   Preferred: `gh run rerun <run id> --failed` (or `--job <job id>` for one job)
   re-runs only the failed or cancelled jobs of the run on the current head. It adds no commit, so the head
   SHA, the review marker and a READY marker all stay valid. Fallback only when
   no re-run is possible (no run exists on the current head, or the re-run is
   refused): push an empty commit to the PR branch to fire a new run.
3. **Auto-merge (Phase D)** at most one PR per pass, only when it meets every
   condition in step 6, including the quiet window.

Never approve or request-changes, and never merge outside Phase D. The only
writes this skill performs are: verdict comments on PRs, CI re-runs, empty
commits on PR branches (fallback only), and the single Phase D squash-merge.

## Gates

A PR passes the **review gate** when BOTH:

| Gate | Check |
|------|-------|
| **Reviewed** | At least one completed review exists (not just comments) |
| **Comments clean** | No unresolved **blocking** review threads — use GraphQL `reviewThreads { isResolved, comments }`, not REST (REST misses resolution state) |

**Blocking thread definition (shared across skills).** A review thread is
**blocking** when it is unresolved AND its first comment's body begins with
`🔴` (blocker), `🟠` (major), `🟡` (minor), or `🟢` (nit). ALL unresolved
severity threads must be resolved before merge. Only `ported to #N` spinoff
notes and "this revision is clean" confirmations are **non-blocking**. This
matches the severity prefixes the review-orchestrator posts (`🔴 blocker · 🟠 major · 🟡 minor · 🟢 nit`).

A PR also passes the **conflict gate** only when it has **no merge conflicts** —
GitHub's `mergeable` field is `MERGEABLE`, not `CONFLICTING`. A `CONFLICTING` PR
cannot be merged and re-triggering CI on it is pointless: it must be rebased /
have master merged in first (the review-response loop does that, not this skill).
`mergeable` may be `UNKNOWN` while GitHub is still computing it — treat `UNKNOWN`
as "not yet a CI candidate this pass", post an `⏳` verdict (see Step 5), and
re-check next cycle.

A PR is **READY TO MERGE** when it passes the review gate AND the conflict gate
AND has a green CI run on its current head SHA. CI is **green** when every
required check (the three CI jobs listed below) is `SUCCESS`/`NEUTRAL` on the
current `headRefOid`. A PR with no run, a stale run (run SHA ≠ current head), a failed
run, or a pending run is **not green** and (if it also passes review + conflict
gates) is a candidate for re-trigger.

**When `SKIPPED` counts as green.** `ci.yml` skips required jobs on purpose in two
cases. Both need `Detect code changes` in the same run to be `SUCCESS`:

- **Docs-only change:** all three jobs are `SKIPPED`. Always green.
- **iOS pause** (maintainer, 2026-12-25: the first release is Android only): only
  `Build iOS (no codesign)` is `SKIPPED`, the web and APK jobs ran. Green only while
  the current time (`date -u`) is before **2026-12-30T00:00:00Z**. From then on it is
  **not green**, whenever the run was made: the PR was never built for iOS. It is a
  re-trigger candidate, see "iOS skip left over from the pause" in Step C1.

Any other `SKIPPED` required job is not green. After the pause `ci.yml` builds iOS
on PRs again by itself; pushes to master build iOS the whole time.

## The CI workflow

- Gating workflow: **CI** (`.github/workflows/ci.yml`), always enabled (repo is public, GitHub-hosted runners). **All three jobs are required checks:** `Analyze, Test & Build (web)`, `Build debug APK`, and `Build iOS (no codesign)`. The iOS job builds on every code push to master, and on PRs again from 2026-12-30T00:00:00Z; until then its `SKIPPED` on a PR is green (see Gates). When it does run on a PR, it gates like the other two.
- Triggers on `pull_request`/`push` to `master` — no `workflow_dispatch`. A completed run on the current head can be re-run with `gh run rerun <run id> --failed` or `--job <job id>` (the maintainer gave the token the Actions read-and-write permission on 2026-12-23; a re-run works and creates attempt 2 of the same run). Only a head with no run at all needs a new commit (`synchronize` event); Phase C pushes an empty commit as the fallback.
- **iOS `CANCELLED` ≠ iOS `FAILURE`.** macOS runners are capacity-constrained; when none is acquired the iOS job is cancelled with no steps run (check-run annotation: "The job was not acquired by Runner of type hosted even after multiple attempts"). Treat that as an infra flake: the PR is a **re-trigger candidate**, never READY and never NOT READY for code reasons. An iOS `FAILURE` (a step actually failed) is a real code problem: NOT READY.

## Steps

### 1 — List open PRs

```
gh pr list --repo Maortz/allergy-detector --state open --draft=false \
  --json number,title,url,headRefName,headRefOid,reviewDecision,statusCheckRollup,mergeable
```

### 2 — Phase A: evaluate the review gate per PR

```bash
# Review decision
gh pr view <n> --json reviews,reviewDecision

# Unresolved threads — REST misses isResolved; use GraphQL.
# Fetch ALL comments per thread so replies/reasoning can be read:
gh api graphql -f query='
  query($owner:String!,$repo:String!,$number:Int!){
    repository(owner:$owner,name:$repo){
      pullRequest(number:$number){
        reviewThreads(first:50){
          nodes{ isResolved comments(first:10){ nodes{ body author { login } } } }
        }
      }
    }
  }' -f owner=Maortz -f repo=allergy-detector -F number=<n>

# Also fetch general (issue-level) PR comments — these carry prior verdicts,
# maintainer hold notes, and agent round-summaries:
gh api repos/Maortz/allergy-detector/issues/<n>/comments
```

A thread counts as **blocking** when `isResolved == false` AND its first
comment's body starts with `🔴`, `🟠`, `🟡`, or `🟢` (see the shared definition above).

When reading a 🟠/🔴 unresolved thread, also read subsequent replies in that
thread: if the agent has replied with a clear technical justification for not
making the change (e.g. "column does not exist in schema, ported to #N"),
treat the thread as **address-responded** and note it in the verdict as
"pending reviewer resolution" rather than "unaddressed feedback" — the PR
still does not pass the review gate until the reviewer resolves the thread,
but the verdict message should explain the state accurately.

**Passes review gate** when:
- `reviewDecision` is `APPROVED`, or at least one review with state `APPROVED`
  or `COMMENTED` exists (i.e. not zero reviews), AND
- Zero unresolved **blocking** `reviewThreads` nodes (only `ported to #N` / "clean"
  threads are ignored; unresolved 🟢/🟡 threads ARE blocking).

**Skip `needs-human-decision` PRs:** if a PR carries the `needs-human-decision` label, skip it entirely — do not audit, do not post a verdict, do not re-trigger CI.

**Explicit hold via general comment:** if a general comment from the maintainer
(author = `Maortz`) contains the phrase `hold:` or `do not merge`, treat the PR
as NOT READY regardless of other gates and include the hold reason in the verdict.

PRs that fail the review gate are **NOT READY** — record the failing reason and
do nothing else to them. They are never candidates for CI re-trigger.

### 3 — Phase B: find review-passers with no green CI

First apply the **conflict gate**. Read `mergeable` from step 1 (or
`gh pr view <n> --json mergeable`):
- `CONFLICTING` → **NOT READY (conflicts)**. Record it and do nothing else — it
  is never a CI re-trigger candidate (CI can't help a conflicted branch; it needs
  master merged in first). Re-triggering would also waste a CI run.
- `UNKNOWN` → GitHub is still computing mergeability. Skip as a candidate this
  pass and re-check next cycle.
- `MERGEABLE` → eligible to continue.

For each PR that passes BOTH the review gate and the conflict gate, check CI on
the current head SHA:

```bash
gh pr checks <n>   # or read statusCheckRollup from step 1
```

A PR is a **re-trigger candidate** when it passed the review gate AND the
conflict gate (`mergeable == MERGEABLE`) AND the CI on the current `headRefOid`
has **finished** without being green as defined under Gates: a completed run with a
failed or cancelled required job, an iOS skip left over from the pause, or no run
at all for the current head (stale run on an older SHA only). A job whose
`SKIPPED` counts as green does not make a PR a candidate. A run that is still `queued`, `in_progress` or
`pending` is **not** a candidate: leave it alone and re-check next pass (the
workflow has `cancel-in-progress: true`, so pushing a commit while a run is
about to finish would cancel it).

If there are **zero** candidates, skip Phase C entirely — do not touch the
workflow.

### 4 — Phase C: re-trigger CI

Only run this when Phase B found ≥1 candidate. Never re-trigger a run that is
still `queued` or `in_progress` (wait for it); only a **completed** run can be
re-run.

**Step C1 — re-run (preferred).** Find the run on the current head and re-run
only its failed or cancelled jobs. No commit is created, so `headRefOid`, the
review marker and any READY marker stay valid and no re-review is needed:

```bash
SHA=$(gh pr view <n> --repo Maortz/allergy-detector --json headRefOid -q .headRefOid)
# all CI runs for exactly this head SHA, newest first
gh run list --repo Maortz/allergy-detector --workflow CI --commit $SHA --json databaseId,status,conclusion
# the newest COMPLETED one (the command prints an EMPTY line when there is none)
RUN=$(gh run list --repo Maortz/allergy-detector --workflow CI --commit $SHA \
        --json databaseId,status --jq '[.[] | select(.status=="completed")][0].databaseId // empty')
```

**Guard `$RUN` before using it.** `$RUN` is empty when no completed run exists for
the head, and `gh run rerun` with no id must never be executed (non-interactive it
errors, interactive it opens a run picker). Decide with the list above:
- `$RUN` set → read its jobs and attempt (`gh run view $RUN --json attempt,jobs`),
  then re-run per the bounds below.
- `$RUN` empty and a run for the head is `queued`/`in_progress`/`pending` → **wait**,
  do nothing this pass (not a candidate, and never an empty commit).
- `$RUN` empty and the head has no run at all → Step C2.

**Only ever re-run the run of the PR's CURRENT head.** Never re-run a run of an
older head of the same branch (not even "to test"): all CI runs of a branch share
one concurrency group with `cancel-in-progress: true`, so starting an old run
cancels the current head's queued or running jobs (they show the annotation
"Canceling since a higher priority waiting request ...").

**Bounds, so a flake is retried but never in a loop** (`attempt` is the run's
attempt number from `gh run view`):
- **Flake or code failure?** A job is a **flake candidate** when it is
  `cancelled`, or it failed in an infrastructure step (checkout, Flutter/Java
  setup, `pub get`, a dependency or artifact download, runner lost
  communication, timeout while waiting on the network). A job whose failing step
  is a project step (`flutter analyze`, `flutter test`, `flutter build`, a
  Gradle or Xcode compile) is a **code failure**: not re-run, the PR is
  **NOT READY (CI failed)**. Read the failing step with
  `gh run view $RUN --json jobs --jq '.jobs[] | select(.conclusion=="failure") | {name, steps: [.steps[] | select(.conclusion=="failure") | .name]}'`.
  When unsure, treat it as a code failure.
- **iOS skip left over from the pause** (Gates: iOS `SKIPPED`, web and APK ran, and
  the time is 2026-12-30T00:00:00Z or later): re-run the **whole** run, whatever its
  attempt number, with `gh run rerun $RUN --repo Maortz/allergy-detector` (no
  `--failed`, no `--job`: `--failed` does not re-run skipped jobs, and
  `Detect code changes` must run again to see that the pause is over). iOS then
  builds, so this cannot repeat. Do it before any other rule here, except that a
  **code failure** in the web or APK job still means NOT READY without a re-run.
- Run `attempt == 1` and a flake-candidate job that is NOT the iOS capacity case
  below → `gh run rerun $RUN --repo Maortz/allergy-detector --failed`, but only
  when EVERY non-green job is a flake candidate and no iOS capacity cancellation
  is among them (`--failed` re-runs all failed and cancelled jobs, so it would
  bypass the iOS wait and would also re-run a code failure). Otherwise (a code
  failure or an iOS capacity cancellation sits next to a flake candidate) use the
  mixed case: re-run **one** non-iOS
  flake-candidate job per pass with `--job <job id>` (the first call puts the run
  into a new attempt, and GitHub refuses a re-run on a run that is not completed,
  so a second `--job` call in the same pass would be rejected); the other non-iOS
  jobs are picked up in a later pass, and the iOS job is left to the wait rule.
  A refused re-run is "wait for the next pass", never a reason for an empty commit.
- Run `attempt >= 2` and a flake-candidate job **other than the iOS capacity
  cancellation** is still non-green → do **not** re-run again. This bullet NEVER
  applies to `Build iOS (no codesign)` cancelled with "was not acquired by Runner
  of type hosted": the run's attempt number also rises through concurrency
  cancels and other people's re-runs, so a high attempt there says nothing about
  the job being flaky; that case follows the iOS capacity rule below only (never a
  `CI FLAKY` comment for it). For any other such job, post `⚠️ **CI FLAKY — needs a human look** — <job> is non-green on \`{sha}\` after <N> attempts; not re-running it again.` followed by the marker `<!-- ci-flaky:$RUN:<attempt> -->` (skip if a comment with that marker exists) and leave the PR NOT READY.
  The iOS capacity case has its own bound: it is re-run when the wait rule allows
  it, at most once per pass, and the `CI WAITING` comment is posted once per attempt.

Then confirm the run moved to a new attempt: `gh run view $RUN --json attempt,status`
(attempt 2 or higher, status `queued`/`in_progress`/`pending`). `--failed` re-runs
the failed AND the cancelled jobs (verified 2026-12-23 on a run with cancelled web
and iOS jobs and a green APK job: attempt 2 re-queued web and iOS, APK kept its
result). The green jobs keep their results.

Use C1 for a failed or cancelled job you have reason to believe is a flake,
**except** the iOS capacity cancellation, which follows the wait rule below. Do
not use it to retry a job that failed on a real code error: that PR is **NOT
READY (CI failed)**, post that verdict naming the job and the failing step.

**iOS capacity cancellation: say why, wait, then re-run only that job** (maintainer
instruction, 2026-12-23). When the only non-green job is `Build iOS (no codesign)`
cancelled because no macOS runner was available, do not re-run it straight away:
every instant re-run joins the same queue and is cancelled again. Instead:

1. **Confirm the reason.** Read the job's annotations:
   `gh api repos/Maortz/allergy-detector/check-runs/<iOS job id>/annotations --jq '.[].message'`
   (the iOS job id is `databaseId` in `gh run view $RUN --json jobs`). Match on the
   substring **"was not acquired by Runner of type hosted"**, nothing looser: a
   green macOS job also carries a generic "capacity constraints" notice, and a
   job cancelled by the workflow's `cancel-in-progress` concurrency (a newer push
   superseded the run) carries a different message. Only the "not acquired"
   message is a capacity cancellation. A concurrency cancellation on an old head
   is not a candidate at all (the newest run for the current head is what
   counts); any other cancelled iOS job without that message is treated as an
   ordinary flaky cancelled job under the **Bounds** above (re-run with
   `--job <iOS job id>` only while the run's `attempt == 1`, without the
   15-minute wait; at `attempt >= 2` post the `CI FLAKY` comment instead).
2. **Say so on the PR, once per cancelled attempt.** Post
   `⏳ **CI WAITING (macOS runner capacity)** — \`Build iOS (no codesign)\` was cancelled on \`{sha}\` (run $RUN, attempt <N>): "<annotation>". No macOS runner was available; web and APK are unaffected. Waiting for a free runner, then only the iOS job will be re-run (no new commit).`
   followed by the marker `<!-- ios-capacity:$RUN:<attempt> -->`. Skip the post if a comment with that marker exists.
3. **Wait.** Re-run only when BOTH hold: the cancelled job finished at least 15
   minutes ago (the job's `completedAt` in `gh run view $RUN --json jobs`), and no
   other CI run in the repo has an iOS job `queued` or `in_progress`. Check with
   `gh run list --workflow CI --status queued` and `--status in_progress`, then
   `gh run view <id> --json jobs` for each (a run-level `queued` status can hide
   finished web and APK jobs, so look at the iOS job itself). Otherwise leave it
   for the next pass; a queued iOS job of another PR is a reason to wait, not to
   pile on.
4. **Re-run only that job** (the web and APK results stay):
   `gh run rerun $RUN --repo Maortz/allergy-detector --job <iOS job id>`.
   Confirm with `gh run view $RUN --json attempt,status`, then post the
   `CI RE-RUN` verdict below naming the iOS job.

**Step C2 — empty commit (fallback only).** Use it only when C1 is not possible:
no CI run exists at all for the current head, or `gh run rerun` is refused
(HTTP 403, a token without the Actions permission). A head whose run is merely
`queued`, `in_progress` or `pending` is NOT a C2 case: wait. Push an empty
commit via the Git refs API (no local checkout / working-tree churn). Same tree
→ empty commit. It advances `headRefOid`, so the PR needs a fresh review marker
(a tree-identity re-review is enough) before it can be READY:

```bash
SHA=$(gh pr view <n> --repo Maortz/allergy-detector --json headRefOid -q .headRefOid)
BRANCH=$(gh pr view <n> --repo Maortz/allergy-detector --json headRefName -q .headRefName)
TREE=$(gh api repos/Maortz/allergy-detector/commits/$SHA --jq .commit.tree.sha)
NEW=$(gh api repos/Maortz/allergy-detector/git/commits \
        -f message="ci: re-trigger checks" \
        -f tree=$TREE -f parents[]=$SHA --jq .sha)
gh api -X PATCH repos/Maortz/allergy-detector/git/refs/heads/$BRANCH -f sha=$NEW
```

Do **not** wait for runs to finish. Their green/red result is picked up by a later merge-verdict run.

### 5 — Post a verdict comment on each PR

```
gh pr comment <n> --repo Maortz/allergy-detector --body "<verdict>"
```

Anti-spam: before posting, check the PR's most recent comment — if it already
carries an identical verdict, skip the post.

Verdict bodies:
- `✅ **READY TO MERGE** — reviewed, all threads resolved, no conflicts, CI green.` followed by a new line with the marker `<!-- merge-verdict:READY:<headRefOid> -->`. Phase D reads the marker to time the quiet window, so never omit it.
- `✅ **READY — awaiting maintainer** — <reason>.` followed by the same marker. Use it instead of the plain READY body when the PR passes every gate but Phase D must not merge it (see step 6, condition 5).
- `🔄 **CI RE-RUN** — review passed, no conflicts; the failed/cancelled job(s) on \`{sha}\` (<job names>, e.g. an iOS runner flake) were re-run as attempt <N> with \`gh run rerun\` (\`--failed\` or \`--job <id>\`); no new commit, the head and review stay valid. Not ready until it goes green.` (Step C1.)
- `⏳ **CI WAITING (macOS runner capacity)** — … ` with the marker `<!-- ios-capacity:<run id>:<attempt> -->`: the full text is in Step C1 ("iOS capacity cancellation"). Not ready until the iOS job has been re-run and is green.
- `⚠️ **CI FLAKY — needs a human look** — <job> is non-green on \`{sha}\` after <N> attempts; not re-running it again.` with the marker `<!-- ci-flaky:<run id>:<attempt> -->` (Step C1, Bounds). The PR stays NOT READY.
- `🔄 **CI RE-TRIGGERED** — review passed, no conflicts; CI was missing/stale/failed and could not be re-run, so an empty commit was pushed (new head \`{new sha}\`), fresh run queued. Not ready until it goes green and the new head is re-reviewed.` (Step C2, fallback only.)
- `❌ **NOT READY (CI failed)** — \`<job name>\` failed on \`{sha}\` at step "<step>": <one-line cause>. This is a code or config problem, not a runner flake, so it is not re-run; it needs a fix.`
- `⏳ **NOT READY (mergeability unknown)** — review passed and CI is green on head \`{sha}\`, but GitHub has not yet computed mergeability. Re-check next cycle.`
- `❌ **NOT READY (conflicts)** — branch has merge conflicts with master; rebase or merge master in before CI can run / it can merge.`
- `❌ **NOT READY (review)** — <reason: "no review yet" / "<N> unresolved blocking thread(s): <brief description — include whether agent replied with reasoning or thread is fully unaddressed>">`
- `❌ **NOT READY (hold)** — maintainer hold: <quote the hold comment>.`

### 6 — Phase D: auto-merge (at most one PR per pass)

The maintainer approved auto-merge on 2026-12-10, with a quiet window so they
can step in before a merge. Settings:

- `QUIET_MINUTES = 30` (maintainer, 2026-12-25; it was 60) — how long a PR must
  stay READY, untouched, before it merges. The maintainer may lower it (or set
  it to 0). When it changes, also set the quiet-window `MAX` in
  `.claude/skills/agent-pipeline/SKILL.md` to 5 minutes more, or the pipeline
  wakes up too late to use it.
- Kill switch: if the file `/tmp/automerge-off` exists, skip Phase D entirely
  and say so in the summary. The pause file `/tmp/cron-paused` stops the whole
  pipeline; this one stops only merging.

A PR is an **auto-merge candidate** only when **every** condition holds:

1. It is `✅ READY` in this pass: review gate, conflict gate (`MERGEABLE`) and
   all three required CI jobs `SUCCESS`/`NEUTRAL` (or `SKIPPED` as defined under
   Gates) on the current `headRefOid`.
2. Its head branch starts with `agent/` (the only reliable sign of a pipeline
   PR; `author.login` is always the maintainer). Other PRs are the maintainer's
   to merge.
3. **Quiet window.** The window starts at the later of:
   - the oldest PR comment containing `<!-- merge-verdict:READY:<current headRefOid> -->`
     (a new commit changes the SHA, so it restarts the window), and
   - the newest review, review-thread comment, or PR comment that is not one
     of merge-verdict's own verdicts.

   It must have started at least `QUIET_MINUTES` ago. No such READY comment
   yet (e.g. it is being posted in this very pass) → not a candidate yet.
4. No `needs-human-decision` label, and no maintainer hold comment
   (`hold:` / `do not merge`).
5. **No open question for the maintainer.** Read the PR body and every comment.
   If any of them asks the maintainer to decide or sign off (design sign-off, a
   product or UX trade-off, "maintainer decision", "needs your call", a
   behaviour change flagged for approval) and the maintainer has not answered
   it in a later comment, the PR is not a candidate. Post
   `✅ **READY — awaiting maintainer** — <the question>` (with the marker)
   instead of the plain READY body. When unsure, do not merge.
6. Base branch is `master` and the PR is not a draft.

**Pick one.** If several PRs are candidates, merge only one this pass:
first a PR that does **not** change golden images (`app/test/goldens/images/`),
then the lowest PR number. Golden PRs go last because every UI merge before
them can invalidate their images. After one merge, stop Phase D: the merge can
put conflicts in the other PRs, and the next pipeline cycle resolves them,
re-reviews and re-runs CI before they can merge.

**Merge**, guarding against a head that moved since the audit:

```bash
gh pr merge <n> --repo Maortz/allergy-detector --squash --match-head-commit <headRefOid>
```

Then confirm with `gh pr view <n> --json state --jq .state` that it reads
`MERGED`, and comment on the PR:
`🔀 **AUTO-MERGED** — READY on \`<sha>\` for <minutes> min with no activity; squash-merged by the pipeline.`
If the merge fails (head moved, checks changed, GitHub refused), do not retry
in this pass; record the error in the summary.

### 7 — Print summary

```
PR    | Title                  | Verdict
------|------------------------|--------
#42   | feat: add X            | ✅ READY (review + no conflicts + CI green)
#39   | feat: add Z            | 🔄 CI re-run (pending)
#38   | fix: Y                 | ❌ review: 2 unresolved threads
#36   | feat: add V            | ❌ conflicts: needs rebase
#35   | chore: W               | ❌ review: no review yet
```

Verdict values:
- `🔀 AUTO-MERGED` — Phase D merged it this pass.
- `✅ READY` — passed review + conflict gates and CI already green on head SHA. Add `(quiet window: <N> min left)` or `(awaiting maintainer: <question>)` when Phase D did not merge it.
- `⏳ CI waiting (macOS runner capacity)` — passed review + conflict gates; the
  iOS job was cancelled for lack of a macOS runner, the reason is commented and
  only that job will be re-run once a runner is free.
- `🔄 CI re-run (pending)` — passed review + conflict gates; the failed or
  cancelled job(s) of the run on the current head were re-run (Step C1), no new
  commit.
- `🔄 CI re-triggered (pending)` — passed review + conflict gates, CI was
  missing or could not be re-run, so an empty commit queued a fresh run
  (Step C2, fallback).
- `⏳ mergeability unknown` — review passed, CI green, but `mergeable == UNKNOWN`; re-check next cycle.
- `❌ CI failed: <job>` — a required job failed on a real code or config error; not re-run, needs a fix.
- `⚠️ CI flaky: <job>` — a flake-candidate job is still non-green after a re-run (attempt >= 2); not re-run again, needs a human look. NOT READY. Never used for the macOS-capacity iOS cancellation (that case is `⏳ CI waiting (macOS runner capacity)`, whatever the attempt number).
- `❌ conflicts: needs rebase` — `mergeable == CONFLICTING`; needs master merged in
  before CI runs or it can merge (handled by the review-response loop, not here).
- `❌ review: <reason>` — failed the review gate (one or more unresolved 🔴/🟠/🟡/🟢 threads, or no review yet).
- `❌ hold: <reason>` — explicit maintainer hold comment.

## Constraints

- Never approve, request-changes, or edit application code. Never merge
  except through Phase D, and never more than one PR per pass.
- The only writes allowed: verdict comments on PRs, `gh run rerun --failed` or
  `gh run rerun --job <id>` on candidate PRs' completed runs (a full `gh run rerun`
  only for an iOS skip left over from the pause), empty commits on candidate PR branches (the C2
  fallback only), and the Phase D squash-merge with its comment. Nothing else.
- Prefer the re-run: it leaves `headRefOid` untouched, so the review marker and a
  READY marker stay valid and the quiet window does not restart. Pushing an
  empty commit advances `headRefOid`, invalidates the review marker (a
  tree-identity re-review is then needed) and restarts the quiet window; if
  branch protection has "dismiss stale reviews" enabled this also re-opens the
  review gate next run. That is acceptable for the fallback — the PR simply isn't
  READY until re-reviewed.
- Re-run only completed runs. A run that is `queued` or `in_progress` is left
  alone, and a job that failed on a real code error is never re-run (NOT READY).
