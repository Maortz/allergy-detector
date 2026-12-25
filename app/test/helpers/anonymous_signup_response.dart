import 'dart:convert';

import 'package:http/http.dart' as http;

/// The path gotrue posts the anonymous sign-up to.
const anonymousSignUpPath = '/auth/v1/signup';

/// The anonymous sign-up answer for a fake PostgREST `http.Client`.
/// `ProductService.addProduct` awaits `AuthService.ensureSession()` first
/// (PR #623), which signs in anonymously when the client has no session.
http.StreamedResponse anonymousSignUpResponse(http.BaseRequest request) {
  final exp =
      DateTime.now().add(const Duration(hours: 1)).millisecondsSinceEpoch ~/
          1000;
  String b64(Map<String, Object> json) =>
      base64Url.encode(utf8.encode(jsonEncode(json))).replaceAll('=', '');
  // An unsigned JWT for an anonymous user; gotrue only decodes its payload.
  final accessToken = [
    b64({'alg': 'HS256', 'typ': 'JWT'}),
    b64({
      'sub': 'anon-user-1',
      'role': 'authenticated',
      'is_anonymous': true,
      'exp': exp,
    }),
    'signature',
  ].join('.');
  return http.StreamedResponse(
    Stream.value(utf8.encode(jsonEncode({
      'access_token': accessToken,
      'token_type': 'bearer',
      'expires_in': 3600,
      'refresh_token': 'refresh-token',
      'user': {
        'id': 'anon-user-1',
        'aud': 'authenticated',
        'role': 'authenticated',
        'app_metadata': <String, Object>{},
        'user_metadata': <String, Object>{},
        'created_at': '2026-12-24T00:00:00Z',
        'is_anonymous': true,
      },
    }))),
    200,
    request: request,
    headers: {'content-type': 'application/json'},
  );
}
