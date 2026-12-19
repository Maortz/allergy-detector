import 'package:app/screens/admin_destination_screen.dart';
import 'package:app/screens/contact_screen.dart';
import 'package:app/screens/admin_navigation_drawer.dart';
import 'package:app/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Issue #477 / DD-15: app-bar titles sit on the RTL-leading (right) side,
/// never centred — by default from the theme, for any app bar that does not
/// set its own alignment.
void main() {
  test('light and dark themes default app-bar titles to not centred', () {
    expect(buildAppTheme().appBarTheme.centerTitle, isFalse);
    expect(buildDarkAppTheme().appBarTheme.centerTitle, isFalse);
  });

  testWidgets('an app bar with no explicit alignment right-aligns under RTL',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: buildAppTheme(),
      home: const Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(appBar: _PlainBar()),
      ),
    ));

    final bar = tester.getRect(find.byType(AppBar));
    final title = tester.getRect(find.text('כותרת'));
    expect(
      title.right,
      moreOrLessEquals(bar.right - NavigationToolbar.kMiddleSpacing,
          epsilon: 1),
    );
  });

  testWidgets('contact-us title is right-aligned, not centred', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: buildAppTheme(),
      home: const ContactScreen(),
    ));
    await tester.pump();

    expect(tester.widget<AppBar>(find.byType(AppBar)).centerTitle, isFalse);
  });

  testWidgets('admin destination title is right-aligned, not centred',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: buildAppTheme(),
      home: AdminDestinationScaffold(
        title: 'סטטיסטיקות',
        icon: Icons.bar_chart,
        description: 'בקרוב',
        destination: AdminDrawerDestination.values.first,
        onDestinationSelected: (_) {},
        onLogout: () {},
      ),
    ));
    await tester.pump();

    expect(tester.widget<AppBar>(find.byType(AppBar)).centerTitle, isFalse);
    final bar = tester.getRect(find.byType(AppBar));
    final title = tester.getRect(find.descendant(
        of: find.byType(AppBar), matching: find.text('סטטיסטיקות')));
    expect(title.center.dx, greaterThan(bar.center.dx));
  });
}

class _PlainBar extends StatelessWidget implements PreferredSizeWidget {
  const _PlainBar();

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) => AppBar(title: const Text('כותרת'));
}
