import 'package:app/core/app_services_scope.dart';
import 'package:app/e2e/e2e_app_services.dart';
import 'package:app/e2e/manual_clock.dart';
import 'package:app/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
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
@immutable
class GoldenVariant {
  const GoldenVariant({
    required this.theme,
    required this.size,
    this.direction = TextDirection.rtl,
  });

  final GoldenTheme theme;
  final GoldenSize size;
  final TextDirection direction;

  /// Every theme × size combination, RTL (the app default).
  static const List<GoldenVariant> matrix = <GoldenVariant>[
    GoldenVariant(theme: GoldenTheme.light, size: GoldenSize.phone),
    GoldenVariant(theme: GoldenTheme.dark, size: GoldenSize.phone),
    GoldenVariant(theme: GoldenTheme.light, size: GoldenSize.wide),
    GoldenVariant(theme: GoldenTheme.dark, size: GoldenSize.wide),
  ];

  /// `<theme>__<size>`, plus an `__ltr` suffix for LTR variants. No pilot
  /// golden uses LTR yet: every screen forces RTL itself (#458).
  String get suffix {
    final base = '${theme.name}__${size.name}';
    return direction == TextDirection.ltr ? '${base}__ltr' : base;
  }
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

/// Pumps [child] inside the production theme + Hebrew localizations, under
/// hermetic [E2EAppServices] (no camera, frozen laser, fixed clock), at the
/// variant's viewport, then waits for images and settles.
///
/// `pumpAndSettle` is safe here ONLY because [E2EAppServices.freezeAnimations]
/// stops the Scan-tab laser (`SearchScanScreen`) from repeating.
Future<void> pumpGolden(
  WidgetTester tester,
  Widget child, {
  required GoldenVariant variant,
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
          locale: const Locale('he'),
          supportedLocales: const <Locale>[Locale('he')],
          localizationsDelegates: const <LocalizationsDelegate<Object>>[
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          theme: buildAppTheme(),
          darkTheme: buildDarkAppTheme(),
          themeMode: variant.theme.mode,
          builder: (context, app) =>
              Directionality(textDirection: variant.direction, child: app!),
          home: child,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await _precacheImages(tester);
  await tester.pumpAndSettle();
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
