# Issue #440: Non-blocking E2E + Goldens Workflow Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A new `.github/workflows/e2e.yml` runs the #431 one-command runner (`scripts/e2e/run.sh`) on GitHub Actions in three jobs (`goldens`, `e2e-web`, `e2e-android`). It runs nightly, on demand, and on PRs that carry a new `run-e2e` label. Every job is `continue-on-error: true` and uploads its artifacts on every run.

**Architecture:** The workflow adds no new test logic. Each job installs the same toolchain as `ci.yml` and calls `scripts/e2e/run.sh <target>`. The runner already does the reset, parity check, seed, suites, artifacts and teardown. For the backend jobs, the workflow pre-starts Supabase with only the services the app uses (`supabase start -x …`). The runner's own `supabase start` is then a no-op, and it resets and seeds that throwaway stack. `e2e-android` boots a cached AVD snapshot with `reactivecircus/android-emulator-runner` and runs the runner inside it. The runner reuses the running `emulator-5554` and adds the `adb reverse` itself. A structural Dart test (`app/test/tool/e2e_workflow_test.dart`, parsed with `package:yaml`) pins the contract (triggers, label gate, non-blocking jobs, pins shared with `ci.yml`, artifacts) and runs in CI's blocking Test step. `actionlint` (Docker image) validates the YAML.

**Tech Stack:** GitHub Actions (`actions/checkout@v4`, `actions/setup-java@v4`, `subosito/flutter-action@v2`, `actions/cache@v4`, `actions/upload-artifact@v4`, `supabase/setup-cli@v3`, `reactivecircus/android-emulator-runner@v2`), Flutter 3.47.7, Supabase CLI 2.121.0, `package:yaml` 3.1.4 (already in `pubspec.lock` as a transitive dependency), `rhysd/actionlint:1.7.12`.

**Spec:** GitHub issue #440 (`gh issue view 440 --repo Maortz/allergy-detector`), epic #425. #436's decision on goldens in CI: `docs/testing/goldens.md` ("#440 adds goldens to CI as a non-blocking job"). Runner contract: `docs/testing/e2e-runner.md`.

## Starting state (already done by the orchestrator, do not redo)

- Issue #440 is claimed (`agent-in-progress`).
- The working tree `<repo>` is on branch `agent/issue-440-e2e-ci-workflow`, created from an up-to-date `origin/master` (618b17a). **Do not create another branch.** Execution starts at Task 1.
- `<repo>` = the repository root. Every path and command in this plan uses `<repo>`. Never write the real absolute path into a committed file, the PR body or a comment. Write home-relative tool paths as `$HOME/...`.

## Hard constraints (maintainer rules)

- ONE shell command per Bash tool call. No `&&`, `;` or shell loops, and no pipes between approval-gated commands. A pipe into `grep`/`tail`/`jq` to filter one command's output is OK. Use `git -C <repo>` and `env -C <dir>`, never `cd`.
- Flutter: `env -C <repo>/app $HOME/development/flutter/bin/flutter <args>`.
- A shared local Supabase stack runs on port 54321. **Never** run `supabase db reset`, `supabase stop`, `supabase start`, `just e2e-up`, `just e2e*` or `scripts/e2e/run.sh web|android|all` locally. This plan needs no local stack. The live E2E run happens only on GitHub's runners (Task 3).
- Never merge PRs, never force-push, never rebase shared branches.
- RTL only: never add LTR variants. Never update golden baselines in this issue.
- No absolute home-directory paths and no maintainer email in committed files, the PR body or comments. Before the PR, `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs .github app/test/tool` must print nothing.
- Commit footer: `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`. The PR body ends with the line `🤖 Generated with [Claude Code](https://claude.com/claude-code)`.

## Global Constraints (from the issue and the repo)

