import 'package:app/core/app_keys.dart';
import 'package:app/models/allergen.dart';
import 'package:app/screens/product_details.dart';
import 'package:app/theme/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../harness/e2e_waits.dart';
import 'search_page.dart';

/// The glossary `#allergen-chip` variants product details uses.
enum ChipStyle {
  /// Variant A: an allergen the user does not avoid, or a checked one.
  display,

  /// Variant B: a contained allergen the user avoids (red).
  detected,

  /// Variant D: a may-contain allergen the user avoids (amber).
  caution,
}

/// Product details (`product-details-safe.md`, `product-details-caution.md`,
/// `product-details-avoid.md`, glossary `#status-pill` / `#allergen-chip`,
/// DD-3, DD-16): the status indicator, the allergen chips, the ingredients
/// highlight and the share and back actions.
final class ProductDetailsPage {
  ProductDetailsPage(this.tester);

  final WidgetTester tester;

  static const checkedHeading = 'אלרגנים שנבדקו';
  static const detectedHeading = 'אלרגנים שזוהו';
  static const safeAdjacent = 'ללא אלרגנים עבורך';
  static const cautionAdjacent = 'עלול להכיל אלרגנים';
  static const uncheckedAdjacent = 'המידע עוד לא אומת. בדקו את התווית';

  /// The avoid banner (en dash U+2013).
  static const avoidBanner = 'הימנע – מכיל אלרגנים';

  /// The #391 web share fallback toast.
  static const copiedToast = 'הקישור הועתק ללוח';

  /// The #501 toast when the clipboard fallback fails too (e.g. headless Chrome denies the write).
  static const shareFailedToast = 'שגיאה לא צפויה. נסה שוב.';

  Finder get screen => find.byType(ProductDetailsScreen);

  /// Either web share fallback toast: copied (#391) or clipboard failed (#501).
  Finder get shareFallbackToast => find.byWidgetPredicate(
        (w) =>
            w is Text &&
            (w.data == copiedToast || w.data == shareFailedToast),
      );

  Finder status(AllergenStatus s) =>
      find.byKey(ValueKey<String>(AppKeys.productStatus(s.name)));

  Finder text(String s) =>
      find.descendant(of: screen, matching: find.text(s));

  Finder get imagePlaceholder => find.descendant(
        of: screen,
        matching: find.byIcon(Icons.image_not_supported),
      );

  Finder get shareButton => find.descendant(
        of: screen,
        matching: find.widgetWithIcon(IconButton, Icons.share),
      );

  AppColorsExt get _colors => tester.element(screen).colors;

  Color get avoidRed => _colors.avoid;

  Color get cautionHighlight => _colors.cautionHighlight;

  /// The safe/caution/unchecked pill: DD-3 label and adjacent text in the status
  /// foreground, on the status background (DD-16).
  void expectPill(AllergenStatus s) {
    final colors = _colors;
    final (fg, bg, adjacent) = switch (s) {
      AllergenStatus.safe => (
          colors.safeText,
          colors.safeBackground,
          safeAdjacent,
        ),
      AllergenStatus.caution => (
          colors.cautionText,
          colors.cautionBackground,
          cautionAdjacent,
        ),
      AllergenStatus.unchecked => (
          colors.uncheckedText,
          colors.uncheckedBackground,
          uncheckedAdjacent,
        ),
      AllergenStatus.avoid => throw ArgumentError.value(
          s,
          's',
          'avoid is a banner, not a pill: use expectAvoidBanner',
        ),
    };
    final label = find.descendant(
      of: status(s),
      matching: find.text(SearchPage.pillLabels[s]!),
    );
    expect(label, findsOneWidget, reason: '$s pill label');
    expect(tester.widget<Text>(label).style?.color, fg, reason: '$s label');
    expect(_fill(label), bg, reason: '$s pill fill');

    final adjacentText =
        find.descendant(of: status(s), matching: find.text(adjacent));
    expect(adjacentText, findsOneWidget, reason: '$s adjacent text');
    expect(tester.widget<Text>(adjacentText).style?.color, fg,
        reason: '$s adjacent text colour');
  }

  /// The full-width red avoid banner with its label on `onAvoid`.
  void expectAvoidBanner() {
    final colors = _colors;
    final label = find.descendant(
      of: status(AllergenStatus.avoid),
      matching: find.text(avoidBanner),
    );
    expect(label, findsOneWidget, reason: 'avoid banner label');
    expect(tester.widget<Text>(label).style?.color, colors.onAvoid,
        reason: 'avoid banner label colour');
    final banner = find.ancestor(of: label, matching: find.byType(Container));
    expect(_fill(label), colors.avoid, reason: 'avoid banner fill');
    expect(
      tester.getSize(banner.first).width,
      moreOrLessEquals(tester.getSize(screen).width, epsilon: 1),
      reason: 'avoid banner is full width',
    );
  }

  /// [count] chips labelled [name], each in [style]'s colours (DD-16).
  void expectChips(String name, ChipStyle style, {required int count}) {
    final colors = _colors;
    final scheme = Theme.of(tester.element(screen)).colorScheme;
    final (fg, bg) = switch (style) {
      ChipStyle.display => (scheme.primary, colors.chipDisplayBg),
      ChipStyle.detected => (colors.chipDetectedFg, colors.chipDetectedBg),
      ChipStyle.caution => (colors.chipCautionFg, colors.chipCautionBg),
    };
    final chips = text(name);
    expect(chips, findsNWidgets(count), reason: '$name chips');
    for (var i = 0; i < count; i++) {
      final chip = chips.at(i);
      expect(tester.widget<Text>(chip).style?.color, fg,
          reason: '$name chip $i: ${style.name} text');
      expect(_fill(chip), bg, reason: '$name chip $i: ${style.name} fill');
    }
  }

  /// The texts of the bold (w700) spans in [color] inside the ingredients
  /// text [ingredients]. Call [expandIngredients] first.
  List<String> highlighted(String ingredients, Color color) {
    final rich = find.descendant(
      of: screen,
      matching: find.byWidgetPredicate(
        (w) => w is RichText && w.text.toPlainText() == ingredients,
      ),
    );
    expect(rich, findsOneWidget, reason: 'ingredients text');
    final spans = <String>[];
    tester.widget<RichText>(rich).text.visitChildren((span) {
      if (span is TextSpan &&
          span.text != null &&
          span.style?.color == color &&
          span.style?.fontWeight == FontWeight.w700) {
        spans.add(span.text!);
      }
      return true;
    });
    return spans;
  }

  /// Expands the ingredients tile (it does not build its children while
  /// collapsed).
  Future<void> expandIngredients() async {
    final tile = find
        .descendant(
          of: find.descendant(of: screen, matching: find.byType(ExpansionTile)),
          matching: find.byType(ListTile),
        )
        .first;
    await tester.ensureVisible(tile);
    await settle(tester);
    await tester.tap(tile);
    await settle(tester);
  }

  Future<void> tapShare() async {
    await tester.ensureVisible(shareButton);
    await settle(tester);
    await tester.tap(shareButton);
    await tester.pump();
  }

  Future<void> tapBack() async {
    await tester.tap(find.descendant(of: screen, matching: find.byType(BackButton)));
    await tester.pump();
    await pumpUntilGone(tester, screen);
    await settle(tester);
  }

  /// The fill of the nearest [Container] around [within].
  Color? _fill(Finder within) {
    final container = tester.widget<Container>(
      find.ancestor(of: within, matching: find.byType(Container)).first,
    );
    return container.color ?? (container.decoration as BoxDecoration?)?.color;
  }
}
