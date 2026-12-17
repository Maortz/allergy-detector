# Nightly E2E failure issue (#529) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task, inline in one session (no sub-agents). Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** When a job of the nightly (`schedule`) run of `.github/workflows/e2e.yml` fails, open a GitHub issue labelled `nightly-e2e-failure`, or comment on the open one; when the nightly passes while that issue is open, comment that it passed (never close).

**Architecture:** A new final job `report-nightly` in `e2e.yml` (`needs` the three E2E jobs, `if: always() && github.event_name == 'schedule'`, the only job with `issues: write`) downloads this attempt's artifacts and runs a new bash script `scripts/e2e/nightly-report.sh`. The script reads each job's real `conclusion` from the Actions Jobs API, finds the last scheduled run where the same jobs passed, and files or updates the issue with `gh`. The script is unit-tested by running the real script against a stub `gh` on `PATH` that serves canned JSON (the pattern of `app/test/tool/e2e_runner_script_test.dart`), so tests never call GitHub.

**Tech Stack:** GitHub Actions YAML, bash + `jq` + `gh` CLI (all preinstalled on `ubuntu-latest`; `jq` is also in `docker/Dockerfile` and on the dev host), Dart `flutter_test` + `package:yaml` for tests.

**Spec:** GitHub issue #529 (`gh issue view 529 --repo Maortz/allergy-detector`). Acceptance criteria are copied into Global Constraints below.

## State at hand-off

- Branch `agent/issue-529-nightly-failure-issue` and worktree `<repo>/.claude/worktrees/issue-529` already exist (created from `origin/master` at `0d79894`). This plan is committed on the branch as its first commit. **Start at Task 1**, working only in the worktree.
- `<repo>` is the repository root (the main checkout). Leave the main checkout on `master` and untouched; never commit or delete its untracked `.claude/jobs/`.
- Flutter: `$HOME/development/flutter/bin/flutter`. Run Flutter from the worktree's `app/` with `env -C <repo>/.claude/worktrees/issue-529/app $HOME/development/flutter/bin/flutter ...`.
- Host rule: ONE shell command per tool call. No `&&`, `;` or pipes chaining commands. Use `git -C <path>` instead of `cd`.
- **Never** dispatch the workflow (`gh workflow run`) and **never** create a test issue, label or comment in the repo to try this out. Verification is the Dart tests plus `flutter analyze`. `actionlint`, `yamllint` and `shellcheck` are not installed on the host: do not install them.
- Pre-existing failures: master is red on 3 tests in `app/test/tool/e2e_runner_script_test.dart` (issue #528, fixed in unmerged PR #531). They are expected here. Do not fix them; report them as pre-existing in the PR body. Any other failure is in scope.
- No screen is affected (CI-only change): `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` is **not** updated (A6 skipped).

## Why the Jobs API (mechanism decision)

Every E2E job has job-level `continue-on-error: true`. GitHub documents job-level `continue-on-error` as "prevents a workflow run from failing when a job fails", and a dependent job's `needs.<job_id>.result` is the result after that override is applied: it is widely reported as `success` for a failed `continue-on-error` job, and GitHub does not document it as reporting `failure`. So neither the run conclusion nor `needs.<job>.result` can be relied on (the issue's own acceptance criterion says the same).

Verified on the real failed nightly, run 49657619599 (2026-12-15, `event: schedule`), with read-only API calls:

- `GET /repos/Maortz/allergy-detector/actions/runs/49657619599` → `"conclusion": "success"` (the failure was invisible).
- `GET /repos/Maortz/allergy-detector/actions/runs/49657619599/jobs` → `E2E web (non-blocking)`: `"conclusion": "failure"` with failed step `E2E web`; the other two jobs `success`.

So the reporter reads each job's own `conclusion` from the Jobs API. Rejected alternative: each job exporting `job.status` through a job output set by a final `if: always()` step. It needs edits in all three jobs, yields nothing when a job times out or is cancelled before its last step, and the "last nightly where these jobs passed" lookup needs the Jobs API for older runs anyway. The Jobs API covers both with one mechanism. Any conclusion other than `success` (`failure`, `cancelled`, `timed_out`, `null`, or the job missing from the list) counts as failed.

## Global Constraints

- The final job runs after `goldens`, `e2e-web` and `e2e-android`, only for `schedule`, also when they fail: `needs: [goldens, e2e-web, e2e-android]`, `if: always() && github.event_name == 'schedule'`.
- It detects the real result of each job (Jobs API `conclusion`, see above).
- On failure with no open issue: open one naming the failed jobs, the failing suites/tests when available, the run link, the commit, and the commit range since the last nightly in which those jobs passed.
- On failure with that issue open: comment on it; never open another. Identification: open issue with label `nightly-e2e-failure` (title marker `[nightly-e2e]` is for humans only).
- On pass with that issue open: comment that the run passed; never close it.
- Never add `agent-ready` (the script adds no label other than `nightly-e2e-failure`, and the string `agent-ready` must not appear in the script).
- `issues: write` is granted to `report-nightly` only. Workflow-level `permissions` stays exactly `contents: read`. `report-nightly` gets exactly `actions: read`, `contents: read`, `issues: write`.
- `workflow_dispatch` and `run-e2e` PR runs never create or comment (guaranteed by the `if`).
- `app/test/tool/e2e_workflow_test.dart` covers the trigger condition and permissions; `docs/testing/e2e-ci.md` describes the behavior.
- Out of scope: making any E2E job required; fixing any E2E failure; Slack/email.
- Committed text must not contain absolute local paths (no home directory paths).

## Review Focus

