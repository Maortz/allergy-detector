# Issue #475: Community Hub Hero Gradient-Only + Insight-Card Split (Implementation Plan)

> **For agentic workers:** execute this plan inline, task by task. Do NOT spawn sub-agents. Steps use checkbox (`- [ ]`) syntax for tracking. Run ONE shell command per tool call: no `&&`, no `cd`, no pipes (output redirection with `>` is fine). Use `git -C <repo>` and `env -C <repo>/app ...`. `<repo>` is the repository root; substitute the real path only when you run a command, never in committed or published text. Flutter is 3.47.7 on Linux. If `flutter` is not on PATH, prefix each flutter command with the PATH export your brief gives (`export PATH=<flutter-sdk>/bin:$PATH; flutter ...`, the only `;` allowed).

**Goal:** Carry out the two maintainer decisions of 2026-12-21 on #475: (1) the community hub hero stays the gradient it renders today, with the spec and tracker updated to the gradient-only look (photo tracked in #576); (2) the insight cards get a real data source, split into four planned follow-up issues filed here, with the spec and tracker pointing at them. This issue then closes.

**Architecture:** No app code changes. The hero code (`_buildHelpCard` in `app/lib/screens/community_screen.dart`) already renders the primary fill, an `Image.asset('assets/images/community_hero.jpg')` slot at 30 % opacity (the asset is a 1×1 placeholder) and `AppGradients.heroScrim`. #576 says the photo drops into that slot with no code change, so the slot stays. One characterization widget test pins that layering so the spec statement is guarded. The insight-card feature is filed as four GitHub issues (schema → service → screen + goldens → E2E) chained with `Blocked by #…` lines, which `scripts/pipeline/promote-unblocked.sh` understands. Spec edits are confined to `community-hub.md` §2, §3, §4.4, §5.2, §6.2, §6.4, §7.7 and a new §7.9; the tracker edit is confined to `index.md` row 11.

**Tech Stack:** Flutter 3.47.7 / Dart, `flutter_test`; GitHub REST through `gh api` (the only `gh` form that works here) and `jq`.

**Spec / decisions:** Issue #475 and its comments. Maintainer, 2026-12-21 (06:04): "build a data source for the community insight cards (option c): a `community_insights` table per community-hub.md section 6.2, with the cards read from it (non-tappable per section 7.2) … split into its own planned issue(s) (schema + RLS + seed, service, screen wiring, golden/E2E) and reverses the removal in #264". Maintainer, 2026-12-21 (06:15): "no photo for now. Keep the community hero as the gradient it renders today; do not wait for an asset. Update community-hub.md sections 4.4 / 6.4 / 7.7 and index.md to the gradient-only look. The real photo … is tracked in #576. … the planning agent should split it into smaller issues rather than do it in one PR." Precedent for the wording: #468 / PR #579 (onboarding hero, `onboarding-allergen-selection.md` §4.4 / §7.1).

## Global Constraints

