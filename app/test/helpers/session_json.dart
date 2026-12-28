import 'dart:convert';

/// A gotrue session JSON for [userId] whose unsigned access token expires
/// [expiresIn] from now (negative: already expired). gotrue only decodes the
/// JWT payload, so the signature is a placeholder. Used as a saved session
/// (`setInitialSession`) and as a `/auth/v1/token` answer (#710, #738).
String sessionJson({
  required String userId,
  required Duration expiresIn,
  bool anonymous = true,
  String? email,
  String refreshToken = 'saved-refresh',
}) {
  final exp = DateTime.now().add(expiresIn).millisecondsSinceEpoch ~/ 1000;
  String b64(Map<String, Object> json) =>
      base64Url.encode(utf8.encode(jsonEncode(json))).replaceAll('=', '');
  final accessToken = [
    b64({'alg': 'HS256', 'typ': 'JWT'}),
    b64({
      'sub': userId,
      'role': 'authenticated',
      'is_anonymous': anonymous,
      'exp': exp,
      'email': ?email,
    }),
    'signature',
  ].join('.');
  return jsonEncode({
    'access_token': accessToken,
    'token_type': 'bearer',
    'expires_in': 3600,
    'refresh_token': refreshToken,
    'user': {
      'id': userId,
      'aud': 'authenticated',
      'role': 'authenticated',
      'app_metadata': <String, Object>{},
      'user_metadata': <String, Object>{},
      'created_at': '2026-12-24T00:00:00Z',
      'is_anonymous': anonymous,
      'email': ?email,
    },
  });
}
