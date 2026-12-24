import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/product.dart';
import '../services/feedback_service.dart';
import 'feedback_screen.dart';

/// The product report form (report-issue.md) for [product], wired to
/// [FeedbackService] so a submit stores one `feedback_reports` row (#509).
///
/// [FeedbackScreen] awaits the submit: it shows the success screen only after
/// the row is stored, and on an error shows its error toast and stays on the
/// form (§5.5). A picked image is uploaded to the `report-images` bucket and
/// its path stored with the row (§7.3, #582); a failed upload fails the
/// submit the same way.
///
/// [feedbackService] is for tests. When null, a Supabase-backed service is
/// created at submit time, so building the route needs no Supabase.
Route<void> productReportRoute(
  Product product, {
  FeedbackService? feedbackService,
}) {
  return MaterialPageRoute<void>(
    builder: (_) => FeedbackScreen(
      productId: product.id,
      productName: product.nameHe,
      productBarcode: product.barcode,
      productImageUrl: product.imageUrl,
      onSubmit: (type, message, image) =>
          (feedbackService ?? FeedbackService(Supabase.instance.client))
              .submitFeedback(
                productId: product.id,
                type: type,
                message: message,
                image: image,
              ),
    ),
  );
}
