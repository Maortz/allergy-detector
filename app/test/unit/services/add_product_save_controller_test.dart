import 'dart:async';
import 'dart:math';

import 'package:app/services/add_product_save_controller.dart';
import 'package:flutter_test/flutter_test.dart';

final _uuidV4 = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$');

void main() {
  test('one random v4 request id per controller', () {
    final a = AddProductSaveController();
    final b = AddProductSaveController();
    addTearDown(a.dispose);
    addTearDown(b.dispose);
    expect(a.requestId, matches(_uuidV4));
    expect(a.requestId, a.requestId);
    expect(a.requestId, isNot(b.requestId));
    expect(AddProductSaveController.newRequestId(Random(1)), matches(_uuidV4));
  });

  testWidgets('run reports the phase and offers to stop after the wait',
      (tester) async {
    final save = AddProductSaveController();
    addTearDown(save.dispose);
    var notified = 0;
    save.addListener(() => notified++);
    final photos = Completer<void>();

    final result = save.run(AddProductSavePhase.uploadingPhotos, photos.future);
    expect(save.phase, AddProductSavePhase.uploadingPhotos);
    expect(save.canStopWaiting, isFalse);

    await tester.pump(const Duration(seconds: 7));
    expect(save.canStopWaiting, isFalse);
    photos.complete();
    await result;
    save.run(AddProductSavePhase.saving, Completer<void>().future).ignore();
    expect(save.phase, AddProductSavePhase.saving);
    await tester.pump(const Duration(seconds: 1));
    expect(save.canStopWaiting, isTrue,
        reason: 'the wait counts from the start of the attempt');
    expect(notified, greaterThanOrEqualTo(3));

    save.end();
    expect(save.phase, AddProductSavePhase.idle);
    expect(save.canStopWaiting, isFalse);
  });

  testWidgets('stopWaiting drops the late value and the late error',
      (tester) async {
    final save = AddProductSaveController();
    addTearDown(save.dispose);
    final value = Completer<String>();
    final error = Completer<String>();
    String? got;
    Object? failed;
    save.run(AddProductSavePhase.saving, value.future).then((v) => got = v);
    save
        .run(AddProductSavePhase.saving, error.future)
        .then((_) {}, onError: (Object e) {
      failed = e;
    });

    save.stopWaiting();
    expect(save.phase, AddProductSavePhase.idle);
    value.complete('late');
    error.completeError(StateError('late'));
    await tester.pump();
    expect(got, isNull);
    expect(failed, isNull);
  });

  testWidgets('a new attempt after stopping gets its own results',
      (tester) async {
    final save = AddProductSaveController();
    addTearDown(save.dispose);
    final old = Completer<String>();
    save.run(AddProductSavePhase.saving, old.future).ignore();
    save.stopWaiting();
    final fresh = save.run(AddProductSavePhase.saving, Future.value('new'));
    old.complete('old');
    expect(await fresh, 'new');
    save.end();
  });

  testWidgets('end cancels the stop offer; a result after dispose is dropped',
      (tester) async {
    final save = AddProductSaveController();
    final work = Completer<int>();
    int? got;
    save.run(AddProductSavePhase.saving, work.future).then((v) => got = v);
    save.end();
    await tester.pump(const Duration(seconds: 9));
    expect(save.canStopWaiting, isFalse);
    save.run(AddProductSavePhase.saving, Completer<int>().future).ignore();
    save.dispose();
    work.complete(1);
    await tester.pump(const Duration(seconds: 9));
    expect(got, isNull);
  });
}