- Re-run of a scheduled run (attempt 2): `github.event_name` is still `schedule`, so it reports again (a second comment). The Jobs API default `filter=latest` returns the latest attempt's jobs, and the artifact pattern includes `run_attempt`. Accepted; documented, no test.
- A manually cancelled nightly: `always()` still runs the reporter and the cancelled jobs count as failed (`cancelled`). Pinned by the test `a job that is missing or cancelled counts as failed` (Task 1).
- Jobs renamed since earlier nightlies: older runs have no job of that name, so they never count as passing; the body says no passing nightly was found. Pinned by `no passing nightly in the history` (Task 1).
- Artifacts missing (download step failed or nothing uploaded): the body falls back to a "None listed in the artifacts" line instead of failing. Pinned by `a failed job with the issue open comments on it and opens no other` (Task 1, no artifacts dir).
- Label already exists (every run after the first): `gh label create` fails and must be ignored. Pinned by `an existing label is not an error` (Task 1).

## Open PRs touching nearby files (risk)

Checked with `gh pr diff <n> --name-only`:
- #531 edits `scripts/e2e/run.sh`, `app/test/tool/e2e_runner_script_test.dart`, `docs/testing/e2e-runner.md`, `docs/testing/e2e-suite-c.md`. No overlap: this plan creates a new script and test and does not touch those files.
- #396 edits `.github/workflows/ci.yml` (which `e2e_workflow_test.dart` reads for pins and CI job names). No textual overlap; if #396 renames a CI job, the name-collision assertion still holds unless it is renamed to `Nightly E2E report`.
- #527 is app code only.
No open PR edits `.github/workflows/e2e.yml`, `docs/testing/e2e-ci.md` or `app/test/tool/e2e_workflow_test.dart`. Keep edits localized anyway: append the new job at the end of `e2e.yml`, append the new test group at the end of `main()`.

## File Structure

- Create `scripts/e2e/nightly-report.sh` (mode 755): the reporter. Inputs from env; talks to GitHub only through `gh`.
- Create `app/test/tool/e2e_nightly_report_test.dart`: runs the real script with a stub `gh` serving fixtures.
- Modify `.github/workflows/e2e.yml`: header comment line + new job `report-nightly` appended after `e2e-android`.
- Modify `app/test/tool/e2e_workflow_test.dart`: job-set test + new group `nightly report (#529)`.
- Modify `docs/testing/e2e-ci.md`: intro line, Jobs table row, new section `## Nightly failure issue (#529)`, one troubleshooting row.

---

### Task 1: The reporter script, tested against a stub `gh`

**Files:**
- Create: `scripts/e2e/nightly-report.sh`
- Test: `app/test/tool/e2e_nightly_report_test.dart`

**Interfaces:**
- Produces: `scripts/e2e/nightly-report.sh` (no arguments). Env: `GH_REPO` (`owner/name`, required), `E2E_RUN_ID` (required), `E2E_HEAD_SHA` (required), `E2E_SERVER_URL` (default `https://github.com`), `E2E_ARTIFACTS_DIR` (optional; dir holding one sub-dir per downloaded artifact), `E2E_HISTORY_LIMIT` (default `30`), `GH_TOKEN` (used by `gh` only). Exit 0 on success, 2 if a required variable is missing, non-zero if a `gh api` call fails.
- Produces (Task 2 relies on these exact strings): `label="nightly-e2e-failure"` line, and the watched job names written as `"Goldens (non-blocking)" "E2E web (non-blocking)" "E2E Android (non-blocking)"` inside `watched=(...)`.
- Exact `gh` call forms (the stub depends on them): every API read is `gh api "<endpoint>"` with the endpoint as the only argument after `api`; writes are
  - `gh label create nightly-e2e-failure --repo <repo> --color B60205 --description "<text>"` (output and failure ignored)
  - `gh issue create --repo <repo> --title "[nightly-e2e] Nightly E2E run failed" --label nightly-e2e-failure --body-file <file>`
  - `gh issue comment <n> --repo <repo> --body-file <file>`
- Endpoints, in call order: `repos/<repo>/actions/runs/<run_id>/jobs`; `repos/<repo>/issues?labels=nightly-e2e-failure&state=open&per_page=1`; (failure only) `repos/<repo>/actions/workflows/e2e.yml/runs?event=schedule&status=completed&per_page=<limit>`, then `repos/<repo>/actions/runs/<id>/jobs` per earlier run until one passes; then `repos/<repo>/compare/<base>...<head>` only when a base was found and differs from the head.

- [ ] **Step 1: Write the failing test** — create `app/test/tool/e2e_nightly_report_test.dart`:

