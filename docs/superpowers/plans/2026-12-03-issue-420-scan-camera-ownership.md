# Issue #420 — Scan-tab camera ownership hand-off Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The Search/Scan tab's camera feed is live again after the user visits Add Product and comes back, because only one `MobileScannerController` holds the physical camera at a time and the displaced one is restarted when the camera is handed back.

**Architecture:** A new pure-Dart `CameraSessionCoordinator` (service layer, no widgets) keeps a stack of camera claimants that mirrors the navigator: the newest claimant owns the camera, the previous owner is told to *suspend* (stop its controller, releasing the platform session), and when the owner releases its claim the next one down is told to *resume* (restart its controller). `ScannerService` implements the claimant interface, so it claims in `initialize()` and releases in `dispose()`. Both screens (`SearchScanScreen`, `AddProductWizard`) therefore get the fix without new lifecycle code in the widgets; their only change is that the permission "retry" path swaps the controller via a new `ScannerService.restart()` instead of disposing and re-creating the whole service (which would briefly hand the camera back to the Scan tab and race it).

**Tech Stack:** Flutter 3.47.7 / Dart ≥3.11, `mobile_scanner` ^7.0.1 (resolves 7.5.x), `flutter_test`.

**Spec:** GitHub issue #420 (`gh issue view 420 --repo Maortz/allergy-detector`); `docs/superpowers/specs/2026-05-19-stitch-screens/add-product-step-1-barcode.md` §6 "Camera lifecycle" (controller started in `initState`, disposed in `dispose`); `docs/superpowers/specs/2026-05-19-stitch-screens/search-scan.md` §(interaction table: "viewfinder pauses" when another route covers it).

## Workspace

- All work happens in the isolated worktree **W = `/home/maortz/code/allergy-detector/.claude/worktrees/issue-420`** on branch **`agent/issue-420-scan-camera-ownership`** (already created from `origin/master`). Do NOT touch the main checkout at `/home/maortz/code/allergy-detector`.
- Execution starts at **Task 1**.
- **One shell command per Bash call.** No `&&`, `;`, `||`, pipes. Use `git -C <W>` and `env -C <W>/app flutter ...`.
- Never `pumpAndSettle` in any test that mounts `SearchScanScreen` (its laser `AnimationController` repeats forever). Use `tester.pump()` / `tester.pump(Duration)`.
- Before the first test run: `env -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-420/app flutter pub get` (expect "Got dependencies!" or "Changed N dependencies!").

## Root cause (verified against mobile_scanner 7.5.0 sources)

1. `SearchScanScreen` sits in `MainContainer`'s `IndexedStack`, so its `ScannerService`/controller lives for the whole session and is running.
2. `AddProductWizard` (pushed from the search overlay FAB **or** the Community tab FAB via `MainContainerState._navigateToAddProduct`) creates a second controller. In debug its `MobileScanner.initState` force-stops the native session; in release native `start` fails with `AlreadyStarted`. Either way the Scan tab's controller still reports `isRunning: true`.
3. On pop, the wizard's `MobileScanner` calls `controller.stop()` and `ScannerService.dispose()` calls `controller.dispose()` → `MobileScannerPlatform.instance.dispose()` tears down the native camera.
4. The Scan tab's controller still has `value.isRunning == true`, so nothing ever calls `start()` again (and `start()` is a no-op while `isRunning`). Blank until app restart.

Fix ordering that matters (keep it exactly):
- **Suspend before the newcomer starts:** `acquire()` is called synchronously from `ScannerService.initialize()` inside the wizard's `initState`, before its `MobileScanner` mounts, so the Scan tab's `controller.stop()` (sets `isRunning=false`, sends native `stop`) is issued before the wizard's `start`.
- **Resume after the releaser has torn down:** `ScannerService.dispose()` must call `controller.dispose()` **first** and `coordinator.release(this)` **second**. `MobileScannerController.dispose()` takes the static platform-session lock synchronously; the resumed controller's `start()` then waits on that lock, so native `start` is sent after native `dispose`.

## Global Constraints

