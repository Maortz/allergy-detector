/// The time limits of the add-product save (#703): every request of the save
/// (brand lookup/insert, `add_product_with_allergens`, `product_photo_folder`
/// and the photo upload) has one, so a save on a dead connection always ends.
///
/// `.timeout` does not cancel the HTTP request: the server may still finish
/// it. The wizard's request id (`p_request_id`) makes a retry after such a
/// request safe, as it returns the product the first attempt saved.
///
/// Why these values: 15 s matches the app's other per-request limits, and a
/// healthy request answers in under a second, so it only ends a dead
/// connection. A photo upload gets 15 s plus its size at 16 KiB/s (a weak
/// EDGE/3G uplink), so a ~2 MB label photo still has about two minutes.
class SaveTimeouts {
  const SaveTimeouts({
    this.request = const Duration(seconds: 15),
    this.slowUploadBytesPerSecond = 16 * 1024,
  });

  /// The limit of one request (and the base of an upload's limit).
  final Duration request;

  /// The slowest upload speed a photo upload is given time for.
  final int slowUploadBytesPerSecond;

  /// The limit of uploading [bytes]: [request] plus the time [bytes] take at
  /// [slowUploadBytesPerSecond].
  Duration upload(int bytes) =>
      request +
      Duration(
        microseconds:
            bytes * Duration.microsecondsPerSecond ~/ slowUploadBytesPerSecond,
      );
}
