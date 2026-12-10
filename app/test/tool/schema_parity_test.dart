import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/schema_parity.dart';

void main() {
  group('parseDeclarations', () {
    test('collects tables with or without schema / if not exists', () {
      final declared = parseDeclarations('''
create table brands (id uuid primary key);
create table if not exists public.pending_reviews (id uuid);
CREATE TABLE "MixedCase" (id int);
''');

      expect(declared, {
        'table|brands',
        'table|pending_reviews',
        'table|MixedCase',
      });
    });

    test('collects functions, with or without `or replace` and schema', () {
      final declared = parseDeclarations('''
create or replace function add_product_with_allergens(p_name_he text)
returns void language sql as \$\$ select 1 \$\$;
create function public.is_admin() returns boolean language sql as \$\$ select true \$\$;
''');

      expect(declared, {
        'function|add_product_with_allergens',
        'function|is_admin',
      });
    });

    test('keys policies by table and keeps quoted names verbatim', () {
      final declared = parseDeclarations('''
create policy "profiles are self-readable"
  on profiles for select
  using (auth.uid() = id);
create policy brands_public_read on public.brands for select using (true);
''');

      expect(declared, {
        'policy|profiles|profiles are self-readable',
        'policy|brands|brands_public_read',
      });
    });

    test('collects RLS-enabled tables despite aligned whitespace', () {
      final declared = parseDeclarations('''
alter table brands            enable row level security;
alter table public.reviews   enable row level security;
''');

      expect(declared, {'rls|brands', 'rls|reviews'});
    });

    test('collects enum types and triggers (triggers by name only)', () {
      final declared = parseDeclarations('''
create type pending_review_status as enum ('pending', 'approved');
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();
''');

      expect(declared, {
        'type|pending_review_status',
        'trigger|on_auth_user_created',
      });
    });

    test('ignores declarations inside comments', () {
      final declared = parseDeclarations('''
-- create table ghost (id int);
/* create policy "phantom" on brands
   for select using (true); */
create table real_table (id int); -- create function nope()
''');

      expect(declared, {'table|real_table'});
    });

    test('skips tables, functions and policies outside the public schema', () {
      final declared = parseDeclarations('''
create table auth.shadow (id int);
create function cron.helper() returns void language sql as \$\$ \$\$;
create policy "p" on storage.objects for select using (true);
''');

      expect(declared, isEmpty);
    });

    test('ignores grants and other statements that only mention objects', () {
      final declared = parseDeclarations('''
grant execute on function add_product_with_allergens(text) to anon;
revoke update on products from anon, authenticated;
create index idx_products_barcode on products(barcode);
create extension if not exists pg_cron;
''');

      expect(declared, isEmpty);
    });
  });

  group('parseCatalogRows', () {
    test('trims rows and drops blank lines', () {
      expect(parseCatalogRows('table|brands\n\n  policy|brands|x  \n'), {
        'table|brands',
        'policy|brands|x',
      });
    });
  });

  group('missingObjects', () {
    test('returns the sorted declarations absent from the catalog', () {
      expect(
        missingObjects({'table|b', 'table|a', 'function|f'}, {'function|f'}),
        ['table|a', 'table|b'],
      );
    });

    test('ignores objects that exist only in the database', () {
      expect(
        missingObjects({'table|a'}, {'table|a', 'table|supabase_internal'}),
        isEmpty,
      );
    });
  });

  test('supabase/schema.sql parses to the objects the app relies on', () {
    // `flutter test` runs from app/, so the repo's schema is one level up.
    final declared = parseDeclarations(
      File('../supabase/schema.sql').readAsStringSync(),
    );

    expect(
      declared,
      containsAll(<String>[
        'table|pending_reviews',
        'rls|pending_reviews',
        'policy|pending_reviews|pending_reviews readable',
        'table|profiles',
        'policy|profiles|profiles are self-readable',
        'function|add_product_with_allergens',
        'function|is_admin',
        'policy|brands|brands_admin_insert',
        'trigger|on_auth_user_created',
        'trigger|profiles_guard_is_admin_insert',
        'type|pending_review_status',
      ]),
    );
  });
}
