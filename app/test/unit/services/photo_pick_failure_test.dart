import 'package:app/services/photo_pick_failure.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('camera_access_denied is a refused camera', () {
    expect(
      PhotoPickFailure.fromError(PlatformException(
        code: 'camera_access_denied',
        message: 'The user did not allow camera access.',
      )),
      PhotoPickFailure.cameraDenied,
    );
    expect(PhotoPickFailure.cameraAccessDeniedCode, 'camera_access_denied');
  });

  test('other platform codes and other errors are general failures', () {
    expect(
      PhotoPickFailure.fromError(PlatformException(code: 'photo_access_denied')),
      PhotoPickFailure.other,
    );
    expect(
      PhotoPickFailure.fromError(PlatformException(code: 'no_available_camera')),
      PhotoPickFailure.other,
    );
    expect(
      PhotoPickFailure.fromError(const FormatException('bad')),
      PhotoPickFailure.other,
    );
  });
}
