# E2E Suite B (search, scan & allergen status computation) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task, inline, without spawning sub-agents. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Implement the 20 Suite B cases of issue #433 (SRC-01..15, SCN-01..03, DET-01..02) as `flutter drive` integration tests against the local Supabase stack. They run on web (headless Chrome) and on Android. Each case is tagged with its id and captures `<ID>-<step>` screenshots. The cases assert the allergen status **and** its colour token.

**Architecture:** Builds on the harness, fixtures and page objects that #432 (PR #498) put on master. Suite B adds:
1. one suite file, `app/integration_test/suite_b_test.dart`;
2. three new page objects (`search_page.dart`, `product_details_page.dart`, `scan_page.dart`);
3. one new harness file (`e2e_share.dart`);
4. its own `support/suite_b/` folder (shot ids + search queries, pure Dart);
5. two host tests that pin the manifest and the share recorder on every `flutter test`.

No app code changes. The existing Suite A files, the shared page objects and the fixture manifest are reused but **not edited**.

**Tech Stack:** Flutter 3.47.7 (on PATH), `integration_test` + `flutter drive`, `supabase_flutter` against the local stack (#427), fixtures (#428), seams (#430: `E2EAppServices`, `ManualClock`, `BarcodeInjector`, `AppKeys`), runner (#431), harness (#432).

**Spec:** GitHub issue #433 (case table + acceptance criteria) and its comments. Screen specs in `docs/superpowers/specs/2026-05-19-stitch-screens/`: `active-search-results.md`, `search-scan.md`, `product-details-safe.md`, `product-details-caution.md`, `product-details-avoid.md`, `_components-glossary.md` (`#product-row`, `#status-pill`, `#allergen-chip`), `_design-decisions.md` (DD-3, DD-16). Harness docs: `docs/testing/e2e-suites.md`. Precedent plan: `docs/superpowers/plans/2026-12-11-issue-432-e2e-suite-a.md`.

**Worktree / branch (already exist, do not recreate):** `<repo>/.claude/worktrees/issue-433` on branch `agent/issue-433-e2e-suite-b`, created from `origin/master` at `117abad`. The branch already holds one commit: this plan. `<wt>` means `<repo>/.claude/worktrees/issue-433`. `<scratch>` means a fresh folder inside the executing agent's own session scratchpad. If the worktree is missing, run `git -C <repo> fetch origin`, then `git -C <repo> worktree add <wt> agent/issue-433-e2e-suite-b`. Write `<repo>`, `<wt>`, `<scratch>` in commits, the PR body and comments. Never write an absolute home-directory path anywhere.

## Hard rules (restated from the orchestrator; they override anything below)

- Work only in the worktree `<wt>`. The main copy `<repo>` stays on `master`, untouched. Never commit there.
- ONE shell command per Bash call. No `&&`, `;` or pipes chaining approval-gated commands. Never put backtick-quoted text inside a double-quoted shell argument. Write PR and issue bodies to files under `<scratch>` and pass them with `--body-file`.
- A shared local Supabase stack runs on port 54321. **Never** `supabase db reset` it, `supabase stop` it, seed it or write to it. Live runs use a scratch copy (`SUPABASE_WORKDIR=<scratch>/stack`) with project id `allergy-detector-i433` and ports `57xxx`. Afterwards, stop it with `--no-backup` and delete the copy.
- **Never touch an already-running emulator (for example `emulator-5554`).** Do not kill, reset, install onto or drive it. `scripts/e2e/run.sh android` and `all` reuse any running emulator, so **never run the runner's `android` or `all` targets**. Android runs only on an emulator this task boots itself (Task 7). That run is best-effort.
- Hard gates: `flutter analyze` prints `No issues found!`, and `flutter test --exclude-tags golden` is all green.
- Before the PR: `git -C <wt> fetch origin`, then `git -C <wt> log origin/master..HEAD --oneline`. Only this branch's own commits may appear. If any foreign commit shows up, return STOPPED.
- Do not block on long GitHub Actions runs. Open the PR and do not wait for CI.
- Do **not** fix #495 (a scanned product always shows Safe). Cases that hit it are skipped and point to #495.
- RTL only. Never add LTR variants. Assert against spec copy and layout, not against current behaviour.
- Commit footer: `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`. The PR body contains `Closes #433` and ends with the line `🤖 Generated with [Claude Code](https://claude.com/claude-code)`.
- On any early exit, release the claim: `gh issue edit 433 --repo Maortz/allergy-detector --remove-label agent-in-progress`.

## Global Constraints

- Commands run from `<wt>/app` unless stated otherwise. Use `env -C <wt>/app flutter …`, and never prefix with `cd app`.
- Web rule (`docs/testing/e2e-suites.md` §2): under `app/integration_test/`, no `dart:io`, and no relative `import`/`export`/`part` that resolves outside `app/integration_test/`. This is enforced by `app/test/e2e_fixtures/integration_test_layout_test.dart`.
- Never `pumpAndSettle` directly. Use the harness `settle()` (capped at 10 s) only when no skeleton shimmer is on screen. Otherwise use `pumpUntil*`. No fixed sleeps.
- Always mount the app through `E2eApp.launch` (frozen Scan laser, per-case `persona.applyTo` reset, which also clears the search cache and local scan history).
- Allergen names come from `E2eAllergens.*.nameHe`, never literals (DD-7). Products, barcodes and queries come from the manifest (`E2eProducts`, `E2eBarcodes`, `E2eSearch`, `SuiteBQueries`).
- Colours are asserted against the theme's semantic tokens (`context.colors` = `AppColorsExt`, `Theme.of(context).colorScheme`), read from the element under test. Never compare against hex literals. DD-16's status palette maps as follows:

  | Where | Green (safe) | Amber (caution) | Red (avoid) |
  |---|---|---|---|
  | List row badge label | `safeText` | `cautionText` | `avoid` |
  | Details pill / adjacent text | `safeText` | `cautionText` | — |
  | Details pill fill | `safeBackground` | `cautionBackground` | — |
  | Avoid banner | — | — | fill `avoid`, label `onAvoid` |
  | Chips (text / fill) | display: `colorScheme.primary` / `chipDisplayBg` | caution: `chipCautionFg` / `chipCautionBg` | detected: `chipDetectedFg` / `chipDetectedBg` |
  | Ingredient highlight (bold w700) | — | `cautionHighlight` | `avoid` |

- Spec copy used verbatim:
  - DD-3 pill labels: `בטוח` / `זהירות` / `להימנע`.
  - Details adjacent text: `ללא אלרגנים עבורך` (safe), `עלול להכיל אלרגנים` (caution).
  - Avoid banner: `הימנע – מכיל אלרגנים` (en dash U+2013).
  - Section headings: `אלרגנים שנבדקו` (checked), `אלרגנים שזוהו` (detected).
  - Search states: empty `לא נמצאו תוצאות` + `נסה מילת חיפוש אחרת או סרוק ברקוד` (§5.3); error heading `שגיאה בטעינת תוצאות` (§5.4); retry `נסה שוב`.
  - Row context text (§4.4/§6.4): `בטוח לצריכה`, `מכיל <allergen>`, `חשש ל<allergen>`.
  - Scan tab: `נסרק לאחרונה`, empty state `אין סריקות אחרונות` (§7.4).
  - #391 web share toast: `הקישור הועתק ללוח`.
- Screenshot ids match `^[A-Z]{2,4}-\d{2,3}-[a-z0-9]+(?:-[a-z0-9]+)*$`. `screen` is a slug that appears backticked in `index.md`: `active-search-results`, `search-scan`, `product-details-safe`, `product-details-caution` or `product-details-avoid`.
- Spec index (A6): this issue adds tests only. **No row of `index.md` changes.** Say so in the PR.
- Staff-level standards: page objects hold finders and waits, tests hold assertions; `final class`es, `const` where possible, every installed mock or switch is undone with `addTearDown`, no business logic copied from `lib/` into tests.

## Review Focus

1. **The initial load races the typed query.** `SearchScreenContent` starts `searchProducts('')` in a post-frame callback. If the test types before it ends, the late initial result can overwrite the query's rows. `SearchPage.open()` waits for "skeleton gone and (cards or a StateView) present" before typing, and `search()` waits the same way after typing (Task 3; used by every SRC case).
2. **Backend switch or share mock leaks after a failure.** If SRC-14/15 fail while `E2eBackend.network` is down, or DET-01 leaves the share channel mocked, later cases fail. Both are undone with `addTearDown` where they are installed (Tasks 2 and 4).
3. **A wrong status passes on text alone.** For example, an Avoid row with a caution-coloured badge. Every status assertion also checks the colour token (Global Constraints table). SRC-05 also asserts that the three tokens are distinct (Task 4).
4. **Overflow with long, brandless or image-less data.** `tester.takeException()` must be null after each render in SRC-13, SRC-02, SRC-14/15 and SCN-02 (Task 4).
5. **The query manifest drifts from the seed.** If a fixture rename made `שו` stop matching Safe+Caution+Avoid, SRC-04..06 would pass vacuously. The host test `suite_b_manifest_test.dart` pins each query against `E2eProducts.all` and `E2eBaseSeed.productNames` (Task 1).

## Decisions (and why)

- **New page objects, not edits to `product_flow_page.dart`/`main_shell_page.dart`.** Suites C/D (#434/#435) reuse those files. Adding methods there is where their PRs would collide with ours. `ProductFlowPage.openByBarcode` and `MainShellPage.selectTab` are reused as they are.
- **Own host test file, not `integration_test_layout_test.dart`.** That file's "Suite A shots" group is a hotspot for every suite. Suite B pins its manifest in `app/test/e2e_fixtures/suite_b_manifest_test.dart`.
- **Status-mix query `שו`.** It is the only short substring that matches one Safe (`חלווה שומשום`, sesame only), one Caution (`עוגיות שיבולת שועל`, may contain milk) and one Avoid (`טבלת שוקולד עם בוטנים`, contains peanut) fixture. It also matches the base-seed `רוגלך שוקולד` (contains eggs, may contain dairy → Caution). The filter cases assert the three fixtures explicitly and, generically, that every listed row passes the filter level.
- **SRC-02 "English".** No fixture has a Latin-only product name, and search matches `name_he` only (`ProductService.searchProducts` uses a case-sensitive `like`). So the Latin query is `Crunchy Bites` (a Latin substring of `חטיף Crunchy Bites בטעם BBQ`). The row's English brand `Northwind Snacks` is asserted too.
- **SRC-14/15 "stop backend".** Uses `E2eBackend.network.goDown()/comeBack()` (#432 seam; a stopped Docker stack cannot be driven from the test process). "Advance the injected clock" uses `app.services.clock.advance(SearchCache.staleThreshold + 1 min)` (#430 `ManualClock`; `SearchScreenContent` reads cache freshness from it).
- **DET-01 split per platform.**
  - **Android:** `recordNativeShare(tester)` mocks share_plus's channel `dev.fluttercommunity.plus/share`. A request on that channel is exactly what opens the native sheet. `integration_test` can neither see nor dismiss native UI (`e2e-framework-decision.md`, "Native OS dialogs ✗"), and an open sheet would cover later cases. The mock answers a success string, so the app takes its native path.
  - **Web:** the real path, `navigator.canShare` → mailto → clipboard fallback → #391 toast.
  - Two `testWidgets`, gated with `skip: kIsWeb` / `skip: !kIsWeb`.
- **SCN-01 split.** The run part asserts that the matching product opens and appears in the recent-scan card (both work today). Its status part (Avoid on details and in the card) is a separate test, `skip: true`, pointing to #495. This follows Suite A's pattern of splitting a case into run + skipped parts (SET-04 / SET-04 highlight).
- **SCN-02 not-found.** `search-scan.md` defines no not-found state and no add-product hand-off. The issue says "if spec says so", and it does not. So assert behaviour only: a SnackBar, no details, still on the Scan tab, recent scans still empty. The SnackBar copy is not a spec string and is not asserted. Say this in the PR. No issue is filed.
- **SCN-03 camera denied.** `skip: true`. `integration_test` cannot drive native permission dialogs (`e2e-framework-decision.md`), and `E2EAppServices.cameraEnabled == false` (#430), so the denied state cannot be reached. It is covered by widget tests in `app/test/widgets/screens/search_scan_screen_test.dart` (`onScannerError`).
- **Screenshots.** Use the interim `takeShot`/`E2eShot` (master), like Suite A, until #491 merges. #497 (Suite A → checkpoints migration) must also cover `SuiteBShots`. Task 8 comments on #497 to say so.
- **Search error body copy.** §5.4's body is "Suggested", and the app text differs. Assert heading + retry only. The offline banner copy (SRC-14) is not specced, so assert behaviour: cached row shown, no error state.

## Expected spec divergences (pre-analysis; confirm before filing)

| Case | Finding (from code reading) | Handling |
|---|---|---|
| SRC-01 (row copy) | `ProductCard` renders no context text (`בטוח לצריכה` / `מכיל …` / `חשש ל…`, `active-search-results.md` §4.4/§6.4, glossary `#product-row` Variant B). Its Avoid badge says `הימנע`, not DD-3 `להימנע`. Not covered by #471 (that issue is AS1–AS5 only). | Written **unskipped**. If it fails on the same assertion in two live runs → divergence protocol: file `<row-bug>`, then skip. |
| SRC-13 (row placeholder) | `ProductCard` placeholder is `Icons.shopping_basket`. Glossary `#product-row` says `Icons.fastfood` on a grey block. | Same protocol, same `<row-bug>` issue (one bug for the whole product-row divergence). |
| SCN-01 (status) | #495: barcode lookup drops severities, so a scan is always Safe. | `skip: true` from the start, `// Skipped: spec divergence, see #495.` |
| SCN-03 | See Decisions. | `skip: true` from the start, with the reason comment. |
| DET-01 (web) | Depends on headless Chrome: share_plus's mailto fallback, then `Clipboard.setData`. If it throws (uncaught in `_shareProduct`), the user gets no toast. | Written unskipped. If it fails twice on the same assertion or exception → divergence protocol (bug: "web share fallback fails without the Web Share API"), and skip the web test only. |

### Divergence protocol (Tasks 6 and 7)

A failure counts as a divergence only if it fails on the **same assertion in two consecutive live runs**, and that assertion encodes spec copy or behaviour cited in this plan. For each one:
1. Look for duplicates: `gh issue list --repo Maortz/allergy-detector --state open --search "<keyword>" --json number,title`.
2. Write `<scratch>/bug-<case>.md` with these sections: **Found by** (`#433 <CASE-ID>`, platform), **Spec** (file + § + quoted copy), **Actual** (what the run showed + the failing expectation text), **Repro** (persona + steps), **Out of scope for #433** (tests only; un-skip the case when fixed). For `<row-bug>`, use the template in Task 6 Step 4.
3. `gh issue create --repo Maortz/allergy-detector --title "[e2e] <screen>: <summary> (<CASE-IDs>)" --label bug --body-file <scratch>/bug-<case>.md`
4. Write `<scratch>/epic-<case>.md` containing `Suite B (#433) found #<n> (<CASE-IDs>).`, then run `gh issue comment 425 --repo Maortz/allergy-detector --body-file <scratch>/epic-<case>.md`.
5. In `suite_b_test.dart`, add `skip: true` to that `testWidgets`, with the comment `// Skipped: spec divergence, see #<n>.` directly above it. Commit: `test(e2e): skip <CASE> pending #<n>`.

A flaky failure (passes on rerun) is never filed. Fix the wait or the finder instead, never with a sleep.

---

## File Structure

| Path (under `<wt>`) | Action | Responsibility |
|---|---|---|
| `app/integration_test/support/suite_b/suite_b_queries.dart` | Create | `SuiteBQueries`: status-mix and Latin queries (pure Dart) |
| `app/integration_test/support/suite_b/suite_b_shots.dart` | Create | `SuiteBShots`: every Suite B screenshot id (pure Dart) |
| `app/test/e2e_fixtures/suite_b_manifest_test.dart` | Create | Pins shot ids, case coverage, slugs and queries |
| `app/integration_test/support/harness/e2e_share.dart` | Create | `recordNativeShare` (DET-01 Android seam) |
| `app/test/e2e_fixtures/e2e_share_test.dart` | Create | Proves the recorder sits on share_plus's real channel and yields success |
| `app/integration_test/support/pages/search_page.dart` | Create | Active-search overlay: open, query, rows, row status, states, scroll |
| `app/integration_test/support/pages/product_details_page.dart` | Create | Status pill/banner, chips, ingredients highlight, share, back |
| `app/integration_test/support/pages/scan_page.dart` | Create | Scan tab: inject barcode, recent-scan card |
| `app/integration_test/suite_b_test.dart` | Create | The cases |
| `docs/testing/e2e-suites.md` | Modify (add rows/lines + new §9) | Suite B layout, seams, run line, case table |

---

### Task 1: Suite B manifest (queries + shot ids), pinned by a host test

**Files:**
- Create: `app/integration_test/support/suite_b/suite_b_queries.dart`
- Create: `app/integration_test/support/suite_b/suite_b_shots.dart`
- Test: `app/test/e2e_fixtures/suite_b_manifest_test.dart`

**Interfaces:**
- Consumes: `E2eProducts`, `E2eSearch`, `E2eBaseSeed`, `FixtureStatus` from `integration_test/support/fixtures/e2e_fixture_data.dart` (import-free); `E2eShot` from `integration_test/support/harness/e2e_shot.dart`.
- Produces:
  - `abstract final class SuiteBQueries`:
    - `static const String statusMix = 'שו'`;
    - `static const List<FixtureProduct> statusMixFixtures = [E2eProducts.unselectedOnly, E2eProducts.mayContainMilk, E2eProducts.containsPeanutMayContainMilk]`;
    - `static const String latin = 'Crunchy Bites'`.
  - `abstract final class SuiteBShots`: the `static const E2eShot` fields below, plus `static const List<E2eShot> all` (in this order).

| Field | id | screen | description |
|---|---|---|---|
| `src01Results` | `SRC-01-results` | `active-search-results` | Series prefix: first rows, all Safe |
| `src01Scrolled` | `SRC-01-scrolled` | `active-search-results` | Scrolled to the last series row |
| `src01RowCopy` | `SRC-01-row-copy` | `active-search-results` | Row context text + DD-3 labels |
| `src02Latin` | `SRC-02-latin` | `active-search-results` | Latin query finds the bidi fixture |
| `src02Mixed` | `SRC-02-mixed` | `active-search-results` | Mixed Hebrew/Latin query |
| `src03Empty` | `SRC-03-empty` | `active-search-results` | Zero-result empty state |
| `src04DefaultFilter` | `SRC-04-default-filter` | `active-search-results` | Default filter hides Avoid |
| `src05ShowAll` | `SRC-05-show-all` | `active-search-results` | Show all: Safe, Caution, Avoid |
| `src06SafeOnly` | `SRC-06-safe-only` | `active-search-results` | Safe only |
| `src07Safe` | `SRC-07-safe` | `product-details-safe` | Safe pill, checked peanut + milk |
| `src08Caution` | `SRC-08-caution` | `product-details-caution` | Caution pill, amber milk chips |
| `src09Avoid` | `SRC-09-avoid` | `product-details-avoid` | Red banner, red detected chip |
| `src09Ingredients` | `SRC-09-ingredients` | `product-details-avoid` | Peanut highlighted in ingredients |
| `src10ContainsWins` | `SRC-10-contains-wins` | `product-details-avoid` | Contains peanut + may-contain milk is Avoid |
| `src11Unselected` | `SRC-11-unselected-safe` | `product-details-safe` | Sesame-only product is Safe |
| `src12EveryAllergen` | `SRC-12-every-allergen-safe` | `product-details-safe` | No allergens selected: all Safe |
| `src13LongNameRow` | `SRC-13-long-name-row` | `active-search-results` | Long name inside its row |
| `src13LongName` | `SRC-13-long-name` | `product-details-safe` | Long name wraps on details |
| `src13NoBrand` | `SRC-13-no-brand` | `product-details-safe` | No brand line |
| `src13NoImage` | `SRC-13-no-image` | `product-details-safe` | Image placeholder |
| `src13RowPlaceholder` | `SRC-13-row-placeholder` | `active-search-results` | Row thumbnail placeholder |
| `src14Cached` | `SRC-14-cached` | `active-search-results` | Backend down: cached results |
| `src15Error` | `SRC-15-error` | `active-search-results` | Stale cache + backend down: error |
| `src15Recovered` | `SRC-15-recovered` | `active-search-results` | Retry after backend is back |
| `scn01Recent` | `SCN-01-recent` | `search-scan` | Scanned product in recent-scan card |
| `scn01DetailsAvoid` | `SCN-01-details-avoid` | `product-details-avoid` | Scanned Avoid product details |
| `scn01RecentAvoid` | `SCN-01-recent-avoid` | `search-scan` | Recent-scan card shows Avoid |
| `scn02NotFound` | `SCN-02-not-found` | `search-scan` | Unknown barcode |
| `scn03Denied` | `SCN-03-denied` | `search-scan` | Camera permission denied |
| `det01Native` | `DET-01-native-share` | `product-details-safe` | Native share requested (Android) |
| `det01Clipboard` | `DET-01-clipboard` | `product-details-safe` | Clipboard fallback toast (web) |
| `det02Back` | `DET-02-back` | `active-search-results` | Back keeps query + scroll |

Both files get a header comment: "Suite B (#433) … Pure Dart … so the host-side manifest test can load it. Sibling suites never edit this file." Same style as `suite_a_shots.dart`.

- [ ] **Step 1: Write the failing host test** `app/test/e2e_fixtures/suite_b_manifest_test.dart`. Imports: `dart:io`, `flutter_test`, and relatively `../../integration_test/support/fixtures/e2e_fixture_data.dart`, `…/harness/e2e_shot.dart`, `…/suite_b/suite_b_queries.dart`, `…/suite_b/suite_b_shots.dart`. Tests:

```dart
group('Suite B shots', () {
  final ids = [for (final s in SuiteBShots.all) s.id];
  test('ids match the #439 pattern and are unique', () {
    for (final id in ids) {
      expect(E2eShot.idPattern.hasMatch(id), isTrue, reason: id);
    }
    expect(ids.toSet().length, ids.length);
  });
  test('every Suite B case has at least one shot', () {
    expect(SuiteBShots.all.map((s) => s.caseId).toSet(), {
      for (var i = 1; i <= 15; i++) 'SRC-${i.toString().padLeft(2, '0')}',
      'SCN-01', 'SCN-02', 'SCN-03', 'DET-01', 'DET-02',
    });
  });
  test('every screen slug exists in the spec tracker', () {
    final index = File(
      '../docs/superpowers/specs/2026-05-19-stitch-screens/index.md',
    ).readAsStringSync();
    for (final shot in SuiteBShots.all) {
      expect(index, contains('`${shot.screen}`'), reason: shot.id);
    }
  });
});

group('Suite B queries', () {
  List<String> matching(String q) =>
      [for (final p in E2eProducts.all) if (p.nameHe.contains(q)) p.key];

  test('the status-mix query matches one Safe, one Caution and one Avoid '
      'fixture', () {
    expect(matching(SuiteBQueries.statusMix),
        unorderedEquals([for (final p in SuiteBQueries.statusMixFixtures) p.key]));
    expect({for (final p in SuiteBQueries.statusMixFixtures) p.expectedWithPeanutMilk},
        FixtureStatus.values.toSet());
    expect(E2eBaseSeed.productNames.where((n) => n.contains(SuiteBQueries.statusMix)),
        ['רוגלך שוקולד']);
  });
  test('the Latin query matches only the bidi fixture', () {
    expect(matching(SuiteBQueries.latin), [E2eProducts.mixedBidi.key]);
    expect(E2eBaseSeed.productNames.where((n) => n.contains(SuiteBQueries.latin)), isEmpty);
  });
  test('the series prefix matches exactly the 12 series fixtures', () {
    expect(matching(E2eSearch.seriesPrefix),
        [for (final p in E2eProducts.searchSeries) p.key]);
    expect(E2eProducts.searchSeries.length, greaterThanOrEqualTo(12));
  });
});
```

- [ ] **Step 2: Run it and see it fail.** `env -C <wt>/app flutter test test/e2e_fixtures/suite_b_manifest_test.dart`. Expected: compilation error (`suite_b_queries.dart` not found).
- [ ] **Step 3: Create both manifest files** with the Interfaces above. Import paths: `../fixtures/e2e_fixture_data.dart` and `../harness/e2e_shot.dart`. Add a doc comment on `statusMix` stating what it matches (including the base-seed rugelach, Caution).
- [ ] **Step 4: Run it and see it pass.** Same command. Expected: `All tests passed!`
- [ ] **Step 5: Run the layout guard.** `env -C <wt>/app flutter test test/e2e_fixtures/integration_test_layout_test.dart`. Expected: `All tests passed!`
- [ ] **Step 6: Commit.** One command each:
  1. `git -C <wt> add app/integration_test/support/suite_b app/test/e2e_fixtures/suite_b_manifest_test.dart`
  2. `git -C <wt> commit -m "test(e2e): Suite B shot ids and search queries, pinned by a host test (#433)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

---

### Task 2: Native-share recorder (DET-01 Android seam)

**Files:**
- Create: `app/integration_test/support/harness/e2e_share.dart`
- Test: `app/test/e2e_fixtures/e2e_share_test.dart`

**Interfaces:**
- Produces:
  - `const MethodChannel kSharePlusChannel = MethodChannel('dev.fluttercommunity.plus/share');`
  - `const String kRecordedShareResult = 'e2e.recorded-share';`
  - `List<MethodCall> recordNativeShare(WidgetTester tester)`. It installs `tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(kSharePlusChannel, …)`, which appends each call and returns `kRecordedShareResult` (anything but `''` or `…/unavailable` maps to `ShareResultStatus.success`). It registers `addTearDown` to remove the handler and returns the live list. Mirror `recordSystemNavigatorPop` in `e2e_system.dart`, and give the doc comment the justification from Decisions.
- Imports only `package:flutter/services.dart` and `package:flutter_test/flutter_test.dart` (web-safe and host-loadable).

- [ ] **Step 1: Write the failing test.**

```dart
// Unit test for the DET-01 share recorder (#433).
import 'package:flutter_test/flutter_test.dart';
import 'package:share_plus/share_plus.dart';

import '../../integration_test/support/harness/e2e_share.dart';

void main() {
  testWidgets('records share_plus requests and reports success', (tester) async {
    final calls = recordNativeShare(tester);

    final result = await SharePlus.instance.share(ShareParams(text: 'שלום 123'));

    expect(result.status, ShareResultStatus.success);
    expect(calls, hasLength(1));
    expect(calls.single.method, 'share');
    expect((calls.single.arguments as Map)['text'], 'שלום 123');
  });
}
```

- [ ] **Step 2: Run it and see it fail.** `env -C <wt>/app flutter test test/e2e_fixtures/e2e_share_test.dart`. Expected: compilation error (missing file).
- [ ] **Step 3: Implement `e2e_share.dart`** per the Interfaces.
- [ ] **Step 4: Run it and see it pass.** Same command. Expected: `All tests passed!`
- [ ] **Step 5: Commit.**
  1. `git -C <wt> add app/integration_test/support/harness/e2e_share.dart app/test/e2e_fixtures/e2e_share_test.dart`
  2. `git -C <wt> commit -m "test(e2e): record native share requests for DET-01 (#433)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

---

### Task 3: Page objects — search, product details, scan

**Files:**
- Create: `app/integration_test/support/pages/search_page.dart`
- Create: `app/integration_test/support/pages/product_details_page.dart`
- Create: `app/integration_test/support/pages/scan_page.dart`

**Interfaces:**
- Consumes:
  - from master: `E2eApp` (`tester`, `services`), `pumpUntil`, `pumpUntilFound`, `pumpUntilGone`, `settle` (`e2e_waits.dart`), `MainShellPage.selectTab(int)`, `FixtureProduct`;
  - `AppKeys.scanSearchEntry`, `AppKeys.searchField`, `AppKeys.searchResultRow(id)` and `AppKeys.productStatus(status.name)`;
  - `SearchScreenContent`, `SearchLoadingSkeleton` (`package:app/screens/search_screen.dart`), `ProductDetailsScreen`, `SearchScanScreen`, `ProductCard` (its `.status` getter), `StateView`, `StatusBadge` (its `.status` field), `AllergenStatus`;
  - the `context.colors` extension (`package:app/theme/app_colors.dart`, type `AppColorsExt`).
- Produces (later tasks use exactly these names):

**`final class SearchPage`** — `SearchPage(WidgetTester tester)`
- Constants:
  - `static const Map<AllergenStatus, String> pillLabels` = DD-3 `{safe: 'בטוח', caution: 'זהירות', avoid: 'להימנע'}`;
  - `emptyTitle`, `emptyBody`, `errorTitle`, `retry` (Global Constraints copy).
  - Private `_anyPillLabel = {'בטוח', 'זהירות', 'להימנע', 'הימנע'}` (DD-3's labels + the app's current Avoid label, so the badge Text is found either way).
- Finders and getters:
  - `Finder get screen` (by type `SearchScreenContent`);
  - `Finder get field` (`TextField` under the `searchField` key);
  - `Finder get cards` (`ProductCard`s under `screen`);
  - `Finder get list`: the `Scrollable` under the `ListView` under `screen`, `.first`. The text field has its own `Scrollable`, so never use a bare `find.byType(Scrollable)`;
  - `Finder get retryButton` (`find.widgetWithText(FilledButton, retry)` under `screen`);
  - `Finder row(FixtureProduct p)`;
  - `Finder text(String s)` (under `screen`);
  - `String get query` (the field's controller text);
  - `double get scrollOffset` (`ScrollableState.position.pixels` of `list`);
  - `List<AllergenStatus> get listedStatuses` (`ProductCard.status` of every built card).
- Actions:
  - `Future<void> open()`: `selectTab(1)`, tap the `scanSearchEntry`, `pump`, `pumpUntilFound(screen)`, `pump`, `_waitForLoad`, then `settle`.
  - `Future<void> search(String query)`: `enterText(field, query)`, `pump`, `_waitForLoad`.
  - `Future<void> tapRetry()`: tap `retryButton`, `pump`, `_waitForLoad`.
  - `Future<void> scrollTo(FixtureProduct p)`: `tester.scrollUntilVisible(row(p), 200, scrollable: list)`, then `settle`.
  - `Future<void> openRow(FixtureProduct p)`: tap the row, `pump`, `pumpUntilFound(ProductDetailsScreen)`, `settle`.
- Private `_waitForLoad(String what)` = `pumpUntil(tester, () => skeleton under screen is absent && (cards or StateViews under screen are present), reason: what)`. This is the Review Focus #1 guard.
- Status assertions:
  - `Text rowStatusLabel(FixtureProduct p)`: the single `Text` under `row(p)` whose `data` is in `_anyPillLabel`.
  - `Color statusToken(AllergenStatus s)`: from `tester.element(screen).colors`; safe → `safeText`, caution → `cautionText`, avoid → `avoid`.
  - `void expectRowStatus(FixtureProduct p, AllergenStatus s)`: the label colour equals `statusToken(s)`; for safe/caution the label data also equals `pillLabels[s]`. Avoid's label copy is asserted only by SRC-01 (row copy), so a known label divergence cannot hide a wrong status.
  - `void expectRowText(FixtureProduct p, String s)`: exactly one `find.text(s)` under `row(p)`.

**`enum ChipStyle { display, detected, caution }`** (glossary `#allergen-chip` Variants A/B/D, each with a one-line doc).

**`final class ProductDetailsPage`** — `ProductDetailsPage(WidgetTester tester)`
- Constants: `checkedHeading`, `detectedHeading`, `safeAdjacent`, `cautionAdjacent`, `avoidBanner`, `copiedToast` (Global Constraints copy).
- Finders and getters:
  - `Finder get screen`;
  - `Finder status(AllergenStatus s)` (by `AppKeys.productStatus(s.name)`);
  - `Finder text(String s)` (under `screen`);
  - `Finder get imagePlaceholder` (`Icons.image_not_supported` under `screen`);
  - `Finder get shareButton` (`find.widgetWithIcon(IconButton, Icons.share)` under `screen`);
  - `Color get avoidRed` and `Color get cautionHighlight`: the tokens from `tester.element(screen).colors`.
- Assertions:
  - `void expectPill(AllergenStatus s)`, for safe/caution only (avoid → `ArgumentError`). Under `status(s)`, the label text (DD-3) has colour fg, and the nearest ancestor `Container` fill is bg. The adjacent text is present with colour fg. Use the Global Constraints table.
  - `void expectAvoidBanner()`: under `status(avoid)`, the `avoidBanner` text has colour `onAvoid`. Its nearest ancestor `Container` fill is `avoid`, and that container's width equals the `screen` width (±1).
  - `void expectChips(String name, ChipStyle style, {required int count})`: `text(name)` finds `count` widgets. Each one's `Text.style.color` is the style's fg, and its nearest ancestor `Container` fill is the style's bg (table).
  - `List<String> highlighted(String ingredients, Color color)`: find the `RichText` under `screen` whose `text.toPlainText() == ingredients`. Walk `text.visitChildren` and return the texts of the `TextSpan`s whose `style.color == color` and `style.fontWeight == FontWeight.w700`.
- Actions:
  - `Future<void> expandIngredients()`: `ensureVisible` on the first `ListTile` under the `ExpansionTile` under `screen`, then `settle`, tap it, `settle`. The tile does not build its children while collapsed.
  - `Future<void> tapShare()`: `ensureVisible(shareButton)`, `settle`, tap, `pump`.
  - `Future<void> tapBack()`: tap the `BackButton` under `screen`, `pump`, `pumpUntilGone(screen)`, `settle`.
- Private `Color? _fill(Finder within)`: the nearest ancestor `Container`'s `color ?? (decoration as BoxDecoration?)?.color`. `find.ancestor` lists the nearest ancestor first.

**`final class ScanPage`** — `ScanPage(E2eApp app)`
- Constants: `recentHeading = 'נסרק לאחרונה'`, `recentEmptyTitle = 'אין סריקות אחרונות'`.
- Finders and getters (all scoped under `SearchScanScreen`):
  - `Finder get screen`;
  - `Finder get recentHeadingText`;
  - `Finder get recentEmpty`;
  - `Finder recentScan(FixtureProduct p)` (the product name text);
  - `Finder get recentBadge` (`StatusBadge`);
  - `AllergenStatus get recentStatus` (`recentBadge`'s `.status`).
- Actions:
  - `Future<void> open()` = `MainShellPage(tester).selectTab(1)`.
  - `Future<void> inject(String barcode)`: `app.services.barcodeInjector.inject(barcode)`, then `pump`. It does not wait for a result.
  - `Future<void> waitForRecentScan(FixtureProduct p)`: `pumpUntilFound(recentScan(p))`, `ensureVisible`, `settle`.

- [ ] **Step 1: Write the three files** per the Interfaces. Each class gets a doc comment naming its spec file(s), same style as `product_flow_page.dart`. Relative imports only within `integration_test/` (`../fixtures/e2e_fixtures.dart`, `../harness/…`, `main_shell_page.dart`).
- [ ] **Step 2: Analyze.** `env -C <wt>/app flutter analyze`. Expected: `No issues found!` (fix every info/warning, including `prefer_const_constructors` and unused imports).
- [ ] **Step 3: Run the layout guard.** `env -C <wt>/app flutter test test/e2e_fixtures/integration_test_layout_test.dart`. Expected: `All tests passed!`
- [ ] **Step 4: Commit.**
  1. `git -C <wt> add app/integration_test/support/pages/search_page.dart app/integration_test/support/pages/product_details_page.dart app/integration_test/support/pages/scan_page.dart`
  2. `git -C <wt> commit -m "test(e2e): search, product-details and scan page objects (#433)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

---

### Task 4: `suite_b_test.dart` — all cases

**Files:**
- Create: `app/integration_test/suite_b_test.dart`

**Interfaces:**
- Consumes: everything from Tasks 1–3, plus from master:
  - `E2eApp.launch(tester, persona:)` → `E2eApp` (`.services.clock` is a `ManualClock`);
  - `E2eBackend.ensureInitialized`, `E2eBackend.network.goDown()/comeBack()`;
  - `takeShot(tester, E2eShot)`, `pressSystemBack(tester)`;
  - `ProductFlowPage(app).openByBarcode(String)`, `MainShellPage(tester).selectedTab`;
  - `E2ePersona.{peanutMilk, peanutMilkShowAll, safeOnly, noAllergens}`, `persona.expectedStatus(p).appStatus`;
  - `SearchCache.staleThreshold` (`package:app/services/search_cache.dart`), `kIsWeb` (`package:flutter/foundation.dart` show `kIsWeb`).

**File shape:**
- A header comment in the style of `suite_a_test.dart`:
  1. the cases;
  2. the status rule under test (contains → Avoid; else may_contain → Caution; else Safe; the default filter hides Avoid);
  3. reset policy (runner resets + seeds once per suite; Suite B never writes to the database; each case resets local state through `E2eApp.launch`);
  4. run command `scripts/e2e/run.sh web suite_b_test.dart` (see `docs/testing/e2e-suites.md`);
  5. cases are independent.
- `const _peanut = E2eAllergens.peanuts;` and `const _milk = E2eAllergens.dairy;`.
- `main()`: `IntegrationTestWidgetsFlutterBinding.ensureInitialized(); setUpAll(E2eBackend.ensureInitialized);` and five `group`s: `Search`, `Product details`, `Search cache`, `Scan`, `Details actions`.
- Every test name starts with its case id. A split part repeats the id (as Suite A does).

**Top-level helpers** (bottom of the file):
- `Future<ProductDetailsPage> _openDetails(WidgetTester tester, E2ePersona persona, FixtureProduct p)`:
  1. launch `persona`;
  2. `SearchPage.open()`, then `search(p.nameHe)`;
  3. `expectRowStatus(p, persona.expectedStatus(p).appStatus)`;
  4. `openRow(p)`;
  5. expect `details.text(p.nameHe)` findsOneWidget;
  6. return the page.
- `Future<void> _expectFilter(WidgetTester tester, E2ePersona persona, {required Set<FixtureProduct> shown, required Set<AllergenStatus> allowed, required E2eShot shot})`:
  1. launch, `open`, `search(SuiteBQueries.statusMix)`;
  2. for each `SuiteBQueries.statusMixFixtures` entry, its row is found exactly when it is in `shown`. Listed rows also pass `expectRowStatus(p, persona.expectedStatus(p).appStatus)`;
  3. `listedStatuses` is not empty, and each one is in `allowed` (this covers the base-seed row);
  4. `takeShot(shot)`.
- `void _expectRowKeepsName(WidgetTester tester, SearchPage search, FixtureProduct p)`: exactly one `find.text(p.nameHe)` under the row. Its rect's left/right/bottom lie inside the row's rect (±0.5).

**Cases** (persona → steps → assertions → shots). "Status assertions" always means the details `status(s)` finder findsOneWidget and the other two findNothing.

`Search` group:
- **SRC-01** `peanutMilkShowAll`.
  1. `open`; `search(E2eSearch.seriesPrefix)`; the row of `searchSeries.first` is present; shot `src01Results`.
  2. For each `p` in `E2eProducts.searchSeries`, in order: `scrollTo(p)`, then `expectRowStatus(p, persona.expectedStatus(p).appStatus)`.
  3. `scrollOffset > 0`; shot `src01Scrolled`.
- **SRC-01 (row copy)** `peanutMilkShowAll`, **unskipped at first**.
  1. `search(SuiteBQueries.statusMix)`.
  2. `expectRowText(unselectedOnly, 'בטוח לצריכה')`, `expectRowText(mayContainMilk, 'חשש ל${_milk.nameHe}')`, `expectRowText(containsPeanutMayContainMilk, 'מכיל ${_peanut.nameHe}')`.
  3. `rowStatusLabel(containsPeanutMayContainMilk).data == SearchPage.pillLabels[AllergenStatus.avoid]`.
  4. Shot `src01RowCopy`.
  - Comment: `// active-search-results §4.4/§6.4, glossary #product-row Variant B, DD-3.`
- **SRC-02** `peanutMilkShowAll`, `p = E2eProducts.mixedBidi`. For each `(query, shot)` in `[(SuiteBQueries.latin, src02Latin), (p.nameHe, src02Mixed)]`:
  - `search(query)`; the row is found;
  - `find.text(p.nameHe)` under the row is found exactly once (verbatim, no reordering of the string);
  - `Directionality.of(tester.element(thatText)) == TextDirection.rtl`;
  - `find.text(E2eBrands.englishName.nameHe)` under the row findsOneWidget;
  - `takeException()` is null;
  - shot.
- **SRC-03** `peanutMilk`. `search(E2eSearch.zeroResultQuery)`. Then `text(emptyTitle)`, `text(emptyBody)` and `Icons.search_off` under `screen` each find one widget, and `cards` finds nothing. Shot `src03Empty`.
- **SRC-04**: `_expectFilter(peanutMilk, shown: {unselectedOnly, mayContainMilk}, allowed: {safe, caution}, shot: src04DefaultFilter)`.
- **SRC-05**: `_expectFilter(peanutMilkShowAll, shown: all three, allowed: AllergenStatus.values.toSet(), shot: src05ShowAll)`. Then, with a fresh `SearchPage(tester)`, `{for (s in AllergenStatus.values) statusToken(s)}` has length 3 (green, amber and red are distinct tokens).
- **SRC-06**: `_expectFilter(safeOnly, shown: {unselectedOnly}, allowed: {safe}, shot: src06SafeOnly)`.

`Product details` group (all `peanutMilkShowAll` unless stated):
- **SRC-07** `noAllergens` fixture.
  - Safe status assertions; `expectPill(safe)`.
  - `checkedHeading` present, `detectedHeading` absent.
  - `expectChips(_peanut.nameHe, display, count: 1)`, `expectChips(_milk.nameHe, display, count: 1)`.
  - Shot `src07Safe`.
- **SRC-08** `mayContainMilk`.
  - Caution status assertions; `expectPill(caution)`; `checkedHeading` present.
  - `expectChips(_milk.nameHe, caution, count: 2)` (detected + checked sections); `expectChips(_peanut.nameHe, display, count: 1)`.
  - Shot `src08Caution`.
  - `expandIngredients()`; `highlighted(p.ingredients!, d.cautionHighlight)` equals `[_milk.nameHe]`.
- **SRC-09** `ingredientsHighlight` (`ממרח בוטנים טבעי`, the contains-peanut fixture with ingredients).
  - Avoid status assertions; `expectAvoidBanner()`; `detectedHeading` present.
  - `expectChips(_peanut.nameHe, detected, count: 1)`; `checkedHeading` absent.
  - Shot `src09Avoid`.
  - `expandIngredients()`; `highlighted(p.ingredients!, d.avoidRed)` equals `[_peanut.nameHe]`; shot `src09Ingredients`.
- **SRC-10** `containsPeanutMayContainMilk`.
  - Avoid status assertions (contains wins: caution absent); `expectAvoidBanner()`.
  - `expectChips(_peanut.nameHe, detected, count: 1)`, `expectChips(_milk.nameHe, caution, count: 1)`; `checkedHeading` absent.
  - Shot `src10ContainsWins`.
- **SRC-11** `unselectedOnly`.
  - Safe status assertions; `expectPill(safe)`.
  - `expectChips(E2eAllergens.sesame.nameHe, display, count: 1)`; `checkedHeading` present; peanut and milk `display` with count 1 each.
  - Shot `src11Unselected`.
- **SRC-12** persona `noAllergens`, `everyAllergen`.
  - First `expect(E2ePersona.noAllergens.expectedStatus(p), FixtureStatus.safe)`.
  - Safe status assertions; `expectPill(safe)`.
  - For every `a` in `E2eAllergens.all`: `expectChips(a.nameHe, display, count: 1)`.
  - Shot `src12EveryAllergen`.
- **SRC-13**: launch once, `open`, then three products in sequence. Call `d.tapBack()` between them and use `search()` on the still-open overlay:
  1. `longHebrewName`:
     - `search`, `_expectRowKeepsName`, `takeException()` null, shot `src13LongNameRow`.
     - `openRow`. The details title `Text`'s rendered height > `style.fontSize! * 2` (it wraps; `h3` is 20 pt with line height 28), and its width ≤ the screen width.
     - `takeException()` null; shot `src13LongName`.
  2. `noBrand`:
     - `search`; no `E2eBrands.all` name is under the row.
     - `openRow`; no brand name in the details either.
     - `takeException()` null; shot `src13NoBrand`.
  3. `noImage`:
     - `expect(noImage.imageUrl, isNull)`; `search`; `openRow`.
     - `imagePlaceholder` findsOneWidget; `takeException()` null; shot `src13NoImage`.
- **SRC-13 (row placeholder)** `noImage`, **unskipped at first**. `search(p.nameHe)`; `find.byIcon(Icons.fastfood)` under the row findsOneWidget (glossary `#product-row`); shot `src13RowPlaceholder`.

`Search cache` group (persona `peanutMilk`, `p = E2eProducts.noAllergens`). Shared warm-up:
1. `open`, `search(p.nameHe)`, the row is found;
2. `pressSystemBack(tester)`; `screen` is gone;
3. `E2eBackend.network.goDown(); addTearDown(E2eBackend.network.comeBack);`
4. `open` again; `text(errorTitle)` findsOneWidget. This proves the backend is down.

Then:
- **SRC-14**: `search(p.nameHe)` again (the clock has not moved, so the entry is within the TTL). The row is found, `errorTitle` is absent, `expectRowStatus(p, safe)` holds, `takeException()` is null; shot `src14Cached`.
- **SRC-15**:
  1. Keep `final app = await E2eApp.launch(...)`. Before step 4 of the warm-up, call `app.services.clock.advance(SearchCache.staleThreshold + const Duration(minutes: 1))`.
  2. `search(p.nameHe)`: the row is absent, `errorTitle` and `retryButton` are each found once, `takeException()` is null; shot `src15Error`.
  3. `E2eBackend.network.comeBack()`; `tapRetry()`; the row is found, `errorTitle` is absent; shot `src15Recovered`.

`Scan` group (persona `peanutMilk`, `p = E2eProducts.containsPeanut`, `expect(p.barcode, E2eBarcodes.known)`):
- **SCN-01**:
  1. `ScanPage.open()`; `recentHeadingText` and `recentEmpty` are each found once.
  2. `ProductFlowPage(app).openByBarcode(E2eBarcodes.known)`; `details.text(p.nameHe)` findsOneWidget.
  3. `details.tapBack()`; `waitForRecentScan(p)`; `recentEmpty` findsNothing; shot `scn01Recent`.
- **SCN-01 (status)**: `skip: true` with `// Skipped: spec divergence, see #495.`
  1. Open by barcode; Avoid status assertions + `expectAvoidBanner()`; shot `scn01DetailsAvoid`.
  2. Back; `waitForRecentScan(p)`; `scan.recentStatus == AllergenStatus.avoid`; shot `scn01RecentAvoid`.
- **SCN-02**:
  1. `ScanPage.open()`; `inject(E2eBarcodes.unknown)`; `pumpUntilFound(tester, find.byType(SnackBar))`.
  2. Comment: `// search-scan.md defines no not-found state or add-product hand-off: behaviour only.`
  3. `ProductDetailsPage(tester).screen` findsNothing; `MainShellPage(tester).selectedTab == 1`; `recentEmpty` findsOneWidget; `takeException()` null; shot `scn02NotFound`.
- **SCN-03**: `skip: true`. Comment above it: `// Skipped: integration_test cannot drive native permission dialogs (docs/testing/e2e-framework-decision.md), and E2EAppServices disables the camera (#430), so the denied state is unreachable. Covered by test/widgets/screens/search_scan_screen_test.dart.` Body: launch, `ScanPage.open()`, `find.widgetWithText(OutlinedButton, 'נסה שוב')` findsOneWidget, shot `scn03Denied`.

`Details actions` group:
- **DET-01 (Android)**: `skip: kIsWeb`, persona `peanutMilk`, `p = noAllergens`.
  1. `final shares = recordNativeShare(tester);` after launch; `open`, `search`, `openRow`; `tapShare()`.
  2. `pumpUntil(tester, () => shares.isNotEmpty, reason: 'native share request')`.
  3. `shares.single.method == 'share'`; its `arguments['text']` contains `p.nameHe` and `p.barcode` (spec: Hebrew name + barcode).
  4. `settle`; `find.text(ProductDetailsPage.copiedToast)` findsNothing; shot `det01Native`.
- **DET-01 (web)**: `skip: !kIsWeb`, same setup without the recorder.
  1. `tapShare()`; `pumpUntilFound(tester, find.text(ProductDetailsPage.copiedToast))`.
  2. `takeException()` null; shot `det01Clipboard`.
  3. Do not read the clipboard (headless Chrome permission prompt).
- **DET-02** `peanutMilk`, `target = E2eProducts.searchSeries[7]`.
  1. `open`, `search(E2eSearch.seriesPrefix)`, `scrollTo(target)`; `final offset = search.scrollOffset`; expect `offset > 0`.
  2. `openRow(target)`, then `ProductDetailsPage(tester).tapBack()`.
  3. `screen` findsOneWidget; `search.query == E2eSearch.seriesPrefix`; `scrollOffset` equals `offset` (`moreOrLessEquals`, epsilon 1); `search.row(target).hitTestable()` findsOneWidget.
  4. Shot `det02Back`.

- [ ] **Step 1: Write `app/integration_test/suite_b_test.dart`** as specified above.
- [ ] **Step 2: Analyze.** `env -C <wt>/app flutter analyze`. Expected: `No issues found!` Remove any import the analyzer reports as unused or unnecessary.
- [ ] **Step 3: Host tests.** `env -C <wt>/app flutter test --exclude-tags golden`. Expected: `All tests passed!` (the layout guard now also scans `suite_b_test.dart`).
- [ ] **Step 4: Commit.**
  1. `git -C <wt> add app/integration_test/suite_b_test.dart`
  2. `git -C <wt> commit -m "test(e2e): Suite B search, scan and allergen status cases (#433)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

---

### Task 5: Scratch stack

- [ ] **Step 1: Check ports.** `ss -ltn`. Confirm that nothing listens on 57320–57329. Pick a free chromedriver port `<cd>` (e.g. 4533). Confirm that 54321 is listening (the shared stack; leave it alone).
- [ ] **Step 2:** `mkdir -p <scratch>/stack`
- [ ] **Step 3:** `cp -r <wt>/supabase <scratch>/stack/supabase`
- [ ] **Step 4:** `sed -i -E -e 's/^project_id = "allergy-detector"/project_id = "allergy-detector-i433"/' -e 's/^(port|shadow_port) = 54([0-9]{3})$/\1 = 57\2/' <scratch>/stack/supabase/config.toml`
- [ ] **Step 5:** `grep -nE '^(project_id|port|shadow_port) =' <scratch>/stack/supabase/config.toml`. Expected: `allergy-detector-i433` and only `57xxx` ports.

### Task 6: Live web runs (3 consecutive), divergence triage, docs

Time-box: 120 minutes for runs and triage. Run every command on its own, from `<wt>`.

- [ ] **Step 1: Run 1.** Run it in the background and wait for the completion notification; do not poll.
  `SUPABASE_WORKDIR=<scratch>/stack E2E_ENV_FILE=<scratch>/stack/e2e.env.json E2E_ARTIFACTS_ROOT=<scratch>/artifacts E2E_CHROMEDRIVER_PORT=<cd> scripts/e2e/run.sh web --keep suite_b_test.dart`
  - Read `<scratch>/artifacts/<ts>/summary.txt` and `web/suite_b_test/flutter_drive.log`.
  - Open two or three PNGs from `web/suite_b_test/screenshots/` with Read. Check the Hebrew RTL rendering, especially the `SRC-02` bidi names and the `SRC-09` red banner.
- [ ] **Step 2: Triage.**
  - Fix flaky waits and finder bugs in the pages or the tests. Never add sleeps.
  - Rerun. An app-vs-spec failure that repeats on the same assertion goes through the **divergence protocol**. Expected candidates: SRC-01 (row copy), SRC-13 (row placeholder), DET-01 (web).
  - Commit each fix separately (`fix(e2e): …` / `test(e2e): skip <CASE> pending #<n>`).
- [ ] **Step 3: Runs 2–4.** Repeat the Step 1 command until **3 consecutive** runs show `PASS web suite_b_test`. Skips are allowed. Each run resets and reseeds the scratch stack. Record for the PR, per run: timestamp folder, pass/skip counts, wall time.
- [ ] **Step 4: `<row-bug>` template** (only if confirmed). Title: `[e2e] active-search-results: result rows miss the product-row context text, DD-3 Avoid label and placeholder (SRC-01, SRC-13)`. Body sections:
  - **Found by**: #433 SRC-01 (row copy) / SRC-13 (row placeholder), web.
  - **Spec**:
    - `active-search-results.md` §4.4, §6.4: the detail text `בטוח לצריכה` / `מכיל <allergen>` / `חשש ל<allergen>` as a separate element;
    - `_components-glossary.md#product-row` Variant B: the contextual text sits below the pill; placeholder `Icons.fastfood` on `#E5E7EB`;
    - DD-3: fixed pill label `להימנע`.
  - **Actual**: `ProductCard` (`app/lib/widgets/product_card.dart`) shows only the badge `בטוח`/`זהירות`/`הימנע` with no context text, and its no-image thumbnail is `Icons.shopping_basket`. Paste the failing expectation lines.
  - **Repro**: persona `peanutMilkShowAll`; search `שו` (halva Safe, oat cookies Caution, chocolate-peanut Avoid) and `קרקר מלוח`.
  - **Relation**: #471 covers AS1–AS5, not the rows (AS7).
  - **Out of scope for #433**: tests only; un-skip both cases when fixed.
- [ ] **Step 5: Update `docs/testing/e2e-suites.md`.** Only add things; do not reword Suite A text:
  1. §1 Layout code block:
     - add `suite_b_test.dart` under `suite_a_test.dart`;
     - under `pages/`, add `search_page.dart`, `product_details_page.dart`, `scan_page.dart`, each with a one-line role;
     - add a `suite_b/` folder with `suite_b_shots.dart` and `suite_b_queries.dart`.
  2. §3 Harness API table: one new row, `e2e_share.dart` | `recordNativeShare(tester)`, `kSharePlusChannel` | records share_plus `share` requests on Android and answers success; removed by `addTearDown`.
  3. §5 Seams table: four new rows (do not edit existing rows), each with its justification from Decisions:
     - `E2eBackend.network` → SRC-14, SRC-15;
     - `E2EAppServices.clock` (`ManualClock.advance`) → SRC-15;
     - `recordNativeShare` → DET-01 (Android);
     - `E2EAppServices.barcodeInjector` → SCN-01, SCN-02.
  4. §6: append "Suite B (#433) uses the same interim helper (`SuiteBShots`). #497's migration covers it too."
  5. §7: after the web command block, add "Suite B: the same commands with `suite_b_test.dart`."
  6. New `## 9. Suite B cases` table (ID | Persona | Asserted (spec) | Status). One row per test, including the split parts. Status is `run`, `skipped → #495`, `skipped → #<row-bug>` (if filed) or `skipped (native dialog; see e2e-framework-decision.md)`. Below the table, one line: "SCN-02: `search-scan.md` defines no not-found state, so the case asserts behaviour only."
  - Use only `<repo>`/`<scratch>` placeholders.
- [ ] **Step 6: Commit the docs.**
  1. `git -C <wt> add docs/testing/e2e-suites.md`
  2. `git -C <wt> commit -m "docs(e2e): Suite B layout, seams and case table (#433)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`
- [ ] **Step 7: Leave the stack up** if Task 7 will run. Otherwise tear it down:
  1. `supabase --workdir <scratch>/stack stop --no-backup`
  2. `rm -rf <scratch>/stack`
  3. `ss -ltn`: no `57xxx` listeners remain, and 54321 is still listening.

### Task 7: Android on an emulator this task boots itself (best-effort, time-boxed 45 min)

If any step fails, tear down what this task started, and state in the PR exactly what was not run and why. **Never pass `-s` with a serial this task did not boot.**

- [ ] **Step 1: Pick a port.** `adb devices`. Note the pre-existing serials (e.g. `emulator-5554`) and never use them. Use console port 5592, or the next free even port.
- [ ] **Step 2:** `mkdir -p <scratch>/avd`
- [ ] **Step 3:** `ANDROID_AVD_HOME=<scratch>/avd ${ANDROID_HOME:-$HOME/Android/Sdk}/cmdline-tools/latest/bin/avdmanager create avd -n e2e433 -k "system-images;android-37.0;google_apis;x86_64" -d pixel_6 < /dev/null`
- [ ] **Step 4: Boot** (in the background): `ANDROID_AVD_HOME=<scratch>/avd ${ANDROID_HOME:-$HOME/Android/Sdk}/emulator/emulator -avd e2e433 -port 5592 -read-only -no-window -no-audio -no-boot-anim -no-snapshot -gpu swiftshader_indirect`
  1. `adb -s emulator-5592 wait-for-device`
  2. Poll `adb -s emulator-5592 shell getprop sys.boot_completed`, one call at a time, until it prints `1`. Give up after 5 minutes.
- [ ] **Step 5: Backend.**
  1. If the stack is gone, redo Task 5.
  2. `SUPABASE_WORKDIR=<scratch>/stack E2E_ENV_FILE=<scratch>/stack/e2e.env.json scripts/e2e/supabase-up.sh`
  3. `SUPABASE_WORKDIR=<scratch>/stack dart scripts/seed-e2e.dart`
  4. `adb -s emulator-5592 reverse tcp:57321 tcp:57321`
- [ ] **Step 6: Run the suite 3 times** (in the background, from `<wt>/app`; reseed between runs with the Step 5.3 command):
  `E2E_SCREENSHOT_DIR=<scratch>/android/run<N> flutter drive --driver=test_driver/integration_test.dart --target=integration_test/suite_b_test.dart -d emulator-5592 --dart-define-from-file=<scratch>/stack/e2e.env.json --dart-define=E2E=true`
  Expected: `All tests passed.` (skips allowed). DET-01 (Android) runs here and DET-01 (web) is skipped. Triage as in Task 6 Step 2.
- [ ] **Step 7: Teardown** (always):
  1. `adb -s emulator-5592 reverse --remove tcp:57321`
  2. `adb -s emulator-5592 emu kill`
  3. `rm -rf <scratch>/avd`
  4. `supabase --workdir <scratch>/stack stop --no-backup`
  5. `rm -rf <scratch>/stack`
  6. `adb devices`: the pre-existing serials are still there.
  7. `ss -ltn`: 54321 is still listening, and no `57xxx` listeners remain.

### Task 8: Final verification, drift check, PR, issue hygiene, cleanup

- [ ] **Step 1: Verify** (from `<wt>/app`, one call each):
  1. `flutter pub get`. Expected: `Got dependencies!`
  2. `flutter analyze`. Expected: `No issues found!`
  3. `flutter test --exclude-tags golden`. Expected: `All tests passed!` (note the counts).
- [ ] **Step 2: Path hygiene.**
  1. `git -C <wt> grep -n --untracked -e "/hom[e]/" -- docs`. It must print nothing.
  2. Run the same with `-- app scripts`.
- [ ] **Step 3: Drift check.**
  1. `git -C <wt> fetch origin`
  2. `git -C <wt> log origin/master..HEAD --oneline`. Only this branch's commits (the plan commit + Tasks 1–6 + fixes). Any foreign commit → STOPPED, after releasing the claim.
  3. If `origin/master` moved: `git -C <wt> rebase origin/master`, then redo Step 1.
- [ ] **Step 4: Push.** `git -C <wt> push -u origin agent/issue-433-e2e-suite-b`
- [ ] **Step 5: PR.** Write `<scratch>/pr-body.md`:
  - `Closes #433`.
  - **Summary**: the case list; new pages/harness/manifest files; that no app code and no shared page objects changed.
  - **Seams and justifications**: SRC-14/15 backend switch + `ManualClock`, DET-01 Android share recorder, SCN barcode injector.
  - **Not driven**: the native share sheet UI, the native camera-permission dialog (SCN-03), the real Docker stop. SCN-02 spec silence.
  - **Skipped cases with links**: #495 (SCN-01 status), SCN-03 reason, plus any bugs filed.
  - **Spec tracker**: "No `index.md` row affected: tests only."
  - **Verification**:
    - the pub get / analyze / test lines;
    - web: 3 runs (timestamps, pass/skip counts, viewport 412×915);
    - Android: the 3 runs or "not run: <reason>".
  - **Overlaps / conflict risk**: from Risks below.
  - The last line is exactly `🤖 Generated with [Claude Code](https://claude.com/claude-code)`.

  Then run: `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-433-e2e-suite-b --title "[e2e] Suite B: search, scan & allergen status computation (#433)" --body-file <scratch>/pr-body.md`. Do not wait for CI.
- [ ] **Step 6: Issue hygiene** (one command each; bodies in files):
  1. `<scratch>/c497.md`: "Suite B (#433, PR <url>) also uses the interim `takeShot`/`E2eShot`: migrate `SuiteBShots` (`app/integration_test/support/suite_b/suite_b_shots.dart`) and its host test `app/test/e2e_fixtures/suite_b_manifest_test.dart` together with Suite A." Then `gh issue comment 497 --repo Maortz/allergy-detector --body-file <scratch>/c497.md`
  2. `<scratch>/c495.md`: "Suite B (#433, PR <url>) skips `SCN-01 (status)` in `app/integration_test/suite_b_test.dart` for this bug; un-skip it with the fix." Then `gh issue comment 495 --repo Maortz/allergy-detector --body-file <scratch>/c495.md`
  3. `<scratch>/c433.md`: PR link, one-line summary, skipped cases with links. Then `gh issue comment 433 --repo Maortz/allergy-detector --body-file <scratch>/c433.md`
  4. `gh issue edit 433 --repo Maortz/allergy-detector --remove-label agent-in-progress`
- [ ] **Step 7: Cleanup.**
  1. Confirm the scratch stack and AVD are gone (`ss -ltn`, `adb devices`).
  2. `git -C <repo> worktree remove <repo>/.claude/worktrees/issue-433`
  3. `git -C <repo> status --short`. The main copy is still on master, with no new changes from this task.

---

## Risks and conflict notes

- **PR #491 (#439, open).**
  - It adds `support/checkpoint.dart`, `support/e2e_checkpoints.dart` and `app/test/e2e_fixtures/{checkpoint_helper_test,e2e_checkpoints_test}.dart`, and edits `test_driver/integration_test.dart`, `scripts/e2e/run.sh` and `docs/testing/e2e-runner.md`.
  - No same-name files with this branch, so there is no textual conflict.
  - Two screenshot helpers coexist until #497 migrates both suites (Task 8 comments there).
- **PR #492 (#440).** Its CI workflow runs `integration_test/*_test.dart`, so `suite_b_test.dart` joins automatically (non-blocking). It edits `app/pubspec.yaml`; this plan does not touch pubspec (share_plus is already a direct dependency; the recorder mocks the channel by name).
- **PR #493 (#489)** and **PR #396.** No overlapping files.
- **Sibling suites #434/#435 (not yet PRs).** They will likely edit the same tables of `docs/testing/e2e-suites.md` (§1 layout, §3 harness, §5 seams). Expect a small rebase conflict for whichever merges second. Both sides only add rows, so resolve by keeping both. This branch leaves `product_flow_page.dart`, `main_shell_page.dart`, `integration_test_layout_test.dart` and the fixture manifest untouched.
- **#495 fix lands.** SCN-01 (status) would pass. #495 is told to un-skip it.
- **Flake sources.**
  - Web clipboard/share in headless Chrome (DET-01 web): divergence protocol, never a sleep.
  - Network latency: `kE2eTimeout` is 45 s. Raise it before adding any other wait.
  - `settle()` throws if a skeleton shimmer is still on screen. `SearchPage` always waits for the skeleton to go first.
