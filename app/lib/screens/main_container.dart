import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../core/app_services_scope.dart';
import '../models/add_product_origin.dart';
import '../models/allergen.dart';
import '../models/allergen_catalog_status.dart';
import '../models/recent_scan.dart';
import '../models/scan_history_entry.dart';
import '../models/user_profile.dart';
import '../services/account_auth.dart';
import '../services/auth_service.dart';
import '../services/brand_service.dart';
import '../services/scan_history_service.dart';
import '../services/product_service.dart';
import 'home_screen.dart';
import 'search_scan_screen.dart';
import '../services/community_review_controller.dart';
import 'community_screen.dart';
import 'settings_screen.dart';
import 'favorites_screen.dart';
import 'admin_brands_screen.dart';
import 'admin_destination_screen.dart';
import 'contact_screen.dart';
import 'drawer_user_screen.dart';
import 'admin_navigation_drawer.dart';
import 'scan_history_screen.dart';
import 'saved_products_screen.dart';
import 'my_reviews_screen.dart';
import 'ai_feedback_screen.dart';
import 'help_center_screen.dart';
import 'about_screen.dart';
import '../utils/app_dialogs.dart';
import '../utils/app_toast.dart';
import '../widgets/bottom_nav_bar.dart';
import '../widgets/brand_app_bar.dart';
import 'add_product_screen.dart';

class MainContainer extends StatefulWidget {
  final UserProfile userProfile;
  final List<Allergen> allergens;
  final ValueChanged<UserProfile> onProfileUpdated;

  /// The account behind Settings' account card and every logout entry point
  /// (#647). Null → `AuthService(Supabase.instance.client)` when Supabase is
  /// initialised, else none (widget tests without Supabase).
  final AccountAuth? account;

  /// Current appearance preference + change callback, forwarded to the
  /// settings appearance picker (issue #168). Optional so widget tests that
  /// mount [MainContainer] directly don't have to wire theming.
  final ThemeMode themeMode;
  final ValueChanged<ThemeMode>? onThemeModeChanged;

  /// Loads the catalog brand names the add-product wizard's step-1 dropdown
  /// lists (add-product-step-1-barcode.md §6, #505). Injected for tests; null
  /// uses [BrandService.fetchBrandNames] on the Supabase client. A failed load
  /// (or no Supabase, as in widget tests) gives the wizard an empty list.
  final Future<List<String>> Function()? loadBrandNames;

  /// Fetches the newest product data for scan history (#641). Injected for
  /// tests; null uses [ProductService.getByIds] on the Supabase client when
  /// Supabase is initialised, else history is not refreshed (widget tests,
  /// goldens).
  final ProductsByIdsFetcher? fetchProductsByIds;

  /// Status of [allergens] from `AppShell`'s `AllergenCatalog` (#692).
  final AllergenCatalogStatus allergenCatalogStatus;

  /// Reloads the catalog; Home's and the wizard's "נסה שוב". Null hides those
  /// buttons (#692).
  final VoidCallback? onRetryAllergens;

  /// Registered on the live [MainContainer] so terminal screens pushed above
  /// it can return to a specific bottom-nav tab via [switchToTab].
  ///
  /// Tracking: this is a process-global singleton; mounting two
  /// [MainContainer]s in the same widget tree (e.g. a future split-view, or
  /// running widget tests in parallel) would assert "GlobalKey already in
  /// tree". The canonical Flutter idiom is an `InheritedNotifier` that
  /// exposes `switchToTab(int)` to descendants; pushed routes can't reach an
  /// ancestor `InheritedWidget` of [MainContainer] (they hang off the root
  /// Navigator, not below [MainContainer] in the element tree) so any
  /// migration would need to lift the notifier above the root `Navigator` —
  /// non-trivial, and worth doing once a third or fourth caller depends on
  /// this helper.
  static final GlobalKey<MainContainerState> rootKey =
      GlobalKey<MainContainerState>();

