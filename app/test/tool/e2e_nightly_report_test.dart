// Tests for scripts/e2e/nightly-report.sh (issues #529, #586, #593). They run the
// REAL script with a stub `gh` first on PATH that serves canned API responses
// (fixtures keyed by endpoint), so GitHub is never called and no issue,
// comment or label is ever created. The per-test filer
// (scripts/ci/nightly-e2e-tests.sh, tested in nightly_e2e_tests_test.dart) is
// replaced by a stub through E2E_TEST_FILER.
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
const String issuesEndpoint = 'repos/o/r/issues?labels=nightly-e2e-failure&state=open&per_page=100';
const String runsEndpoint =
    'repos/o/r/actions/workflows/e2e.yml/runs?event=schedule&status=completed&per_page=30';
const String compareEndpoint = 'repos/o/r/compare/$passSha...$headSha';
const String trackerTitle = '[nightly-e2e] Nightly E2E run failed';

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
    final filer = File('${env.stubs}/filer');
    filer.writeAsStringSync(r'''#!/bin/bash
echo "filer $* platforms=[$E2E_FAILED_PLATFORMS]" >> "$STUB_STATE/calls.log"
cp "$E2E_RANGE_MD_FILE" "$STUB_STATE/range.md"
cp "$E2E_COMMITS_MD_FILE" "$STUB_STATE/commits.md"
printf '%s' "${STUB_FILER_OUT:-}"
exit "${STUB_FILER_EXIT:-0}"
''');
    Process.runSync('chmod', ['+x', filer.path]);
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

  void openIssue(int? number) => serve(
      issuesEndpoint, number == null ? <Object>[] : [{'number': number, 'title': trackerTitle}]);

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

  /// What the stub filer received: E2E_RANGE_MD_FILE and E2E_COMMITS_MD_FILE.
  String get range => File('$state/range.md').readAsStringSync();
  String get commits => File('$state/commits.md').readAsStringSync();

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
      'E2E_TEST_FILER': '$stubs/filer',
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
    expect(e.body, isNot(contains('Per-test issues')));
    expect(e.calls, isNot(contains('close')));
    expect(e.callLines('gh issue create'), isEmpty);
  });

  test('every job passed: the filer still runs, and its passed lines go on the open tracker', () async {
    e.serve(jobsEndpoint(runId), jobsJson(allPass));
    e.openIssue(77);
    final r = await e.run(env: {'STUB_FILER_OUT': '- #587 `ADM-03` (android, web): passed in this run\n'});
    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
    expect(e.callLines('filer'), ['filer file platforms=[]']);
    expect(e.range, isEmpty);
    expect(e.body, contains('### Per-test issues\n\n- #587 `ADM-03` (android, web): passed in this run'));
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
    expect(b, startsWith('<!-- nightly-e2e-tracker -->\n## Nightly E2E failed\n'));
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
    // The commit list goes to the per-test issues, not the tracker (#586).
    expect(b, isNot(contains('- 1234567')));
    expect(b, contains('### Per-test issues\n\nNone filed'));
    expect(e.callLines('filer'), ['filer file platforms=[web]']);
    expect(e.range, contains('Range: https://github.com/o/r/compare/$passSha...$headSha'));
    expect(e.range, isNot(contains('- 1234567')));
    expect(e.commits, contains('Range: https://github.com/o/r/compare/$passSha...$headSha'));
    expect(e.commits, contains('- 1234567 `fix: something`'));
    expect(e.commits, isNot(contains('details')));
    expect(e.callLines('gh api ${jobsEndpoint(runId)}'), hasLength(1),
        reason: 'the current run is never used as its own base');
    expect(e.calls, isNot(contains('agent-ready')));
    expect(e.callLines('gh issue comment'), isEmpty);
  });

  test("the tracker lists the filer's per-test issue lines", () async {
    e.serve(jobsEndpoint(runId), jobsJson({goldens: 'success', web: 'failure', android: 'failure'}));
    e.openIssue(545);
    e.serveHistory();
    e.serve('repos/o/r/compare/$prevFailSha...$headSha', {'commits': <Object>[]});
    final r = await e.run(env: {
      'STUB_FILER_OUT': '- #587 `ADM-03` (android, web): failed again, commented\n- #901 `ADD-05` (web): new issue\n',
    });
    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
    expect(e.callLines('filer'), ['filer file platforms=[web android]']);
    expect(e.callLines('gh issue comment'), [startsWith('gh issue comment 545 ')]);
    expect(e.body, isNot(contains('<!-- nightly-e2e-tracker -->')), reason: 'only a new tracker gets the marker');
    expect(e.body, contains('### Per-test issues\n\n- #587 `ADM-03` (android, web): failed again, commented\n- #901 `ADD-05` (web): new issue\n'));
  });

  test('with the real per-test filer: files each failing test and links it from the tracker', () async {
    e.serve(jobsEndpoint(runId), jobsJson({goldens: 'success', web: 'failure', android: 'failure'}));
    e.openIssue(545);
    e.serveHistory();
    e.serve('repos/o/r/compare/$prevFailSha...$headSha', {'commits': <Object>[]});
    e.serve('repos/o/r/issues?labels=nightly-e2e-failure&state=all&per_page=100&page=1',
        [{'number': 545, 'state': 'open', 'title': trackerTitle, 'body': '## Nightly E2E failed'}]);
    e.writeArtifact('e2e-web-1000-1/20261222T092336Z/summary.txt', 'FAIL web suite_c_test\n');
    e.writeArtifact('e2e-web-1000-1/20261222T092336Z/web/suite_c_test/flutter_drive.log',
        File('test/tool/fixtures/nightly_e2e/web_suite_c_test_flutter_drive.txt').readAsStringSync());
    final r = await e.run(unset: {'E2E_TEST_FILER'});
    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
    expect(e.callLines('gh issue create'), hasLength(3), reason: 'ADD-05, ADM-03 and job:android');
    expect(e.callLines('gh issue create').first,
        contains('--label agent-ready --label nightly-e2e-failure --label area:infra'));
    expect(e.callLines('gh issue comment'), [startsWith('gh issue comment 545 ')]);
    expect(e.body, contains('- #99 `ADD-05` (web): new issue'));
    expect(e.body, contains('- #99 `ADM-03` (web): new issue'));
    expect(e.body, contains('- #99 `job:android` (android): new issue'));
  });

  test('a failed goldens job is passed to the filer as the goldens platform (#593)', () async {
    e.serve(jobsEndpoint(runId), jobsJson({goldens: 'failure', web: 'failure', android: 'success'}));
    e.openIssue(545);
    e.serveHistory();
    final r = await e.run();
    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
    expect(e.callLines('filer'), ['filer file platforms=[goldens web]']);
  });

  test('with the real per-test filer: a failing golden gets its own issue, linked from the tracker (#593)', () async {
    e.serve(jobsEndpoint(runId),
        jobsJson({goldens: 'failure', web: 'success', android: 'success'}, failedSteps: {goldens: ['Goldens']}));
    e.openIssue(545);
    e.serveHistory();
    e.serve('repos/o/r/compare/$prevFailSha...$headSha', {'commits': <Object>[]});
    e.serve('repos/o/r/issues?labels=nightly-e2e-failure&state=all&per_page=100&page=1',
        [{'number': 545, 'state': 'open', 'title': trackerTitle, 'body': '## Nightly E2E failed'}]);
    // The real output of a failing goldens run (see nightly_e2e_tests_test.dart).
    e.writeArtifact('goldens-1000-1/20261222T092000Z/goldens/results.json',
        File('test/tool/fixtures/nightly_e2e/goldens_results.json').readAsStringSync());
    final r = await e.run(unset: {'E2E_TEST_FILER'});
    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
    final create = e.callLines('gh issue create').single;
    expect(create, contains('--title [nightly-e2e] golden contact form light__phone '));
    expect(create, contains('--label agent-ready --label nightly-e2e-failure --label area:infra'));
    expect(e.callLines('gh issue comment'), [startsWith('gh issue comment 545 ')]);
    expect(e.body, contains('- FAIL goldens `contact form light__phone`'));
    expect(e.body, contains('### Per-test issues\n\n- #99 `contact_golden_test/contact-form-light-phone` (goldens): new issue'));
    expect(e.body, isNot(contains('triage them here')));
  });

  test('a failing filer still files the tracker, then exits 1', () async {
    e.serve(jobsEndpoint(runId), jobsJson(webFails));
    e.openIssue(545);
    e.serveHistory();
    final r = await e.run(env: {'STUB_FILER_EXIT': '1', 'STUB_FILER_OUT': '- `ADD-05` (web): could not open the issue; see the report job log\n'});
    expect(r.exitCode, 1);
    expect(r.stderr, contains('the per-test filer failed (exit 1)'));
    expect(e.callLines('gh issue comment'), [startsWith('gh issue comment 545 ')]);
    expect(e.body, contains('- `ADD-05` (web): could not open the issue'));
    expect(e.body, contains('The per-test filer failed (exit 1); see the report job log.'));
  });

  test('a per-test issue with the label is never taken for the tracker', () async {
    e.serve(jobsEndpoint(runId), jobsJson(webFails));
    e.serveHistory();
    e.serve(issuesEndpoint, [
      {'number': 588, 'title': '[nightly-e2e] ADD-05 step-1 lookup offline', 'body': '<!-- nightly-e2e-test:ADD-05 -->'},
      {'number': 545, 'title': trackerTitle, 'body': '## Nightly E2E failed'},
    ]);
    final r = await e.run();
    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
    expect(e.callLines('gh issue comment'), [startsWith('gh issue comment 545 ')]);
  });

  test('the tracker marker counts only as the first line of the body', () async {
    e.serve(jobsEndpoint(runId), jobsJson(webFails));
    e.serveHistory();
    e.serve(issuesEndpoint, [
      {
        'number': 586,
        'title': 'Spec: per-test issues',
        'body': 'The tracker carries `<!-- nightly-e2e-tracker -->` on its first line.',
      },
      {'number': 600, 'title': 'renamed tracker', 'body': '<!-- nightly-e2e-tracker -->\r\n## Nightly E2E failed'},
    ]);
    final r = await e.run();
    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
    expect(e.callLines('gh issue comment'), [startsWith('gh issue comment 600 ')]);
    expect(e.callLines('gh issue create'), isEmpty);
  });

  test('a labelled issue only quoting the tracker marker is not the tracker: opens a new one', () async {
    e.serve(jobsEndpoint(runId), jobsJson(webFails));
    e.serveHistory();
    e.serve(issuesEndpoint, [
      {
        'number': 586,
        'title': 'Spec: per-test issues',
        'body': 'Intro\n<!-- nightly-e2e-tracker -->\nmore',
      },
    ]);
    final r = await e.run();
    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
    expect(e.callLines('gh issue comment'), isEmpty);
    expect(e.callLines('gh issue create'), hasLength(1));
  });

  // GitHub returns "body": null for an issue without a description, and an
  // emptied or whitespace-only body is just as common on a labelled issue.
  const emptyBodies = <String, Object?>{
    'empty': '',
    'null': null,
    'whitespace and newlines': '  \n\n \t\n',
  };
  for (final entry in emptyBodies.entries) {
    test('an open labelled issue with a ${entry.key} body is not the tracker and does not crash', () async {
      e.serve(jobsEndpoint(runId), jobsJson(webFails));
      e.serveHistory();
      e.serve(issuesEndpoint, [
        {'number': 590, 'title': 'Something else', 'body': entry.value},
      ]);
      final r = await e.run();
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
      expect(e.callLines('gh issue comment'), isEmpty);
      expect(e.callLines('gh issue create'), hasLength(1));
    });

    test('an issue with a ${entry.key} body next to the real tracker: the tracker is still found', () async {
      e.serve(jobsEndpoint(runId), jobsJson(webFails));
      e.serveHistory();
      e.serve(issuesEndpoint, [
        {'number': 590, 'title': 'Something else', 'body': entry.value},
        {'number': 600, 'title': 'renamed tracker', 'body': '<!-- nightly-e2e-tracker -->\n## Nightly E2E failed'},
      ]);
      final r = await e.run();
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
      expect(e.callLines('gh issue comment'), [startsWith('gh issue comment 600 ')]);
      expect(e.callLines('gh issue create'), isEmpty);
    });
  }

  test('an issue without a body key at all does not crash the tracker lookup', () async {
    e.serve(jobsEndpoint(runId), jobsJson(webFails));
    e.serveHistory();
    e.serve(issuesEndpoint, [
      {'number': 590, 'title': 'Something else'},
    ]);
    final r = await e.run();
    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
    expect(e.callLines('gh issue create'), hasLength(1));
  });

  test('only per-test issues open: opens a new tracker', () async {
    e.serve(jobsEndpoint(runId), jobsJson(webFails));
    e.serveHistory();
    e.serve(issuesEndpoint, [
      {'number': 588, 'title': '[nightly-e2e] ADD-05 step-1 lookup offline', 'body': '<!-- nightly-e2e-test:ADD-05 -->'},
    ]);
    final r = await e.run();
    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
    expect(e.callLines('gh issue comment'), isEmpty);
    expect(e.callLines('gh issue create'), hasLength(1));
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
    expect(e.body, contains('- FAIL goldens `home screen golden`'));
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

  test('a truncated results.json is noted and the report is still filed', () async {
    e.serve(jobsEndpoint(runId), jobsJson(webFails, failedSteps: {web: ['E2E web']}));
    e.openIssue(null);
    e.serveHistory();
    e.writeArtifact('e2e-web-1000-1/20261216T023000Z/summary.txt', 'FAIL web search_scan_test\n');
    e.writeArtifact('goldens-1000-1/20261216T023000Z/goldens/results.json',
        '{"type":"testStart","test":{"id":1,"name":"home screen golden"}}\n{"type":"testDone","testID":1,"resu');
    final r = await e.run();
    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
    expect(e.callLines('gh issue create'), hasLength(1));
    expect(e.body, contains('- FAIL web search_scan_test'));
    expect(e.body,
        contains('- Could not parse goldens-1000-1/20261216T023000Z/goldens/results.json; see the goldens job log.'));
    expect(e.body, contains('Range: https://github.com/o/r/compare/$passSha...$headSha'));
  });

  test('a labelled pull request is not taken for the open issue', () async {
    e.serve(jobsEndpoint(runId), jobsJson(webFails));
    e.serveHistory();
    e.serve(issuesEndpoint, [
      {'number': 555, 'title': trackerTitle, 'pull_request': {'url': 'https://api.github.com/repos/o/r/pulls/555'}},
      {'number': 77, 'title': trackerTitle},
    ]);
    final r = await e.run();
    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
    expect(e.callLines('gh issue comment'), [startsWith('gh issue comment 77 ')]);
    expect(e.callLines('gh issue create'), isEmpty);
  });

  test('only a labelled pull request open: opens an issue, never comments on the PR', () async {
    e.serve(jobsEndpoint(runId), jobsJson(webFails));
    e.serveHistory();
    e.serve(issuesEndpoint, [
      {'number': 555, 'title': trackerTitle, 'pull_request': {'url': 'https://api.github.com/repos/o/r/pulls/555'}},
    ]);
    final r = await e.run();
    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
    expect(e.callLines('gh issue comment'), isEmpty);
    expect(e.callLines('gh issue create'), hasLength(1));
  });

  test('re-running an old nightly never takes a newer run as its base', () async {
    e.serve(jobsEndpoint(runId), jobsJson(webFails));
    e.openIssue(null);
    e.serveHistory();
    e.serve(runsEndpoint, runsJson([('1001', prevFailSha), (runId, headSha), ('998', passSha)]));
    e.serve(jobsEndpoint('1001'), jobsJson(allPass));
    final r = await e.run();
    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
    expect(e.body, contains('https://github.com/o/r/actions/runs/998 (commit aaaaaaa).'));
    expect(e.body, contains('Range: https://github.com/o/r/compare/$passSha...$headSha'));
    expect(e.callLines('gh api ${jobsEndpoint('1001')}'), isEmpty);
    expect(e.callLines('gh api repos/o/r/compare/$prevFailSha'), isEmpty);
  });

  test('a failing compare call still files the report with the range link', () async {
    e.serve(jobsEndpoint(runId), jobsJson(webFails));
    e.openIssue(null);
    e.serveHistory();
    File('${e.fixtures}/${compareEndpoint.replaceAll(RegExp('[^A-Za-z0-9]'), '_')}.json').deleteSync();
    final r = await e.run();
    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
    expect(e.callLines('gh api $compareEndpoint'), hasLength(1));
    expect(e.callLines('gh issue create'), hasLength(1));
    expect(e.body, contains('Range: https://github.com/o/r/compare/$passSha...$headSha'));
    expect(e.commits, contains('Commit list unavailable; see the range link.'));
  });

  test('a failing history lookup still files the report', () async {
    e.serve(jobsEndpoint(runId), jobsJson(webFails));
    e.openIssue(null);
    final r = await e.run();
    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
    expect(e.callLines('gh issue create'), hasLength(1));
    expect(e.body, contains('- $web (failure)'));
    expect(e.body, contains('Could not read the earlier nightly runs'));
    expect(e.body, isNot(contains('Range:')));
  });

  test('a failing jobs lookup for an earlier run still files the report', () async {
    e.serve(jobsEndpoint(runId), jobsJson(webFails));
    e.openIssue(null);
    e.serve(runsEndpoint, runsJson([(runId, headSha), ('999', prevFailSha), ('998', passSha)]));
    e.serve(jobsEndpoint('998'), jobsJson(allPass));
    final r = await e.run();
    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
    expect(e.callLines('gh issue create'), hasLength(1));
    expect(e.body, contains('Could not read the earlier nightly runs'));
    expect(e.callLines('gh api ${jobsEndpoint('998')}'), isEmpty,
        reason: 'a gap in the history must not yield a wrong base');
  });

  test('a commit with an empty message keeps the rest of the commit list', () async {
    e.serve(jobsEndpoint(runId), jobsJson(webFails));
    e.openIssue(null);
    e.serveHistory();
    e.serve(compareEndpoint, {
      'commits': [
        {'sha': '1234567890abcdef1234567890abcdef12345678', 'commit': {'message': 'fix: real one'}},
        {'sha': 'abcdef1234567890abcdef1234567890abcdef12', 'commit': {'message': ''}},
        {'sha': '7654321890abcdef1234567890abcdef12345678', 'commit': {'message': null}},
      ],
    });
    final r = await e.run();
    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
    expect(e.commits, contains('- 1234567 `fix: real one`'));
    expect(e.commits, contains('- abcdef1 (no commit message)'));
    expect(e.commits, contains('- 7654321 (no commit message)'));
    expect(e.commits, isNot(contains('Commit list unavailable')));
  });

  test('commit subjects and golden test names cannot mention anyone', () async {
    e.serve(jobsEndpoint(runId),
        jobsJson({goldens: 'failure', web: 'success', android: 'success'}));
    e.openIssue(null);
    e.serveHistory();
    e.serve('repos/o/r/compare/$prevFailSha...$headSha', {
      'commits': [
        {'sha': '1234567890abcdef1234567890abcdef12345678', 'commit': {'message': 'bump `@types/node`'}},
      ],
    });
    e.writeArtifact(
        'goldens-1000-1/20261216T023000Z/goldens/results.json',
        [
          {'type': 'testStart', 'test': {'id': 2, 'name': 'golden for @someone'}},
          {'type': 'testDone', 'testID': 2, 'result': 'failure', 'hidden': false},
        ].map(jsonEncode).join('\n'));
    final r = await e.run();
    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
    expect(e.commits, contains('- 1234567 `bump @types/node`'));
    expect(e.body, contains('- FAIL goldens `golden for @someone`'));
  });
}
