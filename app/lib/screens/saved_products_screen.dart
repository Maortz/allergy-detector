import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/allergen.dart';
import '../models/favorite_product.dart';
import '../models/user_profile.dart';
import '../services/favorites_service.dart';
import '../services/product_service.dart';
import '../services/saved_product_lookup.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../widgets/product_thumbnail.dart';
import 'saved_product_opener.dart';

/// Standalone, read-only view of the user's saved (favorited) products,
/// reachable from the navigation drawer (`nav-drawer-user.md §3`).
///
/// Distinct from the Favorites *tab* (`FavoritesScreen`, tab 3) which supports
/// removal and lives in the `IndexedStack`; this is a pushed route. Both share
/// the same source of truth — [FavoritesService] (SharedPreferences-backed) —
/// so no favorites business logic is duplicated here. This screen never adds;
/// it removes only when the user picks "הסר ממועדפים" for a product that is
/// no longer in the catalog (#693, `nav-drawer-user.md` §5.5).
class SavedProductsScreen extends StatefulWidget {
  /// Profile passed through to [ProductDetailsScreen] for allergen status.
  final UserProfile userProfile;

  /// Full allergen catalog, threaded through to [ProductDetailsScreen] so it can
  /// render the user's monitored allergens as display chips (SF5).
  final List<Allergen> allergens;

  /// The lookup of a tapped saved product, for the details screen. Injectable
  /// so widget tests can avoid hitting Supabase; defaults to
  /// `ProductService.getById`. See [SavedProductOpener].
  final ProductByIdLookup? productResolver;

  const SavedProductsScreen({
    super.key,
    this.userProfile = const UserProfile(),
    this.allergens = const [],
    this.productResolver,
  });

  @override
  State<SavedProductsScreen> createState() => _SavedProductsScreenState();
}

class _SavedProductsScreenState extends State<SavedProductsScreen>
    with SavedProductOpener<SavedProductsScreen> {
  List<FavoriteProduct>? _saved;

  @override
  void initState() {
    super.initState();
    reloadSavedProducts();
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
    final saved = await FavoritesService.favorites();
    if (!mounted) return;
    setState(() => _saved = saved);
  }

  @override
  Widget build(BuildContext context) {
    final saved = _saved;
    final colorScheme = Theme.of(context).colorScheme;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: colorScheme.surface,
        appBar: AppBar(
          // Glossary detail bar (#549, as #484): `titleSm` (the spec's
          // `titleMedium`) in onSurface, right-aligned per DD-15.
          centerTitle: false,
          title: Text(
            'מוצרים שמורים',
            style: AppTypography.titleSm.copyWith(color: colorScheme.onSurface),
          ),
          backgroundColor: colorScheme.surfaceContainer,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
        ),
        body: saved == null
            ? const Center(child: CircularProgressIndicator())
            : saved.isEmpty
                ? const _EmptySaved()
                : _SavedList(
                    saved: saved,
                    openingProductId: openingProductId,
                    onTap: openSavedProduct,
                  ),
      ),
    );
  }
}

class _SavedList extends StatelessWidget {
  final List<FavoriteProduct> saved;
  final String? openingProductId;
  final ValueChanged<FavoriteProduct> onTap;

  const _SavedList({
    required this.saved,
    required this.openingProductId,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return ListView.separated(
      padding: const EdgeInsets.all(AppSpacing.md),
      itemCount: saved.length,
      separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.sm),
      itemBuilder: (context, index) {
        final favorite = saved[index];
        return _SavedTile(
          favorite: favorite,
          isLoading: favorite.productId == openingProductId,
          onTap: () => onTap(favorite),
        );
      },
    );
  }
}

class _SavedTile extends StatelessWidget {
  final FavoriteProduct favorite;
  final bool isLoading;
  final VoidCallback onTap;

  const _SavedTile({
    required this.favorite,
    required this.isLoading,
    required this.onTap,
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
              const SizedBox(width: AppSpacing.sm),
              if (isLoading)
                const SavedProductRowSpinner()
              else
                Icon(Icons.chevron_right, color: colorScheme.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptySaved extends StatelessWidget {
  const _EmptySaved();

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xl),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.bookmark_border,
              size: 72,
              color: colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: AppSpacing.md),
            Text(
              'אין מוצרים שמורים',
              style: AppTypography.h3.copyWith(color: colorScheme.onSurface),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              'שמור מוצרים מועדפים כדי לגשת אליהם במהירות',
              style: AppTypography.bodyMd.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}
