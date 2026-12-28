# Issue #703: A Save That Always Ends and Never Saves Twice — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task, inline, without sub-agents. Steps use checkbox (`- [ ]`) syntax for tracking. Run ONE shell command per Bash call: never chain with `&&`, `;` or pipes. `flutter` / `dart` run from `<repo>/app` (use `env -C <repo>/app ...` or a Bash call whose working directory is `<repo>/app`). Never commit `.claude/jobs/`.

**Branch:** `agent/issue-703-save-timeouts-retry` is already created from an up-to-date `master` and checked out, with this plan committed on it. Execution starts at Task 1.

**Goal:** The add-product save always ends (every request has a time limit, the user can stop waiting after a short wait) and a retry after a lost answer returns the product the first try saved instead of saving it twice, with or without a barcode.

**Architecture:** Time limits live in the services (`SaveTimeouts`, used by `ProductService` and `ProductPhotoService`). A client request id, made once per wizard, goes to `add_product_with_allergens` as `p_request_id`; the function claims it in a new `product_submissions` table in the same transaction, so a later attempt with the same id returns the saved product. A small non-widget `AddProductSaveController` (ChangeNotifier) owns the request id, the save phase, the "stop waiting" offer and the dropping of late answers; `AddProductSaveStatus` renders it. `add_product_screen.dart` gets only small, local edits so the open PRs #740 and #737 merge with little friction.

**Tech Stack:** Flutter 3.47.7 / Dart, supabase_flutter 2.x (postgrest 2.9.1, storage_client 2.8.1), PostgreSQL (plpgsql), flutter_test, http.

**Spec:** Issue #703 (`gh issue view 703 --repo Maortz/allergy-detector`), `docs/superpowers/specs/2026-05-19-stitch-screens/add-product-step-4-may-contain.md` (§5 states), `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` (row "add-product step-4 — submit loading + error").

## Global Constraints

- Every request in the save has a time limit, the photo uploads too; a photo on a slow but working connection still has time to finish.
- Time limits (engineering choice, see "Why these values" below): each request 15 s (`SaveTimeouts.request`, same as `AllergenService.perAttemptTimeout` and `AuthService.signInTimeout`); a photo upload 15 s + its size at 16 KiB/s (`SaveTimeouts.slowUploadBytesPerSecond = 16 * 1024`); "הפסקת המתנה" offered after 8 s (`AddProductSaveController.defaultStopWaitingAfter`).
- When a limit passes, the wizard keeps all input and photos, says the connection is weak, and offers to try again.
- While saving the user sees "מעלים את התמונות…" / "שומרים את המוצר…"; after 8 s, "הפסקת המתנה".
- A retry never creates a second product; a retry after a saved-but-lost first try ends on the success screen. Someone else's barcode still shows "מוצר עם הברקוד הזה כבר קיים".
- An answer that arrives after the user stopped waiting (or after the wizard closed) never opens a screen and never calls `setState`.
- DB change: idempotent migration + the same objects in `supabase/schema.sql`, byte-identical function text; `scripts/e2e/check-schema-parity.sh` passes.
- All UI text Hebrew, RTL only (never add LTR variants); `AppColors` / `context.colors`, `AppTypography`, `AppSpacing` only; `const` constructors.
- Out of scope: saving a draft, background sending, deterministic photo object paths (a re-uploaded photo after a lost upload answer leaves one orphan object; see Risks).

**Why these values.** 15 s matches the app's other per-request limits; a healthy RPC answers in < 1 s, so 15 s only ends a dead connection. The label photo is at most 2400 px JPEG q85 (~0.8–2 MB); at 16 KiB/s (≈128 kbit/s, a weak EDGE/3G uplink) 2 MB needs ~125 s, so `15 s + bytes / 16 KiB/s` lets it finish. A healthy save with photos takes 2–5 s on 4G, so 8 s means "clearly stuck" while staying short.

## Review Focus

1. The first try committed on the server, the user stopped waiting, the late answer arrives, then the user taps "סיום ושליחה" again → the late answer opens nothing, the retry ends on the success screen, one product. (Task 6, test "a save that never answers can be left…".)
2. The user changes input (goes back to step 1 and edits the name) between a lost answer and the retry → the same request id is sent, so no second product (the first saved content wins; documented in the spec). (Task 6, lost-answer test edits the name between attempts.)
3. The user stops waiting during a photo upload, the late upload then fails, and the user retries → that photo is uploaded again (not joined to a dead upload), nothing is saved twice. (Task 6, photo stop-waiting test.)
4. The user stops waiting and closes the wizard while the request is still running, then the answer arrives → no exception, no `setState` after dispose, no screen. (Task 6, test "leaving after stopping…".)
5. A retry reaches the server while the first attempt is still running there → the claim's `on conflict … do nothing` waits for the first transaction and then returns its product (no 23505 "כבר קיים"). Pinned statically in Task 3's schema test (the claim is the first write and uses `on conflict on constraint product_submissions_pkey do nothing`); the scratch-stack check covers the sequential case.

---

## File Structure

| File | Responsibility |
|---|---|
| Create `app/lib/services/save_timeouts.dart` | `SaveTimeouts`: the per-request and per-upload time limits. |
| Modify `app/lib/services/product_service.dart` | Time limit on every request of `addProduct` (and the brand helpers it shares with `addBrand`); `ensureSession` / `timeouts` constructor seams; `requestId` → `p_request_id`. |
| Modify `app/lib/services/product_photo_service.dart` | Time limits on the folder RPC and the upload. |
| Create `supabase/migrations/20261228200000_add_product_request_ids.sql` | `product_submissions` table; `add_product_with_allergens` gains `p_request_id`. |
| Modify `supabase/schema.sql` | Same objects. |
| Create `app/lib/services/add_product_save_controller.dart` | Request id, save phase, stop-waiting offer, dropping late answers. |
| Create `app/lib/widgets/add_product_save_status.dart` | The status line + "הפסקת המתנה". |
| Modify `app/lib/screens/add_product_screen.dart` | Wire the controller and status; weak-connection copy. |
| Tests | `app/test/unit/services/save_timeouts_test.dart` (new), `product_service_test.dart`, `product_photo_service_test.dart`, `app/test/tool/product_request_ids_schema_test.dart` (new), `verification_functions_schema_test.dart`, `app/test/unit/services/add_product_save_controller_test.dart` (new), `app/test/widgets/widgets/add_product_save_status_test.dart` (new), `app/test/widgets/screens/add_product_save_resilience_test.dart` (new); one-line `requestId` param in the 4 existing `addProduct` fakes. |
| Goldens | Only `add_product__step4_submitting__{light,dark}__phone.png` may change. |
| Docs | `index.md` row "add-product step-4 — submit loading + error" only; `add-product-step-4-may-contain.md` §5. |

---

### Task 1: Time limits and the request id in `ProductService`

