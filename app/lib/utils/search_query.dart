import 'gtin.dart';

/// How long the search field waits after the last keystroke before it asks
/// the server (`active-search-results.md` §7.7, AS6, #701).
const Duration searchDebounce = Duration(milliseconds: 300);

/// What the text in the search field asks for (#701).
///
/// A valid product barcode (#679 [Gtin.canonical]) is looked up the same way
/// as a scan; anything else is a text search over the product and brand
/// names.
sealed class SearchQuery {
  const SearchQuery();

  /// The search [raw] stands for, once trimmed: a [BarcodeSearch] when it is
  /// a valid GTIN, otherwise a [TextSearch] (which may be empty).
  factory SearchQuery.parse(String raw) {
    final text = raw.trim();
    final code = Gtin.canonical(text);
    if (code != null) return BarcodeSearch(code);
    return TextSearch(text);
  }
}

/// A text search: every word of [text] must appear in the product name or
/// its brand name (#701).
final class TextSearch extends SearchQuery {
  const TextSearch(this.text);

  /// The trimmed text; empty lists every product.
  final String text;
}

/// A typed product barcode, looked up like a scan (#701, #679).
final class BarcodeSearch extends SearchQuery {
  const BarcodeSearch(this.barcode);

  /// The canonical barcode ([Gtin.canonical]).
  final String barcode;

  /// Whether [barcode] is a code a shop prints itself on weighed goods; it
  /// does not identify a product, so it is not looked up.
  bool get isInStore => Gtin.isInStore(barcode);
}
