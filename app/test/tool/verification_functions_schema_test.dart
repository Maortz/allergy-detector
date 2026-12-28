// Issue #646, community-verification design 4.3
// (docs/superpowers/specs/2026-12-24-community-verification-design.md).
//
// schema.sql and the #646 migration define the same verification functions:
// add_product_with_allergens files a pending 'create' revision,
// propose_product_correction an 'edit', vote_on_revision decides revisions,
// review_queue lists them without user ids, and six internal helpers that
// clients cannot call. The parity script compares only object names, so the
// function bodies, grants and the rules that are visible in the text are
// pinned here. Behaviour is checked on a scratch stack (PR body).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/schema_parity.dart';

// `flutter test` runs from app/, so the repo's supabase/ is one level up.
const _schemaPath = '../supabase/schema.sql';
const _migrationPath =
    '../supabase/migrations/20261225140000_add_verification_functions.sql';
const _migrationsDir = '../supabase/migrations';

String _read(String path) => File(path).readAsStringSync();

/// The definition of [name] in the newest migration that defines it: a later
/// migration (e.g. #679's barcode validation) may redefine a #646 function.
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

const _clientFunctions = {
  'add_product_with_allergens',
  'propose_product_correction',
  'vote_on_revision',
  'review_queue',
};

/// Internal helper -> its argument types, as the revoke statements name it.
const _helpers = {
  'product_allergen_map': 'uuid',
  'is_trusted_account': 'uuid',
  'revision_result_complete': 'jsonb, text, text',
  'revision_is_credible_allergen_correction': 'uuid',
  'sync_product_check_status': 'uuid, boolean',
  'decide_product_revision': 'uuid',
};

const _clientSignatures = {
  'propose_product_correction': 'uuid, jsonb, text[], text',
  'vote_on_revision': 'uuid, text, text, boolean',
  'review_queue': 'integer',
};

const _tables = [
  'products',
  'product_allergens',
  'product_revisions',
  'revision_votes',
  'profiles',
  'allergens',
  'brands',
  'pending_reviews',
  'users',
];

