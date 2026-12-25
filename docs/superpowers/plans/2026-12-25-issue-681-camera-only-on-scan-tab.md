# Camera only while the Scan tab is visible (#681) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The camera runs, and the Android camera permission dialog can appear, only while the Scan tab is the visible screen; barcodes are ignored while it is not.

**Architecture:** `SearchScanScreen` gets an `isActive` flag (MainContainer passes `_currentIndex == 1`) and combines it with "my route is the top route" and "camera not denied" into one wanted-state. The `ScannerService` is created only the first time that state is true (so Home never mounts a `MobileScanner`, which is what triggers the permission request), and from then on a new `ScannerService.setVisible(bool)` stops and restarts the controller. `setVisible` cooperates with the #420 `CameraSessionCoordinator` hand-over: while another scanner owns the camera it only records whether to restart on hand-back.

**Tech Stack:** Flutter / Dart, `mobile_scanner` 7.4.2 (external controller: the `MobileScanner` widget starts it on mount when `autoStart` is true and does NOT observe the app lifecycle), `flutter_test`.

**Spec:** issue #681 (`gh issue view 681 --repo Maortz/allergy-detector`), `docs/superpowers/specs/2026-05-19-stitch-screens/search-scan.md` (§4.1, §5, §7.9), `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` row 2.

**State on entry:** branch `agent/issue-681-camera-only-on-scan-tab` is already created from an up-to-date `master` (A3 done). This plan file is NOT committed yet; it goes into the first code commit (Task 1, Step 6). Execution starts at Task 1.

## Global Constraints

- Every path below is relative to `<repo>`, the repository root. Never write an absolute local path in code, docs, commits, the PR body or issue comments.
- ONE shell command per tool call. No `&&`, no `;` chaining. Flutter/Dart commands run in `app/`: use `env -C <repo>/app flutter ...`.
- Never `pumpAndSettle` in any test that mounts `SearchScanScreen` (the laser `AnimationController` repeats forever, CLAUDE.md).
- Builds are debug only: `flutter build apk --debug` / `flutter build web --debug`. No release builds.
- Business logic stays out of widgets: start/stop decisions live in `ScannerService`; the screen only reports visibility.
- Hebrew RTL-first; no new UI text, no new colours (use `AppColors` / `AppTypography` / `AppSpacing` if anything visual is touched; nothing visual should change).
- No golden image changes (nothing visible changes; the Scan goldens use `E2EAppServices`, which has no camera). Do not run `--update-goldens`.
- Do not touch `app/test/a11y/ux_guidelines_test.dart`, `app/test/a11y/ux_known_issues.dart`, or any DD number: this change needs none.
- Commit footer: `Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>`. PR body ends with `🤖 Generated with [Claude Code](https://claude.com/claude-code)`.

## Background the implementer needs

