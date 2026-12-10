import 'package:app/core/app_locale.dart';
import 'package:app/core/app_services_scope.dart';
import 'package:app/e2e/e2e_app_services.dart';
import 'package:app/e2e/manual_clock.dart';
import 'package:app/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Theme axis of the golden matrix (issue #436).
enum GoldenTheme {
  light(ThemeMode.light),
  dark(ThemeMode.dark);

  const GoldenTheme(this.mode);

  final ThemeMode mode;
}

/// Viewport axis of the golden matrix (issue #436). `wide` crosses
/// `AppBreakpoints.twoColumn` (600 dp).
enum GoldenSize {
  phone(Size(390, 844)),
  wide(Size(1024, 768));

  const GoldenSize(this.logicalSize);

  final Size logicalSize;
}

/// One cell of the golden matrix.
///
/// There is no text-direction axis: the app is RTL only, and every golden
/// renders RTL from the Hebrew locale (see [AppLocale]).
@immutable
class GoldenVariant {
  const GoldenVariant({required this.theme, required this.size});

  final GoldenTheme theme;
  final GoldenSize size;

  /// Every theme × size combination.
  static const List<GoldenVariant> matrix = <GoldenVariant>[
    GoldenVariant(theme: GoldenTheme.light, size: GoldenSize.phone),
    GoldenVariant(theme: GoldenTheme.dark, size: GoldenSize.phone),
    GoldenVariant(theme: GoldenTheme.light, size: GoldenSize.wide),
    GoldenVariant(theme: GoldenTheme.dark, size: GoldenSize.wide),
  ];

  /// Secondary states: light + dark on phone only (matrix rule, #437).
  static const List<GoldenVariant> phoneThemes = <GoldenVariant>[
    GoldenVariant(theme: GoldenTheme.light, size: GoldenSize.phone),
    GoldenVariant(theme: GoldenTheme.dark, size: GoldenSize.phone),
  ];

  /// `<theme>__<size>`.
  String get suffix => '${theme.name}__${size.name}';
}

/// Golden PNG path, relative to the calling test file in `test/goldens/`:
/// `images/<screen>__<state>__<theme>__<size>.png`.
String goldenPath(String screen, String state, GoldenVariant variant) =>
    'images/${screen}__${state}__${variant.suffix}.png';

/// Pins "now" for every golden (greeting, relative times, tips).
final DateTime goldenNow = DateTime.utc(2026, 1, 15, 9);

const Key _goldenBoundaryKey = ValueKey<String>('golden-boundary');

/// `testWidgets` for goldens: renders real elevation shadows.
///
/// flutter_test defaults `debugDisableShadows` to true (shadows become solid
/// black outlines) for cross-platform stability. Goldens here are Linux-only
/// (docs/testing/goldens.md), so real shadows stay deterministic. The flag is
/// restored before the test ends: the binding's invariant check requires it.
void goldenTest(
  String description,
  Future<void> Function(WidgetTester tester) body,
) {
  testWidgets(description, (tester) async {
    debugDisableShadows = false;
    try {
      await body(tester);
    } finally {
      debugDisableShadows = true;
    }
  });
}

/// Fixed frame advance for states that never settle (shimmer, spinners).
const Duration goldenFrameStep = Duration(milliseconds: 300);

/// Pumps [child] inside the production theme + Hebrew localizations, under
/// hermetic [E2EAppServices] (no camera, frozen laser, fixed clock), at the
/// variant's viewport, then waits for images and settles.
///
/// Settling is safe ONLY because [E2EAppServices.freezeAnimations] stops the
/// Scan-tab laser (`SearchScanScreen`) from repeating. Loading states (shimmer
/// `SkeletonBox`, indeterminate spinners) never settle: they pass
/// `settle: false`, which renders one fixed frame via [pumpGoldenFrame].
Future<void> pumpGolden(
  WidgetTester tester,
  Widget child, {
  required GoldenVariant variant,
  bool settle = true,
}) async {
  tester.view.physicalSize = variant.size.logicalSize;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    AppServicesScope(
      services: E2EAppServices(clock: ManualClock(goldenNow)),
      child: RepaintBoundary(
        key: _goldenBoundaryKey,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          // The Hebrew locale makes MaterialApp install an RTL
          // Directionality above its Navigator, as in production.
          locale: AppLocale.locale,
          supportedLocales: AppLocale.supportedLocales,
          localizationsDelegates: AppLocale.localizationsDelegates,
          theme: buildAppTheme(),
          darkTheme: buildDarkAppTheme(),
          themeMode: variant.theme.mode,
          home: child,
        ),
      ),
    ),
  );
  if (settle) {
    await settleGolden(tester);
  } else {
    await pumpGoldenFrame(tester);
  }
}

/// Settles, resolves images, settles again (the default [pumpGolden] path).
Future<void> settleGolden(WidgetTester tester) async {
  await tester.pumpAndSettle();
  await _precacheImages(tester);
  await tester.pumpAndSettle();
}

/// One fixed frame for states that never settle: pump, resolve images, then
/// advance [goldenFrameStep].
Future<void> pumpGoldenFrame(WidgetTester tester) async {
  await tester.pump();
  await _precacheImages(tester);
  await tester.pump(goldenFrameStep);
}

/// Asset images decode on real I/O, which never completes inside the test's
/// fake-async zone; resolve them for real so they render in the golden.
Future<void> _precacheImages(WidgetTester tester) async {
  final elements = find.byType(Image).evaluate().toList();
  if (elements.isEmpty) return;
  await tester.runAsync(() async {
    for (final element in elements) {
      final image = element.widget as Image;
      await precacheImage(image.image, element);
    }
  });
}

/// Compares the pumped screen against `images/<screen>__<state>__…png`.
Future<void> expectGolden(
  String screen,
  String state,
  GoldenVariant variant,
) {
  return expectLater(
    find.byKey(_goldenBoundaryKey),
    matchesGoldenFile(goldenPath(screen, state, variant)),
  );
}

/// One declarative golden state of a screen (issue #437).
@immutable
class GoldenCase {
  const GoldenCase(
    this.state,
    this.build, {
    this.variants = GoldenVariant.matrix,
    this.prepare,
    this.arrange,
    this.settle = true,
  });

  /// `<state>` segment of the PNG name.
  final String state;

  /// Builds the widget under test (a fresh instance per variant).
  final Widget Function() build;

  /// Primary states use the full [GoldenVariant.matrix]; secondary states use
  /// [GoldenVariant.phoneThemes].
  final List<GoldenVariant> variants;

  /// Runs before pumping (e.g. seeding SharedPreferences).
  final Future<void> Function()? prepare;

  /// Runs after pumping; must leave the tree settled or on a fixed frame.
  final Future<void> Function(WidgetTester tester)? arrange;

  /// False for states that never settle: [pumpGolden] uses [pumpGoldenFrame].
  final bool settle;
}

/// One [goldenTest] per case × variant, named
/// `'<screen> <state> <theme>__<size>'`, compared against
/// `images/<screen>__<state>__<theme>__<size>.png`.
void goldenCases(String screen, List<GoldenCase> cases) {
  for (final c in cases) {
    for (final v in c.variants) {
      goldenTest('$screen ${c.state} ${v.suffix}', (tester) async {
        await c.prepare?.call();
        await pumpGolden(tester, c.build(), variant: v, settle: c.settle);
        await c.arrange?.call(tester);
        await expectGolden(screen, c.state, v);
      });
    }
  }
}
