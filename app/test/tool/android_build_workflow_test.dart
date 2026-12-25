// Structural contract of .github/workflows/android-build.yml (issue #635). Its
// consumers are the android-builder CLI
// (docs/superpowers/specs/2026-06-21-android-builder-design.md) and the release
// smoke test (docs/testing/android-release-build.md). The workflow only runs on
// GitHub; these checks keep its inputs, its Flutter pin (shared with ci.yml),
// the validated build script and the artifact from drifting.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yaml/yaml.dart';

YamlMap loadWorkflow(String file) =>
    loadYaml(File('../.github/workflows/$file').readAsStringSync()) as YamlMap;

YamlMap withOf(YamlMap step) => step['with'] as YamlMap;

void main() {
  late YamlMap wf;
  late YamlMap ci;

  setUpAll(() {
    wf = loadWorkflow('android-build.yml');
    ci = loadWorkflow('ci.yml');
  });

  YamlMap job(YamlMap w, String id) => (w['jobs'] as YamlMap)[id] as YamlMap;
  List<YamlMap> steps(YamlMap w, String id) =>
      (job(w, id)['steps'] as YamlList).cast<YamlMap>().toList();
  List<YamlMap> uses(YamlMap w, String id, String action) => steps(w, id)
      .where((s) => (s['uses'] as String?)?.startsWith('$action@') ?? false)
      .toList();

  test('keeps the android-builder inputs and adds the backend inputs', () {
    final inputs = ((wf['on'] as YamlMap)['workflow_dispatch'] as YamlMap)['inputs'] as YamlMap;
    expect(inputs.keys.toSet(),
        {'build_id', 'build_type', 'flutter_version', 'supabase_url', 'supabase_key'});
    expect((inputs['build_id'] as YamlMap)['required'], isTrue);
    expect((inputs['build_type'] as YamlMap)['default'], 'debug');
    for (final k in ['supabase_url', 'supabase_key']) {
      expect((inputs[k] as YamlMap)['required'], isFalse, reason: k);
      expect((inputs[k] as YamlMap)['default'], '', reason: k);
    }
  });

  test("an empty flutter_version falls back to ci.yml's pin, never latest stable", () {
    final ciPin =
        withOf(uses(ci, 'build', 'subosito/flutter-action').single)['flutter-version'] as String;
    expect(withOf(uses(wf, 'build', 'subosito/flutter-action').single)['flutter-version'],
        "\${{ inputs.flutter_version || '$ciPin' }}");
    expect(ciPin, '3.47.7');
  });

  test('uses Temurin 17', () {
    final w = withOf(uses(wf, 'build', 'actions/setup-java').single);
    expect(w['distribution'], 'temurin');
    expect(w['java-version'], '17');
  });

  test('the build step runs the validated script with the backend from inputs or repo variables',
      () {
    final s = steps(wf, 'build').singleWhere((x) => x['name'] == 'Build APK');
    expect(s['run'], '../scripts/ci/android-build-apk.sh');
    expect(s['env'], {
      'BUILD_ID': r'${{ inputs.build_id }}',
      'BUILD_TYPE': r'${{ inputs.build_type }}',
      'SUPABASE_URL': r'${{ inputs.supabase_url || vars.SUPABASE_URL }}',
      'SUPABASE_KEY': r'${{ inputs.supabase_key || vars.SUPABASE_KEY }}',
    });
  });

  test('no run script interpolates an expression (env only, no injection)', () {
    for (final s in steps(wf, 'build').where((x) => x.containsKey('run'))) {
      expect(s['run'] as String, isNot(contains(r'${{')), reason: s['name'] as String);
    }
  });

  test('the summary never writes the key', () {
    final s = steps(wf, 'build').singleWhere((x) => x['name'] == 'Build summary');
    expect((s['env'] as YamlMap).containsKey('SUPABASE_KEY'), isFalse);
  });

  test('uploads the APK as the android-builder expects', () {
    final w = withOf(uses(wf, 'build', 'actions/upload-artifact').single);
    expect(w['name'], 'apk');
    expect(w['path'], 'app/build/dist/*.apk');
    expect(w['if-no-files-found'], 'error');
    expect(w['retention-days'], 7);
  });
}
