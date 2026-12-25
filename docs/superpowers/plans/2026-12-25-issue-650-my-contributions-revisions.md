# Issue #650: My Contributions and Community Counters from Product Revisions Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking. In this pipeline the execution agent runs every task inline itself (no sub-agents).

> **Pipeline execution agent:** the branch `agent/issue-650-my-contributions-revisions` already exists (created from up-to-date master) and holds this plan. Execution starts at Task 1. `<repo>` stands for the repository root (your checkout). Substitute your real path when you run a command, but never write it into anything committed or published (code, migration, test, PR body, issue comment). Run ONE shell command per tool call: no `&&`, `;` or `|` chaining of separate commands (a SQL string inside a file may contain `;`; a single `>` or `<` redirection is fine). Flutter/Dart commands run with `env -C <repo>/app ...` (never `cd app`). Never run `supabase db reset`, `just e2e-up` or `scripts/e2e/run.sh` against the shared local stack: they wipe it.

**Goal:** "ביקורות שלי", "היסטוריית תרומות" and the two Community-hub counters read the #645/#646 product revisions instead of `pending_reviews`; own rows only, enforced on the server; counters without the 1000-row limit; a waiting contribution says what it still needs.

**Architecture:** Two new SECURITY DEFINER, STABLE SQL functions, `my_contributions()` and `my_votes()`, return only rows of `auth.uid()` (the caller cannot see `proposer_id` through PostgREST, so the filter must run on the server). `MyReviewsService` calls them by RPC; the models in `user_contribution.dart` map revision states, kinds and votes and compute the Hebrew "what is missing" line. The counters stay two exact-count HEAD requests, now both on `products` (`status = 'checked'` and `is_archived = false`).

