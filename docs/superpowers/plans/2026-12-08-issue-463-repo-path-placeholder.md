# Issue #463: Replace Absolute Local Checkout Paths with `<repo>` Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task, inline in this session (do not spawn sub-agents). Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Remove every absolute home-directory path from committed docs by rewriting the local checkout prefix to `<repo>`, and tell `issue-implementer` agents to write `<repo>` from now on.

**Architecture:** Docs-only change. One `sed` command applies two ordered prefix rewrites to an explicit list of 16 files. A scratchpad Python check proves the diff is exactly those rewrites and nothing else. Two short additions to `.claude/skills/issue-implementer/SKILL.md` stop new plans from bringing the path back.

**Tech Stack:** GNU `sed`, `git`, Python 3 (verification only, never committed), `gh`.

**Spec:** GitHub issue #463 (`gh issue view 463 --repo Maortz/allergy-detector`). Convention reference: `docs/superpowers/plans/2026-12-08-issue-436-golden-infra.md` on PR #451 (uses `git -C <repo> ...` and `env -C <repo>/app flutter ...`).

## Global Constraints

- `<repo>` in this plan means the repository root, i.e. this worktree. Substitute the real absolute path **only when you run a command**. Never write it into any file, commit message, PR body or issue comment.
- ONE shell command per Bash tool call. No `&&`, `;` or `|`. Use `git -C <repo>` and `env -C <repo>/app` instead of `cd`.
- Flutter runs from `app/`: `env -C <repo>/app flutter ...`.
- Only the path prefix changes. No other plan content gets edited (issue AC 2). Out of scope: `docker/` (the container user `dev`'s home directory), git history, `/tmp/claude-1000/...` scratchpad paths in old plans (they contain no username), and any other doc cleanup.
- **Self-check spelling:** this plan writes the home-directory grep as `"/hom[e]/"`. It matches the same text as the issue's plain pattern, but its own text does not match. This file must contain no literal home-directory path at all (not even in prose), so it passes both spellings of the check. Copy the commands exactly as written.
- Commit footer: `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`. Never force-push, never merge.
- Branch `agent/issue-463-repo-path-placeholder` is already checked out in the worktree, based on `origin/master`. Do not run `git checkout master` and do not touch the main checkout or any other worktree.

## Decisions (made during planning, do not revisit)

Investigation at planning time: `git grep -n -e "/hom[e]/" -- docs` reported **270 lines in 16 files**, and every hit was the same user's home directory. Outside `docs/`, the only home-directory hits are in `docker/` (the container user `dev`, out of scope). `.claude/` has none. Every hit is inside a Markdown code span or a fenced block, so `<repo>` renders literally and is not swallowed as an HTML tag.

The path forms found, and how each maps:

| Form found | Example (user part elided) | Rewrite | Why |
|---|---|---|---|
| Checkout root and anything under it (`/app`, `/supabase/...`, `/.github/...`, `/.claude/jobs/...`) | `<home>/code/allergy-detector/app` | `<repo>/app` | Issue's `<repo>` convention (PR #451). Prefix-only. |
| Worktree under the checkout | `<home>/code/allergy-detector/.claude/worktrees/issue-421/app` | `<repo>/.claude/worktrees/issue-421/app` | Same rule, applied to the prefix only. This keeps the worktree vs main-checkout distinction that several plans depend on (e.g. #404, #421, #430: "work in worktree W … never check out branches in the main checkout"). Collapsing both to `<repo>` would turn those sentences into nonsense. |
| Non-checkout home paths: Flutter SDK (`<home>/development/flutter/packages/...`, 2 hits in #404), chrome-for-testing cache (`<home>/.cache/chrome-for-testing/...`, #426 plan), Android SDK (`<home>/Android/Sdk`, #426 plan and `docs/testing/e2e-framework-decision.md`) | `<home>/Android/Sdk` | `$HOME/Android/Sdk` | They are not the checkout, but they still leak the username. `$HOME/` changes only the prefix and still works when pasted into a shell. `~` would not: it is not expanded inside `--chrome-binary=~/...`. The same two docs already use `$HOME/.cache/chrome-for-testing/...` and `$HOME/Android/Sdk/emulator/emulator` elsewhere, so this matches them. |

The literal Flutter binary path (`<home>/development/flutter/bin/flutter`) does not appear in `docs/`, so no "plain `flutter`" rewrite is needed.

The rules must run in this order: checkout first, then the generic home prefix. One `sed` call with two `-e` expressions applies them in order on each line. A dry run on a scratch copy of `docs/` at planning time gave exactly `16 files changed, 270 insertions(+), 270 deletions(-)`, zero remaining hits, and 0 mismatches from the prefix-only check below.

Per-file hit lines (= expected `git diff --numstat` insertions = deletions):

| File | Lines |
|---|---|
| `docs/superpowers/plans/2026-10-25-issue-392-community-review-bento.md` | 9 |
| `docs/superpowers/plans/2026-10-25-issue-404-gradle-8-14.md` | 9 |
| `docs/superpowers/plans/2026-10-25-issue-411-android-build-gradle-cache-key.md` | 17 |
| `docs/superpowers/plans/2026-10-26-issue-410-unify-breakpoint.md` | 11 |
| `docs/superpowers/plans/2026-10-26-issue-412-agp9-gradle9.md` | 12 |
| `docs/superpowers/plans/2026-10-26-issue-414-android-build-pub-cache-java17.md` | 16 |
| `docs/superpowers/plans/2026-12-03-issue-418-versioned-cache-keys.md` | 16 |
| `docs/superpowers/plans/2026-12-03-issue-420-scan-camera-ownership.md` | 28 |
| `docs/superpowers/plans/2026-12-03-issue-421-pending-reviews-migration.md` | 14 |
| `docs/superpowers/plans/2026-12-03-issue-426-e2e-framework-spike.md` | 28 |
| `docs/superpowers/plans/2026-12-03-issue-429-bundle-fonts.md` | 33 |
| `docs/superpowers/plans/2026-12-03-issue-430-e2e-test-seams.md` | 3 |
| `docs/superpowers/plans/2026-12-08-issue-438-ux-a11y-guidelines.md` | 38 |
| `docs/superpowers/plans/2026-12-08-issue-448-fix-seed-uuids.md` | 16 |
| `docs/superpowers/plans/2026-12-08-issue-449-admin-objects-migration.md` | 19 |
| `docs/testing/e2e-framework-decision.md` | 1 |
| **Total** | **270** |

**A6 (spec `index.md` update): N/A.** No screen is affected. This is a docs/agent-brief-only change, so the Code/V-Spec/V-Art columns of `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` stay as they are.

## Review Focus

- **Worktree paths collapsing into the main checkout.** A reader of the #421 plan must still see `<repo>/.claude/worktrees/issue-421`, not a bare `<repo>`. Covered by the prefix-only check in Task 1 Step 4 (it recomputes the expected text with the checkout-only rule).
- **A non-checkout home path left behind** (SDK/cache paths that do not start with the checkout). Covered by the `"/hom[e]/"` grep in Task 1 Step 3 returning nothing.
- **Accidental edits beyond the prefix** (sed touching other text, line-ending churn). Covered by the Python prefix-only check (byte-for-byte expected content) and the `--numstat` totals.
- **The new plan file failing its own acceptance check.** It is untracked until staged, so plain `git grep` would skip it. Task 3 uses `git grep --untracked`.
- **The rule regressing in future plans.** Covered by Task 2's SKILL.md text, which includes the same self-safe grep for planning agents to run.

---

### Task 1: Rewrite path prefixes in the 16 docs

**Files:**
- Modify: the 16 files listed in the table above (prefix-only)
- Scratch (never committed): `/tmp/claude-1000/s/190238241564/scratchpad/verify_prefix_only.py`

**Interfaces:**
- Produces: a working tree where `git -C <repo> grep -n -e "/hom[e]/" -- docs` prints nothing. Task 3 re-runs this check.

- [ ] **Step 1: Confirm the starting state**

Run: `git -C <repo> grep -c -e "/hom[e]/" -- docs`
Expected: exactly the 16 files and counts in the table above, totalling 270. The new plan file is untracked and does not appear. If the list differs (master moved), STOP and return `STOPPED docs hit list changed since planning`.

- [ ] **Step 2: Apply both rewrites (single command)**

Run, from `<repo>`:

```
env -C <repo> sed -i -e 's/\/home\/[^\/]*\/code\/allergy-detector/<repo>/g' -e 's/\/home\/[^\/]*\//$HOME\//g' docs/superpowers/plans/2026-10-25-issue-392-community-review-bento.md docs/superpowers/plans/2026-10-25-issue-404-gradle-8-14.md docs/superpowers/plans/2026-10-25-issue-411-android-build-gradle-cache-key.md docs/superpowers/plans/2026-10-26-issue-410-unify-breakpoint.md docs/superpowers/plans/2026-10-26-issue-412-agp9-gradle9.md docs/superpowers/plans/2026-10-26-issue-414-android-build-pub-cache-java17.md docs/superpowers/plans/2026-12-03-issue-418-versioned-cache-keys.md docs/superpowers/plans/2026-12-03-issue-420-scan-camera-ownership.md docs/superpowers/plans/2026-12-03-issue-421-pending-reviews-migration.md docs/superpowers/plans/2026-12-03-issue-426-e2e-framework-spike.md docs/superpowers/plans/2026-12-03-issue-429-bundle-fonts.md docs/superpowers/plans/2026-12-03-issue-430-e2e-test-seams.md docs/superpowers/plans/2026-12-08-issue-438-ux-a11y-guidelines.md docs/superpowers/plans/2026-12-08-issue-448-fix-seed-uuids.md docs/superpowers/plans/2026-12-08-issue-449-admin-objects-migration.md docs/testing/e2e-framework-decision.md
```

The single quotes keep `$HOME` literal, which is intended: the docs should say `$HOME/...`. `[^\/]*` matches any username, so the command does not depend on who runs it.
Expected: exit 0, no output.

- [ ] **Step 3: No home paths remain**

Run: `git -C <repo> grep -n -e "/hom[e]/" -- docs`
Expected: no output (exit 1).

Run: `git -C <repo> diff --numstat -- docs`
Expected: 16 lines whose counts match the table (each file `N N`), totalling 270 insertions and 270 deletions.

- [ ] **Step 4: Prove only prefixes changed**

Create `/tmp/claude-1000/s/190238241564/scratchpad/verify_prefix_only.py` with the Write tool (scratchpad only, never committed):

```python
#!/usr/bin/env python3
"""Exit 0 iff every changed docs/ file equals HEAD with exactly the two prefix rewrites applied."""
import re
import subprocess
import sys

repo = sys.argv[1]
# "/hom[e]/" is the literal home segment, spelled so this text never matches itself.
CHECKOUT = re.compile(r"/hom[e]/[^/\n]*/code/allergy-detector")
HOME_DIR = re.compile(r"/hom[e]/[^/\n]*/")


def git(*args):
    return subprocess.run(["git", "-C", repo, *args], capture_output=True, text=True, check=True).stdout


changed = git("diff", "--name-only", "--", "docs").split()
bad = []
for path in changed:
    old = git("show", f"HEAD:{path}")
    expected = HOME_DIR.sub("$HOME/", CHECKOUT.sub("<repo>", old))
    with open(f"{repo}/{path}", encoding="utf-8") as fh:
        if fh.read() != expected:
            bad.append(path)
print(f"changed docs files: {len(changed)}")
for path in bad:
    print(f"UNEXPECTED CONTENT: {path}")
sys.exit(1 if bad or len(changed) != 16 else 0)
```

Run: `python3 -I /tmp/claude-1000/s/190238241564/scratchpad/verify_prefix_only.py <repo>`
Expected: `changed docs files: 16`, no `UNEXPECTED CONTENT` lines, exit 0. Any mismatch → `git -C <repo> checkout -- docs` (this only discards this task's edits), investigate, and retry. Never hand-edit content beyond the prefix.

- [ ] **Step 5: Human-eye spot check**

Run: `git -C <repo> diff --word-diff -- docs/superpowers/plans/2026-12-03-issue-421-pending-reviews-migration.md docs/superpowers/plans/2026-10-25-issue-404-gradle-8-14.md docs/testing/e2e-framework-decision.md`
Expected: every `[-...-]{+...+}` pair differs only in its leading path segment. Examples: `{+<repo>/.claude/worktrees/issue-421+}` (worktree suffix kept), `{+$HOME/development/flutter/packages/...+}`, `{+$HOME/Android/Sdk+}`.

(No commit yet. Everything is committed together in Task 4.)

### Task 2: Tell issue-implementer agents to write `<repo>`

**Files:**
- Modify: `.claude/skills/issue-implementer/SKILL.md` (A4 bullet list, around line 126; E2 section, around line 162)

**Interfaces:**
- Consumes: nothing from Task 1.
- Produces: brief text that future planning/execution agents follow (issue AC 3).

- [ ] **Step 1: Add the A4 bullet**

Edit tool. `old_string`:

```
- Note staff-level standards throughout: business logic OUT of widgets, idiomatic Dart, `const` constructors, correct disposal, theme tokens (`AppColors`/`AppTypography`/`AppSpacing`), Hebrew RTL-first
```

`new_string` (the original line unchanged, plus one new bullet after it):

```
- Note staff-level standards throughout: business logic OUT of widgets, idiomatic Dart, `const` constructors, correct disposal, theme tokens (`AppColors`/`AppTypography`/`AppSpacing`), Hebrew RTL-first
- Write `<repo>` for the repository root in every path and command (e.g. `git -C <repo> status`, `env -C <repo>/app flutter test`, `<repo>/.claude/worktrees/issue-N` for a worktree). Never write an absolute local path: not the checkout location, not anything under your home directory (write home-relative tool paths such as an SDK as `$HOME/...`). The same rule covers every text you commit or publish: plans, specs, PR bodies, issue comments. Before returning, `git grep -n --untracked -e "/hom[e]/" -- docs` must print nothing. The `[e]` spelling lets a plan quote this check without matching its own text. Elsewhere in prose, describe home paths without writing them out
```

- [ ] **Step 2: Add the E2 paragraph**

Edit tool. `old_string`:

```
Read plan P. Execute all tasks task-by-task inline in this session. Follow the plan exactly — no improvisation, no scope creep. Do not spawn sub-agents.
```

`new_string`:

```
Read plan P. Execute all tasks task-by-task inline in this session. Follow the plan exactly — no improvisation, no scope creep. Do not spawn sub-agents.

`<repo>` in the plan stands for the repository root (your checkout or worktree): substitute your actual path when you run a command. In anything you commit or publish (docs, code comments, commit messages, PR body, issue comments) keep writing `<repo>`, never an absolute local path.
```

- [ ] **Step 3: Verify the skill diff**

Run: `git -C <repo> diff --numstat -- .claude/skills/issue-implementer/SKILL.md`
Expected: `3	0	.claude/skills/issue-implementer/SKILL.md` (3 insertions, 0 deletions; nothing else in the file changed).

### Task 3: Full verification

**Files:** none modified.

- [ ] **Step 1: Acceptance grep, including this untracked plan**

Run: `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs`
Expected: no output (exit 1). This covers this plan file too.

- [ ] **Step 2: Nothing outside docs/ and the skill changed**

Run: `git -C <repo> status --short`
Expected: exactly 16 ` M docs/...` lines (the table), ` M .claude/skills/issue-implementer/SKILL.md`, and `?? docs/superpowers/plans/2026-12-08-issue-463-repo-path-placeholder.md`. Nothing else.

Run: `git -C <repo> diff --stat`
Expected: last line `17 files changed, 273 insertions(+), 270 deletions(-)`.

- [ ] **Step 3: Flutter sanity run (docs-only, so this is a formality). One command per call**

Run: `env -C <repo>/app flutter pub get` → exit 0.
Run: `env -C <repo>/app flutter analyze lib test` → `No issues found!`
Run: `env -C <repo>/app flutter test` → ends with `All tests passed!` (skips are fine). Record the pass/skip count for the PR body.

No Dart file changed. If either command fails, check whether it also fails on `origin/master` (pre-existing), and report it in the PR body. Do not "fix" unrelated code.

### Task 4: Commit, drift check (A7), push + PR (A8), issue comment + release (A9)

- [ ] **Step 1: Stage exactly the intended paths**

Run: `git -C <repo> add docs .claude/skills/issue-implementer/SKILL.md`
Run: `git -C <repo> status --short`
Expected: 16 `M  docs/...`, `M  .claude/skills/issue-implementer/SKILL.md`, `A  docs/superpowers/plans/2026-12-08-issue-463-repo-path-placeholder.md`. Nothing unstaged or untracked under `docs/`. Re-run the grep with staged content: `git -C <repo> grep -n --cached -e "/hom[e]/" -- docs` → no output.

- [ ] **Step 2: Commit**

Write the message with the Write tool to `/tmp/claude-1000/s/190238241564/scratchpad/commit-msg.txt` (a file keeps `$HOME` and `<repo>` safe from the shell):

```
docs: replace absolute local checkout paths with <repo> placeholder (#463)

Committed plans and the e2e framework decision record embedded the
maintainer's local checkout path. That leaked a username and machine
layout, and the commands did not work on any other checkout. Rewrite the
checkout prefix to <repo> (worktree paths keep their
.claude/worktrees/<name> suffix). Rewrite the remaining home-directory
prefixes (Flutter SDK, Android SDK, chrome-for-testing cache) to $HOME/,
which those docs already use elsewhere. Only path prefixes change.

Tell issue-implementer planning and execution agents to write <repo>
instead of absolute local paths in anything they commit or publish.

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>
```

Run: `git -C <repo> commit -F /tmp/claude-1000/s/190238241564/scratchpad/commit-msg.txt`
Expected: `18 files changed, 574 insertions(+), 270 deletions(-)` (273 from Tasks 1–2 plus this plan's 301 lines), including `create mode 100644 docs/superpowers/plans/2026-12-08-issue-463-repo-path-placeholder.md`.

- [ ] **Step 3 (A7 drift check)**

Run: `git -C <repo> fetch origin`
Run: `git -C <repo> log origin/master..HEAD --oneline`
Expected: exactly one commit, the Step 2 commit (subject ends `(#463)`). If any other commit appears (concurrent agents share credentials and checkouts), STOP: release the claim (Step 6 command) and return `STOPPED foreign commits on branch`. Do not push.

Also run: `git -C <repo> grep -l -e "/hom[e]/" origin/master -- docs`
Expected: no output. If master gained new files with home paths after planning, do NOT expand scope or rebase. List those file names under a "Follow-up" heading in the PR body.

- [ ] **Step 4 (A8): Push**

Run: `git -C <repo> push -u origin agent/issue-463-repo-path-placeholder`
Never `--force`.

- [ ] **Step 5 (A8): Open the PR**

Write the body with the Write tool to `/tmp/claude-1000/s/190238241564/scratchpad/pr-body.md`. Fill in the real test counts from Task 3:

```
Closes #463

## Summary
- Replaced the absolute local checkout path with `<repo>` in 16 committed docs (15 plans under `docs/superpowers/plans/` + `docs/testing/e2e-framework-decision.md`), 270 lines. Worktree paths keep their suffix (`<repo>/.claude/worktrees/<name>`), so plans that tell the main checkout and a worktree apart still read correctly.
- Remaining home-directory paths (Flutter SDK source refs, Android SDK, chrome-for-testing cache) now start with `$HOME/`. Those docs already used that form elsewhere, and unlike `~` it expands in `--flag=` arguments.
- Only path prefixes changed. A scratch check recomputed every changed file from `HEAD` with exactly the two rewrites and matched it byte-for-byte. `git diff --numstat` shows 270/270.
- `.claude/skills/issue-implementer/SKILL.md`: the planning brief (A4) and the execution brief (E2) now tell agents to write `<repo>` instead of absolute local paths in plans, specs, PR bodies and issue comments, with a self-check grep.
- Out of scope, per the issue: `docker/` (the container user's home directory), git history, `/tmp` scratchpad paths in old plans (no username).

## Verification
- `git grep -n --untracked -e "/hom[e]/" -- docs` → no hits
- `flutter analyze lib test` → No issues found!
- `flutter test` → All tests passed! (<N> passed, <S> skipped). Docs-only change, so this is a sanity run.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
```

Replace `<N>`/`<S>` with the real numbers before running. Leave `<repo>` and `<name>` as they are.

Run: `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-463-repo-path-placeholder --title "docs: replace absolute local checkout paths with <repo> placeholder (#463)" --body-file /tmp/claude-1000/s/190238241564/scratchpad/pr-body.md`
Expected: prints the PR URL. Never merge.

- [ ] **Step 6 (A9): Comment on the issue and release the claim**

Run: `gh issue comment 463 --repo Maortz/allergy-detector --body "PR opened: <PR URL>. Rewrote the local checkout path to <repo> in 16 docs (prefix-only, 270 lines) and added the <repo> rule to the issue-implementer planning and execution briefs."` (substitute the real PR URL)
Run: `gh issue edit 463 --repo Maortz/allergy-detector --remove-label agent-in-progress`

Return `PR_OPENED <url>`.

**Early exit at any point:** run `gh issue edit 463 --repo Maortz/allergy-detector --remove-label agent-in-progress` before returning `STOPPED <reason>` / `FAILED <reason>`.
