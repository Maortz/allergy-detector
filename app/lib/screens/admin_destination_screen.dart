import 'package:flutter/material.dart';
import '../core/app_keys.dart';
import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../widgets/e2e_target.dart';
import 'admin_navigation_drawer.dart';

/// Shared scaffold for the Tier-3 admin-drawer destination screens
/// (nav-drawer-admin.md §3 / §5.2). Each concrete screen below supplies its
/// title, icon and a short Hebrew description; the scaffold wires the shared
/// app bar (one trailing menu → drawer, #562, right edge #480), the right-anchored
/// [AdminNavigationDrawer] with the correct active row highlighted, and a
/// centred placeholder body.
///
/// The detailed per-screen designs are still pending (index.md marks these
/// rows "needs design"); until then each destination presents a consistent
/// "coming soon" surface so the drawer rows navigate to a real, role-gated
/// screen rather than a dead snackbar.
class AdminDestinationScaffold extends StatefulWidget {
  final String title;
  final IconData icon;
  final String description;
  final AdminDrawerDestination destination;

  /// Invoked when the user picks a *different* destination from this screen's
  /// drawer. The host (e.g. `MainContainer`) drives cross-navigation between
  /// admin destinations; this scaffold has already closed its own drawer before
  /// delegating, so the host must NOT pop the drawer itself.
  final ValueChanged<AdminDrawerDestination> onDestinationSelected;

  /// Forwarded to [AdminNavigationDrawer]'s logout button. This scaffold closes
  /// its own drawer before invoking it.
  final VoidCallback onLogout;

  final String? adminName;

  const AdminDestinationScaffold({
    super.key,
    required this.title,
    required this.icon,
    required this.description,
    required this.destination,
    required this.onDestinationSelected,
    required this.onLogout,
    this.adminName,
  });

  @override
  State<AdminDestinationScaffold> createState() =>
      _AdminDestinationScaffoldState();
}

class _AdminDestinationScaffoldState extends State<AdminDestinationScaffold> {
  /// Closes *this* screen's drawer using its own context, then delegates
  /// cross-navigation to the host. Re-selecting the current destination only
  /// closes the drawer (mirrors `AdminBrandsScreen`). Closing the drawer here —
  /// rather than in the host — is what makes the navigation correct: the drawer
  /// belongs to this scaffold's `Scaffold`, not to `MainContainer`'s.
  void _onDrawerDestinationSelected(AdminDrawerDestination destination) {
    Navigator.pop(context); // close drawer
    if (destination == widget.destination) {
      return; // already on this screen
    }
    widget.onDestinationSelected(destination);
  }

