import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'screens/onboarding_screen.dart';
import 'screens/main_container.dart';
import 'core/app_locale.dart';
import 'core/prefs_keys.dart';
import 'core/app_services_scope.dart';
import 'core/app_services.dart';
import 'core/app_services_selector.dart';
import 'models/allergen.dart';
import 'models/allergen_catalog_status.dart';
import 'models/user_profile.dart';
import 'services/account_auth.dart';
import 'services/account_switches.dart';
import 'services/allergen_catalog.dart';
import 'services/allergen_service.dart';
import 'services/auth_service.dart';
import 'services/profile_service.dart';
import 'services/theme_service.dart';
import 'theme/app_colors.dart';
import 'theme/app_fonts.dart';
import 'theme/app_theme.dart';
import 'widgets/max_content_width.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Fonts ship in the bundle (issue #429): never fetch them over the network.
  AppFonts.configure();
  final supabaseUrl = const String.fromEnvironment('SUPABASE_URL');
  final supabaseKey = const String.fromEnvironment('SUPABASE_KEY');
  await Supabase.initialize(url: supabaseUrl, publishableKey: supabaseKey);
  startApp(Supabase.instance.client);
}

/// Draws the first screen at once and creates the guest session in the
/// background (#702).
///
/// The anonymous session (issue #79) gives every install a stable
/// `auth.uid()` for the RLS-protected user tables, but no screen may wait for
/// it: on a connection that hangs, the request would never answer. Screens
/// read the session when they need it, and every write that needs one awaits
/// [AuthService.ensureSession] first (#175), joining this sign-in while it is
/// in flight. [run] is [runApp]; tests pass their own.
void startApp(SupabaseClient client, {void Function(Widget app) run = runApp}) {
  unawaited(AuthService(client).bootstrapSession());
  run(const MyApp());
}

class MyApp extends StatefulWidget {
  const MyApp({super.key, this.services, this.isWeb = kIsWeb});

  /// null → `selectAppServices()`; E2E tests pass their own `E2EAppServices`
  /// to inspect it (issue #430).
  final AppServices? services;

  /// Whether the app runs on web; gates the max content width (#600). Tests
  /// pass it to exercise both the web and the native branch.
  final bool isWeb;

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  /// Live appearance preference (issue #168). Defaults to [ThemeMode.system]
  /// until the persisted value resolves, then is updated in place by the
  /// appearance picker on the settings screen via [_onThemeModeChanged].
  ThemeMode _themeMode = ThemeMode.system;

  /// The app-wide service graph (issue #430), fixed for the app's lifetime.
  late final AppServices _services;

  @override
  void initState() {
    super.initState();
    _services = widget.services ?? selectAppServices();
    _loadThemeMode();
  }

  Future<void> _loadThemeMode() async {
    final mode = await ThemeService.load();
    if (mounted) setState(() => _themeMode = mode);
  }

  Future<void> _onThemeModeChanged(ThemeMode mode) async {
    if (mode == _themeMode) return;
    setState(() => _themeMode = mode);
    await ThemeService.save(mode);
  }

  @override
  Widget build(BuildContext context) {
    return AppServicesScope(
      services: _services,
      child: Directionality(
        textDirection: TextDirection.rtl,
        child: MaterialApp(
          title: 'גלאי אלרגנים',
          debugShowCheckedModeBanner: false,
          locale: AppLocale.locale,
          supportedLocales: AppLocale.supportedLocales,
          localizationsDelegates: AppLocale.localizationsDelegates,
          theme: buildAppTheme(),
          darkTheme: buildDarkAppTheme(),
          themeMode: _themeMode,
          // One max content width for every screen on wide web windows
          // (#600). Native wide windows (tablets, foldables) are unchanged.
          builder: MaxContentWidth.appBuilderFor(isWeb: widget.isWeb),
          home: AppShell(
            themeMode: _themeMode,
            onThemeModeChanged: _onThemeModeChanged,
          ),
        ),
      ),
    );
  }
}

class AppShell extends StatefulWidget {
  /// Current appearance preference, forwarded to the settings appearance picker
  /// so it can show the selected option (issue #168).
  final ThemeMode themeMode;

  /// Invoked when the user changes the appearance preference; bubbles up to
  /// [MyApp] which rebuilds [MaterialApp] with the new [ThemeMode] and persists
  /// it via [ThemeService].
  final ValueChanged<ThemeMode> onThemeModeChanged;

  /// Loads the allergen catalog (#692). Injected for tests; null uses
  /// [AllergenService.fetchAllergens] on the Supabase client.
  /// `Supabase.instance` asserts when uninitialised; that throw lands in the
  /// catalog's failure path.
  final AllergenFetcher? fetchAllergens;