```dart
// Tests for scripts/e2e/nightly-report.sh (issue #529). They run the REAL
// script with a stub `gh` first on PATH that serves canned API responses
// (fixtures keyed by endpoint), so GitHub is never called and no issue,
// comment or label is ever created.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

final String scriptPath = File('../scripts/e2e/nightly-report.sh').absolute.path;

const String repo = 'o/r';
const String runId = '1000';
const String headSha = 'cccccccccccccccccccccccccccccccccccccccc';
const String prevFailSha = 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';
const String passSha = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
const String goldens = 'Goldens (non-blocking)';
const String web = 'E2E web (non-blocking)';
const String android = 'E2E Android (non-blocking)';
const String issuesEndpoint = 'repos/o/r/issues?labels=nightly-e2e-failure&state=open&per_page=1';
const String runsEndpoint =
    'repos/o/r/actions/workflows/e2e.yml/runs?event=schedule&status=completed&per_page=30';
const String compareEndpoint = 'repos/o/r/compare/$passSha...$headSha';

const Map<String, String> allPass = {goldens: 'success', web: 'success', android: 'success'};
const Map<String, String> webFails = {goldens: 'success', web: 'failure', android: 'success'};

String jobsEndpoint(String id) => 'repos/o/r/actions/runs/$id/jobs';

/// A Jobs API response. The reporter's own (in-progress) job is always listed
/// too and must be ignored.
Map<String, Object?> jobsJson(Map<String, String> conclusions,
        {Map<String, List<String>> failedSteps = const {}}) =>
    {
      'jobs': [
        for (final e in conclusions.entries)
          {
            'name': e.key,
            'status': 'completed',
            'conclusion': e.value,
            'steps': [
              {'name': 'Checkout', 'conclusion': 'success'},
              for (final s in failedSteps[e.key] ?? const <String>[]) {'name': s, 'conclusion': 'failure'},
            ],
          },
        {'name': 'Nightly E2E report', 'status': 'in_progress', 'conclusion': null, 'steps': <Object>[]},
      ],
    };

Map<String, Object?> runsJson(List<(String, String)> runs) => {
      'workflow_runs': [for (final (id, sha) in runs) {'id': int.parse(id), 'head_sha': sha}],
    };

class ReportEnv {
  ReportEnv._(this.root);

  final Directory root;

  String get stubs => '${root.path}/stubs';
  String get state => '${root.path}/state';
  String get fixtures => '${root.path}/fixtures';
  String get artifacts => '${root.path}/artifacts';

  static ReportEnv create() {
    final env = ReportEnv._(Directory.systemTemp.createTempSync('e2e_nightly_report_test'));
    for (final dir in [env.stubs, env.state, env.fixtures]) {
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
if [ "$1 $2" = "label create" ]; then exit "${STUB_LABEL_EXIT:-0}"; fi
while [ $# -gt 0 ]; do
  if [ "$1" = --body-file ]; then cp "$2" "$STUB_STATE/body.md"; fi
  shift
done
echo "https://github.com/o/r/issues/99"
''');
    Process.runSync('chmod', ['+x', gh.path]);
    return env;
  }

  /// Serves [json] for `gh api <endpoint>`.
  void serve(String endpoint, Object? json) => File(
          '$fixtures/${endpoint.replaceAll(RegExp('[^A-Za-z0-9]'), '_')}.json')
      .writeAsStringSync(jsonEncode(json));

  /// The usual history: 1000 is this run (must be skipped), 999 had the web
  /// job failing too, 998 passed everything.
  void serveHistory() {
    serve(runsEndpoint, runsJson([(runId, headSha), ('999', prevFailSha), ('998', passSha)]));
    serve(jobsEndpoint('999'), jobsJson(webFails));
    serve(jobsEndpoint('998'), jobsJson(allPass));
    serve(compareEndpoint, {
      'commits': [
        {'sha': '1234567890abcdef1234567890abcdef12345678', 'commit': {'message': 'fix: something\n\ndetails'}},
      ],
    });
  }

  void openIssue(int? number) =>
      serve(issuesEndpoint, number == null ? <Object>[] : [{'number': number}]);

  void writeArtifact(String path, String content) {
    final f = File('$artifacts/$path');
    f.parent.createSync(recursive: true);
    f.writeAsStringSync(content);
  }

  String get calls {
    final f = File('$state/calls.log');
    return f.existsSync() ? f.readAsStringSync() : '';
  }

  List<String> callLines(String prefix) =>
      calls.split('\n').where((l) => l.startsWith(prefix)).toList();

  String get body => File('$state/body.md').readAsStringSync();

  Future<ProcessResult> run({Map<String, String> env = const {}, Set<String> unset = const {}}) {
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
    return Process.run('/bin/bash', [scriptPath],
        includeParentEnvironment: false, environment: environment);
  }

  void dispose() => root.deleteSync(recursive: true);
}

void main() {
  late ReportEnv e;
  setUp(() => e = ReportEnv.create());
  tearDown(() => e.dispose());

  test('is executable (the workflow runs it directly)', () {
    expect(Process.runSync('test', ['-x', scriptPath]).exitCode, 0);
  });

  test('exits 2 when a required variable is missing, before calling gh', () async {
    final r = await e.run(unset: {'E2E_RUN_ID'});
    expect(r.exitCode, 2);
    expect(r.stderr, contains('E2E_RUN_ID is not set'));
    expect(e.calls, isEmpty);
  });

  test('every job passed and no open issue: touches no issue', () async {
    e.serve(jobsEndpoint(runId), jobsJson(allPass));
    e.openIssue(null);
    final r = await e.run();
    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
    expect(e.callLines('gh issue'), isEmpty);
    expect(e.callLines('gh label'), isEmpty);
  });

  test('every job passed with the issue open: comments that it passed, never closes', () async {
    e.serve(jobsEndpoint(runId), jobsJson(allPass));
    e.openIssue(77);
    final r = await e.run();
    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
    final comments = e.callLines('gh issue comment');
    expect(comments, hasLength(1));
    expect(comments.single, startsWith('gh issue comment 77 --repo o/r --body-file '));
    expect(e.body, contains('passed every job'));
    expect(e.body, contains('https://github.com/o/r/actions/runs/1000'));
    expect(e.calls, isNot(contains('close')));
    expect(e.callLines('gh issue create'), isEmpty);
  });

  test('a failed job with no open issue opens one with jobs, suites, run, commit and range', () async {
    e.serve(jobsEndpoint(runId), jobsJson(webFails, failedSteps: {web: ['E2E web']}));
    e.openIssue(null);
    e.serveHistory();
    e.writeArtifact('e2e-web-1000-1/20261216T023000Z/summary.txt',
        'PASS web e2e_poc_test\nFAIL web search_scan_test\n');
    final r = await e.run();
    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
    expect(e.callLines('gh label create'),
        [startsWith('gh label create nightly-e2e-failure --repo o/r --color B60205 --description ')]);
    final creates = e.callLines('gh issue create');
    expect(creates, hasLength(1));
    expect(creates.single,
        startsWith('gh issue create --repo o/r --title [nightly-e2e] Nightly E2E run failed --label nightly-e2e-failure --body-file '));
    final b = e.body;
    expect(b, contains('## Nightly E2E failed'));
    expect(b, contains('Run: https://github.com/o/r/actions/runs/1000'));
    expect(b, contains('Commit: https://github.com/o/r/commit/$headSha'));
    expect(b, contains('- $web (failure; failed step: E2E web)'));
    expect(b, isNot(contains('- $goldens')));
    expect(b, isNot(contains('- $android')));
    expect(b, contains('- FAIL web search_scan_test'));
    expect(b, isNot(contains('e2e_poc_test')));
    // 999 failed the web job too, so the base is 998.
    expect(b, contains('Last nightly where these jobs passed: https://github.com/o/r/actions/runs/998 (commit aaaaaaa).'));
    expect(b, contains('Range: https://github.com/o/r/compare/$passSha...$headSha'));
    expect(b, contains('- 1234567 fix: something'));
    expect(b, isNot(contains('details')));
    expect(e.callLines('gh api ${jobsEndpoint(runId)}'), hasLength(1),
        reason: 'the current run is never used as its own base');
    expect(e.calls, isNot(contains('agent-ready')));
    expect(e.callLines('gh issue comment'), isEmpty);
  });

  test('a failed job with the issue open comments on it and opens no other', () async {
    e.serve(jobsEndpoint(runId), jobsJson(webFails, failedSteps: {web: ['E2E web']}));
    e.openIssue(77);
    e.serveHistory();
    final r = await e.run(env: {'E2E_ARTIFACTS_DIR': '${e.root.path}/no-artifacts'});
    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
    final comments = e.callLines('gh issue comment');
    expect(comments, hasLength(1));
    expect(comments.single, startsWith('gh issue comment 77 --repo o/r --body-file '));
    expect(e.callLines('gh issue create'), isEmpty);
    expect(e.callLines('gh label'), isEmpty);
    expect(e.body, contains('## Nightly E2E failed'));
    expect(e.body, contains('None listed in the artifacts'));
  });

  test('a job that is missing or cancelled counts as failed', () async {
    e.serve(jobsEndpoint(runId), jobsJson({web: 'success', android: 'cancelled'}));
    e.openIssue(null);
    e.serveHistory();
    e.serve('repos/o/r/compare/$prevFailSha...$headSha', {'commits': <Object>[]});
    final r = await e.run();
    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
    expect(e.body, contains('- $goldens (no result)'));
    expect(e.body, contains('- $android (cancelled)'));
    expect(e.body, isNot(contains('- $web')));
    // 999 passed goldens and android, so it is the base for this failure set.
    expect(e.body, contains('https://github.com/o/r/actions/runs/999 (commit bbbbbbb)'));
  });

  test('lists failing golden tests from results.json', () async {
    e.serve(jobsEndpoint(runId),
        jobsJson({goldens: 'failure', web: 'success', android: 'success'}, failedSteps: {goldens: ['Goldens']}));
    e.openIssue(null);
    e.serveHistory();
    e.serve('repos/o/r/compare/$prevFailSha...$headSha', {'commits': <Object>[]});
    e.writeArtifact(
        'goldens-1000-1/20261216T023000Z/goldens/results.json',
        [
          {'type': 'testStart', 'test': {'id': 1, 'name': 'loading /x/home_golden_test.dart'}},
          {'type': 'testDone', 'testID': 1, 'result': 'success', 'hidden': true},
          {'type': 'testStart', 'test': {'id': 2, 'name': 'home screen golden'}},
          {'type': 'testDone', 'testID': 2, 'result': 'failure', 'hidden': false},
          {'type': 'testStart', 'test': {'id': 3, 'name': 'scan screen golden'}},
          {'type': 'testDone', 'testID': 3, 'result': 'success', 'hidden': false},
        ].map(jsonEncode).join('\n'));
    final r = await e.run();
    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
    expect(e.body, contains('- $goldens (failure; failed step: Goldens)'));
    expect(e.body, contains('- FAIL goldens home screen golden'));
    expect(e.body, isNot(contains('scan screen golden')));
    expect(e.body, isNot(contains('loading')));
  });

  test('no passing nightly in the history', () async {
    e.serve(jobsEndpoint(runId), jobsJson(webFails));
    e.openIssue(null);
    e.serve(runsEndpoint, runsJson([(runId, headSha), ('999', prevFailSha)]));
    e.serve(jobsEndpoint('999'), jobsJson(webFails));
    final r = await e.run();
    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
    expect(e.body, contains('No nightly in the last 30 scheduled runs passed these jobs.'));
    expect(e.body, isNot(contains('Range:')));
    expect(e.callLines('gh api repos/o/r/compare'), isEmpty);
  });

  test('same commit as the last passing nightly: no range', () async {
    e.serve(jobsEndpoint(runId), jobsJson(webFails));
    e.openIssue(null);
    e.serve(runsEndpoint, runsJson([(runId, headSha), ('998', headSha)]));
    e.serve(jobsEndpoint('998'), jobsJson(allPass));
    final r = await e.run();
    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
    expect(e.body, contains('No new commits since then'));
    expect(e.body, isNot(contains('Range:')));
    expect(e.callLines('gh api repos/o/r/compare'), isEmpty);
  });

  test('an existing label is not an error', () async {
    e.serve(jobsEndpoint(runId), jobsJson(webFails));
    e.openIssue(null);
    e.serveHistory();
    final r = await e.run(env: {'STUB_LABEL_EXIT': '1'});
    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
    expect(e.callLines('gh issue create'), hasLength(1));
  });
}
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `env -C <repo>/.claude/worktrees/issue-529/app $HOME/development/flutter/bin/flutter test test/tool/e2e_nightly_report_test.dart`
Expected: FAIL (the script does not exist: `is executable` fails, the others exit 127).

- [ ] **Step 3: Implement `scripts/e2e/nightly-report.sh`**

Write it exactly like this (copy, constants and `gh` call forms are pinned by the tests and by Task 2):

```bash
#!/usr/bin/env bash
# Nightly E2E reporter (issue #529). The last job of a scheduled e2e.yml run
# runs it. Job-level continue-on-error makes the run (and needs.<job>.result)
# report success even when a job failed, so this reads each job's own
# conclusion from the Actions Jobs API. It opens one issue labelled
# nightly-e2e-failure, or comments on the open one; on a pass it only comments
# on an open issue. It never closes an issue and adds no other label.
#
# Env: GH_REPO, E2E_RUN_ID, E2E_HEAD_SHA (required); E2E_SERVER_URL,
# E2E_ARTIFACTS_DIR, E2E_HISTORY_LIMIT (optional); GH_TOKEN (for gh).
# Every `gh api` call passes only the endpoint (the test stub keys on it).
# Tests: app/test/tool/e2e_nightly_report_test.dart. Docs: docs/testing/e2e-ci.md
set -euo pipefail

