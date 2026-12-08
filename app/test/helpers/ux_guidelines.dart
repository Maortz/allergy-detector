import 'package:app/core/app_locale.dart';
import 'package:app/core/app_services_scope.dart';
import 'package:app/e2e/e2e_app_services.dart';
import 'package:app/e2e/manual_clock.dart';
import 'package:app/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

// Automated UX / accessibility guideline checks, one `testWidgets` per
// screen x theme x check (issue #438). Usage: see
// `test/a11y/ux_guidelines_test.dart`. A known violation is recorded with a
// [UxSkip] naming its tracking bug issue; the matchers are never weakened.

/// Theme axis: every check runs once per theme.
enum UxTheme {
  light(ThemeMode.light),
  dark(ThemeMode.dark);

  const UxTheme(this.mode);

  final ThemeMode mode;
}

/// One automated guideline.
enum UxCheck {
  /// Android minimum tap target (48x48 dp), via [androidTapTargetGuideline].
  tapTargets('tap targets are at least 48x48 dp'),

  /// Every tappable semantics node has a label or tooltip.
  labels('tappable widgets have a semantic label'),

  /// WCAG AA text contrast, via [textContrastGuideline].
  contrast('text contrast meets WCAG AA'),

  /// No layout overflow at 1.3x text on a 360 dp wide phone.
  textScale130('no overflow at 1.3x text scale, 360 dp wide'),

  /// No layout overflow at 2.0x text on a 360 dp wide phone.
  textScale200('no overflow at 2.0x text scale, 360 dp wide'),

  /// No layout overflow on a 320 dp wide phone.
  narrow320('no overflow at 320 dp wide'),

  /// Every pushed route and every Scaffold resolves RTL.
  rtlDirection('every route and Scaffold resolves RTL'),

  /// Forward chevrons render pointing left and back arrows pointing right.
  rtlChevrons('forward chevrons point left, back arrows point right');

  const UxCheck(this.description);

  final String description;
}

/// A known, tracked violation: skips [check] (for [theme] only, or both
/// themes when null). [issueUrl] must be the GitHub `bug` issue tracking it.
@immutable
class UxSkip {
  const UxSkip(this.check, this.issueUrl, {this.theme});

  final UxCheck check;
  final String issueUrl;
  final UxTheme? theme;

  bool appliesTo(UxCheck c, UxTheme t) =>
      c == check && (theme == null || theme == t);
}

/// Prepares a pumped screen before the checks run (opens a dialog, advances a
/// wizard...). Runs after the first settle; the harness settles again after.
typedef UxArrange = Future<void> Function(WidgetTester tester);

/// One screen (or one screen state) under test.
@immutable
class UxScreen {
  const UxScreen(
    this.name,
    this.build, {
    this.arrange,
    this.setUp,
    this.skips = const <UxSkip>[],
  });

  /// Stable id; matches the spec-tracker slug where one exists.
  final String name;

  /// Builds the screen. Called once per pump, so no state leaks across tests.
  final Widget Function() build;

  final UxArrange? arrange;

  /// Per-test setup (SharedPreferences / PackageInfo mocks).
  final Future<void> Function()? setUp;

  final List<UxSkip> skips;
}

/// Key on the subtree hosting [UxScreen.build]. [UxArrange] callbacks use
/// `tester.element(find.byKey(uxHostKey))` as the context for `showDialog`.
const Key uxHostKey = ValueKey<String>('ux-host');

/// The fixed "now" every check renders at (greeting, relative times, tips).
final DateTime uxNow = DateTime.utc(2026, 1, 15, 9);

/// Phone viewport for the semantics / RTL checks (390x844 dp, DPR 1).
const Size uxPhoneSize = Size(390, 844);

/// Tracks the routes on the navigator stack for [UxCheck.rtlDirection].
class UxRouteRecorder extends NavigatorObserver {
  final List<Route<dynamic>> routes = <Route<dynamic>>[];

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      routes.add(route);

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      routes.remove(route);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      routes.remove(route);

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    routes.remove(oldRoute);
    if (newRoute != null) routes.add(newRoute);
  }
}

