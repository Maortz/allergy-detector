import 'package:image_picker/image_picker.dart';

import 'product_photo_service.dart';

/// The add-product wizard's two photo slots (#648).
enum ProductPhotoSlot {
  front(maxDimension: 1600),
  label(maxDimension: 2400);

  const ProductPhotoSlot({required this.maxDimension});

  /// Longest side the picker downscales to. The label keeps more pixels so
  /// small ingredient print stays readable (checked on a real, dense label in
  /// the #648 PR).
  final double maxDimension;

  /// JPEG quality the picker re-encodes at.
  static const int imageQuality = 85;
}

/// The wizard's per-slot photo state: the picked photo, its uploaded object
/// path, and the error of its last failed upload (#648).
///
/// Uploads happen on submit, one slot at a time ([uploadPending]). An uploaded
/// photo keeps its path, so a retry after a failed save does not upload it
/// again. A slot already uploading is not uploaded a second time: a repeated
/// call joins the pending upload. A result that arrives after its photo was
/// replaced or cleared is discarded (#351): it must not mark the new photo
/// uploaded or failed.
class ProductPhotoUploads {
  final Map<ProductPhotoSlot, XFile> _photos = {};
  final Map<ProductPhotoSlot, String> _paths = {};
  final Map<ProductPhotoSlot, Object> _errors = {};

  /// The pending upload of each slot's current photo.
  final Map<ProductPhotoSlot, Future<bool>> _inFlight = {};

  /// The photo picked for [slot], or null.
  XFile? photo(ProductPhotoSlot slot) => _photos[slot];

  /// The object path [slot]'s photo was uploaded to, or null.
  String? uploadedPath(ProductPhotoSlot slot) => _paths[slot];

  /// The error of [slot]'s last failed upload, or null.
  Object? error(ProductPhotoSlot slot) => _errors[slot];

  /// Whether [slot]'s last upload failed.
  bool failed(ProductPhotoSlot slot) => _errors[slot] != null;

  /// The slots whose last upload failed.
  Set<ProductPhotoSlot> get failedSlots => {
        for (final slot in ProductPhotoSlot.values)
          if (failed(slot)) slot,
      };

  /// Whether any slot holds a photo.
  bool get hasPhotos => _photos.isNotEmpty;

  /// Puts [photo] in [slot] (null empties it) and forgets the slot's uploaded
  /// path, error and pending upload.
  void select(ProductPhotoSlot slot, XFile? photo) {
    if (photo == null) {
      _photos.remove(slot);
    } else {
      _photos[slot] = photo;
    }
    _paths.remove(slot);
    _errors.remove(slot);
    _inFlight.remove(slot);
  }

  /// Empties both slots.
  void clear() {
    _photos.clear();
    _paths.clear();
    _errors.clear();
    _inFlight.clear();
  }

  /// Removes the photo of every failed slot, so a submit goes without it.
  void dropFailed() {
    for (final slot in failedSlots) {
      select(slot, null);
    }
  }

  /// Uploads [slot]'s photo unless it is absent or already uploaded. True when
  /// the slot needs nothing more. While the photo is still uploading, a repeated
  /// call returns the pending upload instead of starting another one. A result
  /// for a photo that was replaced or cleared meanwhile is discarded (returns
  /// false, records nothing).
  Future<bool> uploadSlot(
    ProductPhotoSlot slot,
    ProductPhotoUploader uploader,
  ) {
    final photo = _photos[slot];
    if (photo == null || _paths[slot] != null) return Future.value(true);
    final pending = _inFlight[slot];
    if (pending != null) return pending;
    late final Future<bool> upload;
    upload = _upload(slot, photo, uploader).whenComplete(() {
      if (identical(_inFlight[slot], upload)) _inFlight.remove(slot);
    });
    return _inFlight[slot] = upload;
  }

  Future<bool> _upload(
    ProductPhotoSlot slot,
    XFile photo,
    ProductPhotoUploader uploader,
  ) async {
    _errors.remove(slot);
    try {
      final path = await uploader.upload(photo);
      if (!identical(_photos[slot], photo)) return false;
      _paths[slot] = path;
      return true;
    } catch (e) {
      if (!identical(_photos[slot], photo)) return false;
      _errors[slot] = e;
      return false;
    }
  }

  /// Uploads front, then label, one at a time; returns [failedSlots].
  Future<Set<ProductPhotoSlot>> uploadPending(
    ProductPhotoUploader uploader,
  ) async {
    for (final slot in ProductPhotoSlot.values) {
      await uploadSlot(slot, uploader);
    }
    return failedSlots;
  }
}