label="nightly-e2e-failure"
title="[nightly-e2e] Nightly E2E run failed"
watched=("Goldens (non-blocking)" "E2E web (non-blocking)" "E2E Android (non-blocking)")

for v in GH_REPO E2E_RUN_ID E2E_HEAD_SHA; do
  if [ -z "${!v:-}" ]; then
    echo "nightly-report: $v is not set" >&2
    exit 2
  fi
done
repo="$GH_REPO"
run_id="$E2E_RUN_ID"
head="$E2E_HEAD_SHA"
server="${E2E_SERVER_URL:-https://github.com}"
artifacts="${E2E_ARTIFACTS_DIR:-}"
limit="${E2E_HISTORY_LIMIT:-30}"
run_url="$server/$repo/actions/runs/$run_id"

# conclusion <jobs json> <job name>: the job's conclusion, or "no result".
conclusion() {
  jq -r --arg n "$2" '[.jobs[] | select(.name == $n)][0].conclusion // "no result"' <<<"$1"
}

# failed_steps <jobs json> <job name>: comma-separated failed step names.
failed_steps() {
  jq -r --arg n "$2" '([.jobs[] | select(.name == $n)][0].steps // []) | map(select(.conclusion == "failure") | .name) | join(", ")' <<<"$1"
}

# FAIL lines of every artifact's summary.txt (run.sh) and failing golden tests.
failing_tests() {
  [ -n "$artifacts" ] && [ -d "$artifacts" ] || return 0
  local f
  for f in "$artifacts"/*/*/summary.txt; do
    [ -f "$f" ] || continue
    grep '^FAIL ' "$f" | sed 's/^/- /' || true
  done
  for f in "$artifacts"/*/*/goldens/results.json; do
    [ -f "$f" ] || continue
    jq -rs '(map(select(.type == "testStart")) | map({key: (.test.id | tostring), value: .test.name}) | from_entries) as $names
      | .[] | select(.type == "testDone" and .result != "success" and (.hidden | not))
      | "- FAIL goldens " + $names[.testID | tostring]' "$f"
  done
}