**Tech Stack:** Flutter/Dart (`supabase_flutter` RPC + `count(CountOption.exact)`), PostgreSQL / Supabase (plain SQL functions, column grants from #645), `flutter_test` text tests for SQL, goldens (Linux, Flutter 3.47.7).

**Spec:** issue #650; `docs/superpowers/specs/2026-12-24-community-verification-design.md` (§4.2 data, §4.3 rules, §6 row B6). Server objects it builds on: `supabase/migrations/20261225130000_add_product_revisions_and_reputation.sql` (#645) and `supabase/migrations/20261225140000_add_verification_functions.sql` (#646).

## Global Constraints

- Two **trusted** confirmations accept a revision, and the resulting product needs a barcode **and** a label photo (design D2, D6, §4.3 rule 2). "Trusted" = `public.is_trusted_account(voter_id)` (reputation >= 100 or admin).
- `product_revisions.state` is `pending | accepted | rejected | superseded`; `kind` is `create | edit`; `revision_votes.vote` is `confirm | reject` (#645 check constraints).
- Clients may never read another user's id: `proposer_id` has no client column grant; new functions must not return `proposer_id` or `voter_id`.
- Every new function: `security definer set search_path = ''`, every relation `public.`-qualified, EXECUTE revoked from `public, anon` and granted to `authenticated` (same as `review_queue`).
- Migration is idempotent (`create or replace`, revoke before grant) and the same definitions are appended to `supabase/schema.sql`, byte-identical function statements.
- Migration timestamp `20261225160000` (after master's `20261225140000` and open PR #694's `20261225150000`).
- All UI text hard-coded Hebrew, RTL only; colours via `Theme.of(context).colorScheme` / `context.colors`, type via `AppTypography`, spacing via `AppSpacing`; `const` constructors; no business logic in widgets (the "missing" text is computed in the model).
- Out of scope (issue): points, badges, reputation. Do not touch the review queue / `CommunityReviewController.fetchPending/approve/reject` (#649) or drop `pending_reviews` (#626).
- Do not edit `app/lib/screens/main_container.dart`, `app/test/a11y/ux_guidelines_test.dart`, `app/test/a11y/ux_known_issues.dart` (open PRs #691/#695 edit `main_container.dart`; the screens' constructor signatures stay the same, so no caller changes are needed).

## Decisions taken in this plan (state them in the PR body)

1. **"My reviews" excludes the user's own proposals.** `add_product_with_allergens` and `propose_product_correction` store the proposer's own `confirm` vote (#646). Those products belong to "היסטוריית תרומות"; "ביקורות שלי" lists only votes on other people's revisions (`r.proposer_id is distinct from auth.uid()`).
2. **`superseded` is shown as a fourth, neutral state "הוחלף"** (grey pill). The issue names waiting/approved/rejected; a superseded revision was neither accepted nor rejected by voters (design §4.3), so showing it as either would be false.
3. **The counters keep their labels** ("אומתו בהצלחה" = checked, non-archived products; "מוצרים נוספו" = all non-archived products) and the `({int verified, int added})` record names, so `main_container.dart` is untouched. Until #649 replaces the old approval path (which writes only `verified`), a product approved there does not raise "אומתו בהצלחה"; this is expected.
4. **The "missing" line** is shown only for waiting (pending) contributions: `חסר: ` + the parts joined with `, ` in the order ברקוד, תמונת תווית, then `אישור אחד` (1 missing trusted confirmation) or `N אישורים` (N >= 2).

## Review Focus

1. Another signed-in user's contributions or votes must never come back. Pinned by the rolled-back SQL check in Task 1 (U3 sees none of U1's rows) and the text test on the `where` clauses.
2. A guest with no session yet (before `AuthService.ensureSession`) must see the empty state, not an error (anon has no EXECUTE, so an RPC would raise 42501). Pinned by the service test "without a session" in Task 2.
3. Archived (removed/merged) products must not inflate either counter. Pinned by the controller test asserting `is_archived=eq.false` on both HEAD requests in Task 4.
4. A superseded revision must not read as rejected or approved. Pinned by the model test and the contribution-history widget test (Tasks 2, 3).
5. A pending revision that already has 2+ trusted confirmations and a barcode and label photo (not yet decided) must not print an empty "חסר: " line. Pinned by the model test `missingLabelHe is null when nothing is missing` in Task 2.

## Risks / overlaps with open PRs

- `supabase/schema.sql`: PR #694 edits it near line 141 and inside `add_product_with_allergens` / `propose_product_correction`. This plan only **appends at the end of the file**, so no textual conflict is expected.
- `supabase/migrations/`: #694 adds `20261225150000_validate_product_barcodes.sql`; ours is `20261225160000_...`, sorts after it.
- `docs/superpowers/specs/2026-05-19-stitch-screens/index.md`: PRs #691, #694, #695 also edit it (search-scan, add-product, home rows). This plan edits only the Community Hub row (row 11) and the MyReviewsScreen / ContributionHistoryScreen rows in §5. A rebase conflict is possible only if a row's line was rewrapped; resolve by keeping both texts.
- Goldens: only `my_reviews__populated__*` and `contribution_history__populated__*` (8 images) change. No open PR touches them.
- `app/integration_test/support/suite_c/suite_c_data.dart` is edited by #694 (its `myr01Barcode` is an in-store prefix that #694 starts refusing); this plan does not touch that file.
- E2E suites are not run locally (they would reset the shared stack). The PR body says so.

---

## File Structure

| File | Responsibility |
|---|---|
| Create `supabase/migrations/20261225160000_add_my_contributions_functions.sql` | `my_contributions()`, `my_votes()` + grants |
| Modify `supabase/schema.sql` (append at end) | Same two functions + grants |
| Create `app/test/tool/my_contributions_schema_test.dart` | Text test: parity, security, own-rows filters, no user ids, grants |
| Modify `app/lib/models/user_contribution.dart` | Revision status/kind/vote enums, `ProductContribution` (+ missing line), `MyReview` (vote) |
| Modify `app/lib/services/my_reviews_service.dart` | RPC calls, session guard, test seam |
| Create `app/test/unit/services/my_reviews_service_test.dart` | RPC path + mapping + no-session |
| Modify `app/test/unit/models/user_contribution_test.dart` | New mapping + missing-line tests |
| Modify `app/lib/widgets/contribution_status_pill.dart` | `superseded` case, new `ReviewVotePill`, shared private `_Pill` |
| Modify `app/lib/screens/my_reviews_screen.dart` | Vote pill, reason, voted time |
| Modify `app/lib/screens/contribution_history_screen.dart` | Kind label, missing line |
| Modify `app/test/widgets/screens/my_reviews_screen_test.dart`, `contribution_history_screen_test.dart` | Updated expectations |
| Modify `app/test/goldens/support/golden_fixtures.dart` | New fixture rows |
| Regenerate 8 `app/test/goldens/images/{my_reviews,contribution_history}__populated__*.png` | Goldens |
| Modify `app/lib/services/community_review_controller.dart` (`fetchStats` only) | Counters on `products` |
| Modify `app/lib/screens/community_screen.dart` (two doc comments) | Doc accuracy |
| Modify `app/test/unit/services/community_review_controller_test.dart` (fetchStats group) | Counter requests |
| Modify `app/integration_test/suite_c_test.dart`, `support/suite_c/suite_c_db.dart`, `support/suite_c/suite_c_shots.dart`, `support/pages/settings_page.dart`, `docs/testing/e2e-suite-c.md` | E2E MYR-01 + CMR-01 follow the new sources |
| Modify `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` (3 rows), `community-hub.md` §6.2 | A6 docs |

---

### Task 1: Server functions `my_contributions()` and `my_votes()`

**Files:**
- Create: `supabase/migrations/20261225160000_add_my_contributions_functions.sql`
- Modify: `supabase/schema.sql` (append after the last line, `grant execute on function public.review_queue(integer) to authenticated;`)
- Test: `app/test/tool/my_contributions_schema_test.dart`

**Interfaces:**
- Produces (RPC, `authenticated` only):
  - `public.my_contributions()` returns rows with keys `revision_id uuid, product_id uuid, kind text, state text, created_at timestamptz, product_name_he text, brand_name_he text, image_url text, has_barcode boolean, has_label_photo boolean, trusted_confirmations integer`, newest first.
  - `public.my_votes()` returns rows with keys `vote_id uuid, revision_id uuid, product_id uuid, kind text, revision_state text, vote text, reason text, voted_at timestamptz, product_name_he text, brand_name_he text, image_url text`, newest first.

- [ ] **Step 1: Write the failing text test** `app/test/tool/my_contributions_schema_test.dart`

Copy the helpers `_read`, `_code` and `_function` verbatim from `app/test/tool/verification_functions_schema_test.dart` (lines 22–39) and import `../../tool/schema_parity.dart`. Header comment: `// Issue #650: my_contributions() and my_votes() return only the caller's own revisions and votes (community-verification design 4.2/4.3). schema.sql and the migration define them identically; behaviour is checked in a rolled-back transaction (PR body).`

```dart
const _schemaPath = '../supabase/schema.sql';
const _migrationPath =
    '../supabase/migrations/20261225160000_add_my_contributions_functions.sql';
const _functions = ['my_contributions', 'my_votes'];

/// The `returns table ( ... )` column list of [fn], normalised by [_code].
String _returns(String fn) => RegExp(r'returns table \((.*?)\) language')
    .firstMatch(_code(fn))!
    .group(1)!;

void main() {
  late final String schema;
  late final String migration;
  setUpAll(() {
    schema = _read(_schemaPath);
    migration = _read(_migrationPath);
  });

  test('the migration declares exactly the two functions', () {
    expect(parseDeclarations(migration),
        {'function|my_contributions', 'function|my_votes'});
  });

  test('schema.sql and the migration define each function identically', () {
    for (final name in _functions) {
      expect(_function(schema, name), _function(migration, name), reason: name);
    }
  });

  test('both are STABLE SECURITY DEFINER with an empty search_path', () {
    for (final name in _functions) {
      expect(_code(_function(migration, name)),
          contains("language sql stable security definer set search_path = ''"),
          reason: name);
    }
  });

  test('neither returns a user id', () {
    for (final name in _functions) {
      final columns = _returns(_function(migration, name));
      expect(columns, isNot(contains('proposer_id')), reason: name);
      expect(columns, isNot(contains('voter_id')), reason: name);
    }
  });

  test('my_contributions returns only the caller revisions, newest first', () {
    final fn = _code(_function(migration, 'my_contributions'));
    expect(fn, contains('where auth.uid() is not null and r.proposer_id = auth.uid() '
        'order by r.created_at desc, r.id desc;'));
    expect(fn, contains('public.is_trusted_account(v.voter_id)'));
    expect(fn, contains("r.changes ? 'barcode'"));
    expect(fn, contains("r.changes ? 'label_photo_path'"));
  });

  test('my_votes returns only the caller votes on other people revisions', () {
    final fn = _code(_function(migration, 'my_votes'));
    expect(fn, contains('where auth.uid() is not null and v.voter_id = auth.uid() '
        'and r.proposer_id is distinct from auth.uid() '
        'order by v.created_at desc, v.id desc;'));
  });

  test('only signed-in sessions may call them', () {
    for (final sql in [schema, migration]) {
      final code = _code(sql);
      for (final name in _functions) {
        final revoke = code.indexOf(
            'revoke execute on function public.$name() from public, anon;');
        final grant = code.indexOf(
            'grant execute on function public.$name() to authenticated;');
        expect(revoke, isNonNegative, reason: name);
        expect(grant, greaterThan(revoke), reason: name);
      }
    }
  });

  test('schema.sql defines them after review_queue (sql bodies are checked '
      'when created)', () {
    final code = _code(schema);
    final queue = code.indexOf('create or replace function public.review_queue(');
    expect(queue, isNonNegative);
    for (final name in _functions) {
      expect(code.indexOf('create or replace function public.$name('),
          greaterThan(queue), reason: name);
    }
  });
}
```

- [ ] **Step 2: Run it to verify it fails**

Run: `env -C <repo>/app flutter test test/tool/my_contributions_schema_test.dart`
Expected: FAIL (`PathNotFoundException` for the migration file).

- [ ] **Step 3: Write the migration** `supabase/migrations/20261225160000_add_my_contributions_functions.sql`

Header comment (plain language): issue #650; the caller's own contributions and votes for "היסטוריית תרומות" and "ביקורות שלי", read from `product_revisions` / `revision_votes` (#645/#646) instead of `pending_reviews`; SECURITY DEFINER because clients cannot read `proposer_id` (column grant, #645), so the own-rows filter must run on the server; no user id is returned; `my_votes` leaves out the proposer's own confirmation of their revisions (those are contributions); `has_barcode` / `has_label_photo` are the values of the product after the revision's changes, like `revision_result_complete`; `trusted_confirmations` counts only votes that can decide; idempotent; kept in sync with `supabase/schema.sql`. Then exactly this SQL (the text test pins its shape; whitespace may differ only in comments):

```sql
create or replace function public.my_contributions()
returns table (
  revision_id uuid,
  product_id uuid,
  kind text,
  state text,
  created_at timestamptz,
  product_name_he text,
  brand_name_he text,
  image_url text,
  has_barcode boolean,
  has_label_photo boolean,
  trusted_confirmations integer
)
language sql
stable
security definer set search_path = ''
as $$
  select
    r.id,
    r.product_id,
    r.kind,
    r.state,
    r.created_at,
    p.name_he,
    b.name_he,
    p.image_url,
    nullif(btrim(case when r.changes ? 'barcode'
                      then r.changes ->> 'barcode'
                      else p.barcode end), '') is not null,
    nullif(btrim(case when r.changes ? 'label_photo_path'
                      then r.changes ->> 'label_photo_path'
                      else p.label_photo_path end), '') is not null,
    (select count(*) from public.revision_votes v
      where v.revision_id = r.id and v.vote = 'confirm'
        and public.is_trusted_account(v.voter_id))::integer
  from public.product_revisions r
  join public.products p on p.id = r.product_id
  left join public.brands b on b.id = p.brand_id
  where auth.uid() is not null
    and r.proposer_id = auth.uid()
  order by r.created_at desc, r.id desc;
$$;

revoke execute on function public.my_contributions() from public, anon;
grant execute on function public.my_contributions() to authenticated;

create or replace function public.my_votes()
returns table (
  vote_id uuid,
  revision_id uuid,
  product_id uuid,
  kind text,
  revision_state text,
  vote text,
  reason text,
  voted_at timestamptz,
  product_name_he text,
  brand_name_he text,
  image_url text
)
language sql
stable
security definer set search_path = ''
as $$
  select
    v.id,
    r.id,
    r.product_id,
    r.kind,
    r.state,
    v.vote,
    v.reason,
    v.created_at,
    p.name_he,
    b.name_he,
    p.image_url
  from public.revision_votes v
  join public.product_revisions r on r.id = v.revision_id
  join public.products p on p.id = r.product_id
  left join public.brands b on b.id = p.brand_id
  where auth.uid() is not null
    and v.voter_id = auth.uid()
    and r.proposer_id is distinct from auth.uid()
  order by v.created_at desc, v.id desc;
$$;

revoke execute on function public.my_votes() from public, anon;
grant execute on function public.my_votes() to authenticated;
```

- [ ] **Step 4: Append the same to `supabase/schema.sql`**

At the very end, add a section header in the file's style:

```sql
-- ---------------------------------------------------------------------------
-- The caller's own contributions and votes (issue #650).
--
-- my_contributions() backs "היסטוריית תרומות": every revision the caller
-- proposed, with what a waiting one still needs. my_votes() backs "ביקורות
-- שלי": the caller's votes on other people's revisions. Own rows only,
-- enforced here (clients cannot read proposer_id); no user id is returned.
--
-- Migration: supabase/migrations/20261225160000_add_my_contributions_functions.sql (issue #650).
-- ---------------------------------------------------------------------------
```

followed by the two `create or replace function` statements and their revoke/grant lines copied byte-for-byte from the migration.

- [ ] **Step 5: Run the text test**

Run: `env -C <repo>/app flutter test test/tool/my_contributions_schema_test.dart`
Expected: PASS (8 tests).

Run: `env -C <repo>/app flutter test test/tool/`
Expected: all pass (the #645/#646 tests and the parity test are unaffected).

- [ ] **Step 6: Behaviour check in one rolled-back transaction on the shared local stack**

The shared stack (`supabase_db_allergy-detector`) does not have #645/#646 applied, so the check applies #645, #646 and this migration (twice, for idempotency) inside one transaction and rolls everything back.

Run: `mkdir -p /tmp/issue-650-sql`

Write `/tmp/issue-650-sql/head.sql` (Write tool):

```sql
\set ON_ERROR_STOP on
\o /dev/null
begin;
```

Write `/tmp/issue-650-sql/tail.sql` (Write tool) with exactly this content:

```sql
-- Issue #650 check. Every check prints `OK <n>` or aborts; then rolls back.
insert into auth.users (id, aud, role, email, is_anonymous) values
  ('65000000-0000-4000-8000-000000000001', 'authenticated', 'authenticated', 'u1-650@example.test', false),
  ('65000000-0000-4000-8000-000000000002', 'authenticated', 'authenticated', 'u2-650@example.test', false),
  ('65000000-0000-4000-8000-000000000003', 'authenticated', 'authenticated', 'u3-650@example.test', false);
update public.profiles set reputation = 500
  where id in ('65000000-0000-4000-8000-000000000001', '65000000-0000-4000-8000-000000000002');

insert into public.products (id, name_he, barcode, label_photo_path) values
  ('65000000-0000-4000-8000-0000000000a1', 'product 650 A', '6500000000001', null),
  ('65000000-0000-4000-8000-0000000000b1', 'product 650 B', '6500000000002', 'labels/650-b.jpg');

insert into public.product_revisions (id, product_id, kind, changes, proposer_id, state, created_at, decided_at) values
  ('65000000-0000-4000-8000-0000000000a2', '65000000-0000-4000-8000-0000000000a1', 'create',
   '{"name_he": "product 650 A", "barcode": "6500000000001"}', '65000000-0000-4000-8000-000000000001',
   'pending', now() - interval '3 hours', null),
  ('65000000-0000-4000-8000-0000000000a3', '65000000-0000-4000-8000-0000000000a1', 'edit',
   '{"name_he": "product 650 A2"}', '65000000-0000-4000-8000-000000000001',
   'rejected', now() - interval '2 hours', now()),
  ('65000000-0000-4000-8000-0000000000b2', '65000000-0000-4000-8000-0000000000b1', 'create',
   '{"barcode": "6500000000002", "label_photo_path": "labels/650-b.jpg"}', '65000000-0000-4000-8000-000000000002',
   'pending', now() - interval '1 hour', null);

insert into public.revision_votes (revision_id, voter_id, vote, reason, created_at) values
  ('65000000-0000-4000-8000-0000000000a2', '65000000-0000-4000-8000-000000000001', 'confirm', null, now() - interval '3 hours'),
  ('65000000-0000-4000-8000-0000000000a2', '65000000-0000-4000-8000-000000000003', 'confirm', null, now() - interval '150 minutes'),
  ('65000000-0000-4000-8000-0000000000b2', '65000000-0000-4000-8000-000000000002', 'confirm', null, now() - interval '1 hour'),
  ('65000000-0000-4000-8000-0000000000b2', '65000000-0000-4000-8000-000000000001', 'reject', 'wrong label', now() - interval '30 minutes');

set local role anon;
select set_config('request.jwt.claims', '{"role": "anon"}', true);
do $$
begin
  begin
    perform public.my_contributions();
    raise exception 'FAIL 1: anon called my_contributions';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.my_votes();
    raise exception 'FAIL 1: anon called my_votes';
  exception when insufficient_privilege then null;
  end;
  raise notice 'OK 1 anon: both functions refused with 42501';
end $$;

reset role;
set local role authenticated;

select set_config('request.jwt.claims', '{"sub": "65000000-0000-4000-8000-000000000001", "role": "authenticated"}', true);
do $$
declare
  c jsonb := coalesce((select jsonb_agg(to_jsonb(x)) from public.my_contributions() x), '[]');
  v jsonb := coalesce((select jsonb_agg(to_jsonb(x)) from public.my_votes() x), '[]');
begin
  assert jsonb_array_length(c) = 2, 'U1 has two revisions';
  assert c -> 0 ->> 'revision_id' = '65000000-0000-4000-8000-0000000000a3'
     and c -> 0 ->> 'state' = 'rejected' and c -> 0 ->> 'kind' = 'edit', 'newest first: the rejected edit';
  assert c -> 1 ->> 'revision_id' = '65000000-0000-4000-8000-0000000000a2'
     and c -> 1 ->> 'state' = 'pending' and c -> 1 ->> 'product_name_he' = 'product 650 A', 'then the pending create';
  assert (c -> 1 ->> 'has_barcode')::boolean and not (c -> 1 ->> 'has_label_photo')::boolean, 'A: barcode, no label photo';
  assert (c -> 1 ->> 'trusted_confirmations')::int = 1, 'only the trusted confirmation counts';
  assert not (c -> 0 ? 'proposer_id') and not (c -> 0 ? 'voter_id'), 'no user id';
  raise notice 'OK 2 U1 contributions: own two, newest first, missing label photo, 1 trusted confirmation';
  assert jsonb_array_length(v) = 1, 'U1 voted on one other revision (own confirmation left out)';
  assert v -> 0 ->> 'revision_id' = '65000000-0000-4000-8000-0000000000b2'
     and v -> 0 ->> 'vote' = 'reject' and v -> 0 ->> 'reason' = 'wrong label'
     and v -> 0 ->> 'product_name_he' = 'product 650 B', 'the rejection of B';
  raise notice 'OK 3 U1 votes: only the vote on B';
end $$;

select set_config('request.jwt.claims', '{"sub": "65000000-0000-4000-8000-000000000003", "role": "authenticated"}', true);
do $$
declare
  c jsonb := coalesce((select jsonb_agg(to_jsonb(x)) from public.my_contributions() x), '[]');
  v jsonb := coalesce((select jsonb_agg(to_jsonb(x)) from public.my_votes() x), '[]');
begin
  assert jsonb_array_length(c) = 0, 'U3 sees none of U1 or U2 revisions';
  assert jsonb_array_length(v) = 1 and v -> 0 ->> 'vote' = 'confirm'
     and v -> 0 ->> 'revision_id' = '65000000-0000-4000-8000-0000000000a2', 'U3 sees its own confirm on A';
  raise notice 'OK 4 U3: no foreign rows, own vote only';
end $$;

select set_config('request.jwt.claims', '{"sub": "65000000-0000-4000-8000-000000000002", "role": "authenticated"}', true);
do $$
declare
  c jsonb := coalesce((select jsonb_agg(to_jsonb(x)) from public.my_contributions() x), '[]');
  v jsonb := coalesce((select jsonb_agg(to_jsonb(x)) from public.my_votes() x), '[]');
begin
  assert jsonb_array_length(c) = 1 and c -> 0 ->> 'revision_id' = '65000000-0000-4000-8000-0000000000b2', 'U2 has B';
  assert (c -> 0 ->> 'has_barcode')::boolean and (c -> 0 ->> 'has_label_photo')::boolean
     and (c -> 0 ->> 'trusted_confirmations')::int = 1, 'B complete, 1 trusted confirmation (the reject does not count)';
  assert jsonb_array_length(v) = 0, 'U2 own confirmation is not a review';
  raise notice 'OK 5 U2: own revision, no reviews';
end $$;

reset role;
rollback;
```

Run: `cat /tmp/issue-650-sql/head.sql <repo>/supabase/migrations/20261225130000_add_product_revisions_and_reputation.sql <repo>/supabase/migrations/20261225140000_add_verification_functions.sql <repo>/supabase/migrations/20261225160000_add_my_contributions_functions.sql <repo>/supabase/migrations/20261225160000_add_my_contributions_functions.sql /tmp/issue-650-sql/tail.sql > /tmp/issue-650-sql/check_650.sql`

Run: `docker exec -i supabase_db_allergy-detector psql -U postgres -d postgres -q -f - < /tmp/issue-650-sql/check_650.sql`
Expected: exit 0; output contains `OK 1` … `OK 5` (plus a harmless `NOTICE: function public.add_product_with_allergens(...) does not exist, skipping` or similar). Any `FAIL`/`assert` error means the SQL is wrong: fix the migration and schema.sql identically, re-run Steps 5–6.

Run: `docker exec supabase_db_allergy-detector psql -U postgres -d postgres -At -c "select to_regprocedure('public.my_votes()') is null, to_regclass('public.product_revisions') is null"`
Expected: `t|t` (everything rolled back; the shared stack is unchanged). Keep the `OK` lines for the PR body.

- [ ] **Step 7: Commit**

```bash
git -C <repo> add supabase/migrations/20261225160000_add_my_contributions_functions.sql supabase/schema.sql app/test/tool/my_contributions_schema_test.dart
git -C <repo> commit -m "feat(db): my_contributions and my_votes return the caller's own revisions and votes (#650)" -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"
```

---

### Task 2: Models and service read the new functions

**Files:**
- Modify: `app/lib/models/user_contribution.dart` (whole file except `relativeTimeHe`, which stays unchanged)
- Modify: `app/lib/services/my_reviews_service.dart`
- Test: `app/test/unit/models/user_contribution_test.dart` (replace the `ContributionStatus`, `MyReview` and `ProductContribution` groups; keep `relativeTimeHe` group)
- Test (create): `app/test/unit/services/my_reviews_service_test.dart`

**Interfaces:**
- Consumes: Task 1 RPC row keys.
- Produces (in `user_contribution.dart`):
  - `const int kTrustedConfirmationsToCheck = 2;`
  - `enum ContributionStatus { pending, approved, rejected, superseded }` with `static ContributionStatus fromWire(String?)` (`'accepted'`→approved, `'rejected'`→rejected, `'superseded'`→superseded, anything else→pending) and `String get labelHe` (`'ממתין לאישור'`, `'אושר'`, `'נדחה'`, `'הוחלף'`).
  - `enum ContributionKind { create, edit }` with `fromWire(String?)` (`'edit'`→edit, else create) and `labelHe` (`'מוצר חדש'`, `'תיקון'`).
  - `enum ReviewVote { confirm, reject }` with `fromWire(String?)` (`'reject'`→reject, else confirm) and `labelHe` (`'אישרת'`, `'דחית'`).
  - `class ProductContribution` — `const` ctor `{required String id, required String productId, ContributionKind kind = ContributionKind.create, required String productName, String? brandName, String? imageUrl, required ContributionStatus status, required DateTime submittedAt, bool hasBarcode = true, bool hasLabelPhoto = true, int trustedConfirmations = 0}`; `factory ProductContribution.fromJson(Map<String, dynamic>)` from a `my_contributions()` row (`revision_id`, `product_id`, `kind`, `state`, `created_at`, `product_name_he` (null → `'מוצר ללא שם'`), `brand_name_he`, `image_url`, `has_barcode` / `has_label_photo` (null → false), `trusted_confirmations` (`num?` → int, null → 0)); `List<String> get missing`; `String? get missingLabelHe`.
  - `class MyReview` — `const` ctor `{required String id, required String productId, required String productName, String? brandName, String? imageUrl, required ReviewVote vote, String? reason, required DateTime votedAt}`; `factory MyReview.fromJson` from a `my_votes()` row (`vote_id`, `product_id`, `product_name_he` (null → `'מוצר ללא שם'`), `brand_name_he`, `image_url`, `vote`, `reason` (trimmed, blank → null), `voted_at`).
  - `MyReviewsService(SupabaseClient client, {String? Function()? currentUserId})` — default `currentUserId` reads `client.auth.currentUser?.id`; `Future<List<MyReview>> fetchMyReviews()` calls `rpc('my_votes')`; `Future<List<ProductContribution>> fetchContributions()` calls `rpc('my_contributions')`; both return `const []` without calling the server when `currentUserId()` is null.

`missing` (only when `status == ContributionStatus.pending`, else `const []`), in this order: `'ברקוד'` if `!hasBarcode`; `'תמונת תווית'` if `!hasLabelPhoto`; with `needed = kTrustedConfirmationsToCheck - trustedConfirmations`: `'אישור אחד'` if `needed == 1`, `'$needed אישורים'` if `needed >= 2`. `missingLabelHe` = `null` when `missing` is empty, else `'חסר: ${missing.join(', ')}'`.

- [ ] **Step 1: Write the failing model tests** (in `user_contribution_test.dart`)

```dart
group('ContributionStatus.fromWire (product_revisions.state)', () {
  test('maps revision states', () {
    expect(ContributionStatus.fromWire('pending'), ContributionStatus.pending);
    expect(ContributionStatus.fromWire('accepted'), ContributionStatus.approved);
    expect(ContributionStatus.fromWire('rejected'), ContributionStatus.rejected);
    expect(ContributionStatus.fromWire('superseded'), ContributionStatus.superseded);
  });
  test('falls back to pending for unknown / null', () {
    expect(ContributionStatus.fromWire(null), ContributionStatus.pending);
    expect(ContributionStatus.fromWire('???'), ContributionStatus.pending);
  });
  test('Hebrew labels', () {
    expect(ContributionStatus.values.map((s) => s.labelHe),
        ['ממתין לאישור', 'אושר', 'נדחה', 'הוחלף']);
  });
});

test('ContributionKind and ReviewVote map wire values and labels', () {
  expect(ContributionKind.fromWire('edit'), ContributionKind.edit);
  expect(ContributionKind.fromWire('create'), ContributionKind.create);
  expect(ContributionKind.create.labelHe, 'מוצר חדש');
  expect(ContributionKind.edit.labelHe, 'תיקון');
  expect(ReviewVote.fromWire('reject'), ReviewVote.reject);
  expect(ReviewVote.fromWire('confirm'), ReviewVote.confirm);
  expect(ReviewVote.confirm.labelHe, 'אישרת');
  expect(ReviewVote.reject.labelHe, 'דחית');
});

group('ProductContribution', () {
  test('fromJson hydrates a my_contributions row', () {
    final c = ProductContribution.fromJson({
      'revision_id': 'r1', 'product_id': 'p1', 'kind': 'edit', 'state': 'pending',
      'created_at': '2026-06-14T09:00:00Z', 'product_name_he': 'לחם',
      'brand_name_he': 'מאפיה', 'image_url': null, 'has_barcode': true,
      'has_label_photo': false, 'trusted_confirmations': 1,
    });
    expect(c.id, 'r1');
    expect(c.productId, 'p1');
    expect(c.kind, ContributionKind.edit);
    expect(c.status, ContributionStatus.pending);
    expect(c.productName, 'לחם');
    expect(c.brandName, 'מאפיה');
    expect(c.hasBarcode, isTrue);
    expect(c.hasLabelPhoto, isFalse);
    expect(c.trustedConfirmations, 1);
    expect(c.submittedAt.toUtc(), DateTime.utc(2026, 6, 14, 9));
  });

  test('fromJson falls back for a missing name and flags', () {
    final c = ProductContribution.fromJson({
      'revision_id': 'r2', 'product_id': 'p2', 'kind': 'create', 'state': 'accepted',
      'created_at': '2026-06-14T09:00:00Z', 'product_name_he': null,
      'has_barcode': null, 'has_label_photo': null, 'trusted_confirmations': null,
    });
    expect(c.productName, 'מוצר ללא שם');
    expect(c.hasBarcode, isFalse);
    expect(c.trustedConfirmations, 0);
  });

  ProductContribution pending({bool barcode = true, bool photo = true, int trusted = 0,
          ContributionStatus status = ContributionStatus.pending}) =>
      ProductContribution(id: 'x', productId: 'p', productName: 'מוצר', status: status,
          submittedAt: DateTime.utc(2026), hasBarcode: barcode, hasLabelPhoto: photo,
          trustedConfirmations: trusted);

  test('a waiting product lists everything it still needs', () {
    expect(pending(barcode: false, photo: false).missingLabelHe,
        'חסר: ברקוד, תמונת תווית, 2 אישורים');
    expect(pending(trusted: 1).missingLabelHe, 'חסר: אישור אחד');
    expect(pending(photo: false, trusted: 2).missingLabelHe, 'חסר: תמונת תווית');
  });

  test('missingLabelHe is null when nothing is missing or not waiting', () {
    expect(pending(trusted: 3).missingLabelHe, isNull);
    expect(pending(photo: false, status: ContributionStatus.approved).missingLabelHe, isNull);
    expect(pending(barcode: false, status: ContributionStatus.superseded).missing, isEmpty);
  });
});

group('MyReview.fromJson', () {
  test('hydrates a my_votes row', () {
    final r = MyReview.fromJson({
      'vote_id': 'v1', 'revision_id': 'r1', 'product_id': 'p1', 'kind': 'create',
      'revision_state': 'pending', 'vote': 'reject', 'reason': '  התווית שונה  ',
      'voted_at': '2026-06-14T09:00:00Z', 'product_name_he': 'יוגורט סויה',
      'brand_name_he': 'טבעי', 'image_url': 'http://x/i.png',
    });
    expect(r.id, 'v1');
    expect(r.productId, 'p1');
    expect(r.vote, ReviewVote.reject);
    expect(r.reason, 'התווית שונה');
    expect(r.productName, 'יוגורט סויה');
    expect(r.brandName, 'טבעי');
    expect(r.imageUrl, 'http://x/i.png');
    expect(r.votedAt.toUtc(), DateTime.utc(2026, 6, 14, 9));
  });
  test('a blank reason is null and a missing name falls back', () {
    final r = MyReview.fromJson({
      'vote_id': 'v2', 'product_id': 'p2', 'vote': 'confirm', 'reason': '   ',
      'voted_at': '2026-06-14T09:00:00Z', 'product_name_he': null,
    });
    expect(r.vote, ReviewVote.confirm);
    expect(r.reason, isNull);
    expect(r.productName, 'מוצר ללא שם');
  });
});
```

- [ ] **Step 2: Write the failing service test** `app/test/unit/services/my_reviews_service_test.dart`

Copy the `_RecordingHttpClient` class from `app/test/unit/services/community_review_controller_test.dart` (lines 14–53, with its `package:http/http.dart as http` import). Add `SupabaseClient _client(_RecordingHttpClient recorder) => SupabaseClient('http://localhost', 'anon-key', httpClient: recorder, authOptions: const AuthClientOptions(autoRefreshToken: false));`. Name local recorders `recorder` (not `http`, which would shadow the import alias). Tests:

```dart
test('fetchContributions calls the my_contributions RPC and maps the rows', () async {
  final recorder = _RecordingHttpClient((_) => jsonEncode([{
        'revision_id': 'r1', 'product_id': 'p1', 'kind': 'create', 'state': 'pending',
        'created_at': '2026-06-14T09:00:00Z', 'product_name_he': 'לחם',
        'brand_name_he': null, 'image_url': null, 'has_barcode': true,
        'has_label_photo': false, 'trusted_confirmations': 0,
      }]));
  final service = MyReviewsService(_client(recorder), currentUserId: () => 'u1');
  final result = await service.fetchContributions();
  expect(recorder.lastRequest.method, 'POST');
  expect(recorder.lastRequest.url.path, endsWith('/rest/v1/rpc/my_contributions'));
  expect(result.single.id, 'r1');
  expect(result.single.missingLabelHe, 'חסר: תמונת תווית, 2 אישורים');
});

test('fetchMyReviews calls the my_votes RPC and maps the rows', () async {
  final recorder = _RecordingHttpClient((_) => jsonEncode([{
        'vote_id': 'v1', 'revision_id': 'r9', 'product_id': 'p9', 'kind': 'create',
        'revision_state': 'pending', 'vote': 'confirm', 'reason': null,
        'voted_at': '2026-06-14T09:00:00Z', 'product_name_he': 'חומוס',
        'brand_name_he': 'צבר', 'image_url': null,
      }]));
  final service = MyReviewsService(_client(recorder), currentUserId: () => 'u1');
  final result = await service.fetchMyReviews();
  expect(recorder.lastRequest.method, 'POST');
  expect(recorder.lastRequest.url.path, endsWith('/rest/v1/rpc/my_votes'));
  expect(result.single.id, 'v1');
  expect(result.single.vote, ReviewVote.confirm);
  expect(result.single.productName, 'חומוס');
});

test('without a session neither RPC is called and the lists are empty', () async {
  final recorder = _RecordingHttpClient((_) => '[]');
  final service = MyReviewsService(_client(recorder), currentUserId: () => null);
  expect(await service.fetchContributions(), isEmpty);
  expect(await service.fetchMyReviews(), isEmpty);
  expect(recorder.requests, isEmpty);
});

test('nothing reads pending_reviews', () async {
  final recorder = _RecordingHttpClient((_) => '[]');
  final service = MyReviewsService(_client(recorder), currentUserId: () => 'u1');
  await service.fetchContributions();
  await service.fetchMyReviews();
  expect(recorder.requests.map((r) => r.url.path),
      everyElement(isNot(contains('pending_reviews'))));
});
```

- [ ] **Step 3: Run both test files to verify they fail**

Run: `env -C <repo>/app flutter test test/unit/models/user_contribution_test.dart`
Expected: FAIL (compile errors: `ContributionKind`, `ReviewVote`, `superseded` undefined).

Run: `env -C <repo>/app flutter test test/unit/services/my_reviews_service_test.dart`
Expected: FAIL (no `currentUserId` parameter).

- [ ] **Step 4: Implement the models and the service** per the Interfaces block.

`user_contribution.dart`: update the doc comments (the enum now mirrors `product_revisions.state`; `ProductContribution` is one row of `my_contributions()`; `MyReview` is one vote from `my_votes()` on someone else's revision). `my_reviews_service.dart`: update the class doc (reads the `my_contributions()` / `my_votes()` functions of #650, which return only the caller's rows; the session guard avoids a 42501 for a guest without a session); `rpc(...)` result is a `List<dynamic>` → `.cast<Map<String, dynamic>>().map(...).toList(growable: false)`. Remove the `pending_reviews` query and the `_columns` constant.

- [ ] **Step 5: Run both test files**

Run: `env -C <repo>/app flutter test test/unit/models/user_contribution_test.dart`
Expected: PASS.

Run: `env -C <repo>/app flutter test test/unit/services/my_reviews_service_test.dart`
Expected: PASS (4 tests).

(No commit yet: the screens, golden fixtures and widget tests still use the old `MyReview` fields and are fixed in Task 3, which commits both tasks together.)

---

### Task 3: Screens, pills, widget tests and goldens

**Files:**
- Modify: `app/lib/widgets/contribution_status_pill.dart`
- Modify: `app/lib/screens/my_reviews_screen.dart` (doc comment lines 12–18, `_MyReviewCard`)
- Modify: `app/lib/screens/contribution_history_screen.dart` (doc comment lines 12–18, `_ContributionCard`)
- Modify: `app/test/widgets/screens/my_reviews_screen_test.dart`, `app/test/widgets/screens/contribution_history_screen_test.dart`
- Modify: `app/test/goldens/support/golden_fixtures.dart` (lines 303–352)
- Regenerate: `app/test/goldens/images/my_reviews__populated__{light,dark}__{phone,wide}.png`, `app/test/goldens/images/contribution_history__populated__{light,dark}__{phone,wide}.png`

**Interfaces:**
- Consumes: Task 2 models.
- Produces: `class ReviewVotePill extends StatelessWidget { const ReviewVotePill({super.key, required ReviewVote vote}); }` in `contribution_status_pill.dart`; `ContributionStatusPill` gains the `superseded` case. Screen constructors (`MyReviewsScreen({loadReviews})`, `ContributionHistoryScreen({loadContributions})`) are unchanged.

Pill palette (both pills share one private `_Pill({background, foreground, icon, label})` holding the current Container/Row layout unchanged):
- `ContributionStatus.superseded` → `colorScheme.surfaceContainerHigh`, `colorScheme.onSurfaceVariant`, `Icons.swap_horiz`.
- `ReviewVote.confirm` → `context.colors.safeBackground`, `context.colors.safeText`, `Icons.thumb_up`.
- `ReviewVote.reject` → `context.colors.avoidBackground`, `context.colors.avoidText`, `Icons.thumb_down`.

Card changes:
- `_MyReviewCard`: `ContributionStatusPill(status: review.status)` → `ReviewVotePill(vote: review.vote)`; `review.note` → `review.reason` (same style); `review.submittedAt` → `review.votedAt`.
- `_ContributionCard`: under the brand line, when `contribution.missingLabelHe != null`, a `Text(contribution.missingLabelHe!, style: AppTypography.labelSm.copyWith(color: context.colors.cautionText))` after `const SizedBox(height: AppSpacing.xs)`; the time line becomes `'${contribution.kind.labelHe} · ${relativeTimeHe(...)}'`. No `maxLines` (it wraps at large text).
- Empty / error states and app bars stay as they are.

- [ ] **Step 1: Update the widget tests (failing)**

`my_reviews_screen_test.dart`: the `review(...)` helper builds `MyReview(id:, productId: 'p$id', productName:, brandName: 'מותג $id', vote:, reason:, votedAt: DateTime(2026, 6, 14, 9))`. Populated test: rows `('a', 'משקה שיבולת שועל', ReviewVote.reject, reason: 'התווית שונה.')` and `('b', 'חטיף בוטנים', ReviewVote.confirm)`; expect both names, `find.text('התווית שונה.')`, `find.byType(ReviewVotePill)` ×2, `find.text('דחית')` and `find.text('אישרת')` once each, `find.byType(ContributionStatusPill)` nothing. Empty test: `find.byType(ReviewVotePill)` nothing. Error/retry test: same as today with the new helper.

`contribution_history_screen_test.dart`: helper `contribution(id, name, status, {kind = ContributionKind.create, hasLabelPhoto = true, trusted = 0})`. Populated test rows: `('a', 'יוגורט סויה', pending, hasLabelPhoto: false, trusted: 1)`, `('b', 'לחם ללא גלוטן', rejected, kind: ContributionKind.edit)`, `('c', 'חומוס', superseded, kind: ContributionKind.edit)`. Expect: names, `ContributionStatusPill` ×3, `find.text('ממתין לאישור')`, `find.text('נדחה')`, `find.text('הוחלף')` once each; `find.text('חסר: תמונת תווית, אישור אחד')` once; `find.textContaining('חסר:')` exactly once (no line for rejected/superseded); `find.textContaining('מוצר חדש · ')` once and `find.textContaining('תיקון · ')` twice. Keep empty and error tests.

Run: `env -C <repo>/app flutter test test/widgets/screens/my_reviews_screen_test.dart`
Expected: FAIL (compile: `ReviewVotePill` undefined / `MyReview` fields).

- [ ] **Step 2: Implement the pills and the two cards** as described above.

- [ ] **Step 3: Run the widget tests**

Run: `env -C <repo>/app flutter test test/widgets/screens/my_reviews_screen_test.dart`
Expected: PASS.

Run: `env -C <repo>/app flutter test test/widgets/screens/contribution_history_screen_test.dart`
Expected: PASS.

- [ ] **Step 4: Update the golden fixtures** (`golden_fixtures.dart` lines 303–352)

`myReviews` (comment `/// My reviews: a rejection with a reason, a confirmation, a rejection.`):
- `MyReview(id: 'mr-1', productId: 'p-mr-1', productName: 'משקה שיבולת שועל Oatly Barista', brandName: 'Oatly', vote: ReviewVote.reject, reason: 'כתוב "עלול להכיל אגוזים" בתחתית האריזה.', votedAt: DateTime.utc(2026, 1, 15, 7))`
- `MyReview(id: 'mr-2', productId: 'p-mr-2', productName: 'יוגורט יווני 5%', brandName: 'תנובה', vote: ReviewVote.confirm, votedAt: DateTime.utc(2026, 1, 14, 9))`
- `MyReview(id: 'mr-3', productId: 'p-mr-3', productName: 'טחינה גולמית', vote: ReviewVote.reject, reason: 'הרכיבים לא תואמים לאריזה', votedAt: DateTime.utc(2026, 1, 12, 9))`

`contributions` (comment `/// Contribution history: waiting (label photo + one confirmation missing), approved, rejected correction, superseded correction.`):
- `pc-1` 'גרנולה Crunchy Nuts עם שקדים', brand 'Natural Choice', pending, create, `hasLabelPhoto: false`, `trustedConfirmations: 1`, 2026-01-15 06:00 UTC
- `pc-2` 'חומוס אסלי', brand 'צבר', approved, create, `trustedConfirmations: 2`, 2026-01-13 09:00 UTC
- `pc-3` 'עוגיות שוקולד צ׳יפס', rejected, `kind: ContributionKind.edit`, 2026-01-10 09:00 UTC
- `pc-4` 'פתיתים אפויים', brand 'אסם', superseded, `kind: ContributionKind.edit`, 2026-01-08 09:00 UTC

(`productId` for each: `'p-pc-1'` … `'p-pc-4'`.)

- [ ] **Step 5: Regenerate only the two screens' goldens** (Linux, Flutter 3.47.7: check with `flutter --version`)

Run: `env -C <repo>/app flutter test --update-goldens test/goldens/my_reviews_golden_test.dart`
Run: `env -C <repo>/app flutter test --update-goldens test/goldens/contribution_history_golden_test.dart`
Run: `git -C <repo> status --short app/test/goldens/images`
Expected: exactly the 8 `my_reviews__populated__*` and `contribution_history__populated__*` PNGs modified; empty/loading/error PNGs unchanged. If any other PNG changed, `git -C <repo> checkout -- <that file>` and investigate.

Open the 4 phone PNGs with the Read tool and check: RTL layout, vote pills "דחית"/"אישרת", the amber "חסר: תמונת תווית, אישור אחד" line on the first contribution only, the grey "הוחלף" pill, no overflow stripes.

Run: `env -C <repo>/app flutter test --tags golden test/goldens/my_reviews_golden_test.dart test/goldens/contribution_history_golden_test.dart`
Expected: PASS.

- [ ] **Step 6: Run the other tests that build these screens**

Run: `env -C <repo>/app flutter test test/widgets/screens/tier3_detail_bar_title_test.dart test/widgets/screens/tier3_user_destinations_test.dart test/widgets/screens/main_container_drawer_routing_test.dart test/a11y/ux_guidelines_test.dart test/unit/models/user_contribution_test.dart test/unit/services/my_reviews_service_test.dart`
Expected: PASS.

- [ ] **Step 7: Commit (Tasks 2 and 3)**

```bash
git -C <repo> add app/lib/models/user_contribution.dart app/lib/services/my_reviews_service.dart app/lib/widgets/contribution_status_pill.dart app/lib/screens/my_reviews_screen.dart app/lib/screens/contribution_history_screen.dart app/test/unit/models/user_contribution_test.dart app/test/unit/services/my_reviews_service_test.dart app/test/widgets/screens/my_reviews_screen_test.dart app/test/widgets/screens/contribution_history_screen_test.dart app/test/goldens/support/golden_fixtures.dart app/test/goldens/images
git -C <repo> commit -m "feat(community): my reviews and contribution history read product revisions (#650)" -m "Contribution history lists the user's own submissions and corrections from my_contributions(), with what a waiting product still needs. My reviews lists the user's votes on other people's revisions from my_votes()." -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"
```

---

### Task 4: Community counters count products

**Files:**
- Modify: `app/lib/services/community_review_controller.dart:53-74` (`fetchStats` and its doc comment only)
- Modify: `app/lib/screens/community_screen.dart:61-69` (doc comments of `verifiedCount` / `addedCount` only)
- Test: `app/test/unit/services/community_review_controller_test.dart:247-284` (the `fetchStats` group)

**Interfaces:**
- Produces: `Future<({int verified, int added})> fetchStats()` (signature unchanged): `verified` = exact count of `products` with `status = 'checked'` and `is_archived = false`; `added` = exact count of `products` with `is_archived = false`. Both concurrently (`.wait`), both `count(CountOption.exact)` HEAD requests.

- [ ] **Step 1: Replace the fetchStats test (failing)**

```dart
group('CommunityReviewController.fetchStats (#650)', () {
  test('counts checked and all active products with exact-count HEAD requests '
      '(no 1000-row ceiling) and never reads pending_reviews', () async {
    final httpClient = _RecordingHttpClient(
      (_) => '',
      headersForRequest: (req) => req.url.queryParameters['status'] == 'eq.checked'
          ? {'content-range': '*/1200'}
          : {'content-range': '*/3400'},
    );
    final controller = _controllerReturning(httpClient);

    final stats = await controller.fetchStats();

    expect(stats.verified, 1200);
    expect(stats.added, 3400);
    expect(httpClient.requests, hasLength(2));
    for (final req in httpClient.requests) {
      expect(req.url.path, endsWith('/rest/v1/products'));
      expect(req.method, 'HEAD');
      expect(req.headers['Prefer'], contains('count=exact'));
      expect(req.url.queryParameters['is_archived'], 'eq.false');
    }
    expect(httpClient.requests.where(
        (r) => r.url.queryParameters['status'] == 'eq.checked'), hasLength(1));
  });
});
```

Run: `env -C <repo>/app flutter test test/unit/services/community_review_controller_test.dart`
Expected: FAIL (a request goes to `pending_reviews`).

- [ ] **Step 2: Implement** — change only the two queries in `fetchStats` to `products` with `.eq('status', 'checked').eq('is_archived', false)` and `.eq('is_archived', false)`. Doc comment: `verified` = checked products (design §4.1: two trusted confirmations), `added` = all active (not archived) products; exact-count HEAD requests so the PostgREST 1000-row ceiling never undercounts (#650). In `community_screen.dart`, the `verifiedCount` doc becomes "Checked products, not archived (#650)…" and `addedCount` "All active (not archived) products (#650)…", keeping the existing `--` / null sentences.

- [ ] **Step 3: Run the test**

Run: `env -C <repo>/app flutter test test/unit/services/community_review_controller_test.dart`
Expected: PASS.

Run: `env -C <repo>/app flutter test test/widgets/screens/community_screen_test.dart`
Expected: PASS (unchanged behaviour of the screen).

- [ ] **Step 4: Commit**

```bash
git -C <repo> add app/lib/services/community_review_controller.dart app/lib/screens/community_screen.dart app/test/unit/services/community_review_controller_test.dart
git -C <repo> commit -m "feat(community): hub counters count checked and active products (#650)" -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"
```

---

### Task 5: E2E Suite C follows the new sources

**Files:**
- Modify: `app/integration_test/support/suite_c/suite_c_db.dart` (add two methods after `productCount()`)
- Modify: `app/integration_test/support/pages/settings_page.dart` (add `openContributionHistory()` after `openAppPreferences()`)
- Modify: `app/integration_test/support/suite_c/suite_c_shots.dart:146-152`
- Modify: `app/integration_test/suite_c_test.dart:289-299` (CMR-01) and `:438-451` (MYR-01)
- Modify: `docs/testing/e2e-suite-c.md` (line 5 sentence, CMR-01 and MYR-01 rows)

**Interfaces:**
- Produces: `Future<int> checkedProductCount()` (`products`, exact count, `status = 'checked'`, `is_archived = false`); `Future<int> activeProductCount()` (`is_archived = false`); `Future<void> SettingsPage.openContributionHistory()` (scroll to `'היסטוריית תרומות'` inside Settings with `_scrollSettingsTo`, tap, `settle`, `pumpUntilFound(find.byType(ContributionHistoryScreen))`); shot `SuiteCShots.myr01ContributionHistory` with `id: 'MYR-01-contribution-history'`, `screen: 'settings-profile'`, `description: 'Contribution history (entry point: Settings): the submitted product is waiting and says what it needs'` (also replace `myr01MyReviews` in `SuiteCShots.all`).

- [ ] **Step 1: Implement the helpers, shot and test changes**

CMR-01: `final verified = await suiteDb.checkedProductCount();` and `final added = await suiteDb.activeProductCount();` (keep the `pending` lines; `waitForStats` unchanged).

MYR-01 renamed `'MYR-01 contribution history lists the submitted product as waiting'`: after `waitForSuccess`, tap `'חזרה לקהילה'`, `settle`, then `final s = SettingsPage(tester); await s.open(); await s.openContributionHistory();`, `pumpUntilFound(find.text(SuiteCData.productName('MYR-01')))`, then expect within `ContributionHistoryScreen`: `find.text('ממתין לאישור')` findsWidgets and `find.textContaining('תמונת תווית')` findsWidgets (the wizard stores no label photo yet, #648); `takeShot(tester, SuiteCShots.myr01ContributionHistory)`. Drop the now-unused `MyReviewsScreen` import from `suite_c_test.dart` if nothing else uses it; add the `contribution_history_screen.dart` import (and `settings_page.dart` if not imported).

`docs/testing/e2e-suite-c.md`: line 5 "My Reviews (MYR-01)" → "contribution history (MYR-01)"; CMR-01 row → "Stat cards match the database (checked / active products, #650) and the pending count"; MYR-01 row → "Contribution history (Settings) lists the submitted product as waiting and says a label photo is missing (#650)", status "runs (changed by #650; first run against a live stack pending)".

- [ ] **Step 2: Analyze and run the manifest test**

Run: `env -C <repo>/app flutter analyze integration_test`
Expected: `No issues found!`

Run: `env -C <repo>/app flutter test test/e2e_fixtures/suite_c_manifest_test.dart`
Expected: PASS (`MYR-01` case id still present; `settings-profile` slug exists in index.md).

- [ ] **Step 3: Commit**

```bash
git -C <repo> add app/integration_test/support/suite_c/suite_c_db.dart app/integration_test/support/pages/settings_page.dart app/integration_test/support/suite_c/suite_c_shots.dart app/integration_test/suite_c_test.dart docs/testing/e2e-suite-c.md
git -C <repo> commit -m "test(e2e): suite C reads contributions and counters from revisions and products (#650)" -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"
```

---

### Task 6 (A6): Spec tracker and community-hub data section

**Files:**
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` — only row 11 (Community Hub), the `MyReviewsScreen` row and the `ContributionHistoryScreen` row (§5).
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/community-hub.md` §6.2 (lines 250–255).

- [ ] **Step 1: Edit the three rows** (Code stays ✓; append inside the existing cells, before the closing `)` of the V-Spec cell, and at the end of the V-Art cell)

- Row 11 V-Spec, append: `; 2026-12-25 #650: the two counters count products, not reviews — "אומתו בהצלחה" = checked (status 'checked') and "מוצרים נוספו" = all active products (not archived), both exact-count HEAD requests (no 1000-row ceiling); no golden change`
- MyReviewsScreen V-Spec, append: `; 2026-12-25 #650: reads the user's votes on other people's product revisions from the server function my_votes() (own rows only, enforced on the server; the user's own proposals are not listed here), each with the vote pill "אישרת" / "דחית" (`ReviewVotePill`) and the rejection reason; `pending_reviews` is no longer read`. V-Art append: `; #650 vote pill replaces the status pill (no Stitch art for it), `my_reviews__populated__*` regenerated`
- ContributionHistoryScreen V-Spec, append: `; 2026-12-25 #650: lists the user's own submissions and corrections from the server function my_contributions() (own rows only, enforced on the server), newest first, as ממתין לאישור / אושר / נדחה, or "הוחלף" (grey) for a superseded revision; each row says "מוצר חדש" or "תיקון", and a waiting one says what it still needs ("חסר: ברקוד, תמונת תווית, 2 אישורים"); `pending_reviews` is no longer read`. V-Art append: `; #650 kind label and "חסר" line have no Stitch art, `contribution_history__populated__*` regenerated`

- [ ] **Step 2: Edit community-hub.md §6.2** — replace the two first queries (the "User's verified count" and "User's added count" blocks) with:

```sql
-- "אומתו בהצלחה": checked products (#650; design 4.1)
SELECT COUNT(*) FROM products WHERE status = 'checked' AND NOT is_archived;

-- "מוצרים נוספו": all active products (#650)
SELECT COUNT(*) FROM products WHERE NOT is_archived;
```

and add one sentence after the code block: `The app sends both as PostgREST exact-count HEAD requests (CommunityReviewController.fetchStats), so the 1000-row limit never undercounts.`

- [ ] **Step 3: Check for local paths**

Run: `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs`
Expected: no output.

- [ ] **Step 4: Commit**

```bash
git -C <repo> add docs/superpowers/specs/2026-05-19-stitch-screens/index.md docs/superpowers/specs/2026-05-19-stitch-screens/community-hub.md
git -C <repo> commit -m "docs(specs): my reviews, contribution history and hub counters read revisions and products (#650)" -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"
```

---

### Task 7: Full verification

- [ ] **Step 1:** Run: `env -C <repo>/app flutter pub get` — Expected: `Got dependencies!` (or "Resolving dependencies… Got dependencies").
- [ ] **Step 2:** Run: `env -C <repo>/app flutter analyze lib test` — Expected: `No issues found!`
- [ ] **Step 3:** Run: `env -C <repo>/app flutter analyze integration_test` — Expected: `No issues found!`
- [ ] **Step 4:** Run (timeout 600000 ms): `env -C <repo>/app flutter test` — Expected: `All tests passed!` (goldens included; note the count for the PR body).
- [ ] **Step 5:** Run: `git -C <repo> grep -n -e "pending_reviews" -- app/lib/screens/my_reviews_screen.dart app/lib/screens/contribution_history_screen.dart app/lib/services/my_reviews_service.dart app/lib/models/user_contribution.dart` — Expected: no output. Run: `git -C <repo> grep -n -e "from('pending_reviews')" -- app/lib` — Expected: only `community_review_controller.dart` lines inside `fetchPending`, `approve`, `reject` (the review queue, #649), none in `fetchStats`.
- [ ] **Step 6:** If any step fails, fix within the task that owns the code, re-run that task's tests, amend nothing: add a new commit `fix(...): ... (#650)` with the same footer.

---

### Task 8 (A7): Drift check

- [ ] **Step 1:** Run: `git -C <repo> fetch origin`
- [ ] **Step 2:** Run: `git -C <repo> log origin/master..HEAD --oneline` — Expected: only this branch's commits (the plan commit and the Task 1–7 commits, all `(#650)`). Any other commit → release the claim (`gh issue edit 650 --repo Maortz/allergy-detector --remove-label agent-in-progress`) and return `STOPPED foreign commits on branch`.
- [ ] **Step 3:** If `origin/master` moved: `git -C <repo> rebase origin/master` (nothing is pushed yet, so this is fine). On a conflict in `index.md`, keep both texts; in `supabase/schema.sql`, keep master's text and re-append this plan's section at the end; if a newer migration on master sorts after `20261225160000`, leave ours as is (it is independent of later ones). Then re-run Task 7 Steps 2 and 4.

---

### Task 9 (A8): Push and open the PR

- [ ] **Step 1:** Run: `git -C <repo> push -u origin agent/issue-650-my-contributions-revisions`
- [ ] **Step 2:** Write the PR body to `/tmp/issue-650-sql/pr_body.md` (Write tool). Content:
  - First line: `Closes #650`
  - **Summary:** server functions `my_contributions()` / `my_votes()` (SECURITY DEFINER, own rows only, no user ids, `authenticated` only; migration `20261225160000_add_my_contributions_functions.sql` mirrored in `schema.sql`); `MyReviewsService` calls them; contribution history shows kind + what a waiting product needs; My reviews shows the user's vote and reason; hub counters = checked / active products via exact-count HEAD requests; Suite C MYR-01 now checks contribution history, CMR-01 compares with product counts.
  - **Decisions:** the four items of "Decisions taken in this plan".
  - **Goldens regenerated (Linux, Flutter 3.47.7):** the 8 file names `my_reviews__populated__{light,dark}__{phone,wide}.png`, `contribution_history__populated__{light,dark}__{phone,wide}.png`.
  - **Verification:** `flutter analyze lib test` and `flutter analyze integration_test`: No issues found; `flutter test`: all N passed; schema text test; the rolled-back SQL check output lines `OK 1`…`OK 5` (shared stack unchanged afterwards); E2E suites not run locally (they reset the shared stack).
  - **Overlaps:** schema.sql append-only (PR #694 edits other sections); index.md rows 11 / MyReviews / ContributionHistory only.
  - Last line: `🤖 Generated with [Claude Code](https://claude.com/claude-code)`
- [ ] **Step 3:** Run: `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-650-my-contributions-revisions --title "feat(community): my contributions and community counters from product revisions (#650)" --body-file /tmp/issue-650-sql/pr_body.md` — Expected: the PR URL.

---

### Task 10 (A9): Report and release the claim

- [ ] **Step 1:** Run: `gh issue comment 650 --repo Maortz/allergy-detector --body "Implementation PR: <PR URL>. My reviews and contribution history now read the user's own product revisions and votes through two server functions, and the hub counters count checked and active products."` (substitute the URL from Task 9).
- [ ] **Step 2:** Run: `gh issue edit 650 --repo Maortz/allergy-detector --remove-label agent-in-progress`
- [ ] **Step 3:** Run: `git -C <repo> checkout master` — Expected: `Switched to branch 'master'`; `git -C <repo> status --short` shows no tracked changes.
- [ ] **Step 4:** Return `PR_OPENED <PR URL>`.
