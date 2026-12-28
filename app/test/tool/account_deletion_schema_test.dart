// Issue #654: delete my account from inside the app, and a deletion or a
// founder revoke never turns a product under review green.
//
// schema.sql and the #654 migration define delete_my_account (the only
// client function), two trigger functions, an internal helper and the two
// #646 helpers it redefines, so that a pending allergen correction stays
// credible once it is (product_revisions.credible_at). The parity script
// compares only object names, so the function bodies, the grants, the
// triggers and the rules that are visible in the text are pinned here.
// Behaviour is checked on a scratch stack (PR body).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/schema_parity.dart';

// `flutter test` runs from app/, so the repo's supabase/ is one level up.
const _schemaPath = '../supabase/schema.sql';
const _migrationPath =
    '../supabase/migrations/20261227210000_add_account_deletion.sql';
const _migrationsDir = '../supabase/migrations';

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

/// The definition of [name] in the newest migration that defines it.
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

/// SECURITY DEFINER functions of #654 -> their argument types.
const _definers = {
  'delete_my_account': '',
  'handle_deleted_user': '',
  'handle_trust_lost': '',
};

/// Internal helpers (SECURITY INVOKER, no client EXECUTE) -> argument types.
const _helpers = {
  'keep_credible_corrections_of': 'uuid',
  'revision_is_credible_allergen_correction': 'uuid',
  'sync_product_check_status': 'uuid, boolean',
};

const _tables = [
  'products',
  'product_revisions',
  'revision_votes',
  'pending_reviews',
  'profiles',
  'users',
  'audit_log_entries',
  'flow_state',
  'refresh_tokens',
];

const _deleteTrigger = 'create trigger on_auth_user_deleted '
    'before delete on auth.users '
    'for each row execute function public.handle_deleted_user();';

const _trustTrigger = 'create trigger profiles_trust_lost_keeps_corrections '
    'before update of reputation, is_admin on public.profiles '
    'for each row '
    'when ((old.reputation >= 100 or old.is_admin) '
    'and not (new.reputation >= 100 or new.is_admin)) '
    'execute function public.handle_trust_lost();';

const _credibleColumn = 'alter table public.product_revisions '
    'add column if not exists credible_at timestamptz;';

