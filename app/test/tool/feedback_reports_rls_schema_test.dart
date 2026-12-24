import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/schema_parity.dart';

// `flutter test` runs from app/, so the repo's supabase/ is one level up.
const _schemaPath = '../supabase/schema.sql';
const _migrationsDir = '../supabase/migrations';
const _migrationPath =
    '$_migrationsDir/20261223100000_enable_feedback_reports_rls.sql';

/// The #607 policies on `feedback_reports`, each with the clauses it must
/// carry (comments stripped, whitespace collapsed, lower case).
const _policies = {
  'feedback_reports_public_insert':
      'for insert to anon, authenticated with check (true)',
  'feedback_reports_admin_select': 'for select using (public.is_admin())',
  'feedback_reports_admin_update':
      'for update using (public.is_admin()) with check (public.is_admin())',
  'feedback_reports_admin_delete': 'for delete using (public.is_admin())',
};

final _expectedKeys = {
  'rls|feedback_reports',
  for (final name in _policies.keys) 'policy|feedback_reports|$name',
};

String _read(String path) => File(path).readAsStringSync();

/// The `feedback_reports` RLS flag and policies [sql] declares, in the
/// schema-parity key shape (`rls|<table>`, `policy|<table>|<name>`).
Set<String> _rlsKeys(String sql) => parseDeclarations(sql)
    .where((key) =>
        key == 'rls|feedback_reports' ||
        key.startsWith('policy|feedback_reports|'))
    .toSet();

/// [sql] without comments, whitespace collapsed to one space, lower case.
String _code(String sql) => sql
    .replaceAll(RegExp(r'/\*[\s\S]*?\*/'), ' ')
    .replaceAll(RegExp(r'--[^\n]*'), '')
    .replaceAll(RegExp(r'\s+'), ' ')
    .toLowerCase();

/// The normalised `create policy "<name>" on ... ;` statement in [sql].
String _policyStatement(String sql, String name) {
  final match = RegExp(
    'create policy "$name" on (?:public\\.)?feedback_reports [^;]*;',
  ).firstMatch(_code(sql));
  if (match == null) throw StateError('no `create policy "$name"` found');
  return match.group(0)!;
}

void main() {
  group('feedback_reports RLS (#607)', () {
    test('schema.sql enables RLS and declares exactly the four policies', () {
      expect(_rlsKeys(_read(_schemaPath)), _expectedKeys);
    });

    test('the #607 migration declares the same RLS flag and policies', () {
      expect(_rlsKeys(_read(_migrationPath)), _expectedKeys);
    });

    test('every feedback_reports RLS object in schema.sql is declared by a '
        'migration (the offline half of check-schema-parity.sh)', () {
      final migrated = <String>{
        for (final file in Directory(_migrationsDir)
            .listSync()
            .whereType<File>()
            .where((f) => f.path.endsWith('.sql')))
          ..._rlsKeys(file.readAsStringSync()),
      };
      expect(migrated, containsAll(_rlsKeys(_read(_schemaPath))));
    });

    for (final MapEntry(key: name, value: clauses) in _policies.entries) {
      test('$name carries `$clauses` in schema.sql and the migration', () {
        expect(_policyStatement(_read(_schemaPath), name), contains(clauses));
        expect(
            _policyStatement(_read(_migrationPath), name), contains(clauses));
      });
    }

    test('schema.sql creates the policies after public.is_admin()', () {
      final code = _code(_read(_schemaPath));
      final isAdmin =
          code.indexOf('create or replace function public.is_admin()');
      expect(isAdmin, isNonNegative);
      for (final name in _policies.keys) {
        expect(code.indexOf('create policy "$name"'), greaterThan(isAdmin),
            reason: name);
      }
    });

    test('the migration can be re-run: each policy is dropped if it exists '
        'before it is created', () {
      final code = _code(_read(_migrationPath));
      for (final name in _policies.keys) {
        final drop = code.indexOf(
            'drop policy if exists "$name" on public.feedback_reports;');
        expect(drop, isNonNegative, reason: name);
        expect(code.indexOf('create policy "$name"'), greaterThan(drop),
            reason: name);
      }
    });
  });
}
