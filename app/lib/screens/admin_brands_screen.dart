// lib/screens/admin_brands_screen.dart
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../core/app_services_scope.dart';
import '../models/brand.dart';
import '../models/user_profile.dart';
import '../models/user_contribution.dart' show relativeTimeHe;
import '../services/brand_service.dart';
import '../services/profile_service.dart';
import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import '../utils/app_toast.dart';
import '../utils/text_scale.dart';
import '../widgets/admin_brand_form_sheet.dart';
import '../widgets/brand_app_bar.dart';
import 'admin_navigation_drawer.dart';

/// Text-scale-adjusted width (`maxWidth / textScaleOf`) below which the
/// search/stats bento stacks vertically instead of sitting side by side
/// (#454). 300 keeps the side-by-side bento on 360 dp+ phones at 1.0x.
const double _kBentoMinWidth = 300;

/// Text-scale-adjusted width below which a brand row card drops its
/// toggle/edit controls under the brand details (#454). 260 keeps the single
/// row on 360 dp+ phones at 1.0x (360 dp → 272 content width).
const double _kBrandRowInlineMinWidth = 260;

class AdminBrandsScreen extends StatefulWidget {
  final SupabaseClient? client;
  final BrandService? _brandServiceOverride;
  final bool? _isAdminOverride;
  final AdminCheck? _adminCheckOverride;

  /// Called from the admin drawer's logout button after this screen closes
  /// its own drawer.
  final VoidCallback? onLogout;

  /// Called when another admin-drawer row is tapped while this screen is open.
  final ValueChanged<AdminDrawerDestination>? onDestinationSelected;

  /// The admin's profile, shown in the DD-8 brand-bar avatar (#481). Null
  /// renders the person-icon fallback. The avatar is decorative.
  final UserProfile? profile;

  const AdminBrandsScreen({
    super.key,
    required this.client,
    this.onLogout,
    this.onDestinationSelected,
    this.profile,
  })  : _brandServiceOverride = null,
        _isAdminOverride = null,
        _adminCheckOverride = null;

  /// Test-only constructor: injects a pre-built [BrandService] so
  /// unit/widget tests never touch Supabase. Without [adminCheck] the gate is
  /// [isAdmin], applied synchronously on the first frame. With [adminCheck]
  /// the async server-gate path runs (spinner, then admin or denied view) and
  /// [isAdmin] is ignored.
  @visibleForTesting
  const AdminBrandsScreen.testable({
    super.key,
    required BrandService brandService,
    bool isAdmin = true,
    AdminCheck? adminCheck,
    this.onLogout,
    this.onDestinationSelected,
    this.profile,
  })  : client = null,
        _brandServiceOverride = brandService,
        _isAdminOverride = isAdmin,
        _adminCheckOverride = adminCheck;

  @override
  State<AdminBrandsScreen> createState() => _AdminBrandsScreenState();
}

class _AdminBrandsScreenState extends State<AdminBrandsScreen> {
  final TextEditingController _searchController = TextEditingController();

  List<Brand> _brands = [];
  late BrandService _brandService;
  bool _isLoading = false;
  String _searchQuery = '';

  /// The admin gate (TB11 / §5.9): `null` while the server check runs, then
  /// `true` (admin body) or `false` (denied view).
  bool? _isAdmin;

  List<Brand> get _filteredBrands {
    if (_searchQuery.isEmpty) return _brands;
    final q = _searchQuery.toLowerCase();
    return _brands.where((b) => b.name.toLowerCase().contains(q)).toList();
  }

  int get _verifiedCount => _brands.where((b) => b.isVerified).length;

  double get _verifiedFraction =>
      _brands.isEmpty ? 0.0 : _verifiedCount / _brands.length;

  @override
  void initState() {
    super.initState();
    _brandService =
        widget._brandServiceOverride ?? BrandService(widget.client!);
    _searchController.addListener(() {
      setState(() => _searchQuery = _searchController.text);
    });
    final isAdminOverride = widget._isAdminOverride;
    if (widget._adminCheckOverride == null && isAdminOverride != null) {
      _isAdmin = isAdminOverride;
      if (isAdminOverride) _loadBrands();
    } else {
      _checkAdmin(
        widget._adminCheckOverride ?? ProfileService(widget.client!).fetchIsAdmin,
      );
    }
  }

