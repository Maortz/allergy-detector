// Suite D (#435) network audit: every Suite D case must stay on this machine.
//
// What it catches:
// * [runNetworkAudited] runs a case body under `http.runWithClient`, so every
//   `http.Client()` created inside the case (and the top-level `http.get`/
//   `http.post` helpers) is an [AuditingHttpClient]. A request to a host
//   other than 127.0.0.1/localhost is recorded, never sent, and fails the
//   case when the body returns, even if the app swallowed the error.
// * That includes widget lifecycle code (`initState`, `build`, post-frame
//   callbacks, and timers, futures and microtasks they start). Under the live
//   `IntegrationTestWidgetsFlutterBinding` the engine runs each frame in the
//   zone in which `onBeginFrame`/`onDrawFrame` were registered, which is
//   outside the case body, so [auditNetwork] re-registers both inside the
//   audit zone for the duration of the case and back outside it afterwards.
//   The AUDIT-01 case in `suite_d_test.dart` proves this on device: a probe
//   widget's lifecycle requests must be blocked and recorded.
// * [expectNoRemoteImages] scans the widget tree for `NetworkImage`s (plain
//   or wrapped in `ResizeImage`, in an `Image` or a `BoxDecoration`) whose URL
//   leaves the machine. That covers image loads that go through dart:io's
//   `HttpClient` instead of `package:http`.
//
// Limits:
// * Supabase traffic is already local by construction: `E2eBackend` refuses a
//   non-local SUPABASE_URL, and its client was created before any case.
// * GitHub and Gemini are #430 fakes (`MockClient`, scripted session), so a
//   *recorded* GitHub issue is never *sent*.
// * Browser-level fetches that bypass Dart are not intercepted. Fonts and
//   assets are bundled (#429) and served by the local `flutter drive` web
//   server.
// * Code the engine calls outside a frame through a callback registered
//   before the case (a platform-channel handler, a metrics or lifecycle
//   change) keeps its registration zone, so an `http.Client()` it creates is
//   not audited. `lib/` registers no such handler today (no lifecycle or
//   metrics observer, no method-call handler).
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

const _networkSchemes = {'http', 'https', 'ws', 'wss'};
const _localHosts = {'127.0.0.1', 'localhost'};

/// Whether [uri] is a network request to a host other than this machine.
///
/// `data:`, `asset:`, `blob:`, `file:` and relative URIs never count.
bool leavesMachine(Uri uri) =>
    _networkSchemes.contains(uri.scheme) && !_localHosts.contains(uri.host);

/// An [http.Client] that forwards local requests to an inner client and
/// blocks (records, never sends) every request that [leavesMachine].
final class AuditingHttpClient extends http.BaseClient {
  AuditingHttpClient(this._inner);

  final http.Client _inner;
  final List<Uri> _blocked = [];

  /// Every blocked request URL, in order.
  List<Uri> get blocked => List.unmodifiable(_blocked);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    if (leavesMachine(request.url)) {
      _blocked.add(request.url);
      return Future.error(
        http.ClientException(
          'E2E network audit (#435): blocked non-local request',
          request.url,
        ),
      );
    }
    return _inner.send(request);
  }

  /// A no-op: the caller owns the inner client.
  @override
  void close() {}
}

/// Re-registers the binding's frame callbacks so the engine runs every
/// following frame (and the `initState`/`build`/post-frame code in it) in
/// [Zone.current]: the `PlatformDispatcher` setters capture the zone they are
/// called in.
void _rebindFramesToCurrentZone() {
  final dispatcher = TestWidgetsFlutterBinding.instance.platformDispatcher;
  final beginFrame = dispatcher.onBeginFrame;
  final drawFrame = dispatcher.onDrawFrame;
  dispatcher
    ..onBeginFrame = beginFrame
    ..onDrawFrame = drawFrame;
}

/// Runs [body] with every `http.Client()` replaced by an
/// [AuditingHttpClient], also in the frames pumped while it runs, and
/// returns every request it blocked because it [leavesMachine].
///
/// Prefer [runNetworkAudited]; this is for the audit's own self-check.
Future<List<Uri>> auditNetwork(Future<void> Function() body) async {
  // Created outside the zone, so it is a real client and not the audit.
  final inner = http.Client();
  final audit = AuditingHttpClient(inner);
  try {
    await http.runWithClient(() {
      _rebindFramesToCurrentZone();
      return body();
    }, () => audit);
  } finally {
    // Back outside the audit zone, so later frames get a real client again.
    _rebindFramesToCurrentZone();
    inner.close();
  }
  return audit.blocked;
}

/// Runs [body] under [auditNetwork], then fails if any request left the
/// machine.
Future<void> runNetworkAudited(Future<void> Function() body) async {
  final blocked = await auditNetwork(body);
  expect(
    blocked,
    isEmpty,
    reason: 'E2E network audit (#435): requests left 127.0.0.1/localhost',
  );
}

String? _remoteUrl(ImageProvider<Object>? provider) {
  var p = provider;
  if (p is ResizeImage) p = p.imageProvider;
  if (p is NetworkImage && leavesMachine(Uri.parse(p.url))) return p.url;
  return null;
}

/// The URLs of every `NetworkImage` in the tree that [leavesMachine].
List<String> remoteImageUrls() {
  final urls = <String>[];
  for (final e in find.byType(Image, skipOffstage: false).evaluate()) {
    final url = _remoteUrl((e.widget as Image).image);
    if (url != null) urls.add(url);
  }
  for (final e in find.byType(DecoratedBox, skipOffstage: false).evaluate()) {
    final decoration = (e.widget as DecoratedBox).decoration;
    if (decoration is! BoxDecoration) continue;
    final url = _remoteUrl(decoration.image?.image);
    if (url != null) urls.add(url);
  }
  return urls;
}

/// Fails if the tree shows a network image from outside this machine.
void expectNoRemoteImages() => expect(
      remoteImageUrls(),
      isEmpty,
      reason: 'E2E network audit (#435): network images outside '
          '127.0.0.1/localhost',
    );
