// Issue #703: a retry after a lost answer returns the saved product.
//
// The parity script compares only object names, so the text is pinned here;
// behaviour is checked on a scratch stack (PR body).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/schema_parity.dart';

// `flutter test` runs from app/, so the repo's supabase/ is one level up.
const _schemaPath = '../supabase/schema.sql';
const _migrationPath =
    '../supabase/migrations/20261228200000_add_product_request_ids.sql';
const _name = 'add_product_with_allergens';

const _table = 'create table if not exists public.product_submissions ( '
    'request_id uuid primary key, '
    'contributor_id uuid not null references auth.users(id) on delete cascade, '
    'product_id uuid references public.products(id) on delete cascade, '
    'created_at timestamptz not null default now() );';
const _signature = 'text, text, uuid, text, text, boolean, text, uuid[], '
    'uuid[], text, text, text, text';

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

void main() {
  late final String schema;
  late final String migration;

  setUpAll(() {
    schema = _read(_schemaPath);
    migration = _read(_migrationPath);
  });

  test('the migration declares the table, its RLS flag and the function', () {
    expect(parseDeclarations(migration), {
      'table|product_submissions',
      'rls|product_submissions',
      'function|$_name',
    });
  });

  test('schema.sql defines the function exactly as the migration does', () {
    expect(_function(schema, _name), _function(migration, _name));
  });

  test('both create the table with RLS and no client access', () {
    for (final sql in [schema, migration]) {
      final code = _code(sql);
      expect(code, contains(_table));
      expect(
        code,
        contains('alter table public.product_submissions '
            'enable row level security;'),
      );
      expect(
        code,
        contains('revoke all on table public.product_submissions '
            'from anon, authenticated;'),
      );
      expect(
        RegExp(r'create policy [^;]* on (public\.)?product_submissions')
            .hasMatch(code),
        isFalse,
      );
    }
  });

  test('the migration drops the 13-argument overload before creating the new '
      'one', () {
    final code = _code(migration);
    final drop =
        code.indexOf('drop function if exists public.$_name( $_signature );');
    expect(drop, isNonNegative);
    expect(drop, lessThan(code.indexOf('create or replace function public.$_name(')));
  });

  test('both grant the 14-argument function to the app roles', () {
    for (final sql in [schema, migration]) {
      expect(
        _code(sql),
        contains('grant execute on function public.$_name( $_signature, uuid ) '
            'to anon, authenticated;'),
      );
    }
  });

  test('the request id is a parameter and is claimed first', () {
    final fn = _code(_function(migration, _name));
    expect(fn, contains('p_request_id uuid default null )'));
    expect(
      fn,
      contains('on conflict on constraint product_submissions_pkey do nothing;'),
    );
    expect(
      fn,
      contains('where s.request_id = p_request_id '
          'and s.contributor_id = caller_id;'),
    );
    expect(fn, contains("using errcode = '22023'"));
    final claim = fn.indexOf('insert into public.product_submissions');
    expect(claim, greaterThan(fn.indexOf("using errcode = '42501'")));
    expect(claim, lessThan(fn.indexOf('insert into public.products (')));
    expect(claim, lessThan(fn.indexOf("using errcode = 'bc001'")));
  });

  test('the claim is linked to the product after every insert, and there is '
      'one result', () {
    final fn = _code(_function(migration, _name));
    final link = fn.indexOf(
        'update public.product_submissions s set product_id = new_product_id');
    expect(link, greaterThan(fn.indexOf('insert into public.pending_reviews')));
    expect('return query'.allMatches(fn), hasLength(1));
    expect(fn.indexOf('return query'), greaterThan(link));
  });

  test('the migration is idempotent', () {
    final code = _code(migration);
    expect(RegExp(r'create function ').hasMatch(code), isFalse);
    expect(code, isNot(contains('create table public.')));
  });
}
