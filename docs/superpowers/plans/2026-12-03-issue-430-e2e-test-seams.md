# Issue #430: E2E test-mode seams Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make E2E runs hermetic and deterministic. A single compile-time switch (`--dart-define=E2E=true`) swaps Gemini and GitHub for recording fakes, turns off the camera, enables barcode injection through the real "barcode detected" path, freezes the Scan-tab laser animation, and pins "now" to an injectable clock. Stable `Key`s and `Semantics.identifier`s go on the widgets the E2E suites drive, with no visual change.

**Architecture:** A small immutable service graph, `AppServices`, sits above `MaterialApp` through an `InheritedWidget` (`AppServicesScope`). `ProductionAppServices` (const) is the fallback when no scope exists, so every existing widget test keeps today's behaviour. `E2EAppServices` and all fakes live in `app/lib/e2e/`, and exactly one production file (`app/lib/core/app_services_selector.dart`) imports them, behind `if (E2EConfig.enabled)`, a `const bool.fromEnvironment`. The compiler therefore drops every fake from builds without the flag. This is proven by a selector unit test, an import-isolation test, and a grep of the release web bundle. Real-client constructors (`IssueAiService.gemini`, `GitHubIssueService()` without an injected client) throw `StateError` when the flag is on.

**Tech Stack:** Flutter 3.47.7 / Dart ≥3.11, `flutter_test`, `package:http/testing.dart` (`MockClient`, already available via the `http` dependency), `mobile_scanner` 7 (`BarcodeCapture`/`Barcode`), `SharedPreferences` mocks. **No new pubspec dependencies.**

**Spec:** GitHub issue #430 (`gh issue view 430 --repo Maortz/allergy-detector`), part of epic #425. Framework context: PR #444 (`integration_test` + `flutter drive`, PoC pumps `const MyApp()`).

## Global Constraints

