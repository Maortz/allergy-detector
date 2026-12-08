import 'package:flutter/foundation.dart';

import '../services/device_context_service.dart';
import '../services/github_issue_service.dart';
import '../services/issue_ai_service.dart';
import 'clock.dart';

/// Barcodes delivered without a camera (E2E only). The most recently
/// attached handler receives each barcode; the returned callback detaches it.
abstract interface class InjectedBarcodeSource {
  VoidCallback attach(ValueChanged<String> onBarcode);
}

/// App-wide service graph (issue #430), provided above `MaterialApp` by
/// `AppServicesScope`. Production uses [ProductionAppServices]; E2E runs
/// (`--dart-define=E2E=true`) swap in hermetic fakes.
abstract interface class AppServices {
  /// Source of "now" for time-dependent UI and caches.
  AppClock get clock;

  /// False → screens never create a `ScannerService` (no camera).
  bool get cameraEnabled;

  /// True → the Scan-tab laser animation does not repeat, so E2E runs can
  /// reach an idle frame.
  bool get freezeAnimations;

  /// Camera-free barcode source; null in production.
  InjectedBarcodeSource? get injectedBarcodes;

  bool get isIssueAiConfigured;
  bool get isGitHubIssueConfigured;

  IssueAiService createIssueAiService(DeviceContext deviceContext);
  GitHubIssueService createGitHubIssueService();
}

/// The real service graph: wall clock, camera, live animations, Gemini and
/// GitHub. Also the fallback when no `AppServicesScope` is mounted, so plain
/// widget tests keep today's behaviour.
final class ProductionAppServices implements AppServices {
  const ProductionAppServices();

  @override
  AppClock get clock => const SystemClock();

  @override
  bool get cameraEnabled => true;

  @override
  bool get freezeAnimations => false;

  @override
  InjectedBarcodeSource? get injectedBarcodes => null;

  @override
  bool get isIssueAiConfigured => IssueAiService.isConfigured;

  @override
  bool get isGitHubIssueConfigured => GitHubIssueService.isConfigured;

  @override
  IssueAiService createIssueAiService(DeviceContext deviceContext) =>
      IssueAiService.gemini(deviceContext: deviceContext);

  @override
  GitHubIssueService createGitHubIssueService() => GitHubIssueService();
}
