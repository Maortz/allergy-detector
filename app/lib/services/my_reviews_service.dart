import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/user_contribution.dart';

/// Reads the current user's own product revisions and votes (#650) through
/// the `my_contributions()` and `my_votes()` server functions, which return
/// only the caller's rows (clients cannot read `proposer_id`, so the filter
/// runs on the server) and no user ids.
///
/// Backs `ContributionHistoryScreen` (the user's own submissions and
/// corrections) and `MyReviewsScreen` (the user's votes on other people's
/// revisions).
///
/// Both functions are granted to `authenticated` only: a guest without a
/// session yet (before [AuthService.ensureSession]) would get a 42501, so the
/// service returns an empty list instead of calling them.
///
/// Not a singleton — instantiated inline in screens with an injected
/// [SupabaseClient], matching the other services in `lib/services/`.
class MyReviewsService {
  final SupabaseClient _client;
  final String? Function() _currentUserId;

  /// [currentUserId] is a test seam; it defaults to the client's session user.
  MyReviewsService(this._client, {String? Function()? currentUserId})
      : _currentUserId =
            currentUserId ?? (() => _client.auth.currentUser?.id);

  /// Fetches the user's votes on other people's revisions, newest first.
  ///
  /// Returns an empty list when there is no session yet.
  Future<List<MyReview>> fetchMyReviews() async {
    final rows = await _rpcRows('my_votes');
    return rows.map(MyReview.fromJson).toList(growable: false);
  }

  /// Fetches the user's own revisions (new products and corrections), newest
  /// first. Returns an empty list when there is no session yet.
  Future<List<ProductContribution>> fetchContributions() async {
    final rows = await _rpcRows('my_contributions');
    return rows.map(ProductContribution.fromJson).toList(growable: false);
  }

  Future<List<Map<String, dynamic>>> _rpcRows(String function) async {
    if (_currentUserId() == null) return const [];
    final rows = await _client.rpc(function) as List<dynamic>;
    return rows.cast<Map<String, dynamic>>();
  }
}
