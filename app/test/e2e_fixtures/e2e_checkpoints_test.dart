import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../../integration_test/support/e2e_checkpoints.dart';
import '../../tool/e2e_report/tracker_index.dart';

/// `flutter test` runs from app/.
const _specDir = '../docs/superpowers/specs/2026-05-19-stitch-screens';

void main() {
  final tracker = parseTrackerIndex(File('$_specDir/index.md').readAsStringSync());

  test('idPattern accepts <CASE-ID>-<step> only', () {
    for (final ok in ['ONB-01-grid', 'SRC-103-results-list', 'POC-01-onboarding', 'AB-01-x2']) {
      expect(ok, matches(E2eCheckpoints.idPattern), reason: ok);
    }
    for (final bad in ['onb-01-grid', 'ONB-1-grid', 'ONB-01', 'ONB-01-Grid', 'ONB-01-grid_2', 'ONB-01-grid-', 'ONBOARD-01-grid']) {
      expect(bad, isNot(matches(E2eCheckpoints.idPattern)), reason: bad);
    }
  });
  test('every id follows the pattern', () {
    for (final c in E2eCheckpoints.all) {
      expect(c.id, matches(E2eCheckpoints.idPattern));
    }
  });
  test('ids are unique', () {
    final ids = E2eCheckpoints.all.map((c) => c.id).toList();
    expect(ids.toSet(), hasLength(ids.length));
  });
  test('every screen is a tracker slug with a spec file and a Stitch screen ID', () {
    for (final c in E2eCheckpoints.all) {
      final screen = tracker[c.screen];
      expect(screen, isNotNull, reason: '${c.id}: ${c.screen} not in index.md');
      expect(screen!.screenId, isNotNull, reason: c.id);
      expect(File('$_specDir/${screen.specFileName}').existsSync(), isTrue, reason: c.id);
    }
  });
  test('descriptions are non-empty one-liners', () {
    for (final c in E2eCheckpoints.all) {
      expect(c.description.trim(), isNotEmpty);
      expect(c.description, isNot(contains('\n')));
    }
  });
  test('byId returns the registered instance, or null', () {
    expect(identical(E2eCheckpoints.byId('POC-01-onboarding'), E2eCheckpoints.pocOnboarding), isTrue);
    expect(E2eCheckpoints.byId('NOP-01-missing'), isNull);
  });
  test('the PoC checkpoint shows onboarding', () {
    expect(E2eCheckpoints.pocOnboarding.id, 'POC-01-onboarding');
    expect(E2eCheckpoints.pocOnboarding.screen, 'onboarding-allergen-selection');
    expect(E2eCheckpoints.all, contains(E2eCheckpoints.pocOnboarding));
  });
  test('the manifest stays import-free (the report CLI runs without Flutter)', () {
    final src = File('integration_test/support/e2e_checkpoints.dart').readAsStringSync();
    expect(RegExp(r'^\s*(import|export|part)\s', multiLine: true).hasMatch(src), isFalse);
  });
}
