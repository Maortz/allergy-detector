# Android release build works on master (#635) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking. In the issue-implementer pipeline the execution agent runs it inline with superpowers:executing-plans and spawns no sub-agents.

**Goal:** `android-build.yml` builds a working, backend-configured release APK from the current code, and that APK passes an emulator smoke test (onboarding, scan screen, search).

**Architecture:** Fix the two build failures that CI probes found on master (an unpinned Flutter SDK that needs a newer Gradle, and a 1g Gradle heap that stalls R8). Move the workflow's build logic into a tested shell script that validates its inputs and passes the Supabase URL and publishable key as `--dart-define`s, because a release APK built without them cannot reach any backend. Declare `INTERNET` in the main manifest instead of relying on a transitive dependency. Verify the release build only in CI (a `workflow_dispatch` run on the branch), never locally.

**Tech Stack:** GitHub Actions, bash, Gradle (AGP 9.0.1, Gradle 9.1.0), Flutter 3.47.7, Dart tests with `package:yaml`, adb, aapt2.

**Spec:** issue #635 and the maintainer's scoping comment on it (2026-12-25): *"Scope: Android only. Run `android-build.yml` on master in Release. Fix whatever fails. Install that release build on an emulator and do the smoke test: onboarding, scan screen, search. Signing with the real key is #633 and not part of this issue. Ignore the iOS criteria in the description."* The workflow's consumer contract is in `docs/superpowers/specs/2026-06-21-android-builder-design.md` (inputs `build_id`, `build_type`, `flutter_version`; artifact `apk`).

**Branch:** `agent/issue-635-android-release-build` already exists (A3 done by the planning agent). Execution starts at Task 1. Commit this plan file together with the change.

## What the planning agent already found (CI evidence)

| Run | Ref / inputs | Result |
|---|---|---|
| 51685543293 | master, `build_type=release`, `flutter_version` empty | **Failed** in 2 min. Empty means latest stable (3.50.4), which requires Gradle 9.3.1; the wrapper pins 9.1.0: `Your project's Gradle version (9.1.0) is lower than Flutter's minimum supported version of 9.3.1`. |
| 51685922278 | master, `build_type=release`, `flutter_version=3.47.7` | **Cancelled** by the 30-minute job timeout. No output for 25 minutes after `Running Gradle task 'assembleRelease'`: R8 stalled with `org.gradle.jvmargs=-Xmx1g ... -XX:+UseSerialGC`. ci.yml builds only a debug APK, which does not run R8, so CI never caught this. |
| 51689992371 | throwaway branch (now deleted) = master + `-Xmx3g -XX:MaxMetaspaceSize=1g -XX:+HeapDumpOnOutOfMemoryError` + `kotlin.daemon.jvmargs=-Xmx1g`, `flutter_version=3.47.7` | **Success**, Build APK step under 3 min. `aapt2 dump permissions` on the APK lists `android.permission.INTERNET`, but only because a dependency merges it in. `src/main/AndroidManifest.xml` does not declare it (only the debug and profile manifests do). |

The 1g heap came from 3dc3958 (June 2026), which was tuned for a 1.7 GB container that no longer exists. The Docker dev container has no memory limit, and GitHub's `ubuntu-latest` runners have at least 7 GB. The maintainer's standing note says Android Gradle heap is pinned at 3G and that 3G is a safe floor on the 28 GB dev host, not a hard cap. CI uses JDK 17.

The hosted Supabase project (ref in the git-ignored `<repo>/supabase/.temp/project-ref`) already holds 8 allergens and 3 demo products (barcodes `72900001` to `72900003`; one is named `חטיף בוטנים`). This is enough for the smoke test. A release build blocks cleartext HTTP, so the local `http://` stack cannot serve a release APK.

## Global Constraints

- **Never run a release build locally**: no `flutter build apk --release`, `flutter build appbundle`, `flutter build web --release`, `./gradlew assembleRelease`, or a script that wraps one. The release build is verified only through `android-build.yml` dispatched on the branch (Task 5). `flutter build apk --debug` is allowed.
- Run one shell command per tool call. Never chain with `&&`. Run `flutter`/`dart` from `<repo>/app` (use `env -C <repo>/app flutter ...` or check the CWD first).
- Pin Flutter to **3.47.7**, the same pin as ci.yml's `build` job. Use JDK **17** (Temurin).
- `org.gradle.jvmargs` heap is **at least 3g**. `kotlin.daemon.jvmargs=-Xmx1g`, so the Kotlin daemon does not inherit 3g as a second large JVM on a 7 GB runner.
- Keep the android-builder contract: inputs `build_id` (required), `build_type` (default `debug`), `flutter_version`; artifact name `apk`, path `app/build/dist/*.apk`, `if-no-files-found: error`, retention 7 days.
- Release signing stays on the debug key. That is #633, and the application ID `com.example.app` is #631. Do not touch either.
- Only the publishable (anon) Supabase key may ever be baked into an APK. Never commit the key or the hosted project ref. Never echo the key in logs.
- Do not edit `.github/workflows/ci.yml`: open PRs #664 and #396 both change it.
- In every committed or published text, write `<repo>` for the repository root and never an absolute local path. Before pushing, `git grep -n --untracked -e "/hom[e]/" -- docs` must print nothing.
- Staff-level standards: no `${{ }}` expressions inside `run:` scripts (pass them through `env:`, which prevents script injection); fail fast with a clear message on bad input; scripts are executable with `set -euo pipefail`; tests run the real script against a stub `flutter`, in the same style as `app/test/tool/e2e_nightly_report_test.dart`.

