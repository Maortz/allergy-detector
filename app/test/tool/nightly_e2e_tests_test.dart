// Tests for scripts/ci/nightly-e2e-tests.sh (issues #586, #593). `parse` is
// offline and is checked on trimmed real logs of nightly run 51021071917
// (fixtures/nightly_e2e/*_flutter_drive.txt). No nightly has failed a golden
// yet, so the goldens fixtures (fixtures/nightly_e2e/goldens_*) are the real
// output of `flutter test --tags golden --file-reporter json:…` (Flutter
// 3.47.7, Linux) on contact_golden_test.dart and report_success_golden_test.dart
// with one baseline swapped to make `contact form light__phone` fail; only
// the checkout path was rewritten to the CI runner's. `file` runs the REAL
// script with a stub `gh` first on PATH that serves canned API responses
// (fixtures keyed by endpoint), so GitHub is never called and no issue,
// comment or label is ever created.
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
const String goldensArtifact = 'goldens-1000-1';
const String goldensRun = '$goldensArtifact/20261222T092000Z';
const String goldenKey = 'golden:contact_golden_test';
const List<String> goldenDiffs = [
  'contact__form__light__phone_isolatedDiff.png',
  'contact__form__light__phone_maskedDiff.png',
  'contact__form__light__phone_masterImage.png',
  'contact__form__light__phone_testImage.png',
];
const String runnerApp = '/home/runner/work/allergy-detector/allergy-detector/app';

String fixture(String name) => File('$fixtureDir/$name').readAsStringSync();