  const MainContainer({
    super.key,
    required this.userProfile,
    required this.allergens,
    required this.onProfileUpdated,
    this.account,
    this.themeMode = ThemeMode.system,
    this.onThemeModeChanged,
    this.loadBrandNames,
    this.fetchProductsByIds,
    this.allergenCatalogStatus = AllergenCatalogStatus.ready,
    this.onRetryAllergens,
  });

  @override
  State<MainContainer> createState() => MainContainerState();

  /// Pops every route pushed above the [MainContainer] root, then selects
  /// [tabIndex] on the bottom nav. Safe no-op when no live [MainContainer]
  /// is mounted (e.g. widget tests that render a terminal screen in
  /// isolation).
  static void switchToTab(BuildContext context, int tabIndex) {
    Navigator.of(context).popUntil((route) => route.isFirst);
    rootKey.currentState?.setActiveTab(tabIndex);
  }
}

class MainContainerState extends State<MainContainer> {
  int _currentIndex = 0;

  /// Currently-selected bottom-nav tab index. Exposed publicly so terminal
  /// screens (and their tests) can assert which tab the helper landed on
  /// after a pop.
  int get currentIndex => _currentIndex;

  /// Runtime app version (e.g. "v1.0.0"), shown in the drawer footer
  /// (nav-drawer-admin.md §7.2 / nav-drawer-user.md §4.4). Null until
  /// [PackageInfo.fromPlatform] resolves; the drawer omits the version row
  /// while null.
  String? _appVersion;

  /// The admin drawer row to render with the active style (nav-drawer-admin.md
  /// §5.4 — "the row matching the admin's current screen"). Drives the root
  /// scaffold's [AdminNavigationDrawer.activeDestination]. Defaults to
  /// [AdminDrawerDestination.dashboard] ("pre-selected when the drawer is first
  /// opened from the admin home"); updated as Tier-3 admin screens are pushed
  /// and reset back to dashboard once the admin pops back to the home scaffold.
  AdminDrawerDestination _activeAdminDestination =
      AdminDrawerDestination.dashboard;

  /// The user drawer row to render with the active style (nav-drawer-user.md
  /// §5.3 / DU6): the last-visited drawer destination (#494). Null until the
  /// user opens a Tier-3 user destination (a drawer row, or the brand-bar
  /// avatar → Settings & Profile). Kept after that route is popped, so the
  /// reopened drawer highlights it; replaced by the next destination visited;
  /// cleared when the user switches to another bottom-nav tab. In memory only:
  /// an app restart or a logout starts with no active row.
  DrawerDestination? _activeUserDestination;

  /// The user drawer's currently-active destination. Exposed publicly so tests
  /// can assert the live destination tracking without reaching into the drawer's
  /// render tree (mirrors [activeAdminDestination]).
  DrawerDestination? get activeUserDestination => _activeUserDestination;

  /// The admin drawer's currently-active destination. Exposed publicly so tests
  /// can assert the live destination tracking without reaching into the drawer's
  /// render tree (mirrors [currentIndex]).
  AdminDrawerDestination get activeAdminDestination => _activeAdminDestination;

  /// Persisted recent scans, loaded from [ScanHistoryService]. `null` until the
  /// first load resolves — while null the home feed shows its loading state;
  /// once loaded, an empty list renders the no-scans empty state. Spec ref:
  /// `home-dashboard.md §5`.
  List<ScanHistoryEntry>? _scanHistory;

  /// Source of the scan-history refresh (#641): [MainContainer.fetchProductsByIds]
  /// or the live [ProductService]; null (no refresh) without Supabase.
  late final ProductsByIdsFetcher? _fetchProductsByIds =
      widget.fetchProductsByIds ?? _liveProductsByIds();

  /// `Supabase.instance` asserts when uninitialised (widget tests, goldens),
  /// so guard the access like [_reviewController].
  static ProductsByIdsFetcher? _liveProductsByIds() {
    try {
      return ProductService(Supabase.instance.client).getByIds;
    } catch (_) {
      return null;
    }
  }

