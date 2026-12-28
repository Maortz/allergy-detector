import 'package:flutter/services.dart' show PlatformException;

/// Why a photo pick failed (#698).
enum PhotoPickFailure {
  /// The camera permission is off: Android / iOS `image_picker` report
  /// `camera_access_denied` (#698).
  cameraDenied,

  /// Any other picker error.
  other;

  /// The `PlatformException` code `image_picker` uses for a refused camera.
  static const String cameraAccessDeniedCode = 'camera_access_denied';

  /// Classifies a picker [error].
  static PhotoPickFailure fromError(Object error) {
    if (error is PlatformException && error.code == cameraAccessDeniedCode) {
      return PhotoPickFailure.cameraDenied;
    }
    return PhotoPickFailure.other;
  }
}
