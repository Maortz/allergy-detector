import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/ux_guidelines.dart';

/// Self-tests for `test/helpers/ux_guidelines.dart` (issue #438): each check
/// must flag a deliberately broken widget and pass a correct one, so a green
/// per-screen run means something.
void main() {
  Future<List<String>> run(
    WidgetTester tester,
    UxCheck check,
    Widget Function() build, {
    UxArrange? arrange,
  }) => uxViolations(
    tester,
    UxScreen('fixture', build, arrange: arrange),
    check,
    UxTheme.light,
  );

  Widget page(Widget child) => Scaffold(body: Center(child: child));

  group('tapTargets', () {
    testWidgets('flags a 24x24 tappable', (tester) async {
      final violations = await run(
        tester,
        UxCheck.tapTargets,
        () => page(
          Semantics(
            label: 'קטן',
            button: true,
            child: GestureDetector(
              onTap: () {},
              child: const SizedBox.square(dimension: 24),
            ),
          ),
        ),
      );
      expect(violations, isNotEmpty);
    });

    testWidgets('passes a default IconButton', (tester) async {
      final violations = await run(
        tester,
        UxCheck.tapTargets,
        () => page(
          IconButton(
            tooltip: 'סגור',
            onPressed: () {},
            icon: const Icon(Icons.close),
          ),
        ),
      );
      expect(violations, isEmpty);
    });
  });

  group('labels', () {
    testWidgets('flags an IconButton without tooltip', (tester) async {
      final violations = await run(
        tester,
        UxCheck.labels,
        () => page(IconButton(onPressed: () {}, icon: const Icon(Icons.close))),
      );
      expect(violations, isNotEmpty);
    });

    testWidgets('passes an IconButton with a tooltip', (tester) async {
      final violations = await run(
        tester,
        UxCheck.labels,
        () => page(
          IconButton(
            tooltip: 'סגור',
            onPressed: () {},
            icon: const Icon(Icons.close),
          ),
        ),
      );
      expect(violations, isEmpty);
    });
  });

  group('contrast', () {
    testWidgets('flags light-grey text on white', (tester) async {
      final violations = await run(
        tester,
        UxCheck.contrast,
        () => const ColoredBox(
          color: Colors.white,
          child: Center(
            child: Text(
              'טקסט חלש',
              style: TextStyle(fontSize: 14, color: Color(0xFFDDDDDD)),
            ),
          ),
        ),
      );
      expect(violations, isNotEmpty);
    });

    testWidgets('passes black text on white', (tester) async {
      final violations = await run(
        tester,
        UxCheck.contrast,
        () => const ColoredBox(
          color: Colors.white,
          child: Center(
            child: Text(
              'טקסט ברור',
              style: TextStyle(fontSize: 14, color: Colors.black),
            ),
          ),
        ),
      );
      expect(violations, isEmpty);
    });
  });

  group('layout', () {
    // 300 dp of fixed content + a short label: fits 360 dp at 1.3x, but not
    // 360 dp at 2.0x nor 320 dp at 1.0x.
    Widget fixedRow(double fixed) => page(
      Row(
        children: [
          SizedBox(width: fixed),
          const Text('תווית'),
        ],
      ),
    );

    testWidgets('textScale200 flags a row that only fits at 1.0x', (
      tester,
    ) async {
      final violations = await run(
        tester,
        UxCheck.textScale200,
        () => fixedRow(300),
      );
      expect(violations, isNotEmpty);
      expect(violations.first, contains('overflowed'));
    });

    testWidgets('narrow320 flags the same row; textScale130 passes it', (
      tester,
    ) async {
      expect(
        await run(tester, UxCheck.narrow320, () => fixedRow(300)),
        isNotEmpty,
      );
      expect(
        await run(tester, UxCheck.textScale130, () => fixedRow(300)),
        isEmpty,
      );
    });

    testWidgets('a wrapping column passes every layout check', (tester) async {
      Widget build() => page(
        const Padding(
          padding: EdgeInsets.all(16),
          child: Text(
            'טקסט ארוך שעובר לשורה הבאה כשאין מספיק מקום, '
            'בכל גודל גופן ובכל רוחב מסך',
          ),
        ),
      );
      for (final check in [
        UxCheck.textScale130,
        UxCheck.textScale200,
        UxCheck.narrow320,
      ]) {
        expect(await run(tester, check, build), isEmpty, reason: '$check');
      }
    });
  });

  group('rtlDirection', () {
    testWidgets('production locale makes routes and dialogs RTL', (
      tester,
    ) async {
      final violations = await run(
        tester,
        UxCheck.rtlDirection,
        () => const Scaffold(body: SizedBox.expand()),
        arrange: (tester) async {
          showDialog<void>(
            context: tester.element(find.byKey(uxHostKey)),
            builder: (_) => const AlertDialog(content: Text('דיאלוג')),
          );
        },
      );
      expect(violations, isEmpty);
    });

    testWidgets('flags a route forced to LTR', (tester) async {
      final violations = await run(
        tester,
        UxCheck.rtlDirection,
        () => const Scaffold(body: SizedBox.expand()),
        arrange: (tester) async {
          Navigator.of(tester.element(find.byKey(uxHostKey))).push(
            MaterialPageRoute<void>(
              builder: (_) => const Directionality(
                textDirection: TextDirection.ltr,
                child: Scaffold(body: SizedBox.expand()),
              ),
            ),
          );
        },
      );
      expect(violations, isNotEmpty);
    });
  });

  group('rtlChevrons', () {
    testWidgets('flags chevron_left, which RTL mirrors to point right', (
      tester,
    ) async {
      final violations = await run(
        tester,
        UxCheck.rtlChevrons,
        () => page(const Icon(Icons.chevron_left)),
      );
      expect(violations, ['forward icon U+E15E renders pointing right']);
    });

    testWidgets('passes chevron_right (renders left) and arrow_back', (
      tester,
    ) async {
      final violations = await run(
        tester,
        UxCheck.rtlChevrons,
        () => page(
          const Row(
            mainAxisSize: MainAxisSize.min,
            children: [Icon(Icons.chevron_right), Icon(Icons.arrow_back)],
          ),
        ),
      );
      expect(violations, isEmpty);
    });
  });

  group('UxSkip', () {
    test('applies to both themes unless one is given', () {
      const both = UxSkip(UxCheck.contrast, 'url');
      const darkOnly = UxSkip(UxCheck.contrast, 'url', theme: UxTheme.dark);

      expect(both.appliesTo(UxCheck.contrast, UxTheme.light), isTrue);
      expect(both.appliesTo(UxCheck.contrast, UxTheme.dark), isTrue);
      expect(both.appliesTo(UxCheck.labels, UxTheme.light), isFalse);
      expect(darkOnly.appliesTo(UxCheck.contrast, UxTheme.light), isFalse);
      expect(darkOnly.appliesTo(UxCheck.contrast, UxTheme.dark), isTrue);
    });
  });
}