jobs_json="$(gh api "repos/$repo/actions/runs/$run_id/jobs")"
failed=()
for name in "${watched[@]}"; do
  if [ "$(conclusion "$jobs_json" "$name")" != success ]; then failed+=("$name"); fi
done

open_issue="$(gh api "repos/$repo/issues?labels=$label&state=open&per_page=1" | jq -r '.[0].number // empty')"
body="$(mktemp)"
trap 'rm -f "$body"' EXIT

if [ "${#failed[@]}" -eq 0 ]; then
  if [ -z "$open_issue" ]; then
    echo "nightly-report: every job passed; no open $label issue"
    exit 0
  fi
  printf 'Nightly run %s on %s passed every job. Leaving this issue open: a flake can pass by itself.\n' \
    "$run_url" "$head" >"$body"
  gh issue comment "$open_issue" --repo "$repo" --body-file "$body"
  exit 0
fi

# Newest completed scheduled run (not this one) where every failed job passed.
base_run=""
base_sha=""
runs="$(gh api "repos/$repo/actions/workflows/e2e.yml/runs?event=schedule&status=completed&per_page=$limit")"
while read -r -u 3 id sha; do
  [ -n "$id" ] && [ "$id" != "$run_id" ] || continue
  prev="$(gh api "repos/$repo/actions/runs/$id/jobs")"
  ok=1
  for name in "${failed[@]}"; do
    if [ "$(conclusion "$prev" "$name")" != success ]; then ok=0; break; fi
  done
  if [ "$ok" -eq 1 ]; then base_run="$id"; base_sha="$sha"; break; fi
done 3< <(jq -r '.workflow_runs[] | "\(.id) \(.head_sha)"' <<<"$runs")