**Files:**
- Create: `app/lib/services/save_timeouts.dart`
- Modify: `app/lib/services/product_service.dart` (constructor lines 30-39; `addProduct` 82-161; `_brandByName` 169-179; `_insertBrandOrReuse` 205-220; `_brandByNormalizedName` 227-241; add `import 'save_timeouts.dart';` after `import 'product_photo_url.dart';`)
- Modify (compile only): the `addProduct` overrides in `app/test/widgets/screens/add_product_submit_test.dart:38`, `app/test/widgets/screens/add_product_photo_upload_test.dart:59`, `app/test/widgets/screens/add_product_barcode_validation_test.dart:36`, `app/test/goldens/support/golden_fakes.dart:55` — add one line `String? requestId,` right after `String? labelPhotoPath,`. Touch nothing else in those files (PR #740 / #737 edit them nearby).
- Test: `app/test/unit/services/save_timeouts_test.dart` (new), `app/test/unit/services/product_service_test.dart`

**Interfaces:**
- Produces:
  - `class SaveTimeouts { const SaveTimeouts({Duration request = const Duration(seconds: 15), int slowUploadBytesPerSecond = 16 * 1024}); final Duration request; final int slowUploadBytesPerSecond; Duration upload(int bytes); }` — `upload(bytes) == request + Duration(microseconds: bytes * Duration.microsecondsPerSecond ~/ slowUploadBytesPerSecond)`.
  - `ProductService(SupabaseClient client, {Future<void> Function()? ensureSession, SaveTimeouts timeouts = const SaveTimeouts()})` — default `ensureSession` is `() => AuthService(client).ensureSession()` (same pattern as `ProductPhotoService`); the `_authService` field is removed.
  - `Future<Product> addProduct({... existing params ..., String? requestId})` — sends `'p_request_id': requestId`. A request past its limit throws `TimeoutException` (dart:async). A failed `ensureSession` still throws `AddProductSessionException` (unchanged; it already has its own 15 s limit).

- [ ] **Step 1: Write the failing tests**

`app/test/unit/services/save_timeouts_test.dart`:

```dart
import 'package:app/services/save_timeouts.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a request may take 15 s', () {
    expect(const SaveTimeouts().request, const Duration(seconds: 15));
  });

  test('an upload gets 15 s plus its size at 16 KiB/s (#703)', () {
    const timeouts = SaveTimeouts();
    expect(timeouts.upload(0), const Duration(seconds: 15));
    expect(timeouts.upload(16 * 1024 * 60), const Duration(seconds: 75));
    // A 2 MB label photo on a weak uplink still has ~2 minutes.
    expect(timeouts.upload(2 * 1024 * 1024),
        const Duration(seconds: 15 + 128));
  });
}
```

In `app/test/unit/services/product_service_test.dart`: add `import 'dart:async';` as the first import and `import 'package:app/services/save_timeouts.dart';` after the `product_service.dart` import. Give `_AuthAwareHttpClient` a second named parameter `this.hangingPaths = const <String>{}` (field `final Set<String> hangingPaths;`); in `send`, right after `requests.add(...)` and `final path = ...`, add `if (hangingPaths.contains(path)) return Completer<http.StreamedResponse>().future;`. Then add, at the end of the `'ProductService.addProduct session pre-flight (#623)'` group (after `'without photos both photo params are null (#648)'`), a new group:

```dart
  group('ProductService.addProduct time limits and request id (#703)', () {
    ProductService service(_AuthAwareHttpClient httpClient) => ProductService(
          SupabaseClient(
            'http://localhost',
            'anon-key',
            httpClient: httpClient,
            authOptions: const AuthClientOptions(autoRefreshToken: false),
          ),
          timeouts: const SaveTimeouts(request: Duration(milliseconds: 50)),
        );

    test('sends the request id as p_request_id', () async {
      final httpClient = _AuthAwareHttpClient();
      await service(httpClient).addProduct(
        nameHe: 'מוצר חדש',
        requestId: '0b5f4d4e-6b8a-4f7e-9c1d-2a3b4c5d6e7f',
      );
      final body =
          jsonDecode(httpClient.requests.last.body) as Map<String, dynamic>;
      expect(body['p_request_id'], '0b5f4d4e-6b8a-4f7e-9c1d-2a3b4c5d6e7f');
    });

    test('without a request id p_request_id is null', () async {
      final httpClient = _AuthAwareHttpClient();
      await _addProductWith(httpClient);
      final body =
          jsonDecode(httpClient.requests.last.body) as Map<String, dynamic>;
      expect(body, containsPair('p_request_id', null));
    });

    test('an RPC that never answers fails with a TimeoutException', () async {
      final httpClient = _AuthAwareHttpClient(hangingPaths: {_rpcPath});
      await expectLater(
        service(httpClient).addProduct(nameHe: 'מוצר חדש'),
        throwsA(isA<TimeoutException>()),
      );
    });

    test('a brand lookup that never answers fails with a TimeoutException',
        () async {
      final httpClient = _AuthAwareHttpClient(hangingPaths: {_brandsPath});
      await expectLater(
        service(httpClient).addProduct(nameHe: 'מוצר חדש', brandName: 'תנובה'),
        throwsA(isA<TimeoutException>()),
      );
      expect(httpClient.paths, isNot(contains(_rpcPath)));
    });

    test('an injected session pre-flight replaces the anonymous sign-in',
        () async {
      final httpClient = _AuthAwareHttpClient();
      var ensured = 0;
      await ProductService(
        SupabaseClient(
          'http://localhost',
          'anon-key',
          httpClient: httpClient,
          authOptions: const AuthClientOptions(autoRefreshToken: false),
        ),
        ensureSession: () async => ensured++,
      ).addProduct(nameHe: 'מוצר חדש');
      expect(ensured, 1);
      expect(httpClient.paths, isNot(contains(_signUpPath)));
    });
  });
```

- [ ] **Step 2: Run the tests to verify they fail**

Run (from `<repo>/app`): `flutter test test/unit/services/save_timeouts_test.dart test/unit/services/product_service_test.dart`
Expected: FAIL to compile — `save_timeouts.dart` missing, no `timeouts` / `ensureSession` / `requestId` parameters.

- [ ] **Step 3: Implement**

`save_timeouts.dart`: the class above, with a doc comment saying it bounds every request of the add-product save (#703), that `.timeout` does not cancel the HTTP request (the server may still finish; the request id makes a retry safe) and why the values (copy "Why these values" in two sentences).

`product_service.dart`:
- Constructor per Interfaces; update its doc comment ("callers keep `ProductService(Supabase.instance.client)`; tests inject `ensureSession` / `timeouts`").
- `addProduct`: replace `await _authService.ensureSession();` with `await _ensureSession();` (keep the `AddProductSessionException` wrapping); add `String? requestId` as the last named parameter; add `.timeout(_timeouts.request)` to the `_client.rpc('add_product_with_allergens', …)` call (before `as List<dynamic>`); add `'p_request_id': requestId,` as the last params entry with the comment `// The wizard's request id (#703): a retry after a lost answer returns the product the first attempt saved.`
- `_brandByName`: `….limit(1).maybeSingle().timeout(_timeouts.request)`.
- `_insertBrandOrReuse`: `….select('id, name_he').single().timeout(_timeouts.request)`.
- `_brandByNormalizedName`: `….limit(50).timeout(_timeouts.request)`.
- Update the `addProduct` doc/comment block: every request has a time limit (#703); a request past it throws `TimeoutException`.

Add `String? requestId,` to the four test fakes listed under Files.

- [ ] **Step 4: Run the tests to verify they pass**

Run: `flutter test test/unit/services/save_timeouts_test.dart test/unit/services/product_service_test.dart test/unit/services/product_service_brand_insert_test.dart test/unit/services/product_service_brand_unique_test.dart`
Expected: all PASS.

- [ ] **Step 5: Commit**

```bash
git -C <repo> add app/lib/services/save_timeouts.dart app/lib/services/product_service.dart app/test/unit/services/save_timeouts_test.dart app/test/unit/services/product_service_test.dart app/test/widgets/screens/add_product_submit_test.dart app/test/widgets/screens/add_product_photo_upload_test.dart app/test/widgets/screens/add_product_barcode_validation_test.dart app/test/goldens/support/golden_fakes.dart
git -C <repo> commit -m "fix(add-product): every save request has a time limit and sends a request id (#703)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 2: Time limits on the photo uploads

**Files:**
- Modify: `app/lib/services/product_photo_service.dart`
- Test: `app/test/unit/services/product_photo_service_test.dart`

**Interfaces:**
- Consumes: `SaveTimeouts` (Task 1).
- Produces: `ProductPhotoService(SupabaseClient client, {Future<void> Function()? ensureSession, SaveTimeouts timeouts = const SaveTimeouts()})`; `upload` throws `TimeoutException` when the folder RPC passes `timeouts.request` or the Storage upload passes `timeouts.upload(cleaned.length)`.

- [ ] **Step 1: Write the failing tests**

In `product_photo_service_test.dart`: add `import 'dart:async';` and `import 'package:app/services/save_timeouts.dart';`. Give `_RecordingHttpClient` two more named params `this.hangFolder = false, this.hangUpload = false`; in `send`, after recording the request and its body, return `Completer<http.StreamedResponse>().future` when `hangFolder && path == _folderRpcPath` or `hangUpload && path.startsWith('/storage/v1/')`. Add a group after the existing one:

```dart
  group('ProductPhotoService time limits (#703)', () {
    const fast = SaveTimeouts(
      request: Duration(milliseconds: 50),
      slowUploadBytesPerSecond: 1 << 30,
    );

    test('a folder RPC that never answers fails with a TimeoutException',
        () async {
      final hanging = _RecordingHttpClient(hangFolder: true);
      await expectLater(
        ProductPhotoService(_clientWith(hanging),
                ensureSession: () async {}, timeouts: fast)
            .upload(_image()),
        throwsA(isA<TimeoutException>()),
      );
      expect([for (final r in hanging.requests) r.url.path], [_folderRpcPath]);
    });

    test('an upload that never answers fails with a TimeoutException',
        () async {
      final hanging = _RecordingHttpClient(hangUpload: true);
      await expectLater(
        ProductPhotoService(_clientWith(hanging),
                ensureSession: () async {}, timeouts: fast)
            .upload(_image()),
        throwsA(isA<TimeoutException>()),
      );
      expect(hanging.requests, hasLength(2));
    });
  });
```

- [ ] **Step 2: Run to verify it fails**

Run: `flutter test test/unit/services/product_photo_service_test.dart`
Expected: FAIL to compile (no `timeouts` parameter).

- [ ] **Step 3: Implement**

Add the `timeouts` field/param; `.timeout(_timeouts.request)` on `_client.rpc('product_photo_folder')` (keep the `as String` cast after `await`); `.timeout(_timeouts.upload(cleaned.length))` on `uploadBinary(...)`. Extend the class doc: "Each request has a time limit (#703): the folder RPC `SaveTimeouts.request`, the upload `SaveTimeouts.upload` of the cleaned size; past it the upload throws `TimeoutException`."

- [ ] **Step 4: Run to verify it passes**

Run: `flutter test test/unit/services/product_photo_service_test.dart test/unit/services/product_photo_uploads_test.dart`
Expected: all PASS.

- [ ] **Step 5: Commit**

```bash
git -C <repo> add app/lib/services/product_photo_service.dart app/test/unit/services/product_photo_service_test.dart
git -C <repo> commit -m "fix(add-product): photo uploads have a size-based time limit (#703)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 3: The database returns the saved product for a repeated request id

**Files:**
- Create: `supabase/migrations/20261228200000_add_product_request_ids.sql` (timestamp chosen after open PRs #735 `20261228000000` and #739 `20261228100000`)
- Modify: `supabase/schema.sql` — replace the `add_product_with_allergens` function (lines 235-369) and its grant (374-376); extend its comment block (append after line 234); add the table block right after the grant (after line 376, before `-- Community peer-review queue`). Do NOT insert anything before line 202: PR #726 inserts `search_products` there.
- Test: `app/test/tool/product_request_ids_schema_test.dart` (new); modify `app/test/tool/verification_functions_schema_test.dart:225-232`

**Interfaces:**
- Produces: table `public.product_submissions(request_id uuid primary key, contributor_id uuid not null → auth.users on delete cascade, product_id uuid → public.products on delete cascade, created_at)`, RLS on, no policies, no client privileges; `public.add_product_with_allergens(…13 existing…, p_request_id uuid default null)` with EXECUTE for anon, authenticated. Errors: existing 42501 / BC001 / BC002 / 23505; new `22023` when the request id was claimed by another account.

- [ ] **Step 1: Write the failing schema test**

`app/test/tool/product_request_ids_schema_test.dart` — copy the helper block (`_read`, `_code`, `_function`) from `in_store_8_digit_barcodes_schema_test.dart` verbatim, with header comment "Issue #703: a retry after a lost answer returns the saved product. The parity script compares only object names, so the text is pinned here; behaviour is checked on a scratch stack (PR body)." Constants: `_schemaPath = '../supabase/schema.sql'`, `_migrationPath = '../supabase/migrations/20261228200000_add_product_request_ids.sql'`, `_name = 'add_product_with_allergens'`, and

```dart
const _table = 'create table if not exists public.product_submissions ( '
    'request_id uuid primary key, '
    'contributor_id uuid not null references auth.users(id) on delete cascade, '
    'product_id uuid references public.products(id) on delete cascade, '
    'created_at timestamptz not null default now() );';
const _signature = 'text, text, uuid, text, text, boolean, text, uuid[], '
    'uuid[], text, text, text, text';
```

Tests (each asserting on `_code(...)` unless stated):
1. `'the migration declares the table, its RLS flag and the function'`: `parseDeclarations(migration)` equals `{'table|product_submissions', 'rls|product_submissions', 'function|$_name'}`.
2. `'schema.sql defines the function exactly as the migration does'`: `_function(schema, _name)` equals `_function(migration, _name)` (raw text).
3. `'both create the table with RLS and no client access'`: for `schema` and `migration`: contains `_table`, `'alter table public.product_submissions enable row level security;'`, `'revoke all on table public.product_submissions from anon, authenticated;'`; does not match `RegExp(r'create policy [^;]* on (public\.)?product_submissions')`.
4. `'the migration drops the 13-argument overload before creating the new one'`: `indexOf('drop function if exists public.$_name( $_signature );')` is non-negative and less than `indexOf('create or replace function public.$_name(')`.
5. `'both grant the 14-argument function to the app roles'`: both contain `'grant execute on function public.$_name( $_signature, uuid ) to anon, authenticated;'`.
6. `'the request id is a parameter and is claimed first'`: `fn = _code(_function(migration, _name))`; contains `'p_request_id uuid default null )'`; contains `'on conflict on constraint product_submissions_pkey do nothing;'`; contains `'where s.request_id = p_request_id and s.contributor_id = caller_id;'`; contains `"using errcode = '22023'"`; `fn.indexOf('insert into public.product_submissions')` is greater than `fn.indexOf("using errcode = '42501'")` and less than `fn.indexOf('insert into public.products (')` and less than `fn.indexOf("using errcode = 'bc001'")` (codes are lower-cased by `_code`).
7. `'the claim is linked to the product after every insert, and there is one result'`: `fn.indexOf('update public.product_submissions s set product_id = new_product_id')` > `fn.indexOf('insert into public.pending_reviews')`; `'return query'.allMatches(fn)` has length 1; `fn.indexOf('return query')` > the update's index.
8. `'the migration is idempotent'`: `_code(migration)` has no match for `RegExp(r'create function ')` and no `'create table public.'`.

In `verification_functions_schema_test.dart` replace the test `'add_product_with_allergens keeps EXECUTE for the app roles'` with:

```dart
    test('add_product_with_allergens keeps EXECUTE for the app roles', () {
      // #646 granted the 13-argument function; #703 added p_request_id, so
      // schema.sql grants the 14-argument one.
      const args = 'text, text, uuid, text, text, boolean, text, uuid[], '
          'uuid[], text, text, text, text';
      expect(
        _code(schema),
        contains('grant execute on function public.add_product_with_allergens( '
            '$args, uuid ) to anon, authenticated;'),
      );
      expect(
        _code(migration),
        contains('grant execute on function public.add_product_with_allergens( '
            '$args ) to anon, authenticated;'),
      );
    });
```

- [ ] **Step 2: Run to verify it fails**

Run: `flutter test test/tool/product_request_ids_schema_test.dart test/tool/verification_functions_schema_test.dart`
Expected: FAIL (migration file missing; schema still has the 13-argument grant).

- [ ] **Step 3: Write the migration**

`supabase/migrations/20261228200000_add_product_request_ids.sql`:

```sql
-- Issue #703: a retry after a lost answer returns the saved product.
--
-- The add-product wizard makes one random request id per wizard and sends it
-- with every save attempt as p_request_id. add_product_with_allergens claims
-- the id in product_submissions, in the same transaction as the product, so:
--   * a retry after the first attempt committed (its answer lost, or the user
--     stopped waiting) returns that product instead of saving a second one,
--     with or without a barcode, and the app shows the success screen;
--   * a retry that reaches the server while the first attempt still runs
--     waits on the claim's primary key, then returns the first product;
--   * an attempt that failed (BC001, BC002, 23505 someone else's barcode)
--     rolled its claim back, so the next attempt saves normally.
-- A request id claimed by another account is refused with 22023. Without a
-- request id (older apps) nothing changes. product_submissions has RLS and
-- no client privileges: only this SECURITY DEFINER function reads it. Rows go
-- with the account (on delete cascade) and with the product.
--
-- Errors: 42501 no session, BC001 / BC002 barcode, 23505 duplicate barcode,
-- 22023 request id of another account.
--
-- Idempotent: create table if not exists, drop function if exists, create or
-- replace, revoke before grant. Kept in sync with supabase/schema.sql.

create table if not exists public.product_submissions (
  request_id uuid primary key,
  contributor_id uuid not null references auth.users(id) on delete cascade,
  product_id uuid references public.products(id) on delete cascade,
  created_at timestamptz not null default now()
);

alter table public.product_submissions enable row level security;
revoke all on table public.product_submissions from anon, authenticated;

-- A new parameter is a new signature: drop the 13-argument function so no
-- overload is left behind.
drop function if exists public.add_product_with_allergens(
  text, text, uuid, text, text, boolean, text, uuid[], uuid[], text, text, text, text
);

<FUNCTION>

grant execute on function public.add_product_with_allergens(
  text, text, uuid, text, text, boolean, text, uuid[], uuid[], text, text, text, text, uuid
) to anon, authenticated;

notify pgrst, 'reload schema';
```

`<FUNCTION>` is the following text, identical in the migration and in `schema.sql` (it is the current schema.sql function with the parameter, the claim block, and the old write block wrapped in `if new_product_id is null then … end if;` and indented two more spaces; every other line is unchanged):

```sql
create or replace function public.add_product_with_allergens(
  p_name_he text,
  p_barcode text default null,
  p_brand_id uuid default null,
  p_category text default null,
  p_ingredients text default null,
  p_is_kosher boolean default false,
  p_image_url text default null,
  contain_ids uuid[] default '{}',
  may_contain_ids uuid[] default '{}',
  p_label_photo_path text default null,
  p_country_of_manufacture text default null,
  p_manufacturer_name text default null,
  p_importer_name text default null,
  p_request_id uuid default null
)
returns table (
  id uuid,
  name_he text,
  barcode text,
  brand_id uuid,
  category text,
  ingredients text,
  is_kosher boolean,
  image_url text,
  is_archived boolean,
  brand_name_he text,
  brand_trust_score float
)
language plpgsql
security definer set search_path = ''
as $$
declare
  new_product_id uuid;
  new_revision_id uuid;
  caller_id uuid := auth.uid();
  v_barcode text := nullif(btrim(p_barcode), '');
begin
  -- The review row is attributed to the caller (#506): without a session
  -- there is no one to attribute it to, so refuse before writing anything.
  if caller_id is null then
    raise exception 'add_product_with_allergens requires a signed-in session'
      using errcode = '42501',
            hint = 'Sign in (anonymously) before adding a product.';
  end if;

  -- A retry after a lost answer (#703): the first attempt with this request
  -- id claims it here and links its product below, in this transaction. A
  -- later attempt finds the claim and returns that product instead of saving
  -- it again; a concurrent one waits on the primary key until the first
  -- commits or rolls back.
  if p_request_id is not null then
    insert into public.product_submissions (request_id, contributor_id)
    values (p_request_id, caller_id)
    on conflict on constraint product_submissions_pkey do nothing;
    if not found then
      select s.product_id into new_product_id
      from public.product_submissions s
      where s.request_id = p_request_id and s.contributor_id = caller_id;
      if new_product_id is null then
        raise exception 'the request id belongs to another save'
          using errcode = '22023';
      end if;
    end if;
  end if;

  if new_product_id is null then
    -- Only a real product barcode is stored, in its canonical form (#679): a
    -- UPC-A and the same number with a leading zero are one product. A blank
    -- barcode is no barcode. A shop's in-store code names no product: another
    -- shop can use the same number for a different one.
    if v_barcode is not null then
      v_barcode := public.canonical_barcode(v_barcode);
      if v_barcode is null then
        raise exception 'the barcode is not a valid product barcode'
          using errcode = 'BC001',
                hint = '8, 12, 13 or 14 digits with a correct GS1 check digit.';
      end if;
      if public.is_in_store_barcode(v_barcode) then
        raise exception 'the barcode is an in-store code'
          using errcode = 'BC002',
                hint = 'Shops print these on weighed goods; another shop can use the same number.';
      end if;
    end if;

    insert into public.products (
      name_he, barcode, brand_id, category, ingredients, is_kosher, image_url,
      label_photo_path, country_of_manufacture, manufacturer_name, importer_name
    )
    values (
      p_name_he, v_barcode, p_brand_id, p_category, p_ingredients, p_is_kosher, p_image_url,
      p_label_photo_path, p_country_of_manufacture, p_manufacturer_name, p_importer_name
    )
    returning products.id into new_product_id;

    insert into public.product_allergens (product_id, allergen_id, severity)
    select new_product_id, allergen_id, 'contains'
    from unnest(contain_ids) as allergen_id
    union all
    select new_product_id, allergen_id, 'may_contain'
    from unnest(may_contain_ids) as allergen_id;

    -- The pending 'create' revision (#646): every submitted field, and every
    -- catalog allergen as contains, may_contain or absent. The submitter's
    -- confirmation is recorded with it, so a trusted submitter counts as the
    -- first of the two trusted confirmations.
    insert into public.product_revisions (product_id, kind, changes, proposer_id)
    values (
      new_product_id,
      'create',
      jsonb_strip_nulls(jsonb_build_object(
        'name_he', p_name_he,
        'barcode', v_barcode,
        'brand_id', p_brand_id,
        'category', p_category,
        'ingredients', p_ingredients,
        'is_kosher', p_is_kosher,
        'image_url', p_image_url,
        'label_photo_path', p_label_photo_path,
        'country_of_manufacture', p_country_of_manufacture,
        'manufacturer_name', p_manufacturer_name,
        'importer_name', p_importer_name
      )) || jsonb_build_object('allergens', public.product_allergen_map(new_product_id)),
      caller_id
    )
    returning product_revisions.id into new_revision_id;

    insert into public.revision_votes (revision_id, voter_id, vote)
    values (new_revision_id, caller_id, 'confirm');

    -- Queue the submission for community review (#506): one `pending` row,
    -- authored by the calling session, whose allergen_reports are the
    -- contributor's contains / may-contain picks.
    insert into public.pending_reviews (product_id, contributor_id, allergen_reports)
    values (
      new_product_id,
      caller_id,
      coalesce((
        select jsonb_agg(jsonb_build_object('allergen_id', allergen_id, 'status', 'contains'))
        from unnest(contain_ids) as allergen_id
      ), '[]'::jsonb)
      || coalesce((
        select jsonb_agg(jsonb_build_object('allergen_id', allergen_id, 'status', 'may_contain'))
        from unnest(may_contain_ids) as allergen_id
      ), '[]'::jsonb)
    );

    -- Link the claim to the product (#703), so a retry returns it.
    if p_request_id is not null then
      update public.product_submissions s
      set product_id = new_product_id
      where s.request_id = p_request_id;
    end if;
  end if;

  return query
  select
    p.id, p.name_he, p.barcode, p.brand_id, p.category, p.ingredients,
    p.is_kosher, p.image_url, p.is_archived,
    b.name_he as brand_name_he, b.trust_score as brand_trust_score
  from public.products p
  left join public.brands b on b.id = p.brand_id
  where p.id = new_product_id;
end;
$$;
```

- [ ] **Step 4: Mirror it in `schema.sql`**

1. After line 234 (`-- Migration: supabase/migrations/20261225150000_validate_product_barcodes.sql (issue #679).`) add:
   `-- Request ids (issue #703): p_request_id is claimed in product_submissions in the same transaction; a later attempt with the same id returns the saved product instead of saving it again (22023 when another account claimed it).`
   `-- Migration: supabase/migrations/20261228200000_add_product_request_ids.sql (issue #703).`
2. Replace the function (lines 235-369) with `<FUNCTION>` exactly.
3. Replace the grant's argument line `  text, text, uuid, text, text, boolean, text, uuid[], uuid[], text, text, text, text` with `  text, text, uuid, text, text, boolean, text, uuid[], uuid[], text, text, text, text, uuid`.
4. After the grant (and its blank line), before `-- Community peer-review queue (issue #54 / CR11).`, add a block: a comment (`-- Add-product request ids (issue #703): one row per claimed request id; written and read only by add_product_with_allergens. RLS on, no policies, no client privileges.` + the Migration line) followed by the `create table if not exists`, `alter table … enable row level security;` and `revoke all …` statements exactly as in the migration, then a blank line.

No `drop function` and no `notify` in schema.sql.

- [ ] **Step 5: Run the SQL text tests**

Run: `flutter test test/tool`
Expected: all PASS — including `add_product_pending_review_rpc_test.dart`, `barcode_validation_schema_test.dart`, `verification_functions_schema_test.dart` (schema.sql equals the newest migration), `security_definer_grants_test.dart` (allow-list unchanged: `add_product_with_allergens: anon, authenticated`) and the new test.

- [ ] **Step 6: Behaviour and parity on a scratch stack**

A shared stack may be running, so use an isolated copy (`docs/testing/local-supabase-e2e.md`, "Isolated stack"). One command per call, from `<repo>`. If `docker info` fails (e.g. inside the dev container), skip this step and say so in the PR body ("parity/behaviour not run: no Docker"); do not stop.

```
docker info
mkdir -p /tmp/e2e-stack-703
cp -r <repo>/supabase /tmp/e2e-stack-703/supabase
sed -i -E -e 's/^project_id = "allergy-detector"/project_id = "allergy-detector-703"/' -e 's/^(port|shadow_port) = 54([0-9]{3})$/\1 = 56\2/' /tmp/e2e-stack-703/supabase/config.toml
env SUPABASE_WORKDIR=/tmp/e2e-stack-703 E2E_ENV_FILE=/tmp/e2e-stack-703/e2e.env.json <repo>/scripts/e2e/supabase-up.sh
env SUPABASE_WORKDIR=/tmp/e2e-stack-703 <repo>/scripts/e2e/check-schema-parity.sh
```
Expected: parity exits 0.

Write `/tmp/e2e-stack-703/check-703.sql` (Write tool):

```sql
\set ON_ERROR_STOP on
begin;
insert into auth.users (instance_id, id, aud, role, email) values
  ('00000000-0000-0000-0000-000000000000', '00000000-0000-4000-8000-000000000703', 'authenticated', 'authenticated', 'first-703@example.test'),
  ('00000000-0000-0000-0000-000000000000', '00000000-0000-4000-8000-000000000704', 'authenticated', 'authenticated', 'second-703@example.test');
set local role authenticated;
do $$
declare
  v_key constant uuid := '11111111-1111-4111-8111-111111111111';
  v_first uuid;
  v_again uuid;
  v_plain1 uuid;
  v_plain2 uuid;
  v_count bigint;
begin
  perform set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-000000000703","role":"authenticated"}', true);
  select count(*) into v_count from public.products;
  select id into v_first from public.add_product_with_allergens(p_name_he => 'בדיקה 703', p_request_id => v_key);
  select id into v_again from public.add_product_with_allergens(p_name_he => 'בדיקה 703 שוב', p_request_id => v_key);
  if v_again is distinct from v_first then raise exception 'FAIL: the retry returned another product'; end if;
  if (select count(*) from public.products) <> v_count + 1 then raise exception 'FAIL: the retry saved a second product'; end if;
  select id into v_plain1 from public.add_product_with_allergens(p_name_he => 'בלי מפתח');
  select id into v_plain2 from public.add_product_with_allergens(p_name_he => 'בלי מפתח');
  if v_plain1 = v_plain2 then raise exception 'FAIL: calls without a request id were merged'; end if;
  begin
    perform 1 from public.product_submissions;
    raise exception 'FAIL: a client can read product_submissions';
  exception when insufficient_privilege then null;
  end;
  perform set_config('request.jwt.claims', '{"sub":"00000000-0000-4000-8000-000000000704","role":"authenticated"}', true);
  begin
    perform 1 from public.add_product_with_allergens(p_name_he => 'מפתח של אחר', p_request_id => v_key);
    raise exception 'FAIL: another account reused the request id';
  exception when invalid_parameter_value then null;
  end;
  raise notice 'issue 703 checks passed';
end $$;
rollback;
```

```
docker cp /tmp/e2e-stack-703/check-703.sql supabase_db_allergy-detector-703:/tmp/check-703.sql
docker exec supabase_db_allergy-detector-703 psql -U postgres -d postgres -f /tmp/check-703.sql
supabase --workdir /tmp/e2e-stack-703 stop --no-backup
```
Expected: `NOTICE:  issue 703 checks passed`, `ROLLBACK`, no `ERROR`. Keep the output for the PR body.

- [ ] **Step 7: Commit**

```bash
git -C <repo> add supabase/migrations/20261228200000_add_product_request_ids.sql supabase/schema.sql app/test/tool/product_request_ids_schema_test.dart app/test/tool/verification_functions_schema_test.dart
git -C <repo> commit -m "fix(db): a repeated add-product request id returns the saved product (#703)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 4: `AddProductSaveController`

**Files:**
- Create: `app/lib/services/add_product_save_controller.dart`
- Test: `app/test/unit/services/add_product_save_controller_test.dart`

**Interfaces:**
- Produces:
  - `enum AddProductSavePhase { idle, uploadingPhotos, saving }`
  - `class AddProductSaveController extends ChangeNotifier`:
    - `AddProductSaveController({String? requestId, Duration stopWaitingAfter = defaultStopWaitingAfter})` — `requestId` defaults to `newRequestId(Random.secure())`.
    - `static const Duration defaultStopWaitingAfter = Duration(seconds: 8);`
    - `@visibleForTesting static String newRequestId(Random random)` — RFC 4122 v4 string (16 random bytes; `bytes[6] = (bytes[6] & 0x0f) | 0x40`; `bytes[8] = (bytes[8] & 0x3f) | 0x80`; lower-case hex in 8-4-4-4-12).
    - `final String requestId; final Duration stopWaitingAfter;`
    - `AddProductSavePhase get phase; bool get canStopWaiting;`
    - `Future<T> run<T>(AddProductSavePhase phase, Future<T> work)` — `assert(phase != idle)`; if the controller was idle, starts the attempt and a one-shot `Timer(stopWaitingAfter)` that sets `canStopWaiting = true` and notifies; sets `phase` (notify on change); returns a future that completes with `work`'s value or error **only if** the attempt is still current (no `stopWaiting` since, not disposed). A dropped result never completes the returned future and never surfaces as an unhandled error.
    - `void end()` — attempt over: cancel the timer, `phase = idle`, `canStopWaiting = false`, notify if anything changed. No-op after dispose.
    - `void stopWaiting()` — no-op when idle or disposed; otherwise bumps the attempt counter (drops pending results) then does what `end()` does.
    - `dispose()` — marks disposed, cancels the timer.

- [ ] **Step 1: Write the failing tests** (testWidgets gives fake time; no widget is pumped)

```dart
import 'dart:async';
import 'dart:math';

import 'package:app/services/add_product_save_controller.dart';
import 'package:flutter_test/flutter_test.dart';

final _uuidV4 = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$');

void main() {
  test('one random v4 request id per controller', () {
    final a = AddProductSaveController();
    final b = AddProductSaveController();
    addTearDown(a.dispose);
    addTearDown(b.dispose);
    expect(a.requestId, matches(_uuidV4));
    expect(a.requestId, a.requestId);
    expect(a.requestId, isNot(b.requestId));
    expect(AddProductSaveController.newRequestId(Random(1)), matches(_uuidV4));
  });

  testWidgets('run reports the phase and offers to stop after the wait',
      (tester) async {
    final save = AddProductSaveController();
    addTearDown(save.dispose);
    var notified = 0;
    save.addListener(() => notified++);
    final photos = Completer<void>();

    final result = save.run(AddProductSavePhase.uploadingPhotos, photos.future);
    expect(save.phase, AddProductSavePhase.uploadingPhotos);
    expect(save.canStopWaiting, isFalse);

    await tester.pump(const Duration(seconds: 7));
    expect(save.canStopWaiting, isFalse);
    photos.complete();
    await result;
    save.run(AddProductSavePhase.saving, Completer<void>().future).ignore();
    expect(save.phase, AddProductSavePhase.saving);
    await tester.pump(const Duration(seconds: 1));
    expect(save.canStopWaiting, isTrue,
        reason: 'the wait counts from the start of the attempt');
    expect(notified, greaterThanOrEqualTo(3));

    save.end();
    expect(save.phase, AddProductSavePhase.idle);
    expect(save.canStopWaiting, isFalse);
  });

  testWidgets('stopWaiting drops the late value and the late error',
      (tester) async {
    final save = AddProductSaveController();
    addTearDown(save.dispose);
    final value = Completer<String>();
    final error = Completer<String>();
    String? got;
    Object? failed;
    save.run(AddProductSavePhase.saving, value.future).then((v) => got = v);
    save
        .run(AddProductSavePhase.saving, error.future)
        .then((_) {}, onError: (Object e) => failed = e);

    save.stopWaiting();
    expect(save.phase, AddProductSavePhase.idle);
    value.complete('late');
    error.completeError(StateError('late'));
    await tester.pump();
    expect(got, isNull);
    expect(failed, isNull);
  });

  testWidgets('a new attempt after stopping gets its own results',
      (tester) async {
    final save = AddProductSaveController();
    addTearDown(save.dispose);
    final old = Completer<String>();
    save.run(AddProductSavePhase.saving, old.future).ignore();
    save.stopWaiting();
    final fresh = save.run(AddProductSavePhase.saving, Future.value('new'));
    old.complete('old');
    expect(await fresh, 'new');
    save.end();
  });

  testWidgets('end cancels the stop offer; a result after dispose is dropped',
      (tester) async {
    final save = AddProductSaveController();
    final work = Completer<int>();
    int? got;
    save.run(AddProductSavePhase.saving, work.future).then((v) => got = v);
    save.end();
    await tester.pump(const Duration(seconds: 9));
    expect(save.canStopWaiting, isFalse);
    save.run(AddProductSavePhase.saving, Completer<int>().future).ignore();
    save.dispose();
    work.complete(1);
    await tester.pump(const Duration(seconds: 9));
    expect(got, isNull);
  });
}
```

Note for the last test: `end()` does not drop results (only `stopWaiting` and `dispose` do), so `got` stays null only because `dispose()` ran before `work` completed.

- [ ] **Step 2: Run to verify it fails**

Run: `flutter test test/unit/services/add_product_save_controller_test.dart`
Expected: FAIL to compile (file missing).

- [ ] **Step 3: Implement** per Interfaces. `run` attaches `work.then(onValue, onError:)` and completes a private `Completer<T>` only while `!_disposed && attempt == _attempt`. Class doc: why it is not a widget, the request id contract (`p_request_id`, #703), and that a dropped result's future never completes by design (the wizard's `_submit` simply never resumes).

- [ ] **Step 4: Run to verify it passes**

Run: `flutter test test/unit/services/add_product_save_controller_test.dart`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git -C <repo> add app/lib/services/add_product_save_controller.dart app/test/unit/services/add_product_save_controller_test.dart
git -C <repo> commit -m "feat(add-product): a save controller with a request id and a stop-waiting offer (#703)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 5: `AddProductSaveStatus` widget

**Files:**
- Create: `app/lib/widgets/add_product_save_status.dart`
- Test: `app/test/widgets/widgets/add_product_save_status_test.dart`

**Interfaces:**
- Consumes: `AddProductSavePhase` (Task 4).
- Produces: `class AddProductSaveStatus extends StatelessWidget { const AddProductSaveStatus({super.key, required AddProductSavePhase phase, VoidCallback? onStopWaiting}); static const String uploadingPhotosLabel = 'מעלים את התמונות…'; static const String savingLabel = 'שומרים את המוצר…'; static const String stopWaitingHint = 'זה לוקח יותר זמן מהרגיל. אפשר להפסיק לחכות, והפרטים והתמונות יישארו כאן.'; static const String stopWaitingLabel = 'הפסקת המתנה'; }`

Layout: `idle` → `SizedBox.shrink()`. Otherwise `Semantics(liveRegion: true, container: true)` around a `Container` (padding `AppSpacing.md`, `context.colors.primaryTint`, radius 8 — the tip-card style, info not error) holding a `Column(crossAxisAlignment: stretch)`: a `Row` with `Icons.cloud_upload_outlined` (photos) / `Icons.cloud_sync_outlined` (saving), 20, `colorScheme.primary`, `SizedBox(width: AppSpacing.sm)`, `Expanded(Text(label, style: AppTypography.bodySm onSurfaceVariant))`; and when `onStopWaiting != null`: `SizedBox(height: AppSpacing.xs)`, `Text(stopWaitingHint, style: AppTypography.bodyXs onSurfaceVariant)`, `Align(alignment: AlignmentDirectional.centerEnd, child: TextButton(onPressed: onStopWaiting, child: const Text(stopWaitingLabel)))`. No `CircularProgressIndicator` (existing tests count exactly one spinner, the button's).

- [ ] **Step 1: Write the failing tests**

```dart
import 'package:app/services/add_product_save_controller.dart';
import 'package:app/theme/app_theme.dart';
import 'package:app/widgets/add_product_save_status.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host(Widget child) => MaterialApp(
      theme: buildAppTheme(),
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(body: child),
      ),
    );

void main() {
  testWidgets('says what the save is doing, without a second spinner',
      (tester) async {
    await tester.pumpWidget(_host(const AddProductSaveStatus(
        phase: AddProductSavePhase.uploadingPhotos)));
    expect(find.text(AddProductSaveStatus.uploadingPhotosLabel), findsOneWidget);
    expect(find.text(AddProductSaveStatus.stopWaitingLabel), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    await tester.pumpWidget(_host(
        const AddProductSaveStatus(phase: AddProductSavePhase.saving)));
    expect(find.text(AddProductSaveStatus.savingLabel), findsOneWidget);
  });

  testWidgets('offers to stop waiting when given a callback', (tester) async {
    var stopped = 0;
    await tester.pumpWidget(_host(AddProductSaveStatus(
      phase: AddProductSavePhase.saving,
      onStopWaiting: () => stopped++,
    )));
    expect(find.text(AddProductSaveStatus.stopWaitingHint), findsOneWidget);
    await tester.tap(find.text(AddProductSaveStatus.stopWaitingLabel));
    expect(stopped, 1);
    expect(tester.getSize(find.byType(TextButton)).height,
        greaterThanOrEqualTo(48));
  });

  testWidgets('idle shows nothing', (tester) async {
    await tester.pumpWidget(
        _host(const AddProductSaveStatus(phase: AddProductSavePhase.idle)));
    expect(find.byType(Text), findsNothing);
  });
}
```

- [ ] **Step 2: Run to verify it fails** — `flutter test test/widgets/widgets/add_product_save_status_test.dart` → FAIL (file missing).
- [ ] **Step 3: Implement** per Interfaces.
- [ ] **Step 4: Run to verify it passes** — same command → PASS.
- [ ] **Step 5: Commit**

```bash
git -C <repo> add app/lib/widgets/add_product_save_status.dart app/test/widgets/widgets/add_product_save_status_test.dart
git -C <repo> commit -m "feat(add-product): a save status line with a stop-waiting button (#703)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 6: Wire the wizard

**Files:**
- Modify: `app/lib/screens/add_product_screen.dart` (only the hunks below, so PRs #740/#737 merge cleanly — see Risks)
- Test: `app/test/widgets/screens/add_product_save_resilience_test.dart` (new; keep new tests out of `add_product_submit_test.dart`, which #740 rewrites)

**Interfaces:**
- Consumes: Tasks 1, 4, 5.
- Produces (public on `AddProductWizardState`):
  - `static const String weakConnectionMessage = 'החיבור חלש ולא התקבלה תשובה מהשרת. הפרטים והתמונות נשארו כאן, ואפשר לנסות שוב בלי שהמוצר יישמר פעמיים.';`
  - `static const String photoTimeoutMessage = 'החיבור חלש והעלאת התמונה לא הסתיימה בזמן, והמוצר עוד לא נשלח. אפשר לנסות שוב או לשלוח בלי התמונה.';`
  - `static const String stoppedWaitingMessage = 'הפסקנו לחכות לתשובה. ייתכן שהמוצר כבר נשמר, וניסיון חוזר לא ישמור אותו פעמיים. הפרטים והתמונות נשארו כאן.';`

- [ ] **Step 1: Write the failing widget tests**

`add_product_save_resilience_test.dart`. Imports: `dart:async`, `dart:typed_data`, `package:app/core/app_keys.dart`, `package:app/models/product.dart`, `package:app/screens/add_product_screen.dart`, `package:app/screens/add_product_success_screen.dart`, `package:app/services/add_product_save_controller.dart`, `package:app/services/product_photo_service.dart`, `package:app/services/product_photo_uploads.dart`, `package:app/services/product_service.dart`, `package:app/services/save_timeouts.dart`, `package:app/widgets/add_product_save_status.dart`, `package:flutter/material.dart`, `package:flutter_localizations/flutter_localizations.dart`, `package:flutter_test/flutter_test.dart`, `package:http/http.dart` as http, `package:image_picker/image_picker.dart`, `package:supabase_flutter/supabase_flutter.dart`, `../../helpers/test_fixtures.dart`.

Fakes (file-private):

```dart
SupabaseClient _offlineClient({http.Client? httpClient}) => SupabaseClient(
      'http://localhost',
      'anon-key',
      httpClient: httpClient,
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );

enum _Answer { normal, lost, held, timeout, duplicate }

/// A fake server for addProduct: it saves by request id like
/// add_product_with_allergens' p_request_id (#703), then answers per [answers].
class _ServerProductService extends ProductService {
  _ServerProductService(this.answers) : super(_offlineClient());

  final List<_Answer> answers;
  final Map<String, Product> saved = {};
  final List<String?> requestIds = [];
  final List<Completer<Product>> held = [];

  @override
  Future<Product> addProduct({
    required String nameHe,
    String? brandName,
    String? barcode,
    String? ingredients,
    bool isKosher = false,
    List<String> containAllergenIds = const [],
    List<String> mayContainAllergenIds = const [],
    String? imageUrl,
    String? labelPhotoPath,
    String? requestId,
  }) async {
    requestIds.add(requestId);
    final answer = answers.isEmpty ? _Answer.normal : answers.removeAt(0);
    if (answer == _Answer.duplicate) {
      throw const PostgrestException(message: 'duplicate key', code: '23505');
    }
    final product = saved.putIfAbsent(requestId ?? 'none-${saved.length}',
        () => Product(id: 'p-${saved.length + 1}', nameHe: nameHe));
    switch (answer) {
      case _Answer.lost:
        throw http.ClientException(
            'Connection closed before full header was received');
      case _Answer.timeout:
        throw TimeoutException('no answer', const Duration(seconds: 15));
      case _Answer.held:
        final completer = Completer<Product>();
        held.add(completer);
        return completer.future;
      case _Answer.normal:
      case _Answer.duplicate:
        return product;
    }
  }
}

/// Uploads per photo name: a queued [Completer] holds the upload, a queued
/// error fails it, nothing queued succeeds.
class _ScriptedUploader implements ProductPhotoUploader {
  final Map<String, List<Object>> scripts = {};
  final List<String> attempts = [];

  @override
  Future<String> upload(XFile photo) {
    attempts.add(photo.name);
    final queue = scripts[photo.name];
    final script = (queue == null || queue.isEmpty) ? null : queue.removeAt(0);
    if (script is Completer<String>) return script.future;
    if (script != null) return Future<String>.error(script);
    return Future.value('f0000000-0000-4000-8000-000000000000/${photo.name}');
  }
}

/// Records every request and never answers.
class _SilentHttpClient extends http.BaseClient {
  final List<http.Request> requests = [];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    requests.add(request as http.Request);
    return Completer<http.StreamedResponse>().future;
  }
}

XFile _photo(String name) => XFile.fromData(Uint8List(0), name: name, path: name);
```

Helpers inside `main()`:
- `pumpWizard(tester, ProductService service, {ProductPhotoUploader? uploader})` → pumps `MaterialApp(localizationsDelegates: GlobalMaterialLocalizations.delegates, supportedLocales: const [Locale('he')], locale: const Locale('he'), home: AddProductWizard(allergens: TestFixtures.sampleAllergens, productService: service, photoUploader: uploader))`, returns the state.
- `enterName(tester, [String name = 'מוצר בדיקה'])` — enter into `AppKeys.wizardName`, unfocus, pump.
- `openSubmit(tester, state)` — `state.goToStepForTest(4)` then `tester.pump()` + `tester.pump(const Duration(milliseconds: 500))`. (The only helper to change when #740 lands: it then goes to `summaryStep` and ticks `AppKeys.wizardConfirmLabel`.)
- `tapSubmit(tester)` — `ensureVisible` + `tap` on `AppKeys.wizardSubmit`, then `tester.pump()` twice.
- `closeButton(tester)` → `tester.widget<IconButton>(find.widgetWithIcon(IconButton, Icons.close))`.
- `const success = 'המוצר נוסף בהצלחה!';`

Tests (`group('add-product save on a weak connection (#703)')`):

1. `'a save that never answers can be left after a short wait, keeping the input'`: `_ServerProductService([_Answer.held, _Answer.normal])`; enterName; openSubmit; tapSubmit →
   `find.text(AddProductSaveStatus.savingLabel)` one; `find.text(AddProductSaveStatus.stopWaitingLabel)` none; `closeButton(tester).onPressed` isNull.
   `await tester.pump(AddProductSaveController.defaultStopWaitingAfter);` → stop label one; tap it; `tester.pump()` →
   `find.text(AddProductWizardState.stoppedWaitingMessage)` one; `closeButton(tester).onPressed` isNotNull; `find.text('שלב 4 מתוך 4')` one.
   Late answer: `service.held.single.complete(service.saved.values.single); await tester.pumpAndSettle();` → `find.text(success)` nothing.
   Retry: tapSubmit; `pumpAndSettle` → `find.text(success)` one; `service.requestIds` has length 2, both equal and non-null; `service.saved` length 1.
2. `'leaving after stopping ignores the late answer'`: `[_Answer.held]`; enterName; openSubmit; tapSubmit; pump the wait; tap stop; pump → ✕ enabled. Close the wizard by unmounting it (the test host has it as `home`, which `_maybeExitWizard` cannot pop): `await tester.pumpWidget(const SizedBox());` → `find.byType(AddProductWizard)` nothing; then `service.held.single.complete(service.saved.values.single); await tester.pump();` → `tester.takeException()` isNull; `find.text(success)` nothing.
3. `'a lost answer: the retry ends on the success screen and nothing is saved twice'`: `[_Answer.lost, _Answer.normal]`; enterName; openSubmit; tapSubmit → `find.text('אין חיבור לאינטרנט. בדוק את החיבור ונסה שוב.')` one. Then `state.goToStepForTest(1)`, pump, `enterName(tester, 'שם אחר')`, openSubmit, tapSubmit, `pumpAndSettle` → success one; `service.requestIds[0]` equals `service.requestIds[1]` and is not null; `service.saved` length 1.
4. `'a save past its time limit says the connection is weak and keeps everything'`: `[_Answer.timeout]` → `find.text(AddProductWizardState.weakConnectionMessage)` one; ✕ enabled; `find.text('שלב 4 מתוך 4')` one; `state.goToStepForTest(1)` + pump → `find.text('מוצר בדיקה')` one.
5. `'a barcode that belongs to someone else still says it exists'`: `[_Answer.duplicate]` → `find.text('מוצר עם הברקוד הזה כבר קיים')` one.
6. `'the real ProductService gives up on an RPC that never answers'`: `final network = _SilentHttpClient(); final service = ProductService(_offlineClient(httpClient: network), ensureSession: () async {});`; enterName; openSubmit; tapSubmit; `await tester.pump(const SaveTimeouts().request + const Duration(seconds: 1)); await tester.pump();` → weak-connection message one; ✕ enabled; `network.requests.single.url.path` is `'/rest/v1/rpc/add_product_with_allergens'`; `jsonDecode(network.requests.single.body)['p_request_id']` matches the v4 regexp from Task 4 (add `import 'dart:convert';`).
7. For each `slot in ProductPhotoSlot.values` — `'stopping while the ${slot.name} photo uploads keeps the photos and uploads it again on retry'`: `uploader.scripts['${slot.name}.jpg'] = [held]` where `final held = Completer<String>();`; service `_ServerProductService([])`; enterName; `state..selectPhotoForTest(ProductPhotoSlot.front, _photo('front.jpg'))..selectPhotoForTest(ProductPhotoSlot.label, _photo('label.jpg'))`; openSubmit; tapSubmit → `find.text(AddProductSaveStatus.uploadingPhotosLabel)` one; pump the wait; tap stop; pump → stopped message one; `state.photosForTest.photo(ProductPhotoSlot.front)` and `.photo(ProductPhotoSlot.label)` not null; `service.requestIds` empty. Then `held.completeError(TimeoutException('late'))`; pump; tapSubmit; `pumpAndSettle` → success one; `uploader.attempts.where((n) => n == '${slot.name}.jpg')` has length 2; `service.saved` length 1.
8. For each `slot` — `'a ${slot.name} upload past its time limit says the connection is weak'`: `uploader.scripts['${slot.name}.jpg'] = [TimeoutException('no answer')]`; select both; openSubmit; tapSubmit → `find.text(AddProductWizardState.photoTimeoutMessage)` one; `find.text(AddProductWizardState.sendWithoutPhotoLabel)` one; `service.requestIds` empty; the other slot's `uploadedPath` not null; both photos still selected.

- [ ] **Step 2: Run to verify it fails**

Run: `flutter test test/widgets/screens/add_product_save_resilience_test.dart`
Expected: FAIL to compile (missing constants), then — once constants exist — test failures (no status, no stop button).

- [ ] **Step 3: Implement — exactly these hunks in `add_product_screen.dart`**

1. First line: `import 'dart:async';` followed by a blank line.
2. Between `import '../models/user_profile.dart';` and `import '../services/duplicate_barcode_checker.dart';`: `import '../services/add_product_save_controller.dart';`
3. Between `import '../services/scanner_service.dart';` and `import '../widgets/allergen_card.dart';`: `import '../widgets/add_product_save_status.dart';`
4. After `static const String sendWithoutPhotoLabel = 'שליחה בלי התמונה';`: the three constants from Interfaces, each with a one-line `/// … (#703).` doc.
5. After the `_productService` field (`widget.productService ?? ProductService(Supabase.instance.client);`): 
   `/// The save's phase, its stop-waiting offer and the request id every attempt of this wizard sends (#703).`
   `final AddProductSaveController _save = AddProductSaveController();`
6. `_photoError` getter: replace the final `return failed.any(…) ? … : …;` with a local `bool anyFailedWith<T>() => failed.any((slot) => _photos.error(slot) is T);` then unsupported → `photoUnsupportedMessage`, `TimeoutException` → `photoTimeoutMessage`, else `photoUploadFailedMessage`.
7. `dispose()`: after `_nameController.dispose();` add `_save.dispose();`.
8. `_submit()`:
   - Replace `final failed = await _photos.uploadPending(_photoUploader);` with `final failed = await _save.run(AddProductSavePhase.uploadingPhotos, _photos.uploadPending(_photoUploader));` (dart format will split it over lines).
   - In the `if (failed.isNotEmpty)` block, before `setState(() => _isSubmitting = false);`: `_save.end();`
   - Replace `await service.addProduct(` with `final pendingSave = service.addProduct(`; after the `labelPhotoPath: _photos.uploadedPath(ProductPhotoSlot.label),` line add `// Same id on every attempt of this wizard (#703): a retry after a lost answer returns the product the first attempt saved.` and `requestId: _save.requestId,`; after that call's closing `);` add `await _save.run(AddProductSavePhase.saving, pendingSave);`. Do not touch the `nameHe:` … `imageUrl:` lines (PR #740 rewrites `containAllergenIds` / `mayContainAllergenIds`).
   - After the success branch's `if (!mounted) return;`: `_save.end();`
   - In `catch`, after `if (!mounted) return;`: `_save.end();`
   - Leave the validation guards and the `setState(() { _isSubmitting = true; _submitError = null; });` block untouched (PR #737 inserts a guard right above it).
9. `_friendlySubmitError`: first statement `if (error is TimeoutException) return weakConnectionMessage;` with comment `// A request passed its time limit (#703); the request id makes a retry safe.`
10. After `_sendWithoutFailedPhotos()`: 

```dart
  /// "הפסקת המתנה" (#703): the save may still finish on the server, so its
  /// late answer is dropped ([AddProductSaveController.stopWaiting]) and the
  /// wizard unlocks with every input and photo; a retry sends the same
  /// request id and cannot save the product twice.
  void _stopWaiting() {
    _save.stopWaiting();
    setState(() {
      _isSubmitting = false;
      _submitError = stoppedWaitingMessage;
    });
  }
```

11. `_buildStep4()`: insert a third branch into the banner chain, between `_buildSubmitError(_submitError!),` / `const SizedBox(height: AppSpacing.md),` and the closing `],`:

```dart
        ] else if (_isSubmitting) ...[
          // What the save is doing, and after a while "הפסקת המתנה" (#703).
          ListenableBuilder(
            listenable: _save,
            builder: (context, _) => AddProductSaveStatus(
              phase: _save.phase,
              onStopWaiting: _save.canStopWaiting ? _stopWaiting : null,
            ),
          ),
          const SizedBox(height: AppSpacing.md),
```

Update the doc comment of `_onBackPressed` / the ✕ comment only if a sentence becomes false (they stay true: both remain disabled while `_isSubmitting`; "הפסקת המתנה" is the way out).

- [ ] **Step 4: Run the wizard tests**

Run: `flutter test test/widgets/screens/add_product_save_resilience_test.dart test/widgets/screens/add_product_submit_test.dart test/widgets/screens/add_product_photo_upload_test.dart test/widgets/screens/add_product_barcode_validation_test.dart test/widgets/screens/add_product_screen_test.dart test/add_product_test.dart`
Expected: all PASS.

- [ ] **Step 5: Commit**

```bash
git -C <repo> add app/lib/screens/add_product_screen.dart app/test/widgets/screens/add_product_save_resilience_test.dart
git -C <repo> commit -m "fix(add-product): a hanging save can be left and a retry never saves twice (#703)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 7: Goldens and full verification

**Files:** possibly `app/test/goldens/images/add_product__step4_submitting__light__phone.png`, `…__dark__phone.png`. Do not edit `add_product_golden_test.dart` (PR #740 renames its step-4 cases).

- [ ] **Step 1:** `flutter --version` — must be 3.47.7 on Linux, else skip golden regeneration and say so in the PR body.
- [ ] **Step 2:** `flutter test --tags golden test/goldens/add_product_golden_test.dart` — expected: only `add_product step4_submitting light__phone` / `dark__phone` fail (the status line appears under the grid). Any other failure is a regression: fix the code, not the golden.
- [ ] **Step 3:** `flutter test --update-goldens --tags golden test/goldens/add_product_golden_test.dart --plain-name "add_product step4_submitting "` (trailing space: excludes `step4_submit_error`).
- [ ] **Step 4:** Read both regenerated PNGs (Read tool) and confirm "שומרים את המוצר…" sits above the footer, RTL, in the blue tint, light and dark.
- [ ] **Step 5:** `git -C <repo> status --short app/test/goldens` — expected: at most the two `add_product__step4_submitting__*` images.
- [ ] **Step 6:** `flutter pub get`
- [ ] **Step 7:** `flutter analyze lib test` — expected: `No issues found!`
- [ ] **Step 8:** `flutter test --exclude-tags golden` — expected: all pass.
- [ ] **Step 9:** `flutter test --tags golden` — expected: all pass.
- [ ] **Step 10: Commit** (only if Step 5 showed changes)

```bash
git -C <repo> add app/test/goldens/images/add_product__step4_submitting__light__phone.png app/test/goldens/images/add_product__step4_submitting__dark__phone.png
git -C <repo> commit -m "test(goldens): step-4 submitting shows the save status (#703)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 8 (A6): Spec and tracker

**Files:**
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/add-product-step-4-may-contain.md` §5 (after the `| Scroll | …` row only; PR #740 edits the rows above it and appends §7.10 at the end of the file, so neither is touched here)
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` — only the row starting `| add-product step-4 — submit loading + error |` (PR #740 edits the same row; see Risks)

- [ ] **Step 1: Step-4 spec.** With Edit, replace the `| Scroll | Grid taller than viewport | … |` row with itself followed by these rows, then a blank line and the subsection:

```markdown
| Saving | "סיום ושליחה" tapped, the save runs | Spinner in the button; ✕, "חזרה" and system back disabled (#554); a blue status line (`AddProductSaveStatus`) under the grid: "מעלים את התמונות…" while the step-2 photos upload, then "שומרים את המוצר…" (#703) |
| Saving takes long | 8 s after the save started | The status line adds "זה לוקח יותר זמן מהרגיל. אפשר להפסיק לחכות, והפרטים והתמונות יישארו כאן." and the "הפסקת המתנה" button (#703) |
| Stopped waiting | User taps "הפסקת המתנה" | Wizard unlocked on step 4 with every input and photo; banner "הפסקנו לחכות לתשובה. ייתכן שהמוצר כבר נשמר, וניסיון חוזר לא ישמור אותו פעמיים. הפרטים והתמונות נשארו כאן."; a later answer is ignored (#703) |
| No answer in time | A request passes its time limit | Banner "החיבור חלש ולא התקבלה תשובה מהשרת. הפרטים והתמונות נשארו כאן, ואפשר לנסות שוב בלי שהמוצר יישמר פעמיים."; a photo upload: the photo banner "החיבור חלש והעלאת התמונה לא הסתיימה בזמן, והמוצר עוד לא נשלח. אפשר לנסות שוב או לשלוח בלי התמונה." with "נסה שוב" / "שליחה בלי התמונה" (#703) |
| Retry after a lost answer | "סיום ושליחה" again after a failed or stopped save | Same request id; if the first try was saved, the success screen opens and no second product is saved. Someone else's barcode still shows "מוצר עם הברקוד הזה כבר קיים" (#703) |

#### Saving on a weak connection (#703)

- **Time limits:** every request of the save has one: 15 s per request (brand lookup/insert, `add_product_with_allergens`, `product_photo_folder`; the session pre-flight keeps its own 15 s), and a photo upload 15 s + its size at 16 KiB/s, so a ~2 MB label photo still has about 2 minutes on a weak uplink (`SaveTimeouts`).
- **Stop waiting:** after 8 s the user can stop waiting (`AddProductSaveController`). The request is not recalled; its answer is dropped, so it never opens the success screen over what the user is doing, also after the wizard closed.
- **No second product:** the wizard makes one random request id and sends it with every attempt (`p_request_id`). The server claims it in `product_submissions` in the same transaction as the product; a later attempt with the same id returns that product. If the user changed the form between a saved-but-lost attempt and the retry, the first saved content is kept (the community check corrects it).
- **Photos:** an uploaded photo keeps its path, so a retry uploads only what did not finish; a photo whose answer was lost is uploaded again (one unused object may stay in storage).
```

- [ ] **Step 2: Tracker row.** With Edit, replace `a failed submit's error banner is shown) | — | — · golden (#437): \`add_product_golden_test.dart\` (step4_submitting, step4_submit_error),` with:

`a failed submit's error banner is shown; #703: every request of the save has a time limit (15 s; a photo upload 15 s + its size at 16 KiB/s) and a passed limit shows "החיבור חלש…" with all input and photos kept; while saving a status line says "מעלים את התמונות…" / "שומרים את המוצר…" and after 8 s offers "הפסקת המתנה", which unlocks the wizard and drops the late answer; every attempt of one wizard sends the same request id (\`p_request_id\`, \`product_submissions\`), so a retry after a lost answer ends on the success screen and never saves a second product) | — | — · golden (#437): \`add_product_golden_test.dart\` (step4_submitting, step4_submit_error; #703 \`add_product__step4_submitting\` regenerated for the status line),`

(If Task 7 regenerated nothing, write `#703 no golden change` instead of the regenerated note.)

- [ ] **Step 3:** `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs` — expected: no output.
- [ ] **Step 4: Commit**

```bash
git -C <repo> add docs/superpowers/specs/2026-05-19-stitch-screens/add-product-step-4-may-contain.md docs/superpowers/specs/2026-05-19-stitch-screens/index.md
git -C <repo> commit -m "docs(add-product): the save states on a weak connection (#703)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 9 (A7): Drift check

- [ ] `git -C <repo> fetch origin`
- [ ] `git -C <repo> log origin/master..HEAD --oneline` — expected: only this branch's commits (plan + Tasks 1-8). Any foreign commit → STOP, report `STOPPED foreign commits on branch`.
- [ ] `git -C <repo> status --short` — expected: clean apart from the untracked `.claude/jobs/`.

---

### Task 10 (A8): Push and open the PR

- [ ] `git -C <repo> push -u origin agent/issue-703-save-timeouts-retry`
- [ ] Write `/tmp/pr-703-body.md` (Write tool) with: `Closes #703`; a change summary (time limits + values and why; stop waiting after 8 s; request id + `product_submissions` migration `20261228200000_add_product_request_ids.sql`; weak-connection copy; `addBrand` dialog also gets the time limit as a side effect); results of `flutter analyze lib test`, `flutter test --exclude-tags golden`, `flutter test --tags golden` (counts); the regenerated golden images by name (or "none"); the schema parity result and the scratch-stack `check-703.sql` output (or why it did not run); **deploy note:** push the migration to the hosted project (`supabase db push`) before shipping an app build with this change, since the app now sends `p_request_id`; **conflicts:** the "Risks" section below, condensed; last line `🤖 Generated with [Claude Code](https://claude.com/claude-code)`.
- [ ] `gh pr create --base master --repo Maortz/allergy-detector --head agent/issue-703-save-timeouts-retry --title "fix(add-product): a hanging save can be left and a retry never saves twice (#703)" --body-file /tmp/pr-703-body.md`

---

### Task 11 (A9): Hand back the issue

- [ ] `gh issue comment 703 --repo Maortz/allergy-detector --body "Implemented in <PR URL>: time limits on every save request, a stop-waiting button after 8 s, and a request id that makes a retry return the saved product."`
- [ ] `gh issue edit 703 --repo Maortz/allergy-detector --remove-label agent-in-progress`

---

## Risks and merge notes

**PR #740 (#687, summary stage)** and **PR #737 (#713, removed barcode)** edit the same wizard. This plan keeps its `add_product_screen.dart` edits in lines neither PR changes, separated by at least one unchanged line, so git should merge them; the expected conflicts are elsewhere:

| File | Overlap | Resolution for the second to merge |
|---|---|---|
| `add_product_screen.dart` `_submit` | #740 changes the `containAllergenIds:` / `mayContainAllergenIds:` lines inside the `addProduct(` call; #737 adds a `_barcodeRemoved` guard above `setState(() { _isSubmitting = true; …` | Should merge cleanly. If git conflicts: keep #740's `_declaration.contains/mayContain` args AND this PR's `final pendingSave = service.addProduct(` / `requestId: _save.requestId,` / `await _save.run(...)`; keep #737's guard above the untouched `setState`. |
| `add_product_screen.dart` banner chain | #740 moves the chain (`_photoError` / `_submitError`) from `_buildStep4` into `_buildSummary` | If #740 lands first: the `else if (_isSubmitting) ...[ ListenableBuilder(...AddProductSaveStatus...) ]` branch must end up in `_buildSummary`'s chain, not in `_buildStep4`; delete any copy left in step 4. |
| Goldens | #740 replaces `add_product__step4_submitting__*` with `add_product__summary_submitting__*` | Modify/delete conflict on the PNGs: delete the `step4_submitting` images, then regenerate `--plain-name "add_product summary_submitting "` so the summary shows the status line. |
| `index.md` row "add-product step-4 — submit loading + error" | #740 appends to the same row (and #736/#726/#719 edit other rows) | Text conflict on one line: keep both appended notes; the golden list becomes `(summary_submitting, summary_submit_error; …)` with this PR's note. |
| `add-product-step-4-may-contain.md` | #740 edits §5 rows above "Scroll" and appends §7.10 | Should merge; the new rows go after "Scroll". If #740 merged first, say "On the summary (§7.10)" in the "Saving" row. |
| New test file `add_product_save_resilience_test.dart` | none, but after #740 its `openSubmit` must go to `AddProductWizardState.summaryStep` and tap `AppKeys.wizardConfirmLabel` | One helper to update. |
| Test fakes (4 files) | #737 adds `isRemovedBarcode` overrides just above `addProduct`; #740 edits elsewhere | Clean; keep both. |
| `product_service.dart`, `product_service_test.dart` | PR #726 inserts `searchProducts` docs after line 40 and a test group after line 198 | Clean; the constructor edit ends at line 39. |
| `supabase/schema.sql` | #726 inserts `search_products` before line 202; #735/#739 edit lines 45/148-183 | Clean: this plan edits from line 234 down and adds the table after the grant. Migration timestamp `20261228200000` is after #735 (`20261228000000`) and #739 (`20261228100000`). |

Other risks:
- **Signature change:** the 13-argument function is dropped. Installed apps send named params without `p_request_id`; PostgREST resolves them to the 14-argument function through its defaults. The hosted DB must get the migration before an app build that sends `p_request_id` (deploy note in the PR).
- **`.timeout` does not cancel** the HTTP request; a request that later succeeds is made harmless by the request id (product) or leaves an orphan photo object (upload). Deterministic photo paths are out of scope.
- **Never-completing futures** are the controller's way of dropping late answers; they hold only their closures and are garbage-collected with them. Errors of dropped work are consumed by `run`, so no unhandled async errors.
- **Timers in tests:** the stop-waiting timer is cancelled by `end()`, `stopWaiting()` and `dispose()`; golden and widget tests that leave a save pending rely on `dispose()` at tree teardown.
