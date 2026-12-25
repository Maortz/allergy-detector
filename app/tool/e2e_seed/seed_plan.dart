// The E2E seed plan (#428): fixture rows, ordered seed steps and the
// PostgREST requests they become.
//
// Pure: no I/O. Only `dart:convert` and the import-free fixture data, so the
// CLI runs on the plain Dart VM and every decision here is unit tested
// (`test/tool/e2e_seed_plan_test.dart`).
//
// Idempotency strategy (every run restores the exact manifest):
// 1. Scope query: select the ids of every product in the fixture scope, i.e.
//    in the reserved UUID range OR with a reserved-prefix barcode. The latter
//    catches products an E2E run created with E2eBarcodes.unknown.
// 2. Purge: delete feedback_reports for those products first (that FK has no
//    ON DELETE CASCADE), then the products themselves (product_allergens,
//    pending_reviews, favorites and reviews cascade), then any pending review
//    left in the fixture UUID range.
// 3. Write: upsert brands, delete stale fixture-range brands, insert products,
//    product_allergens and pending_reviews. Every timestamp is fixed.
//
// Brands are upserted (updated in place) rather than purged because a
// non-fixture product (e.g. one an add-product E2E run created) may reference
// a fixture brand, and products.brand_id has no cascade. Products are purged
// because all their child rows cascade except feedback_reports, which step 2
// clears first.

import 'dart:convert';

import '../../integration_test/support/fixtures/e2e_fixture_data.dart';

abstract final class SeedTables {
  static const brands = 'brands';
  static const products = 'products';
  static const productAllergens = 'product_allergens';
  static const pendingReviews = 'pending_reviews';
  static const feedbackReports = 'feedback_reports';
  static const profiles = 'profiles';
}

/// One HTTP request to PostgREST, without credentials (the sender adds them).
final class PostgrestRequest {
  const PostgrestRequest({
    required this.method,
    required this.uri,
    this.headers = const {},
    this.body,
  });

  final String method;
  final Uri uri;
  final Map<String, String> headers;
  final String? body;
}

/// One step of the seed, against one table.
sealed class SeedStep {
  const SeedStep(this.table);

  final String table;

  /// A one-line human description for logs and `--dry-run`.
  String describe();

  PostgrestRequest toRequest(Uri restUrl);

  Uri _uri(Uri restUrl, Map<String, String> query) => restUrl.replace(
        path: '${restUrl.path}/$table',
        queryParameters: query.isEmpty ? null : query,
      );
}

/// `GET /<table>?<filters>`: reads ids.
final class SelectIds extends SeedStep {
  const SelectIds(super.table, this.filters);

  final Map<String, String> filters;

  @override
  String describe() => 'SELECT $table ids in the fixture scope';

  @override
  PostgrestRequest toRequest(Uri restUrl) =>
      PostgrestRequest(method: 'GET', uri: _uri(restUrl, filters));
}

/// `DELETE /<table>?<filters>`. Never constructed without a scoped filter.
final class DeleteRows extends SeedStep {
  const DeleteRows(super.table, this.filters);

  final Map<String, String> filters;

  @override
  String describe() {
    for (final v in filters.values) {
      if (v.startsWith('in.(') && v.endsWith(')')) {
        final n = v.substring(4, v.length - 1).split(',').length;
        return 'DELETE $table ($n ids)';
      }
    }
    final stale = filters.values.any((v) => v.contains('.not.in.('));
    return stale
        ? 'DELETE $table (stale rows in the fixture id range)'
        : 'DELETE $table (fixture id range)';
  }

  @override
  PostgrestRequest toRequest(Uri restUrl) => PostgrestRequest(
        method: 'DELETE',
        uri: _uri(restUrl, filters),
        headers: const {'Prefer': 'return=minimal'},
      );
}

/// `POST /<table>` with a JSON array body.
final class InsertRows extends SeedStep {
  const InsertRows(super.table, this.rows);

  final List<Map<String, Object?>> rows;

  @override
  String describe() => 'INSERT $table (${rows.length} rows)';

  @override
  PostgrestRequest toRequest(Uri restUrl) => PostgrestRequest(
        method: 'POST',
        uri: _uri(restUrl, const {}),
        headers: const {'Prefer': 'return=minimal'},
        body: jsonEncode(rows),
      );
}

/// `POST /<table>?on_conflict=<column>` merging duplicates.
final class UpsertRows extends SeedStep {
  const UpsertRows(super.table, this.rows, {this.onConflict = 'id'});

  final List<Map<String, Object?>> rows;
  final String onConflict;

  @override
  String describe() => 'UPSERT $table (${rows.length} rows)';

  @override
  PostgrestRequest toRequest(Uri restUrl) => PostgrestRequest(
        method: 'POST',
        uri: _uri(restUrl, {'on_conflict': onConflict}),
        headers: const {'Prefer': 'resolution=merge-duplicates,return=minimal'},
        body: jsonEncode(rows),
      );
}

