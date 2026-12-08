# Issue #418 — Flutter-version-scoped cache keys in android-build.yml Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make the pub and Gradle cache keys in `.github/workflows/android-build.yml` include the *resolved* Flutter SDK version so manual dispatches with different `flutter_version` inputs never restore or save each other's caches.

**Architecture:** Give the `Setup Flutter` step `id: setup-flutter` and use its `VERSION` output (`subosito/flutter-action@v2` resolves it to a concrete release such as `3.47.7` even when the input is empty, i.e. "latest stable", or a wildcard like `3.47.x`) in every `key:` and `restore-keys:` of the three cache steps. The keys also get an `android-build-` namespace prefix so `ci.yml`'s broad `restore-keys: pub-` and `gradle-${{ runner.os }}-` fallbacks cannot prefix-match (and restore) entries this workflow wrote under another Flutter version.

**Tech Stack:** GitHub Actions YAML (`actions/cache@v4`, `actions/cache/save@v4`, `subosito/flutter-action@v2`); verification via Python 3 + PyYAML 6.0.3 (available on the host). `actionlint` is NOT installed on the host.

**Spec:** GitHub issue #418 (`gh issue view 418 --repo Maortz/allergy-detector`). Prior art: PR #413 (Gradle key hashes real Gradle files), PR #416 (added the `Cache pub` step copied from `ci.yml`).

## Execution context (read first)

- **Worktree (W):** `/home/maortz/code/allergy-detector/.claude/worktrees/issue-418`
- **Branch:** `agent/issue-418-versioned-cache-keys` — already created from `origin/master` (7066d05) and checked out in W. Do not create it again. Execution starts at Task 1.
- **Never** check out branches or edit files in the main working copy `/home/maortz/code/allergy-detector` (other agents share it).
- **One shell command per Bash call.** No `&&`, `;`, `||`, or pipes. Use `git -C W ...` and absolute paths. `flutter` commands run with CWD `W/app` (no `cd app` prefix if the CWD is already `W/app`).
- **SCRATCH** below means your session's scratchpad directory (shown in your environment block). Files there are never committed.
- Never merge PRs. Never force-push.

## Global Constraints

