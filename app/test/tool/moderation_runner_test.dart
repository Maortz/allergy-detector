// Issue #656: requests and output of scripts/moderate.dart
// (app/tool/moderation/moderation_runner.dart), against a fake sender.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import '../../tool/e2e_seed/seed_plan.dart';
import '../../tool/e2e_seed/seed_runner.dart';
import '../../tool/moderation/moderation_command.dart';
import '../../tool/moderation/moderation_runner.dart';

const id1 = 'c0000000-0000-0000-0000-000000000001';
const id2 = '06560000-0000-4000-8000-000000000001';
const rev = 'd0000000-0000-0000-0000-000000000009';
final restUrl = Uri.parse('http://127.0.0.1:56321/rest/v1');

/// Records every request and answers with the queued responses in order.
final class _FakeBackend {
  _FakeBackend(this.responses);

  final List<PostgrestResponse> responses;
  final requests = <PostgrestRequest>[];

  Future<PostgrestResponse> send(PostgrestRequest request) async {
    requests.add(request);
    return responses.removeAt(0);
  }
}

PostgrestResponse _ok(Object? json) =>
    PostgrestResponse(statusCode: 200, body: jsonEncode(json));

Future<List<String>> _run(List<String> args, _FakeBackend backend) =>
    runModeration(
      send: backend.send,
      restUrl: restUrl,
      command: parseModerationArgs(args),
    );

Map<String, Object?> _removeResult({bool changed = true, bool applied = false}) =>
    {
      'action': 'remove',
      'product_id': id1,
      'name_he': 'חטיף בוטנים',
      'changed': changed,
      'applied': applied,
      'before': {'is_archived': false, 'status': 'checked', 'verified': true},
      'after': changed
          ? {'is_archived': true, 'status': 'unchecked', 'verified': false}
          : {'is_archived': false, 'status': 'checked', 'verified': true},
    };

