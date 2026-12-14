// Suite D (#435) database reads for the product-report cases (FDB-02..04,
// report-issue.md §5.5 / §7.2).
//
// Reads go through `Supabase.instance.client`: the app's own anonymous
// session, which talks through `E2eBackend.network` to the local stack. On
// master `feedback_reports` has no row level security (`supabase/schema.sql`),
// so the anon role can read it. If RLS is added, switch to #508's harness DB
// client. Callers compare counts before and after (deltas), so a DB that was
// not reset between runs still passes.
import 'package:supabase_flutter/supabase_flutter.dart';

abstract final class SuiteDDb {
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