tests="$(failing_tests)"
{
  echo "## Nightly E2E failed"
  echo
  echo "Run: $run_url"
  echo "Commit: $server/$repo/commit/$head"
  echo
  echo "### Failed jobs"
  echo
  for name in "${failed[@]}"; do
    steps="$(failed_steps "$jobs_json" "$name")"
    if [ -n "$steps" ]; then
      echo "- $name ($(conclusion "$jobs_json" "$name"); failed step: $steps)"
    else
      echo "- $name ($(conclusion "$jobs_json" "$name"))"
    fi
  done
  echo
  echo "### Failing suites and tests"
  echo
  echo "${tests:-None listed in the artifacts; see the job logs of the run.}"
  echo
  echo "### Commits"
  echo
  if [ -z "$base_sha" ]; then
    echo "No nightly in the last $limit scheduled runs passed these jobs."
  else
    echo "Last nightly where these jobs passed: $server/$repo/actions/runs/$base_run (commit ${base_sha:0:7})."
    if [ "$base_sha" = "$head" ]; then
      echo "No new commits since then: likely a flake or a runner change."
    else
      echo "Range: $server/$repo/compare/$base_sha...$head"
      echo
      gh api "repos/$repo/compare/$base_sha...$head" |
        jq -r '.commits[] | "- \(.sha[0:7]) \(.commit.message | split("\n")[0])"'
    fi
  fi
  echo
  echo "Triage: a flake, or work for the pipeline? The maintainer decides and labels it."
} >"$body"

if [ -n "$open_issue" ]; then
  gh issue comment "$open_issue" --repo "$repo" --body-file "$body"
else
  gh label create "$label" --repo "$repo" --color B60205 \
    --description "A nightly E2E job failed (e2e.yml, #529)" >/dev/null 2>&1 || true
  gh issue create --repo "$repo" --title "$title" --label "$label" --body-file "$body"
fi
```

- [ ] **Step 4: Make the script executable**

Run: `chmod +x <repo>/.claude/worktrees/issue-529/scripts/e2e/nightly-report.sh`
Expected: no output.

- [ ] **Step 5: Run the test to verify it passes**

Run: `env -C <repo>/.claude/worktrees/issue-529/app $HOME/development/flutter/bin/flutter test test/tool/e2e_nightly_report_test.dart`
Expected: `All tests passed!` (11 tests). Every failure-path test must serve every endpoint the script calls (the stub exits 1 on a missing fixture, which fails the script under `set -e`). If a body assertion fails, print the body by adding `reason: e.body` to that `expect` while debugging; fix the script, not the pinned strings.

- [ ] **Step 6: Commit**

```bash
git -C <repo>/.claude/worktrees/issue-529 add scripts/e2e/nightly-report.sh app/test/tool/e2e_nightly_report_test.dart
```
```bash
git -C <repo>/.claude/worktrees/issue-529 commit -m "[ci] Nightly E2E reporter script (#529)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```
Then confirm the mode was recorded: `git -C <repo>/.claude/worktrees/issue-529 ls-files -s scripts/e2e/nightly-report.sh` must start with `100755`.

---

### Task 2: The `report-nightly` job in `e2e.yml`, its workflow tests and the docs

**Files:**
- Modify: `.github/workflows/e2e.yml` (header comment lines 3-7; append job after line 248)
- Modify: `app/test/tool/e2e_workflow_test.dart` (lines 79-81; new group at the end of `main()`)
- Modify: `docs/testing/e2e-ci.md`

**Interfaces:**
- Consumes: `scripts/e2e/nightly-report.sh` and its env contract, `label="nightly-e2e-failure"` and the `watched=(...)` names from Task 1.

- [ ] **Step 1: Write the failing workflow tests** in `app/test/tool/e2e_workflow_test.dart`

Add below `const List<String> e2eJobs ...`:

```dart
/// The nightly-only job that files or updates the failure issue (#529).
const String reportJob = 'report-nightly';
```

Replace the test `has exactly the goldens, e2e-web and e2e-android jobs` with:

```dart
    test('has exactly the goldens, e2e-web, e2e-android and report-nightly jobs', () {
      expect((e2e['jobs'] as YamlMap).keys.toSet(), <String>{...e2eJobs, reportJob});
    });
```

Append this group as the last statement of `main()` (after the `artifacts` group):

```dart
  group('nightly report (#529)', () {
    test('runs after every E2E job, only for the nightly schedule, also when they fail', () {
      final j = job(e2e, reportJob);
      expect(j['needs'], e2eJobs);
      expect(normalise(j['if']), "always() && github.event_name == 'schedule'");
    });

    test('only this job may write issues; the workflow token stays read-only', () {
      expect(job(e2e, reportJob)['permissions'],
          <String, String>{'actions': 'read', 'contents': 'read', 'issues': 'write'});
      expect(e2e['permissions'], <String, String>{'contents': 'read'});
      for (final id in e2eJobs) {
        expect(job(e2e, id).containsKey('permissions'), isFalse, reason: id);
      }
    });

    test('is time-boxed, never continue-on-error, and named apart from the CI checks', () {
      final j = job(e2e, reportJob);
      // A broken reporter must turn the nightly red, not fail silently.
      expect(j.containsKey('continue-on-error'), isFalse);
      expect(j['timeout-minutes'], 10);
      expect(j['runs-on'], 'ubuntu-latest');
      expect(j['name'], 'Nightly E2E report');
      final ciNames = (ci['jobs'] as YamlMap).values.map((x) => (x as YamlMap)['name']).toSet();
      expect(ciNames, isNot(contains(j['name'])));
    });

    test("downloads this attempt's artifacts and tolerates none", () {
      final download = uses(e2e, reportJob, 'actions/download-artifact').single;
      expect(download['uses'], 'actions/download-artifact@v4');
      expect(download['continue-on-error'], isTrue);
      expect(withOf(download)['pattern'], r'*-${{ github.run_id }}-${{ github.run_attempt }}');
      expect(withOf(download)['path'], 'nightly-artifacts');
      expect(uses(e2e, reportJob, 'actions/checkout'), hasLength(1));
    });

    test('runs the reporter script last, with the run context', () {
      final s = steps(e2e, reportJob).last;
      expect(s['run'], 'scripts/e2e/nightly-report.sh');
      expect(s['env'], <String, String>{
        'GH_TOKEN': r'${{ github.token }}',
        'GH_REPO': r'${{ github.repository }}',
        'E2E_RUN_ID': r'${{ github.run_id }}',
        'E2E_HEAD_SHA': r'${{ github.sha }}',
        'E2E_SERVER_URL': r'${{ github.server_url }}',
        'E2E_ARTIFACTS_DIR': 'nightly-artifacts',
      });
    });

    test('the reporter watches exactly the E2E job names and never adds agent-ready', () {
      final script = File('../scripts/e2e/nightly-report.sh').readAsStringSync();
      final watched = RegExp(r'^watched=\((.*)\)$', multiLine: true).firstMatch(script)!.group(1)!;
      expect(watched, e2eJobs.map((id) => '"${job(e2e, id)['name']}"').join(' '));
      expect(script, contains('label="nightly-e2e-failure"'));
      expect(script, isNot(contains('agent-ready')));
    });
  });
```

