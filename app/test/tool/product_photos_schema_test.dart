// Issue #648: the product-photos bucket, the per-account photo folders, the
// daily cap, the storage insert policy and the photo path guard triggers.
//
// Text-level checks: supabase/schema.sql must mirror the migration, every
// SECURITY DEFINER function pins an empty search_path, clients cannot read the
// folders table or call the guard, and the bucket is public but closed to
// listing, replacing and deleting (only an insert policy). The behaviour was
// checked on a scratch stack (see the PR); CI's E2E job applies every
// migration from scratch.

import 'dart:io';

import 'package:app/services/product_photo_service.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../tool/schema_parity.dart';

// `flutter test` runs from app/, so the repo's supabase/ is one level up.
const _schemaPath = '../supabase/schema.sql';
const _migrationPath =
    '../supabase/migrations/20261225170000_add_product_photos.sql';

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

const _functions = {
  'product_photo_folder',
  'current_product_photo_folder',
  'product_photos_daily_cap',
  'product_photo_uploads_today',
  'assert_own_product_photo',
  'guard_products_photo_paths',
  'guard_product_revisions_photo_paths',
};

const _definer = {
  'product_photo_folder',
  'current_product_photo_folder',
  'product_photo_uploads_today',
  'guard_products_photo_paths',
  'guard_product_revisions_photo_paths',
};

