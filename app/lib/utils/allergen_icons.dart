import 'package:flutter/material.dart';
import '../models/allergen.dart';

/// One row of [_rules].
final class _AllergenIconRule {
  const _AllergenIconRule(this.icon, this.keywords);

  final IconData icon;

  /// Lower-case substrings; any one of them matches.
  final List<String> keywords;
}

/// The canonical allergen → Material icon table of
/// `_components-glossary.md#allergen-chip`, "Allergen icon mapping" (#644).
///
/// Every screen that shows an allergen icon goes through [allergenIcon] /
/// [allergenIconFor]. Matching runs on the lower-cased string
/// `'${nameEn ?? ''} ${nameHe ?? ''} ${id ?? ''}'`, so a catalog row is
/// resolved by its English or Hebrew name and a legacy slug id by the id.
/// The first matching rule wins, so specific rules come first: shellfish
/// before fish, peanut and the single nuts before the generic nut rule,
/// lupin before pine nut.
/// Catalog ids are UUIDs (hex digits only), which cannot contain any keyword.
const List<_AllergenIconRule> _rules = [
  _AllergenIconRule(Icons.pool, ['crustacean', 'shellfish', 'סרטנ']),
  _AllergenIconRule(Icons.waves, ['mollusc', 'mollusk', 'רכיכ']),
  _AllergenIconRule(Icons.park, ['peanut', 'בוטנ']),
  _AllergenIconRule(Icons.energy_savings_leaf, ['walnut', 'אגוז מלך']),
  _AllergenIconRule(Icons.nature, ['almond', 'שקד']),
  _AllergenIconRule(Icons.emoji_nature, ['cashew', 'קשיו']),
  _AllergenIconRule(Icons.grain, ['pistachio', 'פיסטוק']),
  _AllergenIconRule(Icons.local_florist, ['pecan', 'פקאן']),
  _AllergenIconRule(Icons.spa, ['hazelnut', 'לוז']),
  // Before pine nut: 'lupine', the common English spelling, contains 'pine'.
  _AllergenIconRule(Icons.scatter_plot, ['lupin', 'תורמוס', 'לופין']),
  _AllergenIconRule(Icons.eco, ['pine', 'צנובר']),
  _AllergenIconRule(Icons.spa, ['nut', 'אגוז']),
  _AllergenIconRule(Icons.water_drop, ['milk', 'dairy', 'חלב']),
  _AllergenIconRule(Icons.egg, ['egg', 'ביצ']),
  _AllergenIconRule(Icons.grass, ['gluten', 'wheat', 'גלוטן', 'חיטה']),
  // Glossary `nutrition`, which Material Icons does not have.
  _AllergenIconRule(Icons.local_dining, ['soy', 'סויה']),
  _AllergenIconRule(Icons.set_meal, ['fish', 'דגים']),
  _AllergenIconRule(Icons.grain, ['sesame', 'שומשום']),
  _AllergenIconRule(Icons.filter_vintage, ['mustard', 'חרדל']),
  _AllergenIconRule(Icons.yard, ['celery', 'סלרי']),
  _AllergenIconRule(
    Icons.science,
    ['sulphite', 'sulfite', 'sulphur', 'sulfur', 'סולפיט', 'גופרית'],
  ),
];

/// The glossary icon for an allergen known by any of its English name,
/// Hebrew name or id. Falls back to [Icons.label_outline] when nothing
/// matches, so the icon language stays Material across the app.
IconData allergenIcon({String? nameEn, String? nameHe, String? id}) {
  final key = '${nameEn ?? ''} ${nameHe ?? ''} ${id ?? ''}'.toLowerCase();
  for (final rule in _rules) {
    if (rule.keywords.any(key.contains)) return rule.icon;
  }
  return Icons.label_outline;
}

/// [allergenIcon] for a catalog [Allergen].
IconData allergenIconFor(Allergen allergen) => allergenIcon(
      nameEn: allergen.nameEn,
      nameHe: allergen.nameHe,
      id: allergen.id,
    );