/// `PATCH /<table>?<filters>` returning the updated rows.
final class PatchRows extends SeedStep {
  const PatchRows(super.table, this.filters, this.values);

  final Map<String, String> filters;
  final Map<String, Object?> values;

  @override
  String describe() {
    final where = filters.entries.map((e) => '${e.key}=${e.value}').join('&');
    return 'PATCH $table $where';
  }

  @override
  PostgrestRequest toRequest(Uri restUrl) => PostgrestRequest(
        method: 'PATCH',
        uri: _uri(restUrl, filters),
        headers: const {'Prefer': 'return=representation'},
        body: jsonEncode(values),
      );
}

Map<String, Object?> brandRow(FixtureBrand b) => {
      'id': b.id,
      'name_he': b.nameHe,
      'name_en': b.nameEn,
      'trust_score': b.trustScore,
      'logo_url': null,
      'external_source_id': null,
      'created_at': E2eTimestamps.catalog,
    };

Map<String, Object?> productRow(FixtureProduct p) => {
      'id': p.id,
      'name_he': p.nameHe,
      'barcode': p.barcode,
      'brand_id': p.brandId,
      'category': p.category,
      'ingredients': p.ingredients,
      'is_kosher': p.isKosher,
      'image_url': p.imageUrl,
      'external_source_id': null,
      'last_synced_at': null,
      'is_archived': false,
      'verified': p.verified,
      // status / checked_at follow verified (#645): verified == (status == 'checked').
      'status': p.verified ? 'checked' : 'unchecked',
      'checked_at': p.verified ? E2eTimestamps.catalog : null,
      'created_at': E2eTimestamps.catalog,
    };

List<Map<String, Object?>> productAllergenRows(FixtureProduct p) => [
      for (final l in p.allergens)
        {
          'product_id': p.id,
          'allergen_id': l.allergenId,
          'severity': l.severity.wire,
        },
    ];

Map<String, Object?> pendingReviewRow(FixturePendingReview r) => {
      'id': r.id,
      'product_id': r.productId,
      'contributor_id': r.contributorId,
      'allergen_reports': [
        for (final rep in r.reports)
          {'allergen_id': rep.allergenId, 'status': rep.status.wire},
      ],
      'contributor_note': r.contributorNote,
      'status': r.status.wire,
      'rejection_reason': r.rejectionReason,
      'reviewer_id': r.reviewerId,
      'created_at': r.createdAt,
      'reviewed_at': r.reviewedAt,
    };

/// A PostgREST condition list for [column] inside the fixture UUID range.
String fixtureRange(String column) =>
    '$column.gte.${E2eIds.rangeLow},$column.lte.${E2eIds.rangeHigh}';

/// Selects the ids of every product in the fixture scope: the reserved UUID
/// range or a reserved-prefix barcode.
SelectIds fixtureProductScopeQuery() => SelectIds(SeedTables.products, {
      'select': 'id',
      'or': '(barcode.like.${E2eBarcodes.reservedPrefix}*,'
          'and(${fixtureRange('id')}))',
    });

/// Deletes [productIds] (and their non-cascading feedback reports), then any
/// pending review in the fixture UUID range.
List<SeedStep> purgeSteps(List<String> productIds) {
  final ids = [...productIds]..sort();
  final inList = 'in.(${ids.join(',')})';
  return [
    if (ids.isNotEmpty) ...[
      DeleteRows(SeedTables.feedbackReports, {'product_id': inList}),
      DeleteRows(SeedTables.products, {'id': inList}),
    ],
    DeleteRows(SeedTables.pendingReviews, {'and': '(${fixtureRange('id')})'}),
  ];
}

/// Writes the whole manifest, in foreign-key order.
List<SeedStep> writeSteps() {
  final liveBrandIds = [for (final b in E2eBrands.all) b.id]..sort();
  return [
    UpsertRows(SeedTables.brands, [for (final b in E2eBrands.all) brandRow(b)]),
    DeleteRows(SeedTables.brands, {
      'and': '(${fixtureRange('id')},id.not.in.(${liveBrandIds.join(',')}))',
    }),
    InsertRows(
      SeedTables.products,
      [for (final p in E2eProducts.all) productRow(p)],
    ),
    InsertRows(
      SeedTables.productAllergens,
      [for (final p in E2eProducts.all) ...productAllergenRows(p)],
    ),
    InsertRows(
      SeedTables.pendingReviews,
      [for (final r in E2ePendingReviews.all) pendingReviewRow(r)],
    ),
  ];
}

/// Sets `profiles.is_admin` for [uid] (already validated as a UUID).
PatchRows adminStep(String uid, {required bool isAdmin}) => PatchRows(
      SeedTables.profiles,
      {'id': 'eq.$uid'},
      {'is_admin': isAdmin},
    );
