import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/brand.dart';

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

  Future<Brand> saveBrand(Brand brand) async {
    final response = await _client
        .from('brands')
        .upsert(brand.toJson(), onConflict: 'id')
        .select()
        .single();
    return Brand.fromJson(response);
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