## Review Focus

1. **Someone pastes the service-role or secret key into `supabase_key`.** It would ship inside an APK handed to testers. The script must refuse `sb_secret_…` keys and legacy JWTs whose payload has `"role":"service_role"`, and must not print the key. (Task 2, tests 9 and 10)
2. **A release is dispatched with no backend configured.** The current workflow would happily produce an APK that cannot load the allergen catalog. A release build must fail fast and name the inputs and repository variables to set. (Task 2, test 7)
3. **The release URL uses `http://`.** Release builds block cleartext, so the APK would show "no connection" on every launch. The script must reject non-`https://` URLs for release builds. (Task 2, test 8)
4. **`build_type` has a typo (`Release`, `profile`).** Today it silently builds debug. The script must reject anything other than `debug` or `release`. (Task 2, test 4)
5. **`build_id` contains `/`, `..` or spaces.** It is used as a filename, so the script must reject anything outside `[A-Za-z0-9._-]`. (Task 2, test 3)

---

## File Structure

| File | Action | Responsibility |
|---|---|---|
| `<repo>/scripts/ci/android-build-apk.sh` | Create (mode 755) | Validates env (`BUILD_ID`, `BUILD_TYPE`, `SUPABASE_URL`, `SUPABASE_KEY`), runs `flutter build apk`, copies the APK to `build/dist/<BUILD_ID>.apk`. Runs with CWD `app/`. |
| `<repo>/app/test/tool/android_build_apk_script_test.dart` | Create | Runs the real script against a stub `flutter` on `PATH`. |
| `<repo>/.github/workflows/android-build.yml` | Modify | Pins Flutter, adds the backend inputs, calls the script, moves the summary's expressions into `env:`. |
| `<repo>/app/test/tool/android_build_workflow_test.dart` | Create | Structural contract of `android-build.yml`, in the style of `e2e_workflow_test.dart`. |
| `<repo>/app/android/gradle.properties` | Modify | Gradle heap 3g, Kotlin daemon 1g. |
| `<repo>/app/android/app/src/main/AndroidManifest.xml` | Modify | Declares `android.permission.INTERNET`. |
| `<repo>/app/test/tool/android_release_config_test.dart` | Create | Pins the heap floor, the INTERNET permission, and no cleartext in the main manifest. |
| `<repo>/docs/testing/android-release-build.md` | Create | How to dispatch a release build, what it needs, and the smoke test. |

No screen changes (A6 is skipped, see Task 6). No open PR touches any of these files. Open PRs #664 and #396 touch only `ci.yml` and docs or skills, so the conflict risk is low.

---

### Task 1: Gradle heap and INTERNET permission (release-config guard test)

**Files:**
- Create: `<repo>/app/test/tool/android_release_config_test.dart`
- Modify: `<repo>/app/android/gradle.properties:1`
- Modify: `<repo>/app/android/app/src/main/AndroidManifest.xml:2`

**Interfaces:**
- Consumes: nothing.
- Produces: `gradle.properties` line 1 `org.gradle.jvmargs=-Xmx3g -XX:MaxMetaspaceSize=1g -XX:+HeapDumpOnOutOfMemoryError`, then a new line 2 `kotlin.daemon.jvmargs=-Xmx1g`. Keep every other line unchanged. Drop `-XX:+UseSerialGC`: it was only for the 1.7 GB container, and the default G1 suits R8.

