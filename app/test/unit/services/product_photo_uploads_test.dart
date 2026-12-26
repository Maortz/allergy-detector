// Issue #648: the wizard's per-slot photo state and the sequential upload on
// submit, including the stale-result guard (a photo replaced or cleared while
// its upload is in flight must not be marked uploaded or failed, #351).
import 'dart:async';
import 'dart:typed_data';

import 'package:app/services/product_photo_service.dart';
import 'package:app/services/product_photo_uploads.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';

/// Uploads keyed by `photo.name`: records each request, waits on the name's
/// [Completer] when one is set, and throws the name's error when one is set.
class _FakeUploader implements ProductPhotoUploader {
  final List<String> calls = [];
  final Map<String, Completer<void>> gates = {};
  final Map<String, Object> errors = {};

  @override
  Future<String> upload(XFile photo) async {
    calls.add(photo.name);
    final gate = gates[photo.name];
    if (gate != null) await gate.future;
    final error = errors[photo.name];
    if (error != null) throw error;
    return 'folder/${photo.name}';
  }
}

XFile _photo(String n) => XFile.fromData(Uint8List(0), name: n, path: n);

void main() {
  group('ProductPhotoUploads (#648)', () {
    late _FakeUploader uploader;
    late ProductPhotoUploads photos;
    late XFile front;
    late XFile label;

    setUp(() {
      uploader = _FakeUploader();
      photos = ProductPhotoUploads();
      front = _photo('front.jpg');
      label = _photo('label.jpg');
    });

    test('uploads front then label, one at a time', () async {
      photos
        ..select(ProductPhotoSlot.front, front)
        ..select(ProductPhotoSlot.label, label);
      final gate = uploader.gates['front.jpg'] = Completer<void>();

      final done = photos.uploadPending(uploader);
      await pumpEventQueue();
      expect(uploader.calls, ['front.jpg']);

      gate.complete();
      await pumpEventQueue();
      expect(uploader.calls, ['front.jpg', 'label.jpg']);

      expect(await done, isEmpty);
      expect(photos.uploadedPath(ProductPhotoSlot.front), 'folder/front.jpg');
      expect(photos.uploadedPath(ProductPhotoSlot.label), 'folder/label.jpg');
    });

    test('no photos: nothing is uploaded and nothing fails', () async {
      expect(await photos.uploadPending(uploader), isEmpty);
      expect(uploader.calls, isEmpty);
      expect(photos.hasPhotos, isFalse);
    });

    test('an uploaded photo is not uploaded again', () async {
      photos
        ..select(ProductPhotoSlot.front, front)
        ..select(ProductPhotoSlot.label, label);

      await photos.uploadPending(uploader);
      await photos.uploadPending(uploader);

      expect(uploader.calls, ['front.jpg', 'label.jpg']);
    });

    test('a second call while the slot is uploading joins the first',
        () async {
      photos.select(ProductPhotoSlot.label, label);
      final gate = uploader.gates['label.jpg'] = Completer<void>();

      final first = photos.uploadSlot(ProductPhotoSlot.label, uploader);
      await pumpEventQueue();
      final second = photos.uploadSlot(ProductPhotoSlot.label, uploader);
      gate.complete();

      expect(await Future.wait([first, second]), [true, true]);
      expect(uploader.calls, ['label.jpg']);
      expect(photos.uploadedPath(ProductPhotoSlot.label), 'folder/label.jpg');
    });

    test('a submit during a tile retry does not upload the slot again',
        () async {
      photos
        ..select(ProductPhotoSlot.front, front)
        ..select(ProductPhotoSlot.label, label);
      final gate = uploader.gates['label.jpg'] = Completer<void>();

      final retry = photos.uploadSlot(ProductPhotoSlot.label, uploader);
      await pumpEventQueue();
      final submit = photos.uploadPending(uploader);
      await pumpEventQueue();
      gate.complete();

      expect(await retry, isTrue);
      expect(await submit, isEmpty);
      expect(uploader.calls, ['label.jpg', 'front.jpg']);
    });

    test('a failed upload can be retried once it has settled', () async {
      photos.select(ProductPhotoSlot.label, label);
      uploader.errors['label.jpg'] = Exception('offline');
      expect(await photos.uploadSlot(ProductPhotoSlot.label, uploader), isFalse);

      uploader.errors.remove('label.jpg');
      expect(await photos.uploadSlot(ProductPhotoSlot.label, uploader), isTrue);

      expect(uploader.calls, ['label.jpg', 'label.jpg']);
      expect(photos.uploadedPath(ProductPhotoSlot.label), 'folder/label.jpg');
    });

    test('a replaced photo uploads even while the old one is in flight',
        () async {
      photos.select(ProductPhotoSlot.front, front);
      final gate = uploader.gates['front.jpg'] = Completer<void>();

      final old = photos.uploadSlot(ProductPhotoSlot.front, uploader);
      await pumpEventQueue();
      photos.select(ProductPhotoSlot.front, _photo('other.jpg'));
      final fresh = photos.uploadSlot(ProductPhotoSlot.front, uploader);

      expect(await fresh, isTrue);
      gate.complete();
      expect(await old, isFalse);
      expect(uploader.calls, ['front.jpg', 'other.jpg']);
      expect(photos.uploadedPath(ProductPhotoSlot.front), 'folder/other.jpg');
    });

    test('a failure is recorded and the other slot still uploads', () async {
      final error = Exception('offline');
      uploader.errors['label.jpg'] = error;
      photos
        ..select(ProductPhotoSlot.front, front)
        ..select(ProductPhotoSlot.label, label);

      final failed = await photos.uploadPending(uploader);

      expect(failed, {ProductPhotoSlot.label});
      expect(photos.failedSlots, {ProductPhotoSlot.label});
      expect(photos.uploadedPath(ProductPhotoSlot.front), 'folder/front.jpg');
      expect(photos.uploadedPath(ProductPhotoSlot.label), isNull);
      expect(photos.error(ProductPhotoSlot.label), same(error));
      expect(photos.failed(ProductPhotoSlot.label), isTrue);
      expect(photos.failed(ProductPhotoSlot.front), isFalse);
    });

    test('selecting a new photo clears its uploaded path and error', () async {
      uploader.errors['label.jpg'] = Exception('offline');
      photos
        ..select(ProductPhotoSlot.front, front)
        ..select(ProductPhotoSlot.label, label);
      await photos.uploadPending(uploader);

      final otherFront = _photo('front-2.jpg');
      final otherLabel = _photo('label-2.jpg');
      photos
        ..select(ProductPhotoSlot.front, otherFront)
        ..select(ProductPhotoSlot.label, otherLabel);

      expect(photos.uploadedPath(ProductPhotoSlot.front), isNull);
      expect(photos.error(ProductPhotoSlot.label), isNull);
      expect(photos.failedSlots, isEmpty);
      expect(photos.photo(ProductPhotoSlot.front), same(otherFront));
      expect(photos.photo(ProductPhotoSlot.label), same(otherLabel));
    });

    test('a result for a replaced photo is discarded', () async {
      photos.select(ProductPhotoSlot.front, front);
      final gate = uploader.gates['front.jpg'] = Completer<void>();
      uploader.errors['front.jpg'] = Exception('offline');

      final done = photos.uploadSlot(ProductPhotoSlot.front, uploader);
      await pumpEventQueue();
      final other = _photo('other.jpg');
      photos.select(ProductPhotoSlot.front, other);
      gate.complete();

      expect(await done, isFalse);
      expect(photos.failed(ProductPhotoSlot.front), isFalse);
      expect(photos.uploadedPath(ProductPhotoSlot.front), isNull);
      expect(photos.photo(ProductPhotoSlot.front), same(other));
    });

    test('a successful result for a replaced photo is discarded too',
        () async {
      photos.select(ProductPhotoSlot.front, front);
      final gate = uploader.gates['front.jpg'] = Completer<void>();

      final done = photos.uploadSlot(ProductPhotoSlot.front, uploader);
      await pumpEventQueue();
      photos.select(ProductPhotoSlot.front, _photo('other.jpg'));
      gate.complete();

      expect(await done, isFalse);
      expect(photos.uploadedPath(ProductPhotoSlot.front), isNull);
    });

    test('a result after clear is discarded', () async {
      photos.select(ProductPhotoSlot.label, label);
      final gate = uploader.gates['label.jpg'] = Completer<void>();

      final done = photos.uploadSlot(ProductPhotoSlot.label, uploader);
      await pumpEventQueue();
      photos.clear();
      gate.complete();

      expect(await done, isFalse);
      expect(photos.photo(ProductPhotoSlot.label), isNull);
      expect(photos.uploadedPath(ProductPhotoSlot.label), isNull);
      expect(photos.failed(ProductPhotoSlot.label), isFalse);
      expect(photos.hasPhotos, isFalse);
    });

    test('dropFailed removes failed photos only', () async {
      uploader.errors['label.jpg'] = Exception('offline');
      photos
        ..select(ProductPhotoSlot.front, front)
        ..select(ProductPhotoSlot.label, label);
      await photos.uploadPending(uploader);

      photos.dropFailed();

      expect(photos.photo(ProductPhotoSlot.front), same(front));
      expect(photos.uploadedPath(ProductPhotoSlot.front), 'folder/front.jpg');
      expect(photos.photo(ProductPhotoSlot.label), isNull);
      expect(photos.failedSlots, isEmpty);
    });

    test('the label is picked larger than the front', () {
      expect(ProductPhotoSlot.front.maxDimension, 1600);
      expect(ProductPhotoSlot.label.maxDimension, 2400);
      expect(ProductPhotoSlot.imageQuality, 85);
    });
  });
}