- New file `.github/workflows/e2e.yml`. Triggers: `workflow_dispatch`, a nightly `schedule` (`30 2 * * *`, UTC), and `pull_request` (`branches: [master]`, `types: [labeled, synchronize, reopened]`). Jobs run on PRs only while the PR carries the `run-e2e` label.
- Create the `run-e2e` label (Task 3). This is idempotent: check first.
- Same pins as `ci.yml`: Flutter `3.47.7` (`channel: stable`, `cache: true`), Temurin Java `'17'`, the pub cache key `pub-${{ hashFiles('app/pubspec.lock') }}`, and the Gradle cache key `gradle-${{ runner.os }}-${{ hashFiles('app/android/**/*.gradle*', 'app/android/gradle/wrapper/gradle-wrapper.properties') }}`. Java and Gradle are only in `e2e-android`, the only job that runs Gradle.
- Jobs `goldens`, `e2e-web`, `e2e-android`, all on `ubuntu-latest`, `continue-on-error: true`, with `timeout-minutes` 20 / 45 / 60.
- Job display names end in `(non-blocking)` and never equal the three required CI checks (`Analyze, Test & Build (web)`, `Build debug APK`, `Build iOS (no codesign)`), which merge-verdict gates on.
- Goldens: #436 decided on "a non-blocking job", so this is the `goldens` job here. `ci.yml` stays untouched: its `--exclude-tags golden` comment already points at #440, and PR #396 edits `ci.yml`.
- Supabase: `supabase/setup-cli@v3` with `version: 2.121.0` (the dev box's CLI). Start with `supabase start -x studio,mailpit,logflare,vector,imgproxy,edge-runtime,supavisor,postgres-meta,realtime`. That keeps Postgres, Kong, GoTrue (anonymous sign-in), PostgREST and Storage (product photos). The app uses no Realtime or Edge Functions. `db reset` tolerates excluded containers.
- Web: Chrome and a matching chromedriver are preinstalled on `ubuntu-latest` (`google-chrome` on `PATH`, `$CHROMEWEBDRIVER`). `run-lib.sh` already finds them and checks their major versions.
- Android: the emulator matches the local `pixel` AVD: `api-level: '37.0'` (**quoted**: an unquoted `37.0` becomes `37` and names a non-existent package), `target: google_apis`, `arch: x86_64`, `profile: pixel_7`, `ram-size: 3072M`. Enable KVM via a udev rule, then fail fast if `/dev/kvm` is not usable. Cache the AVD snapshot under the key `avd-37.0-google_apis-x86_64-pixel_7-v1`.
- Artifacts on every run (`if: always()`): `actions/upload-artifact@v4`, `path: build/e2e/`, `name: <job id>-${{ github.run_id }}-${{ github.run_attempt }}`, `if-no-files-found: warn`, `retention-days: 14`. That covers the logs, `summary.txt`, screenshots, `goldens/failures/` diff images and, once PR #491 (#439) merges, `report.html`. PR #491 writes the report into the same `build/e2e/<ts>/` run directory, so no change is needed when it lands.
- `permissions: contents: read`.
- The repository is **public**: standard GitHub-hosted runner minutes are free (the issue assumed a private repo). The PR still reports runtime and the equivalent Linux minutes.
- Out of scope: iOS E2E, making E2E a required check, fixing failing suites (#432–#435), editing `scripts/e2e/*` (PR #491 overlap), and editing `ci.yml`, `Justfile` or `CLAUDE.md`.

## Review Focus

1. **The pipeline adds or removes some other label on a PR while its E2E run is going.** The run must not be cancelled, and the event's own jobs must be skipped. Pinned by `an unrelated label event can never cancel a running E2E run` and the exact label-gate test (Task 1).
2. **A PR without `run-e2e` gets a push.** No job may run and no minutes may be spent. Pinned by `every job is non-blocking, time-boxed, on ubuntu-latest and gated on run-e2e` (Task 1).
3. **Someone bumps Flutter, the pub key or the Gradle key in `ci.yml` only.** The blocking Test step must fail until `e2e.yml` follows. Pinned by the `pins shared with ci.yml` group (Task 1).
4. **A run dies before the runner writes anything** (setup-cli, `supabase start`, KVM or AVD creation fails). The upload step must still run and must not turn the job red because there are no files. Pinned by `every job uploads build/e2e/ on every run, even after a failure` (Task 1).
5. **The emulator's API level is written as a YAML number** (`37.0` → `"37"`), so sdkmanager looks for `android-37` and fails. Pinned by the `api-level` `'37.0'` string assertion (Task 1). KVM missing on the runner is pinned by the fail-fast assertion on the `Enable KVM` step (Task 1).

## Shared-file conflict check (done while planning, 2026-12-11)

Open PRs: **#491** (issue #439) and **#396** (pipeline hardening).

- #491 changes `scripts/e2e/run.sh`, `docs/testing/e2e-runner.md` (hunks at lines ~10–16, ~43–56, ~90–104, ~157–162), `docs/testing/goldens.md` (line 8 only), `Justfile`, `scripts/README.md` and others. This plan:
  - does **not** touch `scripts/e2e/*`, `Justfile` or `scripts/README.md`;
  - inserts one short `## CI` section into `e2e-runner.md` between "Inside the docker/ dev container" and "Environment variables" (after the line `Running web E2E inside the container is follow-up #489.`, ~line 137). No #491 hunk is there;
  - rewrites only the `## CI` section of `goldens.md` (~lines 120–124). No #491 hunk is there.
- #396 changes `.github/workflows/ci.yml` and `CLAUDE.md`. This plan touches neither.
- `index.md`, a11y skip lists, goldens and `.gitignore`: not touched.

Re-run the check before pushing (Task 3, Step 4).

## File Structure

| File | Action | Responsibility |
|---|---|---|
| `.github/workflows/e2e.yml` | Create | Triggers, label gate, concurrency, the `goldens` / `e2e-web` / `e2e-android` jobs, artifact upload |
| `app/test/tool/e2e_workflow_test.dart` | Create | Structural contract of `e2e.yml`, plus pins cross-checked against `ci.yml` |
| `app/pubspec.yaml` | Modify | `yaml: ^3.1.4` under `dev_dependencies` (after `build_runner`) |
| `app/pubspec.lock` | Modify (by `pub get`) | `yaml` changes from `transitive` to `direct dev` (same 3.1.4) |
| `docs/testing/e2e-ci.md` | Create | Triggers, how to run, jobs, Supabase services, artifacts, cost, runtime, promotion policy |
| `docs/testing/e2e-runner.md` | Modify | New short `## CI` section linking `e2e-ci.md` |
| `docs/testing/goldens.md` | Modify | `## CI` section now describes the real job |
| `docs/superpowers/plans/2026-12-11-issue-440-e2e-ci-workflow.md` | Add (this file) | Committed with Task 1 |

`docs/superpowers/specs/2026-05-19-stitch-screens/index.md` is **not** touched. This is CI infrastructure with no screen rows, so step A6 is a no-op (Task 3, Step 1).

---

### Task 1: `e2e.yml` and its structural test

**Files:**
- Modify: `app/pubspec.yaml` (`dev_dependencies`, after `build_runner: ^2.4.15`)
- Create: `app/test/tool/e2e_workflow_test.dart`
- Create: `.github/workflows/e2e.yml`

**Interfaces:**
- Consumes: `scripts/e2e/run.sh <web|android|goldens>` (exit 0 pass, 1 suite failed, 2 usage, 3 environment). It writes `build/e2e/<UTC ts>/…` at the repo root and reuses an already running stack and emulator.
- Produces: job ids `goldens`, `e2e-web`, `e2e-android`. Task 2 documents them and Task 3 observes them.

- [ ] **Step 1: Add the `yaml` dev dependency**

In `app/pubspec.yaml`, add `  yaml: ^3.1.4` on the line directly after `  build_runner: ^2.4.15`.

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter pub get`
Expected: `Got dependencies!`. `git -C <repo> diff --stat` shows only `app/pubspec.yaml` and `app/pubspec.lock`. The lock keeps `version: "3.1.4"`, and its `dependency:` changes to `"direct dev"`.

- [ ] **Step 2: Write the failing test**

Create `app/test/tool/e2e_workflow_test.dart`:

```dart
// Structural tests for .github/workflows/e2e.yml (issue #440). The workflow
// only runs on GitHub; these checks keep its contract from drifting: the
// triggers, the run-e2e label gate, the non-blocking jobs, the pins shared
// with ci.yml and the artifacts. They run in CI's blocking Test step.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yaml/yaml.dart';

const List<String> e2eJobs = <String>['goldens', 'e2e-web', 'e2e-android'];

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

    test('has exactly the goldens, e2e-web and e2e-android jobs', () {
      expect((e2e['jobs'] as YamlMap).keys.toSet(), e2eJobs.toSet());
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
}
```

- [ ] **Step 3: Run the test to verify it fails**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/tool/e2e_workflow_test.dart`
Expected: FAIL. Every test errors in `setUpAll` with `PathNotFoundException` for `../.github/workflows/e2e.yml`.

- [ ] **Step 4: Create `.github/workflows/e2e.yml`**

This is the exact content. Most of it is pinned by the test, and the rest (the KVM snippet, comments, emulator options) is load-bearing:

```yaml
name: E2E

# Non-blocking E2E + goldens (issue #440, epic #425). Each job runs the
# one-command runner (scripts/e2e/run.sh, #431) on a throwaway runner. Every
# job is continue-on-error and none is a required check; promoting them to
# blocking is a separate maintainer decision after >= 2 weeks of green
# nightlies. Docs: docs/testing/e2e-ci.md

on:
  workflow_dispatch:
  schedule:
    # Nightly, 02:30 UTC (on master).
    - cron: '30 2 * * *'
  pull_request:
    branches: [master]
    # Jobs run only while the PR carries the `run-e2e` label (see each `if`).
    types: [labeled, synchronize, reopened]

permissions:
  contents: read

# A new push to a labelled PR cancels its running E2E run. A `labeled` event
# for any OTHER label (the pipeline adds and removes labels all the time) gets
# a group of its own, so it never cancels a running E2E run; its jobs are
# skipped by the `if` gate.
concurrency:
  group: e2e-${{ github.ref }}-${{ (github.event.action == 'labeled' && github.event.label.name != 'run-e2e') && github.run_id || 'run' }}
  cancel-in-progress: ${{ github.event_name == 'pull_request' }}

jobs:
  goldens:
    name: Goldens (non-blocking)
    if: >-
      github.event_name != 'pull_request' ||
      (github.event.action == 'labeled' && github.event.label.name == 'run-e2e') ||
      (github.event.action != 'labeled' && contains(github.event.pull_request.labels.*.name, 'run-e2e'))
    runs-on: ubuntu-latest
    continue-on-error: true
    timeout-minutes: 20
    steps:
      - name: Checkout
        uses: actions/checkout@v4

      - name: Set up Flutter 3.47.7
        uses: subosito/flutter-action@v2
        with:
          flutter-version: 3.47.7
          channel: stable
          cache: true

      - name: Cache pub
        uses: actions/cache@v4
        with:
          path: ~/.pub-cache
          key: pub-${{ hashFiles('app/pubspec.lock') }}
          restore-keys: pub-

      - name: Install dependencies
        working-directory: app
        run: flutter pub get

      # flutter test --tags golden. Diff images of a failing golden land in
      # build/e2e/<ts>/goldens/failures/ (docs/testing/goldens.md).
      - name: Goldens
        run: scripts/e2e/run.sh goldens

      - name: Upload artifacts
        if: always()
        uses: actions/upload-artifact@v4
        with:
          name: goldens-${{ github.run_id }}-${{ github.run_attempt }}
          path: build/e2e/
          if-no-files-found: warn
          retention-days: 14

  e2e-web:
    name: E2E web (non-blocking)
    if: >-
      github.event_name != 'pull_request' ||
      (github.event.action == 'labeled' && github.event.label.name == 'run-e2e') ||
      (github.event.action != 'labeled' && contains(github.event.pull_request.labels.*.name, 'run-e2e'))
    runs-on: ubuntu-latest
    continue-on-error: true
    timeout-minutes: 45
    steps:
      # (Checkout, Set up Flutter 3.47.7, Cache pub, Install dependencies:
      #  identical to the goldens job; write them out in full.)

      - name: Set up Supabase CLI 2.121.0
        uses: supabase/setup-cli@v3
        with:
          version: 2.121.0

      # Only what the app uses: Postgres, Kong, GoTrue (anonymous sign-in),
      # PostgREST and Storage (product photos). The runner's own
      # `supabase start` is then a no-op, and it resets and seeds this stack
      # (its "already running" WARNING is expected here).
      - name: Start Supabase (app services only)
        run: supabase start -x studio,mailpit,logflare,vector,imgproxy,edge-runtime,supavisor,postgres-meta,realtime

      # Chrome and a matching chromedriver are preinstalled on ubuntu-latest;
      # run.sh finds them (PATH / $CHROMEWEBDRIVER) and checks their versions.
      - name: E2E web
        run: scripts/e2e/run.sh web

      - name: Upload artifacts
        if: always()
        uses: actions/upload-artifact@v4
        with:
          name: e2e-web-${{ github.run_id }}-${{ github.run_attempt }}
          path: build/e2e/
          if-no-files-found: warn
          retention-days: 14

  e2e-android:
    name: E2E Android (non-blocking)
    if: >-
      github.event_name != 'pull_request' ||
      (github.event.action == 'labeled' && github.event.label.name == 'run-e2e') ||
      (github.event.action != 'labeled' && contains(github.event.pull_request.labels.*.name, 'run-e2e'))
    runs-on: ubuntu-latest
    continue-on-error: true
    timeout-minutes: 60
    steps:
      - name: Checkout
        uses: actions/checkout@v4

      - name: Set up Java 17 (Temurin)
        uses: actions/setup-java@v4
        with:
          distribution: temurin
          java-version: '17'

      # (Set up Flutter 3.47.7 and Cache pub: identical to the goldens job.)

      - name: Cache Gradle
        uses: actions/cache@v4
        with:
          path: |
            ~/.gradle/caches
            ~/.gradle/wrapper
          key: gradle-${{ runner.os }}-${{ hashFiles('app/android/**/*.gradle*', 'app/android/gradle/wrapper/gradle-wrapper.properties') }}
          restore-keys: |
            gradle-${{ runner.os }}-

      # (Install dependencies: identical to the goldens job.)

      - name: Enable KVM
        run: |
          echo 'KERNEL=="kvm", GROUP="kvm", MODE="0666", OPTIONS+="static_node=kvm"' | sudo tee /etc/udev/rules.d/99-kvm4all.rules
          sudo udevadm control --reload-rules
          sudo udevadm trigger --name-match=kvm
          # Fail fast: without KVM the x86_64 emulator never boots in time.
          [ -r /dev/kvm ] && [ -w /dev/kvm ]

      # (Set up Supabase CLI 2.121.0 and Start Supabase (app services only):
      #  identical to e2e-web, same exclude list.)

      # Matches the local `pixel` AVD: API 37.0, google_apis, x86_64, Pixel 7.
      - name: Cache AVD snapshot
        uses: actions/cache@v4
        id: avd-cache
        with:
          path: |
            ~/.android/avd/*
            ~/.android/adb*
          key: avd-37.0-google_apis-x86_64-pixel_7-v1

      - name: Create AVD snapshot
        if: steps.avd-cache.outputs.cache-hit != 'true'
        uses: reactivecircus/android-emulator-runner@v2
        with:
          api-level: '37.0'
          target: google_apis
          arch: x86_64
          profile: pixel_7
          ram-size: 3072M
          force-avd-creation: false
          emulator-options: -no-window -gpu swiftshader_indirect -noaudio -no-boot-anim -camera-back none
          disable-animations: false
          script: echo "Generated AVD snapshot for caching."

      # run.sh reuses the running emulator-5554, adds `adb reverse` for the
      # stack's API port, resets + seeds Supabase and runs every suite.
      - name: E2E Android
        uses: reactivecircus/android-emulator-runner@v2
        with:
          api-level: '37.0'
          target: google_apis
          arch: x86_64
          profile: pixel_7
          ram-size: 3072M
          force-avd-creation: false
          emulator-options: -no-snapshot-save -no-window -gpu swiftshader_indirect -noaudio -no-boot-anim -camera-back none
          disable-animations: true
          script: scripts/e2e/run.sh android

      - name: Upload artifacts
        if: always()
        uses: actions/upload-artifact@v4
        with:
          name: e2e-android-${{ github.run_id }}-${{ github.run_attempt }}
          path: build/e2e/
          if-no-files-found: warn
          retention-days: 14
```

The `# (… identical …)` comments above are shorthand in this plan only. In the file, write those steps out in full, with the same names and content as in the `goldens` job (and, for Supabase, as in `e2e-web`). The final file contains no such comments. Step order in `e2e-android`: Checkout, Java, Flutter, Cache pub, Cache Gradle, Install dependencies, Enable KVM, Set up Supabase CLI, Start Supabase, Cache AVD snapshot, Create AVD snapshot, E2E Android, Upload artifacts.

- [ ] **Step 5: Run the test to verify it passes**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/tool/e2e_workflow_test.dart`
Expected: `All tests passed!` (14 tests).

- [ ] **Step 6: Lint the workflow with actionlint (includes shellcheck of `run:` blocks)**

Run: `docker run --rm -v <repo>:/repo --workdir /repo rhysd/actionlint:1.7.12 -color .github/workflows/e2e.yml`
Expected: no output, exit 0. Fix every finding in `e2e.yml`, re-run Step 5, then re-run this step. Docker here touches only the actionlint container, never the Supabase stack. If Docker cannot pull the image, say so in the PR and rely on Step 5 plus the live run in Task 3.

- [ ] **Step 7: Commit (with this plan file)**

Run each command separately:
`git -C <repo> add .github/workflows/e2e.yml app/test/tool/e2e_workflow_test.dart app/pubspec.yaml app/pubspec.lock docs/superpowers/plans/2026-12-11-issue-440-e2e-ci-workflow.md`
`git -C <repo> commit -m "ci(e2e): non-blocking E2E + goldens workflow (#440)" -m "Nightly, workflow_dispatch and run-e2e-labelled PRs; goldens, e2e-web and e2e-android jobs run scripts/e2e/run.sh with continue-on-error. Structural test pins the triggers, label gate, ci.yml pins and artifacts." -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

---

### Task 2: Documentation

**Files:**
- Create: `docs/testing/e2e-ci.md`
- Modify: `docs/testing/e2e-runner.md` (insert after the line `Running web E2E inside the container is follow-up #489.`)
- Modify: `docs/testing/goldens.md` (replace the body of `## CI`)

**Interfaces:**
- Consumes: job ids, triggers, pins, artifact names and the exclude list from Task 1.
- Produces: `docs/testing/e2e-ci.md` with a `## Runtime and cost` section. Task 3 fills its table with measured numbers.

- [ ] **Step 1: Create `docs/testing/e2e-ci.md`**

Use the repo's doc style: short sentences, tables, no emoji, `<repo>`-free relative links. Sections and the facts each one must state:

1. `# E2E and goldens in GitHub Actions (issue #440)`. Part of epic #425. `.github/workflows/e2e.yml` runs the one-command runner ([e2e-runner.md](e2e-runner.md)) on `ubuntu-latest`. **Non-blocking:** every job has `continue-on-error: true`. None is a required check, so the merge gate is still the three `CI` jobs.
2. `## When it runs`: a table:
   - Nightly: 02:30 UTC on `master`.
   - Manual: Actions → E2E → Run workflow, or `gh workflow run e2e.yml --repo Maortz/allergy-detector --ref <branch>`. This works only once the workflow exists on `master`.
   - PR: add the `run-e2e` label. Every later push re-runs it, and a newer push cancels the running run. Remove the label to stop.

   Below the table: other label changes never start or cancel a run (concurrency group + `if` gate). Also: GitHub disables scheduled workflows on public repos after 60 days without repository activity.
3. `## Jobs`: a table of the job, what it does and its timeout:
   - `goldens`: `scripts/e2e/run.sh goldens`, no backend, 20 min.
   - `e2e-web`: Supabase CLI 2.121.0 → `supabase start -x …` → `scripts/e2e/run.sh web` on the preinstalled Chrome + chromedriver, 45 min.
   - `e2e-android`: KVM → Supabase → cached AVD snapshot (API 37.0 `google_apis` x86_64 `pixel_7`, 3 GB, matching the local `pixel` AVD) → `reactivecircus/android-emulator-runner` → `scripts/e2e/run.sh android` (reuses `emulator-5554` and adds the `adb reverse`), 60 min.

   Add one line: the pins match `ci.yml` (Flutter 3.47.7; Temurin 17 and the Gradle cache in `e2e-android`; the same pub key), and `app/test/tool/e2e_workflow_test.dart` fails CI's blocking Test step if they drift.
4. `## Supabase services`: show the exact `-x` list. Name what stays (Postgres, Kong, GoTrue, PostgREST, Storage) and why. If a suite starts to use Realtime or Edge Functions, remove `realtime` / `edge-runtime` from the list in **both** jobs and in the test's `excludedSupabaseServices`. The stack is ephemeral, so the runner's "already running … db reset will wipe" `WARNING` is expected.
5. `## Artifacts`: each job uploads `build/e2e/` as `<job>-<run id>-<attempt>`, kept 14 days, even after a failed step. Contents: `backend.log`, `summary.txt`, `flutter_drive.log` per suite, screenshots, `logcat.txt`, `goldens/results.json` and `goldens/failures/` diff images. Once #439 lands, it also has `report.html` (the same run directory; no workflow change). Download with `gh run download <run id> --repo Maortz/allergy-detector`.
6. `## Runtime and cost`: the repository is public, so standard GitHub-hosted runner minutes are free. Add a table `| Job | Cold cache (min) | Warm cache (min) |` with rows `goldens`, `e2e-web`, `e2e-android`, `Total (Linux runner minutes)`. Task 3 fills it with measured values. Also give the measuring commands: `gh run view <run id> --repo Maortz/allergy-detector --json jobs` and `gh api repos/Maortz/allergy-detector/actions/runs/<run id>/timing`. Until Task 3, leave the table cells as `—` (the only allowed interim value; Task 3 Step 9 replaces every one).
7. `## Promotion to blocking`: this is a separate maintainer decision after at least two weeks of green nightlies. It would mean removing `continue-on-error` from the job, adding its check name to merge-verdict's required checks (`.claude/skills/merge-verdict/SKILL.md`), and possibly moving it into `ci.yml`. It is not part of #440.
8. `## Troubleshooting`: a table of symptom → fix:
   - `[ -r /dev/kvm ] && [ -w /dev/kvm ]` fails → no KVM on the runner image; re-run, and report if it persists.
   - `Chrome … and chromedriver … have different major versions` → runner image drift; pin Chrome with `browser-actions/setup-chrome` and set `CHROME_EXECUTABLE` / `CHROMEDRIVER`.
   - `backend setup failed` → read `backend.log` in the artifact.
   - an AVD snapshot that stops booting → bump the `-v1` suffix of the AVD cache key.

- [ ] **Step 2: Link it from `e2e-runner.md`**

Insert after the line `Running web E2E inside the container is follow-up #489.` (one blank line before and after):

```markdown
## CI

`.github/workflows/e2e.yml` (#440) runs the `goldens`, `web` and `android` targets on GitHub Actions, non-blocking: nightly, on demand, and on PRs with the `run-e2e` label. See [e2e-ci.md](e2e-ci.md).
```

- [ ] **Step 3: Update `goldens.md` `## CI`**

Replace the three lines under `## CI` (from "Goldens are excluded from the blocking `Test` step" to "with the same pinned Flutter.") with:

```markdown
Goldens are excluded from the blocking `Test` step in `.github/workflows/ci.yml`
via `--exclude-tags golden`. They run in the non-blocking `goldens` job of
`.github/workflows/e2e.yml` (#440): nightly, on demand, and on PRs with the
`run-e2e` label, on `ubuntu-latest` with the same pinned Flutter. Every run
uploads `build/e2e/`, including the diff images (`goldens/failures/`) of a
failing golden. See [e2e-ci.md](e2e-ci.md).
```

Do not touch any other line of `goldens.md` (PR #491 edits line 8).

- [ ] **Step 4: Check for local paths**

Run: `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs .github app/test/tool`
Expected: no output.

- [ ] **Step 5: Commit**

`git -C <repo> add docs/testing/e2e-ci.md docs/testing/e2e-runner.md docs/testing/goldens.md`
`git -C <repo> commit -m "docs(e2e): document the non-blocking E2E workflow (#440)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

---

### Task 3: Verify, label, PR, live run and runtime report (A6–A8)

**Files:**
- Modify (only if the live run shows a workflow-level defect): `.github/workflows/e2e.yml`, `app/test/tool/e2e_workflow_test.dart`, `docs/testing/e2e-ci.md`
- Modify: `docs/testing/e2e-ci.md` (`## Runtime and cost` table)

**Interfaces:**
- Consumes: everything above.
- Produces: an open PR `Closes #440` with measured runtime, and the `run-e2e` label in the repository.

- [ ] **Step 1: Local verification, one command at a time**

1. `env -C <repo>/app $HOME/development/flutter/bin/flutter pub get` → `Got dependencies!`
2. `env -C <repo>/app $HOME/development/flutter/bin/flutter analyze lib test` → `No issues found!`
3. `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/tool` → `All tests passed!` (includes `e2e_workflow_test.dart` and the untouched `e2e_runner_script_test.dart`)
4. `env -C <repo>/app $HOME/development/flutter/bin/flutter test --exclude-tags golden` → `All tests passed!` (record the `+N ~M` count; existing skips are fine)
5. `docker run --rm -v <repo>:/repo --workdir /repo rhysd/actionlint:1.7.12 -color .github/workflows/e2e.yml` → no output

A6: no screen rows are affected (CI only). `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` stays unchanged. Say so in the PR.

- [ ] **Step 2: A7 drift check**

`git -C <repo> fetch origin`
`git -C <repo> log origin/master..HEAD --oneline`
Expected: exactly the commits from Tasks 1–2. If any other commit is visible, **STOP**: release the claim (Task 4, Step 2) and report `STOPPED foreign commits on branch`.

- [ ] **Step 3: Create the `run-e2e` label (idempotent)**

`gh label list --repo Maortz/allergy-detector --search run-e2e`
Only if the output has no `run-e2e` line:
`gh label create run-e2e --repo Maortz/allergy-detector --color 1D76DB --description "Run the non-blocking E2E + goldens workflow (e2e.yml) on this PR"`

- [ ] **Step 4: Re-run the shared-file conflict check**

`gh pr list --repo Maortz/allergy-detector --state open --json number --jq '.[].number'`
Then, for each number other than this PR, run `gh pr diff <n> --repo Maortz/allergy-detector --name-only` (one call per PR). If a new PR touches `.github/workflows/e2e.yml`, `docs/testing/e2e-ci.md`, `app/test/tool/e2e_workflow_test.dart` or `app/pubspec.yaml`, list it under **Overlaps** in the PR body.

- [ ] **Step 5: Push and open the PR**

`git -C <repo> push -u origin agent/issue-440-e2e-ci-workflow`

Write the body to a scratch file outside the repo (the session scratchpad directory), then:
`gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-440-e2e-ci-workflow --title "[ci] Non-blocking E2E + goldens workflow (#440)" --body-file <scratch>/pr-440.md`

Body sections:
- `Closes #440`
- **Summary**: the workflow, triggers, label gate and concurrency, the three jobs, artifacts, docs, and the structural test plus the `yaml` dev dependency.
- **Decisions**:
  - goldens as a job here per #436, with `ci.yml` untouched;
  - pre-started Supabase with only the app's services;
  - the API 37.0 / `pixel_7` AVD matches the local `pixel` AVD;
  - Java/Gradle only in `e2e-android`;
  - other label events never cancel a run;
  - the repository is public, so minutes are free.
- **Spec tracker**: "No screen rows affected; `index.md` unchanged."
- **Verification**: the exact results of Step 1, items 1–5.
- **Live run / runtime**: write "in progress" for now; Step 9 replaces it.
- **Dependency on #491**: `report.html` is uploaded automatically once #491 merges (same `build/e2e/<ts>/` directory). Until then the artifact has no report.
- **Overlaps**: #491 (separate hunks in `e2e-runner.md` and `goldens.md`) and #396 (none, since `ci.yml` is not touched).
- The last line, exactly: `🤖 Generated with [Claude Code](https://claude.com/claude-code)`

- [ ] **Step 6: Trigger the workflow with the label**

`workflow_dispatch` cannot run a workflow that is not yet on `master`, so use the PR label:
`gh pr edit <pr number> --repo Maortz/allergy-detector --add-label run-e2e`
Then find the run (wait ~30 s if it is empty, using the Monitor tool, not `sleep`):
`gh run list --repo Maortz/allergy-detector --workflow e2e.yml --branch agent/issue-440-e2e-ci-workflow --limit 5`
Pick the newest run whose event is `pull_request`.

- [ ] **Step 7: Wait for the run without blocking**

Run in the background (`run_in_background: true`):
`gh run watch <run id> --repo Maortz/allergy-detector --interval 60`
Wait for its completion notification. Do not poll in a loop.

- [ ] **Step 8: Collect results and timings**

`gh run view <run id> --repo Maortz/allergy-detector --json jobs --jq '.jobs[] | [.name, .conclusion, .startedAt, .completedAt] | @tsv'`
`gh api repos/Maortz/allergy-detector/actions/runs/<run id>/timing`
For each job, compute the duration in minutes (rounded up, as GitHub bills Linux minutes) from startedAt/completedAt.

For any job that is not `success`:
`gh run view <run id> --repo Maortz/allergy-detector --log-failed | tail -n 200`
Classify the failure:
- **Workflow-level defect** (setup-cli install, `supabase start` / an excluded service that `db reset` needs, sdkmanager package not found for `android-37.0`, AVD creation, chromedriver resolution, artifact upload). Fix it in `e2e.yml`, update the matching test assertion and `e2e-ci.md`, re-run Task 1 Steps 5–6, commit (`ci(e2e): <fix> (#440)` + footer), then `git -C <repo> push`. The push re-triggers the run (synchronize + label). Return to Step 6 to find the new run. At most **3** fix rounds. Known fallbacks:
  - a service is required → remove it from both `-x` lists and from `excludedSupabaseServices`;
  - `2.121.0` is not installable → use the nearest installable `2.121.x`, and pin the test to it;
  - no `android-37.0` `google_apis` x86_64 image on the stable channel → use `api-level: '36'` and the AVD cache key `avd-36-google_apis-x86_64-pixel_7-v1`, then state the divergence from the local AVD in the PR and `e2e-ci.md`;
  - no KVM → do not work around it; report it.
- **Suite failure inside `flutter drive`** (the app or the test itself; `summary.txt` has `FAIL …`). Out of scope. Record the `PASS|FAIL` lines in the PR under "Known E2E failures". Do not edit suites or `scripts/e2e/*`.
- **A defect that needs `scripts/e2e/*` changes.** Do not change them (PR #491 overlap). Record it in the PR and in the issue comment (Task 4) as a follow-up.

If the first run was a cold cache (the `Create AVD snapshot` step ran) and it finished, re-run once for warm-cache numbers:
`gh run rerun <run id> --repo Maortz/allergy-detector`
Then repeat Steps 7–8 for that attempt (`gh run view <run id> --attempt 2 …`).

If the run cannot be triggered or observed at all, write an **estimate** and label it as one: goldens ≈ 4 min, e2e-web ≈ 15 min, e2e-android ≈ 30 min cold / 20 min warm, ≈ 50 Linux minutes per run.

- [ ] **Step 9: Record runtime in the doc and the PR**

Replace every `—` in the `## Runtime and cost` table of `docs/testing/e2e-ci.md` with the measured minutes, or with the labelled estimate, and add the date and run id(s) under the table. Commit (`docs(e2e): record measured E2E runtime (#440)` + footer) and run `git -C <repo> push`.

This push triggers another E2E run, because the label is still on. That is fine. Leave the label on the PR, since it documents how to run E2E.

Rewrite the PR body's **Live run / runtime** section with:
- the run URL(s);
- per-job conclusion and minutes, cold and warm;
- the total equivalent Linux minutes per run, and per month for nightly runs (×30);
- "public repo, standard runners: $0";
- any Known E2E failures.

Then: `gh pr edit <pr number> --repo Maortz/allergy-detector --body-file <scratch>/pr-440.md`

---

### Task 4: A9: report on the issue and release the claim

- [ ] **Step 1: Comment on the issue**

`gh issue comment 440 --repo Maortz/allergy-detector --body "Implementation PR: <pr url> — .github/workflows/e2e.yml (goldens, e2e-web, e2e-android; non-blocking; nightly / workflow_dispatch / run-e2e label). Measured runtime: <one line>. Follow-ups: <none | list>."`

- [ ] **Step 2: Release the claim**

`gh issue edit 440 --repo Maortz/allergy-detector --remove-label agent-in-progress`

- [ ] **Step 3: Final state**

`git -C <repo> status --short --branch` shows the branch tracking `origin/agent/issue-440-e2e-ci-workflow` with nothing to commit (`.claude/jobs/` stays untracked and is not added).
