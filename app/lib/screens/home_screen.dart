import 'package:flutter/material.dart';
import '../core/app_services_scope.dart';
import '../models/allergen.dart';
import '../models/allergen_catalog_status.dart';
import '../models/user_profile.dart';
import '../theme/app_colors.dart';
import '../theme/app_typography.dart';
import '../theme/app_spacing.dart';
import '../utils/home_greeting.dart';
import '../widgets/status_badge.dart';
import '../widgets/allergen_chip.dart';
import '../widgets/skeleton_box.dart';

/// A single past-scan entry shown in the "פעילות אחרונה" section.
///
/// Exported so callers (e.g. `MainContainer` / future `ScanHistory` plumbing)
/// can build the activity list. Spec ref: `home-dashboard.md §5` / §6.
@immutable
class RecentActivity {
  final String name;
  final String brand;
  final String? imageUrl;
  final String time;
  final AllergenStatus status;

  const RecentActivity({
    required this.name,
    required this.brand,
    this.imageUrl,
    required this.time,
    required this.status,
  });
}

class HomeScreen extends StatefulWidget {
  final UserProfile userProfile;
  final List<Allergen> allergens;
  final ValueChanged<UserProfile> onProfileUpdated;
  final VoidCallback onScanTap;
  final int currentNavIndex;
  final ValueChanged<int> onNavIndexChanged;
  final VoidCallback? onMenuTap;

  /// Recent scans to render under "פעילות אחרונה", supplied by the host from
  /// real `ScanHistoryService` data. When `null` (still loading) or empty (no
  /// scans yet), the no-scans empty state is rendered — there is no mock
  /// fallback (issue #261). Spec ref: `home-dashboard.md §5` ("Empty activity").
  final List<RecentActivity>? recentActivity;

  /// When `true`, the hero card and activity list render shimmer skeletons.
  /// Spec ref: `home-dashboard.md §5` ("Loading").
  final bool isLoading;

  /// Status of [allergens] (#692). With allergens selected and none of them
  /// in [allergens], the hero card shows a chip skeleton while
  /// [AllergenCatalogStatus.loading], the "could not load" state when
  /// [AllergenCatalogStatus.unavailable], and a "no longer available" note
  /// without a retry when [AllergenCatalogStatus.ready]. Spec ref:
  /// `home-dashboard.md §2 "Hero card"`.
  final AllergenCatalogStatus catalogStatus;

  /// Reloads the allergen catalog; the "נסה שוב" button of the "could not
  /// load" state. Null hides the button (#692). Spec ref:
  /// `home-dashboard.md §2 "Hero card"`.
  final VoidCallback? onRetryCatalog;

  /// The hero card's chip skeleton while the catalog loads (#692). Test-only.
  @visibleForTesting
  static const catalogLoadingKey = ValueKey<String>('home.catalogLoading');

  /// The hero card's "could not load the allergen list" state (#692).
  /// Test-only.
  @visibleForTesting
  static const catalogUnavailableKey =
      ValueKey<String>('home.catalogUnavailable');

  /// The hero card's state when the catalog loaded but none of the selected
  /// allergens is in it (#692, #695): no "נסה שוב". Test-only.
  @visibleForTesting
  static const selectionNotInCatalogKey =
      ValueKey<String>('home.selectionNotInCatalog');

  /// The white hero card holding the status row, count label and chips
  /// (HD2-HD4, issue #472). Test-only; not part of the E2E `AppKeys` API.
  @visibleForTesting
  static const heroCardKey = ValueKey<String>('home.heroCard');

  /// The solid quick-scan CTA band (HD5, issue #472). Test-only.
  @visibleForTesting
  static const quickScanBandKey = ValueKey<String>('home.quickScanBand');

  const HomeScreen({
    super.key,
    required this.userProfile,
    required this.allergens,
    required this.onProfileUpdated,
    required this.onScanTap,
    required this.currentNavIndex,
    required this.onNavIndexChanged,
    this.onMenuTap,
    this.recentActivity,
    this.isLoading = false,
    this.catalogStatus = AllergenCatalogStatus.ready,
    this.onRetryCatalog,
  });

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  String get _greeting =>
      HomeGreeting.timeOfDay(AppServicesScope.of(context).clock.now().hour);

