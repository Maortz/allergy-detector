// Issue #699. A SECURITY DEFINER function runs with its owner's rights, and
// one in `public` that anon or authenticated may run is a PostgREST RPC
// (purge_abandoned_anonymous_users let anyone delete every guest account).
// This pins every such function, in supabase/schema.sql and in
// supabase/migrations/ replayed in order, to an allow-list: a new SECURITY
// DEFINER function fails here until EXECUTE is revoked from public, anon
// and authenticated, or it is added to the allow-list on purpose. The
// database itself was checked on a scratch stack (PR #699's body).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'function_grants_support.dart';

/// A plpgsql function in `public` that does nothing.
String _fn(String name, {bool definer = true, String args = ''}) => '''
create or replace function public.$name($args)
returns void
language plpgsql
${definer ? "security definer " : ""}set search_path = ''
as \$\$ begin null; end; \$\$;
''';

Map<String, String> _run(String sql) => clientExecutableSecurityDefiners(sql);

// `flutter test` runs from app/, so the repo's supabase/ is one level up.
const _schemaPath = '../supabase/schema.sql';
const _migrationsDir = '../supabase/migrations';
const _migrationPath = '$_migrationsDir/'
    '20261227000000_revoke_client_execute_on_internal_functions.sql';

/// The SECURITY DEFINER functions in `public` that clients may run, and who.
/// The app calls them, or RLS and storage policies call them as the client
/// role. Adding one here is a security decision: say why in the PR.
const _allowList = <String, String>{
  'add_product_with_allergens': 'anon, authenticated',
  // #648: the app asks for its upload folder (product_photo_folder); the
  // product-photos insert policy calls the other two as the client.
  'current_product_photo_folder': 'authenticated',
  // #654: the Settings "מחיקת חשבון" button; deletes only the caller.
  'delete_my_account': 'authenticated',
  'feedback_report_image_paths': 'authenticated',
  'is_admin': 'anon, authenticated',
  'is_trusted_reviewer': 'anon, authenticated',
  'product_photo_folder': 'authenticated',
  'product_photo_uploads_today': 'authenticated',
  'propose_product_correction': 'authenticated',
  'report_image_uploads_today': 'authenticated',
  'review_queue': 'authenticated',
  'vote_on_revision': 'authenticated',
};

/// Client functions of PRs that were still open when #699 merged. Each may
/// be missing; when present it must have exactly these roles. Move an entry
/// into [_allowList] once its PR has merged.
const _openPrAllowList = <String, String>{
  'my_contributions': 'authenticated', // PR #696
  'my_votes': 'authenticated', // PR #696
};

/// No client calls these: the purge runs from pg_cron, the rest are triggers.
const _revoked = [
  'purge_abandoned_anonymous_users(interval)',
  'handle_new_user()',
  'set_updated_at()',
  'set_brands_last_updated()',
  'guard_profiles_is_admin()',
  'guard_feedback_reports_image_path()',
];

String _revoke(String signature) => 'revoke execute on function '
    'public.$signature from public, anon, authenticated';

Map<String, String> _expected(Map<String, String> actual) => {
      ..._allowList,
      for (final MapEntry(:key, :value) in _openPrAllowList.entries)
        if (actual.containsKey(key)) key: value,
    };

const _howToFix = 'a SECURITY DEFINER function in public is an RPC for every '
    'client: revoke execute on it from public, anon, authenticated, or add '
    'it to _allowList on purpose';