- Change exactly one workflow file: `.github/workflows/android-build.yml`. Do not touch `.github/workflows/ci.yml` (its Flutter version is pinned, so its keys are already safe — issue #418 "In `ci.yml`, this is safe because the Flutter version is pinned").
- Do not change the `flutter-version`, `channel`, or `cache` inputs of `Setup Flutter`, the cache `path:` values, the Gradle file hash expression, or any non-cache step.
- The `Restore Gradle cache` key and the `Save Gradle cache` key MUST be byte-identical (otherwise the explicit save writes an entry the restore never reads).
- No Dart/Flutter source changes; `flutter analyze lib test` must still report 0 issues and `flutter test` must stay green.
- Commit footer: `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.

## Review Focus

1. **Empty `flutter_version` input (default "latest stable")** — the key must contain the concrete resolved version, not an empty segment or a literal `latest` that silently drifts as stable advances. Pinned by the verifier asserting `steps.setup-flutter.outputs.VERSION` (not `inputs.flutter_version`) is the version segment.
2. **Restore/save key drift** — the long Gradle key is written twice (restore step + explicit save step); a typo in one makes caching silently useless. Pinned by the verifier's `restore key == save key` assertion.
3. **Cross-workflow fallback via `restore-keys`** — `ci.yml` restores with `pub-` / `gradle-${{ runner.os }}-` prefixes; any android-build key starting with those would still be served to CI under the wrong SDK. Pinned by the verifier's "no key or restore-key starts with `pub-` or `gradle-`" assertion.
4. **Version-prefix collisions in `restore-keys`** (e.g. `3.4` vs `3.47.7`) — every restore-key must end with `<VERSION>-` so prefix matching cannot cross versions. Pinned by the exact-string restore-keys assertions.
5. **Step ordering** — `steps.setup-flutter.outputs.VERSION` is empty if referenced before the Setup Flutter step runs, collapsing all versions into one key. Pinned by the verifier's index-order assertion.

---

### Task 1: Version-scope the cache keys in android-build.yml

**Files:**
- Modify: `/home/maortz/code/allergy-detector/.claude/worktrees/issue-418/.github/workflows/android-build.yml` (steps `Setup Flutter` ~L39-44, `Cache pub` ~L46-51, `Restore Gradle cache` ~L53-62, `Save Gradle cache` ~L92-99)
- Test (not committed): `SCRATCH/verify_418.py`
- Commit with it: this plan file `W/docs/superpowers/plans/2026-12-03-issue-418-versioned-cache-keys.md`

**Interfaces:**
- Produces: step id `setup-flutter`; expression `${{ steps.setup-flutter.outputs.VERSION }}` (output defined in `subosito/flutter-action@v2` `action.yaml`, value = resolved release version from the Flutter releases manifest).

- [ ] **Step 1: Write the failing verifier** — create `SCRATCH/verify_418.py` with exactly this content:

```python
import sys
import yaml

wf = yaml.safe_load(open(sys.argv[1]))
steps = wf["jobs"]["build"]["steps"]
by_name = {s.get("name"): (i, s) for i, s in enumerate(steps)}

VER = "${{ steps.setup-flutter.outputs.VERSION }}"
OS = "${{ runner.os }}"
LOCK = "${{ hashFiles('app/pubspec.lock') }}"
GRADLE_HASH = ("${{ hashFiles('app/android/**/*.gradle*', "
               "'app/android/gradle/wrapper/gradle-wrapper.properties') }}")
PUB_PREFIX = "android-build-pub-" + VER + "-"
GRADLE_PREFIX = "android-build-gradle-" + OS + "-" + VER + "-"
errors = []


def check(cond, msg):
    if not cond:
        errors.append(msg)


i_setup, setup = by_name["Setup Flutter"]
check(setup.get("id") == "setup-flutter", "Setup Flutter must have id: setup-flutter")
check(setup["with"]["flutter-version"] == "${{ inputs.flutter_version || '' }}",
      "Setup Flutter flutter-version input must be unchanged")

i_pub, pub = by_name["Cache pub"]
check(pub["with"]["key"] == PUB_PREFIX + LOCK, "Cache pub key: " + repr(pub["with"]["key"]))
check(str(pub["with"]["restore-keys"]).strip() == PUB_PREFIX,
      "Cache pub restore-keys: " + repr(pub["with"]["restore-keys"]))

i_gr, gr = by_name["Restore Gradle cache"]
check(gr["with"]["key"] == GRADLE_PREFIX + GRADLE_HASH,
      "Restore Gradle cache key: " + repr(gr["with"]["key"]))
check(str(gr["with"]["restore-keys"]).strip() == GRADLE_PREFIX,
      "Restore Gradle cache restore-keys: " + repr(gr["with"]["restore-keys"]))

i_sv, sv = by_name["Save Gradle cache"]
check(sv["with"]["key"] == gr["with"]["key"], "Save Gradle cache key must equal restore key")

check(i_setup < i_pub and i_setup < i_gr and i_setup < i_sv,
      "all cache steps must run after Setup Flutter")

for s in steps:
    w = s.get("with") or {}
    for k in ("key", "restore-keys"):
        for line in str(w.get(k, "")).splitlines():
            line = line.strip()
            check(not line.startswith(("pub-", "gradle-")),
                  s["name"] + ": " + k + " '" + line + "' is prefix-matched by ci.yml restore-keys")

if errors:
    print("\n".join("FAIL: " + e for e in errors))
    sys.exit(1)
print("OK: android-build.yml cache keys are Flutter-version-scoped")
```

- [ ] **Step 2: Run the verifier against the unmodified file — expect FAIL**

Run: `python3 SCRATCH/verify_418.py /home/maortz/code/allergy-detector/.claude/worktrees/issue-418/.github/workflows/android-build.yml`
Expected: exit 1, with `FAIL:` lines including `Setup Flutter must have id: setup-flutter`, `Cache pub key: ...`, and `... is prefix-matched by ci.yml restore-keys`.

- [ ] **Step 3: Edit `android-build.yml`** (Edit tool, four hunks; everything else byte-for-byte unchanged)

  a. `Setup Flutter` step: add `id: setup-flutter` directly under `uses: subosito/flutter-action@v2` (same indentation as `uses:`). `with:` block unchanged.

  b. `Cache pub` step: insert this comment block on the lines immediately above `- name: Cache pub` (indented to the `- name:` column), then set the values:

```yaml
      # Cache keys embed the Flutter version *resolved* by setup-flutter (concrete
      # even when flutter_version is empty = latest stable), so dispatches on
      # different SDKs never share pub/Gradle caches (#418). The `android-build-`
      # prefix keeps ci.yml's broad `pub-` / `gradle-<os>-` restore-keys from
      # falling back onto entries written here under another Flutter version.
```

```yaml
          key: android-build-pub-${{ steps.setup-flutter.outputs.VERSION }}-${{ hashFiles('app/pubspec.lock') }}
          restore-keys: android-build-pub-${{ steps.setup-flutter.outputs.VERSION }}-
```

  c. `Restore Gradle cache` step (keep `id: gradle-cache` and `path:`):

```yaml
          key: android-build-gradle-${{ runner.os }}-${{ steps.setup-flutter.outputs.VERSION }}-${{ hashFiles('app/android/**/*.gradle*', 'app/android/gradle/wrapper/gradle-wrapper.properties') }}
          restore-keys: |
            android-build-gradle-${{ runner.os }}-${{ steps.setup-flutter.outputs.VERSION }}-
```

  d. `Save Gradle cache` step: replace its `key:` with the exact same line as the Restore Gradle cache `key:` in (c).

- [ ] **Step 4: Run the verifier — expect PASS**

Run: `python3 SCRATCH/verify_418.py /home/maortz/code/allergy-detector/.claude/worktrees/issue-418/.github/workflows/android-build.yml`
Expected: exit 0, prints `OK: android-build.yml cache keys are Flutter-version-scoped`.

- [ ] **Step 5: Confirm ci.yml still parses and is untouched, and the diff is confined**

Run: `git -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-418 diff --stat`
Expected: exactly one file listed, `.github/workflows/android-build.yml` (roughly 13 insertions, 5 deletions). Nothing under `app/`, nothing in `ci.yml`.

Run: `git -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-418 diff .github/workflows/android-build.yml`
Expected (read it): only the `id:` line, the comment block, and the 5 key/restore-key lines changed; `flutter-version: ${{ inputs.flutter_version || '' }}`, `channel: stable`, `cache: true`, both `path:` blocks, and the Build APK / Upload / Build summary steps are unchanged.

- [ ] **Step 6 (optional): actionlint** — only if `which actionlint` succeeds, run `actionlint /home/maortz/code/allergy-detector/.claude/worktrees/issue-418/.github/workflows/android-build.yml` → expect no output, exit 0. If not installed (the case on the planning host), skip and write "actionlint not available; validated with PyYAML structural checks" in the PR body. Do not install tooling for this.

- [ ] **Step 7: Flutter verify (CWD `/home/maortz/code/allergy-detector/.claude/worktrees/issue-418/app`, one command per call)**

  1. `flutter pub get` → expect `Got dependencies!` (or `Resolving dependencies...` with no errors).
  2. `flutter analyze lib test` → expect `No issues found!`
  3. `flutter test` → expect `All tests passed!`; record the pass count for the PR body. A YAML-only change cannot break Dart tests: if something fails, check whether it fails identically on `origin/master`; note pre-existing failures in the PR body rather than fixing them. Never add `pumpAndSettle` to `search_scan_screen_test.dart`.

  If `flutter pub get` modifies `app/pubspec.lock` or any other tracked file, restore it with `git -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-418 checkout -- app/pubspec.lock` — it must not be part of this commit.

- [ ] **Step 8: A6 — screen index:** No screens affected (CI workflow only). Skip updating `docs/superpowers/specs/2026-05-19-stitch-screens/index.md`.

- [ ] **Step 9: A7 — drift check**

Run: `git -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-418 fetch origin`
Run: `git -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-418 log origin/master..HEAD --oneline`
Expected: no output yet (nothing committed). If any commit appears that this execution did not create → STOP and report `STOPPED foreign commits on branch`. (If `origin/master` advanced, that is fine; only commits in `origin/master..HEAD` matter. Re-run after Step 10 — only the single issue-418 commit may appear.)

- [ ] **Step 10: A8 — commit**

Run: `git -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-418 add .github/workflows/android-build.yml docs/superpowers/plans/2026-12-03-issue-418-versioned-cache-keys.md`
Run: `git -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-418 status --short` → expect exactly those two paths staged (`M` workflow, `A` plan) and nothing else.
Write the commit message to `SCRATCH/commit_418.txt`:

```
fix(ci): scope android-build.yml cache keys to resolved Flutter version (#418)

android-build.yml is workflow_dispatch with a free-form flutter_version
input, but its pub and Gradle cache keys ignored the SDK version, so
dispatches on different Flutter versions restored and saved the same
cache entries.

- Give Setup Flutter `id: setup-flutter` and embed its resolved VERSION
  output (concrete even when the input is empty = latest stable) in the
  pub key, Gradle restore key, and Gradle save key, plus their
  restore-keys prefixes.
- Namespace the keys with `android-build-` so ci.yml's broad `pub-` /
  `gradle-<os>-` restore-keys cannot fall back onto entries written here
  under a different SDK.

Closes #418

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>
```

Run: `git -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-418 commit -F SCRATCH/commit_418.txt`
Then re-run the Step 9 `log origin/master..HEAD --oneline` → exactly one line, this commit.

- [ ] **Step 11: A8 — push and open PR**

Run: `git -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-418 push -u origin agent/issue-418-versioned-cache-keys`
Write the PR body to `SCRATCH/pr_418.md`:

```markdown
Closes #418

## Summary
`android-build.yml` accepts an arbitrary `flutter_version` dispatch input, but its `Cache pub` and Gradle cache keys had no SDK component, so runs on different Flutter versions shared (restored *and* saved) the same `pub-<lock-hash>` / `gradle-<os>-<gradle-hash>` entries.

- `Setup Flutter` now has `id: setup-flutter`; all cache keys embed `${{ steps.setup-flutter.outputs.VERSION }}` — the version `subosito/flutter-action@v2` *resolves* from the releases manifest, so an empty input (latest stable) or `3.47.x` still yields a concrete key segment such as `3.47.7`.
- `restore-keys` are scoped to the same version prefix (ending in `<version>-`), so prefix fallback cannot cross SDK versions.
- Keys are namespaced `android-build-pub-…` / `android-build-gradle-…` so `ci.yml`'s broad `pub-` / `gradle-${{ runner.os }}-` restore-keys can no longer fall back onto entries this workflow wrote under another SDK. Trade-off: the first dispatch per Flutter version starts with a cold pub/Gradle cache instead of borrowing CI's entry.
- Restore and explicit save Gradle keys are kept byte-identical.
- `ci.yml` untouched (pinned version, already safe).

## Verification
- PyYAML structural check (key/restore-key strings, restore==save, step order, no `pub-`/`gradle-` prefixes): FAIL before, PASS after.
- actionlint: <"clean" or "not available; validated with PyYAML structural checks">
- `flutter analyze lib test`: No issues found!
- `flutter test`: All tests passed! (<N> tests)

Suggested manual check after merge: dispatch Android Build twice with different `flutter_version` values and confirm the cache step logs show distinct `android-build-pub-<version>-…` keys.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
```

Fill the two `<…>` slots with the actual results from Steps 6-7 before creating the PR (no angle-bracket placeholders may remain).
Run: `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-418-versioned-cache-keys --title "fix(ci): scope android-build.yml cache keys to resolved Flutter version (#418)" --body-file SCRATCH/pr_418.md`
Expected: prints the PR URL. Record it.

- [ ] **Step 12: A9 — link and release claim**

Run: `gh issue comment 418 --repo Maortz/allergy-detector --body "Implementation PR: <PR URL from Step 11>"` (substitute the real URL).
Run: `gh issue edit 418 --repo Maortz/allergy-detector --remove-label agent-in-progress`

## Staff-level standards

- Minimal, single-purpose diff: one workflow file, cache keys only; no opportunistic refactors (e.g. do not remove the `Cache pub` step even though `flutter-action`'s `cache: true` has its own pub cache — out of scope for #418).
- Use the action's resolved `VERSION` output rather than re-deriving a version string in shell; one short comment explains the why (#418), not the what.
- No theme tokens are relevant (no UI changes).
