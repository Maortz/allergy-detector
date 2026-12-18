// Unit tests for the share → clipboard fallback (#501, #391).
import 'package:app/utils/share_with_clipboard_fallback.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:share_plus/share_plus.dart';

const _text = 'בדקתי את פסטו בולו באפליקציית Allergy Detector';

ShareFn _returns(ShareResultStatus status) =>
    (_) async => ShareResult('raw', status);

ShareFn _throws(Object error) => (_) async => throw error;

PlatformException _copyFail() => PlatformException(
      code: 'copy_fail',
      message: 'Clipboard.setData failed.',
    );

void main() {
  late List<ClipboardData> copies;
  late bool copyFails;

  setUp(() {
    copies = [];
    copyFails = false;
  });

  Future<void> copy(ClipboardData data) async {
    copies.add(data);
    if (copyFails) throw _copyFail();
  }

  group('shareWithClipboardFallback (#501)', () {
    test('native share success: sharedNatively, clipboard untouched',
        () async {
      final outcome = await shareWithClipboardFallback(_text,
          share: _returns(ShareResultStatus.success), copy: copy);
      expect(outcome, ShareOutcome.sharedNatively);
      expect(copies, isEmpty);
    });

    test('sheet dismissed: sharedNatively, clipboard untouched', () async {
      final outcome = await shareWithClipboardFallback(_text,
          share: _returns(ShareResultStatus.dismissed), copy: copy);
      expect(outcome, ShareOutcome.sharedNatively);
      expect(copies, isEmpty);
    });

    test('unavailable: copies the text once, copiedToClipboard', () async {
      final outcome = await shareWithClipboardFallback(_text,
          share: _returns(ShareResultStatus.unavailable), copy: copy);
      expect(outcome, ShareOutcome.copiedToClipboard);
      expect(copies.single.text, _text);
    });

    test('unavailable + copy_fail: failed after exactly one copy attempt',
        () async {
      copyFails = true;
      final outcome = await shareWithClipboardFallback(_text,
          share: _returns(ShareResultStatus.unavailable), copy: copy);
      expect(outcome, ShareOutcome.failed);
      expect(copies, hasLength(1));
    });

    test('share PlatformException: falls back to the clipboard', () async {
      final outcome = await shareWithClipboardFallback(_text,
          share: _throws(PlatformException(code: 'share_fail')), copy: copy);
      expect(outcome, ShareOutcome.copiedToClipboard);
      expect(copies.single.text, _text);
    });

    test('share PlatformException + copy_fail: failed, one copy attempt',
        () async {
      copyFails = true;
      final outcome = await shareWithClipboardFallback(_text,
          share: _throws(PlatformException(code: 'share_fail')), copy: copy);
      expect(outcome, ShareOutcome.failed);
      expect(copies, hasLength(1));
    });

    test('a non-platform share error propagates and never copies', () async {
      await expectLater(
        shareWithClipboardFallback(_text,
            share: _throws(StateError('bug')), copy: copy),
        throwsStateError,
      );
      expect(copies, isEmpty);
    });
  });
}
