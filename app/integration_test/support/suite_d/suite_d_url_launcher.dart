// Suite D (#435) url_launcher recorder, for CNT-01 (contact-us.md §5.7).
//
// `integration_test` cannot observe an Android intent (the dialer, the mail
// app) or a new browser window: both leave the app under test. The same
// rationale as #502's share mock applies: the url_launcher platform call is
// the observable contract, so the recorder captures it, answers "launched"
// and keeps the app in the foreground.
//
// `launches: false` stands in for "no app can open this link" (#707). The
// real Android plugin throws `ACTIVITY_NOT_FOUND` there; the widget tests
// cover that path.
import 'package:flutter_test/flutter_test.dart';
import 'package:url_launcher_platform_interface/link.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

/// A [UrlLauncherPlatform] that records every launch instead of opening it.
final class RecordingUrlLauncher extends UrlLauncherPlatform {
  RecordingUrlLauncher({this.launches = true});

  /// What every launch answers: true for "launched", false for "nothing
  /// could open it".
  final bool launches;

  final List<String> _launched = [];

  /// Every launched URL, in order.
  List<String> get launched => List.unmodifiable(_launched);

  @override
  LinkDelegate? get linkDelegate => null;

  @override
  Future<bool> canLaunch(String url) async => true;

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    _launched.add(url);
    return launches;
  }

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
  }) async {
    _launched.add(url);
    return launches;
  }
}

/// Installs a [RecordingUrlLauncher] answering [launches] for the current
/// test and restores the original platform in `addTearDown`, also when the
/// test fails.
RecordingUrlLauncher recordUrlLaunches({bool launches = true}) {
  final original = UrlLauncherPlatform.instance;
  final recorder = RecordingUrlLauncher(launches: launches);
  UrlLauncherPlatform.instance = recorder;
  addTearDown(() => UrlLauncherPlatform.instance = original);
  return recorder;
}
