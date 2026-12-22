# Nightly E2E: one agent-ready issue per failing test (#586) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task, inline in one session (no sub-agents). Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** When a nightly E2E job fails, the report job files or updates one `agent-ready` issue per failing test (deduplicated by a hidden marker), comments "passed" on open per-test issues whose test passed, and links them from the nightly tracker (#545) instead of repeating commit lists.

**Architecture:** A new bash + jq filer `scripts/ci/nightly-e2e-tests.sh` with two subcommands: `parse` (offline, pure: artifacts directory in, JSON out; the parsing rules live in `scripts/ci/nightly-e2e-parse.jq`, the issue text in `scripts/ci/nightly-e2e-render.jq`) and `file` (all `gh` side effects). The existing reporter `scripts/e2e/nightly-report.sh` (#529) computes the job results and the last green nightly as before, then calls the filer (path injectable through `E2E_TEST_FILER`) and posts the filer's per-issue lines on the tracker. Both scripts are tested from Dart in `app/test/tool/` by running the real script against a stub `gh` first on `PATH` (the existing pattern of `e2e_nightly_report_test.dart`), so no test calls GitHub.

**Tech Stack:** bash, `jq` (1.7 on `ubuntu-latest`, 1.8 on the dev host; the code uses nothing newer than 1.6), `gh` CLI, GitHub Actions YAML, Dart `flutter_test` + `package:yaml` for tests.

**Spec:** GitHub issue #586 (`gh issue view 586 --repo Maortz/allergy-detector`). Its checklist is copied into Global Constraints.

## State at hand-off

- `<repo>` is the repository root (the main checkout). Leave it on `master` and untouched; never commit or delete its untracked `.claude/jobs/`.
- Branch `agent/issue-586-nightly-per-test-issues` and worktree `<wt>` = `<repo>/.claude/worktrees/issue-586` already exist (from `origin/master` at `e32b5a6`). This plan is the branch's first commit. **Start at Task 1** and work only in `<wt>`.
- `<scratch>`: any new, empty temporary directory outside the repo (your session scratchpad). Patches, commit messages and downloaded logs go there, never into the repo.
- Flutter: `$HOME/development/flutter/bin/flutter` (not on `PATH`). Run it from the worktree's `app/`: `env -C <wt>/app $HOME/development/flutter/bin/flutter ...`.
- Host rule: ONE shell command per tool call. No `&&`, `;` or `|` chaining. Use `git -C <path>` instead of `cd`.
- **Never** dispatch the workflow (`gh workflow run`), and **never** create a test issue, label or comment in the repo to try this out. Verification is the Dart tests, `flutter analyze` and the YAML parse check. `actionlint`, `yamllint` and `shellcheck` are not installed: do not install them. Do not touch the hosted Supabase project or the shared local stack on port 54321 (nothing in this plan needs either).
- Every commit message ends with exactly this trailer line (after a blank line), and nothing after it:
  `Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>`
  Write the message to `<scratch>/msg.txt` with the Write tool and commit with `git -C <wt> commit -F <scratch>/msg.txt`. Before pushing, check every commit of the branch with `git -C <wt> log origin/master..HEAD --format=%B` (or `git -C <wt> log -1 --format=%B` after each commit).
- Never write a bare `@name` in GitHub text (wrap it in backticks). Never write absolute local paths (anything under the home directory) into committed files, the PR body or issue comments: use `<repo>` / `$HOME/...`.
- No screen is affected (CI-only change): `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` is **not** updated (A6 skipped).
- Baseline: with this plan's code applied, the planner ran `flutter analyze lib test` (No issues found), the three tool test files (all pass) and `flutter test --exclude-tags golden` (+2404 ~14: all other tests passed). Any failure you see is yours to fix.

### Extracting the exact code blocks from this plan

Every new file and patch below sits in a fence opened by `~~~~~ file=<name>` and closed by `~~~~~`. Do **not** retype them: extract each one byte for byte with this command (one command; `<plan>` is `<wt>/docs/superpowers/plans/2026-12-22-issue-586-nightly-per-test-issues.md`):

```bash
python3 -c 'import re,sys; t=open(sys.argv[1],encoding="utf-8").read(); m=re.search(r"^~~~~~ file="+re.escape(sys.argv[2])+r"\n(.*?)^~~~~~$",t,re.S|re.M); open(sys.argv[3],"w",encoding="utf-8").write(m.group(1))' <plan> <name> <destination>
```

New files are extracted straight to their path in `<wt>`. Patches are extracted to `<scratch>/<name>` and applied with `git -C <wt> apply --check <scratch>/<name>`, then `git -C <wt> apply <scratch>/<name>`.

## Source decision: artifacts, not job logs

Checked on the failing nightly run 51021071917 (2026-12-22), read-only:

- Both platforms print the failures through `integrationDriver` (`app/test_driver/integration_test.dart`, Flutter's `integration_test_driver_extended.dart`) as one block per test: `Failure Details:` / `Failure in method: <test description>` / the details (exception banner, message, stack, `The test description was:`) / `end of failure <n>`. Web additionally prints `result {"result":"false","failureDetails":["{\"methodName\":...,\"details\":...}"]...}`; Android does not (`grep -c "Z result {"` on the Android log is 0). So the `Failure in method:` block is the one format both share, and Flutter's own code (`Response.formattedFailureDetails` in `integration_test/lib/common.dart`) defines it.
- `run.sh` tees each suite's `flutter drive` output into `build/e2e/<ts>/<platform>/<suite>/flutter_drive.log`, which every job uploads (`e2e-web-<run>-<attempt>`, `e2e-android-<run>-<attempt>`) and `report-nightly` already downloads into `nightly-artifacts/<artifact>/<ts>/...`. The web artifact's `web/suite_c_test/flutter_drive.log` was compared with the job log (`gh run view --log-failed`) minus the `<job>\t<step>\t<timestamp> ` prefix: byte-identical.
- Chosen source: the artifact logs. They are already split per platform (directory) and suite (directory name, matching `summary.txt`), carry no timestamp prefixes, need no extra API call or permission, and the `summary.txt` `PASS`/`FAIL` lines say which suites ran, which the "passed" comments need. Android's device-side copy of the exception (`I/flutter ( 5977): ══╡ EXCEPTION ...`) never starts a line with `Failure in method: `, so it is not double-counted.
- No workflow permission or step change is needed: `report-nightly` already has `actions: read`, `contents: read`, `issues: write` and downloads `*-${{ github.run_id }}-${{ github.run_attempt }}`. Only comments and the step name change in `e2e.yml`.
- Labels verified to exist: `agent-ready`, `area:infra`, `nightly-e2e-failure` (on #545, #586, #587, #588).

## Global Constraints

- Extract each failing test from the job output: test id and description (e.g. `ADM-03`), platform (web / android), suite file, the first lines of the exception, and the failing source line from the stack when present.
- Deduplicate by test id with the hidden marker `<!-- nightly-e2e-test:<ID> -->`, searched in open and closed issues. Open issue: comment for the new failing run. Closed issue: reopen it. None: create.
- New issue labels: exactly `agent-ready`, `nightly-e2e-failure`, `area:infra`. Never `needs-human-decision` (maintainer decision 2026-12-22: every such issue is `agent-ready`).
- Body: run link, commit, last-green nightly and the commit range, the failing test details, the artifact name holding screenshots and logs, and local repro `scripts/e2e/run.sh <web|android> <suite>` from the repo root with a scratch `SUPABASE_WORKDIR`, never the shared local stack.
- A passing test with an open issue: comment that it passed in that run; never close.
- #545 stays the single nightly tracker, updated with links to the per-test issues instead of commit lists.
- A flaky test never gets a second issue for the same test id: comment on the existing one.
- A malformed log still files the suite-level fallback issue.
- Unit tests: a log with two failures on two platforms, a log with none, a malformed log, marker/dedup logic (open → comment, closed → reopen, none → create), the passed comment.
- Out of scope: promoting E2E jobs to blocking; fixing the failures themselves; per-test issues for goldens (goldens stay listed on the tracker only).
- `nightly-report.sh` itself still never contains the string `agent-ready` (the tracker is not pipeline work); the filer is the only place that adds it.

## Review Focus

- Re-running a nightly (attempt 2): every per-test issue and the tracker get one more comment. Accepted and documented in `docs/testing/e2e-ci.md`; no test.
- A catastrophic nightly (e.g. a broken harness failing every test): capped at 10 new issues per run (`E2E_MAX_NEW_ISSUES`), the rest listed on the tracker. Pinned by `caps the new issues per run and lists the rest for the tracker` (Task 2).
- More than 100 labelled issues over time: the issue list is paginated (`page=1..10`). Pinned by `reads the second page of issues before deciding to open one` (Task 2).
- Issues filed by hand before this change (#587 ADM-03, #588 ADD-05 carry the label but no marker): reused by a test-id title match so tonight's nightly does not duplicate them. Pinned by `an open hand-filed issue naming the test id in its title is reused` (Task 2).
- The tracker lookup: today `nightly-report.sh` takes the newest open labelled issue (`[0]`), which is now #588, not #545. Task 3 selects the tracker by title or marker. Pinned by `a per-test issue with the label is never taken for the tracker` (Task 3).
- Someone removes the `nightly-e2e-failure` label from a per-test issue: the filer no longer sees it and opens a new one for that test id. Accepted (documented by the label-based listing); no test.

## File Structure

- Create `scripts/ci/nightly-e2e-parse.jq`: parses one `flutter_drive.log` into failure objects (pure).
- Create `scripts/ci/nightly-e2e-render.jq`: issue title, new-issue body and comment markdown (pure).
- Create `scripts/ci/nightly-e2e-tests.sh` (mode 755): `parse` and `file` subcommands; the only file that calls `gh` for per-test issues.
- Create `app/test/tool/fixtures/nightly_e2e/web_suite_c_test_flutter_drive.txt` and `android_suite_c_test_flutter_drive.txt`: trimmed real logs of run 51021071917 (`.txt`, because `app/.gitignore` ignores `*.log`).
- Create `app/test/tool/nightly_e2e_tests_test.dart`: parser and filer tests (25 tests).
- Modify `scripts/e2e/nightly-report.sh` and `app/test/tool/e2e_nightly_report_test.dart`: tracker selection, filer call, per-test section, commit list moved to the per-test issues.
- Modify `.github/workflows/e2e.yml` (comments and one step name) and `app/test/tool/e2e_workflow_test.dart` (one test).
- Modify `docs/testing/e2e-ci.md`: new section `## Per-test issues (#586)` and the tracker changes.

---

### Task 1: Real-log fixtures

**Files:**
- Create: `app/test/tool/fixtures/nightly_e2e/web_suite_c_test_flutter_drive.txt`
- Create: `app/test/tool/fixtures/nightly_e2e/android_suite_c_test_flutter_drive.txt`

**Interfaces:**
- Produces: the two fixture files used by Task 2 (`fixture('web_suite_c_test_flutter_drive.txt')`, `fixture('android_suite_c_test_flutter_drive.txt')`) and Task 3.

The fixtures are the failing `suite_c_test` excerpts of run 51021071917, cut from the job logs with the `<job>\t<step>\t<timestamp> ` prefix removed (identical to the artifact's `flutter_drive.log` lines).

- [ ] **Step 1: Download the web job log**

Run: `gh run view 51021071917 --repo Maortz/allergy-detector --log-failed --job 157520942382 > <scratch>/web.log`
Expected: exit 0; `wc -l <scratch>/web.log` prints 1468.

- [ ] **Step 2: Download the Android job log**

Run: `gh run view 51021071917 --repo Maortz/allergy-detector --log-failed --job 157520941970 > <scratch>/android.log`
Expected: exit 0.

- [ ] **Step 3: Check the line numbers before cutting**

Run: `sed -n -e '1208p' -e '1246p' -e '1349p' <scratch>/web.log`
Expected (after the tab-separated prefix): `Screenshot not supported for Web Server.`, `result {"result":"false",...`, `Application finished.`

Run: `sed -n -e '2238p' -e '2276p' -e '2308p' -e '2335p' <scratch>/android.log`
Expected: `I/flutter ( 5977): 01:07 +16 ~4: Admin ADM-03 admin brands: ...`, `I/flutter ( 5977): 02:00 +19 ~4 -1: Some tests failed.`, `Failure Details:`, `Screenshot written to .../android/suite_c_test/failure_screenshots/drive_01.png`.
If any line differs, locate the same lines with `grep -n` and use those numbers below.

- [ ] **Step 4: Create the fixture directory**

Run: `mkdir -p <wt>/app/test/tool/fixtures/nightly_e2e`

- [ ] **Step 5: Cut the web fixture** (web lines 1208-1209: launch lines; 1246-1349: the `result` JSON line, both failure blocks, `Application finished.`)

Run: `sed -n -E -e '1208,1209{s/^[^\t]*\t[^\t]*\t[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9:.]+Z ?//;p}' -e '1246,1349{s/^[^\t]*\t[^\t]*\t[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9:.]+Z ?//;p}' <scratch>/web.log > <wt>/app/test/tool/fixtures/nightly_e2e/web_suite_c_test_flutter_drive.txt`

- [ ] **Step 6: Cut the Android fixture** (Android lines 2238-2276: the device-side `I/flutter` run of ADM-03 including its exception copy; 2308-2335: the driver's `Failure Details:` block and the failure screenshot line; the 31 `E2E screenshot written` lines in between are dropped)

Run: `sed -n -E -e '2238,2276{s/^[^\t]*\t[^\t]*\t[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9:.]+Z ?//;p}' -e '2308,2335{s/^[^\t]*\t[^\t]*\t[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9:.]+Z ?//;p}' <scratch>/android.log > <wt>/app/test/tool/fixtures/nightly_e2e/android_suite_c_test_flutter_drive.txt`

- [ ] **Step 7: Verify both fixtures byte for byte**

Run: `sha256sum <wt>/app/test/tool/fixtures/nightly_e2e/web_suite_c_test_flutter_drive.txt <wt>/app/test/tool/fixtures/nightly_e2e/android_suite_c_test_flutter_drive.txt`
Expected:
```
d8ced6f50bc50aaebf38032c7900b35a61d0127c1e64c88b9645ac262eb5582a  .../web_suite_c_test_flutter_drive.txt
362bf822efe59490988013674a7b95c96236b2be82eec1914de186fdb754a67e  .../android_suite_c_test_flutter_drive.txt
```
(106 and 67 lines.) If a checksum differs only because Step 3 needed other line numbers, check that the web file starts with `Screenshot not supported for Web Server.` and ends with `Application finished.`, and the Android file starts with the `01:07 +16 ~4: Admin ADM-03` line and ends with the `Screenshot written to` line.

- [ ] **Step 8: Confirm git sees them (not ignored)**

Run: `git -C <wt> status --short --untracked-files=all app/test/tool/fixtures`
Expected: two `??` lines. (No commit yet: they are committed with Task 2.)

---

### Task 2: The per-test filer (`scripts/ci/`) and its tests

**Files:**
- Create: `scripts/ci/nightly-e2e-parse.jq`
- Create: `scripts/ci/nightly-e2e-render.jq`
- Create: `scripts/ci/nightly-e2e-tests.sh` (mode 755)
- Test: `app/test/tool/nightly_e2e_tests_test.dart`

**Interfaces:**
- Consumes: Task 1 fixtures.
- Produces (Task 3 relies on these exactly):
  - `scripts/ci/nightly-e2e-tests.sh parse <artifacts dir> [web|android ...]` → stdout one JSON object `{"failures": [F...], "ran": [{"platform","suite","status":"PASS"|"FAIL","parsed":bool}]}`, exit 0, no network. `F` = `{kind: "test"|"suite"|"job", key, id, method, platform, suite, artifact, exception: [string], source, suite_line, details}`. Keys: test id (`ADM-03`), else `<suite>/<slug of description>`; fallbacks `suite:<suite>` and `job:<platform>`.
  - `scripts/ci/nightly-e2e-tests.sh file` with env `GH_REPO`, `E2E_RUN_ID`, `E2E_HEAD_SHA` (required, else exit 2 before any `gh` call), `E2E_ARTIFACTS_DIR`, `E2E_SERVER_URL`, `E2E_FAILED_PLATFORMS` (space-separated, e.g. `web android`), `E2E_RANGE_MD_FILE` (comment text: last green nightly + range link), `E2E_COMMITS_MD_FILE` (new-issue text: the same plus the commit list), `E2E_MAX_NEW_ISSUES` (default 10). Stdout: one markdown line per issue, e.g. ``- #587 `ADM-03` (android, web): failed again, commented``, ``- #901 `ADD-05` (web): new issue``, ``failed again, reopened``, ``passed in this run``. Exit 1 if a `gh` write failed or the issue list could not be read; 0 otherwise.
  - Markers: `<!-- nightly-e2e-test:<key> -->`, `<!-- nightly-e2e-suite:<suite> -->` (issue body), `<!-- nightly-e2e-run:<run id> -->` (comments).
  - `gh` calls: `gh api "repos/$repo/issues?labels=nightly-e2e-failure&state=all&per_page=100&page=<n>"` (only the endpoint, the stub keys on it), `gh issue create --repo R --title T --label agent-ready --label nightly-e2e-failure --label area:infra --body-file F`, `gh issue comment N --repo R --body-file F`, `gh issue reopen N --repo R`, `gh issue edit N --repo R --add-label agent-ready`, `gh label create nightly-e2e-failure ...` (errors ignored).

Behavior the tests pin (read the test file for every exact string):
- Parsing: blocks from `Failure in method: ` to `end of failure <n>` (a block cut off before its end still counts); the id is the leading `[A-Z][A-Z0-9]{1,7}-[0-9]{1,3}`; exception = lines after the `EXCEPTION CAUGHT BY` banner up to the first blank line or `When the exception was thrown`, max 8; `source` = first stack frame under `integration_test/` in either the VM form `(file:///.../integration_test/<path>:<l>:<c>)` or the web DDC form `<path> <l>:<c>` (not `dart-sdk/`, `package:`, `dart:`), normalized to `integration_test/<path>:<l>:<c>`; `suite_line` = first such frame in `integration_test/<suite>.dart`; `details` = the block's first 40 lines.
- Lookup: the marker wins (open over closed, then the newest); else an open issue without any test marker whose title contains the test id as a word (not the tracker title); else create. Groups by key: ADM-03 failing on web and Android is one issue (`Platforms: android, web`).
- Passed: an open issue with a test marker whose key did not fail, and whose suite (from `<!-- nightly-e2e-suite: -->`, or the `suite:` key) has a `parsed` result on some platform this run (a `job:<p>` key: platform `p` has any `summary.txt` line) gets the "passed" comment. Never a close.
- Titles: `[nightly-e2e] <description without @, max 100 chars>`, `[nightly-e2e] <suite> failed without a per-test result`, `[nightly-e2e] E2E <platform> job failed before any suite result`.

- [ ] **Step 1: Write the failing test file**

Extract block `nightly_e2e_tests_test.dart` to `<wt>/app/test/tool/nightly_e2e_tests_test.dart` (command in "Extracting the exact code blocks").

~~~~~ file=nightly_e2e_tests_test.dart
// Tests for scripts/ci/nightly-e2e-tests.sh (issue #586). `parse` is offline
// and is checked on trimmed real logs of nightly run 51021071917 (fixtures/
// nightly_e2e/). `file` runs the REAL script with a stub `gh` first on PATH
// that serves canned API responses (fixtures keyed by endpoint), so GitHub is
// never called and no issue, comment or label is ever created.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

final String scriptPath = File('../scripts/ci/nightly-e2e-tests.sh').absolute.path;
final String fixtureDir = File('test/tool/fixtures/nightly_e2e').absolute.path;

const String repo = 'o/r';
const String runId = '1000';
const String headSha = 'cccccccccccccccccccccccccccccccccccccccc';
const String issuesEndpoint =
    'repos/o/r/issues?labels=nightly-e2e-failure&state=all&per_page=100&page=1';
const String webArtifact = 'e2e-web-1000-1';
const String androidArtifact = 'e2e-android-1000-1';
const String suiteCPass = 'PASS web e2e_poc_test\nFAIL web suite_c_test\nPASS web suite_d_test\n';

String fixture(String name) => File('$fixtureDir/$name').readAsStringSync();

class FilerEnv {
  FilerEnv._(this.root);

  final Directory root;

  String get stubs => '${root.path}/stubs';
  String get state => '${root.path}/state';
  String get fixtures => '${root.path}/fixtures';
  String get artifacts => '${root.path}/artifacts';

  static FilerEnv create() {
    final env = FilerEnv._(Directory.systemTemp.createTempSync('nightly_e2e_tests_test'));
    for (final dir in [env.stubs, env.state, env.fixtures, env.artifacts]) {
      Directory(dir).createSync(recursive: true);
    }
    final gh = File('${env.stubs}/gh');
    gh.writeAsStringSync(r'''#!/bin/bash
echo "gh $*" >> "$STUB_STATE/calls.log"
if [ "$1" = api ]; then
  f="$STUB_FIXTURES/$(printf '%s' "$2" | tr -c 'A-Za-z0-9' '_').json"
  if [ ! -f "$f" ]; then echo "stub gh: no fixture for $2" >&2; exit 1; fi
  cat "$f"
  exit 0
fi
if [ "$1 $2" = "label create" ]; then exit 0; fi
if [ -n "${STUB_FAIL:-}" ] && [ "$1 $2" = "$STUB_FAIL" ]; then echo "stub gh: $STUB_FAIL failed" >&2; exit 1; fi
n=$(cat "$STUB_STATE/count" 2>/dev/null || echo 0)
n=$((n + 1))
echo "$n" > "$STUB_STATE/count"
while [ $# -gt 0 ]; do
  if [ "$1" = --body-file ]; then cp "$2" "$STUB_STATE/body-$n.md"; fi
  shift
done
echo "https://github.com/o/r/issues/$((900 + n))"
''');
    Process.runSync('chmod', ['+x', gh.path]);
    return env;
  }

  /// Serves [json] for `gh api <endpoint>`.
  void serve(String endpoint, Object? json) => File(
          '$fixtures/${endpoint.replaceAll(RegExp('[^A-Za-z0-9]'), '_')}.json')
      .writeAsStringSync(jsonEncode(json));

  void issues(List<Map<String, Object?>> list) => serve(issuesEndpoint, list);

  void writeArtifact(String path, String content) {
    final f = File('$artifacts/$path');
    f.parent.createSync(recursive: true);
    f.writeAsStringSync(content);
  }

  /// The real failing nightly 51021071917: suite_c_test failed on both
  /// platforms (web: ADD-05 + ADM-03, android: ADM-03).
  void realNightly() {
    writeArtifact('$webArtifact/20261222T092336Z/summary.txt', suiteCPass);
    writeArtifact('$webArtifact/20261222T092336Z/web/suite_c_test/flutter_drive.log',
        fixture('web_suite_c_test_flutter_drive.txt'));
    writeArtifact('$androidArtifact/20261222T092605Z/summary.txt',
        'PASS android e2e_poc_test\nFAIL android suite_c_test\nPASS android suite_d_test\n');
    writeArtifact('$androidArtifact/20261222T092605Z/android/suite_c_test/flutter_drive.log',
        fixture('android_suite_c_test_flutter_drive.txt'));
  }

  String get calls {
    final f = File('$state/calls.log');
    return f.existsSync() ? f.readAsStringSync() : '';
  }

  List<String> callLines(String prefix) =>
      calls.split('\n').where((l) => l.startsWith(prefix)).toList();

  /// Body of the n-th gh write call (1-based).
  String body(int n) => File('$state/body-$n.md').readAsStringSync();

  Future<Map<String, Object?>> parse([List<String> failedPlatforms = const []]) async {
    final r = await Process.run('/bin/bash', [scriptPath, 'parse', artifacts, ...failedPlatforms]);
    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
    return jsonDecode(r.stdout as String) as Map<String, Object?>;
  }

  Future<ProcessResult> file({Map<String, String> env = const {}, Set<String> unset = const {}}) {
    final environment = <String, String>{
      'PATH': '$stubs:/usr/bin:/bin',
      'HOME': root.path,
      'STUB_STATE': state,
      'STUB_FIXTURES': fixtures,
      'GH_REPO': repo,
      'E2E_RUN_ID': runId,
      'E2E_HEAD_SHA': headSha,
      'E2E_ARTIFACTS_DIR': artifacts,
      ...env,
    }..removeWhere((k, _) => unset.contains(k));
    return Process.run('/bin/bash', [scriptPath, 'file'],
        includeParentEnvironment: false, environment: environment);
  }

  void dispose() => root.deleteSync(recursive: true);
}

List<Map<String, Object?>> failuresOf(Map<String, Object?> parsed) =>
    (parsed['failures']! as List<Object?>).cast<Map<String, Object?>>();

Map<String, Object?> issue(int number, String state, String body, {String title = 'x'}) =>
    {'number': number, 'state': state, 'title': title, 'body': body};

String marker(String key) => '<!-- nightly-e2e-test:$key -->';

void main() {
  late FilerEnv e;
  setUp(() => e = FilerEnv.create());
  tearDown(() => e.dispose());

  test('is executable (nightly-report.sh runs it directly)', () {
    expect(Process.runSync('test', ['-x', scriptPath]).exitCode, 0);
  });

  group('parse', () {
    test('two failures on two platforms: real web and android logs of run 51021071917', () async {
      e.realNightly();
      final f = failuresOf(await e.parse());
      expect(f.map((x) => '${x['platform']} ${x['key']}'),
          unorderedEquals(['web ADD-05', 'web ADM-03', 'android ADM-03']));

      final add05 = f.singleWhere((x) => x['key'] == 'ADD-05');
      expect(add05['kind'], 'test');
      expect(add05['method'], 'ADD-05 step-1 lookup offline: submit still refuses a second product');
      expect(add05['suite'], 'suite_c_test');
      expect(add05['artifact'], webArtifact);
      expect(add05['exception'],
          ['The following StateError was thrown running a test:', 'Bad state: No element']);
      expect(add05['source'], 'integration_test/support/pages/add_product_page.dart:124:18');
      expect(add05['suite_line'], 'integration_test/suite_c_test.dart:248:14');

      final webAdm = f.singleWhere((x) => x['key'] == 'ADM-03' && x['platform'] == 'web');
      expect(webAdm['exception'], [
        'The following TestFailure was thrown running a test:',
        'Timed out after 0:00:45.000000 waiting for Found 0 widgets with',
        'text "המותג נשמר": []',
      ]);
      expect(webAdm['source'], 'integration_test/support/harness/e2e_waits.dart:18:7');
      expect(webAdm['suite_line'], isNull, reason: 'the web stack has no suite_c_test frame');

      final androidAdm = f.singleWhere((x) => x['platform'] == 'android');
      expect(androidAdm['artifact'], androidArtifact);
      expect(androidAdm['source'], 'integration_test/support/harness/e2e_waits.dart:18:7');
      expect(androidAdm['suite_line'], 'integration_test/suite_c_test.dart:508:7');
      expect(androidAdm['details'], contains('#1      main.<anonymous closure>'));

      final ran = (await e.parse())['ran']! as List<Object?>;
      expect(ran, hasLength(6));
      expect(ran, contains(equals({'platform': 'web', 'suite': 'suite_c_test', 'status': 'FAIL', 'parsed': true})));
      expect(ran, contains(equals({'platform': 'android', 'suite': 'e2e_poc_test', 'status': 'PASS', 'parsed': true})));
    });

    test('a run with no failure yields none', () async {
      e.writeArtifact('$webArtifact/20261222T092336Z/summary.txt', 'PASS web e2e_poc_test\nPASS web suite_c_test\n');
      e.writeArtifact('$webArtifact/20261222T092336Z/web/suite_c_test/flutter_drive.log',
          'result {"result":"true","failureDetails":[]}\nAll tests passed.\n');
      final parsed = await e.parse(['web']);
      expect(failuresOf(parsed), isEmpty);
      expect(parsed['ran'], hasLength(2));
    });

    test('no artifacts at all: an empty result, not an error', () async {
      final r = await Process.run('/bin/bash', [scriptPath, 'parse', '${e.root.path}/missing']);
      expect(r.exitCode, 0, reason: '${r.stderr}');
      expect(jsonDecode(r.stdout as String), {'failures': <Object>[], 'ran': <Object>[]});
    });

    test('a malformed log still yields the suite-level fallback with its last lines', () async {
      e.writeArtifact('$webArtifact/20261222T092336Z/summary.txt', 'FAIL web suite_c_test\n');
      // Cut before "Failure Details:" (e.g. the suite timed out).
      e.writeArtifact('$webArtifact/20261222T092336Z/web/suite_c_test/flutter_drive.log',
          fixture('web_suite_c_test_flutter_drive.txt').split('\n').take(2).join('\n'));
      final f = failuresOf(await e.parse(['web']));
      expect(f, hasLength(1));
      expect(f.single['kind'], 'suite');
      expect(f.single['key'], 'suite:suite_c_test');
      expect(f.single['platform'], 'web');
      expect(f.single['artifact'], webArtifact);
      expect(f.single['exception'].toString(), contains('no "Failure in method:" block'));
      expect(f.single['details'], contains('Launching integration_test/suite_c_test.dart on Web Server'));
    });

    test('a FAIL suite whose log is missing yields the suite-level fallback', () async {
      e.writeArtifact('$androidArtifact/20261222T092605Z/summary.txt', 'FAIL android suite_a_test\n');
      final f = failuresOf(await e.parse());
      expect(f.single['key'], 'suite:suite_a_test');
      expect(f.single['exception'], ['flutter_drive.log is missing from the artifact.']);
    });

    test('a block cut off before "end of failure" still yields its test', () async {
      e.writeArtifact('$androidArtifact/20261222T092605Z/summary.txt', 'FAIL android suite_c_test\n');
      final log = fixture('android_suite_c_test_flutter_drive.txt');
      e.writeArtifact('$androidArtifact/20261222T092605Z/android/suite_c_test/flutter_drive.log',
          log.substring(0, log.indexOf('end of failure 1')));
      final f = failuresOf(await e.parse());
      expect(f.single['key'], 'ADM-03');
      expect(f.single['suite_line'], 'integration_test/suite_c_test.dart:508:7');
    });

    test('a failed platform without any summary.txt yields the job-level fallback', () async {
      e.writeArtifact('$webArtifact/20261222T092336Z/summary.txt', 'PASS web suite_c_test\n');
      Directory('${e.artifacts}/$androidArtifact').createSync();
      final f = failuresOf(await e.parse(['web', 'android']));
      expect(f.single['kind'], 'job');
      expect(f.single['key'], 'job:android');
      expect(f.single['artifact'], androidArtifact);
      expect(f.single['suite'], isNull);
    });

    test('a test without an id is keyed by suite and description', () async {
      e.writeArtifact('$webArtifact/20261222T092336Z/summary.txt', 'FAIL web e2e_poc_test\n');
      e.writeArtifact('$webArtifact/20261222T092336Z/web/e2e_poc_test/flutter_drive.log',
          'Failure Details:\nFailure in method: app launches into onboarding\nBoom\nend of failure 1\n');
      final f = failuresOf(await e.parse());
      expect(f.single['key'], 'e2e_poc_test/app-launches-into-onboarding');
      expect(f.single['id'], isNull);
      expect(f.single['exception'], ['Boom']);
    });
  });

  group('file', () {
    test('exits 2 when a required variable is missing, before calling gh', () async {
      final r = await e.file(unset: {'E2E_RUN_ID'});
      expect(r.exitCode, 2);
      expect(r.stderr, contains('E2E_RUN_ID is not set'));
      expect(e.calls, isEmpty);
    });

    test('no issue yet: one agent-ready issue per test id, across both platforms', () async {
      e.realNightly();
      e.issues([]);
      final commits = File('${e.root.path}/commits.md')
        ..writeAsStringSync('Last nightly where these jobs passed: R (commit aaaaaaa).\n\n- 1234567 `fix: x`');
      final r = await e.file(env: {'E2E_COMMITS_MD_FILE': commits.path, 'E2E_FAILED_PLATFORMS': 'web android'});
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
      final creates = e.callLines('gh issue create');
      expect(creates, hasLength(2), reason: 'ADD-05 and ADM-03; ADM-03 failed on two platforms');
      for (final c in creates) {
        expect(c, contains('--label agent-ready --label nightly-e2e-failure --label area:infra'));
        expect(c, isNot(contains('needs-human-decision')));
      }
      expect(creates[0], contains('--title [nightly-e2e] ADD-05 step-1 lookup offline: submit still refuses a second product '));
      expect(creates[1], contains('--title [nightly-e2e] ADM-03 admin brands: search filters, add brand, toggle verified '));

      final adm = e.body(2);
      expect(adm, startsWith('${marker('ADM-03')}\n<!-- nightly-e2e-suite:suite_c_test -->\n'));
      expect(adm, contains('- Platforms: android, web'));
      expect(adm, contains('- Suite: `app/integration_test/suite_c_test.dart`'));
      expect(adm, contains('- Run: https://github.com/o/r/actions/runs/1000'));
      expect(adm, contains('- Commit: https://github.com/o/r/commit/$headSha'));
      expect(adm, contains('`$androidArtifact`, `$webArtifact`'));
      expect(adm, contains('gh run download 1000 --repo o/r --name <artifact>'));
      expect(adm, contains('### android: `ADM-03 admin brands: search filters, add brand, toggle verified`'));
      expect(adm, contains('Failing line: `integration_test/support/harness/e2e_waits.dart:18:7` (in the suite: `integration_test/suite_c_test.dart:508:7`)'));
      expect(adm, contains('Timed out after 0:00:45.000000 waiting for Found 0 widgets with'));
      expect(adm, contains('- 1234567 `fix: x`'));
      expect(adm, contains('SUPABASE_WORKDIR=/tmp/e2e-stack E2E_ENV_FILE=/tmp/e2e-stack/e2e.env.json scripts/e2e/run.sh android integration_test/suite_c_test.dart'));
      expect(adm, contains('scripts/e2e/run.sh web integration_test/suite_c_test.dart'));
      expect(adm, contains('never the shared local stack on port 54321'));

      expect(r.stdout, contains('- #901 `ADD-05` (web): new issue'));
      expect(r.stdout, contains('- #902 `ADM-03` (android, web): new issue'));
      expect(e.callLines('gh issue comment'), isEmpty);
    });

    test('an open issue with the marker gets a comment, never a second issue (flaky test)', () async {
      e.realNightly();
      e.issues([issue(587, 'open', '${marker('ADM-03')}\nold'), issue(588, 'open', '${marker('ADD-05')}\nold')]);
      final range = File('${e.root.path}/range.md')..writeAsStringSync('Range: https://github.com/o/r/compare/a...c');
      final r = await e.file(env: {'E2E_RANGE_MD_FILE': range.path});
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
      expect(e.callLines('gh issue create'), isEmpty);
      expect(e.callLines('gh issue comment'),
          [startsWith('gh issue comment 588 --repo o/r --body-file '), startsWith('gh issue comment 587 --repo o/r --body-file ')]);
      final c = e.body(2);
      expect(c, startsWith('<!-- nightly-e2e-run:1000 -->\n`ADM-03` failed again in nightly run https://github.com/o/r/actions/runs/1000 (commit `ccccccc`) on android, web.'));
      expect(c, contains('Range: https://github.com/o/r/compare/a...c'));
      expect(c, isNot(contains('<details>')));
      expect(r.stdout, contains('- #587 `ADM-03` (android, web): failed again, commented'));
    });

    test('a closed issue with the marker is reopened and commented', () async {
      e.realNightly();
      e.issues([issue(587, 'closed', marker('ADM-03')), issue(588, 'open', marker('ADD-05'))]);
      final r = await e.file();
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
      expect(e.callLines('gh issue reopen'), ['gh issue reopen 587 --repo o/r']);
      expect(e.callLines('gh issue edit'), ['gh issue edit 587 --repo o/r --add-label agent-ready']);
      expect(e.callLines('gh issue comment 587'), hasLength(1));
      expect(e.callLines('gh issue create'), isEmpty);
      expect(r.stdout, contains('- #587 `ADM-03` (android, web): failed again, reopened'));
    });

    test('an open issue wins over a closed one with the same marker', () async {
      e.realNightly();
      e.issues([issue(600, 'closed', marker('ADM-03')), issue(590, 'open', marker('ADM-03')), issue(588, 'open', marker('ADD-05'))]);
      final r = await e.file();
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
      expect(e.callLines('gh issue comment 590'), hasLength(1));
      expect(e.callLines('gh issue reopen'), isEmpty);
    });

    test('reads the second page of issues before deciding to open one', () async {
      e.realNightly();
      e.issues([for (var n = 1; n <= 100; n++) issue(n, 'closed', marker('OLD-$n'))]);
      e.serve('repos/o/r/issues?labels=nightly-e2e-failure&state=all&per_page=100&page=2',
          [issue(587, 'closed', marker('ADM-03')), issue(588, 'open', marker('ADD-05'))]);
      final r = await e.file();
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
      expect(e.callLines('gh issue create'), isEmpty);
      expect(e.callLines('gh issue reopen'), ['gh issue reopen 587 --repo o/r']);
      expect(e.callLines('gh issue comment 588'), hasLength(1));
    });

    test('an open hand-filed issue naming the test id in its title is reused', () async {
      e.realNightly();
      e.issues([
        issue(545, 'open', '## Nightly E2E failed', title: '[nightly-e2e] Nightly E2E run failed'),
        issue(587, 'open', 'no marker', title: '[e2e] ADM-03 admin brands: add-brand never shows the toast'),
        issue(588, 'open', 'no marker', title: "[e2e] ADD-05 offline: step-1 'continue' button not found"),
      ]);
      final r = await e.file();
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
      expect(e.callLines('gh issue create'), isEmpty);
      expect(e.callLines('gh issue comment').map((l) => l.split(' ')[3]), ['588', '587']);
    });

    test('a pull request carrying the marker is never taken for the issue', () async {
      e.realNightly();
      e.issues([
        {'number': 555, 'state': 'open', 'title': 'fix', 'body': marker('ADM-03'), 'pull_request': {'url': 'u'}},
        issue(588, 'open', marker('ADD-05')),
      ]);
      final r = await e.file();
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
      expect(e.callLines('gh issue create'), hasLength(1));
      expect(e.callLines('gh issue comment 555'), isEmpty);
    });

    test('a passing test with an open issue gets a "passed" comment, never a close', () async {
      e.writeArtifact('$webArtifact/20261222T092336Z/summary.txt', 'PASS web suite_c_test\nPASS web suite_d_test\n');
      e.issues([
        issue(587, 'open', '${marker('ADM-03')}\n<!-- nightly-e2e-suite:suite_c_test -->'),
        // Its suite did not run in this nightly: no comment.
        issue(589, 'open', '${marker('SRC-03')}\n<!-- nightly-e2e-suite:suite_b_test -->'),
        // Closed: no comment.
        issue(590, 'closed', '${marker('CMR-01')}\n<!-- nightly-e2e-suite:suite_c_test -->'),
        // The tracker has no test marker: no comment.
        issue(545, 'open', '## Nightly E2E failed', title: '[nightly-e2e] Nightly E2E run failed'),
      ]);
      final r = await e.file();
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
      expect(e.callLines('gh issue comment'), [startsWith('gh issue comment 587 --repo o/r --body-file ')]);
      expect(e.body(1), startsWith('`ADM-03` passed in nightly run https://github.com/o/r/actions/runs/1000 (commit `ccccccc`) on web.'));
      expect(e.calls, isNot(contains('close')));
      expect(r.stdout, contains('- #587 `ADM-03` (web): passed in this run'));
    });

    test('a test that failed again is not reported as passed', () async {
      e.realNightly();
      e.issues([issue(587, 'open', '${marker('ADM-03')}\n<!-- nightly-e2e-suite:suite_c_test -->'), issue(588, 'open', marker('ADD-05'))]);
      final r = await e.file();
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
      expect(r.stdout, isNot(contains('passed')));
    });

    test('an unparsable suite is never reported as passed', () async {
      e.writeArtifact('$webArtifact/20261222T092336Z/summary.txt', 'FAIL web suite_c_test\n');
      e.issues([
        issue(587, 'open', '${marker('ADM-03')}\n<!-- nightly-e2e-suite:suite_c_test -->'),
        issue(591, 'open', marker('suite:suite_c_test')),
      ]);
      final r = await e.file();
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
      expect(r.stdout, contains('- #591 `suite:suite_c_test` (web): failed again, commented'));
      expect(r.stdout, isNot(contains('passed')));
    });

    test('a malformed log files the suite-level fallback issue', () async {
      e.writeArtifact('$webArtifact/20261222T092336Z/summary.txt', 'FAIL web suite_c_test\n');
      e.writeArtifact('$webArtifact/20261222T092336Z/web/suite_c_test/flutter_drive.log', 'garbage\n');
      e.issues([]);
      final r = await e.file();
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
      expect(e.callLines('gh issue create').single,
          contains('--title [nightly-e2e] suite_c_test failed without a per-test result --label agent-ready'));
      expect(e.body(1), startsWith('${marker('suite:suite_c_test')}\n<!-- nightly-e2e-suite:suite_c_test -->\n'));
      expect(e.body(1), contains('garbage'));
    });

    test('caps the new issues per run and lists the rest for the tracker', () async {
      e.realNightly();
      e.issues([]);
      final r = await e.file(env: {'E2E_MAX_NEW_ISSUES': '1'});
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
      expect(e.callLines('gh issue create'), hasLength(1));
      expect(r.stdout, contains('- `ADM-03` (android, web): not filed, over the limit of 1 new issues per run'));
    });

    test('a failing gh write is reported, the rest is still filed, and it exits 1', () async {
      e.realNightly();
      e.issues([issue(587, 'open', marker('ADM-03'))]);
      final r = await e.file(env: {'STUB_FAIL': 'issue create'});
      expect(r.exitCode, 1);
      expect(r.stdout, contains('- `ADD-05` (web): could not open the issue; see the report job log'));
      expect(r.stdout, contains('- #587 `ADM-03` (android, web): failed again, commented'));
      expect(r.stderr, contains('stub gh: issue create failed'));
    });

    test('cannot list the issues: files nothing and exits 1', () async {
      e.realNightly();
      final r = await e.file();
      expect(r.exitCode, 1);
      expect(r.stdout, contains('Could not list the nightly-e2e-failure issues'));
      expect(e.callLines('gh issue'), isEmpty);
    });

    test('test descriptions cannot mention anyone in the title', () async {
      e.writeArtifact('$webArtifact/20261222T092336Z/summary.txt', 'FAIL web suite_x_test\n');
      e.writeArtifact('$webArtifact/20261222T092336Z/web/suite_x_test/flutter_drive.log',
          'Failure in method: XYZ-01 pings @someone\nBoom ``` x\nend of failure 1\n');
      e.issues([]);
      final r = await e.file();
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
      expect(e.callLines('gh issue create').single, contains('--title [nightly-e2e] XYZ-01 pings someone '));
      expect(e.body(1), contains('- Test: `XYZ-01 pings @someone`'));
      expect(e.body(1), contains("Boom ''' x"));
    });
  });
}
~~~~~

- [ ] **Step 2: Run it to verify it fails**

Run: `env -C <wt>/app $HOME/development/flutter/bin/flutter test test/tool/nightly_e2e_tests_test.dart`
Expected: FAIL (`is executable` fails and the `parse` tests fail with a non-zero exit: `scripts/ci/nightly-e2e-tests.sh` does not exist yet).

- [ ] **Step 3: Create the parser**

Extract block `nightly-e2e-parse.jq` to `<wt>/scripts/ci/nightly-e2e-parse.jq` (create `<wt>/scripts/ci` first with `mkdir -p <wt>/scripts/ci`).

~~~~~ file=nightly-e2e-parse.jq
# Parses one suite's flutter_drive.log (issue #586). Run with
#   jq -R -s -c --arg platform P --arg suite S --arg artifact A -f nightly-e2e-parse.jq LOG
# Input: the whole log as one string. Output: one failure object per
# "Failure in method:" block. integrationDriver (app/test_driver/
# integration_test.dart) prints these blocks on web AND Android:
#   Failure Details:
#   Failure in method: <test description>
#   <details: exception, stack, test description>
#   end of failure <n>
# Device-side lines (Android logcat `I/flutter ( pid): ...`) never start with
# "Failure in method: ", so the device copy of an exception is ignored.

# Test id at the start of the description: ADM-03, AUDIT-01, POC-01.
def test_id:
  [capture("^(?<id>[A-Z][A-Z0-9]{1,7}-[0-9]{1,3})(?![A-Za-z0-9])") | .id][0];

def slug:
  ascii_downcase | gsub("[^a-z0-9]+"; "-") | sub("^-+"; "") | sub("-+$"; "") | .[0:60];

# A stack frame inside app/integration_test, as integration_test/<path>:<line>:<col>.
# Android (Dart VM): "#1  main.<fn> (file:///.../app/integration_test/suite_c_test.dart:508:7)"
# Web (DDC):         "suite_c_test.dart 248:14   <fn>" (paths relative to integration_test/)
def test_frame:
  ([capture("\\(file://[^)]*/integration_test/(?<f>[^):]+\\.dart):(?<l>[0-9]+):(?<c>[0-9]+)\\)")]
   + [capture("^(?<f>[^ ]+\\.dart) (?<l>[0-9]+):(?<c>[0-9]+)(\\s|$)")
      | select(.f | test("^(dart-sdk/|package:|dart:|org-dartlang)") | not)])
  | first(.[] | "integration_test/\(.f):\(.l):\(.c)") // empty;

# The exception text: the lines after the "EXCEPTION CAUGHT BY" banner up to
# the first blank line or the stack, at most 8 lines.
def exception_lines:
  [foreach .[] as $l ({stop: false, n: 0, out: null};
     if .stop then .out = null
     elif ($l | test("EXCEPTION CAUGHT BY")) then .out = null
     elif ($l | startswith("When the exception was thrown")) then .stop = true | .out = null
     elif $l == "" then (if .n > 0 then .stop = true else . end) | .out = null
     else .n += 1 | .out = $l end;
     .out // empty)]
  | .[0:8];

def blocks:
  split("\n") | map(sub("\r$"; ""))
  | reduce .[] as $l ({done: [], cur: null};
      if ($l | startswith("Failure in method: ")) then
        (if .cur != null then .done += [.cur] else . end)
        | .cur = {method: ($l | ltrimstr("Failure in method: ")), lines: []}
      elif .cur == null then .
      elif ($l | test("^end of failure [0-9]+$")) then .done += [.cur] | .cur = null
      else .cur.lines += [$l] end)
  | .done + (if .cur != null then [.cur] else [] end);

blocks[]
| (.method | test_id) as $id
| [.lines[] | test_frame] as $frames
| {
    kind: "test",
    key: ($id // "\($suite)/\(.method | slug)"),
    id: $id,
    method: .method,
    platform: $platform,
    suite: $suite,
    artifact: $artifact,
    exception: (.lines | exception_lines),
    source: $frames[0],
    suite_line: ([$frames[] | select(startswith("integration_test/\($suite).dart:"))][0]),
    details: (.lines | .[0:40] | join("\n"))
  }
~~~~~

- [ ] **Step 4: Create the renderer**

Extract block `nightly-e2e-render.jq` to `<wt>/scripts/ci/nightly-e2e-render.jq`.

~~~~~ file=nightly-e2e-render.jq
# Renders the markdown of the per-test nightly E2E issues (issue #586).
# Input: one failure group from nightly-e2e-tests.sh:
#   {key, kind, id, suite, platforms, artifacts, records: [failure objects]}
# Args: --arg mode new|comment|reopen|title, --arg repo, --arg run_id,
# --arg run_url, --arg commit_url, --arg head, --rawfile range, --rawfile commits.
# Pure: no network, so app/test/tool/nightly_e2e_tests_test.dart checks the
# text through the stub gh.

# Text inside a ```text fence must not close it.
def fenced: gsub("```"; "'''");
# A code span; a backtick inside would end it.
def code: "`" + gsub("`"; "'") + "`";
def short: .[0:7];

def title:
  if .kind == "test" then "[nightly-e2e] " + (.records[0].method | gsub("@"; "") | .[0:100])
  elif .kind == "suite" then "[nightly-e2e] \(.suite) failed without a per-test result"
  else "[nightly-e2e] E2E \(.records[0].platform) job failed before any suite result" end;

def artifacts_line:
  if (.artifacts | length) == 0 then "Artifacts: none uploaded for this run; see the job logs."
  else "Artifacts (screenshots and per-suite `flutter_drive.log`, kept 14 days): "
    + (.artifacts | map(code) | join(", "))
    + ". Download one with `gh run download \($run_id) --repo \($repo) --name <artifact>`."
  end;

def failure_section($details):
  "### \(.platform): \(.method | code)\n\n"
  + (if .source != null then
       "Failing line: \(.source | code)"
       + (if .suite_line != null and .suite_line != .source then " (in the suite: \(.suite_line | code))" else "" end)
       + "\n\n"
     else "" end)
  + "```text\n" + (if (.exception | length) > 0 then .exception | join("\n") else "(no exception text)" end | fenced) + "\n```\n"
  + (if $details and (.details // "") != "" then
       "\n<details><summary>Failure details (first 40 lines)</summary>\n\n```text\n"
       + (.details | fenced) + "\n```\n\n</details>\n"
     else "" end);

def repro:
  . as $g
  | "### Reproduce locally\n\n"
  + "From the repository root, against a throwaway Supabase stack, never the shared local stack on port 54321 "
  + "(see `docs/testing/local-supabase-e2e.md`, \"Isolated stack\"):\n\n"
  + "```bash\n"
  + "mkdir -p /tmp/e2e-stack\n"
  + "cp -r supabase /tmp/e2e-stack/supabase\n"
  + "sed -i -E -e 's/^project_id = \"allergy-detector\"/project_id = \"allergy-detector-scratch\"/' -e 's/^(port|shadow_port) = 54([0-9]{3})$/\\1 = 55\\2/' /tmp/e2e-stack/supabase/config.toml\n"
  + ([$g.platforms[] | "SUPABASE_WORKDIR=/tmp/e2e-stack E2E_ENV_FILE=/tmp/e2e-stack/e2e.env.json scripts/e2e/run.sh \(.)"
       + (if $g.suite != null then " integration_test/\($g.suite).dart" else "" end)] | join("\n"))
  + "\n```\n";

def new_body:
  "<!-- nightly-e2e-test:\(.key) -->\n"
  + (if .suite != null then "<!-- nightly-e2e-suite:\(.suite) -->\n" else "" end)
  + "## Nightly E2E failure: \(.key | code)\n\n"
  + "Filed by the nightly E2E report (`scripts/ci/nightly-e2e-tests.sh`, #586). Later nightlies comment here, "
  + "and reopen this issue if it was closed, instead of opening another one. The fix PR closes it.\n\n"
  + ([.records[].method] | unique | map("- Test: " + code) | join("\n")) + "\n"
  + (if .suite != null then "- Suite: `app/integration_test/\(.suite).dart`\n" else "" end)
  + "- Platforms: \(.platforms | join(", "))\n"
  + "- Run: \($run_url)\n"
  + "- Commit: \($commit_url)\n"
  + "- " + artifacts_line + "\n\n"
  + ([.records[] | failure_section(true)] | join("\n")) + "\n"
  + "### Last green nightly\n\n"
  + (if ($commits | length) > 0 then $commits else "Not available for this run; see the nightly tracker issue." end)
  + "\n\n" + repro;

def comment_body($reopened):
  "<!-- nightly-e2e-run:\($run_id) -->\n"
  + (if $reopened then "Reopened: \(.key | code) failed again" else "\(.key | code) failed again" end)
  + " in nightly run \($run_url) (commit \($head | short | code)) on \(.platforms | join(", ")).\n\n"
  + ([.records[] | failure_section(false)] | join("\n")) + "\n"
  + artifacts_line + "\n\n"
  + (if ($range | length) > 0 then $range + "\n" else "" end);

if $mode == "title" then title
elif $mode == "new" then new_body
elif $mode == "reopen" then comment_body(true)
else comment_body(false) end
~~~~~

- [ ] **Step 5: Create the filer script and make it executable**

Extract block `nightly-e2e-tests.sh` to `<wt>/scripts/ci/nightly-e2e-tests.sh`, then run `chmod 755 <wt>/scripts/ci/nightly-e2e-tests.sh`.

~~~~~ file=nightly-e2e-tests.sh
#!/usr/bin/env bash
# One issue per failing nightly E2E test (issue #586). scripts/e2e/nightly-report.sh
# (#529) runs `file` from the report-nightly job of .github/workflows/e2e.yml.
#
#   nightly-e2e-tests.sh parse <artifacts dir> [failed platform ...]
#     Offline. Prints {"failures": [...], "ran": [...]} as JSON. A failure is
#     one "Failure in method:" block of a suite's flutter_drive.log
#     (nightly-e2e-parse.jq), or a fallback when a FAIL suite has no such
#     block (kind "suite") or a failed platform has no summary.txt (kind "job").
#   nightly-e2e-tests.sh file
#     Per failure key (test id such as ADM-03; marker <!-- nightly-e2e-test:<key> -->
#     in the issue body): comment on the open issue, reopen a closed one, or
#     open a new one labelled agent-ready, nightly-e2e-failure, area:infra.
#     Comments "passed" on open per-test issues whose test passed (never
#     closes). Prints one markdown line per issue for the nightly tracker.
#     Exits 1 if a gh write failed (the rest is still filed).
#
# Env for `file`: GH_REPO, E2E_RUN_ID, E2E_HEAD_SHA (required); E2E_ARTIFACTS_DIR,
# E2E_SERVER_URL, E2E_FAILED_PLATFORMS ("web android"), E2E_RANGE_MD_FILE,
# E2E_COMMITS_MD_FILE, E2E_MAX_NEW_ISSUES (default 10) (optional); GH_TOKEN.
# Every `gh api` call passes only the endpoint (the test stub keys on it).
# Tests: app/test/tool/nightly_e2e_tests_test.dart. Docs: docs/testing/e2e-ci.md
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
label="nightly-e2e-failure"
tracker_title="[nightly-e2e] Nightly E2E run failed"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

usage() {
  echo "usage: nightly-e2e-tests.sh parse <artifacts dir> [failed platform ...] | file" >&2
  exit 2
}

# fallback <kind> <platform> <suite or ""> <artifact or ""> <log or "">
fallback() {
  local tail_text="" exception
  if [ -n "$5" ] && [ -f "$5" ]; then
    tail_text="$(grep -v '^[[:space:]]*$' "$5" | tail -n 20 || true)"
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
  fi
  for p in "$@"; do
    case "$p" in web | android) ;; *) continue ;; esac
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

# find_issue <key> <id or "">: "<number> <state>" of the issue for this key, or
# nothing. The body marker wins (an open issue over a closed one, then the
# newest); else an open issue without a marker whose title names the test id
# (filed by hand before #586).
find_issue() {
  jq -r --arg m "<!-- nightly-e2e-test:$1 -->" --arg id "$2" --arg t "$tracker_title" '
    ([.[] | select(.body | contains($m))]
      | (map(select(.state == "open")) | max_by(.number)) // max_by(.number))
    // (if $id == "" then null else
         [.[] | select(.state == "open" and .title != $t
                       and (.body | contains("<!-- nightly-e2e-test:") | not)
                       and (.title | test("(^|[^A-Za-z0-9-])" + $id + "([^A-Za-z0-9]|$)")))]
         | min_by(.number) end)
    | if . == null then empty else "\(.number) \(.state)" end' "$tmp/issues.json"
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
  write_failed=0

  local platforms=()
  read -r -a platforms <<<"${E2E_FAILED_PLATFORMS:-}"
  parse_artifacts "${E2E_ARTIFACTS_DIR:-}" ${platforms[@]+"${platforms[@]}"} >"$tmp/result.json"

  if ! list_issues; then
    echo "- Could not list the $label issues, so no per-test issue was filed or updated; see the report job log."
    exit 1
  fi

  # One group per failure key: a test id that failed on two platforms (or in
  # two tests of one id) is one issue.
  jq -c '.failures | group_by(.key)[] | {
      key: .[0].key, kind: .[0].kind, id: .[0].id, suite: .[0].suite,
      platforms: (map(.platform) | unique),
      artifacts: (map(.artifact | select(. != null)) | unique),
      records: .}' "$tmp/result.json" >"$tmp/groups.jsonl"

  local group key id found number state platforms_csv url
  while IFS= read -r -u 3 group; do
    printf '%s\n' "$group" >"$tmp/group.json"
    key="$(jq -r '.key' "$tmp/group.json")"
    id="$(jq -r '.id // ""' "$tmp/group.json")"
    platforms_csv="$(jq -r '.platforms | join(", ")' "$tmp/group.json")"
    found="$(find_issue "$key" "$id")"
    if [ -n "$found" ]; then
      number="${found% *}"
      state="${found#* }"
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
    if [ "$created" -ge "$max_new" ]; then
      echo "- \`$key\` ($platforms_csv): not filed, over the limit of $max_new new issues per run"
      continue
    fi
    if [ "$created" -eq 0 ]; then
      gh label create "$label" --repo "$repo" --color B60205 \
        --description "A nightly E2E job failed (e2e.yml, #529)" >/dev/null 2>&1 || true
    fi
    render new "$tmp/group.json" >"$tmp/body.md"
    if gh_write issue create --repo "$repo" --title "$(render title "$tmp/group.json")" \
      --label agent-ready --label "$label" --label area:infra --body-file "$tmp/body.md"; then
      created=$((created + 1))
      url="$(tail -n 1 "$tmp/gh.out")"
      echo "- #${url##*/} \`$key\` ($platforms_csv): new issue"
    else
      echo "- \`$key\` ($platforms_csv): could not open the issue; see the report job log"
    fi
  done 3<"$tmp/groups.jsonl"

  # Open per-test issues whose test passed: its key did not fail and its suite
  # produced a parsed result on some platform (a job key: the platform has a
  # summary.txt). Comment only; the fix PR closes the issue.
  jq -r --slurpfile r "$tmp/result.json" '
    ($r[0].failures | map(.key)) as $failing
    | ($r[0].ran) as $ran
    | .[] | select(.state == "open")
    | (.body | [capture("<!-- nightly-e2e-test:(?<k>[^ ]+) -->") | .k][0]) as $key
    | select($key != null and ($failing | index([$key]) | not))
    | ((.body | [capture("<!-- nightly-e2e-suite:(?<s>[^ ]+) -->") | .s][0])
        // (if ($key | startswith("suite:")) then $key | ltrimstr("suite:") else null end)) as $suite
    | (if ($key | startswith("job:")) then
         [$ran[] | select(.platform == ($key | ltrimstr("job:"))) | .platform]
       elif $suite == null then []
       else [$ran[] | select(.suite == $suite and .parsed) | .platform] end | unique) as $on
    | select(($on | length) > 0)
    | "\(.number)\t\($key)\t\($on | join(", "))"' "$tmp/issues.json" >"$tmp/passed.tsv"

  local pkey pon
  while IFS=$'\t' read -r -u 3 number pkey pon; do
    printf '`%s` passed in nightly run %s (commit `%s`) on %s. Leaving this issue open: the fix PR closes it, and a flaky test can pass by itself.\n' \
      "$pkey" "$run_url" "${head:0:7}" "$pon" >"$tmp/body.md"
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
~~~~~

- [ ] **Step 6: Run the tests to verify they pass**

Run: `env -C <wt>/app $HOME/development/flutter/bin/flutter test test/tool/nightly_e2e_tests_test.dart`
Expected: `+25: All tests passed!`

- [ ] **Step 7: Analyze**

Run: `env -C <wt>/app $HOME/development/flutter/bin/flutter analyze lib test`
Expected: `No issues found!`

- [ ] **Step 8: Commit**

Run `git -C <wt> add scripts/ci app/test/tool/nightly_e2e_tests_test.dart app/test/tool/fixtures/nightly_e2e`, then check `git -C <wt> diff --cached --stat` (exactly 6 files), then commit with `<scratch>/msg.txt`:

```
[ci] nightly E2E: per-test failure filer with dedup markers (#586)

scripts/ci/nightly-e2e-tests.sh parses each failing suite's
flutter_drive.log from the nightly artifacts and files, comments on or
reopens one agent-ready issue per test id. Tested on trimmed real logs
of nightly run 51021071917 against a stub gh.

Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>
```

Run: `git -C <wt> log -1 --format=%B` and check the last line is the trailer.

---

### Task 3: Wire the filer into the nightly reporter; tracker links instead of commit lists

**Files:**
- Modify: `scripts/e2e/nightly-report.sh` (patch `nightly-report.sh.patch`)
- Test: `app/test/tool/e2e_nightly_report_test.dart` (patch `e2e_nightly_report_test.dart.patch`)

**Interfaces:**
- Consumes: Task 2's `nightly-e2e-tests.sh file` contract (env, stdout lines, exit codes).
- Produces: `nightly-report.sh` env `E2E_TEST_FILER` (default `$(cd "$(dirname "${BASH_SOURCE[0]}")/../ci" && pwd)/nightly-e2e-tests.sh`); tracker = open, non-PR, labelled issue whose title is `[nightly-e2e] Nightly E2E run failed` or whose body contains `<!-- nightly-e2e-tracker -->` (lowest number wins); a new tracker's body starts with that marker. Tracker body sections: `### Failed jobs`, `### Failing suites and tests`, `### Per-test issues` (the filer's stdout, or `None filed: ...`), `### Last green nightly` (range text, no commit list). The filer runs on every nightly, also when every job passed; when it fails, the tracker is still posted with `The per-test filer failed (exit N); see the report job log.` and the script exits with the filer's status.

- [ ] **Step 1: Apply the test patch**

Extract block `e2e_nightly_report_test.dart.patch` to `<scratch>/e2e_nightly_report_test.dart.patch`; run `git -C <wt> apply --check <scratch>/e2e_nightly_report_test.dart.patch`, then `git -C <wt> apply <scratch>/e2e_nightly_report_test.dart.patch`.

~~~~~ file=e2e_nightly_report_test.dart.patch
diff --git a/app/test/tool/e2e_nightly_report_test.dart b/app/test/tool/e2e_nightly_report_test.dart
index c818654..d403508 100644
--- a/app/test/tool/e2e_nightly_report_test.dart
+++ b/app/test/tool/e2e_nightly_report_test.dart
@@ -1,7 +1,9 @@
-// Tests for scripts/e2e/nightly-report.sh (issue #529). They run the REAL
-// script with a stub `gh` first on PATH that serves canned API responses
+// Tests for scripts/e2e/nightly-report.sh (issues #529, #586). They run the
+// REAL script with a stub `gh` first on PATH that serves canned API responses
 // (fixtures keyed by endpoint), so GitHub is never called and no issue,
-// comment or label is ever created.
+// comment or label is ever created. The per-test filer
+// (scripts/ci/nightly-e2e-tests.sh, tested in nightly_e2e_tests_test.dart) is
+// replaced by a stub through E2E_TEST_FILER.
 import 'dart:convert';
 import 'dart:io';
 
@@ -21,6 +23,7 @@ const String issuesEndpoint = 'repos/o/r/issues?labels=nightly-e2e-failure&state
 const String runsEndpoint =
     'repos/o/r/actions/workflows/e2e.yml/runs?event=schedule&status=completed&per_page=30';
 const String compareEndpoint = 'repos/o/r/compare/$passSha...$headSha';
+const String trackerTitle = '[nightly-e2e] Nightly E2E run failed';
 
 const Map<String, String> allPass = {goldens: 'success', web: 'success', android: 'success'};
 const Map<String, String> webFails = {goldens: 'success', web: 'failure', android: 'success'};
@@ -83,6 +86,15 @@ done
 echo "https://github.com/o/r/issues/99"
 ''');
     Process.runSync('chmod', ['+x', gh.path]);
+    final filer = File('${env.stubs}/filer');
+    filer.writeAsStringSync(r'''#!/bin/bash
+echo "filer $* platforms=[$E2E_FAILED_PLATFORMS]" >> "$STUB_STATE/calls.log"
+cp "$E2E_RANGE_MD_FILE" "$STUB_STATE/range.md"
+cp "$E2E_COMMITS_MD_FILE" "$STUB_STATE/commits.md"
+printf '%s' "${STUB_FILER_OUT:-}"
+exit "${STUB_FILER_EXIT:-0}"
+''');
+    Process.runSync('chmod', ['+x', filer.path]);
     return env;
   }
 
@@ -104,8 +116,8 @@ echo "https://github.com/o/r/issues/99"
     });
   }
 
-  void openIssue(int? number) =>
-      serve(issuesEndpoint, number == null ? <Object>[] : [{'number': number}]);
+  void openIssue(int? number) => serve(
+      issuesEndpoint, number == null ? <Object>[] : [{'number': number, 'title': trackerTitle}]);
 
   void writeArtifact(String path, String content) {
     final f = File('$artifacts/$path');
@@ -123,6 +135,10 @@ echo "https://github.com/o/r/issues/99"
 
   String get body => File('$state/body.md').readAsStringSync();
 
+  /// What the stub filer received: E2E_RANGE_MD_FILE and E2E_COMMITS_MD_FILE.
+  String get range => File('$state/range.md').readAsStringSync();
+  String get commits => File('$state/commits.md').readAsStringSync();
+
   Future<ProcessResult> run({Map<String, String> env = const {}, Set<String> unset = const {}}) {
     final environment = <String, String>{
       'PATH': '$stubs:/usr/bin:/bin',
@@ -133,6 +149,7 @@ echo "https://github.com/o/r/issues/99"
       'E2E_RUN_ID': runId,
       'E2E_HEAD_SHA': headSha,
       'E2E_ARTIFACTS_DIR': artifacts,
+      'E2E_TEST_FILER': '$stubs/filer',
       ...env,
     }..removeWhere((k, _) => unset.contains(k));
     return Process.run('/bin/bash', [scriptPath],
@@ -177,10 +194,21 @@ void main() {
     expect(comments.single, startsWith('gh issue comment 77 --repo o/r --body-file '));
     expect(e.body, contains('passed every job'));
     expect(e.body, contains('https://github.com/o/r/actions/runs/1000'));
+    expect(e.body, isNot(contains('Per-test issues')));
     expect(e.calls, isNot(contains('close')));
     expect(e.callLines('gh issue create'), isEmpty);
   });
 
+  test('every job passed: the filer still runs, and its passed lines go on the open tracker', () async {
+    e.serve(jobsEndpoint(runId), jobsJson(allPass));
+    e.openIssue(77);
+    final r = await e.run(env: {'STUB_FILER_OUT': '- #587 `ADM-03` (android, web): passed in this run\n'});
+    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
+    expect(e.callLines('filer'), ['filer file platforms=[]']);
+    expect(e.range, isEmpty);
+    expect(e.body, contains('### Per-test issues\n\n- #587 `ADM-03` (android, web): passed in this run'));
+  });
+
   test('a failed job with no open issue opens one with jobs, suites, run, commit and range', () async {
     e.serve(jobsEndpoint(runId), jobsJson(webFails, failedSteps: {web: ['E2E web']}));
     e.openIssue(null);
@@ -196,7 +224,7 @@ void main() {
     expect(creates.single,
         startsWith('gh issue create --repo o/r --title [nightly-e2e] Nightly E2E run failed --label nightly-e2e-failure --body-file '));
     final b = e.body;
-    expect(b, contains('## Nightly E2E failed'));
+    expect(b, startsWith('<!-- nightly-e2e-tracker -->\n## Nightly E2E failed\n'));
     expect(b, contains('Run: https://github.com/o/r/actions/runs/1000'));
     expect(b, contains('Commit: https://github.com/o/r/commit/$headSha'));
     expect(b, contains('- $web (failure; failed step: E2E web)'));
@@ -207,14 +235,93 @@ void main() {
     // 999 failed the web job too, so the base is 998.
     expect(b, contains('Last nightly where these jobs passed: https://github.com/o/r/actions/runs/998 (commit aaaaaaa).'));
     expect(b, contains('Range: https://github.com/o/r/compare/$passSha...$headSha'));
-    expect(b, contains('- 1234567 `fix: something`'));
-    expect(b, isNot(contains('details')));
+    // The commit list goes to the per-test issues, not the tracker (#586).
+    expect(b, isNot(contains('- 1234567')));
+    expect(b, contains('### Per-test issues\n\nNone filed'));
+    expect(e.callLines('filer'), ['filer file platforms=[web]']);
+    expect(e.range, contains('Range: https://github.com/o/r/compare/$passSha...$headSha'));
+    expect(e.range, isNot(contains('- 1234567')));
+    expect(e.commits, contains('Range: https://github.com/o/r/compare/$passSha...$headSha'));
+    expect(e.commits, contains('- 1234567 `fix: something`'));
+    expect(e.commits, isNot(contains('details')));
     expect(e.callLines('gh api ${jobsEndpoint(runId)}'), hasLength(1),
         reason: 'the current run is never used as its own base');
     expect(e.calls, isNot(contains('agent-ready')));
     expect(e.callLines('gh issue comment'), isEmpty);
   });
 
+  test("the tracker lists the filer's per-test issue lines", () async {
+    e.serve(jobsEndpoint(runId), jobsJson({goldens: 'success', web: 'failure', android: 'failure'}));
+    e.openIssue(545);
+    e.serveHistory();
+    e.serve('repos/o/r/compare/$prevFailSha...$headSha', {'commits': <Object>[]});
+    final r = await e.run(env: {
+      'STUB_FILER_OUT': '- #587 `ADM-03` (android, web): failed again, commented\n- #901 `ADD-05` (web): new issue\n',
+    });
+    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
+    expect(e.callLines('filer'), ['filer file platforms=[web android]']);
+    expect(e.callLines('gh issue comment'), [startsWith('gh issue comment 545 ')]);
+    expect(e.body, isNot(contains('<!-- nightly-e2e-tracker -->')), reason: 'only a new tracker gets the marker');
+    expect(e.body, contains('### Per-test issues\n\n- #587 `ADM-03` (android, web): failed again, commented\n- #901 `ADD-05` (web): new issue\n'));
+  });
+
+  test('with the real per-test filer: files each failing test and links it from the tracker', () async {
+    e.serve(jobsEndpoint(runId), jobsJson({goldens: 'success', web: 'failure', android: 'failure'}));
+    e.openIssue(545);
+    e.serveHistory();
+    e.serve('repos/o/r/compare/$prevFailSha...$headSha', {'commits': <Object>[]});
+    e.serve('repos/o/r/issues?labels=nightly-e2e-failure&state=all&per_page=100&page=1',
+        [{'number': 545, 'state': 'open', 'title': trackerTitle, 'body': '## Nightly E2E failed'}]);
+    e.writeArtifact('e2e-web-1000-1/20261222T092336Z/summary.txt', 'FAIL web suite_c_test\n');
+    e.writeArtifact('e2e-web-1000-1/20261222T092336Z/web/suite_c_test/flutter_drive.log',
+        File('test/tool/fixtures/nightly_e2e/web_suite_c_test_flutter_drive.txt').readAsStringSync());
+    final r = await e.run(unset: {'E2E_TEST_FILER'});
+    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
+    expect(e.callLines('gh issue create'), hasLength(3), reason: 'ADD-05, ADM-03 and job:android');
+    expect(e.callLines('gh issue create').first,
+        contains('--label agent-ready --label nightly-e2e-failure --label area:infra'));
+    expect(e.callLines('gh issue comment'), [startsWith('gh issue comment 545 ')]);
+    expect(e.body, contains('- #99 `ADD-05` (web): new issue'));
+    expect(e.body, contains('- #99 `ADM-03` (web): new issue'));
+    expect(e.body, contains('- #99 `job:android` (android): new issue'));
+  });
+
+  test('a failing filer still files the tracker, then exits 1', () async {
+    e.serve(jobsEndpoint(runId), jobsJson(webFails));
+    e.openIssue(545);
+    e.serveHistory();
+    final r = await e.run(env: {'STUB_FILER_EXIT': '1', 'STUB_FILER_OUT': '- `ADD-05` (web): could not open the issue; see the report job log\n'});
+    expect(r.exitCode, 1);
+    expect(r.stderr, contains('the per-test filer failed (exit 1)'));
+    expect(e.callLines('gh issue comment'), [startsWith('gh issue comment 545 ')]);
+    expect(e.body, contains('- `ADD-05` (web): could not open the issue'));
+    expect(e.body, contains('The per-test filer failed (exit 1); see the report job log.'));
+  });
+
+  test('a per-test issue with the label is never taken for the tracker', () async {
+    e.serve(jobsEndpoint(runId), jobsJson(webFails));
+    e.serveHistory();
+    e.serve(issuesEndpoint, [
+      {'number': 588, 'title': '[nightly-e2e] ADD-05 step-1 lookup offline', 'body': '<!-- nightly-e2e-test:ADD-05 -->'},
+      {'number': 545, 'title': trackerTitle, 'body': '## Nightly E2E failed'},
+    ]);
+    final r = await e.run();
+    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
+    expect(e.callLines('gh issue comment'), [startsWith('gh issue comment 545 ')]);
+  });
+
+  test('only per-test issues open: opens a new tracker', () async {
+    e.serve(jobsEndpoint(runId), jobsJson(webFails));
+    e.serveHistory();
+    e.serve(issuesEndpoint, [
+      {'number': 588, 'title': '[nightly-e2e] ADD-05 step-1 lookup offline', 'body': '<!-- nightly-e2e-test:ADD-05 -->'},
+    ]);
+    final r = await e.run();
+    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
+    expect(e.callLines('gh issue comment'), isEmpty);
+    expect(e.callLines('gh issue create'), hasLength(1));
+  });
+
   test('a failed job with the issue open comments on it and opens no other', () async {
     e.serve(jobsEndpoint(runId), jobsJson(webFails, failedSteps: {web: ['E2E web']}));
     e.openIssue(77);
@@ -321,8 +428,8 @@ void main() {
     e.serve(jobsEndpoint(runId), jobsJson(webFails));
     e.serveHistory();
     e.serve(issuesEndpoint, [
-      {'number': 555, 'pull_request': {'url': 'https://api.github.com/repos/o/r/pulls/555'}},
-      {'number': 77},
+      {'number': 555, 'title': trackerTitle, 'pull_request': {'url': 'https://api.github.com/repos/o/r/pulls/555'}},
+      {'number': 77, 'title': trackerTitle},
     ]);
     final r = await e.run();
     expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
@@ -334,7 +441,7 @@ void main() {
     e.serve(jobsEndpoint(runId), jobsJson(webFails));
     e.serveHistory();
     e.serve(issuesEndpoint, [
-      {'number': 555, 'pull_request': {'url': 'https://api.github.com/repos/o/r/pulls/555'}},
+      {'number': 555, 'title': trackerTitle, 'pull_request': {'url': 'https://api.github.com/repos/o/r/pulls/555'}},
     ]);
     final r = await e.run();
     expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
@@ -366,7 +473,7 @@ void main() {
     expect(e.callLines('gh api $compareEndpoint'), hasLength(1));
     expect(e.callLines('gh issue create'), hasLength(1));
     expect(e.body, contains('Range: https://github.com/o/r/compare/$passSha...$headSha'));
-    expect(e.body, contains('Commit list unavailable; see the range link.'));
+    expect(e.commits, contains('Commit list unavailable; see the range link.'));
   });
 
   test('a failing history lookup still files the report', () async {
@@ -406,10 +513,10 @@ void main() {
     });
     final r = await e.run();
     expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
-    expect(e.body, contains('- 1234567 `fix: real one`'));
-    expect(e.body, contains('- abcdef1 (no commit message)'));
-    expect(e.body, contains('- 7654321 (no commit message)'));
-    expect(e.body, isNot(contains('Commit list unavailable')));
+    expect(e.commits, contains('- 1234567 `fix: real one`'));
+    expect(e.commits, contains('- abcdef1 (no commit message)'));
+    expect(e.commits, contains('- 7654321 (no commit message)'));
+    expect(e.commits, isNot(contains('Commit list unavailable')));
   });
 
   test('commit subjects and golden test names cannot mention anyone', () async {
@@ -430,7 +537,7 @@ void main() {
         ].map(jsonEncode).join('\n'));
     final r = await e.run();
     expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
-    expect(e.body, contains('- 1234567 `bump @types/node`'));
+    expect(e.commits, contains('- 1234567 `bump @types/node`'));
     expect(e.body, contains('- FAIL goldens `golden for @someone`'));
   });
 }
~~~~~

- [ ] **Step 2: Run it to verify it fails**

Run: `env -C <wt>/app $HOME/development/flutter/bin/flutter test test/tool/e2e_nightly_report_test.dart`
Expected: FAIL, among others `a failed job with no open issue opens one ...` (no tracker marker, commit list still in the body), `a per-test issue with the label is never taken for the tracker`, `with the real per-test filer ...`.

- [ ] **Step 3: Apply the script patch**

Extract block `nightly-report.sh.patch` to `<scratch>/nightly-report.sh.patch`; `git -C <wt> apply --check <scratch>/nightly-report.sh.patch`, then `git -C <wt> apply <scratch>/nightly-report.sh.patch`. Keep the file mode (755).

~~~~~ file=nightly-report.sh.patch
diff --git a/scripts/e2e/nightly-report.sh b/scripts/e2e/nightly-report.sh
index f38110e..05f8c1b 100755
--- a/scripts/e2e/nightly-report.sh
+++ b/scripts/e2e/nightly-report.sh
@@ -1,20 +1,31 @@
 #!/usr/bin/env bash
-# Nightly E2E reporter (issue #529). The last job of a scheduled e2e.yml run
-# runs it. Job-level continue-on-error makes the run (and needs.<job>.result)
+# Nightly E2E reporter (issues #529, #586). The last job of a scheduled e2e.yml
+# run runs it. Job-level continue-on-error makes the run (and needs.<job>.result)
 # report success even when a job failed, so this reads each job's own
-# conclusion from the Actions Jobs API. It opens one issue labelled
-# nightly-e2e-failure, or comments on the open one; on a pass it only comments
-# on an open issue. It never closes an issue and adds no other label.
+# conclusion from the Actions Jobs API.
+#
+# Two layers:
+# - Per test (#586): scripts/ci/nightly-e2e-tests.sh files or updates one
+#   issue per failing test and comments "passed" on open per-test issues. It
+#   runs on every nightly, also when every job passed.
+# - The tracker (#529): one issue titled "[nightly-e2e] Nightly E2E run
+#   failed", labelled nightly-e2e-failure. On a failure it is opened, or
+#   commented on, with the failed jobs, suites, the per-test issue links and
+#   the last green nightly; on a pass it only gets a comment if it is open.
+#   It never closes an issue and adds no label but nightly-e2e-failure.
 #
 # Env: GH_REPO, E2E_RUN_ID, E2E_HEAD_SHA (required); E2E_SERVER_URL,
-# E2E_ARTIFACTS_DIR, E2E_HISTORY_LIMIT (optional); GH_TOKEN (for gh).
+# E2E_ARTIFACTS_DIR, E2E_HISTORY_LIMIT, E2E_TEST_FILER (optional; tests point
+# it at a stub); GH_TOKEN (for gh).
 # Every `gh api` call passes only the endpoint (the test stub keys on it).
 # Tests: app/test/tool/e2e_nightly_report_test.dart. Docs: docs/testing/e2e-ci.md
 set -euo pipefail
 
 label="nightly-e2e-failure"
 title="[nightly-e2e] Nightly E2E run failed"
+tracker_marker="<!-- nightly-e2e-tracker -->"
 watched=("Goldens (non-blocking)" "E2E web (non-blocking)" "E2E Android (non-blocking)")
+filer="${E2E_TEST_FILER:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../ci" && pwd)/nightly-e2e-tests.sh}"
 
 for v in GH_REPO E2E_RUN_ID E2E_HEAD_SHA; do
   if [ -z "${!v:-}" ]; then
@@ -67,65 +78,126 @@ failing_tests() {
 
 jobs_json="$(gh api "repos/$repo/actions/runs/$run_id/jobs")"
 failed=()
+failed_platforms=()
 for name in "${watched[@]}"; do
-  if [ "$(conclusion "$jobs_json" "$name")" != success ]; then failed+=("$name"); fi
+  if [ "$(conclusion "$jobs_json" "$name")" != success ]; then
+    failed+=("$name")
+    case "$name" in
+      "E2E web (non-blocking)") failed_platforms+=(web) ;;
+      "E2E Android (non-blocking)") failed_platforms+=(android) ;;
+    esac
+  fi
 done
 
-# The issues endpoint also lists pull requests; a labelled PR is not the issue.
+# The tracker is the open labelled issue with the tracker title (or marker).
+# Per-test issues carry the same label, and the issues endpoint also lists
+# pull requests: neither is the tracker.
 open_issue="$(gh api "repos/$repo/issues?labels=$label&state=open&per_page=100" |
-  jq -r '[.[] | select(has("pull_request") | not)][0].number // empty')"
-body="$(mktemp)"
-trap 'rm -f "$body"' EXIT
-
-if [ "${#failed[@]}" -eq 0 ]; then
-  if [ -z "$open_issue" ]; then
-    echo "nightly-report: every job passed; no open $label issue"
-    exit 0
-  fi
-  printf 'Nightly run %s on %s passed every job. Leaving this issue open: a flake can pass by itself.\n' \
-    "$run_url" "$head" >"$body"
-  gh issue comment "$open_issue" --repo "$repo" --body-file "$body"
-  exit 0
-fi
+  jq -r --arg t "$title" --arg m "$tracker_marker" \
+    '[.[] | select((has("pull_request") | not) and (.title == $t or ((.body // "") | contains($m))))]
+     | min_by(.number) | .number // empty')"
+work="$(mktemp -d)"
+trap 'rm -rf "$work"' EXIT
+body="$work/body.md"
+range_md="$work/range.md"
+commits_md="$work/commits.md"
+: >"$range_md"
+: >"$commits_md"
 
 # Newest completed scheduled run older than this one where every failed job
 # passed. Run ids grow over time, so `id < run_id` keeps a re-run of an old
 # nightly from taking a newer run as its base. The history and the compare
 # below are enrichment only: if the API fails, the report says so and is still
 # filed.
-base_run=""
-base_sha=""
-history_ok=1
-if runs="$(gh api "repos/$repo/actions/workflows/e2e.yml/runs?event=schedule&status=completed&per_page=$limit")"; then
-  while read -r -u 3 id sha; do
-    [ -n "$id" ] && [ "$id" -lt "$run_id" ] || continue
-    if ! prev="$(gh api "repos/$repo/actions/runs/$id/jobs")"; then history_ok=0; break; fi
-    ok=1
-    for name in "${failed[@]}"; do
-      if [ "$(conclusion "$prev" "$name")" != success ]; then ok=0; break; fi
-    done
-    if [ "$ok" -eq 1 ]; then base_run="$id"; base_sha="$sha"; break; fi
-  done 3< <(jq -r '.workflow_runs[] | "\(.id) \(.head_sha)"' <<<"$runs")
-else
-  history_ok=0
+if [ "${#failed[@]}" -gt 0 ]; then
+  base_run=""
+  base_sha=""
+  history_ok=1
+  if runs="$(gh api "repos/$repo/actions/workflows/e2e.yml/runs?event=schedule&status=completed&per_page=$limit")"; then
+    while read -r -u 3 id sha; do
+      [ -n "$id" ] && [ "$id" -lt "$run_id" ] || continue
+      if ! prev="$(gh api "repos/$repo/actions/runs/$id/jobs")"; then history_ok=0; break; fi
+      ok=1
+      for name in "${failed[@]}"; do
+        if [ "$(conclusion "$prev" "$name")" != success ]; then ok=0; break; fi
+      done
+      if [ "$ok" -eq 1 ]; then base_run="$id"; base_sha="$sha"; break; fi
+    done 3< <(jq -r '.workflow_runs[] | "\(.id) \(.head_sha)"' <<<"$runs")
+  else
+    history_ok=0
+  fi
+  [ "$history_ok" -eq 1 ] || echo "nightly-report: could not read the nightly history" >&2
+
+  # Commit subjects are rendered as code spans so an @name in one notifies nobody.
+  # An empty message splits to [], so the subject defaults to "" before gsub.
+  commits=""
+  compare_ok=1
+  if [ -n "$base_sha" ] && [ "$base_sha" != "$head" ]; then
+    if ! commits="$(gh api "repos/$repo/compare/$base_sha...$head" |
+      jq -r '.commits[] | ((.commit.message // "") | split("\n")[0] // "" | gsub("`"; "")) as $s
+        | "- \(.sha[0:7]) " + (if $s == "" then "(no commit message)" else "`" + $s + "`" end)')"; then
+      compare_ok=0
+      echo "nightly-report: could not list the commits since $base_sha" >&2
+    fi
+  fi
+
+  # range.md: the last green nightly and the compare link (tracker and
+  # per-test comments). commits.md: the same plus one line per commit (new
+  # per-test issues only).
+  {
+    if [ "$history_ok" -eq 0 ]; then
+      echo "Could not read the earlier nightly runs, so the last nightly where these jobs passed is unknown; see the Actions history."
+    elif [ -z "$base_sha" ]; then
+      echo "No nightly in the last $limit scheduled runs passed these jobs."
+    else
+      echo "Last nightly where these jobs passed: $server/$repo/actions/runs/$base_run (commit ${base_sha:0:7})."
+      if [ "$base_sha" = "$head" ]; then
+        echo "No new commits since then: likely a flake or a runner change."
+      else
+        echo "Range: $server/$repo/compare/$base_sha...$head"
+      fi
+    fi
+  } >"$range_md"
+  {
+    cat "$range_md"
+    if [ -n "$base_sha" ] && [ "$base_sha" != "$head" ]; then
+      echo
+      if [ "$compare_ok" -eq 1 ]; then
+        [ -z "$commits" ] || echo "$commits"
+      else
+        echo "Commit list unavailable; see the range link."
+      fi
+    fi
+  } >"$commits_md"
+fi
+
+# Per-test issues (#586). A failure here must not cost the tracker its
+# report: the output is still posted, then this script exits 1.
+filer_status=0
+per_test="$(E2E_FAILED_PLATFORMS="${failed_platforms[*]}" E2E_RANGE_MD_FILE="$range_md" \
+  E2E_COMMITS_MD_FILE="$commits_md" "$filer" file)" || filer_status=$?
+if [ "$filer_status" -ne 0 ]; then
+  echo "nightly-report: the per-test filer failed (exit $filer_status)" >&2
 fi
-[ "$history_ok" -eq 1 ] || echo "nightly-report: could not read the nightly history" >&2
 
-# Commit subjects are rendered as code spans so an @name in one notifies nobody.
-# An empty message splits to [], so the subject defaults to "" before gsub.
-commits=""
-compare_ok=1
-if [ -n "$base_sha" ] && [ "$base_sha" != "$head" ]; then
-  if ! commits="$(gh api "repos/$repo/compare/$base_sha...$head" |
-    jq -r '.commits[] | ((.commit.message // "") | split("\n")[0] // "" | gsub("`"; "")) as $s
-      | "- \(.sha[0:7]) " + (if $s == "" then "(no commit message)" else "`" + $s + "`" end)')"; then
-    compare_ok=0
-    echo "nightly-report: could not list the commits since $base_sha" >&2
+if [ "${#failed[@]}" -eq 0 ]; then
+  if [ -n "$open_issue" ]; then
+    {
+      printf 'Nightly run %s on %s passed every job. Leaving this issue open: a flake can pass by itself.\n' "$run_url" "$head"
+      if [ -n "$per_test" ]; then
+        printf '\n### Per-test issues\n\n%s\n' "$per_test"
+      fi
+    } >"$body"
+    gh issue comment "$open_issue" --repo "$repo" --body-file "$body"
+  else
+    echo "nightly-report: every job passed; no open $label tracker issue"
   fi
+  exit "$filer_status"
 fi
 
 tests="$(failing_tests)"
 {
+  [ -n "$open_issue" ] || echo "$tracker_marker"
   echo "## Nightly E2E failed"
   echo
   echo "Run: $run_url"
@@ -146,28 +218,23 @@ tests="$(failing_tests)"
   echo
   echo "${tests:-None listed in the artifacts; see the job logs of the run.}"
   echo
-  echo "### Commits"
+  echo "### Per-test issues"
   echo
-  if [ "$history_ok" -eq 0 ]; then
-    echo "Could not read the earlier nightly runs, so the last nightly where these jobs passed is unknown; see the Actions history."
-  elif [ -z "$base_sha" ]; then
-    echo "No nightly in the last $limit scheduled runs passed these jobs."
+  if [ -n "$per_test" ]; then
+    echo "$per_test"
   else
-    echo "Last nightly where these jobs passed: $server/$repo/actions/runs/$base_run (commit ${base_sha:0:7})."
-    if [ "$base_sha" = "$head" ]; then
-      echo "No new commits since then: likely a flake or a runner change."
-    else
-      echo "Range: $server/$repo/compare/$base_sha...$head"
-      echo
-      if [ "$compare_ok" -eq 1 ]; then
-        [ -z "$commits" ] || echo "$commits"
-      else
-        echo "Commit list unavailable; see the range link."
-      fi
-    fi
+    echo "None filed: no failing web or Android test was found in the artifacts (goldens are listed above only)."
+  fi
+  if [ "$filer_status" -ne 0 ]; then
+    echo
+    echo "The per-test filer failed (exit $filer_status); see the report job log."
   fi
   echo
-  echo "Triage: a flake, or work for the pipeline? The maintainer decides and labels it."
+  echo "### Last green nightly"
+  echo
+  cat "$range_md"
+  echo
+  echo "The per-test issues carry the failure details, the commits since the last green nightly and the pipeline labels. Failing goldens have no per-test issue: triage them here."
 } >"$body"
 
 if [ -n "$open_issue" ]; then
@@ -177,3 +244,4 @@ else
     --description "A nightly E2E job failed (e2e.yml, #529)" >/dev/null 2>&1 || true
   gh issue create --repo "$repo" --title "$title" --label "$label" --body-file "$body"
 fi
+exit "$filer_status"
~~~~~

- [ ] **Step 4: Run the reporter and filer tests to verify they pass**

Run: `env -C <wt>/app $HOME/development/flutter/bin/flutter test test/tool/e2e_nightly_report_test.dart test/tool/nightly_e2e_tests_test.dart`
Expected: `All tests passed!` (26 + 25 tests).

- [ ] **Step 5: Confirm the reporter still never says agent-ready**

Run: `grep -c agent-ready <wt>/scripts/e2e/nightly-report.sh`
Expected: `0` (exit 1 is fine here).

- [ ] **Step 6: Commit**

`git -C <wt> add scripts/e2e/nightly-report.sh app/test/tool/e2e_nightly_report_test.dart`, then commit with `<scratch>/msg.txt`:

```
[ci] nightly E2E: tracker links the per-test issues (#586)

nightly-report.sh runs the per-test filer on every nightly, lists its
issues on the tracker instead of the commit list, and finds the tracker
by title or marker instead of the newest labelled issue (per-test issues
now carry the same label).

Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>
```

Run: `git -C <wt> log -1 --format=%B` and check the trailer.

---

### Task 4: Workflow comments and the workflow structure test

**Files:**
- Modify: `.github/workflows/e2e.yml` (patch `e2e.yml.patch`: header comment, `report-nightly` comment, download comment, step name `File or update the per-test and nightly-failure issues`; no permission, trigger or step change)
- Test: `app/test/tool/e2e_workflow_test.dart` (patch `e2e_workflow_test.dart.patch`: new test `the per-test filer (#586) labels its issues for the pipeline, never needs-human-decision`)

**Interfaces:**
- Consumes: the filer path and label line from Task 2, the `E2E_TEST_FILER` default from Task 3.

- [ ] **Step 1: Apply the workflow test patch**

Extract block `e2e_workflow_test.dart.patch` to `<scratch>/`, `git -C <wt> apply --check ...`, then `git -C <wt> apply ...`.

~~~~~ file=e2e_workflow_test.dart.patch
diff --git a/app/test/tool/e2e_workflow_test.dart b/app/test/tool/e2e_workflow_test.dart
index 6b626d5..5a7b470 100644
--- a/app/test/tool/e2e_workflow_test.dart
+++ b/app/test/tool/e2e_workflow_test.dart
@@ -282,5 +282,17 @@ void main() {
       expect(script, contains('label="nightly-e2e-failure"'));
       expect(script, isNot(contains('agent-ready')));
     });
+
+    test('the per-test filer (#586) labels its issues for the pipeline, never needs-human-decision', () {
+      const path = '../scripts/ci/nightly-e2e-tests.sh';
+      final filer = File(path).readAsStringSync();
+      expect(filer, contains('label="nightly-e2e-failure"'));
+      expect(filer, contains(r'--label agent-ready --label "$label" --label area:infra'));
+      expect(filer, isNot(contains('needs-human-decision')));
+      expect(Process.runSync('test', ['-x', path]).exitCode, 0);
+      // nightly-report.sh finds it next to itself: scripts/e2e/../ci/.
+      expect(File('../scripts/e2e/nightly-report.sh').readAsStringSync(),
+          contains(r'/../ci" && pwd)/nightly-e2e-tests.sh'));
+    });
   });
 }
~~~~~

- [ ] **Step 2: Run the workflow test**

Run: `env -C <wt>/app $HOME/development/flutter/bin/flutter test test/tool/e2e_workflow_test.dart`
Expected: `+21: All tests passed!` (the new test passes already because Tasks 2-3 landed; it guards the contract from now on).

- [ ] **Step 3: Apply the workflow patch**

Extract block `e2e.yml.patch` to `<scratch>/`, `git -C <wt> apply --check ...`, then `git -C <wt> apply ...`.

~~~~~ file=e2e.yml.patch
diff --git a/.github/workflows/e2e.yml b/.github/workflows/e2e.yml
index b2538fd..489e198 100644
--- a/.github/workflows/e2e.yml
+++ b/.github/workflows/e2e.yml
@@ -4,8 +4,9 @@ name: E2E
 # one-command runner (scripts/e2e/run.sh, #431) on a throwaway runner. Every
 # job is continue-on-error and none is a required check; promoting them to
 # blocking is a separate maintainer decision after >= 2 weeks of green
-# nightlies. After a nightly run, report-nightly files or updates a
-# nightly-e2e-failure issue when a job failed (#529). Docs: docs/testing/e2e-ci.md
+# nightlies. After a nightly run, report-nightly files or updates one
+# agent-ready issue per failing test (#586) and the nightly-e2e-failure
+# tracker issue (#529). Docs: docs/testing/e2e-ci.md
 
 on:
   workflow_dispatch:
@@ -251,7 +252,10 @@ jobs:
   # Nightly only (#529): `always()` so it runs when the jobs above fail. With
   # job-level continue-on-error neither the run conclusion nor
   # needs.<job>.result shows a failure, so the script reads each job's
-  # conclusion from the Jobs API. The only job allowed to write issues.
+  # conclusion from the Jobs API. The failing tests come from each suite's
+  # flutter_drive.log in the downloaded artifacts (scripts/ci/nightly-e2e-tests.sh,
+  # #586): one file per platform and suite, the job log's lines without its
+  # timestamps. The only job allowed to write issues.
   report-nightly:
     name: Nightly E2E report
     needs: [goldens, e2e-web, e2e-android]
@@ -266,7 +270,8 @@ jobs:
       - name: Checkout
         uses: actions/checkout@v4
 
-      # summary.txt (FAIL lines) and goldens/results.json of this attempt.
+      # summary.txt (FAIL lines), each suite's flutter_drive.log (per-test
+      # failures, #586) and goldens/results.json of this attempt.
       - name: Download artifacts
         uses: actions/download-artifact@v4
         continue-on-error: true
@@ -274,7 +279,7 @@ jobs:
           pattern: '*-${{ github.run_id }}-${{ github.run_attempt }}'
           path: nightly-artifacts
 
-      - name: File or update the nightly-failure issue
+      - name: File or update the per-test and nightly-failure issues
         env:
           GH_TOKEN: ${{ github.token }}
           GH_REPO: ${{ github.repository }}
~~~~~

- [ ] **Step 4: Validate the YAML** (PyYAML 6.0.3 is installed on the host)

Run: `python3 -c "import sys, yaml; yaml.safe_load(open(sys.argv[1])); print('yaml ok')" <wt>/.github/workflows/e2e.yml`
Expected: `yaml ok`

- [ ] **Step 5: Re-run the workflow test**

Run: `env -C <wt>/app $HOME/development/flutter/bin/flutter test test/tool/e2e_workflow_test.dart`
Expected: `+21: All tests passed!`

- [ ] **Step 6: Commit**

`git -C <wt> add .github/workflows/e2e.yml app/test/tool/e2e_workflow_test.dart`, commit with `<scratch>/msg.txt`:

```
[ci] e2e.yml: document the per-test nightly issues (#586)

Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>
```

Run: `git -C <wt> log -1 --format=%B` and check the trailer.

---

### Task 5: Docs

**Files:**
- Modify: `docs/testing/e2e-ci.md` (patch `e2e-ci.md.patch`: intro sentence, Jobs table row, tracker section updates, new section `## Per-test issues (#586)`, one troubleshooting row)

- [ ] **Step 1: Apply the docs patch**

Extract block `e2e-ci.md.patch` to `<scratch>/`, `git -C <wt> apply --check ...`, then `git -C <wt> apply ...`.

~~~~~ file=e2e-ci.md.patch
diff --git a/docs/testing/e2e-ci.md b/docs/testing/e2e-ci.md
index 6d059a8..01a28c7 100644
--- a/docs/testing/e2e-ci.md
+++ b/docs/testing/e2e-ci.md
@@ -2,7 +2,7 @@
 
 Part of epic #425. `.github/workflows/e2e.yml` runs the one-command runner ([e2e-runner.md](e2e-runner.md)) on `ubuntu-latest`.
 
-**Non-blocking:** every E2E job (`goldens`, `e2e-web`, `e2e-android`) has `continue-on-error: true`. None is a required check, so the merge gate is still the three `CI` jobs (`Analyze, Test & Build (web)`, `Build debug APK`, `Build iOS (no codesign)`). A failed nightly files an issue instead ([below](#nightly-failure-issue-529)).
+**Non-blocking:** every E2E job (`goldens`, `e2e-web`, `e2e-android`) has `continue-on-error: true`. None is a required check, so the merge gate is still the three `CI` jobs (`Analyze, Test & Build (web)`, `Build debug APK`, `Build iOS (no codesign)`). A failed nightly files issues instead: one per failing test ([below](#per-test-issues-586)) and the nightly tracker ([below](#nightly-failure-issue-529)).
 
 ## When it runs
 
@@ -23,7 +23,7 @@ GitHub disables scheduled workflows on public repositories after 60 days without
 | `goldens` | `scripts/e2e/run.sh goldens` (`flutter test --tags golden`). No backend. | 20 min |
 | `e2e-web` | Supabase CLI 2.121.0 → `supabase start -x …` → `scripts/e2e/run.sh web` on the preinstalled Chrome + chromedriver. | 45 min |
 | `e2e-android` | KVM → Supabase → cached AVD snapshot (API 37.0 `google_apis` x86_64 `pixel_7`, 3 GB, matching the local `pixel` AVD) → `reactivecircus/android-emulator-runner` → `scripts/e2e/run.sh android` (reuses `emulator-5554` and adds the `adb reverse`). | 60 min |
-| `report-nightly` | Nightly only, after the three jobs: files or updates the nightly-failure issue ([below](#nightly-failure-issue-529)). | 10 min |
+| `report-nightly` | Nightly only, after the three jobs: files or updates one issue per failing test ([below](#per-test-issues-586)) and the nightly tracker issue ([below](#nightly-failure-issue-529)). | 10 min |
 
 The pins match `ci.yml`: Flutter 3.47.7, the same pub cache key, and Temurin 17 plus the Gradle cache in `e2e-android` (the only job that runs Gradle). `app/test/tool/e2e_workflow_test.dart` fails CI's blocking Test step if they drift.
 
@@ -59,28 +59,71 @@ The last job, `report-nightly` (`Nightly E2E report`), runs only for the nightly
 
 **How it detects a failure.** Job-level `continue-on-error: true` makes the run conclude `success` when a job fails, and dependent jobs cannot rely on `needs.<job>.result` either. So `scripts/e2e/nightly-report.sh` reads each job's own `conclusion` from the Jobs API (`GET /repos/{owner}/{repo}/actions/runs/{run_id}/jobs`). Example: run 49657619599 (2026-12-15) concluded `success` while its `E2E web (non-blocking)` job concluded `failure`. Any conclusion other than `success` counts as failed: `failure`, `cancelled` (also when the whole run is cancelled), `timed_out`, or no result.
 
-| Nightly | Open issue labelled `nightly-e2e-failure`? | Reporter |
+The tracker is the open issue labelled `nightly-e2e-failure` titled `[nightly-e2e] Nightly E2E run failed` (a new one also carries `<!-- nightly-e2e-tracker -->`). The per-test issues ([below](#per-test-issues-586)) carry the same label and are never taken for the tracker, nor are pull requests.
+
+| Nightly | Open tracker? | Reporter |
 |---|---|---|
 | A job failed | No | Opens `[nightly-e2e] Nightly E2E run failed` with that label |
 | A job failed | Yes | Comments on it; never opens a second one |
-| Every job passed | Yes | Comments that the run passed; never closes it (a flake can pass by itself) |
-| Every job passed | No | Nothing |
+| Every job passed | Yes | Comments that the run passed, plus the per-test "passed" lines; never closes it (a flake can pass by itself) |
+| Every job passed | No | Nothing on the tracker (per-test "passed" comments still go out) |
 
 The issue or comment lists:
 
 - the failed jobs and their failed steps;
 - the failing suites (`FAIL` lines of each artifact's `summary.txt`) and failing golden tests (`goldens/results.json`), or a note that the artifacts list none;
 - the run link and the commit;
-- the last nightly older than this run where the same jobs passed (searched in the last 30 completed scheduled runs), a compare link and one line per commit since then.
+- one line per per-test issue: new, commented, reopened or passed;
+- the last nightly older than this run where the same jobs passed (searched in the last 30 completed scheduled runs) and a compare link. The commit list goes in the new per-test issues, not on the tracker.
 
-The test lists, the history and the commit list are best effort: a truncated `results.json` (e.g. a goldens job killed by its timeout) gets a "Could not parse" line, and a failed history or compare API call gets a note in its section. The issue or comment is still filed. Commit subjects and golden test names are rendered as code spans, so an `@name` in one notifies nobody. Pull requests that carry the label are ignored when looking for the open issue.
+The test lists, the history and the commit list are best effort: a truncated `results.json` (e.g. a goldens job killed by its timeout) gets a "Could not parse" line, and a failed history or compare API call gets a note in its section. The issue or comment is still filed. Commit subjects and golden test names are rendered as code spans, so an `@name` in one notifies nobody.
 
-It adds no label other than `nightly-e2e-failure`: the maintainer triages whether a failure is a flake or work for the pipeline, and labels it. Re-running a nightly reports again (one more comment).
+The tracker gets no label other than `nightly-e2e-failure`. The per-test issues are `agent-ready` (maintainer decision, 2026-12-22), so the pipeline picks them up. Failing goldens have no per-test issue: triage them on the tracker. Re-running a nightly reports again (one more comment on the tracker and on each per-test issue).
 
 **Permissions.** The workflow token stays `contents: read`. Only `report-nightly` gets `actions: read` (runs and jobs), `contents: read` (checkout, compare) and `issues: write` (issue, comment, and creating the label on first use). It has no `continue-on-error`, so a broken reporter turns the nightly run red.
 
 `app/test/tool/e2e_workflow_test.dart` pins the trigger condition and permissions. `app/test/tool/e2e_nightly_report_test.dart` runs the script against a stub `gh`, so no test calls GitHub.
 
+## Per-test issues (#586)
+
+`scripts/ci/nightly-e2e-tests.sh file` runs from `nightly-report.sh` on every nightly, also when every job passed.
+
+**Source.** Each suite's `flutter_drive.log` in the downloaded artifacts (`<artifact>/<timestamp>/<platform>/<suite>/flutter_drive.log`, found through the `FAIL` and `PASS` lines of `summary.txt`). `integrationDriver` (`app/test_driver/integration_test.dart`) prints the same block on web and Android:
+
+```
+Failure Details:
+Failure in method: ADM-03 admin brands: search filters, add brand, toggle verified
+══╡ EXCEPTION CAUGHT BY FLUTTER TEST FRAMEWORK ╞═════════════════
+The following TestFailure was thrown running a test:
+…
+end of failure 1
+```
+
+The artifact log holds the job log's lines without their timestamp prefix (checked byte for byte on run 51021071917), already split per platform and suite, and the report job has downloaded it. Web also prints a `result {…}` JSON line with `failureDetails`, Android does not, so the block is the one format both platforms share. Android's device-side copy of the exception (`I/flutter ( pid): …`) is ignored.
+
+Per failure, `scripts/ci/nightly-e2e-parse.jq` keeps the test id (the leading `ABC-01` of the description; a test without one is keyed `<suite>/<description slug>`), the description, platform, suite, artifact name, up to 8 exception lines, the first stack frame under `integration_test/` (the failing line) and the first frame in the suite file itself.
+
+**One issue per key.** Each body starts with `<!-- nightly-e2e-test:<key> -->` and `<!-- nightly-e2e-suite:<suite> -->`. The filer lists every issue labelled `nightly-e2e-failure`, open and closed (pull requests ignored), and then:
+
+| Issue for the key | Action |
+|---|---|
+| Open | Comments: run, commit, platforms, failing line, exception, artifacts, last green nightly |
+| Closed only | Reopens it, comments, re-adds `agent-ready` |
+| None, but an open issue without a marker whose title names the test id (filed by hand before #586) | Comments on that one |
+| None | Opens `[nightly-e2e] <test description>` with the labels `agent-ready`, `nightly-e2e-failure`, `area:infra` |
+
+A test id that fails on web and Android, or in two tests with the same id, is one issue. A flaky test therefore gets comments, never a second issue. `needs-human-decision` is never added: a failure text does not state a product decision, so the implementing agent or the maintainer adds it when one is needed. At most 10 new issues are opened per run (`E2E_MAX_NEW_ISSUES`); the rest are listed on the tracker as not filed.
+
+A new issue has the run link, the commit, the platforms, the artifact names with the `gh run download` command, per platform the failing line, the exception and the first 40 lines of the failure, the last green nightly with the compare link and the commits since then, and the local repro on a throwaway stack (`SUPABASE_WORKDIR=/tmp/e2e-stack … scripts/e2e/run.sh <platform> integration_test/<suite>.dart` from the repository root, see [local-supabase-e2e.md](local-supabase-e2e.md#isolated-stack-leave-a-shared-stack-alone)), never the shared stack on port 54321.
+
+**Fallbacks.** A `FAIL` suite whose log is missing or has no `Failure in method:` block (a crash, a timeout, a build error) files one `suite:<suite>` issue with the last 20 lines of the log. A failed web or Android job without any `summary.txt` line (backend setup, emulator boot) files one `job:<platform>` issue.
+
+**Passed.** An open per-test issue whose key did not fail, while its suite produced a parsed result on some platform (for a `job:` key: that platform has a `summary.txt`), gets "`<key>` passed in nightly run …". It is never closed: the fix PR closes it. Hand-filed issues without the marker get no "passed" comment.
+
+**Tracker lines and errors.** The filer prints one line per issue (``- #587 `ADM-03` (android, web): failed again, commented``); `nightly-report.sh` posts them under `### Per-test issues` on the tracker. A failed `gh` write is listed there, the rest is still filed, and the report job exits 1 after posting the tracker. If the issue list cannot be read, nothing is filed (no duplicates) and the job exits 1.
+
+`app/test/tool/nightly_e2e_tests_test.dart` runs the parser on trimmed real logs of run 51021071917 (`app/test/tool/fixtures/nightly_e2e/`) and the filer against a stub `gh`.
+
 ## Runtime and cost
 
 The repository is public, so standard GitHub-hosted runner minutes are free (the run's `timing` endpoint reports 0 billable ms).
@@ -118,3 +161,4 @@ This is a separate maintainer decision after at least two weeks of green nightli
 | `backend setup failed` | Read `backend.log` in the artifact. |
 | An AVD snapshot that stops booting | Bump the `-v1` suffix of the AVD cache key. |
 | `Nightly E2E report` fails | Read its log: a `gh api` call failed (token permissions or a GitHub outage). The nightly jobs' own results are unaffected; the next nightly reports again. |
+| `Nightly E2E report` fails after commenting on the tracker | The per-test filer failed (`nightly-e2e-tests: gh … failed` in the log); the tracker comment lists what was not filed. The next nightly retries. |
~~~~~

- [ ] **Step 2: No home paths in docs**

Run: `git -C <wt> grep -n --untracked -e "/hom[e]/" -- docs`
Expected: no output.

- [ ] **Step 3: Commit**

`git -C <wt> add docs/testing/e2e-ci.md`, commit with `<scratch>/msg.txt`:

```
docs(e2e-ci): per-test nightly issues and tracker changes (#586)

Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>
```

Run: `git -C <wt> log -1 --format=%B` and check the trailer.

---

### Task 6: Verify, drift check, push, PR, release the claim

- [ ] **Step 1:** `env -C <wt>/app $HOME/development/flutter/bin/flutter pub get` → exit 0.
- [ ] **Step 2:** `env -C <wt>/app $HOME/development/flutter/bin/flutter analyze lib test` → `No issues found!`
- [ ] **Step 3:** `env -C <wt>/app $HOME/development/flutter/bin/flutter test test/tool/nightly_e2e_tests_test.dart test/tool/e2e_nightly_report_test.dart test/tool/e2e_workflow_test.dart` → `+72: All tests passed!`
- [ ] **Step 4:** `env -C <wt>/app $HOME/development/flutter/bin/flutter test --exclude-tags golden --reporter failures-only` (timeout 10 min) → ends with `All other tests passed!` (planner baseline: +2404 ~14 before the extra tests of this plan).
- [ ] **Step 5:** `git -C <wt> grep -n --untracked -e "/hom[e]/" -- docs` → no output.
- [ ] **Step 6: Drift check.** `git -C <wt> fetch origin`, then `git -C <wt> log origin/master..HEAD --oneline` → exactly the plan commit plus the four task commits of this branch, nothing else. If `origin/master` moved and touches these files, rebase (`git -C <wt> rebase origin/master`), re-run Steps 2-4. Never force-push a shared branch; this branch is new, so a plain push is enough.
- [ ] **Step 7: Trailers.** `git -C <wt> log origin/master..HEAD --format=%B` → every message ends with `Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>`.
- [ ] **Step 8: Push.** `git -C <wt> push -u origin agent/issue-586-nightly-per-test-issues`
- [ ] **Step 9: PR.** Write `<scratch>/pr.md` (Write tool) with:
  - `Closes #586`
  - Summary: `scripts/ci/nightly-e2e-tests.sh` (+ `nightly-e2e-parse.jq`, `nightly-e2e-render.jq`) parses each failing suite's `flutter_drive.log` from the nightly artifacts (why artifacts: same lines as the job log without timestamps, split per platform and suite, already downloaded); one `agent-ready` / `nightly-e2e-failure` / `area:infra` issue per test id with markers `<!-- nightly-e2e-test:<id> -->` / `<!-- nightly-e2e-suite:<suite> -->`; open → comment, closed → reopen + comment + `agent-ready`, hand-filed open issue naming the id in its title (#587, #588) → comment, none → create (max 10 per run); suite-level and job-level fallbacks; "passed" comments, never closes; `nightly-report.sh` now runs the filer every night, lists its issues on the tracker (#545) under `### Per-test issues` instead of the commit list, and finds the tracker by title/marker (before, it took the newest open labelled issue, which would now be #588).
  - What was run: `flutter analyze lib test` (0 issues), the three tool test files (72 tests), `flutter test --exclude-tags golden` (result), the YAML parse check.
  - What was NOT run: a real nightly (the workflow was not dispatched, no test issue was created); `actionlint`/`shellcheck` (not installed). The first real check is the next 02:30 UTC nightly on `master`: expect comments on #587 (ADM-03) and #588 (ADD-05) and the tracker #545 listing them.
  - Last line: `🤖 Generated with [Claude Code](https://claude.com/claude-code)`
  Run: `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-586-nightly-per-test-issues --title "[ci] nightly E2E: file or update one agent-ready issue per failing test (#586)" --body-file <scratch>/pr.md` → prints the PR URL.
- [ ] **Step 10 (A9): Link and release.** `gh issue comment 586 --repo Maortz/allergy-detector --body "Implementation PR: #<pr number>. Not exercised by a real nightly yet; the next scheduled run is the first live check."`, then `gh issue edit 586 --repo Maortz/allergy-detector --remove-label agent-in-progress`.
- [ ] **Step 11:** Do not merge, approve, or push to `master`. Report the PR URL and the test results.
