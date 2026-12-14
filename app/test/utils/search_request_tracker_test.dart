import 'package:app/utils/search_request_tracker.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('SearchRequestTracker (#512)', () {
    test('starts with no request', () {
      final tracker = SearchRequestTracker();
      expect(tracker.lastQuery, isNull);
      expect(tracker.latestId, 0);
      expect(tracker.isNewQuery(''), isTrue);
    });

    test('begin returns strictly increasing ids; only the newest is latest',
        () {
      final tracker = SearchRequestTracker();
      final first = tracker.begin('');
      final second = tracker.begin('abc');

      expect(second, greaterThan(first));
      expect(tracker.latestId, second);
      expect(tracker.isLatest(first), isFalse);
      expect(tracker.isLatest(second), isTrue);
    });

    test('begin records the query as lastQuery', () {
      final tracker = SearchRequestTracker()..begin('abc');
      expect(tracker.lastQuery, 'abc');
      expect(tracker.isNewQuery('abc'), isFalse);
      expect(tracker.isNewQuery(''), isTrue);
      expect(tracker.isNewQuery('abcd'), isTrue);
    });

    test('isNewQuery compares the exact string it is given', () {
      // Callers trim first; the tracker itself does not normalise.
      final tracker = SearchRequestTracker()..begin('abc');
      expect(tracker.isNewQuery('abc '), isTrue);
    });

    test('reading latestId does not start a request', () {
      final tracker = SearchRequestTracker();
      final id = tracker.begin('abc');
      expect(tracker.latestId, id);
      expect(tracker.latestId, id);
      expect(tracker.isLatest(id), isTrue);
    });
  });
}