/// A goldens results.json in the event shapes of the real one
/// (fixtures/nightly_e2e/goldens_results.json): per test file (the map key,
/// without `.dart`), its failing tests as test name -> golden image name.
/// [passing] adds passing tests.
String goldenResults(Map<String, Map<String, String>> failing,
    {Map<String, List<String>> passing = const {}}) {
  final events = <Map<String, Object?>>[];
  var id = 0;
  for (final file in {...failing.keys, ...passing.keys}) {
    final suite = id++;
    final path = '$runnerApp/test/goldens/$file.dart';
    final loading = id++;
    events
      ..add({'type': 'suite', 'suite': {'id': suite, 'platform': 'vm', 'path': path}})
      ..add({'type': 'testStart', 'test': {'id': loading, 'name': 'loading $path', 'suiteID': suite}})
      ..add({'type': 'testDone', 'testID': loading, 'result': 'success', 'skipped': false, 'hidden': true});
    var line = 20;
    for (final name in passing[file] ?? const <String>[]) {
      final t = id++;
      events
        ..add({'type': 'testStart', 'test': {'id': t, 'name': name, 'suiteID': suite, 'root_line': line++, 'root_column': 3, 'root_url': 'file://$path'}})
        ..add({'type': 'testDone', 'testID': t, 'result': 'success', 'skipped': false, 'hidden': false});
    }
    var pct = 1;
    for (final MapEntry(key: name, value: image) in (failing[file] ?? const <String, String>{}).entries) {
      final t = id++;
      events
        ..add({'type': 'testStart', 'test': {'id': t, 'name': name, 'suiteID': suite, 'root_line': line++, 'root_column': 3, 'root_url': 'file://$path'}})
        ..add({
          'type': 'print', 'testID': t, 'messageType': 'print',
          'message': '══╡ EXCEPTION CAUGHT BY FLUTTER TEST FRAMEWORK ╞══════\n'
              'The following assertion was thrown while running async test code:\n'
              'Golden "images/$image.png": Pixel test failed, ${pct++}.50%, 1234px diff detected.\n'
              'Failure feedback can be found at\n$runnerApp/test/goldens/failures\n\n'
              'When the exception was thrown, this was the stack:\n'
              '#0      LocalFileComparator.compare (package:flutter_test/src/_goldens_io.dart:108:5)\n',
        })
        ..add({'type': 'error', 'testID': t, 'error': 'Test failed. See exception logs above.\nThe test description was: $name', 'stackTrace': '', 'isFailure': false})
        ..add({'type': 'testDone', 'testID': t, 'result': 'error', 'skipped': false, 'hidden': false});
    }
  }
  events.add({'type': 'done', 'success': failing.isEmpty});
  return events.map(jsonEncode).join('\n');
}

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
  # An issue without a comments fixture has no comments, unless the test
  # makes the comments unreadable.
  if [ ! -f "$f" ] && [ -z "${STUB_COMMENTS_FAIL:-}" ] && [[ "$2" == */comments\?* ]]; then echo '[]'; exit 0; fi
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

  /// Serves the first page of issue [number]'s comments.
  void comments(int number, List<String> bodies) =>
      serve('repos/o/r/issues/$number/comments?per_page=100&page=1', [for (final b in bodies) {'body': b}]);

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

  /// The real failing goldens run (see the header): `contact form
  /// light__phone` fails, the other 11 tests of the two files pass.
  /// [results] replaces results.json (e.g. a cut-off copy).
  void realGoldens({String? results, bool diffs = true}) {
    writeArtifact('$goldensRun/goldens/results.json', results ?? fixture('goldens_results.json'));
    writeArtifact('$goldensRun/goldens/flutter_test.log', fixture('goldens_flutter_test.txt'));
    if (diffs) {
      for (final d in goldenDiffs) {
        writeArtifact('$goldensRun/goldens/failures/$d', 'png');
      }
    }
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

String runMarker(String key) => '<!-- nightly-e2e-run:$runId:$key -->';

/// #586's real body quotes the ADM-03 marker in its Wanted list.
final String specBodyQuotingMarker = '## Summary\n\nThe nightly files one issue.\n\n## Wanted\n\n'
    '- [ ] Deduplicate by test id: keep a hidden marker in the issue body such as `${marker('ADM-03')}` '
    'and search for it before creating.\n'
    '- [ ] Each body starts with ${marker('ADD-05')}\n<!-- nightly-e2e-suite:suite_c_test -->\n';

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

    test('Hebrew, mixed and long descriptions without an id get distinct, marker-safe keys', () async {
      e.writeArtifact('$webArtifact/20261222T092336Z/summary.txt', 'FAIL web e2e_poc_test\n');
      final long = 'a very long description ${'word ' * 20}';
      e.writeArtifact('$webArtifact/20261222T092336Z/web/e2e_poc_test/flutter_drive.log', [
        for (final m in ['בדיקה ראשונה', 'בדיקה שנייה', 'onboarding בדיקה', 'onboarding טסט', '${long}one', '${long}two'])
          'Failure in method: $m\nBoom\nend of failure 1\n',
      ].join());
      final keys = failuresOf(await e.parse()).map((x) => x['key']! as String).toList();
      expect(keys, hasLength(6));
      expect(keys.toSet(), hasLength(6), reason: 'no two tests collapse into one key');
      for (final k in keys) {
        expect(k, matches(RegExp(r'^e2e_poc_test/[a-z0-9-]+$')));
      }
      expect(keys[2], startsWith('e2e_poc_test/onboarding-'));
    });

    group('goldens (#593)', () {
      List<String> goldenLines() => fixture('goldens_results.json').trimRight().split('\n');

      test('a failing golden of a real results.json is one test failure with its baseline and diffs', () async {
        e.realGoldens();
        final parsed = await e.parse(['goldens']);
        final f = failuresOf(parsed);
        expect(f, hasLength(1), reason: 'the 11 passing tests and the hidden loading tests are no failure');
        final g = f.single;
        expect(g['kind'], 'test');
        expect(g['key'], goldenKey);
        expect(g['id'], isNull);
        expect(g['method'], 'contact form light__phone');
        expect(g['platform'], 'goldens');
        expect(g['suite'], 'contact_golden_test');
        expect(g['path'], 'test/goldens/contact_golden_test.dart');
        expect(g['artifact'], goldensArtifact);
        expect(g['results'],
            ['Golden "images/contact__form__light__phone.png": Pixel test failed, 50.00%, 164564px diff detected.']);
        expect(g['source'], 'test/goldens/contact_golden_test.dart:24:3');
        expect(g['exception'], [
          'The following assertion was thrown while running async test code:',
          'Golden "images/contact__form__light__phone.png": Pixel test failed, 50.00%, 164564px diff detected.',
          'Failure feedback can be found at',
          '/home/runner/work/allergy-detector/allergy-detector/app/test/goldens/failures',
        ]);
        expect(g['images'], ['app/test/goldens/images/contact__form__light__phone.png']);
        expect(g['diffs'], [for (final d in goldenDiffs) '20261222T092000Z/goldens/failures/$d']);
        expect(g['details'], contains('LocalFileComparator.compare'));
        expect(g['details'], contains('The test description was: contact form light__phone'));

        expect(parsed['ran'], [
          {'platform': 'goldens', 'suite': 'contact_golden_test', 'status': 'FAIL', 'parsed': true},
          {'platform': 'goldens', 'suite': 'report_success_golden_test', 'status': 'PASS', 'parsed': true},
        ]);
      });

      test('diff images of another golden are not listed', () async {
        e.realGoldens(diffs: false);
        e.writeArtifact('$goldensRun/goldens/failures/home__populated__light__phone_isolatedDiff.png', 'png');
        final g = failuresOf(await e.parse(['goldens'])).single;
        expect(g['diffs'], isEmpty);
      });

      test('a golden whose name extends another one gets only its own diff images', () async {
        e.writeArtifact('$goldensRun/goldens/results.json', goldenResults({
          'home_golden_test': {'home populated': 'home__populated', 'home populated dark': 'home__populated__dark'},
        }));
        for (final d in [
          'home__populated_isolatedDiff.png',
          'home__populated_testImage.png',
          'home__populated__dark_isolatedDiff.png',
          'home__populated__dark_maskedDiff.png',
          'home__populated_2_isolatedDiff.png',
          'home__populated_isolatedDiff.png.bak',
        ]) {
          e.writeArtifact('$goldensRun/goldens/failures/$d', 'png');
        }
        final f = failuresOf(await e.parse(['goldens']));
        expect(f.map((x) => x['key']).toSet(), {'golden:home_golden_test'}, reason: 'one key per test file');
        String dir(String d) => '20261222T092000Z/goldens/failures/$d';
        expect(f.singleWhere((x) => x['method'] == 'home populated')['diffs'],
            [dir('home__populated_isolatedDiff.png'), dir('home__populated_testImage.png')]);
        expect(f.singleWhere((x) => x['method'] == 'home populated dark')['diffs'],
            [dir('home__populated__dark_isolatedDiff.png'), dir('home__populated__dark_maskedDiff.png')]);
      });

      test('every failing test of a file shares the golden:<file> key, in test order', () async {
        e.writeArtifact('$goldensRun/goldens/results.json', goldenResults({
          'home_golden_test': {'b case': 'b', 'a case': 'a'},
          'settings_golden_test': {'c case': 'c'},
        }, passing: {'contact_golden_test': ['ok']}));
        final parsed = await e.parse(['goldens']);
        expect(failuresOf(parsed).map((x) => '${x['key']} ${x['method']}'),
            ['golden:home_golden_test b case', 'golden:home_golden_test a case', 'golden:settings_golden_test c case']);
        expect(parsed['ran'], [
          {'platform': 'goldens', 'suite': 'contact_golden_test', 'status': 'PASS', 'parsed': true},
          {'platform': 'goldens', 'suite': 'home_golden_test', 'status': 'FAIL', 'parsed': true},
          {'platform': 'goldens', 'suite': 'settings_golden_test', 'status': 'FAIL', 'parsed': true},
        ]);
      });

      test('a test file name outside [a-z0-9_] gets a marker-safe suite, and a newline never reaches the name', () async {
        e.writeArtifact('$goldensRun/goldens/results.json', goldenResults({
          'has space_golden_test': {'x': 'x'},
          'בדיקה_golden_test': {'y': 'y'},
          'בדיקה ב_golden_test': {'z\nsecond line\r\nthird': 'z'},
        }));
        final f = failuresOf(await e.parse(['goldens']));
        final suites = f.map((x) => x['suite']! as String).toList();
        for (final s in suites) {
          expect(s, matches(RegExp(r'^[a-z0-9_]+$')));
        }
        expect(suites.toSet(), hasLength(3), reason: 'two Hebrew file names never share a key');
        expect(suites[0], startsWith('has_space_golden_test_'));
        expect(f[0]['path'], 'test/goldens/has space_golden_test.dart', reason: 'the repro needs the real file');
        expect(f[2]['method'], 'z second line third');
      });

      test('a file that fails to load is not parsed, so its golden:<file> issue never gets "passed"', () async {
        e.writeArtifact('$goldensRun/goldens/results.json', [
          {'type': 'suite', 'suite': {'id': 0, 'path': '$runnerApp/test/goldens/home_golden_test.dart'}},
          {'type': 'testStart', 'test': {'id': 1, 'name': 'loading $runnerApp/test/goldens/home_golden_test.dart', 'suiteID': 0}},
          {'type': 'error', 'testID': 1, 'error': 'Failed to load', 'stackTrace': ''},
          {'type': 'testDone', 'testID': 1, 'result': 'error', 'hidden': false},
          {'type': 'done', 'success': false},
        ].map(jsonEncode).join('\n'));
        expect((await e.parse(['goldens']))['ran'],
            [{'platform': 'goldens', 'suite': 'home_golden_test', 'status': 'FAIL', 'parsed': false}]);
      });

      test('a results.json cut off after the failure still yields it, but no pass', () async {
        e.realGoldens(results: '${goldenLines().take(15).join('\n')}\n{"test":{"id":8,"na');
        final parsed = await e.parse(['goldens']);
        expect(failuresOf(parsed).single['key'], goldenKey);
        expect(parsed['ran'], isEmpty, reason: 'without the "done" event no test file counts as passed');
      });

      test('a failed goldens job whose results.json lists no failure files job:goldens with the log tail', () async {
        e.realGoldens(results: '${goldenLines().take(12).join('\n')}\n{"testID":5,"mess');
        final f = failuresOf(await e.parse(['goldens']));
        expect(f.single['kind'], 'job');
        expect(f.single['key'], 'job:goldens');
        expect(f.single['platform'], 'goldens');
        expect(f.single['artifact'], goldensArtifact);
        expect(f.single['method'], 'Goldens job failed without a per-test result');
        expect(f.single['exception'].toString(), contains('goldens/results.json lists no failing test'));
        expect(f.single['details'], contains('Some tests failed.'));
      });

      test('a failed goldens job without any artifact files job:goldens', () async {
        final f = failuresOf(await e.parse(['goldens']));
        expect(f.single['key'], 'job:goldens');
        expect(f.single['artifact'], isNull);
        expect(f.single['exception'].toString(), contains('No goldens/flutter_test.log in the artifacts'));
      });

      test('a passed goldens job files nothing, even without results.json', () async {
        expect(failuresOf(await e.parse(['web'])).where((x) => x['platform'] == 'goldens'), isEmpty);
      });

      // Constructed: the JSON reporter's shape for a test file that does not
      // compile (its hidden "loading" test fails and is no longer hidden).
      test('a golden file that fails to load is one suite failure', () async {
        e.writeArtifact('$goldensRun/goldens/results.json', [
          {'type': 'suite', 'suite': {'id': 0, 'platform': 'vm', 'path': '/w/app/test/goldens/home_golden_test.dart'}},
          {'type': 'testStart', 'test': {'id': 1, 'name': 'loading /w/app/test/goldens/home_golden_test.dart', 'suiteID': 0}},
          {'type': 'error', 'testID': 1, 'error': "Failed to load \"/w/app/test/goldens/home_golden_test.dart\":\nError: Expected ';'", 'stackTrace': ''},
          {'type': 'testDone', 'testID': 1, 'result': 'error', 'hidden': false, 'skipped': false},
          {'type': 'done', 'success': false},
        ].map(jsonEncode).join('\n'));
        final f = failuresOf(await e.parse(['goldens']));
        expect(f.single['kind'], 'suite');
        expect(f.single['key'], 'suite:home_golden_test');
        expect(f.single['method'], 'home_golden_test (goldens) failed to load');
        expect(f.single['source'], isNull);
        expect(f.single['exception'], ['Failed to load "/w/app/test/goldens/home_golden_test.dart":', "Error: Expected ';'"]);
      });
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
      // "[e2e] " + the nightly-e2e-failure label: claim-issue tier 2.
      expect(creates[0], contains('--title [e2e] ADD-05 step-1 lookup offline: submit still refuses a second product '));
      expect(creates[1], contains('--title [e2e] ADM-03 admin brands: search filters, add brand, toggle verified '));

      final adm = e.body(2);
      expect(adm, startsWith('${marker('ADM-03')}\n<!-- nightly-e2e-suite:suite_c_test -->\n${runMarker('ADM-03')}\n## '));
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
      expect(c, startsWith('${runMarker('ADM-03')}\n`ADM-03` failed again in nightly run https://github.com/o/r/actions/runs/1000 (commit `ccccccc`) on android, web.'));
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

    test('a labelled issue quoting the marker mid-body never owns the key (the #586 collision)', () async {
      e.realNightly();
      e.issues([
        issue(586, 'open', specBodyQuotingMarker,
            title: '[ci] nightly E2E: file or update one agent-ready issue per failing test'),
        issue(599, 'closed', 'Old spec.\n\n${marker('ADM-03')}\n'),
        issue(587, 'open', '## Found by\n\nThe nightly.',
            title: '[e2e] ADM-03 admin brands: add-brand never shows the toast'),
        issue(588, 'open', '## Found by\n\nThe nightly.', title: "[e2e] ADD-05 offline: step-1 'continue' button not found"),
      ]);
      final r = await e.file();
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
      expect(e.callLines('gh issue create'), isEmpty);
      expect(e.callLines('gh issue reopen'), isEmpty, reason: 'the closed issue only quotes the marker');
      expect(e.callLines('gh issue comment').map((l) => l.split(' ')[3]), ['588', '587']);
      expect(r.stdout, contains('- #587 `ADM-03` (android, web): failed again, commented'));
    });

    test('the first-line marker wins over an issue quoting it (the hand-filed #587 and #588 after the edit)', () async {
      e.realNightly();
      e.issues([
        issue(586, 'open', specBodyQuotingMarker),
        issue(587, 'open', '${marker('ADM-03')}\n<!-- nightly-e2e-suite:suite_c_test -->\n## Found by\n\nThe nightly.'),
        issue(588, 'open', '${marker('ADD-05')}\r\n<!-- nightly-e2e-suite:suite_c_test -->\r\n## Found by'),
      ]);
      final r = await e.file();
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
      expect(e.callLines('gh issue create'), isEmpty);
      expect(e.callLines('gh issue comment').map((l) => l.split(' ')[3]), ['588', '587']);
    });

    test('a marker quoted mid-body or inside a log excerpt gets no "passed" comment', () async {
      e.writeArtifact('$webArtifact/20261222T092336Z/summary.txt', 'PASS web suite_b_test\nPASS web suite_c_test\n');
      e.issues([
        issue(586, 'open', specBodyQuotingMarker),
        issue(601, 'open',
            '${marker('ADM-03')}\n<!-- nightly-e2e-suite:suite_c_test -->\n## Failure\n\n```text\n'
            '${marker('SRC-03')}\n<!-- nightly-e2e-suite:suite_b_test -->\n```\n'),
      ]);
      final r = await e.file();
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
      expect(e.callLines('gh issue comment'), [startsWith('gh issue comment 601 ')]);
      expect(r.stdout, contains('- #601 `ADM-03` (web): passed in this run'));
      expect(r.stdout, isNot(contains('SRC-03')));
    });

    test('a re-run of the report job skips a key this run already commented on', () async {
      e.realNightly();
      e.issues([issue(587, 'open', marker('ADM-03')), issue(588, 'open', marker('ADD-05'))]);
      e.comments(587, ['older', '${runMarker('ADM-03')}\n`ADM-03` failed again in nightly run …']);
      // A comment of an earlier run, and one that only quotes this run's marker.
      e.comments(588, ['<!-- nightly-e2e-run:999:ADD-05 -->\nold', 'see ${runMarker('ADD-05')}']);
      final r = await e.file();
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
      expect(e.callLines('gh issue comment'), [startsWith('gh issue comment 588 ')]);
      expect(r.stdout, contains('- #587 `ADM-03` (android, web): already reported for this run'));
    });

    test('a re-run reads every page of comments', () async {
      e.realNightly();
      e.issues([issue(587, 'open', marker('ADM-03')), issue(588, 'open', marker('ADD-05'))]);
      e.comments(587, List.filled(100, 'older'));
      e.serve('repos/o/r/issues/587/comments?per_page=100&page=2', [
        {'body': runMarker('ADM-03')},
      ]);
      final r = await e.file();
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
      expect(e.callLines('gh issue comment'), [startsWith('gh issue comment 588 ')]);
    });

    test('a re-run never comments on the issue this run opened', () async {
      e.realNightly();
      e.issues([
        issue(901, 'open', '${marker('ADM-03')}\n<!-- nightly-e2e-suite:suite_c_test -->\n${runMarker('ADM-03')}\n## Nightly'),
        issue(588, 'open', marker('ADD-05')),
      ]);
      final r = await e.file();
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
      expect(e.callLines('gh issue comment'), [startsWith('gh issue comment 588 ')]);
      expect(e.callLines('gh issue create'), isEmpty);
      expect(r.stdout, contains('- #901 `ADM-03` (android, web): already reported for this run'));
    });

    test('a re-run does not repeat a "passed" comment', () async {
      e.writeArtifact('$webArtifact/20261222T092336Z/summary.txt', 'PASS web suite_c_test\n');
      e.issues([issue(587, 'open', '${marker('ADM-03')}\n<!-- nightly-e2e-suite:suite_c_test -->')]);
      e.comments(587, ['${runMarker('ADM-03')}\n`ADM-03` passed in nightly run …']);
      final r = await e.file();
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
      expect(e.callLines('gh issue comment'), isEmpty);
      expect(r.stdout, contains('- #587 `ADM-03` (web): already reported for this run'));
    });

    test('unreadable comments: comments anyway (a duplicate beats a lost report) and says so', () async {
      e.realNightly();
      e.issues([issue(587, 'open', marker('ADM-03')), issue(588, 'open', marker('ADD-05'))]);
      final r = await e.file(env: {'STUB_COMMENTS_FAIL': '1'});
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
      expect(e.callLines('gh issue comment').map((l) => l.split(' ')[3]), ['588', '587']);
      expect(r.stderr, contains('could not read the comments of #587, commenting anyway'));
    });

    test('an oversized log line and commit list are cut below the GitHub body limit', () async {
      e.writeArtifact('$webArtifact/20261222T092336Z/summary.txt', 'FAIL web suite_x_test\n');
      e.writeArtifact('$webArtifact/20261222T092336Z/web/suite_x_test/flutter_drive.log',
          'Failure in method: XYZ-01 ${'d' * 5000}\n'
          '══╡ EXCEPTION CAUGHT BY FLUTTER TEST FRAMEWORK ╞══\n'
          'The following TestFailure was thrown running a test:\n'
          'Found 0 widgets: [${'A' * 100000}]\n'
          'end of failure 1\n');
      final commits = File('${e.root.path}/commits.md')
        ..writeAsStringSync([for (var n = 0; n < 3000; n++) '- ${'$n'.padLeft(7, '0')} `${'s' * 400}`'].join('\n'));
      e.issues([]);
      final r = await e.file(env: {'E2E_COMMITS_MD_FILE': commits.path});
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
      final body = e.body(1);
      expect(body.length, lessThan(30000));
      expect(body.split('\n').map((l) => l.length).reduce((a, b) => a > b ? a : b), lessThan(400));
      expect(body, contains('Found 0 widgets: [AAAA'));
      expect(body, contains('… (cut)'));
      expect(body, contains('… (more commits; see the range link)'));
      expect(body, contains('### Reproduce locally'), reason: 'the parts after the commit list are kept');
    });

    test('a body over the limit is truncated with its fences closed, for a new issue and a comment', () async {
      e.writeArtifact('$webArtifact/20261222T092336Z/summary.txt', 'FAIL web suite_x_test\n');
      final block = StringBuffer();
      for (var t = 1; t <= 30; t++) {
        block
          ..writeln('Failure in method: XYZ-01 case $t')
          ..writeln('══╡ EXCEPTION CAUGHT BY FLUTTER TEST FRAMEWORK ╞══');
        for (var l = 0; l < 39; l++) {
          block.writeln('line $l ${'x' * 1000}');
        }
        block.writeln('end of failure $t');
      }
      e.writeArtifact('$webArtifact/20261222T092336Z/web/suite_x_test/flutter_drive.log', block.toString());
      e.issues([]);
      var r = await e.file();
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');

      e.issues([issue(700, 'open', marker('XYZ-01'))]);
      r = await e.file();
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
      expect(e.callLines('gh issue comment 700'), hasLength(1));

      for (final body in [e.body(1), e.body(2)]) {
        expect(body.length, lessThanOrEqualTo(60300));
        expect(body.length, greaterThan(55000));
        expect(body.trimRight(), endsWith('_Truncated: this text is over the GitHub size limit. '
            'The full logs are in the artifacts of https://github.com/o/r/actions/runs/1000._'));
        final fences = body.split('\n').where((l) => l.startsWith('```')).length;
        expect(fences.isEven, isTrue, reason: 'every fence is closed');
        expect('<details>'.allMatches(body).length, '</details>'.allMatches(body).length);
      }
    });

    // GitHub returns "body": null for an issue without a description; an
    // emptied or whitespace-only body must behave the same way.
    for (final entry in <String, Object?>{
      'empty': '',
      'null': null,
      'whitespace and newlines': '  \n\n \t\n',
    }.entries) {
      test('an open labelled issue with a ${entry.key} body never owns a key and does not crash', () async {
        e.realNightly();
        e.issues([
          {'number': 590, 'state': 'open', 'title': 'Something else', 'body': entry.value},
          {'number': 591, 'state': 'closed', 'title': 'Old', 'body': entry.value},
        ]);
        final r = await e.file();
        expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
        expect(e.callLines('gh issue create'), hasLength(2));
        expect(e.callLines('gh issue comment'), isEmpty);
        expect(e.callLines('gh issue reopen'), isEmpty);
      });

      test('a ${entry.key} body does not hide the right issue and gets no "passed" comment', () async {
        e.writeArtifact('$webArtifact/20261222T092336Z/summary.txt', 'PASS web suite_c_test\n');
        e.issues([
          {'number': 590, 'state': 'open', 'title': 'Something else', 'body': entry.value},
          issue(587, 'open', '${marker('ADM-03')}\n<!-- nightly-e2e-suite:suite_c_test -->'),
        ]);
        final r = await e.file();
        expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
        expect(e.callLines('gh issue comment'), [startsWith('gh issue comment 587 ')]);
      });

      test('an open hand-filed issue with a ${entry.key} body is still reused by its title', () async {
        e.realNightly();
        e.issues([
          {'number': 587, 'state': 'open', 'title': '[e2e] ADM-03 admin brands: add-brand never shows the toast', 'body': entry.value},
          issue(588, 'open', marker('ADD-05')),
        ]);
        final r = await e.file();
        expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
        expect(e.callLines('gh issue create'), isEmpty);
        expect(e.callLines('gh issue comment').map((l) => l.split(' ')[3]), ['588', '587']);
      });
    }

    test('comments with a null, empty or missing body do not crash the re-run check', () async {
      e.realNightly();
      e.issues([issue(587, 'open', marker('ADM-03')), issue(588, 'open', marker('ADD-05'))]);
      e.serve('repos/o/r/issues/587/comments?per_page=100&page=1', [
        {'body': null},
        {'body': ''},
        {'body': '  \n\n'},
        <String, Object?>{},
        {'body': runMarker('ADM-03')},
      ]);
      e.serve('repos/o/r/issues/588/comments?per_page=100&page=1', [
        {'body': null},
        {'body': ''},
      ]);
      final r = await e.file();
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
      expect(r.stderr, isNot(contains('could not read the comments')));
      expect(e.callLines('gh issue comment'), [startsWith('gh issue comment 588 ')]);
      expect(r.stdout, contains('- #587 `ADM-03` (android, web): already reported for this run'));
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
      expect(e.body(1), startsWith('${runMarker('ADM-03')}\n`ADM-03` passed in nightly run https://github.com/o/r/actions/runs/1000 (commit `ccccccc`) on web.'));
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
          contains('--title [e2e] suite_c_test failed without a per-test result --label agent-ready'));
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
      expect(e.callLines('gh issue create').single, contains('--title [e2e] XYZ-01 pings someone '));
      expect(e.body(1), contains('- Test: `XYZ-01 pings @someone`'));
      expect(e.body(1), contains("Boom ''' x"));
    });

    group('goldens (#593)', () {
      test('a failing golden opens one agent-ready issue with its baseline, diffs and a goldens repro', () async {
        e.realGoldens();
        e.issues([]);
        final r = await e.file(env: {'E2E_FAILED_PLATFORMS': 'goldens'});
        expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
        final create = e.callLines('gh issue create').single;
        expect(create, contains('--title [e2e] golden contact_golden_test: contact form light__phone '));
        expect(create, contains('--label agent-ready --label nightly-e2e-failure --label area:infra'));

        final b = e.body(1);
        expect(b, startsWith('${marker(goldenKey)}\n<!-- nightly-e2e-suite:contact_golden_test -->\n${runMarker(goldenKey)}\n## '));
        expect(b, contains('- Test file: `app/test/goldens/contact_golden_test.dart`\n- Failing tests: 1\n'));
        expect(b, contains('- Platforms: goldens'));
        expect(b, contains('### Failing goldens (1)\n\n'
            '- `contact form light__phone` at `test/goldens/contact_golden_test.dart:24:3`\n'
            '  - `Golden "images/contact__form__light__phone.png": Pixel test failed, 50.00%, 164564px diff detected.`\n'
            '  - Diff images: `contact__form__light__phone_isolatedDiff.png`, `contact__form__light__phone_maskedDiff.png`, '
            '`contact__form__light__phone_masterImage.png`, `contact__form__light__phone_testImage.png`\n'
            '\nThe diff images are in `20261222T092000Z/goldens/failures` of the artifact.\n'));
        expect(b, contains('`goldens/results.json`, `goldens/flutter_test.log` and the `goldens/failures/` diff images'));
        expect(b, contains('`$goldensArtifact`'));
        expect(b, contains('### goldens: `contact form light__phone`'));
        expect(b, contains('Failing line: `test/goldens/contact_golden_test.dart:24:3`'));
        expect(b, contains('Golden: `app/test/goldens/images/contact__form__light__phone.png`'));
        expect(b, contains('Diff images in the artifact: `20261222T092000Z/goldens/failures/contact__form__light__phone_isolatedDiff.png`'));
        expect(b, contains('Pixel test failed, 50.00%, 164564px diff detected.'));
        expect(b, contains("flutter test --tags golden test/goldens/contact_golden_test.dart --plain-name 'contact form light__phone'"));
        expect(b, contains('flutter test --update-goldens test/goldens/contact_golden_test.dart'));
        expect(b, isNot(contains('SUPABASE_WORKDIR')), reason: 'goldens need no backend');
        expect(b, isNot(contains('integration_test/')));
        expect(r.stdout, contains('- #901 `$goldenKey` (goldens): new issue'));
      });

      test('web and golden failures of one nightly are separate issues', () async {
        e.realNightly();
        e.realGoldens();
        e.issues([]);
        final r = await e.file(env: {'E2E_FAILED_PLATFORMS': 'web android goldens'});
        expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
        expect(e.callLines('gh issue create'), hasLength(3));
        expect(r.stdout, contains('`$goldenKey` (goldens): new issue'));
        expect(r.stdout, contains('`ADM-03` (android, web): new issue'));
      });

      test('a golden that fails again comments on its issue, once per run', () async {
        e.realGoldens();
        e.issues([issue(610, 'open', '${marker(goldenKey)}\n<!-- nightly-e2e-suite:contact_golden_test -->\nold')]);
        var r = await e.file(env: {'E2E_FAILED_PLATFORMS': 'goldens'});
        expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
        expect(e.callLines('gh issue create'), isEmpty);
        expect(e.callLines('gh issue comment'), [startsWith('gh issue comment 610 ')]);
        expect(e.body(1), startsWith('${runMarker(goldenKey)}\n`$goldenKey` failed again in nightly run '));
        expect(e.body(1), contains('Golden: `app/test/goldens/images/contact__form__light__phone.png`'));
        expect(r.stdout, contains('- #610 `$goldenKey` (goldens): failed again, commented'));

        // A re-run of the report job finds its own comment and posts nothing.
        e.comments(610, [e.body(1)]);
        r = await e.file(env: {'E2E_FAILED_PLATFORMS': 'goldens'});
        expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
        expect(e.callLines('gh issue comment'), hasLength(1));
        expect(r.stdout, contains('- #610 `$goldenKey` (goldens): already reported for this run'));
      });

      test('a closed golden issue is reopened', () async {
        e.realGoldens();
        e.issues([issue(610, 'closed', marker(goldenKey))]);
        final r = await e.file(env: {'E2E_FAILED_PLATFORMS': 'goldens'});
        expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
        expect(e.callLines('gh issue reopen'), ['gh issue reopen 610 --repo o/r']);
        expect(e.callLines('gh issue edit'), ['gh issue edit 610 --repo o/r --add-label agent-ready']);
      });

      test('a golden issue quoting another key mid-body never owns it', () async {
        e.realGoldens();
        e.issues([issue(593, 'open', 'Spec.\n\n${marker(goldenKey)}\n', title: '[ci] nightly E2E: failing goldens')]);
        final r = await e.file(env: {'E2E_FAILED_PLATFORMS': 'goldens'});
        expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
        expect(e.callLines('gh issue comment'), isEmpty);
        expect(e.callLines('gh issue create'), hasLength(1));
      });

      test('a golden that passes in a complete run gets a "passed" comment; a cut-off run gives none', () async {
        final open = [
          issue(610, 'open', '${marker('golden:report_success_golden_test')}\n'
              '<!-- nightly-e2e-suite:report_success_golden_test -->'),
          issue(611, 'open', marker('job:goldens')),
        ];
        e.realGoldens();
        e.issues(open);
        var r = await e.file();
        expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
        expect(e.callLines('gh issue comment').map((l) => l.split(' ')[3]), ['610', '611']);
        expect(r.stdout, contains('- #610 `golden:report_success_golden_test` (goldens): passed in this run'));

        e.dispose();
        e = FilerEnv.create();
        e.realGoldens(results: fixture('goldens_results.json').trimRight().split('\n').take(20).join('\n'));
        e.issues(open);
        r = await e.file();
        expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
        expect(e.callLines('gh issue comment'), isEmpty);
      });

      test('a failed goldens job without a failing test files job:goldens', () async {
        e.issues([]);
        final r = await e.file(env: {'E2E_FAILED_PLATFORMS': 'goldens'});
        expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
        expect(e.callLines('gh issue create').single,
            contains('--title [e2e] Goldens job failed without a per-test result --label agent-ready'));
        expect(e.body(1), startsWith('${marker('job:goldens')}\n${runMarker('job:goldens')}\n'));
        expect(e.body(1), contains('scripts/e2e/run.sh goldens'));
      });

      test('an oversized golden failure stays below the GitHub body limit', () async {
        final events = [
          {'type': 'suite', 'suite': {'id': 0, 'path': '/w/app/test/goldens/home_golden_test.dart'}},
          {'type': 'testStart', 'test': {'id': 2, 'name': 'home ${'n' * 5000} @someone', 'suiteID': 0}},
          {'type': 'print', 'testID': 2, 'message': '══╡ EXCEPTION CAUGHT BY FLUTTER TEST FRAMEWORK ╞══\n${'x' * 200000}\n```'},
          {'type': 'testDone', 'testID': 2, 'result': 'error', 'hidden': false},
          {'type': 'done', 'success': false},
        ];
        e.writeArtifact('$goldensRun/goldens/results.json', events.map(jsonEncode).join('\n'));
        e.issues([]);
        final r = await e.file(env: {'E2E_FAILED_PLATFORMS': 'goldens'});
        expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
        expect(e.callLines('gh issue create').single, isNot(contains('@')));
        final body = e.body(1);
        expect(body.length, lessThan(30000));
        expect(body.split('\n').map((l) => l.length).reduce((a, b) => a > b ? a : b), lessThan(400));
        expect(body.split('\n').where((l) => l.startsWith('```')).length.isEven, isTrue);
        expect(body.split('\n').first, '<!-- nightly-e2e-test:golden:home_golden_test -->');
      });

      test('a theme change: 32 failing goldens in 8 files next to a web and a job failure', () async {
        const files = [
          'active_search_golden_test', 'add_product_golden_test', 'community_hub_golden_test', 'contact_golden_test',
          'home_dashboard_golden_test', 'onboarding_golden_test', 'settings_golden_test', 'favorites_golden_test',
        ];
        e.writeArtifact('$goldensRun/goldens/results.json', goldenResults({
          for (final f in files)
            f: {for (var n = 1; n <= 4; n++) '${f.replaceAll('_golden_test', '')} case $n light__phone': '${f}__$n'},
        }));
        for (final f in files) {
          for (var n = 1; n <= 4; n++) {
            e.writeArtifact('$goldensRun/goldens/failures/${f}__${n}_isolatedDiff.png', 'png');
          }
        }
        // Web: ADD-05 and ADM-03 failed. Android: the job failed before any suite.
        e.writeArtifact('$webArtifact/20261222T092336Z/summary.txt', suiteCPass);
        e.writeArtifact('$webArtifact/20261222T092336Z/web/suite_c_test/flutter_drive.log',
            fixture('web_suite_c_test_flutter_drive.txt'));
        Directory('${e.artifacts}/$androidArtifact').createSync();
        e.issues([]);
        final r = await e.file(env: {'E2E_FAILED_PLATFORMS': 'web android goldens'});
        expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');

        final creates = e.callLines('gh issue create');
        expect(creates, hasLength(6), reason: '3 non-golden keys, then 3 golden files (their own cap)');
        expect(creates[0], contains('--title [e2e] ADD-05 '));
        expect(creates[1], contains('--title [e2e] ADM-03 '));
        expect(creates[2], contains('--title [e2e] E2E android job failed before any suite result '));
        expect(creates[3], contains('--title [e2e] golden active_search_golden_test: 4 failing tests '));
        expect(creates[4], contains('--title [e2e] golden add_product_golden_test: 4 failing tests '));
        expect(creates[5], contains('--title [e2e] golden community_hub_golden_test: 4 failing tests '));
        for (final c in creates) {
          expect(c, contains('--label agent-ready --label nightly-e2e-failure --label area:infra'));
        }
        expect(r.stdout, contains('- #903 `job:android` (android): new issue'));
        for (final f in files.sublist(3)) {
          expect(r.stdout, contains('- `golden:$f` (goldens): not filed, over the limit of 3 new golden test file issues per run'));
        }
        expect(r.stdout, isNot(contains('over the limit of 10')));

        final b = e.body(4);
        expect(b, startsWith('${marker('golden:active_search_golden_test')}\n<!-- nightly-e2e-suite:active_search_golden_test -->\n'));
        expect(b, contains('- Failing tests: 4\n'));
        expect(b, contains('### Failing goldens (4)\n'));
        for (var n = 1; n <= 4; n++) {
          expect(b, contains('- `active_search case $n light__phone` at `test/goldens/active_search_golden_test.dart:'));
          expect(b, contains('Pixel test failed, $n.50%, 1234px diff detected.'));
          expect(b, contains('  - Diff images: `active_search_golden_test__${n}_isolatedDiff.png`\n'));
        }
        expect(b, contains('### goldens: `active_search case 1 light__phone`'), reason: 'the first failure in full');
        expect(b, contains('flutter test --tags golden test/goldens/active_search_golden_test.dart\n'),
            reason: 'several tests: the repro runs the whole file');
        expect(b, contains('`flutter test --update-goldens test/goldens/active_search_golden_test.dart`'));
      });

      test('the golden cap never blocks web, Android, suite: and job: keys, nor the other way round', () async {
        e.realNightly();
        e.realGoldens();
        e.issues([]);
        final r = await e.file(env: {'E2E_FAILED_PLATFORMS': 'web android goldens', 'E2E_MAX_NEW_ISSUES': '1'});
        expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
        expect(e.callLines('gh issue create').map((c) => c.split(' --label ').first), [
          'gh issue create --repo o/r --title [e2e] ADD-05 step-1 lookup offline: submit still refuses a second product',
          'gh issue create --repo o/r --title [e2e] golden contact_golden_test: contact form light__phone',
        ]);
        expect(r.stdout, contains('- `ADM-03` (android, web): not filed, over the limit of 1 new issues per run'));
      });

      test('over 30 failing goldens in one file: the list is capped and the body stays below the limit', () async {
        e.writeArtifact('$goldensRun/goldens/results.json', goldenResults({
          'home_golden_test': {for (var n = 1; n <= 45; n++) 'home ${'n' * 400} $n': 'home__$n'},
        }));
        e.issues([]);
        final r = await e.file(env: {'E2E_FAILED_PLATFORMS': 'goldens'});
        expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
        final b = e.body(1);
        expect(b.length, lessThan(60300));
        expect(b, contains('- Failing tests: 45\n'));
        expect(b, contains('- … and 15 more: every failing test is in `goldens/results.json` of the artifact.'));
        expect(b, contains('### Reproduce locally'));
        expect(e.callLines('gh issue create').single, contains('--title [e2e] golden home_golden_test: 45 failing tests '));
      });

      test('a newline in a golden test name never reaches the title', () async {
        e.writeArtifact('$goldensRun/goldens/results.json', goldenResults({
          'home_golden_test': {'home\nsecond line\r\n@someone': 'home'},
        }));
        e.issues([]);
        final r = await e.file(env: {'E2E_FAILED_PLATFORMS': 'goldens'});
        expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
        expect(e.callLines('gh issue create').single,
            contains('--title [e2e] golden home_golden_test: home second line someone --label'));
        expect(e.body(1), contains("--plain-name 'home second line @someone'"));
      });
    });

    test('marker round-trip: the next nightly finds the issues the first one opened (spaces, Hebrew, mixed)', () async {
      e.writeArtifact('$goldensRun/goldens/results.json', goldenResults({
        'has space_golden_test': {'x': 'x'},
        'בדיקה_golden_test': {'y': 'y'},
        'mixed בדיקה_golden_test': {'בדיקה z case': 'z'},
      }));
      e.writeArtifact('$webArtifact/20261222T092336Z/summary.txt', 'FAIL web e2e_poc_test\n');
      e.writeArtifact('$webArtifact/20261222T092336Z/web/e2e_poc_test/flutter_drive.log', [
        for (final m in ['בדיקה ראשונה', 'בדיקה שנייה', 'onboarding בדיקה', 'app launches with spaces'])
          'Failure in method: $m\nBoom\nend of failure 1\n',
      ].join());
      e.issues([]);
      const env = {'E2E_FAILED_PLATFORMS': 'web goldens', 'E2E_MAX_NEW_GOLDEN_ISSUES': '10'};
      var r = await e.file(env: env);
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
      final creates = e.callLines('gh issue create');
      expect(creates, hasLength(7), reason: '4 web tests and 3 golden files, none collapsed');

      // The next nightly (another run id) lists the issues the first one opened.
      e.issues([for (var n = 1; n <= 7; n++) issue(900 + n, 'open', e.body(n), title: 'x')]);
      r = await e.file(env: {...env, 'E2E_RUN_ID': '1001'});
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
      expect(e.callLines('gh issue create'), hasLength(7), reason: 'no new issue on the second nightly');
      expect(e.callLines('gh issue comment').map((l) => l.split(' ')[3]).toSet(),
          {for (var n = 901; n <= 907; n++) '$n'});
      expect(r.stdout, isNot(contains('new issue')));
    });
  });
}
