# Issue #680: Remove the photo library permissions Google Play restricts — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task, inline, without sub-agents. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The Android app (debug and release) no longer requests `READ_MEDIA_IMAGES` or `READ_EXTERNAL_STORAGE`, even if a plugin adds them later, and choosing or taking a photo still works.

**Architecture:** `image_picker_android` 0.8.13+25 opens `ACTION_GET_CONTENT` (or the Photo Picker), and both hand the app a content URI grant, so no storage or media permission is needed. In the main manifest, replace the two `<uses-permission>` requests with `tools:node="remove"` entries, so the Gradle manifest merger strips them from every merged manifest, including any a plugin adds. The existing guard test `app/test/tool/android_release_config_test.dart` checks that each of the two permissions appears only as a removal entry.

**Tech Stack:** Android manifest merger (AGP, Gradle wrapper 9.1.0), Flutter 3.47.7 / `flutter_test`, `aapt2` from `$ANDROID_HOME/build-tools/<latest>/`, `adb`.

**Spec:** GitHub issue #680 (`gh issue view 680 --repo Maortz/allergy-detector`). Release doc: `docs/testing/android-release-build.md`.

## Global Constraints

- Run one shell command per tool call. Do not chain with `&&`, `;` or `|` unless a step shows a pipe. Flutter commands run in `<repo>/app` (`env -C <repo>/app ...`), Gradle in `<repo>/app/android`.
- **Never build a release APK locally** (`docs/testing/android-release-build.md`; auto mode also soft-denies `flutter build apk --release`). Check the release manifest with the Gradle task `:app:processReleaseMainManifest`, which only merges manifests. The planning run checked that this task works on this host.
- **The shared emulator has the app installed with data. Never run `adb uninstall`, `pm clear`, or `flutter run`.** `flutter run` uninstalls by itself when the signatures differ. Only `adb install -r` is allowed, and when it fails you stop the device check (Task 2 fallback).
- Do not stop an emulator you did not start. If you start one, stop it before you finish (`adb -s <serial> emu kill`).
- Write `<repo>` for the repository root in everything committed or published, never an absolute local path. Before you push, `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs` must print nothing.
- Commit footer: `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`. The PR body ends with `🤖 Generated with [Claude Code](https://claude.com/claude-code)`.
- Out of scope: the text shown before the camera permission prompt (#634), switching `useAndroidPhotoPicker`, and `READ_MEDIA_VIDEO` / `READ_MEDIA_VISUAL_USER_SELECTED`. No library declares those, and the platform adds `READ_MEDIA_VISUAL_USER_SELECTED` only when `READ_MEDIA_IMAGES` is present.

## Facts found while planning (no need to re-derive)

- Current `app/android/app/src/main/AndroidManifest.xml` lines 5–6 request `READ_EXTERNAL_STORAGE` (`maxSdkVersion="32"`) and `READ_MEDIA_IMAGES`. No Dart code requests either one (`permission_handler` is used only for `Permission.notification` and `Permission.camera`).
- `app/build/app/outputs/logs/manifest-merger-release-report.txt` shows both permissions as `ADDED from` the main manifest only. No plugin or AAR declares them, and the Gradle transforms cache has no library manifest that contains them. So `tools:node="remove"` changes nothing today. It only prevents a regression later.
- A trial edit (reverted) with the two entries below, followed by `:app:processReleaseMainManifest :app:processDebugMainManifest`, produced merged manifests whose only permissions are `INTERNET`, `CAMERA`, `com.example.app.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION` and `ACCESS_NETWORK_STATE`.
- Merged manifests: `<repo>/app/build/app/intermediates/merged_manifest/release/processReleaseMainManifest/AndroidManifest.xml` and `.../debug/processDebugMainManifest/AndroidManifest.xml`.
- Emulator during planning: `emulator-5554`, API 37, with `com.example.app` installed as a DEBUGGABLE build (data present). Its requested permissions include `READ_MEDIA_IMAGES` and `READ_MEDIA_VISUAL_USER_SELECTED`, neither granted, and `CAMERA` granted. Local Supabase answered on `127.0.0.1:54321`.
- Photo entry points: report a problem (product details → `דווח על טעות` → `FeedbackScreen` → photo → bottom sheet `גלריה`/`מצלמה`), add product (Community tab → `הוספת מוצר חדש` → step 2 tiles `חזית המוצר` and `רשימת רכיבים`, gallery only, and a pick uploads at once), scan from gallery (Scan tab → gallery button), profile picture (brand-bar avatar → Settings → edit profile → avatar → `גלריה`/`מצלמה`; it is saved only on the save button).
- Open PRs #683, #672, #669, #396 touch none of the files this plan changes.

## Review Focus

1. A future plugin upgrade that adds either permission back. The `tools:node="remove"` entries strip it, and the Task 1 guard fails if someone deletes those entries.
2. A plain request for either permission that comes back next to a removal entry, or written over several lines. The Task 1 test collects every `<uses-permission ...>` tag, including multi-line ones, and requires exactly one tag per name, and that tag must be the removal entry.
3. An XML comment that mentions the permission names, like the one this change adds. The test strips `<!-- -->` comments before it parses, so it does not trip over them.
4. A missing `xmlns:tools` declaration. The manifest merger would fail with an unbound-prefix error. Task 1 asserts it, and the Gradle merge in Task 2 proves it.
5. Android 6–12 devices (minSdk 24), where `READ_EXTERNAL_STORAGE` was a runtime permission. The picker's `ACTION_GET_CONTENT` URI grant does not need it. Only the maintainer's device checklist can cover this, because the emulator is API 37. Note it in the PR.

---

### Task 1: Guard test, then the manifest change and doc update

**Files:**
- Test: `app/test/tool/android_release_config_test.dart` (header comment lines 1–6, new tests after the cleartext test at line 41)
- Modify: `app/android/app/src/main/AndroidManifest.xml:1-6`
- Modify: `docs/testing/android-release-build.md` (line 41 "Why the pins" guard sentence, line 49 smoke-test `aapt2 dump permissions` item)

**Interfaces:**
- Produces: the top-level helper `Iterable<String> usesPermissionTags(String manifest)` in the test file (comments stripped, every `<uses-permission …>` tag as raw text), and the constant `restrictedMediaPermissions`.

- [ ] **Step 1: Write the failing tests.** Add one sentence to the header comment: "Google Play restricts READ_MEDIA_IMAGES, and image_picker needs neither it nor READ_EXTERNAL_STORAGE, so the main manifest strips both with tools:node="remove" (#680)." Then add these items next to `heapMiB`/`property`, and the tests inside `main()` after the cleartext test:

```dart
const restrictedMediaPermissions = [
  'android.permission.READ_MEDIA_IMAGES',
  'android.permission.READ_EXTERNAL_STORAGE',
];

/// Every `<uses-permission …>` tag in [manifest], comments removed first.
Iterable<String> usesPermissionTags(String manifest) => RegExp(r'<uses-permission\b[^>]*>')
    .allMatches(manifest.replaceAll(RegExp(r'<!--.*?-->', dotAll: true), ''))
    .map((m) => m.group(0)!);
```

```dart
  test('the main manifest declares the tools namespace for its remove entries (#680)', () {
    expect(File('android/app/src/main/AndroidManifest.xml').readAsStringSync(),
        contains('xmlns:tools="http://schemas.android.com/tools"'));
  });

  for (final permission in restrictedMediaPermissions) {
    test('$permission is only ever removed, never requested (Play policy, #680)', () {
      final tags = usesPermissionTags(
              File('android/app/src/main/AndroidManifest.xml').readAsStringSync())
          .where((t) => t.contains('android:name="$permission"'))
          .toList();
      expect(tags, hasLength(1), reason: 'exactly one tools:node="remove" entry');
      expect(tags.single, contains('tools:node="remove"'));
    });
  }
```

- [ ] **Step 2: Run the test and check that it fails**

Run: `env -C <repo>/app flutter test test/tool/android_release_config_test.dart`
Expected: 3 new tests FAIL (no `xmlns:tools`, and each permission tag lacks `tools:node="remove"`). The 4 existing tests PASS.

- [ ] **Step 3: Change the manifest.** Lines 1–6 become exactly:

```xml
<manifest xmlns:android="http://schemas.android.com/apk/res/android"
    xmlns:tools="http://schemas.android.com/tools">
    <!-- Supabase API; declared here so release builds never depend on a plugin merging it in (#635). -->
    <uses-permission android:name="android.permission.INTERNET" />
    <uses-permission android:name="android.permission.CAMERA" />
    <!-- image_picker opens the system picker, which needs no permission. Google Play restricts
         the photo library permission, so strip both even if a plugin adds them (#680). -->
    <uses-permission android:name="android.permission.READ_EXTERNAL_STORAGE" tools:node="remove" />
    <uses-permission android:name="android.permission.READ_MEDIA_IMAGES" tools:node="remove" />
```

Leave everything from the `<uses-feature>` lines down unchanged.

- [ ] **Step 4: Run the test and check that it passes**

Run: `env -C <repo>/app flutter test test/tool/android_release_config_test.dart`
Expected: all 7 tests PASS.

- [ ] **Step 5: Update `docs/testing/android-release-build.md`.**
  - Line 41: replace the final "." of "…and also that the main manifest declares `INTERNET` and allows no cleartext traffic." with this text: `, and that it strips READ_MEDIA_IMAGES and READ_EXTERNAL_STORAGE with tools:node="remove" (Google Play restricts the photo library permission, and image_picker needs neither, #680).` In the doc, wrap `READ_MEDIA_IMAGES`, `READ_EXTERNAL_STORAGE`, `tools:node="remove"` and `image_picker` in backticks.
  - Line 49: the item becomes: "`aapt2 dump permissions <scratch dir>/<id>.apk` lists `android.permission.INTERNET` and `android.permission.CAMERA`, and neither `READ_MEDIA_IMAGES` nor `READ_EXTERNAL_STORAGE` (#680) (`aapt2` is in `$ANDROID_HOME/build-tools/<version>/`)."
  - After the "Why the pins" list, add one paragraph: "**Manifest check without a release build.** `./gradlew :app:processReleaseMainManifest` (from `app/android`) only merges manifests. Its output, `app/build/app/intermediates/merged_manifest/release/processReleaseMainManifest/AndroidManifest.xml`, shows every permission the release APK will request."

- [ ] **Step 6: Commit**

```bash
git -C <repo> add app/test/tool/android_release_config_test.dart app/android/app/src/main/AndroidManifest.xml docs/testing/android-release-build.md
git -C <repo> commit -m "fix(android): stop requesting the photo library permissions Play restricts (#680)" -m "image_picker uses the system picker, which needs no permission. The main manifest now strips READ_MEDIA_IMAGES and READ_EXTERNAL_STORAGE with tools:node=\"remove\", so a plugin cannot add them back, and the release-config guard test fails if they return." -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

(Run `add` and `commit` as two separate tool calls.)

---

### Task 2: Prove it — merged manifests, APK permissions, emulator

No file changes. Write each result in a scratch notes file (outside the repo) for the PR body.

- [ ] **Step 1: Merge the release and debug manifests**

Run: `env -C <repo>/app/android ./gradlew :app:processReleaseMainManifest :app:processDebugMainManifest --console=plain -q`
Expected: exit 0 (the Kotlin Gradle Plugin warnings are normal).

- [ ] **Step 2: Check the merged permissions**

Run: `grep -n -E "uses-permission|READ_" <repo>/app/build/app/intermediates/merged_manifest/release/processReleaseMainManifest/AndroidManifest.xml`
Expected: exactly `INTERNET`, `CAMERA`, `com.example.app.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION` and `ACCESS_NETWORK_STATE`. No line contains `READ_`. Repeat for `.../debug/processDebugMainManifest/AndroidManifest.xml` and expect the same result. If a `READ_` line appears, stop and run the systematic-debugging skill. Do not open the PR.

- [ ] **Step 3: Full verify (one command per call, from `app/`)**

1. `env -C <repo>/app flutter pub get` → exit 0
2. `env -C <repo>/app flutter analyze lib test` → `No issues found!`
3. `env -C <repo>/app flutter test` → `All tests passed!` (If unrelated tests fail, run them again once on master before you blame this change.)

- [ ] **Step 4: Decide whether the shared emulator can be used.** Run each command as its own call:
  - `adb devices -l`. Take the emulator serial as `<serial>`. If no emulator is listed, start it with `flutter emulators --launch pixel` (run in background), wait until `adb -s <serial> shell getprop sys.boot_completed` prints `1`, and **remember to stop it in Step 12**.
  - `pgrep -af "flutter_tools.snapshot (run|drive)"` and `pgrep -af "scripts/e2e/run.sh"`. If either prints a process, someone else is using the device: skip Steps 5–11, write "Emulator busy; interactive check left to the maintainer" in the notes, and go to Task 3.
  - `curl -s -o /dev/null -w "%{http_code}\n" --max-time 3 http://127.0.0.1:54321/rest/v1/`. If it does not print a 2xx/4xx code, the local backend is down: skip Steps 5–11 the same way. Do not run `just e2e-up`, because it wipes the shared stack.

- [ ] **Step 5: Build a debug APK against local Supabase**
  - `env -C <repo> just _anon-key` gives the anon key. Do not paste it anywhere you commit or publish.
  - `env -C <repo>/app flutter build apk --debug --dart-define=SUPABASE_URL=http://10.0.2.2:54321 --dart-define=SUPABASE_KEY=<anon key>`
  Expected: `Built build/app/outputs/flutter-apk/app-debug.apk`.

- [ ] **Step 6: Check the APK's permissions**

Run: `ls $ANDROID_HOME/build-tools` (pick the highest version, 37.0.0 during planning), then `$ANDROID_HOME/build-tools/<version>/aapt2 dump permissions <repo>/app/build/app/outputs/flutter-apk/app-debug.apk`
Expected: `INTERNET`, `CAMERA`, `ACCESS_NETWORK_STATE` and the `DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION` entries. No `READ_MEDIA_IMAGES`, no `READ_EXTERNAL_STORAGE`. Copy the output into the notes.

- [ ] **Step 7: Install over the existing app without wiping its data**

Run: `adb -s <serial> install -r <repo>/app/build/app/outputs/flutter-apk/app-debug.apk`
Expected: `Success`. If it prints `INSTALL_FAILED_UPDATE_INCOMPATIBLE` (a different signing key) or any other failure: **do not uninstall.** Write "Installed build has a different signature; not replaced, so data is kept; interactive check left to the maintainer" in the notes and go to Step 12.
Then run `adb -s <serial> shell dumpsys package com.example.app` and confirm that the `requested permissions:` block has no `READ_MEDIA_IMAGES`, `READ_MEDIA_VISUAL_USER_SELECTED` or `READ_EXTERNAL_STORAGE`.

- [ ] **Step 8: Prepare one test image.** Run `adb -s <serial> shell screencap -p /sdcard/Pictures/issue680.png`, then `adb -s <serial> shell am broadcast -a android.intent.action.MEDIA_SCANNER_SCAN_FILE -d file:///sdcard/Pictures/issue680.png`. Then run `adb -s <serial> logcat -c`, and launch the app with `adb -s <serial> shell monkey -p com.example.app -c android.intent.category.LAUNCHER 1`.

- [ ] **Step 9: Pick a photo in all four places.** Follow the `driving-android-device` skill: take tap targets from `uiautomator dump` bounds, never from screenshots. For every pick, after you tap the gallery option, run `adb -s <serial> shell dumpsys activity activities` and look at the `topResumedActivity` line. **Pass:** a picker activity (DocumentsUI / `com.android.providers.media` / photopicker), and never `com.google.android.permissioncontroller/…GrantPermissionsActivity`. Pick `issue680.png` and confirm with a screenshot that the app shows it.
  1. **Report a problem:** search a product (type ASCII, e.g. a brand name, or open any product from Home's recent list) → product details → `דווח על טעות` → photo control → `גלריה` → pick. Leave with system back. Do **not** submit.
  2. **Add product, both slots:** Community tab → `הוספת מוצר חדש` → fill step 1 (digits-only barcode such as `7290000068011`, ASCII name `Test680`, any brand) → continue → tap `חזית המוצר` → pick → tap `רשימת רכיבים` → pick. A slot may show the upload-error state. That still passes, because the pick worked. Leave with ✕ and confirm `לצאת מהוספת מוצר?`. Do **not** submit.
  3. **Scan from gallery:** Scan tab → gallery button → pick. A "no barcode found" message is a pass, as long as the app does not crash.
  4. **Profile picture:** brand-bar avatar → Settings → edit profile → avatar → `גלריה` → pick → the preview shows the image → close the sheet with system back. Do **not** save.

- [ ] **Step 10: Camera and scanning.** In the profile edit sheet: avatar → `מצלמה` → the emulator camera opens (CAMERA was already granted) → shutter → confirm → the preview updates → leave with back, without saving. Then open the Scan tab: the viewfinder renders (a virtual scene or a black preview is fine).

- [ ] **Step 11: Crashes.** Run `adb -s <serial> logcat -d -b crash`. Expected: no `com.example.app` entries. Take one screenshot as evidence (keep it in a scratch dir, not in the repo).

- [ ] **Step 12: Clean up.** Run `adb -s <serial> shell rm /sdcard/Pictures/issue680.png`. Leave the app installed (it is the same debug app, now built from this branch, with its data intact). If **you** started the emulator in Step 4, run `adb -s <serial> emu kill`. Otherwise leave it running.

---

### Task 3: Drift check, push, PR, issue comment, release claim

- [ ] **Step 1: Path hygiene.** Run `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs`. Expected: no output.
- [ ] **Step 2: Specs index.** No screen's UI changes, so `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` stays unchanged (A6 does not apply).
- [ ] **Step 3: Drift check (A7).** Run `git -C <repo> fetch origin`, then `git -C <repo> log origin/master..HEAD --oneline`. Expected: only the plan commit and the Task 1 commit. If a commit you did not write appears → release the claim and return `STOPPED foreign commits on branch`. If master moved, run `git -C <repo> rebase origin/master`. No conflicts are expected (no open PR touches these files). Then run Task 1 Step 4 again.
- [ ] **Step 4: Push.** Run `git -C <repo> push -u origin agent/issue-680-drop-media-permissions`.
- [ ] **Step 5: Open the PR (A8).** Run `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-680-drop-media-permissions --title "fix(android): stop requesting the photo library permissions Play restricts (#680)" --body-file <scratch>/pr680.md`. The body contains:
  - `Closes #680`
  - **Summary:** the manifest strips `READ_MEDIA_IMAGES` and `READ_EXTERNAL_STORAGE` with `tools:node="remove"` (no plugin declares them today; the removal also covers future plugin upgrades). The guard test has 3 new checks. The release doc explains how to check the merged manifest without building a release.
  - **Results:** analyze (`No issues found!`), test (`All tests passed!`), the merged release + debug manifest permission lists (Task 2 Step 2), the `aapt2 dump permissions` output of the debug APK, and the emulator results for each of the 4 pick places plus camera and scan. If Task 2 Steps 5–11 were skipped, say why.
  - **Maintainer checklist** (always include it, ticking the items the agent verified): `- [ ]` photo pick without a permission prompt in report-a-problem, add-product front, add-product ingredients, scan-from-gallery, and profile picture; `- [ ]` camera photo + barcode scan still work; `- [ ]` once, on an Android 12-or-lower device: gallery pick works (no `READ_EXTERNAL_STORAGE` any more); `- [ ]` on the next CI release APK (`android-build.yml`): `aapt2 dump permissions` shows neither permission.
  - The last line: `🤖 Generated with [Claude Code](https://claude.com/claude-code)`
- [ ] **Step 6: Issue comment and release the claim (A9).** Run `gh issue comment 680 --repo Maortz/allergy-detector --body "PR: <url>. The manifest now strips both permissions; merged release manifest and APK checked, emulator results in the PR."`, then `gh issue edit 680 --repo Maortz/allergy-detector --remove-label agent-in-progress`.
- [ ] **Step 7:** Run `git -C <repo> status --short`. Expected: clean (except untracked `.claude/jobs/`, which is not ours). Return `PR_OPENED <url>`.

## Risks

- **Signature mismatch on the shared emulator:** `install -r` fails without harm. Never uninstall (Task 2 Step 7 fallback). The issue's "checked on the emulator" criterion then rests on the merged manifest + `aapt2` evidence and the maintainer checklist.
- **Add-product picks upload to the shared local stack's storage** and leave one orphan test image object. This is harmless local dev data. Mention it in the PR.
- **Old Android (API ≤ 32)** without `READ_EXTERNAL_STORAGE`: `ACTION_GET_CONTENT` returns a URI with a read grant, and the plugin copies it into the cache, so no permission is needed. The emulator (API 37) cannot show this, so it is in the maintainer checklist.
- **Open PRs:** #683, #672, #669, #396 change none of the three files. #669 changes `add_product_screen.dart` / `search_scan_screen.dart` flows, so if it merges first, the add-product and scan entry points in Task 2 Step 9 may look slightly different. No merge conflict is expected.
