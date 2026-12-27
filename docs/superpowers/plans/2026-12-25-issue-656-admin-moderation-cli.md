# Issue #656: command-line moderation (founders, merge, remove, restore, discontinue, revert) Implementation Plan

> **For agentic workers:** execute inline with superpowers:executing-plans (the pipeline's execution agent does not spawn sub-agents). Steps use checkbox (`- [ ]`) syntax for tracking. Run ONE shell command per tool call: no `&&`, no `;` chains. `<repo>` is the repository root: substitute your checkout path when you run a command, and keep writing `<repo>` in everything you commit or publish.

**Goal:** Give the admin a Dart command-line tool (`scripts/moderate.dart`) that grants and revokes founders by email, merges duplicates, removes / restores / discontinues products, reverts an accepted correction and lists open work, through new SECURITY DEFINER database functions, and make the app treat removed and merged products safely (a removed product is never green; a merged one leads to its target).

**Architecture:** One idempotent migration adds seven `admin_*` functions (EXECUTE for `service_role` only) and three internal helpers. Every write function takes `p_apply` (default `false`): without it, the function validates and returns the change it would make as JSON and writes nothing, so the CLI's dry run is the server's own answer. Each product change leaves an accepted revision (new kind `moderation`, or kind `edit` for a revert). The CLI is pure Dart on the plain VM in `app/tool/moderation/` (like `app/tool/e2e_seed/`), reusing the seed tool's HTTP sender. In the app, `Product` gains `isDiscontinued` / `mergedIntoId`, an archived row never counts as checked, lookups follow `merged_into`, and the product page shows a "removed" or "discontinued" notice.

**Tech Stack:** Postgres (Supabase, plpgsql / SQL functions), PostgREST RPC, Dart 3 (plain VM CLI + Flutter app), `flutter_test`.

**Spec:** GitHub issue #656 and its comments (`gh issue view 656 --repo Maortz/allergy-detector --comments`); `docs/superpowers/specs/2026-12-24-community-verification-design.md` §4.1–4.3 (rule 8). Branch `agent/issue-656-admin-moderation-cli` already exists (planning step A3 is done); execution starts at Task 1.

## Global Constraints

- CLI: a Dart tool in `scripts/`, thin wrapper over `app/tool/` like `scripts/seed-e2e.dart`. Keys only from the environment (`SUPABASE_URL`, `SUPABASE_SERVICE_ROLE_KEY`), never from the repo, never printed, never in an error message. Default is a dry run; data changes only with `--apply`.
- Founder grant = `is_founder = true` and reputation +500 (a new account: 0 → 500, design §4.3 "Founders start at 500"); revoke is the exact undo (`is_founder = false`, reputation −500, never below 0).
- Merge: the target is kept; the source is archived and `merged_into = target`. The barcode moves only if the target has none. Opening the source by favorite or history leads to the target.
- Remove: hidden from search **and** barcode lookup. A removed product never shows green anywhere (maintainer comment): removing ends the checked state, restoring asks for a new check (a re-check revision). Red and orange stay.
- Discontinued: still found, shown with a note.
- Revert: the product goes back to the previous values of an accepted correction, as a new accepted revision built from `previous` (design §4.3 rule 8).
- Open work lists: credible allergen corrections, products reported as not existing, unresolved "report a problem" entries about allergens (`allergens_wrong`).
- Each product action leaves a revision in `product_revisions`.
- SECURITY DEFINER functions: `set search_path = ''`, every object schema-qualified. Migration idempotent; `supabase/schema.sql` defines the same; `scripts/e2e/check-schema-parity.sh` OK; all migrations apply from scratch.
- Never `supabase db reset` the shared local stack. Every DB run uses the scratch copy at `/tmp/issue-656-stack` (project_id `allergy-detector-issue656`, ports 56xxx), torn down at the end.
- App: Hebrew hard-coded strings, RTL only (no LTR tests), `AppSpacing` / `AppTypography` / theme `colorScheme` tokens, `const` constructors, logic out of widgets.
- Hosted DB: not touched. Pushing the migration is left to the maintainer.
- Commit footer: `Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>`.

## Decisions made in this plan (the spec leaves them open)

1. **Never green:** both layers. Server: remove / merge set `status = 'unchecked'`, `verified = false`; restore and revert leave the product unchecked and open a **re-check** (a pending `edit` revision with `changes = {}`, reasons `{recheck}`, no proposer); two trusted confirmations of the product as it is make it checked again through the existing `decide_product_revision`. App: `Product.fromJson` reads an archived row as not verified, and `UserProfile.verdictFor` never returns Safe for an archived product.
2. **Recall procedure ("restore it with the corrected allergens"):** `restore <id> --contains <allergen>[,...]` adds allergens as `contains` while restoring (it can only add warnings, never remove one), so the product comes back red for that allergen and grey otherwise. Pending corrections are rebased onto the new map so accepting them later cannot drop the added allergen.
3. **Revert ends the checked state** (status `unchecked` + re-check): the previous values may never have been checked (the reverted correction could be the one that made the product checked).
4. **Revert guards:** only an accepted `edit` with non-empty `previous`; refused (55000) when a later accepted revision changed any of the same fields; a second revert of the same revision is a no-op (marker `revert:<id>` in `reasons`).
5. **"Reported as not existing":** #652 (not built yet) files it; its out-of-scope line leaves admin handling to this issue, so this issue defines the storage: a `feedback_reports` row with the new `feedback_type` value `product_not_exists` (an admin-only note, like every report). The app's `FeedbackType` gains the value (no UI uses it yet). A9 comments this contract on #652.
6. **Moderation revisions** use a new kind `moderation` (constraint widened by drop/add), `state = 'accepted'`, `reasons = {<action>}`, `proposer_id = null`, the `--note` text as `note`. Actions: `remove`, `restore`, `discontinue`, `undiscontinue`, `merge` (on the source), `merge_target` (on the target, only when the barcode moved).
7. **Merge side effects:** server `favorites` rows move to the target; the source's pending revisions are superseded (an archived product takes no votes); products already merged into the source are repointed to the target (no chains). Feedback reports stay on the source.
8. **Lookups follow merges:** `getById` follows `merged_into` up to 3 hops; `getByIds` fetches the targets of merged rows in one extra request; scan history replaces a merged entry by its target. `searchProduct(barcode)`: an archived row → `null`, unless merged → the target.

## Review Focus

1. A removed product opened from a favorite, scan history or the home feed: must read as not checked (grey or red/orange), never Safe, and say it was removed. Pinned in Task 5 (`fromJson`, `verdictFor`, `refresh`) and Task 6 (banner).
2. Re-running any command with `--apply`: must be a no-op that says so, not a second change or an error. Pinned in Task 1 (no-op branches in SQL text), Task 4 (`changed: false` footer) and Task 7 (every command re-run).
3. A merge whose target is later removed, or a source merged twice: the lookup must end on a real row and show the removed notice, never loop. Pinned in Task 5 (`getById` hop test) and Task 1 (target-archived refusal).
4. A typo in `--contains` (unknown allergen) or a stray empty entry: nothing may change. Pinned in Task 3 (empty entry → usage error) and Task 7 (`--contains Mustrad` refused, product still removed).
5. The service-role key leaking into output (config dump, error text, a hosted `http://` URL): Pinned in Task 3 (`toString` redaction, `http` refused for non-local hosts, error text without the key).

## File Structure

| File | Responsibility |
|---|---|
| Create `supabase/migrations/20261225180000_add_moderation_functions.sql` | feedback_type value, revision kind, 3 helpers, 7 `admin_*` functions, grants |
| Modify `supabase/schema.sql` | enum value at line 6; new #656 section appended at the end (identical definitions) |
| Create `app/test/tool/moderation_schema_test.dart` | SQL text pins: parity of definitions, search_path, definer, qualification, grants, rules |
| Modify `app/test/tool/feedback_type_schema_test.dart`, `app/lib/models/feedback_type.dart`, `app/test/unit/models/feedback_type_test.dart` | `product_not_exists` |
| Create `app/tool/moderation/moderation_command.dart` | argument parsing, usage text, command types (pure) |
| Create `app/tool/moderation/moderation_config.dart` | env → config, URL guard, key redaction (pure) |
| Create `app/tool/moderation/moderation_runner.dart` | RPC requests, result / open-work formatting, failures |
| Create `app/tool/moderation.dart` | `main`: wiring, exit codes |
| Create `scripts/moderate.dart` | wrapper |
| Create `app/test/tool/moderation_command_test.dart`, `moderation_config_test.dart`, `moderation_runner_test.dart` | CLI tests |
| Modify `app/lib/models/product.dart`, `user_profile.dart`, `scan_history_entry.dart`; `app/lib/services/product_service.dart`, `scan_history_service.dart`, `search_cache.dart` | app safety + merge following |
| Create `app/lib/widgets/product_notice_banner.dart`; modify `app/lib/screens/product_details.dart` | removed / discontinued notice |
| Tests: `app/test/unit/models/product_test.dart`, `user_profile_test.dart`, `app/test/unit/services/product_service_moderation_test.dart` (new), `scan_history_service_test.dart`, `search_cache_test.dart`, `app/test/widgets/widgets/product_notice_banner_test.dart` (new), `app/test/widgets/screens/product_details_screen_test.dart` | |
| Modify `docs/admin/moderation-guide.md`, `scripts/README.md`, `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` (row 4 only) | docs |

## Risks and expected conflicts (open PRs, checked 2026-12-25)

- **`supabase/schema.sql`:** #694, #696 and #697 each append a section at the end. Expect an append/append conflict at the end of the file; resolve by keeping every block, in migration timestamp order (150000, 160000, 170000, then this 180000 block last). Our only other edit is the enum on line 6, which no open PR touches.
- **Migrations:** open PRs add `20261225150000` (#694), `20261225160000` (#696), `20261225170000` (#697). Ours is `20261225180000` and redefines none of their functions (#694 redefines `add_product_with_allergens` and `propose_product_correction`; we do not touch either, nor `decide_product_revision`).
- **`app/lib/services/product_service.dart`:** #694 inserts `Gtin.canonical` before the barcode query in `searchProduct`; #697 edits `addProduct`. Our edit is after `if (response == null) return null;` in `searchProduct`, plus `getById` / `getByIds`. If a conflict appears, keep #694's canonical lookup and add our archived/merged handling after it.
- **`app/test/tool/verification_functions_schema_test.dart`** is edited by #694; this plan does not touch it.
- **`docs/superpowers/specs/2026-05-19-stitch-screens/index.md`:** we change only row 4 (`product-details-safe`); no open PR edits that row.
- **`scripts/README.md`:** #694 edits the seed tables; we append a new section at the end of the file.
- **No golden images change:** the notice renders only for archived/discontinued products, which no golden fixture is.
- **#649 (review queue UI, not merged):** must show a re-check revision (empty `changes`, note "בדיקה חוזרת…") as "confirm the product as it is". Mention in the PR body.
- **Size:** at the upper end of effort:M. Do not add features beyond this plan.
- **Docker required** for Tasks 2 and 7. If `docker info` fails, release the claim and return `STOPPED scratch stack unavailable (no Docker)`.

---

### Task 1: Migration, schema.sql parity and SQL text tests

**Files:**
- Create: `supabase/migrations/20261225180000_add_moderation_functions.sql`
- Modify: `supabase/schema.sql` (line 6 enum; append at end)
- Create: `app/test/tool/moderation_schema_test.dart`
- Modify: `app/lib/models/feedback_type.dart`, `app/test/unit/models/feedback_type_test.dart`, `app/test/tool/feedback_type_schema_test.dart`

**Interfaces:**
- Produces (SQL, called by Task 4 over `POST /rest/v1/rpc/<name>` with named JSON params):
  - `admin_set_founder(p_email text, p_is_founder boolean, p_apply boolean default false) returns jsonb`
  - `admin_merge_products(p_source_id uuid, p_target_id uuid, p_note text default null, p_apply boolean default false) returns jsonb`
  - `admin_remove_product(p_product_id uuid, p_note text default null, p_apply boolean default false) returns jsonb`
  - `admin_restore_product(p_product_id uuid, p_add_contains text[] default '{}', p_note text default null, p_apply boolean default false) returns jsonb`
  - `admin_set_discontinued(p_product_id uuid, p_discontinued boolean, p_note text default null, p_apply boolean default false) returns jsonb`
  - `admin_revert_revision(p_revision_id uuid, p_note text default null, p_apply boolean default false) returns jsonb`
  - `admin_open_work(p_limit integer default 100) returns table (category text, product_id uuid, product_name_he text, barcode text, product_archived boolean, item_id uuid, created_at timestamptz, detail text)`
  - Result object keys: `action`, `product_id` (or `user_id`), `name_he`, `changed`, `applied`, `before`, `after`; extras: merge `target_id`, `target_name_he`, `barcode_moved`, `favorites_moved`, `revisions_superseded`; restore `recheck`, `added_contains`; revert `revision_id`, `recheck`. Errors: 22023 invalid input, P0002 not found, 55000 wrong state, 23505 barcode taken.
  - `FeedbackType.productNotExists` with key `product_not_exists`.

- [ ] **Step 1: Write the failing SQL text test** `app/test/tool/moderation_schema_test.dart`

Copy the helpers `_read`, `_code` and `_function` from `app/test/tool/verification_functions_schema_test.dart` (same bodies) and import `../../tool/schema_parity.dart`. Paths: `../supabase/schema.sql`, `../supabase/migrations/20261225180000_add_moderation_functions.sql`. Constants:

```dart
const _adminFunctions = {
  'admin_set_founder': 'text, boolean, boolean',
  'admin_merge_products': 'uuid, uuid, text, boolean',
  'admin_remove_product': 'uuid, text, boolean',
  'admin_restore_product': 'uuid, text[], text, boolean',
  'admin_set_discontinued': 'uuid, boolean, text, boolean',
  'admin_revert_revision': 'uuid, text, boolean',
  'admin_open_work': 'integer',
};
const _helpers = {
  'record_moderation_revision': 'uuid, text, jsonb, jsonb, text',
  'open_recheck_revision': 'uuid, text',
  'rebase_pending_allergen_edits': 'uuid, jsonb',
};
const _tables = ['products', 'product_allergens', 'product_revisions', 'revision_votes',
  'profiles', 'allergens', 'favorites', 'feedback_reports', 'users'];
```

Tests (group `'#656 moderation functions'`):
- `'the migration declares exactly the ten functions'`: `parseDeclarations(migration)` equals `{for (n in {..._adminFunctions.keys, ..._helpers.keys}) 'function|$n'}`.
- `'schema.sql and the migration define each function identically'`: `_function(schema, n) == _function(migration, n)` for all ten.
- `'every function pins an empty search_path'`: `_code(_function(migration, n))` contains `"set search_path = ''"`.
- `'the admin functions are SECURITY DEFINER, the helpers are not'`: admin → contains `"security definer set search_path = ''"`; helper → `isNot(contains('security definer'))`.
- `'every relation is schema-qualified'`: same loop as the #646 test over `_tables` (`RegExp('(?:into|from|join|update) $table\\b')` must not match the body after `as $$`).
- `'only service_role can call the admin functions'`: for `schema` and `migration`, `_code(sql)` contains `'revoke execute on function public.$n($args) from public, anon, authenticated;'` and `'grant execute on function public.$n($args) to service_role;'` (grant index after revoke), and never matches `RegExp('grant execute on function public\\.$n\\([^)]*\\) to [^;]*(anon|authenticated)')`.
- `'clients cannot call the helpers'`: revoke line present in both files, no `grant execute on function public.<helper>(`.
- `'revisions may be of kind moderation'`: both files' `_code` contain `"alter table public.product_revisions drop constraint if exists product_revisions_kind_check;"` and `"alter table public.product_revisions add constraint product_revisions_kind_check check (kind in ('create', 'edit', 'moderation'));"`.
- `'feedback_type gains product_not_exists'`: migration contains `"alter type public.feedback_type add value if not exists 'product_not_exists';"`.
- `'rules visible in the text'`:
  - merge: `_code(_function(migration, 'admin_merge_products'))` contains `'v_move_barcode := s.barcode is not null and t.barcode is null;'` and `'on conflict (user_id, product_id) do nothing'`.
  - remove: `admin_remove_product` contains `"set is_archived = true, status = 'unchecked', verified = false"`.
  - restore: contains `"select p.id, a, 'contains' from unnest(v_add) as a"` and `'public.open_recheck_revision(p.id,'`.
  - revert: contains `"'revert:' || r.id::text"`, `"set status = 'unchecked', verified = false"` and `"r.kind <> 'edit' or r.state <> 'accepted'"`.
  - open work: `admin_open_work` contains `"f.type::text = 'product_not_exists'"`, `"f.type::text = 'allergens_wrong'"`, `'public.revision_is_credible_allergen_correction(r.id)'` and `'not f.resolved'`.
  - every write function body contains `'v_apply boolean := coalesce(p_apply, false);'`.

- [ ] **Step 2: Update the FeedbackType tests first**

`app/test/unit/models/feedback_type_test.dart`: the expected key list becomes `['allergens_wrong', 'ingredients_wrong', 'image_mismatch', 'other', 'product_not_exists']`.
`app/test/tool/feedback_type_schema_test.dart`: add `const _keys509 = ['allergens_wrong', 'ingredients_wrong', 'image_mismatch', 'other'];`; the #509 migration test compares `feedback_type_new` labels with `_keys509` (that migration is history and does not change); add a test `'the #656 migration adds the remaining FeedbackType keys'` asserting `_appKeys.sublist(4) == ['product_not_exists']` and that `../supabase/migrations/20261225180000_add_moderation_functions.sql` contains `"alter type public.feedback_type add value if not exists 'product_not_exists';"`.

- [ ] **Step 3: Run the tests to see them fail**

Run: `env -C <repo>/app flutter test test/tool/moderation_schema_test.dart test/tool/feedback_type_schema_test.dart test/unit/models/feedback_type_test.dart`
Expected: FAIL (migration file missing, enum value missing).

- [ ] **Step 4: Add `productNotExists('product_not_exists')` as the last `FeedbackType` value**, with a doc line: "this product does not exist", filed by the correction flow (#652) for the admins; `scripts/moderate.dart open-work` lists it (#656). Not offered by the report screen.

- [ ] **Step 5: Write the migration** `supabase/migrations/20261225180000_add_moderation_functions.sql`

Header comment: what the issue adds (one line per function as in Decisions 1–8 above), the result-object shape, "EXECUTE for service_role only", "Idempotent: add value if not exists, drop/add of the kind constraint, create or replace, revoke before grant. Kept in sync with supabase/schema.sql." Then exactly this SQL (the semantics below are the decisions of this plan; keep them):

```sql
-- 1. Data ---------------------------------------------------------------------

alter type public.feedback_type add value if not exists 'product_not_exists';

alter table public.product_revisions
  drop constraint if exists product_revisions_kind_check;
alter table public.product_revisions
  add constraint product_revisions_kind_check
  check (kind in ('create', 'edit', 'moderation'));

-- 2. Internal helpers (no EXECUTE for clients) -------------------------------

-- An accepted 'moderation' revision: what an admin changed and the values it
-- replaced. reasons holds the action.
create or replace function public.record_moderation_revision(
  p_product_id uuid,
  p_action text,
  p_changes jsonb,
  p_previous jsonb,
  p_note text
)
returns uuid
language sql
set search_path = ''
as $$
  insert into public.product_revisions
    (product_id, kind, changes, previous, reasons, note, state, decided_at)
  values
    (p_product_id, 'moderation', p_changes, p_previous, array[p_action],
     nullif(btrim(p_note), ''), 'accepted', now())
  returning id;
$$;

-- A re-check: a pending 'edit' with no changes. Two trusted confirmations of
-- the product as it is make it checked again (decide_product_revision). At
-- most one open re-check per product.
create or replace function public.open_recheck_revision(p_product_id uuid, p_note text)
returns uuid
language plpgsql
set search_path = ''
as $$
declare
  v_id uuid;
begin
  select r.id into v_id
    from public.product_revisions r
    where r.product_id = p_product_id
      and r.kind = 'edit'
      and r.state = 'pending'
      and r.changes = '{}'::jsonb
    limit 1;
  if v_id is null then
    insert into public.product_revisions (product_id, kind, changes, reasons, note)
    values (p_product_id, 'edit', '{}'::jsonb, array['recheck'], p_note)
    returning id into v_id;
  end if;
  return v_id;
end;
$$;

-- After an admin replaced the product's allergens (p_replaced = the map it
-- had before), rebase every pending revision that sets allergens onto the new
-- map, as decide_product_revision does after an accepted allergen change, so
-- accepting it later cannot silently undo the admin's change. A pending
-- 'create' is rebased too (its acceptance applies its allergens).
create or replace function public.rebase_pending_allergen_edits(
  p_product_id uuid,
  p_replaced jsonb
)
returns void
language plpgsql
set search_path = ''
as $$
declare
  v_allergens jsonb := public.product_allergen_map(p_product_id);
begin
  update public.product_revisions o
    set changes = o.changes || jsonb_build_object('allergens', (
          select jsonb_object_agg(
                   e.key,
                   case when e.value = p_replaced -> e.key
                        then coalesce(v_allergens -> e.key, e.value)
                        else e.value end)
          from jsonb_each(o.changes -> 'allergens') as e))
    where o.product_id = p_product_id
      and o.kind in ('create', 'edit')
      and o.state = 'pending'
      and o.changes ? 'allergens';
  update public.product_revisions o
    set state = 'superseded', decided_at = now()
    where o.product_id = p_product_id
      and o.kind = 'edit'
      and o.state = 'pending'
      and o.changes = jsonb_build_object('allergens', v_allergens);
  update public.product_revisions o
    set changes = o.changes - 'allergens'
    where o.product_id = p_product_id
      and o.kind = 'edit'
      and o.state = 'pending'
      and o.changes -> 'allergens' = v_allergens;
end;
$$;

revoke execute on function public.record_moderation_revision(uuid, text, jsonb, jsonb, text) from public, anon, authenticated;
revoke execute on function public.open_recheck_revision(uuid, text) from public, anon, authenticated;
revoke execute on function public.rebase_pending_allergen_edits(uuid, jsonb) from public, anon, authenticated;
```

Section 3, the admin functions. Declarations (besides `v_apply`): founder `v_user_id uuid; v_profile public.profiles%rowtype; v_action text; v_before jsonb; v_reputation integer;` — remove / discontinue `p public.products%rowtype; v_before jsonb; v_after jsonb; v_changed boolean;` (`v_changed := v_before <> v_after`; writes only when `v_apply and v_changed`; returns `'changed', v_changed, 'applied', v_apply and v_changed`) — restore `p public.products%rowtype; v_add uuid[]; v_unknown text[]; v_map_before jsonb; v_map_after jsonb; v_was_checked boolean; v_before jsonb; v_after jsonb;` — merge `s public.products%rowtype; t public.products%rowtype; v_move_barcode boolean; v_before jsonb; v_after jsonb; v_favorites integer; v_superseded integer;` — revert `r public.product_revisions%rowtype; p public.products%rowtype; v_marker text; v_changes jsonb; v_previous jsonb;`. Each is `language plpgsql security definer set search_path = ''` (open work: `language sql stable security definer set search_path = ''`), starts with `v_apply boolean := coalesce(p_apply, false);` in `declare` (not open work), and writes only inside `if v_apply then ... end if;`.

`admin_set_founder` — body:
```sql
  if nullif(btrim(p_email), '') is null or p_is_founder is null then
    raise exception 'an email and the founder flag are required' using errcode = '22023';
  end if;
  select u.id into v_user_id from auth.users u
    where lower(u.email) = lower(btrim(p_email)) order by u.created_at limit 1;
  if v_user_id is null then
    raise exception 'no account with the email %', btrim(p_email) using errcode = 'P0002';
  end if;
  select * into v_profile from public.profiles pr where pr.id = v_user_id for update;
  if not found then
    raise exception 'account % has no profile', v_user_id using errcode = 'P0002';
  end if;
  v_action := case when p_is_founder then 'founder grant' else 'founder revoke' end;
  v_before := jsonb_build_object('is_founder', v_profile.is_founder, 'reputation', v_profile.reputation);
  if v_profile.is_founder = p_is_founder then
    return jsonb_build_object('action', v_action, 'user_id', v_user_id, 'changed', false,
      'applied', false, 'before', v_before, 'after', v_before);
  end if;
  v_reputation := case when p_is_founder then v_profile.reputation + 500
                       else greatest(v_profile.reputation - 500, 0) end;
  if v_apply then
    update public.profiles set is_founder = p_is_founder, reputation = v_reputation
      where id = v_user_id;
  end if;
  return jsonb_build_object('action', v_action, 'user_id', v_user_id, 'changed', true,
    'applied', v_apply, 'before', v_before,
    'after', jsonb_build_object('is_founder', p_is_founder, 'reputation', v_reputation));
```
(`guard_profiles_trust` lets this through: it runs as the owner, not as `anon`/`authenticated`.)

`admin_remove_product` — lock the row (`select * into p from public.products where id = p_product_id for update;`), P0002 if missing, 55000 `'product % was merged into %'` if `p.merged_into is not null`. `v_before := {is_archived, status, verified}` from the row; `v_after := jsonb_build_object('is_archived', true, 'status', 'unchecked', 'verified', false)`. `changed := v_before <> v_after` (a product archived the old way but still checked is changed). Apply: `update public.products set is_archived = true, status = 'unchecked', verified = false where id = p.id;` then `perform public.record_moderation_revision(p.id, 'remove', v_after, v_before, p_note);`. Return `{action: 'remove', product_id, name_he, changed, applied: v_apply and changed, before, after}`. Pending revisions stay pending (votes resume after a restore).

`admin_restore_product` — exact body:
```sql
  select * into p from public.products where id = p_product_id for update;
  if not found then
    raise exception 'product % not found', p_product_id using errcode = 'P0002';
  end if;
  if p.merged_into is not null then
    raise exception 'product % was merged into %; open that product instead', p.id, p.merged_into
      using errcode = '55000';
  end if;

  -- Allergens to add as contains: catalog id, English or Hebrew name.
  select coalesce(array_agg(x.v), '{}') into v_unknown
    from unnest(coalesce(p_add_contains, '{}')) as x(v)
    where not exists (
      select 1 from public.allergens a
      where btrim(x.v) in (a.id::text, a.name_he) or lower(btrim(x.v)) = lower(a.name_en));
  if cardinality(v_unknown) > 0 then
    raise exception 'unknown allergen(s): %', array_to_string(v_unknown, ', ')
      using errcode = '22023';
  end if;
  select coalesce(array_agg(a.id), '{}') into v_add
    from public.allergens a
    where exists (
      select 1 from unnest(coalesce(p_add_contains, '{}')) as x(v)
      where btrim(x.v) in (a.id::text, a.name_he) or lower(btrim(x.v)) = lower(a.name_en));

  if not p.is_archived then
    if cardinality(v_add) > 0 then
      raise exception 'product % is not removed; file a correction instead', p.id
        using errcode = '55000';
    end if;
    v_before := jsonb_build_object('is_archived', false, 'status', p.status, 'verified', p.verified);
    return jsonb_build_object('action', 'restore', 'product_id', p.id, 'name_he', p.name_he,
      'changed', false, 'applied', false, 'before', v_before, 'after', v_before);
  end if;

  v_map_before := public.product_allergen_map(p.id);
  select v_map_before || coalesce(jsonb_object_agg(a::text, 'contains'::text), '{}'::jsonb)
    into v_map_after
    from unnest(v_add) as a;

  -- Checked before it was removed (or archived the old way while checked).
  v_was_checked := p.status in ('checked', 'under_review')
    or coalesce((
      select r.previous ->> 'status' in ('checked', 'under_review')
      from public.product_revisions r
      where r.product_id = p.id and r.kind = 'moderation' and r.state = 'accepted'
        and 'remove' = any(r.reasons)
      order by r.created_at desc
      limit 1), false);

  v_before := jsonb_build_object('is_archived', true, 'status', p.status, 'verified', p.verified);
  v_after := jsonb_build_object('is_archived', false, 'status', 'unchecked', 'verified', false);
  if v_map_after <> v_map_before then
    v_before := v_before || jsonb_build_object('allergens', v_map_before);
    v_after := v_after || jsonb_build_object('allergens', v_map_after);
  end if;

  if v_apply then
    update public.products set is_archived = false, status = 'unchecked', verified = false
      where id = p.id;
    if v_map_after <> v_map_before then
      delete from public.product_allergens pa
        where pa.product_id = p.id and pa.allergen_id = any(v_add);
      insert into public.product_allergens (product_id, allergen_id, severity)
        select p.id, a, 'contains' from unnest(v_add) as a;
      perform public.rebase_pending_allergen_edits(p.id, v_map_before);
    end if;
    perform public.record_moderation_revision(p.id, 'restore', v_after, v_before, p_note);
    if v_was_checked then
      perform public.open_recheck_revision(p.id, 'בדיקה חוזרת: המוצר הוחזר למאגר');
    end if;
  end if;

  return jsonb_build_object('action', 'restore', 'product_id', p.id, 'name_he', p.name_he,
    'changed', true, 'applied', v_apply, 'before', v_before, 'after', v_after,
    'recheck', v_was_checked,
    'added_contains', (select coalesce(jsonb_agg(a.name_en order by a.name_en), '[]'::jsonb)
                       from public.allergens a where a.id = any(v_add)));
```

`admin_set_discontinued` — 22023 if `p_discontinued is null`; lock row, P0002; `v_before := {is_discontinued: p.is_discontinued}`, `v_after := {is_discontinued: p_discontinued}`; no-op when equal; apply: update + `record_moderation_revision(p.id, case when p_discontinued then 'discontinue' else 'undiscontinue' end, v_after, v_before, p_note)`. `action` = `'discontinue'` / `'undiscontinue'`.

`admin_merge_products` — exact body:
```sql
  if p_source_id is null or p_target_id is null or p_source_id = p_target_id then
    raise exception 'merge needs two different products' using errcode = '22023';
  end if;
  -- Lock both rows in id order, so two merges cannot deadlock.
  perform 1 from public.products pr where pr.id in (p_source_id, p_target_id)
    order by pr.id for update;
  select * into s from public.products where id = p_source_id;
  if not found then
    raise exception 'product % not found', p_source_id using errcode = 'P0002';
  end if;
  select * into t from public.products where id = p_target_id;
  if not found then
    raise exception 'product % not found', p_target_id using errcode = 'P0002';
  end if;
  if s.merged_into = t.id then
    return jsonb_build_object('action', 'merge', 'product_id', s.id, 'name_he', s.name_he,
      'target_id', t.id, 'target_name_he', t.name_he, 'changed', false, 'applied', false,
      'before', '{}'::jsonb, 'after', '{}'::jsonb);
  end if;
  if s.merged_into is not null then
    raise exception 'product % was already merged into %', s.id, s.merged_into
      using errcode = '55000';
  end if;
  if t.is_archived then
    raise exception 'target % is removed or merged; restore it, or merge into its target', t.id
      using errcode = '55000';
  end if;

  v_move_barcode := s.barcode is not null and t.barcode is null;
  v_before := jsonb_build_object(
    'source', jsonb_build_object('is_archived', s.is_archived, 'merged_into', s.merged_into,
      'status', s.status, 'verified', s.verified, 'barcode', s.barcode),
    'target', jsonb_build_object('barcode', t.barcode));
  v_after := jsonb_build_object(
    'source', jsonb_build_object('is_archived', true, 'merged_into', t.id,
      'status', 'unchecked', 'verified', false,
      'barcode', case when v_move_barcode then null else s.barcode end),
    'target', jsonb_build_object('barcode', coalesce(t.barcode, s.barcode)));
  select count(*) into v_favorites from public.favorites f where f.product_id = s.id;
  select count(*) into v_superseded from public.product_revisions r
    where r.product_id = s.id and r.state = 'pending';

  if v_apply then
    update public.products
      set is_archived = true, merged_into = t.id, status = 'unchecked', verified = false,
          barcode = case when v_move_barcode then null else barcode end
      where id = s.id;
    if v_move_barcode then
      update public.products set barcode = s.barcode where id = t.id;
      perform public.record_moderation_revision(t.id, 'merge_target',
        jsonb_build_object('barcode', s.barcode), jsonb_build_object('barcode', null::text), p_note);
    end if;
    -- No chains: products merged into the source now point to the target.
    update public.products set merged_into = t.id where merged_into = s.id;
    insert into public.favorites (user_id, product_id, created_at)
      select f.user_id, t.id, f.created_at from public.favorites f where f.product_id = s.id
      on conflict (user_id, product_id) do nothing;
    delete from public.favorites f where f.product_id = s.id;
    -- An archived product takes no votes, so its pending revisions are closed.
    update public.product_revisions r set state = 'superseded', decided_at = now()
      where r.product_id = s.id and r.state = 'pending';
    perform public.record_moderation_revision(s.id, 'merge', v_after -> 'source',
      v_before -> 'source', p_note);
  end if;

  return jsonb_build_object('action', 'merge', 'product_id', s.id, 'name_he', s.name_he,
    'target_id', t.id, 'target_name_he', t.name_he, 'changed', true, 'applied', v_apply,
    'barcode_moved', v_move_barcode, 'favorites_moved', v_favorites,
    'revisions_superseded', v_superseded, 'before', v_before, 'after', v_after);
```

`admin_revert_revision` — exact body:
```sql
  select * into r from public.product_revisions where id = p_revision_id;
  if not found then
    raise exception 'revision % not found', p_revision_id using errcode = 'P0002';
  end if;
  if r.kind <> 'edit' or r.state <> 'accepted' or coalesce(r.previous, '{}'::jsonb) = '{}'::jsonb then
    raise exception 'revision % is not an accepted correction with previous values', r.id
      using errcode = '22023';
  end if;
  select * into p from public.products where id = r.product_id for update;
  if p.is_archived then
    raise exception 'product % is removed or merged; restore it first', p.id using errcode = '55000';
  end if;

  v_marker := 'revert:' || r.id::text;
  if exists (select 1 from public.product_revisions o
             where o.product_id = p.id and o.state = 'accepted' and v_marker = any(o.reasons)) then
    return jsonb_build_object('action', 'revert', 'revision_id', r.id, 'product_id', p.id,
      'name_he', p.name_he, 'changed', false, 'applied', false,
      'before', '{}'::jsonb, 'after', '{}'::jsonb);
  end if;
  if exists (
    select 1 from public.product_revisions o
    where o.product_id = p.id and o.id <> r.id and o.state = 'accepted'
      and o.decided_at > r.decided_at
      and exists (select 1 from jsonb_object_keys(o.changes) as k where r.changes ? k)
  ) then
    raise exception 'a later accepted revision changed the same fields; revert that one first'
      using errcode = '55000';
  end if;

  select coalesce(jsonb_object_agg(e.key, e.value), '{}'::jsonb) into v_changes
    from jsonb_each(r.previous) as e
    where e.value is distinct from (
      case when e.key = 'allergens' then public.product_allergen_map(p.id)
           else to_jsonb(p) -> e.key end);
  if v_changes = '{}'::jsonb then
    return jsonb_build_object('action', 'revert', 'revision_id', r.id, 'product_id', p.id,
      'name_he', p.name_he, 'changed', false, 'applied', false,
      'before', '{}'::jsonb, 'after', '{}'::jsonb);
  end if;
  select coalesce(jsonb_object_agg(k,
           case when k = 'allergens' then public.product_allergen_map(p.id)
                else to_jsonb(p) -> k end), '{}'::jsonb)
    into v_previous
    from jsonb_object_keys(v_changes) as k;
  if nullif(btrim(v_changes ->> 'barcode'), '') is not null
     and exists (select 1 from public.products o
                 where o.barcode = v_changes ->> 'barcode' and o.id <> p.id) then
    raise exception 'barcode % belongs to another product', v_changes ->> 'barcode'
      using errcode = '23505';
  end if;

  if v_apply then
    -- Same field list as decide_product_revision, from v_changes.
    update public.products set
      name_he = case when v_changes ? 'name_he' then v_changes ->> 'name_he' else name_he end,
      barcode = case when v_changes ? 'barcode' then v_changes ->> 'barcode' else barcode end,
      brand_id = case when v_changes ? 'brand_id' then (v_changes ->> 'brand_id')::uuid else brand_id end,
      category = case when v_changes ? 'category' then v_changes ->> 'category' else category end,
      ingredients = case when v_changes ? 'ingredients' then v_changes ->> 'ingredients' else ingredients end,
      is_kosher = case when v_changes ? 'is_kosher' then (v_changes ->> 'is_kosher')::boolean else is_kosher end,
      image_url = case when v_changes ? 'image_url' then v_changes ->> 'image_url' else image_url end,
      label_photo_path = case when v_changes ? 'label_photo_path' then v_changes ->> 'label_photo_path' else label_photo_path end,
      country_of_manufacture = case when v_changes ? 'country_of_manufacture' then v_changes ->> 'country_of_manufacture' else country_of_manufacture end,
      manufacturer_name = case when v_changes ? 'manufacturer_name' then v_changes ->> 'manufacturer_name' else manufacturer_name end,
      importer_name = case when v_changes ? 'importer_name' then v_changes ->> 'importer_name' else importer_name end
      where id = p.id;
    if v_changes ? 'allergens' then
      delete from public.product_allergens where product_id = p.id;
      insert into public.product_allergens (product_id, allergen_id, severity)
        select p.id, e.key::uuid, e.value
        from jsonb_each_text(v_changes -> 'allergens') as e
        where e.value in ('contains', 'may_contain');
      perform public.rebase_pending_allergen_edits(p.id, v_previous -> 'allergens');
    end if;
    insert into public.product_revisions
      (product_id, kind, changes, previous, reasons, note, state, decided_at)
    values (p.id, 'edit', v_changes, v_previous, array['revert', v_marker],
            nullif(btrim(p_note), ''), 'accepted', now());
    -- The previous values may never have been checked: check again.
    update public.products set status = 'unchecked', verified = false where id = p.id;
    perform public.open_recheck_revision(p.id, 'בדיקה חוזרת: תיקון בוטל');
  end if;

  return jsonb_build_object('action', 'revert', 'revision_id', r.id, 'product_id', p.id,
    'name_he', p.name_he, 'changed', true, 'applied', v_apply,
    'before', v_previous, 'after', v_changes, 'recheck', true);
```

`admin_open_work` — exact body:
```sql
  select w.category, w.product_id, p.name_he, p.barcode, p.is_archived,
         w.item_id, w.created_at, w.detail
  from (
    select 'credible_allergen_correction'::text as category, 1 as rank,
           r.product_id, r.id as item_id, r.created_at,
           concat_ws(' | ', nullif(array_to_string(r.reasons, ', '), ''), r.note) as detail
      from public.product_revisions r
      where r.state = 'pending'
        and public.revision_is_credible_allergen_correction(r.id)
    union all
    select 'product_not_exists', 2, f.product_id, f.id, f.submitted_at, f.message
      from public.feedback_reports f
      where not f.resolved and f.type::text = 'product_not_exists'
    union all
    select 'allergen_report', 3, f.product_id, f.id, f.submitted_at, f.message
      from public.feedback_reports f
      where not f.resolved and f.type::text = 'allergens_wrong'
  ) w
  join public.products p on p.id = w.product_id
  order by w.rank, w.created_at, w.item_id
  limit least(greatest(coalesce(p_limit, 100), 1), 500);
```
(`f.type::text` compares as text on purpose: the new enum value may not be used as an enum literal in the transaction that adds it.)

Grants, after each function: `revoke execute on function public.<name>(<args>) from public, anon, authenticated;` then `grant execute on function public.<name>(<args>) to service_role;` with the argument lists of `_adminFunctions`. End the file with `notify pgrst, 'reload schema';`.

- [ ] **Step 6: Mirror in `supabase/schema.sql`**

Line 6 becomes `create type feedback_type as enum ('allergens_wrong', 'ingredients_wrong', 'image_mismatch', 'other', 'product_not_exists');` and the comment above it gains "`product_not_exists`: issue #656 (filed by #652's correction flow)". Append at the end of the file a section headed `-- Admin moderation (issue #656). Migration: supabase/migrations/20261225180000_add_moderation_functions.sql.` containing the two `alter table public.product_revisions ... kind_check` statements and every function and grant from sections 2–3, byte-identical to the migration (not the `alter type` line, not the `notify`).

- [ ] **Step 7: Run the SQL text tests**

Run: `env -C <repo>/app flutter test test/tool/moderation_schema_test.dart test/tool/feedback_type_schema_test.dart test/unit/models/feedback_type_test.dart test/tool/community_verification_schema_test.dart test/tool/verification_functions_schema_test.dart test/tool/schema_parity_test.dart`
Expected: all PASS.

- [ ] **Step 8: Commit**

`git -C <repo> add supabase/migrations/20261225180000_add_moderation_functions.sql supabase/schema.sql app/test/tool/moderation_schema_test.dart app/test/tool/feedback_type_schema_test.dart app/lib/models/feedback_type.dart app/test/unit/models/feedback_type_test.dart`
`git -C <repo> commit -m "feat(db): admin moderation functions for founders, merge, remove, restore, discontinue, revert (#656)" -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"`

---

### Task 2: Scratch stack — all migrations from scratch, parity, idempotency

**Files:** none in the repo (helper scripts live in `/tmp/issue-656-stack`, outside the repo).

**Interfaces:**
- Produces: a running scratch stack (API `http://127.0.0.1:56321`, DB container `supabase_db_allergy-detector-issue656`) and helpers `/tmp/issue-656-stack/psql.sh`, `/tmp/issue-656-stack/mod.sh`, `/tmp/issue-656-stack/mkuser.sh`, used by Task 7. Leave it running until Task 7 ends.

- [ ] **Step 1:** `docker info --format '{{.ServerVersion}}'` — prints a version. If it fails: release the claim and return `STOPPED scratch stack unavailable (no Docker)`.
- [ ] **Step 2:** `mkdir /tmp/issue-656-stack` — must succeed. If it already exists, it is not yours: stop and report, do not delete it.
- [ ] **Step 3:** `cp -r <repo>/supabase /tmp/issue-656-stack/supabase`
- [ ] **Step 4:** `sed -i -E -e 's/^project_id = "allergy-detector"/project_id = "allergy-detector-issue656"/' -e 's/^(port|shadow_port) = 54([0-9]{3})$/\1 = 56\2/' -e 's/^inspector_port = 8083$/inspector_port = 8656/' /tmp/issue-656-stack/supabase/config.toml`
- [ ] **Step 5:** `grep -nE '^(project_id|port|shadow_port|inspector_port) =' /tmp/issue-656-stack/supabase/config.toml` — expect `allergy-detector-issue656`, every port `56xxx`, inspector `8656`.
- [ ] **Step 6:** `env SUPABASE_WORKDIR=/tmp/issue-656-stack E2E_ENV_FILE=/tmp/issue-656-stack/e2e.env.json <repo>/scripts/e2e/supabase-up.sh` — every migration applies from scratch, ends with "Local Supabase is up". (This resets the **scratch** stack only.)
- [ ] **Step 7:** `env SUPABASE_WORKDIR=/tmp/issue-656-stack <repo>/scripts/e2e/check-schema-parity.sh` — exit 0.
- [ ] **Step 8: Write the helpers** (Write tool):

`/tmp/issue-656-stack/psql.sh`:
```bash
#!/usr/bin/env bash
# psql on the issue-656 scratch DB. $1 = SQL (or "-f -" with stdin).
set -euo pipefail
docker exec -i supabase_db_allergy-detector-issue656 psql -U postgres -d postgres -v ON_ERROR_STOP=1 -At -c "$1"
```
`/tmp/issue-656-stack/mod.sh`:
```bash
#!/usr/bin/env bash
# scripts/moderate.dart against the scratch stack. $1 = repo root, rest = CLI args.
set -euo pipefail
key="$(supabase status -o env --workdir /tmp/issue-656-stack | sed -n 's/^SERVICE_ROLE_KEY="\(.*\)"$/\1/p')"
repo="$1"; shift
cd "$repo"
SUPABASE_URL=http://127.0.0.1:56321 SUPABASE_SERVICE_ROLE_KEY="$key" exec dart scripts/moderate.dart "$@"
```
`/tmp/issue-656-stack/mkuser.sh`:
```bash
#!/usr/bin/env bash
# Creates a confirmed email user on the scratch stack. $1 = email. Prints the HTTP status.
set -euo pipefail
key="$(supabase status -o env --workdir /tmp/issue-656-stack | sed -n 's/^SERVICE_ROLE_KEY="\(.*\)"$/\1/p')"
curl -sS -o /dev/null -w '%{http_code}\n' -X POST http://127.0.0.1:56321/auth/v1/admin/users \
  -H "apikey: $key" -H "Authorization: Bearer $key" -H 'Content-Type: application/json' \
  -d "{\"email\":\"$1\",\"password\":\"scratch-Pass-656\",\"email_confirm\":true}"
```
- [ ] **Step 9: Re-apply the migration (idempotency):** `docker exec -i supabase_db_allergy-detector-issue656 psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f - < <repo>/supabase/migrations/20261225180000_add_moderation_functions.sql` — no ERROR.
- [ ] **Step 10: Clients cannot call an admin function:** `bash /tmp/issue-656-stack/psql.sh "set role authenticated; select count(*) from public.admin_open_work()"` — must FAIL with `permission denied for function admin_open_work`.
- [ ] **Step 11:** if any step failed because of the SQL, fix the migration and schema.sql together, re-run Task 1 Step 7, re-run Steps 9–10, and commit the fix as a new commit `fix(db): ... (#656)` with the footer (never amend).

---

### Task 3: CLI arguments and configuration (pure)

**Files:**
- Create: `app/tool/moderation/moderation_command.dart`, `app/tool/moderation/moderation_config.dart`
- Test: `app/test/tool/moderation_command_test.dart`, `app/test/tool/moderation_config_test.dart`

**Interfaces:**
- Produces (no imports, plain Dart VM):
```dart
final class ModerationUsageException implements Exception { const ModerationUsageException(this.message); final String message; } // toString => message; exit 2
sealed class ModerationCommand { const ModerationCommand(); }
final class ShowModerationUsage extends ModerationCommand { const ShowModerationUsage(); }
final class ModerationAction extends ModerationCommand {
  const ModerationAction({required this.name, required this.subject, required this.function, required this.params, required this.apply});
  final String name;      // 'founder grant', 'founder revoke', 'merge', 'remove', 'restore', 'discontinue', 'undiscontinue', 'revert'
  final String subject;   // email, product id, '<source> into <target>', or revision id
  final String function;  // admin_* name
  final Map<String, Object?> params; // without p_apply
  final bool apply;
  Map<String, Object?> get rpcParams => {...params, 'p_apply': apply};
}
final class ListOpenWork extends ModerationCommand { const ListOpenWork({this.limit = 100}); final int limit; }
const String moderationUsage;
ModerationCommand parseModerationArgs(List<String> args);

final class ModerationConfig { const ModerationConfig({required this.apiUrl, required this.serviceRoleKey}); final Uri apiUrl; final String serviceRoleKey; Uri get restUrl; } // toString redacts the key
Uri requireModerationApiUrl(String raw);
ModerationConfig resolveModerationConfig(Map<String, String> environment);
```

Command table (`params`; `p_note` is the `--note` text or `null`, always present for product commands):

| CLI | `function` | `params` |
|---|---|---|
| `founder grant <email>` | `admin_set_founder` | `p_email`, `p_is_founder: true` |
| `founder revoke <email>` | `admin_set_founder` | `p_email`, `p_is_founder: false` |
| `merge <source-id> <target-id>` | `admin_merge_products` | `p_source_id`, `p_target_id`, `p_note` |
| `remove <product-id>` | `admin_remove_product` | `p_product_id`, `p_note` |
| `restore <product-id> [--contains a[,b]]...` | `admin_restore_product` | `p_product_id`, `p_add_contains` (list, `[]` when absent), `p_note` |
| `discontinue <product-id>` / `undiscontinue <product-id>` | `admin_set_discontinued` | `p_product_id`, `p_discontinued: true/false`, `p_note` |
| `revert <revision-id>` | `admin_revert_revision` | `p_revision_id`, `p_note` |
| `open-work [--limit n]` | (ListOpenWork) | |

`moderationUsage` starts with `Usage: dart scripts/moderate.dart <command> [arguments] [--note <text>] [--apply]`, lists every row above with one line of what it does, the options `--apply` ("change data; without it, only show what would change"), `--note <text>`, `--contains`, `--limit` (1–500, default 100), `-h, --help`, the environment (`SUPABASE_URL`: `https://<project>.supabase.co`, or `http://127.0.0.1:<port>` / `http://localhost:<port>` for a local stack; `SUPABASE_SERVICE_ROLE_KEY`: never written or printed), and `Exit codes: 0 ok, help or dry run; 1 the server refused or a request failed; 2 usage or configuration error.`

- [ ] **Step 1: Write the failing tests** `app/test/tool/moderation_command_test.dart` (import `../../tool/moderation/moderation_command.dart`; `const id1 = 'c0000000-0000-0000-0000-000000000001'; const id2 = '06560000-0000-4000-8000-000000000001';`):
  - `'no arguments, -h and --help show the usage'` → `isA<ShowModerationUsage>()` for `[]`, `['-h']`, `['--help']`.
  - `'remove is a dry run unless --apply'`: `parseModerationArgs(['remove', id1])` is `ModerationAction` with `function == 'admin_remove_product'`, `params == {'p_product_id': id1, 'p_note': null}`, `apply == false`, `rpcParams['p_apply'] == false`, `name == 'remove'`, `subject == id1`; with `['remove', id1, '--apply', '--note', 'ריקול']` → `apply == true`, `params['p_note'] == 'ריקול'`.
  - `'flags may come before the command'`: `['--apply', 'remove', id1]` → `apply == true`.
  - `'founder grant and revoke take an email'`: grant → `{'p_email': 'a@example.test', 'p_is_founder': true}`, `name == 'founder grant'`; revoke → `p_is_founder: false`.
  - `'merge takes source then target'`: params `{'p_source_id': id1, 'p_target_id': id2, 'p_note': null}`, `subject == '$id1 into $id2'`.
  - `'restore collects --contains, repeated or comma separated'`: `['restore', id1, '--contains', 'Sesame, חרדל', '--contains', 'Milk']` → `p_add_contains == ['Sesame', 'חרדל', 'Milk']`; without it → `[]`.
  - `'discontinue and undiscontinue'` → `p_discontinued` true / false, function `admin_set_discontinued`.
  - `'revert takes a revision id'` → `{'p_revision_id': id1, 'p_note': null}`.
  - `'open-work takes --limit'`: default `limit == 100`; `['open-work', '--limit', '20']` → 20.
  - `'usage errors'` — each throws `isA<ModerationUsageException>()`: `['frobnicate']`, `['remove']`, `['remove', id1, id2]`, `['remove', 'not-a-uuid']`, `['founder', 'promote', 'a@example.test']`, `['founder', 'grant', 'not-an-email']`, `['founder', 'grant', 'a@example.test', '--note', 'x']`, `['merge', id1, id1]`, `['remove', id1, '--note']`, `['remove', id1, '--contains', 'Milk']`, `['restore', id1, '--contains', 'Milk,,Soy']`, `['open-work', '--apply']`, `['open-work', '--limit', '0']`, `['open-work', '--limit', '501']`, `['open-work', '--limit', 'x']`, `['remove', id1, '--limit', '5']`, `['remove', id1, '--apply', '--apply']`. The message of each ends with `moderationUsage`.

`app/test/tool/moderation_config_test.dart`:
  - `'accepts a hosted https project URL'`: `requireModerationApiUrl('https://abcd.supabase.co/')` → `Uri.parse('https://abcd.supabase.co')`.
  - `'accepts a local http stack'`: `'http://127.0.0.1:56321'` and `'http://localhost:54321'` pass, keeping the port.
  - `'refuses plain http to anything but a local stack, and odd URLs'`: each throws `ModerationUsageException`: `'http://abcd.supabase.co'`, `'ftp://127.0.0.1'`, `'https://user:pw@abcd.supabase.co'`, `'https://abcd.supabase.co/rest/v1'`, `'https://abcd.supabase.co?x=1'`, `''`, `'not a url'`.
  - `'resolves both values from the environment'`: `resolveModerationConfig({'SUPABASE_URL': 'https://abcd.supabase.co', 'SUPABASE_SERVICE_ROLE_KEY': 'secret-key-656'})` → `restUrl == Uri.parse('https://abcd.supabase.co/rest/v1')`.
  - `'missing values are configuration errors that never show the key'`: missing URL → message contains `SUPABASE_URL`; missing key → message contains `SUPABASE_SERVICE_ROLE_KEY`; with key `'secret-key-656'` and a bad URL, the message does not contain `secret-key-656`.
  - `'toString redacts the key'`: `ModerationConfig(...).toString()` contains `<redacted>` and not the key.

- [ ] **Step 2:** `env -C <repo>/app flutter test test/tool/moderation_command_test.dart test/tool/moderation_config_test.dart` — FAIL (files missing).
- [ ] **Step 3: Implement both files.** Parsing: one pass that collects flags (`--apply`, `--note <v>`, `--contains <v>`, `--limit <v>`, `-h`/`--help`) and positionals; then dispatch on the first positional. UUID regex as in `seed_config.dart`; email regex `^[^@\s]+@[^@\s]+\.[^@\s]+$`. A flag not allowed for the command, a missing flag value, or a repeated `--apply`/`--note`/`--limit` is a usage error. Error = `ModerationUsageException('$reason\n\n$moderationUsage')`. Config: `https` for any host; `http` only for `127.0.0.1` / `localhost`; no user info, path empty or `/`, no query/fragment; returns `scheme://host[:port]`. Header comment in each file: pure, no imports, unit-tested in the matching test file, issue #656.
- [ ] **Step 4:** same command as Step 2 — PASS.
- [ ] **Step 5: Commit** — `git -C <repo> add app/tool/moderation app/test/tool/moderation_command_test.dart app/test/tool/moderation_config_test.dart` then `git -C <repo> commit -m "feat(admin): moderation CLI arguments and configuration (#656)" -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"`

---

### Task 4: CLI runner, output, entry point

**Files:**
- Create: `app/tool/moderation/moderation_runner.dart`, `app/tool/moderation.dart`, `scripts/moderate.dart`
- Test: `app/test/tool/moderation_runner_test.dart`

**Interfaces:**
- Consumes: Task 3 types; `PostgrestRequest` (`app/tool/e2e_seed/seed_plan.dart`), `PostgrestResponse` / `SendRequest` (`seed_runner.dart`), `httpSender` / `seedHttpClient` (`http_sender.dart`).
- Produces:
```dart
final class ModerationFailure implements Exception {
  const ModerationFailure({required this.command, required this.statusCode, this.code, required this.message});
  final String command; final int statusCode; final String? code; final String message;
  // toString: '$command refused (HTTP $statusCode, $code): $message'  (', $code' omitted when null)
}
PostgrestRequest moderationRequest(Uri restUrl, String function, Map<String, Object?> params); // POST <restUrl>/rpc/<function>, body jsonEncode(params)
Future<List<String>> runModeration({required SendRequest send, required Uri restUrl, required ModerationCommand command});
List<String> describeActionResult(ModerationAction action, Map<String, Object?> result);
List<String> describeOpenWork(List<Map<String, Object?>> rows);
```

Output, exactly:
- Action: line 1 `'${action.name} ${action.subject}'`, plus `' (${name_he})'` when the result has `name_he`, plus for merge `' (<name_he> into <target_name_he>)'` instead. Then one line per changed value, sorted by key: `'  <key>: <before> -> <after>'`, where `before`/`after` are flattened with `.` (`source.barcode`, `allergens.<id>`) and only keys whose values differ are printed. Then, when present: `'  barcode moved: <true|false>'`, `'  favorites moved: <n>'`, `'  pending revisions closed: <n>'`, `'  added as contains: <a, b>'` (only when non-empty), `'  re-check opened: two trusted confirmations make it checked again'` (when `recheck == true` and applied) or `'  a re-check will be opened'` (dry run). Last line: `changed == false` → `'Nothing to change: it is already in that state.'`; `applied == true` → `'Applied.'`; else `'Dry run: nothing was changed. Run again with --apply to make this change.'`. Value text: `null` → `null`, a list → its items joined by `, ` in `[...]`, otherwise `toString()`.
- Open work: empty → `['Open work: nothing open.']`. Else `'Open work: <n> item(s)'`, then per row `'[<label>] <product_name_he> (<barcode or "no barcode">)<" REMOVED" when product_archived> product <product_id>, <kind> <item_id>, <created_at>'` and, when `detail` is non-empty, `'    <detail>'`. Labels / kinds: `credible_allergen_correction` → `credible allergen correction` / `revision`; `product_not_exists` → `reported as not existing` / `report`; `allergen_report` → `allergen report` / `report`; any other category → the raw category / `item`.
- Failure: non-2xx → parse the body as PostgREST error JSON (`code`, `message`; append `' (hint: <hint>)'` when `hint` is non-empty); a body that is not that JSON becomes the message as is. `command` = `action.name` or `'open-work'`.

- [ ] **Step 1: Write the failing tests** `app/test/tool/moderation_runner_test.dart` with a fake `SendRequest` that records requests and returns a queued `PostgrestResponse`:
  - `'an action is one POST to its rpc with p_apply'`: `runModeration(command: parseModerationArgs(['remove', id1]))` → one request, `method == 'POST'`, `uri.path == '/rest/v1/rpc/admin_remove_product'`, `jsonDecode(body) == {'p_product_id': id1, 'p_note': null, 'p_apply': false}`.
  - `'dry run prints the change and how to apply it'`: response `{"action":"remove","product_id":id1,"name_he":"חטיף בוטנים","changed":true,"applied":false,"before":{"is_archived":false,"status":"checked","verified":true},"after":{"is_archived":true,"status":"unchecked","verified":false}}` → lines equal `['remove $id1 (חטיף בוטנים)', '  is_archived: false -> true', '  status: checked -> unchecked', '  verified: true -> false', 'Dry run: nothing was changed. Run again with --apply to make this change.']`.
  - `'applied and no-op footers'`: same with `"applied":true` → last line `'Applied.'`; `"changed":false` → last line `'Nothing to change: it is already in that state.'` and no `->` lines.
  - `'merge flattens source and target and shows the extras'`: response with `before {"source":{"barcode":"72900003","is_archived":false},"target":{"barcode":null}}`, `after {"source":{"barcode":null,"is_archived":true},"target":{"barcode":"72900003"}}`, `barcode_moved: true`, `favorites_moved: 1`, `revisions_superseded: 0`, names → contains `'  source.barcode: 72900003 -> null'`, `'  target.barcode: null -> 72900003'`, `'  barcode moved: true'`, `'  favorites moved: 1'`, `'  pending revisions closed: 0'`; first line `'merge $id1 into $id2 (<source name> into <target name>)'`.
  - `'restore shows added allergens and the re-check'`: `added_contains: ["Mustard"]`, `recheck: true`, `applied: true` → contains `'  added as contains: Mustard'` and `'  re-check opened: two trusted confirmations make it checked again'`.
  - `'open work lists each category with its label'`: rows of the three categories (one archived, one with null barcode, one with empty detail) → exact lines per the format above; empty list → `['Open work: nothing open.']`; request path `/rest/v1/rpc/admin_open_work`, body `{'p_limit': 100}`.
  - `'a refusal becomes a ModerationFailure with the server message'`: status 400, body `{"code":"55000","message":"product x was merged into y","details":null,"hint":null}` → throws `ModerationFailure` whose `toString()` is `'remove refused (HTTP 400, 55000): product x was merged into y'`.
  - `'a non-JSON error body is kept as the message'`: status 502, body `bad gateway` → `toString()` ends with `': bad gateway'`.
  - `'usage needs no request'`: `ShowModerationUsage` → `[moderationUsage]`, no request sent.
- [ ] **Step 2:** `env -C <repo>/app flutter test test/tool/moderation_runner_test.dart` — FAIL.
- [ ] **Step 3: Implement `moderation_runner.dart`** (only `dart:convert` and the e2e_seed imports; header comment: issue #656, pure apart from the injected sender, unit-tested).
- [ ] **Step 4: Implement `app/tool/moderation.dart`** `Future<void> main(List<String> args)`: parse; `ShowModerationUsage` → print usage, exit 0. Otherwise resolve config from `Platform.environment`, print `'Target: ${config.apiUrl}'`, then run with `seedHttpClient()` + `httpSender(client, serviceRoleKey: config.serviceRoleKey)` (close the client in `finally`), print each line. `ModerationUsageException` → stderr, `exitCode = 2`; `ModerationFailure`, `IOException`, `TimeoutException` → stderr, `exitCode = 1`. Header comment with usage, environment and exit codes, like `app/tool/seed_e2e.dart`.
- [ ] **Step 5: Create `scripts/moderate.dart`**: comment block (admin moderation, #656; run from the repo root; dry run by default; see `docs/admin/moderation-guide.md`; logic in `app/tool/moderation.dart`) and `import '../app/tool/moderation.dart' as moderation; Future<void> main(List<String> args) => moderation.main(args);`
- [ ] **Step 6:** `env -C <repo>/app flutter test test/tool/moderation_runner_test.dart test/tool/moderation_command_test.dart test/tool/moderation_config_test.dart` — PASS.
- [ ] **Step 7:** `env -C <repo> dart scripts/moderate.dart --help` — prints the usage, exit 0. Then `env -C <repo> -u SUPABASE_URL -u SUPABASE_SERVICE_ROLE_KEY dart scripts/moderate.dart open-work` — prints a message naming `SUPABASE_URL`; the tool call reports exit code 2.
- [ ] **Step 8:** `env -C <repo>/app flutter analyze tool` — No issues found.
- [ ] **Step 9: Commit** — add `app/tool/moderation/moderation_runner.dart app/tool/moderation.dart scripts/moderate.dart app/test/tool/moderation_runner_test.dart`; message `feat(admin): scripts/moderate.dart runs the moderation functions (#656)` + footer.

---

### Task 5: App — removed never green, merged leads to the target

**Files:**
- Modify: `app/lib/models/product.dart`, `app/lib/models/user_profile.dart`, `app/lib/models/scan_history_entry.dart`, `app/lib/services/product_service.dart`, `app/lib/services/scan_history_service.dart`, `app/lib/services/search_cache.dart`
- Test: `app/test/unit/models/product_test.dart`, `app/test/unit/models/user_profile_test.dart`, `app/test/unit/services/product_service_moderation_test.dart` (new), `app/test/unit/services/scan_history_service_test.dart`, `app/test/unit/services/search_cache_test.dart`

**Interfaces:**
- Produces: `Product.isDiscontinued` (`bool`, default `false`, from `is_discontinued`), `Product.mergedIntoId` (`String?`, from `merged_into`); `Product.fromJson` sets `verified` to `verified && !is_archived`; `ScanHistoryEntry redirectedTo(Product target)`; `ProductService.searchProduct` / `getById` / `getByIds` follow merges (Decision 8).

- [ ] **Step 1: Write the failing tests**
  - `product_test.dart`: `'fromJson reads is_discontinued and merged_into'` (`{'id':'1','name_he':'x','is_discontinued':true,'merged_into':'2'}` → `isDiscontinued` true, `mergedIntoId == '2'`; absent → false / null); `'an archived row is never verified (#656)'` (`{'verified': true, 'is_archived': true}` → `verified` false; `{'verified': true}` → true).
  - `user_profile_test.dart`, group `'verdictFor and removed products (#656)'`: a `Product(verified: true, isArchived: true)` with no allergens → `AllergenStatus.unchecked`; with a selected `contains` → `avoid`; with a selected `may_contain` → `caution`.
  - `product_service_moderation_test.dart`: a private `http.BaseClient` fake (same construction as `product_service_by_ids_test.dart`) that answers `products` requests from an in-memory `Map<String, Map<String, dynamic>> rows` by the query: `id=eq.<id>` → `[rows[id]]` or `[]`; `barcode=eq.<code>` → matching rows; `id=in.(a,b)` → matching rows; `product_allergens` → `[]`; records every request. Rows: `src` (archived, `merged_into: tgt`, barcode `7290000066318`, `verified: true`), `tgt` (`verified: true`), `gone` (archived, no merge, barcode `7290000066325`, `verified: true`), `tgt2` archived, and `hop` (archived, `merged_into: tgt2`). Tests:
    - `'getById follows merged_into to the target'` → `id == tgt`.
    - `'getById of a removed product returns it as not checked'` → `gone`, `isArchived` true, `verified` false.
    - `'getById stops at a removed target'` (`hop` → `tgt2`, `isArchived` true).
    - `'getById stops after three hops'`: rows `l0 → l1 → l2 → l3 → l4` (all archived) → returns `l3`, exactly 4 product requests.
    - `'searchProduct: a removed barcode is not found'` (`7290000066325` → `null`).
    - `'searchProduct: a merged barcode leads to the target'` (`7290000066318` → `id == tgt`).
    - `'getByIds also returns the targets of merged rows, in one extra request'`: `getByIds([src])` → ids `{src, tgt}`, 2 product requests; `getByIds([tgt])` → 1 request.
  - `scan_history_service_test.dart`, inside `'ScanHistoryService.refresh (#641)'`: `'a merged product is replaced by its target (#656)'` — record `_product('a', verified: true)`; server returns `Product(id: 'a', nameHe: 'ישן', isArchived: true, mergedIntoId: 'b')` and `_product('b', name: 'חדש', verified: true)` → stored ids `['b']`, `nameHe == 'חדש'`, `scannedAt` kept; `'a merged entry whose target is already in history appears once'` — history `b` then `a` (a newest), a merged into b → ids `['b']` with a's `scannedAt`.
  - `search_cache_test.dart`: `_fullProduct()` gains `isDiscontinued: true`, `_expectSameProduct` also compares `isDiscontinued`.
- [ ] **Step 2:** `env -C <repo>/app flutter test test/unit/models/product_test.dart test/unit/models/user_profile_test.dart test/unit/services/product_service_moderation_test.dart test/unit/services/scan_history_service_test.dart test/unit/services/search_cache_test.dart` — FAIL.
- [ ] **Step 3: Implement.**
  - `Product`: the two fields, doc comments (#656); `fromJson` comment: "an archived (removed or merged) product is never treated as checked, so no stale stored green can survive (#656)".
  - `UserProfile.verdictFor`: last line `product.verified && !product.isArchived ? safe : unchecked`; update the doc comment.
  - `ScanHistoryEntry.redirectedTo(Product target)` = `ScanHistoryEntry.fromProduct(target, scannedAt: scannedAt)`.
  - `ScanHistoryService.refresh`: per entry, if the fetched product has `mergedIntoId` and that target was fetched → `e.redirectedTo(target)`, else `e.refreshedFrom(p)` as today; keep only the first entry per `productId` (newest first). Doc comment: a merged product's entry becomes its target (#656).
  - `ProductService`: `static const _maxMergeHops = 3;` private `_productRow(String id)` (the existing `select('*, brands(name_he)').eq('id', id).maybeSingle()`); `getById` loops while the row has `merged_into` and hops < 3, then fetches allergens for the final row's id; `searchProduct` after `if (response == null) return null;`: `if (response['is_archived'] == true) { final target = response['merged_into'] as String?; return target == null ? null : getById(target); }`; `getByIds`: after the first query, collect `merged_into` values of the returned rows that are uuids and not already returned, fetch them with the same select in one `inFilter` request, map both lists. Update the doc comments (removed → not found by barcode; merged → target).
  - `SearchCache`: write and read `is_discontinued`.
- [ ] **Step 4:** same command as Step 2 — PASS. Then `env -C <repo>/app flutter test test/unit test/services` — PASS.
- [ ] **Step 5: Commit** — add the 6 lib files and 5 test files; message `fix(safety): a removed product is never green, a merged one leads to its target (#656)` + footer.

---

### Task 6: Product page notice (removed / discontinued)

**Files:**
- Create: `app/lib/widgets/product_notice_banner.dart`
- Modify: `app/lib/screens/product_details.dart`
- Test: `app/test/widgets/widgets/product_notice_banner_test.dart`, `app/test/widgets/screens/product_details_screen_test.dart`

**Interfaces:**
- Consumes: `Product.isArchived`, `Product.isDiscontinued` (Task 5).
- Produces:
```dart
enum ProductNotice {
  removed(Icons.block, 'המוצר הוסר מהמאגר', 'הוא לא מופיע בחיפוש ובסריקה, ואין לסמוך על המידע שבו. קראו את התווית על האריזה.'),
  discontinued(Icons.info_outline, 'המוצר הופסק', 'היצרן הפסיק לייצר אותו, וייתכן שעדיין יש אותו בחנויות. קראו את התווית על האריזה.');
  const ProductNotice(this.icon, this.title, this.body);
  final IconData icon; final String title; final String body;
  static ProductNotice? of(Product product); // archived → removed (wins), else discontinued → discontinued, else null
}
class ProductNoticeBanner extends StatelessWidget { const ProductNoticeBanner({super.key, required this.notice}); final ProductNotice notice; }
```
Banner layout: full-width `Container`, margin `EdgeInsetsDirectional.fromSTEB(AppSpacing.md, AppSpacing.md, AppSpacing.md, 0)`, padding `AppSpacing.md`, `colorScheme.surfaceContainerHigh`, radius 8; RTL `Row`: icon (20, `onSurfaceVariant`), `SizedBox(width: AppSpacing.sm)`, `Expanded` column with title (`AppTypography.labelBold`, `onSurface`) and body (`AppTypography.bodyXs`, `onSurfaceVariant`) separated by `AppSpacing.xs`; wrapped in `Semantics(container: true)`.

- [ ] **Step 1: Write the failing tests**
  - `product_notice_banner_test.dart` (wrap in `MaterialApp(home: Directionality(textDirection: TextDirection.rtl, child: Scaffold(body: ...)))`): `'ProductNotice.of picks removed over discontinued'` (archived+discontinued → removed; discontinued → discontinued; neither → null); `'shows the title, body and icon'` for each value (`find.text(title)`, `find.text(body)`, `find.byIcon(icon)`); `'works in dark theme'` (`MaterialApp(theme: buildDarkAppTheme(), ...)` from `package:app/theme/app_theme.dart`, and expect the title). Use `buildAppTheme()` for the light cases.
  - `product_details_screen_test.dart`: `'a removed product shows the removed notice and is not Safe (#656)'` — product `verified: true, isArchived: true`, no allergens → `find.text('המוצר הוסר מהמאגר')` one widget, `find.text('בטוח')` nothing, `find.text(ProductVerdict.uncheckedLabel)` found; `'a discontinued product shows the discontinued notice'`; `'a normal product shows no notice'` (neither title found).
- [ ] **Step 2:** `env -C <repo>/app flutter test test/widgets/widgets/product_notice_banner_test.dart test/widgets/screens/product_details_screen_test.dart` — FAIL.
- [ ] **Step 3: Implement** the widget file and, in `ProductDetailsScreen.build`, right after the status `E2ETarget`: `if (ProductNotice.of(product) case final notice?) ProductNoticeBanner(notice: notice),`.
- [ ] **Step 4:** same as Step 2 — PASS. Then `env -C <repo>/app flutter test test/widgets test/a11y` — PASS (no a11y file is edited).
- [ ] **Step 5: Commit** — message `feat(product): removed and discontinued notices on the product page (#656)` + footer.

---

### Task 7: Scratch-stack run of every command

Uses the Task 2 stack and helpers. One command per call. `mod.sh <repo> <args>` below means `bash /tmp/issue-656-stack/mod.sh <repo> <args>`; a "check" is `bash /tmp/issue-656-stack/psql.sh "<sql>"`; ids written C1/C2/C3/M are replaced by the full ids below when you type the command. `C1 = c0000000-0000-0000-0000-000000000001`, `C2 = …0002`, `C3 = …0003` (seed products, barcodes `72900001`–`72900003`), `M = 06560000-0000-4000-8000-000000000001`. Mustard `a0000000-0000-0000-0000-000000000011`, Sesame `a0000000-0000-0000-0000-000000000007`. Save each command's output for the PR body (short).

- [ ] **Step 1: Users** — `bash /tmp/issue-656-stack/mkuser.sh founder-a@example.test`, then `founder-b@example.test`, then `member@example.test`: each prints `200`.
- [ ] **Step 2: founder grant (dry run)** — `bash /tmp/issue-656-stack/mod.sh <repo> founder grant founder-a@example.test` → `is_founder: false -> true`, `reputation: 0 -> 500`, Dry run line. Check: `bash /tmp/issue-656-stack/psql.sh "select reputation, is_founder from public.profiles p join auth.users u on u.id = p.id where u.email = 'founder-a@example.test'"` → `0|f`.
- [ ] **Step 3: founder grant --apply** for founder-a and founder-b (two calls) → `Applied.`; the check query → `500|t`. Re-run for founder-a → `Nothing to change…`.
- [ ] **Step 4: founder revoke** — `member@example.test`: revoke → Nothing to change; grant `--apply`; revoke `--apply` → `reputation: 500 -> 0`; check → `0|f`.
- [ ] **Step 5: An accepted correction on C1 (real #646 flow)** —
  `bash /tmp/issue-656-stack/psql.sh "update public.products set label_photo_path = 'scratch/label-c1.jpg' where id = 'c0000000-0000-0000-0000-000000000001'"`
  `bash /tmp/issue-656-stack/psql.sh "select set_config('request.jwt.claims', json_build_object('sub', (select id from auth.users where email = 'founder-a@example.test'), 'role', 'authenticated')::text, false); select public.propose_product_correction('c0000000-0000-0000-0000-000000000001', jsonb_build_object('allergens', public.product_allergen_map('c0000000-0000-0000-0000-000000000001') || jsonb_build_object('a0000000-0000-0000-0000-000000000007', 'contains')), array['allergens'], 'scratch correction')"`
  `bash /tmp/issue-656-stack/psql.sh "select set_config('request.jwt.claims', json_build_object('sub', (select id from auth.users where email = 'founder-b@example.test'), 'role', 'authenticated')::text, false); select * from public.vote_on_revision((select id from public.product_revisions where product_id = 'c0000000-0000-0000-0000-000000000001' and kind = 'edit' and state = 'pending' order by created_at desc limit 1), 'confirm')"` → last line `accepted|checked`.
  `bash /tmp/issue-656-stack/psql.sh "select id from public.product_revisions where product_id = 'c0000000-0000-0000-0000-000000000001' and kind = 'edit' and state = 'accepted'"` → note the id as REV.
- [ ] **Step 6: revert** — `mod.sh <repo> revert REV` → `allergens.a0000000-0000-0000-0000-000000000007: contains -> absent`, a re-check will be opened, Dry run. `--apply` → Applied + re-check opened. Checks: `select status, verified from public.products where id = 'c0000000-0000-0000-0000-000000000001'` → `unchecked|f`; `select count(*) from public.product_allergens where product_id = 'c0000000-0000-0000-0000-000000000001' and allergen_id = 'a0000000-0000-0000-0000-000000000007'` → `0`; `select reasons from public.product_revisions where product_id = 'c0000000-0000-0000-0000-000000000001' and state = 'accepted' order by decided_at desc limit 1` → `{revert,revert:REV}`. Re-run `revert REV --apply` → Nothing to change.
- [ ] **Step 7: re-check makes it checked again** — vote `confirm` on `(select id from public.product_revisions where product_id = 'c0000000-0000-0000-0000-000000000001' and state = 'pending' and changes = '{}'::jsonb)` as founder-a, then as founder-b (same `set_config` pattern as Step 5) → second call `accepted|checked`.
- [ ] **Step 8: remove** — `mod.sh <repo> remove c0000000-0000-0000-0000-000000000001` → `is_archived: false -> true`, `status: checked -> unchecked`, `verified: true -> false`, Dry run. `--apply --note "scratch recall"` → Applied. Check `select is_archived, status, verified from public.products where id = 'c0000000-0000-0000-0000-000000000001'` → `t|unchecked|f`; `select reasons, note from public.product_revisions where product_id = 'c0000000-0000-0000-0000-000000000001' and kind = 'moderation'` → `{remove}|scratch recall`. Re-run `--apply` → Nothing to change.
- [ ] **Step 9: restore with an allergen** — `mod.sh <repo> restore c0000000-0000-0000-0000-000000000001 --contains Mustrad` → refused, `unknown allergen(s): Mustrad`, exit 1; check C1 still `t|unchecked|f`. `restore … --contains Mustard` → `allergens.a0000000-0000-0000-0000-000000000011: absent -> contains`, `is_archived: true -> false`, a re-check will be opened. `--contains Mustard --apply` → Applied, `added as contains: Mustard`, re-check opened. Checks: `f|unchecked|f`; `select severity from public.product_allergens where product_id = 'c0000000-0000-0000-0000-000000000001' and allergen_id = 'a0000000-0000-0000-0000-000000000011'` → `contains`; `select count(*) from public.product_revisions where product_id = 'c0000000-0000-0000-0000-000000000001' and state = 'pending' and changes = '{}'::jsonb` → `1`. Re-run `restore … --apply` (no `--contains`) → Nothing to change.
- [ ] **Step 10: discontinue** — `discontinue C2` (dry), `--apply`, re-run `--apply` (Nothing to change), `undiscontinue C2 --apply` (Applied). Check `select is_discontinued from public.products where id = 'c0000000-0000-0000-0000-000000000002'` → `f`; two moderation revisions on C2 (`{discontinue}`, `{undiscontinue}`).
- [ ] **Step 11: merge with barcode move** —
  `bash /tmp/issue-656-stack/psql.sh "insert into public.products (id, name_he) values ('06560000-0000-4000-8000-000000000001', 'מוצר יעד למיזוג')"`
  `bash /tmp/issue-656-stack/psql.sh "insert into public.favorites (user_id, product_id) select id, 'c0000000-0000-0000-0000-000000000003' from auth.users where email = 'member@example.test'"`
  `mod.sh <repo> merge c0000000-0000-0000-0000-000000000003 06560000-0000-4000-8000-000000000001` → `source.barcode: 72900003 -> null`, `target.barcode: null -> 72900003`, `barcode moved: true`, `favorites moved: 1`, Dry run. `--apply` → Applied. Checks: `select is_archived, merged_into, barcode from public.products where id = 'c0000000-0000-0000-0000-000000000003'` → `t|06560000-0000-4000-8000-000000000001|`; `select barcode from public.products where id = '06560000-0000-4000-8000-000000000001'` → `72900003`; `select count(*) from public.favorites where product_id = '06560000-0000-4000-8000-000000000001'` → `1`; `select reasons from public.product_revisions where kind = 'moderation' and product_id in ('c0000000-0000-0000-0000-000000000003', '06560000-0000-4000-8000-000000000001') order by product_id` → `{merge}` and `{merge_target}`. Re-run `--apply` → Nothing to change.
- [ ] **Step 12: merge without barcode move, and refusals** — `merge C2 M --apply` → `barcode moved: false`; check C2 barcode still `72900002`. `remove C3` → refused (`was merged into`), exit 1. `merge C1 C3` → refused (`target … is removed or merged`), exit 1.
- [ ] **Step 13: open work** —
  `bash /tmp/issue-656-stack/psql.sh "insert into public.feedback_reports (product_id, type, message) values ('06560000-0000-4000-8000-000000000001', 'allergens_wrong', 'scratch: sesame missing'), ('c0000000-0000-0000-0000-000000000001', 'product_not_exists', 'scratch: not in stores')"`
  a new credible correction on C1 by founder-a (Step 5 propose pattern, adding Sesame `contains`).
  `mod.sh <repo> open-work` → `Open work: 3 item(s)` with the credible correction first, then `[reported as not existing]`, then `[allergen report]`.
- [ ] **Step 14: usage error against the stack** — `mod.sh <repo> remove not-a-uuid` → usage text, exit 2.
- [ ] **Step 15: teardown (only what this plan started)** — `supabase --workdir /tmp/issue-656-stack stop --no-backup`, then `rm -rf /tmp/issue-656-stack`. Never `supabase stop --all`.

If a step's output differs from the expectation because of a bug, fix it (SQL in both files, or Dart), re-run the affected tests, commit `fix(...): ... (#656)` with the footer, and repeat the step (for SQL: re-apply the migration file as in Task 2 Step 9 first).

---

### Task 8: Documentation (guide, scripts README, screen index)

**Files:**
- Modify: `docs/admin/moderation-guide.md`, `scripts/README.md`, `docs/superpowers/specs/2026-05-19-stitch-screens/index.md`

- [ ] **Step 1: `docs/admin/moderation-guide.md`.** Keep Feedback Triage (report images, access) and Allergen Catalog. Changes:
  - New section **Moderation commands (`scripts/moderate.dart`)** after the Overview: run from the repo root; set `SUPABASE_URL` and `SUPABASE_SERVICE_ROLE_KEY` in the shell from the dashboard (Project Settings → API), never in a file in the repo; every command is a dry run until `--apply`; `--note` is stored with the revision; exit codes; re-running is safe. A table of the commands (Task 3 command table) with one line each.
  - **Founders:** `founder grant <email>` (+500 reputation, founder mark; the account must have signed in with that email once), `founder revoke <email>`.
  - **Open work:** `open-work`; what each category means and the next step (credible correction → founders vote in the app; reported as not existing → check, then `remove`; allergen report → a founder files a correction, then mark the report `resolved` in the Table Editor).
  - **Merge duplicates:** compare label photos first; `merge <duplicate> <keep>`; barcode rule; favorites/history lead to the kept product; pending revisions of the duplicate are closed.
  - **Remove / restore:** effects (hidden from search and scan, never green, notice on the product page; restore → unchecked, re-check opened if it was checked).
  - **Discontinued:** `discontinue` / `undiscontinue`; still found, with a note.
  - **Revert an accepted correction:** find the revision id in `product_revisions` (Table Editor, filter `product_id`, `state = accepted`); `revert <revision-id>`; the product goes back to the previous values, becomes unchecked and gets a re-check; refused when a later accepted revision changed the same fields (revert that one first).
  - **Recall for an undeclared allergen** (maintainer comment on #656), numbered: (1) find the product by barcode; (2) if two trusted people can act now, one files the allergen correction in the app and the other confirms it: the product turns red for that allergen; (3) otherwise run `remove <id> --note "<recall link>" --apply` at once: until a correction is confirmed the product would show grey, not red; (4) when the correction can be confirmed, run `restore <id> --contains <allergen> --note "<recall link>" --apply`: the product returns red for that allergen and grey (not checked) otherwise; (5) founders then confirm the re-check (and any pending correction) to make it checked again.
  - **Product history:** every action leaves a row in `product_revisions` (`kind = 'moderation'`, `reasons` = the action, or a revert as kind `edit` with `reasons = {revert, revert:<id>}`; re-checks are pending edits with no changes).
  - Replace **Archiving a Product** and the "Update the product data … in `products` or `product_allergens`" step of **Resolving a Report** with pointers to these commands and the correction flow: do not edit `products` or `product_allergens` by hand (it skips the checks and leaves no revision). The **Report Types** table's Action column points to corrections (allergens, ingredients, image) and gains a row `product_not_exists` | המוצר לא קיים | check, then `remove`.
- [ ] **Step 2: `scripts/README.md`** — append a section `## moderate.dart: admin moderation (#656)` at the end of the file: what it does, the example commands (`dart scripts/moderate.dart open-work`, `... remove <id>`, `... remove <id> --apply --note "..."`), environment (keys only from the environment, hosted `https` or local `http://127.0.0.1`/`localhost`), exit codes, "logic in `app/tool/moderation.dart` and `app/tool/moderation/`, tested in `app/test/tool/moderation_*_test.dart`", and a link to `docs/admin/moderation-guide.md`.
- [ ] **Step 3: A6 — `index.md` row 4 only.** Use Edit with `old_string` `` goldens `product_details__unchecked__*` added) | ✓ (V-Art 2026-06-15, #208: Batch H landed — compact safe status pill `` and insert before ` added) |`'s closing parenthesis: `; 2026-12-25 #656: a removed product (archived) is never Safe and shows "המוצר הוסר מהמאגר" under the status indicator, a discontinued one "המוצר הופסק" (`ProductNoticeBanner`); no golden changed (no fixture is removed or discontinued)`. Do not touch other rows, Code/V-Art columns, or DD numbers.
- [ ] **Step 4:** `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs` — prints nothing.
- [ ] **Step 5: Commit** — the three files; message `docs(admin): moderation guide with the CLI and the recall procedure (#656)` + footer.

---

### Task 9: Full verification

- [ ] **Step 1:** `env -C <repo>/app flutter pub get` — succeeds.
- [ ] **Step 2:** `env -C <repo>/app flutter analyze lib test tool` — `No issues found!`
- [ ] **Step 3:** `env -C <repo>/app flutter test` — all tests pass (note the count for the PR body).
- [ ] **Step 4:** `env -C <repo> dart analyze scripts/moderate.dart` — no issues.
- [ ] **Step 5:** if anything fails, fix it, re-run the failing command, then all of Steps 2–3, and commit the fix with the footer.

---

### Task 10: Drift check, PR, issue comments, release (A7–A9)

- [ ] **Step 1 (A7):** `git -C <repo> fetch origin`, then `git -C <repo> log origin/master..HEAD --oneline` — only this branch's commits (the plan commit and Tasks 1–9). Any commit you did not make → release the claim (`gh issue edit 656 --repo Maortz/allergy-detector --remove-label agent-in-progress`) and return `STOPPED foreign commits on branch`. If master moved, `git -C <repo> rebase origin/master` before the first push is fine; resolve conflicts per "Risks and expected conflicts", then re-run Task 9.
- [ ] **Step 2 (A8):** `git -C <repo> push -u origin agent/issue-656-admin-moderation-cli`
- [ ] **Step 3 (A8):** write the PR body to `/tmp/pr-656.md` (Write tool), then `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-656-admin-moderation-cli --title "feat(admin): command-line moderation: founders, merge, remove, restore, discontinue, revert (#656)" --body-file /tmp/pr-656.md`. Body: `Closes #656`; summary (migration + functions, CLI, app safety: removed never green / merged leads to target / notices, guide); the eight Decisions in one line each, especially the `product_not_exists` contract for #652 and re-check revisions for #649; the scratch-stack run (Task 7, one line per command with its result); `flutter analyze lib test tool`: no issues; `flutter test`: N passed; "No golden images changed"; "The hosted DB is not migrated: pushing `20261225180000_add_moderation_functions.sql` is left to the maintainer"; expected conflicts with #694/#696/#697 (schema.sql tail, product_service.dart). End the body with `🤖 Generated with [Claude Code](https://claude.com/claude-code)`. No absolute local paths. Then `rm /tmp/pr-656.md`.
- [ ] **Step 4 (A9):** `gh issue comment 656 --repo Maortz/allergy-detector --body "PR: <url>. Removed products are never green (server ends the check, the app also refuses Safe for archived rows); restore and revert open a re-check. Recall procedure is in docs/admin/moderation-guide.md."`
- [ ] **Step 5:** `gh issue comment 652 --repo Maortz/allergy-detector --body "From #656 (<PR url>): the admin open-work list reads 'this product does not exist' notes as feedback_reports rows with type product_not_exists (new feedback_type value, FeedbackType.productNotExists in the app). Please file them that way."`
- [ ] **Step 6:** `gh issue edit 656 --repo Maortz/allergy-detector --remove-label agent-in-progress`
- [ ] **Step 7:** `git -C <repo> checkout master` — leaves the tree clean; return `PR_OPENED <url>`.
