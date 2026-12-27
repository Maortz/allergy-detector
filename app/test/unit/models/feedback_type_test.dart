import 'package:app/models/feedback_type.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('FeedbackType (#509)', () {
    test('keys are the report-issue.md §6.3 keys, in spec order', () {
      expect(
        [for (final type in FeedbackType.values) type.key],
        [
          'allergens_wrong',
          'ingredients_wrong',
          'image_mismatch',
          'other',
          'product_not_exists',
        ],
      );
    });

    test('fromKey returns the type stored as that key', () {
      for (final type in FeedbackType.values) {
        expect(FeedbackType.fromKey(type.key), type);
      }
    });

    test('fromKey rejects the pre-#509 labels and unknown keys', () {
      for (final key in [
        'allergen_missing',
        'allergen_wrong',
        'product_info_wrong',
        '',
      ]) {
        expect(() => FeedbackType.fromKey(key), throwsArgumentError,
            reason: key);
      }
    });
  });
}
