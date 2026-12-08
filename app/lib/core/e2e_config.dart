/// Compile-time switch for end-to-end (E2E) test mode (issue #430).
///
/// Enabled with `--dart-define=E2E=true`. [enabled] is a `const`, so every
/// `if (E2EConfig.enabled)` branch is resolved at compile time: dart2js and
/// AOT builds without the flag eliminate the branch — and everything only it
/// references (the fakes under `lib/e2e/`) — from the output.
abstract final class E2EConfig {
  static const bool enabled = bool.fromEnvironment('E2E');
}
