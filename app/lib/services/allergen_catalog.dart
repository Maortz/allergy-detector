import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/prefs_keys.dart';
import '../models/allergen.dart';
import '../models/allergen_catalog_status.dart';

/// Loads the allergen catalog from the server.
typedef AllergenFetcher = Future<List<Allergen>> Function();

/// The device copy of the last allergen catalog that loaded (#692), kept in
/// SharedPreferences under [PrefsKeys.allergenCatalog].
abstract final class AllergenCatalogStore {
  /// The stored catalog; empty when nothing is stored or the value is
  /// unreadable (truncated JSON, not a list, a row `Allergen.fromJson`
  /// rejects).
  static Future<List<Allergen>> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(PrefsKeys.allergenCatalog);
    if (raw == null) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) {
        throw FormatException('stored allergen catalog is not a list');
      }
      return [
        for (final row in decoded)
          Allergen.fromJson(Map<String, dynamic>.from(row as Map)),
      ];
    } catch (e) {
      debugPrint('AllergenCatalogStore: ignoring unreadable stored catalog: $e');
      return const [];
    }
  }

  /// Stores [allergens] as a JSON list under [PrefsKeys.allergenCatalog].
  static Future<void> save(List<Allergen> allergens) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      PrefsKeys.allergenCatalog,
      jsonEncode(allergens.map((a) => a.toJson()).toList()),
    );
  }
}

/// The allergen catalog the app shows (#692).
///
/// Owns the list: [loadStored] publishes the copy kept on the device
/// ([AllergenCatalogStore]) and [refresh] reloads it from the injected
/// fetcher in the background. A failed or empty refresh never replaces a
/// list already held and never writes the stored copy, so a returning user
/// keeps seeing their allergens offline. Only a successful, non-empty
/// refresh is stored.
///
/// `AppShell` owns the one instance and rebuilds on its changes.
class AllergenCatalog extends ChangeNotifier {
  AllergenCatalog({required AllergenFetcher fetch}) : _fetch = fetch;

  final AllergenFetcher _fetch;

  List<Allergen> _allergens = const [];
  AllergenCatalogStatus _status = AllergenCatalogStatus.loading;
  Object? _lastError;
  Future<void>? _inFlight;
  bool _disposed = false;

  /// The catalog; unmodifiable, `[]` until a list is known.
  List<Allergen> get allergens => _allergens;

  /// Starts at [AllergenCatalogStatus.loading].
  AllergenCatalogStatus get status => _status;

  /// Whether a list is held.
  bool get hasList => _allergens.isNotEmpty;

  /// The error of the last failed refresh; null after a success.
  Object? get lastError => _lastError;

  /// Publishes the stored catalog, unless a refresh already won.
  Future<void> loadStored() async {
    if (hasList) return;
    final stored = await AllergenCatalogStore.load();
    if (_disposed || stored.isEmpty || hasList) return;
    _allergens = List.unmodifiable(stored);
    _status = AllergenCatalogStatus.ready;
    _notify();
  }

  /// Reloads the catalog from the server. Concurrent calls share one
  /// request.
  Future<void> refresh() =>
      _inFlight ??= _refresh().whenComplete(() => _inFlight = null);

  Future<void> _refresh() async {
    if (!hasList) {
      _status = AllergenCatalogStatus.loading;
      _notify();
    }
    final List<Allergen> fetched;
    try {
      fetched = await _fetch();
      if (fetched.isEmpty) throw StateError('empty allergen catalog');
    } catch (e) {
      if (_disposed) return;
      debugPrint('AllergenCatalog: refresh failed: $e');
      _lastError = e;
      _status = hasList
          ? AllergenCatalogStatus.ready
          : AllergenCatalogStatus.unavailable;
      _notify();
      return;
    }
    if (_disposed) return;
    _allergens = List.unmodifiable(fetched);
    _status = AllergenCatalogStatus.ready;
    _lastError = null;
    _notify();
    try {
      await AllergenCatalogStore.save(fetched);
    } catch (e) {
      debugPrint('AllergenCatalog: could not store the catalog: $e');
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