/// Pumps [screen] the way production does: production light/dark themes, the
/// production locale config ([AppLocale], which is what makes every route
/// RTL) and hermetic [E2EAppServices] (no camera, frozen Scan laser, fixed
/// clock).
///
/// `pumpAndSettle` is safe here ONLY because
/// [E2EAppServices.freezeAnimations] stops the `SearchScanScreen` laser.
Future<UxRouteRecorder> pumpUxScreen(
  WidgetTester tester,
  UxScreen screen, {
  required UxTheme theme,
  Size size = uxPhoneSize,
  double textScale = 1.0,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  final recorder = UxRouteRecorder();
  await tester.pumpWidget(
    AppServicesScope(
      services: E2EAppServices(clock: ManualClock(uxNow)),
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        locale: AppLocale.locale,
        supportedLocales: AppLocale.supportedLocales,
        localizationsDelegates: AppLocale.localizationsDelegates,
        navigatorObservers: <NavigatorObserver>[recorder],
        theme: buildAppTheme(),
        darkTheme: buildDarkAppTheme(),
        themeMode: theme.mode,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: KeyedSubtree(key: uxHostKey, child: screen.build()),
      ),
    ),
  );
  await tester.pumpAndSettle();
  final arrange = screen.arrange;
  if (arrange != null) {
    await arrange(tester);
    await tester.pumpAndSettle();
  }
  return recorder;
}

/// Runs [check] for [screen] in [theme] and returns every violation found
/// (empty = pass). Never throws on a violation, so it is unit-testable.
Future<List<String>> uxViolations(
  WidgetTester tester,
  UxScreen screen,
  UxCheck check,
  UxTheme theme,
) async {
  switch (check) {
    case UxCheck.tapTargets:
      return _guidelineViolations(
        tester,
        screen,
        theme,
        androidTapTargetGuideline,
      );
    case UxCheck.labels:
      return _guidelineViolations(
        tester,
        screen,
        theme,
        labeledTapTargetGuideline,
      );
    case UxCheck.contrast:
      return _guidelineViolations(tester, screen, theme, textContrastGuideline);
    case UxCheck.textScale130:
      return _layoutErrors(
        tester,
        screen,
        theme,
        size: const Size(360, 800),
        textScale: 1.3,
      );
    case UxCheck.textScale200:
      return _layoutErrors(
        tester,
        screen,
        theme,
        size: const Size(360, 800),
        textScale: 2.0,
      );
    case UxCheck.narrow320:
      return _layoutErrors(
        tester,
        screen,
        theme,
        size: const Size(320, 800),
        textScale: 1.0,
      );
    case UxCheck.rtlDirection:
      final recorder = await _pumpIgnoringOverflow(tester, screen, theme);
      return _rtlDirectionViolations(recorder);
    case UxCheck.rtlChevrons:
      await _pumpIgnoringOverflow(tester, screen, theme);
      return _chevronViolations();
  }
}

/// Declares one `testWidgets` per theme x [UxCheck] for [screen]. A check
/// covered by [UxScreen.skips] is reported as skipped, with its issue URL in
/// the test name, instead of run.
void uxGuidelineTests(UxScreen screen) {
  group('UX guidelines: ${screen.name}', () {
    final screenSetUp = screen.setUp;
    if (screenSetUp != null) setUp(screenSetUp);

    for (final theme in UxTheme.values) {
      for (final check in UxCheck.values) {
        final skip = screen.skips
            .where((s) => s.appliesTo(check, theme))
            .firstOrNull;
        final name = '[${theme.name}] ${check.description}';
        testWidgets(
          skip == null ? name : '$name (known issue: ${skip.issueUrl})',
          (tester) async {
            final violations = await uxViolations(tester, screen, check, theme);
            expect(
              violations,
              isEmpty,
              reason: '${screen.name} [${theme.name}] ${check.description}',
            );
          },
          skip: skip != null,
        );
      }
    }
  });
}

// ---------------------------------------------------------------------------
// Check implementations
// ---------------------------------------------------------------------------

Future<List<String>> _guidelineViolations(
  WidgetTester tester,
  UxScreen screen,
  UxTheme theme,
  AccessibilityGuideline guideline,
) async {
  final semantics = tester.ensureSemantics();
  try {
    await _pumpIgnoringOverflow(tester, screen, theme);
    final evaluation = await guideline.evaluate(tester);
    return evaluation.passed ? const <String>[] : <String>[evaluation.reason!];
  } finally {
    semantics.dispose();
  }
}

/// Pumps at [size] / [textScale] and returns every error Flutter reported
/// while building and laying out (RenderFlex overflow, etc.).
Future<List<String>> _layoutErrors(
  WidgetTester tester,
  UxScreen screen,
  UxTheme theme, {
  required Size size,
  required double textScale,
}) async {
  final errors = <String>[];
  final original = FlutterError.onError;
  FlutterError.onError = (details) => errors.add(_describe(details));
  try {
    await pumpUxScreen(
      tester,
      screen,
      theme: theme,
      size: size,
      textScale: textScale,
    );
  } finally {
    FlutterError.onError = original;
  }
  return errors;
}