void main() {
  late final String schema;
  late final String migration;

  setUpAll(() {
    schema = _read(_schemaPath);
    migration = _read(_migrationPath);
  });

  group('the #646 functions in schema.sql and the migration', () {
    test('the migration declares exactly the ten functions', () {
      expect(parseDeclarations(migration), {
        for (final name in {..._clientFunctions, ..._helpers.keys})
          'function|$name',
      });
    });

    test('schema.sql defines each function as the newest migration that '
        'defines it', () {
      for (final name in {..._clientFunctions, ..._helpers.keys}) {
        expect(
          _function(schema, name),
          _latestDefinition(name),
          reason: name,
        );
      }
    });

    test('schema.sql defines the SQL helpers after the tables they read', () {
      // language sql bodies are checked when they are created.
      final code = _code(schema);
      final votes = code.indexOf(
        'create table if not exists public.revision_votes (',
      );
      expect(votes, isNonNegative);
      for (final name in [
        'product_allergen_map',
        'is_trusted_account',
        'revision_is_credible_allergen_correction',
        'review_queue',
      ]) {
        expect(
          code.indexOf('create or replace function public.$name('),
          greaterThan(votes),
          reason: name,
        );
      }
    });

    test('every function pins an empty search_path', () {
      for (final name in {..._clientFunctions, ..._helpers.keys}) {
        expect(
          _code(_function(migration, name)),
          contains("set search_path = ''"),
          reason: name,
        );
      }
    });

    test('exactly the four client functions are SECURITY DEFINER', () {
      for (final name in _clientFunctions) {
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
      for (final name in {..._clientFunctions, ..._helpers.keys}) {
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
  });

  group('grants (#646)', () {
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

    test('propose, vote and the queue are for signed-in sessions only', () {
      for (final sql in [schema, migration]) {
        final code = _code(sql);
        _clientSignatures.forEach((name, args) {
          final revoke = code.indexOf(
            'revoke execute on function public.$name($args) from public, anon;',
          );
          final grant = code.indexOf(
            'grant execute on function public.$name($args) to authenticated;',
          );
          expect(revoke, isNonNegative, reason: name);
          expect(grant, greaterThan(revoke), reason: name);
        });
      }
    });

    test('add_product_with_allergens keeps EXECUTE for the app roles', () {
      // #646 granted the 13-argument function; #703 added p_request_id, so
      // schema.sql grants the 14-argument one.
      const args = 'text, text, uuid, text, text, boolean, text, uuid[], '
          'uuid[], text, text, text, text';
      expect(
        _code(schema),
        contains('grant execute on function public.add_product_with_allergens( '
            '$args, uuid ) to anon, authenticated;'),
      );
      expect(
        _code(migration),
        contains('grant execute on function public.add_product_with_allergens( '
            '$args ) to anon, authenticated;'),
      );
    });

    test('the migration drops the 9-argument overload first', () {
      final code = _code(migration);
      final drop = code.indexOf(
        'drop function if exists public.add_product_with_allergens( '
        'text, text, uuid, text, text, boolean, text, uuid[], uuid[] );',
      );
      expect(drop, isNonNegative);
      expect(
        drop,
        lessThan(
          code.indexOf(
            'create or replace function public.add_product_with_allergens(',
          ),
        ),
      );
    });
  });

  group('rules visible in the text (#646)', () {
    test('add_product_with_allergens takes the new fields and files a '
        'create revision with the submitter confirmation', () {
      final fn = _code(_function(schema, 'add_product_with_allergens'));
      for (final param in [
        'p_label_photo_path text default null',
        'p_country_of_manufacture text default null',
        'p_manufacturer_name text default null',
        'p_importer_name text default null',
      ]) {
        expect(fn, contains(param));
      }
      expect(
        fn,
        contains(
          'insert into public.product_revisions '
          '(product_id, kind, changes, proposer_id)',
        ),
      );
      expect(
        fn,
        contains(
          "jsonb_build_object('allergens', "
          'public.product_allergen_map(new_product_id))',
        ),
      );
      expect(
        fn,
        contains(
          'insert into public.revision_votes (revision_id, voter_id, vote) '
          "values (new_revision_id, caller_id, 'confirm');",
        ),
      );
      // The create revision reads the allergen rows, so it comes after them.
      expect(
        fn.indexOf('insert into public.product_revisions'),
        greaterThan(fn.indexOf('insert into public.product_allergens')),
      );
    });

    test('a correction records the proposer confirmation', () {
      final fn = _code(_function(schema, 'propose_product_correction'));
      expect(
        fn,
        contains(
          'insert into public.revision_votes (revision_id, voter_id, vote) '
          "values (v_revision_id, caller_id, 'confirm');",
        ),
      );
      expect(fn, contains("values (p.id, 'edit', v_changes,"));
      expect(fn, contains('for update;'));
    });

    test('a vote locks the product row before it reads or writes votes', () {
      final fn = _code(_function(schema, 'vote_on_revision'));
      final lock = fn.indexOf(
        'select pr.is_archived into v_archived from public.products pr '
        'where pr.id = v_product_id for update;',
      );
      expect(lock, isNonNegative);
      expect(lock, lessThan(fn.indexOf('insert into public.revision_votes')));
      expect(
        fn,
        contains(
          'on conflict on constraint revision_votes_one_per_account do nothing;',
        ),
      );
    });

    test('an archived product takes no votes, read under the product lock', () {
      // A revision filed before an admin archived the product must not apply
      // its changes and bring the product back as checked. Same refusal as
      // propose_product_correction; review_queue already hides it.
      for (final sql in [schema, migration]) {
        final fn = _code(_function(sql, 'vote_on_revision'));
        final lock = fn.indexOf(
          'select pr.is_archived into v_archived from public.products pr '
          'where pr.id = v_product_id for update;',
        );
        final refuse = fn.indexOf(
          "if v_archived then raise exception 'product % not found', "
          "v_product_id using errcode = 'p0002'; end if;",
        );
        expect(lock, isNonNegative);
        expect(refuse, greaterThan(lock));
        expect(
          refuse,
          lessThan(fn.indexOf('insert into public.revision_votes')),
        );
        expect(
          refuse,
          lessThan(fn.indexOf('public.decide_product_revision(p_revision_id)')),
        );
      }
      expect(
        _code(_function(schema, 'propose_product_correction')),
        contains('where id = p_product_id and not is_archived for update;'),
      );
      expect(
        _code(_function(schema, 'review_queue')),
        contains('and not p.is_archived'),
      );
    });

    test('only trusted votes decide: two rejections, then two confirmations '
        'with a barcode and a label photo', () {
      final fn = _code(_function(schema, 'decide_product_revision'));
      expect(fn, contains('and public.is_trusted_account(v.voter_id);'));
      final reject = fn.indexOf('if v_rejects >= 2 then');
      final accept = fn.indexOf(
        'if v_confirms >= 2 and public.revision_result_complete('
        'r.changes, p.barcode, p.label_photo_path) then',
      );
      expect(reject, isNonNegative);
      expect(accept, greaterThan(reject));
      expect(fn, contains("set state = 'superseded', decided_at = now()"));
      expect(
        fn,
        contains(
          "set state = 'accepted', decided_at = now(), previous = v_previous",
        ),
      );
    });

    test('an accepted revision whose barcode another product took meanwhile '
        'is superseded and applies nothing', () {
      // products.barcode is unique, so applying it would fail every deciding
      // vote with 23505 and leave the revision pending forever.
      final fn = _code(_function(schema, 'decide_product_revision'));
      final accept = fn.indexOf(
        'if v_confirms >= 2 and public.revision_result_complete(',
      );
      final clash = fn.indexOf(
        "if r.changes ? 'barcode' and exists ( select 1 from public.products o "
        "where o.barcode = r.changes ->> 'barcode' and o.id <> p.id ) then "
        "update public.product_revisions set state = 'superseded', "
        'decided_at = now() where id = r.id; '
        'perform public.sync_product_check_status(p.id, false); '
        "return 'superseded'; end if;",
      );
      expect(clash, greaterThan(accept));
      expect(clash, lessThan(fn.indexOf('update public.products set')));
    });

    test('an accepted allergen change rebases the other pending edits that '
        'change allergens', () {
      // An allergen change is a full map, so without the rebase a pending
      // edit would restore the values this revision replaced when accepted.
      for (final sql in [schema, migration]) {
        final fn = _code(_function(sql, 'decide_product_revision'));
        final applied = fn.indexOf(
          "set state = 'accepted', decided_at = now(), previous = v_previous",
        );
        final rebase = fn.indexOf(
          "if r.changes ? 'allergens' then "
          'v_allergens := public.product_allergen_map(p.id); '
          'update public.product_revisions o '
          "set changes = o.changes || jsonb_build_object('allergens', ( "
          'select jsonb_object_agg( e.key, '
          "case when e.value = v_previous -> 'allergens' -> e.key "
          'then coalesce(v_allergens -> e.key, e.value) else e.value end) '
          "from jsonb_each(o.changes -> 'allergens') as e)) "
          "where o.product_id = p.id and o.kind = 'edit' "
          "and o.state = 'pending' and o.changes ? 'allergens';",
        );
        final noop = fn.indexOf(
          "set state = 'superseded', decided_at = now() "
          "where o.product_id = p.id and o.kind = 'edit' "
          "and o.state = 'pending' "
          "and o.changes = jsonb_build_object('allergens', v_allergens);",
        );
        final dropKey = fn.indexOf(
          "set changes = o.changes - 'allergens' "
          "where o.product_id = p.id and o.kind = 'edit' "
          "and o.state = 'pending' "
          "and o.changes -> 'allergens' = v_allergens;",
        );
        expect(applied, isNonNegative);
        expect(rebase, greaterThan(applied));
        expect(noop, greaterThan(rebase));
        expect(dropKey, greaterThan(noop));
        // The status is synced after the rebase, so an edit that no longer
        // changes allergens no longer keeps the product under review.
        expect(
          fn.indexOf('perform public.sync_product_check_status(p.id, true);'),
          greaterThan(dropKey),
        );
      }
    });

    test('a correction cannot remove the barcode or the label photo', () {
      // It could never be accepted (revision_result_complete) and the queue
      // hides it, so a credible allergen one would keep the product
      // under_review forever.
      for (final sql in [schema, migration]) {
        final fn = _code(_function(sql, 'propose_product_correction'));
        final refuse = fn.indexOf(
          "if (v_changes ? 'barcode' "
          "and nullif(btrim(v_changes ->> 'barcode'), '') is null) "
          "or (v_changes ? 'label_photo_path' "
          "and nullif(btrim(v_changes ->> 'label_photo_path'), '') is null) "
          "then raise exception 'a correction cannot remove the barcode or "
          "the label photo' using errcode = '22023'; end if;",
        );
        expect(refuse, isNonNegative);
        expect(
          refuse,
          greaterThan(fn.indexOf("'the correction changes nothing'")),
        );
        expect(
          refuse,
          lessThan(fn.indexOf('insert into public.product_revisions')),
        );
      }
    });

    test('trusted means reputation of at least 100, or an admin', () {
      expect(
        _code(_function(schema, 'is_trusted_account')),
        contains('and (pr.reputation >= 100 or pr.is_admin = true)'),
      );
    });

    test('a credible allergen correction: trusted proposer or two '
        'registered supporters', () {
      final fn = _code(
        _function(schema, 'revision_is_credible_allergen_correction'),
      );
      expect(fn, contains("and r.kind = 'edit' and r.changes ? 'allergens'"));
      expect(fn, contains('public.is_trusted_account(r.proposer_id)'));
      expect(fn, contains('and not u.is_anonymous ) >= 2'));
    });

    test('verified is written together with status', () {
      expect(
        _code(_function(schema, 'sync_product_check_status')),
        contains("verified = (v_status = 'checked')"),
      );
    });

    test('the review queue returns no user ids and skips own votes', () {
      final fn = _code(_function(schema, 'review_queue'));
      final returns = fn.substring(0, fn.indexOf(' language sql'));
      expect(returns, isNot(contains('proposer')));
      expect(returns, isNot(contains('voter')));
      expect(
        fn,
        contains('where v.revision_id = r.id and v.voter_id = auth.uid()'),
      );
      expect(
        fn,
        contains(
          'order by public.revision_is_credible_allergen_correction(r.id) desc',
        ),
      );
      expect(
        fn,
        contains(
          'and public.revision_result_complete('
          'r.changes, p.barcode, p.label_photo_path)',
        ),
      );
    });
  });
}
