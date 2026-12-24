// Suite D (#435) database access for the product-report cases (FDB-02..04,
// report-issue.md §5.5 / §7.2): reads, FDB-03's positive-control write, and
// FDB-03's row level security check (#607).
//
// `feedback_reports` has row level security (#607): any client may insert a
// report, but only admins may read one. So [SuiteDDb.feedbackRows] reads with
// the service-role harness client ([E2eDb], #434), which bypasses RLS and
// does not go through `E2eBackend.network`. Select explicit columns, never
// `*`: client roles may select only the granted columns (`image_path` is
// withheld, #582). FDB-03's positive-control write still goes through the
// app's own [FeedbackService], the path a user's report takes. Callers compare
// counts before and after (deltas), so a DB that was not reset between runs
// still passes.
import 'package:app/services/feedback_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../harness/e2e_db.dart';

/// Suite D's `feedback_reports` access. Harness code only.
final class SuiteDDb {
  SuiteDDb(this._db);

  final E2eDb _db;

  /// Stores one `other` report for [productId] through the app's own
  /// [FeedbackService]: FDB-03's positive control, which shows that
  /// [feedbackRows] sees a stored row.
  static Future<void> insertControlRow(String productId, String message) =>
      FeedbackService(Supabase.instance.client).submitFeedback(
        productId: productId,
        type: 'other',
        message: message,
      );

  /// The rows of [productId] that the app's own anonymous session can read.
  /// Row level security (#607) leaves a non-admin session none.
  static Future<List<Map<String, dynamic>>> rowsVisibleToApp(
    String productId,
  ) async {
    final rows = await Supabase.instance.client
        .from('feedback_reports')
        .select('id')
        .eq('product_id', productId);
    return List<Map<String, dynamic>>.from(rows);
  }

  /// The `feedback_reports` rows for [productId] (`product_id, type, message`),
  /// read with the service-role client.
  Future<List<Map<String, dynamic>>> feedbackRows(String productId) async {
    final rows = await _db.client
        .from('feedback_reports')
        .select('product_id, type, message')
        .eq('product_id', productId);
    return List<Map<String, dynamic>>.from(rows);
  }
}
