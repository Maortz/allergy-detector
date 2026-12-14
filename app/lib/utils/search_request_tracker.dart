/// Numbers search list requests and remembers the last requested query.
///
/// Exists because of #512: the search field's controller also notifies on
/// selection-only changes (the caret placed on first focus), and responses can
/// arrive out of order. A caller starts a request only when [isNewQuery] says
/// the query changed, and applies a response only while its id [isLatest], so
/// a slow older response never replaces newer results.
class SearchRequestTracker {
  int _latestId = 0;
  String? _lastQuery;

  /// Query of the latest [begin], or `null` before the first one.
  String? get lastQuery => _lastQuery;

  /// Id of the latest [begin], or `0` before the first one. Reading it does
  /// not start a request.
  int get latestId => _latestId;

  /// Whether [query] differs from [lastQuery]. Compares the exact string;
  /// callers trim first.
  bool isNewQuery(String query) => query != _lastQuery;

  /// Records [query] as [lastQuery] and returns the next request id. Ids start
  /// at 1 and strictly increase.
  int begin(String query) {
    _lastQuery = query;
    return ++_latestId;
  }

  /// Whether [id] belongs to the latest request.
  bool isLatest(int id) => id == _latestId;
}