void main() {
  group('sqlStatements', () {
    test('drops comments, blanks literals and collapses whitespace', () {
      expect(
        sqlStatements(
          "Revoke  EXECUTE on function public.f()\n  from anon; -- a note\n"
          "/* a; block */ select ';' ;",
        ),
        ['revoke execute on function public.f() from anon', "select ''"],
      );
    });
  });

  group('clientExecutableSecurityDefiners', () {
    test('a new SECURITY DEFINER function is open to both client roles', () {
      expect(_run(_fn('f')), {'f': 'anon, authenticated'});
    });

    test('a SECURITY INVOKER function is never listed', () {
      expect(_run(_fn('f', definer: false)), isEmpty);
    });

    test('revoking from public alone leaves the direct client grants', () {
      expect(
        _run('${_fn('f')}revoke execute on function public.f() from public;'),
        {'f': 'anon, authenticated'},
      );
    });

    test('revoke from public and anon, grant to authenticated', () {
      expect(
        _run('${_fn('f')}'
            'revoke execute on function public.f() from public, anon;\n'
            'grant execute on function public.f() to authenticated;'),
        {'f': 'authenticated'},
      );
    });

    test('revoking ALL PRIVILEGES from all three closes it, schema or not',
        () {
      expect(
        _run('${_fn('f')}'
            'revoke all privileges on function f() from public, anon, authenticated;'),
        isEmpty,
      );
    });

    test('CREATE OR REPLACE keeps the privileges, takes the SECURITY clause',
        () {
      const revoke = 'revoke execute on function public.f() '
          'from public, anon, authenticated;\n';
      expect(_run('${_fn('f')}$revoke${_fn('f')}'), isEmpty);
      expect(_run('${_fn('f')}${_fn('f', definer: false)}'), isEmpty);
      expect(
        _run('${_fn('f', definer: false)}${_fn('f')}'),
        {'f': 'anon, authenticated'},
      );
    });

    test('DROP FUNCTION forgets the privileges', () {
      expect(
        _run('${_fn('f')}'
            'revoke execute on function public.f() from public, anon, authenticated;\n'
            'drop function if exists public.f();\n'
            '${_fn('f')}'),
        {'f': 'anon, authenticated'},
      );
    });

    test('overloads are told apart by their number of input arguments', () {
      final both = _fn('f') +
          _fn('f', args: "p_id uuid, p_note text default 'a, b', out total bigint");
      const revokeTwo = 'revoke execute on function public.f(uuid, text) '
          'from public, anon, authenticated;\n';
      const revokeNone = 'revoke execute on function public.f() '
          'from public, anon, authenticated;\n';
      expect(_run('$both$revokeTwo'), {'f': 'anon, authenticated'});
      expect(_run('$both$revokeTwo$revokeNone'), isEmpty);
    });

    test('a multi-line revoke on an unqualified name is read', () {
      expect(
        _run('${_fn('f', args: 'a text, b uuid[]')}'
            'revoke execute on function f(\n  text, uuid[]\n) from public, anon;'),
        {'f': 'authenticated'},
      );
    });

    test('comments and function bodies are not statements', () {
      expect(
        _run('${_fn('f')}'
            '-- revoke execute on function public.f() from public, anon, authenticated;\n'
            '/* revoke all on function public.f() from public, anon, authenticated; */'),
        {'f': 'anon, authenticated'},
      );
      expect(
        _run("create or replace function public.g() returns text language sql\n"
            "as \$body\$ select 'security definer' \$body\$;"),
        isEmpty,
      );
    });

    test('functions outside public are ignored', () {
      expect(
        _run('create or replace function private.f() returns void '
            'language sql security definer as \$\$ select 1 \$\$;'),
        isEmpty,
      );
    });

    test('SQL the model does not follow throws', () {
      for (final sql in [
        'alter default privileges in schema public revoke execute on functions from anon;',
        'grant execute on all functions in schema public to anon;',
        '${_fn('f')}alter function public.f() security invoker;',
        '${_fn('f')}revoke execute on function public.f(), public.f() from anon;',
        '${_fn('f')}revoke execute on function public.f() from anon cascade;',
        "${_fn('f')}do \$\$ begin execute 'revoke execute on function public.f() from anon'; end \$\$;",
      ]) {
        expect(() => _run(sql), throwsUnsupportedError, reason: sql);
      }
    });
  });

  group('SECURITY DEFINER functions clients may run (#699)', () {
    test('schema.sql opens only the allow-listed ones', () {
      final actual =
          clientExecutableSecurityDefiners(File(_schemaPath).readAsStringSync());
      expect(actual, _expected(actual), reason: _howToFix);
    });

    test('the migrations, replayed in order, open only the allow-listed ones',
        () {
      final files = Directory(_migrationsDir)
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.sql'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));
      final actual = clientExecutableSecurityDefiners(
        files.map((f) => f.readAsStringSync()).join('\n;\n'),
      );
      expect(actual, _expected(actual), reason: _howToFix);
    });

    test('the #699 migration only revokes client EXECUTE, so it can re-run',
        () {
      expect(
        sqlStatements(File(_migrationPath).readAsStringSync()),
        unorderedEquals(_revoked.map(_revoke)),
      );
    });

    test('schema.sql carries the same revokes', () {
      expect(
        sqlStatements(File(_schemaPath).readAsStringSync()),
        containsAll(_revoked.map(_revoke)),
      );
    });
  });
}
