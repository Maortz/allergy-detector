// Issue #645, community-verification design 4.2
// (docs/superpowers/specs/2026-12-24-community-verification-design.md).
//
// schema.sql and the #645 migration declare the same structure: products
// check status and identity columns, profiles reputation / is_founder frozen
// by guard_profiles_trust, is_trusted_reviewer(), product_revisions and
// revision_votes with their access rules. The parity script compares only
// object names, so columns, constraints, grants and function bodies are
// pinned here.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/schema_parity.dart';

// `flutter test` runs from app/, so the repo's supabase/ is one level up.
const _schemaPath = '../supabase/schema.sql';
const _migrationsDir = '../supabase/migrations';
const _migrationPath =
    '$_migrationsDir/20261225130000_add_product_revisions_and_reputation.sql';

String _read(String path) => File(path).readAsStringSync();

/// [sql] without comments, whitespace collapsed to one space, lower case.
String _code(String sql) => sql
    .replaceAll(RegExp(r'/\*[\s\S]*?\*/'), ' ')
    .replaceAll(RegExp(r'--[^\n]*'), '')
    .replaceAll(RegExp(r'\s+'), ' ')
    .toLowerCase();

/// The raw body of `create table [if not exists] [public.]<table> ( ... \n);`.
String _tableBody(String sql, String table) {
  final match = RegExp(
    'create table (?:if not exists )?(?:public\\.)?$table \\((.*?)\\n\\);',
    dotAll: true,
  ).firstMatch(sql);
  if (match == null) throw StateError('no `create table $table` found');
  return match.group(1)!;
}

/// Column names of [table]: the first word of each body line that is not
/// blank, a comment or a table constraint.
Set<String> _columns(String sql, String table) => {
  for (final line in _tableBody(sql, table).split('\n').map((l) => l.trim()))
    if (line.isNotEmpty &&
        !line.startsWith('--') &&
        !line.startsWith('constraint '))
      RegExp(r'^\w+').firstMatch(line)!.group(0)!,
};

/// The raw `create or replace function public.<name>( ... $$;` statement.
String _function(String sql, String name) {
  final match = RegExp(
    'create or replace function public\\.$name\\(.*?\\\$\\\$;',
    dotAll: true,
  ).firstMatch(sql);
  if (match == null) throw StateError('no function $name found');
  return match.group(0)!;
}

/// Every `.sql` file a database can be built from.
List<File> _schemaFiles() => [
  File(_schemaPath),
  ...Directory(
    _migrationsDir,
  ).listSync().whereType<File>().where((f) => f.path.endsWith('.sql')),
];

const _productColumns = {
  'status':
      "status text not null default 'unchecked' constraint "
      "products_status_check check (status in ('unchecked', 'checked', "
      "'under_review'))",
  'checked_at': 'checked_at timestamptz',
  'label_photo_path': 'label_photo_path text',
  'merged_into':
      'merged_into uuid references public.products(id) on delete set null',
  'is_discontinued': 'is_discontinued boolean not null default false',
  'country_of_manufacture': 'country_of_manufacture text',
  'manufacturer_name': 'manufacturer_name text',
  'importer_name': 'importer_name text',
};

const _profileColumns = {
  'reputation': 'reputation integer not null default 0',
  'is_founder': 'is_founder boolean not null default false',
};

const _revisionColumns = {
  'id',
  'product_id',
  'kind',
  'changes',
  'previous',
  'reasons',
  'note',
  'proposer_id',
  'state',
  'created_at',
  'decided_at',
};
const _voteColumns = {
  'id',
  'revision_id',
  'voter_id',
  'vote',
  'reason',
  'via_scan',
  'created_at',
};

