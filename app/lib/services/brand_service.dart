import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/brand.dart';

/// Thrown by [BrandService.saveBrand] when another brand already has the same
/// name: `brands_name_he_unique_idx` compares `lower(btrim(name_he))`, so a
/// name that differs only in case or padding spaces is a duplicate too (#505).
class DuplicateBrandException implements Exception {
  const DuplicateBrandException();

  @override
  String toString() => 'DuplicateBrandException: brand name already exists';
}

/// Reads and writes `brands` rows. `last_updated` is never sent: the DB owns
/// it (column default on insert, `brands_set_last_updated` trigger on update).
class BrandService {
  final SupabaseClient _client;
  BrandService(this._client);

  Future<List<Brand>> fetchBrands() async {
    final response = await _client
        .from('brands')
        .select()
        .order('name_he', ascending: true);
    return (response as List)
        .map((e) => Brand.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  /// Distinct catalog brand names, א→ת, for the add-product wizard's step-1
  /// dropdown (add-product-step-1-barcode.md §6, #505). The `Set` is a
  /// defensive de-dup: `brands_name_he_unique_idx` keeps names unique on a
  /// migrated DB, but one that has not applied it may still repeat a name,
  /// and a [DropdownButton] asserts on duplicate item values.
  Future<List<String>> fetchBrandNames() async {
    final response = await _client
        .from('brands')
        .select('name_he')
        .order('name_he', ascending: true);
    return <String>{
      for (final row in response) row['name_he'] as String,
    }.toList();
  }

  /// Inserts or updates [brand]. Throws [DuplicateBrandException] when its
  /// name belongs to another brand (unique violation `23505`, #505).
  Future<Brand> saveBrand(Brand brand) async {
    try {
      final response = await _client
          .from('brands')
          .upsert(brand.toJson(), onConflict: 'id')
          .select()
          .single();
      return Brand.fromJson(response);
    } on PostgrestException catch (e) {
      if (e.code == '23505') throw const DuplicateBrandException();
      rethrow;
    }
  }

  Future<void> updateVerification(String brandId, bool isVerified) async {
    await _client
        .from('brands')
        .update({'is_verified': isVerified}).eq('id', brandId);
  }

  Future<void> deleteBrand(String id) async {
    await _client.from('brands').delete().eq('id', id);
  }
}