  void _onDrawerLogout() {
    Navigator.pop(context); // close drawer
    widget.onLogout();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: colorScheme.surfaceContainerLow,
        appBar: AppBar(
          // #562: one menu control. Setting `actions` stops AppBar from
          // injecting an EndDrawerButton, and `automaticallyImplyLeading:
          // false` stops both a leading DrawerButton and the implied back
          // button on this pushed route (the drawer is the way out, as on
          // AdminBrandsScreen #561). The menu sits on the RTL trailing (left)
          // side per _components-glossary.md#app-bar and opens the `drawer`,
          // which slides in from the RTL right edge (#480).
          automaticallyImplyLeading: false,
          title: Text(
            widget.title,
            // Glossary detail-bar title (`_components-glossary.md#app-bar`,
            // the specs' `titleMedium`), as #484 / #573 / #581 (#601).
            style: AppTypography.titleSm.copyWith(color: colorScheme.onSurface),
          ),
          backgroundColor: colorScheme.surfaceContainer,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          centerTitle: false, // DD-15 right-aligned title (#477)
          actions: [
            Builder(
              builder: (context) => E2ETarget(
                id: AppKeys.navMenu,
                child: IconButton(
                  icon: Icon(Icons.menu, color: colorScheme.onSurfaceVariant),
                  tooltip: 'תפריט',
                  onPressed: () => Scaffold.of(context).openDrawer(),
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
          ],
        ),
        drawer: AdminNavigationDrawer(
          adminName: widget.adminName,
          onDestinationSelected: _onDrawerDestinationSelected,
          onLogout: _onDrawerLogout,
          activeDestination: widget.destination,
        ),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xl),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(widget.icon,
                    size: 72, color: colorScheme.onSurfaceVariant),
                const SizedBox(height: AppSpacing.md),
                Text(
                  widget.title,
                  style:
                      AppTypography.h3.copyWith(color: colorScheme.onSurface),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  widget.description,
                  style: AppTypography.bodyMd
                      .copyWith(color: colorScheme.onSurfaceVariant),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: AppSpacing.lg),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                    vertical: AppSpacing.sm,
                  ),
                  decoration: BoxDecoration(
                    color: context.colors.primaryTint,
                    borderRadius: BorderRadius.circular(20),
                    border:
                        Border.all(color: context.colors.primaryTintBorder),
                  ),
                  child: Text(
                    'בקרוב',
                    style: AppTypography.labelSm
                        .copyWith(color: colorScheme.primary),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// לוח בקרה — admin overview/dashboard (nav-drawer-admin.md §3 row 1).
class AdminDashboardScreen extends StatelessWidget {
  final ValueChanged<AdminDrawerDestination> onDestinationSelected;
  final VoidCallback onLogout;
  final String? adminName;

  const AdminDashboardScreen({
    super.key,
    required this.onDestinationSelected,
    required this.onLogout,
    this.adminName,
  });

  @override
  Widget build(BuildContext context) {
    return AdminDestinationScaffold(
      title: 'לוח בקרה',
      icon: Icons.dashboard,
      description: 'סקירת מדדי המערכת והפעילות האחרונה תוצג כאן',
      destination: AdminDrawerDestination.dashboard,
      onDestinationSelected: onDestinationSelected,
      onLogout: onLogout,
      adminName: adminName,
    );
  }
}

/// דיווחים — moderation reports queue (nav-drawer-admin.md §3 row 3).
class ReportsScreen extends StatelessWidget {
  final ValueChanged<AdminDrawerDestination> onDestinationSelected;
  final VoidCallback onLogout;
  final String? adminName;

  const ReportsScreen({
    super.key,
    required this.onDestinationSelected,
    required this.onLogout,
    this.adminName,
  });

  @override
  Widget build(BuildContext context) {
    return AdminDestinationScaffold(
      title: 'דיווחים',
      icon: Icons.report,
      description: 'דיווחי משתמשים על מוצרים ותכנים ינוהלו כאן',
      destination: AdminDrawerDestination.reports,
      onDestinationSelected: onDestinationSelected,
      onLogout: onLogout,
      adminName: adminName,
    );
  }
}

/// הגדרות מערכת — platform-level settings (nav-drawer-admin.md §3 row 4).
class SystemSettingsScreen extends StatelessWidget {
  final ValueChanged<AdminDrawerDestination> onDestinationSelected;
  final VoidCallback onLogout;
  final String? adminName;

  const SystemSettingsScreen({
    super.key,
    required this.onDestinationSelected,
    required this.onLogout,
    this.adminName,
  });

  @override
  Widget build(BuildContext context) {
    return AdminDestinationScaffold(
      title: 'הגדרות מערכת',
      icon: Icons.settings,
      description: 'הגדרות התצורה של הפלטפורמה ינוהלו כאן',
      destination: AdminDrawerDestination.systemSettings,
      onDestinationSelected: onDestinationSelected,
      onLogout: onLogout,
      adminName: adminName,
    );
  }
}

/// סריקות מוצרים — product-scan moderation (nav-drawer-admin.md §3 row 5).
class ProductScansScreen extends StatelessWidget {
  final ValueChanged<AdminDrawerDestination> onDestinationSelected;
  final VoidCallback onLogout;
  final String? adminName;

  const ProductScansScreen({
    super.key,
    required this.onDestinationSelected,
    required this.onLogout,
    this.adminName,
  });

  @override
  Widget build(BuildContext context) {
    return AdminDestinationScaffold(
      title: 'סריקות מוצרים',
      icon: Icons.barcode_reader,
      description: 'סקירת מוצרים שנסרקו על ידי המשתמשים תוצג כאן',
      destination: AdminDrawerDestination.productScans,
      onDestinationSelected: onDestinationSelected,
      onLogout: onLogout,
      adminName: adminName,
    );
  }
}

/// ניהול קהילה — community management (nav-drawer-admin.md §3 row 6).
class CommunityManagementScreen extends StatelessWidget {
  final ValueChanged<AdminDrawerDestination> onDestinationSelected;
  final VoidCallback onLogout;
  final String? adminName;

  const CommunityManagementScreen({
    super.key,
    required this.onDestinationSelected,
    required this.onLogout,
    this.adminName,
  });

  @override
  Widget build(BuildContext context) {
    return AdminDestinationScaffold(
      title: 'ניהול קהילה',
      icon: Icons.group,
      description: 'ניהול תרומות הקהילה והמשתמשים יוצג כאן',
      destination: AdminDrawerDestination.communityManagement,
      onDestinationSelected: onDestinationSelected,
      onLogout: onLogout,
      adminName: adminName,
    );
  }
}
