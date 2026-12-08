import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// An issue captured by [RecordingGitHubBackend].
@immutable
class RecordedIssue {
  const RecordedIssue({
    required this.uri,
    required this.title,
    required this.body,
  });

  final Uri uri;
  final String title;
  final String body;
}

/// E2E-only fake (issue #430): an in-memory GitHub Issues API.
///
/// Reached in the app solely via `selectAppServices()` under
/// `--dart-define=E2E=true`. The real `GitHubIssueService` posts to the
/// [http.Client] from [createClient], which records the request instead of
/// sending it, so no request ever reaches `api.github.com`.
class RecordingGitHubBackend {
  static const int firstIssueNumber = 9001;

  final List<RecordedIssue> _issues = [];

  /// Every issue "created" so far, in order.
  List<RecordedIssue> get issues => List.unmodifiable(_issues);

  /// A fresh client that records each POST and answers `201 Created`.
  http.Client createClient() {
    return MockClient((request) async {
      final json = jsonDecode(request.body) as Map<String, dynamic>;
      _issues.add(
        RecordedIssue(
          uri: request.url,
          title: json['title'] as String,
          body: json['body'] as String,
        ),
      );
      final n = firstIssueNumber + _issues.length - 1;
      return http.Response(
        jsonEncode({
          'number': n,
          'html_url': 'https://example.invalid/e2e/issues/$n',
        }),
        201,
        request: request,
      );
    });
  }
}
