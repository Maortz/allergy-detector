import 'package:flutter/material.dart';
import '../core/app_services_scope.dart';
import '../models/allergen.dart';
import '../models/scan_history_entry.dart';
import '../models/user_profile.dart';
import '../services/scan_history_service.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../widgets/status_badge.dart';

/// Full scan history (`nav-drawer-user.md §3` row 2), backed by
/// [ScanHistoryService]. Shows the no-scans empty state until the user has
/// resolved at least one product; otherwise lists every persisted scan,
/// newest-first.
class ScanHistoryScreen extends StatefulWidget {
  const ScanHistoryScreen({
    super.key,
    required this.userProfile,
    this.fetchProductsByIds,
  });

  /// The profile the verdicts are computed for (#641): each row shows the
  /// verdict for the current profile, not the one at scan time.
  final UserProfile userProfile;

  /// Fetches the newest product data, so the list is refreshed from the
  /// server in one request after it appears (#641). Null → no refresh.
  final ProductsByIdsFetcher? fetchProductsByIds;

  @override
  State<ScanHistoryScreen> createState() => _ScanHistoryScreenState();
}

class _ScanHistoryScreenState extends State<ScanHistoryScreen> {
  List<ScanHistoryEntry>? _entries;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final entries = await ScanHistoryService.recentScans();
    if (!mounted) return;
    // The saved list appears immediately; the server refresh follows.
    setState(() => _entries = entries);

    final fetch = widget.fetchProductsByIds;
    if (fetch == null || entries.isEmpty) return;
    final refreshed = await ScanHistoryService.refresh(fetch);
    if (refreshed == null || !mounted) return;
    setState(() => _entries = refreshed);
  }

  @override
  Widget build(BuildContext context) {
    final entries = _entries;
    final colorScheme = Theme.of(context).colorScheme;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: colorScheme.surface,
        appBar: AppBar(
          // Glossary detail bar (#484): `titleSm` (the spec's `titleMedium`)
          // in onSurface, right-aligned per DD-15.
          centerTitle: false,
          title: Text(
            'היסטוריית סריקה',
            style: AppTypography.titleSm.copyWith(color: colorScheme.onSurface),
          ),
          backgroundColor: colorScheme.surfaceContainer,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
        ),
        body: entries == null
            ? const Center(child: CircularProgressIndicator())
            : entries.isEmpty
                ? const _ScanHistoryEmpty()
                : ListView.separated(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    itemCount: entries.length,
                    separatorBuilder: (_, _) =>
                        const SizedBox(height: AppSpacing.sm),
                    itemBuilder: (_, index) => _ScanHistoryRow(
                      entry: entries[index],
                      status: entries[index].statusFor(widget.userProfile),
                    ),
                  ),
      ),
    );
  }
}

class _ScanHistoryEmpty extends StatelessWidget {
  const _ScanHistoryEmpty();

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
              Icons.history,
              size: 72,
              color: colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: AppSpacing.md),
            Text(
              'אין סריקות עדיין',
              style: AppTypography.h3.copyWith(color: colorScheme.onSurface),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              'מוצרים שתסרוק יופיעו כאן לסקירה מהירה',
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

class _ScanHistoryRow extends StatelessWidget {
  final ScanHistoryEntry entry;

  /// The entry's verdict for the current profile (#641).
  final AllergenStatus status;

  const _ScanHistoryRow({required this.entry, required this.status});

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
            child: entry.imageUrl != null
                ? Image.network(
                    entry.imageUrl!,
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
                  entry.nameHe,
                  style: AppTypography.labelBold.copyWith(
                    color: colorScheme.onSurface,
                  ),
                ),
                if (entry.brandNameHe != null &&
                    entry.brandNameHe!.isNotEmpty)
                  Text(
                    entry.brandNameHe!,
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
              StatusBadge(status: status),
              const SizedBox(height: AppSpacing.xs),
              Text(
                entry.relativeTime(AppServicesScope.of(context).clock.now()),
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
