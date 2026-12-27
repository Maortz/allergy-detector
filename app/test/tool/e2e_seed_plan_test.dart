import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../test_fixtures/e2e_fixture_data.dart';
import '../../tool/e2e_seed/seed_plan.dart';

final _rest = Uri.parse('http://127.0.0.1:54321/rest/v1');

/// [row] without `status` / `checked_at`: they follow `verified` and are
/// pinned in the 'product check status (#645)' group.
Map<String, Object?> _withoutCheckStatus(Map<String, Object?> row) =>
    Map.of(row)
      ..remove('status')
      ..remove('checked_at');

void main() {
  group('rows', () {
    test('brandRow', () {
      expect(brandRow(E2eBrands.hebrewOnly), {
        'id': E2eBrands.hebrewOnlyId,
        'name_he': 'מאפיית הכפר',
        'name_en': null,
        'trust_score': 0.6,
        'logo_url': null,
        'external_source_id': null,
        'created_at': E2eTimestamps.catalog,
      });
    });

    test('productRow', () {
      expect(_withoutCheckStatus(productRow(E2eProducts.mayContainMilk)), {
        'id': E2eProducts.mayContainMilk.id,
        'name_he': 'עוגיות שיבולת שועל',
        'barcode': '9520428000020',
        'brand_id': E2eBrands.trustedId,
        'category': 'מאפים',
        'ingredients': 'שיבולת שועל, סוכר, שמן צמחי. עלול להכיל חלב.',
        'is_kosher': true,
        'image_url': null,
        'external_source_id': null,
        'last_synced_at': null,
        'is_archived': false,
        // Every fixture except `unverified` is seeded checked (#640).
        'verified': true,
        'created_at': E2eTimestamps.catalog,
      });
      expect(productRow(E2eProducts.unverified)['verified'], isFalse);
    });

    test('productAllergenRows', () {
      final p = E2eProducts.containsPeanutMayContainMilk;
      expect(productAllergenRows(p), [
        {'product_id': p.id, 'allergen_id': E2eAllergens.peanutsId, 'severity': 'contains'},
        {'product_id': p.id, 'allergen_id': E2eAllergens.dairyId, 'severity': 'may_contain'},
      ]);
    });

    test('pendingReviewRow (rejected)', () {
      final r = E2ePendingReviews.rejected;
      expect(pendingReviewRow(r), {
        'id': r.id,
        'product_id': E2eProducts.noBrand.id,
        'contributor_id': E2eIds.contributor,
        'allergen_reports': [
          {'allergen_id': E2eAllergens.glutenId, 'status': 'contains'},
        ],
        'contributor_note': null,
        'status': 'rejected',
        'rejection_reason': 'המידע אינו תואם לאריזה',
        'reviewer_id': E2eIds.reviewer,
        'created_at': '2026-01-01T13:00:00Z',
        'reviewed_at': '2026-01-01T19:00:00Z',
      });
    });
  });

  group('steps', () {
    test('scope query selects fixture-range ids and reserved barcodes', () {
      final req = fixtureProductScopeQuery().toRequest(_rest);
      expect(req.method, 'GET');
      expect(req.uri.path, '/rest/v1/products');
      expect(req.uri.queryParameters, {
        'select': 'id',
        'or': '(barcode.like.9520428*,and(id.gte.${E2eIds.rangeLow},'
            'id.lte.${E2eIds.rangeHigh}))',
      });
    });

    test('purge deletes feedback first, then products, then fixture reviews',
        () {
      final steps = purgeSteps(const ['b-id', 'a-id']);
      expect(steps.map((s) => (s.runtimeType, s.table)), [
        (DeleteRows, 'feedback_reports'),
        (DeleteRows, 'products'),
        (DeleteRows, 'pending_reviews'),
      ]);
      expect((steps[0] as DeleteRows).filters, {'product_id': 'in.(a-id,b-id)'});
      expect((steps[1] as DeleteRows).filters, {'id': 'in.(a-id,b-id)'});
    });

    test('purge with no products only clears fixture-range reviews', () {
      expect(purgeSteps(const []).map((s) => s.table), ['pending_reviews']);
    });

    test('write order respects foreign keys', () {
      expect(writeSteps().map((s) => (s.runtimeType, s.table)), [
        (UpsertRows, 'brands'),
        (DeleteRows, 'brands'),
        (InsertRows, 'products'),
        (InsertRows, 'product_allergens'),
        (InsertRows, 'pending_reviews'),
      ]);
    });

    test('writes exactly the manifest', () {
      int rows(String table) => writeSteps()
          .where((s) => s.table == table)
          .map((s) => switch (s) {
                InsertRows(:final rows) || UpsertRows(:final rows) => rows.length,
                _ => 0,
              })
          .fold(0, (a, b) => a + b);
      expect(rows('brands'), E2eBrands.all.length);
      expect(rows('products'), E2eProducts.all.length);
      expect(rows('product_allergens'),
          E2eProducts.all.fold<int>(0, (n, p) => n + p.allergens.length));
      expect(rows('pending_reviews'), E2ePendingReviews.all.length);
    });

    test('bulk rows share one key set (PostgREST bulk insert requirement)', () {
      for (final s in writeSteps()) {
        final rows = switch (s) {
          InsertRows(:final rows) || UpsertRows(:final rows) => rows,
          _ => const <Map<String, Object?>>[],
        };
        for (final r in rows) {
          expect(r.keys.toSet(), rows.first.keys.toSet(), reason: s.table);
        }
      }
    });

    test('no delete is ever unscoped', () {
      final deletes = [...purgeSteps(const ['x']), ...writeSteps()]
          .whereType<DeleteRows>();
      for (final d in deletes) {
        expect(d.filters, isNotEmpty, reason: d.table);
        expect(
          d.filters.values.any(
            (v) => v.contains(E2eIds.rangeLow) || v.startsWith('in.('),
          ),
          isTrue,
          reason: d.table,
        );
      }
    });

    test('stale-brand delete keeps every live fixture brand', () {
      final d = writeSteps().whereType<DeleteRows>().single;
      for (final b in E2eBrands.all) {
        expect(d.filters['and'], contains(b.id));
      }
      expect(d.filters['and'], contains('id.not.in.('));
    });

    test('the plan is deterministic', () {
      String dump() => writeSteps()
          .map((s) => s.toRequest(_rest))
          .map((r) => '${r.method} ${r.uri} ${r.body}')
          .join('\n');
      expect(dump(), dump());
    });
  });

  group('requests', () {
    test('insert', () {
      final req = writeSteps()[2].toRequest(_rest);
      expect(req.method, 'POST');
      expect(req.uri.path, '/rest/v1/products');
      expect(req.headers['Prefer'], 'return=minimal');
      expect(jsonDecode(req.body!), hasLength(E2eProducts.all.length));
    });

    test('upsert', () {
      final req = writeSteps().first.toRequest(_rest);
      expect(req.uri.queryParameters, {'on_conflict': 'id'});
      expect(req.headers['Prefer'], 'resolution=merge-duplicates,return=minimal');
    });

    test('delete', () {
      final req = purgeSteps(const ['p']).first.toRequest(_rest);
      expect(req.method, 'DELETE');
      expect(req.uri.path, '/rest/v1/feedback_reports');
      expect(req.uri.queryParameters, {'product_id': 'in.(p)'});
      expect(req.body, isNull);
    });

    test('admin patch', () {
      const uid = '0f8b2c4e-1d2a-4b3c-9e8f-0123456789ab';
      final req = adminStep(uid, isAdmin: true).toRequest(_rest);
      expect(req.method, 'PATCH');
      expect(req.uri.path, '/rest/v1/profiles');
      expect(req.uri.queryParameters, {'id': 'eq.$uid'});
      expect(req.headers['Prefer'], 'return=representation');
      expect(jsonDecode(req.body!), {'is_admin': true});
    });
  });

  group('product check status (#645)', () {
    test('a verified fixture is seeded checked, at the catalog time', () {
      final row = productRow(E2eProducts.noAllergens);
      expect(row['verified'], isTrue);
      expect(row['status'], 'checked');
      expect(row['checked_at'], E2eTimestamps.catalog);
    });

    test('an unverified fixture is seeded unchecked', () {
      final row = productRow(E2eProducts.unverified);
      expect(row['verified'], isFalse);
      expect(row['status'], 'unchecked');
      expect(row['checked_at'], isNull);
    });

    test('status is checked exactly when verified, for every fixture', () {
      for (final p in E2eProducts.all) {
        final row = productRow(p);
        expect(row['status'], p.verified ? 'checked' : 'unchecked',
            reason: p.key);
        expect(row['checked_at'] != null, p.verified, reason: p.key);
      }
    });

    test('productRow writes only columns schema.sql gives products', () {
      final body = RegExp(r'create table products \((.*?)\n\);', dotAll: true)
          .firstMatch(File('../supabase/schema.sql').readAsStringSync())!
          .group(1)!;
      final columns = {
        for (final line in body.split('\n').map((l) => l.trim()))
          if (line.isNotEmpty && !line.startsWith('--'))
            RegExp(r'^\w+').firstMatch(line)!.group(0)!,
      };
      expect(productRow(E2eProducts.noAllergens).keys,
          everyElement(isIn(columns)));
    });
  });

  test('the seed CLI sources never import package: libraries', () {
    final files = [
      File('tool/seed_e2e.dart'),
      ...Directory('tool/e2e_seed').listSync().whereType<File>(),
    ].where((f) => f.path.endsWith('.dart'));
    for (final f in files) {
      expect(f.readAsStringSync(), isNot(contains("import 'package:")),
          reason: f.path);
    }
  });
}
