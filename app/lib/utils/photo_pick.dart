import 'dart:async';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:permission_handler/permission_handler.dart'
    show openAppSettings;

import '../services/photo_pick_failure.dart';
import 'app_toast.dart';
import 'photo_source_picker.dart';

/// The copy shown when a photo pick fails (#698).
abstract final class PhotoPickMessages {
  static const String cameraDenied =
      'גישה למצלמה נדחתה. אפשר לאשר אותה בהגדרות המכשיר או לבחור תמונה מהגלריה.';
  static const String openSettings = 'פתח הגדרות';
  static const String failed = 'אירעה שגיאה בבחירת התמונה. אפשר לנסות שוב.';
}

/// Shows the camera/gallery sheet (gallery only on web) and picks a photo at
/// most [maxDimension] px on its longest edge.
///
/// Returns null when cancelled or failed. A failure is told here, in one
/// place for every screen (#698): a refused camera offers the app's settings,
/// any other error a general message; nothing else on the screen changes.
Future<XFile?> pickPhoto(
  BuildContext context, {
  required ImagePicker picker,
  required double maxDimension,
  required int imageQuality,
  Future<bool> Function() openSettings = openAppSettings,
}) async {
  final source = await showPhotoSourcePicker(context);
  if (source == null || !context.mounted) return null;
  try {
    return await picker.pickImage(
      source: source,
      maxWidth: maxDimension,
      maxHeight: maxDimension,
      imageQuality: imageQuality,
    );
  } on Exception catch (e) {
    debugPrint('pickPhoto: ${source.name} pick failed: $e');
    if (context.mounted) {
      _showFailure(context, PhotoPickFailure.fromError(e), openSettings);
    }
    return null;
  }
}

void _showFailure(
  BuildContext context,
  PhotoPickFailure failure,
  Future<bool> Function() openSettings,
) {
  switch (failure) {
    case PhotoPickFailure.cameraDenied:
      AppToast.error(
        context,
        PhotoPickMessages.cameraDenied,
        action: SnackBarAction(
          label: PhotoPickMessages.openSettings,
          onPressed: () => unawaited(_openSettings(openSettings)),
        ),
      );
    case PhotoPickFailure.other:
      AppToast.error(context, PhotoPickMessages.failed);
  }
}

Future<void> _openSettings(Future<bool> Function() openSettings) async {
  try {
    await openSettings();
  } on Exception catch (e) {
    debugPrint('pickPhoto: opening the app settings failed: $e');
  }
}
