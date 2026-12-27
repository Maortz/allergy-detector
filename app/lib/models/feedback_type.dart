/// Issue type of a product report (report-issue.md §6.3, issue #509).
///
/// Each [key] is a label of the `feedback_type` Postgres enum in
/// `supabase/schema.sql`; `test/tool/feedback_type_schema_test.dart` keeps the
/// two in step. Order follows the spec table.
enum FeedbackType {
  allergensWrong('allergens_wrong'),
  ingredientsWrong('ingredients_wrong'),
  imageMismatch('image_mismatch'),
  other('other'),

  /// "This product does not exist": filed by the correction flow (#652) for
  /// the admins; `scripts/moderate.dart open-work` lists it (#656). Not
  /// offered by the report screen.
  productNotExists('product_not_exists');

  const FeedbackType(this.key);

  /// The value stored in `feedback_reports.type`.
  final String key;

  /// The type stored as [key]. Throws [ArgumentError] for any other string,
  /// including the pre-#509 labels (`allergen_missing`, `allergen_wrong`,
  /// `product_info_wrong`).
  static FeedbackType fromKey(String key) {
    for (final type in values) {
      if (type.key == key) return type;
    }
    throw ArgumentError.value(key, 'key', 'not a feedback_type label');
  }
}
