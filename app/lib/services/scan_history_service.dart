import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/product.dart';
import '../models/scan_history_entry.dart';
import '../models/user_profile.dart';

/// Fetches the newest data for the products with [ids] in one request
/// (`ProductService.getByIds`), for [ScanHistoryService.refresh] (#641).
typedef ProductsByIdsFetcher = Future<List<Product>> Function(List<String> ids);

/// Persists the user's recently-resolved products (scan or search → product
/// details) locally, mirroring the SharedPreferences-backed pattern of
/// `SearchCache`.
///
/// Storage is a single JSON array under [_storageKey], newest-first, capped at
/// [maxEntries]. Re-resolving a product already in history moves it to the
/// front (dedup by `productId`) rather than appending a duplicate, so the list
/// reflects distinct recent products in recency order.
///
/// MVP is local-only — no Supabase-backed history (issue #77 out of scope).
class ScanHistoryService {
  static const _storageKey = 'scan_history';

  /// Hard cap on persisted entries. Older entries beyond this are dropped on
  /// write so the list (and the SharedPreferences string) stay bounded.
  static const maxEntries = 50;

  /// Records that [product] was resolved: its snapshot (name, brand, image,
  /// allergens, check state). Moves an existing entry for the same product to
  /// the front and trims to [maxEntries].
  ///
  /// [profile] is kept for existing call sites and is no longer used: no
  /// verdict is stored, it is computed for the current profile when the entry
  /// is read (`ScanHistoryEntry.statusFor`, #641).
  ///
  /// [now] is injectable for deterministic tests; defaults to `DateTime.now()`.
  static Future<void> record(
    Product product,
    UserProfile profile, {
    DateTime? now,
  }) async {
    final entry = ScanHistoryEntry.fromProduct(
      product,
      scannedAt: now ?? DateTime.now(),
    );

    final existing = await recentScans();
    final deduped = existing.where((e) => e.productId != entry.productId);
    final updated = [entry, ...deduped].take(maxEntries).toList();
    await _save(updated);
  }

  /// Recent scans, newest-first. Pass [limit] to cap the returned count
  /// (e.g. the home feed shows only the few most recent); omit it for the
  /// full history (e.g. ScanHistoryScreen).
  static Future<List<ScanHistoryEntry>> recentScans({int? limit}) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_storageKey);
    if (raw == null) return const [];

    final List<dynamic> decoded;
    try {
      decoded = jsonDecode(raw) as List<dynamic>;
    } on FormatException {
      // Corrupt payload — treat as empty rather than crashing the home feed.
      return const [];
    }

    final entries = decoded
        .map((e) => ScanHistoryEntry.fromJson(e as Map<String, dynamic>))
        .toList();
    if (limit != null && entries.length > limit) {
      return entries.sublist(0, limit);
    }
    return entries;
  }

  /// Re-fetches every entry's product from the server and rewrites the saved
  /// snapshots, so a product that lost its check stops being green (#641).
  ///
  /// One batched request for the whole history ([fetchProducts] is called
  /// once with every entry id, newest first), not one request per entry.
  /// Empty history → `const []` without a request. When the fetch throws
  /// (offline, server error) nothing is written and `null` is returned: the
  /// stored allergens keep deciding the verdict.
  ///
  /// Storage is re-read after the fetch and merged, so an entry recorded while
  /// the fetch was in flight is kept. An entry whose product the server did
  /// not return (deleted, hidden by RLS) is kept unchanged. A merged
  /// product's entry becomes its target (`Product.mergedIntoId`, when the
  /// fetch returned the target), and a product appears at most once: the
  /// newest entry wins (#656). Returns the saved list.
  static Future<List<ScanHistoryEntry>?> refresh(
    ProductsByIdsFetcher fetchProducts,
  ) async {
    final before = await recentScans();
    if (before.isEmpty) return const [];

    final List<Product> products;
    try {
      products = await fetchProducts([for (final e in before) e.productId]);
    } catch (e) {
      debugPrint('scan history refresh failed: $e');
      return null;
    }

    final byId = {for (final p in products) p.id: p};
    final current = await recentScans();
    final seen = <String>{};
    final merged = [
      for (final e in current) _refreshed(e, byId),
    ].where((e) => seen.add(e.productId)).toList();
    await _save(merged);
    return merged;
  }

  /// [entry] with the fetched data of its product, or of the product it was
  /// merged into when that one was fetched too (#656). Unchanged when the
  /// fetch did not return its product.
  static ScanHistoryEntry _refreshed(
    ScanHistoryEntry entry,
    Map<String, Product> byId,
  ) {
    final product = byId[entry.productId];
    if (product == null) return entry;
    final target = byId[product.mergedIntoId];
    return target != null
        ? entry.redirectedTo(target)
        : entry.refreshedFrom(product);
  }

  /// Clears all persisted scan history.
  static Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_storageKey);
  }

  static Future<void> _save(List<ScanHistoryEntry> entries) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _storageKey,
      jsonEncode(entries.map((e) => e.toJson()).toList()),
    );
  }
}
