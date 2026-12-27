import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';

/// Stands in for the OS image picker (#648, ADD-06).
///
/// Why a fake: `integration_test` can neither see nor drive the native camera
/// or gallery (docs/testing/e2e-framework-decision.md, "Native OS dialogs").
/// Every pick returns [jpegWithLocation], a JPEG carrying an EXIF GPS
/// location, so the case can check that the uploaded bytes carry none. Each
/// request's `maxWidth` is recorded in [maxWidths].
final class E2eImagePicker extends ImagePickerPlatform {
  /// Installs a fresh fake as [ImagePickerPlatform.instance]; `addTearDown`
  /// restores the previous picker, also when the test fails.
  static E2eImagePicker install() {
    final previous = ImagePickerPlatform.instance;
    final picker = E2eImagePicker();
    ImagePickerPlatform.instance = picker;
    addTearDown(() => ImagePickerPlatform.instance = previous);
    return picker;
  }

  /// Marker bytes standing in for the photo's pixel data.
  static const List<int> pixels = [0x12, 0x34, 0x56, 0x78];

  /// A 1x1 JPEG (frame header and one scan) with an APP1 EXIF segment that
  /// carries a location. A copy of `_jpegBytes(gps: true)` in
  /// `test/unit/services/feedback_service_image_test.dart` (`integration_test`
  /// cannot import `test/`).
  static final Uint8List jpegWithLocation = () {
    final exif = [...'Exif'.codeUnits, 0, 0, ...'MM'.codeUnits, 0, 42,
      0, 0, 0, 8, 0, 0, 0, 0, 0, 0, ...'GPS 32.08N 34.78E'.codeUnits];
    return Uint8List.fromList([
      0xFF, 0xD8, //
      0xFF, 0xE1, 0, exif.length + 2, ...exif,
      0xFF, 0xC0, 0, 11, 8, 0, 1, 0, 1, 1, 1, 0x11, 0, // SOF0, 1x1
      0xFF, 0xDA, 0, 8, 1, 1, 0, 0, 63, 0, ...pixels, 0xFF, 0xD9,
    ]);
  }();

  /// Each pick's requested `maxWidth`, in order.
  final List<double?> maxWidths = [];

  @override
  Future<XFile?> getImageFromSource({
    required ImageSource source,
    ImagePickerOptions options = const ImagePickerOptions(),
  }) async {
    maxWidths.add(options.maxWidth);
    final name = 'e2e-photo-${maxWidths.length}.jpg';
    return XFile.fromData(
      jpegWithLocation,
      name: name,
      path: name,
      mimeType: 'image/jpeg',
    );
  }
}
