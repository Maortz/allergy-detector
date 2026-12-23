// Issue #582: schema.sql and the report-images migration declare the same
// image column, private bucket and storage.objects policies, and the app
// uploads to that bucket. The schema parity check ignores storage.objects
// policies (it compares the public schema only), so this test keeps the two
// files in step.
import 'dart:io';

import 'package:app/services/feedback_service.dart';
import 'package:flutter_test/flutter_test.dart';

const _schemaPath = '../supabase/schema.sql';
const _migrationPath =
    '../supabase/migrations/20261223000000_add_report_images.sql';

/// [sql] without `--` comments, with every whitespace run collapsed to one
/// space, so formatting differences do not matter.
String _normalized(String sql) => sql
    .replaceAll(RegExp(r'--[^\n]*'), '')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

void main() {
  late String schema;
  late String migration;

  setUpAll(() {
    schema = _normalized(File(_schemaPath).readAsStringSync());
    migration = _normalized(File(_migrationPath).readAsStringSync());
  });

  test('schema.sql feedback_reports declares image_path', () {
    final table = RegExp(r'create table feedback_reports \((.*?)\);')
        .firstMatch(schema)
        ?.group(1);
    expect(table, isNotNull);
    expect(table, contains('image_path text,'));
  });

  test('the migration adds image_path to feedback_reports', () {
    expect(
      migration,
      contains('alter table public.feedback_reports '
          'add column if not exists image_path text;'),
    );
  });

  test('both declare the same private bucket the app uploads to', () {
    const bucket = "insert into storage.buckets (id, name, public, "
        "file_size_limit, allowed_mime_types) values ( 'report-images', "
        "'report-images', false, 5242880, array['image/jpeg', 'image/png', "
        "'image/webp', 'image/heic', 'image/heif'] )";
    expect(schema, contains(bucket));
    expect(migration, contains(bucket));
    expect(FeedbackService.imageBucket, 'report-images');
  });

  test('both declare the owner-folder insert and admin-only read policies',
      () {
    const insert = 'create policy "report_images_owner_insert" on '
        'storage.objects for insert to authenticated with check ( '
        "bucket_id = 'report-images' and (storage.foldername(name))[1] = "
        '(select auth.uid()::text) );';
    const read = 'create policy "report_images_admin_read" on '
        'storage.objects for select to authenticated using '
        "(bucket_id = 'report-images' and public.is_admin());";
    for (final sql in [schema, migration]) {
      expect(sql, contains(insert));
      expect(sql, contains(read));
      // No update or delete policy: only the service role changes images.
      expect(
        RegExp(r'"report_images_\w+" on storage\.objects for (update|delete)')
            .hasMatch(sql),
        isFalse,
      );
    }
  });
}
