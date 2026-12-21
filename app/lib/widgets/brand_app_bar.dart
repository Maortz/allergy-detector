import 'package:flutter/material.dart';

import '../core/app_keys.dart';
import '../models/user_profile.dart';
import '../theme/app_spacing.dart';
import '../theme/app_typography.dart';
import 'e2e_target.dart';
import 'profile_avatar.dart';

/// Brand-bar variant of the shared app bar
/// (`_components-glossary.md#app-bar`, DD-8).
///
/// RTL layout: the "בטוח לאכול" brand text sits on the leading (right) side;
/// the `menu` button and then a 36 pt [ProfileAvatar] (outermost) sit on the
/// trailing (left) side.
///
/// The menu opens the enclosing [Scaffold]'s `drawer` (the user and the
/// admin drawer both use that slot, so under RTL they slide in from the
/// right, #480), falling back to its `endDrawer` if that is all it has. It
/// is shown only when the [Scaffold] has one of the two, so a pushed route
/// with no drawer (e.g. Add Product Success, #474) shows brand + avatar
/// without a dead button. Because [AppBar.actions] is set and
/// `automaticallyImplyLeading` is false, the [AppBar] injects no second
/// drawer or end-drawer button.
///
/// When [onProfilePressed] is null the avatar is decorative (not a button).
///
/// Surface: the theme's app-bar background (white in light, glossary
/// `#app-bar`) with a 1 pt `outlineVariant` bottom hairline (#557).
class BrandAppBar extends StatelessWidget implements PreferredSizeWidget {
  const BrandAppBar({
    super.key,
    this.profile,
    this.onProfilePressed,
    this.leading,
  });

  static const String brandText = 'בטוח לאכול';
  static const String menuTooltip = 'תפריט';
  static const String profileTooltip = 'פרופיל';
  static const double avatarSize = 36;

  final UserProfile? profile;

  /// Called when the avatar is tapped. Null makes the avatar decorative.
  final VoidCallback? onProfilePressed;

  /// Optional leading widget (RTL: right of the brand text), e.g. a
  /// [BackButton] on a pushed route that has no drawer to leave by (#481).
  /// Null keeps the bar without a leading control.
  final Widget? leading;

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  void _openDrawer(BuildContext context) {
    final scaffold = Scaffold.of(context);
    if (scaffold.hasDrawer) {
      scaffold.openDrawer();
    } else {
      scaffold.openEndDrawer();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final Widget avatar = ExcludeSemantics(
      child: ProfileAvatar(
        avatarData: profile?.avatarData,
        initial: profile?.displayInitial,
        size: avatarSize,
      ),
    );
    final onProfilePressed = this.onProfilePressed;
    final scaffold = Scaffold.maybeOf(context);
    final hasMenu =
        scaffold != null && (scaffold.hasDrawer || scaffold.hasEndDrawer);
    return AppBar(
      automaticallyImplyLeading: false,
      leading: leading,
      centerTitle: false,
      // Surface comes from the theme's appBarTheme (white
      // surfaceContainerLowest in light, surfaceContainerLow in dark), like
      // the detail and wizard bars, plus a 1 pt outlineVariant bottom
      // hairline (glossary #app-bar, #557).
      shape: Border(bottom: BorderSide(color: colorScheme.outlineVariant)),
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      title: Text(
        brandText,
        style: AppTypography.labelMd.copyWith(color: colorScheme.primary),
      ),
      actions: [
        if (hasMenu)
          E2ETarget(
            id: AppKeys.navMenu,
            child: IconButton(
              icon: Icon(Icons.menu, color: colorScheme.onSurfaceVariant),
              // Screen-reader label for this icon-only control (a11y, #80).
              tooltip: menuTooltip,
              onPressed: () => _openDrawer(context),
            ),
          ),
        if (onProfilePressed != null)
          IconButton(
            tooltip: profileTooltip,
            onPressed: onProfilePressed,
            icon: avatar,
          )
        else
          Padding(
            padding: const EdgeInsets.all(AppSpacing.sm),
            child: avatar,
          ),
        const SizedBox(width: AppSpacing.sm),
      ],
    );
  }
}
