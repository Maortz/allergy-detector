import 'dart:async';

import 'package:app/services/feedback_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _FakeSupabaseClient extends Fake implements SupabaseClient {}

/// A [FeedbackService] that records each submit instead of inserting a
/// `feedback_reports` row (#509). A non-null [error] fails the submit; a
/// non-null [pending] holds it open until completed.
class RecordingFeedbackService extends FeedbackService {
  RecordingFeedbackService() : super(_FakeSupabaseClient());

  final calls = <({String productId, String type, String message})>[];

  /// The image passed with each call in [calls], in the same order (#582).
  final images = <XFile?>[];
  Object? error;
  Completer<void>? pending;

  @override
  Future<void> submitFeedback({
    required String productId,
    required String type,
    required String message,
    XFile? image,
  }) async {
    calls.add((productId: productId, type: type, message: message));
    images.add(image);
    final failure = error;
    if (failure != null) throw failure;
    await pending?.future;
  }
}
