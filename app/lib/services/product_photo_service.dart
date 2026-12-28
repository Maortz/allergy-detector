import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'auth_service.dart';
import 'report_image_bytes.dart';
import 'save_timeouts.dart';

/// Uploads one product photo and returns its stored reference (#648).
abstract interface class ProductPhotoUploader {
  /// Uploads [photo] and returns its object path in the photo bucket.
  Future<String> upload(XFile photo);
}

/// Uploads the add-product wizard's photos to the public `product-photos`
/// bucket (#648, community-verification design D6).
///
/// Each photo goes into the account's own folder, a random uuid the
/// `product_photo_folder` RPC returns (never the user id: products are
/// public, #645). Before any request the bytes are sniffed and stripped of
/// their metadata (EXIF/GPS) with `report_image_bytes.dart`; a file that is
/// not a JPEG, PNG, WebP or HEIC/HEIF image, or that does not parse, throws
/// [UnsupportedReportImageException]. Without a session the upload fails
/// before asking for a folder. A refused upload (daily cap, size limit)
/// rethrows the [StorageException].
///
/// Each request has a time limit (#703): the folder RPC
/// `SaveTimeouts.request`, the upload `SaveTimeouts.upload` of the cleaned
/// size; past it the upload throws `TimeoutException`.
class ProductPhotoService implements ProductPhotoUploader {
  ProductPhotoService(
    SupabaseClient client, {
    Future<void> Function()? ensureSession,
    SaveTimeouts timeouts = const SaveTimeouts(),
  })  : _client = client,
        _ensureSession =
            ensureSession ?? (() => AuthService(client).ensureSession()),
        _timeouts = timeouts;

  /// The Storage bucket the migration creates.
  static const String bucket = 'product-photos';

  final SupabaseClient _client;
  final Future<void> Function() _ensureSession;
  final SaveTimeouts _timeouts;

  @override
  Future<String> upload(XFile photo) async {
    final bytes = await photo.readAsBytes();
    final format = sniffReportImageFormat(bytes);
    if (format == null) {
      throw UnsupportedReportImageException(
        'not a JPEG, PNG, WebP or HEIC/HEIF image: ${photo.name}',
      );
    }
    final Uint8List cleaned;
    try {
      cleaned = stripReportImageMetadata(bytes, format);
    } on FormatException {
      throw UnsupportedReportImageException('damaged image: ${photo.name}');
    }
    await _ensureSession();
    // Not cached: one small RPC per photo, and no stale folder after a
    // sign-in switches accounts.
    final folder = await _client
        .rpc('product_photo_folder')
        .timeout(_timeouts.request) as String;
    final path =
        '$folder/${DateTime.now().microsecondsSinceEpoch}.${format.extension}';
    await _client.storage
        .from(bucket)
        .uploadBinary(
          path,
          cleaned,
          fileOptions: FileOptions(contentType: format.contentType),
        )
        .timeout(_timeouts.upload(cleaned.length));
    return path;
  }
}
