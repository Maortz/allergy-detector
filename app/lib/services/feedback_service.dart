import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/feedback_type.dart';

/// Stores product reports in `feedback_reports` (report-issue.md §5.5, #509),
/// with the optional picked image in the private `report-images` Storage
/// bucket (§7.3, #582).
class FeedbackService {
  final SupabaseClient _client;

  /// The signed-in user's id, or null without a session. Defaults to the
  /// client's current user; tests inject one instead of minting a session.
  final String? Function() _currentUserId;

  FeedbackService(this._client, {String? Function()? currentUserId})
      : _currentUserId = currentUserId ?? (() => _client.auth.currentUser?.id);

  /// The private Storage bucket for report images
  /// (`supabase/migrations/20261223000000_add_report_images.sql`).
  static const imageBucket = 'report-images';

  /// Content types the bucket accepts, by lower-case file extension.
  static const _contentTypes = {
    'jpg': 'image/jpeg',
    'jpeg': 'image/jpeg',
    'png': 'image/png',
    'webp': 'image/webp',
    'heic': 'image/heic',
    'heif': 'image/heif',
  };

  /// Inserts one `feedback_reports` row.
  ///
  /// With an [image], uploads it first to `<user id>/<file>` in [imageBucket]
  /// and stores that path in `image_path`. An upload failure, or no signed-in
  /// user to own the upload, fails the whole submit before the row is
  /// inserted, so the user never gets a success screen for a report whose
  /// image was dropped.
  ///
  /// [type] must be a [FeedbackType.key]; any other string throws
  /// [ArgumentError] before a request is made. Supabase errors are rethrown,
  /// so the report form shows its error toast and stays open.
  Future<void> submitFeedback({
    required String productId,
    required String type,
    required String message,
    XFile? image,
  }) async {
    final storedType = FeedbackType.fromKey(type);
    final imagePath = image == null ? null : await _uploadImage(image);
    await _client.from('feedback_reports').insert({
      'product_id': productId,
      'type': storedType.key,
      'message': message,
      'image_path': ?imagePath,
    });
  }

  /// Uploads [image] into the user's own folder and returns the object path.
  Future<String> _uploadImage(XFile image) async {
    final userId = _currentUserId();
    if (userId == null) {
      throw StateError('No signed-in user to own the report image upload');
    }
    // Mobile pickers usually leave mimeType null; web sets it and may give a
    // name without an extension.
    final mimeType = image.mimeType;
    final contentType = _contentTypes.containsValue(mimeType)
        ? mimeType!
        : _contentTypes[_extensionOf(image.name)];
    if (contentType == null) {
      throw ArgumentError.value(
        image.name,
        'image',
        'Unsupported report image type',
      );
    }
    final path = '$userId/${DateTime.now().microsecondsSinceEpoch}.'
        '${contentType.split('/').last}';
    await _client.storage.from(imageBucket).uploadBinary(
          path,
          await image.readAsBytes(),
          fileOptions: FileOptions(contentType: contentType),
        );
    return path;
  }

  static String _extensionOf(String name) {
    final dot = name.lastIndexOf('.');
    return dot < 0 ? '' : name.substring(dot + 1).toLowerCase();
  }
}
