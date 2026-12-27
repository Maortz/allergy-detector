// Issue #720: admin_merge_products keeps every allergen warning
// (docs/superpowers/specs/2026-12-24-community-verification-design.md, 4.1
// and 4.3 rules 4 and 8).
//
// The #720 migration redefines admin_merge_products, and schema.sql holds the
// same text. The parity script compares only object names, so the function
// body, the grants and the rules that are visible in the text are pinned
// here. Behaviour is checked on a scratch stack (PR body).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/schema_parity.dart';

// `flutter test` runs from app/, so the repo's supabase/ is one level up.
const _schemaPath = '../supabase/schema.sql';
const _migrationPath =
    '../supabase/migrations/20261227200000_merge_keeps_allergen_warnings.sql';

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
  late final String fn;

  setUpAll(() {
    schema = _read(_schemaPath);
    migration = _read(_migrationPath);
    fn = _code(_function(migration, 'admin_merge_products'));
  });

  group('#720 merge keeps allergen warnings', () {
    test('the migration declares only admin_merge_products', () {
      expect(parseDeclarations(migration), {'function|admin_merge_products'});
    });

    test('schema.sql defines admin_merge_products as the migration does', () {
      expect(
        _function(schema, 'admin_merge_products'),
        _function(migration, 'admin_merge_products'),
      );
    });

    test('only service_role can call it, and PostgREST reloads', () {
      final code = _code(migration);
      final revoke = code.indexOf(
        'revoke execute on function public.admin_merge_products'
        '(uuid, uuid, text, boolean) from public, anon, authenticated;',
      );
      final grant = code.indexOf(
        'grant execute on function public.admin_merge_products'
        '(uuid, uuid, text, boolean) to service_role;',
      );
      expect(revoke, isNonNegative);
      expect(grant, greaterThan(revoke));
      expect(code, contains("notify pgrst, 'reload schema';"));
      expect(code, isNot(contains('drop ')));
    });

    test('the kept product takes the higher severity of each allergen', () {
      expect(
        fn,
        contains(
          "array_position(array['absent', 'may_contain', 'contains'], "
          'v_source_map ->> e.key)',
        ),
      );
      expect(fn, contains('v_raise := v_merged_map <> v_target_map;'));
      expect(
        fn,
        contains(
          'select t.id, e.key::uuid, e.value '
          'from jsonb_each_text(v_merged_map) as e',
        ),
      );
      expect(
        fn,
        contains(
          'perform public.rebase_pending_allergen_edits(t.id, v_target_map);',
        ),
      );
    });

    test('a raised allergen ends the checked state with a re-check', () {
      expect(fn, contains('v_recheck := v_raise and v_was_checked;'));
      expect(
        fn,
        contains(
          "update public.products set status = 'unchecked', verified = false "
          'where id = t.id;',
        ),
      );
      expect(fn, contains('perform public.open_recheck_revision(t.id,'));
    });

    test("the duplicate's pending allergen corrections move to the kept "
        'product', () {
      expect(
        fn,
        contains(
          "where r.product_id = s.id and r.kind = 'edit' "
          "and r.state = 'pending' and r.changes ? 'allergens'",
        ),
      );
      expect(
        fn,
        contains(
          'set product_id = t.id, '
          "changes = jsonb_build_object('allergens', x.value -> 'allergens')",
        ),
      );
      expect(fn, contains('perform public.sync_product_check_status(t.id, false);'));
    });

    test('the result lists the differences, the moves and the re-check', () {
      expect(fn, contains("'allergen_differences', v_differences"));
      expect(fn, contains("'corrections_moved', v_moved"));
      expect(fn, contains("'recheck', v_recheck"));
      expect(
        fn,
        contains(
          'where v_source_map ->> a.id::text is distinct from '
          'v_target_map ->> a.id::text',
        ),
      );
    });
  });
}
