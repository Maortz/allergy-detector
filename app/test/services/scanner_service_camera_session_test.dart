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
}
