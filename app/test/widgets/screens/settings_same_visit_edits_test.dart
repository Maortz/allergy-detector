import 'package:app/core/app_keys.dart';
import 'package:app/models/allergen.dart';
import 'package:app/models/product.dart';
import 'package:app/models/user_profile.dart';
import 'package:app/screens/allergen_management_screen.dart';
import 'package:app/screens/drawer_user_screen.dart';
import 'package:app/screens/home_screen.dart';
import 'package:app/screens/main_container.dart';
import 'package:app/screens/settings_screen.dart';
import 'package:app/services/scan_history_service.dart';
import 'package:app/widgets/allergen_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Issue #704: Settings is a pushed route built once. Every change made in one
/// visit (allergy screen, filter level, profile sheet) must start from the
/// newest profile, so no change writes back an older value of another part.

const _gluten = Allergen(id: 'gluten', nameHe: 'גלוטן');
const _milk = Allergen(id: 'milk', nameHe: 'חלב');
const _eggs = Allergen(id: 'eggs', nameHe: 'ביצים');
const _catalog = [_gluten, _milk, _eggs];

final _milkDrink = Product(
  id: 'p-milk',
  nameHe: 'משקה חלב',
  verified: true,
  allergens: [
    ProductAllergen(
      allergenId: 'milk',
      allergenNameHe: 'חלב',
      severity: 'contains',
    ),
  ],
);

const _start = UserProfile(
  hasCompletedOnboarding: true,
  displayName: 'דנה',
  selectedAllergenIds: {'gluten'},
);

/// Keeps the profile like AppShell: every update replaces it and rebuilds
/// MainContainer. [saved] records every update in order.
class _Host extends StatefulWidget {
  const _Host({required this.initial, required this.saved});

  final UserProfile initial;
  final List<UserProfile> saved;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  late UserProfile _profile = widget.initial;

  @override
  Widget build(BuildContext context) {
    return MainContainer(
      userProfile: _profile,
      allergens: _catalog,
      onProfileUpdated: (p) {
        widget.saved.add(p);
        setState(() => _profile = p);
      },
    );
  }
}

/// Drives animations frame by frame. Never `pumpAndSettle` here: the Scan
/// tab's laser animation repeats forever.
Future<void> _frames(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _pump(
  WidgetTester tester,
  List<UserProfile> saved, {
  UserProfile initial = _start,
}) async {
  await tester.binding.setSurfaceSize(const Size(440, 950));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(home: _Host(initial: initial, saved: saved)),
  );
  await _frames(tester);
}

Future<void> _openSettings(WidgetTester tester) async {
  tester.firstState<ScaffoldState>(find.byType(Scaffold)).openDrawer();
  await _frames(tester);
  await tester.tap(
    find.byKey(
      ValueKey<String>(AppKeys.userDrawerRow(DrawerDestination.profile.name)),
    ),
  );
  await _frames(tester);
}

Future<void> _tapInSettings(WidgetTester tester, String text) async {
  final f = find.descendant(
    of: find.byType(SettingsScreen),
    matching: find.text(text),
  );
  await tester.ensureVisible(f);
  await tester.tap(f);
  await _frames(tester);
}

Future<void> _openAllergies(WidgetTester tester) =>
    _tapInSettings(tester, 'נהל אלרגיות');

Future<void> _toggle(WidgetTester tester, String nameHe) async {
  await tester.tap(
    find.descendant(
      of: find.byType(AllergenManagementScreen),
      matching: find.text(nameHe),
    ),
  );
  await _frames(tester);
}

Future<void> _back(WidgetTester tester) async {
  await tester.pageBack();
  await _frames(tester);
}

Future<void> _editName(WidgetTester tester, String name) async {
  await _tapInSettings(tester, 'ערוך פרופיל');
  await tester.enterText(
    find
        .descendant(
          of: find.byType(BottomSheet),
          matching: find.byType(TextField),
        )
        .first,
    name,
  );
  await tester.tap(find.text('שמור'));
  await _frames(tester);
}

AllergenStatus _homeVerdict(WidgetTester tester) =>
    tester.widget<HomeScreen>(find.byType(HomeScreen)).recentActivity!.single
        .status;