- All UI copy stays hard-coded Hebrew; no UI/visual change in this issue (no new strings, colours or sizes).
- Business logic lives in `app/lib/services/`; widgets only call `ScannerService` methods.
- `flutter analyze lib test` must report **0 issues** (CI fails on warnings). `flutter test` all green.
- `ScannerService()` with no arguments must keep working (existing call sites and test subclasses `_FakeScannerService` in `app/test/add_product_test.dart` and `app/test/widgets/screens/search_scan_screen_test.dart` call the no-arg super constructor and override `initialize()`).
- Web: `SearchScanScreen` creates no scanner on web (unchanged); `AddProductWizard` does — the coordinator works with a single claimant.

## Review Focus

1. **Start still in flight when suspended** (Scan tab's `MobileScanner` autoStart has not finished when the user reaches Add Product): `stop()` is a no-op while `isStarting`, so the camera must be stopped as soon as that start lands, and restarted on return. → Task 2 test `a start still in flight when suspended is stopped once it lands, then resumed`.
2. **Scan tab never had the camera** (permission denied / never started) → returning from Add Product must NOT call `start()` (would re-prompt or hit `controllerNotAttached` after 500 ms). → Task 2 test `an idle scanner is not started when the camera is handed back`.
3. **Retry inside Add Product while Scan tab is below** must not bounce the camera to the Scan tab and back. → Task 3 widget test `retrying camera permission in Add Product does not hand the camera back to the Scan tab`.
4. **Add Product opened from the Community tab** (Scan tab offstage in the `IndexedStack` but still running) — same coordinator path as from the Scan tab; covered by the service-level tests since the coordinator is route-agnostic.
5. **Releasing a claimant that is not the owner** (e.g. disposed out of order) must not resume anyone. → Task 1 test `releasing a non-owner does not resume anyone`.

Out of scope (do not implement): pausing the Scan tab camera while another bottom-nav tab is selected or while `ProductDetailsScreen`/search overlay is pushed; app-background lifecycle handling for injected controllers.

---

## File Structure

| File | Action | Responsibility |
|---|---|---|
| `app/lib/services/camera_session_coordinator.dart` | Create | `CameraSessionClient` interface + `CameraSessionCoordinator` claim stack (pure Dart). |
| `app/lib/services/scanner_service.dart` | Modify | Implements `CameraSessionClient`; injectable coordinator + controller factory; claim on `initialize`, release on `dispose`; `suspendCameraSession`/`resumeCameraSession`; `restart()`. |
| `app/lib/screens/search_scan_screen.dart` | Modify (`_retryCameraPermission`, ~lines 309-324) | Use `restart()` instead of dispose + new service. |
| `app/lib/screens/add_product_screen.dart` | Modify (`_retryCameraPermission`, ~lines 260-272) | Use `restart()` instead of dispose + new service. |
| `app/test/helpers/fake_scanner_controller.dart` | Create | `FakeScannerController` — `MobileScannerController` double with no platform calls. |
| `app/test/services/camera_session_coordinator_test.dart` | Create | Coordinator unit tests. |
| `app/test/services/scanner_service_camera_session_test.dart` | Create | `ScannerService` hand-off unit tests (core #420 repro). |
| `app/test/widgets/screens/scan_camera_handoff_test.dart` | Create | Screen-level regression: Scan tab → Add Product → back; retry in Add Product. |
| `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` | Modify rows 2 and 6 | Record #420 in V-Spec cells. |

---

### Task 1: `CameraSessionCoordinator` + fake controller helper

**Files:**
- Create: `app/lib/services/camera_session_coordinator.dart`
- Create: `app/test/helpers/fake_scanner_controller.dart` (used by Tasks 2-3; created here so the helper lands with the first test commit)
- Test: `app/test/services/camera_session_coordinator_test.dart`

**Interfaces:**
- Produces:
  - `abstract interface class CameraSessionClient { Future<void> suspendCameraSession(); Future<void> resumeCameraSession(); }`
  - `class CameraSessionCoordinator` with: unnamed constructor `CameraSessionCoordinator()`; `static final CameraSessionCoordinator instance`; `CameraSessionClient? get owner`; `@visibleForTesting int get claimCount`; `void acquire(CameraSessionClient client)`; `void release(CameraSessionClient client)`.
  - `class FakeScannerController extends MobileScannerController` with `int startCalls`, `int stopCalls`, `bool disposed`, `void beginStart()`, `void completeStart()`.

- [ ] **Step 1: Create the fake controller helper** `app/test/helpers/fake_scanner_controller.dart`

```dart
import 'package:mobile_scanner/mobile_scanner.dart';

/// [MobileScannerController] double for tests: tracks start/stop/dispose and
/// flips [value] like the real controller, but never talks to the camera
/// platform channel (the inherited dispose is a native no-op because no
/// texture was ever created).
class FakeScannerController extends MobileScannerController {
  FakeScannerController() : super(autoStart: false);

  int startCalls = 0;
  int stopCalls = 0;
  bool disposed = false;

  /// Simulates a start that is still waiting on the platform
  /// (`MobileScanner` autoStart in flight).
  void beginStart() => value = value.copyWith(isStarting: true);

  /// Simulates the platform finishing a start.
  void completeStart() => value = value.copyWith(
        isInitialized: true,
        isStarting: false,
        isRunning: true,
      );

  @override
  Future<void> start({
    CameraFacing? cameraDirection,
    CameraLensType? cameraLensType,
  }) async {
    startCalls++;
    completeStart();
  }

  @override
  Future<void> stop() async {
    stopCalls++;
    // Mirrors the real controller: stopping a non-running camera is a no-op.
    if (!value.isRunning) return;
    value = value.copyWith(isRunning: false);
  }

  @override
  Future<void> dispose() async {
    disposed = true;
    await super.dispose();
  }
}
```

- [ ] **Step 2: Write the failing coordinator test** `app/test/services/camera_session_coordinator_test.dart`

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:app/services/camera_session_coordinator.dart';

class _FakeClient implements CameraSessionClient {
  _FakeClient(this.name, this.log);
  final String name;
  final List<String> log;

  @override
  Future<void> suspendCameraSession() async => log.add('$name:suspend');

  @override
  Future<void> resumeCameraSession() async => log.add('$name:resume');
}

void main() {
  late CameraSessionCoordinator coordinator;
  late List<String> log;
  late _FakeClient scan;
  late _FakeClient addProduct;

  setUp(() {
    coordinator = CameraSessionCoordinator();
    log = [];
    scan = _FakeClient('scan', log);
    addProduct = _FakeClient('add', log);
  });

  test('first claimant owns the camera without suspending anyone', () {
    coordinator.acquire(scan);
    expect(coordinator.owner, same(scan));
    expect(log, isEmpty);
  });

  test('a new claimant suspends the current owner (#420)', () {
    coordinator.acquire(scan);
    coordinator.acquire(addProduct);
    expect(coordinator.owner, same(addProduct));
    expect(log, ['scan:suspend']);
  });

  test('re-acquiring by the current owner is a no-op', () {
    coordinator.acquire(scan);
    coordinator.acquire(scan);
    expect(coordinator.claimCount, 1);
    expect(log, isEmpty);
  });

  test('releasing the owner resumes the claimant below it (#420)', () {
    coordinator.acquire(scan);
    coordinator.acquire(addProduct);
    coordinator.release(addProduct);
    expect(coordinator.owner, same(scan));
    expect(log, ['scan:suspend', 'scan:resume']);
  });

  test('releasing a non-owner does not resume anyone', () {
    coordinator.acquire(scan);
    coordinator.acquire(addProduct);
    coordinator.release(scan);
    expect(coordinator.owner, same(addProduct));
    coordinator.release(addProduct);
    expect(coordinator.owner, isNull);
    expect(log, ['scan:suspend']);
  });

  test('releasing an unknown client is a no-op', () {
    coordinator.acquire(scan);
    coordinator.release(addProduct);
    expect(coordinator.owner, same(scan));
    expect(log, isEmpty);
  });

  test('a lower claimant re-acquiring moves to the top and suspends the owner',
      () {
    coordinator.acquire(scan);
    coordinator.acquire(addProduct);
    coordinator.acquire(scan);
    expect(coordinator.owner, same(scan));
    expect(coordinator.claimCount, 2);
    expect(log, ['scan:suspend', 'add:suspend']);
  });
}
```

- [ ] **Step 3: Run test to verify it fails**

Run: `env -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-420/app flutter test test/services/camera_session_coordinator_test.dart`
Expected: FAIL — compilation error, `camera_session_coordinator.dart` not found / `CameraSessionCoordinator` isn't defined.

- [ ] **Step 4: Implement `app/lib/services/camera_session_coordinator.dart`**

Doc comments: explain issue #420 (one physical camera, stack mirrors the navigator, newest claimant owns it). `instance` is the process-wide default used by `ScannerService`; tests construct their own. Algorithm (claims are a `List<CameraSessionClient> _claims`, identity comparisons):

```dart
CameraSessionClient? get owner => _claims.isEmpty ? null : _claims.last;

void acquire(CameraSessionClient client) {
  final previous = owner;
  if (identical(previous, client)) return;
  _claims
    ..remove(client)
    ..add(client);
  if (previous != null) unawaited(previous.suspendCameraSession());
}

void release(CameraSessionClient client) {
  final wasOwner = identical(owner, client);
  if (!_claims.remove(client)) return;
  final next = owner;
  if (wasOwner && next != null) unawaited(next.resumeCameraSession());
}
```

Imports: `dart:async` (for `unawaited`), `package:flutter/foundation.dart` (for `@visibleForTesting`).

- [ ] **Step 5: Run test to verify it passes**

Run: `env -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-420/app flutter test test/services/camera_session_coordinator_test.dart`
Expected: PASS — `All tests passed!` (7 tests).

- [ ] **Step 6: Stage**

Run: `git -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-420 add app/lib/services/camera_session_coordinator.dart app/test/services/camera_session_coordinator_test.dart app/test/helpers/fake_scanner_controller.dart`

- [ ] **Step 7: Commit**

Run: `git -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-420 commit -m "feat(scanner): add CameraSessionCoordinator for single-camera ownership (#420)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

---

### Task 2: `ScannerService` claims/releases the camera and suspends/resumes its controller (core #420 fix)

**Files:**
- Modify: `app/lib/services/scanner_service.dart` (whole class)
- Test: `app/test/services/scanner_service_camera_session_test.dart`
- Test: `app/test/widgets/screens/scan_camera_handoff_test.dart` (first test only; Task 3 adds the second)

**Interfaces:**
- Consumes: `CameraSessionClient`, `CameraSessionCoordinator` (Task 1); `FakeScannerController` (Task 1).
- Produces (on `ScannerService`, which now `implements CameraSessionClient`):
  - `ScannerService({CameraSessionCoordinator? coordinator, MobileScannerController Function()? controllerFactory})` — defaults: `CameraSessionCoordinator.instance` and a private static factory building today's controller (`detectionSpeed: DetectionSpeed.normal`, `facing: kIsWeb ? CameraFacing.front : CameraFacing.back`, `torchEnabled: false` — keep the existing web/front-camera comment).
  - `Future<void> initialize()` — creates controller via factory, adds the suspension listener, clears the suspended flag, calls `coordinator.acquire(this)`. Body has no `await`, so the controller is set synchronously.
  - `Future<void> restart()` — disposes the current controller only (keeps the claim) then returns `initialize()`. (Used in Task 3.)
  - `void dispose()` — disposes controller **then** `coordinator.release(this)` (order is load-bearing; see "Root cause").
  - `@override Future<void> suspendCameraSession()`, `@override Future<void> resumeCameraSession()`.
  - Existing members unchanged: `isWeb`, `controller`, `isPermissionDenied`, `isCameraPermissionPermanentlyDenied`, `openSettings`.

- [ ] **Step 1: Write the failing service tests** `app/test/services/scanner_service_camera_session_test.dart`

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:app/services/camera_session_coordinator.dart';
import 'package:app/services/scanner_service.dart';
import '../helpers/fake_scanner_controller.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late CameraSessionCoordinator coordinator;
  setUp(() => coordinator = CameraSessionCoordinator());

  ScannerService serviceFor(FakeScannerController controller) => ScannerService(
        coordinator: coordinator,
        controllerFactory: () => controller,
      );

  test('initialize uses the injected controller and claims the camera',
      () async {
    final scanController = FakeScannerController();
    final scan = serviceFor(scanController);
    await scan.initialize();
    expect(scan.controller, same(scanController));
    expect(coordinator.owner, same(scan));
  });

  test('a second scanner taking the camera stops the first (#420)', () async {
    final scanController = FakeScannerController();
    final scan = serviceFor(scanController);
    await scan.initialize();
    await scanController.start();

    final addController = FakeScannerController();
    final add = serviceFor(addController);
    await add.initialize();

    expect(scanController.value.isRunning, isFalse);
    expect(scanController.stopCalls, 1);
    expect(coordinator.owner, same(add));
  });

  test('disposing the top scanner restarts the one below it (#420)', () async {
    final scanController = FakeScannerController();
    final scan = serviceFor(scanController);
    await scan.initialize();
    await scanController.start();
    final addController = FakeScannerController();
    final add = serviceFor(addController);
    await add.initialize();

    add.dispose();
    await Future<void>.delayed(Duration.zero);

    expect(addController.disposed, isTrue);
    expect(add.controller, isNull);
    expect(scanController.value.isRunning, isTrue);
    expect(scanController.startCalls, 2);
    expect(coordinator.owner, same(scan));
  });

  test('an idle scanner is not started when the camera is handed back',
      () async {
    final scanController = FakeScannerController();
    final scan = serviceFor(scanController);
    await scan.initialize(); // never started (e.g. permission denied)
    final add = serviceFor(FakeScannerController());
    await add.initialize();

    add.dispose();
    await Future<void>.delayed(Duration.zero);

    expect(scanController.startCalls, 0);
    expect(scanController.value.isRunning, isFalse);
  });

  test('a start still in flight when suspended is stopped once it lands, '
      'then resumed', () async {
    final scanController = FakeScannerController();
    final scan = serviceFor(scanController);
    await scan.initialize();
    scanController.beginStart();

    final add = serviceFor(FakeScannerController());
    await add.initialize();
    scanController.completeStart(); // platform start finishes late
    await Future<void>.delayed(Duration.zero);
    expect(scanController.value.isRunning, isFalse,
        reason: 'late start must be stopped while Add Product owns the camera');

    add.dispose();
    await Future<void>.delayed(Duration.zero);
    expect(scanController.value.isRunning, isTrue);
    expect(scanController.startCalls, 1);
  });

  test('restart swaps the controller but keeps the camera claim', () async {
    final scanController = FakeScannerController();
    final scan = serviceFor(scanController);
    await scan.initialize();
    await scanController.start();

    final addControllers = <FakeScannerController>[];
    final add = ScannerService(
      coordinator: coordinator,
      controllerFactory: () {
        final c = FakeScannerController();
        addControllers.add(c);
        return c;
      },
    );
    await add.initialize();
    await add.restart();

    expect(addControllers, hasLength(2));
    expect(addControllers.first.disposed, isTrue);
    expect(add.controller, same(addControllers.last));
    expect(coordinator.owner, same(add));
    expect(scanController.startCalls, 1,
        reason: 'restart must not hand the camera back to the Scan tab');
  });
}
```

- [ ] **Step 2: Write the failing screen-level regression test** `app/test/widgets/screens/scan_camera_handoff_test.dart`

Header comment: "Never pumpAndSettle here — SearchScanScreen's laser AnimationController repeats forever (CLAUDE.md)."

```dart
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:app/screens/add_product_screen.dart';
import 'package:app/screens/search_scan_screen.dart';
import 'package:app/services/camera_session_coordinator.dart';
import 'package:app/services/scanner_service.dart';
import '../../helpers/fake_scanner_controller.dart';
import '../../helpers/test_fixtures.dart';

Widget _noOpMobileScannerBuilder(
  MobileScannerController controller,
  Widget Function(BuildContext, MobileScannerException) errorBuilder,
) =>
    const SizedBox.shrink();

/// Real ScannerService wiring, but no OS permission backend.
class _TestScannerService extends ScannerService {
  _TestScannerService({super.coordinator, super.controllerFactory});

  @override
  Future<bool> isCameraPermissionPermanentlyDenied() async => false;
}

void main() {
  late CameraSessionCoordinator coordinator;
  late FakeScannerController scanController;
  late GlobalKey<NavigatorState> navigatorKey;

  setUp(() {
    coordinator = CameraSessionCoordinator();
    scanController = FakeScannerController();
    navigatorKey = GlobalKey<NavigatorState>();
  });

  Future<void> pumpScanTab(WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(
      navigatorKey: navigatorKey,
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ],
      home: Scaffold(
        body: SearchScanScreen(
          userProfile: TestFixtures.sampleProfile,
          allergens: TestFixtures.sampleAllergens,
          currentNavIndex: 1,
          onNavIndexChanged: (_) {},
          scannerService: _TestScannerService(
            coordinator: coordinator,
            controllerFactory: () => scanController,
          ),
          mobileScannerBuilder: _noOpMobileScannerBuilder,
        ),
      ),
    ));
    // The no-op builder never mounts MobileScanner, so simulate its autoStart.
    await scanController.start();
  }

  Future<void> pushAddProduct(
    WidgetTester tester,
    MobileScannerController Function() controllerFactory,
  ) async {
    navigatorKey.currentState!.push(MaterialPageRoute<void>(
      builder: (_) => AddProductWizard(
        allergens: TestFixtures.sampleAllergens,
        scannerService: _TestScannerService(
          coordinator: coordinator,
          controllerFactory: controllerFactory,
        ),
        mobileScannerBuilder: _noOpMobileScannerBuilder,
      ),
    ));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  testWidgets('Scan tab camera is live again after returning from Add Product '
      '(#420)', (tester) async {
    await pumpScanTab(tester);
    expect(scanController.value.isRunning, isTrue);

    final addController = FakeScannerController();
    await pushAddProduct(tester, () => addController);
    expect(scanController.value.isRunning, isFalse,
        reason: 'Scan tab must release the camera while Add Product owns it');
    await addController.start(); // Add Product's MobileScanner autoStart

    navigatorKey.currentState!.pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();

    expect(addController.disposed, isTrue);
    expect(scanController.value.isRunning, isTrue,
        reason: 'Scan tab must restart its camera once Add Product is gone');
    expect(scanController.startCalls, 2);
  });
}
```

(If `TestFixtures.sampleProfile`/`sampleAllergens` are not the exact names, use the ones `search_scan_screen_test.dart` uses — they are those names at the time of writing.)

- [ ] **Step 3: Run both tests to verify they fail**

Run: `env -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-420/app flutter test test/services/scanner_service_camera_session_test.dart`
Expected: FAIL — compilation error "No named parameter with the name 'coordinator'".

Run: `env -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-420/app flutter test test/widgets/screens/scan_camera_handoff_test.dart`
Expected: FAIL — same compilation error.

- [ ] **Step 4: Implement the `ScannerService` changes in `app/lib/services/scanner_service.dart`**

Signatures/fields per the Interfaces block. Private state: `final CameraSessionCoordinator _coordinator; final MobileScannerController Function() _controllerFactory; MobileScannerController? _controller; bool _suspended = false; bool _resumeOnRelease = false;`. Add `import 'dart:async';` and `import 'camera_session_coordinator.dart';`. Update the class doc comment to explain the #420 hand-off and the dispose-then-release ordering. Bodies whose logic the tests do not fully pin:

```dart
@override
Future<void> suspendCameraSession() async {
  _suspended = true;
  final controller = _controller;
  if (controller == null) return;
  final state = controller.value;
  // Only a session that was live (or about to be) is restarted on hand-back;
  // an idle/denied scanner must not be started (would re-prompt or time out).
  _resumeOnRelease = state.isRunning || state.isStarting;
  await controller.stop();
}

