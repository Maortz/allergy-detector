# Issue #448 — Fix invalid UUID literals in `supabase/seed.sql` Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans (recommended: one small task, no interface hand-offs) or superpowers:subagent-driven-development to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make every UUID literal in `supabase/seed.sql` valid hex (products `p0000000-…` → `c0000000-…`, pending reviews `r0000000-…` → `e0000000-…`) so the seed applies cleanly after all migrations on a fresh Postgres.

**Architecture:** Pure data fix in one SQL file: a mechanical prefix rename (`'p0000000-` → `'c0000000-`, `'r0000000-` → `'e0000000-`) applied to every occurrence, so all FK references (`product_allergens.product_id`, `pending_reviews.product_id`) stay consistent, plus a 2-line header comment documenting the prefix convention. Verified RED→GREEN in a **throwaway, isolated** `supabase/postgres` container (unique name, no published ports, `--rm`) by applying all 4 migrations, then the seed with `ON_ERROR_STOP=1`, then a row-count/FK assertion script. One stale doc snippet is updated. No Dart changes.

**Tech Stack:** PostgreSQL 17 (Supabase image `public.ecr.aws/supabase/postgres:17.11.0.004`, already pulled locally), psql, Docker.

**Spec:** GitHub issue #448 (`gh issue view 448 --repo Maortz/allergy-detector`).

**Pre-validated:** The planner ran this exact harness (shim → 4 migrations → current seed → fixed seed → verify script) in a throwaway container on 2026-12-08: the current seed fails at `seed.sql:22` with `ERROR:  invalid input syntax for type uuid: "p0000000-0000-0000-0000-000000000001"` (psql exit 3); the fixed seed prints `INSERT 0 3 / INSERT 0 8 / INSERT 0 3 / INSERT 0 5 / INSERT 0 2` and the verify script prints `NOTICE:  SEED_OK`.

## Global Constraints

