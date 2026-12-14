// E2E screenshot checkpoints (#439): the single source of truth for every
// named screenshot the `integration_test/` suites take with `checkpoint()`
// (checkpoint.dart, next to this file), and for the screen each one shows.
// The UX review report (`dart scripts/e2e-report.dart`) reads the same list
// to put each screenshot next to its spec file and Stitch screen ID.
//
// It lives under integration_test/ (not test_fixtures/) because the web
// build of `flutter drive` roots its file system at integration_test/:
// a suite cannot import anything outside that folder on Chrome.
//
// PURE DART, NO IMPORTS. The report CLI imports this file by relative path
// and runs on the plain Dart VM, without Flutter. A test pins this.
//
// Conventions:
// - `id` is `<CASE-ID>-<step>`: the suite case ID (`ONB-01`, `SRC-03`, …,
//   from the suite issues #432–#435) plus a lowercase kebab step name. It is
//   also the PNG file name, so it is unique across all suites.
// - `screen` is a slug from the spec tracker's §1/§2 tables
//   (docs/superpowers/specs/2026-05-19-stitch-screens/index.md). A test pins
//   that every slug exists there.
// - Each checkpoint is taken by exactly one test.

/// One named E2E screenshot checkpoint.
final class E2eCheckpoint {
  const E2eCheckpoint({
    required this.id,
    required this.screen,
    required this.description,
  });

  /// `<CASE-ID>-<step>`, e.g. `ONB-01-grid`. Also the PNG file name.
  final String id;

  /// Spec tracker slug of the screen shown, e.g.
  /// `onboarding-allergen-selection`.
  final String screen;

  /// What the frame shows, in one line (English; shown in the report).
  final String description;
}

/// Every registered checkpoint. Add new ones next to their suite's group.
abstract final class E2eCheckpoints {
  /// `<CASE-ID>-<step>`: 2–4 uppercase letters, a dash, 2–3 digits, a dash,
  /// then lowercase kebab-case.
  static final RegExp idPattern = RegExp(
    r'^[A-Z]{2,4}-\d{2,3}-[a-z0-9]+(?:-[a-z0-9]+)*$',
  );

  // --- integration_test/e2e_poc_test.dart (#426) ---------------------------

  /// Fresh install: onboarding step 1 with the allergen grid.
  static const pocOnboarding = E2eCheckpoint(
    id: 'POC-01-onboarding',
    screen: 'onboarding-allergen-selection',
    description: 'Fresh install lands on onboarding step 1 (allergen grid)',
  );

  static const List<E2eCheckpoint> all = [pocOnboarding];

  /// The checkpoint with [id], or null.
  static E2eCheckpoint? byId(String id) {
    for (final checkpoint in all) {
      if (checkpoint.id == id) return checkpoint;
    }
    return null;
  }
}
