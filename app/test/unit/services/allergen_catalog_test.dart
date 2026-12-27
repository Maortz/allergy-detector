import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:app/core/prefs_keys.dart';
import 'package:app/models/allergen.dart';
import 'package:app/models/allergen_catalog_status.dart';
import 'package:app/services/allergen_catalog.dart';

const _milk = Allergen(id: 'milk', nameHe: 'חלב', nameEn: 'Milk', emoji: '🥛');
const _egg = Allergen(id: 'egg', nameHe: 'ביצים');
const _sesame = Allergen(id: 'sesame', nameHe: 'שומשום');

List<String> _ids(List<Allergen> list) => list.map((a) => a.id).toList();

Future<String?> _storedRaw() async =>
    (await SharedPreferences.getInstance()).getString(PrefsKeys.allergenCatalog);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('Allergen.toJson', () {
    test('round-trips through fromJson', () {
      final back = Allergen.fromJson(_milk.toJson());
      expect(back.id, 'milk');
      expect(back.nameHe, 'חלב');
      expect(back.nameEn, 'Milk');
      expect(back.emoji, '🥛');
      expect(back.iconUrl, isNull);
    });
  });

  group('AllergenCatalogStore', () {
    test('nothing stored reads as empty', () async {
      expect(await AllergenCatalogStore.load(), isEmpty);
    });

    test('save then load keeps order and fields', () async {
      await AllergenCatalogStore.save([_milk, _egg]);
      final loaded = await AllergenCatalogStore.load();
      expect(_ids(loaded), ['milk', 'egg']);
      expect(loaded.first.nameEn, 'Milk');
    });

    test('corrupt stored value reads as nothing stored', () async {
      for (final raw in ['[{"id":', '{"id":"milk"}', '[{"name_he":"חלב"}]']) {
        SharedPreferences.setMockInitialValues({PrefsKeys.allergenCatalog: raw});
        expect(await AllergenCatalogStore.load(), isEmpty, reason: raw);
      }
    });
  });

  group('AllergenCatalog', () {
    test('starts loading with no list', () {
      final catalog = AllergenCatalog(fetch: () async => [_milk]);
      addTearDown(catalog.dispose);
      expect(catalog.status, AllergenCatalogStatus.loading);
      expect(catalog.hasList, isFalse);
    });

    test('loadStored publishes the stored list as ready', () async {
      await AllergenCatalogStore.save([_milk, _egg]);
      final catalog = AllergenCatalog(fetch: () async => [_milk]);
      addTearDown(catalog.dispose);
      var notified = 0;
      catalog.addListener(() => notified++);
      await catalog.loadStored();
      expect(_ids(catalog.allergens), ['milk', 'egg']);
      expect(catalog.status, AllergenCatalogStatus.ready);
      expect(notified, 1);
    });

    test('a successful refresh publishes and stores the new list', () async {
      final catalog = AllergenCatalog(fetch: () async => [_sesame]);
      addTearDown(catalog.dispose);
      await catalog.refresh();
      expect(_ids(catalog.allergens), ['sesame']);
      expect(catalog.status, AllergenCatalogStatus.ready);
      expect(catalog.lastError, isNull);
      expect(_ids(await AllergenCatalogStore.load()), ['sesame']);
    });

    test('a failed refresh keeps the stored list and does not write it', () async {
      await AllergenCatalogStore.save([_milk, _egg]);
      final before = await _storedRaw();
      final catalog = AllergenCatalog(fetch: () async => throw Exception('SocketException'));
      addTearDown(catalog.dispose);
      await catalog.loadStored();
      await catalog.refresh();
      expect(_ids(catalog.allergens), ['milk', 'egg']);
      expect(catalog.status, AllergenCatalogStatus.ready);
      expect(catalog.lastError, isNotNull);
      expect(await _storedRaw(), before);
    });

    test('an empty refresh keeps the stored list and does not write it', () async {
      await AllergenCatalogStore.save([_milk]);
      final before = await _storedRaw();
      final catalog = AllergenCatalog(fetch: () async => const []);
      addTearDown(catalog.dispose);
      await catalog.loadStored();
      await catalog.refresh();
      expect(_ids(catalog.allergens), ['milk']);
      expect(catalog.status, AllergenCatalogStatus.ready);
      expect(await _storedRaw(), before);
    });

    test('a failed refresh with nothing stored is unavailable', () async {
      final catalog = AllergenCatalog(fetch: () async => throw Exception('down'));
      addTearDown(catalog.dispose);
      await catalog.refresh();
      expect(catalog.status, AllergenCatalogStatus.unavailable);
      expect(catalog.hasList, isFalse);
      expect(await _storedRaw(), isNull);
    });

    test('a fetcher that throws synchronously counts as a failed refresh', () async {
      final catalog = AllergenCatalog(fetch: () => throw StateError('no Supabase'));
      addTearDown(catalog.dispose);
      await catalog.refresh();
      expect(catalog.status, AllergenCatalogStatus.unavailable);
    });

    test('a retry after unavailable goes back to loading, then ready', () async {
      var calls = 0;
      final answer = Completer<List<Allergen>>();
      final catalog = AllergenCatalog(fetch: () {
        calls++;
        return calls == 1
            ? Future<List<Allergen>>.error(Exception('down'))
            : answer.future;
      });
      addTearDown(catalog.dispose);
      await catalog.refresh();
      expect(catalog.status, AllergenCatalogStatus.unavailable);
      final retry = catalog.refresh();
      expect(catalog.status, AllergenCatalogStatus.loading);
      answer.complete([_egg]);
      await retry;
      expect(catalog.status, AllergenCatalogStatus.ready);
    });

    test('concurrent refreshes share one request', () async {
      var calls = 0;
      final answer = Completer<List<Allergen>>();
      final catalog = AllergenCatalog(fetch: () {
        calls++;
        return answer.future;
      });
      addTearDown(catalog.dispose);
      final a = catalog.refresh();
      final b = catalog.refresh();
      answer.complete([_milk]);
      await Future.wait([a, b]);
      expect(calls, 1);
    });

    test('a refresh that finishes after dispose does not throw', () async {
      final answer = Completer<List<Allergen>>();
      final catalog = AllergenCatalog(fetch: () => answer.future);
      final pending = catalog.refresh();
      catalog.dispose();
      answer.complete([_milk]);
      await expectLater(pending, completes);
    });
  });
}
