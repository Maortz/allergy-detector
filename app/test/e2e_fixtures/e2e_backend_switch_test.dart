// Unit test for the E2E backend on/off switch (#432, ONB-07).
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../../integration_test/support/harness/e2e_network.dart';

void main() {
  final uri = Uri.parse('http://127.0.0.1:56321/rest/v1/allergens');

  E2eBackendSwitch newSwitch() => E2eBackendSwitch(
        MockClient((r) async => http.Response('ok', 200, request: r)),
      );

  test('passes requests through while up', () async {
    final sw = newSwitch();
    expect((await sw.get(uri)).body, 'ok');
    expect(sw.isDown, isFalse);
  });

  test('fails every request with a connection error while down', () async {
    final sw = newSwitch()..goDown();
    expect(sw.isDown, isTrue);
    await expectLater(
      sw.get(uri),
      throwsA(
        isA<http.ClientException>().having(
          (e) => e.message.toLowerCase(),
          'message',
          contains('connection refused'),
        ),
      ),
    );
  });

  test('comeBack restores pass-through', () async {
    final sw = newSwitch()
      ..goDown()
      ..comeBack();
    expect(sw.isDown, isFalse);
    expect((await sw.get(uri)).body, 'ok');
  });
}