@override
Future<void> resumeCameraSession() async {
  _suspended = false;
  final controller = _controller;
  if (controller == null || !_resumeOnRelease) return;
  _resumeOnRelease = false;
  try {
    await controller.start();
  } on MobileScannerException catch (e) {
    // Platform start errors land in controller.value.error (→ errorBuilder);
    // only lifecycle errors (disposed / not attached) are thrown here.
    debugPrint('ScannerService: camera resume failed: $e');
  }
}

/// Controller listener: a start that was in flight when we were suspended
/// (stop() was a no-op then) is stopped the moment it lands.
void _enforceSuspension() {
  final controller = _controller;
  if (!_suspended || controller == null || !controller.value.isRunning) return;
  _resumeOnRelease = true;
  unawaited(controller.stop());
}
```

`_disposeController()` (private, used by `dispose` and `restart`): null out `_controller`, reset `_resumeOnRelease = false`, `removeListener(_enforceSuspension)` **before** `unawaited(controller.dispose())`.
`dispose()`: `_disposeController(); _suspended = false; _coordinator.release(this);` — in that order.
`initialize()`: `_controller = _controllerFactory()..addListener(_enforceSuspension); _suspended = false; _coordinator.acquire(this);` — keep the existing note about `MobileScanner` autoStart and permission errors.
`restart()`: `_disposeController(); return initialize();` (not `async`, so the swap is synchronous).

- [ ] **Step 5: Run both tests to verify they pass**

Run: `env -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-420/app flutter test test/services/scanner_service_camera_session_test.dart`
Expected: PASS (6 tests).

Run: `env -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-420/app flutter test test/widgets/screens/scan_camera_handoff_test.dart`
Expected: PASS (1 test).

- [ ] **Step 6: Run the existing scanner-adjacent suites (regression)**

Run: `env -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-420/app flutter test test/widgets/screens/search_scan_screen_test.dart test/add_product_test.dart test/native_features_test.dart test/widgets/screens/main_container_switch_to_tab_test.dart`
Expected: PASS — `All tests passed!`.

- [ ] **Step 7: Stage**

Run: `git -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-420 add app/lib/services/scanner_service.dart app/test/services/scanner_service_camera_session_test.dart app/test/widgets/screens/scan_camera_handoff_test.dart`

- [ ] **Step 8: Commit**

Run: `git -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-420 commit -m "fix(scanner): hand the camera back to the Scan tab after Add Product (#420)" -m "ScannerService now claims the single camera via CameraSessionCoordinator: a new scanner suspends (stops) the previous owner, and disposing the owner restarts the one below it." -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

