# Distinct Free Ports in the E2E Runner Script Test (#513) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** `RunnerEnv.create()` in the runner script test always gets two distinct ports for `apiPort` and `driverPort`, so the `chromedriver port busy` preflight case cannot fail by chance.

**Architecture:** Replace the single-port helper `freePort()` with `freePorts(int count)`. It binds `count` loopback sockets on port 0, keeps all of them open while it reads their ports, and then closes them all. While the sockets are open the OS cannot hand out the same port twice. `RunnerEnv.create()` calls `freePorts(2)` once. Only test code changes. `scripts/e2e/run.sh` is not touched.

**Tech Stack:** Dart `dart:io` (`ServerSocket`), `flutter_test`.

**Spec:** GitHub issue #513 (`gh issue view 513 --repo Maortz/allergy-detector`). Acceptance: "`apiPort` and `driverPort` are always distinct" and "`flutter test test/tool/e2e_runner_script_test.dart` passes".

## Global Constraints

- **The branch and worktree already exist.** Branch `agent/issue-513-freeport-race` is checked out in a worktree based on `origin/master` (7eed976). Execution starts at Task 1. Do not create another branch or worktree. Do not touch the main checkout.
- Run every command on its own: no `&&`, no `;` and no `cd`. Use `git -C <repo>` and `env -C <repo>/app ...`. `<repo>` is the worktree root.
- Change only `app/test/tool/e2e_runner_script_test.dart`, plus this plan file, which is already committed. Do not change `scripts/e2e/` or `integration_test/`.
- Keep the diff minimal and local. Do not reformat, reorder or rename anything else in the test file. This limits conflicts with open PRs #493 and #508 (see Risks).
- `flutter analyze lib test` must report 0 issues. CI's blocking step `flutter test --exclude-tags golden` must pass.
- Never weaken CI. Never merge. Never force-push.
- Commit footer: `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.

## Review Focus

1. **`freePorts` returns before closing its sockets.** If the code closes each socket as it goes, which is the old bug, two ports can match again. The stress test (200 iterations of `freePorts(2)`) and code review catch this. Task 1 Step 1 pins it.
2. **Sockets leak.** If `freePorts` returns while its sockets are still bound, every preflight "busy" test passes by accident, and the "happy path" web tests fail because the port really is held. Task 1 Step 1 pins this with the "ports are released" test, which re-binds each returned port.
3. **A bind fails partway through.** Any sockets already opened must still be closed. Use `try`/`finally` around the bind loop, as Task 1 Step 3 requires.
4. **`count` is 0 or negative.** This is not reachable from `RunnerEnv`. YAGNI: no validation and no test. A loop over `count` simply returns `[]`.
5. **Another process takes a port after `freePorts` returns and before `run.sh` binds it.** This race is a different one and is out of scope for #513 (see Risks). Do not add retries.

---

## File Structure

- Modify: `app/test/tool/e2e_runner_script_test.dart`
  - Lines 16-21: replace `Future<int> freePort()` with `Future<List<int>> freePorts(int count)`.
  - Line 42: `RunnerEnv.create()` uses `freePorts(2)`.
  - After line 148 (after `tearDown(() => e.dispose());`, before `group('usage', ...)`): add a new `group('freePorts (#513)', ...)` with three tests.

No other files change. CI runs this file in the blocking `Test` step: `.github/workflows/ci.yml` runs `flutter test --exclude-tags golden` with `working-directory: app`. Locally, run it from `app/` as `flutter test test/tool/e2e_runner_script_test.dart`. The file runs the real `../scripts/e2e/run.sh` with stub executables, so it must run with `app/` as the working directory.

---

### Task 1: `freePorts(count)` holds all sockets open while it reads the ports

**Files:**
- Modify: `app/test/tool/e2e_runner_script_test.dart:16-21` (the helper)
- Modify: `app/test/tool/e2e_runner_script_test.dart:42` (`RunnerEnv.create`)
- Test: `app/test/tool/e2e_runner_script_test.dart` (new group after line 148)

**Interfaces:**
- Consumes: none.
- Produces: top-level `Future<List<int>> freePorts(int count)`. It returns `count` distinct loopback ports, and all of them are unbound again when the future completes. `freePort()` is removed. Its only caller is line 42.

- [ ] **Step 1: Write the failing tests**

Insert this group in `main()` right after the line `tearDown(() => e.dispose());` and before `group('usage', () {`. Keep one blank line on each side:

```dart
  group('freePorts (#513)', () {
    test('RunnerEnv gets distinct api and chromedriver ports', () {
      expect(e.apiPort, isNot(e.driverPort));
    });
    test('returns distinct ports on every call', () async {
      for (var i = 0; i < 200; i++) {
        final ports = await freePorts(2);
        expect(ports, hasLength(2));
        expect(ports.toSet(), hasLength(2), reason: 'iteration $i: $ports');
      }
    });
    test('ports are released when it returns', () async {
      for (final port in await freePorts(2)) {
        final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, port);
        await socket.close();
      }
    });
  });
```

- [ ] **Step 2: Run the tests to verify they fail**

Run: `env -C <repo>/app flutter test test/tool/e2e_runner_script_test.dart --plain-name "freePorts (#513)"`
Expected: FAIL at compile time. The error says `freePorts` is not defined (`Method not found: 'freePorts'`).

- [ ] **Step 3: Implement `Future<List<int>> freePorts(int count)` in place of `freePort()` (lines 16-21)**

Delete `freePort()` and put `freePorts` in the same place, with this doc comment:
`/// Returns [count] distinct free loopback ports. Every socket stays bound until all ports are read, so the OS cannot hand out one port twice (#513).`

The body binds `count` sockets with `ServerSocket.bind(InternetAddress.loopbackIPv4, 0)` into a `List<ServerSocket>` inside `try`. Then it reads `[for (final s in sockets) s.port]`. In `finally` it `await`s `close()` on every socket it opened, so a failed bind does not leak the earlier sockets.

Then change line 42 from
`final env = RunnerEnv._(root, await freePort(), await freePort());`
to these two lines:

```dart
    final ports = await freePorts(2);
    final env = RunnerEnv._(root, ports[0], ports[1]);
```

- [ ] **Step 4: Run the new tests to verify they pass**

Run: `env -C <repo>/app flutter test test/tool/e2e_runner_script_test.dart --plain-name "freePorts (#513)"`
Expected: PASS, `All tests passed!` (3 tests).

- [ ] **Step 5: Run the whole runner script test file to verify it passes**

Run: `env -C <repo>/app flutter test test/tool/e2e_runner_script_test.dart`
Expected: PASS, `All tests passed!`. The `preflight chromedriver port busy` test is included.

- [ ] **Step 6: Commit**

Run: `git -C <repo> add app/test/tool/e2e_runner_script_test.dart`

Run (one command):
```bash
git -C <repo> commit -m "test(e2e-runner): freePorts holds sockets open so api/driver ports are distinct (#513)

Two separate freePort() calls could return the same port, which made the
'chromedriver port busy' preflight case fail by chance.

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 2: Full verification (CI parity and flake confidence)

**Files:** none changed.

**Interfaces:** Consumes Task 1's commit. Produces the numbers for the PR body.

- [ ] **Step 1:** Run: `env -C <repo>/app flutter pub get`. Expected: `Got dependencies!` or `Resolving dependencies...` with no errors.
- [ ] **Step 2:** Run: `env -C <repo>/app flutter analyze lib test`. Expected: `No issues found!`
- [ ] **Step 3:** Run: `env -C <repo>/app flutter test --exclude-tags golden`. This is CI's blocking step. Expected: `All tests passed!` Record the count it prints.
- [ ] **Step 4 (flake confidence):** Run the runner script test file 5 times in a row, each run as its own Bash call: `env -C <repo>/app flutter test test/tool/e2e_runner_script_test.dart`. Expected: `All tests passed!` every time. Together with the 200-iteration test this exercises 1,000+ `freePorts(2)` draws plus 5 full preflight runs. Any failure → use superpowers:systematic-debugging. Do not re-run until it passes.
- [ ] **Step 5:** Run: `git -C <repo> status --short`. Expected: clean. The `.claude/jobs/` directory is harness state in the main checkout. Never add it.

---

### Task 3 (A6): Screen spec index

`docs/superpowers/specs/2026-05-19-stitch-screens/index.md`: **no change.** This issue changes no screen, so no Code / V-Spec / V-Art cell is affected. No DD is added. No golden is touched.

- [ ] **Step 1:** Run: `git -C <repo> diff --name-only origin/master...HEAD`. Expected: exactly `app/test/tool/e2e_runner_script_test.dart` and `docs/superpowers/plans/2026-12-14-issue-513-freeport-race.md`.

---

### Task 4 (A7): Drift check

- [ ] **Step 1:** Run: `git -C <repo> fetch origin`.
- [ ] **Step 2:** Run: `git -C <repo> log origin/master..HEAD --oneline`. Expected: only the plan commit and the Task 1 commit. **If any other commit shows up, STOP** and report `STOPPED foreign commits on branch`. Do not push.
- [ ] **Step 3:** If `origin/master` moved: run `git -C <repo> rebase origin/master`. This is a normal rebase, not a force-push, because the branch has not been pushed yet. Then repeat Task 2 Steps 2-3. If the rebase conflicts in `e2e_runner_script_test.dart` (for example #493 or #508 merged first), keep both sides. Their hunks are next to ours, not overlapping. Then re-run Task 1 Step 5.

---

### Task 5 (A8): Push and open the PR

- [ ] **Step 1:** Run: `git -C <repo> push -u origin agent/issue-513-freeport-race`.
- [ ] **Step 2:** Run one `gh pr create` command, filling in the test count from Task 2 Step 3:

```bash
gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-513-freeport-race --title "[test] e2e runner script test: distinct api/chromedriver ports (#513)" --body "Closes #513

## Change
- \`app/test/tool/e2e_runner_script_test.dart\`: \`freePort()\` is replaced by \`freePorts(int count)\`. It keeps every port-0 socket bound until all the ports are read, then closes them. \`RunnerEnv.create()\` now takes \`apiPort\` and \`driverPort\` from one \`freePorts(2)\` call, so they are always distinct. The \`chromedriver port busy\` preflight case can no longer fail by chance.
- New group \`freePorts (#513)\`: RunnerEnv ports are distinct, 200 calls of \`freePorts(2)\` are all distinct, and the returned ports are released (they can be bound again).
- Only test code changes. \`scripts/e2e/run.sh\` is unchanged.

## Verification
- \`flutter analyze lib test\`: No issues found
- \`flutter test --exclude-tags golden\`: all <N> tests passed
- \`flutter test test/tool/e2e_runner_script_test.dart\`: passed 5 of 5 runs

## E2E
This changes only the runner script's unit test (\`app/test/tool/\`, stub executables). No \`integration_test/\` suite or \`scripts/e2e/\` file changed. **The E2E suites were not re-run live.** The change was analyzed and unit-tested only.

## Conflicts
Open PR #493 also edits this file (header comment, stubs, \`usage\`/\`dev container\` groups). Open PR #508 adds tests at the end of \`main()\`. Neither touches the lines changed here, but a rebase may need a trivial merge in this file.

🤖 Generated with [Claude Code](https://claude.com/claude-code)"
```

Expected: a PR URL is printed. Record it.

---

### Task 6 (A9): Link and release the issue

- [ ] **Step 1:** Run: `gh issue comment 513 --repo Maortz/allergy-detector --body "Implemented in <PR URL>: freePorts(2) keeps both sockets open while it reads the ports, so apiPort and driverPort are always distinct."`
- [ ] **Step 2:** Run: `gh issue edit 513 --repo Maortz/allergy-detector --remove-label agent-in-progress`.

---

## Risks

- **Conflict with PR #493 (#489, e2e-web in the container).** It edits the same test file: hunks at old lines 2-15 (the header comment and the removed `webContainerMessage`, with `Future<int> freePort() async {` as trailing context), 72-78 (curl/socat stubs), 106-108 (`writeEnvFile`), 151-157 (`--help` usage string), and 175-209 (the `dev container` group and new tests). This plan changes old lines 16-21 and 42 and inserts after line 148. None of these regions overlap or touch, so a 3-way merge should be clean. Whichever PR lands second may still need a trivial manual merge if git treats the lines-12/13 deletion and the line-16 change as one region. Resolve it by keeping both sides.
- **Conflict with PR #508 (#434, Suite C).** It only appends two tests at the end of `main()` (old line ~435). No overlap.
- **Other open PRs** (#516 search screen, #511 Suite D, #502 Suite B, #396 pipeline): they share no files with this change.
- **Residual port race, out of scope.** `freePorts` releases the ports before `run.sh` or a preflight test binds them. Another process could, in theory, grab one in that window (for example a parallel test file binding port 0). #513 is only about the two ports being equal. Do not widen scope. If that race is ever seen, file it as a new issue.