  /// Resolves the server-trusted admin flag (#692). Injected for tests; null
  /// uses [ProfileService.fetchIsAdmin] on the Supabase client.
  /// `Supabase.instance` asserts when uninitialised; that throw resolves to
  /// not admin through [ProfileService.resolveAdminGate].
  final AdminCheck? fetchIsAdmin;

  /// The account whose sign-ins and sign-outs re-run the admin check (#673);
  /// also handed to [MainContainer] for Settings and every logout. Injected
  /// for tests; null uses [AuthService] on the Supabase client, or none when
  /// Supabase is not initialised (widget tests).
  final AccountAuth? account;

  const AppShell({
    super.key,
    this.themeMode = ThemeMode.system,
    required this.onThemeModeChanged,
    this.fetchAllergens,
    this.fetchIsAdmin,
    this.account,
  });

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  UserProfile _profile = const UserProfile();

  /// True until the local profile has been read from SharedPreferences.
  bool _isReadingProfile = true;

  /// Sourced from the server-trusted profiles.is_admin (issue #47), not from
  /// SharedPreferences: the local store is client-mutable and must never be
  /// the authority for the admin gate. Defaults closed (false) until the
  /// background check answers, and on any failure (#692).
  bool _isAdmin = false;

  /// Bumped on every logout and every account switch (#673) so an admin
  /// answer that was in flight for the previous profile or account is dropped
  /// (#695).
  int _adminCheckGeneration = 0;

  late final AccountAuth? _account = widget.account ?? _defaultAccount();

  /// `Supabase.instance` asserts when uninitialised (debug/test builds), so
  /// guard the access the same way as `MainContainerState._defaultAccount`.
  static AccountAuth? _defaultAccount() {
    try {
      return AuthService(Supabase.instance.client);
    } catch (_) {
      return null;
    }
  }

  /// Re-runs the admin check on each account switch (#673).
  StreamSubscription<void>? _accountSwitches;

  /// The allergen catalog: the copy kept on the device, refreshed in the
  /// background (#692).
  late final AllergenCatalog _catalog;

  static Future<List<Allergen>> _liveFetchAllergens() =>
      AllergenService(Supabase.instance.client).fetchAllergens();

  static Future<bool> _liveFetchIsAdmin() =>
      ProfileService(Supabase.instance.client).fetchIsAdmin();

  @override
  void initState() {
    super.initState();
    _catalog =
        AllergenCatalog(fetch: widget.fetchAllergens ?? _liveFetchAllergens);
    _catalog.addListener(_onCatalogChanged);
    _start();
  }

  @override
  void dispose() {
    unawaited(_accountSwitches?.cancel());
    _catalog.removeListener(_onCatalogChanged);
    _catalog.dispose();
    super.dispose();
  }

  void _onCatalogChanged() {
    if (mounted) setState(() {});
  }

  /// Reads the local profile and the stored catalog, opens the first screen,
  /// then refreshes the catalog and checks the admin flag in the background:
  /// nothing network-bound delays the first screen (#692).
  Future<void> _start() async {
    final profile = await _readProfile();
    await _catalog.loadStored();
    if (!mounted) return;
    setState(() {
      _profile = profile;
      _isReadingProfile = false;
    });
    _listenForAccountSwitches();
    unawaited(_catalog.refresh());
    unawaited(_checkAdmin());
  }

  /// The profile saved on the device; `isAdmin` stays false (it comes only
  /// from the server, see [_checkAdmin]).
  Future<UserProfile> _readProfile() async {
    final prefs = await SharedPreferences.getInstance();
    final savedIds = prefs.getStringList(PrefsKeys.selectedAllergenIds) ?? [];
    final completedOnboarding = prefs.getBool(PrefsKeys.hasCompletedOnboarding) ?? false;
    final displayName = prefs.getString(PrefsKeys.displayName);
    final email       = prefs.getString(PrefsKeys.email);
    final avatarData  = prefs.getString(PrefsKeys.avatarData);
    final filterLevel = ProductFilterLevel.fromStorage(
      prefs.getString(PrefsKeys.productFilterLevel),
    );
    return UserProfile(
      selectedAllergenIds: savedIds.toSet(),
      hasCompletedOnboarding: completedOnboarding,
      displayName: displayName,
      email: email,
      avatarData: avatarData,
      productFilterLevel: filterLevel,
    );
  }

  /// Resolves the admin flag in the background (#692); any failure leaves the
  /// gate closed.
  Future<void> _checkAdmin() async {
    final generation = _adminCheckGeneration;
    final isAdmin = await ProfileService.resolveAdminGate(
        widget.fetchIsAdmin ?? _liveFetchIsAdmin);
    if (!mounted || generation != _adminCheckGeneration) return;
    setState(() {
      _isAdmin = isAdmin;
      _profile = _profile.copyWith(isAdmin: isAdmin);
    });
  }

