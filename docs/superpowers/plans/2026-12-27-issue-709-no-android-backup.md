# Issue #709: Keep the app's data out of Android backup and phone-to-phone transfer — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task, inline, without sub-agents. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Nothing the app saves on an Android phone (allergen profile, name, email, scan history, favorites, Supabase sign-in tokens) goes into a Google cloud backup or a direct phone-to-phone copy, so a reinstall or a new phone starts with onboarding, while an app update still keeps everything.

**Architecture:** Three attributes on `<application>` in the main manifest: `android:allowBackup="false"` (turns Auto Backup and key/value backup off; on Android 11 and older this also stops the device-to-device copy), `android:fullBackupContent="@xml/backup_rules"` (Android 11 and older: excludes every domain, a second lock if a future change turns `allowBackup` back on), and `android:dataExtractionRules="@xml/data_extraction_rules"` (Android 12 and newer: a `<cloud-backup>` and a `<device-transfer>` section that each exclude every domain; on these versions `allowBackup="false"` does not stop the device-to-device transfer). A new Dart guard test parses the manifest and both XML resources, so CI's `flutter test` step fails when any of this goes missing. A new doc tells #634 (privacy policy) what happens on a new phone.

**Tech Stack:** Android manifest + XML resources (AGP, `compileSdk = 36`, Gradle wrapper 9.1.0), Flutter 3.47.7 / `flutter_test` (regex parsing, no new dependency: the `xml` package is not in `pubspec.lock`), `aapt2` from `$ANDROID_HOME/build-tools/<latest>/`.

**Spec:** GitHub issue #709 (`gh issue view 709 --repo Maortz/allergy-detector`). Android reference: https://developer.android.com/identity/data/autobackup and https://developer.android.com/privacy-and-security/risks/backup. Release doc: `docs/testing/android-release-build.md`.

## Global Constraints

