// A named E2E screenshot (#432). Pure Dart, no imports, so the host-side
// manifest test can load it.
//
// Interim twin of #491's `E2eCheckpoint` (same fields, same id pattern). A
// follow-up issue migrates Suite A to #439's `checkpoint()` once #491 merges.

/// One screenshot a suite takes: `<CASE-ID>-<step>`, on a spec screen.
final class E2eShot {
  const E2eShot({
    required this.id,
    required this.screen,
    required this.description,
  });

  /// `<CASE-ID>-<step>`, e.g. `ONB-01-grid`; also the PNG file name.
  final String id;

  /// A slug from the §1/§2 tables of the stitch-screens spec `index.md`.
  final String screen;

  final String description;

  /// The case id, e.g. `ONB-01` for `ONB-01-grid`.
  String get caseId {
    final first = id.indexOf('-');
    final second = id.indexOf('-', first + 1);
    return second < 0 ? id : id.substring(0, second);
  }

  /// The #439 / #491 screenshot id pattern.
  static final RegExp idPattern =
      RegExp(r'^[A-Z]{2,4}-\d{2,3}-[a-z0-9]+(?:-[a-z0-9]+)*$');
}
