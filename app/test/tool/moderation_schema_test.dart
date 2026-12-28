// Issue #656, community-verification design 4.3 (rule 8)
// (docs/superpowers/specs/2026-12-24-community-verification-design.md).
//
// The #656 migration defines the admin moderation functions: seven admin_*
// functions that only the service role may call (scripts/moderate.dart) and
// three internal helpers that no client may call. schema.sql holds the newest
// definition of each function (#720 redefines admin_merge_products). The
// parity script compares only object names, so the function bodies, the
// grants and the rules that are visible in the text are pinned here.
// Behaviour is checked on a scratch stack (PR body).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/schema_parity.dart';

// `flutter test` runs from app/, so the repo's supabase/ is one level up.
const _schemaPath = '../supabase/schema.sql';
const _migrationPath =
    '../supabase/migrations/20261225180000_add_moderation_functions.sql';
const _migrationsDir = '../supabase/migrations';

String _read(String path) => File(path).readAsStringSync();

/// The definition of [name] in the newest migration that defines it: a later
/// migration (e.g. #720's merge) may redefine a #656 function.
String _latestDefinition(String name) {
  final files = Directory(_migrationsDir)
      .listSync()
      .whereType<File>()
      .where((f) => f.path.endsWith('.sql'))
      .toList()
    ..sort((a, b) => a.path.compareTo(b.path));
  final defines = RegExp('create or replace function public\\.$name\\(');
  final latest = files.lastWhere(
    (f) => defines.hasMatch(f.readAsStringSync()),
  );
  return _function(latest.readAsStringSync(), name);
}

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

/// Admin function -> its argument types, as the grant statements name it.
const _adminFunctions = {
  'admin_set_founder': 'text, boolean, boolean',
  'admin_merge_products': 'uuid, uuid, text, boolean',
  'admin_remove_product': 'uuid, text, boolean',
  'admin_restore_product': 'uuid, text[], text, boolean',
  'admin_set_discontinued': 'uuid, boolean, text, boolean',
  'admin_revert_revision': 'uuid, text, boolean',
  'admin_open_work': 'integer',
};

/// Internal helper -> its argument types, as the revoke statements name it.
const _helpers = {
  'record_moderation_revision': 'uuid, text, jsonb, jsonb, text',
  'open_recheck_revision': 'uuid, text',
  'rebase_pending_allergen_edits': 'uuid, jsonb',
};

const _tables = [
  'products',
  'product_allergens',
  'product_revisions',
  'revision_votes',
  'profiles',
  'allergens',
  'favorites',
  'feedback_reports',
  'users',
];

const _writeFunctions = [
  'admin_set_founder',
  'admin_merge_products',
  'admin_remove_product',
  'admin_restore_product',
  'admin_set_discontinued',
  'admin_revert_revision',
];