---

### Task 3: Permission-retry paths keep the camera claim (`restart()`)

**Files:**
- Modify: `app/lib/screens/add_product_screen.dart` — `_retryCameraPermission` (~lines 260-272) and its doc comment
- Modify: `app/lib/screens/search_scan_screen.dart` — `_retryCameraPermission` (~lines 309-324) and its doc comment
- Test: `app/test/widgets/screens/scan_camera_handoff_test.dart` (add second test)

**Interfaces:**
- Consumes: `ScannerService.restart()` (Task 2), test helpers `pumpScanTab` / `pushAddProduct` / `_TestScannerService` (Task 2, same file).

- [ ] **Step 1: Add the failing test** to `scan_camera_handoff_test.dart` (inside `main`)

```dart
testWidgets('retrying camera permission in Add Product does not hand the '
    'camera back to the Scan tab', (tester) async {
  await pumpScanTab(tester);
  await pushAddProduct(tester, FakeScannerController.new);
  expect(scanController.startCalls, 1);

  final state = tester.state<AddProductWizardState>(
    find.byType(AddProductWizard),
  );
  state.onScannerError(
    const MobileScannerException(
      errorCode: MobileScannerErrorCode.permissionDenied,
    ),
  );
  await tester.pump();
  await tester.pump();
  await tester.pump();
  expect(find.text('נסה שוב'), findsOneWidget);

  await tester.ensureVisible(find.text('נסה שוב'));
  await tester.tap(find.text('נסה שוב'));
  await tester.pump();

  expect(find.text('גישה למצלמה נדחתה'), findsNothing);
  expect(scanController.startCalls, 1,
      reason: 'retry must swap the controller without releasing the camera');
  expect(scanController.value.isRunning, isFalse);
});
```