  /// Live peer-review data source for the Community tab (issue #54). Null when
  /// Supabase hasn't been initialised (e.g. widget tests that pump
  /// [MainContainer] without bootstrapping Supabase) — the Community screen
  /// then falls back to its own debug-stub / empty queue.
  CommunityReviewController? _reviewController;

  /// The account for Settings and the shared logout (#647).
  late final AccountAuth? _account = widget.account ?? _defaultAccount();

  /// `Supabase.instance` asserts when uninitialised (debug/test builds), so
  /// guard the access the same way as [_reviewController].
  static AccountAuth? _defaultAccount() {
    try {
      return AuthService(Supabase.instance.client);
    } catch (_) {
      return null;
    }
  }

  /// Live community stat-card counts (issue #263). Null while the first load is
  /// in flight (drives the Community tab's loading `--`); [_communityStatsError]
  /// flips to true on a failed load (drives the `?` error glyph).
  int? _verifiedCount;
  int? _addedCount;
  bool _communityStatsLoading = true;
  bool _communityStatsError = false;

  /// Catalog brand names for the add-product wizard (#505). Loaded in
  /// [initState] so opening the wizard does not wait on the network, and
  /// reloaded each time the wizard closes so a brand added there is listed
  /// the next time.
  late Future<List<String>> _brandNames;

  /// How long opening the add-product wizard waits for one brand load before
  /// it gives up and opens with an empty list (PR #622 review: offline, the
  /// open must not hang on the network).
  @visibleForTesting
  static const brandLoadTimeout = Duration(seconds: 3);

  /// True from an add-product tap until the wizard it opened closes (PR #622
  /// review). A second tap while the brand load is in flight is ignored, so
  /// it cannot stack a second wizard, and the Community button is disabled
  /// meanwhile, which is the feedback that the tap registered.
  bool _openingAddProduct = false;

  /// [MainContainer.allergens], republished for the routes this container
  /// pushes: Settings & Profile, saved products and the add-product wizard
  /// (#692). Those routes hang off the root `Navigator`, not below
  /// [MainContainer], so they do not rebuild when `AppShell` passes a new
  /// list; each reads this notifier instead, so a catalog that loads while
  /// one is open reaches it without a restart.
  late final ValueNotifier<List<Allergen>> _liveAllergens;

  /// [MainContainer.userProfile]'s admin flag, republished for the pushed
  /// Settings route (#673), like [_liveAllergens]: a sign-in or sign-out made
  /// there shows or hides its "נהל מותגים" row without reopening it.
  late final ValueNotifier<bool> _liveIsAdmin;

  @override
  void initState() {
    super.initState();
    _liveAllergens = ValueNotifier<List<Allergen>>(widget.allergens);
    _liveIsAdmin = ValueNotifier<bool>(widget.userProfile.isAdmin);
    _loadAppVersion(); // needed for both admin drawer footer and user drawer footer (DU10)
    _loadThenRefreshScanHistory();
    _brandNames = _loadBrandNames();
    // `Supabase.instance` asserts when uninitialised (debug/test builds), so
    // guard the access — widget tests pump [MainContainer] without
    // bootstrapping Supabase and must not crash.
    try {
      _reviewController =
          CommunityReviewController(Supabase.instance.client);
    } catch (_) {
      _reviewController = null;
    }
    // Load live community stats when a controller is available; without one
    // (no Supabase, e.g. widget tests) leave the cards in a settled empty
    // state rather than a perpetual loading dash.
    if (_reviewController != null) {
      _loadCommunityStats();
    } else {
      _communityStatsLoading = false;
    }
  }

  Future<void> _loadCommunityStats() async {
    final controller = _reviewController;
    if (controller == null) return;
    try {
      final stats = await controller.fetchStats();
      if (!mounted) return;
      setState(() {
        _verifiedCount = stats.verified;
        _addedCount = stats.added;
        _communityStatsLoading = false;
        _communityStatsError = false;
      });
    } catch (e) {
      debugPrint('community stats load failed: $e');
      if (!mounted) return;
      setState(() {
        _communityStatsLoading = false;
        _communityStatsError = true;
      });
    }
  }