const _revisionFragments = [
  'product_id uuid not null references public.products(id) on delete cascade',
  "kind text not null constraint product_revisions_kind_check check (kind in ('create', 'edit'))",
  'proposer_id uuid references auth.users(id) on delete set null',
  "state text not null default 'pending' constraint product_revisions_state_check check (state in ('pending', 'accepted', 'rejected', 'superseded'))",
  "constraint product_revisions_decided_check check ((state = 'pending') = (decided_at is null))",
];
const _voteFragments = [
  'revision_id uuid not null references public.product_revisions(id) on delete cascade',
  'voter_id uuid references auth.users(id) on delete set null',
  "vote text not null constraint revision_votes_vote_check check (vote in ('confirm', 'reject'))",
  'via_scan boolean not null default false',
  'constraint revision_votes_one_per_account unique (revision_id, voter_id)',
];

const _indexes = [
  "create unique index if not exists product_revisions_one_pending_create on public.product_revisions (product_id) where kind = 'create' and state = 'pending';",
  'create index if not exists idx_product_revisions_product on public.product_revisions (product_id, created_at desc);',
  'create index if not exists idx_product_revisions_state on public.product_revisions (state, created_at);',
  'create index if not exists idx_product_revisions_proposer on public.product_revisions (proposer_id);',
  'create index if not exists idx_revision_votes_voter on public.revision_votes (voter_id);',
];

const _policies = [
  'create policy "product_revisions_public_read" on public.product_revisions for select to anon, authenticated using (true);',
  'create policy "revision_votes_self_read" on public.revision_votes for select to authenticated using (voter_id = (select auth.uid()));',
];

const _revisionsRevoke =
    'revoke all on table public.product_revisions from anon, authenticated;';
const _revisionsGrant =
    'grant select (id, product_id, kind, changes, '
    'previous, reasons, note, state, created_at, decided_at) on table '
    'public.product_revisions to anon, authenticated;';
const _votesRevoke =
    'revoke all on table public.revision_votes from anon, authenticated;';
const _votesGrant =
    'grant select on table public.revision_votes to authenticated;';

const _guardTrigger =
    'create trigger profiles_guard_trust before insert or '
    'update on public.profiles for each row execute function '
    'public.guard_profiles_trust();';

const _expectedKeys = {
  'table|product_revisions',
  'table|revision_votes',
  'rls|product_revisions',
  'rls|revision_votes',
  'policy|product_revisions|product_revisions_public_read',
  'policy|revision_votes|revision_votes_self_read',
  'function|guard_profiles_trust',
  'function|is_trusted_reviewer',
  'trigger|profiles_guard_trust',
};

