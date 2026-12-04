# E2E framework decision (issue #426)

Part of epic #425. Status: **Proposed. Awaiting maintainer confirmation on #426.**
Dependent sub-issues (#431 and the suites) stay `blocked` until a maintainer confirms.

## Recommendation

**Use Flutter `integration_test`, driven by `flutter drive`, on both the Android emulator and web (Chrome via chromedriver).**

- It is already a dev dependency. It needs no native Android/iOS project changes and no app-code changes.
- It passed this PoC on Flutter 3.47.7 on **both** the `pixel` AVD and headless Chrome, with screenshots.
- Tests are Dart and run **in the app process**. They reuse widget-test finders and Keys, can swap the Supabase `http.Client` for a fake, and can open a second service-role Supabase client for setup.
- The one gap is that it cannot tap native OS dialogs. This project does not need that (see Q7).

**Revisit trigger:** if a future flow truly requires tapping a native OS dialog that we cannot pre-grant or seam, move to **Patrol**. Patrol tests are `integration_test`-style Dart tests using the same finders, so migration is incremental.

## Comparison (verified against current releases, 2026-12-03)

| | Flutter `integration_test` | Patrol | Maestro |
|---|---|---|---|
| Version evaluated | Flutter SDK 3.47.7 (CI-pinned) | `patrol` 4.12.0 (pub.dev, Nov 2026) + `patrol_cli` ≥ 4.7.0 (compat table: patrol 4.9.0+ ↔ cli 4.7.0+ ↔ Flutter ≥ 3.32.0; web screenshots need patrol 4.12.0 + cli 4.8.0) | Maestro CLI 2.13.0 (27 Nov 2026) |
| Already a dependency | ✓ (`dev_dependencies`) | ✗ (package + global CLI) | ✗ (external CLI, JVM) |
| Android emulator | ✓ **validated by this PoC** | ✓, but needs native instrumentation setup (`PatrolJUnitRunner`, `androidTest/.../MainActivityTest`, test orchestrator) in `android/app` | ✓ |
| Web | ✓ **validated**: `flutter drive -d web-server` + chromedriver + Chrome | ✓ Chromium via Playwright. Needs Node ≥ 18 (**not installed** on the dev box); Playwright browsers download on first run; headed by default (`--web-headless` for CI). Web screenshots only arrived in 4.12.0 (released 9 days before this evaluation). | **Beta** ("Web support is currently in Beta", docs.maestro.dev), Chromium only, fixed viewport, en-US locale. Flutter web needs `SemanticsBinding.instance.ensureSemantics()` in app `main()` |
| Native OS dialogs (camera permission) | ✗ (pre-grant with `adb shell pm grant`, or avoid with the #430 seam) | ✓ | ✓ |
| Screenshots | ✓ both platforms (`binding.takeScreenshot` → driver `onScreenshot`), **validated** | ✓ `takeNativeScreenshot` (Android 4.10.0, web 4.12.0) | ✓ `takeScreenshot` |
| Reuses widget-test finders / `Key`s | ✓ | ✓ (`$` finders over the same Keys) | ✗: semantics tree only, Keys invisible. Needs `Semantics(identifier:)` / labels |
| In-process fakes (http client, clock, seams) | ✓ (this PoC fakes Supabase HTTP) | ✓ | ✗ black-box; needs a real backend or app-side test flags |
| Extra host tooling | Chrome + matching chromedriver | `patrol_cli` (pub global), Node ≥ 18, Playwright Chromium | Maestro CLI (+ Java 17, present), managed Chromium |
| App-code changes to adopt | none | none in `lib/`; Android Gradle + `androidTest` sources | `ensureSemantics()` in `main.dart` + Semantics labels/identifiers app-wide |

Corrections to the issue's draft table:
- Patrol web is documented as **Chromium-only**, and pub.dev does not mark it experimental. Its web screenshot support is very new (4.12.0).
- Maestro's Flutter page describes web as working "like standard web testing", but its web platform page labels web **Beta**. The Beta label is the binding one.

## Answers to the spike questions

1. **Flutter 3.47.7 on Ubuntu with `pixel` AVD + headless Chrome?** Yes for `integration_test`. Both runs passed (see PoC results). Patrol 4.12 supports Flutter ≥ 3.32 and Maestro is SDK-agnostic, but neither was trialled hands-on: Node is missing for Patrol web, and Maestro web is Beta.
2. **Perpetual `SearchScanScreen` laser animation?** Never call `pumpAndSettle`. Pump in bounded steps until a finder matches (`for (i < N && finder.evaluate().isEmpty) await tester.pump(100ms)`), as in `integration_test/e2e_poc_test.dart`. #430 adds a freezable-animation seam so screenshots are deterministic. (Patrol has the same issue; its `SettlePolicy.trySettle`/`noSettle` avoids the hang. Maestro waits for UI idle with a timeout, so a perpetual animation costs time on every step.)
3. **Screenshots on both platforms, and where?** Yes. The test calls `binding.takeScreenshot('<name>')`. On Android it first calls `binding.convertFlutterSurfaceToImage()`. The host driver `app/test_driver/integration_test.dart` writes `app/build/e2e_screenshots/<name>.png`:
   - Android: `app/build/e2e_screenshots/onboarding_android.png` (1080×2400)
   - Web: `app/build/e2e_screenshots/onboarding_web.png` (412×915, set by `--browser-dimension`)

   `app/build/` is gitignored. `flutter drive` also writes `app/build/integration_response_data.json`.
4. **Targeting Hebrew/RTL text?** Text finders match the exact Hebrew string (`find.text('ברוכים הבאים ל-SafeBite')`), independent of RTL layout. They worked on both platforms. Copy changes break them, so real suites should target `Key`s / `ValueKey`s added by #430, and keep text finders for asserting copy. Maestro would need `Semantics(identifier:)` on every target instead.
5. **Local Supabase with the service-role key for setup (promote anonymous session to admin)?** Yes. Test code runs in-process, so a suite can:
   1. Initialise Supabase against the local stack (URL/anon key via `--dart-define`; on Android use `10.0.2.2` or `adb reverse tcp:54321 tcp:54321`, plus a debug-only cleartext allowance from #427).
   2. `await AuthService(Supabase.instance.client).ensureSession()` to get the anonymous uid.
   3. Build a second client, `SupabaseClient(url, const String.fromEnvironment('SUPABASE_SERVICE_ROLE_KEY'))`, and `update({'is_admin': true}).eq('id', uid)` on `profiles`. The `guard_profiles_is_admin` trigger lets the `service_role` claim through.
   4. **Only then** `pumpWidget(const MyApp())`, because `AppShell` reads `is_admin` once at load.

   The service-role key is the local stack's (from `supabase status -o env`) and is never a production key. Patrol can do the same. Maestro would need `runScript` HTTP calls or an external pre-step.
6. **Cost on GitHub `ubuntu-latest` (CI follow-up #440)?** The repo is private, so it gets 2-core Linux runners at **$0.006/min** (after the Jan 2026 price cut; the Free plan includes 2,000 min/month).
   - Estimated Android job: ~10–12 min (Flutter/Java setup ~2, cold Gradle build ~4 (46.9s warm locally), KVM emulator boot ~2–3, test < 1) ≈ **$0.07/run**. It needs the usual KVM udev-rule step and `reactivecircus/android-emulator-runner@v2`.
   - Estimated web job: ~5–6 min ≈ **$0.04/run**. `ubuntu-latest` images ship Google Chrome + chromedriver (`$CHROMEWEBDRIVER`), so there is no download step.
   - Patrol adds Node + Playwright install time on web. Maestro adds its CLI install.
7. **Does the camera-permission dialog matter if the scanner is replaced by a barcode-injection seam?** No. In test mode, #430's seam keeps `mobile_scanner` from being built, so no permission is requested. Any flow that still needs the real camera can pre-grant it on Android (`adb -s <serial> shell pm grant com.example.app android.permission.CAMERA` after install). Web scanning is already manual-entry (#323). Native-dialog control, Patrol and Maestro's main advantage, is therefore not needed.

## Rejected alternatives

- **Patrol.** Rejected for now:
  - It adds a dependency, a global CLI with a version-compat matrix, and native Android instrumentation changes.
  - Web needs Node ≥ 18 + Playwright, which are absent on the dev box. Web screenshots are 9 days old (4.12.0).
  - Its headline benefit, native dialog control, is designed out by the #430 seam (Q7).

  It stays the designated fallback, because its tests are `integration_test`-compatible Dart.
- **Maestro.** Rejected:
  - Its Flutter web support is Beta, Chromium-only, with a fixed viewport and en-US locale (a poor fit for a Hebrew/RTL-first app).
  - It cannot see Flutter `Key`s, and it requires app-code changes (`ensureSemantics()` in `main`, Semantics identifiers everywhere).
  - It is black-box YAML, so it cannot inject in-process fakes (Gemini/GitHub/barcode seams, fake HTTP) or reuse existing Dart finders and fixtures.

## Host prerequisites (dev box, Ubuntu, no sudo)

Already present: Flutter 3.47.7, Android SDK at `/home/maortz/Android/Sdk` (emulator 37.2.12, `adb`), AVD `pixel` (android-37 google_apis x86_64), `/dev/kvm` (user in `kvm` group), Java.

**Chrome + matching chromedriver** (missing system-wide). Install Chrome for Testing into a user-local cache, one command at a time:

```bash
mkdir -p ~/.cache/chrome-for-testing/158.0.8127.107
curl -sSL -o ~/.cache/chrome-for-testing/158.0.8127.107/chrome-linux64.zip https://storage.googleapis.com/chrome-for-testing-public/158.0.8127.107/linux64/chrome-linux64.zip
curl -sSL -o ~/.cache/chrome-for-testing/158.0.8127.107/chromedriver-linux64.zip https://storage.googleapis.com/chrome-for-testing-public/158.0.8127.107/linux64/chromedriver-linux64.zip
unzip -q -o ~/.cache/chrome-for-testing/158.0.8127.107/chrome-linux64.zip -d ~/.cache/chrome-for-testing/158.0.8127.107
unzip -q -o ~/.cache/chrome-for-testing/158.0.8127.107/chromedriver-linux64.zip -d ~/.cache/chrome-for-testing/158.0.8127.107
~/.cache/chrome-for-testing/158.0.8127.107/chrome-linux64/chrome --version
~/.cache/chrome-for-testing/158.0.8127.107/chromedriver-linux64/chromedriver --version
```

To use a newer Stable, read the version and URLs from
`https://googlechromelabs.github.io/chrome-for-testing/last-known-good-versions-with-downloads.json` (`.channels.Stable`). Chrome and chromedriver **must share the exact version**.

Notes:
- On Ubuntu 23.10+, Chrome aborts with "No usable sandbox!" when launched by hand, because AppArmor restricts unprivileged userns. `flutter drive` already passes `--no-sandbox`, so no host change is needed.
- Fonts: `google_fonts` fetches Public Sans/Inter at runtime, and Flutter web downloads its Hebrew fallback font from the CDN. The PoC therefore needs network access and waits ~3s before the screenshot. #429 (bundled fonts) removes both.

## PoC run commands (from `app/`)

**Web (headless Chrome):**
```bash
# terminal 1 — leave running
~/.cache/chrome-for-testing/158.0.8127.107/chromedriver-linux64/chromedriver --port=4444
# terminal 2
flutter drive --driver=test_driver/integration_test.dart --target=integration_test/e2e_poc_test.dart \
  -d web-server --browser-name=chrome \
  --chrome-binary=$HOME/.cache/chrome-for-testing/158.0.8127.107/chrome-linux64/chrome \
  --headless --browser-dimension=412x915 --driver-port=4444
```

**Android (`pixel` AVD):**
```bash
adb devices   # reuse a running emulator if present; never kill one you did not start
$HOME/Android/Sdk/emulator/emulator -avd pixel -read-only -no-window -no-audio -no-boot-anim -no-snapshot-save -gpu swiftshader_indirect -port 5584 &
adb -s emulator-5584 wait-for-device shell 'while [ "$(getprop sys.boot_completed)" != "1" ]; do sleep 2; done'
flutter drive --driver=test_driver/integration_test.dart --target=integration_test/e2e_poc_test.dart -d emulator-5584
adb -s emulator-5584 emu kill
```
`-read-only` lets the AVD boot even when a stale `~/.android/avd/pixel.avd/*.lock` exists, or when another instance is running. It also never writes the AVD's state.

**Why the PoC does not call `main()`:** `main()` reads `SUPABASE_URL`/`SUPABASE_KEY` from `--dart-define`. With a dummy or unreachable URL, `AllergenService` fails, and `AppShell` shows the "לא ניתן לטעון את הנתונים" error screen instead of onboarding. The PoC instead initialises Supabase with a `MockClient` (`package:http/testing.dart`) that serves a 3-item allergen catalog, then pumps the real `MyApp`. Responses must set `request:`, because postgrest dereferences `response.request!`.

## PoC results

| Platform | Device | Result | Timing | Screenshot |
|---|---|---|---|---|
| Web | `web-server` + CfT Chrome 158.0.8127.107 headless, 412×915 | `All tests passed.` (driver result `{"result":"true","failureDetails":[]}`) | debug-service connect 21.9s; test itself a few seconds | `app/build/e2e_screenshots/onboarding_web.png` |
| Android | `pixel` AVD (android-37, x86_64), `emulator-5584` | `All tests passed.` (device log `00:04 +3: All tests passed!`) | assembleDebug 7.1s (warm Gradle cache), APK install 571ms, test ~4s | `app/build/e2e_screenshots/onboarding_android.png` |

Run on 2026-12-03, Flutter 3.47.7, branch `agent/issue-426-e2e-framework-spike`.
The black band in both screenshots is the app's 1×1 black placeholder `assets/images/onboarding_hero.jpg`, rendered as-is.

## Follow-ups this decision feeds

- #431 runner: wrap the two command blocks above (chromedriver lifecycle, emulator reuse/boot/kill) into `e2e-web` / `e2e-android`.
- #430: Keys on targets, barcode seam, freezable laser animation.
- #429: bundled fonts, removing the screenshot wait and the network dependency.
- The three placeholder tests in `app/integration_test/` (`full_flow_test.dart`, `offline_test.dart`, `search_filter_test.dart`) never initialise Supabase. The suites (#432–#435) should replace them.
