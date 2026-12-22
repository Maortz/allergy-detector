// Structural tests for .github/workflows/e2e.yml (issue #440). The workflow
// only runs on GitHub; these checks keep its contract from drifting: the
// triggers, the run-e2e label gate, the non-blocking jobs, the pins shared
// with ci.yml and the artifacts. They run in CI's blocking Test step.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yaml/yaml.dart';

const List<String> e2eJobs = <String>['goldens', 'e2e-web', 'e2e-android'];

/// The nightly-only job that files or updates the failure issue (#529).
const String reportJob = 'report-nightly';

const Map<String, int> timeouts = <String, int>{
  'goldens': 20,
  'e2e-web': 45,
  'e2e-android': 60,
};

/// The label gate every job shares (whitespace-normalised).
const String labelGuard = "github.event_name != 'pull_request' || "
    "(github.event.action == 'labeled' && github.event.label.name == 'run-e2e') || "
    "(github.event.action != 'labeled' && contains(github.event.pull_request.labels.*.name, 'run-e2e'))";

/// Supabase containers the app never uses (it keeps Postgres, Kong, GoTrue,
/// PostgREST and Storage).
const Set<String> excludedSupabaseServices = <String>{
  'studio',
  'mailpit',
  'logflare',
  'vector',
  'imgproxy',
  'edge-runtime',
  'supavisor',
  'postgres-meta',
  'realtime',
};

YamlMap loadWorkflow(String file) =>
    loadYaml(File('../.github/workflows/$file').readAsStringSync()) as YamlMap;

String normalise(Object? value) =>
    (value as String).replaceAll(RegExp(r'\s+'), ' ').trim();

YamlMap withOf(YamlMap step) => step['with'] as YamlMap;

