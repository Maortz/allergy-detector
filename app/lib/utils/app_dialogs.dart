import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_typography.dart';

// `_dialogs.md` "Visual conventions (all dialogs)".
const _shape = RoundedRectangleBorder(
  borderRadius: BorderRadius.all(Radius.circular(12)),
);
const _titlePadding = EdgeInsets.fromLTRB(24, 24, 24, 8);
const _contentPadding = EdgeInsets.fromLTRB(24, 0, 24, 16);
const _actionsPadding = EdgeInsets.fromLTRB(8, 0, 8, 8);

/// D-1 · wizard exit confirmation. Resolves to `true` when the user exits.
Future<bool> showWizardExitDialog(BuildContext context) async {
  final result = await showDialog<bool>(
    context: context,
    barrierDismissible: true,
    builder: (ctx) => _ConfirmDialog(
      title: 'לצאת מהוספת מוצר?',
      body: 'הנתונים שהזנת לא יישמרו.',
      cancelLabel: 'המשך עריכה',
      confirmLabel: 'צא',
      onCancel: () => Navigator.pop(ctx, false),
      onConfirm: () => Navigator.pop(ctx, true),
    ),
  );
  return result ?? false;
}

/// D-2 body for an account whose logout keeps the local profile (#674).
const logoutBodyKeepsProfile =
    'כל הגדרות הפרופיל ישמרו במכשיר. תוכל להתחבר שוב בכל עת.';

/// D-2 body for an account whose logout clears the local profile (#674).
const logoutBodyClearsProfile =
    'הפרופיל והאלרגנים שלך יימחקו מהמכשיר. '
    'כדי לשמור אותם, אפשר להתחבר קודם עם קוד במייל.';

/// D-2 · logout confirmation. Calls [onConfirmed] after the dialog closes on
/// "התנתק". [keepsProfile] picks the body: pass `logoutKeepsProfile(account)`
/// so the text matches what `performLogout` does.
Future<void> showLogoutDialog(
  BuildContext context, {
  required bool keepsProfile,
  required VoidCallback onConfirmed,
}) async {
  await showDialog<void>(
    context: context,
    barrierDismissible: true,
    builder: (ctx) => _ConfirmDialog(
      title: 'התנתק מהחשבון?',
      body: keepsProfile ? logoutBodyKeepsProfile : logoutBodyClearsProfile,
      cancelLabel: 'ביטול',
      confirmLabel: 'התנתק',
      onCancel: () => Navigator.pop(ctx),
      onConfirm: () {
        Navigator.pop(ctx);
        onConfirmed();
      },
    ),
  );
}

/// D-3 · brand delete confirmation. Resolves to `true` on "מחק".
Future<bool> showBrandDeleteDialog(BuildContext context) async {
  final result = await showDialog<bool>(
    context: context,
    barrierDismissible: true,
    builder: (ctx) => _ConfirmDialog(
      title: 'האם למחוק את המותג?',
      body:
          'פעולה זו אינה ניתנת לביטול. מוצרים המקושרים למותג יישארו במאגר אך יסומנו ללא מותג.',
      cancelLabel: 'ביטול',
      confirmLabel: 'מחק',
      onCancel: () => Navigator.pop(ctx, false),
      onConfirm: () => Navigator.pop(ctx, true),
    ),
  );
  return result ?? false;
}

/// The shared D-1/D-2/D-3 layout (`_dialogs.md`, #482): `titleSm` title in
/// `onSurface`, `bodySm` body in `onSurfaceVariant`, and the action row at
/// the RTL start (right edge) — cancel rightmost, the destructive confirm to
/// its left in `avoidText`.
///
/// The spec text writes the destructive colour as `#DC2626` (`avoid`); the
/// "Visual conventions" list records `avoidText` instead, because the dark
/// `avoid` (#EF4444) on the dark dialog surface (#323538) is about 3.3:1,
/// below WCAG AA for text.
class _ConfirmDialog extends StatelessWidget {
  const _ConfirmDialog({
    required this.title,
    required this.body,
    required this.cancelLabel,
    required this.confirmLabel,
    required this.onCancel,
    required this.onConfirm,
  });

  final String title;
  final String body;
  final String cancelLabel;
  final String confirmLabel;
  final VoidCallback onCancel;
  final VoidCallback onConfirm;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        shape: _shape,
        backgroundColor: _surfaceOf(scheme),
        titlePadding: _titlePadding,
        contentPadding: _contentPadding,
        actionsPadding: _actionsPadding,
        actionsAlignment: MainAxisAlignment.start,
        title: Text(
          title,
          style: AppTypography.titleSm.copyWith(color: scheme.onSurface),
        ),
        content: Text(
          body,
          style: AppTypography.bodySm.copyWith(color: scheme.onSurfaceVariant),
        ),
        actions: [
          TextButton(
            style: TextButton.styleFrom(
              foregroundColor: scheme.onSurfaceVariant,
            ),
            onPressed: onCancel,
            child: Text(cancelLabel),
          ),
          TextButton(
            style: TextButton.styleFrom(
              foregroundColor: context.colors.avoidText,
            ),
            onPressed: onConfirm,
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
  }

  /// White (`surfaceContainerLowest`, #FFFFFF) in light, as the spec
  /// prescribes. The spec has no dark value; dark keeps the raised
  /// `surfaceContainerHighest` these dialogs already used, because the dark
  /// `surfaceContainerLowest` is darker than the page behind the scrim.
  static Color _surfaceOf(ColorScheme scheme) =>
      scheme.brightness == Brightness.dark
          ? scheme.surfaceContainerHighest
          : scheme.surfaceContainerLowest;
}