  Future<List<String>> _loadBrandNames() async {
    try {
      final load = widget.loadBrandNames ??
          BrandService(Supabase.instance.client).fetchBrandNames;
      return await load();
    } catch (e) {
      // `Supabase.instance` asserts when uninitialised (widget tests); a
      // network or RLS error lands here too. The wizard still opens, with
      // only the "add a new brand" entry.
      debugPrint('brand names load failed: $e');
      return const [];
    }
  }

  Future<void> _loadScanHistory() async {
    final history = await ScanHistoryService.recentScans();
    if (!mounted) return;
    setState(() => _scanHistory = history);
  }

  /// Refreshes every history entry from the server in one request (#641).
  /// Offline (`refresh` returns null) the loaded entries stay as they are.
  Future<void> _refreshScanHistory() async {
    final fetch = _fetchProductsByIds;
    if (fetch == null) return;
    final refreshed = await ScanHistoryService.refresh(fetch);
    if (refreshed == null || !mounted) return;
    setState(() => _scanHistory = refreshed);
  }

  /// First load: local history, then one server refresh. Awaited in order so
  /// a slow local read cannot overwrite refreshed data. Tab switches keep
  /// calling the local-only [_loadScanHistory] (no request per tab switch).
  Future<void> _loadThenRefreshScanHistory() async {
    await _loadScanHistory();
    await _refreshScanHistory();
  }

  /// The home "פעילות אחרונה" feed: the most recent few scans mapped to the
  /// screen's [RecentActivity] view model. `null` while history is still
  /// loading (drives the home loading state).
  List<RecentActivity>? get _recentActivity {
    final history = _scanHistory;
    if (history == null) return null;
    final now = AppServicesScope.of(context).clock.now();
    return history
        .take(_homeFeedLimit)
        .map((e) => RecentActivity(
              name: e.nameHe,
              brand: e.brandNameHe ?? '',
              imageUrl: e.imageUrl,
              time: e.relativeTime(now),
              status: e.statusFor(widget.userProfile),
            ))
        .toList();
  }

  /// How many recent scans the home dashboard feed shows (the full list lives
  /// in ScanHistoryScreen).
  static const _homeFeedLimit = 5;

  /// The Scan tab's "נסרק לאחרונה" row: the single most recently scanned
  /// product mapped to the screen's [RecentScan] view model. `null` while
  /// history is still loading; an empty list renders the §7.4 empty-state
  /// (issue #322). Spec ref: `search-scan.md §13/§52`.
  List<RecentScan>? get _recentScans {
    final history = _scanHistory;
    if (history == null) return null;
    final now = AppServicesScope.of(context).clock.now();
    return history
        .take(1)
        .map((e) => RecentScan(
              name: e.nameHe,
              brand: e.brandNameHe ?? '',
              time: e.relativeTime(now),
              status: e.statusFor(widget.userProfile),
            ))
        .toList();
  }

