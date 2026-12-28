// Issue #648: a product photo is sniffed and stripped of its metadata, then
// uploaded into the account's random folder of the public `product-photos`
// bucket. The folder comes from the product_photo_folder RPC, never from the
// user id (#645).
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:app/services/auth_service.dart';
import 'package:app/services/product_photo_service.dart';
import 'package:app/services/report_image_bytes.dart';
import 'package:app/services/save_timeouts.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _folder = '1b4e28ba-2fa1-41d2-883f-0016d3cca427';
const _folderRpcPath = '/rest/v1/rpc/product_photo_folder';

/// Answers the folder RPC with [_folder] and Storage uploads with
/// [uploadStatus], recording every request, and its body bytes, in order.
class _RecordingHttpClient extends http.BaseClient {
  _RecordingHttpClient({
    this.uploadStatus = 200,
    this.hangFolder = false,
    this.hangUpload = false,
  });

  final int uploadStatus;
  final bool hangFolder;
  final bool hangUpload;
  final List<http.BaseRequest> requests = [];
  final List<Uint8List> bodies = [];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    requests.add(request);
    bodies.add(await request.finalize().toBytes());
    final path = request.url.path;
    if ((hangFolder && path == _folderRpcPath) ||
        (hangUpload && path.startsWith('/storage/v1/'))) {
      return Completer<http.StreamedResponse>().future;
    }
    if (path == _folderRpcPath) {
      return _respond(request, 200, jsonEncode(_folder));
    }
    final isUpload = path.startsWith('/storage/v1/');
    final status = isUpload ? uploadStatus : 201;
    final body = isUpload
        ? (status < 300
            ? '{"Key":"${request.url.path}","Id":"obj-1"}'
            : '{"statusCode":"403","error":"Unauthorized",'
                '"message":"new row violates row-level security policy"}')
        : '';
    return _respond(request, status, body);
  }

  http.StreamedResponse _respond(
    http.BaseRequest request,
    int status,
    String body,
  ) =>
      http.StreamedResponse(
        Stream.value(utf8.encode(body)),
        status,
        request: request,
        headers: {'content-type': 'application/json'},
      );
}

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
  String name = 'front.jpg',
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

SupabaseClient _clientWith(_RecordingHttpClient httpClient) => SupabaseClient(
      'http://localhost',
      'anon-key',
      httpClient: httpClient,
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );

String _uploadType(http.BaseRequest request) =>
    (request as http.MultipartRequest).files.single.contentType.mimeType;

void main() {
  group('ProductPhotoService.upload (#648)', () {
    late _RecordingHttpClient c;
    late ProductPhotoService service;

    setUp(() {
      c = _RecordingHttpClient();
      service = ProductPhotoService(_clientWith(c), ensureSession: () async {});
    });

    test('asks for the folder, then uploads to <folder>/<micros>.<ext> with '
        'the sniffed type', () async {
      final path = await service.upload(_image(name: 'front.jpg'));

      expect(path, matches(RegExp('^$_folder/\\d+\\.jpeg\$')));
      expect([for (final r in c.requests) r.url.path], [
        _folderRpcPath,
        '/storage/v1/object/product-photos/$path',
      ]);
      expect(c.requests.last.method, 'POST');
      expect(c.requests.last.headers['x-upsert'], 'false');
      expect(_uploadType(c.requests.last), 'image/jpeg');
    });

    test('uploads the bytes without their EXIF location', () async {
      final original = _jpegBytes(gps: true);
      expect(_contains(original, 'GPS'.codeUnits), isTrue);

      await service.upload(_image(bytes: original));

      final body = c.bodies.last;
      expect(_contains(body, 'GPS'.codeUnits), isFalse);
      expect(_contains(body, 'Exif'.codeUnits), isFalse);
      expect(_contains(body, _pixels), isTrue);
    });

    test('takes type and extension from the bytes, not the name (web blob)',
        () async {
      final path = await service.upload(
        _image(name: 'blob', mimeType: 'image/heic', bytes: _pngBytes),
      );

      expect(path, endsWith('.png'));
      expect(_uploadType(c.requests.last), 'image/png');
    });

    test('an unsupported file fails before any request', () async {
      await expectLater(
        service.upload(
          _image(bytes: Uint8List.fromList(utf8.encode('not an image'))),
        ),
        throwsA(isA<UnsupportedReportImageException>()),
      );
      expect(c.requests, isEmpty);
    });

    test('a damaged image fails as unsupported before any request', () async {
      final damaged = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x02]);
      expect(sniffReportImageFormat(damaged), ReportImageFormat.jpeg);

      await expectLater(
        service.upload(_image(bytes: damaged)),
        throwsA(isA<UnsupportedReportImageException>()),
      );
      expect(c.requests, isEmpty);
    });

    test('without a session it fails before any request', () async {
      final noSession = ProductPhotoService(
        _clientWith(c),
        ensureSession: () async =>
            throw const AuthSessionException('offline'),
      );

      await expectLater(
        noSession.upload(_image()),
        throwsA(isA<AuthSessionException>()),
      );
      expect(c.requests, isEmpty);
    });

    test('a refused upload throws (daily cap / size limit)', () async {
      final refusing = _RecordingHttpClient(uploadStatus: 403);

      await expectLater(
        ProductPhotoService(_clientWith(refusing), ensureSession: () async {})
            .upload(_image()),
        throwsA(isA<StorageException>()),
      );
    });

    test('the bucket is product-photos', () {
      expect(ProductPhotoService.bucket, 'product-photos');
    });
  });

  group('ProductPhotoService time limits (#703)', () {
    const fast = SaveTimeouts(
      request: Duration(milliseconds: 50),
      slowUploadBytesPerSecond: 1 << 30,
    );

    test('a folder RPC that never answers fails with a TimeoutException',
        () async {
      final hanging = _RecordingHttpClient(hangFolder: true);
      await expectLater(
        ProductPhotoService(_clientWith(hanging),
                ensureSession: () async {}, timeouts: fast)
            .upload(_image()),
        throwsA(isA<TimeoutException>()),
      );
      expect([for (final r in hanging.requests) r.url.path], [_folderRpcPath]);
    });

    test('an upload that never answers fails with a TimeoutException',
        () async {
      final hanging = _RecordingHttpClient(hangUpload: true);
      await expectLater(
        ProductPhotoService(_clientWith(hanging),
                ensureSession: () async {}, timeouts: fast)
            .upload(_image()),
        throwsA(isA<TimeoutException>()),
      );
      expect(hanging.requests, hasLength(2));
    });
  });
}
