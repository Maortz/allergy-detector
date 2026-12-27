// Issue #650: my_contributions() and my_votes() return only the caller's own
// revisions and votes (community-verification design 4.2/4.3). schema.sql and
// the migration define them identically; behaviour is checked in a rolled-back
// transaction (PR body).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/schema_parity.dart';

// `flutter test` runs from app/, so the repo's supabase/ is one level up.
const _schemaPath = '../supabase/schema.sql';
const _migrationPath =
    '../supabase/migrations/20261225160000_add_my_contributions_functions.sql';
const _functions = ['my_contributions', 'my_votes'];

String _read(String path) => File(path).readAsStringSync();

/// [sql] without comments, whitespace collapsed to one space, lower case.
String _code(String sql) => sql
    .replaceAll(RegExp(r'/\*[\s\S]*?\*/'), ' ')
    .replaceAll(RegExp(r'--[^\n]*'), '')
    .replaceAll(RegExp(r'\s+'), ' ')
    .toLowerCase();

/// The raw `create or replace function public.<name>( ... $$;` statement.
String _function(String sql, String name) {
  final match = RegExp(
    'create or replace function public\\.$name\\(.*?\\\$\\\$;',
    dotAll: true,
  ).firstMatch(sql);
  if (match == null) throw StateError('no function $name found');
  return match.group(0)!;
}

/// The `returns table ( ... )` column list of [fn], normalised by [_code].
String _returns(String fn) => RegExp(r'returns table \((.*?)\) language')
    .firstMatch(_code(fn))!
    .group(1)!;

void main() {
  late final String schema;
  late final String migration;
  setUpAll(() {
    schema = _read(_schemaPath);
    migration = _read(_migrationPath);
  });

  test('the migration declares exactly the two functions', () {
    expect(parseDeclarations(migration),
        {'function|my_contributions', 'function|my_votes'});
  });

  test('schema.sql and the migration define each function identically', () {
    for (final name in _functions) {
      expect(_function(schema, name), _function(migration, name), reason: name);
    }
  });

  test('both are STABLE SECURITY DEFINER with an empty search_path', () {
    for (final name in _functions) {
      expect(_code(_function(migration, name)),
          contains("language sql stable security definer set search_path = ''"),
          reason: name);
    }
  });

  test('neither returns a user id', () {
    for (final name in _functions) {
      final columns = _returns(_function(migration, name));
      expect(columns, isNot(contains('proposer_id')), reason: name);
      expect(columns, isNot(contains('voter_id')), reason: name);
    }
  });

  test('my_contributions returns only the caller revisions, newest first', () {
    final fn = _code(_function(migration, 'my_contributions'));
    expect(
        fn,
        contains('where auth.uid() is not null and r.proposer_id = auth.uid() '
            'order by r.created_at desc, r.id desc;'));
    expect(fn, contains('public.is_trusted_account(v.voter_id)'));
    expect(fn, contains("r.changes ? 'barcode'"));
    expect(fn, contains("r.changes ? 'label_photo_path'"));
  });

  test('my_votes returns only the caller votes on other people revisions', () {
    final fn = _code(_function(migration, 'my_votes'));
    expect(
        fn,
        contains('where auth.uid() is not null and v.voter_id = auth.uid() '
            'and r.proposer_id is distinct from auth.uid() '
            'order by v.created_at desc, v.id desc;'));
  });

  test('only signed-in sessions may call them', () {
    for (final sql in [schema, migration]) {
      final code = _code(sql);
      for (final name in _functions) {
        final revoke = code.indexOf(
            'revoke execute on function public.$name() from public, anon;');
        final grant = code
            .indexOf('grant execute on function public.$name() to authenticated;');
        expect(revoke, isNonNegative, reason: name);
        expect(grant, greaterThan(revoke), reason: name);
      }
    }
  });

  test(
      'schema.sql defines them after review_queue (sql bodies are checked '
      'when created)', () {
    final code = _code(schema);
    final queue = code.indexOf('create or replace function public.review_queue(');
    expect(queue, isNonNegative);
    for (final name in _functions) {
      expect(code.indexOf('create or replace function public.$name('),
          greaterThan(queue),
          reason: name);
    }
  });
}
