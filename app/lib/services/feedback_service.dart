import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/feedback_type.dart';

/// Stores product reports in `feedback_reports` (report-issue.md §5.5, #509).
class FeedbackService {
  final SupabaseClient _client;

  FeedbackService(this._client);

  /// Inserts one `feedback_reports` row.
  ///
  /// [type] must be a [FeedbackType.key]; any other string throws
  /// [ArgumentError] before a request is made. Supabase errors are rethrown,
  /// so the report form shows its error toast and stays open.
  Future<void> submitFeedback({
    required String productId,
    required String type,
    required String message,
  }) async {
    final storedType = FeedbackType.fromKey(type);
    await _client.from('feedback_reports').insert({
      'product_id': productId,
      'type': storedType.key,
      'message': message,
    });
  }
}