  List<Allergen> _selectedAllergens() {
    return widget.allergens
        .where((a) => widget.userProfile.selectedAllergenIds.contains(a.id))
        .toList();
  }

  /// Activity to render before per-status filtering. `null`/absent means no
  /// scans yet → empty list (the no-scans empty state). Spec ref:
  /// `home-dashboard.md §5`.
  List<RecentActivity> get _sourceActivity =>
      widget.recentActivity ?? const <RecentActivity>[];

  /// [_sourceActivity] narrowed to the rows the user's [ProductFilterLevel]
  /// allows (#41).
  List<RecentActivity> get _visibleActivity {
    final level = widget.userProfile.productFilterLevel;
    return _sourceActivity.where((a) => level.allows(a.status)).toList();
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildWelcomeSection(),
            const SizedBox(height: AppSpacing.lg),
            _HeroCard(
              child: widget.isLoading
                  ? const _SafetyStatusSkeleton()
                  : _buildSafetyStatusContent(),
            ),
            const SizedBox(height: AppSpacing.md),
            _buildQuickScanCard(),
            const SizedBox(height: AppSpacing.lg),
            _buildRecentActivitySection(),
            const SizedBox(height: 100),
          ],
        ),
      ),
    );
  }

  Widget _buildWelcomeSection() {
    final colorScheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          HomeGreeting.hello(widget.userProfile.displayName),
          style:
              AppTypography.bodyLg.copyWith(color: colorScheme.onSurfaceVariant),
        ),
        Text(
          _greeting,
          style: AppTypography.h1.copyWith(color: colorScheme.onSurface),
        ),
      ],
    );
  }

  /// Status row, monitored-allergen count label and chips, laid out inside
  /// [_HeroCard] (HD2-HD4).
  Widget _buildSafetyStatusContent() {
    final colorScheme = Theme.of(context).colorScheme;
    final appColors = context.colors;
    final selected = _selectedAllergens();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.verified_user, color: appColors.safeText),
            const SizedBox(width: AppSpacing.sm),
            Flexible(
              child: Text(
                'הפרופיל שלך פעיל',
                style: AppTypography.h3.copyWith(color: appColors.safeText),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        if (widget.userProfile.selectedAllergenIds.isEmpty)
          Text(
            'לא נבחרו אלרגנים',
            style: AppTypography.bodyMd.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
          )
        else if (selected.isEmpty)
          // Allergens are selected but none resolves against the catalog
          // (#692): it is still loading, it could not be loaded, or it
          // loaded without them (removed server-side; a retry cannot help).
          switch (widget.catalogStatus) {
            AllergenCatalogStatus.loading =>
              const _CatalogChipsSkeleton(key: HomeScreen.catalogLoadingKey),
            AllergenCatalogStatus.unavailable => _CatalogNotice(
                key: HomeScreen.catalogUnavailableKey,
                icon: Icons.cloud_off,
                title: 'לא ניתן לטעון את רשימת האלרגנים',
                body: 'האלרגנים שבחרת שמורים במכשיר ויוצגו כאן כשהחיבור יחזור.',
                onRetry: widget.onRetryCatalog,
              ),
            AllergenCatalogStatus.ready => const _CatalogNotice(
                key: HomeScreen.selectionNotInCatalogKey,
                icon: Icons.info_outline,
                title: 'האלרגנים שבחרת אינם זמינים עוד',
                body: 'אפשר לבחור אותם מחדש ב"נהל אלרגיות".',
              ),
          }
        else ...[
          Text(
            HomeGreeting.monitoredAllergens(selected.length),
            style: AppTypography.labelBold.copyWith(
              color: colorScheme.onSurface,
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: selected
                .map((a) => AllergenChip(
                      label: a.nameHe,
                      isSelected: true,
                    ))
                .toList(),
          ),
        ],
      ],
    );
  }

  Widget _buildQuickScanCard() {
    final colorScheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: widget.onScanTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        key: HomeScreen.quickScanBandKey,
        padding: const EdgeInsets.all(AppSpacing.md),
        decoration: BoxDecoration(
          color: colorScheme.primaryContainer,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(AppSpacing.md),
              decoration: BoxDecoration(
                color: colorScheme.primary,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(
                Icons.photo_camera,
                color: colorScheme.onPrimary,
                size: 32,
              ),
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'סריקה מהירה',
                    style: AppTypography.h3.copyWith(
                      color: colorScheme.onPrimaryContainer,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    'בדוק מוצר חדש עכשיו',
                    style: AppTypography.bodyMd.copyWith(
                      color: colorScheme.onPrimaryContainer,
                    ),
                  ),
                ],
              ),
            ),
            // DD-18: chevron_right mirrors under RTL to point left = forward.
            Icon(
              Icons.chevron_right,
              color: colorScheme.onPrimaryContainer,
              size: 20,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRecentActivitySection() {
    final source = _sourceActivity;
    final visible = _visibleActivity;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'פעילות אחרונה',
          style: AppTypography.h3
              .copyWith(color: Theme.of(context).colorScheme.onSurface),
        ),
        const SizedBox(height: AppSpacing.md),
        if (widget.isLoading)
          const _RecentActivitySkeleton()
        else if (source.isEmpty)
          // No scans yet — distinct from "filter hid everything".
          const _RecentActivityEmpty()
        else if (visible.isEmpty)
          // There is activity, but the active filter hides all of it (#41).
          const _RecentActivityFilteredEmpty()
        else
          ...visible.map((item) => Padding(
                padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                child: _RecentActivityCard(activity: item),
              )),
      ],
    );
  }

}

