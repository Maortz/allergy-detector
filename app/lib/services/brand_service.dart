import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/brand.dart';

class BrandService {
  final SupabaseClient _client;

  /// Clock for the `last_updated` stamp only; injectable for tests.
  final DateTime Function() _now;

  BrandService(SupabaseClient client, {DateTime Function()? now})
      : _client = client,
        _now = now ?? DateTime.now;

  String get _stamp => _now().toUtc().toIso8601String();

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
    final data = brand.toJson();
    data['last_updated'] = _stamp;
    final response = await _client
        .from('brands')
        .upsert(data, onConflict: 'id')
        .select()
        .single();
    return Brand.fromJson(response);
  }

  Future<void> updateVerification(String brandId, bool isVerified) async {
    await _client.from('brands').update({
      'is_verified': isVerified,
      'last_updated': _stamp,
    }).eq('id', brandId);
  }

  Future<void> deleteBrand(String id) async {
    await _client.from('brands').delete().eq('id', id);
  }
}
