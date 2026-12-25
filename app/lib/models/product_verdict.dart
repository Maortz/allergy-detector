import 'allergen.dart';

/// A product's safety verdict for one profile: its [status] and the selected
/// allergen that decided it.
///
/// [contextualText] is the active-search row copy (active-search-results
/// §6.4): `בטוח לצריכה` / `מכיל <allergen>` / `חשש ל<allergen>` /
/// `המידע עוד לא אומת` (unchecked, DD-20). Per DD-3 it is a separate element
/// below the status pill, never the pill label itself.
final class ProductVerdict {
  /// Safe: no selected allergen matched and the product is checked.
  const ProductVerdict.safe()
      : status = AllergenStatus.safe,
        matchedAllergenNameHe = null;

  /// Unchecked: no selected allergen matched, but nobody has checked the
  /// product, so it is grey "לא נבדק", never Safe (#640).
  const ProductVerdict.unchecked()
      : status = AllergenStatus.unchecked,
        matchedAllergenNameHe = null;

  /// Caution: [matchedAllergenNameHe] is the first selected may-contain match.
  const ProductVerdict.caution(String this.matchedAllergenNameHe)
      : status = AllergenStatus.caution;

  /// Avoid: [matchedAllergenNameHe] is the first selected contains match.
  const ProductVerdict.avoid(String this.matchedAllergenNameHe)
      : status = AllergenStatus.avoid;

  static const String safeContextText = 'בטוח לצריכה';
  static const String avoidContextPrefix = 'מכיל ';
  static const String cautionContextPrefix = 'חשש ל';

  /// Unchecked pill label (#640; draft copy, community-verification §8).
  static const String uncheckedLabel = 'לא נבדק';

  /// Unchecked row line in search results (#640).
  static const String uncheckedContextText = 'המידע עוד לא אומת';

  /// Unchecked text next to the pill on the product page (#640).
  static const String uncheckedPageNote = 'המידע עוד לא אומת. בדקו את התווית';

  final AllergenStatus status;

  /// Hebrew name of the allergen that decided [status]; `null` when safe or
  /// unchecked.
  final String? matchedAllergenNameHe;

  /// The row's contextual verdict line (active-search-results §6.4).
  String get contextualText => switch (status) {
        AllergenStatus.safe => safeContextText,
        AllergenStatus.avoid => '$avoidContextPrefix$matchedAllergenNameHe',
        AllergenStatus.caution => '$cautionContextPrefix$matchedAllergenNameHe',
        AllergenStatus.unchecked => uncheckedContextText,
      };
}
