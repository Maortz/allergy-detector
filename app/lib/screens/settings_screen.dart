import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import '../core/app_keys.dart';
import '../models/allergen.dart';
import '../models/user_profile.dart';
import '../theme/app_colors.dart';
import '../theme/app_typography.dart';
import '../theme/app_spacing.dart';
import '../screens/about_screen.dart';
import '../screens/allergen_management_screen.dart';
import '../screens/app_preferences_screen.dart';
import '../screens/contribution_history_screen.dart';
import '../services/account_auth.dart';
import '../utils/app_dialogs.dart';
import '../utils/app_toast.dart';
import '../utils/require_sign_in.dart';
import '../widgets/brand_app_bar.dart';
import '../widgets/e2e_target.dart';
import '../widgets/profile_edit_sheet.dart';
import '../widgets/skeleton_box.dart';

/// Error toast when the server did not delete the account (#654).
const deleteAccountFailedMessage =
    'מחיקת החשבון נכשלה. החשבון לא נמחק, אפשר לנסות שוב.';

/// Success toast after an account deletion that kept the local profile (#654).
const deleteAccountDoneMessage = 'החשבון נמחק. פרופיל האלרגיות נשמר במכשיר.';

class SettingsScreen extends StatefulWidget {
  final UserProfile userProfile;
  final List<Allergen> allergens;
  final ValueChanged<UserProfile> onProfileUpdated;
  final int currentNavIndex;
  final ValueChanged<int> onNavIndexChanged;
  final VoidCallback? onContactTap;
  final VoidCallback? onAdminBrandsTap;

  /// Current appearance preference shown as selected in the appearance picker
  /// (issue #168). Defaults to [ThemeMode.system].
  final ThemeMode themeMode;

  /// Invoked when the user picks Light / Dark / System. When null, the
  /// appearance section is hidden (e.g. widget tests that don't wire theming).
  final ValueChanged<ThemeMode>? onThemeModeChanged;

  /// When `true`, the profile block renders shimmer skeletons in place of the
  /// avatar / name / email. Spec ref: `settings-profile.md §5.7`
  /// ("Error / no-profile state"). This is meant to be transient while
  /// SharedPreferences resolves.
  final bool isLoading;

  /// The account behind the account card (#647, settings-profile §4.5). Null
  /// hides the card and keeps the pre-#647 logout (clears the local profile),
  /// as in widget tests without Supabase.
  final AccountAuth? account;

  /// The live admin flag (#673). Settings is a route pushed once, so
  /// [userProfile] holds the flag from when it opened; `MainContainer` passes
  /// the current one so the "נהל מותגים" row follows a sign-in or sign-out
  /// made while Settings is open. Null → [UserProfile.isAdmin].
  final bool? isAdmin;

  const SettingsScreen({
    super.key,
    required this.userProfile,
    required this.allergens,
    required this.onProfileUpdated,
    required this.currentNavIndex,
    required this.onNavIndexChanged,
    this.onContactTap,
    this.onAdminBrandsTap,
    this.themeMode = ThemeMode.system,
    this.onThemeModeChanged,
    this.isLoading = false,
    this.account,
    this.isAdmin,
  });

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late UserProfile _userProfile;

  // Local mirror of the appearance preference (issue #257). SettingsScreen is
  // pushed as a MaterialPageRoute (not a bottom-nav tab), so when MyApp rebuilds
  // its `home` after a theme change the pushed route keeps a stale `themeMode`
  // prop. Tracking the selection in local state — set optimistically on tap and
  // re-synced from the prop when it does change — keeps the highlight correct
  // regardless of whether the prop refreshes.
  late ThemeMode _themeMode;

  /// Rebuilds the account card on every auth change (#647).
  StreamSubscription<void>? _accountSubscription;

  /// True while the server deletes the account (#654): the button is busy.
  bool _deletingAccount = false;

  @override
  void initState() {
    super.initState();
    _userProfile = widget.userProfile;
    _themeMode = widget.themeMode;
    _subscribeToAccount();
  }