- [ ] **Step 2: Run the workflow tests to verify they fail**

Run: `env -C <repo>/.claude/worktrees/issue-529/app $HOME/development/flutter/bin/flutter test test/tool/e2e_workflow_test.dart`
Expected: FAIL in the job-set test and the five job tests of `nightly report (#529)` (no `report-nightly` job); `the reporter watches exactly ...` already passes.

- [ ] **Step 3: Add the job to `.github/workflows/e2e.yml`**

In the header comment, replace its last line (`# nightlies. Docs: docs/testing/e2e-ci.md`) with these two lines:

```yaml
# nightlies. After a nightly run, report-nightly files or updates a
# nightly-e2e-failure issue when a job failed (#529). Docs: docs/testing/e2e-ci.md
```

Append at the end of the file (after the `e2e-android` job's `Upload artifacts` step), at job indentation:

```yaml

  # Nightly only (#529): `always()` so it runs when the jobs above fail. With
  # job-level continue-on-error neither the run conclusion nor
  # needs.<job>.result shows a failure, so the script reads each job's
  # conclusion from the Jobs API. The only job allowed to write issues.
  report-nightly:
    name: Nightly E2E report
    needs: [goldens, e2e-web, e2e-android]
    if: always() && github.event_name == 'schedule'
    runs-on: ubuntu-latest
    timeout-minutes: 10
    permissions:
      actions: read
      contents: read
      issues: write
    steps:
      - name: Checkout
        uses: actions/checkout@v4

      # summary.txt (FAIL lines) and goldens/results.json of this attempt.
      - name: Download artifacts
        uses: actions/download-artifact@v4
        continue-on-error: true
        with:
          pattern: '*-${{ github.run_id }}-${{ github.run_attempt }}'
          path: nightly-artifacts

      - name: File or update the nightly-failure issue
        env:
          GH_TOKEN: ${{ github.token }}
          GH_REPO: ${{ github.repository }}
          E2E_RUN_ID: ${{ github.run_id }}
          E2E_HEAD_SHA: ${{ github.sha }}
          E2E_SERVER_URL: ${{ github.server_url }}
          E2E_ARTIFACTS_DIR: nightly-artifacts
        run: scripts/e2e/nightly-report.sh
```

- [ ] **Step 4: Run the workflow tests to verify they pass**

Run: `env -C <repo>/.claude/worktrees/issue-529/app $HOME/development/flutter/bin/flutter test test/tool/e2e_workflow_test.dart`
Expected: `All tests passed!` (all pre-existing tests still pass: they loop over `e2eJobs` only).

- [ ] **Step 5: Update `docs/testing/e2e-ci.md`**

1. Replace the intro line starting `**Non-blocking:** every job has` with:

```markdown
**Non-blocking:** every E2E job (`goldens`, `e2e-web`, `e2e-android`) has `continue-on-error: true`. None is a required check, so the merge gate is still the three `CI` jobs (`Analyze, Test & Build (web)`, `Build debug APK`, `Build iOS (no codesign)`). A failed nightly files an issue instead ([below](#nightly-failure-issue-529)).
```

2. Append this row to the `## Jobs` table:

```markdown
| `report-nightly` | Nightly only, after the three jobs: files or updates the nightly-failure issue ([below](#nightly-failure-issue-529)). | 10 min |
```

3. Insert this section between `## Artifacts` (after its `gh run download` block) and `## Runtime and cost`:

````markdown
## Nightly failure issue (#529)

The last job, `report-nightly` (`Nightly E2E report`), runs only for the nightly `schedule` event, after `goldens`, `e2e-web` and `e2e-android`, also when they fail (`if: always() && github.event_name == 'schedule'`). Manual (`workflow_dispatch`) and `run-e2e` PR runs skip it, so they never create or comment on an issue.

**How it detects a failure.** Job-level `continue-on-error: true` makes the run conclude `success` when a job fails, and dependent jobs cannot rely on `needs.<job>.result` either. So `scripts/e2e/nightly-report.sh` reads each job's own `conclusion` from the Jobs API (`GET /repos/{owner}/{repo}/actions/runs/{run_id}/jobs`). Example: run 49657619599 (2026-12-15) concluded `success` while its `E2E web (non-blocking)` job concluded `failure`. Any conclusion other than `success` counts as failed: `failure`, `cancelled` (also when the whole run is cancelled), `timed_out`, or no result.

| Nightly | Open issue labelled `nightly-e2e-failure`? | Reporter |
|---|---|---|
| A job failed | No | Opens `[nightly-e2e] Nightly E2E run failed` with that label |
| A job failed | Yes | Comments on it; never opens a second one |
| Every job passed | Yes | Comments that the run passed; never closes it (a flake can pass by itself) |
| Every job passed | No | Nothing |

The issue or comment lists:

- the failed jobs and their failed steps;
- the failing suites (`FAIL` lines of each artifact's `summary.txt`) and failing golden tests (`goldens/results.json`), or a note that the artifacts list none;
- the run link and the commit;
- the last nightly where the same jobs passed (searched in the last 30 completed scheduled runs), a compare link and one line per commit since then.

It adds no label other than `nightly-e2e-failure`: the maintainer triages whether a failure is a flake or work for the pipeline, and labels it. Re-running a nightly reports again (one more comment).

**Permissions.** The workflow token stays `contents: read`. Only `report-nightly` gets `actions: read` (runs and jobs), `contents: read` (checkout, compare) and `issues: write` (issue, comment, and creating the label on first use). It has no `continue-on-error`, so a broken reporter turns the nightly run red.

`app/test/tool/e2e_workflow_test.dart` pins the trigger condition and permissions. `app/test/tool/e2e_nightly_report_test.dart` runs the script against a stub `gh`, so no test calls GitHub.
````

4. Append this row to the `## Troubleshooting` table:

```markdown
| `Nightly E2E report` fails | Read its log: a `gh api` call failed (token permissions or a GitHub outage). The nightly jobs' own results are unaffected; the next nightly reports again. |
```

- [ ] **Step 6: Commit**

```bash
git -C <repo>/.claude/worktrees/issue-529 add .github/workflows/e2e.yml app/test/tool/e2e_workflow_test.dart docs/testing/e2e-ci.md
```
```bash
git -C <repo>/.claude/worktrees/issue-529 commit -m "[ci] File or update an issue when a nightly E2E job fails (#529)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 3: Full verification, drift check, PR and claim release

- [ ] **Step 1: Install dependencies**

Run: `env -C <repo>/.claude/worktrees/issue-529/app $HOME/development/flutter/bin/flutter pub get`
Expected: `Got dependencies!` (or `Resolving dependencies...` with no error).

- [ ] **Step 2: Analyze**

Run: `env -C <repo>/.claude/worktrees/issue-529/app $HOME/development/flutter/bin/flutter analyze lib test`
Expected: `No issues found!` Fix any issue in the files of this plan.

- [ ] **Step 3: Full test suite**

Run: `env -C <repo>/.claude/worktrees/issue-529/app $HOME/development/flutter/bin/flutter test`
Expected: everything passes except exactly the 3 known #528 failures in `test/tool/e2e_runner_script_test.dart` (pre-existing on master, fixed by unmerged PR #531; do not fix). Record the pass/fail counts for the PR body. Any other failure is in scope: fix it and re-run.

- [ ] **Step 4: No absolute local paths in committed text**

Run: `git -C <repo>/.claude/worktrees/issue-529 grep -n --untracked -e "/hom[e]/" -- docs scripts app/test .github`
Expected: no output.

- [ ] **Step 5 (A6): Spec index** — no screen is affected; `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` stays unchanged. Nothing to do.

- [ ] **Step 6 (A7): Drift check**

Run: `git -C <repo>/.claude/worktrees/issue-529 fetch origin`
Then: `git -C <repo>/.claude/worktrees/issue-529 log origin/master..HEAD --oneline`
Expected: exactly this branch's three commits (the plan commit `[docs] Plan for #529 nightly failure issue`, Task 1's and Task 2's). Any other (foreign) commit → stop, release the claim (Step 9's second command) and return `STOPPED foreign commits on branch`. If `origin/master` moved, that is fine (not foreign); do not rebase or force-push.

- [ ] **Step 7 (A8): Push**

Run: `git -C <repo>/.claude/worktrees/issue-529 push -u origin agent/issue-529-nightly-failure-issue`
Never force-push, never push to master.

- [ ] **Step 8 (A8): Open the PR**

Write the body to a file in the scratchpad (not in the repo) with this content, filling in the counts from Step 3:

```markdown
Closes #529

## Summary
- New final job `report-nightly` (`Nightly E2E report`) in `.github/workflows/e2e.yml`: `needs` goldens, e2e-web and e2e-android, `if: always() && github.event_name == 'schedule'`, so manual and `run-e2e` PR runs never touch issues. Only this job has `issues: write` (plus `actions: read`, `contents: read`); the workflow token stays `contents: read`.
- New `scripts/e2e/nightly-report.sh`: reads each job's real `conclusion` from the Jobs API (job-level `continue-on-error` hides failures from the run conclusion and `needs.<job>.result`; verified on run 49657619599: run `success`, web job `failure`). On failure it opens a `nightly-e2e-failure` issue or comments on the open one, listing failed jobs/steps, failing suites (`summary.txt`) and golden tests (`results.json`), run link, commit and the compare range since the last nightly where those jobs passed. On a pass it only comments on an open issue; it never closes it and adds no other label.
- Tests: `app/test/tool/e2e_nightly_report_test.dart` (real script, stub `gh` with fixtures) and a new group in `app/test/tool/e2e_workflow_test.dart` (trigger condition, permissions, steps).
- Docs: `docs/testing/e2e-ci.md` section "Nightly failure issue (#529)".

## Verification
- `flutter analyze lib test`: No issues found
- `flutter test`: <N> passed, 3 failed. The 3 failures are the pre-existing #528 failures in `test/tool/e2e_runner_script_test.dart` (red on master, fixed by PR #531), not touched here.
- The workflow was **not** dispatched and **no** test issue, comment or label was created; the behavior is covered by the stubbed tests above.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
```

Run: `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-529-nightly-failure-issue --title "[ci] File or update an issue when a nightly E2E job fails (#529)" --body-file <that file>`
Expected: prints the PR URL. Never merge.

- [ ] **Step 9 (A9): Link the PR and release the claim**

Run: `gh issue comment 529 --repo Maortz/allergy-detector --body "Implemented in <PR URL>."`
Then: `gh issue edit 529 --repo Maortz/allergy-detector --remove-label agent-in-progress`
