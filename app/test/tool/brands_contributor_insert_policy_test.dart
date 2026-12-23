import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// `flutter test` runs from app/, so the repo's supabase/ is one level up.
const _schemaPath = '../supabase/schema.sql';
const _migrationPath =
    '../supabase/migrations/20261223210000_add_brands_contributor_insert.sql';

/// [sql] without `--` line comments, whitespace collapsed to single spaces,
/// so a statement matches however it is wrapped.
String _normalized(String sql) => sql
    .replaceAll(RegExp(r'--[^\n]*'), '')
    .replaceAll(RegExp(r'\s+'), ' ');

/// Names of the `for insert` policies [sql] creates on `brands`.
Set<String> _brandInsertPolicies(String sql) => {
      for (final m in RegExp(
        r'create policy "([^"]+)" on (?:public\.)?brands for insert\b',
      ).allMatches(_normalized(sql)))
        m.group(1)!,
    };

/// The contributor policy of the maintainer's 2026-12-21 decision on #505:
/// insert only, only for signed-in clients, only unverified rows.
const _contributorPolicy =
    'create policy "brands_contributor_insert_unverified" on brands '
    'for insert to authenticated with check (is_verified = false)';

void main() {
  group('brands contributor insert policy (#505)', () {
    late String schema;
    late String migration;

    setUpAll(() {
      schema = File(_schemaPath).readAsStringSync();
      migration = File(_migrationPath).readAsStringSync();
    });

    test('schema.sql lets authenticated clients insert unverified brands only',
        () {
      expect(_normalized(schema), contains('$_contributorPolicy;'));
    });

    test('the #505 migration creates the same policy, guarded so a re-run is '
        'a no-op', () {
      final sql = _normalized(migration);
      expect(sql, contains(_contributorPolicy));
      expect(
        sql,
        contains("policyname = 'brands_contributor_insert_unverified'"),
      );
      expect(sql, contains('if not exists ( select 1 from pg_policies'));
    });

    test('brands has exactly two insert policies: admins (any row) and '
        'contributors (unverified rows)', () {
      expect(_brandInsertPolicies(schema),
          {'brands_admin_insert', 'brands_contributor_insert_unverified'});
      expect(
        _normalized(schema),
        contains('create policy "brands_admin_insert" on brands '
            'for insert with check (public.is_admin());'),
      );
    });

    test('no update policy lets a non-admin verify a brand', () {
      final updates = {
        for (final m in RegExp(
          r'create policy "([^"]+)" on (?:public\.)?brands for update\b',
        ).allMatches(_normalized(schema)))
          m.group(1)!,
      };
      expect(updates, {'brands_admin_update'});
      expect(
        _normalized(schema),
        contains('create policy "brands_admin_update" on brands for update '
            'using (public.is_admin()) with check (public.is_admin());'),
      );
    });
  });
}
