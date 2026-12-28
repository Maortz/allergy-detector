import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/feedback_type.dart';
import 'auth_service.dart';
import 'report_image_bytes.dart';

/// Stores product reports in `feedback_reports` (report-issue.md §5.5, #509),
/// with the optional picked image in the private `report-images` Storage
/// bucket (§7.3, #582).
class FeedbackService {
  final SupabaseClient _client;

  /// The signed-in user's id, or null without a session. Defaults to the
  /// client's current user; tests inject one instead of minting a session.
  final String? Function() _currentUserId;

  /// Makes sure a session exists before an upload that needs the user id
  /// (#175); the guest session may still be on its way at start-up (#702),
  /// or gone because the server refused the saved sign-in (#710).
  /// Defaults to [AuthService.ensureSession] on the client; tests inject one.
  final Future<void> Function() _ensureSession;

  FeedbackService(
    this._client, {
    String? Function()? currentUserId,
    Future<void> Function()? ensureSession,
  })  : _currentUserId = currentUserId ?? (() => _client.auth.currentUser?.id),
        _ensureSession =
            ensureSession ?? (() => AuthService(_client).ensureSession());

  /// The private Storage bucket for report images
  /// (`supabase/migrations/20261223000000_add_report_images.sql`).
  static const imageBucket = 'report-images';

  /// Inserts one `feedback_reports` row.
  ///
  /// With an [image], uploads it first to `<user id>/<file>` in [imageBucket]
  /// and stores that path in `image_path`. An upload failure, or no signed-in
  /// user to own the upload, fails the whole submit before the row is
  /// inserted, so the user never gets a success screen for a report whose
  /// image was dropped. With an [image], first waits for the session (#702)
  /// and fails like any Supabase error if none can be created.
  ///
  /// The content type and extension come from the image's bytes, not its
  /// name: the Android picker re-encodes a downscaled `.heic`/`.gif` pick to
  /// JPEG but keeps the name. A format the bucket does not accept (GIF, AVIF,
  /// ...) throws [UnsupportedReportImageException] before any request. A
  /// JPEG, PNG or WebP is uploaded with only its image data, so EXIF/GPS and
  /// all other metadata are removed; a HEIC/HEIF has its EXIF (GPS included)
  /// and XMP items overwritten in place (#609) ([stripReportImageMetadata]).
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
    final bytes = await image.readAsBytes();
    final format = sniffReportImageFormat(bytes);
    if (format == null) {
      throw UnsupportedReportImageException(
        'not a JPEG, PNG, WebP or HEIC/HEIF image: ${image.name}',
      );
    }
    await _ensureSession();
    final userId = _currentUserId();
    if (userId == null) {
      throw StateError('No signed-in user to own the report image upload');
    }
    final cleaned = stripReportImageMetadata(bytes, format);
    final path = '$userId/${DateTime.now().microsecondsSinceEpoch}.'
        '${format.extension}';
    await _client.storage.from(imageBucket).uploadBinary(
          path,
          cleaned,
          fileOptions: FileOptions(contentType: format.contentType),
        );
    return path;
  }
}
