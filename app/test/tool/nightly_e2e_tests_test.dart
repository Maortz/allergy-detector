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
