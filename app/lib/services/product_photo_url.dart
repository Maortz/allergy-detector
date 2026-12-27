/// Turns a stored product photo reference into a URL the app can load (#648).
///
/// `products.image_url` holds either a full URL (rows the service role wrote,
/// e.g. imports) or, for a photo uploaded through the add-product wizard, the
/// object path `<folder uuid>/<file>` in the public `product-photos` bucket.
library;

/// The Supabase project URL, the same define `main.dart` reads.
const String _supabaseUrl = String.fromEnvironment('SUPABASE_URL');

/// The public-object path prefix of the `product-photos` bucket.
const String productPhotosPublicPath =
    '/storage/v1/object/public/product-photos/';

/// [stored] as a loadable URL: null and empty stay null, an `http(s)` URL is
/// returned unchanged, and an object path becomes the bucket's public URL on
/// [baseUrl]. Without a base URL a path cannot be resolved (null).
String? resolveProductImageUrl(
  String? stored, {
  String baseUrl = _supabaseUrl,
}) {
  if (stored == null || stored.isEmpty) return null;
  if (stored.startsWith('https://') || stored.startsWith('http://')) {
    return stored;
  }
  if (baseUrl.isEmpty) return null;
  final base = baseUrl.endsWith('/')
      ? baseUrl.substring(0, baseUrl.length - 1)
      : baseUrl;
  return '$base$productPhotosPublicPath$stored';
}
