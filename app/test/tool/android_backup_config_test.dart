// Guards issue #709: nothing the app saves on an Android phone may reach a
// Google cloud backup or a phone-to-phone transfer. SharedPreferences holds
// the allergen profile, name, email, scan history, favorites and the Supabase
// sign-in tokens, and a restored copy skipped onboarding with a possibly old
// allergen list. Android 12 and newer read android:dataExtractionRules, and
// there allowBackup="false" alone does not stop a device-to-device transfer.
// Android 11 and older read allowBackup and android:fullBackupContent.
// Paths are relative to app/, where `flutter test` runs.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const mainManifest = 'android/app/src/main/AndroidManifest.xml';

/// Build-type manifests merged over the main one. Neither may set backup.
const overlayManifests = [
  'android/app/src/debug/AndroidManifest.xml',
  'android/app/src/profile/AndroidManifest.xml',
];

/// Every place the app can write. `root` is the whole app data directory and
/// `external` its folder on shared storage; `file`, `database` and
/// `sharedpref` sit inside `root` and are listed so each section stands alone.
const backupDomains = ['root', 'file', 'database', 'sharedpref', 'external'];

String withoutComments(String xml) =>
    xml.replaceAll(RegExp(r'<!--.*?-->', dotAll: true), '');

/// The opening `<application …>` tag of [manifest], comments removed first.
String applicationTag(String manifest) => RegExp(
  r'<application\b[^>]*>',
).firstMatch(withoutComments(manifest))!.group(0)!;

/// The value of `android:<name>` in [tag], or null when it is not set.
String? androidAttribute(String tag, String name) =>
    RegExp('android:$name="([^"]*)"').firstMatch(tag)?.group(1);

/// The text of the `@xml/…` file the main manifest names in
/// `android:<attribute>`. Fails the test when the attribute or file is missing.
String rulesFor(String attribute) {
  final reference = androidAttribute(
    applicationTag(File(mainManifest).readAsStringSync()),
    attribute,
  );
  expect(
    reference,
    isNotNull,
    reason: 'android:$attribute is missing from <application>',
  );
  expect(reference, startsWith('@xml/'));
  final file = File(
    'android/app/src/main/res/xml/${reference!.substring('@xml/'.length)}.xml',
  );
  expect(file.existsSync(), isTrue, reason: '${file.path} is missing');
  return file.readAsStringSync();
}

/// The inside of the first `<tag …>…</tag>` element in [xml] (comments
/// removed), or null. A self-closing `<tag/>` counts as missing.
String? elementBody(String xml, String tag) => RegExp(
  '<$tag\\b[^>]*>(.*?)</$tag>',
  dotAll: true,
).firstMatch(withoutComments(xml))?.group(1);

/// The domains [body] excludes as a whole (`path="."`).
Set<String> wholeDomainExcludes(String body) => RegExp(r'<exclude\b[^>]*>')
    .allMatches(body)
    .map((m) => m.group(0)!)
    .where((tag) => tag.contains('path="."'))
    .map((tag) => RegExp(r'domain="([^"]*)"').firstMatch(tag)?.group(1))
    .whereType<String>()
    .toSet();

void expectExcludesEverything(String? body, String section) {
  expect(body, isNotNull, reason: '<$section> section is missing');
  expect(
    wholeDomainExcludes(body!),
    containsAll(backupDomains),
    reason: '<$section> must exclude every domain with path="."',
  );
  expect(
    body,
    isNot(contains('<include')),
    reason: 'an <include> in <$section> backs up what it names',
  );
}

void main() {
  test('the main manifest turns backup off (Android 11 and older, #709)', () {
    expect(
      androidAttribute(
        applicationTag(File(mainManifest).readAsStringSync()),
        'allowBackup',
      ),
      'false',
    );
  });

  for (final section in ['cloud-backup', 'device-transfer']) {
    test(
      'dataExtractionRules <$section> excludes all app data (Android 12+, #709)',
      () {
        final rules = rulesFor('dataExtractionRules');
        final root = elementBody(rules, 'data-extraction-rules');
        expect(root, isNotNull, reason: 'root must be <data-extraction-rules>');
        expectExcludesEverything(elementBody(root!, section), section);
      },
    );
  }

  test(
    'fullBackupContent excludes all app data (Android 11 and older, #709)',
    () {
      expectExcludesEverything(
        elementBody(rulesFor('fullBackupContent'), 'full-backup-content'),
        'full-backup-content',
      );
    },
  );

  for (final overlay in overlayManifests) {
    test('$overlay does not override the backup settings (#709)', () {
      final text = withoutComments(File(overlay).readAsStringSync());
      for (final attribute in [
        'allowBackup',
        'fullBackupContent',
        'dataExtractionRules',
      ]) {
        expect(text, isNot(contains('android:$attribute')));
      }
    });
  }
}