  /// Runs the server admin check on every open (#504) and fails closed. Brands
  /// are fetched only once the gate resolved `true`.
  Future<void> _checkAdmin(AdminCheck check) async {
    final result = await ProfileService.resolveAdminGate(check);
    if (!mounted) return;
    setState(() => _isAdmin = result);
    if (result) _loadBrands();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadBrands() async {
    setState(() => _isLoading = true);
    try {
      final brands = await _brandService.fetchBrands();
      if (!mounted) return;
      setState(() {
        _brands = brands;
        _isLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _isLoading = false);
      AppToast.error(context, 'שגיאה בטעינת המותגים');
    }
  }

  void _onAdminDrawerDestinationSelected(AdminDrawerDestination destination) {
    Navigator.pop(context); // close drawer
    if (destination == AdminDrawerDestination.brandManagement) return;
    widget.onDestinationSelected?.call(destination);
  }

  void _onAdminDrawerLogout() {
    Navigator.pop(context);
    widget.onLogout?.call();
  }

  Future<void> _toggleVerification(Brand brand, bool newValue) async {
    if (brand.id == null) return;
    final index = _brands.indexOf(brand);
    if (index == -1) return;
    setState(() => _brands[index] = brand.copyWith(isVerified: newValue));
    try {
      await _brandService.updateVerification(brand.id!, newValue);
    } catch (_) {
      if (!mounted) return;
      setState(() => _brands[index] = brand);
      AppToast.error(context, 'שגיאה בעדכון סטטוס המותג');
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    // The admin chrome (drawer + the menu button that opens it) is part of the
    // gated layout: built only once the gate resolved `true`, never while the
    // check is pending or after it denied (#504).
    final isAdmin = _isAdmin == true;
    return Scaffold(
      backgroundColor: cs.surface,
      // TB2 / DD-8 (#481): the shared brand bar — "בטוח לאכול", one menu
      // button and the avatar. BrandAppBar shows the menu only when the
      // Scaffold has a drawer, so it stays gated with the drawer below
      // (#504), and it suppresses the AppBar's own drawer buttons. The
      // admin drawer uses the `drawer` slot, so it slides in from the RTL
      // right edge (#480).
      // While the gate is pending or denied there is no drawer to leave by,
      // so a pushed route keeps its back button (review on #561).
      appBar: BrandAppBar(
        profile: widget.profile,
        leading: !isAdmin && Navigator.of(context).canPop()
            ? const BackButton()
            : null,
      ),
      drawer: isAdmin
          ? AdminNavigationDrawer(
              onDestinationSelected: _onAdminDrawerDestinationSelected,
              onLogout: _onAdminDrawerLogout,
              activeDestination: AdminDrawerDestination.brandManagement,
            )
          : null,
      body: switch (_isAdmin) {
        null => Center(child: CircularProgressIndicator(color: cs.primary)),
        true => _buildAuthorisedBody(),
        false => _buildDeniedBody(),
      },
    );
  }

  // ── Admin-gate denied view (TB11 / §5.9) ─────────────────────────────────

  Widget _buildDeniedBody() {
    final cs = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.lock, size: 48, color: cs.outline),
            const SizedBox(height: AppSpacing.md),
            Text(
              'הגישה מוגבלת למנהלים בלבד',
              textAlign: TextAlign.center,
              style:
                  AppTypography.bodyMd.copyWith(color: cs.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }

  // ── Main authorised body ──────────────────────────────────────────────────

  Widget _buildAuthorisedBody() {
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.margin,
        vertical: AppSpacing.lg,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildPageHeader(),
          const SizedBox(height: AppSpacing.xl),
          _buildBentoRow(),
          const SizedBox(height: AppSpacing.xl),
          _buildBrandList(),
          const SizedBox(height: AppSpacing.xl),
          _buildAddBrandButton(),
        ],
      ),
    );
  }

  // ── Page-header block (TB1 / TB3, §4.1) ───────────────────────────────────

  Widget _buildPageHeader() {
    // §4.1 (#563): RTL start = the right content margin.
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'ניהול מותגים מאושרים',
          style: AppTypography.h1.copyWith(color: cs.primary),
          textAlign: TextAlign.start,
        ),
        const SizedBox(height: AppSpacing.unit),
        Text(
          'עדכן ואמת מותגים במאגר הנתונים של הקליניקה',
          style:
              AppTypography.bodyMd.copyWith(color: cs.onSurfaceVariant),
          textAlign: TextAlign.start,
        ),
      ],
    );
  }

  // ── Search + Stats bento (TB4 / TB5) ──────────────────────────────────────

  Widget _buildBentoRow() {
    // RTL: the first Row child renders on the visual right. Per spec §4 / TB4
    // the layout is [Search (col-span-2) | Stats (col-span-1)] in reading
    // order, i.e. Search on the right, Stats on the left.
    // Below a text-scale-adjusted width the cards stack instead, so large
    // text can't overflow the narrow 1/3-width stats card (#454).
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth / textScaleOf(context) < _kBentoMinWidth) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildSearchCard(),
              const SizedBox(height: AppSpacing.md),
              _buildStatsCard(),
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Search card — col-span-2 (wider, on the right in RTL reading order)
            Expanded(
              flex: 2,
              child: _buildSearchCard(),
            ),
            const SizedBox(width: AppSpacing.md),
            // Stats card — col-span-1 (narrower, on the left)
            Expanded(
              flex: 1,
              child: _buildStatsCard(),
            ),
          ],
        );
      },
    );
  }

  BoxDecoration _bentoCardDecoration(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return BoxDecoration(
      color: cs.surfaceContainerLowest,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: cs.surfaceContainer),
      boxShadow: const [
        BoxShadow(
          color: Color(0x0D000000), // rgba(0,0,0,0.05)
          blurRadius: 8,
          offset: Offset(0, 2),
        ),
      ],
    );
  }

  Widget _buildSearchCard() {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: _bentoCardDecoration(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            'חיפוש מותג',
            style: AppTypography.labelBold
                .copyWith(color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: AppSpacing.sm),
          TextField(
            controller: _searchController,
            textAlign: TextAlign.right,
            style:
                AppTypography.bodyMd.copyWith(color: cs.onSurface),
            decoration: InputDecoration(
              hintText: 'הקלד שם מותג…',
              hintStyle: AppTypography.bodyMd
                  .copyWith(color: cs.onSurfaceVariant),
              suffixIcon: Icon(Icons.search, color: cs.outline),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide:
                    BorderSide(color: cs.outline),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide:
                    BorderSide(color: cs.primary),
              ),
              contentPadding: const EdgeInsetsDirectional.fromSTEB(
                  AppSpacing.md, AppSpacing.sm, AppSpacing.sm, AppSpacing.sm),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatsCard() {
    final cs = Theme.of(context).colorScheme;
    final total = _brands.length;
    final fraction = _verifiedFraction;

    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: _bentoCardDecoration(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Text(
                  'מותגים רשומים',
                  style: AppTypography.labelSm
                      .copyWith(color: cs.onSurfaceVariant),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Text(
                _isLoading ? '—' : '$total',
                style: AppTypography.h3.copyWith(color: cs.primary),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          ClipRRect(
            borderRadius: BorderRadius.circular(9999),
            child: LinearProgressIndicator(
              value: fraction,
              minHeight: 6,
              backgroundColor: cs.surfaceContainerHighest,
              valueColor:
                  AlwaysStoppedAnimation<Color>(cs.primary),
            ),
          ),
        ],
      ),
    );
  }

  // ── Brand list (TB6 / TB7 / TB8) ──────────────────────────────────────────

  Widget _buildBrandList() {
    final cs = Theme.of(context).colorScheme;
    if (_isLoading) {
      return Center(
        child: CircularProgressIndicator(color: cs.primary),
      );
    }
    final filtered = _filteredBrands;
    if (_brands.isEmpty) return const _BrandsEmptyState();
    if (filtered.isEmpty) {
      // Search active but no results
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.xl),
          child: Text(
            'לא נמצאו מותגים עבור «$_searchQuery»',
            style:
                AppTypography.bodyMd.copyWith(color: cs.onSurfaceVariant),
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    return Column(
      children: [
        for (final brand in filtered) ...[
          _BrandRowCard(
            brand: brand,
            onToggle: (v) => _toggleVerification(brand, v),
            onEdit: () {
              showBrandFormSheet(
                context,
                brand: brand,
                brandService: _brandService,
              ).then((changed) {
                if (changed) _loadBrands();
              });
            },
          ),
          const SizedBox(height: AppSpacing.md),
        ],
      ],
    );
  }

  // ── Add-brand button (TB10) ────────────────────────────────────────────────

  Widget _buildAddBrandButton() {
    final cs = Theme.of(context).colorScheme;
    // TB10 / §4.6: right-aligned, i.e. the RTL start (#481).
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: FilledButton.icon(
        onPressed: () {
          showBrandFormSheet(context, brandService: _brandService)
              .then((changed) {
            if (changed) _loadBrands();
          });
        },
        style: FilledButton.styleFrom(
          backgroundColor: cs.primary,
          foregroundColor: cs.onPrimary,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.lg,
            // 12 pt vertical (py-12 per §4.6); no single token, compose 8 + 4.
            vertical: AppSpacing.sm + AppSpacing.xs,
          ),
          textStyle: AppTypography.labelBold,
        ),
        icon: const Icon(Icons.add, size: 24),
        label: const Text('הוספת מותג חדש'),
      ),
    );
  }
}

// ── Brand row card (stateless) ────────────────────────────────────────────────

class _BrandRowCard extends StatelessWidget {
  final Brand brand;
  final ValueChanged<bool> onToggle;
  final VoidCallback onEdit;

  const _BrandRowCard({
    required this.brand,
    required this.onToggle,
    required this.onEdit,
  });

  String _metadataLine(DateTime now) {
    if (!brand.isVerified) return 'ממתין לבדיקת רכיבים';
    if (brand.lastUpdated == null) return 'מאומת';
    return 'עדכון אחרון: ${relativeTimeHe(brand.lastUpdated!, now)}';
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(
        color: cs.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: cs.surfaceContainer),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0D000000),
            blurRadius: 8,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        // Single row at normal sizes; below a text-scale-adjusted width the
        // toggle/edit controls drop under the brand details so large text
        // can't overflow the row (#454).
        child: LayoutBuilder(
          builder: (context, constraints) {
            final controls = <Widget>[
              // Right side: toggle + edit (RTL: physically on the left)
              // Merged so the Switch is announced with its label.
              MergeSemantics(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'סטטוס אימות',
                      style: AppTypography.labelSm
                          .copyWith(color: cs.outline),
                    ),
                    Switch(
                      value: brand.isVerified,
                      onChanged: onToggle,
                      activeThumbColor: cs.primary,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              IconButton(
                tooltip: 'עריכת מותג',
                icon: const Icon(Icons.edit),
                color: cs.outline,
                onPressed: onEdit,
              ),
            ];
            final details = <Widget>[
              // Left side: name + metadata (RTL: physically on the right,
              // leading). Expanded + CrossAxisAlignment.end keeps the text
              // next to the thumbnail, where the former Spacer put it.
              Expanded(child: _buildDetails(context, cs)),
              const SizedBox(width: AppSpacing.md),
              // Thumbnail (56×56, initial-letter chip when no logo)
              _BrandThumbnail(brand: brand),
            ];
            if (constraints.maxWidth / textScaleOf(context) >=
                _kBrandRowInlineMinWidth) {
              return Row(children: [...controls, ...details]);
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(children: details),
                const SizedBox(height: AppSpacing.sm),
                Row(children: controls),
              ],
            );
          },
        ),
      ),
    );
  }

  /// Brand name + metadata line, end-aligned next to the thumbnail.
  Widget _buildDetails(BuildContext context, ColorScheme cs) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          brand.name,
          style: AppTypography.h3
              .copyWith(color: cs.onSurface),
          textAlign: TextAlign.right,
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          _metadataLine(AppServicesScope.of(context).clock.now()),
          style: AppTypography.labelSm
              .copyWith(color: cs.onSurfaceVariant),
          textAlign: TextAlign.right,
        ),
      ],
    );
  }
}

