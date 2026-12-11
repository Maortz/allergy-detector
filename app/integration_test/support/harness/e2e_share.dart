import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// share_plus's method channel (`MethodChannelShare.channel`). On Android a
/// request on it is exactly what opens the native share sheet.
const MethodChannel kSharePlusChannel =
    MethodChannel('dev.fluttercommunity.plus/share');

/// What [recordNativeShare] answers. share_plus maps every result except `''`
/// and `dev.fluttercommunity.plus/share/unavailable` to
/// `ShareResultStatus.success`, so the app takes its native-share path.
const String kRecordedShareResult = 'e2e.recorded-share';

/// Records share_plus `share` requests instead of letting them reach the
/// platform (#433, DET-01 on Android).
///
/// Why a mock: `integration_test` can neither see nor dismiss native UI
/// (docs/testing/e2e-framework-decision.md, "Native OS dialogs"), and an open
/// share sheet would cover every later case. The request on the channel is
/// the observable contract: the app asked the OS to share this text.
///
/// The mock is removed by `addTearDown`, also when the test fails. Returns the
/// live list of recorded calls.
List<MethodCall> recordNativeShare(WidgetTester tester) {
  final calls = <MethodCall>[];
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(kSharePlusChannel, (call) async {
    calls.add(call);
    return kRecordedShareResult;
  });
  addTearDown(
    () => messenger.setMockMethodCallHandler(kSharePlusChannel, null),
  );
  return calls;
}
