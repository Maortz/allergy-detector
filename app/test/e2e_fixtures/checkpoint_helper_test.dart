import 'package:flutter_test/flutter_test.dart';

import '../../integration_test/support/checkpoint.dart';
import '../../integration_test/support/e2e_checkpoints.dart';

void main() {
  testWidgets('rejects a checkpoint that is not in E2eCheckpoints.all', (tester) async {
    await expectLater(
      checkpoint(tester, const E2eCheckpoint(id: 'ZZZ-01-unregistered', screen: 'home-dashboard', description: 'x')),
      throwsA(isA<StateError>().having((e) => e.message, 'message', contains('not registered'))),
    );
  });
  testWidgets('rejects a lookalike of a registered id with other fields', (tester) async {
    await expectLater(
      checkpoint(tester, const E2eCheckpoint(id: 'POC-01-onboarding', screen: 'home-dashboard', description: 'x')),
      throwsA(isA<StateError>()),
    );
  });
}
