import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';

/// An image picker whose camera or gallery can fail (#698). Records each
/// pick's source, max width and quality.
class FakeImagePicker extends ImagePickerPlatform {
  FakeImagePicker({this.cameraError, this.galleryError});

  final Object? cameraError;
  final Object? galleryError;
  final List<(ImageSource, double?, int?)> calls = [];

  /// When set, picks wait on this instead of returning at once.
  Completer<XFile?>? pending;

  /// Installs [picker] for this test and restores the previous one after it.
  static FakeImagePicker install(FakeImagePicker picker) {
    final previous = ImagePickerPlatform.instance;
    ImagePickerPlatform.instance = picker;
    addTearDown(() => ImagePickerPlatform.instance = previous);
    return picker;
  }

  @override
  Future<XFile?> getImageFromSource({
    required ImageSource source,
    ImagePickerOptions options = const ImagePickerOptions(),
  }) async {
    calls.add((source, options.maxWidth, options.imageQuality));
    final waiting = pending;
    if (waiting != null) return waiting.future;
    final error = source == ImageSource.camera ? cameraError : galleryError;
    if (error != null) throw error;
    return XFile.fromData(
      Uint8List(0),
      name: '${source.name}.jpg',
      path: '${source.name}.jpg',
    );
  }
}
