import 'dart:async';

import 'package:app/services/feedback_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _FakeSupabaseClient extends Fake implements SupabaseClient {}

/// A [FeedbackService] that records each submit instead of inserting a
/// `feedback_reports` row (#509). A non-null [error] fails the submit; a
/// non-null [pending] holds it open until completed.
class RecordingFeedbackService extends FeedbackService {
  RecordingFeedbackService() : super(_FakeSupabaseClient());

  final calls = <({String productId, String type, String message})>[];
  Object? error;
  Completer<void>? pending;

  @override
  Future<void> submitFeedback({
    required String productId,
    required String type,
    required String message,
  }) async {
    calls.add((productId: productId, type: type, message: message));
    final failure = error;
    if (failure != null) throw failure;
    await pending?.future;
  }
}
