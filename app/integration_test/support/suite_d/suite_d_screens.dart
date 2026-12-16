// Suite D (#435) route and scroll helpers for the content screens (CON-01).
//
// Help tips (search-scan.md §7.3) and the weekly tip (community-hub.md §7.2)
// have no in-app entry point by spec, so CON-01 pushes them on the app's own
// navigator with [pushOnAppNavigator].
import 'dart:async';

import 'package:app/screens/main_container.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../harness/e2e_waits.dart';

/// Pushes [screen] on the navigator that hosts [MainContainer] and waits
/// until it is shown.
Future<void> pushOnAppNavigator(WidgetTester tester, Widget screen) async {
  unawaited(
    Navigator.of(tester.element(find.byType(MainContainer))).push(
      MaterialPageRoute<void>(builder: (_) => screen),
    ),
  );
  await tester.pump();
  await pumpUntilFound(tester, find.byType(screen.runtimeType));
  await settle(tester);
}

/// Drags the first [Scrollable] under [within] until nothing is left below.
///
/// Returns early if [within] has no [Scrollable]; fails after 50 drags.
Future<void> scrollToEnd(WidgetTester tester, Finder within) async {
  final scrollable = find.descendant(
    of: within,
    matching: find.byType(Scrollable),
  );
  if (scrollable.evaluate().isEmpty) return;
  ScrollPosition position() =>
      tester.state<ScrollableState>(scrollable.first).position;
  for (var i = 0; i < 50; i++) {
    if (position().extentAfter <= 0) return;
    await tester.drag(scrollable.first, const Offset(0, -600));
    await settle(tester);
  }
  if (position().extentAfter > 0) {
    throw TestFailure('not at the end of $within after 50 drags');
  }
}

/// Fails if the framework reported an error (overflow, build error) so far.
void expectNoFrameworkErrors(WidgetTester tester, String where) =>
    expect(tester.takeException(), isNull, reason: where);