void main() {
  late final String schema;
  late final String migration;

  setUpAll(() {
    schema = _read(_schemaPath);
    migration = _read(_migrationPath);
  });

  group('products (#645)', () {
    test('schema.sql products declares every design §4.2 column', () {
      final body = _code(_tableBody(schema, 'products'));
      for (final def in _productColumns.values) {
        expect(body, contains('$def,'), reason: def);
      }
    });

    test(
      'the migration adds each products column with the same definition',
      () {
        for (final def in _productColumns.values) {
          expect(
            _code(migration),
            contains(
              'alter table public.products add column if not exists $def;',
            ),
          );
        }
      },
    );

    test(
      'rows verified today become checked, and a re-run changes nothing',
      () {
        expect(
          _code(migration),
          contains(
            "update public.products set status = 'checked' "
            "where verified and status = 'unchecked';",
          ),
        );
      },
    );

    test('clients may still update only verified on products', () {
      final columnGrant = RegExp(
        r'grant update \(([^)]*)\) on (?:table )?(?:public\.)?products\b',
      );
      final tableGrant = RegExp(
        r'grant (?:all|update)(?: privileges)? on (?:table )?(?:public\.)?products\b',
      );
      for (final file in _schemaFiles()) {
        final code = _code(file.readAsStringSync());
        for (final m in columnGrant.allMatches(code)) {
          expect(m.group(1), 'verified', reason: file.path);
        }
        expect(tableGrant.hasMatch(code), isFalse, reason: file.path);
      }
    });
  });

  group('profiles (#645)', () {
    test('schema.sql profiles declares reputation and is_founder', () {
      final body = _code(_tableBody(schema, 'profiles'));
      for (final def in _profileColumns.values) {
        expect(body, contains('$def,'), reason: def);
      }
    });

    test('the migration adds both profiles columns', () {
      for (final def in _profileColumns.values) {
        expect(
          _code(migration),
          contains(
            'alter table public.profiles add column if not exists $def;',
          ),
        );
      }
    });

    test(
      'schema.sql and the migration define the same guard_profiles_trust()',
      () {
        expect(
          _function(schema, 'guard_profiles_trust'),
          _function(migration, 'guard_profiles_trust'),
        );
      },
    );

    test(
      'the guard freezes both columns for the client roles, keyed on current_user',
      () {
        final g = _code(_function(schema, 'guard_profiles_trust'));
        expect(g, contains("set search_path = ''"));
        expect(
          g,
          contains("if current_user in ('anon', 'authenticated') then"),
        );
        expect(g, contains('new.reputation := 0;'));
        expect(g, contains('new.is_founder := false;'));
        expect(g, contains('new.reputation := old.reputation;'));
        expect(g, contains('new.is_founder := old.is_founder;'));
        expect(
          g,
          isNot(contains('security definer')),
          reason: 'SECURITY DEFINER would make current_user the owner',
        );
      },
    );

    test('both attach the guard to insert and update', () {
      expect(_code(schema), contains(_guardTrigger));
      final code = _code(migration);
      expect(code, contains(_guardTrigger));
      final drop = code.indexOf(
        'drop trigger if exists profiles_guard_trust on public.profiles;',
      );
      expect(drop, isNonNegative);
      expect(drop, lessThan(code.indexOf(_guardTrigger)));
    });
  });

  group('is_trusted_reviewer (#645)', () {
    test(
      'schema.sql and the migration define the same is_trusted_reviewer()',
      () {
        expect(
          _function(schema, 'is_trusted_reviewer'),
          _function(migration, 'is_trusted_reviewer'),
        );
      },
    );

    test('trusted means reputation of at least 100, or an admin', () {
      final f = _code(_function(schema, 'is_trusted_reviewer'));
      expect(f, contains("stable security definer set search_path = ''"));
      expect(
        f,
        contains(
          'where id = auth.uid() and (reputation >= 100 or is_admin = true)',
        ),
      );
    });

    test('both grant it to anon and authenticated', () {
      const grant =
          'grant execute on function public.is_trusted_reviewer() '
          'to anon, authenticated;';
      expect(_code(schema), contains(grant));
      expect(_code(migration), contains(grant));
    });

    test('schema.sql defines it after the profiles table', () {
      final code = _code(schema);
      final table = code.indexOf('create table profiles (');
      final function = code.indexOf(
        'create or replace function public.is_trusted_reviewer()',
      );
      expect(table, isNonNegative);
      expect(function, isNonNegative);
      expect(function, greaterThan(table));
    });
  });

  group('product_revisions and revision_votes (#645)', () {
    test('the tables have exactly the design §4.2 columns', () {
      expect(_columns(schema, 'product_revisions'), _revisionColumns);
      expect(_columns(migration, 'product_revisions'), _revisionColumns);
      expect(_columns(schema, 'revision_votes'), _voteColumns);
      expect(_columns(migration, 'revision_votes'), _voteColumns);
    });

    test('schema.sql and the migration define both tables identically', () {
      for (final t in ['product_revisions', 'revision_votes']) {
        expect(
          _code(_tableBody(schema, t)),
          _code(_tableBody(migration, t)),
          reason: t,
        );
      }
    });

    test(
      'states, one vote per account and deleted users are encoded in the tables',
      () {
        final revisions = _code(_tableBody(schema, 'product_revisions'));
        for (final fragment in _revisionFragments) {
          expect(revisions, contains(fragment));
        }
        final votes = _code(_tableBody(schema, 'revision_votes'));
        for (final fragment in _voteFragments) {
          expect(votes, contains(fragment));
        }
      },
    );

    test(
      'both declare the indexes, one pending create per product included',
      () {
        for (final sql in [schema, migration]) {
          final code = _code(sql);
          for (final index in _indexes) {
            expect(code, contains(index));
          }
        }
      },
    );

    test(
      'the migration declares exactly the #645 objects and schema.sql has them all',
      () {
        expect(parseDeclarations(migration), _expectedKeys);
        expect(parseDeclarations(schema), containsAll(_expectedKeys));
      },
    );

    test('both declare the two read policies', () {
      for (final sql in [schema, migration]) {
        final code = _code(sql);
        for (final policy in _policies) {
          expect(code, contains(policy));
        }
      }
    });

    test('no file declares a write policy on the new tables', () {
      final policy = RegExp(
        r'create policy \S+ on (?:public\.)?(?:product_revisions|revision_votes) ([^;]*);',
      );
      for (final file in _schemaFiles()) {
        for (final m in policy.allMatches(_code(file.readAsStringSync()))) {
          expect(m.group(1), startsWith('for select '), reason: file.path);
        }
      }
    });

    test('both revoke every client privilege before granting select', () {
      for (final sql in [schema, migration]) {
        final code = _code(sql);
        final revisionsRevoke = code.indexOf(_revisionsRevoke);
        expect(revisionsRevoke, isNonNegative);
        expect(revisionsRevoke, lessThan(code.indexOf(_revisionsGrant)));
        final votesRevoke = code.indexOf(_votesRevoke);
        expect(votesRevoke, isNonNegative);
        expect(votesRevoke, lessThan(code.indexOf(_votesGrant)));
      }
    });

    test(
      'the select grant is every product_revisions column but proposer_id',
      () {
        final granted = RegExp(
          r'grant select \(([^)]*)\)',
        ).firstMatch(_revisionsGrant)!.group(1)!.split(', ').toSet();
        expect(
          granted,
          _columns(schema, 'product_revisions').difference({'proposer_id'}),
        );
      },
    );

    test('no schema file grants client writes on the new tables', () {
      final write = RegExp(
        r'grant (?:all|insert|update|delete|truncate)[^;]* on (?:table )?(?:public\.)?(?:product_revisions|revision_votes)\b',
      );
      final tableWideRead = RegExp(
        r'grant select on (?:table )?(?:public\.)?product_revisions\b',
      );
      for (final file in _schemaFiles()) {
        final code = _code(file.readAsStringSync());
        expect(write.hasMatch(code), isFalse, reason: file.path);
        expect(
          tableWideRead.hasMatch(code),
          isFalse,
          reason: '${file.path}: a table-wide select exposes proposer_id',
        );
      }
    });
  });

  group('the #645 migration can be re-run', () {
    test('tables and columns are created only when missing', () {
      final code = _code(migration);
      expect(
        code,
        contains('create table if not exists public.product_revisions ('),
      );
      expect(
        code,
        contains('create table if not exists public.revision_votes ('),
      );
      expect(RegExp(r'add column (?!if not exists)').hasMatch(code), isFalse);
      expect(
        RegExp(r'create (?:unique )?index (?!if not exists)').hasMatch(code),
        isFalse,
      );
    });

    test('each policy is dropped if it exists before it is created', () {
      final code = _code(migration);
      const policies = {
        'product_revisions_public_read': 'public.product_revisions',
        'revision_votes_self_read': 'public.revision_votes',
      };
      policies.forEach((name, table) {
        final drop = code.indexOf('drop policy if exists "$name" on $table;');
        expect(drop, isNonNegative, reason: name);
        expect(
          drop,
          lessThan(code.indexOf('create policy "$name"')),
          reason: name,
        );
      });
    });

    test('every SECURITY DEFINER function pins an empty search_path', () {
      final code = _code(migration);
      final definer = 'security definer'.allMatches(code).length;
      expect(
        definer,
        "security definer set search_path = ''".allMatches(code).length,
      );
      expect(definer, 1);
    });
  });
}