bool _selected(WidgetTester tester, String nameHe) => tester
    .widget<AllergenCard>(
      find.ancestor(of: find.text(nameHe), matching: find.byType(AllergenCard)),
    )
    .isSelected;

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    // One checked product that contains milk in the home feed.
    await ScanHistoryService.record(_milkDrink, _start);
  });

  group('one visit to Settings keeps every change (#704)', () {
    testWidgets('case A: an allergy added, then a filter change', (
      tester,
    ) async {
      final saved = <UserProfile>[];
      await _pump(tester, saved);
      await _openSettings(tester);
      await _openAllergies(tester);
      await _toggle(tester, 'חלב');
      await _back(tester);
      await _tapInSettings(tester, 'בטוח לחלוטין ללא חשש עקבות');

      expect(saved.last.selectedAllergenIds, {'gluten', 'milk'});
      expect(saved.last.productFilterLevel, ProductFilterLevel.safeOnly);
      expect(saved.last.statusFor(_milkDrink), AllergenStatus.avoid);
      await _back(tester); // leave Settings
      expect(_homeVerdict(tester), AllergenStatus.avoid);
    });

    testWidgets(
      'case B: the allergy screen opened again shows the current selection',
      (tester) async {
        final saved = <UserProfile>[];
        await _pump(tester, saved);
        await _openSettings(tester);
        await _openAllergies(tester);
        await _toggle(tester, 'חלב');
        await _back(tester);
        await _openAllergies(tester);

        expect(find.text('אלרגנים פעילים: 2'), findsOneWidget);
        expect(_selected(tester, 'חלב'), isTrue);
        await _toggle(tester, 'ביצים');
        expect(saved.last.selectedAllergenIds, {'gluten', 'milk', 'eggs'});
        await _back(tester); // leave the allergy screen
        await _back(tester); // leave Settings
        expect(_homeVerdict(tester), AllergenStatus.avoid);
      },
    );

    testWidgets('case C: an allergy added, then the name changed', (
      tester,
    ) async {
      final saved = <UserProfile>[];
      await _pump(tester, saved);
      await _openSettings(tester);
      await _openAllergies(tester);
      await _toggle(tester, 'חלב');
      await _back(tester);
      await _editName(tester, 'נועה');

      expect(saved.last.displayName, 'נועה');
      expect(saved.last.selectedAllergenIds, {'gluten', 'milk'});
      expect(saved.last.statusFor(_milkDrink), AllergenStatus.avoid);
    });

    testWidgets('removed allergen stays removed after a filter change', (
      tester,
    ) async {
      final saved = <UserProfile>[];
      await _pump(
        tester,
        saved,
        initial: _start.copyWith(selectedAllergenIds: {'gluten', 'milk'}),
      );
      await _openSettings(tester);
      await _openAllergies(tester);
      await _toggle(tester, 'ביצים'); // on
      await _toggle(tester, 'ביצים'); // off again
      await _toggle(tester, 'חלב'); // removes milk
      await _back(tester);
      await _tapInSettings(tester, 'לא בטוח מכיל אלרגנים');

      expect(saved.last.selectedAllergenIds, {'gluten'});
      expect(saved.last.productFilterLevel, ProductFilterLevel.showAll);
      expect(saved.last.statusFor(_milkDrink), AllergenStatus.safe);
    });

    testWidgets('filter chosen first is kept when an allergen is added', (
      tester,
    ) async {
      final saved = <UserProfile>[];
      await _pump(tester, saved);
      await _openSettings(tester);
      await _tapInSettings(tester, 'בטוח לחלוטין ללא חשש עקבות');
      await _openAllergies(tester);
      await _toggle(tester, 'חלב');

      expect(saved.last.productFilterLevel, ProductFilterLevel.safeOnly);
      expect(saved.last.selectedAllergenIds, {'gluten', 'milk'});
    });

    testWidgets('name changed first is kept when an allergen is added', (
      tester,
    ) async {
      final saved = <UserProfile>[];
      await _pump(tester, saved);
      await _openSettings(tester);
      await _editName(tester, 'נועה');
      await _openAllergies(tester);
      await _toggle(tester, 'חלב');

      expect(saved.last.displayName, 'נועה');
      expect(saved.last.selectedAllergenIds, {'gluten', 'milk'});
    });
  });
}
