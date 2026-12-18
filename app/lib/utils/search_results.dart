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
