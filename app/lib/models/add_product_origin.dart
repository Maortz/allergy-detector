/// Where the add-product wizard was opened from (#643); the flow returns to
/// that bottom-nav tab.
enum AddProductOrigin {
  /// The Community tab's "הוספת מוצר חדש".
  community(tabIndex: 2),

  /// The Scan tab's not-found sheet, "הוספת המוצר" (search-scan.md §7.9).
  scan(tabIndex: 1);

  const AddProductOrigin({required this.tabIndex});

  /// Bottom-nav index of the tab the flow returns to.
  final int tabIndex;
}