class _RecentActivityCard extends StatelessWidget {
  final RecentActivity activity;

  const _RecentActivityCard({required this.activity});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(8),
            ),
            clipBehavior: Clip.antiAlias,
            child: activity.imageUrl != null
                ? Image.network(
                    activity.imageUrl!,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => Icon(
                      Icons.shopping_basket,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  )
                : Icon(
                    Icons.shopping_basket,
                    color: colorScheme.onSurfaceVariant,
                  ),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  activity.name,
                  style: AppTypography.labelBold.copyWith(
                    color: colorScheme.onSurface,
                  ),
                ),
                Text(
                  activity.brand,
                  style: AppTypography.labelSm.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              StatusBadge(status: activity.status),
              const SizedBox(height: AppSpacing.xs),
              Text(
                activity.time,
                style: AppTypography.labelSm.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Empty state for "פעילות אחרונה" when the user has never scanned anything.
/// Spec: `home-dashboard.md §5`.
class _RecentActivityEmpty extends StatelessWidget {
  const _RecentActivityEmpty();

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.xl),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        children: [
          Icon(
            Icons.history_toggle_off,
            size: 48,
            color: colorScheme.outline,
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            'טרם סרקת מוצרים',
            textAlign: TextAlign.center,
            style: AppTypography.labelBold
                .copyWith(color: colorScheme.onSurface),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'הסריקות שתבצע יופיעו כאן',
            textAlign: TextAlign.center,
            style: AppTypography.labelSm
                .copyWith(color: colorScheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

/// Shown when there is recent activity but the active [ProductFilterLevel]
/// hides every row (#41).
class _RecentActivityFilteredEmpty extends StatelessWidget {
  const _RecentActivityFilteredEmpty();

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(
            Icons.filter_alt_outlined,
            color: colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Text(
              'אין מוצרים העונים על המסנן',
              style: AppTypography.bodyMd.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// White hero card shell (HD2, issue #472): `surfaceContainerLowest`,
/// radius 12, `outlineVariant` border and a soft shadow. Shared by the loaded
/// content and the loading skeleton so the layout does not jump.
/// Spec ref: `home-dashboard.md §2` ("Hero card").
class _HeroCard extends StatelessWidget {
  final Widget child;

  const _HeroCard({required this.child});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      key: HomeScreen.heroCardKey,
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colorScheme.outlineVariant),
        boxShadow: [
          BoxShadow(
            color: colorScheme.shadow.withValues(alpha: 0.06),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: child,
    );
  }
}

/// Shimmer skeleton for the hero card content on initial load. Rendered
/// inside [_HeroCard].
class _SafetyStatusSkeleton extends StatelessWidget {
  const _SafetyStatusSkeleton();

  @override
  Widget build(BuildContext context) {
    return const Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SkeletonBox(width: 180, height: 18),
        SizedBox(height: AppSpacing.md),
        SkeletonBox(width: 140, height: 14),
        SizedBox(height: AppSpacing.sm),
        Row(
          children: [
            SkeletonBox(width: 64, height: 28, borderRadius: 14),
            SizedBox(width: AppSpacing.sm),
            SkeletonBox(width: 64, height: 28, borderRadius: 14),
            SizedBox(width: AppSpacing.sm),
            SkeletonBox(width: 64, height: 28, borderRadius: 14),
          ],
        ),
      ],
    );
  }
}

/// Chip skeleton under the hero card's status row while the allergen catalog
/// loads and allergens are selected (#692). The same boxes as the lower part
/// of [_SafetyStatusSkeleton]. Spec ref: `home-dashboard.md §2 "Hero card"`.
class _CatalogChipsSkeleton extends StatelessWidget {
  const _CatalogChipsSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return const Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SkeletonBox(width: 140, height: 14),
        SizedBox(height: AppSpacing.sm),
        Row(
          children: [
            SkeletonBox(width: 64, height: 28, borderRadius: 14),
            SizedBox(width: AppSpacing.sm),
            SkeletonBox(width: 64, height: 28, borderRadius: 14),
            SizedBox(width: AppSpacing.sm),
            SkeletonBox(width: 64, height: 28, borderRadius: 14),
          ],
        ),
      ],
    );
  }
}

/// Hero card note shown when allergens are selected, none resolves and the
/// catalog is not loading (#692): "could not load" (with "נסה שוב") or "no
/// longer available" (without). Spec ref: `home-dashboard.md §2 "Hero card"`.
class _CatalogNotice extends StatelessWidget {
  final IconData icon;
  final String title;
  final String body;

  /// Reloads the catalog; null hides "נסה שוב". A `TextButton`, not an
  /// `ElevatedButton`: the E2E harness treats an `ElevatedButton` "נסה שוב"
  /// as the startup error screen.
  final VoidCallback? onRetry;

  const _CatalogNotice({
    super.key,
    required this.icon,
    required this.title,
    required this.body,
    this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(
              icon,
              size: 20,
              color: colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: AppSpacing.sm),
            Flexible(
              child: Text(
                title,
                style: AppTypography.labelBold
                    .copyWith(color: colorScheme.onSurface),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          body,
          style: AppTypography.bodyMd
              .copyWith(color: colorScheme.onSurfaceVariant),
        ),
        if (onRetry != null) ...[
          const SizedBox(height: AppSpacing.sm),
          TextButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh),
            label: const Text('נסה שוב'),
          ),
        ],
      ],
    );
  }
}

/// Shimmer placeholders for three activity rows during initial load.
class _RecentActivitySkeleton extends StatelessWidget {
  const _RecentActivitySkeleton();

  @override
  Widget build(BuildContext context) {
    return Column(
      children: List.generate(
        3,
        (_) => const Padding(
          padding: EdgeInsets.only(bottom: AppSpacing.sm),
          child: _ActivityRowSkeleton(),
        ),
      ),
    );
  }
}

class _ActivityRowSkeleton extends StatelessWidget {
  const _ActivityRowSkeleton();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: const [
          SkeletonBox(width: 48, height: 48, borderRadius: 8),
          SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SkeletonBox(width: 140, height: 14),
                SizedBox(height: 6),
                SkeletonBox(width: 80, height: 12),
              ],
            ),
          ),
          SkeletonBox(width: 56, height: 24, borderRadius: 12),
        ],
      ),
    );
  }
}
