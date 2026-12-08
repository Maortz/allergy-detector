import 'package:app/models/product.dart';
import 'package:app/services/search_cache.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Issue #430: SearchCache TTL is driven by an injectable `now`.
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  final t0 = DateTime.utc(2026, 1, 15, 9);
  const p = Product(id: 'p1', nameHe: 'מוצר', barcode: '729');

  test('barcode cache honours the injected now', () async {
    await SearchCache.saveBarcode('729', p, now: t0);
    final fresh = await SearchCache.loadBarcode(
      '729',
      now: t0.add(const Duration(minutes: 29)),
    );
    expect(fresh?.id, 'p1');
    final stale = await SearchCache.loadBarcode(
      '729',
      now: t0.add(const Duration(minutes: 31)),
    );
    expect(stale, isNull);
  });

  test('text cache honours the injected now', () async {
    await SearchCache.save('חלב', [p], now: t0);
    final fresh = await SearchCache.load(
      'חלב',
      now: t0.add(const Duration(minutes: 29)),
    );
    expect(fresh, hasLength(1));
    final stale = await SearchCache.load(
      'חלב',
      now: t0.add(const Duration(minutes: 31)),
    );
    expect(stale, isNull);
  });

  test('isStale honours the injected now', () async {
    await SearchCache.save('חלב', [p], now: t0);
    expect(
      await SearchCache.isStale(now: t0.add(const Duration(minutes: 29))),
      isFalse,
    );
    expect(
      await SearchCache.isStale(now: t0.add(const Duration(minutes: 31))),
      isTrue,
    );
  });
}
