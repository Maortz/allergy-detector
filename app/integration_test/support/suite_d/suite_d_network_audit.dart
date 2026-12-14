// Suite D (#435) network audit: every Suite D case must stay on this machine.
//
// What it catches:
// * [runNetworkAudited] runs a case body under `http.runWithClient`, so every
//   `http.Client()` created inside the case (and the top-level `http.get`/
//   `http.post` helpers) is an [AuditingHttpClient]. A request to a host
//   other than 127.0.0.1/localhost is recorded, never sent, and fails the
//   case when the body returns, even if the app swallowed the error.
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
import 'package:flutter/painting.dart';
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

/// Runs [body] with every `http.Client()` replaced by an
/// [AuditingHttpClient], then fails if any request left the machine.
Future<void> runNetworkAudited(Future<void> Function() body) async {
  // Created outside the zone, so it is a real client and not the audit.
  final inner = http.Client();
  final audit = AuditingHttpClient(inner);
  try {
    await http.runWithClient(body, () => audit);
  } finally {
    inner.close();
  }
  expect(
    audit.blocked,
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
