// Reads the spec tracker (`docs/superpowers/specs/2026-05-19-stitch-screens/
// index.md`) for the E2E UX review report (#439): screen slug → Stitch
// screen ID. `dart:` imports only.
import 'dart:convert';

/// One screen row of the tracker (§1 primary and §2 derived tables: the rows
/// whose slug has its own `<slug>.md` spec file).
final class TrackerScreen {
  const TrackerScreen({required this.slug, this.screenId});

  /// Kebab-case slug, e.g. `onboarding-allergen-selection`.
  final String slug;

  /// Canonical 32-hex Stitch screen ID, or null when the row has none.
  final String? screenId;

  /// The spec file name next to `index.md`.
  String get specFileName => '$slug.md';
}

/// A table cell that is exactly one backticked kebab-case slug.
final RegExp _slugCell = RegExp(r'^`([a-z0-9]+(?:-[a-z0-9]+)+)`$');

/// A backticked canonical Stitch screen ID.
final RegExp _screenIdPattern = RegExp(r'`([0-9a-f]{32})`');

/// Parses the tracker's markdown tables. The first row per slug wins; the
/// screen ID is the row's last backticked 32-hex ID (the Screen ID column is
/// the last column).
Map<String, TrackerScreen> parseTrackerIndex(String markdown) {
  final screens = <String, TrackerScreen>{};
  for (final line in const LineSplitter().convert(markdown)) {
    if (!line.startsWith('|')) continue;
    String? slug;
    for (final cell in line.split('|')) {
      final match = _slugCell.firstMatch(cell.trim());
      if (match != null) {
        slug = match.group(1);
        break;
      }
    }
    if (slug == null || screens.containsKey(slug)) continue;
    final ids = _screenIdPattern.allMatches(line);
    screens[slug] = TrackerScreen(
      slug: slug,
      screenId: ids.isEmpty ? null : ids.last.group(1),
    );
  }
  return screens;
}
