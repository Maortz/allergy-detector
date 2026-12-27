import '../models/product.dart';
import '../models/user_profile.dart';

/// Subtitle shown above the active-search results for a typed query
/// (`active-search-results.md` §2.3 / §4.2, AS5).
///
/// [query] is inserted verbatim; the caller passes the trimmed query.
String searchResultsSubtitle(String query) =>
    'מציג תוצאות עבור "$query" בהתאם לפרופיל האלרגיות שלך';

/// The [products] visible under [profile]'s filter level, in order
/// (`active-search-results.md` §6.4, AS4).
///
/// A product is kept when `profile.productFilterLevel` admits its
/// `profile.statusFor` verdict, the same verdict the result card shows.
/// At [ProductFilterLevel.showAll] every product is admitted, so [products]
/// itself is returned without computing any status.
List<Product> productsVisibleTo(UserProfile profile, List<Product> products) {
  final level = profile.productFilterLevel;
  if (level == ProductFilterLevel.showAll) return products;
  return products
      .where((product) => level.allows(profile.statusFor(product)))
      .toList();
}

/// Rows per search page. A page shorter than this is the last one
/// (`active-search-results.md` §5.6).
const int searchPageSize = 20;

/// The loaded search rows to show, and how many of them the filter level
/// hides (`active-search-results.md` §5.7, #706).
///
/// The filter runs on the device after each page, so the selected allergens
/// never leave it. [hiddenCount] is the same whether or not the hidden rows
/// are revealed, so the notice keeps its number after "הצג".
class SearchResultsView {
  const SearchResultsView._(this.shown, this.hiddenCount);

  /// Builds the view of [loaded] under [profile]'s filter level. With
  /// [showHidden] every loaded row is shown, in order; otherwise only the
  /// rows [productsVisibleTo] keeps.
  factory SearchResultsView.of(
    UserProfile profile,
    List<Product> loaded, {
    bool showHidden = false,
  }) {
    final visible = productsVisibleTo(profile, loaded);
    return SearchResultsView._(
      showHidden ? loaded : visible,
      loaded.length - visible.length,
    );
  }

  /// The rows the list shows, in load order.
  final List<Product> shown;

  /// How many loaded rows the filter level hides.
  final int hiddenCount;
}

/// Notice copy while [count] loaded rows are hidden
/// (`active-search-results.md` §5.7, #706).
String hiddenResultsNotice(int count) => count == 1
    ? 'מוצר אחד מוסתר לפי רמת סינון המוצרים'
    : '$count מוצרים מוסתרים לפי רמת סינון המוצרים';

/// Notice copy after "הצג" revealed [count] hidden rows for this search
/// (`active-search-results.md` §5.7, #706).
String shownHiddenResultsNotice(int count) => count == 1
    ? 'מוצג גם מוצר אחד שרמת סינון המוצרים מסתירה'
    : 'מוצגים גם $count מוצרים שרמת סינון המוצרים מסתירה';
