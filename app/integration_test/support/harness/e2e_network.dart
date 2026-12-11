import 'package:http/http.dart' as http;

/// A backend on/off switch for E2E suites (#432).
///
/// Supabase is initialised with this client in E2E runs. It passes every
/// request through to [_inner] by default. ONB-07 ("backend stopped") calls
/// [goDown], after which every request fails with the same
/// `ClientException('Connection refused …')` a stopped local stack gives, and
/// [comeBack] stands for the restart.
///
/// Why not stop the real stack: the test process cannot stop Docker
/// containers (least of all from inside Chrome), and a shared stack must never
/// be touched. The switch is deterministic, works on web and Android, and
/// never touches a real stack.
class E2eBackendSwitch extends http.BaseClient {
  E2eBackendSwitch([http.Client? inner]) : _inner = inner ?? http.Client();

  final http.Client _inner;
  bool _down = false;

  /// Whether requests currently fail as if the backend were stopped.
  bool get isDown => _down;

  /// Makes every following request fail with a connection error.
  void goDown() => _down = true;

  /// Restores pass-through to the real backend.
  void comeBack() => _down = false;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    if (_down) {
      return Future.error(
        http.ClientException(
          'Connection refused (E2E: backend stopped)',
          request.url,
        ),
      );
    }
    return _inner.send(request);
  }

  @override
  void close() => _inner.close();
}