  /// Re-checks the admin flag each time the signed-in account changes
  /// (#673): a sign-in, a sign-out or an account deletion.
  void _listenForAccountSwitches() {
    final account = _account;
    if (account == null) return;
    _accountSwitches =
        accountSwitches(account).listen((_) => _onAccountSwitched());
  }

  /// Closes the gate at once, so a signed-out admin never keeps the admin
  /// UI while the new check runs, drops any answer still in flight for the
  /// previous account, then asks the server again.
  void _onAccountSwitched() {
    if (!mounted) return;
    _adminCheckGeneration++;
    setState(() {
      _isAdmin = false;
      _profile = _profile.copyWith(isAdmin: false);
    });
    unawaited(_checkAdmin());
  }

  /// Reloads the catalog: Home's and the wizard's "נסה שוב", and the
  /// first-start error screen's button (#692).
  void _retryCatalog() => unawaited(_catalog.refresh());

  Future<void> _onProfileUpdated(UserProfile profile) async {
    // A logout (a profile that has not completed onboarding) closes the admin
    // gate, so the next onboarding does not inherit the previous user's flag
    // (#695).
    if (!profile.hasCompletedOnboarding) {
      _isAdmin = false;
      _adminCheckGeneration++;
    }
    // A screen may hold a profile copied before the admin answer arrived, so
    // the server-sourced flag is re-applied here; a logged-out profile stays
    // non-admin until onboarding completes (#692).
    final applied = profile.hasCompletedOnboarding
        ? profile.copyWith(isAdmin: _isAdmin)
        : profile;
    if (mounted) setState(() => _profile = applied);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
      PrefsKeys.selectedAllergenIds,
      profile.selectedAllergenIds.toList(),
    );
    await prefs.setBool(
      PrefsKeys.hasCompletedOnboarding,
      profile.hasCompletedOnboarding,
    );
    if (profile.displayName != null) {
      await prefs.setString(PrefsKeys.displayName, profile.displayName!);
    } else {
      await prefs.remove(PrefsKeys.displayName);
    }
    if (profile.email != null) {
      await prefs.setString(PrefsKeys.email, profile.email!);
    } else {
      await prefs.remove(PrefsKeys.email);
    }
    if (profile.avatarData != null) {
      await prefs.setString(PrefsKeys.avatarData, profile.avatarData!);
    } else {
      await prefs.remove(PrefsKeys.avatarData);
    }
    await prefs.setString(
      PrefsKeys.productFilterLevel,
      profile.productFilterLevel.storageValue,
    );
    // is_admin is sourced from the server (profiles.is_admin) on load, never
    // persisted locally (issue #47). Clear any value written by older builds so
    // a previously-set local flag can't linger as a phantom authority.
    await prefs.remove(PrefsKeys.legacyIsAdmin);
  }

  Widget _buildErrorScreen(String error) {
    final isNetworkError = error.toLowerCase().contains('socketexception') ||
        error.toLowerCase().contains('connection');
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.cloud_off,
                    size: 64, color: context.colors.warning),
                const SizedBox(height: 16),
                Text(
                  isNetworkError
                      ? 'אין חיבור לאינטרנט'
                      : 'לא ניתן לטעון את הנתונים',
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                const Text(
                  'יש להתחבר לאינטרנט כדי להשתמש באפליקציה',
                  style: TextStyle(fontSize: 14),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
                ElevatedButton(
                  // The catalog flips to loading, which shows the spinner
                  // (#692).
                  onPressed: _retryCatalog,
                  child: const Text('נסה שוב'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static const Widget _spinner = Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(body: Center(child: CircularProgressIndicator())),
  );

  @override
  Widget build(BuildContext context) {
    if (_isReadingProfile) return _spinner;

    // First start (or a logout) with no list on the device still needs the
    // server: onboarding has nothing to show without it (#692).
    if (!_profile.hasCompletedOnboarding && !_catalog.hasList) {
      return _catalog.status == AllergenCatalogStatus.unavailable
          ? _buildErrorScreen('${_catalog.lastError}')
          : _spinner;
    }

    if (!_profile.hasCompletedOnboarding) {
      return OnboardingScreen(
        allergens: _catalog.allergens,
        userProfile: _profile,
        onProfileUpdated: _onProfileUpdated,
      );
    }

    return MainContainer(
      key: MainContainer.rootKey,
      userProfile: _profile,
      allergens: _catalog.allergens,
      allergenCatalogStatus: _catalog.status,
      onRetryAllergens: _retryCatalog,
      onProfileUpdated: _onProfileUpdated,
      themeMode: widget.themeMode,
      onThemeModeChanged: widget.onThemeModeChanged,
      account: _account,
    );
  }
}