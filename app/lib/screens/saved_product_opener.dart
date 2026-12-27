import 'package:flutter/material.dart';

import '../models/allergen.dart';
import '../models/favorite_product.dart';
import '../models/user_profile.dart';
import '../services/favorites_service.dart';
import '../services/saved_product_lookup.dart';
import '../utils/app_toast.dart';
import 'product_details.dart';

/// Copy shown when a saved product is tapped (#693, `nav-drawer-user.md` §5.5).
abstract final class SavedProductOpenerText {
  /// Error toast: the lookup failed (no connection or any error).
  static const String unavailable =
      'לא הצלחנו לטעון את המוצר. בדוק את החיבור ונסה שוב.';

  /// Action on the [unavailable] toast: look the product up again.
  static const String retry = 'נסה שוב';

  /// Info toast: the product is no longer in the catalog.
  static const String gone = 'המוצר הזה כבר לא נמצא במאגר.';

  /// Action on the [gone] toast: remove the product from the favorites.
  static const String remove = 'הסר ממועדפים';

  /// Semantics label of the row spinner while the product loads.
  static const String loading = 'טוען את המוצר';
}

/// Opens a tapped saved product: one shared flow for the Favorites tab
/// (`FavoritesScreen`) and "מוצרים שמורים" (`SavedProductsScreen`), so every
/// tap has a visible result (#693).
///
/// While the lookup runs, [openingProductId] names the tapped row (the host
/// shows [SavedProductRowSpinner] on it) and further taps on any row are
/// ignored. Then one of three outcomes:
/// - found: push [ProductDetailsScreen], reload the list on return;
/// - gone (the lookup returned `null`): info toast with "הסר ממועדפים";
/// - unavailable (any error): error toast with "נסה שוב".
///
/// The host provides the lookup, the profile, the allergen catalog and the
/// list reload.
mixin SavedProductOpener<T extends StatefulWidget> on State<T> {
  String? _openingProductId;

  /// Looks up the tapped product by id.
  ProductByIdLookup get savedProductLookup;

  /// Profile passed to [ProductDetailsScreen].
  UserProfile get savedProductUserProfile;

  /// Allergen catalog passed to [ProductDetailsScreen].
  List<Allergen> get savedProductAllergens;

  /// Reloads the host's list of saved products.
  Future<void> reloadSavedProducts();

  /// Id of the row whose lookup is running, else `null`.
  String? get openingProductId => _openingProductId;

  /// Looks up [favorite] and shows the outcome (see [SavedProductOpener]).
  ///
  /// Does nothing once the host is disposed: a toast outlives its route, so
  /// its "נסה שוב" can be tapped after the user left the screen.
  Future<void> openSavedProduct(FavoriteProduct favorite) async {
    if (!mounted || _openingProductId != null) return;
    setState(() => _openingProductId = favorite.productId);

    final result =
        await lookUpSavedProduct(savedProductLookup, favorite.productId);

    if (!mounted) return;
    setState(() => _openingProductId = null);

    switch (result) {
      case SavedProductFound(:final product):
        await Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => ProductDetailsScreen(
              product: product,
              userProfile: savedProductUserProfile,
              allergenCatalog: savedProductAllergens,
            ),
          ),
        );
        // The details screen can unfavorite the product; refresh.
        if (mounted) await reloadSavedProducts();
      case SavedProductGone():
        AppToast.info(
          context,
          SavedProductOpenerText.gone,
          action: SnackBarAction(
            label: SavedProductOpenerText.remove,
            onPressed: () => _removeGone(favorite),
          ),
        );
      case SavedProductUnavailable():
        AppToast.error(
          context,
          SavedProductOpenerText.unavailable,
          action: SnackBarAction(
            label: SavedProductOpenerText.retry,
            onPressed: () => openSavedProduct(favorite),
          ),
        );
    }
  }

  Future<void> _removeGone(FavoriteProduct favorite) async {
    await FavoritesService.remove(favorite.productId);
    if (mounted) await reloadSavedProducts();
  }
}

/// The 20 pt spinner a saved-product row shows while its product loads.
class SavedProductRowSpinner extends StatelessWidget {
  const SavedProductRowSpinner({super.key});

  @override
  Widget build(BuildContext context) {
    return const SizedBox.square(
      dimension: 20,
      child: CircularProgressIndicator(
        strokeWidth: 2,
        semanticsLabel: SavedProductOpenerText.loading,
      ),
    );
  }
}
