// Unit test for the DET-01 share recorder (#433).
import 'package:flutter_test/flutter_test.dart';
import 'package:share_plus/share_plus.dart';

import '../../integration_test/support/harness/e2e_share.dart';

void main() {
  testWidgets('records share_plus requests and reports success',
      (tester) async {
    final calls = recordNativeShare(tester);

    final result =
        await SharePlus.instance.share(ShareParams(text: 'שלום 123'));

    expect(result.status, ShareResultStatus.success);
    expect(calls, hasLength(1));
    expect(calls.single.method, 'share');
    expect((calls.single.arguments as Map)['text'], 'שלום 123');
  });
}
