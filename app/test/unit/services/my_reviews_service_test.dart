// Issue #650: MyReviewsService reads the caller's own revisions and votes
// through the my_contributions() / my_votes() server functions, never
// pending_reviews, and does not call them without a session (anon has no
// EXECUTE on them).
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:app/models/user_contribution.dart';
import 'package:app/services/my_reviews_service.dart';

/// Captures every PostgREST request issued by the service and returns a
/// canned response, so the tests assert on the real RPC call (path, verb)
/// without a live Supabase.
class _RecordingHttpClient extends http.BaseClient {
  _RecordingHttpClient(
    this._bodyForRequest, {
    this.statusForRequest,
    this.headersForRequest,
  });

  /// Returns the JSON body string a request should resolve to.
  final String Function(http.BaseRequest request) _bodyForRequest;

  /// Optional per-request HTTP status override (defaults to 200). Lets a test
  /// simulate a server-side failure for a specific table/verb.
  final int Function(http.BaseRequest request)? statusForRequest;

  /// Optional per-request response-header override. Used to attach the
  /// `content-range` header PostgREST returns for `count=exact` queries (the
  /// count is parsed from `*/N`), which the client reads instead of the body.
  final Map<String, String> Function(http.BaseRequest request)?
      headersForRequest;

  final List<http.Request> requests = [];

  http.Request get lastRequest => requests.last;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final typed = request as http.Request;
    requests.add(typed);
    final body = _bodyForRequest(request);
    return http.StreamedResponse(
      Stream.value(utf8.encode(body)),
      statusForRequest?.call(request) ?? 200,
      request: request,
      headers: {
        'content-type': 'application/json',
        ...?headersForRequest?.call(request),
      },
    );
  }
}

SupabaseClient _client(_RecordingHttpClient recorder) => SupabaseClient(
      'http://localhost',
      'anon-key',
      httpClient: recorder,
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );

void main() {
  test('fetchContributions calls the my_contributions RPC and maps the rows',
      () async {
    final recorder = _RecordingHttpClient((_) => jsonEncode([
          {
            'revision_id': 'r1',
            'product_id': 'p1',
            'kind': 'create',
            'state': 'pending',
            'created_at': '2026-06-14T09:00:00Z',
            'product_name_he': 'לחם',
            'brand_name_he': null,
            'image_url': null,
            'has_barcode': true,
            'has_label_photo': false,
            'trusted_confirmations': 0,
          }
        ]));
    final service =
        MyReviewsService(_client(recorder), currentUserId: () => 'u1');
    final result = await service.fetchContributions();
    expect(recorder.lastRequest.method, 'POST');
    expect(recorder.lastRequest.url.path,
        endsWith('/rest/v1/rpc/my_contributions'));
    expect(result.single.id, 'r1');
    expect(result.single.missingLabelHe, 'חסר: תמונת תווית, 2 אישורים');
  });

  test('fetchMyReviews calls the my_votes RPC and maps the rows', () async {
    final recorder = _RecordingHttpClient((_) => jsonEncode([
          {
            'vote_id': 'v1',
            'revision_id': 'r9',
            'product_id': 'p9',
            'kind': 'create',
            'revision_state': 'pending',
            'vote': 'confirm',
            'reason': null,
            'voted_at': '2026-06-14T09:00:00Z',
            'product_name_he': 'חומוס',
            'brand_name_he': 'צבר',
            'image_url': null,
          }
        ]));
    final service =
        MyReviewsService(_client(recorder), currentUserId: () => 'u1');
    final result = await service.fetchMyReviews();
    expect(recorder.lastRequest.method, 'POST');
    expect(recorder.lastRequest.url.path, endsWith('/rest/v1/rpc/my_votes'));
    expect(result.single.id, 'v1');
    expect(result.single.vote, ReviewVote.confirm);
    expect(result.single.productName, 'חומוס');
  });

  test('without a session neither RPC is called and the lists are empty',
      () async {
    final recorder = _RecordingHttpClient((_) => '[]');
    final service =
        MyReviewsService(_client(recorder), currentUserId: () => null);
    expect(await service.fetchContributions(), isEmpty);
    expect(await service.fetchMyReviews(), isEmpty);
    expect(recorder.requests, isEmpty);
  });

  test('nothing reads pending_reviews', () async {
    final recorder = _RecordingHttpClient((_) => '[]');
    final service =
        MyReviewsService(_client(recorder), currentUserId: () => 'u1');
    await service.fetchContributions();
    await service.fetchMyReviews();
    expect(recorder.requests.map((r) => r.url.path),
        everyElement(isNot(contains('pending_reviews'))));
  });
}