- [ ] **Step 2: Run test to verify it fails**

Run: `env -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-420/app flutter test test/widgets/screens/scan_camera_handoff_test.dart`
Expected: FAIL on the new test — `Expected: <1> Actual: <2>` for `scanController.startCalls` (old retry disposes the service → releases the claim → Scan tab restarts → re-acquire stops it again).

- [ ] **Step 3: Implement** — in both screens replace the body's
`_scannerService?.dispose(); _scannerService = widget.scannerService ?? ScannerService(); _scannerService!.initialize();`
with `_scannerService?.restart();` (keep `if (kIsWeb) return;` in `SearchScanScreen` and the existing `setState` blocks unchanged). Update each doc comment: "Clears the denied state and swaps in a fresh scanner controller (keeping this screen's camera claim, #420) so the next frame re-mounts a fresh [MobileScanner]."

- [ ] **Step 4: Run tests to verify they pass**

Run: `env -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-420/app flutter test test/widgets/screens/scan_camera_handoff_test.dart`
Expected: PASS (2 tests).

Run: `env -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-420/app flutter test test/widgets/screens/search_scan_screen_test.dart test/add_product_test.dart`
Expected: PASS (existing retry tests, e.g. `retry button clears the denied state and restores viewfinder`, still green).

- [ ] **Step 5: Stage**

