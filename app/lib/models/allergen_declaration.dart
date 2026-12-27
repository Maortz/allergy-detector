import 'allergen.dart';

/// Where one catalog allergen sits in a new product's declaration (#687).
enum AllergenMark {
  /// Marked on step 3: the label lists it as an ingredient.
  contains,

  /// Marked on step 4: the label warns it may be present (traces).
  mayContain,

  /// Not marked anywhere. The server records it as `absent` (#646), so the
  /// summary says so out loud (community-verification design §4.2).
  notOnLabel,
}

/// The allergens a user marks while adding a product (steps 3 and 4).
///
/// An allergen has at most one mark: marking it "contains" removes a "may
/// contain" mark, and a "contains" allergen cannot also be marked "may
/// contain" (#687). Every allergen without a mark is "not on the label",
/// which the server stores as `absent` (#646) — design §4.2: "not mentioned"
/// must never be read as "absent" without the user seeing it.
///
/// Immutable: every toggle returns a new value.
final class AllergenDeclaration {
  /// No allergen marked.
  const AllergenDeclaration.empty()
      : contains = const <String>{},
        mayContain = const <String>{};

  AllergenDeclaration._(Set<String> contains, Set<String> mayContain)
      : contains = Set.unmodifiable(contains),
        mayContain = Set.unmodifiable(mayContain);

  /// Allergen ids marked "contains" (step 3). Unmodifiable.
  final Set<String> contains;

  /// Allergen ids marked "may contain" (step 4). Unmodifiable; never
  /// overlaps [contains].
  final Set<String> mayContain;

  /// True when nothing is marked: the product would be saved as containing
  /// none of the catalog allergens.
  bool get isEmpty => contains.isEmpty && mayContain.isEmpty;

  /// The mark of [allergenId]; [AllergenMark.notOnLabel] when unmarked.
  AllergenMark markOf(String allergenId) {
    if (contains.contains(allergenId)) return AllergenMark.contains;
    if (mayContain.contains(allergenId)) return AllergenMark.mayContain;
    return AllergenMark.notOnLabel;
  }

  /// Marks or unmarks [allergenId] as "contains". Marking it clears its
  /// "may contain" mark, so it is in one group only.
  AllergenDeclaration toggleContains(String allergenId) {
    final nextContains = {...contains};
    final nextMayContain = {...mayContain};
    if (!nextContains.remove(allergenId)) {
      nextContains.add(allergenId);
      nextMayContain.remove(allergenId);
    }
    return AllergenDeclaration._(nextContains, nextMayContain);
  }

  /// Marks or unmarks [allergenId] as "may contain". A no-op for an
  /// allergen already marked "contains".
  AllergenDeclaration toggleMayContain(String allergenId) {
    if (contains.contains(allergenId)) return this;
    final nextMayContain = {...mayContain};
    if (!nextMayContain.remove(allergenId)) nextMayContain.add(allergenId);
    return AllergenDeclaration._(contains, nextMayContain);
  }

  /// Every allergen of [catalog] in exactly one group. The map has all
  /// three [AllergenMark.values] keys in enum order; each list keeps the
  /// catalog's order. Marked ids missing from the catalog are ignored.
  Map<AllergenMark, List<Allergen>> group(Iterable<Allergen> catalog) {
    final groups = {for (final mark in AllergenMark.values) mark: <Allergen>[]};
    for (final allergen in catalog) {
      groups[markOf(allergen.id)]!.add(allergen);
    }
    return groups;
  }
}
