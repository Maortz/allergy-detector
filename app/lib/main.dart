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
import 'models/user_profile.dart';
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

  const AppShell({
    super.key,
    this.themeMode = ThemeMode.system,
    required this.onThemeModeChanged,
  });

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  UserProfile _profile = const UserProfile();
  List<Allergen> _allergens = [];
  bool _isLoading = true;
  String? _allergenLoadError;

  @override
  void initState() {
    super.initState();
    _loadProfileAndAllergens();
  }

  Future<void> _loadProfileAndAllergens() async {
    final prefs = await SharedPreferences.getInstance();
    final savedIds = prefs.getStringList(PrefsKeys.selectedAllergenIds) ?? [];
    final completedOnboarding = prefs.getBool(PrefsKeys.hasCompletedOnboarding) ?? false;
    final displayName = prefs.getString(PrefsKeys.displayName);
    final email       = prefs.getString(PrefsKeys.email);
    final avatarData  = prefs.getString(PrefsKeys.avatarData);
    final filterLevel = ProductFilterLevel.fromStorage(
      prefs.getString(PrefsKeys.productFilterLevel),
    );

    List<Allergen> allergens = [];
    // Sourced from the server-trusted profiles.is_admin (issue #47), not from
    // SharedPreferences — the local store is client-mutable and must never be
    // the authority for the admin gate. Defaults closed (false) on any failure.
    bool isAdmin = false;
    String? loadError;
    try {
      final client = Supabase.instance.client;
      allergens = await AllergenService(client).fetchAllergens();
      // Isolate the admin read: a transient profiles failure must default the
      // gate closed (false) without clobbering a successfully-loaded catalog
      // (AC#4 — no regression for non-admin users). Catalog failures still
      // surface via loadError below.
      try {
        isAdmin = await ProfileService(client).fetchIsAdmin();
      } catch (_) {
        isAdmin = false;
      }
    } catch (e) {
      loadError = e.toString();
    }

    if (mounted) {
      setState(() {
        _allergens = allergens;
        _allergenLoadError = loadError;
        _profile = UserProfile(
          selectedAllergenIds: savedIds.toSet(),
          hasCompletedOnboarding: completedOnboarding,
          displayName: displayName,
          email: email,
          avatarData: avatarData,
          productFilterLevel: filterLevel,
          isAdmin: isAdmin,
        );
        _isLoading = false;
      });
    }
  }

  Future<void> _onProfileUpdated(UserProfile profile) async {
    if (mounted) setState(() => _profile = profile);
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
                  onPressed: () {
                    setState(() {
                      _isLoading = true;
                      _allergenLoadError = null;
                    });
                    _loadProfileAndAllergens();
                  },
                  child: const Text('נסה שוב'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(body: Center(child: CircularProgressIndicator())),
      );
    }

    if (_allergenLoadError != null && !_profile.hasCompletedOnboarding) {
      return _buildErrorScreen(_allergenLoadError!);
    }

    if (!_profile.hasCompletedOnboarding) {
      return OnboardingScreen(
        allergens: _allergens,
        userProfile: _profile,
        onProfileUpdated: _onProfileUpdated,
      );
    }

    return MainContainer(
      key: MainContainer.rootKey,
      userProfile: _profile,
      allergens: _allergens,
      onProfileUpdated: _onProfileUpdated,
      themeMode: widget.themeMode,
      onThemeModeChanged: widget.onThemeModeChanged,
    );
  }
}