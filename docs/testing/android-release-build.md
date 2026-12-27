# Android release build and smoke test

Issue #635. How to build a release APK in CI and check that it works on an emulator.

## What it is

`.github/workflows/android-build.yml` builds a debug or release APK in CI and uploads it as the artifact `apk` (`app/build/dist/<build_id>.apk`, kept 7 days). The build step is `scripts/ci/android-build-apk.sh`, which checks its inputs before it calls `flutter build apk`.

For now a release APK is signed with the debug key (real signing is #633), and the application ID is `com.example.app` (#631).

Never build a release locally. Release APKs come only from this workflow.

## Dispatch a release

```bash
gh workflow run android-build.yml --repo Maortz/allergy-detector --ref <branch> \
  -f build_id=<id> -f build_type=release \
  -f supabase_url=https://<project-ref>.supabase.co -f supabase_key=<publishable key>
```

Instead of the two backend inputs, the maintainer can set the repository variables `SUPABASE_URL` and `SUPABASE_KEY` once. The inputs win when both are set.

Rules the script enforces (it exits 2 and never calls `flutter` when one fails):

- `build_id` may only contain letters, digits, `.`, `_` and `-`. It becomes the file name.
- `build_type` is `debug` or `release`, nothing else.
- Set both the URL and the key, or neither. A release needs both: an APK without them cannot reach any backend.
- Only the publishable (anon) key belongs here, because it is baked into the APK. The script refuses `sb_secret_…` keys and legacy JWTs with `"role":"service_role"`, and it never prints the key.
- A release URL must start with `https://`. Release builds block cleartext HTTP, so the local `http://` Supabase stack cannot serve a release APK. Use the hosted project.

Get the run id and wait for it:

```bash
gh run list --repo Maortz/allergy-detector --workflow android-build.yml --branch <branch> --limit 1 --json databaseId --jq '.[0].databaseId'
gh run watch <run id> --repo Maortz/allergy-detector --exit-status
```

## Why the pins

- **Flutter 3.47.7**, the same pin as ci.yml. An empty `flutter_version` used to mean the latest stable (3.50.x), which needs Gradle 9.3.1. The Gradle wrapper is 9.1.0, so that build failed. `app/test/tool/android_build_workflow_test.dart` keeps the workflow's default equal to ci.yml's pin.
- **Gradle heap of at least 3g** (`app/android/gradle.properties`). With 1g, R8 stalled for 25 minutes until the 30-minute job timeout. The Kotlin daemon gets its own 1g heap. `app/test/tool/android_release_config_test.dart` guards both, and also that the main manifest declares `INTERNET` and allows no cleartext traffic, and that it strips `READ_MEDIA_IMAGES` and `READ_EXTERNAL_STORAGE` with `tools:node="remove"` (Google Play restricts the photo library permission, and `image_picker` needs neither, #680). `app/test/tool/android_backup_config_test.dart` guards that the app's data stays out of Android backup and phone-to-phone transfer (`allowBackup="false"`, `data_extraction_rules.xml`, `backup_rules.xml`, #709; see `docs/privacy/on-device-data.md`).

**Manifest check without a release build.** `./gradlew :app:processReleaseMainManifest` (from `app/android`) only merges manifests. Its output, `app/build/app/intermediates/merged_manifest/release/processReleaseMainManifest/AndroidManifest.xml`, shows every permission the release APK will request.

## Smoke test

Use an emulator (see `.claude/skills/driving-android-device/`). The release APK is signed with the CI keystore, which differs from the local debug keystore, so an installed debug build must be uninstalled first. That wipes the app's data on that emulator: check that nobody else is using it.

- [ ] Dispatch the release build (above) and wait for `success`.
- [ ] Download it: `gh run download <run id> --repo Maortz/allergy-detector --name apk --dir <scratch dir>`.
- [ ] `aapt2 dump permissions <scratch dir>/<id>.apk` lists `android.permission.INTERNET` and `android.permission.CAMERA`, and neither `READ_MEDIA_IMAGES` nor `READ_EXTERNAL_STORAGE` (#680) (`aapt2` is in `$ANDROID_HOME/build-tools/<version>/`).
- [ ] `aapt2 dump badging <scratch dir>/<id>.apk` shows `package: name='com.example.app'` and no `application-debuggable` line.
- [ ] `aapt2 dump xmltree <scratch dir>/<id>.apk --file AndroidManifest.xml` shows `android:allowBackup` `=false` and both `android:fullBackupContent` and `android:dataExtractionRules` (#709).
- [ ] `adb devices` shows the emulator. If `com.example.app` is installed, `adb uninstall com.example.app` (only if nobody needs its data). Then `adb install <scratch dir>/<id>.apk` and `adb logcat -c`.
- [ ] **Onboarding:** launch with `adb shell monkey -p com.example.app -c android.intent.category.LAUNCHER 1`. The Hebrew RTL onboarding appears, not the error screen (`אין חיבור לאינטרנט` / `לא ניתן לטעון את הנתונים`). The allergen step lists the hosted catalog. Select an allergen and finish. Home appears with the bottom navigation bar.
- [ ] **Scan screen:** open the Search/Scan tab (or the Home FAB) and grant the camera permission. The scanner view renders (a virtual scene or a black preview is fine) and the app does not crash.
- [ ] **Search:** type `חטיף`. The results load without an error state. An empty-results state without a network error also passes, if the demo products are gone.
- [ ] **Crashes:** `adb logcat -d -b crash` prints nothing for `com.example.app`. In `adb logcat -d *:E`, look for `com.example.app` and `flutter` errors. `ClassNotFoundException`, `NoSuchMethodError` or `MissingPluginException` mean R8 stripped something: add a minimal, test-guarded `-keep` rule in `app/android/app/proguard-rules.pro`.
- [ ] **No backup (#709), only on an emulator nobody else needs, because it uninstalls the app:** finish onboarding with one allergen, then `adb shell bmgr enable true`, `adb shell bmgr transport com.android.localtransport/.LocalTransport`, go to the home screen, `adb shell bmgr backupnow com.example.app`, `adb uninstall com.example.app`, install the same APK again and launch it. Onboarding appears, with no allergen selected.

A smoke run creates one anonymous auth user in the hosted project (the app's normal session setup).
