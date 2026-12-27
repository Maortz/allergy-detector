import 'allergen.dart';
import 'product.dart';
import 'product_verdict.dart';

/// How strictly product results are filtered by their safety verdict.
/// Persisted to SharedPreferences key `product_filter_level`.
///
/// `showAll` is the loosest setting — nothing is hidden, including `avoid`
/// products. Storage value stays `'avoid_only'` for backwards compatibility
/// with profiles persisted before the identifier was renamed.
enum ProductFilterLevel {
  /// Show everything — including products tagged "avoid".
  showAll('avoid_only'),

  /// Show safe + caution; hide "avoid" products; unchecked stays visible.
  /// Default.
  cautionAndAbove('caution_and_above'),

  /// Show only checked, fully-safe products; hides caution, avoid and
  /// unchecked.
  safeOnly('safe_only');

  const ProductFilterLevel(this.storageValue);

  final String storageValue;

  static ProductFilterLevel fromStorage(String? value) {
    return ProductFilterLevel.values.firstWhere(
      (level) => level.storageValue == value,
      orElse: () => ProductFilterLevel.cautionAndAbove,
    );
  }

  /// Whether a product with this [status] should be visible at this level.
  bool allows(AllergenStatus status) {
    switch (this) {
      case ProductFilterLevel.showAll:
        return true;
      case ProductFilterLevel.cautionAndAbove:
        return status != AllergenStatus.avoid;
      case ProductFilterLevel.safeOnly:
        return status == AllergenStatus.safe;
    }
  }
}

/// Marks a [UserProfile.copyWith] argument that was not passed.
const Object _unset = Object();

class UserProfile {
  final Set<String> selectedAllergenIds;
  final bool hasCompletedOnboarding;
  final String? displayName;
  final String? email;
  final String? avatarData;
  final ProductFilterLevel productFilterLevel;

  /// Server-trusted admin gate (issue #47). Populated on session load from
  /// `profiles.is_admin` via [ProfileService.fetchIsAdmin] — NOT persisted to
  /// SharedPreferences (the local store is client-mutable and must never be the
  /// authority for the gate). Defaults to `false` when there is no session, no
  /// profile row, or the read fails. The server independently enforces the gate
  /// on every admin-only mutation via the `is_admin()` RLS check
  /// (`supabase/schema.sql`), so a tampered client cannot write even if this
  /// flag is forged in memory.
  final bool isAdmin;

  const UserProfile({
    this.selectedAllergenIds = const {},
    this.hasCompletedOnboarding = false,
    this.displayName,
    this.email,
    this.avatarData,
    this.productFilterLevel = ProductFilterLevel.cautionAndAbove,
    this.isAdmin = false,
  });

  /// Returns a copy with the given fields replaced. A parameter left out keeps
  /// the current value. [email] is the one field that can be cleared: pass
  /// `email: null` to remove the address (the profile sheet does this for an
  /// empty field, #705). For the other parameters `null` still means "keep".
  UserProfile copyWith({
    Set<String>? selectedAllergenIds,
    bool? hasCompletedOnboarding,
    String? displayName,
    Object? email = _unset,
    String? avatarData,
    ProductFilterLevel? productFilterLevel,
    bool? isAdmin,
  }) {
    return UserProfile(
      selectedAllergenIds: selectedAllergenIds ?? this.selectedAllergenIds,
      hasCompletedOnboarding:
          hasCompletedOnboarding ?? this.hasCompletedOnboarding,
      displayName: displayName ?? this.displayName,
      email: identical(email, _unset) ? this.email : email as String?,
      avatarData: avatarData ?? this.avatarData,
      productFilterLevel: productFilterLevel ?? this.productFilterLevel,
      isAdmin: isAdmin ?? this.isAdmin,
    );
  }

  bool isAllergenSelected(String allergenId) =>
      selectedAllergenIds.contains(allergenId);

  /// The first character of [displayName], shown in the profile avatar when
  /// there is no photo (home-dashboard §7.6). Surrounding whitespace is
  /// ignored. Returns `null` when the name is null, empty or blank.
  ///
  /// Uses runes rather than `name[0]` so that a non-BMP first character is
  /// not split into half a surrogate pair.
  String? get displayInitial {
    final name = displayName?.trim() ?? '';
    if (name.isEmpty) return null;
    return String.fromCharCode(name.runes.first);
  }

  UserProfile toggleAllergen(Allergen allergen) {
    final updated = Set<String>.from(selectedAllergenIds);
    if (updated.contains(allergen.id)) {
      updated.remove(allergen.id);
    } else {
      updated.add(allergen.id);
    }
    return copyWith(selectedAllergenIds: updated);
  }

  /// Computes the safety verdict for [product] against this profile's selected
  /// allergens. Drives both the product-card badge and screen-level filtering
  /// against [productFilterLevel]. Delegates to [verdictFor], which also names
  /// the deciding allergen, so filtering and row copy cannot drift apart.
  AllergenStatus statusFor(Product product) => verdictFor(product).status;

  /// The safety verdict for [product] plus the first matched selected
  /// allergen, in the product's own list order (active-search-results §6.4).
  /// Any `contains` match wins over `may_contain`. With no match, a checked
  /// product (`Product.verified`) is Safe and an unchecked one is Unchecked
  /// (#640). A removed or merged product (`Product.isArchived`) is never Safe,
  /// whatever its stored `verified` says (#656). This is the only place that
  /// decides the verdict, including unchecked.
  ProductVerdict verdictFor(Product product) {
    for (final a in product.containsAllergens) {
      if (selectedAllergenIds.contains(a.allergenId)) {
        return ProductVerdict.avoid(a.allergenNameHe);
      }
    }
    for (final a in product.mayContainAllergens) {
      if (selectedAllergenIds.contains(a.allergenId)) {
        return ProductVerdict.caution(a.allergenNameHe);
      }
    }
    // Warnings never depend on checking; only green does (#640).
    return product.verified && !product.isArchived
        ? const ProductVerdict.safe()
        : const ProductVerdict.unchecked();
  }
}
