import 'dart:async';

import 'package:app/models/add_product_origin.dart';
import 'package:app/models/user_profile.dart';
import 'package:app/screens/add_product_screen.dart';
import 'package:app/screens/community_screen.dart';
import 'package:app/screens/main_container.dart';
import 'package:app/screens/search_scan_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Issue #643: the Scan tab's not-found sheet opens the add-product wizard
/// through the same [MainContainer] entry as the Community tab, with the
/// barcode filled in, and the flow returns to the Scan tab.
// Never pumpAndSettle here: the Scan tab's laser animation repeats forever.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

const _barcode = '7290000000091';

Future<MainContainerState> _pumpOnScanTab(WidgetTester tester) async {
  await tester.pumpWidget(MaterialApp(
    home: MainContainer(
      userProfile: const UserProfile(hasCompletedOnboarding: true),
      allergens: const [],
      onProfileUpdated: (_) {},
    ),
  ));
  final state = tester.state<MainContainerState>(find.byType(MainContainer));
  state.setActiveTab(1);
  await _settle(tester);
  return state;
}

/// Calls the Scan tab's `onAddProduct`; [onFlowDone] runs when its future
/// completes, which is when the wizard closes.
Future<void> _addFromScan(
  WidgetTester tester, {
  VoidCallback? onFlowDone,
}) async {
  final flow = tester
      .widget<SearchScanScreen>(find.byType(SearchScanScreen, skipOffstage: false))
      .onAddProduct!(_barcode);
  unawaited(flow.whenComplete(() => onFlowDone?.call()));
  await _settle(tester);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('Scan "הוספת המוצר" opens the wizard with the barcode',
      (tester) async {
    await _pumpOnScanTab(tester);
    await _addFromScan(tester);

    final wizard =
        tester.widget<AddProductWizard>(find.byType(AddProductWizard));
    expect(wizard.initialBarcode, _barcode);
    expect(wizard.origin, AddProductOrigin.scan);
    expect(find.text(_barcode), findsOneWidget);
  });

  testWidgets('leaving the wizard lands back on the Scan tab', (tester) async {
    final state = await _pumpOnScanTab(tester);
    var flowDone = false;
    await _addFromScan(tester, onFlowDone: () => flowDone = true);
    // onAddProduct's future spans the wizard, so the Scan tab stays busy.
    expect(flowDone, isFalse);

    await tester.tap(find.byTooltip(AddProductWizardState.wizardCloseTooltip));
    await _settle(tester);

    expect(find.byType(AddProductWizard), findsNothing);
    expect(state.currentIndex, 1);
    expect(flowDone, isTrue);
  });

  testWidgets('finishing the wizard returns to the Scan tab', (tester) async {
    final state = await _pumpOnScanTab(tester);
    await _addFromScan(tester);

    tester
        .widget<AddProductWizard>(find.byType(AddProductWizard))
        .onReturnToCommunity!();
    await _settle(tester);

    expect(find.byType(AddProductWizard), findsNothing);
    expect(state.currentIndex, 1);
  });

  testWidgets('the Community entry is unchanged', (tester) async {
    final state = await _pumpOnScanTab(tester);
    tester
        .widget<CommunityScreen>(find.byType(CommunityScreen, skipOffstage: false))
        .onAddProductTap!();
    await _settle(tester);

    final wizard =
        tester.widget<AddProductWizard>(find.byType(AddProductWizard));
    expect(wizard.initialBarcode, isNull);
    expect(wizard.origin, AddProductOrigin.community);

    wizard.onReturnToCommunity!();
    await _settle(tester);
    expect(state.currentIndex, 2);
  });
}
