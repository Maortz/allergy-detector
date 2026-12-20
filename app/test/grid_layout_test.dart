import 'package:flutter_test/flutter_test.dart';
import 'package:app/utils/grid_layout.dart';

void main() {
  group('allergenGridColumns', () {
    test('keeps 3 columns on phone widths (Android unchanged, #335)', () {
      expect(allergenGridColumns(320), 3);
      expect(allergenGridColumns(360), 3);
      expect(allergenGridColumns(412), 3);
      expect(allergenGridColumns(480), 3);
    });

    test('adds columns on tablet/web widths', () {
      expect(allergenGridColumns(768), greaterThan(3));
      expect(allergenGridColumns(1024), greaterThan(allergenGridColumns(768)));
    });

    test('never exceeds 8 columns on very wide viewports', () {
      expect(allergenGridColumns(2000), 8);
      expect(allergenGridColumns(4000), 8);
    });
  });
  group('wizardAllergenGridColumns (#473)', () {
    test('keeps 2 columns on phone widths', () {
      expect(wizardAllergenGridColumns(272), 2);
      expect(wizardAllergenGridColumns(342), 2);
      expect(wizardAllergenGridColumns(432), 2);
    });

    test('adds columns on wide layouts so tiles keep their size', () {
      expect(wizardAllergenGridColumns(976), 4);
      expect(wizardAllergenGridColumns(1400), 5);
    });

    test('never exceeds 6 columns', () {
      expect(wizardAllergenGridColumns(4000), 6);
    });
  });
  group('allergenTileAspectRatio (#454)', () {
    test('is the base ratio at 1.0x', () {
      expect(allergenTileAspectRatio(1.6, 1.0), 1.6);
      expect(allergenTileAspectRatio(1, 1.0), 1);
    });

    test('shrinks the ratio (taller tile) as text grows', () {
      expect(allergenTileAspectRatio(1, 2.0), 0.5);
      expect(allergenTileAspectRatio(1.6, 1.3), closeTo(1.2308, 0.0001));
    });

    test('never widens tiles below 1.0x', () {
      expect(allergenTileAspectRatio(1.6, 0.85), 1.6);
    });
  });
}
