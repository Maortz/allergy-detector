import 'package:app/core/app_services_selector.dart';
import 'package:app/core/e2e_config.dart';
import 'package:app/e2e/e2e_app_services.dart';
import 'package:app/services/device_context_service.dart';
import 'package:app/services/github_issue_service.dart';
import 'package:app/services/issue_ai_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// Meaningful only under `flutter test --dart-define=E2E=true` (issue #430);
/// skipped in a normal run. CI runs this file in its "Test (E2E mode)" step
/// (`.github/workflows/ci.yml`).
const String? _skip = E2EConfig.enabled ? null : 'Run with --dart-define=E2E=true';

void main() {
  group('E2E mode guards', () {
    test('the selector picks the E2E graph', () {
      expect(selectAppServices(), isA<E2EAppServices>());
    });

    test('the real Gemini client is forbidden', () {
      expect(
        () => IssueAiService.gemini(deviceContext: DeviceContext.unknown),
        throwsStateError,
      );
    });

    test('the real GitHub client is forbidden', () {
      expect(() => GitHubIssueService(), throwsStateError);
    });

    test('an injected client is allowed (fakes path)', () {
      final gh = GitHubIssueService(
        client: MockClient((r) async => http.Response('{}', 201)),
        token: 't',
      );
      gh.close();
    });

    test('E2E services make no real client', () {
      final s = E2EAppServices();
      s.createGitHubIssueService().close();
      s.createIssueAiService(DeviceContext.unknown);
    });
  }, skip: _skip);
}