void main() {
  late YamlMap e2e;
  late YamlMap ci;

  setUpAll(() {
    e2e = loadWorkflow('e2e.yml');
    ci = loadWorkflow('ci.yml');
  });

  YamlMap job(YamlMap wf, String id) => (wf['jobs'] as YamlMap)[id] as YamlMap;
  List<YamlMap> steps(YamlMap wf, String id) =>
      (job(wf, id)['steps'] as YamlList).cast<YamlMap>().toList();
  List<YamlMap> uses(YamlMap wf, String id, String action) => steps(wf, id)
      .where((s) => (s['uses'] as String?)?.startsWith('$action@') ?? false)
      .toList();
  int runIndex(String id, String run) =>
      steps(e2e, id).indexWhere((s) => s['run'] == run);
  int supabaseStartIndex(String id) => steps(e2e, id).indexWhere(
      (s) => (s['run'] as String?)?.startsWith('supabase start -x ') ?? false);
  Set<String> excludedServices(String id) {
    final run = steps(e2e, id)[supabaseStartIndex(id)]['run'] as String;
    return run.trim().substring('supabase start -x '.length).split(',').toSet();
  }

  group('triggers and gate', () {
    test('runs nightly, on workflow_dispatch and on PR label events', () {
      final on = e2e['on'] as YamlMap;
      expect(on.containsKey('workflow_dispatch'), isTrue);
      expect(((on['schedule'] as YamlList).single as YamlMap)['cron'], '30 2 * * *');
      final pr = on['pull_request'] as YamlMap;
      expect(pr['branches'], <String>['master']);
      expect(pr['types'], <String>['labeled', 'synchronize', 'reopened']);
    });

    test('has exactly the goldens, e2e-web, e2e-android and report-nightly jobs', () {
      expect((e2e['jobs'] as YamlMap).keys.toSet(), <String>{...e2eJobs, reportJob});
    });

    test('every job is non-blocking, time-boxed, on ubuntu-latest and gated on run-e2e', () {
      for (final id in e2eJobs) {
        final j = job(e2e, id);
        expect(j['continue-on-error'], isTrue, reason: id);
        expect(j['timeout-minutes'], timeouts[id], reason: id);
        expect(j['runs-on'], 'ubuntu-latest', reason: id);
        expect(normalise(j['if']), labelGuard, reason: id);
      }
    });

    test('job names never collide with the required CI checks', () {
      final ciNames = (ci['jobs'] as YamlMap)
          .values
          .map((j) => (j as YamlMap)['name'] as String)
          .toSet();
      for (final id in e2eJobs) {
        final name = job(e2e, id)['name'] as String;
        expect(name, endsWith('(non-blocking)'), reason: id);
        expect(ciNames, isNot(contains(name)), reason: id);
      }
    });

    test('an unrelated label event can never cancel a running E2E run', () {
      final c = e2e['concurrency'] as YamlMap;
      expect(c['group'], contains("github.event.action == 'labeled' && github.event.label.name != 'run-e2e'"));
      expect(c['group'], contains('github.run_id'));
      expect(c['cancel-in-progress'], r"${{ github.event_name == 'pull_request' }}");
    });

    test('the token is read-only', () {
      expect(e2e['permissions'], <String, String>{'contents': 'read'});
    });
  });

  group('pins shared with ci.yml', () {
    test('Flutter version and cache flags match ci.yml', () {
      final ciFlutter = withOf(uses(ci, 'build', 'subosito/flutter-action').single);
      for (final id in e2eJobs) {
        final w = withOf(uses(e2e, id, 'subosito/flutter-action').single);
        expect(w['flutter-version'], ciFlutter['flutter-version'], reason: id);
        expect(w['flutter-version'], '3.47.7', reason: id);
        expect(w['channel'], 'stable', reason: id);
        expect(w['cache'], isTrue, reason: id);
      }
    });

    test('the pub cache key matches ci.yml', () {
      YamlMap pub(YamlMap wf, String id) => withOf(uses(wf, id, 'actions/cache')
          .firstWhere((s) => withOf(s)['path'] == '~/.pub-cache'));
      final ciPub = pub(ci, 'build');
      for (final id in e2eJobs) {
        expect(pub(e2e, id)['key'], ciPub['key'], reason: id);
        expect(pub(e2e, id)['restore-keys'], ciPub['restore-keys'], reason: id);
      }
    });

    test("e2e-android pins Temurin 17 and ci.yml's Gradle cache", () {
      final java = withOf(uses(e2e, 'e2e-android', 'actions/setup-java').single);
      expect(java['distribution'], 'temurin');
      expect(java['java-version'], '17');
      YamlMap gradle(YamlMap wf, String id) => withOf(uses(wf, id, 'actions/cache')
          .firstWhere((s) => (withOf(s)['key'] as String).startsWith('gradle-')));
      expect(gradle(e2e, 'e2e-android')['key'], gradle(ci, 'apk')['key']);
      expect(gradle(e2e, 'e2e-android')['path'], gradle(ci, 'apk')['path']);
    });

    test('the Supabase CLI is pinned to the dev-box version', () {
      for (final id in <String>['e2e-web', 'e2e-android']) {
        final step = uses(e2e, id, 'supabase/setup-cli').single;
        expect(step['uses'], 'supabase/setup-cli@v3', reason: id);
        expect(withOf(step)['version'], '2.121.0', reason: id);
      }
      expect(uses(e2e, 'goldens', 'supabase/setup-cli'), isEmpty);
    });
  });

  group('jobs', () {
    test("goldens runs the runner's goldens target after pub get in app/", () {
      final s = steps(e2e, 'goldens');
      final pubGet = runIndex('goldens', 'flutter pub get');
      expect(s[pubGet]['working-directory'], 'app');
      expect(runIndex('goldens', 'scripts/e2e/run.sh goldens'), greaterThan(pubGet));
    });

    test("e2e-web starts only the app's Supabase services, then runs the web target", () {
      final start = supabaseStartIndex('e2e-web');
      expect(start, greaterThan(runIndex('e2e-web', 'flutter pub get')));
      expect(excludedServices('e2e-web'), excludedSupabaseServices);
      expect(runIndex('e2e-web', 'scripts/e2e/run.sh web'), greaterThan(start));
    });

    test('e2e-android: KVM, Supabase, cached AVD snapshot, then the android target', () {
      final s = steps(e2e, 'e2e-android');
      final kvm = s.indexWhere((x) => x['name'] == 'Enable KVM');
      expect(s[kvm]['run'], contains('99-kvm4all.rules'));
      // udevadm trigger is asynchronous; checking /dev/kvm before the rule
      // applies fails the job (first live run, #440).
      expect(s[kvm]['run'], contains('sudo udevadm settle'));
      expect(s[kvm]['run'], contains('[ -r /dev/kvm ] && [ -w /dev/kvm ]'));
      final start = supabaseStartIndex('e2e-android');
      expect(excludedServices('e2e-android'), excludedSupabaseServices);
      final cache = s.indexWhere((x) => x['id'] == 'avd-cache');
      expect(withOf(s[cache])['path'], contains('~/.android/avd/*'));
      expect(withOf(s[cache])['key'], 'avd-37.0-google_apis-x86_64-pixel_7-v1');

      final runners = uses(e2e, 'e2e-android', 'reactivecircus/android-emulator-runner');
      expect(runners, hasLength(2));
      final snapshot = runners.first;
      final run = runners.last;
      for (final r in runners) {
        final w = withOf(r);
        expect(w['api-level'], '37.0');
        expect(w['target'], 'google_apis');
        expect(w['arch'], 'x86_64');
        expect(w['profile'], 'pixel_7');
        expect(w['ram-size'], '3072M');
        expect(w['force-avd-creation'], isFalse);
      }
      expect(snapshot['if'], "steps.avd-cache.outputs.cache-hit != 'true'");
      expect(withOf(snapshot)['emulator-options'], isNot(contains('-no-snapshot')));
      expect(withOf(run)['emulator-options'], contains('-no-snapshot-save'));
      expect(withOf(run)['script'], 'scripts/e2e/run.sh android');
      expect(<int>[kvm, start, cache, s.indexOf(snapshot), s.indexOf(run)],
          orderedEquals(<int>[kvm, start, cache, s.indexOf(snapshot), s.indexOf(run)]..sort()));
      expect(kvm, greaterThanOrEqualTo(0));
    });
  });

  group('artifacts', () {
    test('every job uploads build/e2e/ on every run, even after a failure', () {
      for (final id in e2eJobs) {
        final upload = steps(e2e, id).last;
        expect(upload['uses'], 'actions/upload-artifact@v4', reason: id);
        expect(upload['if'], 'always()', reason: id);
        final w = withOf(upload);
        expect(w['name'], '$id-\${{ github.run_id }}-\${{ github.run_attempt }}', reason: id);
        expect(w['path'], 'build/e2e/', reason: id);
        expect(w['if-no-files-found'], 'warn', reason: id);
        expect(w['retention-days'], 14, reason: id);
      }
    });
  });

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

    test('the per-test filer (#586) labels its issues for the pipeline, never needs-human-decision', () {
      const path = '../scripts/ci/nightly-e2e-tests.sh';
      final filer = File(path).readAsStringSync();
      expect(filer, contains('label="nightly-e2e-failure"'));
      expect(filer, contains(r'--label agent-ready --label "$label" --label area:infra'));
      expect(filer, isNot(contains('needs-human-decision')));
      expect(Process.runSync('test', ['-x', path]).exitCode, 0);
      // nightly-report.sh finds it next to itself: scripts/e2e/../ci/.
      expect(File('../scripts/e2e/nightly-report.sh').readAsStringSync(),
          contains(r'/../ci" && pwd)/nightly-e2e-tests.sh'));
    });
  });
}