void main() {
  late final String schema;
  late final String migration;
  final allFunctions = {..._adminFunctions.keys, ..._helpers.keys};

  setUpAll(() {
    schema = _read(_schemaPath);
    migration = _read(_migrationPath);
  });

  group('#656 moderation functions', () {
    test('the migration declares exactly the ten functions', () {
      expect(parseDeclarations(migration), {
        for (final name in allFunctions) 'function|$name',
      });
    });

    test('schema.sql defines each function as the newest migration that '
        'defines it', () {
      for (final name in allFunctions) {
        expect(
          _function(schema, name),
          _latestDefinition(name),
          reason: name,
        );
      }
    });

    test('every function pins an empty search_path', () {
      for (final name in allFunctions) {
        expect(
          _code(_latestDefinition(name)),
          contains("set search_path = ''"),
          reason: name,
        );
      }
    });

    test('the admin functions are SECURITY DEFINER, the helpers are not', () {
      for (final name in _adminFunctions.keys) {
        expect(
          _code(_latestDefinition(name)),
          contains("security definer set search_path = ''"),
          reason: name,
        );
      }
      for (final name in _helpers.keys) {
        expect(
          _code(_latestDefinition(name)),
          isNot(contains('security definer')),
          reason: name,
        );
      }
    });

    test('every relation is schema-qualified', () {
      for (final name in allFunctions) {
        final fn = _code(_latestDefinition(name));
        final body = fn.substring(fn.indexOf(r'as $$'));
        for (final table in _tables) {
          expect(
            RegExp('(?:into|from|join|update) $table\\b').hasMatch(body),
            isFalse,
            reason: '$name: $table must be schema-qualified',
          );
        }
      }
    });

    test('only service_role can call the admin functions', () {
      for (final sql in [schema, migration]) {
        final code = _code(sql);
        _adminFunctions.forEach((name, args) {
          final revoke = code.indexOf(
            'revoke execute on function public.$name($args) '
            'from public, anon, authenticated;',
          );
          final grant = code.indexOf(
            'grant execute on function public.$name($args) to service_role;',
          );
          expect(revoke, isNonNegative, reason: name);
          expect(grant, greaterThan(revoke), reason: name);
          expect(
            RegExp(
              'grant execute on function public\\.$name\\([^)]*\\) '
              'to [^;]*(anon|authenticated)',
            ).hasMatch(code),
            isFalse,
            reason: name,
          );
        });
      }
    });

    test('clients cannot call the helpers', () {
      for (final sql in [schema, migration]) {
        final code = _code(sql);
        _helpers.forEach((name, args) {
          expect(
            code,
            contains(
              'revoke execute on function public.$name($args) '
              'from public, anon, authenticated;',
            ),
            reason: name,
          );
          expect(
            RegExp(
              'grant execute on function public\\.$name\\(',
            ).hasMatch(code),
            isFalse,
            reason: name,
          );
        });
      }
    });

    test('revisions may be of kind moderation', () {
      for (final sql in [schema, migration]) {
        final code = _code(sql);
        expect(
          code,
          contains(
            'alter table public.product_revisions '
            'drop constraint if exists product_revisions_kind_check;',
          ),
        );
        expect(
          code,
          contains(
            'alter table public.product_revisions '
            'add constraint product_revisions_kind_check '
            "check (kind in ('create', 'edit', 'moderation'));",
          ),
        );
      }
    });

    test('feedback_type gains product_not_exists', () {
      expect(
        _code(migration),
        contains(
          "alter type public.feedback_type add value if not exists "
          "'product_not_exists';",
        ),
      );
    });
  });

  group('rules visible in the text (#656)', () {
    test('merge moves the barcode only to a target without one, and the '
        'favorites without duplicates', () {
      final fn = _code(_latestDefinition('admin_merge_products'));
      expect(
        fn,
        contains('v_move_barcode := s.barcode is not null and t.barcode is null;'),
      );
      expect(fn, contains('on conflict (user_id, product_id) do nothing'));
    });

    test('remove ends the checked state', () {
      expect(
        _code(_function(migration, 'admin_remove_product')),
        contains(
          "set is_archived = true, status = 'unchecked', verified = false",
        ),
      );
    });

    test('restore adds contains allergens and opens a re-check', () {
      final fn = _code(_function(migration, 'admin_restore_product'));
      expect(fn, contains("select p.id, a, 'contains' from unnest(v_add) as a"));
      expect(fn, contains('public.open_recheck_revision(p.id,'));
    });

    test('revert is marked, ends the checked state and takes only an '
        'accepted edit', () {
      final fn = _code(_function(migration, 'admin_revert_revision'));
      expect(fn, contains("'revert:' || r.id::text"));
      expect(fn, contains("set status = 'unchecked', verified = false"));
      expect(fn, contains("r.kind <> 'edit' or r.state <> 'accepted'"));
    });

    test('open work lists credible corrections and unresolved reports', () {
      final fn = _code(_function(migration, 'admin_open_work'));
      expect(fn, contains("f.type::text = 'product_not_exists'"));
      expect(fn, contains("f.type::text = 'allergens_wrong'"));
      expect(
        fn,
        contains('public.revision_is_credible_allergen_correction(r.id)'),
      );
      expect(fn, contains('not f.resolved'));
    });

    test('every write function is a dry run unless p_apply', () {
      for (final name in _writeFunctions) {
        expect(
          _code(_latestDefinition(name)),
          contains('v_apply boolean := coalesce(p_apply, false);'),
          reason: name,
        );
      }
    });
  });
}
