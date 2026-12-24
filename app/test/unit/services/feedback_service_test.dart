import 'dart:convert';

import 'package:app/services/feedback_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

/// Records every PostgREST request and answers each with [status] / [body], so
/// the tests run the real `FeedbackService` insert chain.
class _RecordingHttpClient extends http.BaseClient {
  _RecordingHttpClient({this.status = 201, this.body = ''});

  final int status;
  final String body;
  final List<http.Request> requests = [];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    requests.add(request as http.Request);
    return http.StreamedResponse(
      Stream.value(utf8.encode(body)),
      status,
      request: request,
      headers: {'content-type': 'application/json'},
    );
  }
}

FeedbackService _serviceWith(_RecordingHttpClient httpClient) =>
    FeedbackService(
      SupabaseClient(
        'http://localhost',
        'anon-key',
        httpClient: httpClient,
        authOptions: const AuthClientOptions(autoRefreshToken: false),
      ),
    );

void main() {
  group('FeedbackService (#509)', () {
    test('submitFeedback inserts one feedback_reports row with the spec key',
        () async {
      final httpClient = _RecordingHttpClient();

      await _serviceWith(httpClient).submitFeedback(
        productId: 'p1',
        type: 'ingredients_wrong',
        message: 'חסר רכיב',
      );

      final request = httpClient.requests.single;
      expect(request.method, 'POST');
      expect(request.url.path, endsWith('/rest/v1/feedback_reports'));
      expect(jsonDecode(request.body), {
        'product_id': 'p1',
        'type': 'ingredients_wrong',
        'message': 'חסר רכיב',
      });
    });

    test('submitFeedback does not ask for the stored row back: client roles '
        'cannot select feedback_reports (#607)', () async {
      final httpClient = _RecordingHttpClient();

      await _serviceWith(httpClient).submitFeedback(
        productId: 'p1',
        type: 'other',
        message: '',
      );

      final prefer = httpClient.requests.single.headers['Prefer'] ?? '';
      expect(prefer, isNot(contains('return=representation')));
    });

    test('submitFeedback rejects a pre-#509 label before any request',
        () async {
      final httpClient = _RecordingHttpClient();

      await expectLater(
        _serviceWith(httpClient).submitFeedback(
          productId: 'p1',
          type: 'allergen_missing',
          message: '',
        ),
        throwsArgumentError,
      );
      expect(httpClient.requests, isEmpty);
    });

    test('submitFeedback surfaces a PostgREST error to the caller', () async {
      final httpClient = _RecordingHttpClient(
        status: 409,
        body: '{"code":"23503","message":"insert or update on table '
            '\\"feedback_reports\\" violates foreign key constraint",'
            '"details":null,"hint":null}',
      );

      await expectLater(
        _serviceWith(httpClient).submitFeedback(
          productId: 'gone',
          type: 'other',
          message: '',
        ),
        throwsA(isA<PostgrestException>()
            .having((e) => e.code, 'code', '23503')),
      );
    });
  });
}
