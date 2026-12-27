// Issue #582: a product report's picked image goes to the private
// `report-images` bucket, in the signed-in user's folder, before the
// feedback_reports row (with its image_path) is inserted. Review of #606: the
// content type comes from the bytes, and the uploaded bytes carry no EXIF.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:app/services/auth_service.dart';
import 'package:app/services/feedback_service.dart';
import 'package:app/services/report_image_bytes.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../helpers/held_sign_up_client.dart';

/// Answers Storage uploads with [uploadStatus] and PostgREST inserts with 201,
/// recording every request, and its body bytes, in order.
class _RecordingHttpClient extends http.BaseClient {
  _RecordingHttpClient({this.uploadStatus = 200});

  final int uploadStatus;
  final List<http.BaseRequest> requests = [];
  final List<Uint8List> bodies = [];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    requests.add(request);
    bodies.add(await request.finalize().toBytes());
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
      ensureSession: () async {},
    );

/// Marker bytes standing in for the photo's pixel data.
const _pixels = [0x12, 0x34, 0x56, 0x78];

/// A minimal JPEG (frame header and one scan); with [gps], an APP1 EXIF
/// segment carrying a location.
Uint8List _jpegBytes({bool gps = false}) {
  final exif = [...'Exif'.codeUnits, 0, 0, ...'MM'.codeUnits, 0, 42,
    0, 0, 0, 8, 0, 0, 0, 0, 0, 0, ...'GPS 32.08N 34.78E'.codeUnits];
  return Uint8List.fromList([
    0xFF, 0xD8, //
    if (gps) ...[0xFF, 0xE1, 0, exif.length + 2, ...exif],
    0xFF, 0xC0, 0, 11, 8, 0, 1, 0, 1, 1, 1, 0x11, 0, // SOF0, 1x1
    0xFF, 0xDA, 0, 8, 1, 1, 0, 0, 63, 0, ..._pixels, 0xFF, 0xD9,
  ]);
}

/// A real 1x1 RGB PNG: IHDR, IDAT, IEND with valid CRCs.
final _pngBytes = Uint8List.fromList([
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, //
  0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01,
  0x00, 0x00, 0x00, 0x01, 0x08, 0x02, 0x00, 0x00, 0x00, 0x90, 0x77, 0x53,
  0xDE, 0x00, 0x00, 0x00, 0x0C, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63,
  0xE0, 0x3A, 0x21, 0x07, 0x00, 0x01, 0xD0, 0x00, 0xF1, 0x24, 0x5C, 0x91,
  0xF4, 0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60,
  0x82,
]);

/// A picked file. On IO `XFile.name` comes from the path (the `name`
/// argument is web-only), so the test passes both.
XFile _image({
  String name = 'label.jpg',
  String? mimeType,
  Uint8List? bytes,
}) =>
    XFile.fromData(
      bytes ?? _jpegBytes(),
      name: name,
      path: name,
      mimeType: mimeType,
    );

bool _contains(List<int> haystack, List<int> needle) {
  outer:
  for (var i = 0; i + needle.length <= haystack.length; i++) {
    for (var j = 0; j < needle.length; j++) {
      if (haystack[i + j] != needle[j]) continue outer;
    }
    return true;
  }
  return false;
}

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

    test('takes the content type and extension from the bytes, not the name '
        '(Android keeps `scaled_x.gif` for a pick re-encoded to JPEG)',
        () async {
      final httpClient = _RecordingHttpClient();

      await _serviceWith(httpClient).submitFeedback(
        productId: 'p1',
        type: 'other',
        message: '',
        image: _image(name: 'scaled_label.gif'),
      );

      final upload = httpClient.requests.first as http.MultipartRequest;
      expect(upload.url.path, endsWith('.jpeg'));
      expect(upload.files.single.contentType.mimeType, 'image/jpeg');
    });

    test('ignores a wrong mimeType and a name without an extension (web)',
        () async {
      final httpClient = _RecordingHttpClient();

      await _serviceWith(httpClient).submitFeedback(
        productId: 'p1',
        type: 'other',
        message: '',
        image: _image(name: 'blob', mimeType: 'image/heic', bytes: _pngBytes),
      );

      final upload = httpClient.requests.first as http.MultipartRequest;
      expect(upload.url.path, endsWith('.png'));
      expect(upload.files.single.contentType.mimeType, 'image/png');
    });

    test('uploads the bytes without their EXIF location', () async {
      final httpClient = _RecordingHttpClient();
      final original = _jpegBytes(gps: true);
      expect(_contains(original, 'GPS'.codeUnits), isTrue);

      await _serviceWith(httpClient).submitFeedback(
        productId: 'p1',
        type: 'other',
        message: '',
        image: _image(bytes: original),
      );

      final body = httpClient.bodies.first;
      expect(_contains(body, 'GPS'.codeUnits), isFalse);
      expect(_contains(body, 'Exif'.codeUnits), isFalse);
      expect(_contains(body, _pixels), isTrue);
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

    for (final (label, bytes) in [
      ('a GIF', Uint8List.fromList('GIF89a\x01\x00\x01\x00'.codeUnits)),
      ('a PDF', Uint8List.fromList('%PDF-1.7\n'.codeUnits)),
      (
        'an AVIF',
        Uint8List.fromList([
          0, 0, 0, 20, ...'ftyp'.codeUnits, ...'avif'.codeUnits, 0, 0, 0, 0,
          ...'mif1'.codeUnits,
        ]),
      ),
    ]) {
      test('$label fails as unsupported before any request, whatever its name',
          () async {
        final httpClient = _RecordingHttpClient();

        await expectLater(
          _serviceWith(httpClient).submitFeedback(
            productId: 'p1',
            type: 'other',
            message: '',
            image: _image(name: 'label.jpg', mimeType: 'image/jpeg', bytes: bytes),
          ),
          throwsA(isA<UnsupportedReportImageException>()),
        );
        expect(httpClient.requests, isEmpty);
      });
    }

    test('an image report sent during the guest sign-in waits for it and '
        'uploads to the new guest folder (#702)', () async {
      final recording = _RecordingHttpClient();
      final stub = HeldSignUpClient(other: recording.send);
      final client = heldSignUpSupabase(stub);
      unawaited(AuthService(client).bootstrapSession()); // the start-up sign-in

      final submit = FeedbackService(client).submitFeedback(
        productId: 'p1',
        type: 'image_mismatch',
        message: '',
        image: _image(),
      );
      await pumpEventQueue();
      expect(recording.requests, isEmpty);
      expect(stub.signUps, 1);

      stub.release();
      await submit;

      expect(stub.signUps, 1);
      final upload = recording.requests.first;
      expect(
        upload.url.path,
        matches(
          RegExp(r'^/storage/v1/object/report-images/anon-user-1/\d+\.jpeg$'),
        ),
      );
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
