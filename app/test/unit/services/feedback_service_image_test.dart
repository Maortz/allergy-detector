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

import '../../helpers/anonymous_signup_response.dart';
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

/// The guest whose account the daily clean-up deleted (#710).
const _deletedGuestId = 'deleted-guest';

/// A simulated Supabase server for a guest whose account was deleted: it
/// refuses every token renewal with `refresh_token_not_found`, answers the
/// anonymous sign-up with the `anon-user-1` guest (or HTTP 500 while
/// [failNextSignUps] > 0), Storage uploads with 200 and PostgREST inserts
/// with 201. Records every request in order, and each insert's JSON body.
class _RefusingServer extends http.BaseClient {
  final List<http.BaseRequest> requests = [];
  final List<Map<String, dynamic>> insertBodies = [];
  int signUps = 0;
  int failNextSignUps = 0;

  List<http.BaseRequest> get uploads => [
        for (final r in requests)
          if (r.url.path.startsWith('/storage/v1/')) r,
      ];

  List<http.BaseRequest> get inserts => [
        for (final r in requests)
          if (r.url.path.startsWith('/rest/v1/')) r,
      ];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    requests.add(request);
    final body = await request.finalize().toBytes();
    final path = request.url.path;
    if (path.startsWith('/rest/v1/')) {
      insertBodies.add(jsonDecode(utf8.decode(body)) as Map<String, dynamic>);
    }
    if (path == '/auth/v1/token') {
      return _json(
        request,
        400,
        '{"code":"refresh_token_not_found",'
        '"message":"Invalid Refresh Token: Refresh Token Not Found"}',
      );
    }
    if (request.method == 'POST' && path == anonymousSignUpPath) {
      signUps++;
      if (failNextSignUps > 0) {
        failNextSignUps--;
        return _json(request, 500, '{"msg":"down"}');
      }
      return anonymousSignUpResponse(request);
    }
    if (path.startsWith('/storage/v1/')) {
      return _json(request, 200, '{"Key":"$path","Id":"obj-1"}');
    }
    return _json(request, 201, '');
  }

  http.StreamedResponse _json(
    http.BaseRequest request,
    int status,
    String body,
  ) =>
      http.StreamedResponse(
        Stream.value(utf8.encode(body)),
        status,
        request: request,
        headers: const {
          'content-type': 'application/json',
          'x-supabase-api-version': '2024-01-01',
        },
      );
}

/// The saved sign-in of [_deletedGuestId], with an access token that expired
/// an hour ago. Unsigned: gotrue only decodes the JWT payload.
String _savedGuestSessionJson() {
  final exp = DateTime.now()
          .subtract(const Duration(hours: 1))
          .millisecondsSinceEpoch ~/
      1000;
  String b64(Map<String, Object> json) =>
      base64Url.encode(utf8.encode(jsonEncode(json))).replaceAll('=', '');
  final accessToken = [
    b64({'alg': 'HS256', 'typ': 'JWT'}),
    b64({
      'sub': _deletedGuestId,
      'role': 'authenticated',
      'is_anonymous': true,
      'exp': exp,
    }),
    'signature',
  ].join('.');
  return jsonEncode({
    'access_token': accessToken,
    'token_type': 'bearer',
    'expires_in': 3600,
    'refresh_token': 'deleted-guest-refresh',
    'user': {
      'id': _deletedGuestId,
      'aud': 'authenticated',
      'role': 'authenticated',
      'app_metadata': <String, Object>{},
      'user_metadata': <String, Object>{},
      'created_at': '2026-12-24T00:00:00Z',
      'is_anonymous': true,
    },
  });
}

/// A client that starts with the saved, expired sign-in of [_deletedGuestId],
/// as `supabase_flutter` sets it up from local storage at start-up.
Future<SupabaseClient> _clientWithSavedSession(_RefusingServer server) async {
  final client = SupabaseClient(
    'http://localhost',
    'anon-key',
    httpClient: server,
    // `true` is required: with `false` gotrue drops an expired session
    // locally instead of asking the server to renew it.
    authOptions: const AuthClientOptions(autoRefreshToken: true),
  );
  addTearDown(client.dispose);
  await client.auth.setInitialSession(_savedGuestSessionJson());
  expect(client.auth.currentUser?.id, _deletedGuestId);
  return client;
}

/// The start-up renewal of the saved sign-in, which the server refuses.
Future<void> _refuseRenewal(SupabaseClient client) async {
  await expectLater(
    client.auth.recoverSession(_savedGuestSessionJson()),
    throwsA(
      isA<AuthApiException>().having(
        (e) => e.code,
        'code',
        'refresh_token_not_found',
      ),
    ),
  );
  expect(client.auth.currentSession, isNull);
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

  group('FeedbackService report image after the server refused the saved '
      'sign-in (#710)', () {
    final imagePath = RegExp(
      r'^/storage/v1/object/report-images/anon-user-1/\d+\.jpeg$',
    );

    test('a report without a photo is sent; reports with a photo sign in one '
        'new guest and upload into its folder', () async {
      final server = _RefusingServer();
      final client = await _clientWithSavedSession(server);
      await _refuseRenewal(client);
      final service = FeedbackService(client);

      await service.submitFeedback(
        productId: 'p1',
        type: 'other',
        message: 'x',
      );
      expect(server.signUps, 0);
      expect(server.inserts, hasLength(1));

      for (var i = 0; i < 2; i++) {
        await service.submitFeedback(
          productId: 'p1',
          type: 'image_mismatch',
          message: '',
          image: _image(),
        );
      }

      expect(server.signUps, 1);
      expect(server.uploads, hasLength(2));
      for (final upload in server.uploads) {
        expect(upload.url.path, matches(imagePath));
      }
      expect(server.insertBodies, hasLength(3));
      expect(server.insertBodies.first, isNot(contains('image_path')));
      for (final row in server.insertBodies.skip(1)) {
        expect(row['image_path'], startsWith('anon-user-1/'));
      }
    });

    test('when the new guest sign-in fails too, nothing is sent and the next '
        'try succeeds without a restart', () async {
      final server = _RefusingServer()..failNextSignUps = 1;
      final client = await _clientWithSavedSession(server);
      await _refuseRenewal(client);
      final service = FeedbackService(client);
      Future<void> send() => service.submitFeedback(
            productId: 'p1',
            type: 'image_mismatch',
            message: 'חסר אלרגן',
            image: _image(),
          );

      await expectLater(send(), throwsA(isA<AuthException>()));
      expect(server.uploads, isEmpty);
      expect(server.inserts, isEmpty);

      await send();

      expect(server.signUps, 2);
      expect(server.uploads.single.url.path, matches(imagePath));
      expect(server.inserts, hasLength(1));
    });

    test('a photo report sent while the refused renewal is on its way never '
        'uploads into the deleted guest folder, and the next try succeeds',
        () async {
      final server = _RefusingServer();
      final client = await _clientWithSavedSession(server);
      final service = FeedbackService(client);
      Future<void> send() => service.submitFeedback(
            productId: 'p1',
            type: 'image_mismatch',
            message: '',
            image: _image(),
          );

      // The refused renewal fails this first try. The form shows its error
      // toast and keeps the report for the retry (see feedback_test.dart).
      await expectLater(send(), throwsA(isA<AuthException>()));
      await send();

      expect(server.uploads, isNotEmpty);
      for (final upload in server.uploads) {
        expect(upload.url.path, matches(imagePath));
        expect(upload.url.path, isNot(contains(_deletedGuestId)));
      }
      expect(client.auth.currentUser?.id, 'anon-user-1');
    });
  });
}
