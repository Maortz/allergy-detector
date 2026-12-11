import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'e2e_waits.dart';

/// Presses the system back button (#432, NAV-02).
///
/// Sends the engine's `popRoute` message on `flutter/navigation`: what
/// Android's back key and the web engine's `popstate` handler both deliver.
/// The browser-chrome back button itself cannot be pressed from inside the
/// page.
Future<void> pressSystemBack(WidgetTester tester) async {
  await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
    SystemChannels.navigation.name,
    SystemChannels.navigation.codec
        .encodeMethodCall(const MethodCall('popRoute')),
    (_) {},
  );
  await tester.pump();
  await settle(tester);
}

/// Records `SystemNavigator.pop` calls instead of letting them reach the
/// platform (on Android it would exit the app and end the test; on web the
/// engine would leave the page).
///
/// Mocks the whole `flutter/platform` channel (every other method answers
/// `null`), so keep it scoped to the single root-back step. The mock is
/// removed by `addTearDown`, also when the test fails.
List<MethodCall> recordSystemNavigatorPop(WidgetTester tester) {
  final calls = <MethodCall>[];
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method == 'SystemNavigator.pop') calls.add(call);
    return null;
  });
  addTearDown(
    () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
  );
  return calls;
}

/// Sets the OS brightness the app sees (`PlatformDispatcher.platformBrightness`)
/// — the same input `adb shell cmd uimode night` and CDP
/// `prefers-color-scheme` emulation reach the app through (SET-02).
Future<void> setPlatformBrightness(
  WidgetTester tester,
  Brightness brightness,
) async {
  tester.platformDispatcher.platformBrightnessTestValue = brightness;
  await tester.pump();
  await settle(tester);
}
