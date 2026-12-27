import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:app/models/allergen.dart';
import 'package:app/models/product.dart';
import 'package:app/models/scan_history_entry.dart';
import 'package:app/models/user_profile.dart';
import 'package:app/services/scan_history_service.dart';

Product _product(
  String id, {
  String? name,
  List<ProductAllergen> allergens = const [],
  bool verified = false,
}) =>
    Product(
      id: id,
      nameHe: name ?? 'מוצר $id',
      brandNameHe: 'מותג $id',
      allergens: allergens,
      verified: verified,
    );

ProductAllergen _pa(String id, String severity) =>
    ProductAllergen(allergenId: id, allergenNameHe: 'אלרגן $id', severity: severity);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  const emptyProfile = UserProfile();
  const peanutProfile = UserProfile(selectedAllergenIds: {'peanut'});

  group('ScanHistoryService', () {
    test('starts empty', () async {
      expect(await ScanHistoryService.recentScans(), isEmpty);
    });

    test('records a scan and reads it back', () async {
      await ScanHistoryService.record(_product('a', name: 'חלב'), emptyProfile);

      final history = await ScanHistoryService.recentScans();
      expect(history, hasLength(1));
      expect(history.single.productId, 'a');
      expect(history.single.nameHe, 'חלב');
      expect(history.single.brandNameHe, 'מותג a');
    });

    test('newest-first ordering', () async {
      final base = DateTime.utc(2026, 1, 1, 12);
      await ScanHistoryService.record(_product('a'), emptyProfile, now: base);
      await ScanHistoryService.record(
        _product('b'),
        emptyProfile,
        now: base.add(const Duration(minutes: 1)),
      );
      await ScanHistoryService.record(
        _product('c'),
        emptyProfile,
        now: base.add(const Duration(minutes: 2)),
      );

      final ids =
          (await ScanHistoryService.recentScans()).map((e) => e.productId);
      expect(ids, ['c', 'b', 'a']);
    });

    test('re-recording a product moves it to the front (dedup, no dupes)',
        () async {
      await ScanHistoryService.record(_product('a'), emptyProfile);
      await ScanHistoryService.record(_product('b'), emptyProfile);
      await ScanHistoryService.record(_product('a'), emptyProfile);

      final history = await ScanHistoryService.recentScans();
      expect(history.map((e) => e.productId), ['a', 'b']);
    });

    test('caps at maxEntries, dropping the oldest', () async {
      final base = DateTime.utc(2026, 1, 1);
      for (var i = 0; i < ScanHistoryService.maxEntries + 5; i++) {
        await ScanHistoryService.record(
          _product('p$i'),
          emptyProfile,
          now: base.add(Duration(minutes: i)),
        );
      }

      final history = await ScanHistoryService.recentScans();
      expect(history, hasLength(ScanHistoryService.maxEntries));
      // Newest survives, oldest (p0) is dropped.
      expect(history.first.productId, 'p${ScanHistoryService.maxEntries + 4}');
      expect(history.map((e) => e.productId), isNot(contains('p0')));
    });

    test('limit caps the returned count', () async {
      for (var i = 0; i < 5; i++) {
        await ScanHistoryService.record(_product('p$i'), emptyProfile);
      }
      expect(await ScanHistoryService.recentScans(limit: 3), hasLength(3));
    });

    test('the verdict follows the profile it is read with (#641)', () async {
      await ScanHistoryService.record(
        _product('a', allergens: [_pa('peanut', 'contains')], verified: true),
        emptyProfile,
      );
      await ScanHistoryService.record(
        _product('b', allergens: [_pa('peanut', 'may_contain')], verified: true),
        emptyProfile,
      );
      final byId = {
        for (final e in await ScanHistoryService.recentScans()) e.productId: e,
      };
      expect(byId['a']!.statusFor(emptyProfile), AllergenStatus.safe);
      expect(byId['a']!.statusFor(peanutProfile), AllergenStatus.avoid);
      expect(byId['b']!.statusFor(peanutProfile), AllergenStatus.caution);
    });

    test('allergens and verified round-trip through storage (#641)', () async {
      await ScanHistoryService.record(
        _product('a', allergens: [_pa('milk', 'may_contain')], verified: true),
        emptyProfile,
      );
      final entry = (await ScanHistoryService.recentScans()).single;
      expect(entry.verified, isTrue);
      expect(entry.allergens.single.allergenId, 'milk');
      expect(entry.allergens.single.allergenNameHe, 'אלרגן milk');
      expect(entry.allergens.single.severity, 'may_contain');
    });

    test('clear empties the history', () async {
      await ScanHistoryService.record(_product('a'), emptyProfile);
      await ScanHistoryService.clear();
      expect(await ScanHistoryService.recentScans(), isEmpty);
    });

    test('an unverified product with no match reads as unchecked (#640)',
        () async {
      await ScanHistoryService.record(_product('a'), emptyProfile);
      await ScanHistoryService.record(
          _product('b', verified: true), emptyProfile);

      final byId = {
        for (final e in await ScanHistoryService.recentScans())
          e.productId: e.statusFor(emptyProfile),
      };
      expect(byId, {'a': AllergenStatus.unchecked, 'b': AllergenStatus.safe});
    });
  });

  group('ScanHistoryEntry stored data (#641)', () {
    Map<String, dynamic> legacy(String status) => {
          'product_id': 'p',
          'name_he': 'מוצר',
          'brand_name_he': null,
          'image_url': null,
          'status': status,
          'scanned_at': '2026-01-01T12:00:00.000Z',
        };

    test('no verdict is stored', () {
      final entry = ScanHistoryEntry(
        productId: 'p',
        nameHe: 'מוצר',
        scannedAt: DateTime.utc(2026),
      );
      expect(entry.toJson().containsKey('status'), isFalse);
    });

    test('an entry saved before #641 reads as unchecked for every profile',
        () async {
      for (final status in ['safe', 'avoid', 'caution', 'unchecked']) {
        SharedPreferences.setMockInitialValues({
          'scan_history': jsonEncode([legacy(status)]),
        });
        final entry = (await ScanHistoryService.recentScans()).single;
        expect(entry.statusFor(emptyProfile), AllergenStatus.unchecked,
            reason: status);
        expect(entry.statusFor(peanutProfile), AllergenStatus.unchecked,
            reason: status);
      }
    });

    test('a malformed allergens field reads as unchecked, never safe', () {
      final entry = ScanHistoryEntry.fromJson({
        ...legacy('safe'),
        'allergens': 'peanut',
        'verified': true,
      });
      expect(entry.allergens, isEmpty);
      expect(entry.statusFor(emptyProfile), AllergenStatus.unchecked);
    });
  });

  group('ScanHistoryService.refresh (#641)', () {
    late List<List<String>> calls;
    late List<Product> server;

    Future<List<Product>> fetch(List<String> ids) async {
      calls.add(ids);
      return server;
    }

    setUp(() {
      calls = [];
      server = [];
    });

    test('one fetch with every entry id, newest first', () async {
      await ScanHistoryService.record(_product('a'), emptyProfile);
      await ScanHistoryService.record(_product('b'), emptyProfile);

      await ScanHistoryService.refresh(fetch);

      expect(calls, [
        ['b', 'a'],
      ]);
    });

    test('a product that lost its check stops being green', () async {
      await ScanHistoryService.record(
          _product('a', verified: true), emptyProfile);
      server = [_product('a')];

      final refreshed = await ScanHistoryService.refresh(fetch);

      expect(refreshed!.single.statusFor(emptyProfile),
          AllergenStatus.unchecked);
      expect((await ScanHistoryService.recentScans()).single.statusFor(
          emptyProfile), AllergenStatus.unchecked);
    });

    test('server allergen data and name replace the saved snapshot', () async {
      final scannedAt = DateTime.utc(2026, 1, 1, 12);
      await ScanHistoryService.record(
        _product('a', name: 'ישן', verified: true),
        emptyProfile,
        now: scannedAt,
      );
      server = [
        _product('a',
            name: 'חדש',
            allergens: [_pa('peanut', 'contains')],
            verified: true),
      ];

      await ScanHistoryService.refresh(fetch);

      final entry = (await ScanHistoryService.recentScans()).single;
      expect(entry.nameHe, 'חדש');
      expect(entry.statusFor(peanutProfile), AllergenStatus.avoid);
      expect(entry.scannedAt, scannedAt);
    });

    test('offline: returns null and keeps the stored entries', () async {
      await ScanHistoryService.record(
        _product('a', allergens: [_pa('peanut', 'contains')], verified: true),
        emptyProfile,
      );

      final refreshed = await ScanHistoryService.refresh(
          (_) async => throw Exception('offline'));

      expect(refreshed, isNull);
      final entry = (await ScanHistoryService.recentScans()).single;
      expect(entry.statusFor(peanutProfile), AllergenStatus.avoid);
      expect(entry.statusFor(emptyProfile), AllergenStatus.safe);
    });

    test('an entry whose product the server did not return is kept',
        () async {
      await ScanHistoryService.record(_product('a'), emptyProfile);
      await ScanHistoryService.record(_product('b'), emptyProfile);
      server = [_product('a', verified: true)];

      final refreshed = await ScanHistoryService.refresh(fetch);

      expect(refreshed!.map((e) => e.productId), ['b', 'a']);
      expect(refreshed.first.nameHe, 'מוצר b');
      expect(refreshed.first.verified, isFalse);
    });

    test('empty history makes no request', () async {
      expect(await ScanHistoryService.refresh(fetch), isEmpty);
      expect(calls, isEmpty);
    });

    test('a scan recorded during the fetch survives the refresh', () async {
      await ScanHistoryService.record(_product('a'), emptyProfile);

      await ScanHistoryService.refresh((ids) async {
        await ScanHistoryService.record(_product('c'), emptyProfile);
        return [_product('a', verified: true)];
      });

      final stored = await ScanHistoryService.recentScans();
      expect(stored.map((e) => e.productId), ['c', 'a']);
      expect(stored.last.verified, isTrue);
    });

    test(
        'an entry saved before #641 is unchecked until refreshed, then '
        'follows the server', () async {
      SharedPreferences.setMockInitialValues({
        'scan_history': jsonEncode([
          {
            'product_id': 'p',
            'name_he': 'מוצר',
            'brand_name_he': null,
            'image_url': null,
            'status': 'safe',
            'scanned_at': '2026-01-01T12:00:00.000Z',
          },
        ]),
      });
      expect((await ScanHistoryService.recentScans()).single.statusFor(
          emptyProfile), AllergenStatus.unchecked);
      server = [_product('p', verified: true)];

      await ScanHistoryService.refresh(fetch);

      expect((await ScanHistoryService.recentScans()).single.statusFor(
          emptyProfile), AllergenStatus.safe);
    });

    test('a merged product is replaced by its target (#656)', () async {
      final scannedAt = DateTime.utc(2026, 1, 1, 12);
      await ScanHistoryService.record(
        _product('a', verified: true),
        emptyProfile,
        now: scannedAt,
      );
      server = [
        const Product(
          id: 'a',
          nameHe: 'ישן',
          isArchived: true,
          mergedIntoId: 'b',
        ),
        _product('b', name: 'חדש', verified: true),
      ];

      await ScanHistoryService.refresh(fetch);

      final stored = await ScanHistoryService.recentScans();
      expect(stored.map((e) => e.productId), ['b']);
      expect(stored.single.nameHe, 'חדש');
      expect(stored.single.scannedAt, scannedAt);
    });

    test('a merged entry whose target is already in history appears once '
        '(#656)', () async {
      final older = DateTime.utc(2026, 1, 1, 10);
      final newer = DateTime.utc(2026, 1, 1, 12);
      await ScanHistoryService.record(_product('b'), emptyProfile, now: older);
      await ScanHistoryService.record(_product('a'), emptyProfile, now: newer);
      server = [
        const Product(
          id: 'a',
          nameHe: 'ישן',
          isArchived: true,
          mergedIntoId: 'b',
        ),
        _product('b', name: 'חדש', verified: true),
      ];

      await ScanHistoryService.refresh(fetch);

      final stored = await ScanHistoryService.recentScans();
      expect(stored.map((e) => e.productId), ['b']);
      expect(stored.single.scannedAt, newer);
    });
  });

  group('ScanHistoryEntry.relativeTime', () {
    test('Hebrew relative labels', () async {
      final base = DateTime.utc(2026, 1, 10, 12);
      await ScanHistoryService.record(
        _product('a'),
        emptyProfile,
        now: base.subtract(const Duration(hours: 2)),
      );
      final entry = (await ScanHistoryService.recentScans()).single;
      expect(entry.relativeTime(base), 'לפני שעתיים');
      expect(
        entry.relativeTime(base.subtract(const Duration(hours: 2)))
            .contains('עתה'),
        isTrue,
      );
    });
  });
}
