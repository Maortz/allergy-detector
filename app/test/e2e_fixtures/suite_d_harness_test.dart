import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

import '../../integration_test/support/suite_d/suite_d_network_audit.dart';
import '../../integration_test/support/suite_d/suite_d_url_launcher.dart';

void main() {
  group('leavesMachine', () {
    const cases = <String, bool>{
      'http://127.0.0.1:57321/rest/v1/products': false,
      'http://localhost:8080/version.json': false,
      'ws://127.0.0.1:57321/realtime/v1': false,
      'https://api.github.com/repos/Maortz/allergy-detector/issues': true,
      'https://generativelanguage.googleapis.com/v1beta/models': true,
      'http://10.0.2.2:57321/rest/v1': true,
      'data:image/png;base64,AAAA': false,
      'asset:fonts/Inter-Regular.ttf': false,
      'blob:http://localhost/abc': false,
      'version.json': false,
    };
    for (final MapEntry(key: url, value: leaves) in cases.entries) {
      test(url, () => expect(leavesMachine(Uri.parse(url)), leaves));
    }
  });

  group('AuditingHttpClient', () {
    test('forwards local requests to the inner client', () async {
      final seen = <Uri>[];
      final audit = AuditingHttpClient(MockClient((r) async {
        seen.add(r.url);
        return http.Response('ok', 200);
      }));
      final res = await audit.get(Uri.parse('http://127.0.0.1:57321/rest/v1/x'));
      expect(res.statusCode, 200);
      expect(seen, [Uri.parse('http://127.0.0.1:57321/rest/v1/x')]);
      expect(audit.blocked, isEmpty);
    });

    test('blocks and records non-local requests without sending them', () async {
      var sent = 0;
      final audit = AuditingHttpClient(MockClient((r) async {
        sent++;
        return http.Response('', 200);
      }));
      final remote = Uri.parse('https://api.github.com/repos/x/y/issues');
      await expectLater(audit.post(remote), throwsA(isA<http.ClientException>()));
      expect(sent, 0);
      expect(audit.blocked, [remote]);
    });
  });

  group('auditNetwork', () {
    test('returns the blocked requests instead of failing', () async {
      final remote = Uri.parse('https://example.invalid/y');
      final blocked = await auditNetwork(() async {
        await expectLater(http.get(remote), throwsA(isA<http.ClientException>()));
      });
      expect(blocked, [remote]);
    });
  });

  group('runNetworkAudited', () {
    test('http.Client() inside the body is the auditing client', () async {
      await runNetworkAudited(() async {
        expect(http.Client(), isA<AuditingHttpClient>());
      });
    });

    test('fails the case when the body reached a non-local host', () async {
      await expectLater(
        runNetworkAudited(() async {
          try {
            await http.get(Uri.parse('https://example.invalid/x'));
          } on http.ClientException {
            // The app may swallow the error; the audit must still fail.
          }
        }),
        throwsA(isA<TestFailure>()),
      );
    });
  });

  testWidgets('remoteImageUrls lists only non-local network images',
      (tester) async {
    Widget img(String url) =>
        Image.network(url, errorBuilder: (_, _, _) => const SizedBox());
    await tester.pumpWidget(Directionality(
      textDirection: TextDirection.rtl,
      child: Column(children: [
        img('https://cdn.example.invalid/a.png'),
        img('http://127.0.0.1:57321/storage/v1/b.png'),
      ]),
    ));
    expect(remoteImageUrls(), ['https://cdn.example.invalid/a.png']);
  });

  group('recordUrlLaunches', () {
    late UrlLauncherPlatform original;
    setUpAll(() => original = UrlLauncherPlatform.instance);

    test('records mailto: and tel: launches instead of opening them', () async {
      final rec = recordUrlLaunches();
      final mail = Uri(scheme: 'mailto', path: 'support@allergycare.co.il');
      expect(await canLaunchUrl(mail), isTrue);
      expect(await launchUrl(mail), isTrue);
      expect(await launchUrl(Uri(scheme: 'tel', path: '031234567')), isTrue);
      expect(rec.launched,
          ['mailto:support@allergycare.co.il', 'tel:031234567']);
    });

    test('a refusing recorder still records and answers "not launched"',
        () async {
      final rec = recordUrlLaunches(launches: false);
      expect(await launchUrl(Uri(scheme: 'mailto', path: 'a@example.com')),
          isFalse);
      expect(rec.launched, ['mailto:a@example.com']);
    });

    test('recordUrlLaunches restores the platform after the test', () {
      expect(identical(UrlLauncherPlatform.instance, original), isTrue);
    });
  });
}