- Run one shell command per tool call. Do not chain with `&&`, `;` or `|`. Flutter commands run in `<repo>/app` (`env -C <repo>/app ...`).
- **Never build a release APK locally** (`docs/testing/android-release-build.md`; auto mode soft-denies `flutter build apk --release`). The debug APK build in Task 2 is allowed and proves the manifest merge and resource linking. There is no release-only manifest, so release merges the same `<application>` attributes.
- **No emulator work in this plan.** Do not run `adb uninstall`, `pm clear`, `bmgr` or `flutter run` on the shared emulator: the issue's backup/restore repro wipes the app's data. The repro goes into the maintainer checklist (PR body) and the release smoke-test doc instead.
- Write `<repo>` for the repository root in everything committed or published, never an absolute local path. Before you push, `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs` must print nothing.
- Commit footer: `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`. The PR body ends with `🤖 Generated with [Claude Code](https://claude.com/claude-code)`.
- Out of scope (issue): keeping the allergen list when changing phones (a later, visible opt-in), and server behavior when two phones share one sign-in. Also out of scope: iOS backup (see Risks), and the privacy policy text itself (#634).

## Facts found while planning (no need to re-derive)

- `app/android/app/src/main/AndroidManifest.xml` (master `a5d7cf2`): `<application>` at lines 12–15 has only `android:label`, `android:name`, `android:icon`. No `allowBackup`, `fullBackupContent` or `dataExtractionRules`. There is no `app/android/app/src/main/res/xml/` folder yet (only `src/debug/res/xml/network_security_config.xml`).
- `src/debug/AndroidManifest.xml` sets only `android:networkSecurityConfig` on `<application>`; `src/profile/AndroidManifest.xml` has no `<application>`. Neither touches backup.
- The local merged release manifest (`<repo>/app/build/app/intermediates/merged_manifest/release/processReleaseMainManifest/AndroidManifest.xml`) has no `allowBackup`/`fullBackupContent`/`dataExtractionRules` from any plugin, so setting them in the main manifest causes no merger conflict and needs no `tools:replace`.
- The lint check `FullBackupContent` (lint-checks 32.0.1, read from the Gradle cache) accepts `path="."`: it only rejects paths with `//` or `..`, subdirectories in the `sharedpref`/`database` domains, unknown domains, and excludes outside an `<include>` when includes exist. Valid domains: `root`, `file`, `database`, `sharedpref`, `external` (plus `device_*`, not needed here). So the rules below also pass the release build's `lintVital` step in `android-build.yml`.
- CI (`.github/workflows/ci.yml`): the blocking Test step runs `flutter test --exclude-tags golden` from `app/`, which picks up `app/test/tool/*_test.dart`; the "Build debug APK" job runs `flutter build apk --debug` (manifest merge + `aapt2` link, so a broken `@xml/` reference fails CI too).
- Existing guard pattern: `app/test/tool/android_release_config_test.dart` reads files relative to `app/` and strips `<!-- -->` comments before regex matching. This plan adds a **separate** file so it does not collide with that one.
- What the app stores (for the doc): `SharedPreferences` (`FlutterSharedPreferences.xml` on Android) holds the profile (`app/lib/core/prefs_keys.dart`, incl. `has_completed_onboarding`), `scan_history`, `favorite_products`, `search_cache_v2`/`search_cache_barcode_v3`, the notification preferences, and the Supabase session (supabase_flutter's default local storage).
- Open PRs at planning time (#716, #715, #712, #711, #697, #696, #695, #694, #691, #689, #396): none changes `AndroidManifest.xml`, anything under `app/android/`, `app/test/tool/android_*`, `docs/testing/android-release-build.md` or `docs/privacy/`. #691 does not touch the manifest. #697 edits `docs/native-features.md` and #689 edits `docs/superpowers/specs/2026-12-24-community-verification-design.md`; this plan edits neither.

## Review Focus

1. **`allowBackup="false"` alone on Android 12+** (the issue's main trap): a device-to-device transfer still copies the data. Task 1's test requires a `<device-transfer>` section that excludes all five domains, not only `allowBackup`.
2. **An `<include>` inside a rules section**: with any `<include>`, Android backs up exactly what is included, which can re-open the hole. Task 1's tests reject `<include` in every section.
3. **A self-closing or empty section** (`<cloud-backup/>`): excludes nothing. `elementBody` returns null for it and the test fails with "section is missing".
4. **A debug/profile manifest that turns backup back on** for the builds the team installs (the merged debug manifest wins for debug APKs). Task 1 adds one test per overlay manifest.
5. **A `@xml/` reference to a file that does not exist or has the wrong root tag**: Task 1 checks the file exists and that its root element (`<data-extraction-rules>` / `<full-backup-content>`) is present; the Task 2 debug build proves `aapt2` links it.

---

### Task 1: Guard test, then the manifest change and the two rules files

**Files:**
- Create: `app/test/tool/android_backup_config_test.dart`
- Modify: `app/android/app/src/main/AndroidManifest.xml:12-15` (the `<application` opening tag, plus a comment above it)
- Create: `app/android/app/src/main/res/xml/data_extraction_rules.xml`
- Create: `app/android/app/src/main/res/xml/backup_rules.xml`

**Interfaces:**
- Produces (top level of the test file): `const mainManifest`, `const overlayManifests`, `const backupDomains`, `String withoutComments(String xml)`, `String applicationTag(String manifest)`, `String? androidAttribute(String tag, String name)`, `String rulesFor(String attribute)`, `String? elementBody(String xml, String tag)`, `Set<String> wholeDomainExcludes(String body)`. Resource names used by the manifest: `@xml/data_extraction_rules`, `@xml/backup_rules`.

- [ ] **Step 1: Write the failing test** `app/test/tool/android_backup_config_test.dart`, exactly:

```dart
// Guards issue #709: nothing the app saves on an Android phone may reach a
// Google cloud backup or a phone-to-phone transfer. SharedPreferences holds
// the allergen profile, name, email, scan history, favorites and the Supabase
// sign-in tokens, and a restored copy skipped onboarding with a possibly old
// allergen list. Android 12 and newer read android:dataExtractionRules, and
// there allowBackup="false" alone does not stop a device-to-device transfer.
// Android 11 and older read allowBackup and android:fullBackupContent.
// Paths are relative to app/, where `flutter test` runs.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const mainManifest = 'android/app/src/main/AndroidManifest.xml';

/// Build-type manifests merged over the main one. Neither may set backup.
const overlayManifests = [
  'android/app/src/debug/AndroidManifest.xml',
  'android/app/src/profile/AndroidManifest.xml',
];

/// Every place the app can write. `root` is the whole app data directory and
/// `external` its folder on shared storage; `file`, `database` and
/// `sharedpref` sit inside `root` and are listed so each section stands alone.
const backupDomains = ['root', 'file', 'database', 'sharedpref', 'external'];

String withoutComments(String xml) =>
    xml.replaceAll(RegExp(r'<!--.*?-->', dotAll: true), '');

/// The opening `<application …>` tag of [manifest], comments removed first.
String applicationTag(String manifest) => RegExp(r'<application\b[^>]*>')
    .firstMatch(withoutComments(manifest))!
    .group(0)!;

/// The value of `android:<name>` in [tag], or null when it is not set.
String? androidAttribute(String tag, String name) =>
    RegExp('android:$name="([^"]*)"').firstMatch(tag)?.group(1);

/// The text of the `@xml/…` file the main manifest names in
/// `android:<attribute>`. Fails the test when the attribute or file is missing.
String rulesFor(String attribute) {
  final reference = androidAttribute(
      applicationTag(File(mainManifest).readAsStringSync()), attribute);
  expect(reference, isNotNull,
      reason: 'android:$attribute is missing from <application>');
  expect(reference, startsWith('@xml/'));
  final file = File(
      'android/app/src/main/res/xml/${reference!.substring('@xml/'.length)}.xml');
  expect(file.existsSync(), isTrue, reason: '${file.path} is missing');
  return file.readAsStringSync();
}

/// The inside of the first `<tag …>…</tag>` element in [xml] (comments
/// removed), or null. A self-closing `<tag/>` counts as missing.
String? elementBody(String xml, String tag) =>
    RegExp('<$tag\\b[^>]*>(.*?)</$tag>', dotAll: true)
        .firstMatch(withoutComments(xml))
        ?.group(1);

/// The domains [body] excludes as a whole (`path="."`).
Set<String> wholeDomainExcludes(String body) => RegExp(r'<exclude\b[^>]*>')
    .allMatches(body)
    .map((m) => m.group(0)!)
    .where((tag) => tag.contains('path="."'))
    .map((tag) => RegExp(r'domain="([^"]*)"').firstMatch(tag)?.group(1))
    .whereType<String>()
    .toSet();

void expectExcludesEverything(String? body, String section) {
  expect(body, isNotNull, reason: '<$section> section is missing');
  expect(wholeDomainExcludes(body!), containsAll(backupDomains),
      reason: '<$section> must exclude every domain with path="."');
  expect(body, isNot(contains('<include')),
      reason: 'an <include> in <$section> backs up what it names');
}

void main() {
  test('the main manifest turns backup off (Android 11 and older, #709)', () {
    expect(
        androidAttribute(
            applicationTag(File(mainManifest).readAsStringSync()), 'allowBackup'),
        'false');
  });

  for (final section in ['cloud-backup', 'device-transfer']) {
    test('dataExtractionRules <$section> excludes all app data (Android 12+, #709)',
        () {
      final rules = rulesFor('dataExtractionRules');
      final root = elementBody(rules, 'data-extraction-rules');
      expect(root, isNotNull, reason: 'root must be <data-extraction-rules>');
      expectExcludesEverything(elementBody(root!, section), section);
    });
  }

  test('fullBackupContent excludes all app data (Android 11 and older, #709)', () {
    expectExcludesEverything(
        elementBody(rulesFor('fullBackupContent'), 'full-backup-content'),
        'full-backup-content');
  });

  for (final overlay in overlayManifests) {
    test('$overlay does not override the backup settings (#709)', () {
      final text = withoutComments(File(overlay).readAsStringSync());
      for (final attribute in [
        'allowBackup',
        'fullBackupContent',
        'dataExtractionRules',
      ]) {
        expect(text, isNot(contains('android:$attribute')));
      }
    });
  }
}
```

Run `env -C <repo>/app dart format test/tool/android_backup_config_test.dart` after writing it (formatting only; keep the assertions as above).

- [ ] **Step 2: Run the test and check that it fails**

Run: `env -C <repo>/app flutter test test/tool/android_backup_config_test.dart`
Expected: 6 tests; 4 FAIL (`allowBackup` is null; the two `dataExtractionRules` tests and the `fullBackupContent` test fail with "android:… is missing from <application>"), the 2 overlay tests PASS. This is the proof that the check fails when the backup setting is missing from the manifest (paste the failure lines into the PR notes).

- [ ] **Step 3: Create the rules files.**
  - `app/android/app/src/main/res/xml/data_extraction_rules.xml`: XML declaration, then a comment `<!-- Android 12 and newer (#709): nothing the app saves goes into a cloud backup or a phone-to-phone transfer, so a new phone starts with onboarding. -->`, then root `<data-extraction-rules>` with a `<cloud-backup>` and a `<device-transfer>` section. Each section holds exactly five lines `<exclude domain="<d>" path="." />` for `d` in `root`, `file`, `database`, `sharedpref`, `external` (in that order). No `<include>`, no `disableIfNoEncryptionCapabilities`.
  - `app/android/app/src/main/res/xml/backup_rules.xml`: XML declaration, comment `<!-- Android 11 and older (#709): allowBackup="false" already stops backup; these rules exclude everything in case it is ever turned back on. -->`, root `<full-backup-content>` with the same five `<exclude … path="." />` lines.

- [ ] **Step 4: Change the manifest.** Lines 12–15 become exactly (4-space indentation as in the file):

```xml
    <!-- The allergen profile and the sign-in stay on this phone: no cloud backup, no phone-to-phone
         copy (#709). Android 12+ reads dataExtractionRules, Android 11 and older allowBackup and
         fullBackupContent. -->
    <application
        android:label="app"
        android:name="${applicationName}"
        android:icon="@mipmap/ic_launcher"
        android:allowBackup="false"
        android:fullBackupContent="@xml/backup_rules"
        android:dataExtractionRules="@xml/data_extraction_rules">
```

Leave everything else unchanged.

- [ ] **Step 5: Run the test and check that it passes**

Run: `env -C <repo>/app flutter test test/tool/android_backup_config_test.dart`
Expected: all 6 tests PASS.

- [ ] **Step 6: Commit** (`add` and `commit` as two separate tool calls)

```bash
git -C <repo> add app/test/tool/android_backup_config_test.dart app/android/app/src/main/AndroidManifest.xml app/android/app/src/main/res/xml/data_extraction_rules.xml app/android/app/src/main/res/xml/backup_rules.xml
git -C <repo> commit -m "fix(privacy): keep the app's data out of Android backup and phone-to-phone transfer (#709)" -m "allowBackup was unset, so Android copied the allergen profile, the email and the sign-in tokens into the Google backup, and a reinstall skipped onboarding. The manifest now turns backup off, and data_extraction_rules.xml (Android 12+, cloud backup and device transfer) and backup_rules.xml (Android 11 and older) exclude every domain. A guard test fails if any of it goes missing." -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 2: Prove it builds — debug APK, merged manifest, APK manifest

No file changes. Write each result in a scratch notes file outside the repo, for the PR body.

- [ ] **Step 1: Build the debug APK** (no dart-defines needed; it only has to link)

Run: `env -C <repo>/app flutter build apk --debug`
Expected: `Built build/app/outputs/flutter-apk/app-debug.apk`. A manifest-merger error about `allowBackup` or an `aapt2` "resource xml/… not found" error means Task 1 is wrong: stop and use the systematic-debugging skill.

- [ ] **Step 2: Check the merged debug manifest**

Run: `grep -n -E "allowBackup|fullBackupContent|dataExtractionRules" <repo>/app/build/app/intermediates/merged_manifest/debug/processDebugMainManifest/AndroidManifest.xml`
Expected: three lines: `android:allowBackup="false"`, `android:fullBackupContent="@xml/backup_rules"`, `android:dataExtractionRules="@xml/data_extraction_rules"`.

- [ ] **Step 3: Check the APK's compiled manifest**

Run: `ls $ANDROID_HOME/build-tools` (pick the highest version), then `$ANDROID_HOME/build-tools/<version>/aapt2 dump xmltree <repo>/app/build/app/outputs/flutter-apk/app-debug.apk --file AndroidManifest.xml`
Expected: under `E: application`, `A: android:allowBackup(…)=false`, and `android:fullBackupContent` / `android:dataExtractionRules` pointing at `@xml/backup_rules` / `@xml/data_extraction_rules` (shown as resource ids). Copy those lines into the notes.

---

### Task 3: Docs — what a new phone gets (for #634) and the release smoke test

**Files:**
- Create: `docs/privacy/on-device-data.md`
- Modify: `docs/testing/android-release-build.md` (line 41 "Why the pins" guard sentence; smoke-test checklist, new item after the `aapt2 dump badging` item at line 52)

**Interfaces:**
- Consumes: the test file name `app/test/tool/android_backup_config_test.dart` and the resource names from Task 1.

- [ ] **Step 1: Write `docs/privacy/on-device-data.md`.** Plain, short sentences (the style of `docs/testing/android-release-build.md`). Sections and the facts each must state:
  - `# What the app keeps on the phone` and one line: written for the privacy policy (#634); issue #709.
  - `## What is stored`: the allergen profile (selected allergens, name, email, whether onboarding is done), scan history, favorites, a search cache, notification preferences, and the sign-in session (Supabase tokens). All of it is in the app's private storage (`SharedPreferences`), not on a server, except what the account itself holds on the server.
  - `## Android: no backup, no phone-to-phone copy`: since #709 the app opts out of Android backup. Nothing it stores goes into the user's Google backup, and Android's direct phone-to-phone transfer does not copy it. Name the mechanism in one line each: `android:allowBackup="false"`, `res/xml/data_extraction_rules.xml` (Android 12 and newer: `<cloud-backup>` and `<device-transfer>` exclude everything), `res/xml/backup_rules.xml` (Android 11 and older). Guarded by `app/test/tool/android_backup_config_test.dart`.
  - `## What the user sees`: a new phone, or the app installed again after it was removed, starts with onboarding: no allergens, no name, not signed in. The user selects the allergens again. An old allergen list can never come back. An app update (installing over the existing app) keeps the profile, history and favorites. Removing the app deletes everything it stored on the phone. Keeping the list when changing phones is not offered; if it is added later, it must be a visible choice that asks the user to confirm the restored list.
  - `## Not covered`: iOS is not changed by #709. The app's preferences there live in `NSUserDefaults` (`Library/Preferences`), which iCloud and computer backups include; this needs its own decision before an iOS release. Web stores the same data in the browser's local storage, which stays in that browser.
- [ ] **Step 2: Update `docs/testing/android-release-build.md`.**
  - Line 41: after the sentence ending "…with `tools:node="remove"` (Google Play restricts the photo library permission, and `image_picker` needs neither, #680).", add: "`app/test/tool/android_backup_config_test.dart` guards that the app's data stays out of Android backup and phone-to-phone transfer (`allowBackup="false"`, `data_extraction_rules.xml`, `backup_rules.xml`, #709; see `docs/privacy/on-device-data.md`)."
  - Smoke test, new item after the `aapt2 dump badging` item: "- [ ] `aapt2 dump xmltree <scratch dir>/<id>.apk --file AndroidManifest.xml` shows `android:allowBackup` `=false` and both `android:fullBackupContent` and `android:dataExtractionRules` (#709)."
  - Smoke test, new last item (before the closing "A smoke run creates…" paragraph): "- [ ] **No backup (#709), only on an emulator nobody else needs, because it uninstalls the app:** finish onboarding with one allergen, then `adb shell bmgr enable true`, `adb shell bmgr transport com.android.localtransport/.LocalTransport`, go to the home screen, `adb shell bmgr backupnow com.example.app`, `adb uninstall com.example.app`, install the same APK again and launch it. Onboarding appears, with no allergen selected."
- [ ] **Step 3: Path hygiene**

Run: `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs`
Expected: no output.

- [ ] **Step 4: Commit** (two tool calls)

```bash
git -C <repo> add docs/privacy/on-device-data.md docs/testing/android-release-build.md
git -C <repo> commit -m "docs(privacy): a new phone starts with onboarding; release smoke test checks backup (#709)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 4: Verify, drift check, PR, issue comment, release claim

- [ ] **Step 1: Full verify (one command per call)**
  1. `env -C <repo>/app flutter pub get` → exit 0
  2. `env -C <repo>/app flutter analyze lib test` → `No issues found!`
  3. `env -C <repo>/app flutter test` → `All tests passed!` (No UI changes, so goldens must not move. If unrelated tests fail, run them once on master before you blame this change.)
- [ ] **Step 2: Specs index (A6).** No screen's UI changes, so `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` stays unchanged.
- [ ] **Step 3: Drift check (A7).** Run `git -C <repo> fetch origin`, then `git -C <repo> log origin/master..HEAD --oneline`. Expected: only the plan commit and the Task 1 and Task 3 commits. A commit you did not write → release the claim (Step 6 command) and return `STOPPED foreign commits on branch`. If master moved, run `git -C <repo> rebase origin/master` (no conflicts expected, see Risks), then Task 1 Step 5 again.
- [ ] **Step 4: Push.** `git -C <repo> push -u origin agent/issue-709-no-android-backup`
- [ ] **Step 5: Open the PR (A8).** `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-709-no-android-backup --title "fix(privacy): keep the allergen list and sign-in out of Android backup (#709)" --body-file <scratch>/pr709.md`. The body contains:
  - `Closes #709`
  - **Summary:** `allowBackup="false"`; `data_extraction_rules.xml` with `<cloud-backup>` and `<device-transfer>` excluding `root`, `file`, `database`, `sharedpref`, `external`; `backup_rules.xml` for Android 11 and older; guard test `android_backup_config_test.dart` (6 tests); docs `docs/privacy/on-device-data.md` (for #634) and the release smoke-test items.
  - **Results:** analyze, test, the Task 1 Step 2 failing output (the check fails without the setting), the debug build, the merged-manifest grep and the `aapt2 dump xmltree` lines from Task 2.
  - **Maintainer checklist:** `- [ ]` on the next CI release APK (`android-build.yml`), `aapt2 dump xmltree` shows the three attributes; `- [ ]` the issue's repro (bmgr backup → uninstall → reinstall) ends in onboarding with no saved profile and no sign-in entry (steps in `docs/testing/android-release-build.md`); `- [ ]` installing a new build over the existing app (`adb install -r`) keeps profile, history and favorites. Say that no emulator check was run by the agent, on purpose (the repro wipes the shared emulator's app data).
  - **Follow-up for the maintainer:** iOS still includes the app's preferences in iCloud/computer backups (see `docs/privacy/on-device-data.md`, "Not covered"); suggest a separate issue.
  - The last line: `🤖 Generated with [Claude Code](https://claude.com/claude-code)`
- [ ] **Step 6: Issue comment and release the claim (A9).** `gh issue comment 709 --repo Maortz/allergy-detector --body "PR: <url>. Backup and phone-to-phone transfer are off for all app data; guard test and docs added. The bmgr repro is in the PR's maintainer checklist."`, then `gh issue edit 709 --repo Maortz/allergy-detector --remove-label agent-in-progress`.
- [ ] **Step 7:** `git -C <repo> status --short` → clean (except untracked `.claude/jobs/`, not ours). Return `PR_OPENED <url>`.

## Risks

- **Existing users lose nothing on update**, but anyone who already relied on a restore (a phone already backed up) will see onboarding on their next new phone. That is the intended behavior (issue, "Additional Context").
- **A future plugin that sets `android:allowBackup="true"`** would make the manifest merger fail with a conflict, not silently win (main manifest attributes have the highest priority only when no conflict exists). The fix then is `tools:replace="android:allowBackup"` on `<application>`; do not add it pre-emptively.
- **Lint on the release build** (`lintVitalRelease` in `android-build.yml`): `UnusedAttribute` for `dataExtractionRules` below API 31 is a warning, not fatal; `FullBackupContent` accepts these rules (checked against lint-checks 32.0.1 during planning).
- **iOS is not fixed** here (NSUserDefaults is in iCloud backups). Documented in Task 3 and raised in the PR body; the release-blocker label on #709 covers Android.
- **Open PRs:** none of #716, #715, #712, #711, #697, #696, #695, #694, #691, #689, #396 changes the files this plan touches, so no conflict is expected. #691 (camera) does not edit the manifest. If a new PR edits `<application>` in the main manifest before this merges, expect a small conflict on lines 12–15: keep both sets of attributes.
- **Debug APK build time/heap:** Gradle heap is 3g (`gradle.properties`); the build takes a few minutes. If it fails for a reason unrelated to the manifest (network, cache), note it in the PR and rely on CI's "Build debug APK" job.
