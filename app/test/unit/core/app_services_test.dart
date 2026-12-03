import 'package:app/core/app_services.dart';
import 'package:app/core/app_services_scope.dart';
import 'package:app/core/app_services_selector.dart';
import 'package:app/core/clock.dart';
import 'package:app/core/e2e_config.dart';
import 'package:app/e2e/e2e_app_services.dart';
import 'package:app/services/device_context_service.dart';
import 'package:app/services/github_issue_service.dart';
import 'package:app/services/issue_ai_service.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

class _StubServices implements AppServices {
  @override
  AppClock get clock => const SystemClock();

  @override
  bool get cameraEnabled => throw UnimplementedError();

  @override
  bool get freezeAnimations => throw UnimplementedError();

  @override
  InjectedBarcodeSource? get injectedBarcodes => throw UnimplementedError();

  @override
  bool get isIssueAiConfigured => throw UnimplementedError();

  @override
  bool get isGitHubIssueConfigured => throw UnimplementedError();

  @override
  IssueAiService createIssueAiService(DeviceContext deviceContext) =>
      throw UnimplementedError();

  @override
  GitHubIssueService createGitHubIssueService() => throw UnimplementedError();
}

void main() {
  test('E2E switch is off in a normal flutter test run', () {
    expect(E2EConfig.enabled, isFalse);
  });

  test('SystemClock tracks wall time', () {
    final before = DateTime.now();
    final n = const SystemClock().now();
    final after = DateTime.now();
    expect(!n.isBefore(before) && !n.isAfter(after), isTrue);
  });

  group('ProductionAppServices', () {
    const services = ProductionAppServices();

    test('uses the wall clock, the camera and live animations', () {
      expect(services.clock, isA<SystemClock>());
      expect(services.cameraEnabled, isTrue);
      expect(services.freezeAnimations, isFalse);
      expect(services.injectedBarcodes, isNull);
    });

    test('configuration mirrors the real services', () {
      expect(services.isIssueAiConfigured, IssueAiService.isConfigured);
      expect(
        services.isGitHubIssueConfigured,
        GitHubIssueService.isConfigured,
      );
    });

    test('creates a real GitHubIssueService', () {
      final gh = services.createGitHubIssueService();
      expect(gh, isA<GitHubIssueService>());
      gh.close();
    });
  });

  group('selectAppServices (flag off)', () {
    test('selects the production graph, never the E2E fakes', () {
      expect(selectAppServices(), isA<ProductionAppServices>());
      expect(selectAppServices(), isNot(isA<E2EAppServices>()));
    });
  });

  group('AppServicesScope', () {
    testWidgets('falls back to production without a scope', (tester) async {
      AppServices? captured;
      await tester.pumpWidget(
        Builder(
          builder: (c) {
            captured = AppServicesScope.of(c);
            return const SizedBox();
          },
        ),
      );
      expect(captured, isA<ProductionAppServices>());
    });

    testWidgets('returns the provided services', (tester) async {
      final fake = _StubServices();
      AppServices? captured;
      await tester.pumpWidget(
        AppServicesScope(
          services: fake,
          child: Builder(
            builder: (c) {
              captured = AppServicesScope.of(c);
              return const SizedBox();
            },
          ),
        ),
      );
      expect(identical(captured, fake), isTrue);
    });
  });
}
