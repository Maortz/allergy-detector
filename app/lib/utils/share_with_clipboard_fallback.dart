import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

/// What happened when the user asked to share (#391, #501).
enum ShareOutcome {
  /// The OS share sheet handled it (shared or dismissed by the user).
  sharedNatively,

  /// Native share was unavailable; the text was copied to the clipboard.
  copiedToClipboard,

  /// Native share was unavailable and the clipboard write failed too.
  failed,
}

/// Opens the native share sheet with [ShareParams]. Injectable for tests.
typedef ShareFn = Future<ShareResult> Function(ShareParams params);

/// Writes [ClipboardData] to the clipboard. Injectable for tests.
typedef CopyFn = Future<void> Function(ClipboardData data);

/// Shares [text] through the OS share sheet. When native sharing is
/// unavailable (web without the Web Share API, the test harness) it copies
/// [text] to the clipboard instead, at most once (#391). A clipboard
/// `PlatformException` (e.g. `copy_fail` in a browser that denies the write)
/// yields [ShareOutcome.failed] instead of throwing (#501). Errors that are not
/// `PlatformException`s propagate: they are bugs, not unavailability.
Future<ShareOutcome> shareWithClipboardFallback(
  String text, {
  ShareFn? share,
  CopyFn? copy,
}) async {
  final doShare = share ?? SharePlus.instance.share;
  final doCopy = copy ?? Clipboard.setData;
  try {
    final result = await doShare(ShareParams(text: text));
    if (result.status != ShareResultStatus.unavailable) {
      return ShareOutcome.sharedNatively;
    }
  } on PlatformException catch (e) {
    if (kDebugMode) {
      debugPrint('Native share failed, falling back to clipboard: $e');
    }
  }
  try {
    await doCopy(ClipboardData(text: text));
    return ShareOutcome.copiedToClipboard;
  } on PlatformException catch (e) {
    if (kDebugMode) debugPrint('Clipboard fallback failed: $e');
    return ShareOutcome.failed;
  }
}