- `MainContainer` keeps all tabs alive in an `IndexedStack`; `SearchScanScreen` is index 1 and today creates its `ScannerService` in `initState`, so its `MobileScanner` mounts with Home and its autoStart `controller.start()` asks for camera permission at once.
- `ModalRoute.isCurrentOf(context)` registers a dependency, so `didChangeDependencies` re-runs when a route is pushed over / popped off the Scan tab (`add_product_screen.dart` relies on the same thing).
- Calling `controller.stop()` changes the controller's value synchronously and notifies listeners; doing that during a build throws "setState() called during build". So visibility changes detected in `didChangeDependencies` / `didUpdateWidget` are applied in a post-frame callback.
- Widget tests use `mobileScannerBuilder` (a no-op builder) so `MobileScanner` never mounts and never auto-starts; `FakeScannerController` (`app/test/helpers/fake_scanner_controller.dart`, `autoStart: false`) counts `startCalls` / `stopCalls`. A real `MobileScannerController.start()` on a controller no `MobileScanner` is attached to arms a 500 ms timer, which fails widget tests with "A Timer is still pending". That is why `setVisible(true)` must never start a controller that has never been initialized (never started by `MobileScanner`'s autoStart): the first start always belongs to `MobileScanner`.
- Pop timing: when a route is popped, the Scan route becomes current at the START of the pop animation, but the popped Add Product wizard disposes its scanner (and releases the camera claim) only at the END. So `setVisible(true)` arrives while the Scan scanner is still suspended; it must only arm the restart, and the coordinator's `resumeCameraSession` performs it after the wizard's controller is disposed (#420 ordering).

## Review Focus

1. A user who denied camera permission switches away from Scan and back: no new permission dialog (the denied card stays, retry is manual). Test: Task 2 `a denied camera is not started again when the Scan tab is shown again`.
2. Scan, then not-found sheet, then Add Product wizard, then close: the camera must come back exactly once and only after the wizard released it. Tests: Task 1 `a scanner shown again while another owns the camera resumes on hand-back`, plus the existing `scan_camera_handoff_test.dart` must still pass unchanged.
3. The user leaves the Scan tab while the very first start is still in flight: the late start must be stopped. Test: Task 1 `a start that lands while hidden is stopped`.
4. App sent to background on Home and brought back: the camera stays off. Test: Task 2 `returning from the background on another tab does not start the camera`.
5. Success screen replaces the wizard (`pushReplacement`), so the wizard releases the camera while the Scan tab is still covered: no restart until the success screen is popped. Test: Task 1 `a scanner hidden while another owns the camera is not resumed on hand-back`.

## File Structure

- Modify `app/lib/services/scanner_service.dart`: `_visible` flag, `setVisible(bool)`, generalise the in-flight-start listener. Owns every start/stop decision after the first start.
- Modify `app/lib/screens/search_scan_screen.dart`: `isActive` parameter; lazy scanner creation; `_syncCamera()` from `didChangeDependencies`, `didUpdateWidget`, `onScannerError`, `_retryCameraPermission`; barcode gate uses tab visibility.
- Modify `app/lib/screens/main_container.dart`: pass `isActive: _currentIndex == 1` (one line in `build`).
- Modify `app/test/services/scanner_service_camera_session_test.dart`: unit tests for `setVisible`.
- Create `app/test/widgets/screens/scan_camera_visibility_test.dart`: widget tests for tab / route / lifecycle / barcode gating (a new file so PR #690's edits to `search_scan_screen_test.dart` cannot conflict).
- Modify `docs/superpowers/specs/2026-05-19-stitch-screens/search-scan.md` (§4.1 bullet, §5 row 139 + one new row) and `index.md` row 2.

## Conflict risks (open PRs on 2026-12-25)

- PR #690 (#678) edits `search_scan_screen.dart` at the `savedDataNotice` constant (after `viewfinderPlaceholderKey`), the `_barcodeLookup` doc comment, and the body of `_handleBarcodeScan` from the `// Barcode cache first` comment down. This plan changes the `_handleBarcodeScan` guard line (`if (barcode == null || _scanBusy || !_isTopRoute) return;`, 3 lines above #690's first changed line) and nothing else inside that method. Do NOT reformat or move anything inside `_handleBarcodeScan`; a textual conflict there is still possible but small. Put the new lifecycle methods right after `dispose()` and the new field after `onAddProduct`, as specified below.
- PR #690 also edits `search-scan.md` §5 rows "Lookup failed" (adds "Offline, saved entry") and appends §7.10 after §7.9, and edits the SearchCache bullet in §6. This plan edits only §4.1 and the first two rows of §5 ("Default / camera active", "Camera permission denied"); leave "Search bar tapped" and everything from "Barcode not found" down untouched.
- `index.md` row 2 (Search & Scan) is ONE line and PR #690 also appends to it: whichever PR merges second WILL conflict. Resolution: keep both notes, #678's then #681's.
- PRs #688 and #672 edit `main_container.dart` (imports, fields, `initState`, drawer routing) but not the `SearchScanScreen(...)` call inside `build`; this plan touches only that call.
- PR #688 changes one line in `search_scan_screen_test.dart` (around line 669); this plan does not edit that file.

---

### Task 1: `ScannerService.setVisible`

**Files:**
- Modify: `app/lib/services/scanner_service.dart` (fields near `_resumeOnRelease`; `_enforceSuspension`; new public method after `restart()`)
- Test: `app/test/services/scanner_service_camera_session_test.dart` (append to `main()`)

**Interfaces:**
- Produces: `Future<void> ScannerService.setVisible(bool visible)`. Contract: `false` stops the camera and keeps it stopped on hand-back; `true` restarts a camera that has been started before (`controller.value.isInitialized`), never a never-started one (that first start is `MobileScanner`'s autoStart); while another scanner owns the camera (`_suspended`) it starts nothing and only sets whether the coordinator's resume restarts it. A scanner that never calls it behaves exactly as today (`_visible` starts `true`), so `AddProductWizard` is unaffected.

- [ ] **Step 1: Write the failing tests** (append inside `main()` of `scanner_service_camera_session_test.dart`, reusing its `coordinator` and `serviceFor`)

```dart
  group('setVisible (#681)', () {
    test('hiding stops the camera and showing starts it again', () async {
      final scanController = FakeScannerController();
      final scan = serviceFor(scanController);
      await scan.initialize();
      await scanController.start(); // MobileScanner autoStart

      await scan.setVisible(false);
      expect(scanController.value.isRunning, isFalse);

      await scan.setVisible(true);
      expect(scanController.value.isRunning, isTrue);
      expect(scanController.startCalls, 2);
    });

    test('showing leaves a never-started camera to MobileScanner autoStart',
        () async {
      final scanController = FakeScannerController();
      final scan = serviceFor(scanController);
      await scan.initialize();

      await scan.setVisible(true);
      expect(scanController.startCalls, 0);
    });

    test('a scanner hidden while another owns the camera is not resumed on '
        'hand-back', () async {
      final scanController = FakeScannerController();
      final scan = serviceFor(scanController);
      await scan.initialize();
      await scanController.start();
      final add = serviceFor(FakeScannerController());
      await add.initialize();

      await scan.setVisible(false);
      add.dispose();
      await Future<void>.delayed(Duration.zero);

      expect(scanController.value.isRunning, isFalse);
      expect(scanController.startCalls, 1);
    });

    test('a scanner shown again while another owns the camera resumes on '
        'hand-back', () async {
      final scanController = FakeScannerController();
      final scan = serviceFor(scanController);
      await scan.initialize();
      await scanController.start();
      await scan.setVisible(false); // e.g. the not-found sheet covers Scan
      final add = serviceFor(FakeScannerController());
      await add.initialize();

      await scan.setVisible(true); // wizard pop starts: Scan is top again
      expect(scanController.value.isRunning, isFalse,
          reason: 'the wizard still owns the camera until it is disposed');

      add.dispose();
      await Future<void>.delayed(Duration.zero);
      expect(scanController.value.isRunning, isTrue);
      expect(scanController.startCalls, 2);
    });

    test('a start that lands while hidden is stopped', () async {
      final scanController = FakeScannerController();
      final scan = serviceFor(scanController);
      await scan.initialize();
      scanController.beginStart();

      await scan.setVisible(false);
      scanController.completeStart(); // platform start finishes late
      await Future<void>.delayed(Duration.zero);

      expect(scanController.value.isRunning, isFalse);
    });
  });
```

- [ ] **Step 2: Run to verify they fail**

Run: `env -C <repo>/app flutter test test/services/scanner_service_camera_session_test.dart`
Expected: compile error, `The method 'setVisible' isn't defined for the type 'ScannerService'`.

- [ ] **Step 3: Implement in `app/lib/services/scanner_service.dart`**

1. Add a field next to `_suspended` / `_resumeOnRelease`:
   `bool _visible = true;` with a doc comment: whether the screen that owns this scanner is visible (#681); starts true so a scanner that never calls [setVisible] (Add Product) behaves as before.
2. Rename `_enforceSuspension` to `_enforceCameraState` (both the `addListener` in `initialize()` and the `removeListener` in `_disposeController()`), update its doc (a start in flight when the scanner was suspended or hidden is stopped the moment it lands), and generalise its body:

```dart
  void _enforceCameraState() {
    final controller = _controller;
    if (controller == null || !controller.value.isRunning) return;
    if (_suspended) {
      _resumeOnRelease = _visible;
      unawaited(controller.stop());
    } else if (!_visible) {
      unawaited(controller.stop());
    }
  }
```

3. Add `Future<void> setVisible(bool visible)` after `restart()`, with a doc comment stating the Interfaces contract above. Body (the guards are the decision, so they are spelled out):

```dart
  Future<void> setVisible(bool visible) async {
    _visible = visible;
    final controller = _controller;
    if (controller == null) return;
    final state = controller.value;
    if (_suspended) {
      // Another scanner owns the camera: only decide whether the hand-back
      // restarts this one (#420 ordering is kept).
      _resumeOnRelease = visible && state.isInitialized;
      return;
    }
    if (!visible) {
      await controller.stop();
      return;
    }
    // The first start belongs to MobileScanner's autoStart: a controller no
    // MobileScanner has started yet is left alone.
    if (!state.isInitialized || state.isRunning || state.isStarting) return;
    try {
      await controller.start();
    } on MobileScannerException catch (e) {
      debugPrint('ScannerService: camera start failed: $e');
    }
  }
```

4. Update the class doc comment with one sentence: the owning screen reports its visibility through [setVisible], so the camera runs only while that screen is on screen (#681). Leave `suspendCameraSession`, `resumeCameraSession`, `initialize`, `restart`, `dispose` bodies unchanged.

- [ ] **Step 4: Run to verify they pass**

Run: `env -C <repo>/app flutter test test/services/scanner_service_camera_session_test.dart`
Expected: all tests pass (the 6 existing #420 tests and the 5 new ones).

- [ ] **Step 5: Analyze**

Run: `env -C <repo>/app flutter analyze lib test`
Expected: `No issues found!`

- [ ] **Step 6: Commit** (this commit also adds the plan file)

Run: `git -C <repo> add app/lib/services/scanner_service.dart app/test/services/scanner_service_camera_session_test.dart docs/superpowers/plans/2026-12-25-issue-681-camera-only-on-scan-tab.md`
Then: `git -C <repo> commit -m "<message>"` with the message:

```
feat(scan): ScannerService.setVisible stops and restarts the camera (#681)

Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>
```

---

### Task 2: The Scan tab holds the camera only while visible

**Files:**
- Modify: `app/lib/screens/search_scan_screen.dart`
- Modify: `app/lib/screens/main_container.dart` (the `SearchScanScreen(...)` call in `build`, currently around line 618)
- Create: `app/test/widgets/screens/scan_camera_visibility_test.dart`
- Regression (unchanged, must pass): `app/test/widgets/screens/scan_camera_handoff_test.dart`, `app/test/widgets/screens/search_scan_screen_test.dart`, `app/test/widgets/screens/main_container_scan_add_product_test.dart`

**Interfaces:**
- Consumes: `ScannerService.setVisible(bool)` from Task 1.
- Produces: `SearchScanScreen({..., bool isActive = true})`, a `final bool isActive;` field. Default `true` so hosts that show the screen on its own (tests, a11y harness) keep today's behaviour.

- [ ] **Step 1: Write the failing widget tests** in the new file `app/test/widgets/screens/scan_camera_visibility_test.dart`

Header comment: `// Issue #681: the Scan tab holds the camera only while it is the visible screen. Never pumpAndSettle here: the Scan laser repeats forever (CLAUDE.md).`

Fixture (write as shown; imports: `dart:async`, `package:flutter/material.dart`, `package:flutter_test/flutter_test.dart`, `package:mobile_scanner/mobile_scanner.dart`, `package:shared_preferences/shared_preferences.dart`, `package:supabase_flutter/supabase_flutter.dart`, `package:app/models/product.dart`, `package:app/screens/search_scan_screen.dart`, `package:app/services/camera_session_coordinator.dart`, `package:app/services/product_service.dart`, `package:app/services/scanner_service.dart`, `../../helpers/fake_scanner_controller.dart`, `../../helpers/test_fixtures.dart`):

```dart
Widget _noOpMobileScannerBuilder(
  MobileScannerController controller,
  Widget Function(BuildContext, MobileScannerException) errorBuilder,
) =>
    const SizedBox.shrink();

/// Real ScannerService wiring, without an OS permission backend.
class _TestScannerService extends ScannerService {
  _TestScannerService({super.coordinator, super.controllerFactory});

  @override
  Future<bool> isCameraPermissionPermanentlyDenied() async => false;
}

/// Counts catalog lookups; every barcode is unknown.
class _CountingProductService extends ProductService {
  _CountingProductService()
      : super(SupabaseClient(
          'http://localhost',
          'anon-key',
          authOptions: const AuthClientOptions(autoRefreshToken: false),
        ));

  int calls = 0;

  @override
  Future<Product?> searchProduct(String barcode) async {
    calls++;
    return null;
  }
}

void main() {
  late CameraSessionCoordinator coordinator;
  late FakeScannerController controller;
  late int controllersMade;
  late ScannerService service;
  late GlobalKey<NavigatorState> navigatorKey;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    coordinator = CameraSessionCoordinator();
    controller = FakeScannerController();
    controllersMade = 0;
    service = _TestScannerService(
      coordinator: coordinator,
      controllerFactory: () {
        controllersMade++;
        return controller;
      },
    );
    navigatorKey = GlobalKey<NavigatorState>();
  });

  /// Pumping it again with another [active] keeps the screen's state, like a
  /// MainContainer tab change.
  Widget host({required bool active, ProductService? productService}) =>
      MaterialApp(
        navigatorKey: navigatorKey,
        home: Scaffold(
          body: SearchScanScreen(
            userProfile: TestFixtures.sampleProfile,
            allergens: TestFixtures.sampleAllergens,
            currentNavIndex: active ? 1 : 0,
            onNavIndexChanged: (_) {},
            isActive: active,
            scannerService: service,
            productService: productService,
            mobileScannerBuilder: _noOpMobileScannerBuilder,
          ),
        ),
      );

  /// Shows the Scan tab and simulates MobileScanner's autoStart, which the
  /// no-op builder never mounts.
  Future<void> showScanTab(WidgetTester tester) async {
    await tester.pumpWidget(host(active: true));
    await controller.start();
  }

  // tests below
}
```

Tests (names and assertions are the requirement):

1. `'a hidden Scan tab creates no camera, so no permission is asked'`: `pumpWidget(host(active: false))`; expect `controllersMade == 0`, `coordinator.owner` isNull, `controller.startCalls == 0`, `find.byKey(SearchScanScreen.viewfinderPlaceholderKey)` findsOneWidget.
2. `'opening the Scan tab creates the camera'`: `pumpWidget(host(active: false))` then `pumpWidget(host(active: true))`; expect `controllersMade == 1`, `coordinator.owner` `same(service)`, placeholder findsNothing.
3. `'leaving the Scan tab stops the camera and coming back starts it'`: `showScanTab`; expect `controller.value.isRunning` isTrue; `pumpWidget(host(active: false))`; expect isRunning isFalse; `pumpWidget(host(active: true))`; expect isRunning isTrue, `controller.startCalls == 2`, `controllersMade == 1`.
4. `'a screen pushed over the Scan tab stops the camera until it is popped'`: `showScanTab`; `navigatorKey.currentState!.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('details'))))`; `await tester.pump(); await tester.pump(const Duration(milliseconds: 500));` expect isRunning isFalse; `navigatorKey.currentState!.pop()`; `pump(); pump(500 ms)`; expect isRunning isTrue and `startCalls == 2`.
5. `'returning from the background on another tab does not start the camera'`: `showScanTab`; `pumpWidget(host(active: false))`; for each of `[inactive, hidden, paused, hidden, inactive, resumed]` call `tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.<s>)` then `await tester.pump()`; expect isRunning isFalse and `startCalls == 1`.
6. `'a barcode is not handled while the Scan tab is hidden'`: `final ps = _CountingProductService()`; `pumpWidget(host(active: false, productService: ps))`; `final state = tester.state<SearchScanScreenState>(find.byType(SearchScanScreen));` `await state.handleBarcodeScan(const BarcodeCapture(barcodes: [Barcode(rawValue: '7290000000681')]));` (returns at once when gated) then `await tester.pump()`; expect `ps.calls == 0`. Then `pumpWidget(host(active: true, productService: ps))`; `unawaited(state.handleBarcodeScan(<same capture>))`; `await tester.pump(); await tester.pump(const Duration(milliseconds: 300));` expect `ps.calls == 1` (positive control: the gate, not the fake, dropped the first one).
7. `'a denied camera is not started again when the Scan tab is shown again'`: `pumpWidget(host(active: true))`; simulate a failed first start: `controller.value = controller.value.copyWith(isInitialized: true, error: const MobileScannerException(errorCode: MobileScannerErrorCode.permissionDenied));` then `state.onScannerError(const MobileScannerException(errorCode: MobileScannerErrorCode.permissionDenied))`; `pump()` three times; expect `find.text('גישה למצלמה נדחתה')` findsOneWidget; `pumpWidget(host(active: false))`; `pumpWidget(host(active: true))`; `pump()`; expect `controller.startCalls == 0` and the denied text still findsOneWidget.

- [ ] **Step 2: Run to verify they fail**

Run: `env -C <repo>/app flutter test test/widgets/screens/scan_camera_visibility_test.dart`
Expected: compile error, `No named parameter with the name 'isActive'`.

- [ ] **Step 3: Implement in `app/lib/screens/search_scan_screen.dart`**

1. Field, placed right after the `onAddProduct` field (keep away from #690's constant above the constructor):
   `final bool isActive;` with doc: whether the Scan tab is the selected bottom-nav tab (#681). The camera runs only while this is true, no route covers the screen and access was not denied; barcodes are dropped otherwise. Defaults to true for hosts that show the screen on its own.
   Constructor: add `this.isActive = true,` after `this.onAddProduct,`.
2. `initState`: delete the `if (!kIsWeb && _services.cameraEnabled) { _scannerService = ...; _scannerService!.initialize(); }` block; nothing replaces it there.
3. New private state, next to `_scanBusy`: `bool? _lastCameraWanted;` doc: the wanted state last applied to [_scannerService], so a rebuild that changes nothing does not start or stop it again.
4. Getters, placed with `_isTopRoute` (replace its doc to say detections are dropped while anything covers the Scan tab, because the camera is stopped only after the frame and a stop can lag):
   - `bool get _isOnScreen => widget.isActive && _isTopRoute;` (doc: the Scan tab is selected and no route covers it).
   - `bool get _cameraWanted => _isOnScreen && !_cameraDenied;`
5. New methods directly after `dispose()`:
   - `didChangeDependencies()`: `super.didChangeDependencies(); _syncCamera();` (doc: also re-runs when a route is pushed over or popped off this screen, through `ModalRoute.isCurrentOf`).
   - `didUpdateWidget(SearchScanScreen oldWidget)`: `super.didUpdateWidget(oldWidget); if (oldWidget.isActive != widget.isActive) _syncCamera();`
   - `void _syncCamera()` with a doc explaining: creates the scanner the first time the camera is wanted (no `MobileScanner`, so no permission dialog and no camera indicator before the Scan tab is shown), then starts/stops it through `ScannerService.setVisible` after the frame (a stop notifies listeners, which must not happen during build). Body:

```dart
  void _syncCamera() {
    // Read first: ModalRoute.isCurrentOf subscribes this State to route changes.
    final wanted = _cameraWanted;
    if (kIsWeb || !_services.cameraEnabled) return;
    final service = _scannerService;
    if (service == null) {
      if (!wanted) return;
      // MobileScanner's autoStart starts the new controller on mount.
      _scannerService = (widget.scannerService ?? ScannerService())
        ..initialize();
      _lastCameraWanted = true;
      return;
    }
    if (wanted == _lastCameraWanted) return;
    _lastCameraWanted = wanted;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _lastCameraWanted == wanted) {
        unawaited(service.setVisible(wanted));
      }
    });
  }
```

6. `_handleBarcodeScan`: change ONLY the guard line to `if (barcode == null || _scanBusy || !_isOnScreen) return;` (see Conflict risks).
7. `onScannerError`: inside the post-frame callback, right after the `setState(...)` that sets `_cameraDenied = true` and before `_resolvePermanentDenial();`, call `_syncCamera();` (stops the scanner tracking and keeps a denied camera from being restarted on the next visit).
8. `_retryCameraPermission`: after its `setState(...)`, call `_syncCamera();`.
9. Update the `onAddProduct` field doc ("the camera running under the wizard") only if it now reads wrong: the camera is stopped under the wizard; the busy flag still blocks a second lookup. One-line wording fix, no code change.

- [ ] **Step 4: Wire `MainContainer`** in `app/lib/screens/main_container.dart`

In `build`, in the `SearchScanScreen(` call, add after `onNavIndexChanged: _onNavIndexChanged,`:

```dart
              // The camera runs only while the Scan tab is selected (#681).
              isActive: _currentIndex == 1,
```

- [ ] **Step 5: Run the new tests**

Run: `env -C <repo>/app flutter test test/widgets/screens/scan_camera_visibility_test.dart`
Expected: 7 tests pass.

- [ ] **Step 6: Run the regressions**

Run, one at a time:
- `env -C <repo>/app flutter test test/widgets/screens/scan_camera_handoff_test.dart` (must pass UNCHANGED; it is the #420 hand-over criterion)
- `env -C <repo>/app flutter test test/widgets/screens/search_scan_screen_test.dart`
- `env -C <repo>/app flutter test test/widgets/screens/search_scan_screen_e2e_mode_test.dart`
- `env -C <repo>/app flutter test test/widgets/screens/main_container_scan_add_product_test.dart`
- `env -C <repo>/app flutter test test/services/scanner_service_camera_session_test.dart`

Expected: all pass. If `scan_camera_handoff_test.dart` fails, do not edit the test: the failure means the hand-over order broke (re-read "Pop timing" in Background and `setVisible`'s suspended branch).

- [ ] **Step 7: Analyze**

Run: `env -C <repo>/app flutter analyze lib test`
Expected: `No issues found!`

- [ ] **Step 8: Commit**

Run: `git -C <repo> add app/lib/screens/search_scan_screen.dart app/lib/screens/main_container.dart app/test/widgets/screens/scan_camera_visibility_test.dart`
Then commit with:

```
fix(privacy): the camera runs only while the Scan tab is visible (#681)

The Scan tab creates its scanner the first time it is shown, so Home asks
for no camera permission, stops the camera on a tab change or while a
route covers it, restarts it on return, and drops barcodes while hidden.

Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>
```

---

### Task 3: Spec and status table (A6)

**Files:**
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/search-scan.md`
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` (row 2 only)

- [ ] **Step 1: `search-scan.md` §4.1** — append one bullet after the bullet about the two icon buttons:

`- **Camera only while visible (#681).** The camera runs only while the Scan tab is the selected tab and no other screen covers it (product details, search, the not-found sheet, the add-product wizard). The scanner is created the first time the Scan tab is shown, so the system camera-permission dialog appears then, never on Home. Leaving the tab, or a screen pushed over it, stops the camera (`ScannerService.setVisible(false)`); coming back starts it again. Returning from the background on another tab leaves it off. A barcode seen while the tab is hidden is ignored. A denied camera is not restarted on a later visit; the denied card's retry button does that. The Add Product hand-over (#420) is unchanged: while the wizard owns the camera, showing the Scan tab only arms the restart that `CameraSessionCoordinator` performs when the wizard closes.`

- [ ] **Step 2: `search-scan.md` §5** — change ONLY the "Default / camera active" row's Trigger cell from `Screen loads` to `The Scan tab is shown (selected and not covered)`, and insert right after the "Camera permission denied" row:

`| **Scan tab hidden** | Another tab selected, or a screen pushed over the Scan tab | Camera stopped; barcodes ignored; it restarts when the Scan tab is visible again (#681, §4.1) |`

Do not touch any other §5 row (PR #690 edits rows below; see Conflict risks).

- [ ] **Step 3: `index.md` row 2** — Code stays `✓`; V-Art stays as is (no visual change, no golden change). In the V-Spec cell, after the #643 note (`... (`BarcodeLookup`)`), before the closing `)`, append:

`; 2026-12-25 #681: the camera runs only while the Scan tab is visible: the scanner is created the first time the tab is shown (no permission dialog on Home), `ScannerService.setVisible` stops it on a tab change or under a pushed screen and restarts it on return, a barcode is ignored while the tab is hidden, and the #420 hand-over is kept (§4.1)`

- [ ] **Step 4: Path check**

Run: `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs`
Expected: no output.

- [ ] **Step 5: Commit**

Run: `git -C <repo> add docs/superpowers/specs/2026-05-19-stitch-screens/search-scan.md docs/superpowers/specs/2026-05-19-stitch-screens/index.md`
Then commit with:

```
docs(search-scan): camera only while the Scan tab is visible (#681)

Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>
```

---

### Task 4: Full verification

- [ ] **Step 1:** `env -C <repo>/app flutter pub get` — expected: `Got dependencies!`
- [ ] **Step 2:** `env -C <repo>/app flutter analyze lib test` — expected: `No issues found!`
- [ ] **Step 3:** `env -C <repo>/app flutter test` — expected: `All tests passed!` (record the pass count for the PR body). If a golden test fails, do NOT regenerate: nothing visual changed, so investigate.
- [ ] **Step 4:** `env -C <repo>/app flutter build apk --debug` — expected: `Built build/app/outputs/flutter-apk/app-debug.apk`.

---

### Task 5: Emulator check (`adb shell dumpsys media.camera`)

An emulator (`emulator-5554`, AVD `pixel`) and the local Supabase stack were running when this plan was written. Re-check; if either is missing or the emulator is in use by another session, skip this task and say in the PR body that the emulator check is pending for the maintainer. Never run `just e2e-up` / `supabase db reset` here (they wipe a shared stack). Use `-s emulator-5554` on every adb call; one command per tool call. Tap coordinates come from `uiautomator dump` (skill `driving-android-device`), never from screenshots. Save outputs under the session scratchpad, not in the repo.

- [ ] **Step 1: Preconditions.** `adb devices` lists `emulator-5554 device`. `pgrep -af "flutter (run|drive)"` prints nothing (no other session attached). `docker ps --format "{{.Names}}"` lists `supabase_kong_allergy-detector`.
- [ ] **Step 2: Anon key.** `env -C <repo> just _anon-key` (keep the value out of every commit, PR and comment).
- [ ] **Step 3: Debug APK for the emulator.** `env -C <repo>/app flutter build apk --debug --dart-define=SUPABASE_URL=http://10.0.2.2:54321 --dart-define=SUPABASE_KEY=<anon key>`
- [ ] **Step 4: Fresh install** (clears the granted permission and onboarding): `adb -s emulator-5554 uninstall com.example.app` (a "not installed" failure is fine), then `adb -s emulator-5554 install <repo>/app/build/app/outputs/flutter-apk/app-debug.apk`, then `adb -s emulator-5554 shell am start -n com.example.app/.MainActivity`.
- [ ] **Step 5: Onboarding → Home.** Finish onboarding with uiautomator-measured taps. On Home: dump the UI and confirm there is no permission dialog (no `com.google.android.permissioncontroller` / "Allow" node), then capture `adb -s emulator-5554 shell "dumpsys media.camera | grep -A3 'Active Camera Clients'"`. Expected: no `Client Package Name: com.example.app`.
- [ ] **Step 6: Open Scan.** Tap the "סריקה" tab. Expected: the system camera-permission dialog appears now; allow it. Capture the same dumpsys. Expected: `Client Package Name: com.example.app`.
- [ ] **Step 7: Community, 20 s.** Tap "קהילה", wait 20 s (`sleep 20` as its own call), capture dumpsys. Expected: no `com.example.app` client.
- [ ] **Step 8: Back to Scan.** Tap "סריקה", capture. Expected: client present again.
- [ ] **Step 9: Covered by search.** Tap the search field on Scan, capture (expected: no client), press back (`adb -s emulator-5554 shell input keyevent 4`), capture (expected: client present).
- [ ] **Step 10: Background on another tab.** Tap "בית", press HOME (`input keyevent 3`), wait 5 s, relaunch with `am start -n com.example.app/.MainActivity`, capture. Expected: no client.
- [ ] **Step 11:** Keep the seven captured dumpsys snippets (step name + the `Active Camera Clients` block) for the PR body. If any expectation fails, stop and treat it as a bug in Task 2 (use superpowers:systematic-debugging) before opening the PR.

---

### Task 6: Drift check (A7)

- [ ] **Step 1:** `git -C <repo> fetch origin`
- [ ] **Step 2:** `git -C <repo> log origin/master..HEAD --oneline` — expected: only this branch's commits (Task 1, 2, 3 commits). If any other commit appears (a concurrent agent shares the working copy), STOP and return `STOPPED foreign commits on branch` without pushing.

---

### Task 7: Push and PR (A8)

- [ ] **Step 1:** `git -C <repo> push -u origin agent/issue-681-camera-only-on-scan-tab`
- [ ] **Step 2:** Write the PR body to a scratchpad file, then `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-681-camera-only-on-scan-tab --title "fix(privacy): the camera runs only while the Scan tab is visible (#681)" --body-file <that file>`. Body content:
  - `Closes #681`
  - Summary: lazy scanner creation on first Scan visibility (no permission dialog on Home); `ScannerService.setVisible` stop/restart on tab change and under pushed screens; barcode gate on tab visibility; #420 hand-over kept (setVisible while suspended only arms the restart); app lifecycle: `MobileScanner` with an external controller does not observe it, so a stopped camera on another tab stays stopped after resume.
  - Tests: new `scan_camera_visibility_test.dart` (7), new `setVisible` unit tests (5), `scan_camera_handoff_test.dart` unchanged and green.
  - Results: `flutter analyze lib test` → No issues found; `flutter test` → All tests passed (N); `flutter build apk --debug` → built.
  - Emulator check: the Task 5 dumpsys snippets per step, or "Emulator check pending for the maintainer: <reason>".
  - Goldens: none changed. Conflict note: PR #690 also edits `index.md` row 2 and `_handleBarcodeScan`; whichever merges second keeps both notes.
  - Last line: `🤖 Generated with [Claude Code](https://claude.com/claude-code)`
  - No absolute local paths, no anon key.

---

### Task 8: Hand back the issue (A9)

- [ ] **Step 1:** `gh issue comment 681 --repo Maortz/allergy-detector --body "Implemented in <PR URL>: the camera now runs only while the Scan tab is visible. Emulator check: <done, output in the PR | pending for the maintainer>."`
- [ ] **Step 2:** `gh issue edit 681 --repo Maortz/allergy-detector --remove-label agent-in-progress`
