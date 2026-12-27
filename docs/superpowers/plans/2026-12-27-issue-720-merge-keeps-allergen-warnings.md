# Merge Keeps Allergen Warnings (#720) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** `scripts/moderate.dart merge` never drops an allergen warning. The dry run and the result list every allergen where the two products differ. The kept product takes the higher severity of each allergen. A raised allergen turns a checked kept product grey with a re-check. The duplicate's pending allergen corrections move to the kept product, so a credible one keeps it `under_review` and stays in `open-work`.

**Architecture:** All rules live in the SQL function `public.admin_merge_products`, redefined by a new idempotent migration and mirrored in `supabase/schema.sql`. The CLI (`app/tool/moderation/moderation_runner.dart`) only prints two new result keys. There are no app (`lib/`) or widget changes. The function reuses the existing helpers `product_allergen_map`, `rebase_pending_allergen_edits`, `open_recheck_revision`, `sync_product_check_status`, `revision_is_credible_allergen_correction` and `record_moderation_revision`. No new function is declared.

**Tech Stack:** PostgreSQL / plpgsql (Supabase), Dart VM CLI tool, `flutter_test` text-pinning tests for SQL, a scratch local Supabase stack for behaviour.

**Spec:** Issue #720 (acceptance criteria) and `docs/superpowers/specs/2026-12-24-community-verification-design.md` §4.1 (warnings never depend on checking; only green does) and §4.3 rules 2, 4 and 8.

**Branch:** `agent/issue-720-merge-keeps-allergen-warnings` already exists (A3 done) and holds this plan as its first commit. Execution starts at Task 1.

## Global Constraints