Run: `git -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-420 add app/lib/screens/add_product_screen.dart app/lib/screens/search_scan_screen.dart app/test/widgets/screens/scan_camera_handoff_test.dart`

- [ ] **Step 6: Commit**

Run: `git -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-420 commit -m "fix(scanner): keep the camera claim when retrying permission (#420)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

---

### Task 4: Full verification

- [ ] **Step 1:** `env -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-420/app flutter pub get` → "Got dependencies!" (or "Changed N dependencies!").
- [ ] **Step 2:** `env -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-420/app flutter analyze lib test` → `No issues found!`. Fix any issue (e.g. unused import) and re-run until clean; commit fixes with the same footer.
- [ ] **Step 3:** `env -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-420/app flutter test` → `All tests passed!`. Record the final pass count for the PR body.
- [ ] (Mocks: no mockito-generated mocks are touched by this change; only if a `*.mocks.dart` file fails to compile run `env -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-420/app dart run build_runner build --delete-conflicting-outputs`.)

---

### Task 5 (A6): Spec index update

**Files:** Modify `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` (rows 2 `search-scan` and 6 `add-product-step-1-barcode`). Code stays ✓, V-Art unchanged (no visual change); V-Spec cells gain a #420 note.

- [ ] **Step 1:** Edit tool — replace `#322, #323; V-Art ✓ 2026-06-14 independently confirmed)` with `#322, #323; V-Art ✓ 2026-06-14 independently confirmed; 2026-12-03 #420: scanner yields the camera while Add Product owns it and restarts on return via CameraSessionCoordinator — "viewfinder pauses" when covered by Add Product)`.
- [ ] **Step 2:** Edit tool — replace `#329, #347; V-Art ✓ 2026-06-15 independently confirmed)` with `#329, #347; V-Art ✓ 2026-06-15 independently confirmed; 2026-12-03 #420: step-1 scanner claims the camera via CameraSessionCoordinator in initState and hands it back on dispose — §6 camera lifecycle)`.
- [ ] **Step 3:** `git -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-420 add docs/superpowers/specs/2026-05-19-stitch-screens/index.md docs/superpowers/plans/2026-12-03-issue-420-scan-camera-ownership.md`
- [ ] **Step 4:** `git -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-420 commit -m "docs: record #420 camera hand-off in spec index; add plan" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

---

### Task 6 (A7): Drift check

- [ ] **Step 1:** `git -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-420 fetch origin`
- [ ] **Step 2:** `git -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-420 log origin/master..HEAD --oneline`
Expected: only the 4 (or 5 with an analyze-fix commit) commits from Tasks 1-5, all mentioning #420 / this plan. Any foreign commit → STOP, report `STOPPED foreign commits on branch`, do not push.
- [ ] **Step 3:** `git -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-420 status --short` → empty (nothing uncommitted besides ignored files).

---

### Task 7 (A8): Push + PR

- [ ] **Step 1:** `git -C /home/maortz/code/allergy-detector/.claude/worktrees/issue-420 push -u origin agent/issue-420-scan-camera-ownership` (never force-push).
- [ ] **Step 2:** Write `/tmp/claude-1000/s/190238241564/scratchpad/pr-420-body.md` (Write tool) containing:
  - `Closes #420`
  - **Summary:** root cause (two controllers, wizard disposal tears down the native session, Scan tab controller still `isRunning` so never restarts); fix (`CameraSessionCoordinator` claim stack; `ScannerService` claims in `initialize`, suspends/resumes, disposes controller then releases; retry paths use `restart()` to keep the claim); also covers Add Product opened from the Community tab.
  - **Tests:** new `camera_session_coordinator_test.dart`, `scanner_service_camera_session_test.dart`, `scan_camera_handoff_test.dart`.
  - **Verification:** `flutter analyze lib test` → No issues found; `flutter test` → All tests passed (N tests). Note: not verified on a physical device in this run — manual check on Android recommended (Scan tab → search → + → back).
  - **Out of scope:** pausing the camera while other tabs / product details are shown.
  - Last line exactly: `🤖 Generated with [Claude Code](https://claude.com/claude-code)`
- [ ] **Step 3:** `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-420-scan-camera-ownership --title "fix(scanner): restart Scan tab camera after Add Product (#420)" --body-file /tmp/claude-1000/s/190238241564/scratchpad/pr-420-body.md` → prints the PR URL. Never merge.

---

### Task 8 (A9): Close the loop on the issue

- [ ] **Step 1:** `gh issue comment 420 --repo Maortz/allergy-detector --body "Fix up for review in <PR URL> — Scan-tab and Add Product scanners now share the single camera through CameraSessionCoordinator; the Scan tab restarts its camera when Add Product is popped."`
- [ ] **Step 2:** `gh issue edit 420 --repo Maortz/allergy-detector --remove-label agent-in-progress`
