// A url_launcher platform fake for widget, unit and golden tests (#707).
//
// Modelled on `integration_test/support/suite_d/suite_d_url_launcher.dart`,
// with configurable outcomes: the real Android plugin throws
// `PlatformException(ACTIVITY_NOT_FOUND)` when no app can open a link, and
// `canLaunch` answers false on Android 11+ without a `<queries>` entry.
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:url_launcher_platform_interface/link.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

/// What [FakeUrlLauncher] answers when asked to launch a URL.
enum FakeLaunchOutcome {
  /// An app opened the link.
  opens,

  /// The platform answered false.
  refuses,

  /// The platform threw `PlatformException(ACTIVITY_NOT_FOUND)`.
  throws,

  /// No plugin is registered (`MissingPluginException`).
  missingPlugin,

  /// The platform implementation threw something unexpected (a [StateError]).
  throwsUnexpected,
}

/// A [UrlLauncherPlatform] that records every launch and answers [outcome].
final class FakeUrlLauncher extends UrlLauncherPlatform {
  FakeUrlLauncher([this.outcome = FakeLaunchOutcome.opens]);

  /// The answer to the next launch. Mutable, so a test can change it midway.
  FakeLaunchOutcome outcome;

  /// Every URL passed to `launchUrl` / `launch`, in order.
  final List<String> launched = [];

  /// How often `canLaunch` was asked.
  int canLaunchCalls = 0;

  /// When set, every launch waits for it to complete before answering.
  Completer<void>? hold;

  @override
  LinkDelegate? get linkDelegate => null;

  @override
  Future<bool> canLaunch(String url) async {
    canLaunchCalls++;
    // What Android 11+ answers without a `<queries>` manifest entry (#707).
    return false;
  }

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) => _launch(url);

  @override
  Future<bool> launch(
    String url, {
    required bool useSafariVC,
    required bool useWebView,
    required bool enableJavaScript,
    required bool enableDomStorage,
    required bool universalLinksOnly,
    required Map<String, String> headers,
    String? webOnlyWindowName,
  }) =>
      _launch(url);

  Future<bool> _launch(String url) async {
    launched.add(url);
    final pending = hold;
    if (pending != null) await pending.future;
    switch (outcome) {
      case FakeLaunchOutcome.opens:
        return true;
      case FakeLaunchOutcome.refuses:
        return false;
      case FakeLaunchOutcome.throws:
        throw PlatformException(
          code: 'ACTIVITY_NOT_FOUND',
          message: 'No Activity found to handle intent { $url }',
        );
      case FakeLaunchOutcome.missingPlugin:
        throw MissingPluginException();
      case FakeLaunchOutcome.throwsUnexpected:
        throw StateError('Unexpected launcher failure for $url');
    }
  }
}

/// Installs a [FakeUrlLauncher] answering [outcome] for the current test and
/// restores the original platform in `addTearDown`, also when the test fails.
FakeUrlLauncher installFakeUrlLauncher([
  FakeLaunchOutcome outcome = FakeLaunchOutcome.opens,
]) {
  final original = UrlLauncherPlatform.instance;
  final fake = FakeUrlLauncher(outcome);
  UrlLauncherPlatform.instance = fake;
  addTearDown(() => UrlLauncherPlatform.instance = original);
  return fake;
}
