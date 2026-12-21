import 'dart:io';

import 'package:app/models/feedback_type.dart';
import 'package:flutter_test/flutter_test.dart';

// `flutter test` runs from app/, so the repo's supabase/ is one level up.
const _schemaPath = '../supabase/schema.sql';
const _migrationPath =
    '../supabase/migrations/20261221000000_replace_feedback_type_values.sql';

/// Labels of `create type <name> as enum (...)` in [sql], in declared order.
List<String> _enumLabels(String sql, String name) {
  final body = RegExp(
    'create type (?:public\\.)?$name as enum \\((.*?)\\);',
    dotAll: true,
  ).firstMatch(sql)?.group(1);
  if (body == null) throw StateError('no `create type $name` found');
  return [for (final m in RegExp(r"'(\w+)'").allMatches(body)) m.group(1)!];
}

final _appKeys = [for (final type in FeedbackType.values) type.key];

void main() {
  group('feedback_type labels (#509)', () {
    test('schema.sql declares exactly the FeedbackType keys, in order', () {
      expect(
        _enumLabels(File(_schemaPath).readAsStringSync(), 'feedback_type'),
        _appKeys,
      );
    });

    test('the #509 migration builds the new type from the FeedbackType keys',
        () {
      expect(
        _enumLabels(
            File(_migrationPath).readAsStringSync(), 'feedback_type_new'),
        _appKeys,
      );
    });

    test('the #509 migration converts every old label per the maintainer '
        'mapping and renames the new type into place', () {
      final sql = File(_migrationPath).readAsStringSync();
      const mapping = {
        'allergen_missing': 'allergens_wrong',
        'allergen_wrong': 'allergens_wrong',
        'product_info_wrong': 'ingredients_wrong',
        'other': 'other',
      };
      mapping.forEach((from, to) {
        expect(sql, contains(RegExp("when '$from'\\s+then '$to'")),
            reason: from);
      });
      expect(sql, contains(RegExp(r"else\s+'other'")));
      expect(sql, contains('drop type public.feedback_type;'));
      expect(
        sql,
        contains('alter type public.feedback_type_new rename to feedback_type;'),
      );
      expect(
        sql,
        contains(
            "alter table public.feedback_reports alter column \"type\" set "
            "default 'other';"),
      );
    });

    test("feedback_reports.type keeps the default 'other', a FeedbackType key",
        () {
      expect(_appKeys, contains(FeedbackType.other.key));
      expect(
        File(_schemaPath).readAsStringSync(),
        contains("type feedback_type not null default 'other'"),
      );
    });
  });
}