- **Repo / branch:** `R = /home/maortz/code/allergy-detector`, branch `agent/issue-448-fix-seed-uuids` (already created from up-to-date `origin/master` and checked out in `R`). Work directly in `R`; no worktree.
- **ONE shell command per Bash call.** No `&&`, `;`, `||`. A single simple pipeline for filtering output is OK. Use absolute paths and `git -C R …`; never `cd x && …`. CWD resets between calls.
- **Shared Supabase stack is off-limits:** containers named `supabase_*_allergy-detector` (db on host port 54322) are shared with other agents. **Never** run `supabase start`, `supabase stop`, `supabase db reset`; never `docker stop/rm` those containers; never connect to port 54322 or any remote Supabase. The only container this plan creates/stops is `pg448-verify`.
- **Scratch dir:** `S = /tmp/claude-1000/s/190238241564/scratchpad/issue448`. Verification helpers live there and are **not** committed.
- **Replacement IDs (exact, from the issue):** products `p0000000-0000-0000-0000-00000000000N` → `c0000000-0000-0000-0000-00000000000N` (N = 1,2,3); pending reviews `r0000000-0000-0000-0000-00000000000N` → `e0000000-0000-0000-0000-00000000000N` (N = 1,2). Keep the `a…` allergen and `b…` brand IDs unchanged. Suffixes are unchanged.
- **Out of scope (per issue):** no new seed rows, no changes to row values other than the IDs, no `schema.sql`/migrations changes, no `config.toml` changes, no E2E fixture work (#427/#428).
- **Never commit** `.claude/jobs/` (untracked, expected) or `task.md` (local file excluded via `.git/info/exclude`; it mentions the old bug — leave it untouched).
- **Never** use `pumpAndSettle` in `app/test/search_scan_screen_test.dart` (not touched by this plan).
- Keep personal info (emails etc.) out of anything posted to GitHub.
- Commit footer: `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`. PR body ends with `🤖 Generated with [Claude Code](https://claude.com/claude-code)`. Never force-push, never merge.
- **This plan file is committed together with the fix** in the single commit of Task 1 Step 13.

## Review Focus

1. **Partial rename** — a missed occurrence (e.g. one `product_allergens` row still on `p…`) still fails the seed, or worse, a typo'd suffix would create a dangling FK. Pinned by Step 8 (`grep -c` = 0 old IDs, exact new-ID counts) and the FK-join row counts in the verify script.
2. **Collision with existing prefixes** — `a…` (allergens) / `b…` (brands) must not be reused; `c…`/`e…` are new and unique. Pinned by the verify script's per-table ID-set counts (3 products with `c…` ids, 2 reviews with `e…` ids, 3 brands, 8 allergens).
3. **IDs inside JSONB** — `pending_reviews.allergen_reports` embeds `a…` allergen ids as text; they are not cast by the insert, so a bad id there would only surface at app read time. Pinned by the verify script's "no dangling allergen_id in allergen_reports" assertion.
4. **Seed vs. migrations-only DB** — the seed must work on a DB built from `migrations/` alone (what `supabase db reset` does), including `pending_reviews` (#421). Pinned by applying exactly the 4 migration files, in order, before the seed.
5. **Partial seed on failure** — psql without a transaction leaves brands/allergens inserted after the products insert fails, which would turn the GREEN re-run into a duplicate-key failure. The harness runs the seed with `-1` (single transaction) so the RED run rolls back cleanly.

---

## File Structure

- **Modify** `supabase/seed.sql` — the fix: 10 `'p0000000-` → `'c0000000-` replacements (lines 20-22, 26-30, 36, 42) and 2 `'r0000000-` → `'e0000000-` replacements (lines 35, 41); new 2-line header comment + blank line at the top.
- **Modify** `docs/superpowers/plans/2026-04-15-allergy-detector-mvp.md:139-145` — stale seed snippet still uses `p0000000-…`; rename to `c0000000-…` so it is copy-paste-safe.
- **Modify** `docs/superpowers/plans/2026-12-03-issue-421-pending-reviews-migration.md:425` — the line describes this very bug; keep the old IDs (they are the bug description) and append ` Filed and fixed as #448.`
- **Create (scratch, not committed)** `S/00_test_shim.sql`, `S/verify_seed.sql`.
- **Create (committed with the change)** this plan file.
- **Not touched:** no Dart / `app/` files, no tests (grep found no references to the old IDs in `app/`, `scripts/`, or tests). Spec tracker `docs/superpowers/specs/2026-05-19-stitch-screens/index.md`: **no screens affected** — DB seed fix only, so no update (step A6 = N/A).

---

### Task 1: Rename seed UUIDs to hex-safe prefixes, verified RED→GREEN in a throwaway Postgres

**Files:**
- Modify: `R/supabase/seed.sql`
- Modify: `R/docs/superpowers/plans/2026-04-15-allergy-detector-mvp.md:139-145`
- Modify: `R/docs/superpowers/plans/2026-12-03-issue-421-pending-reviews-migration.md:425`
- Test (scratch): `S/00_test_shim.sql`, `S/verify_seed.sql`

**Interfaces:**
- Consumes: tables `brands`, `allergens`, `products`, `product_allergens`, `pending_reviews` as created by `supabase/migrations/20260101000000_initial_schema.sql` … `20261203000000_add_pending_reviews.sql`.
- Produces: seed rows with product ids `c0000000-0000-0000-0000-000000000001..3` and pending-review ids `e0000000-0000-0000-0000-000000000001..2`. Nothing in `app/` or `scripts/` depends on these ids (verified by grep).

- [ ] **Step 1: Create the scratch dir**

Run: `mkdir -p /tmp/claude-1000/s/190238241564/scratchpad/issue448`
Expected: no output, exit 0.

- [ ] **Step 2: Write the test-only auth shim**

Create `/tmp/claude-1000/s/190238241564/scratchpad/issue448/00_test_shim.sql` (Write tool) with exactly:

```sql
-- TEST-ONLY shim for the throwaway supabase/postgres container (issue #448).
-- The bare supabase/postgres image ships an older auth.users without the
-- GoTrue-managed `is_anonymous` column; the initial migration's
-- purge_abandoned_anonymous_users() (language sql) is validated at create time
-- and references it. A real `supabase start` gets this column from GoTrue.
alter table auth.users add column if not exists is_anonymous boolean not null default false;
```

- [ ] **Step 3: Write the verification (test) script**

Create `/tmp/claude-1000/s/190238241564/scratchpad/issue448/verify_seed.sql` (Write tool) with exactly:

```sql
-- Issue #448 verification: asserts supabase/seed.sql loaded every row and
-- every FK between seeded rows resolves. Raises on the first mismatch
-- (non-zero psql exit with ON_ERROR_STOP=1); prints SEED_OK on success.
do $$
declare
  n bigint;
begin
  select count(*) into n from public.brands;
  if n <> 3 then raise exception 'brands: expected 3, got %', n; end if;

  select count(*) into n from public.allergens;
  if n <> 8 then raise exception 'allergens: expected 8, got %', n; end if;

  select count(*) into n from public.products
   where id in ('c0000000-0000-0000-0000-000000000001',
                'c0000000-0000-0000-0000-000000000002',
                'c0000000-0000-0000-0000-000000000003');
  if n <> 3 then raise exception 'products (c0000000-…): expected 3, got %', n; end if;

  select count(*) into n from public.products p
    join public.brands b on b.id = p.brand_id;
  if n <> 3 then raise exception 'products->brands join: expected 3, got %', n; end if;

  select count(*) into n from public.product_allergens pa
    join public.products p on p.id = pa.product_id
    join public.allergens a on a.id = pa.allergen_id;
  if n <> 5 then raise exception 'product_allergens joined: expected 5, got %', n; end if;

  select count(*) into n from public.pending_reviews
   where id in ('e0000000-0000-0000-0000-000000000001',
                'e0000000-0000-0000-0000-000000000002');
  if n <> 2 then raise exception 'pending_reviews (e0000000-…): expected 2, got %', n; end if;

  select count(*) into n from public.pending_reviews r
    join public.products p on p.id = r.product_id;
  if n <> 2 then raise exception 'pending_reviews->products join: expected 2, got %', n; end if;

  -- every allergen_id inside allergen_reports JSON resolves to a seeded allergen
  select count(*) into n
    from public.pending_reviews r,
         jsonb_array_elements(r.allergen_reports) e
   where not exists (select 1 from public.allergens a
                      where a.id = (e ->> 'allergen_id')::uuid);
  if n <> 0 then raise exception 'pending_reviews.allergen_reports: % dangling allergen_id(s)', n; end if;

  raise notice 'SEED_OK';
end
$$;
```

- [ ] **Step 4: Start the throwaway container (repo `supabase/` mounted read-only, live — edits in Step 7 are visible without restart)**

1. `docker rm -f pg448-verify` — clears a stale container from an earlier attempt ("No such container" error is fine). Never use any `supabase_*` name.
2. `docker run -d --rm --name pg448-verify -e POSTGRES_PASSWORD=verify448 -v /home/maortz/code/allergy-detector/supabase:/repo:ro -v /tmp/claude-1000/s/190238241564/scratchpad/issue448:/checks:ro public.ecr.aws/supabase/postgres:17.11.0.004` → prints a container id. (No `-p`: no host ports published.)
3. Wait for readiness with ONE Bash call using `run_in_background: true`: `until docker exec pg448-verify pg_isready -U postgres -h localhost; do sleep 1; done` — wait for its completion notification (exit 0). `-h localhost` matters: TCP only opens after the image's init phase (~5-15 s). If it has not completed after ~2 minutes, run `docker logs --tail 30 pg448-verify` and report FAILED.

- [ ] **Step 5: Apply the shim and all 4 migrations, in order (one command each)**

1. `docker exec pg448-verify psql -U supabase_admin -d postgres -v ON_ERROR_STOP=1 -f /checks/00_test_shim.sql` → `ALTER TABLE`.
2. `docker exec pg448-verify psql -U postgres -d postgres -q -v ON_ERROR_STOP=1 -f /repo/migrations/20260101000000_initial_schema.sql` → exit 0 (a `NOTICE: extension "uuid-ossp" already exists, skipping` is expected).
3. `docker exec pg448-verify psql -U postgres -d postgres -q -v ON_ERROR_STOP=1 -f /repo/migrations/20260628000000_add_product_with_allergens_rpc.sql` → exit 0.
4. `docker exec pg448-verify psql -U postgres -d postgres -q -v ON_ERROR_STOP=1 -f /repo/migrations/20260628000001_products_verified_and_community_update.sql` → exit 0.
5. `docker exec pg448-verify psql -U postgres -d postgres -q -v ON_ERROR_STOP=1 -f /repo/migrations/20261203000000_add_pending_reviews.sql` → exit 0.

(Run as `postgres`, as the Supabase CLI does.)

- [ ] **Step 6: RED — apply the CURRENT seed and see it fail; verify script also fails**

1. `docker exec pg448-verify psql -U postgres -d postgres -1 -v ON_ERROR_STOP=1 -f /repo/seed.sql`
   Expected: **non-zero exit (3)**, output contains `INSERT 0 3`, `INSERT 0 8`, then `psql:/repo/seed.sql:22: ERROR:  invalid input syntax for type uuid: "p0000000-0000-0000-0000-000000000001"`. `-1` wraps the file in one transaction, so the brands/allergens inserts roll back.
2. `docker exec pg448-verify psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f /checks/verify_seed.sql`
   Expected: **non-zero exit**, `ERROR:  brands: expected 3, got 0` (confirms the rollback left the DB empty).

Record both outputs for the PR body. If Step 6.1 unexpectedly succeeds, STOP and report FAILED (the bug does not reproduce).

- [ ] **Step 7: Fix `supabase/seed.sql`**

Make exactly these edits (Edit tool with `replace_all: true` for 7.1 and 7.2):
1. Replace every `'p0000000-` with `'c0000000-` (10 occurrences: lines 20, 21, 22, 26, 27, 28, 29, 30, 36, 42).
2. Replace every `'r0000000-` with `'e0000000-` (2 occurrences: lines 35, 41).
3. Insert at the very top of the file (before `-- Brands must come first (no foreign keys)`), followed by one blank line:

```sql
-- Seed IDs use readable, hex-safe UUID prefixes (every literal must be valid
-- hex — issue #448): a… allergens, b… brands, c… products, e… pending_reviews.
```

Change nothing else (names, barcodes, JSON payloads, `a…`/`b…` ids stay byte-identical).

- [ ] **Step 8: Static checks on the edited seed (one command each)**

1. `grep -cE "p0000000-|r0000000-" /home/maortz/code/allergy-detector/supabase/seed.sql` → `0` (grep exits 1 on zero matches; that is the expected result).
2. `grep -c "'c0000000-" /home/maortz/code/allergy-detector/supabase/seed.sql` → `10`.
3. `grep -c "'e0000000-" /home/maortz/code/allergy-detector/supabase/seed.sql` → `2`.
4. `git -C /home/maortz/code/allergy-detector diff --stat -- supabase/seed.sql` → `1 file changed, 15 insertions(+), 12 deletions(-)` (12 rewritten lines + 3 new header lines).

- [ ] **Step 9: GREEN — apply the FIXED seed in the same container and verify**

1. `docker exec pg448-verify psql -U postgres -d postgres -1 -v ON_ERROR_STOP=1 -f /repo/seed.sql`
   Expected: exit 0, output exactly `INSERT 0 3`, `INSERT 0 8`, `INSERT 0 3`, `INSERT 0 5`, `INSERT 0 2`.
2. `docker exec pg448-verify psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f /checks/verify_seed.sql`
   Expected: exit 0, `NOTICE:  SEED_OK`, `DO`.
3. Row-count evidence for the PR: `docker exec pg448-verify psql -U postgres -d postgres -At -c "select 'brands='||(select count(*) from brands)||' allergens='||(select count(*) from allergens)||' products='||(select count(*) from products)||' product_allergens='||(select count(*) from product_allergens)||' pending_reviews='||(select count(*) from pending_reviews)"`
   Expected: `brands=3 allergens=8 products=3 product_allergens=5 pending_reviews=2`.

- [ ] **Step 10: Tear down the container**

1. `docker stop pg448-verify` → prints `pg448-verify` (`--rm` removes it). Do this even if an earlier step failed.
2. `docker ps --format "{{.Names}}"` → `pg448-verify` is absent; any `supabase_*_allergy-detector` containers that were running are still listed (untouched).

- [ ] **Step 11: Update the remaining references to the old IDs**

1. In `R/docs/superpowers/plans/2026-04-15-allergy-detector-mvp.md` lines 139-145 (the old seed snippet): replace every `'p0000000-` with `'c0000000-` (5 occurrences; Edit tool, `replace_all: true`). Nothing else in that file changes.
2. In `R/docs/superpowers/plans/2026-12-03-issue-421-pending-reviews-migration.md` line 425: keep the line as-is (it describes the bug) and change its trailing `Worth a follow-up issue.` to `Worth a follow-up issue. Filed and fixed as #448.`
3. Re-grep tracked files: `git -C /home/maortz/code/allergy-detector grep -nE "p0000000-|r0000000-"`
   Expected hits — exactly one, intentional: `docs/superpowers/plans/2026-12-03-issue-421-pending-reviews-migration.md:425`. (This plan file is untracked until Step 13, so it does not show here; once committed it also mentions the old IDs, intentionally.) Any hit in `supabase/`, `app/`, `scripts/` or tests → go back and fix it.

- [ ] **Step 12: Flutter — decision: SKIP**

No Dart/`app/` files change (Step 11.3 confirms no references in `app/`), so `flutter pub get` / `flutter analyze lib test` / `flutter test` are not run; CI covers the app on the PR. If, contrary to this plan, any file under `app/` ends up modified, run from `/home/maortz/code/allergy-detector/app`, one command per call, using `env -C /home/maortz/code/allergy-detector/app flutter pub get`, then `env -C /home/maortz/code/allergy-detector/app flutter analyze lib test` (must report `No issues found!`), then `env -C /home/maortz/code/allergy-detector/app flutter test` (all pass).

- [ ] **Step 13: Commit (fix + doc updates + this plan, one commit)**

1. `git -C /home/maortz/code/allergy-detector add supabase/seed.sql docs/superpowers/plans/2026-04-15-allergy-detector-mvp.md docs/superpowers/plans/2026-12-03-issue-421-pending-reviews-migration.md docs/superpowers/plans/2026-12-08-issue-448-fix-seed-uuids.md`
2. `git -C /home/maortz/code/allergy-detector status --short` → exactly those 4 paths staged (`M`/`A`); `?? .claude/jobs/` remains untracked and unstaged.
3. Commit with a message file to keep it to one command: write `/tmp/claude-1000/s/190238241564/scratchpad/issue448/commit_msg.txt` (Write tool) containing:

```
fix(db): use hex-safe UUID prefixes in seed.sql (#448)

seed.sql used product ids `p0000000-…` and pending-review ids
`r0000000-…`; `p`/`r` are not hex, so seeding a fresh DB aborted at the
products insert with `invalid input syntax for type uuid` (22P02).

Rename to `c0000000-…` (products) and `e0000000-…` (pending_reviews),
updating every FK reference (product_allergens, pending_reviews), and
document the prefix convention at the top of the file. Also fix the
stale seed snippet in the MVP plan doc.

Verified in a throwaway supabase/postgres:17 container: all 4
migrations + seed.sql apply with ON_ERROR_STOP=1; 3 brands, 8
allergens, 3 products, 5 product_allergens, 2 pending_reviews, all
FK joins resolve.

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>
```

   then run `git -C /home/maortz/code/allergy-detector commit -F /tmp/claude-1000/s/190238241564/scratchpad/issue448/commit_msg.txt` → one new commit.

---

### Task 2: Drift check, push, PR, issue hand-off (pipeline steps A7–A9)

**Files:** none modified.

**Interfaces:**
- Consumes: the single commit from Task 1 on `agent/issue-448-fix-seed-uuids`.
- Produces: an open PR against `master` with body `Closes #448`; issue #448 commented and `agent-in-progress` label removed.

- [ ] **Step 1: Drift check (A7)**

1. `git -C /home/maortz/code/allergy-detector fetch origin`
2. `git -C /home/maortz/code/allergy-detector log origin/master..HEAD --oneline` → exactly ONE line, the `fix(db): use hex-safe UUID prefixes in seed.sql (#448)` commit. If any other commit appears (concurrent agents share this working copy), STOP: do not push; report `STOPPED foreign commits on branch`.

- [ ] **Step 2: Push (A8)**

`git -C /home/maortz/code/allergy-detector push -u origin agent/issue-448-fix-seed-uuids` (never `--force`).

- [ ] **Step 3: Open the PR (A8)**

Write `/tmp/claude-1000/s/190238241564/scratchpad/issue448/pr_body.md` (Write tool), filling the two `Verification` code blocks with the **actual** outputs captured in Task 1 Steps 6 and 9:

```markdown
Closes #448

## Summary
- `supabase/seed.sql`: product ids `p0000000-…` → `c0000000-…`, pending-review ids `r0000000-…` → `e0000000-…` (valid hex; avoids the existing `a…` allergen / `b…` brand prefixes). Every FK reference in `product_allergens` and `pending_reviews` updated consistently. Added a 2-line header comment documenting the prefix convention.
- `docs/superpowers/plans/2026-04-15-allergy-detector-mvp.md`: stale seed snippet renamed to the new product ids.
- `docs/superpowers/plans/2026-12-03-issue-421-pending-reviews-migration.md`: note that the bug it flagged is fixed in #448.
- Implementation plan: `docs/superpowers/plans/2026-12-08-issue-448-fix-seed-uuids.md`.
- No app/Dart changes; no references to the old ids exist in `app/`, `scripts/`, or tests.

## Verification
Isolated throwaway container (`public.ecr.aws/supabase/postgres:17.11.0.004`, no published ports, removed afterwards; the shared local Supabase stack was not touched). Applied a test-only shim (`auth.users.is_anonymous`, normally provided by GoTrue), then all 4 `supabase/migrations/*.sql` in order as `postgres`, then `seed.sql` with `psql -1 -v ON_ERROR_STOP=1`.

RED (before):
<paste Step 6.1 output>

GREEN (after):
<paste Step 9.1, 9.2 and 9.3 outputs>

🤖 Generated with [Claude Code](https://claude.com/claude-code)
```

(The two `<paste …>` markers are executor instructions — replace them with the real output in fenced code blocks before creating the PR; the PR body must contain no `<paste` text.)

Then: `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-448-fix-seed-uuids --title "fix(db): use hex-safe UUID prefixes in seed.sql (#448)" --body-file /tmp/claude-1000/s/190238241564/scratchpad/issue448/pr_body.md` → prints the PR URL. Record it as `<PR_URL>`.

- [ ] **Step 4: Comment on the issue and release the claim (A9)**

1. `gh issue comment 448 --repo Maortz/allergy-detector --body "Fix up for review in <PR_URL> — seed product/pending-review ids renamed to hex-safe c0000000-…/e0000000-… prefixes; verified seed.sql applies after all migrations in a throwaway Postgres container."` (substitute the real URL).
2. `gh issue edit 448 --repo Maortz/allergy-detector --remove-label agent-in-progress`
3. `git -C /home/maortz/code/allergy-detector checkout master` — leave the working copy on master.
4. `git -C /home/maortz/code/allergy-detector status --short` → only `?? .claude/jobs/`.

Never merge the PR. Report the PR URL.