  @override
  void didUpdateWidget(MainContainer oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Fetch lazily only on the non-admin → admin transition edge (e.g. a
    // future privilege-elevation flow). Gating on the edge — not the steady
    // state — avoids a duplicate concurrent PackageInfo round-trip if another
    // rebuild lands while the first fetch is still inflight.
    if (!oldWidget.userProfile.isAdmin &&
        widget.userProfile.isAdmin &&
        _appVersion == null) {
      _loadAppVersion();
    }
    // Publish after the frame: pushed routes are not below MainContainer, so
    // marking them dirty during its build would assert (#692).
    if (!identical(oldWidget.allergens, widget.allergens)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _liveAllergens.value = widget.allergens;
      });
    }
    if (oldWidget.userProfile.isAdmin != widget.userProfile.isAdmin) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _liveIsAdmin.value = widget.userProfile.isAdmin;
      });
    }
  }

  @override
  void dispose() {
    _liveAllergens.dispose();
    _liveIsAdmin.dispose();
    super.dispose();
  }

  Future<void> _loadAppVersion() async {
    final info = await PackageInfo.fromPlatform();
    if (!mounted) return;
    setState(() => _appVersion = 'v${info.version}');
  }

  void _onNavIndexChanged(int index) {
    setState(() {
      // nav-drawer-user.md §5.3 (#494): another tab replaces the last-visited
      // drawer destination, so no drawer row stays active. Re-selecting the
      // current tab keeps it. Compare before reassigning _currentIndex.
      if (index != _currentIndex) _activeUserDestination = null;
      _currentIndex = index;
    });
    // Returning to the home or scan tab may surface scans recorded while
    // another tab was active (e.g. opening a product from search); refresh the
    // feed that both tabs read from.
    if (index == 0 || index == 1) _loadScanHistory();
  }

  /// Public entry point used by [MainContainer.switchToTab] to land terminal
  /// screens on a specific tab once their route is popped.
  void setActiveTab(int index) => _onNavIndexChanged(index);

  void _onDrawerDestinationSelected(DrawerDestination destination) {
    Navigator.pop(context); // close drawer first
    _pushUserDestination(destination);
  }

  /// Brand-bar avatar (home-dashboard §2): opens Settings & Profile, the same
  /// screen as the drawer's פרופיל row (DD-11).
  void _openProfile() => _pushUserDestination(DrawerDestination.profile);

  /// Pushes a Tier-3 user [destination] and records it as the last-visited
  /// drawer destination (nav-drawer-user.md §5.3, #494). Shared by the user
  /// drawer rows and the app-bar avatar. The record outlives the route:
  /// popping it back to the tab keeps the drawer row highlighted.
  void _pushUserDestination(DrawerDestination destination) {
    setState(() => _activeUserDestination = destination);
    final Widget screen;
    switch (destination) {
      case DrawerDestination.profile:
        // Every argument but the catalog and the admin flag is read now, so a
        // rebuild of the route keeps the values it was opened with; those two
        // follow [_liveAllergens] (#692) and [_liveIsAdmin] (#673).
        final profile = widget.userProfile;
        final onProfileUpdated = widget.onProfileUpdated;
        final navIndex = _currentIndex;
        final themeMode = widget.themeMode;
        final onThemeModeChanged = widget.onThemeModeChanged;
        screen = ListenableBuilder(
          listenable: Listenable.merge([_liveAllergens, _liveIsAdmin]),
          builder: (_, _) => SettingsScreen(
            userProfile: profile,
            allergens: _liveAllergens.value,
            onProfileUpdated: onProfileUpdated,
            currentNavIndex: navIndex,
            onNavIndexChanged: _onNavIndexChanged,
            onContactTap: _showContactSheet,
            onAdminBrandsTap: _navigateToAdminBrands,
            themeMode: themeMode,
            onThemeModeChanged: onThemeModeChanged,
            account: _account,
            isAdmin: _liveIsAdmin.value,
          ),
        );
      case DrawerDestination.scanHistory:
        screen = ScanHistoryScreen(
          userProfile: widget.userProfile,
          fetchProductsByIds: _fetchProductsByIds,
        );
      case DrawerDestination.savedProducts:
        final profile = widget.userProfile;
        screen = ValueListenableBuilder<List<Allergen>>(
          valueListenable: _liveAllergens,
          builder: (_, allergens, _) => SavedProductsScreen(
            userProfile: profile,
            allergens: allergens,
          ),
        );
      case DrawerDestination.myReviews:
        screen = const MyReviewsScreen();
      case DrawerDestination.helpCenter:
        screen = HelpCenterScreen(
          onContactTap: () {
            Navigator.pop(context);
            _showContactSheet();
          },
          onReportIssueTap: () {
            Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const AiFeedbackScreen()),
            );
          },
        );
      case DrawerDestination.about:
        screen = const AboutScreen();
    }
    Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
  }

  void _showContactSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (context) => DraggableScrollableSheet(
        initialChildSize: 0.9,
        minChildSize: 0.5,
        maxChildSize: 0.95,
        builder: (context, scrollController) => Container(
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surfaceContainerLow,
            borderRadius:
                const BorderRadius.vertical(top: Radius.circular(20)),
          ),
          child: ContactScreen(
            onNavTap: (index) {
              Navigator.pop(context);
              _onNavIndexChanged(index);
            },
          ),
        ),
      ),
    );
  }

  /// Drawer selection handler used by the root admin scaffold (MainContainer's
  /// own drawer). Closes the drawer, then routes to the chosen destination.
  void _onAdminDestinationSelected(AdminDrawerDestination destination) {
    Navigator.pop(context); // close drawer
    _navigateToAdminDestination(destination);
  }

  /// Drawer selection handler shared by the *pushed* admin destination screens.
  /// The pushed screen has already closed its own drawer (its drawer belongs to
  /// that screen's `Scaffold`, not to MainContainer's), so we only pop the
  /// screen route itself before pushing the next destination. This keeps the
  /// back stack flat (one admin screen at a time) instead of growing it on
  /// every cross-navigation.
  void _onPushedAdminDestinationSelected(AdminDrawerDestination destination) {
    Navigator.pop(context); // pop the current admin destination screen
    _navigateToAdminDestination(destination);
  }

  /// Central admin-drawer router (nav-drawer-admin.md §5.2). Every row pushes
  /// its destination onto the navigator stack and records it as the live
  /// [_activeAdminDestination] so the root drawer highlights the current screen
  /// (§5.4).
  void _navigateToAdminDestination(AdminDrawerDestination destination) {
    setState(() => _activeAdminDestination = destination);
    final Widget screen;
    final adminName = widget.userProfile.displayName;
    switch (destination) {
      case AdminDrawerDestination.brandManagement:
        _navigateToAdminBrands();
        return;
      case AdminDrawerDestination.dashboard:
        screen = AdminDashboardScreen(
          adminName: adminName,
          onDestinationSelected: _onPushedAdminDestinationSelected,
          onLogout: _onAdminScreenLogout,
        );
      case AdminDrawerDestination.reports:
        screen = ReportsScreen(
          adminName: adminName,
          onDestinationSelected: _onPushedAdminDestinationSelected,
          onLogout: _onAdminScreenLogout,
        );
      case AdminDrawerDestination.systemSettings:
        screen = SystemSettingsScreen(
          adminName: adminName,
          onDestinationSelected: _onPushedAdminDestinationSelected,
          onLogout: _onAdminScreenLogout,
        );
      case AdminDrawerDestination.productScans:
        screen = ProductScansScreen(
          adminName: adminName,
          onDestinationSelected: _onPushedAdminDestinationSelected,
          onLogout: _onAdminScreenLogout,
        );
      case AdminDrawerDestination.communityManagement:
        screen = CommunityManagementScreen(
          adminName: adminName,
          onDestinationSelected: _onPushedAdminDestinationSelected,
          onLogout: _onAdminScreenLogout,
        );
    }
    Navigator.push(context, MaterialPageRoute(builder: (_) => screen))
        .then((_) => _resetActiveAdminDestination());
  }

  /// Restores the root drawer's active row to the admin home default once a
  /// pushed Tier-3 screen is popped (nav-drawer-admin.md §5.4 — dashboard is
  /// pre-selected at the admin home). A pushed screen owns its own drawer with
  /// its own active row; the root scaffold reflects "home" again on return.
  void _resetActiveAdminDestination() {
    if (!mounted ||
        _activeAdminDestination == AdminDrawerDestination.dashboard) {
      return;
    }
    setState(() => _activeAdminDestination = AdminDrawerDestination.dashboard);
  }

  /// Logout from a pushed Tier-3 admin screen: the screen has already closed
  /// its own drawer; pop it back to MainContainer, then surface the standard
  /// logout confirmation. Mirrors [_onAdminBrandsLogout].
  void _onAdminScreenLogout() {
    Navigator.pop(context);
    _showLogoutDialog();
  }

  /// [load], or an empty list once [brandLoadTimeout] passes without an
  /// answer. [_loadBrandNames] already turns an error into an empty list.
  Future<List<String>> _brandNamesWithin(Future<List<String>> load) =>
      load.timeout(brandLoadTimeout, onTimeout: () => const []);

  /// Opens the add-product wizard. Both entry points (Community "הוספת מוצר
  /// חדש", Scan not-found "הוספת המוצר", #643) share this method so they open
  /// the same wizard with the same inputs; [origin] picks the tab the flow
  /// returns to and [initialBarcode] fills the step-1 field. The future
  /// completes when the wizard route closes, so the Scan tab can stay busy
  /// until then.
  Future<void> _navigateToAddProduct({
    String? initialBarcode,
    AddProductOrigin origin = AddProductOrigin.community,
  }) async {
    if (_openingAddProduct) return;
    setState(() => _openingAddProduct = true);
    try {
      var brands = await _brandNamesWithin(_brandNames);
      // An empty list means the startup load failed or timed out (or the
      // catalog was empty then): try once more before opening the wizard.
      if (brands.isEmpty) {
        brands = await _brandNamesWithin(_brandNames = _loadBrandNames());
      }
      if (!mounted) return;
      // Read now so a rebuild of the route keeps the values it was opened
      // with; the catalog follows [_liveAllergens] (#692).
      final profile = widget.userProfile;
      final onRetryCatalog = widget.onRetryAllergens;
      await Navigator.push<void>(
        context,
        MaterialPageRoute(
          builder: (_) => ValueListenableBuilder<List<Allergen>>(
            valueListenable: _liveAllergens,
            builder: (_, allergens, _) => AddProductWizard(
              allergens: allergens,
              brands: brands,
              profile: profile,
              initialBarcode: initialBarcode,
              origin: origin,
              onRetryCatalog: onRetryCatalog,
              onReturnToCommunity: () {
                Navigator.pop(context);
                _onNavIndexChanged(origin.tabIndex);
              },
            ),
          ),
        ),
      );
      // A brand added in the wizard is listed the next time it opens.
      if (mounted) _brandNames = _loadBrandNames();
    } finally {
      if (mounted) setState(() => _openingAddProduct = false);
    }
  }

  void _navigateToAdminBrands() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => AdminBrandsScreen(
          client: Supabase.instance.client,
          profile: widget.userProfile,
          onLogout: _onAdminBrandsLogout,
          onDestinationSelected: _onPushedAdminDestinationSelected,
        ),
      ),
    ).then((_) => _resetActiveAdminDestination());
  }

  void _onAdminBrandsLogout() {
    // AdminBrandsScreen already closed its drawer; pop it back to
    // MainContainer and then surface the standard logout confirmation.
    Navigator.pop(context);
    _showLogoutDialog();
  }

  void _handleLogout() {
    Navigator.pop(context); // close drawer first
    _showLogoutDialog();
  }

  /// D-2 for every MainContainer logout entry point (user and admin drawers,
  /// pushed admin screens, admin brands); the body follows [_account] (#674).
  void _showLogoutDialog() => showLogoutDialog(
        context,
        keepsProfile: logoutKeepsProfile(_account),
        onConfirmed: _onLogoutConfirmed,
      );

  /// The one logout rule for the user drawer and the admin screens (#647,
  /// settings-profile §5.6): a signed-in account signs out to a guest and
  /// keeps the local profile; a guest clears the local profile as before.
  Future<void> _onLogoutConfirmed() async {
    final outcome = await performLogout(
      account: _account,
      clearLocalProfile: () => widget.onProfileUpdated(const UserProfile()),
    );
    if (outcome == LogoutOutcome.signedOut && mounted) {
      AppToast.success(context, 'התנתקת מהחשבון. הפרופיל נשמר במכשיר.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: BrandAppBar(
          profile: widget.userProfile,
          onProfilePressed: _openProfile,
        ),
        // Both variants use the `drawer` slot, so under RTL each slides in
        // from the right edge (nav-drawer-user.md §2, nav-drawer-admin.md
        // §1, #480). An admin never sees the user drawer.
        drawer: widget.userProfile.isAdmin
            ? AdminNavigationDrawer(
                adminName: widget.userProfile.displayName,
                onDestinationSelected: _onAdminDestinationSelected,
                onLogout: _handleLogout,
                // Reflects the admin's current screen (nav-drawer-admin.md
                // §5.4). Defaults to dashboard ("pre-selected when first opened
                // from the admin home") and tracks the live destination as
                // Tier-3 admin screens are pushed/popped.
                activeDestination: _activeAdminDestination,
                appVersion: _appVersion,
              )
            : Drawer(
                child: DrawerUserScreen(
                  onDestinationSelected: _onDrawerDestinationSelected,
                  userName: widget.userProfile.displayName,
                  onLogout: _handleLogout,
                  appVersion: _appVersion,       // DU10 — version footer
                  // DU6 / §5.3 (#494) — highlight the last-visited drawer
                  // destination; null on a fresh shell and after a switch to
                  // another bottom-nav tab.
                  activeDestination: _activeUserDestination,
                ),
              ),
        body: IndexedStack(
          index: _currentIndex,
          children: [
            HomeScreen(
              userProfile: widget.userProfile,
              allergens: widget.allergens,
              onProfileUpdated: widget.onProfileUpdated,
              onScanTap: () => _onNavIndexChanged(1),
              currentNavIndex: _currentIndex,
              onNavIndexChanged: _onNavIndexChanged,
              recentActivity: _recentActivity,
              isLoading: _scanHistory == null,
              catalogStatus: widget.allergenCatalogStatus,
              onRetryCatalog: widget.onRetryAllergens,
            ),
            SearchScanScreen(
              userProfile: widget.userProfile,
              allergens: widget.allergens,
              currentNavIndex: _currentIndex,
              onNavIndexChanged: _onNavIndexChanged,
              // The camera runs only while the Scan tab is selected (#681).
              isActive: _currentIndex == 1,
              onProfileUpdated: widget.onProfileUpdated,
              recentScans: _recentScans,
              onScanRecorded: _loadScanHistory,
              onAddProduct: (barcode) => _navigateToAddProduct(
                initialBarcode: barcode,
                origin: AddProductOrigin.scan,
              ),
            ),
            CommunityScreen(
              currentNavIndex: _currentIndex,
              onNavIndexChanged: _onNavIndexChanged,
              allergens: widget.allergens,
              // Disabled (null) while an open is in flight (PR #622 review).
              onAddProductTap:
                  _openingAddProduct ? null : _navigateToAddProduct,
              userProfile: widget.userProfile,
              reviewController: _reviewController,
              verifiedCount: _verifiedCount,
              addedCount: _addedCount,
              isLoading: _communityStatsLoading,
              hasError: _communityStatsError,
              // Silently re-fetch the stat cards after an in-session
              // approve/reject so `אומתו בהצלחה` / `מוצרים נוספו` reflect the
              // just-made decision without an app relaunch (issue #278).
              onReviewCompleted: _loadCommunityStats,
            ),
            FavoritesScreen(
              userProfile: widget.userProfile,
              currentNavIndex: _currentIndex,
              onNavIndexChanged: _onNavIndexChanged,
              allergens: widget.allergens,
            ),
          ],
        ),
        floatingActionButton: _currentIndex == 0
            ? FloatingActionButton.extended(
                onPressed: () => _onNavIndexChanged(1),
                backgroundColor: colorScheme.primary,
                foregroundColor: colorScheme.onPrimary,
                icon: const Icon(Icons.qr_code_scanner),
                label: const Text('סריקה'),
              )
            : null,
        bottomNavigationBar: BottomNavBar(
          currentIndex: _currentIndex,
          onTap: _onNavIndexChanged,
        ),
      ),
    );
  }
}