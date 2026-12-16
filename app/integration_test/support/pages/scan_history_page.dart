// Suite D (#435): scan history (nav-drawer-user.md §3 row 2).
import 'package:app/models/allergen.dart';
import 'package:app/screens/drawer_user_screen.dart';
import 'package:app/screens/scan_history_screen.dart';
import 'package:app/widgets/status_badge.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../harness/e2e_waits.dart';
import '../suite_d/suite_d_screens.dart' as screens;
import 'main_shell_page.dart';

final class ScanHistoryPage {
  ScanHistoryPage(this.tester);

  final WidgetTester tester;

  Finder get screen => find.byType(ScanHistoryScreen);

  Finder name(String nameHe) =>
      find.descendant(of: screen, matching: find.text(nameHe));

  Future<void> open() async {
    await MainShellPage(tester)
        .openDrawerDestination(DrawerDestination.scanHistory);
    await pumpUntilGone(
      tester,
      find.descendant(
        of: screen,
        matching: find.byType(CircularProgressIndicator),
      ),
    );
  }

  /// The history row that shows [nameHe].
  Finder row(String nameHe) =>
      find.ancestor(of: name(nameHe), matching: find.byType(Row)).first;

  AllergenStatus statusOf(String nameHe) => tester
      .widget<StatusBadge>(
        find.descendant(of: row(nameHe), matching: find.byType(StatusBadge)),
      )
      .status;

  /// The row's relative-time label (its last [Text]).
  String timeOf(String nameHe) => tester
      .widget<Text>(
        find.descendant(of: row(nameHe), matching: find.byType(Text)).last,
      )
      .data!;

  /// The [candidates] shown on the screen, top to bottom.
  List<String> namesInOrder(Iterable<String> candidates) {
    final shown = [
      for (final c in candidates)
        if (name(c).evaluate().isNotEmpty) c,
    ];
    shown.sort(
      (a, b) => tester
          .getTopLeft(name(a))
          .dy
          .compareTo(tester.getTopLeft(name(b)).dy),
    );
    return shown;
  }

  Future<void> scrollToEnd() => screens.scrollToEnd(tester, screen);
}
