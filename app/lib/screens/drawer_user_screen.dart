import 'package:flutter/material.dart';
import '../core/app_keys.dart';
import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../widgets/e2e_target.dart';

enum DrawerDestination {
  profile,
  scanHistory,
  savedProducts,
  myReviews,
  helpCenter,
  about,
}

class _DrawerRow {
  final DrawerDestination destination;
  final IconData icon;
  final String label;

  const _DrawerRow({
    required this.destination,
    required this.icon,
    required this.label,
  });
}

class DrawerUserScreen extends StatelessWidget {
  final String? userName;
  /// Subtitle shown under the greeting. Defaults to "בטוח לאכול" per spec §4.1 / DU4.
  final String? subtitle;
  final VoidCallback? onLogout;
  final ValueChanged<DrawerDestination>? onDestinationSelected;
  /// The currently active destination — drives the row highlight (DU6).
  final DrawerDestination? activeDestination;
  /// App version string (e.g. "v1.0.0") from PackageInfo, shown in the
  /// footer (DU10 / DD-14). Null → footer version row omitted.
  final String? appVersion;

  const DrawerUserScreen({
    super.key,
    this.userName,
    this.subtitle,
    this.onLogout,
    this.onDestinationSelected,
    this.activeDestination,
    this.appVersion,
  });

  // Group 1: main navigation rows (פרופיל → ביקורות שלי)
  static const List<_DrawerRow> _mainRows = [
    _DrawerRow(
      destination: DrawerDestination.profile,
      icon: Icons.person_outline,
      label: 'פרופיל',
    ),
    _DrawerRow(
      destination: DrawerDestination.scanHistory,
      icon: Icons.history,
      label: 'היסטוריית סריקה',       // DU12
    ),
    _DrawerRow(
      destination: DrawerDestination.savedProducts,
      icon: Icons.bookmark_outline,
      label: 'מוצרים שמורים',
    ),
    _DrawerRow(
      destination: DrawerDestination.myReviews,
      icon: Icons.rate_review_outlined,
      label: 'ביקורות שלי',            // DU8
    ),
  ];

  // Group 2: utility rows (מרכז עזרה, אודות) — separated by a Divider (DU7)
  static const List<_DrawerRow> _utilityRows = [
    _DrawerRow(
      destination: DrawerDestination.helpCenter,
      icon: Icons.help_outline,
      label: 'מרכז עזרה',
    ),
    _DrawerRow(
      destination: DrawerDestination.about,
      icon: Icons.info_outline,
      label: 'אודות',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: colorScheme.surfaceContainerLowest, // DU11
        body: SafeArea(
          child: Column(
            children: [
              _buildHeader(context),
              const Divider(height: 1),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                  children: [
                    ..._mainRows.map((row) => _buildRow(context, row)),
                    // DU7 — divider between the two row groups
                    Divider(
                      height: 1,
                      thickness: 1,
                      color: colorScheme.surfaceContainerHigh,
                      indent: AppSpacing.md,
                      endIndent: AppSpacing.md,
                    ),
                    ..._utilityRows.map((row) => _buildRow(context, row)),
                  ],
                ),
              ),
              _buildLogout(context),
              if (appVersion != null)
                _buildVersion(context, appVersion!), // DU10
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.lg),
      color: colorScheme.surfaceContainerLowest,
      child: Row(
        children: [
          // Avatar: fallback to person silhouette on a muted surface per §4.1 / DU5
          CircleAvatar(
            radius: 28,
            backgroundColor: colorScheme.surfaceContainerHigh,
            child: Icon(
              Icons.person,
              color: context.colors.iconMuted,
              size: 32,
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // DU3 — "שלום, [name]" with fixed greeting prefix
                Text(
                  'שלום, ${userName ?? 'משתמש'}',
                  style:
                      AppTypography.h3.copyWith(color: colorScheme.onSurface),
                ),
                const SizedBox(height: AppSpacing.unit),
                // DU4 — default subtitle is "בטוח לאכול" per spec §4.1
                Text(
                  subtitle ?? 'בטוח לאכול',
                  style: AppTypography.labelSm.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRow(BuildContext context, _DrawerRow row) {
    final colorScheme = Theme.of(context).colorScheme;
    final isActive = row.destination == activeDestination; // DU6
    return E2ETarget(
      id: AppKeys.userDrawerRow(row.destination.name),
      child: ListTile(
      leading: Icon(
        row.icon,
        color:
            isActive ? colorScheme.primary : colorScheme.onSurfaceVariant,
      ),
      title: Text(
        row.label,
        style: AppTypography.bodyMd.copyWith(
          color: isActive ? colorScheme.primary : colorScheme.onSurface,
        ),
      ),
      trailing: Icon(
        Icons.chevron_right,
        color: colorScheme.onSurfaceVariant,
        size: 20,
      ),
      selected: isActive,
      selectedTileColor: context.colors.primaryTint, // DU6 — #EBF4FF
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
      ),
      contentPadding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.xs,
      ),
      onTap: () => onDestinationSelected?.call(row.destination),
      ),
    );
  }

  Widget _buildLogout(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: SizedBox(
        width: double.infinity,
        height: 48,
        child: FilledButton.icon(
          onPressed: onLogout,
          style: FilledButton.styleFrom(
            backgroundColor: context.colors.destructiveSubtle,
            foregroundColor: context.colors.onDestructiveSubtle,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          icon: const Icon(Icons.logout, size: 20),
          label: Text(
            'התנתקות',
            style: AppTypography.labelBold,
          ),
        ),
      ),
    );
  }

  // DU10 — footer version row (DD-14: centred version string)
  Widget _buildVersion(BuildContext context, String version) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.md),
      child: Text(
        version,
        textAlign: TextAlign.center,
        style: AppTypography.labelSm.copyWith(
          color: Theme.of(context).colorScheme.outline,
        ),
      ),
    );
  }
}
