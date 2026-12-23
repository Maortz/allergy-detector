// Issue #582: a product report's picked image goes to the private
// `report-images` bucket, in the signed-in user's folder, before the
// feedback_reports row (with its image_path) is inserted.
import 'dart:convert';
import 'dart:typed_data';

import 'package:app/services/feedback_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Answers Storage uploads with [uploadStatus] and PostgREST inserts with 201,
/// recording every request in order.
class _RecordingHttpClient extends http.BaseClient {
  _RecordingHttpClient({this.uploadStatus = 200});

  final int uploadStatus;
  final List<http.BaseRequest> requests = [];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    requests.add(request);
    final isUpload = request.url.path.startsWith('/storage/v1/');
    final status = isUpload ? uploadStatus : 201;
    final body = isUpload
        ? (status < 300
            ? '{"Key":"${request.url.path}","Id":"obj-1"}'
            : '{"statusCode":"403","error":"Unauthorized",'
                '"message":"new row violates row-level security policy"}')
        : '';
    return http.StreamedResponse(
      Stream.value(utf8.encode(body)),
      status,
      request: request,
      headers: {'content-type': 'application/json'},
    );
  }
}

FeedbackService _serviceWith(
  _RecordingHttpClient httpClient, {
  String? userId = 'user-1',
}) =>
    FeedbackService(
      SupabaseClient(
        'http://localhost',
        'anon-key',
        httpClient: httpClient,
        authOptions: const AuthClientOptions(autoRefreshToken: false),
      ),
      currentUserId: () => userId,
    );

/// A picked file. On IO `XFile.name` comes from the path (the `name`
/// argument is web-only), so the test passes both.
XFile _image({String name = 'label.jpg', String? mimeType}) => XFile.fromData(
      Uint8List.fromList([1, 2, 3, 4]),
      name: name,
      path: name,
      mimeType: mimeType,
    );

void main() {
  group('FeedbackService report image (#582)', () {
    test('uploads the image to the user folder, then stores its path',
        () async {
      final httpClient = _RecordingHttpClient();

      await _serviceWith(httpClient).submitFeedback(
        productId: 'p1',
        type: 'image_mismatch',
        message: '',
        image: _image(),
      );

      expect(httpClient.requests, hasLength(2));
      final upload = httpClient.requests.first as http.MultipartRequest;
      expect(upload.method, 'POST');
      final match = RegExp(
        r'^/storage/v1/object/report-images/user-1/(\d+\.jpeg)$',
      ).firstMatch(upload.url.path);
      expect(match, isNotNull, reason: upload.url.path);
      expect(upload.headers['x-upsert'], 'false');
      expect(upload.files.single.contentType.mimeType, 'image/jpeg');

      final insert = httpClient.requests.last as http.Request;
      expect(insert.url.path, endsWith('/rest/v1/feedback_reports'));
      expect(jsonDecode(insert.body), {
        'product_id': 'p1',
        'type': 'image_mismatch',
        'message': '',
        'image_path': 'user-1/${match!.group(1)}',
      });
    });

    test('takes the content type from mimeType when the name has no extension '
        '(web)', () async {
      final httpClient = _RecordingHttpClient();

      await _serviceWith(httpClient).submitFeedback(
        productId: 'p1',
        type: 'other',
        message: '',
        image: _image(name: 'blob', mimeType: 'image/png'),
      );

      final upload = httpClient.requests.first as http.MultipartRequest;
      expect(upload.url.path, endsWith('.png'));
      expect(upload.files.single.contentType.mimeType, 'image/png');
    });

    test('a failed upload fails the submit and inserts no row', () async {
      final httpClient = _RecordingHttpClient(uploadStatus: 403);

      await expectLater(
        _serviceWith(httpClient).submitFeedback(
          productId: 'p1',
          type: 'other',
          message: '',
          image: _image(),
        ),
        throwsA(isA<StorageException>()),
      );
      expect(httpClient.requests, hasLength(1));
    });

    test('without a signed-in user the submit fails before any request',
        () async {
      final httpClient = _RecordingHttpClient();

      await expectLater(
        _serviceWith(httpClient, userId: null).submitFeedback(
          productId: 'p1',
          type: 'other',
          message: '',
          image: _image(),
        ),
        throwsStateError,
      );
      expect(httpClient.requests, isEmpty);
    });

    test('a non-image file fails before any request', () async {
      final httpClient = _RecordingHttpClient();

      await expectLater(
        _serviceWith(httpClient).submitFeedback(
          productId: 'p1',
          type: 'other',
          message: '',
          image: _image(name: 'notes.pdf', mimeType: 'application/pdf'),
        ),
        throwsArgumentError,
      );
      expect(httpClient.requests, isEmpty);
    });

    test('without an image only the row is inserted, with no image_path',
        () async {
      final httpClient = _RecordingHttpClient();

      await _serviceWith(httpClient).submitFeedback(
        productId: 'p1',
        type: 'other',
        message: 'x',
      );

      final insert = httpClient.requests.single as http.Request;
      expect(jsonDecode(insert.body), isNot(contains('image_path')));
    });
  });
}