void main() {
  late final String schema;
  late final String migration;

  setUpAll(() {
    schema = _read(_schemaPath);
    migration = _read(_migrationPath);
  });

  group('product photos (#648) in schema.sql and the migration', () {
    test(
      'the migration declares the folders table with RLS, seven functions '
      'and two triggers',
      () {
        // parseDeclarations keeps only public-schema policies, so the
        // storage.objects policy is pinned by its own test below.
        expect(parseDeclarations(migration), {
          'table|product_photo_folders',
          'rls|product_photo_folders',
          for (final f in _functions) 'function|$f',
          'trigger|products_guard_photo_paths',
          'trigger|product_revisions_guard_photo_paths',
        });
      },
    );

    test('schema.sql declares everything the migration declares', () {
      expect(
        parseDeclarations(schema),
        containsAll(parseDeclarations(migration)),
      );
    });

    test('schema.sql and the migration define each function identically', () {
      for (final f in _functions) {
        expect(_function(schema, f), _function(migration, f), reason: f);
      }
    });

    test('every function pins an empty search_path', () {
      for (final f in _functions) {
        expect(
          _code(_function(migration, f)),
          contains("set search_path = ''"),
          reason: f,
        );
      }
    });

    test('exactly the definer set is SECURITY DEFINER', () {
      for (final f in _functions) {
        final code = _code(_function(migration, f));
        expect(
          code.contains("security definer set search_path = ''"),
          _definer.contains(f),
          reason: f,
        );
      }
    });

    test('every relation is schema-qualified', () {
      for (final f in _functions) {
        final fn = _code(_function(migration, f));
        final body = fn.substring(fn.indexOf(r'as $$'));
        for (final table in [
          'product_photo_folders',
          'objects',
          'products',
          'product_revisions',
        ]) {
          expect(
            RegExp('(?:into|from|join|update) $table\\b').hasMatch(body),
            isFalse,
            reason: '$f: $table must be schema-qualified',
          );
        }
        expect(body, isNot(matches(RegExp(r'(?<![.\w])uid\('))), reason: f);
      }
    });

    test('the folders table is closed to clients', () {
      for (final sql in [schema, migration]) {
        final code = _code(sql);
        expect(
          code,
          contains(
            'alter table public.product_photo_folders enable row level '
            'security;',
          ),
        );
        expect(
          code,
          contains(
            'revoke all on table public.product_photo_folders from anon, '
            'authenticated;',
          ),
        );
        expect(
          RegExp(
            r'grant [a-z, ]+ on (table )?public\.product_photo_folders',
          ).hasMatch(code),
          isFalse,
        );
      }
    });

    test('clients cannot call the guard and its helper', () {
      for (final sql in [schema, migration]) {
        final code = _code(sql);
        for (final sig in [
          'assert_own_product_photo(text)',
          'guard_products_photo_paths()',
          'guard_product_revisions_photo_paths()',
        ]) {
          expect(
            code,
            contains(
              'revoke execute on function public.$sig from public, anon, '
              'authenticated;',
            ),
            reason: sig,
          );
          expect(
            code,
            isNot(contains('grant execute on function public.$sig')),
            reason: sig,
          );
        }
      }
    });

    test('the folder and the cap functions are for signed-in sessions only', () {
      for (final sql in [schema, migration]) {
        final code = _code(sql);
        for (final f in [
          'product_photo_folder',
          'current_product_photo_folder',
          'product_photos_daily_cap',
          'product_photo_uploads_today',
        ]) {
          expect(
            code,
            contains('revoke execute on function public.$f() from public, anon;'),
            reason: f,
          );
          expect(
            code,
            contains('grant execute on function public.$f() to authenticated;'),
            reason: f,
          );
        }
      }
    });

    test('the daily cap is 100', () {
      expect(
        _code(_function(migration, 'product_photos_daily_cap')),
        contains('select 100;'),
      );
    });

    test('the bucket is public, 5 MB, images only', () {
      for (final sql in [schema, migration]) {
        final code = _code(sql);
        expect(
          code,
          contains(
            "'product-photos', 'product-photos', true, 5242880, "
            "array['image/jpeg', 'image/png', 'image/webp', 'image/heic', "
            "'image/heif']",
          ),
        );
      }
    });

    test(
      'the only product-photos policy is the owner insert, one folder deep, '
      'capped',
      () {
        for (final sql in [schema, migration]) {
          final code = _code(sql);
          expect(
            RegExp("bucket_id = 'product-photos'").allMatches(code).length,
            greaterThanOrEqualTo(1),
          );
          expect(
            code,
            contains(
              'create policy "product_photos_owner_insert" on storage.objects '
              "for insert to authenticated with check ( bucket_id = "
              "'product-photos'",
            ),
          );
          expect(
            code,
            contains(
              '(storage.foldername(name))[1] = '
              '(select public.current_product_photo_folder())',
            ),
          );
          expect(
            code,
            contains('array_length(storage.foldername(name), 1) = 1'),
          );
          expect(
            code,
            contains(
              'public.product_photo_uploads_today() < '
              'public.product_photos_daily_cap()',
            ),
          );
          expect(
            RegExp(r'create policy "product_photos_[a-z_]+"')
                .allMatches(code)
                .length,
            1,
          );
        }
      },
    );

    test('both triggers run before insert', () {
      for (final sql in [schema, migration]) {
        final code = _code(sql);
        expect(
          code,
          contains(
            'create trigger products_guard_photo_paths before insert on '
            'public.products for each row execute function '
            'public.guard_products_photo_paths();',
          ),
        );
        expect(
          code,
          contains(
            'create trigger product_revisions_guard_photo_paths before insert '
            'on public.product_revisions for each row execute function '
            'public.guard_product_revisions_photo_paths();',
          ),
        );
      }
    });

    test('the guard checks image_url and label_photo_path of products and '
        'revisions', () {
      expect(
        _code(_function(migration, 'guard_products_photo_paths')),
        allOf(
          contains('assert_own_product_photo(new.image_url)'),
          contains('assert_own_product_photo(new.label_photo_path)'),
        ),
      );
      expect(
        _code(_function(migration, 'guard_product_revisions_photo_paths')),
        allOf(
          contains("assert_own_product_photo(new.changes ->> 'image_url')"),
          contains(
            "assert_own_product_photo(new.changes ->> 'label_photo_path')",
          ),
        ),
      );
    });

    test('the migration is idempotent', () {
      final code = _code(migration);
      expect(
        code,
        contains('create table if not exists public.product_photo_folders'),
      );
      expect(
        code,
        contains(
          'drop trigger if exists products_guard_photo_paths on '
          'public.products;',
        ),
      );
      expect(
        code,
        contains(
          'drop trigger if exists product_revisions_guard_photo_paths on '
          'public.product_revisions;',
        ),
      );
      expect(
        code,
        contains(
          'drop policy if exists "product_photos_owner_insert" on '
          'storage.objects;',
        ),
      );
      expect(code, contains('on conflict (id) do update'));
    });

    test('the app uploads to the bucket the migration creates', () {
      expect(ProductPhotoService.bucket, 'product-photos');
    });
  });
}