// ── Brand thumbnail (56 pt, initial-letter fallback) ─────────────────────────

class _BrandThumbnail extends StatelessWidget {
  final Brand brand;

  const _BrandThumbnail({required this.brand});

  String get _initial => brand.name.isNotEmpty ? brand.name[0] : '?';

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      width: 56,
      height: 56,
      decoration: BoxDecoration(
        color: cs.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: cs.surfaceContainer),
      ),
      clipBehavior: Clip.antiAlias,
      child: brand.logoUrl != null
          ? Image.network(
              brand.logoUrl!,
              fit: BoxFit.contain,
              errorBuilder: (context, error, stack) =>
                  _InitialChip(initial: _initial),
            )
          : _InitialChip(initial: _initial),
    );
  }
}

class _InitialChip extends StatelessWidget {
  final String initial;

  const _InitialChip({required this.initial});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 56,
      height: 56,
      decoration: BoxDecoration(
        color: context.colors.primaryTint,
      ),
      alignment: Alignment.center,
      child: Text(
        initial,
        style: AppTypography.brandInitial.copyWith(
          color: Theme.of(context).colorScheme.primary,
        ),
      ),
    );
  }
}

// ── Empty state (§5.3) ────────────────────────────────────────────────────────

class _BrandsEmptyState extends StatelessWidget {
  const _BrandsEmptyState();

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.branding_watermark, size: 48, color: cs.outline),
            const SizedBox(height: AppSpacing.md),
            Text(
              'אין מותגים רשומים',
              textAlign: TextAlign.center,
              style: AppTypography.h3.copyWith(color: cs.onSurface),
            ),
            const SizedBox(height: AppSpacing.sm),
            Text(
              'הוסף מותג חדש כדי להתחיל',
              textAlign: TextAlign.center,
              style: AppTypography.bodyMd
                  .copyWith(color: cs.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}
