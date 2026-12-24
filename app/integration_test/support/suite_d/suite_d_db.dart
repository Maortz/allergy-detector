// Suite D (#435) database access for the product-report cases (FDB-02..04,
// report-issue.md §5.5 / §7.2): reads, and FDB-03's positive-control write.
//
// Reads go through `Supabase.instance.client`: the app's own anonymous
// session, which talks through `E2eBackend.network` to the local stack. On
// master `feedback_reports` has no row level security (`supabase/schema.sql`),
// so the anon role can read it. If RLS is added, switch to #508's harness DB
// client. Client roles may select only the granted columns (`image_path` is
// withheld, #582), so never `select('*')` here. Callers compare counts before and after (deltas), so a DB that was
// not reset between runs still passes.
import 'package:app/services/feedback_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

abstract final class SuiteDDb {
  /// Stores one `other` report for [productId] through the app's own
  /// [FeedbackService]: FDB-03's positive control, which shows that
  /// [feedbackRows] sees a stored row.
  static Future<void> insertControlRow(String productId, String message) =>
      FeedbackService(Supabase.instance.client).submitFeedback(
        productId: productId,
        type: 'other',
        message: message,
      );

  /// The `feedback_reports` rows for [productId] (`product_id, type, message`).
  static Future<List<Map<String, dynamic>>> feedbackRows(
    String productId,
  ) async {
    final rows = await Supabase.instance.client
        .from('feedback_reports')
        .select('product_id, type, message')
        .eq('product_id', productId);
    return List<Map<String, dynamic>>.from(rows);
  }
}