- Branch `agent/issue-475-community-hub-hero-insights` already exists and is checked out. This plan file is untracked on it; the first commit (Task 1) adds it.
- Do NOT edit `app/lib/**`, `supabase/**`, `scripts/**`, any golden image, `app/test/a11y/**`, `_design-decisions.md`, or any `index.md` row other than row 11 (Community Hub). Open PRs #604 and #606 edit rows 12 and 18 of `index.md`; row 11 is untouched by any open PR (checked at planning time).
- Do NOT delete or replace `app/assets/images/community_hero.jpg` (unlike #468, the maintainer kept the community slot; #576 swaps the asset later).
- No `--update-goldens`. The hero renders exactly as before, so every `community_hub__*` golden must pass unchanged.
- No E2E run (no Docker daemon, no Supabase CLI here). Say so in the PR body.
- File exactly the four issues of Task 2, nothing else. Touch no issue other than #475 and those four. Do not add `agent-in-progress` to them.
- Every commit message ends with exactly this one trailer line, and has no other `Co-Authored-By` line: `Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>`
- Never merge, approve, force-push or push to master. Never write a bare `@name` in GitHub text.
- Committed and published text uses `<repo>`, never an absolute local path. Issue bodies are drafted under `<repo>/build/issue-475-followups/`, which `.gitignore` (`/build/`) ignores.

## Review Focus

1. **Scope.** The PR is docs + one test. No hero code change: the maintainer said "keep … the gradient it renders today", and #576 expects the `Image.asset` slot to stay.
2. **Follow-up issues.** Four issues, chained `Blocked by`, the first `agent-ready`, the rest `blocked`, bodies in the issue-writer feature template, maintainer decision quoted as the source of scope. No duplicates if Task 2 is re-run (the guard step).
3. **Spec accuracy.** §4.4 / §6.4 / §7.7 must describe the code as it is (primary fill, 30 % 1×1 asset slot, `AppGradients.heroScrim`) and no longer promise an AI-generated photo. §4.6 / §7.2 stay the target design for the cards.
4. **Tracker.** Row 11 V-Spec flips ✓→⚠ because §4.6 cards are specified but absent; V-Art notes the #475 split. No other row changes.

## File Structure

| Path | Change |
|---|---|
| `docs/superpowers/plans/2026-12-23-issue-475-community-hub-hero-insights.md` | This plan (committed in Task 1) |
| `app/test/widgets/screens/community_screen_test.dart` | Add one import and one characterization test after the existing CH6 hero test |
| `docs/superpowers/specs/2026-05-19-stitch-screens/community-hub.md` | §2, §3, §4.4, §5.2, §6.2, §6.4, §7.7 edits; new §7.9 |
| `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` | Row 11 V-Spec and V-Art cells only |
| `<repo>/build/issue-475-followups/*.md`, `*.json` | Scratch issue bodies (git-ignored, never committed) |

---

### Task 1: Pin the gradient-only hero with a characterization test

The hero already renders as the decision describes, so this test passes on first run. It is a characterization guard (the spec statement in §4.4 becomes an executable check), not a red-green cycle. The planning dry run ran it: 1 test, passed.

**Files:**
- Modify: `app/test/widgets/screens/community_screen_test.dart` (import block, and after the test `'displays hero card with heading, body and CTA (CH6)'`)

- [ ] **Step 1: Add the import**

In `app/test/widgets/screens/community_screen_test.dart`, replace

```dart
import 'package:app/theme/app_colors.dart';
```

with

```dart
import 'package:app/theme/app_colors.dart';
import 'package:app/theme/app_gradients.dart';
```

- [ ] **Step 2: Add the test**

In the same file, find this exact block (the end of the existing CH6 test):

```dart
      await tester.tap(find.widgetWithText(ElevatedButton, 'הוספת מוצר חדש'));
      await tester.pump();
      expect(tapped, 1);
    });
```

and replace it with:

```dart
      await tester.tap(find.widgetWithText(ElevatedButton, 'הוספת מוצר חדש'));
      await tester.pump();
      expect(tapped, 1);
    });

    testWidgets(
        'CH6: hero is gradient-only for now — primary fill, 30 % '
        'community_hero.jpg photo slot, heroScrim on top (§4.4, #475)',
        (tester) async {
      final theme = buildAppTheme();
      await tester.pumpWidget(MaterialApp(
        theme: theme,
        home: Scaffold(
          body: CommunityScreen(
            currentNavIndex: 0,
            onNavIndexChanged: (_) {},
          ),
        ),
      ));

      // The hero card is the nearest Stack above its heading.
      final hero = find
          .ancestor(of: find.text('עזרו לקהילה'), matching: find.byType(Stack))
          .first;

      // Base fill: the card's own decoration is the primary colour.
      final card = tester.widget<Container>(
        find.ancestor(of: hero, matching: find.byType(Container)).first,
      );
      expect((card.decoration! as BoxDecoration).color,
          theme.colorScheme.primary);

      // Photo slot: the asset is wired (a 1x1 placeholder until #576).
      final photo = tester.widget<Image>(
        find.descendant(of: hero, matching: find.byType(Image)),
      );
      expect(photo.image, isA<AssetImage>());
      expect((photo.image as AssetImage).assetName,
          'assets/images/community_hero.jpg');
      expect(photo.fit, BoxFit.cover);
      expect(photo.opacity!.value, 0.30);
      expect(photo.excludeFromSemantics, isTrue);

      // Scrim: the shared community hero gradient.
      final scrim = tester.widget<DecoratedBox>(
        find.descendant(
          of: hero,
          matching: find.byWidgetPredicate((w) =>
              w is DecoratedBox &&
              w.decoration is BoxDecoration &&
              (w.decoration as BoxDecoration).gradient != null),
        ),
      );
      expect((scrim.decoration as BoxDecoration).gradient,
          AppGradients.heroScrim(theme.colorScheme));
    });
```

The file is not `dart format`-clean on master and CI does not check formatting; keep the style above (it matches the surrounding tests). Do not run `dart format` on the file.

- [ ] **Step 3: Run the new test**

Run: `env -C <repo>/app flutter test test/widgets/screens/community_screen_test.dart --plain-name "hero is gradient-only"`
Expected: `+1: All tests passed!`

If it fails, the hero code differs from what this plan read on master (820b53e). Re-read `_buildHelpCard` in `community_screen.dart`; fix the test only if the code still matches the decision (primary fill, asset slot, `heroScrim`). Do not change app code.

- [ ] **Step 4: Run the whole file**

Run: `env -C <repo>/app flutter test test/widgets/screens/community_screen_test.dart`
Expected: all tests pass.

- [ ] **Step 5: Commit (adds this plan too)**

Run: `git -C <repo> add docs/superpowers/plans/2026-12-23-issue-475-community-hub-hero-insights.md app/test/widgets/screens/community_screen_test.dart`

Run: `git -C <repo> commit -m "test(community): pin the gradient-only hero layering (#475)" -m "The hero keeps the gradient it renders today (maintainer decision 2026-12-21): primary fill, the community_hero.jpg slot at 30 % opacity (a 1x1 placeholder until #576) and AppGradients.heroScrim. Adds the issue #475 implementation plan." -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"`

Expected: one commit with 2 files.

---

### Task 2: File the four insight-card follow-up issues

Filed in order, each one's number substituted into the next. Labels exist in the repo (checked at planning time): `enhancement`, `agent-ready`, `blocked`, `area:infra`, `area:screen`, `phase:3-build`, `effort:S`, `effort:M`. The first issue is `agent-ready`; the other three are `blocked` with a `Blocked by #…` line, so `promote-unblocked.sh` promotes each when its blocker closes.

Placeholders below are runtime values, filled from the issue numbers this task creates: `{{ISSUE_SCHEMA}}`, `{{ISSUE_SERVICE}}`, `{{ISSUE_SCREEN}}`, `{{ISSUE_E2E}}`. Write down each number as you get it; Task 3–6 use them, and Task 5 greps that none is left.

- [ ] **Step 1: Duplicate guard**

Run: `gh api "repos/Maortz/allergy-detector/issues?state=all&per_page=100&sort=created&direction=desc" --jq '.[] | select(.pull_request|not) | select((.body // "") | contains("Split from #475")) | "\(.number) \(.title)"'`

Expected: no output. If it prints issues (a previous run filed some), reuse those numbers for the matching placeholders, file only the missing ones, and never file a second copy.

- [ ] **Step 2: Scratch directory**

Run: `mkdir -p <repo>/build/issue-475-followups`

- [ ] **Step 3: Issue 1 — schema**

Write `<repo>/build/issue-475-followups/1-schema.md` with exactly:

````markdown
## Summary

Add a `community_insights` table that holds the community hub's insight cards ("טיפ השבוע" and "דיון פעיל"), with public read access and two seed rows carrying the spec copy.

Split from #475 (maintainer decision 2026-12-21: build a data source for the insight cards per community-hub.md §6.2, split into planned issues: schema + RLS + seed, service, screen wiring, golden/E2E). This is the first of four; the service, screen and E2E issues link back here.

## User Story

As the maintainer, I want the weekly tip and the active discussion stored in Supabase so that the community hub shows current content without an app release.

## Proposed shape

The implementing agent may adjust names, not scope.

| Column | Type | Notes |
|---|---|---|
| `id` | `uuid` primary key, default `gen_random_uuid()` | |
| `type` | `text not null`, check in (`weekly_tip`, `active_discussion`) | one card per type on the hub |
| `title` | `text not null` | e.g. "טיפ השבוע" |
| `body` | `text not null` | |
| `target_url` | `text`, nullable | §6.1 `targetUrl`; unused while the cards are non-tappable (§7.2) |
| `published_at` | `timestamptz not null default now()` | the hub shows the newest row per type |

Plus an index on `(type, published_at desc)`.

## Acceptance Criteria

- [ ] A new migration under `supabase/migrations/` creates the table and index, enables RLS and adds one policy: anyone (anon and authenticated) may `select`. No insert, update or delete policy: rows are written with the service role (SQL editor), not from the app.
- [ ] `supabase/schema.sql` declares the same table, index, RLS flag and policy, so `scripts/e2e/check-schema-parity.sh` passes.
- [ ] `supabase/seed.sql` inserts two rows with fixed, hex-valid UUIDs under a new prefix listed in its header comment (next to a… allergens, b… brands, c… products, e… pending_reviews):
  - `weekly_tip`, title "טיפ השבוע", body "איך לקרוא תוויות של יצרנים בינלאומיים בצורה בטוחה ומדויקת."
  - `active_discussion`, title "דיון פעיל", body "תחליפי חלב חדשים בשוק - האם הם בטוחים לאלרגיים לחלבון חלב?"
- [ ] The local E2E stack has the two rows after `supabase db reset` (it applies `seed.sql`); if `app/tool/seed_e2e.dart` clears this table, it re-inserts them.
- [ ] community-hub.md §6.2 and §7.6 name the table, its columns and its RLS. No index.md change (no screen change yet).
- [ ] CI is green; if the E2E workflow runs on the PR, its schema parity step passes.

## Out of Scope

- App code: model and service, screen wiring, E2E (the three follow-up issues).
- An authoring UI or an admin write policy for insights.
- Making the cards tappable (§7.2).

## Design Reference

`docs/superpowers/specs/2026-05-19-stitch-screens/community-hub.md` §4.6, §6.1, §6.2, §7.2.
````

Run: `jq -n --arg title "[schema] community_insights table for the community hub insight cards (migration, RLS, seed)" --rawfile body <repo>/build/issue-475-followups/1-schema.md '{title: $title, body: $body, labels: ["enhancement", "agent-ready", "area:infra", "phase:3-build", "effort:M"]}' > <repo>/build/issue-475-followups/1-schema.json`

Run: `gh api -X POST repos/Maortz/allergy-detector/issues --input <repo>/build/issue-475-followups/1-schema.json --jq '"\(.number) \(.html_url)"'`

Expected: one line `<number> <url>`. That number is `{{ISSUE_SCHEMA}}`.

- [ ] **Step 4: Issue 2 — service**

Write `<repo>/build/issue-475-followups/2-service.md` with exactly the text below, `{{ISSUE_SCHEMA}}` replaced by the number from Step 3:

````markdown
## Summary

Add a `CommunityInsight` model and a `CommunityInsightsService` that reads the newest weekly tip and the newest active discussion from `community_insights`.

Split from #475 (maintainer decision 2026-12-21: build a data source for the community hub insight cards, split into planned issues). Second of four, after #{{ISSUE_SCHEMA}} (table, RLS, seed).

Blocked by #{{ISSUE_SCHEMA}}

## User Story

As the community hub screen, I want one call that returns the current insight cards so that the screen holds no query logic.

## Acceptance Criteria

- [ ] `app/lib/models/community_insight.dart`: an immutable `CommunityInsight` (`const` constructor; `type`, `title`, `body`, `targetUrl`, `publishedAt`) with `fromJson`, and an `InsightType` enum (`weeklyTip`, `activeDiscussion`) mapped from `weekly_tip` / `active_discussion` (community-hub.md §6.1).
- [ ] `app/lib/services/community_insights_service.dart`: `CommunityInsightsService(SupabaseClient)`, constructor-injected and not a singleton (CLAUDE.md), with `Future<List<CommunityInsight>> fetchCurrent()`: at most one insight per type, the newest by `published_at`, weekly tip first, then active discussion. An empty table returns `[]`; a row with an unknown `type` is skipped, not thrown. Network and PostgREST errors propagate to the caller.
- [ ] Unit tests in `app/test/unit/services/community_insights_service_test.dart` run the real query chain against a recording `http.BaseClient` (the `brand_service_test.dart` pattern): the request targets `community_insights` with the expected select and order, rows map to the model, newest-per-type and the ordering hold, unknown types are skipped, an HTTP error throws.
- [ ] `flutter analyze lib test` reports 0 issues and `flutter test` is green.

## Out of Scope

- Any screen or `MainContainer` change (the screen-wiring follow-up).
- Caching.
- Schema or seed changes (#{{ISSUE_SCHEMA}}).

## Design Reference

`docs/superpowers/specs/2026-05-19-stitch-screens/community-hub.md` §6.1, §6.2, §6.3.
````

Run: `jq -n --arg title "[feature] CommunityInsightsService: read the current weekly tip and active discussion" --rawfile body <repo>/build/issue-475-followups/2-service.md '{title: $title, body: $body, labels: ["enhancement", "blocked", "phase:3-build", "effort:S"]}' > <repo>/build/issue-475-followups/2-service.json`

Run: `gh api -X POST repos/Maortz/allergy-detector/issues --input <repo>/build/issue-475-followups/2-service.json --jq '"\(.number) \(.html_url)"'`

That number is `{{ISSUE_SERVICE}}`.

- [ ] **Step 5: Issue 3 — screen wiring and goldens**

Write `<repo>/build/issue-475-followups/3-screen.md` with exactly the text below, `{{ISSUE_SCHEMA}}` and `{{ISSUE_SERVICE}}` replaced:

````markdown
## Summary

Render the two insight cards ("טיפ השבוע", "דיון פעיל") below the peer-review card on the community hub, read through `CommunityInsightsService`, styled per community-hub.md §4.6 and non-tappable per §7.2.

Split from #475 (maintainer decision 2026-12-21: build a data source for the insight cards, reversing the #264 removal, split into planned issues). Third of four, after #{{ISSUE_SCHEMA}} (table, RLS, seed) and #{{ISSUE_SERVICE}} (service).

Blocked by #{{ISSUE_SERVICE}}

## User Story

As a user on the community tab, I want to see this week's tip and the active discussion so that I learn something useful from the community.

## Acceptance Criteria

- [ ] `MainContainer` loads the insights once with `CommunityInsightsService`, next to the community stats load, and passes them to `CommunityScreen` through a new optional parameter. The screen holds no query logic.
- [ ] `CommunityScreen` renders one card per insight after the help and peer-review sections, full width on phone and wide (below the two-column row at ≥ 600 dp), 16 pt apart, styled per §4.6 with theme tokens only (`colorScheme` / `context.colors`, `AppTypography`, `AppSpacing`), in light and dark: the weekly tip in the secondary tint (5 % fill, 10 % border, `lightbulb` outlined icon and title in secondary), the active discussion neutral (`groups` outlined icon). Title and body come from the row.
- [ ] Non-tappable (§7.2): no `InkWell`, `GestureDetector`, chevron or route.
- [ ] Loading, error and empty: no insight section at all (no skeleton, no error text) while loading, when the fetch fails, or when there are no rows; the rest of the hub (stats, error banner, CTAs) behaves exactly as today. This is the proposed default, in line with #264 (no card without data); the maintainer may change it on this issue before it is picked.
- [ ] Widget tests: both cards render with the row copy and tokens; loading, error and empty render no card; no tap target; the dark theme renders.
- [ ] Goldens: the `community_hub` golden test passes the two seed insights (copy from community-hub.md §6.2) in the populated and queue-empty cases. Regenerate only the `community_hub__*` images, on Linux with Flutter 3.47.7, check each PNG, and name them in the PR body.
- [ ] `app/test/a11y/ux_guidelines_test.dart` passes for the community hub with the cards present, with no new skip.
- [ ] community-hub.md §5.2, §5.3 and §7.9 describe the shipped loading, error and empty behaviour; index.md row 11 V-Spec and V-Art record the insight-card divergence as resolved.
- [ ] `flutter analyze lib test` reports 0 issues and `flutter test` is green.

## Out of Scope

- Tapping through to the WeeklyTip / ActiveDiscussion screens (§7.2 keeps the cards non-tappable).
- The hero photo (#576).
- E2E coverage (the fourth follow-up).

## Design Reference

`docs/superpowers/specs/2026-05-19-stitch-screens/community-hub.md` §2, §3 (rows 6–7), §4.6, §5, §7.2, §7.9; Stitch screen `a8c9931205604870a6ecee4456c6e808`.
````

Run: `jq -n --arg title "[visual] community-hub: render the insight cards from community_insights (§4.6)" --rawfile body <repo>/build/issue-475-followups/3-screen.md '{title: $title, body: $body, labels: ["enhancement", "blocked", "area:screen", "phase:3-build", "effort:M"]}' > <repo>/build/issue-475-followups/3-screen.json`

Run: `gh api -X POST repos/Maortz/allergy-detector/issues --input <repo>/build/issue-475-followups/3-screen.json --jq '"\(.number) \(.html_url)"'`

That number is `{{ISSUE_SCREEN}}`.

- [ ] **Step 6: Issue 4 — E2E**

Write `<repo>/build/issue-475-followups/4-e2e.md` with exactly the text below, `{{ISSUE_SCHEMA}}` and `{{ISSUE_SCREEN}}` replaced:

````markdown
## Summary

Cover the community hub insight cards end to end: on the seeded local stack, the community tab shows "טיפ השבוע" and "דיון פעיל" with the seed copy.

Split from #475 (maintainer decision 2026-12-21: build a data source for the insight cards, split into planned issues, golden/E2E included). Fourth of four, after #{{ISSUE_SCREEN}} (screen wiring and goldens).

Blocked by #{{ISSUE_SCREEN}}

## User Story

As the maintainer, I want an E2E test that proves the cards read real rows so that a broken query or RLS policy fails the E2E run.

## Acceptance Criteria

- [ ] A new case in `app/integration_test/suite_c_test.dart` (the community-review suite, CMR cases), documented in `docs/testing/e2e-suite-c.md` with the next free CMR id, opens the community tab on the seeded stack and finds both card titles and both seed bodies (community-hub.md §6.2).
- [ ] The case runs on web and Android through `scripts/e2e/run.sh` and passes in the E2E workflow (on the PR with the `run-e2e` label, or in the nightly).
- [ ] The case does not tap the cards (non-tappable, §7.2).
- [ ] `flutter analyze` reports 0 issues.

## Out of Scope

- Goldens (#{{ISSUE_SCREEN}}).
- Schema or seed changes (#{{ISSUE_SCHEMA}}).

## Design Reference

`docs/superpowers/specs/2026-05-19-stitch-screens/community-hub.md` §4.6, §6.2, §7.2; `docs/testing/e2e-suite-c.md`.
````

Run: `jq -n --arg title "[e2e] community hub insight cards: E2E coverage against the seeded community_insights rows" --rawfile body <repo>/build/issue-475-followups/4-e2e.md '{title: $title, body: $body, labels: ["enhancement", "blocked", "area:infra", "phase:3-build", "effort:S"]}' > <repo>/build/issue-475-followups/4-e2e.json`

Run: `gh api -X POST repos/Maortz/allergy-detector/issues --input <repo>/build/issue-475-followups/4-e2e.json --jq '"\(.number) \(.html_url)"'`

That number is `{{ISSUE_E2E}}`.

- [ ] **Step 7: Check the four issues**

Run: `gh api "repos/Maortz/allergy-detector/issues?state=open&per_page=100&sort=created&direction=desc" --jq '.[] | select(.pull_request|not) | select((.body // "") | contains("Split from #475")) | "\(.number) [\(.labels|map(.name)|join(","))] \(.title)"'`

Expected: exactly four lines; the schema issue has `agent-ready` and no `blocked`; the other three have `blocked` and no `agent-ready`. No body contains a literal `{{`. If a body still has a `{{…}}` token, fix it with `gh api -X PATCH repos/Maortz/allergy-detector/issues/<n> --input <fixed .json>` (same `jq` build, title and labels unchanged).

---

### Task 3: community-hub.md — gradient-only hero and the insight-card data source

**Files:**
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/community-hub.md`

Use your file-edit tool with these exact replacements. Replace every `{{ISSUE_…}}` token with the number from Task 2 (written as `#612`, for example).

- [ ] **Step 1: §2 layout diagram**

Replace

```
│  (image + gradient overlay)     │
```

with (same width, 35 characters)

```
│  (gradient; photo slot §4.4)    │
```

- [ ] **Step 2: §3 component inventory, row 4**

Replace

```
| 4 | Bento-Large hero card ("עזרו לקהילה") | screen-specific | Image + gradient overlay + CTA |
```

with

```
| 4 | Bento-Large hero card ("עזרו לקהילה") | screen-specific | Primary fill + gradient overlay + CTA; gradient-only for now, the photo slot holds a 1×1 placeholder until #576 (§4.4) |
```

- [ ] **Step 3: §4.4 background layer**

Replace

```
- **Background layer (Stack, positioned):**
  - `Image.network` — stock photo of fresh food ingredients, `BoxFit.cover`, `opacity: 0.30`.
  - Gradient overlay: `LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.transparent, primary.withOpacity(0.60), primary])`.
```

with

```
- **Gradient-only for now (maintainer decision 2026-12-21, #475):** the card
  shows no photograph. It renders as the primary fill under the gradient
  overlay, in light and dark, phone and wide, and does not wait for a photo.
- **Background layer (Stack, positioned):**
  - Photo slot: `Image.asset('assets/images/community_hero.jpg')`,
    `BoxFit.cover`, `opacity: 0.30`, `excludeFromSemantics: true`; its
    `errorBuilder` paints the primary fill. The committed asset is a 1×1
    placeholder, so no photograph shows. The real fresh-ingredients photo is
    tracked in #576 and drops into this slot with no code change (§6.4).
  - Gradient overlay: `LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.transparent, primary.withValues(alpha: 0.60), primary])`,
    shared in code as `AppGradients.heroScrim(colorScheme)`
    (`lib/theme/app_gradients.dart`; the onboarding hero reuses it, #468).
```

- [ ] **Step 4: §5.2 loading state**

Replace

```
- Hero card and insight cards are static (no dynamic content — they render immediately).
```

with

```
- Hero card is static (no dynamic content — it renders immediately). Insight cards: see §7.9.
```

- [ ] **Step 5: §6.2 insight-card data source**

Replace

```
Insight cards may come from a `community_insights` table or be hardcoded in the MVP. If hardcoded, the weekly-tip body is: "איך לקרוא תוויות של יצרנים בינלאומיים בצורה בטוחה ומדויקת." and the discussion body is: "תחליפי חלב חדשים בשוק - האם הם בטוחים לאלרגיים לחלבון חלב?"
```

with

```
Insight cards are read from a `community_insights` table (maintainer decision
2026-12-21, #475). This reverses the #264 removal of the hardcoded cards,
which had no data source. The work is split into #{{ISSUE_SCHEMA}} (table, RLS, seed),
#{{ISSUE_SERVICE}} (model and service), #{{ISSUE_SCREEN}} (screen wiring and goldens) and #{{ISSUE_E2E}} (E2E).
The two seed rows carry the spec copy: weekly-tip body "איך לקרוא תוויות של יצרנים בינלאומיים בצורה בטוחה ומדויקת." and discussion body "תחליפי חלב חדשים בשוק - האם הם בטוחים לאלרגיים לחלבון חלב?"
```

- [ ] **Step 6: §6.4 hero card image**

Replace

```
### 6.4 Hero card image
The background image in the Bento-Large card is a stock photo (fresh ingredients). In the app, use a local asset (`assets/images/community_hero.jpg`) rather than a remote URL, to avoid a network waterfall on tab switch.
```

with

```
### 6.4 Hero card image — gradient-only for now (#475)
No photo for now (maintainer decision 2026-12-21): the card is the gradient
described in §4.4. The photo slot reads the local asset
`assets/images/community_hero.jpg` (not a remote URL, to avoid a network
waterfall on tab switch); the committed file is a 1×1 placeholder. The real
photo (licence-clean, landscape, fresh ingredients) will be supplied by the
maintainer and is tracked in #576. When it lands, only the asset and the
`community_hub__*` goldens change.
```

- [ ] **Step 7: §7.7 hero asset resolution**

Replace

```
### 7.7 Hero card image asset — resolved (local AI-generated asset)
Ship a local asset at `assets/images/community_hero.jpg` (AI-generated stock-
photo of fresh ingredients) and register in `pubspec.yaml`. Replace the
Stitch remote URL. The implementation reads the asset via `Image.asset(...)`
to avoid network waterfall on tab switch.
```

with

```
### 7.7 Hero card image asset — resolved (gradient-only for now, #475)
Maintainer decision 2026-12-21: no photo for now. The hero keeps the gradient
it renders today (§4.4) and does not wait for an asset. The code keeps the
`Image.asset('assets/images/community_hero.jpg')` slot (registered through the
`assets/images/` folder in `pubspec.yaml`); the committed file is a 1×1
placeholder. The real photo is tracked in #576. This supersedes the earlier
"ship an AI-generated asset" resolution: agents do not invent, download or
generate images.
```

- [ ] **Step 8: New §7.9 after the §7.8 table**

Replace

```
**Priority / quick wins:** CH1 (wrong intro copy) and CH9/CH10 (wrong insight card copy) are user-visible text bugs fixable in minutes. CH11/CH12 resolved. CH13 (loading/error states) still outstanding.
```

with

```
**Priority / quick wins:** CH1 (wrong intro copy) and CH9/CH10 (wrong insight card copy) are user-visible text bugs fixable in minutes. CH11/CH12 resolved. CH13 (loading/error states) still outstanding.

### 7.9 Insight cards — not rendered yet; data source decided (#475)
The code renders no insight cards: #264 removed the hardcoded pair because no
data source backed them, so the page ends after "בקרת עמיתים" (phone and
wide, every state). Maintainer decision 2026-12-21: build the data source
(§6.2) rather than restore static copy. §4.6 and §7.2 stay the target design
(two non-tappable cards). Tracked in #{{ISSUE_SCHEMA}}, #{{ISSUE_SERVICE}}, #{{ISSUE_SCREEN}} and #{{ISSUE_E2E}};
#{{ISSUE_SCREEN}} also specifies the cards' loading, error and empty behaviour (§5).
```

- [ ] **Step 9: Check the file**

Run: `git -C <repo> diff --stat`
Expected: `community-hub.md` changed (plus nothing else uncommitted).

Run: `git -C <repo> grep -n -e "{{ISSUE_" -e "Image.network" -e "AI-generated stock" -- docs/superpowers/specs/2026-05-19-stitch-screens/community-hub.md`
Expected: no output (exit code 1).

---

### Task 4: index.md row 11 (A6)

**Files:**
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` (row 11 only)

- [ ] **Step 1: V-Spec cell (✓ → ⚠)**

Replace (unique in the file)

```
| ✓ (V-Spec 2026-07-01: CH1–CH13 all resolved — #54, #137, #212, #263, #264, #278, #281, #291, #324, #354, #356; V-Art ✓ 2026-06-15 independently confirmed) |
```

with

```
| ⚠ (V-Spec 2026-07-01: CH1–CH13 all resolved — #54, #137, #212, #263, #264, #278, #281, #291, #324, #354, #356; V-Art ✓ 2026-06-15 independently confirmed; 2026-12-23 #475 (maintainer decisions 2026-12-21): the hero is gradient-only for now — primary fill, the `community_hero.jpg` slot (1×1 placeholder) at 30 %, `AppGradients.heroScrim` (§4.4, §6.4, §7.7; pinned by a `community_screen_test` case; real photo tracked in #576); the §4.6 insight cards are specified but not rendered (removed by #264 for lack of data) and come back from a `community_insights` data source (§6.2, §7.9), tracked in #{{ISSUE_SCHEMA}} (schema), #{{ISSUE_SERVICE}} (service), #{{ISSUE_SCREEN}} (screen + goldens), #{{ISSUE_E2E}} (E2E)) |
```

- [ ] **Step 2: V-Art cell golden note**

Replace (unique in the file)

```
· golden (#437): `community_hub_golden_test.dart`, divergence #475;
```

with

```
· golden (#437): `community_hub_golden_test.dart`, divergence #475 split 2026-12-23: the plain-gradient hero is the accepted look (photo #576, no golden change), the missing insight cards are tracked in #{{ISSUE_SCREEN}};
```

Leave the V-Art symbol (⚠), the Code column (✓) and every other row unchanged.

- [ ] **Step 3: Check**

Run: `git -C <repo> diff --stat`
Expected: `community-hub.md` and `index.md` changed.

Run: `git -C <repo> diff -U0 -- docs/superpowers/specs/2026-05-19-stitch-screens/index.md`
Expected: exactly one `-` line and one `+` line, both starting with `| 11 | Community Hub |`.

Run: `git -C <repo> grep -n -e "{{ISSUE_" -- docs`
Expected: no output (exit code 1).

---

### Task 5: Verify

- [ ] **Step 1:** Run: `env -C <repo>/app flutter pub get` — Expected: `Got dependencies!` (or "dependencies are up to date").
- [ ] **Step 2:** Run: `env -C <repo>/app flutter analyze lib test` — Expected: `No issues found!`
- [ ] **Step 3:** Run: `env -C <repo>/app flutter test` — Expected: `All tests passed!` (golden-tagged tests are excluded by default only in CI; if the local run includes them they must pass unchanged).
- [ ] **Step 4:** Run: `env -C <repo>/app flutter test --tags golden test/goldens/community_hub_golden_test.dart` — Expected: `+10: All tests passed!` (the planning dry run: 10 cases, all pass). Never `--update-goldens`.
- [ ] **Step 5:** Run: `git -C <repo> status --short` — Expected: only `M` for `community-hub.md` and `index.md`; no `.png`, nothing under `build/`.
- [ ] **Step 6:** Run: `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs` — Expected: no output.
- [ ] **Step 7: Commit**

Run: `git -C <repo> add docs/superpowers/specs/2026-05-19-stitch-screens/community-hub.md docs/superpowers/specs/2026-05-19-stitch-screens/index.md`

Run (numbers substituted): `git -C <repo> commit -m "docs(community-hub): gradient-only hero, insight cards split into #{{ISSUE_SCHEMA}}–#{{ISSUE_E2E}} (#475)" -m "Maintainer decisions 2026-12-21: the hero keeps the gradient it renders today (§4.4, §6.4, §7.7; photo tracked in #576), and the insight cards come back from a community_insights data source (§6.2, new §7.9), split into #{{ISSUE_SCHEMA}} (schema), #{{ISSUE_SERVICE}} (service), #{{ISSUE_SCREEN}} (screen + goldens) and #{{ISSUE_E2E}} (E2E). index.md row 11: V-Spec ⚠ until the cards ship." -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"`

Expected: one commit, 2 files.

---

### Task 6: Drift check, push, PR (A7, A8)

- [ ] **Step 1 (A7):** Run: `git -C <repo> fetch origin`
- [ ] **Step 2 (A7):** Run: `git -C <repo> log origin/master..HEAD --oneline` — Expected: exactly the two commits of Tasks 1 and 5. Any other commit → stop, release the claim (Task 7 Step 2), return `STOPPED foreign commits on branch`.
- [ ] **Step 3:** Run: `git -C <repo> log HEAD..origin/master --oneline -- docs/superpowers/specs/2026-05-19-stitch-screens/index.md docs/superpowers/specs/2026-05-19-stitch-screens/community-hub.md app/test/widgets/screens/community_screen_test.dart` — if it prints commits, master moved under these files: run `git -C <repo> rebase origin/master`, resolve (keep both sides' row-11 notes), rerun Task 5 Steps 2–4. Never force-push (the branch is not pushed yet, so a rebase before the first push is safe).
- [ ] **Step 4 (A8):** Run: `git -C <repo> push -u origin agent/issue-475-community-hub-hero-insights`
- [ ] **Step 5 (A8):** Write the PR body to `<repo>/build/issue-475-followups/pr-body.md` (numbers substituted; fill the test count from Task 5 Step 3):

````markdown
Closes #475

## Summary

Carries out the maintainer decisions of 2026-12-21 on #475.

- **Hero photo: no photo for now.** The community hub hero keeps the gradient it renders today: primary fill, the `community_hero.jpg` slot at 30 % opacity (still a 1×1 placeholder) and `AppGradients.heroScrim`. No app code change: #576 expects the real photo to drop into the existing `Image.asset` slot. A new `community_screen_test` case pins that layering. community-hub.md §2, §3, §4.4, §6.4 and §7.7 now describe the gradient-only look; the old "ship an AI-generated asset" resolution is gone.
- **Insight cards: build a data source.** Split into four planned issues, chained with `Blocked by`:
  - #{{ISSUE_SCHEMA}} `community_insights` table, RLS, seed (`agent-ready`)
  - #{{ISSUE_SERVICE}} model + `CommunityInsightsService` (`blocked`)
  - #{{ISSUE_SCREEN}} screen wiring + goldens (`blocked`)
  - #{{ISSUE_E2E}} E2E coverage (`blocked`)

  community-hub.md §6.2 records the decision (reversing the #264 removal) and the new §7.9 records that the cards are not rendered yet; §5.2 points there.
- **index.md row 11:** V-Spec ✓ → ⚠ until the cards ship (§4.6 is specified but absent); the V-Art golden note records the #475 split. No other row changes.

## Verification

- `flutter analyze lib test`: No issues found
- `flutter test`: all <N> tests passed
- `flutter test --tags golden test/goldens/community_hub_golden_test.dart`: 10/10 pass, no golden regenerated (the hero renders exactly as before)
- E2E not run here (no Docker daemon or Supabase CLI in this environment); no app behaviour changed.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
````

- [ ] **Step 6 (A8):** Run: `jq -n --arg title "docs(community-hub): gradient-only hero, insight cards split into planned issues (#475)" --rawfile body <repo>/build/issue-475-followups/pr-body.md '{title: $title, head: "agent/issue-475-community-hub-hero-insights", base: "master", body: $body}' > <repo>/build/issue-475-followups/pr.json`
- [ ] **Step 7 (A8):** Run: `gh api -X POST repos/Maortz/allergy-detector/pulls --input <repo>/build/issue-475-followups/pr.json --jq .html_url` — record the PR URL.

---

### Task 7: Comment on #475 and release the claim (A9)

- [ ] **Step 1:** Write `<repo>/build/issue-475-followups/comment.md` (numbers and URL substituted):

````markdown
Implemented in <PR URL>, following the 2026-12-21 decisions:

- **Hero:** stays the gradient it renders today (primary fill, the 1×1 `community_hero.jpg` slot, `AppGradients.heroScrim`); community-hub.md §4.4 / §6.4 / §7.7 and index.md row 11 now describe the gradient-only look, and a widget test pins it. The real photo stays tracked in #576. No golden changed.
- **Insight cards:** split into #{{ISSUE_SCHEMA}} (table, RLS, seed; `agent-ready`), #{{ISSUE_SERVICE}} (service), #{{ISSUE_SCREEN}} (screen wiring + goldens) and #{{ISSUE_E2E}} (E2E), each `blocked` on the previous one. #{{ISSUE_SCREEN}} proposes "no insight section while loading, on error or when empty"; change it there before it is picked if you want different behaviour.
````

Run: `jq -n --rawfile body <repo>/build/issue-475-followups/comment.md '{body: $body}' > <repo>/build/issue-475-followups/comment.json`

Run: `gh api -X POST repos/Maortz/allergy-detector/issues/475/comments --input <repo>/build/issue-475-followups/comment.json --jq .html_url`

- [ ] **Step 2: Release the claim**

Run: `gh api -X DELETE repos/Maortz/allergy-detector/issues/475/labels/agent-in-progress`

Expected: JSON list of the remaining labels, without `agent-in-progress`.

- [ ] **Step 3:** Return `PR_OPENED <PR URL>`.

---

## Risks

- **Duplicate issues on a re-run.** Task 2 Step 1 guards on the `Split from #475` marker. If filing fails halfway, re-run from Step 1; it reuses filed numbers.
- **JSON payloads.** `jq` 1.7 has no `--output`, so each payload is written with `>` and passed to `gh api --input <file>`. Never pipe into `gh`.
- **Characterization test passes at once.** Intended: it guards the documented state. If it fails, the hero code changed on master since 820b53e; do not edit app code, adapt the test only if the code still meets the decision, else STOPPED.
- **`index.md` merge conflicts.** Open PRs #604 (row 12) and #606 (row 18) also edit `index.md`; this PR edits only row 11, so a conflict is unlikely, but auto-merge order may require a rebase. No DD number is taken. No golden changes.
- **V-Spec ✓ → ⚠.** Deliberate: §4.6 specifies cards the code does not render. #{{ISSUE_SCREEN}}'s acceptance criteria flip it back.
- **Proposed empty/error behaviour** in #{{ISSUE_SCREEN}} is a default the maintainer may override on that issue; the issue says so.
