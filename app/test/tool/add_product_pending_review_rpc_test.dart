import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// `flutter test` runs from app/, so the repo's supabase/ is one level up.
const _schemaPath = '../supabase/schema.sql';
const _migrationsDir = '../supabase/migrations';
const _migrationName = '20261223220000_add_product_queues_pending_review.sql';

/// The `create or replace function add_product_with_allergens(...) ... $$;`
/// statement in [sql], or null when [sql] does not define it.
String? _rpcDefinition(String sql) => RegExp(
  r'create or replace function (?:public\.)?add_product_with_allergens\(.*?\$\$;',
  dotAll: true,
).firstMatch(sql)?.group(0);

/// The newest migration (by its timestamp file name) that defines the RPC.
File _latestRpcMigration() {
  final files =
      Directory(_migrationsDir)
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.sql'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));
  return files.lastWhere((f) => _rpcDefinition(f.readAsStringSync()) != null);
}

void main() {
  final schemaRpc = _rpcDefinition(File(_schemaPath).readAsStringSync())!;
  final migration = File('$_migrationsDir/$_migrationName').readAsStringSync();

  group('add_product_with_allergens queues a pending review (#506)', () {
    test('the #506 migration redefines the RPC', () {
      expect(_rpcDefinition(migration), isNotNull);
    });

    test('schema.sql matches the newest migration that defines the RPC', () {
      final latest = _latestRpcMigration();
      expect(
        schemaRpc,
        _rpcDefinition(latest.readAsStringSync()),
        reason: '${latest.path} and schema.sql must stay byte-for-byte alike',
      );
    });

    test(
      'a submission inserts one pending_reviews row for the new product',
      () {
        final insert = RegExp(
          r'insert into public\.pending_reviews \(product_id, contributor_id, '
          r'allergen_reports\)\s+values \(\s+new_product_id,\s+caller_id,',
        );
        expect(insert.allMatches(schemaRpc), hasLength(1));
        // `status` is left to the column default, 'pending'.
        expect(schemaRpc, isNot(contains('pending_review_status')));
      },
    );

    test('allergen_reports carries the contains and may-contain picks', () {
      expect(
        schemaRpc,
        contains(
          RegExp(
            r"jsonb_build_object\('allergen_id', allergen_id, 'status', "
            r"'contains'\)\)\s+from unnest\(contain_ids\) as allergen_id",
          ),
        ),
      );
      expect(
        schemaRpc,
        contains(
          RegExp(
            r"jsonb_build_object\('allergen_id', allergen_id, 'status', "
            r"'may_contain'\)\)\s+from unnest\(may_contain_ids\) as allergen_id",
          ),
        ),
      );
      // No picks yields an empty array, never null (the column is not null).
      expect("'[]'::jsonb".allMatches(schemaRpc), hasLength(2));
    });

    test('the review is written in the same call, after the allergen rows', () {
      final allergens = schemaRpc.indexOf('insert into public.product_allergens');
      final review = schemaRpc.indexOf('insert into public.pending_reviews');
      final result = schemaRpc.indexOf('return query');
      expect(allergens, isNonNegative);
      expect(review, greaterThan(allergens));
      expect(result, greaterThan(review));
    });

    test('contributor_id comes from the session, not from a parameter', () {
      final params = RegExp(
        r'add_product_with_allergens\((.*?)\)\s+returns table',
        dotAll: true,
      ).firstMatch(schemaRpc)!.group(1)!;
      expect(params, isNot(contains('contributor')));
    });

    test('contributor_id is the session uid, read once up front', () {
      expect(schemaRpc, contains('caller_id uuid := auth.uid();'));
    });

    test('a call without a session is rejected before any write (#623)', () {
      final guard = RegExp(
        r"if caller_id is null then\s+raise exception "
        r"'add_product_with_allergens requires a signed-in session'\s+"
        r"using errcode = '42501'",
      );
      final match = guard.firstMatch(schemaRpc);
      expect(match, isNotNull);
      expect(
        match!.start,
        lessThan(schemaRpc.indexOf('insert into public.products')),
      );
    });

    test('the RPC stays SECURITY DEFINER with an empty search_path', () {
      // The insert therefore does not depend on the pending_reviews policies,
      // and no temp-schema relation can shadow the tables it writes (#623).
      expect(schemaRpc, contains("security definer set search_path = ''"));
      expect(schemaRpc, isNot(contains('search_path = public')));
    });

    test('every relation is schema-qualified (#623)', () {
      final body = schemaRpc.substring(schemaRpc.indexOf(r'as $$'));
      for (final table in [
        'products',
        'product_allergens',
        'pending_reviews',
        'brands',
      ]) {
        expect(
          RegExp('(?:into|from|join) $table\\b').hasMatch(body),
          isFalse,
          reason: '$table must be written as public.$table',
        );
      }
      expect(body, isNot(matches(RegExp(r'(?<![.\w])uid\('))));
    });

    test('the migration keeps EXECUTE for the app roles', () {
      expect(
        migration,
        contains(
          'grant execute on function public.add_product_with_allergens(\n'
          '  text, text, uuid, text, text, boolean, text, uuid[], uuid[]\n'
          ') to anon, authenticated;',
        ),
      );
    });
  });
}
