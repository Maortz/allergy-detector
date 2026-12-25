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
/// insert only, only for signed-in clients, only unverified rows. Unverified
/// pins every server-owned column (PR #622 review): trust_score >= 0.7 draws
/// the verified check-mark, so the default 0.5 is the only allowed value, and
/// logo / notes / sync id / created_at are not the contributor's to choose.
const _contributorPolicy =
    'create policy "brands_contributor_insert_unverified" on brands '
    'for insert to authenticated with check ( is_verified = false '
    'and trust_score = 0.5 and logo_url is null and notes is null '
    'and external_source_id is null and created_at = now() )';

/// Every `brands` column (schema.sql), split by who may choose its value on a
/// contributor insert. A column added later must be placed in one of the two
/// sets, which forces a decision on whether the policy has to pin it.
const _contributorOwned = {'id', 'name_he', 'name_en'};
const _serverOwned = {
  'trust_score',
  'logo_url',
  'external_source_id',
  'created_at',
  'is_verified',
  'last_updated',
  'notes',
};

/// Column names of `create table brands (...)` in [sql].
Set<String> _brandColumns(String sql) {
  final body = RegExp(r'create table brands \((.*?)\n\);', dotAll: true)
      .firstMatch(sql)!
      .group(1)!;
  return {
    for (final line in body.split('\n'))
      if (RegExp(r'^\s+([a-z_]+)\s').firstMatch(line) case final m?)
        m.group(1)!,
  };
}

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

    test('the #505 migration drops and re-creates the same policy, so a '
        're-run (or a DB with the first is_verified-only version) ends with '
        'this definition', () {
      final sql = _normalized(migration);
      const drop = 'drop policy if exists '
          '"brands_contributor_insert_unverified" on brands;';
      expect(sql, contains('$drop $_contributorPolicy;'));
    });

    test('every brands column is either contributor-owned or pinned by the '
        'policy / the last_updated trigger', () {
      final columns = _brandColumns(schema);
      expect(columns, _contributorOwned.union(_serverOwned));
      RegExp word(String column) => RegExp('\\b$column\\b');
      for (final column in _serverOwned.difference({'last_updated'})) {
        expect(_contributorPolicy, contains(word(column)), reason: column);
      }
      for (final column in _contributorOwned) {
        expect(_contributorPolicy, isNot(contains(word(column))),
            reason: column);
      }
    });

    test('schema.sql and the #505 migration stamp last_updated on insert, so '
        'a contributor cannot back-date a new brand', () {
      const trigger = 'create trigger brands_set_last_updated before insert '
          'or update on brands for each row execute function '
          'public.set_brands_last_updated();';
      expect(_normalized(schema), contains(trigger));
      expect(
        _normalized(migration),
        contains('drop trigger if exists brands_set_last_updated on brands; '
            '$trigger'),
      );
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