/// Overflow is owned by the three layout checks; the other checks must not
/// fail on it (nor be masked by it), so overflow reports are dropped here and
/// every other error still reaches the test binding.
Future<UxRouteRecorder> _pumpIgnoringOverflow(
  WidgetTester tester,
  UxScreen screen,
  UxTheme theme,
) async {
  final original = FlutterError.onError;
  FlutterError.onError = (details) {
    if (!_isOverflow(details)) original?.call(details);
  };
  try {
    return await pumpUxScreen(tester, screen, theme: theme);
  } finally {
    FlutterError.onError = original;
  }
}

bool _isOverflow(FlutterErrorDetails details) =>
    details.exceptionAsString().contains('overflowed');

/// First line of the error plus the app source location that caused it,
/// e.g. `A RenderFlex overflowed by 62 pixels on the right. at
/// lib/screens/home_screen.dart:212`.
String _describe(FlutterErrorDetails details) {
  final summary = details.exceptionAsString().split('\n').first;
  final source = _appSource.firstMatch(details.toString())?.group(0);
  return source == null ? summary : '$summary at $source';
}

final RegExp _appSource = RegExp(r'lib/[\w/]+\.dart:\d+');

List<String> _rtlDirectionViolations(UxRouteRecorder recorder) {
  final violations = <String>[];
  if (recorder.routes.isEmpty) violations.add('no route was pushed');
  for (final route in recorder.routes) {
    final context = route is ModalRoute ? route.subtreeContext : null;
    if (context != null && Directionality.of(context) != TextDirection.rtl) {
      violations.add('route ${route.settings.name ?? route} resolves LTR');
    }
  }
  for (final element in find.byType(Scaffold).evaluate()) {
    if (Directionality.of(element) != TextDirection.rtl) {
      violations.add('Scaffold ${element.widget.key ?? ''} resolves LTR');
    }
  }
  return violations;
}

enum _Points { left, right }

/// Directional glyphs, keyed to the way their un-mirrored glyph points.
/// Chevrons and `arrow_forward*` are forward affordances.
final Map<IconData, _Points> _forwardGlyphs = <IconData, _Points>{
  Icons.chevron_left: _Points.left,
  Icons.chevron_right: _Points.right,
  Icons.navigate_before: _Points.left,
  Icons.navigate_next: _Points.right,
  Icons.keyboard_arrow_left: _Points.left,
  Icons.keyboard_arrow_right: _Points.right,
  Icons.arrow_forward: _Points.right,
  Icons.arrow_forward_ios: _Points.right,
};

/// `arrow_back*` are back affordances.
final Map<IconData, _Points> _backGlyphs = <IconData, _Points>{
  Icons.arrow_back: _Points.left,
  Icons.arrow_back_ios: _Points.left,
  Icons.arrow_back_ios_new: _Points.left,
};

/// [Icon] mirrors a `matchTextDirection` glyph in RTL, so what the user sees
/// is the glyph's base direction flipped.
_Points _renderedDirection(Element element, _Points base) {
  final icon = element.widget as Icon;
  final direction = icon.textDirection ?? Directionality.of(element);
  final mirrored =
      icon.icon!.matchTextDirection && direction == TextDirection.rtl;
  if (!mirrored) return base;
  return base == _Points.left ? _Points.right : _Points.left;
}

/// RTL convention (`_design-decisions.md` DD-18: the glyph the user SEES
/// points left for forward, right for back — in Flutter, forward is
/// `Icons.chevron_right`, which auto-mirrors under RTL).
List<String> _chevronViolations() {
  final violations = <String>[];
  for (final element in find.byType(Icon).evaluate()) {
    final data = (element.widget as Icon).icon;
    if (data == null) continue;
    final forward = _forwardGlyphs[data];
    final back = _backGlyphs[data];
    if (forward != null &&
        _renderedDirection(element, forward) != _Points.left) {
      violations.add('forward icon U+${_hex(data)} renders pointing right');
    } else if (back != null &&
        _renderedDirection(element, back) != _Points.right) {
      violations.add('back icon U+${_hex(data)} renders pointing left');
    }
  }
  return violations;
}

String _hex(IconData data) =>
    data.codePoint.toRadixString(16).toUpperCase().padLeft(4, '0');
