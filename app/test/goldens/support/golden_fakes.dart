import 'dart:async';
import 'dart:io';

import 'package:app/models/brand.dart';
import 'package:app/models/product.dart';
import 'package:app/services/brand_service.dart';
import 'package:app/services/product_photo_service.dart';
import 'package:app/services/product_service.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Supabase client that is never contacted (all calls are overridden).
SupabaseClient goldenOfflineClient() => SupabaseClient(
      'http://localhost',
      'anon-key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );

/// A future that never completes: drives loading states.
Future<T> neverCompletes<T>() => Completer<T>().future;

/// Offline [ProductService] for goldens: canned search results, errors or a
/// pending search / submit (issue #437).
class GoldenProductService extends ProductService {
  GoldenProductService({
    this.results = const <Product>[],
    this.searchError,
    this.searchPending = false,
    this.addError,
    this.addPending = false,
  }) : super(goldenOfflineClient());

  final List<Product> results;
  final Object? searchError;
  final bool searchPending;
  final Object? addError;
  final bool addPending;

  @override
  Future<List<Product>> searchProducts(
    String query, {
    int page = 0,
    int limit = 20,
  }) {
    if (searchPending) return neverCompletes<List<Product>>();
    final error = searchError;
    if (error != null) return Future<List<Product>>.error(error);
    return Future<List<Product>>.value(results);
  }

  @override
  Future<Product?> searchProduct(String barcode) async => null;

  @override
  Future<bool> isRemovedBarcode(String barcode) async => false;

  @override
  Future<Product> addProduct({
    required String nameHe,
    String? brandName,
    String? barcode,
    String? ingredients,
    bool isKosher = false,
    List<String> containAllergenIds = const [],
    List<String> mayContainAllergenIds = const [],
    String? imageUrl,
    String? labelPhotoPath,
    String? requestId,
    void Function()? onSaveSent,
  }) {
    if (addPending) return neverCompletes<Product>();
    final error = addError;
    if (error != null) return Future<Product>.error(error);
    return Future<Product>.value(
      Product(id: 'p-new', nameHe: nameHe, allergens: const []),
    );
  }

  @override
  Future<String> addBrand(String nameHe) async => nameHe;
}

/// Offline [BrandService] for goldens: canned brands, an error or a pending
/// fetch.
class GoldenBrandService extends BrandService {
  GoldenBrandService({
    this.brands = const <Brand>[],
    this.fetchError,
    this.fetchPending = false,
  }) : super(goldenOfflineClient());

  final List<Brand> brands;
  final Object? fetchError;
  final bool fetchPending;

  @override
  Future<List<Brand>> fetchBrands() {
    if (fetchPending) return neverCompletes<List<Brand>>();
    final error = fetchError;
    if (error != null) return Future<List<Brand>>.error(error);
    return Future<List<Brand>>.value(brands);
  }

  @override
  Future<void> updateVerification(String brandId, bool isVerified) async {}
}

/// Photo upload that always fails (the step-4 photo error and the step-2
/// upload-error tile, #648).
class FailingPhotoUploader implements ProductPhotoUploader {
  const FailingPhotoUploader();

  @override
  Future<String> upload(XFile photo) =>
      Future<String>.error(const SocketException('Connection refused'));
}