void main() {
  late final String schema;
  late final String migration;
  final allFunctions = {..._definers.keys, ..._helpers.keys};

  setUpAll(() {
    schema = _read(_schemaPath);
    migration = _read(_migrationPath);
  });

  group('#654 objects in schema.sql and the migration', () {
    test('the migration declares exactly the six functions and two triggers',
        () {
      expect(parseDeclarations(migration), {
        for (final name in allFunctions) 'function|$name',
        'trigger|on_auth_user_deleted',
        'trigger|profiles_trust_lost_keeps_corrections',
      });
    });

    test('schema.sql defines each function as the newest migration that '
        'defines it', () {
      for (final name in allFunctions) {
        expect(_function(schema, name), _latestDefinition(name), reason: name);
      }
    });

    test('the #654 migration is the newest definition of each function', () {
      for (final name in allFunctions) {
        expect(
          _latestDefinition(name),
          _function(migration, name),
          reason: name,
        );
      }
    });

    test('every function pins an empty search_path', () {
      for (final name in allFunctions) {
        expect(
          _code(_function(migration, name)),
          contains("set search_path = ''"),
          reason: name,
        );
      }
    });

    test('the client function and the trigger functions are SECURITY '
        'DEFINER, the helpers are not', () {
      for (final name in _definers.keys) {
        expect(
          _code(_function(migration, name)),
          contains("security definer set search_path = ''"),
          reason: name,
        );
      }
      for (final name in _helpers.keys) {
        expect(
          _code(_function(migration, name)),
          isNot(contains('security definer')),
          reason: name,
        );
      }
    });

    test('every relation is schema-qualified', () {
      for (final name in allFunctions) {
        final fn = _code(_function(migration, name));
        final body = fn.substring(fn.indexOf(r'as $$'));
        for (final table in _tables) {
          expect(
            RegExp('(?:into|from|join|update) $table\\b').hasMatch(body),
            isFalse,
            reason: '$name: $table must be schema-qualified',
          );
        }
        expect(body, isNot(matches(RegExp(r'(?<![.\w])uid\('))), reason: name);
      }
    });

    test('credible_at is added before the helpers that read it', () {
      for (final sql in [schema, migration]) {
        final code = _code(sql);
        final column = code.indexOf(_credibleColumn);
        expect(column, isNonNegative);
        expect(
          column,
          lessThan(
            code.indexOf(
              'create or replace function '
              'public.revision_is_credible_allergen_correction(',
            ),
          ),
        );
      }
    });
  });

  group('grants (#654)', () {
    test('only signed-in sessions can call delete_my_account', () {
      for (final sql in [schema, migration]) {
        final code = _code(sql);
        final revoke = code.indexOf(
          'revoke execute on function public.delete_my_account() '
          'from public, anon;',
        );
        final grant = code.indexOf(
          'grant execute on function public.delete_my_account() '
          'to authenticated;',
        );
        expect(revoke, isNonNegative);
        expect(grant, greaterThan(revoke));
        expect(
          RegExp(
            r'grant execute on function public\.delete_my_account\(\) '
            r'to [^;]*anon',
          ).hasMatch(code),
          isFalse,
        );
      }
    });

    test('clients cannot call the helpers or the trigger functions', () {
      final internal = {
        ..._helpers,
        'handle_deleted_user': '',
        'handle_trust_lost': '',
      };
      for (final sql in [schema, migration]) {
        final code = _code(sql);
        internal.forEach((name, args) {
          expect(
            code,
            contains(
              'revoke execute on function public.$name($args) '
              'from public, anon, authenticated;',
            ),
            reason: name,
          );
          expect(
            RegExp('grant execute on function public\\.$name\\(')
                .hasMatch(code),
            isFalse,
            reason: name,
          );
        });
      }
    });
  });

  group('rules visible in the text (#654)', () {
    test('delete_my_account takes no argument and deletes only the caller',
        () {
      for (final sql in [schema, migration]) {
        final fn = _code(_function(sql, 'delete_my_account'));
        expect(fn, startsWith('create or replace function public.delete_my_account() '));
        final refuse = fn.indexOf(
          'if caller_id is null then raise exception '
          "'delete_my_account requires a signed-in session' "
          "using errcode = '42501'; end if;",
        );
        final delete = fn.indexOf(
          'delete from auth.users u where u.id = caller_id;',
        );
        expect(fn, contains('caller_id uuid := auth.uid();'));
        expect(refuse, isNonNegative);
        expect(delete, greaterThan(refuse));
        // Every delete is keyed on the caller.
        expect(
          RegExp(r'delete from [^;]*;').allMatches(fn).map((m) => m[0]),
          everyElement(contains('caller_id')),
        );
      }
    });

    test('delete_my_account also removes the auth rows without a foreign '
        'key', () {
      final fn = _code(_function(migration, 'delete_my_account'));
      expect(
        fn,
        contains(
          'delete from auth.audit_log_entries a '
          "where a.payload ->> 'actor_id' = caller_id::text;",
        ),
      );
      expect(
        fn,
        contains('delete from auth.flow_state f where f.user_id = caller_id;'),
      );
      expect(
        fn,
        contains(
          'delete from auth.refresh_tokens t '
          'where t.user_id = caller_id::text;',
        ),
      );
    });

    test('a stored credible correction stays credible', () {
      final fn = _code(
        _function(schema, 'revision_is_credible_allergen_correction'),
      );
      expect(
        fn,
        contains(
          "and r.kind = 'edit' and r.changes ? 'allergens' and ( "
          'r.credible_at is not null '
          'or public.is_trusted_account(r.proposer_id) or (',
        ),
      );
      expect(fn, contains('and not u.is_anonymous ) >= 2'));
    });

    test('sync stores credible_at before it decides the status', () {
      final fn = _code(_function(schema, 'sync_product_check_status'));
      final store = fn.indexOf(
        'update public.product_revisions r set credible_at = now() '
        'where r.product_id = p_product_id and r.state = \'pending\' '
        'and r.credible_at is null '
        'and public.revision_is_credible_allergen_correction(r.id);',
      );
      expect(store, isNonNegative);
      expect(store, lessThan(fn.indexOf('v_blocked := exists (')));
      expect(fn, contains("verified = (v_status = 'checked')"));
    });

    test('the helper locks each product and syncs it', () {
      final fn = _code(_function(schema, 'keep_credible_corrections_of'));
      expect(
        fn,
        contains(
          'perform 1 from public.products p '
          'where p.id = v_product_id for update; '
          'perform public.sync_product_check_status(v_product_id, false);',
        ),
      );
      expect(fn, contains('r.proposer_id = p_user_id'));
      expect(fn, contains('and v.voter_id = p_user_id'));
      expect(fn, contains('order by r.product_id'));
    });

    test('a deleted user keeps its corrections credible first, then leaves '
        'pending_reviews', () {
      final fn = _code(_function(schema, 'handle_deleted_user'));
      final keep = fn.indexOf('perform public.keep_credible_corrections_of(old.id);');
      expect(keep, isNonNegative);
      expect(
        fn.indexOf(
          'update public.pending_reviews set contributor_id = null '
          'where contributor_id = old.id;',
        ),
        greaterThan(keep),
      );
      expect(
        fn,
        contains(
          'update public.pending_reviews set reviewer_id = null '
          'where reviewer_id = old.id;',
        ),
      );
      expect(fn, contains('return old;'));
    });

    test('losing trust keeps the corrections credible first', () {
      final fn = _code(_function(schema, 'handle_trust_lost'));
      expect(
        fn,
        contains(
          'perform public.keep_credible_corrections_of(old.id); return new;',
        ),
      );
    });

    test('the triggers fire before the delete and before the trust change',
        () {
      for (final sql in [schema, migration]) {
        expect(_code(sql), contains(_deleteTrigger));
        expect(_code(sql), contains(_trustTrigger));
      }
      final code = _code(migration);
      expect(
        code.indexOf('drop trigger if exists on_auth_user_deleted on auth.users;'),
        allOf(isNonNegative, lessThan(code.indexOf(_deleteTrigger))),
      );
      expect(
        code.indexOf(
          'drop trigger if exists profiles_trust_lost_keeps_corrections '
          'on public.profiles;',
        ),
        allOf(isNonNegative, lessThan(code.indexOf(_trustTrigger))),
      );
    });

    test('the trust trigger fires after the profile guards', () {
      // Before triggers fire in name order; the guards reset client writes
      // to reputation and is_admin first.
      expect(
        'profiles_trust_lost_keeps_corrections'.compareTo('profiles_guard_trust'),
        isPositive,
      );
      expect(
        'profiles_trust_lost_keeps_corrections'
            .compareTo('profiles_guard_is_admin'),
        isPositive,
      );
    });

    test('the migration stores today\'s credible corrections', () {
      expect(
        _code(migration),
        contains(
          'update public.product_revisions r set credible_at = now() '
          "where r.state = 'pending' and r.credible_at is null "
          'and public.revision_is_credible_allergen_correction(r.id);',
        ),
      );
    });
  });
}
