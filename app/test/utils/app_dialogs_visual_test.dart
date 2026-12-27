import 'package:app/theme/app_colors.dart';
import 'package:app/theme/app_theme.dart';
import 'package:app/theme/app_typography.dart';
import 'package:app/utils/app_dialogs.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Issue #482: the shared confirmation dialogs follow `_dialogs.md`
/// "Visual conventions (all dialogs)" — title `AppTypography.titleSm`
/// (Public Sans SemiBold 16 pt) in `onSurface`, body `AppTypography.bodySm`
/// (Inter Regular 14 pt) in `onSurfaceVariant`, a white
/// (`surfaceContainerLowest`) surface in light, and the action row at the
/// RTL start (right edge), cancel rightmost.
typedef _DialogCase = ({
  String name,
  void Function(BuildContext) open,
  String title,
  String body,
  String cancel,
  String confirm,
});

final List<_DialogCase> _cases = <_DialogCase>[
  (
    name: 'D-1 wizard exit',
    open: (c) => showWizardExitDialog(c),
    title: 'לצאת מהוספת מוצר?',
    body: 'הנתונים שהזנת לא יישמרו.',
    cancel: 'המשך עריכה',
    confirm: 'צא',
  ),
  (
    name: 'D-2 logout (signed in)',
    open: (c) => showLogoutDialog(c, keepsProfile: true, onConfirmed: () {}),
    title: 'התנתק מהחשבון?',
    body: 'כל הגדרות הפרופיל ישמרו במכשיר. תוכל להתחבר שוב בכל עת.',
    cancel: 'ביטול',
    confirm: 'התנתק',
  ),
  (
    name: 'D-2 logout (guest)',
    open: (c) => showLogoutDialog(c, keepsProfile: false, onConfirmed: () {}),
    title: 'התנתק מהחשבון?',
    body: 'הפרופיל והאלרגנים שלך יימחקו מהמכשיר. '
        'כדי לשמור אותם, אפשר להתחבר קודם עם קוד במייל.',
    cancel: 'ביטול',
    confirm: 'התנתק',
  ),
  (
    name: 'D-3 brand delete',
    open: (c) => showBrandDeleteDialog(c),
    title: 'האם למחוק את המותג?',
    body: 'פעולה זו אינה ניתנת לביטול. '
        'מוצרים המקושרים למותג יישארו במאגר אך יסומנו ללא מותג.',
    cancel: 'ביטול',
    confirm: 'מחק',
  ),
];

Future<void> _open(
  WidgetTester tester,
  _DialogCase c,
  ThemeData theme,
) async {
  await tester.pumpWidget(MaterialApp(
    theme: theme,
    home: Builder(
      builder: (ctx) => Scaffold(
        body: Center(
          child: TextButton(
            onPressed: () => c.open(ctx),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

/// The dialog's own surface: the first [Material] under the [AlertDialog]
/// (the action buttons' Materials sit deeper).
Rect _surface(WidgetTester tester) => tester.getRect(
      find
          .descendant(
            of: find.byType(AlertDialog),
            matching: find.byType(Material),
          )
          .first,
    );

Rect _button(WidgetTester tester, String label) => tester.getRect(
      find.ancestor(of: find.text(label), matching: find.byType(TextButton)),
    );

void main() {
  for (final c in _cases) {
    group('${c.name} visual conventions (#482)', () {
      testWidgets('title is AppTypography.titleSm in onSurface',
          (tester) async {
        await _open(tester, c, buildAppTheme());
        final scheme =
            Theme.of(tester.element(find.byType(AlertDialog))).colorScheme;
        final style = tester.widget<Text>(find.text(c.title)).style;
        expect(style?.fontFamily, AppTypography.titleSm.fontFamily);
        expect(style?.fontSize, 16);
        expect(style?.fontWeight, FontWeight.w600);
        expect(style?.height, 24 / 16);
        expect(style?.color, scheme.onSurface);
      });

      testWidgets('body is AppTypography.bodySm in onSurfaceVariant',
          (tester) async {
        await _open(tester, c, buildAppTheme());
        final scheme =
            Theme.of(tester.element(find.byType(AlertDialog))).colorScheme;
        final style = tester.widget<Text>(find.text(c.body)).style;
        expect(style?.fontFamily, AppTypography.bodySm.fontFamily);
        expect(style?.fontSize, 14);
        expect(style?.fontWeight, FontWeight.w400);
        expect(style?.color, scheme.onSurfaceVariant);
      });

      testWidgets('light surface is white (surfaceContainerLowest)',
          (tester) async {
        await _open(tester, c, buildAppTheme());
        final dialog = tester.widget<AlertDialog>(find.byType(AlertDialog));
        expect(dialog.backgroundColor, AppColors.surfaceContainerLowest);
        expect(dialog.backgroundColor, const Color(0xFFFFFFFF));
      });

      testWidgets('dark surface stays the raised surfaceContainerHighest',
          (tester) async {
        await _open(tester, c, buildDarkAppTheme());
        final dialog = tester.widget<AlertDialog>(find.byType(AlertDialog));
        expect(dialog.backgroundColor, AppDarkColors.surfaceContainerHighest);
        final style = tester.widget<Text>(find.text(c.title)).style;
        expect(style?.color, AppDarkColors.onSurface);
      });

      testWidgets('actions sit at the RTL start (right), cancel rightmost',
          (tester) async {
        await _open(tester, c, buildAppTheme());
        final surface = _surface(tester);
        final cancel = _button(tester, c.cancel);
        final confirm = _button(tester, c.confirm);
        expect(cancel.right, moreOrLessEquals(surface.right - 8, epsilon: 1));
        expect(confirm.right, lessThanOrEqualTo(cancel.left));
        // Free space is left on the RTL end (left), not on the start.
        expect(confirm.left, greaterThan(surface.left + 8 + 1));
      });
    });
  }
}
