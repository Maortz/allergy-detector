# Issue #509: Store Product Reports in `feedback_reports` with the Spec `feedback_type` Keys (Implementation Plan)

> **For agentic workers:** execute this plan inline, task by task, with superpowers:executing-plans. Do NOT spawn sub-agents. Steps use checkbox (`- [ ]`) syntax for tracking. Run ONE shell command per tool call: no `&&`, no `;`, no `cd`. Use `git -C <repo>` and `env -C <repo>/app ...`. `<repo>` is the worktree root (the `.claude/worktrees/issue-509` worktree inside the main checkout); substitute the real path only when you run a command, never in committed or published text. Flutter is `$HOME/development/flutter/bin/flutter` (3.47.7, Linux).

**Goal:** A product report ("דווח על טעות") writes one `feedback_reports` row through `FeedbackService`. The success screen shows only after the row is stored, and a failed insert shows the error toast and keeps the form (report-issue.md §1, §5.5). The Postgres `feedback_type` enum carries the spec keys `allergens_wrong`, `ingredients_wrong`, `image_mismatch`, `other` (§6.3, §7.2). E2E cases FDB-02 and FDB-04 are unskipped.

**Architecture:**
- New `FeedbackType` enum (`app/lib/models/feedback_type.dart`) is the single Dart source of the four keys. `FeedbackScreen` chips and `FeedbackService` use it.
- New `productReportRoute(product, {feedbackService})` (`app/lib/screens/product_report_route.dart`) builds the `FeedbackScreen` route with `onSubmit` wired to `FeedbackService.submitFeedback`. The real service is created at submit time (`FeedbackService(Supabase.instance.client)`), so building the route needs no Supabase. All three report entry points use it: `ProductDetailsScreen._buildReportRow` (the issue's site, with a test-injectable `feedbackService` constructor parameter, same pattern as `productService` on `SearchScreenContent` / `AddProductWizard`), the search result card's report button (`search_screen.dart`), and the add-product duplicate-barcode toast action (`add_product_screen.dart`). All three had the same no-op `onSubmit`.
- `FeedbackScreen._submit` already awaits `onSubmit`, catches errors, shows `AppToast.error(context, 'שגיאה בשליחת המשוב. נסה שנית.')` and stays on the form (`app/lib/screens/feedback_screen.dart` lines 96-121). No change to that flow is needed. The thrown Supabase error simply has to reach it, and `FeedbackService` rethrows.
- DB: new migration `supabase/migrations/20261221000000_replace_feedback_type_values.sql` rebuilds the enum (Postgres cannot drop enum labels): create `feedback_type_new`, `ALTER COLUMN ... TYPE ... USING CASE` mapping, drop the old type, rename. It is one idempotent `DO` block, so it is atomic. `supabase/schema.sql` declares the new labels. A new offline test (`app/test/tool/feedback_type_schema_test.dart`) keeps schema.sql, the migration and `FeedbackType` in step.

**Tech Stack:** Flutter 3.47.7 / Dart, `supabase_flutter` 2.18.5 (postgrest 2.9.2), `flutter_test`, hand-written fakes (repo convention: `extends FeedbackService` + `Fake implements SupabaseClient`, as in `admin_brands_screen_test.dart`; a recording `http.BaseClient` under a real `SupabaseClient`, as in `test/unit/services/brand_service_test.dart`). No mockito codegen, so **no `build_runner` run is needed**.

**Spec:** GitHub issue #509 and its last comment (maintainer decision 2026-12-21). `docs/superpowers/specs/2026-05-19-stitch-screens/report-issue.md` §1, §5.5, §6.3, §6.4, §7.2, §7.3.

**Mapping (maintainer decision on #509):**

| Old label | New label |
|---|---|
| `allergen_missing` | `allergens_wrong` |
| `allergen_wrong` | `allergens_wrong` |
| `product_info_wrong` | `ingredients_wrong` |
| `other` | `other` |
| anything unmapped | `other` |

## Global Constraints

- Branch `agent/issue-509-store-feedback-reports` already exists in the worktree and is checked out (tracks `origin/master`). Its first commit is this plan. Do not switch branches in the main checkout.
- **Database rules (strict):** do NOT touch the hosted Supabase project. Do NOT start, reset or query the local Supabase stack. Do NOT run `scripts/e2e/run.sh`, `just e2e*` or `scripts/e2e/check-schema-parity.sh` (it needs the running `supabase_db_*` container). The migration is written as a file only. The PR body says that the maintainer must apply the migration to the hosted DB after merge, and that E2E was skipped (FDB-02/FDB-04 are unskipped but were not run).
- Do NOT edit files changed by open PRs #575, #577, #578, #579: in particular `main_container.dart`, `settings_screen.dart`, `ai_feedback_screen.dart`, `help_center_screen.dart`, `onboarding_screen.dart`, `community_screen.dart`, `brand_app_bar.dart`, any `app/test/goldens/support/*`, any golden image. In `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` change only row 18 (Report Issue).
- No golden image changes. The planning dry run applied this exact change and the golden files `report_issue`, `report_success`, `product_details`, `add_product` and `active_search` all passed unchanged (61 tests). **Never run `--update-goldens`.** If a golden fails, stop and investigate.
- RTL only: no LTR test variants. Hebrew UI strings are unchanged.
- Business logic stays out of widgets: key validation lives in `FeedbackType` / `FeedbackService`. The route helper only wires the callback.
- Every commit message ends with exactly this one trailer line, and has no other `Co-Authored-By` line: `Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>`
- Never merge, approve, force-push or push to master. Never write a bare `@name` in GitHub text (put such things in backticks).
- Committed and published text uses `<repo>` and `$HOME/...`, never an absolute home path.

## Review Focus

1. **Migration correctness and safety.** One `DO` block: atomic, idempotent (no-op when `image_mismatch` already exists), drops the column default before the type change and restores `'other'` after it, and fails (rolling back) on any unexpected dependency on the old type, because `drop type` has no `cascade`. The mapping in the `CASE` matches the table above.
2. **Success only after a stored row.** `productReportRoute` returns the `submitFeedback` future, so `FeedbackScreen` awaits the insert before `pushReplacement`. The widget test holds the insert open with a `Completer` and checks that the form stays up until it completes.
3. **Error path.** A thrown insert error reaches `FeedbackScreen._submit`'s `catch`, so the toast shows, the form stays, and a retry works (mirrors FDB-04).
4. **No Supabase at build time.** Widget tests that only open the form (`add_product_duplicate_barcode_test.dart`, the new "needs no Supabase" case) must not touch `Supabase.instance`. The service is resolved inside `onSubmit`.
5. **Image not stored.** `feedback_reports` has no image column and there is no Storage path. The picked image is dropped, as before. This is documented in code and in the PR body as a follow-up (§7.3), not silently lost.

---

### Task 1: `FeedbackType` model (TDD)

**Files:**
- Create: `app/test/unit/models/feedback_type_test.dart`
- Create: `app/lib/models/feedback_type.dart`

**Interfaces:**
- Produces: `enum FeedbackType { allergensWrong, ingredientsWrong, imageMismatch, other }` with `String key` and `static FeedbackType fromKey(String key)` (throws `ArgumentError`). Used by Tasks 2, 3, 4.

- [ ] **Step 1: Write the failing test** `app/test/unit/models/feedback_type_test.dart`:

```dart
import 'package:app/models/feedback_type.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('FeedbackType (#509)', () {
    test('keys are the report-issue.md §6.3 keys, in spec order', () {
      expect(
        [for (final type in FeedbackType.values) type.key],
        ['allergens_wrong', 'ingredients_wrong', 'image_mismatch', 'other'],
      );
    });

    test('fromKey returns the type stored as that key', () {
      for (final type in FeedbackType.values) {
        expect(FeedbackType.fromKey(type.key), type);
      }
    });

    test('fromKey rejects the pre-#509 labels and unknown keys', () {
      for (final key in [
        'allergen_missing',
        'allergen_wrong',
        'product_info_wrong',
        '',
      ]) {
        expect(() => FeedbackType.fromKey(key), throwsArgumentError,
            reason: key);
      }
    });
  });
}
```

- [ ] **Step 2: Run it and confirm it fails** (the import does not resolve):
`env -C <repo>/app $HOME/development/flutter/bin/flutter test test/unit/models/feedback_type_test.dart`

- [ ] **Step 3: Implement** `app/lib/models/feedback_type.dart`:

```dart
/// Issue type of a product report (report-issue.md §6.3, issue #509).
///
/// Each [key] is a label of the `feedback_type` Postgres enum in
/// `supabase/schema.sql`; `test/tool/feedback_type_schema_test.dart` keeps the
/// two in step. Order follows the spec table.
enum FeedbackType {
  allergensWrong('allergens_wrong'),
  ingredientsWrong('ingredients_wrong'),
  imageMismatch('image_mismatch'),
  other('other');

  const FeedbackType(this.key);

  /// The value stored in `feedback_reports.type`.
  final String key;

  /// The type stored as [key]. Throws [ArgumentError] for any other string,
  /// including the pre-#509 labels (`allergen_missing`, `allergen_wrong`,
  /// `product_info_wrong`).
  static FeedbackType fromKey(String key) {
    for (final type in values) {
      if (type.key == key) return type;
    }
    throw ArgumentError.value(key, 'key', 'not a feedback_type label');
  }
}
```

- [ ] **Step 4: Run the test and confirm 3 pass:**
`env -C <repo>/app $HOME/development/flutter/bin/flutter test test/unit/models/feedback_type_test.dart`

- [ ] **Step 5: Commit** (one command per call):
`git -C <repo> add app/lib/models/feedback_type.dart app/test/unit/models/feedback_type_test.dart`
`git -C <repo> commit -m "feat(report): FeedbackType enum with the report-issue §6.3 keys (#509)" -m "Single Dart source of the four product-report issue-type keys (allergens_wrong, ingredients_wrong, image_mismatch, other); fromKey rejects the pre-#509 labels." -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"`

---

### Task 2: Replace the `feedback_type` enum labels (schema.sql + migration, TDD with an offline test)

**Files:**
- Create: `app/test/tool/feedback_type_schema_test.dart`
- Create: `supabase/migrations/20261221000000_replace_feedback_type_values.sql`
- Modify: `supabase/schema.sql:3` (the `create type feedback_type` line only)

**Interfaces:**
- Consumes: `FeedbackType` (Task 1).
- Produces: nothing used by later tasks. The migration file name is quoted in schema.sql, the test and the PR body.

Naming follows the existing `supabase/migrations/YYYYMMDDHHMMSS_<snake_case>.sql` files (latest on master: `20261218000000_add_brands_admin_columns.sql`). The initial migration `20260101000000_initial_schema.sql` stays untouched (migrations are immutable): `supabase db reset` replays it (old labels) and then this migration converts them.

- [ ] **Step 1: Write the failing test** `app/test/tool/feedback_type_schema_test.dart`:

```dart
import 'dart:io';

import 'package:app/models/feedback_type.dart';
import 'package:flutter_test/flutter_test.dart';

// `flutter test` runs from app/, so the repo's supabase/ is one level up.
const _schemaPath = '../supabase/schema.sql';
const _migrationPath =
    '../supabase/migrations/20261221000000_replace_feedback_type_values.sql';

/// Labels of `create type <name> as enum (...)` in [sql], in declared order.
List<String> _enumLabels(String sql, String name) {
  final body = RegExp(
    'create type (?:public\\.)?$name as enum \\((.*?)\\);',
    dotAll: true,
  ).firstMatch(sql)?.group(1);
  if (body == null) throw StateError('no `create type $name` found');
  return [for (final m in RegExp(r"'(\w+)'").allMatches(body)) m.group(1)!];
}

final _appKeys = [for (final type in FeedbackType.values) type.key];

void main() {
  group('feedback_type labels (#509)', () {
    test('schema.sql declares exactly the FeedbackType keys, in order', () {
      expect(
        _enumLabels(File(_schemaPath).readAsStringSync(), 'feedback_type'),
        _appKeys,
      );
    });

    test('the #509 migration builds the new type from the FeedbackType keys',
        () {
      expect(
        _enumLabels(
            File(_migrationPath).readAsStringSync(), 'feedback_type_new'),
        _appKeys,
      );
    });

    test('the #509 migration converts every old label per the maintainer '
        'mapping and renames the new type into place', () {
      final sql = File(_migrationPath).readAsStringSync();
      const mapping = {
        'allergen_missing': 'allergens_wrong',
        'allergen_wrong': 'allergens_wrong',
        'product_info_wrong': 'ingredients_wrong',
        'other': 'other',
      };
      mapping.forEach((from, to) {
        expect(sql, contains(RegExp("when '$from'\\s+then '$to'")),
            reason: from);
      });
      expect(sql, contains(RegExp(r"else\s+'other'")));
      expect(sql, contains('drop type public.feedback_type;'));
      expect(
        sql,
        contains('alter type public.feedback_type_new rename to feedback_type;'),
      );
      expect(
        sql,
        contains(
            "alter table public.feedback_reports alter column \"type\" set "
            "default 'other';"),
      );
    });

    test("feedback_reports.type keeps the default 'other', a FeedbackType key",
        () {
      expect(_appKeys, contains(FeedbackType.other.key));
      expect(
        File(_schemaPath).readAsStringSync(),
        contains("type feedback_type not null default 'other'"),
      );
    });
  });
}
```

- [ ] **Step 2: Run it and confirm it fails** (schema.sql still has the old labels, and the migration file does not exist):
`env -C <repo>/app $HOME/development/flutter/bin/flutter test test/tool/feedback_type_schema_test.dart`

- [ ] **Step 3: Create the migration** `supabase/migrations/20261221000000_replace_feedback_type_values.sql` with exactly this content:

```sql
-- Issue #509 — replace the `feedback_type` enum labels with the
-- report-issue.md §6.3 issue-type keys the app sends:
-- allergens_wrong, ingredients_wrong, image_mismatch, other.
--
-- Postgres cannot drop an enum label, so the type is rebuilt: create the new
-- type, convert feedback_reports.type to it with an explicit mapping, drop the
-- old type, and rename the new one into place.
--
-- Mapping (maintainer decision on #509, 2026-12-21):
--   allergen_missing   -> allergens_wrong
--   allergen_wrong     -> allergens_wrong
--   product_info_wrong -> ingredients_wrong
--   other              -> other
--   anything unmapped  -> other
--
-- Data-converting and one-way: allergen_missing and allergen_wrong rows both
-- become allergens_wrong.
--
-- One DO block, so the whole conversion is a single statement and commits or
-- rolls back as one unit (also when pasted into the SQL Editor). An unexpected
-- dependency on the old type makes `drop type` fail and rolls everything back.
-- Idempotent: a DB whose feedback_type already has image_mismatch (built from
-- the updated schema.sql, or already migrated) is left unchanged.
do $$
begin
  if exists (
    select 1
    from pg_type t
    join pg_namespace n on n.oid = t.typnamespace
    join pg_enum e on e.enumtypid = t.oid
    where n.nspname = 'public'
      and t.typname = 'feedback_type'
      and e.enumlabel = 'image_mismatch'
  ) then
    raise notice 'feedback_type already has the report-issue.md labels; nothing to do';
    return;
  end if;

  create type public.feedback_type_new as enum (
    'allergens_wrong', 'ingredients_wrong', 'image_mismatch', 'other'
  );

  -- The column default ('other'::feedback_type) depends on the old type.
  alter table public.feedback_reports alter column "type" drop default;

  alter table public.feedback_reports
    alter column "type" type public.feedback_type_new
    using (
      case "type"::text
        when 'allergen_missing' then 'allergens_wrong'
        when 'allergen_wrong' then 'allergens_wrong'
        when 'product_info_wrong' then 'ingredients_wrong'
        when 'other' then 'other'
        else 'other'
      end
    )::public.feedback_type_new;

  drop type public.feedback_type;

  alter type public.feedback_type_new rename to feedback_type;

  alter table public.feedback_reports alter column "type" set default 'other';
end;
$$;

-- PostgREST caches the schema; reload it so the renamed type is picked up.
notify pgrst, 'reload schema';
```

- [ ] **Step 4: Update `supabase/schema.sql`.** Replace line 3:

```sql
create type feedback_type as enum ('allergen_missing', 'allergen_wrong', 'product_info_wrong', 'other');
```

with:

```sql
-- Product-report issue types: the report-issue.md §6.3 keys, mirrored by
-- FeedbackType (app/lib/models/feedback_type.dart).
-- Migration: supabase/migrations/20261221000000_replace_feedback_type_values.sql (issue #509).
create type feedback_type as enum ('allergens_wrong', 'ingredients_wrong', 'image_mismatch', 'other');
```

Leave the `feedback_reports` table (`type feedback_type not null default 'other'`) as it is. No RLS, policy, view, function or index references `feedback_type` (checked with grep over `supabase/`), and `supabase/seed.sql` and `scripts/seed-e2e.dart` insert no `feedback_reports` rows (seed-e2e only deletes them), so neither seed changes.

- [ ] **Step 5: Run the schema tests and confirm all pass** (4 new tests, plus the existing parity parser test, which still finds `type|feedback_type`):
`env -C <repo>/app $HOME/development/flutter/bin/flutter test test/tool/feedback_type_schema_test.dart test/tool/schema_parity_test.dart`

- [ ] **Step 6: Commit:**
`git -C <repo> add supabase/schema.sql supabase/migrations/20261221000000_replace_feedback_type_values.sql app/test/tool/feedback_type_schema_test.dart`
`git -C <repo> commit -m "fix(db): replace feedback_type labels with the report-issue §6.3 keys (#509)" -m "New migration rebuilds the enum (allergens_wrong, ingredients_wrong, image_mismatch, other) in one idempotent DO block and converts existing rows: allergen_missing and allergen_wrong -> allergens_wrong, product_info_wrong -> ingredients_wrong, other and anything unmapped -> other. schema.sql declares the new labels; an offline test keeps schema.sql, the migration and FeedbackType in step." -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"`

---

### Task 3: `FeedbackService` validates the key and surfaces errors (TDD)

**Files:**
- Create: `app/test/unit/services/feedback_service_test.dart`
- Modify: `app/lib/services/feedback_service.dart` (whole file, 19 lines)

**Interfaces:**
- Consumes: `FeedbackType.fromKey` (Task 1).
- Produces: unchanged signature `Future<void> submitFeedback({required String productId, required String type, required String message})`. It now throws `ArgumentError` for a non-`FeedbackType` key before any request. `integration_test/support/suite_d/suite_d_db.dart` passes `'other'` and keeps working unchanged.

- [ ] **Step 1: Write the failing test** `app/test/unit/services/feedback_service_test.dart`:

```dart
import 'dart:convert';

import 'package:app/services/feedback_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

/// Records every PostgREST request and answers each with [status] / [body], so
/// the tests run the real `FeedbackService` insert chain.
class _RecordingHttpClient extends http.BaseClient {
  _RecordingHttpClient({this.status = 201, this.body = ''});

  final int status;
  final String body;
  final List<http.Request> requests = [];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    requests.add(request as http.Request);
    return http.StreamedResponse(
      Stream.value(utf8.encode(body)),
      status,
      request: request,
      headers: {'content-type': 'application/json'},
    );
  }
}

FeedbackService _serviceWith(_RecordingHttpClient httpClient) =>
    FeedbackService(
      SupabaseClient(
        'http://localhost',
        'anon-key',
        httpClient: httpClient,
        authOptions: const AuthClientOptions(autoRefreshToken: false),
      ),
    );

void main() {
  group('FeedbackService (#509)', () {
    test('submitFeedback inserts one feedback_reports row with the spec key',
        () async {
      final httpClient = _RecordingHttpClient();

      await _serviceWith(httpClient).submitFeedback(
        productId: 'p1',
        type: 'ingredients_wrong',
        message: 'חסר רכיב',
      );

      final request = httpClient.requests.single;
      expect(request.method, 'POST');
      expect(request.url.path, endsWith('/rest/v1/feedback_reports'));
      expect(jsonDecode(request.body), {
        'product_id': 'p1',
        'type': 'ingredients_wrong',
        'message': 'חסר רכיב',
      });
    });

    test('submitFeedback rejects a pre-#509 label before any request',
        () async {
      final httpClient = _RecordingHttpClient();

      await expectLater(
        _serviceWith(httpClient).submitFeedback(
          productId: 'p1',
          type: 'allergen_missing',
          message: '',
        ),
        throwsArgumentError,
      );
      expect(httpClient.requests, isEmpty);
    });

    test('submitFeedback surfaces a PostgREST error to the caller', () async {
      final httpClient = _RecordingHttpClient(
        status: 409,
        body: '{"code":"23503","message":"insert or update on table '
            '\\"feedback_reports\\" violates foreign key constraint",'
            '"details":null,"hint":null}',
      );

      await expectLater(
        _serviceWith(httpClient).submitFeedback(
          productId: 'gone',
          type: 'other',
          message: '',
        ),
        throwsA(isA<PostgrestException>()
            .having((e) => e.code, 'code', '23503')),
      );
    });
  });
}
```

- [ ] **Step 2: Run it and confirm the "rejects a pre-#509 label" test fails** (the current service sends any string). The other two pass already:
`env -C <repo>/app $HOME/development/flutter/bin/flutter test test/unit/services/feedback_service_test.dart`

- [ ] **Step 3: Replace `app/lib/services/feedback_service.dart`** with:

```dart
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/feedback_type.dart';

/// Stores product reports in `feedback_reports` (report-issue.md §5.5, #509).
class FeedbackService {
  final SupabaseClient _client;

  FeedbackService(this._client);

  /// Inserts one `feedback_reports` row.
  ///
  /// [type] must be a [FeedbackType.key]; any other string throws
  /// [ArgumentError] before a request is made. Supabase errors are rethrown,
  /// so the report form shows its error toast and stays open.
  Future<void> submitFeedback({
    required String productId,
    required String type,
    required String message,
  }) async {
    final storedType = FeedbackType.fromKey(type);
    await _client.from('feedback_reports').insert({
      'product_id': productId,
      'type': storedType.key,
      'message': message,
    });
  }
}
```

- [ ] **Step 4: Run the test and confirm 3 pass:**
`env -C <repo>/app $HOME/development/flutter/bin/flutter test test/unit/services/feedback_service_test.dart`

- [ ] **Step 5: Commit:**
`git -C <repo> add app/lib/services/feedback_service.dart app/test/unit/services/feedback_service_test.dart`
`git -C <repo> commit -m "fix(feedback): FeedbackService accepts only feedback_type keys (#509)" -m "submitFeedback rejects a key that is not a FeedbackType before any request, and rethrows Supabase errors so the report form can show its error toast." -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"`

---

### Task 4: `FeedbackScreen` chips use `FeedbackType` (refactor, behaviour unchanged)

**Files:**
- Modify: `app/lib/screens/feedback_screen.dart` (imports, `_IssueType`, `_kIssueTypes`, `_selectedType` initialiser)

**Interfaces:**
- Consumes: `FeedbackType` (Task 1).
- Produces: unchanged public API. `onSubmit` still receives the `String` key (spec §6.1). Chip keys, labels, icons and order are unchanged, so no golden changes.

- [ ] **Step 1: Add the import.** After `import '../core/app_keys.dart';` add:

```dart
import '../models/feedback_type.dart';
```

- [ ] **Step 2: Replace `_IssueType` and `_kIssueTypes`** (currently lines 18-47) with:

```dart
class _IssueType {
  final FeedbackType type;
  final String label;
  final IconData icon;

  const _IssueType({
    required this.type,
    required this.label,
    required this.icon,
  });

  /// The chip key passed to `onSubmit` (report-issue.md §6.3).
  String get key => type.key;
}

const _kIssueTypes = [
  _IssueType(
    type: FeedbackType.allergensWrong,
    label: 'אלרגנים שגויים',
    icon: Icons.warning_amber,
  ),
  _IssueType(
    type: FeedbackType.ingredientsWrong,
    label: 'רכיבים לא נכונים',
    icon: Icons.list_alt,
  ),
  _IssueType(
    type: FeedbackType.imageMismatch,
    label: 'תמונה לא תואמת',
    icon: Icons.image_not_supported,
  ),
  _IssueType(type: FeedbackType.other, label: 'אחר', icon: Icons.more_horiz),
];
```

- [ ] **Step 3: Replace the initialiser** `String _selectedType = 'allergens_wrong';` with:

```dart
  String _selectedType = FeedbackType.allergensWrong.key;
```

(Keep the `/// Radio-group state — always one chip selected. Spec §6.2 default.` comment above it.)

- [ ] **Step 4: Run the existing FeedbackScreen tests and confirm all pass** (they check the default `allergens_wrong` and the `ingredients_wrong` chip key):
`env -C <repo>/app $HOME/development/flutter/bin/flutter test test/feedback_test.dart`

- [ ] **Step 5: Commit:**
`git -C <repo> add app/lib/screens/feedback_screen.dart`
`git -C <repo> commit -m "refactor(report): FeedbackScreen chips take their keys from FeedbackType (#509)" -m "No visual or behaviour change: same keys, labels, icons and order." -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"`

---

### Task 5: Wire the product-details report row to `FeedbackService` (TDD)

**Files:**
- Create: `app/test/widgets/screens/product_details_report_test.dart`
- Create: `app/lib/screens/product_report_route.dart`
- Modify: `app/lib/screens/product_details.dart` (imports lines 1-14, constructor lines 26-36, `_buildReportRow` lines 576-602)

**Interfaces:**
- Consumes: `FeedbackService` (Task 3), `FeedbackScreen`, `Product` (`id`, `nameHe`, `barcode`, `imageUrl`).
- Produces: `Route<void> productReportRoute(Product product, {FeedbackService? feedbackService})` (used again in Task 6), and `ProductDetailsScreen({..., FeedbackService? feedbackService})`.

- [ ] **Step 1: Write the failing test** `app/test/widgets/screens/product_details_report_test.dart`:

```dart
// Issue #509: the product-details "דווח על טעות" row stores the report through
// FeedbackService, and the form follows report-issue.md §1 / §5.5: success
// only after a stored row, error toast and stay on the form otherwise.
import 'dart:async';

import 'package:app/screens/feedback_screen.dart';
import 'package:app/screens/product_details.dart';
import 'package:app/services/feedback_service.dart';
import 'package:app/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../helpers/test_fixtures.dart';

class _FakeSupabaseClient extends Fake implements SupabaseClient {}

/// Records each submit. A non-null [error] fails the submit; a non-null
/// [pending] holds it open until completed.
class _RecordingFeedbackService extends FeedbackService {
  _RecordingFeedbackService() : super(_FakeSupabaseClient());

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

const _reportLabel = 'דווח על טעות';
const _submitLabel = 'שלח דיווח לבדיקה';
const _successHeadline = 'הדיווח נשלח בהצלחה!';
const _errorToast = 'שגיאה בשליחת המשוב. נסה שנית.';

Future<void> _openReport(
  WidgetTester tester, {
  FeedbackService? feedbackService,
}) async {
  await tester.pumpWidget(MaterialApp(
    theme: buildAppTheme(),
    home: ProductDetailsScreen(
      product: TestFixtures.sampleProduct,
      userProfile: TestFixtures.sampleProfile,
      feedbackService: feedbackService,
    ),
  ));
  await tester.scrollUntilVisible(find.text(_reportLabel), 200);
  await tester.tap(find.text(_reportLabel));
  await tester.pumpAndSettle();
  expect(find.byType(FeedbackScreen), findsOneWidget);
}

Future<void> _tapSubmit(WidgetTester tester) async {
  await tester.ensureVisible(find.text(_submitLabel));
  await tester.tap(find.text(_submitLabel));
  await tester.pump();
}

void main() {
  setUp(() {
    // The favorite toggle reads SharedPreferences on mount.
    SharedPreferences.setMockInitialValues({});
  });

  group('product details report row (#509)', () {
    testWidgets('opening the form needs no Supabase until submit',
        (tester) async {
      // No service injected and Supabase is not initialised in tests: the
      // route must only resolve the real client when the user submits.
      await _openReport(tester);
      expect(find.text(_successHeadline), findsNothing);
    });

    testWidgets('submit stores one report and shows success only after the '
        'insert completes', (tester) async {
      final service = _RecordingFeedbackService()
        ..pending = Completer<void>();
      await _openReport(tester, feedbackService: service);

      await tester.tap(find.text('רכיבים לא נכונים'));
      await tester.pump();
      await tester.enterText(find.byType(TextField), '  חסר רכיב  ');
      await _tapSubmit(tester);

      expect(service.calls.single, (
        productId: TestFixtures.sampleProduct.id,
        type: 'ingredients_wrong',
        message: 'חסר רכיב',
      ));
      // Insert still in flight: the form stays up (§5.5 step 2).
      expect(find.byType(FeedbackScreen), findsOneWidget);
      expect(find.text(_successHeadline), findsNothing);

      service.pending!.complete();
      await tester.pumpAndSettle();
      expect(find.text(_successHeadline), findsOneWidget);
      expect(find.byType(FeedbackScreen), findsNothing);
    });

    testWidgets('a failed insert shows the error toast and keeps the form; a '
        'retry stores the report', (tester) async {
      final service = _RecordingFeedbackService()
        ..error = Exception('offline');
      await _openReport(tester, feedbackService: service);

      await _tapSubmit(tester);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text(_errorToast), findsOneWidget);
      expect(find.byType(FeedbackScreen), findsOneWidget);
      expect(find.text(_successHeadline), findsNothing);
      // Default chip (§6.2 / §7.7).
      expect(service.calls.single.type, 'allergens_wrong');

      // The floating toast can cover the submit button; dismiss it first.
      ScaffoldMessenger.of(tester.element(find.byType(FeedbackScreen)))
          .hideCurrentSnackBar();
      await tester.pumpAndSettle();
      service.error = null;
      await _tapSubmit(tester);
      await tester.pumpAndSettle();

      expect(service.calls, hasLength(2));
      expect(find.text(_successHeadline), findsOneWidget);
    });
  });
}
```

Do not use `pumpAndSettle` while a submit is in flight: the submit button then shows a `CircularProgressIndicator`, which never settles. The test only settles after the `Completer` completes or the submit has failed.

- [ ] **Step 2: Run it and confirm it fails** (compile error: `ProductDetailsScreen` has no `feedbackService` parameter):
`env -C <repo>/app $HOME/development/flutter/bin/flutter test test/widgets/screens/product_details_report_test.dart`

- [ ] **Step 3: Create `app/lib/screens/product_report_route.dart`:**

```dart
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
/// form (§5.5). The picked image is not stored: `feedback_reports` has no
/// image column and no Storage upload path exists yet (§7.3).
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
      onSubmit: (type, message, _) =>
          (feedbackService ?? FeedbackService(Supabase.instance.client))
              .submitFeedback(
                productId: product.id,
                type: type,
                message: message,
              ),
    ),
  );
}
```

- [ ] **Step 4: Edit `app/lib/screens/product_details.dart`.**

4a. Replace line 2 `import 'feedback_screen.dart';` with:

```dart
import 'product_report_route.dart';
```

4b. After `import '../services/favorites_service.dart';` add:

```dart
import '../services/feedback_service.dart';
```

4c. Replace the field block and constructor:

```dart
  final VoidCallback? onReport;
  final VoidCallback? onDeleted;

  const ProductDetailsScreen({
    super.key,
    required this.product,
    required this.userProfile,
    this.allergenCatalog = const [],
    this.onReport,
    this.onDeleted,
  });
```

with:

```dart
  final VoidCallback? onReport;
  final VoidCallback? onDeleted;

  /// Stores the "דווח על טעות" report. Injected for tests; null uses a
  /// Supabase-backed [FeedbackService] (see `productReportRoute`).
  final FeedbackService? feedbackService;

  const ProductDetailsScreen({
    super.key,
    required this.product,
    required this.userProfile,
    this.allergenCatalog = const [],
    this.onReport,
    this.onDeleted,
    this.feedbackService,
  });
```

4d. In `_buildReportRow`, replace the `onPressed` block:

```dart
          onPressed: () {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (context) => FeedbackScreen(
                  productId: product.id,
                  productName: product.nameHe,
                  productBarcode: product.barcode,
                  productImageUrl: product.imageUrl,
                  onSubmit: (type, message, image) async {},
                ),
              ),
            );
          },
```

with:

```dart
          onPressed: () => Navigator.push(
            context,
            productReportRoute(
              product,
              feedbackService: widget.feedbackService,
            ),
          ),
```

- [ ] **Step 5: Run the new and existing product-details tests and confirm all pass:**
`env -C <repo>/app $HOME/development/flutter/bin/flutter test test/widgets/screens/product_details_report_test.dart test/widgets/screens/product_details_screen_test.dart`

The failing-submit case prints `FeedbackScreen submit failed: Exception: offline` and a stack trace from `debugPrint`. That is expected output, not a failure.

- [ ] **Step 6: Commit:**
`git -C <repo> add app/lib/screens/product_report_route.dart app/lib/screens/product_details.dart app/test/widgets/screens/product_details_report_test.dart`
`git -C <repo> commit -m "fix(report): product details report row stores the report via FeedbackService (#509)" -m "productReportRoute wires FeedbackScreen.onSubmit to FeedbackService.submitFeedback, so the success screen follows a stored feedback_reports row and a failed insert shows the error toast and keeps the form (report-issue §1, §5.5). ProductDetailsScreen takes an optional feedbackService for tests." -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"`

---

### Task 6: Use the wired route at the other two report entry points

**Files:**
- Modify: `app/lib/screens/search_screen.dart` (import line 3, `onReport` callback around lines 427-441)
- Modify: `app/lib/screens/add_product_screen.dart` (import line 29, toast action around lines 417-428)

**Interfaces:**
- Consumes: `productReportRoute` (Task 5).
- Produces: nothing new.

These two sites had the same no-op `onSubmit` (the add-product one even said "No-op onSubmit, mirroring ProductDetailsScreen's report row"). Leaving them would keep showing a success screen for a report that was never stored, against report-issue.md §1.

- [ ] **Step 1: `search_screen.dart` import.** Replace line 3 `import 'feedback_screen.dart';` with:

```dart
import 'product_report_route.dart';
```

- [ ] **Step 2: `search_screen.dart` callback.** Replace:

```dart
                                onReport: () {
                                  Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (context) => FeedbackScreen(
                                        productId: product.id,
                                        productName: product.nameHe,
                                        productBarcode: product.barcode,
                                        productImageUrl: product.imageUrl,
                                        onSubmit: (type, message, image) async {
                                        },
                                      ),
                                    ),
                                  );
                                },
```

with:

```dart
                                onReport: () => Navigator.push(
                                  context,
                                  productReportRoute(product),
                                ),
```

- [ ] **Step 3: `add_product_screen.dart` imports.** Replace:

```dart
import 'feedback_screen.dart';
import 'product_details.dart';
```

with:

```dart
import 'product_details.dart';
import 'product_report_route.dart';
```

- [ ] **Step 4: `add_product_screen.dart` toast action.** Replace:

```dart
        onPressed: () => navigator.push(
          MaterialPageRoute(
            // No-op onSubmit, mirroring ProductDetailsScreen's report row.
            builder: (_) => FeedbackScreen(
              productId: product.id,
              productName: product.nameHe,
              productBarcode: product.barcode,
              productImageUrl: product.imageUrl,
              onSubmit: (type, message, image) async {},
            ),
          ),
        ),
```

with:

```dart
        // Same stored report as ProductDetailsScreen's report row (#509).
        onPressed: () => navigator.push(productReportRoute(product)),
```

- [ ] **Step 5: Analyze, then run the tests that open these forms:**
`env -C <repo>/app $HOME/development/flutter/bin/flutter analyze`
Expected: `No issues found!` (the `feedback_screen.dart` imports are gone, so there is no unused import).
`env -C <repo>/app $HOME/development/flutter/bin/flutter test test/widgets/screens/add_product_duplicate_barcode_test.dart test/search_screen_test.dart test/widgets/widgets/product_card_test.dart`
`add_product_duplicate_barcode_test.dart` "the toast action opens the report form for that product" still finds `FeedbackScreen` with the right `productId`, and it never submits, so Supabase is never touched.

- [ ] **Step 6: Commit:**
`git -C <repo> add app/lib/screens/search_screen.dart app/lib/screens/add_product_screen.dart`
`git -C <repo> commit -m "fix(report): search results and duplicate-barcode toast store reports too (#509)" -m "Both report entry points had the same no-op onSubmit as product details; they now open productReportRoute." -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"`

---

### Task 7: Unskip FDB-02 and FDB-04, update the Suite D doc

**Files:**
- Modify: `app/integration_test/suite_d_test.dart` (lines 356-358, 397-398, 417-419)
- Modify: `docs/testing/e2e-suite-d.md` (lines 50 and 52)

Do NOT run these E2E cases (database rules above). `flutter analyze` covers `integration_test/`.

- [ ] **Step 1: FDB-02.** Replace:

```dart
    // Skipped: spec divergence, see #509.
    _case('FDB-02 submitting an ingredients report shows success and stores '
        'one feedback_reports row', skip: true, (tester) async {
```

with:

```dart
    _case('FDB-02 submitting an ingredients report shows success and stores '
        'one feedback_reports row', (tester) async {
```

- [ ] **Step 2: FDB-03 comment** (the submit is no longer a no-op). Replace:

```dart
      // Positive control: the reader must see a stored row, or the "no row"
      // check below could not fail (the report submit is a no-op, #509).
```

with:

```dart
      // Positive control: the reader must see a stored row, or the "no row"
      // check below could not fail.
```

- [ ] **Step 3: FDB-04.** Replace:

```dart
    // Skipped: spec divergence, see #509.
    _case('FDB-04 with the backend stopped submit shows an error toast, stays '
        'on the form, and a retry succeeds', skip: true, (tester) async {
```

with:

```dart
    _case('FDB-04 with the backend stopped submit shows an error toast, stays '
        'on the form, and a retry succeeds', (tester) async {
```

- [ ] **Step 4: `docs/testing/e2e-suite-d.md`.** On the FDB-02 row (line 50) and the FDB-04 row (line 52), replace the final cell `| skipped → #509 |` with `| run |`. Change nothing else.

- [ ] **Step 5: Analyze (covers `integration_test/`):**
`env -C <repo>/app $HOME/development/flutter/bin/flutter analyze`
Expected: `No issues found!`

- [ ] **Step 6: Commit:**
`git -C <repo> add app/integration_test/suite_d_test.dart docs/testing/e2e-suite-d.md`
`git -C <repo> commit -m "test(e2e): unskip FDB-02 and FDB-04 (#509)" -m "The report submit now stores a feedback_reports row and surfaces insert errors, so the two Suite D cases skipped for #509 run again. Not run in this change (no local stack used)." -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"`

---

### Task 8: Docs that list the `feedback_type` values

**Files:**
- Modify: `docs/admin/moderation-guide.md` (Report Types table, lines 23-29)
- Modify: `docs/superpowers/specs/2026-04-15-allergy-detector-design-assets/er-diagram.md:53`
- Modify: `docs/superpowers/specs/2026-04-15-allergy-detector-design.md:34`

Do not edit the historical plans (`docs/superpowers/plans/2026-04-15-allergy-detector-mvp.md`, `2026-12-14-issue-435-e2e-suite-d.md`) or `report-issue.md` §7.2 (it records the original delta; `index.md` records the resolution in Task 10).

- [ ] **Step 1: `moderation-guide.md`.** Replace:

```markdown
### Report Types
| Type | Hebrew | Action |
|------|--------|--------|
| `allergen_missing` | אלרגן חסר | Add missing allergen to `product_allergens` |
| `allergen_wrong` | אלרגן שגוי | Remove/replace incorrect allergen in `product_allergens` |
| `product_info_wrong` | מידע מוצר שגוי | Update product name, barcode, brand, etc. |
| `other` | אחר | Review manually |
```

with:

```markdown
### Report Types
| Type | Hebrew | Action |
|------|--------|--------|
| `allergens_wrong` | אלרגנים שגויים | Add, remove or replace allergens in `product_allergens` |
| `ingredients_wrong` | רכיבים לא נכונים | Fix the product's `ingredients` (or name, barcode, brand if the report is about them) |
| `image_mismatch` | תמונה לא תואמת | Replace the product's `image_url` |
| `other` | אחר | Review manually |

Reports filed before issue #509 were converted by `supabase/migrations/20261221000000_replace_feedback_type_values.sql`: `allergen_missing` and `allergen_wrong` became `allergens_wrong`, and `product_info_wrong` became `ingredients_wrong`.
```

- [ ] **Step 2: `er-diagram.md` line 53.** Replace:

```markdown
- `FeedbackReport` references `Product` via `product_id` (many reports per product). `type` is a Postgres enum: `allergen_missing`, `allergen_wrong`, `product_info_wrong`, `other`.
```

with:

```markdown
- `FeedbackReport` references `Product` via `product_id` (many reports per product). `type` is a Postgres enum: `allergens_wrong`, `ingredients_wrong`, `image_mismatch`, `other` (the report-issue.md §6.3 keys since #509).
```

- [ ] **Step 3: `2026-04-15-allergy-detector-design.md` line 34.** Replace:

```markdown
- id, product_id (FK), type (enum: allergen_missing | allergen_wrong | product_info_wrong | other), message, submitted_at, resolved
```

with:

```markdown
- id, product_id (FK), type (enum: allergens_wrong | ingredients_wrong | image_mismatch | other, since #509), message, submitted_at, resolved
```

- [ ] **Step 4: Confirm no live code, SQL or doc still uses the old labels:**
`git -C <repo> grep -n -E "allergen_missing|product_info_wrong" -- app scripts supabase docs/admin docs/testing docs/superpowers/specs`
Expected matches only: `supabase/migrations/20260101000000_initial_schema.sql` (immutable), the new migration's mapping, `app/lib/models/feedback_type.dart` and `app/test/...` (the "rejects pre-#509 labels" tests), the moderation guide's conversion note, and `report-issue.md` §7.2 (the original delta text). Anything else gets fixed.

- [ ] **Step 5: Commit:**
`git -C <repo> add docs/admin/moderation-guide.md docs/superpowers/specs/2026-04-15-allergy-detector-design-assets/er-diagram.md docs/superpowers/specs/2026-04-15-allergy-detector-design.md`
`git -C <repo> commit -m "docs: feedback_type values are the report-issue §6.3 keys (#509)" -m "Moderation guide report-type table, ER diagram note and design doc list the new labels; the guide records how older reports were converted." -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"`

---

### Task 9: Full verification (one command per call)

- [ ] `env -C <repo>/app $HOME/development/flutter/bin/flutter pub get`
- [ ] `env -C <repo>/app $HOME/development/flutter/bin/flutter analyze`. Expected: `No issues found!` (master baseline is also clean).
- [ ] `env -C <repo>/app $HOME/development/flutter/bin/flutter test --exclude-tags golden --reporter failures-only`. Expected: ends with `All other tests passed!`. The dry run showed 2320 passed, 14 skipped. The skip count must not grow. Record the final counts for the PR body.
- [ ] `env -C <repo>/app $HOME/development/flutter/bin/flutter test --dart-define=E2E=true --reporter failures-only test/e2e_mode test/unit/e2e test/widgets/e2e_keys_test.dart test/widgets/screens/search_scan_screen_e2e_mode_test.dart` (the CI "Test (E2E mode)" step). The dry run showed 34 passed, 1 skipped.
- [ ] `env -C <repo>/app $HOME/development/flutter/bin/flutter test --tags golden --reporter failures-only test/goldens/report_issue_golden_test.dart test/goldens/report_success_golden_test.dart test/goldens/product_details_golden_test.dart test/goldens/add_product_golden_test.dart test/goldens/active_search_golden_test.dart`. Expected: all pass (61 in the dry run). The `report_issue submit_error` case logs a `SocketException` from its own stub, which is expected. Do NOT pass `--update-goldens`.
- [ ] `env -C <repo>/app $HOME/development/flutter/bin/flutter build web --no-tree-shake-icons`. Expected: `✓ Built build/web`.
- [ ] `git -C <repo> status --porcelain`. Expected: empty (no `.png` and no stray files). The ignored `build/` does not show.
- [ ] `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs`. Expected: no output.

Skipped on purpose, and stated in the PR body: `scripts/e2e/check-schema-parity.sh` (it needs the running `supabase_db_*` container; the offline `test/tool/feedback_type_schema_test.dart` and the existing `test/tool/schema_parity_test.dart` ran instead), and every E2E suite.

---

### Task 10: A6, spec index row 18

**Files:**
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/index.md`, row 18 (Report Issue) only. Open PRs #575/#577/#578/#579 edit other rows (16, 20 and others), never row 18, so no conflict is expected.

- [ ] **Step 1:** In row 18's V-Spec cell, replace this exact text (it occurs once):

```
Public Sans SemiBold 16 pt) in `onSurface`) | ⚠ (V-Art 2026-06-15, #219:
```

with:

```
Public Sans SemiBold 16 pt) in `onSurface`; #509: §1/§5.5 the submit is now real. `productReportRoute` wires `onSubmit` to `FeedbackService`, so the success screen follows a stored `feedback_reports` row and a failed insert shows the error toast and keeps the form. The same route serves the search-result and add-product duplicate-barcode report entry points. §7.2 is closed in the DB: the `feedback_type` enum now holds the §6.3 keys (migration `20261221000000_replace_feedback_type_values.sql`). §7.3 image storage is still open: the picked image is not stored) | ⚠ (V-Art 2026-06-15, #219:
```

Leave the Code / V-Art / art-hash cells unchanged (no visual change).

- [ ] **Step 2: Commit:**
`git -C <repo> add docs/superpowers/specs/2026-05-19-stitch-screens/index.md`
`git -C <repo> commit -m "docs(spec-index): report-issue row records the stored report (#509)" -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"`