  void _subscribeToAccount() {
    unawaited(_accountSubscription?.cancel());
    _accountSubscription = widget.account?.accountChanges.listen((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    unawaited(_accountSubscription?.cancel());
    super.dispose();
  }

  @override
  void didUpdateWidget(SettingsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.userProfile != widget.userProfile) {
      _userProfile = widget.userProfile;
    }
    if (oldWidget.themeMode != widget.themeMode) {
      _themeMode = widget.themeMode;
    }
    if (!identical(oldWidget.account, widget.account)) {
      _subscribeToAccount();
    }
  }

  /// Applies [change] to the current profile, stores it and forwards it.
  ///
  /// Settings is a pushed route built once, so [SettingsScreen.userProfile]
  /// is the profile from when it opened. [_userProfile] is the current one
  /// for this visit, and every write starts from it, so a later change can
  /// never write back an older value of another part (#704).
  void _updateProfile(UserProfile Function(UserProfile current) change) {
    final updated = change(_userProfile);
    if (mounted) {
      setState(() => _userProfile = updated);
    } else {
      _userProfile = updated;
    }
    widget.onProfileUpdated(updated);
  }

  /// The allergy screen's callback: merges only the allergen set into the
  /// current profile (#704).
  void _onAllergensChanged(UserProfile edited) {
    _updateProfile(
      (current) =>
          current.copyWith(selectedAllergenIds: edited.selectedAllergenIds),
    );
  }

  Future<void> _openProfileEdit() async {
    final result = await showProfileEditSheet(context, _userProfile);
    if (!mounted) return;
    if (result != null) {
      _updateProfile(
        (current) => current.copyWith(
          displayName: result.displayName,
          email: () => result.email,
          avatarData: result.avatarData,
        ),
      );
    }
  }

  /// D-2 confirm (settings-profile §5.6), via [performLogout] (#647).
  ///
  /// A signed-in account signs out to a new guest session: the local profile
  /// is kept, Settings stays open and a toast confirms it.
  ///
  /// A guest (or no [SettingsScreen.account]) clears the local profile as
  /// before. Settings is a route pushed above the root route, whose `AppShell`
  /// home swaps to `OnboardingScreen` once the cleared profile lands. Pop back
  /// to that root first so onboarding is the only screen left (#496). Pushing
  /// a new onboarding with `pushAndRemoveUntil` would also remove `AppShell`
  /// and orphan its profile callback. A no-op when Settings is itself the root
  /// route.
  Future<void> _logout() async {
    final outcome = await performLogout(
      account: widget.account,
      clearLocalProfile: () {
        Navigator.of(context).popUntil((route) => route.isFirst);
        widget.onProfileUpdated(const UserProfile());
      },
    );
    if (outcome == LogoutOutcome.signedOut && mounted) {
      AppToast.success(context, 'התנתקת מהחשבון. הפרופיל נשמר במכשיר.');
    }
  }

  /// D-4 confirm (settings-profile §4.6, #654), via [performAccountDeletion].
  ///
  /// On success the app goes on as a guest. When the user ticked the box the
  /// local profile is cleared too and Settings pops back to the root, as a
  /// guest logout does; otherwise Settings stays open with a toast. On
  /// failure nothing changes and an error toast says so.
  Future<void> _deleteAccount(AccountAuth account) async {
    final choice = await showDeleteAccountDialog(context);
    if (choice == null || !mounted) return;
    setState(() => _deletingAccount = true);
    final deleted = await performAccountDeletion(
      account: account,
      clearLocalProfile: choice.clearLocalProfile,
      onClearLocalProfile: () {
        if (mounted) Navigator.of(context).popUntil((route) => route.isFirst);
        widget.onProfileUpdated(const UserProfile());
      },
    );
    if (!mounted) return;
    setState(() => _deletingAccount = false);
    if (!deleted) {
      AppToast.error(context, deleteAccountFailedMessage);
    } else if (!choice.clearLocalProfile) {
      AppToast.success(context, deleteAccountDoneMessage);
    }
  }

  Future<void> _signIn(AccountAuth account) async {
    final signedIn = await requireSignIn(context, account: account);
    if (signedIn && mounted) AppToast.success(context, 'התחברת בהצלחה');
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: colorScheme.surfaceContainer,
        // settings-profile §3 row 1: the DD-8 brand bar (#478, replaces the
        // #177 "פרופיל" detail bar). Settings is pushed with no drawer, so
        // BrandAppBar shows no menu (#474). The leading back arrow is the exit
        // (§1, as #481). The avatar is decorative (we are on the profile) and
        // reads the local _userProfile, so edits show at once.
        appBar: BrandAppBar(
          profile: _userProfile,
          leading: Navigator.of(context).canPop() ? const BackButton() : null,
        ),
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            children: [
              if (widget.isLoading)
                const _ProfileSkeleton()
              else
                _buildProfileSection(),
              if (widget.account case final account?) ...[
                const SizedBox(height: AppSpacing.lg),
                _buildAccountSection(account),
              ],
              const SizedBox(height: AppSpacing.lg),
              _buildFilterSection(),
              if (widget.onThemeModeChanged != null) ...[
                const SizedBox(height: AppSpacing.lg),
                _buildAppearanceSection(),
              ],
              const SizedBox(height: AppSpacing.lg),
              _buildNavMenu(),
              const SizedBox(height: AppSpacing.lg),
              _buildLogoutButton(),
              if (widget.account case final account?
                  when account.isRegistered) ...[
                const SizedBox(height: AppSpacing.sm),
                _buildDeleteAccountButton(account),
              ],
              const SizedBox(height: 100),
            ],
          ),
        ),
      ),
    );
  }

  /// Profile-view avatar: renders the saved base64 [UserProfile.avatarData]
  /// when present (issue #260), otherwise a default person-icon placeholder.
  Widget _buildAvatar() {
    final String? data = _userProfile.avatarData;
    if (data != null && data.isNotEmpty) {
      try {
        return ClipOval(
          child: Image.memory(
            base64Decode(data),
            width: 88,
            height: 88,
            fit: BoxFit.cover,
            errorBuilder: (context, error, stackTrace) => _personPlaceholder(),
          ),
        );
      } on FormatException {
        // Stored value is not valid base64 (e.g. partial/corrupted write or a
        // future migration with a different encoding) — treat it like no
        // picture and show the placeholder (issue #260 AC3).
      }
    }
    return _personPlaceholder();
  }

  Widget _personPlaceholder() {
    final colorScheme = Theme.of(context).colorScheme;
    return CircleAvatar(
      radius: 44,
      backgroundColor: colorScheme.primaryContainer,
      child: Icon(
        Icons.person,
        size: 48,
        color: colorScheme.onPrimaryContainer,
      ),
    );
  }

  Widget _buildProfileSection() {
    final colorScheme = Theme.of(context).colorScheme;
    final email = _userProfile.email;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: colorScheme.onSurface.withValues(alpha: 0.05),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        children: [
          Stack(
            children: [
              Container(
                width: 96,
                height: 96,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: colorScheme.surfaceContainerLowest,
                    width: 4,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: colorScheme.onSurface.withValues(alpha: 0.1),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: _buildAvatar(),
              ),
              // The visible badge stays 34x34; the labelled hit area is
              // 48x48 (it fits inside the 96x96 avatar Stack).
              Positioned(
                bottom: 0,
                left: 0,
                child: Semantics(
                  button: true,
                  label: 'עריכת פרופיל',
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: _openProfileEdit,
                    child: SizedBox.square(
                      dimension: kMinInteractiveDimension,
                      child: Align(
                        alignment: Alignment.bottomLeft,
                        child: Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: colorScheme.primary,
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            Icons.edit,
                            size: 18,
                            color: colorScheme.onPrimary,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            _userProfile.displayName ?? 'משתמש',
            style: AppTypography.h1.copyWith(color: colorScheme.onSurface),
          ),
          // No email → no blank line under the name (#478).
          if (email != null && email.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              email,
              style: AppTypography.bodyMd.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.sm),
          TextButton.icon(
            onPressed: _openProfileEdit,
            icon: Icon(Icons.edit, size: 14, color: colorScheme.primary),
            label: Text(
              'ערוך פרופיל',
              style:
                  AppTypography.labelBold.copyWith(color: colorScheme.primary),
            ),
          ),
        ],
      ),
    );
  }

  /// Account card (settings-profile §4.5, #647). A guest gets the sign-in
  /// button; a signed-in account shows its address (LTR). The address comes
  /// only from [AccountAuth.registeredEmail], never from the local profile.
  Widget _buildAccountSection(AccountAuth account) {
    final colorScheme = Theme.of(context).colorScheme;
    final email = account.registeredEmail;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: colorScheme.onSurface.withValues(alpha: 0.05),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: colorScheme.primaryContainer,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(Icons.account_circle, color: colorScheme.primary),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'חשבון',
                      style: AppTypography.labelBold.copyWith(
                        color: colorScheme.onSurface,
                      ),
                    ),
                    Text(
                      account.isRegistered
                          ? 'החשבון מחובר לכתובת'
                          : 'גולשים כאורח. התחברות עם קוד במייל שומרת את '
                              'התרומות שלך בכל מכשיר.',
                      style: AppTypography.labelSm.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                    if (account.isRegistered && email != null)
                      Directionality(
                        textDirection: TextDirection.ltr,
                        child: Text(
                          email,
                          style: AppTypography.bodyMdBold.copyWith(
                            color: colorScheme.onSurface,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          if (!account.isRegistered) ...[
            const SizedBox(height: AppSpacing.md),
            E2ETarget(
              id: AppKeys.settingsSignIn,
              child: FilledButton.icon(
                onPressed: () => _signIn(account),
                style: FilledButton.styleFrom(
                  backgroundColor: colorScheme.primary,
                  foregroundColor: colorScheme.onPrimary,
                  minimumSize: const Size.fromHeight(48),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                icon: const Icon(Icons.login),
                label: Text(
                  'התחברות',
                  style: AppTypography.labelBold.copyWith(
                    color: colorScheme.onPrimary,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildFilterSection() {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: colorScheme.onSurface.withValues(alpha: 0.05),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: colorScheme.primaryContainer,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(
                  Icons.verified_user,
                  color: colorScheme.primary,
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'רמת סינון מוצרים',
                      style: AppTypography.labelBold.copyWith(
                        color: colorScheme.onSurface,
                      ),
                    ),
                    Text(
                      'סנן מוצרים לפי האלרגיות שלך',
                      style: AppTypography.labelSm.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              Expanded(
                child: _buildFilterOption(
                  'לא בטוח מכיל אלרגנים',
                  ProductFilterLevel.showAll,
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: _buildFilterOption(
                  'בטוח חלקית עשוי להכיל',
                  ProductFilterLevel.cautionAndAbove,
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: _buildFilterOption(
                  'בטוח לחלוטין ללא חשש עקבות',
                  ProductFilterLevel.safeOnly,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _onFilterSelected(ProductFilterLevel level) {
    if (_userProfile.productFilterLevel == level) return;
    _updateProfile((current) => current.copyWith(productFilterLevel: level));
  }

  Widget _buildFilterOption(String label, ProductFilterLevel level) {
    final colorScheme = Theme.of(context).colorScheme;
    final appColors = context.colors;
    final isSelected = _userProfile.productFilterLevel == level;
    final (background, foreground) = switch (level) {
      ProductFilterLevel.showAll => (
        appColors.avoidBackground,
        appColors.avoidText,
      ),
      ProductFilterLevel.cautionAndAbove => (
        appColors.cautionBackground,
        appColors.cautionText,
      ),
      ProductFilterLevel.safeOnly => (
        appColors.safeBackground,
        appColors.safeText,
      ),
    };

    return GestureDetector(
      onTap: () => _onFilterSelected(level),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
        decoration: BoxDecoration(
          color: isSelected ? background : colorScheme.surfaceContainerLowest,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isSelected ? foreground : colorScheme.outlineVariant,
            width: 1.5,
          ),
        ),
        child: Text(
          label,
          maxLines: 2,
          textAlign: TextAlign.center,
          style: AppTypography.labelSm.copyWith(
            color: isSelected ? foreground : colorScheme.onSurfaceVariant,
            fontWeight: isSelected ? FontWeight.w600 : FontWeight.w400,
          ),
        ),
      ),
    );
  }

  void _onAppearanceSelected(ThemeMode mode) {
    final handler = widget.onThemeModeChanged;
    if (handler == null || mode == _themeMode) return;
    // Update the highlight optimistically — the pushed Settings route may not
    // receive a refreshed `themeMode` prop when MyApp rebuilds its home.
    setState(() => _themeMode = mode);
    handler(mode);
  }

  /// Appearance picker (Light / Dark / System) — issue #168. Persistence and
  /// the live [ThemeMode] swap happen up in `MyApp`; this only surfaces the
  /// choice. Hidden entirely when [SettingsScreen.onThemeModeChanged] is null.
  Widget _buildAppearanceSection() {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: colorScheme.onSurface.withValues(alpha: 0.05),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: colorScheme.primaryContainer,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(Icons.brightness_6, color: colorScheme.primary),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'מראה',
                      style: AppTypography.labelBold.copyWith(
                        color: colorScheme.onSurface,
                      ),
                    ),
                    Text(
                      'בהיר, כהה או לפי מערכת ההפעלה',
                      style: AppTypography.labelSm.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              Expanded(child: _buildAppearanceOption('בהיר', ThemeMode.light)),
              const SizedBox(width: AppSpacing.sm),
              Expanded(child: _buildAppearanceOption('כהה', ThemeMode.dark)),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: _buildAppearanceOption('מערכת', ThemeMode.system),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildAppearanceOption(String label, ThemeMode mode) {
    final isSelected = _themeMode == mode;
    final colorScheme = Theme.of(context).colorScheme;
    return GestureDetector(
      onTap: () => _onAppearanceSelected(mode),
      child: Container(
        padding: const EdgeInsets.symmetric(
          vertical: AppSpacing.sm,
          horizontal: AppSpacing.xs,
        ),
        decoration: BoxDecoration(
          color: isSelected
              ? colorScheme.primaryContainer
              : colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isSelected
                ? colorScheme.primary
                : colorScheme.outlineVariant,
            width: 1.5,
          ),
        ),
        child: Text(
          label,
          textAlign: TextAlign.center,
          style: AppTypography.labelSm.copyWith(
            color: isSelected
                ? colorScheme.onPrimaryContainer
                : colorScheme.onSurfaceVariant,
            fontWeight: isSelected ? FontWeight.w600 : FontWeight.w400,
          ),
        ),
      ),
    );
  }

  Widget _buildNavMenu() {
    final colorScheme = Theme.of(context).colorScheme;
    final appColors = context.colors;
    return Container(
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: colorScheme.onSurface.withValues(alpha: 0.05),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        children: [
          _buildNavTile(
            icon: Icons.medical_services,
            label: 'נהל אלרגיות',
            iconBgColor: colorScheme.primaryContainer,
            iconColor: colorScheme.primary,
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (context) => AllergenManagementScreen(
                  allergens: widget.allergens,
                  userProfile: _userProfile,
                  onProfileUpdated: _onAllergensChanged,
                ),
              ),
            ),
          ),
          _buildDivider(),
          _buildNavTile(
            icon: Icons.settings_suggest,
            label: 'העדפות אפליקציה',
            iconBgColor: colorScheme.surfaceContainerHighest,
            iconColor: colorScheme.onSurfaceVariant,
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (context) => const AppPreferencesScreen(),
              ),
            ),
          ),
          _buildDivider(),
          _buildNavTile(
            icon: Icons.volunteer_activism,
            label: 'היסטוריית תרומות',
            iconBgColor: appColors.safeBackground,
            iconColor: appColors.safeText,
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (context) => const ContributionHistoryScreen(),
              ),
            ),
          ),
          _buildDivider(),
          _buildNavTile(
            icon: Icons.help_center,
            label: 'מרכז עזרה',
            iconBgColor: appColors.cautionBackground,
            iconColor: appColors.cautionText,
            onTap: widget.onContactTap ?? () {},
          ),
          if (widget.isAdmin ?? widget.userProfile.isAdmin) ...[
            _buildDivider(),
            _buildNavTile(
              icon: Icons.store,
              label: 'נהל מותגים',
              iconBgColor: colorScheme.surfaceContainerHighest,
              iconColor: colorScheme.onSurfaceVariant,
              onTap: widget.onAdminBrandsTap ?? () {},
            ),
          ],
          _buildDivider(),
          _buildNavTile(
            icon: Icons.info,
            label: 'אודות',
            iconBgColor: colorScheme.surfaceContainerHighest,
            iconColor: colorScheme.onSurfaceVariant,
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (context) => const AboutScreen()),
            ),
            showDivider: false,
          ),
        ],
      ),
    );
  }

  Widget _buildNavTile({
    required IconData icon,
    required String label,
    required Color iconBgColor,
    required Color iconColor,
    required VoidCallback onTap,
    bool showDivider = true,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: iconBgColor,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(icon, color: iconColor),
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Text(
                label,
                style: AppTypography.labelBold.copyWith(
                  color: colorScheme.onSurface,
                ),
              ),
            ),
            Icon(Icons.chevron_right, color: colorScheme.onSurfaceVariant),
          ],
        ),
      ),
    );
  }

  Widget _buildDivider() {
    return Divider(
      height: 1,
      indent: 72,
      endIndent: 16,
      color: Theme.of(context).colorScheme.surfaceContainerHigh,
    );
  }

  Widget _buildLogoutButton() {
    final appColors = context.colors;
    return SizedBox(
      width: double.infinity,
      child: FilledButton.icon(
        onPressed: () => showLogoutDialog(
          context,
          keepsProfile: logoutKeepsProfile(widget.account),
          onConfirmed: _logout,
        ),
        style: FilledButton.styleFrom(
          backgroundColor: appColors.avoidBackground,
          foregroundColor: appColors.avoidText,
          side: BorderSide(color: appColors.avoidText, width: 1.5),
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        icon: const Icon(Icons.logout),
        label: Text(
          'התנתק מהחשבון',
          style: AppTypography.labelBold.copyWith(color: appColors.avoidText),
        ),
      ),
    );
  }

  /// "מחיקת חשבון" (settings-profile §4.6, #654), for a registered account
  /// only, under the logout button. Busy while the server deletes.
  Widget _buildDeleteAccountButton(AccountAuth account) {
    final appColors = context.colors;
    return E2ETarget(
      id: AppKeys.settingsDeleteAccount,
      child: TextButton.icon(
        onPressed: _deletingAccount ? null : () => _deleteAccount(account),
        style: TextButton.styleFrom(
          foregroundColor: appColors.avoidText,
          minimumSize: const Size.fromHeight(48),
        ),
        icon: _deletingAccount
            ? const SizedBox.square(
                dimension: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.delete_forever),
        label: Text(
          _deletingAccount ? 'מוחקים את החשבון…' : 'מחיקת חשבון',
          style: AppTypography.labelBold.copyWith(
            color: _deletingAccount ? null : appColors.avoidText,
          ),
        ),
      ),
    );
  }
}

/// Transient skeleton for the profile block while `UserProfile` is still
/// resolving from SharedPreferences. Spec ref: `settings-profile.md §5.7`.
class _ProfileSkeleton extends StatelessWidget {
  const _ProfileSkeleton();

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: colorScheme.onSurface.withValues(alpha: 0.05),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        children: const [
          SkeletonBox(width: 96, height: 96, borderRadius: 48),
          SizedBox(height: AppSpacing.md),
          SkeletonBox(width: 160, height: 20),
          SizedBox(height: AppSpacing.xs),
          SkeletonBox(width: 200, height: 14),
          SizedBox(height: AppSpacing.md),
          SkeletonBox(width: double.infinity, height: 48, borderRadius: 12),
        ],
      ),
    );
  }
}
