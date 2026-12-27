import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/allergen.dart';
import '../models/favorite_product.dart';
import '../models/user_profile.dart';
import '../services/favorites_service.dart';
import '../services/product_service.dart';
import '../services/saved_product_lookup.dart';
import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../widgets/product_thumbnail.dart';
import 'saved_product_opener.dart';

/// Index of the Favorites tab in the bottom navigation bar. Used to reload the
/// persisted list whenever the user switches back to this tab (the screen lives
/// inside an `IndexedStack`, so it is kept alive and would otherwise show a
/// stale snapshot from when it was first built).
const int _favoritesTabIndex = 3;

class FavoritesScreen extends StatefulWidget {
  final UserProfile userProfile;
  final int currentNavIndex;
  final ValueChanged<int> onNavIndexChanged;

  /// Full allergen catalog, threaded through to [ProductDetailsScreen] so it can
  /// render the user's monitored allergens as display chips (SF5).
  final List<Allergen> allergens;

  /// The lookup of a tapped favorite, for the details screen. Injectable so
  /// widget tests can avoid hitting Supabase; defaults to
  /// `ProductService.getById`. See [SavedProductOpener].
  final ProductByIdLookup? productResolver;

  const FavoritesScreen({
    super.key,
    required this.userProfile,
    required this.currentNavIndex,
    required this.onNavIndexChanged,
    this.allergens = const [],
    this.productResolver,
  });

  @override
  State<FavoritesScreen> createState() => _FavoritesScreenState();
}

class _FavoritesScreenState extends State<FavoritesScreen>
    with SavedProductOpener<FavoritesScreen> {
  List<FavoriteProduct>? _favorites;

  @override
  void initState() {
    super.initState();
    reloadSavedProducts();
  }

  @override
  void didUpdateWidget(FavoritesScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Reload when this tab (re)gains focus so toggles made on the product
    // details screen are reflected immediately on return.
    final becameActive = oldWidget.currentNavIndex != _favoritesTabIndex &&
        widget.currentNavIndex == _favoritesTabIndex;
    if (becameActive) reloadSavedProducts();
  }

  // A closure, so a missing Supabase client throws inside the guarded lookup.
  @override
  ProductByIdLookup get savedProductLookup =>
      widget.productResolver ??
      (id) => ProductService(Supabase.instance.client).getById(id);

  @override
  UserProfile get savedProductUserProfile => widget.userProfile;

  @override
  List<Allergen> get savedProductAllergens => widget.allergens;

  @override
  Future<void> reloadSavedProducts() async {
    final favorites = await FavoritesService.favorites();
    if (!mounted) return;
    setState(() => _favorites = favorites);
  }

  Future<void> _removeFavorite(FavoriteProduct favorite) async {
    await FavoritesService.remove(favorite.productId);
    await reloadSavedProducts();
  }

  @override
  Widget build(BuildContext context) {
    final favorites = _favorites;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: favorites == null
          ? const Center(child: CircularProgressIndicator())
          : favorites.isEmpty
              ? _EmptyFavorites(onScanTap: () => widget.onNavIndexChanged(1))
              : _FavoritesList(
                  favorites: favorites,
                  openingProductId: openingProductId,
                  onTap: openSavedProduct,
                  onRemove: _removeFavorite,
                ),
    );
  }
}

class _FavoritesList extends StatelessWidget {
  final List<FavoriteProduct> favorites;
  final String? openingProductId;
  final ValueChanged<FavoriteProduct> onTap;
  final ValueChanged<FavoriteProduct> onRemove;

  const _FavoritesList({
    required this.favorites,
    required this.openingProductId,
    required this.onTap,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    return ListView.separated(
      padding: const EdgeInsets.all(AppSpacing.md),
      itemCount: favorites.length,
      separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.sm),
      itemBuilder: (context, index) {
        final favorite = favorites[index];
        return _FavoriteTile(
          favorite: favorite,
          isLoading: favorite.productId == openingProductId,
          onTap: () => onTap(favorite),
          onRemove: () => onRemove(favorite),
        );
      },
    );
  }
}

class _FavoriteTile extends StatelessWidget {
  final FavoriteProduct favorite;
  final bool isLoading;
  final VoidCallback onTap;
  final VoidCallback onRemove;

  const _FavoriteTile({
    required this.favorite,
    required this.isLoading,
    required this.onTap,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Material(
      color: colorScheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.sm),
          child: Row(
            children: [
              ProductThumbnail(imageUrl: favorite.imageUrl),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      favorite.nameHe,
                      style: AppTypography.bodyLg
                          .copyWith(color: colorScheme.onSurface),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (favorite.brandNameHe != null) ...[
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        favorite.brandNameHe!,
                        style: AppTypography.bodyMd
                            .copyWith(color: colorScheme.onSurfaceVariant),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ],
                ),
              ),
              if (isLoading) ...[
                const SavedProductRowSpinner(),
                const SizedBox(width: AppSpacing.sm),
              ],
              IconButton(
                icon: const Icon(Icons.favorite),
                color: context.colors.avoid,
                tooltip: 'הסר ממועדפים',
                onPressed: onRemove,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyFavorites extends StatelessWidget {
  final VoidCallback onScanTap;

  const _EmptyFavorites({required this.onScanTap});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.favorite_border,
                size: 72, color: colorScheme.onSurfaceVariant),
            const SizedBox(height: 16),
            Text(
              'לא שמרת מוצרים עדיין',
              style: AppTypography.h3.copyWith(color: colorScheme.onSurface),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              'סרוק מוצר כדי להוסיף למועדפים',
              style: AppTypography.bodyMd
                  .copyWith(color: colorScheme.onSurfaceVariant),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            ElevatedButton(
              onPressed: onScanTap,
              style: ElevatedButton.styleFrom(
                backgroundColor: colorScheme.primary,
                foregroundColor: colorScheme.onPrimary,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
              child: const Text('סרוק מוצר'),
            ),
          ],
        ),
      ),
    );
  }
}
