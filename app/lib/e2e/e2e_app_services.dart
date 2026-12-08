import '../core/app_services.dart';
import '../services/device_context_service.dart';
import '../services/github_issue_service.dart';
import '../services/issue_ai_service.dart';
import 'barcode_injector.dart';
import 'manual_clock.dart';
import 'recording_github_backend.dart';
import 'scripted_ai_chat_session.dart';

/// E2E-only fake (issue #430): the hermetic service graph.
///
/// Reached in the app solely via `selectAppServices()` under
/// `--dart-define=E2E=true`; E2E tests may also construct it and pass it to
/// `MyApp(services: …)` to inspect it. No camera, frozen animations, a manual
/// clock, scripted Gemini and a recording GitHub backend.
class E2EAppServices implements AppServices {
  E2EAppServices({
    ManualClock? clock,
    List<String> aiScript = ScriptedAiChatSession.defaultScript,
  }) : clock = clock ?? ManualClock(defaultNow),
       _aiScript = aiScript;

  static final DateTime defaultNow = DateTime.utc(2026, 1, 15, 9);

  /// Sentinel token; its absence from release bundles proves tree-shaking.
  static const String fakeGitHubToken = 'e2e-fake-github-token';

  final List<String> _aiScript;

  @override
  final ManualClock clock;

  final BarcodeInjector barcodeInjector = BarcodeInjector();

  final RecordingGitHubBackend gitHub = RecordingGitHubBackend();

  ScriptedAiChatSession? _lastAiSession;

  /// The chat session behind the most recent [createIssueAiService] call.
  ScriptedAiChatSession? get lastAiSession => _lastAiSession;

  @override
  bool get cameraEnabled => false;

  @override
  bool get freezeAnimations => true;

  @override
  InjectedBarcodeSource get injectedBarcodes => barcodeInjector;

  @override
  bool get isIssueAiConfigured => true;

  @override
  bool get isGitHubIssueConfigured => true;

  @override
  IssueAiService createIssueAiService(DeviceContext deviceContext) {
    final session = ScriptedAiChatSession(script: _aiScript);
    _lastAiSession = session;
    return IssueAiService(session);
  }

  @override
  GitHubIssueService createGitHubIssueService() => GitHubIssueService(
    client: gitHub.createClient(),
    token: fakeGitHubToken,
  );
}