---

### Task 11: A7, drift check

- [ ] `git -C <repo> fetch origin`
- [ ] `git -C <repo> log origin/master..HEAD --oneline`. Expected: exactly the plan commit plus the 9 commits of Tasks 1-8 and 10 (10 in total), all with `(#509)` subjects or the plan's `docs(plan): issue #509 ...` subject. Any other commit is foreign: release the claim (Task 13 step 2) and return `STOPPED foreign commits on agent/issue-509-store-feedback-reports`.
- [ ] If `origin/master` moved on and touches the same files, rebase is NOT allowed (no force-push). Push as is, and the PR shows any conflict for the review-response pipeline.

---

### Task 12: A8, verify trailers, push, open the PR

- [ ] `git -C <repo> rev-list --count origin/master..HEAD`. Call the result `k` (expected 10).
- [ ] `git -C <repo> log -<k> --format=%B`. Check that every message ends with exactly `Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>` and has no other `Co-Authored-By` line. If one is wrong, do not rewrite pushed history (nothing is pushed yet, so `git -C <repo> commit --amend` is allowed only for the HEAD commit). For an older commit, stop and report it.
- [ ] `git -C <repo> push -u origin agent/issue-509-store-feedback-reports`
- [ ] Write the PR body to a file in your session scratchpad (outside the repo). Fill the bracketed counts with the real numbers from Task 9:

```markdown
Closes #509

## What changed

- **Report submit is real.** `productReportRoute` (`app/lib/screens/product_report_route.dart`) opens `FeedbackScreen` with `onSubmit` wired to `FeedbackService.submitFeedback`. `FeedbackScreen` already awaits the callback, so the success screen now shows only after a `feedback_reports` row is stored. A failed insert shows the error toast (`שגיאה בשליחת המשוב. נסה שנית.`) and keeps the form (report-issue.md §1, §5.5). Used by the product-details report row (the issue's site; `ProductDetailsScreen` takes an optional `feedbackService` for tests), the search-result report button and the add-product duplicate-barcode toast action. All three had the same no-op `onSubmit`.
- **Keys.** New `FeedbackType` enum (`app/lib/models/feedback_type.dart`) holds the §6.3 keys. `FeedbackScreen` chips use it, and `FeedbackService` rejects any other key before a request.
- **DB enum replaced** (maintainer decision on #509). `supabase/schema.sql` declares `feedback_type` as `allergens_wrong`, `ingredients_wrong`, `image_mismatch`, `other`. New migration `supabase/migrations/20261221000000_replace_feedback_type_values.sql` rebuilds the enum (create new type, `ALTER COLUMN ... TYPE ... USING CASE`, drop old, rename, restore the `'other'` default). It runs in one idempotent `DO` block, so it is atomic and a no-op on a DB that already has the new labels.
- **E2E:** FDB-02 and FDB-04 are unskipped (`app/integration_test/suite_d_test.dart`); `docs/testing/e2e-suite-d.md` marks them `run`.
- Docs: moderation guide report-type table, ER diagram note, design doc, spec index row 18.

## Data mapping (please review)

| Old `feedback_type` label | New label |
|---|---|
| `allergen_missing` | `allergens_wrong` |
| `allergen_wrong` | `allergens_wrong` |
| `product_info_wrong` | `ingredients_wrong` |
| `other` | `other` |
| anything unmapped | `other` |

The conversion is one-way: `allergen_missing` and `allergen_wrong` rows can no longer be told apart.

## Hosted migration needed (maintainer, after merge)

The hosted Supabase project was not touched. After merge, apply `supabase/migrations/20261221000000_replace_feedback_type_values.sql` to the hosted DB (SQL Editor, or `supabase db push`). Until then the hosted DB rejects the new keys (`22P02 invalid input value for enum feedback_type`), and the app shows the error toast instead of a false success. If anything else on the hosted DB depends on the old type, `drop type` fails and the whole block rolls back with no change.

## Not done / out of scope

- **E2E was skipped:** no local Supabase stack was started, reset or queried, and `scripts/e2e/run.sh` was not run. FDB-02 and FDB-04 are unskipped but were **not run** in this change.
- **Schema parity script skipped:** `scripts/e2e/check-schema-parity.sh` needs the running `supabase_db_*` container. Instead the offline `app/test/tool/feedback_type_schema_test.dart` (schema.sql labels, migration labels and mapping vs `FeedbackType`) and the existing `app/test/tool/schema_parity_test.dart` ran in `flutter test`. The parity check compares object names only, and the type keeps its name `feedback_type`.
- **Report image is not stored** (report-issue.md §7.3): `feedback_reports` has no image column and there is no Storage path. The picked image is dropped, as before. Follow-up candidate.

## Verification

- `flutter analyze`: No issues found!
- `flutter test --exclude-tags golden`: [N] passed, [S] skipped, 0 failed
- `flutter test --dart-define=E2E=true` (CI E2E-mode step): [N] passed, [S] skipped
- Goldens `report_issue`, `report_success`, `product_details`, `add_product`, `active_search`: [N] passed, no image changed (no golden regenerated)
- `flutter build web --no-tree-shake-icons`: built
- No mock regeneration needed (hand-written fakes, no `build_runner`).

🤖 Generated with [Claude Code](https://claude.com/claude-code)
```