- Repository root is written `<repo>`. All Flutter/Dart commands run in `<repo>/app` (`env -C <repo>/app ...`), except `dart scripts/moderate.dart`, which runs from `<repo>`. One shell command per tool call: no `&&` chaining.
- Severity order: `absent` < `may_contain` < `contains`. A merge never lowers or removes an allergen on the kept product (AC4).
- `verified` is always written together with `status`: `verified = (status = 'checked')`.
- Every write function stays a dry run unless `p_apply` (`v_apply boolean := coalesce(p_apply, false);`).
- The SQL keeps `security definer set search_path = ''`. Every relation is written `public.<table>`. EXECUTE goes to `service_role` only: `revoke ... from public, anon, authenticated;` comes before `grant ... to service_role;`.
- Migration filename: `supabase/migrations/20261227200000_merge_keeps_allergen_warnings.sql`. It is later than master's newest (`20261227000000`) and than the open PRs' migrations (#726 `20261227100000`, #697 `20261225170000`).
- The migration must be idempotent: only `create or replace`, `revoke`, `grant` and `notify`. Do not drop or rename anything.
- `supabase/schema.sql` must hold the byte-identical `create or replace function public.admin_merge_products( ... $$;` text, replacing the old one in place (one definition in the file).
- Never edit the already-applied `20261225180000_add_moderation_functions.sql`.
- CLI output is English and admin-facing. Allergens are named by `allergens.name_en` (e.g. `Sesame`, `Dairy`), as `restore`'s `added_contains` already does.
- Staff-level standards still apply even though no widget changes: business logic stays out of widgets (all of it is in SQL here), idiomatic Dart (pattern matching, `const`, `final`), no new dependencies. Hebrew is used only for the stored re-check note.
- No absolute local paths in any committed text, PR body or issue comment.

## Review Focus

1. **The kept product is higher than the duplicate** (duplicate `absent`, kept `contains`). The kept product must keep `contains`, stay checked, and the difference is still listed. Pinned by the runner test line `Dairy: absent, contains -> contains` (Task 2) and by scratch case E (Task 4).
2. **A may-contain raise** (duplicate `may_contain`, kept `absent`). The kept product gets `may_contain`, not `contains` and not nothing. Scratch case A carries Peanuts `may_contain` (Task 4).
3. **The dry run writes nothing.** After each dry run the kept product's status and allergens are unchanged. This is a scratch query after the case A and case B dry runs (Task 4).
4. **Re-running an applied merge** prints `Nothing to change` and moves nothing a second time. Scratch re-run of case B (Task 4).
5. **Non-merge commands print no allergen lines.** The existing exact-list `remove` dry-run test in `moderation_runner_test.dart` must stay green unchanged (Task 2, Step 4).

## Decisions this plan takes (state them in the PR body)

1. **Raise, do not ask.** The kept product takes the higher severity of the two for every allergen and is written at once. Red or orange is safer than grey for a person with that allergy, and it matches `restore --contains`. The raise applies even when the duplicate was unchecked: it only adds warnings.
2. **A raised allergen ends the checked state.** If the kept product was `checked` or `under_review` and an allergen was raised, it becomes `unchecked` (grey, never green) and gets a re-check: a pending `edit` with empty changes, opened by `open_recheck_revision`. Two trusted confirmations of the product as it is, including the added allergen, make it checked again. Two trusted rejections keep it unchecked, and a founder then files a correction. This is "not green until two trusted accounts decided about that allergen" (AC2). An unchecked kept product stays unchecked with no re-check.
3. **Pending allergen corrections move.** Every pending `edit` of the duplicate that changes allergens is moved in place to the kept product (`product_id := target`), so its id, proposer, votes, reasons, note and `created_at` (its open-work order) are kept, and so is its credibility. Its allergen map is rebased from the duplicate's map onto the kept product's merged map, with the same rule `decide_product_revision` uses. A correction that then changes nothing is closed with the duplicate, since the kept product already has that warning. Only the `allergens` key moves: other fields the correction proposed describe the duplicate and are dropped. Non-credible corrections move too, because they may become credible later. After the move, `sync_product_check_status(target, false)` puts a checked kept product `under_review` while a credible one is pending (AC3).
4. **When both happen** (an allergen is raised and a correction moves), the kept product is `unchecked` with a re-check. That is stricter than `under_review`. When the re-check is accepted, `sync_product_check_status(.., true)` makes it `under_review` while the moved correction is pending.
5. **History.** The `merge_target` moderation revision on the kept product is now recorded whenever the barcode moved, an allergen was raised (`allergens` full map in `changes`, the old map in `previous`), or its status or verified changed. Before, it was recorded only for a barcode move.
6. **Result keys.** `before.target` and `after.target` gain `status` and `verified`. New keys: `allergen_differences` (list of `{allergen, source, target, target_after}`, sorted by `name_en`, present in both the dry run and the applied result), `corrections_moved` (int) and `recheck` (bool). `revisions_superseded` now counts only the duplicate's pending revisions closed without moving.

---

## File Structure

| File | Change | Responsibility |
| --- | --- | --- |
| `supabase/migrations/20261227200000_merge_keeps_allergen_warnings.sql` | Create | Redefines `admin_merge_products` (#720), with revoke/grant and a PostgREST reload |
| `supabase/schema.sql` | Modify (the `admin_merge_products` block at about lines 2022-2116 and the section comment at 1859) | Same definition, in place |
| `app/test/tool/merge_allergens_schema_test.dart` | Create | Pins the #720 migration: declarations, parity with schema.sql, grants, and the rules visible in the text |
| `app/test/tool/moderation_schema_test.dart` | Modify | Per-function checks read the **newest** migration that defines each function (the pattern of `verification_functions_schema_test.dart`) |
| `app/tool/moderation/moderation_runner.dart` | Modify | Prints `allergen_differences` and `corrections_moved` |
| `app/test/tool/moderation_runner_test.dart` | Modify | Case A and case B output tests |
| `docs/admin/moderation-guide.md` | Modify | What the admin sees and does when allergens differ (AC6) |

---

### Task 1: SQL — merge keeps every allergen warning

**Files:**
- Create: `supabase/migrations/20261227200000_merge_keeps_allergen_warnings.sql`
- Modify: `supabase/schema.sql` (section comment at about line 1859; the `-- Merges the source product...` comment and the `admin_merge_products` definition at about lines 2022-2113)
- Create: `app/test/tool/merge_allergens_schema_test.dart`
- Modify: `app/test/tool/moderation_schema_test.dart`

**Interfaces:**
- Consumes (existing, unchanged): `public.product_allergen_map(uuid) -> jsonb` (the full catalog map), `public.rebase_pending_allergen_edits(uuid, jsonb)`, `public.open_recheck_revision(uuid, text) -> uuid`, `public.sync_product_check_status(uuid, boolean) -> text`, `public.revision_is_credible_allergen_correction(uuid) -> boolean`, `public.record_moderation_revision(uuid, text, jsonb, jsonb, text) -> uuid`.
- Produces: `public.admin_merge_products(p_source_id uuid, p_target_id uuid, p_note text default null, p_apply boolean default false) returns jsonb`. The signature is unchanged. The result gains `allergen_differences: [{allergen: text, source: text, target: text, target_after: text}]`, `corrections_moved: int` and `recheck: bool`, and `before.target` / `after.target` gain `status: text` and `verified: bool`. The early "already merged" result is unchanged (no new keys).

- [ ] **Step 1: Write the failing test `app/test/tool/merge_allergens_schema_test.dart`**

Header comment: "Issue #720: admin_merge_products keeps every allergen warning. The #720 migration redefines it, and schema.sql holds the same text. Behaviour is checked on a scratch stack (PR body)." Reuse the helpers `_read`, `_code` and `_function` exactly as in `moderation_schema_test.dart` (copy them; they are file-private there). Constants:

```dart
const _schemaPath = '../supabase/schema.sql';
const _migrationPath =
    '../supabase/migrations/20261227200000_merge_keeps_allergen_warnings.sql';
```

Tests (group `'#720 merge keeps allergen warnings'`). `fn` = `_code(_function(migration, 'admin_merge_products'))`:

```dart
test('the migration declares only admin_merge_products', () {
  expect(parseDeclarations(migration), {'function|admin_merge_products'});
});

test('schema.sql defines admin_merge_products as the migration does', () {
  expect(
    _function(schema, 'admin_merge_products'),
    _function(migration, 'admin_merge_products'),
  );
});

test('only service_role can call it, and PostgREST reloads', () {
  final code = _code(migration);
  final revoke = code.indexOf(
    'revoke execute on function public.admin_merge_products'
    '(uuid, uuid, text, boolean) from public, anon, authenticated;',
  );
  final grant = code.indexOf(
    'grant execute on function public.admin_merge_products'
    '(uuid, uuid, text, boolean) to service_role;',
  );
  expect(revoke, isNonNegative);
  expect(grant, greaterThan(revoke));
  expect(code, contains("notify pgrst, 'reload schema';"));
  expect(code, isNot(contains('drop ')));
});

test('the kept product takes the higher severity of each allergen', () {
  expect(fn, contains("array_position(array['absent', 'may_contain', 'contains'], v_source_map ->> e.key)"));
  expect(fn, contains('v_raise := v_merged_map <> v_target_map;'));
  expect(fn, contains('select t.id, e.key::uuid, e.value from jsonb_each_text(v_merged_map) as e'));
  expect(fn, contains('perform public.rebase_pending_allergen_edits(t.id, v_target_map);'));
});

test('a raised allergen ends the checked state with a re-check', () {
  expect(fn, contains('v_recheck := v_raise and v_was_checked;'));
  expect(fn, contains("update public.products set status = 'unchecked', verified = false where id = t.id;"));
  expect(fn, contains('perform public.open_recheck_revision(t.id,'));
});

test("the duplicate's pending allergen corrections move to the kept product", () {
  expect(fn, contains("where r.product_id = s.id and r.kind = 'edit' and r.state = 'pending' and r.changes ? 'allergens'"));
  expect(fn, contains("set product_id = t.id, changes = jsonb_build_object('allergens', x.value -> 'allergens')"));
  expect(fn, contains('perform public.sync_product_check_status(t.id, false);'));
});

test('the result lists the differences, the moves and the re-check', () {
  expect(fn, contains("'allergen_differences', v_differences"));
  expect(fn, contains("'corrections_moved', v_moved"));
  expect(fn, contains("'recheck', v_recheck"));
  expect(fn, contains('where v_source_map ->> a.id::text is distinct from v_target_map ->> a.id::text'));
});
```

(`_code` lower-cases and collapses whitespace, so the SQL in Step 4 must produce exactly these substrings once normalised. Keep the SQL token spacing as written in Step 4.)

- [ ] **Step 2: Point `moderation_schema_test.dart` at the newest definition of each function**

Add `const _migrationsDir = '../supabase/migrations';` and a `_latestDefinition(String name)` function, copied verbatim from `app/test/tool/verification_functions_schema_test.dart` lines 25-39 (the doc comment says "a later migration (e.g. #720's merge) may redefine a #656 function"). Then:
- Rename the test `'schema.sql and the migration define each function identically'` to `'schema.sql defines each function as the newest migration that defines it'` and compare `_function(schema, name)` with `_latestDefinition(name)`.
- In `'every function pins an empty search_path'`, `'the admin functions are SECURITY DEFINER, the helpers are not'`, `'every relation is schema-qualified'`, `'merge moves the barcode only to a target without one, and the favorites without duplicates'` and `'every write function is a dry run unless p_apply'`, replace `_function(migration, name)` (and `_function(migration, 'admin_merge_products')`) with `_latestDefinition(...)`.
- Leave `'the migration declares exactly the ten functions'` and the grant, kind and feedback_type tests on the #656 migration and schema.sql as they are.
- Update the file header comment: "schema.sql holds the newest definition of each function (#720 redefines admin_merge_products)."

- [ ] **Step 3: Run the tests to verify they fail**

Run: `env -C <repo>/app flutter test test/tool/merge_allergens_schema_test.dart`
Expected: FAIL (`PathNotFoundException` for the #720 migration).

Run: `env -C <repo>/app flutter test test/tool/moderation_schema_test.dart`
Expected: PASS. `_latestDefinition` still finds the #656 migration, so this is a refactor checkpoint.

- [ ] **Step 4: Create the migration**

`supabase/migrations/20261227200000_merge_keeps_allergen_warnings.sql`. Header comment (exact intent; wrap at about 76 columns like the other migrations):

```
-- Issue #720: a merge never drops an allergen warning
-- (docs/superpowers/specs/2026-12-24-community-verification-design.md, 4.1
-- and 4.3 rules 4 and 8).
--
-- admin_merge_products (#656) kept the target's allergens as they were and
-- closed the source's pending revisions. A source that listed an allergen,
-- or had an open credible allergen correction, left the target green.
-- Now:
--   * the target takes the higher severity of the two for every allergen
--     (absent < may_contain < contains): a merge only adds warnings;
--   * a target that was checked (or under review) and gains an allergen
--     becomes unchecked with a re-check: two trusted confirmations of the
--     product as it is make it checked again;
--   * the source's pending allergen corrections move to the target with
--     their votes, rebased from the source's map onto the target's, so a
--     credible one keeps a checked target under_review and stays open work.
--     Only the allergen change moves; one that then changes nothing is
--     closed with the source;
--   * the result lists every allergen where the two differ
--     (allergen_differences: name_en, source, target, target_after), the
--     corrections moved (corrections_moved) and the re-check (recheck), in
--     the dry run as well. before/after.target gain status and verified.
--     revisions_superseded counts only the revisions closed without moving.
--   * the target's merge_target revision is recorded when its barcode,
--     allergens or status change.
--
-- Idempotent: create or replace (same signature), revoke before grant.
-- Kept in sync with supabase/schema.sql.
```

Then this function. It is given in full because the status prediction, the rebase rule and the order of the writes are the design. The validation block and the favorites/chain statements are copied unchanged from the #656 version.

```sql
-- Merges the source product into the target: the target is kept. The target
-- takes the higher severity of each allergen and the source's pending
-- allergen corrections (#720).
create or replace function public.admin_merge_products(
  p_source_id uuid,
  p_target_id uuid,
  p_note text default null,
  p_apply boolean default false
)
returns jsonb
language plpgsql
security definer set search_path = ''
as $$
declare
  v_apply boolean := coalesce(p_apply, false);
  s public.products%rowtype;
  t public.products%rowtype;
  v_move_barcode boolean;
  v_source_map jsonb;
  v_target_map jsonb;
  v_merged_map jsonb;
  v_raise boolean;
  v_differences jsonb;
  v_moves jsonb;
  v_moved integer;
  v_credible_moved boolean;
  v_was_checked boolean;
  v_recheck boolean;
  v_target_status text;
  v_target_changes jsonb;
  v_target_previous jsonb;
  v_before jsonb;
  v_after jsonb;
  v_favorites integer;
  v_superseded integer;
begin
  -- (unchanged from #656: the two-different-products check, the id-ordered
  -- row locks, the not-found errors, the already-merged early return, the
  -- "already merged into" and "target is removed or merged" refusals)

  v_move_barcode := s.barcode is not null and t.barcode is null;

  -- Allergens: the target takes the higher severity of the two for every
  -- allergen, so a merge only adds warnings and never removes one.
  v_source_map := public.product_allergen_map(s.id);
  v_target_map := public.product_allergen_map(t.id);
  select coalesce(jsonb_object_agg(e.key,
           case when array_position(array['absent', 'may_contain', 'contains'], v_source_map ->> e.key)
                     > array_position(array['absent', 'may_contain', 'contains'], e.value)
                then v_source_map ->> e.key
                else e.value end), '{}'::jsonb)
    into v_merged_map
    from jsonb_each_text(v_target_map) as e;
  v_raise := v_merged_map <> v_target_map;

  select coalesce(jsonb_agg(jsonb_build_object(
           'allergen', a.name_en,
           'source', v_source_map ->> a.id::text,
           'target', v_target_map ->> a.id::text,
           'target_after', v_merged_map ->> a.id::text) order by a.name_en), '[]'::jsonb)
    into v_differences
    from public.allergens a
    where v_source_map ->> a.id::text is distinct from v_target_map ->> a.id::text;

  -- The source's pending allergen corrections, rebased from the source's map
  -- onto the target's merged map as decide_product_revision rebases: an
  -- allergen the correction left as it was takes the target's value, one it
  -- changes keeps its own. One that then changes nothing is not moved.
  select coalesce(jsonb_agg(jsonb_build_object('id', m.id, 'allergens', m.allergens,
           'credible', m.credible) order by m.created_at, m.id), '[]'::jsonb)
    into v_moves
    from (
      select r.id, r.created_at,
             public.revision_is_credible_allergen_correction(r.id) as credible,
             (select jsonb_object_agg(e.key,
                       case when e.value = v_source_map -> e.key
                            then coalesce(v_merged_map -> e.key, e.value)
                            else e.value end)
                from jsonb_each(r.changes -> 'allergens') as e) as allergens
        from public.product_revisions r
        where r.product_id = s.id and r.kind = 'edit' and r.state = 'pending' and r.changes ? 'allergens'
    ) m
    where m.allergens <> v_merged_map;
  v_moved := jsonb_array_length(v_moves);
  v_credible_moved := exists (
    select 1 from jsonb_array_elements(v_moves) as x where (x.value ->> 'credible')::boolean);

  -- The target's status after the merge. An allergen it gains was never
  -- checked on it: a checked target becomes unchecked with a re-check.
  -- Otherwise a checked target is under_review while a credible allergen
  -- correction is pending on it (its own or a moved one).
  v_was_checked := t.status in ('checked', 'under_review');
  v_recheck := v_raise and v_was_checked;
  v_target_status := case
    when v_recheck or not v_was_checked then 'unchecked'
    when v_credible_moved or exists (
           select 1 from public.product_revisions r
           where r.product_id = t.id and r.state = 'pending'
             and public.revision_is_credible_allergen_correction(r.id)) then 'under_review'
    else 'checked' end;

  v_before := jsonb_build_object(
    'source', jsonb_build_object('is_archived', s.is_archived, 'merged_into', s.merged_into,
      'status', s.status, 'verified', s.verified, 'barcode', s.barcode),
    'target', jsonb_build_object('barcode', t.barcode, 'status', t.status,
      'verified', t.verified));
  v_after := jsonb_build_object(
    'source', jsonb_build_object('is_archived', true, 'merged_into', t.id,
      'status', 'unchecked', 'verified', false,
      'barcode', case when v_move_barcode then null else s.barcode end),
    'target', jsonb_build_object('barcode', coalesce(t.barcode, s.barcode),
      'status', v_target_status, 'verified', v_target_status = 'checked'));
  select count(*) into v_favorites from public.favorites f where f.product_id = s.id;
  select count(*) - v_moved into v_superseded from public.product_revisions r
    where r.product_id = s.id and r.state = 'pending';

  -- The target's merge_target revision: what changed on it.
  select coalesce(jsonb_object_agg(e.key, e.value), '{}'::jsonb)
    into v_target_changes
    from jsonb_each(v_after -> 'target') as e
    where e.value is distinct from v_before -> 'target' -> e.key;
  select coalesce(jsonb_object_agg(k, v_before -> 'target' -> k), '{}'::jsonb)
    into v_target_previous
    from jsonb_object_keys(v_target_changes) as k;
  if v_raise then
    v_target_changes := v_target_changes || jsonb_build_object('allergens', v_merged_map);
    v_target_previous := v_target_previous || jsonb_build_object('allergens', v_target_map);
  end if;

  if v_apply then
    update public.products
      set is_archived = true, merged_into = t.id, status = 'unchecked', verified = false,
          barcode = case when v_move_barcode then null else barcode end
      where id = s.id;
    if v_move_barcode then
      update public.products set barcode = s.barcode where id = t.id;
    end if;
    if v_raise then
      delete from public.product_allergens pa where pa.product_id = t.id;
      insert into public.product_allergens (product_id, allergen_id, severity)
        select t.id, e.key::uuid, e.value from jsonb_each_text(v_merged_map) as e
        where e.value in ('contains', 'may_contain');
      -- The target's own pending allergen edits, before the moved ones join
      -- them (those are already rebased onto v_merged_map).
      perform public.rebase_pending_allergen_edits(t.id, v_target_map);
    end if;
    update public.product_revisions r
      set product_id = t.id, changes = jsonb_build_object('allergens', x.value -> 'allergens')
      from jsonb_array_elements(v_moves) as x
      where r.id = (x.value ->> 'id')::uuid;
    -- No chains: products merged into the source now point to the target.
    update public.products set merged_into = t.id where merged_into = s.id;
    insert into public.favorites (user_id, product_id, created_at)
      select f.user_id, t.id, f.created_at from public.favorites f where f.product_id = s.id
      on conflict (user_id, product_id) do nothing;
    delete from public.favorites f where f.product_id = s.id;
    -- An archived product takes no votes, so its other pending revisions are
    -- closed.
    update public.product_revisions r set state = 'superseded', decided_at = now()
      where r.product_id = s.id and r.state = 'pending';
    if v_recheck then
      update public.products set status = 'unchecked', verified = false where id = t.id;
      perform public.open_recheck_revision(t.id, 'בדיקה חוזרת: מוצר כפול מוזג לתוכו');
    else
      perform public.sync_product_check_status(t.id, false);
    end if;
    if v_target_changes <> '{}'::jsonb then
      perform public.record_moderation_revision(t.id, 'merge_target', v_target_changes,
        v_target_previous, p_note);
    end if;
    perform public.record_moderation_revision(s.id, 'merge', v_after -> 'source',
      v_before -> 'source', p_note);
  end if;

  return jsonb_build_object('action', 'merge', 'product_id', s.id, 'name_he', s.name_he,
    'target_id', t.id, 'target_name_he', t.name_he, 'changed', true, 'applied', v_apply,
    'barcode_moved', v_move_barcode, 'favorites_moved', v_favorites,
    'revisions_superseded', v_superseded, 'corrections_moved', v_moved,
    'recheck', v_recheck, 'allergen_differences', v_differences,
    'before', v_before, 'after', v_after);
end;
$$;

revoke execute on function public.admin_merge_products(uuid, uuid, text, boolean) from public, anon, authenticated;
grant execute on function public.admin_merge_products(uuid, uuid, text, boolean) to service_role;

notify pgrst, 'reload schema';
```

Replace the "(unchanged from #656 ...)" comment with the exact statements from `20261225180000_add_moderation_functions.sql` lines 235-261. Do not leave that placeholder comment in the file.

- [ ] **Step 5: Mirror it in `supabase/schema.sql`**

Replace the whole `-- Merges the source product into the target: the target is kept.` comment and the `create or replace function public.admin_merge_products( ... $$;` block (about lines 2022-2113) with the comment and function from Step 4, byte-identical. Leave the revoke/grant lines after it as they are. In the section comment at about line 1859, add one line after the #656 migration line: `-- admin_merge_products: issue #720, supabase/migrations/20261227200000_merge_keeps_allergen_warnings.sql.`

- [ ] **Step 6: Run the tests to verify they pass**

Run: `env -C <repo>/app flutter test test/tool/merge_allergens_schema_test.dart`
Expected: PASS (7 tests).

Run: `env -C <repo>/app flutter test test/tool/moderation_schema_test.dart`
Expected: PASS. If `'every relation is schema-qualified'` fails, a relation in the new body is missing `public.`.

Run: `env -C <repo>/app flutter test test/tool/security_definer_grants_test.dart`
Expected: PASS (the function stays service_role only).

- [ ] **Step 7: Commit**

```bash
git -C <repo> add supabase/migrations/20261227200000_merge_keeps_allergen_warnings.sql supabase/schema.sql app/test/tool/merge_allergens_schema_test.dart app/test/tool/moderation_schema_test.dart
git -C <repo> commit -m "fix(admin): a merge keeps every allergen warning of the duplicate (#720)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 2: CLI — print the allergen differences and the moved corrections

**Files:**
- Modify: `app/tool/moderation/moderation_runner.dart` (`describeActionResult`, about lines 161-206)
- Test: `app/test/tool/moderation_runner_test.dart`

**Interfaces:**
- Consumes: the result keys from Task 1: `allergen_differences` (List of Maps with `allergen`, `source`, `target`, `target_after`), `corrections_moved` (int), `recheck` (bool), and `before.target.status` / `verified`.
- Produces: the new output lines, in this order after `  pending revisions closed: <n>`:
  - `  allergens: the same on both products` when the list is empty, or
  - `  allergens that differ (duplicate, kept -> kept after the merge):` then one line per entry `    <allergen>: <source>, <target> -> <target_after>`
  - `  allergen corrections moved to the kept product: <n>`, whenever the key is present
  - then the existing `added as contains` and re-check lines.
  When `allergen_differences` is absent (every other command, and the already-merged result), no allergen line is printed.

- [ ] **Step 1: Write the failing tests** (in group `'runModeration (#656)'`, after the existing merge test)

```dart
test('merge lists the allergens that differ and the re-check (#720 case A)',
    () async {
  final lines = await _run(['merge', id1, id2], _FakeBackend([
    _ok({
      'action': 'merge', 'product_id': id1, 'name_he': 'כפילות',
      'target_id': id2, 'target_name_he': 'המקור',
      'changed': true, 'applied': false,
      'barcode_moved': false, 'favorites_moved': 0,
      'revisions_superseded': 1, 'corrections_moved': 0, 'recheck': true,
      'allergen_differences': [
        {'allergen': 'Dairy', 'source': 'absent', 'target': 'contains', 'target_after': 'contains'},
        {'allergen': 'Sesame', 'source': 'contains', 'target': 'absent', 'target_after': 'contains'},
      ],
      'before': {'target': {'barcode': '7290000000015', 'status': 'checked', 'verified': true}},
      'after': {'target': {'barcode': '7290000000015', 'status': 'unchecked', 'verified': false}},
    }),
  ]));
  expect(lines, containsAllInOrder([
    '  target.status: checked -> unchecked',
    '  target.verified: true -> false',
    '  pending revisions closed: 1',
    '  allergens that differ (duplicate, kept -> kept after the merge):',
    '    Dairy: absent, contains -> contains',
    '    Sesame: contains, absent -> contains',
    '  allergen corrections moved to the kept product: 0',
    '  a re-check will be opened',
  ]));
  expect(lines.where((l) => l.contains('target.barcode')), isEmpty);
});

test('merge moves an open allergen correction (#720 case B)', () async {
  final lines = await _run(['merge', id1, id2, '--apply'], _FakeBackend([
    _ok({
      'action': 'merge', 'product_id': id1, 'name_he': 'כפילות',
      'target_id': id2, 'target_name_he': 'המקור',
      'changed': true, 'applied': true,
      'barcode_moved': false, 'favorites_moved': 0,
      'revisions_superseded': 0, 'corrections_moved': 1, 'recheck': false,
      'allergen_differences': <Object>[],
      'before': {'target': {'status': 'checked', 'verified': true}},
      'after': {'target': {'status': 'under_review', 'verified': false}},
    }),
  ]));
  expect(lines, containsAllInOrder([
    '  target.status: checked -> under_review',
    '  pending revisions closed: 0',
    '  allergens: the same on both products',
    '  allergen corrections moved to the kept product: 1',
    'Applied.',
  ]));
  expect(lines.where((l) => l.contains('re-check')), isEmpty);
});
```

- [ ] **Step 2: Run them to verify they fail**

Run: `env -C <repo>/app flutter test test/tool/moderation_runner_test.dart`
Expected: the 2 new tests FAIL (missing `allergens ...` lines). The others pass.

- [ ] **Step 3: Implement it in `moderation_runner.dart`**

Add a private top-level `List<String> _allergenLines(Map<String, Object?> result)` that returns `const []` when `result['allergen_differences']` is not a `List`, the single "same" line for an empty list, and otherwise the header plus one line per `Map` entry (formatted with `_text`). Spread it in `describeActionResult` right after the `revisions_superseded` entry, followed by `if (result.containsKey('corrections_moved')) '  allergen corrections moved to the kept product: ${result['corrections_moved']}'`. Update the file header comment: "#720: merge also prints the allergens that differ and the corrections it moves."

- [ ] **Step 4: Run the tests to verify they pass**

Run: `env -C <repo>/app flutter test test/tool/moderation_runner_test.dart`
Expected: PASS, including the unchanged exact-list `'dry run prints the change and how to apply it'` (Review Focus 5) and the #656 merge test.

- [ ] **Step 5: Commit**

```bash
git -C <repo> add app/tool/moderation/moderation_runner.dart app/test/tool/moderation_runner_test.dart
git -C <repo> commit -m "feat(admin): merge prints the allergens that differ and the corrections it moves (#720)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 3: Runbook — what the admin sees when allergens differ

**Files:**
- Modify: `docs/admin/moderation-guide.md` (line 26, the "Merge duplicates" section at lines 51-58, "Product history" at line 84)

- [ ] **Step 1: Edit the guide**

- Line 26: after the #656 migration, add `; \`merge\` is redefined by \`supabase/migrations/20261227200000_merge_keeps_allergen_warnings.sql\` (#720)`.
- Replace the "Merge duplicates" bullets with these. The wording is fixed, so keep it plain:
  - The duplicate is archived with `merged_into` pointing at the kept one.
  - The barcode moves to the kept product only if it has none.
  - Favorites move to the kept product; favorites and scan history in the app lead to it.
  - **Allergens:** the dry run and the result list every allergen where the two products differ, by name. `Sesame: contains, absent -> contains` means: the duplicate's value, the kept product's value, and the kept product's value after the merge. If they agree, the line is `allergens: the same on both products`. The kept product takes the higher of the two (contains, then may contain, then absent), so a merge never removes a warning, even when the duplicate was not checked.
  - **The kept product gains an allergen:** if it was checked or under review, it becomes unchecked (grey, never green) and a re-check is opened. Two trusted accounts confirm it in the app, with the added allergen, to make it checked again. If the duplicate's allergen was wrong, they reject the re-check, and a founder then files a correction on the kept product.
  - **The duplicate has a pending allergen correction:** it moves to the kept product with its votes (`allergen corrections moved to the kept product: <n>`), adjusted to the kept product's allergens. A credible one puts a checked kept product under review and stays in `open-work`, now under the kept product. Founders decide it in the app. Only the allergen part moves; file other fields it proposed again on the kept product if they still apply. A correction whose allergen the kept product already has is closed.
  - The duplicate's other pending revisions are closed (`pending revisions closed`).
  - Same allergens and no pending allergen correction: the kept product does not change state; a checked product stays checked.
  - Refused when the kept product is itself removed or merged (restore it, or merge into its target).
- "Product history": `merge_target` on the kept product "when its barcode, allergens or status changed".

- [ ] **Step 2: Verify that no local path leaked into docs**

Run: `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs`
Expected: no output.

- [ ] **Step 3: Commit**

```bash
git -C <repo> add docs/admin/moderation-guide.md
git -C <repo> commit -m "docs(admin): what a merge does when the allergens differ (#720)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 4: Verification — analyze, tests, parity, scratch stack

No code. If something here fails, fix it in the task that owns the file and amend with a new commit.

- [ ] **Step 1:** `env -C <repo>/app flutter pub get`. Expected: `Got dependencies!`
- [ ] **Step 2:** `env -C <repo>/app flutter analyze lib test tool`. Expected: `No issues found!` (this includes `lib test`).
- [ ] **Step 3:** `env -C <repo> dart analyze scripts/moderate.dart`. Expected: `No issues found!`
- [ ] **Step 4:** `env -C <repo>/app flutter test`. Expected: all pass (existing skips unchanged), 0 failed. Record the counts for the PR.
- [ ] **Step 5: Scratch stack.** If `supabase` or Docker cannot start, stop this task and write "scratch stack not run: <error>" in the PR body. Do not fail the PR. Use a fresh scratch directory `<scratch>` (`mktemp -d`; never the shared stack: `db reset` wipes data). One command per call:
  1. `cp -r <repo>/supabase <scratch>/supabase`
  2. `sed -i -E -e 's/^project_id = "allergy-detector"/project_id = "allergy-detector-issue720"/' -e 's/^(port|shadow_port) = 54([0-9]{3})$/\1 = 56\2/' <scratch>/supabase/config.toml`
  3. `env SUPABASE_WORKDIR=<scratch> E2E_ENV_FILE=<scratch>/e2e.env.json <repo>/scripts/e2e/supabase-up.sh`
  4. `env SUPABASE_WORKDIR=<scratch> <repo>/scripts/e2e/check-schema-parity.sh`. Expected: exit 0, OK.
  5. `supabase --workdir <scratch> status -o env`. Note `SERVICE_ROLE_KEY` (a local demo key: never paste it into the PR) and the API URL `http://127.0.0.1:56321`.
  6. Re-apply the migration to prove it is idempotent: `docker exec -i supabase_db_allergy-detector-issue720 psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f - < <repo>/supabase/migrations/20261227200000_merge_keeps_allergen_warnings.sql`. Expected: no error.
  7. Write `<scratch>/fixture.sql` (not committed) and load it the same way (`... -f - < <scratch>/fixture.sql`):

```sql
insert into auth.users (id, email, is_anonymous)
  values ('07200000-0000-4000-8000-0000000000f1', 'founder720@example.test', false);
update public.profiles set reputation = 500, is_founder = true
  where id = '07200000-0000-4000-8000-0000000000f1';
insert into public.products (id, name_he, barcode, label_photo_path, status, verified, checked_at) values
  ('07200000-0000-4000-8000-00000000000a', 'K-A', '7290000000015', 'scratch/ka.jpg', 'checked', true, now()),
  ('07200000-0000-4000-8000-00000000000b', 'D-A', null, 'scratch/da.jpg', 'unchecked', false, null),
  ('07200000-0000-4000-8000-00000000000c', 'K-B', '7290000000022', 'scratch/kb.jpg', 'checked', true, now()),
  ('07200000-0000-4000-8000-00000000000d', 'D-B', '7290000000039', 'scratch/db.jpg', 'checked', true, now()),
  ('07200000-0000-4000-8000-00000000000e', 'K-C', '7290000000046', 'scratch/kc.jpg', 'checked', true, now()),
  ('07200000-0000-4000-8000-00000000001e', 'D-C', null, 'scratch/dc.jpg', 'unchecked', false, null),
  ('07200000-0000-4000-8000-00000000002e', 'K-E', '7290000000053', 'scratch/ke.jpg', 'checked', true, now()),
  ('07200000-0000-4000-8000-00000000003e', 'D-E', null, 'scratch/de.jpg', 'unchecked', false, null);
insert into public.product_allergens (product_id, allergen_id, severity) values
  ('07200000-0000-4000-8000-00000000000b', 'a0000000-0000-0000-0000-000000000007', 'contains'),
  ('07200000-0000-4000-8000-00000000000b', 'a0000000-0000-0000-0000-000000000001', 'may_contain'),
  ('07200000-0000-4000-8000-00000000000e', 'a0000000-0000-0000-0000-000000000004', 'contains'),
  ('07200000-0000-4000-8000-00000000001e', 'a0000000-0000-0000-0000-000000000004', 'contains'),
  ('07200000-0000-4000-8000-00000000002e', 'a0000000-0000-0000-0000-000000000007', 'contains');
-- Case B: the founder files "contains Dairy" on D-B (credible: trusted proposer).
begin;
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"07200000-0000-4000-8000-0000000000f1","role":"authenticated"}', true);
select public.propose_product_correction('07200000-0000-4000-8000-00000000000d',
  jsonb_build_object('allergens', jsonb_build_object(
    'a0000000-0000-0000-0000-000000000001', 'absent', 'a0000000-0000-0000-0000-000000000002', 'absent',
    'a0000000-0000-0000-0000-000000000003', 'absent', 'a0000000-0000-0000-0000-000000000004', 'contains',
    'a0000000-0000-0000-0000-000000000005', 'absent', 'a0000000-0000-0000-0000-000000000006', 'absent',
    'a0000000-0000-0000-0000-000000000007', 'absent', 'a0000000-0000-0000-0000-000000000008', 'absent',
    'a0000000-0000-0000-0000-000000000009', 'absent', 'a0000000-0000-0000-0000-000000000010', 'absent',
    'a0000000-0000-0000-0000-000000000011', 'absent', 'a0000000-0000-0000-0000-000000000012', 'absent',
    'a0000000-0000-0000-0000-000000000013', 'absent', 'a0000000-0000-0000-0000-000000000014', 'absent')),
  array['allergens'], 'scratch #720 case B');
commit;
```

(`7290000000053`: GS1 check digit 3 for `729000000005`.) Expected after loading: D-B is `under_review`, and `open-work` lists one credible allergen correction on D-B.

  8. Run each CLI call as `env -C <repo> SUPABASE_URL=http://127.0.0.1:56321 SUPABASE_SERVICE_ROLE_KEY=<key> dart scripts/moderate.dart <args>`. Check each against its expected result:
     - `merge <D-A> <K-A>` (dry run) prints `allergens that differ ...`, `    Peanuts: may_contain, absent -> may_contain`, `    Sesame: contains, absent -> contains`, `target.status: checked -> unchecked` and `a re-check will be opened`. Then query `select status, verified from public.products where id = '<K-A>'` and the K-A `product_allergens` rows. Expected: `checked|t`, no rows (Review Focus 3).
     - `merge <D-A> <K-A> --apply`. Expected after: K-A `unchecked|f`, Sesame `contains`, Peanuts `may_contain`, one pending `edit` with `changes = {}` and `reasons = {recheck}`, and a `merge_target` revision whose `changes` holds `allergens`, `status` and `verified`.
     - `merge <D-B> <K-B>` (dry run) prints `allergens: the same on both products`, `allergen corrections moved to the kept product: 1`, `pending revisions closed: 0` and `target.status: checked -> under_review`. K-B is still `checked` (Review Focus 3).
     - `merge <D-B> <K-B> --apply`. Expected after: K-B `under_review|f`. `open-work` lists the credible allergen correction (same revision id as before) on product K-B. The revision has `product_id = K-B`, `state = pending`, and its changes have only `allergens`.
     - `merge <D-B> <K-B> --apply` again prints `Nothing to change: it is already in that state.` (Review Focus 4).
     - `merge <D-C> <K-C> --apply` prints `allergens: the same on both products`. K-C stays `checked|t` and has no new revision but `merge` on D-C (AC5).
     - `merge <D-E> <K-E> --apply` prints `    Sesame: absent, contains -> contains`. K-E stays `checked|t` with Sesame `contains` (Review Focus 1, AC4).
  9. Tear down: `supabase --workdir <scratch> stop --no-backup` (never `stop --all`).
  10. Write the results down for the PR body as one line per case, as #711's PR did.

---

### A6: Screen index

No screen changes: #720 touches only the SQL, the admin CLI and the admin guide. `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` is **not** edited. Say so in the PR body.

### A7: Drift check

- [ ] `git -C <repo> fetch origin`
- [ ] `git -C <repo> log origin/master..HEAD --oneline`. Expected: only this branch's commits (the plan commit plus Tasks 1-3). If any foreign commit shows up, stop and report `STOPPED foreign commits on branch`.

### A8: Push and PR

- [ ] `git -C <repo> push -u origin agent/issue-720-merge-keeps-allergen-warnings`
- [ ] `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-720-merge-keeps-allergen-warnings --title "fix(admin): a merge never drops an allergen warning (#720)" --body-file <scratch>/pr-body.md`. The body must hold:
  - `Closes #720`
  - Summary: the migration and schema.sql, the CLI lines, the guide.
  - The six "Decisions this plan takes" above.
  - The scratch-stack results (cases A, B, C, E, the dry-run no-write checks, the re-run no-op, parity OK, the migration re-applied with no error), or "scratch stack not run: <reason>".
  - Verification: the `flutter analyze lib test tool` result, `dart analyze scripts/moderate.dart`, and the `flutter test` counts. No build is needed: there are no `lib/` changes and no golden changes.
  - Notes: the hosted DB is not migrated (pushing `20261227200000_merge_keeps_allergen_warnings.sql` is left to the maintainer). Screen index unchanged (A6). Expected conflicts: `supabase/schema.sql` with #726 (adds a block at about line 197) and #697 (product photos). These are different hunks, so a rebase should be clean; keep every block. #726's migration `20261227100000` sorts before this one.
  - The last line: `🤖 Generated with [Claude Code](https://claude.com/claude-code)`

### A9: Hand off

- [ ] `gh issue comment 720 --repo Maortz/allergy-detector --body "Fix in PR #<n>: merge keeps the higher allergen severity, opens a re-check on a checked kept product that gains one, and moves the duplicate's pending allergen corrections (credible ones keep it under_review). Scratch-stack results are in the PR body."`
- [ ] `gh issue edit 720 --repo Maortz/allergy-detector --remove-label agent-in-progress`

## Risks

- **`_code` normalisation:** the Task 1 Step 1 substrings must match the Step 4 SQL after whitespace collapse. If a test fails only on spacing, fix the SQL spacing to the pinned text, not the test.
- **Concurrent schema.sql edits** (#726, #697): different regions. If master moves under the branch, rebase and keep both. `schema.sql` must keep exactly one `admin_merge_products` definition.
- **PostgREST cache on the scratch stack:** if the CLI returns an old-shaped result after the re-apply in step 6, run `notify pgrst, 'reload schema';` through `psql` once.
- **auth.users fixture:** if the GoTrue version needs more non-null columns, add `instance_id '00000000-0000-0000-0000-000000000000', aud 'authenticated', role 'authenticated'` to the insert.
