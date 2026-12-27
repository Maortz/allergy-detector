// Issue #656: argument parsing of scripts/moderate.dart
// (app/tool/moderation/moderation_command.dart).
import 'package:flutter_test/flutter_test.dart';

import '../../tool/moderation/moderation_command.dart';

const id1 = 'c0000000-0000-0000-0000-000000000001';
const id2 = '06560000-0000-4000-8000-000000000001';

ModerationAction _action(List<String> args) =>
    parseModerationArgs(args) as ModerationAction;

void main() {
  group('parseModerationArgs (#656)', () {
    test('no arguments, -h and --help show the usage', () {
      for (final args in [
        <String>[],
        ['-h'],
        ['--help'],
      ]) {
        expect(
          parseModerationArgs(args),
          isA<ShowModerationUsage>(),
          reason: '$args',
        );
      }
    });

    test('remove is a dry run unless --apply', () {
      final dry = parseModerationArgs(['remove', id1]);
      expect(dry, isA<ModerationAction>());
      dry as ModerationAction;
      expect(dry.function, 'admin_remove_product');
      expect(dry.params, {'p_product_id': id1, 'p_note': null});
      expect(dry.apply, isFalse);
      expect(dry.rpcParams['p_apply'], isFalse);
      expect(dry.name, 'remove');
      expect(dry.subject, id1);

      final applied = _action(['remove', id1, '--apply', '--note', 'ריקול']);
      expect(applied.apply, isTrue);
      expect(applied.params['p_note'], 'ריקול');
      expect(applied.rpcParams['p_apply'], isTrue);
    });

    test('flags may come before the command', () {
      expect(_action(['--apply', 'remove', id1]).apply, isTrue);
    });

    test('founder grant and revoke take an email', () {
      final grant = _action(['founder', 'grant', 'a@example.test']);
      expect(grant.function, 'admin_set_founder');
      expect(grant.params, {'p_email': 'a@example.test', 'p_is_founder': true});
      expect(grant.name, 'founder grant');
      expect(grant.subject, 'a@example.test');

      final revoke = _action(['founder', 'revoke', 'a@example.test']);
      expect(revoke.params, {
        'p_email': 'a@example.test',
        'p_is_founder': false,
      });
      expect(revoke.name, 'founder revoke');
    });

    test('merge takes source then target', () {
      final merge = _action(['merge', id1, id2]);
      expect(merge.function, 'admin_merge_products');
      expect(merge.params, {
        'p_source_id': id1,
        'p_target_id': id2,
        'p_note': null,
      });
      expect(merge.subject, '$id1 into $id2');
      expect(merge.name, 'merge');
    });

    test('restore collects --contains, repeated or comma separated', () {
      final restore = _action([
        'restore',
        id1,
        '--contains',
        'Sesame, חרדל',
        '--contains',
        'Milk',
      ]);
      expect(restore.function, 'admin_restore_product');
      expect(restore.params['p_add_contains'], ['Sesame', 'חרדל', 'Milk']);
      expect(restore.params['p_product_id'], id1);
      expect(restore.params['p_note'], isNull);

      expect(_action(['restore', id1]).params['p_add_contains'], <String>[]);
    });

    test('discontinue and undiscontinue', () {
      final on = _action(['discontinue', id1]);
      expect(on.function, 'admin_set_discontinued');
      expect(on.params, {
        'p_product_id': id1,
        'p_discontinued': true,
        'p_note': null,
      });
      expect(on.name, 'discontinue');

      final off = _action(['undiscontinue', id1]);
      expect(off.function, 'admin_set_discontinued');
      expect(off.params['p_discontinued'], isFalse);
      expect(off.name, 'undiscontinue');
    });

    test('revert takes a revision id', () {
      final revert = _action(['revert', id1]);
      expect(revert.function, 'admin_revert_revision');
      expect(revert.params, {'p_revision_id': id1, 'p_note': null});
      expect(revert.name, 'revert');
    });

    test('open-work takes --limit', () {
      final open = parseModerationArgs(['open-work']);
      expect(open, isA<ListOpenWork>());
      expect((open as ListOpenWork).limit, 100);
      expect(
        (parseModerationArgs(['open-work', '--limit', '20']) as ListOpenWork)
            .limit,
        20,
      );
    });

    test('usage errors', () {
      for (final args in [
        ['frobnicate'],
        ['remove'],
        ['remove', id1, id2],
        ['remove', 'not-a-uuid'],
        ['founder', 'promote', 'a@example.test'],
        ['founder', 'grant', 'not-an-email'],
        ['founder', 'grant', 'a@example.test', '--note', 'x'],
        ['merge', id1, id1],
        ['remove', id1, '--note'],
        ['remove', id1, '--contains', 'Milk'],
        ['restore', id1, '--contains', 'Milk,,Soy'],
        ['open-work', '--apply'],
        ['open-work', '--limit', '0'],
        ['open-work', '--limit', '501'],
        ['open-work', '--limit', 'x'],
        ['remove', id1, '--limit', '5'],
        ['remove', id1, '--apply', '--apply'],
      ]) {
        expect(
          () => parseModerationArgs(args),
          throwsA(
            isA<ModerationUsageException>().having(
              (e) => e.message,
              'message',
              endsWith(moderationUsage),
            ),
          ),
          reason: '$args',
        );
      }
    });
  });
}