- [ ] `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-509-store-feedback-reports --title "fix(report): store product reports with the spec feedback_type keys (#509)" --body-file <scratchpad>/pr-509-body.md`
- [ ] Record the PR URL.

---

### Task 13: A9, comment on the issue and release the claim

- [ ] `gh issue comment 509 --repo Maortz/allergy-detector --body "PR <url> implements the maintainer decision: the feedback_type enum now holds allergens_wrong / ingredients_wrong / image_mismatch / other, with a data-converting migration (allergen_missing and allergen_wrong -> allergens_wrong, product_info_wrong -> ingredients_wrong, other and anything unmapped -> other). The product report is now stored through FeedbackService, and FDB-02/FDB-04 are unskipped. The hosted migration must be applied after merge, and E2E was not run here. See the PR body."`
- [ ] `gh issue edit 509 --repo Maortz/allergy-detector --remove-label agent-in-progress`
- [ ] Return `PR_OPENED <url>`.

## Risks

- **Hosted DB lag.** Between merge and the hosted migration, reports fail with the error toast, which is correct §5.5 behaviour, instead of the old false success. The PR body says so.
- **Unexpected hosted dependency on `feedback_type`** (a view or function made in the SQL Editor): `drop type` fails and the whole DO block rolls back. The maintainer sees the error and nothing changes.
- **E2E not run.** FDB-02/FDB-04 rely on the anon role being able to INSERT into `feedback_reports` (no RLS on that table; FDB-03's control insert already does this on master) and on `E2eBackend.network.goDown()` failing the insert. Both are covered by the widget-level equivalents in `product_details_report_test.dart`, but only E2E proves them end to end.
- **`index.md` hotspot.** Only row 18 changes; open PRs edit other rows. Low conflict risk.