- **All work happens in worktree `W=/home/maortz/code/allergy-detector/.claude/worktrees/issue-430` on branch `agent/issue-430-e2e-test-seams`** (already created from `origin/master`). Never check out branches in `/home/maortz/code/allergy-detector`.
- **ONE shell command per Bash call.** No `&&`, `;`, `||` or pipes. Use `git -C W …` and `env -C W/app flutter …` / `env -C W/app dart …`. CWD resets between calls.
- Single switch: `--dart-define=E2E=true` → `E2EConfig.enabled` (`static const bool enabled = bool.fromEnvironment('E2E')`).
- Production builds unaffected: nothing under `app/lib/e2e/` reachable without the flag.
- With the flag on: zero requests to `generativelanguage.googleapis.com` / `api.github.com`; real-client construction throws `StateError`.
- Barcode injection must enter at the same `_handleBarcodeScan(BarcodeCapture)` method that `MobileScanner.onDetect` calls.
- `SearchScanScreen` idles in E2E mode only. Widget tests without a scope keep the perpetual laser. **Never `pumpAndSettle` in `app/test/widgets/screens/search_scan_screen_test.dart`.** Do not edit that file at all; E2E-mode tests go in a new file.
- Keys and Semantics must cause no visual change. Use `Semantics(container: true, identifier: …)` plus a `ValueKey<String>`, and never `label` (that would change screen-reader output).
- Services stay constructor-injected and are not singletons. Static services (`SearchCache`, `ScanHistoryService`, `FavoritesService`) receive `now` as an optional named `DateTime? now` param, matching the existing `ScanHistoryService.record(…, {DateTime? now})` pattern.
- Theme tokens only (`AppColors`/`AppSpacing`/`AppTypography`); Hebrew RTL-first; `const` constructors where possible; dispose and detach everything acquired in `initState`.
- Do NOT touch: `app/pubspec.yaml`, `app/lib/theme/**`, `app/test/flutter_test_config.dart`, the `main()` function body in `app/lib/main.dart` (PR #445), `ScannerService` and the `_retryCameraPermission` methods (PR #442), `CLAUDE.md`.
- Commit footer on every commit (as a second `-m` paragraph): `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.
- Never merge, never force-push, never touch `blocked` labels.

## Review Focus

1. **Barcode injected while the Add-Product wizard is pushed over the Scan tab.** Only the wizard (top-most attached surface) should get it. The Scan tab must not also navigate to product details. Pinned in Task 3 (LIFO unit test) and Task 9 (wizard-over-earlier-listener test).
2. **Injecting when no scanner surface is mounted.** This should fail loudly (`StateError`), not drop silently. Pinned in Task 3.
3. **A disposed screen leaks its injection handler.** After `SearchScanScreen` unmounts, inject must throw (nothing attached) and must not call a defunct `setState`. Pinned in Task 8.
4. **E2E flag on, but a fake passes an injected client to `GitHubIssueService`.** This must not throw (only the real `http.Client()` default throws). Pinned in Task 5.
5. **Hebrew issue title/body through the recording GitHub fake.** UTF-8 must round-trip exactly. Pinned in Task 3 and Task 6.

---

## File Structure

**Create (production, always compiled):**
- `app/lib/core/e2e_config.dart`: `E2EConfig.enabled` const switch.
- `app/lib/core/clock.dart`: `AppClock` interface + `SystemClock`.
- `app/lib/core/app_services.dart`: `AppServices` interface, `InjectedBarcodeSource` interface, `ProductionAppServices`.
- `app/lib/core/app_services_scope.dart`: `AppServicesScope` InheritedWidget.
- `app/lib/core/app_services_selector.dart`: `selectAppServices()`, the ONLY production importer of `lib/e2e/`.
- `app/lib/core/app_keys.dart`: `AppKeys` string-id constants (pure Dart).
- `app/lib/widgets/e2e_target.dart`: `E2ETarget` (Key + Semantics.identifier wrapper).

**Create (fakes, tree-shaken unless E2E):**
- `app/lib/e2e/manual_clock.dart`: `ManualClock`.
- `app/lib/e2e/barcode_injector.dart`: `BarcodeInjector`.
- `app/lib/e2e/scripted_ai_chat_session.dart`: `ScriptedAiChatSession` (fake Gemini).
- `app/lib/e2e/recording_github_backend.dart`: `RecordedIssue`, `RecordingGitHubBackend` (fake GitHub via `MockClient`).
- `app/lib/e2e/e2e_app_services.dart`: `E2EAppServices`.

**Modify:** `app/lib/main.dart` (MyApp only), `app/lib/services/{issue_ai_service,github_issue_service,search_cache}.dart`, `app/lib/screens/{ai_feedback_screen,search_scan_screen,add_product_screen,search_screen,home_screen,main_container,scan_history_screen,my_reviews_screen,contribution_history_screen,admin_brands_screen,product_details,onboarding_screen,onboarding_step_2_screen,community_review_screen,feedback_screen,drawer_user_screen,admin_navigation_drawer}.dart`, `app/lib/widgets/bottom_nav_bar.dart`.

**Tests (create):**
- `app/test/unit/core/app_services_test.dart`
- `app/test/unit/core/e2e_isolation_test.dart`
- `app/test/unit/e2e/e2e_fakes_test.dart`
- `app/test/e2e_mode/e2e_guards_test.dart` (meaningful only with `--dart-define=E2E=true`; skipped otherwise)
- `app/test/widgets/app_services_wiring_test.dart`
- `app/test/widgets/screens/ai_feedback_e2e_mode_test.dart`
- `app/test/unit/services/search_cache_clock_test.dart`
- `app/test/widgets/screens/search_scan_screen_e2e_mode_test.dart`
- `app/test/widgets/screens/add_product_e2e_mode_test.dart`
- `app/test/widgets/screens/clock_driven_ui_test.dart`
- `app/test/widgets/e2e_keys_test.dart`

---

### Task 1: Compile-time switch + clock primitives

**Files:**
- Create: `app/lib/core/e2e_config.dart`, `app/lib/core/clock.dart`, `app/lib/e2e/manual_clock.dart`
- Test: `app/test/unit/core/app_services_test.dart` (started here, extended in Task 2), `app/test/unit/e2e/e2e_fakes_test.dart` (started here)

**Interfaces:**
- Produces:
  - `abstract final class E2EConfig { static const bool enabled = bool.fromEnvironment('E2E'); }`
  - `abstract interface class AppClock { DateTime now(); }`
  - `final class SystemClock implements AppClock { const SystemClock(); }`: `now()` returns `DateTime.now()`.
  - `final class ManualClock implements AppClock { ManualClock(DateTime initial); DateTime now(); void advance(Duration by); void setNow(DateTime value); }`. `advance` asserts `!by.isNegative`.

- [ ] **Step 1: Write failing tests.**
  In `app/test/unit/core/app_services_test.dart`:
  - `test('E2E switch is off in a normal flutter test run', …)`: `expect(E2EConfig.enabled, isFalse)`.
  - `test('SystemClock tracks wall time', …)`: `before = DateTime.now(); n = const SystemClock().now(); after = DateTime.now();` then `expect(!n.isBefore(before) && !n.isAfter(after), isTrue)`.

  In `app/test/unit/e2e/e2e_fakes_test.dart`, `group('ManualClock')`:
  - `ManualClock(DateTime.utc(2026,1,15,9)).now()` equals `DateTime.utc(2026,1,15,9)`, and stays equal on a second call.
  - after `advance(const Duration(hours: 2))` → `DateTime.utc(2026,1,15,11)`.
  - after `setNow(DateTime.utc(2027))` → `DateTime.utc(2027)`.
- [ ] **Step 2: Run** `env -C W/app flutter test test/unit/core/app_services_test.dart test/unit/e2e/e2e_fakes_test.dart`. Expected: FAIL (compile errors, types undefined).
- [ ] **Step 3: Implement** the three files per Interfaces. Doc comments: `E2EConfig` explains that it is `const` so the compiler eliminates `if (E2EConfig.enabled)` branches. `ManualClock` is a fake used by E2E/tests only.
- [ ] **Step 4: Run** the same command. Expected: PASS.
- [ ] **Step 5: Commit.** Run `git -C W add app/lib/core/e2e_config.dart app/lib/core/clock.dart app/lib/e2e/manual_clock.dart app/test/unit/core/app_services_test.dart app/test/unit/e2e/e2e_fakes_test.dart`, then `git -C W commit -m "feat(e2e): compile-time E2E switch and injectable clock primitives (#430)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`.

### Task 2: `AppServices` graph, production implementation, scope

**Files:**
- Create: `app/lib/core/app_services.dart`, `app/lib/core/app_services_scope.dart`
- Test: `app/test/unit/core/app_services_test.dart` (extend)

**Interfaces:**
- Consumes: `AppClock`, `SystemClock` (Task 1); existing `IssueAiService`, `IssueAiService.isConfigured`, `IssueAiService.gemini({required DeviceContext deviceContext, String? apiKey})`, `GitHubIssueService({http.Client? client, String owner, String repo, String? token})`, `GitHubIssueService.isConfigured`, `DeviceContext`.
- Produces:
  ```dart
  /// Barcodes delivered without a camera (E2E only). The most recently
  /// attached handler receives each barcode; the returned callback detaches it.
  abstract interface class InjectedBarcodeSource {
    VoidCallback attach(ValueChanged<String> onBarcode);
  }

  abstract interface class AppServices {
    AppClock get clock;
    bool get cameraEnabled;          // false → screens never create a ScannerService
    bool get freezeAnimations;       // true → SearchScanScreen laser does not repeat
    InjectedBarcodeSource? get injectedBarcodes; // null in production
    bool get isIssueAiConfigured;
    bool get isGitHubIssueConfigured;
    IssueAiService createIssueAiService(DeviceContext deviceContext);
    GitHubIssueService createGitHubIssueService();
  }

  final class ProductionAppServices implements AppServices {
    const ProductionAppServices();
    // clock → const SystemClock(); cameraEnabled → true; freezeAnimations → false;
    // injectedBarcodes → null; isIssueAiConfigured → IssueAiService.isConfigured;
    // isGitHubIssueConfigured → GitHubIssueService.isConfigured;
    // createIssueAiService(c) → IssueAiService.gemini(deviceContext: c);
    // createGitHubIssueService() → GitHubIssueService().
  }

  class AppServicesScope extends InheritedWidget {
    const AppServicesScope({super.key, required this.services, required super.child});
    final AppServices services;
    /// Never registers a dependency (services are fixed for the app's lifetime),
    /// so it is safe in initState. Falls back to `const ProductionAppServices()`
    /// when no scope is mounted (plain widget tests).
    static AppServices of(BuildContext context);
    // updateShouldNotify → !identical(services, oldWidget.services)
  }
  ```
  `of` uses `context.getInheritedWidgetOfExactType<AppServicesScope>()?.services ?? const ProductionAppServices()`.

- [ ] **Step 1: Extend tests** in `app_services_test.dart`, `group('ProductionAppServices')`:
  - `clock` is `SystemClock`; `cameraEnabled` true; `freezeAnimations` false; `injectedBarcodes` null.
  - `isIssueAiConfigured == IssueAiService.isConfigured` and `isGitHubIssueConfigured == GitHubIssueService.isConfigured` (both false in tests).
  - `createGitHubIssueService()` `isA<GitHubIssueService>()`. Call `.close()` on it afterwards.

  `group('AppServicesScope')`, `testWidgets`:
  - `'falls back to production without a scope'`: pump `Builder(builder: (c) { captured = AppServicesScope.of(c); return const SizedBox(); })`, then `expect(captured, isA<ProductionAppServices>())`.
  - `'returns the provided services'`: wrap the same Builder in `AppServicesScope(services: fake, …)`, where `fake` is a local `class _StubServices implements AppServices` whose members all `throw UnimplementedError()` except `clock`. Then `expect(identical(captured, fake), isTrue)`.
- [ ] **Step 2: Run** `env -C W/app flutter test test/unit/core/app_services_test.dart`. Expected: FAIL (undefined).
- [ ] **Step 3: Implement** both files per Interfaces.
- [ ] **Step 4: Run** the same command. Expected: PASS.
- [ ] **Step 5: Commit** both lib files + test with `"feat(core): AppServices graph and AppServicesScope with production fallback (#430)"` + footer.

### Task 3: E2E fakes (barcode injector, fake Gemini, recording GitHub, E2EAppServices)

**Files:**
- Create: `app/lib/e2e/barcode_injector.dart`, `app/lib/e2e/scripted_ai_chat_session.dart`, `app/lib/e2e/recording_github_backend.dart`, `app/lib/e2e/e2e_app_services.dart`
- Test: `app/test/unit/e2e/e2e_fakes_test.dart` (extend)

**Interfaces:**
- Consumes: Task 1 and Task 2 types; existing `AiChatSession`, `IssueAiService(AiChatSession)`, `IssueAiService.finalMarkdownTag`, `GitHubIssueService(client:, token:)`.
- Produces:
  - `class BarcodeInjector implements InjectedBarcodeSource`:
    - `attach(...)` pushes a private identity-compared `_Attachment` onto a list. The returned closure removes exactly that attachment.
    - `bool get hasListener`.
    - `void inject(String barcode)` delivers to the **last** attached handler only (LIFO). With none attached it throws `StateError('BarcodeInjector.inject("$barcode"): no scanner surface is attached')`.
  - `class ScriptedAiChatSession implements AiChatSession`:
    - `ScriptedAiChatSession({List<String> script = defaultScript})`.
    - `List<String> get sentMessages` (unmodifiable view).
    - `send` records the message and returns `script[min(turn, script.length-1)]`.
    - Constants (exact copy):
      - `static const String clarifyingQuestion = 'תודה! באיזה מסך זה קרה, ומה ציפית שיקרה?';`
      - `static const String finalIssueTitle = 'דיווח בדיקה אוטומטית (E2E)';`
      - `static const String finalMarkdown = '${IssueAiService.finalMarkdownTag}\n# $finalIssueTitle\n\n## תיאור\nדיווח שנוצר על ידי Gemini מדומה במצב E2E.';`
      - `static const List<String> defaultScript = [clarifyingQuestion, finalMarkdown];`
  - `@immutable class RecordedIssue { const RecordedIssue({required this.uri, required this.title, required this.body}); final Uri uri; final String title; final String body; }`
  - `class RecordingGitHubBackend`:
    - `static const int firstIssueNumber = 9001;`
    - `List<RecordedIssue> get issues` (unmodifiable).
    - `http.Client createClient()` returns a fresh `MockClient`. The client decodes `request.body` JSON (`title`, `body`), appends a `RecordedIssue(uri: request.url, …)`, and returns `http.Response(jsonEncode({'number': n, 'html_url': 'https://example.invalid/e2e/issues/$n'}), 201, request: request)`, where `n = firstIssueNumber + issues.length - 1`.
  - `class E2EAppServices implements AppServices`:
    - `E2EAppServices({ManualClock? clock, List<String> aiScript = ScriptedAiChatSession.defaultScript})`.
    - `static final DateTime defaultNow = DateTime.utc(2026, 1, 15, 9);`
    - `static const String fakeGitHubToken = 'e2e-fake-github-token';` (sentinel for the bundle grep in Task 13).
    - `@override final ManualClock clock` (defaults to `ManualClock(defaultNow)`).
    - `final BarcodeInjector barcodeInjector = BarcodeInjector();`
    - `final RecordingGitHubBackend gitHub = RecordingGitHubBackend();`
    - `ScriptedAiChatSession? get lastAiSession`.
    - `cameraEnabled` → false; `freezeAnimations` → true; `injectedBarcodes` → `barcodeInjector`; both `is…Configured` → true.
    - `createIssueAiService(_)` → a new `ScriptedAiChatSession(script: aiScript)`, stored as `lastAiSession`, wrapped in `IssueAiService(session)`.
    - `createGitHubIssueService()` → `GitHubIssueService(client: gitHub.createClient(), token: fakeGitHubToken)`.

- [ ] **Step 1: Write failing tests** in `e2e_fakes_test.dart`:
  - `group('BarcodeInjector')`:
    - `'inject with nothing attached throws StateError'`: `expect(() => BarcodeInjector().inject('1'), throwsStateError)`.
    - `'delivers only to the most recently attached handler (LIFO)'`: attach `a` then `b` (each appends to its own list), `inject('729')`, then `expect(a, isEmpty)` and `expect(b, ['729'])`. Call `detachB()`, `inject('730')`, then `expect(a, ['730'])`.
    - `'detaching one of two identical handlers keeps the other'`: attach the same closure twice, call the first detach, then `inject('1')` delivers once, and `hasListener` is true.
  - `group('ScriptedAiChatSession via IssueAiService')`:
    - `final ai = IssueAiService(ScriptedAiChatSession());`
    - First `send('א')` → `isFinal false`, `text == ScriptedAiChatSession.clarifyingQuestion`.
    - Second `send('ב')` → `isFinal true`, `text.startsWith('# ${ScriptedAiChatSession.finalIssueTitle}')`.
    - A third send repeats the final reply.
    - `sentMessages == ['א','ב','ג']` (on the session instance).
  - `group('RecordingGitHubBackend via real GitHubIssueService')`:
    - `final backend = RecordingGitHubBackend(); final gh = GitHubIssueService(client: backend.createClient(), token: 't');`
    - `await gh.createIssue(title: 'כותרת', body: 'גוף בעברית')` → `number == 9001`.
    - `backend.issues.single`: `title == 'כותרת'`, `body == 'גוף בעברית'`, `uri.host == 'api.github.com'`, `uri.path == '/repos/Maortz/allergy-detector/issues'`.
    - A second create gives `9002`.
  - `group('E2EAppServices')`:
    - Defaults: `cameraEnabled false`, `freezeAnimations true`, `identical(injectedBarcodes, barcodeInjector)`, `clock.now() == DateTime.utc(2026,1,15,9)`, both configured flags true.
    - `createIssueAiService(DeviceContext.unknown)` sets `lastAiSession` non-null.
    - `createGitHubIssueService().createIssue(...)` is recorded in `gitHub.issues`.
- [ ] **Step 2: Run** `env -C W/app flutter test test/unit/e2e/e2e_fakes_test.dart`. Expected: FAIL (undefined).
- [ ] **Step 3: Implement** the four files per Interfaces. Every file's header doc says it is an E2E-only fake reached solely via `selectAppServices()` under `--dart-define=E2E=true`.
- [ ] **Step 4: Run** the same command. Expected: PASS.
- [ ] **Step 5: Commit** with `"feat(e2e): recording GitHub, scripted Gemini, barcode injector and E2EAppServices fakes (#430)"` + footer.

### Task 4: Selector, import isolation, MyApp wiring

**Files:**
- Create: `app/lib/core/app_services_selector.dart`
- Modify: `app/lib/main.dart` (only the `MyApp` class + one import line; NOT `main()`)
- Test: `app/test/unit/core/e2e_isolation_test.dart`, `app/test/unit/core/app_services_test.dart` (extend), `app/test/widgets/app_services_wiring_test.dart`

**Interfaces:**
- Consumes: Tasks 1–3.
- Produces:
  - `AppServices selectAppServices()`. Body, exactly:
    ```dart
    if (E2EConfig.enabled) {
      return E2EAppServices();
    }
    return const ProductionAppServices();
    ```
    The doc comment states this file is the only production importer of `lib/e2e/` and that the const condition makes dart2js/AOT drop the E2E branch.
  - `MyApp({super.key, this.services})`, with `final AppServices? services;` documented as: "null → `selectAppServices()`; E2E tests pass their own `E2EAppServices` to inspect it". `const MyApp()` must still compile, because PR #444's PoC uses it.
  - `_MyAppState`:
    - `late final AppServices _services;` assigned in `initState` as `widget.services ?? selectAppServices()`.
    - `build` returns `AppServicesScope(services: _services, child: <existing Directionality(MaterialApp…) tree unchanged>)`.
  - Add `import 'core/app_services_scope.dart';` and `import 'core/app_services.dart';` and `import 'core/app_services_selector.dart';` directly **after** `import 'screens/main_container.dart';`. This keeps them away from the `theme/` import lines that PR #445 edits.

- [ ] **Step 1: Write failing tests.**
  - `app_services_test.dart` `group('selectAppServices (flag off)')`: `expect(selectAppServices(), isA<ProductionAppServices>())` and `expect(selectAppServices(), isNot(isA<E2EAppServices>()))`. This is the AC's "unit test of the selector".
  - `e2e_isolation_test.dart`:
    - `test('only app_services_selector.dart imports lib/e2e/ from production code', …)`:
      - Walk `Directory('lib').listSync(recursive: true)` `.dart` files (normalise `\` → `/`).
      - For each import, match `RegExp(r'''^import\s+['"]([^'"]+)['"]''', multiLine: true)`.
      - Flag the file if `path.split('/').contains('e2e')`.
      - Skip files whose path starts with `lib/e2e/`.
      - `expect(offenders, ['lib/core/app_services_selector.dart'])`.
    - `test('selector guards the E2E branch with the const switch', …)`: the selector source `contains('if (E2EConfig.enabled)')`.
  - `app_services_wiring_test.dart`:
    - `setUp(() => SharedPreferences.setMockInitialValues({}))`.
    - `testWidgets('MyApp exposes injected services to the tree', …)`: `final s = E2EAppServices(); await tester.pumpWidget(MyApp(services: s));` then `expect(identical(AppServicesScope.of(tester.element(find.byType(AppShell))), s), isTrue)`.
    - `testWidgets('const MyApp() selects production services when the flag is off', …)`: same check, `isA<ProductionAppServices>()`.
    - Use only `pumpWidget` (no `pumpAndSettle`; AppShell shows a spinner). `AppShell`'s Supabase access is inside a `try` and fails closed.
- [ ] **Step 2: Run** `env -C W/app flutter test test/unit/core test/widgets/app_services_wiring_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement** the selector and the `MyApp` changes.
- [ ] **Step 4: Run** the same command. Expected: PASS.
- [ ] **Step 5: Commit** with `"feat(app): select AppServices from the E2E switch and scope them above MaterialApp (#430)"` + footer.

### Task 5: Real-client guards in E2E mode

**Files:**
- Modify: `app/lib/services/issue_ai_service.dart` (`IssueAiService.gemini` factory), `app/lib/services/github_issue_service.dart` (constructor initializer)
- Test: `app/test/e2e_mode/e2e_guards_test.dart`

**Interfaces:**
- Consumes: `E2EConfig` (import `../core/e2e_config.dart`), `selectAppServices`, `E2EAppServices`.
- Produces:
  - `IssueAiService.gemini` throws at its first line when `E2EConfig.enabled`, before any `GenerativeModel` is built: `StateError('IssueAiService.gemini() is forbidden in E2E mode (#430): use AppServices.createIssueAiService')`.
  - `GitHubIssueService` constructor: `_client = client ?? _createDefaultClient()`. Add `static http.Client _createDefaultClient()`, which throws `StateError('GitHubIssueService without an injected client is forbidden in E2E mode (#430)')` when `E2EConfig.enabled`, else returns `http.Client()`.

- [ ] **Step 1: Write the test file.**
  - Top-level `const String? _skip = E2EConfig.enabled ? null : 'Run with --dart-define=E2E=true';`
  - `group('E2E mode guards', () { … }, skip: _skip)` containing:
    - `selectAppServices()` `isA<E2EAppServices>()`.
    - `expect(() => IssueAiService.gemini(deviceContext: DeviceContext.unknown), throwsStateError)`.
    - `expect(() => GitHubIssueService(), throwsStateError)`.
    - `'an injected client is allowed (fakes path)'`: `GitHubIssueService(client: MockClient((r) async => http.Response('{}', 201)), token: 't')` returns normally. This is Review Focus 4.
    - `'E2E services make no real client'`: `E2EAppServices().createGitHubIssueService()` and `.createIssueAiService(DeviceContext.unknown)` return normally.
- [ ] **Step 2: Run** `env -C W/app flutter test --dart-define=E2E=true test/e2e_mode/e2e_guards_test.dart`. Expected: FAIL. The two `throwsStateError` expectations fail, because no guard exists yet.
- [ ] **Step 3: Implement** both guards per Interfaces.
- [ ] **Step 4: Run** the Step 2 command again. Expected: PASS (5 tests). Then run `env -C W/app flutter test test/e2e_mode/e2e_guards_test.dart test/unit/services/github_issue_service_test.dart test/unit/services/issue_ai_service_test.dart`. Expected: the group is skipped (not failed) and the existing service tests PASS.
- [ ] **Step 5: Commit** with `"feat(services): forbid real Gemini/GitHub clients in E2E mode (#430)"` + footer.

### Task 6: AiFeedbackScreen resolves AI/GitHub through AppServices

**Files:**
- Modify: `app/lib/screens/ai_feedback_screen.dart` (`_AiFeedbackScreenState`: `_configured`, `initState`, `_initAi`)
- Test: `app/test/widgets/screens/ai_feedback_e2e_mode_test.dart`

**Interfaces:**
- Consumes: `AppServicesScope.of`, `AppServices.isIssueAiConfigured/isGitHubIssueConfigured/createIssueAiService/createGitHubIssueService`, `E2EAppServices`, `ScriptedAiChatSession` constants, `RecordingGitHubBackend.firstIssueNumber`.
- Produces (behaviour):
  - Add `late final AppServices _services;`, assigned first in `initState`.
  - `_github = widget.githubService ?? _services.createGitHubIssueService();`
  - `_configured` becomes `(widget.aiService != null || _services.isIssueAiConfigured) && (widget.githubService != null || _services.isGitHubIssueConfigured)`.
  - `_initAi`: replace the `IssueAiService.isConfigured` check with `_services.isIssueAiConfigured`, and `IssueAiService.gemini(deviceContext: context)` with `_services.createIssueAiService(context)`.
  - The injected-service paths and the dispose (`_github.close()`) are unchanged.

- [ ] **Step 1: Write the failing test.**
  - Add a local `class _StubDeviceContextService extends DeviceContextService { @override Future<DeviceContext> gather() async => DeviceContext.unknown; }`.
  - `testWidgets('E2E services drive the full report flow with no real clients', …)`:
    - `final s = E2EAppServices();`
    - Pump `AppServicesScope(services: s, child: MaterialApp(theme: buildAppTheme(), home: AiFeedbackScreen(deviceContextService: _StubDeviceContextService())))`, then `pumpAndSettle`.
    - Expect the chat to be visible: `find.text('העוזר החכם אינו מוגדר בגרסה זו.')` findsNothing.
    - Enter `'הכפתור לא עובד'` via `find.byType(TextField)`, tap `find.byType(IconButton)`, then `pumpAndSettle`. Expect `find.text(ScriptedAiChatSession.clarifyingQuestion)` findsOneWidget.
    - Enter `'במסך הסריקה'`, tap send, `pumpAndSettle`. Expect `find.text('צור דיווח')` findsOneWidget.
    - Tap `'צור דיווח'`, `pumpAndSettle`.
    - `expect(s.gitHub.issues.single.title, ScriptedAiChatSession.finalIssueTitle)`.
    - `expect(s.gitHub.issues.single.body, startsWith('# ${ScriptedAiChatSession.finalIssueTitle}'))`.
    - `expect(find.text('הדיווח נפתח בהצלחה (#9001).'), findsOneWidget)`.
    - `expect(s.lastAiSession!.sentMessages, ['הכפתור לא עובד', 'במסך הסריקה'])`.
- [ ] **Step 2: Run** `env -C W/app flutter test test/widgets/screens/ai_feedback_e2e_mode_test.dart`. Expected: FAIL (the unconfigured message shows, because the static `isConfigured` is false).
- [ ] **Step 3: Implement** per Produces.
- [ ] **Step 4: Run** `env -C W/app flutter test test/widgets/screens/ai_feedback_e2e_mode_test.dart test/widgets/screens/ai_feedback_screen_test.dart`. Expected: PASS. The existing unconfigured test still passes through the production fallback.
- [ ] **Step 5: Commit** with `"feat(feedback): AI feedback screen resolves Gemini/GitHub via AppServices (#430)"` + footer.

### Task 7: SearchCache accepts an injected `now`

**Files:**
- Modify: `app/lib/services/search_cache.dart` (`save`, `load`, `isStale`, `saveBarcode`, `loadBarcode`)
- Test: `app/test/unit/services/search_cache_clock_test.dart`

**Interfaces:**
- Produces:
  - `save(String query, List<Product> products, {DateTime? now})`
  - `load(String query, {DateTime? now})`
  - `isStale({DateTime? now})`
  - `saveBarcode(String barcode, Product product, {DateTime? now})`
  - `loadBarcode(String barcode, {DateTime? now})`

  Each uses `final reference = now ?? DateTime.now();` in place of every `DateTime.now()`. Writes store `reference.toUtc().toIso8601String()`. Doc line: "[now] is injectable for deterministic tests / E2E; defaults to `DateTime.now()`."

- [ ] **Step 1: Write failing tests.**
  - `setUp(() => SharedPreferences.setMockInitialValues({}))`.
  - `t0 = DateTime.utc(2026,1,15,9)`, `const p = Product(id: 'p1', nameHe: 'מוצר', barcode: '729')`.
  - Barcode cache: `saveBarcode('729', p, now: t0)`. Then `loadBarcode('729', now: t0.add(Duration(minutes: 29)))` → `id == 'p1'`, and `loadBarcode('729', now: t0.add(Duration(minutes: 31)))` → null.
  - Text cache: `save('חלב', [p], now: t0)`. Then `load('חלב', now: t0.add(29m))` has length 1, and `load('חלב', now: t0.add(31m))` is null.
  - `isStale(now: t0.add(29m))` false; `isStale(now: t0.add(31m))` true.
- [ ] **Step 2: Run** `env -C W/app flutter test test/unit/services/search_cache_clock_test.dart`. Expected: FAIL (no named param `now`).
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `env -C W/app flutter test test/unit/services/search_cache_clock_test.dart test/unit/services/search_cache_barcode_test.dart`. Expected: PASS.
- [ ] **Step 5: Commit** with `"feat(cache): injectable now for SearchCache TTL (#430)"` + footer.

### Task 8: SearchScanScreen: camera gate, frozen laser, barcode injection, clock

**Files:**
- Modify: `app/lib/screens/search_scan_screen.dart` (`initState`, `dispose`, `_handleBarcodeScan`, `_buildSafetyTipSection`; add `import 'dart:async';` plus the core imports). Do NOT touch `_retryCameraPermission` (PR #442 rewrites it; it is unreachable in E2E because no camera is mounted).
- Test: `app/test/widgets/screens/search_scan_screen_e2e_mode_test.dart` (new; `pumpAndSettle` is allowed here **only** under an E2E scope)

**Interfaces:**
- Consumes: `AppServicesScope.of`, `AppServices.cameraEnabled/freezeAnimations/injectedBarcodes/clock`, `SearchCache.loadBarcode/saveBarcode(…, now:)`, `ScanHistoryService.record(…, now:)`.
- Produces (behaviour):
  - New fields: `late final AppServices _services;` and `VoidCallback? _detachInjectedBarcodes;`.
  - `initState`:
    - `_services = AppServicesScope.of(context);` first.
    - The scanner block condition becomes `if (!kIsWeb && _services.cameraEnabled)`.
    - The laser controller is created without the cascade. Then `if (!_services.freezeAnimations) _laserController.repeat(reverse: true);`.
    - `_detachInjectedBarcodes = _services.injectedBarcodes?.attach(_onInjectedBarcode);`
  - `void _onInjectedBarcode(String barcode) => unawaited(_handleBarcodeScan(BarcodeCapture(barcodes: [Barcode(rawValue: barcode)])));`. Doc: "same path as `MobileScanner.onDetect`".
  - `dispose` calls `_detachInjectedBarcodes?.call();` before disposing the controllers.
  - `_handleBarcodeScan`: take `final now = _services.clock.now();` once, after the guard, and pass `now:` to `SearchCache.loadBarcode`, `SearchCache.saveBarcode` and `ScanHistoryService.record`.
  - Safety tip uses `_services.clock.now().day`.

- [ ] **Step 1: Write failing tests** in the new file.
  - Copy the `_FakeProductService` pattern from `search_scan_screen_test.dart` (subclass `ProductService` with a direct `SupabaseClient('http://localhost','anon-key', authOptions: const AuthClientOptions(autoRefreshToken: false))`; record `lastBarcode`).
  - `Widget host(AppServices? s, {ProductService? ps})` builds `MaterialApp(home: Scaffold(body: SearchScanScreen(userProfile: TestFixtures.sampleProfile, allergens: TestFixtures.sampleAllergens, currentNavIndex: 1, onNavIndexChanged: (_) {}, productService: ps, mobileScannerBuilder: (_, _) => const SizedBox.shrink())))`, wrapped in `AppServicesScope` when `s != null`.
  - `setUp(() => SharedPreferences.setMockInitialValues({}))`.
  - `'reaches an idle frame in E2E mode'`: pump `host(E2EAppServices())`, then `await tester.pumpAndSettle()` (must complete), then `expect(tester.binding.hasScheduledFrame, isFalse)`.
  - `'does not start the camera in E2E mode'`: `expect(find.text('הצמד את הברקוד למצלמה'), findsOneWidget)` (the placeholder shows only when the controller is null).
  - `'without a scope the laser still animates (widget tests unchanged)'`: pump `host(null)`, then `await tester.pump()`, then `expect(tester.binding.hasScheduledFrame, isTrue)`. Never `pumpAndSettle` in this test.
  - `'injected barcode follows the camera-scan path with the injected clock'`:
    - `s = E2EAppServices(clock: ManualClock(DateTime.utc(2026,1,16,9)))`, `ps = _FakeProductService(product: const Product(id: 'prod-e2e', nameHe: 'מוצר בדיקה', barcode: '7290000000001'))`.
    - Pump, then `s.barcodeInjector.inject('7290000000001')`, then `pumpAndSettle`.
    - `expect(ps.lastBarcode, '7290000000001')`.
    - `expect(find.byType(ProductDetailsScreen), findsOneWidget)`.
    - `history = await ScanHistoryService.recentScans()`: `history.single.productId == 'prod-e2e'` and `history.single.scannedAt == DateTime.utc(2026,1,16,9)`.
  - `'safety tip is chosen from the injected clock'`: clock `DateTime.utc(2026,1,16,9)` (day 16 % 3 = 1) → `find.text('בדוק את רשימת המרכיבים בזהירות')` findsOneWidget.
  - `'detaches its injection handler on dispose'` (Review Focus 3): pump with `s`, then `await tester.pumpWidget(const SizedBox())`, then `expect(s.barcodeInjector.hasListener, isFalse)` and `expect(() => s.barcodeInjector.inject('1'), throwsStateError)`.
- [ ] **Step 2: Run** `env -C W/app flutter test test/widgets/screens/search_scan_screen_e2e_mode_test.dart`. Expected: FAIL. The idle test times out or reports frames still scheduled, and injection throws `StateError` (nothing attached).
- [ ] **Step 3: Implement** per Produces.
- [ ] **Step 4: Run** `env -C W/app flutter test test/widgets/screens/search_scan_screen_e2e_mode_test.dart test/widgets/screens/search_scan_screen_test.dart`. Expected: PASS (the existing file is unchanged and still green).
- [ ] **Step 5: Commit** with `"feat(scan): E2E camera gate, frozen laser, barcode injection and clock on SearchScanScreen (#430)"` + footer.

### Task 9: AddProductWizard: camera gate + barcode injection

**Files:**
- Modify: `app/lib/screens/add_product_screen.dart` (`AddProductWizardState.initState`, `dispose`; the core imports). Do NOT touch `_retryCameraPermission` (PR #442).
- Test: `app/test/widgets/screens/add_product_e2e_mode_test.dart`

**Interfaces:**
- Consumes: as in Task 8.
- Produces (behaviour):
  - Add `late final AppServices _services;` and `VoidCallback? _detachInjectedBarcodes;`.
  - `initState`: `_services = AppServicesScope.of(context);`. Wrap the existing two scanner lines in `if (_services.cameraEnabled) { … }`. Then add `_detachInjectedBarcodes = _services.injectedBarcodes?.attach((code) => _handleBarcodeScan(BarcodeCapture(barcodes: [Barcode(rawValue: code)])));`.
  - `dispose`: `_detachInjectedBarcodes?.call();` before `_scannerService?.dispose()`. The existing `?.` already handles a null `_scannerService`.

- [ ] **Step 1: Write failing tests.**
  - `host(E2EAppServices s)` = `AppServicesScope(services: s, child: MaterialApp(localizationsDelegates: [GlobalMaterialLocalizations.delegate, GlobalWidgetsLocalizations.delegate], home: AddProductWizard(allergens: TestFixtures.sampleAllergens, brands: const ['תנובה'])))`.
  - `'no MobileScanner is mounted in E2E mode'`: `expect(find.byType(MobileScanner), findsNothing)`.
  - `'injected barcode pre-fills the barcode field'`: `s.barcodeInjector.inject('7290000000002'); await tester.pump();` then `expect(find.text('7290000000002'), findsOneWidget)`.
  - `'wizard pushed above an earlier listener receives the barcode (LIFO)'` (Review Focus 1):
    - `final earlier = <String>[]; final detach = s.barcodeInjector.attach(earlier.add);`
    - Pump host, then `inject('7290000000003')`, then `pump`. Expect `earlier` is empty and the field shows the barcode.
    - `await tester.pumpWidget(const SizedBox())`, then `inject('7290000000004')`, then `expect(earlier, ['7290000000004'])`, then `detach()`.
- [ ] **Step 2: Run** `env -C W/app flutter test test/widgets/screens/add_product_e2e_mode_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** `env -C W/app flutter test test/widgets/screens/add_product_e2e_mode_test.dart test/widgets/screens/add_product_screen_test.dart test/add_product_test.dart`. Expected: PASS.
- [ ] **Step 5: Commit** with `"feat(add-product): E2E camera gate and barcode injection in the wizard (#430)"` + footer.

### Task 10: Clock through the remaining time-dependent UI

**Files:**
- Modify:
  - `app/lib/screens/search_screen.dart`: add an optional `final ProductService? productService;` ctor param. Replace the field initializer with `late final ProductService _productService = widget.productService ?? ProductService(Supabase.instance.client);`. Add `late final AppClock _clock;` set in `initState` from `AppServicesScope.of(context).clock`. Pass `now: _clock.now()` to all 3 `SearchCache` calls and to `ScanHistoryService.record`.
  - `app/lib/screens/home_screen.dart`: `_greeting` uses `AppServicesScope.of(context).clock.now().hour`.
  - `app/lib/screens/main_container.dart`: in both `_recentActivity` and `_recentScans`, compute `final now = AppServicesScope.of(context).clock.now();` once and call `e.relativeTime(now)`.
  - `app/lib/screens/scan_history_screen.dart`: `_ScanHistoryRow` uses `entry.relativeTime(AppServicesScope.of(context).clock.now())`.
  - `app/lib/screens/my_reviews_screen.dart` and `app/lib/screens/contribution_history_screen.dart`: `relativeTimeHe(x.submittedAt, AppServicesScope.of(context).clock.now())`.
  - `app/lib/screens/admin_brands_screen.dart`: `_BrandRowCard._metadataLine` getter becomes `String _metadataLine(DateTime now)`, called as `_metadataLine(AppServicesScope.of(context).clock.now())`.
  - `app/lib/screens/product_details.dart`: `_toggleFavorite` captures `final now = AppServicesScope.of(context).clock.now();` before the first `await` and passes `FavoritesService.add(product, now: now)`.
- Test: `app/test/widgets/screens/clock_driven_ui_test.dart`

**Interfaces:**
- Consumes: `AppServicesScope.of(context).clock` (Task 2), `ManualClock`/`E2EAppServices` (Tasks 1/3), `SearchCache(…, now:)` (Task 7).
- Out of scope (state this in the PR body): server-side write timestamps (`BrandService.last_updated`, `CommunityReviewController.reviewed_at`, `CommunityService.last_reviewed_at`) keep `DateTime.now()`. They are data writes rather than UI, and `relativeTimeHe` already clamps future timestamps to "זה עתה".

- [ ] **Step 1: Write failing tests.**
  - `Widget scoped(DateTime now, Widget child)` = `AppServicesScope(services: E2EAppServices(clock: ManualClock(now)), child: MaterialApp(home: Scaffold(body: child)))`.
  - `'home greeting follows the injected clock'`: `HomeScreen` with the same args as `home_screen_test.dart`'s `createWidgetUnderTest`. At `DateTime.utc(2026,1,15,8)` → `find.text('בוקר טוב,')`. At `DateTime.utc(2026,1,15,20)` → `find.text('ערב טוב,')`. Use two separate `testWidgets`.
  - `'scan history relative time follows the injected clock'`:
    - `SharedPreferences.setMockInitialValues({})`.
    - `await ScanHistoryService.record(const Product(id: 'p1', nameHe: 'מוצר בדיקה'), const UserProfile(), now: DateTime.utc(2026,1,15,9))`.
    - Pump `scoped(DateTime.utc(2026,1,15,11), const ScanHistoryScreen())`, then `pumpAndSettle`.
    - `expect(find.text('לפני שעתיים'), findsOneWidget)`.
- [ ] **Step 2: Run** `env -C W/app flutter test test/widgets/screens/clock_driven_ui_test.dart`. Expected: FAIL (greeting and relative time follow the wall clock).
- [ ] **Step 3: Implement** all modifications listed under Files.
- [ ] **Step 4: Run** `env -C W/app flutter test test/widgets/screens/clock_driven_ui_test.dart test/widgets/screens/home_screen_test.dart test/widgets/screens/admin_brands_screen_test.dart test/search_screen_test.dart test/widgets/screens/product_details_screen_test.dart`. Expected: PASS.
- [ ] **Step 5: Commit** with `"feat(ui): drive time-dependent UI from the injectable clock (#430)"` + footer.

### Task 11: `AppKeys` + `E2ETarget`

**Files:**
- Create: `app/lib/core/app_keys.dart`, `app/lib/widgets/e2e_target.dart`
- Test: `app/test/widgets/e2e_keys_test.dart` (started here)

**Interfaces:**
- Produces:
  - `abstract final class AppKeys` (pure Dart, no Flutter import). Exact ids:

    | Member | Value |
    |---|---|
    | `navHome` / `navScan` / `navCommunity` / `navFavorites` | `'nav.home'` / `'nav.scan'` / `'nav.community'` / `'nav.favorites'` |
    | `navMenu` | `'nav.menu'` |
    | `userDrawerRow(String destination)` | `'drawer.user.$destination'` |
    | `adminDrawerRow(String destination)` | `'drawer.admin.$destination'` |
    | `onboardingAllergen(String allergenId)` | `'onboarding.allergen.$allergenId'` |
    | `onboardingContinue` / `onboardingFinish` | `'onboarding.continue'` / `'onboarding.finish'` |
    | `scanSearchEntry` / `scanManualBarcode` | `'scan.searchEntry'` / `'scan.manualBarcode'` |
    | `searchField` | `'search.field'` |
    | `searchResultRow(String productId)` | `'search.result.$productId'` |
    | `productStatus(String status)` | `'product.status.$status'` (status = `AllergenStatus.name`) |
    | `productFavorite` / `productReport` | `'product.favorite'` / `'product.report'` |
    | `wizardStep(int step)` | `'wizard.step.$step'` |
    | `wizardBarcode` / `wizardName` / `wizardBrand` | `'wizard.barcode'` / `'wizard.name'` / `'wizard.brand'` |
    | `wizardContinue` / `wizardBack` / `wizardSubmit` | `'wizard.continue'` / `'wizard.back'` / `'wizard.submit'` |
    | `wizardContainsAllergen(String id)` / `wizardMayContainAllergen(String id)` | `'wizard.contains.$id'` / `'wizard.mayContain.$id'` |
    | `reviewApprove` / `reviewReject` | `'review.approve'` / `'review.reject'` |
    | `feedbackSubmit` | `'feedback.submit'` |
    | `aiFeedbackInput` / `aiFeedbackSend` / `aiFeedbackCreateIssue` | `'aiFeedback.input'` / `'aiFeedback.send'` / `'aiFeedback.createIssue'` |

  - `class E2ETarget extends StatelessWidget { const E2ETarget({super.key, required this.id, required this.child}); final String id; final Widget child; }`. `build` returns `Semantics(key: ValueKey<String>(id), container: true, identifier: id, child: child)`. Doc: no paint/layout effect, and `identifier` is not announced by screen readers.

- [ ] **Step 1: Write failing tests** in `e2e_keys_test.dart`, `group('E2ETarget')`:
  - `'exposes a ValueKey and a semantics identifier'`: pump `MaterialApp(home: Center(child: E2ETarget(id: 'x.y', child: SizedBox(width: 40, height: 20))))`. Then `find.byKey(const ValueKey<String>('x.y'))` findsOneWidget and `find.bySemanticsIdentifier('x.y')` findsOneWidget.
  - `'does not change layout'`: `tester.getSize(find.byKey(const ValueKey<String>('x.y')))` equals `const Size(40, 20)`, and `tester.getTopLeft` of the key equals `tester.getTopLeft(find.byType(SizedBox).last)`.
  - `'AppKeys ids are stable'`: `expect(AppKeys.productStatus('avoid'), 'product.status.avoid')`, `expect(AppKeys.wizardStep(3), 'wizard.step.3')`, `expect(AppKeys.navScan, 'nav.scan')`.
- [ ] **Step 2: Run** `env -C W/app flutter test test/widgets/e2e_keys_test.dart`. Expected: FAIL (undefined).
- [ ] **Step 3: Implement** both files.
- [ ] **Step 4: Run** the same command. Expected: PASS.
- [ ] **Step 5: Commit** with `"feat(e2e): AppKeys ids and E2ETarget key+semantics wrapper (#430)"` + footer.

### Task 12: Apply keys to the flow widgets (no visual change)

**Files:** modify each file below, wrapping the named widget **in place** as `E2ETarget(id: …, child: <existing widget>)`. Put the wrapper inside any existing `Expanded`/`SizedBox`/`Padding` parent, so the parent types and the order of `Row`/`Column` children are unchanged. Add imports `../core/app_keys.dart` and `../widgets/e2e_target.dart` (for widgets: `../core/app_keys.dart` and `e2e_target.dart`).

| File | Wrap | id |
|---|---|---|
| `lib/widgets/bottom_nav_bar.dart` | each of the 4 `NavigationDestination`s (list order) | `navHome`, `navScan`, `navCommunity`, `navFavorites` |
| `lib/screens/main_container.dart` | the menu `IconButton` inside `Builder` | `navMenu` |
| `lib/screens/drawer_user_screen.dart` | `ListTile` returned by `_buildRow` | `userDrawerRow(row.destination.name)` |
| `lib/screens/admin_navigation_drawer.dart` | `ListTile` returned by `_buildRow` | `adminDrawerRow(row.destination.name)` |
| `lib/screens/onboarding_screen.dart` | `AllergenCard` in `itemBuilder`; the `ElevatedButton` ('המשך') | `onboardingAllergen(allergen.id)`, `onboardingContinue` |
| `lib/screens/onboarding_step_2_screen.dart` | the `ElevatedButton` ('סיים') | `onboardingFinish` |
| `lib/screens/search_scan_screen.dart` | `SearchInput` in `_buildSearchSection`; `TextField` in `ManualBarcodeEntry` | `scanSearchEntry`, `scanManualBarcode` |
| `lib/screens/search_screen.dart` | the search `TextField`; `ProductCard` in `itemBuilder` | `searchField`, `searchResultRow(product.id)` |
| `lib/screens/product_details.dart` | call site `_buildStatusIndicator(status)` (line ~131); favorite `IconButton`; `TextButton.icon` in `_buildReportRow` | `productStatus(status.name)`, `productFavorite`, `productReport` |
| `lib/screens/add_product_screen.dart` | `_buildStep()` return value at its call site in `build`; barcode `TextFormField`; name `TextFormField`; `DropdownButtonFormField`; every 'המשך' button (steps 1–3); every 'חזרה' `OutlinedButton` (steps 2–4); 'סיום ושליחה' button; `AllergenCard` in `_buildStep3Grid` / `_buildStep4Grid` | `wizardStep(_currentStep)`, `wizardBarcode`, `wizardName`, `wizardBrand`, `wizardContinue`, `wizardBack`, `wizardSubmit`, `wizardContainsAllergen(allergen.id)`, `wizardMayContainAllergen(allergen.id)` |
| `lib/screens/community_review_screen.dart` | `FilledButton.icon` ('אישור מוצר'); `OutlinedButton.icon` ('פסילת מוצר') | `reviewApprove`, `reviewReject` |
| `lib/screens/feedback_screen.dart` | `FilledButton.icon` inside `_SubmitButton` | `feedbackSubmit` |
| `lib/screens/ai_feedback_screen.dart` | `TextField` and `IconButton.filled` in `_InputBar`; `FilledButton.icon` ('צור דיווח') in `_MessageBubble` | `aiFeedbackInput`, `aiFeedbackSend`, `aiFeedbackCreateIssue` |

Only one wizard step renders at a time, so `wizardContinue`/`wizardBack` stay unique on screen.

**Interfaces:**
- Consumes: `AppKeys`, `E2ETarget` (Task 11); `SearchScreenContent.productService` (Task 10); `AddProductWizardState.goToStepForTest(int)` (existing).

- [ ] **Step 1: Write failing tests** in `e2e_keys_test.dart`, one `testWidgets` per surface. `k(String id) => find.byKey(ValueKey<String>(id))`.
  - **Nav:** `MaterialApp(home: Scaffold(bottomNavigationBar: BottomNavBar(currentIndex: 0, onTap: (_) {})))`. All four nav keys findOneWidget, and `find.bySemanticsIdentifier(AppKeys.navScan)` findsOneWidget.
  - **Onboarding:** harness as in `onboarding_screen_test.dart` with `TestFixtures.sampleAllergens`. `k(AppKeys.onboardingAllergen('1'))` and `k(AppKeys.onboardingContinue)` findOneWidget. Then pump with profile `selectedAllergenIds: {'1'}`, tap `k(AppKeys.onboardingContinue)`, `pumpAndSettle`, and `k(AppKeys.onboardingFinish)` findsOneWidget.
  - **Drawers:** `DrawerUserScreen(onDestinationSelected: (_) {})` → `k(AppKeys.userDrawerRow('scanHistory'))`. `AdminNavigationDrawer(onDestinationSelected: (_) {}, onLogout: () {})` inside `Scaffold(body: …)` → `k(AppKeys.adminDrawerRow('dashboard'))`. Both findOneWidget.
  - **Product status:** `SharedPreferences.setMockInitialValues({})`. `ProductDetailsScreen(product: TestFixtures.sampleProduct, userProfile: TestFixtures.sampleProfile)` → `k(AppKeys.productStatus('avoid'))`, `k(AppKeys.productFavorite)`. Then with `TestFixtures.createProduct()` and the same profile → `k(AppKeys.productStatus('safe'))` findsOneWidget. Also `await tester.scrollUntilVisible(k(AppKeys.productReport), 200)` finds the report key.
  - **Search:** `SearchScreenContent(userProfile: const UserProfile(), allergens: const [], onProfileUpdated: (_) {}, productService: fake)`, where `fake.searchProducts` returns `[const Product(id: 'p1', nameHe: 'מוצר')]`. After `pump()` twice → `k(AppKeys.searchField)` and `k(AppKeys.searchResultRow('p1'))` findOneWidget.
  - **Wizard:** scoped with `E2EAppServices()` (camera off), harness as Task 9 → `k(AppKeys.wizardStep(1))`, `k(AppKeys.wizardBarcode)`, `k(AppKeys.wizardName)`, `k(AppKeys.wizardBrand)`, `k(AppKeys.wizardContinue)`. Then `tester.state<AddProductWizardState>(find.byType(AddProductWizard)).goToStepForTest(3)`, `pump` → `k(AppKeys.wizardStep(3))`, `k(AppKeys.wizardContainsAllergen('1'))`, `k(AppKeys.wizardBack)`. Then `goToStepForTest(4)` → `k(AppKeys.wizardMayContainAllergen('1'))`, `k(AppKeys.wizardSubmit)`. Use `scrollUntilVisible` before asserting off-screen items if needed.
  - **Review:** `CommunityReviewScreen(queue: [<PendingReview built as in community_review_screen_test.dart>])` → `k(AppKeys.reviewApprove)`, `k(AppKeys.reviewReject)`.
  - **Feedback:** `FeedbackScreen(productId: 'p1', productName: 'חטיף בוטנים', productBarcode: '7290001234567', productImageUrl: null, onSubmit: (_, _, _) async {})` with Hebrew localization delegates → `k(AppKeys.feedbackSubmit)` (scroll if needed).
  - **AI feedback:** scoped `E2EAppServices`, plus the stub device context from Task 6 → `k(AppKeys.aiFeedbackInput)`, `k(AppKeys.aiFeedbackSend)`. Enter text twice via `k(AppKeys.aiFeedbackInput)` and tap `k(AppKeys.aiFeedbackSend)` with `pumpAndSettle` → `k(AppKeys.aiFeedbackCreateIssue)` findsOneWidget.
- [ ] **Step 2: Run** `env -C W/app flutter test test/widgets/e2e_keys_test.dart`. Expected: FAIL (keys not found).
- [ ] **Step 3: Apply the wrappers** per the table.
- [ ] **Step 4: Run** `env -C W/app flutter test`. Expected: the whole suite PASSES. That shows the wrappers changed nothing that existing layout and text tests observe. If a pre-existing test fails, fix the wrapper placement; do not edit the test.
- [ ] **Step 5: Commit** with `"feat(e2e): stable Keys and Semantics identifiers on E2E flow widgets (#430)"` + footer.

### Task 13: Full verification

- [ ] **Step 1:** Run `env -C W/app flutter pub get`. Expected: exit 0.
- [ ] **Step 2:** Run `env -C W/app flutter analyze lib test`. Expected: `No issues found!`
- [ ] **Step 3:** Run `env -C W/app flutter test`. Expected: `All tests passed!` (the `E2E mode guards` group shows as skipped). Record the pass count for the PR.
- [ ] **Step 4:** Run `env -C W/app flutter test --dart-define=E2E=true test/e2e_mode/e2e_guards_test.dart test/unit/e2e/e2e_fakes_test.dart test/widgets/screens/search_scan_screen_e2e_mode_test.dart`. Expected: all pass, including the 5 guard tests.
- [ ] **Step 5:** Run `env -C W/app flutter build web --release`. Expected: `✓ Built build/web`. This proves a production build without the flag compiles. It is used instead of an APK build because web is faster on this host and gives an inspectable JS bundle.
- [ ] **Step 6 (tree-shaking proof):** Run `grep -c e2e-fake-github-token /home/maortz/code/allergy-detector/.claude/worktrees/issue-430/app/build/web/main.dart.js`. Expected output `0` (grep exits 1, which is the expected result here).
- [ ] **Step 7 (control):** Run `grep -c api.github.com/repos/ /home/maortz/code/allergy-detector/.claude/worktrees/issue-430/app/build/web/main.dart.js`. Expected ≥ `1`. This proves string literals are greppable in the bundle, so Step 6 is meaningful.
- [ ] **Step 8:** Run `git -C W status --short`. Expected: clean (every task committed; `build/` is gitignored).

### Task 14: Spec index, drift check, PR, issue hand-off

- [ ] **A6:** `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` gets **no column changes**. This issue is test infrastructure: no screen's Stitch/Spec/Code/V-Spec/V-Art status changes, and the Keys/Semantics are invisible. Say so in the PR body.
- [ ] **A7 drift check:** Run `git -C W fetch origin`, then `git -C W log origin/master..HEAD --oneline`. Expected: only this plan's commits (#430 subjects). If any foreign commit appears, stop, report `STOPPED foreign commits on branch`, and do not push.
- [ ] **A8 commit plan:** Run `git -C W add docs/superpowers/plans/2026-12-03-issue-430-e2e-test-seams.md`, then `git -C W commit -m "docs(plan): issue #430 E2E test-mode seams implementation plan" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`.
- [ ] **A8 push:** Run `git -C W push -u origin agent/issue-430-e2e-test-seams`.
- [ ] **A8 PR body:** Write `/tmp/claude-1000/s/190238241564/scratchpad/pr-430-body.md` (Write tool) containing:
  - `Closes #430` / `Part of #425`
  - **Summary per AC** (one bullet each):
    - E2E switch + selector test + isolation test + bundle grep.
    - Fakes plus `StateError` guards, so no Gemini/GitHub requests are possible.
    - Barcode injection via `_handleBarcodeScan`, with LIFO delivery to the top-most scanner surface.
    - Frozen laser in E2E only; `search_scan_screen_test.dart` is untouched and the no-`pumpAndSettle` rule still holds there.
    - `AppClock` used by: the greeting, safety tip, recent-scan / history / reviews / contributions relative times, admin "עדכון אחרון", `SearchCache` TTL, scan-history and favorites timestamps.
    - Keys/Semantics table (link to `app/lib/core/app_keys.dart`).
    - Existing tests and analyze are green.
  - **How E2E tests use it:** `await tester.pumpWidget(MyApp(services: s))` with `final s = E2EAppServices();`, then `s.barcodeInjector.inject(...)`, `s.clock.advance(...)`, `s.gitHub.issues`, `s.lastAiSession`, `find.byKey(ValueKey(AppKeys.x))`. Build with `--dart-define=E2E=true` so the real-client guards are active.
  - **Out of scope:** server write timestamps; `SkeletonBox` shimmer (transient, loading-only); a CLAUDE.md note that the rule is relaxed in E2E mode (left to the #425 DoD docs work); `SemanticsBinding.ensureSemantics()` for web DOM identifiers (#431/#438 if needed).
  - **Merge-order notes:**
    - **#442:** no overlapping hunks. This PR leaves `ScannerService` and both `_retryCameraPermission` methods untouched and gates scanner creation in `initState` instead. Either order merges cleanly; if git reports a conflict, it is limited to `initState` context.
    - **#444:** compatible. `const MyApp()` still works; switch the PoC to `MyApp(services: E2EAppServices())` and Keys later.
    - **#445:** `main.dart` imports were added after `screens/main_container.dart`, and neither `main()` nor `theme/` was touched.
  - **A6 note** (from above).
  - **Verification results:** analyze output, test count, E2E-flag test result, web build, grep `0` / `≥1`.
  - Last line: `🤖 Generated with [Claude Code](https://claude.com/claude-code)`
- [ ] **A8 create PR:** Run `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-430-e2e-test-seams --title "[infra] E2E test-mode seams: fake Gemini/GitHub, barcode injection, frozen laser, clock, stable Keys (#430)" --body-file /tmp/claude-1000/s/190238241564/scratchpad/pr-430-body.md`. Record the URL. Do not merge.
- [ ] **A9:** Run `gh issue comment 430 --repo Maortz/allergy-detector --body "Implementation PR: <PR URL>"`, then `gh issue edit 430 --repo Maortz/allergy-detector --remove-label agent-in-progress`. Do not touch any `blocked` label.
