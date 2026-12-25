/// Where the allergen catalog `AppShell` holds stands (#692).
enum AllergenCatalogStatus {
  /// No usable list yet and a load is (or is about to be) in flight.
  loading,

  /// A list is available (stored or fresh).
  ready,

  /// No list, and the last load failed or returned nothing.
  unavailable,
}