- [ ] **Step 1: Write the failing test** `app/test/tool/android_release_config_test.dart`. Start the file with a comment explaining why (R8 stalled at 1g on CI, see #635; release builds must reach Supabase over HTTPS only). The test reads files relative to `app/` (`android/gradle.properties`, `android/app/src/main/AndroidManifest.xml`) and contains:

```dart
int heapMiB(String jvmArgs) {
  final m = RegExp(r'-Xmx(\d+)([gGmM])').firstMatch(jvmArgs)!;
  final n = int.parse(m.group(1)!);
  return m.group(2)!.toLowerCase() == 'g' ? n * 1024 : n;
}

String property(String file, String key) => File(file)
    .readAsLinesSync()
    .firstWhere((l) => l.startsWith('$key='))
    .substring(key.length + 1);

test('the Gradle daemon heap is at least 3g (R8 stalled at 1g on CI, #635)', () {
  expect(heapMiB(property('android/gradle.properties', 'org.gradle.jvmargs')),
      greaterThanOrEqualTo(3 * 1024));
});
test('the Kotlin daemon has its own 1g heap instead of inheriting Gradle\'s', () {
  expect(property('android/gradle.properties', 'kotlin.daemon.jvmargs'), '-Xmx1g');
});
test('the main manifest declares INTERNET (not only through a dependency)', () {
  expect(File('android/app/src/main/AndroidManifest.xml').readAsStringSync(),
      contains('<uses-permission android:name="android.permission.INTERNET" />'));
});
test('the main manifest never allows cleartext (debug-only config, #427)', () {
  final m = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
  expect(m, isNot(contains('usesCleartextTraffic')));
  expect(m, isNot(contains('networkSecurityConfig')));
});
```

- [ ] **Step 2: Run it and confirm it fails.** Run `flutter test test/tool/android_release_config_test.dart` from `<repo>/app`. Expected: the heap, Kotlin-daemon and INTERNET tests FAIL (heap 1024 < 3072; `kotlin.daemon.jvmargs` missing, so `firstWhere` throws a StateError; INTERNET missing). The cleartext test PASSES.

- [ ] **Step 3: Implement.** Make the `gradle.properties` edit exactly as in Interfaces. In `AndroidManifest.xml`, insert `<uses-permission android:name="android.permission.INTERNET" />` as the first `uses-permission` (above CAMERA), preceded by the one-line comment `<!-- Supabase API; declared here so release builds never depend on a plugin merging it in (#635). -->`.

- [ ] **Step 4: Run it and confirm it passes.** Same command. Expected: 4 tests pass.

- [ ] **Step 5: Run a local debug build with the new heap** (allowed; this is **not** a release build). Run `flutter build apk --debug` from `<repo>/app`. Expected: `✓ Built build/app/outputs/flutter-apk/app-debug.apk`.

- [ ] **Step 6: Commit.**
```
git -C <repo> add app/android/gradle.properties app/android/app/src/main/AndroidManifest.xml app/test/tool/android_release_config_test.dart
git -C <repo> commit -m "fix(android): 3g Gradle heap so R8 finishes, declare INTERNET (#635)"
```
(Add the commit footer from A8 to every commit.)

---

### Task 2: `scripts/ci/android-build-apk.sh` (validated build entry point)

**Files:**
- Create: `<repo>/scripts/ci/android-build-apk.sh` (then `chmod +x`)
- Test: `<repo>/app/test/tool/android_build_apk_script_test.dart`

**Interfaces:**
- Consumes: nothing.
- Produces, for Task 3: an executable script run with CWD = `app/` as `../scripts/ci/android-build-apk.sh`, with no arguments. Contract:

| Env | Rule | On violation (exit **2**, message on stderr, `flutter` never called) |
|---|---|---|
| `BUILD_ID` | non-empty, matches `^[A-Za-z0-9._-]+$` | `android-build-apk: BUILD_ID is not set` / `android-build-apk: BUILD_ID may only contain letters, digits, '.', '_' and '-'` |
| `BUILD_TYPE` | exactly `debug` or `release` | `android-build-apk: BUILD_TYPE must be debug or release, got '<value>'` |
| `SUPABASE_URL`, `SUPABASE_KEY` | both set, or both empty | `android-build-apk: set both SUPABASE_URL and SUPABASE_KEY, or neither` |
| release + both empty | not allowed | `android-build-apk: a release build needs SUPABASE_URL and SUPABASE_KEY (workflow inputs supabase_url/supabase_key, or repository variables SUPABASE_URL/SUPABASE_KEY)` |
| release + URL not `https://…` | not allowed | `android-build-apk: a release build needs an https:// SUPABASE_URL (release builds block cleartext HTTP), got '<url>'` |
| key starts with `sb_secret_`, or a JWT whose payload (2nd `.` segment, base64url) contains `"role":"service_role"` (allow spaces around `:`) | refused for any build type | `android-build-apk: SUPABASE_KEY is a secret/service-role key; pass the publishable (anon) key` (the key itself is never printed) |

On success it runs `flutter build apk --<type>`, adding `--dart-define=SUPABASE_URL=<url>` and `--dart-define=SUPABASE_KEY=<key>` (in that order) when both are set. It then copies `build/app/outputs/flutter-apk/app-<type>.apk` to `build/dist/<BUILD_ID>.apk` (`mkdir -p build/dist`) and prints `APK: build/dist/<BUILD_ID>.apk (<du -h size>)` on stdout. It uses `set -euo pipefail`, so a `flutter` failure propagates its non-zero exit and no dist file is written. For the JWT check, pad the base64url segment to a multiple of 4 and decode it with `base64 -d 2>/dev/null`. A segment that does not decode counts as "not service_role". Treat unset variables as empty (`${VAR:-}`).

- [ ] **Step 1: Write the failing test** `app/test/tool/android_build_apk_script_test.dart`. Start the file with the same kind of header comment as `e2e_nightly_report_test.dart`: it runs the REAL script with a stub `flutter` first on PATH, so no build ever runs. Scaffolding:

```dart
final String scriptPath = File('../scripts/ci/android-build-apk.sh').absolute.path;
const String publishable = 'sb_publishable_TESTONLY';
const String url = 'https://example-ref.supabase.co';

String jwt(Map<String, Object?> payload) {
  String seg(Object o) => base64Url.encode(utf8.encode(jsonEncode(o))).replaceAll('=', '');
  return '${seg({'alg': 'HS256', 'typ': 'JWT'})}.${seg(payload)}.sig';
}
```

Create a temp dir per test (`Directory.systemTemp.createTempSync('android_build_apk_test')`, deleted in `tearDown`) with `stubs/flutter` (chmod +x) that writes its args one per line and fakes the APK:

```bash
#!/bin/bash
printf '%s\n' "$@" > "$STUB_STATE/flutter.args"
[ "${STUB_FLUTTER_EXIT:-0}" = 0 ] || exit "$STUB_FLUTTER_EXIT"
mkdir -p build/app/outputs/flutter-apk
printf 'apk' > "build/app/outputs/flutter-apk/app-${3#--}.apk"
```

Validation order in the script, which the tests rely on: `BUILD_ID`, `BUILD_TYPE`, the URL/key pair, the secret-key refusal, then the release-only rules. Tests 9, 10, 12, 11 and 13 set `SUPABASE_URL: url`, so only the key is under test. `run(Map<String,String> env)` = `Process.run('/bin/bash', [scriptPath], workingDirectory: <tmp>/app (created), includeParentEnvironment: false, environment: {'PATH': '<stubs>:/usr/bin:/bin', 'STUB_STATE': <tmp>, ...env})`. `flutterArgs` reads `<tmp>/flutter.args` (or null if it is absent). Tests (exact assertions):

1. `is executable (the workflow runs it directly)`: `Process.runSync('test', ['-x', scriptPath]).exitCode == 0`.
2. `exits 2 when BUILD_ID is unset, before calling flutter`: env `{BUILD_TYPE: debug}` → exitCode 2, stderr contains `BUILD_ID is not set`, `flutterArgs == null`.
3. `rejects a BUILD_ID that is not a plain file name`: for each of `../x`, `a b`, `a/b`: exitCode 2, stderr contains `may only contain`, flutter not called.
4. `rejects any BUILD_TYPE other than debug or release`: for `Release`, `profile`, empty string: exitCode 2, stderr contains `must be debug or release`.
5. `debug without a backend builds a plain debug APK`: `{BUILD_ID: b1, BUILD_TYPE: debug}` → exit 0; `flutterArgs == ['build','apk','--debug']`; `<tmp>/app/build/dist/b1.apk` exists; stdout contains `APK: build/dist/b1.apk`.
6. `refuses only one of SUPABASE_URL / SUPABASE_KEY`: debug with only `SUPABASE_URL` → exit 2, `set both SUPABASE_URL and SUPABASE_KEY, or neither`. The same with only the key.
7. `a release without a backend fails fast and names the inputs`: `{BUILD_ID: r1, BUILD_TYPE: release}` → exit 2, stderr contains `supabase_url/supabase_key` and `repository variables`, flutter not called.
8. `a release refuses a cleartext URL`: `SUPABASE_URL: http://127.0.0.1:54321`, key publishable → exit 2, stderr contains `https://`.
9. `refuses an sb_secret_ key without printing it`: key `sb_secret_DONOTLEAK` (debug and release) → exit 2, stderr contains `publishable (anon) key`, stdout+stderr do not contain `DONOTLEAK`.
10. `refuses a legacy service_role JWT`: key `jwt({'role': 'service_role', 'iss': 'supabase'})` → exit 2. Also with payload JSON text `{"role" : "service_role"}` (build that segment by hand with spaces) → exit 2.
11. `a release with an https URL and a publishable key passes both dart-defines`: → exit 0, `flutterArgs == ['build','apk','--release','--dart-define=SUPABASE_URL=$url','--dart-define=SUPABASE_KEY=$publishable']`, `build/dist/r1.apk` exists, stdout does not contain `TESTONLY`.
12. `accepts a legacy anon JWT`: key `jwt({'role': 'anon'})`, release → exit 0.
13. `a flutter failure fails the script and writes no APK`: `STUB_FLUTTER_EXIT: '1'`, valid release env → exitCode != 0, `build/dist/r1.apk` does not exist.

- [ ] **Step 2: Run it and confirm it fails.** Run `flutter test test/tool/android_build_apk_script_test.dart` from `<repo>/app`. Expected: FAIL (the script does not exist: test 1 fails, and bash exits 127 for the others).

- [ ] **Step 3: Implement `<repo>/scripts/ci/android-build-apk.sh`** following the contract table. Add a header comment naming #635, the env contract and "run from app/". Then run `chmod +x <repo>/scripts/ci/android-build-apk.sh`. Check the git mode with `git -C <repo> ls-files -s scripts/ci/android-build-apk.sh` after `git add`: it must start `100755`.

- [ ] **Step 4: Run it and confirm it passes.** Same command. Expected: all 13 tests pass. If `shellcheck` is installed (check with `command -v shellcheck`), also run `shellcheck <repo>/scripts/ci/android-build-apk.sh` and expect no output.

- [ ] **Step 5: Commit.**
```
git -C <repo> add scripts/ci/android-build-apk.sh app/test/tool/android_build_apk_script_test.dart
git -C <repo> commit -m "feat(ci): validated Android APK build script with backend dart-defines (#635)"
```

---

### Task 3: `android-build.yml` uses the script, pins Flutter, takes a backend

**Files:**
- Modify: `<repo>/.github/workflows/android-build.yml`
- Test: `<repo>/app/test/tool/android_build_workflow_test.dart`

**Interfaces:**
- Consumes: Task 2's script contract (env `BUILD_ID`, `BUILD_TYPE`, `SUPABASE_URL`, `SUPABASE_KEY`; CWD `app/`).
- Produces, for Task 5 dispatches: the new optional inputs `supabase_url` and `supabase_key` (type string, required false, default `''`).

Target workflow changes (everything not listed stays as it is, including both cache steps and the 30-minute timeout, since the release build took under 3 minutes):
- `flutter_version` description: `'Flutter version (empty = 3.47.7, the version ci.yml pins)'`. Setup Flutter step: `flutter-version: ${{ inputs.flutter_version || '3.47.7' }}`.
- New inputs:
  - `supabase_url`: description `'Supabase API URL baked into the APK (https:// for release). Empty = repository variable SUPABASE_URL'`
  - `supabase_key`: description `'Supabase publishable (anon) key, never the service-role key. Empty = repository variable SUPABASE_KEY'`
- Build APK step: `run: ../scripts/ci/android-build-apk.sh`, with `env:` set to exactly:
  - `BUILD_ID: ${{ inputs.build_id }}`
  - `BUILD_TYPE: ${{ inputs.build_type }}`
  - `SUPABASE_URL: ${{ inputs.supabase_url || vars.SUPABASE_URL }}`
  - `SUPABASE_KEY: ${{ inputs.supabase_key || vars.SUPABASE_KEY }}`
- Build summary step: no `${{ }}` inside `run:`. Its `env:` holds `BUILD_ID`, `BUILD_TYPE`, `JOB_STATUS: ${{ job.status }}`, `GRADLE_CACHE: ${{ steps.gradle-cache.outputs.cache-hit == 'true' && 'Hit' || 'Miss' }}`, `FLUTTER_VERSION: ${{ steps.setup-flutter.outputs.VERSION }}` and `SUPABASE_URL` (same expression as above). The `run:` writes the same bullet list as today, plus `- **Flutter:** $FLUTTER_VERSION` and `- **Backend:** ${SUPABASE_URL:-none}`, to `"$GITHUB_STEP_SUMMARY"`. The key is never written.

- [ ] **Step 1: Write the failing test** `app/test/tool/android_build_workflow_test.dart`. Start the file with a comment: structural contract of `.github/workflows/android-build.yml` (#635), whose consumers are the android-builder CLI (docs/superpowers/specs/2026-06-21-android-builder-design.md) and the release smoke test (docs/testing/android-release-build.md). Reuse the `loadWorkflow`, `job`, `steps` and `uses` helper shapes from `e2e_workflow_test.dart` (copy them locally; do not import from another test file). Tests:

```dart
final ciPin = withOf(uses(ci, 'build', 'subosito/flutter-action').single)['flutter-version'] as String;

test('keeps the android-builder inputs and adds the backend inputs', () {
  final inputs = ((wf['on'] as YamlMap)['workflow_dispatch'] as YamlMap)['inputs'] as YamlMap;
  expect(inputs.keys.toSet(), {'build_id', 'build_type', 'flutter_version', 'supabase_url', 'supabase_key'});
  expect((inputs['build_id'] as YamlMap)['required'], isTrue);
  expect((inputs['build_type'] as YamlMap)['default'], 'debug');
  for (final k in ['supabase_url', 'supabase_key']) {
    expect((inputs[k] as YamlMap)['required'], isFalse, reason: k);
    expect((inputs[k] as YamlMap)['default'], '', reason: k);
  }
});
test("an empty flutter_version falls back to ci.yml's pin, never latest stable", () {
  expect(withOf(uses(wf, 'build', 'subosito/flutter-action').single)['flutter-version'],
      "\${{ inputs.flutter_version || '$ciPin' }}");
  expect(ciPin, '3.47.7');
});
test('uses Temurin 17', () { /* distribution 'temurin', java-version '17' */ });
test('the build step runs the validated script with the backend from inputs or repo variables', () {
  final s = steps(wf, 'build').singleWhere((x) => x['name'] == 'Build APK');
  expect(s['run'], '../scripts/ci/android-build-apk.sh');
  expect(s['env'], {
    'BUILD_ID': r'${{ inputs.build_id }}',
    'BUILD_TYPE': r'${{ inputs.build_type }}',
    'SUPABASE_URL': r'${{ inputs.supabase_url || vars.SUPABASE_URL }}',
    'SUPABASE_KEY': r'${{ inputs.supabase_key || vars.SUPABASE_KEY }}',
  });
});
test('no run script interpolates an expression (env only, no injection)', () {
  for (final s in steps(wf, 'build').where((x) => x.containsKey('run'))) {
    expect(s['run'] as String, isNot(contains(r'${{')), reason: s['name'] as String);
  }
});
test('the summary never writes the key', () {
  final s = steps(wf, 'build').singleWhere((x) => x['name'] == 'Build summary');
  expect((s['env'] as YamlMap).containsKey('SUPABASE_KEY'), isFalse);
});
test('uploads the APK as the android-builder expects', () {
  final w = withOf(uses(wf, 'build', 'actions/upload-artifact').single);
  expect(w['name'], 'apk');
  expect(w['path'], 'app/build/dist/*.apk');
  expect(w['if-no-files-found'], 'error');
  expect(w['retention-days'], 7);
});
```

- [ ] **Step 2: Run it and confirm it fails.** Run `flutter test test/tool/android_build_workflow_test.dart` from `<repo>/app`. Expected: the inputs, flutter-version, build-step, no-interpolation and summary tests FAIL. The Java and upload tests PASS.

- [ ] **Step 3: Edit `android-build.yml`** as listed under Interfaces. Keep step names unchanged (`Build APK`, `Build summary`, `Setup Flutter` with `id: setup-flutter`, `Restore Gradle cache` with `id: gradle-cache`).

- [ ] **Step 4: Run it and confirm it passes.** Same command. Expected: all pass. Then run `flutter test test/tool/e2e_workflow_test.dart` and expect it to pass (unchanged, sanity check).

- [ ] **Step 5: Commit.**
```
git -C <repo> add .github/workflows/android-build.yml app/test/tool/android_build_workflow_test.dart
git -C <repo> commit -m "fix(ci): android-build.yml pins Flutter 3.47.7 and builds with a backend (#635)"
```

---

### Task 4: Release-build doc and full local verification

**Files:**
- Create: `<repo>/docs/testing/android-release-build.md`

- [ ] **Step 1: Write the doc** (short, plain English). Sections:
  1. **What it is.** `android-build.yml` builds a debug or release APK in CI. A release is signed with the debug key until #633, and the application ID is `com.example.app` until #631.
  2. **Dispatch a release:** `gh workflow run android-build.yml --repo Maortz/allergy-detector --ref <branch> -f build_id=<id> -f build_type=release -f supabase_url=https://<project-ref>.supabase.co -f supabase_key=<publishable key>`. Alternatively, the maintainer sets repository variables `SUPABASE_URL` and `SUPABASE_KEY` once and omits the two inputs. Only the publishable (anon) key belongs here; the script refuses secret and service-role keys. Release URLs must be `https://`, so the local `http://` stack cannot serve a release APK.
  3. **Why the pins.** Flutter 3.47.7 (latest stable 3.50.x needs Gradle 9.3.1; the wrapper is 9.1.0). Gradle heap of at least 3g (R8 stalled at 1g). Both are guarded by `app/test/tool/android_build_workflow_test.dart` and `android_release_config_test.dart`.
  4. **Smoke test:** the procedure from Task 5, Steps 3 to 9, as a checklist.

- [ ] **Step 2: Check placeholders and paths.** Run `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs` and expect no output. Run `git -C <repo> grep -n --untracked -e "supabase.co" -- docs/testing/android-release-build.md` and expect only lines containing `<project-ref>`.

- [ ] **Step 3: `flutter pub get`** from `<repo>/app`. Expected: `Got dependencies!` (or "no changes").
- [ ] **Step 4: `flutter analyze lib test`** from `<repo>/app`. Expected: `No issues found!`
- [ ] **Step 5: `flutter test`** from `<repo>/app`. Expected: `All tests passed!`. A golden mismatch is not expected (no UI change). If one appears, compare against master before touching anything.
- [ ] **Step 6: Commit** the doc and this plan file:
```
git -C <repo> add docs/testing/android-release-build.md docs/superpowers/plans/2026-12-25-issue-635-android-release-build.md
git -C <repo> commit -m "docs(release): how to build and smoke-test an Android release APK (#635)"
```

---

### Task 5: Release build in CI and emulator smoke test (the issue's acceptance)

The release APK comes **only** from CI. Run the drift check (A7) before the push in Step 1.

- [ ] **Step 1: A7 drift check, then push.** Run, one per call: `git -C <repo> fetch origin`, then `git -C <repo> log origin/master..HEAD --oneline`. Expected: only this branch's 4 commits (Tasks 1 to 4). Any other commit means STOPPED (release the claim per A9; do not push). Then `git -C <repo> push -u origin agent/issue-635-android-release-build`.

- [ ] **Step 2: Get the hosted backend values without committing them.** Project ref: `cat <repo>/supabase/.temp/project-ref`. Publishable key: the Supabase MCP tool `get_publishable_keys` with that project id, or `supabase projects api-keys --project-ref <ref>`. Use the `anon` or `sb_publishable_…` key, **never** `service_role` or `sb_secret_…`. URL = `https://<ref>.supabase.co`. These values appear only in the dispatch command, never in files, the PR or comments.

- [ ] **Step 3: Dispatch the release build on the branch:** `gh workflow run android-build.yml --repo Maortz/allergy-detector --ref agent/issue-635-android-release-build -f build_id=issue-635-release -f build_type=release -f supabase_url=<url> -f supabase_key=<key>`. Get the run id with `gh run list --repo Maortz/allergy-detector --workflow android-build.yml --branch agent/issue-635-android-release-build --limit 1 --json databaseId --jq '.[0].databaseId'`, then `gh run watch <id> --repo Maortz/allergy-detector --exit-status` (run it in the background if your tool times out, and poll with `gh run view <id> --json status,conclusion`). Expected: `success`, Build APK step under about 10 minutes. On failure: `gh run view <id> --repo Maortz/allergy-detector --log-failed`, diagnose with superpowers:systematic-debugging, fix through a test-first commit, and dispatch again. If the fix would mean upgrading Gradle, AGP or Flutter, or anything beyond these files, STOP: comment the findings on #635, release the claim, and return STOPPED.

- [ ] **Step 4: Also dispatch a debug build** (the android-builder default path through the new script): `gh workflow run android-build.yml --repo Maortz/allergy-detector --ref agent/issue-635-android-release-build -f build_id=issue-635-debug`. Expected: `success`. It can run while Steps 5 to 9 proceed.

- [ ] **Step 5: Download and inspect the release APK.** `gh run download <release id> --repo Maortz/allergy-detector --name apk --dir <scratch dir>`. Then `$HOME/Android/Sdk/build-tools/37.0.0/aapt2 dump permissions <scratch dir>/issue-635-release.apk` and expect lines for `android.permission.INTERNET` and `android.permission.CAMERA`. Then `$HOME/Android/Sdk/build-tools/37.0.0/aapt2 dump badging <scratch dir>/issue-635-release.apk` and expect `package: name='com.example.app'` and **no** `application-debuggable` line.

- [ ] **Step 6: Install on the emulator.** Load the **driving-android-device** skill and follow it for taps and screenshots. Run `adb devices` and expect `emulator-5554 device` (if no emulator is running, `just emulator-up` from `<repo>`). The CI keystore differs from the local debug keystore, so uninstall first with `adb -s emulator-5554 uninstall com.example.app`. This wipes the app's local data on that emulator only, which is acceptable. Then `adb -s emulator-5554 install <scratch dir>/issue-635-release.apk` and expect `Success`. Then `adb -s emulator-5554 logcat -c`.

- [ ] **Step 7: Smoke test onboarding.** Launch with `adb -s emulator-5554 shell monkey -p com.example.app -c android.intent.category.LAUNCHER 1`. Take a screenshot (`adb -s emulator-5554 exec-out screencap -p`, saved under the scratch dir, viewed with Read). Expected: the Hebrew RTL onboarding, **not** the error screen (`אין חיבור לאינטרנט` / `לא ניתן לטעון את הנתונים`). The allergen step lists the hosted catalog (8 allergens today). Select one allergen and finish onboarding. Expected: Home with the bottom navigation bar.

- [ ] **Step 8: Smoke test the scan screen.** Open the Search/Scan tab (or the Home FAB). Grant the camera permission when Android asks. Expected: the scanner view renders (the emulator's virtual camera scene or a black preview is fine) and the app does not crash.

- [ ] **Step 9: Smoke test search.** Type `חטיף` into the search field. Expected: the result list loads without an error state. Today the hosted demo product `חטיף בוטנים` appears. If the demo products were removed (#659), an empty-results state without a network error also passes. Then check for crashes: `adb -s emulator-5554 logcat -d -b crash` should print nothing for `com.example.app`. Then `adb -s emulator-5554 logcat -d *:E` and check it for `com.example.app` and `flutter` errors. In particular, `ClassNotFoundException`, `NoSuchMethodError` or `MissingPluginException` mean R8 stripped something.
  - **Contingency (R8):** if a release-only crash names a stripped class, add a test-guarded `app/android/app/proguard-rules.pro` with the minimal `-keep` rule. Wire it with `proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")` in the `release { }` block of `app/android/app/build.gradle.kts`, and add a test in `android_release_config_test.dart` asserting that the keep rule exists. Commit, push, and repeat from Step 3. Anything larger: STOP as in Step 3.
  - The smoke run creates one anonymous auth user in the hosted project (the app's normal `ensureSession`). This is expected and harmless, because the founder round (#659) resets demo data. Mention it in the PR.

- [ ] **Step 10: Record the evidence** for the PR body and the issue comment: the release run URL and conclusion, the debug run URL and conclusion, APK size, the `aapt2` permissions lines, and a one-line pass/fail for onboarding, scan and search. Commit no screenshots and no key.

---

### Task 6: A6 (spec tracker), A8 (PR), A9 (issue and claim)

- [ ] **A6: Spec tracker.** No screen changed: this issue touches only build config, CI and docs. Leave `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` untouched.

- [ ] **A7 (again, right before the PR):** run `git -C <repo> fetch origin`, then `git -C <repo> log origin/master..HEAD --oneline`. Expected: only this branch's commits. Foreign commits mean STOPPED.

- [ ] **A8: Commits and PR.** Every commit message ends with:
```

Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>
```
Create the PR with `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-635-android-release-build --title "fix(android): release APK builds on master and passes the emulator smoke test (#635)" --body-file <scratch dir>/pr-body.md`. The body contains:
  - `Closes #635`
  - **Root causes**, from the CI evidence table above: unpinned Flutter (3.50.4 needs Gradle 9.3.1); 1g heap stalled R8 (cancelled at 30 min); release APKs built without Supabase dart-defines could not reach a backend; INTERNET was only transitively merged.
  - **Changes**: one bullet per file in the File Structure table.
  - **Verification**: `flutter analyze lib test` result, `flutter test` result, local `flutter build apk --debug` result, release and debug CI run URLs, the aapt2 permissions, and the smoke-test results (onboarding, scan, search). State that no release build ran locally.
  - **Notes**: signing stays on the debug key (#633); application ID (#631); one anonymous user was created on the hosted project by the smoke test; ci.yml untouched (open PRs #664 and #396 change it); a later Flutter 3.50+ bump will need Gradle 9.3.1 or newer, and `android_build_workflow_test.dart` will then force android-build.yml to follow ci.yml's pin.
  - Last line: `🤖 Generated with [Claude Code](https://claude.com/claude-code)`
  - Never put the hosted project ref, the key or any absolute local path in the body (run `grep -n "/hom[e]/" <scratch dir>/pr-body.md` and expect no output).

- [ ] **A9: Issue and claim.** Run `gh issue comment 635 --repo Maortz/allergy-detector --body "<PR URL>: the release APK builds in CI (run <url>) and passed the emulator smoke test (onboarding, scan screen, search). Details are in the PR."`. Then `gh issue edit 635 --repo Maortz/allergy-detector --remove-label agent-in-progress`.

## Risks

- **Hotspots:** no open PR touches `android-build.yml`, `app/android/**`, `scripts/ci/android-build-apk.sh` or the new tests. #664 and #396 edit only `ci.yml` (untouched here). No conflict is expected.
- **Hosted data drift:** if #659 removes the demo products first, search shows an empty state. Task 5 Step 9 accepts that.
- **Shared emulator:** Step 6 uninstalls the local debug app. Check with `pgrep -af "flutter drive|run.sh android"` that no E2E run is using `emulator-5554` before Step 6. If one is, wait for it to finish.
- **Runner memory:** 3g Gradle plus 1g Kotlin daemon fit the 7 GB runner (proven by run 51689992371). ci.yml's debug APK job uses the same `gradle.properties` and benefits from it.
