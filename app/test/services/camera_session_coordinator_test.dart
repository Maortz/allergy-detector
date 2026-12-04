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