void main() {
  group('runModeration (#656)', () {
    test('an action is one POST to its rpc with p_apply', () async {
      final backend = _FakeBackend([_ok(_removeResult())]);
      await _run(['remove', id1], backend);
      expect(backend.requests, hasLength(1));
      final request = backend.requests.single;
      expect(request.method, 'POST');
      expect(request.uri.path, '/rest/v1/rpc/admin_remove_product');
      expect(jsonDecode(request.body!), {
        'p_product_id': id1,
        'p_note': null,
        'p_apply': false,
      });
    });

    test('dry run prints the change and how to apply it', () async {
      final backend = _FakeBackend([_ok(_removeResult())]);
      expect(await _run(['remove', id1], backend), [
        'remove $id1 (חטיף בוטנים)',
        '  is_archived: false -> true',
        '  status: checked -> unchecked',
        '  verified: true -> false',
        'Dry run: nothing was changed. Run again with --apply to make this '
            'change.',
      ]);
    });

    test('applied and no-op footers', () async {
      final applied = await _run(
        ['remove', id1, '--apply'],
        _FakeBackend([_ok(_removeResult(applied: true))]),
      );
      expect(applied.last, 'Applied.');

      final noop = await _run(
        ['remove', id1, '--apply'],
        _FakeBackend([_ok(_removeResult(changed: false))]),
      );
      expect(noop.last, 'Nothing to change: it is already in that state.');
      expect(noop.where((line) => line.contains('->')), isEmpty);
    });

    test('merge flattens source and target and shows the extras', () async {
      final backend = _FakeBackend([
        _ok({
          'action': 'merge',
          'product_id': id1,
          'name_he': 'כפילות',
          'target_id': id2,
          'target_name_he': 'המקור',
          'changed': true,
          'applied': false,
          'barcode_moved': true,
          'favorites_moved': 1,
          'revisions_superseded': 0,
          'before': {
            'source': {'barcode': '72900003', 'is_archived': false},
            'target': {'barcode': null},
          },
          'after': {
            'source': {'barcode': null, 'is_archived': true},
            'target': {'barcode': '72900003'},
          },
        }),
      ]);
      final lines = await _run(['merge', id1, id2], backend);
      expect(lines.first, 'merge $id1 into $id2 (כפילות into המקור)');
      expect(
        lines,
        containsAllInOrder([
          '  source.barcode: 72900003 -> null',
          '  source.is_archived: false -> true',
          '  target.barcode: null -> 72900003',
          '  barcode moved: true',
          '  favorites moved: 1',
          '  pending revisions closed: 0',
        ]),
      );
      expect(backend.requests.single.uri.path, '/rest/v1/rpc/admin_merge_products');
    });

    test('merge lists the allergens that differ and the re-check (#720 case A)',
        () async {
      final lines = await _run(['merge', id1, id2], _FakeBackend([
        _ok({
          'action': 'merge',
          'product_id': id1,
          'name_he': 'כפילות',
          'target_id': id2,
          'target_name_he': 'המקור',
          'changed': true,
          'applied': false,
          'barcode_moved': false,
          'favorites_moved': 0,
          'revisions_superseded': 1,
          'corrections_moved': 0,
          'recheck': true,
          'allergen_differences': [
            {
              'allergen': 'Dairy',
              'source': 'absent',
              'target': 'contains',
              'target_after': 'contains',
            },
            {
              'allergen': 'Sesame',
              'source': 'contains',
              'target': 'absent',
              'target_after': 'contains',
            },
          ],
          'before': {
            'target': {
              'barcode': '7290000000015',
              'status': 'checked',
              'verified': true,
            },
          },
          'after': {
            'target': {
              'barcode': '7290000000015',
              'status': 'unchecked',
              'verified': false,
            },
          },
        }),
      ]));
      expect(
        lines,
        containsAllInOrder([
          '  target.status: checked -> unchecked',
          '  target.verified: true -> false',
          '  pending revisions closed: 1',
          '  allergens that differ (duplicate, kept -> kept after the merge):',
          '    Dairy: absent, contains -> contains',
          '    Sesame: contains, absent -> contains',
          '  allergen corrections moved to the kept product: 0',
          '  a re-check will be opened',
        ]),
      );
      expect(lines.where((l) => l.contains('target.barcode')), isEmpty);
    });

    test('merge moves an open allergen correction (#720 case B)', () async {
      final lines = await _run(['merge', id1, id2, '--apply'], _FakeBackend([
        _ok({
          'action': 'merge',
          'product_id': id1,
          'name_he': 'כפילות',
          'target_id': id2,
          'target_name_he': 'המקור',
          'changed': true,
          'applied': true,
          'barcode_moved': false,
          'favorites_moved': 0,
          'revisions_superseded': 0,
          'corrections_moved': 1,
          'recheck': false,
          'allergen_differences': <Object>[],
          'before': {
            'target': {'status': 'checked', 'verified': true},
          },
          'after': {
            'target': {'status': 'under_review', 'verified': false},
          },
        }),
      ]));
      expect(
        lines,
        containsAllInOrder([
          '  target.status: checked -> under_review',
          '  pending revisions closed: 0',
          '  allergens: the same on both products',
          '  allergen corrections moved to the kept product: 1',
          'Applied.',
        ]),
      );
      expect(lines.where((l) => l.contains('re-check')), isEmpty);
    });

    test('restore shows added allergens and the re-check', () async {
      final lines = await _run(
        ['restore', id1, '--contains', 'Mustard', '--apply'],
        _FakeBackend([
          _ok({
            'action': 'restore',
            'product_id': id1,
            'name_he': 'חטיף',
            'changed': true,
            'applied': true,
            'recheck': true,
            'added_contains': ['Mustard'],
            'before': {'is_archived': true},
            'after': {'is_archived': false},
          }),
        ]),
      );
      expect(lines, contains('  added as contains: Mustard'));
      expect(
        lines,
        contains(
          '  re-check opened: two trusted confirmations make it checked again',
        ),
      );
      expect(lines.last, 'Applied.');

      final dry = await _run(
        ['restore', id1],
        _FakeBackend([
          _ok({
            'action': 'restore',
            'product_id': id1,
            'name_he': 'חטיף',
            'changed': true,
            'applied': false,
            'recheck': true,
            'added_contains': <String>[],
            'before': {'is_archived': true},
            'after': {'is_archived': false},
          }),
        ]),
      );
      expect(dry, contains('  a re-check will be opened'));
      expect(dry.where((line) => line.contains('added as contains')), isEmpty);
    });

    test('open work lists each category with its label', () async {
      final backend = _FakeBackend([
        _ok([
          {
            'category': 'credible_allergen_correction',
            'product_id': id1,
            'product_name_he': 'חטיף',
            'barcode': '72900001',
            'product_archived': false,
            'item_id': rev,
            'created_at': '2026-12-25T10:00:00+00:00',
            'detail': 'allergens | חסר שומשום',
          },
          {
            'category': 'product_not_exists',
            'product_id': id2,
            'product_name_he': 'מוצר',
            'barcode': null,
            'product_archived': true,
            'item_id': rev,
            'created_at': '2026-12-25T11:00:00+00:00',
            'detail': 'לא בחנויות',
          },
          {
            'category': 'allergen_report',
            'product_id': id1,
            'product_name_he': 'חטיף',
            'barcode': '72900001',
            'product_archived': false,
            'item_id': rev,
            'created_at': '2026-12-25T12:00:00+00:00',
            'detail': '',
          },
        ]),
      ]);
      expect(await _run(['open-work'], backend), [
        'Open work: 3 item(s)',
        '[credible allergen correction] חטיף (72900001) product $id1, '
            'revision $rev, 2026-12-25T10:00:00+00:00',
        '    allergens | חסר שומשום',
        '[reported as not existing] מוצר (no barcode) REMOVED product $id2, '
            'report $rev, 2026-12-25T11:00:00+00:00',
        '    לא בחנויות',
        '[allergen report] חטיף (72900001) product $id1, '
            'report $rev, 2026-12-25T12:00:00+00:00',
      ]);
      final request = backend.requests.single;
      expect(request.uri.path, '/rest/v1/rpc/admin_open_work');
      expect(jsonDecode(request.body!), {'p_limit': 100});

      expect(
        await _run(['open-work'], _FakeBackend([_ok(<Object>[])])),
        ['Open work: nothing open.'],
      );
    });

    test('a refusal becomes a ModerationFailure with the server message',
        () async {
      final backend = _FakeBackend([
        const PostgrestResponse(
          statusCode: 400,
          body: '{"code":"55000","message":"product x was merged into y",'
              '"details":null,"hint":null}',
        ),
      ]);
      await expectLater(
        _run(['remove', id1], backend),
        throwsA(
          isA<ModerationFailure>().having(
            (e) => e.toString(),
            'toString',
            'remove refused (HTTP 400, 55000): product x was merged into y',
          ),
        ),
      );
    });

    test('a non-JSON error body is kept as the message', () async {
      final backend = _FakeBackend([
        const PostgrestResponse(statusCode: 502, body: 'bad gateway'),
      ]);
      await expectLater(
        _run(['open-work'], backend),
        throwsA(
          isA<ModerationFailure>().having(
            (e) => e.toString(),
            'toString',
            endsWith(': bad gateway'),
          ),
        ),
      );
    });

    test('usage needs no request', () async {
      final backend = _FakeBackend([]);
      expect(await _run(['--help'], backend), [moderationUsage]);
      expect(backend.requests, isEmpty);
    });
  });
}
