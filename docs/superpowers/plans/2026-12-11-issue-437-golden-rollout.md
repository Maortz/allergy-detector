# Issue #437: Golden Coverage Rollout Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Extend the #436 golden-image suite from the 4 pilot screens to every implemented screen listed in #437, including their reachable non-happy states, with each baseline reviewed against its spec and every visible divergence filed as a `bug` issue.

**Architecture:** Test-only change. The #436 harness (`app/test/goldens/support/golden_harness.dart`) gains a declarative `GoldenCase`/`goldenCases` runner, a no-settle pump path for loading states (perpetual shimmer/spinner animations) and a phone-only variant list. Shared fakes (offline `ProductService`/`BrandService`, failing photo upload) and hosts (real `MainContainer` for tab roots and drawers) live in new `support/` files. One `*_golden_test.dart` per screen (or tightly related group). No production code changes: every state is reachable through existing constructor parameters, `@visibleForTesting` seams and `AdminBrandsScreen.testable`.

**Tech Stack:** Flutter 3.47.7 (Linux x64), `flutter_test` `matchesGoldenFile`, `shared_preferences` mock store, `package_info_plus` mock, `mobile_scanner` exception types.

**Spec:** GitHub issue #437 (`gh issue view 437 --repo Maortz/allergy-detector`), parent epic #425. Inputs: `docs/testing/goldens.md` (#436 decisions), `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` (screen tracker, Screen IDs), the per-screen spec files in that folder, `_dialogs.md`, `_components-glossary.md`, `_design-decisions.md` (DD-1..DD-19).

## Starting point

The worktree and the branch `agent/issue-437-golden-rollout` already exist (created from `origin/master` 2a08acb) and this plan is committed on it. **Start execution at Task 1.** Do not create branches and do not check out `master`.

## Placeholders used in commands

- `<repo>` = absolute path of the worktree on branch `agent/issue-437-golden-rollout` (given in your dispatch prompt).
- `flutter` = the pinned Flutter 3.47.7 binary (use the absolute path from your dispatch prompt).
- `<scratch>` = your scratchpad directory.

## Global Constraints

- ONE shell command per Bash tool call. No `&&`, `;` or `|` chaining of separate commands (a single `| tail`/`| grep`/`| jq` filter on one command's output is OK). Use `git -C <repo>` and `env -C <repo>/app flutter ...`. Never `cd`.
- Never merge PRs, never force-push, never rebase, never `git checkout master`. Never touch the main checkout or other worktrees.
- Never `pumpAndSettle` in `app/test/search_scan_screen_test.dart` or `app/test/widgets/screens/search_scan_screen_test.dart` (this plan does not touch them). Goldens may settle only because `pumpGolden` installs `E2EAppServices` (frozen laser). Every state that shows a shimmer (`SkeletonBox`) or an indeterminate `CircularProgressIndicator` MUST use `settle: false` / `pumpGoldenFrame`, never `pumpAndSettle`.
- RTL only. No LTR variants, no direction axis.
- Goldens are tagged `golden` (`@Tags(<String>['golden'])` + `library;` at the top of every golden file) and are excluded from CI's blocking step. Regenerate only with `flutter test --tags golden --update-goldens` (optionally narrowed to files), only on Linux with Flutter 3.47.7 (`flutter --version` first).
- No network images: fixtures never set `imageUrl`; `ReviewQueueItem.imageUrl` is `''`. No emoji in fixture strings.
- Never update an existing (pilot) PNG unless the task says so and explains why.
- Each golden test file starts with a doc comment naming the spec file(s) and the Stitch Screen ID(s) it represents (values given per task).
- Matrix rule (record in `docs/testing/goldens.md`): each screen's **primary** state renders the full `GoldenVariant.matrix` (light/dark × phone/wide); every **secondary** state (loading, empty, error, validation, admin/denied, sub-states) renders `GoldenVariant.phoneThemes` (light phone + dark phone). Dialogs and drawers are their own "screens", so their open state is primary.
- Analyzer: CI runs `flutter analyze --no-fatal-infos` over the whole `app/` package; the baseline is `No issues found!`. Keep it at zero issues, infos included.
- No absolute home-directory paths or personal email addresses in any committed file, commit message, PR body or issue comment. Use `<repo>`.
- Commit footer (last `-m`): `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`. PR body ends with `🤖 Generated with [Claude Code](https://claude.com/claude-code)`.
- New issues: labels `bug` and `area:bug` (both exist). NEVER `agent-ready`. Body references `#425`.

## Review Focus

1. **Perpetual animations in loading states** (shimmer `SkeletonBox`, spinners): `pumpAndSettle` would time out. Every loading case below is declared `settle: false` (or ends in `pumpGoldenFrame`); Task 10's 5-run check proves the fixed frame is stable.
2. **Blinking text cursor** after `enterText`: captured at an arbitrary blink phase. Every arrange that types calls `FocusManager.instance.primaryFocus?.unfocus()` before `settleGolden` (wizard validation, wizard submit, D-1, active-search no-results).
3. **Scroll position after `ensureVisible`** (it aligns the target to the viewport top): validation/error goldens end with `ensureVisible` on the error text so the error is in frame; the reviewer checks the error is visible in the PNG.
4. **Stale baselines from concurrent master merges** (the exact cause of Task 1): Task 10 re-runs the drift check and regenerates only in a separate, explained commit.
5. **Harness change altering pilot pixels**: `pumpGolden`'s default (`settle: true`) path must stay byte-identical; Task 2 runs the pilot suite unchanged and checks `git status` shows no modified pilot PNG.

## Pre-existing failure: diagnosis (input to Task 1)

On untouched `origin/master` 2a08acb, `flutter test --tags golden` fails 12 of 31: all 8 `onboarding__*` (173–174 px, 0.02–0.05 %) and all 4 `home__populated__*` (217 px, 0.03–0.07 %). The counts are identical across repeated runs, so this is **not** nondeterminism. Cause: stale baselines. PR #451 (#436) last regenerated goldens in 8dab0cd and last merged master in 56a0a24 (master at #462). #461 (#454, text-scale reflow, 0e9f471) landed on master at 16:39 and #451 was squash-merged at 16:57 without another master merge, so master got #454's layout changes with pre-#454 baselines. #454 wrapped Home's "הפרופיל שלך פעיל" banner text in `Flexible` and reflowed onboarding's step row ("שלב 1 מתוך 2" / "בחרו אלרגנים (N נבחרו)"); the isolated diffs are confined to exactly those text runs (sub-pixel glyph shift). Fix: regenerate those 12 PNGs in a separate first commit.

Side finding: the onboarding hero (`assets/images/onboarding_hero.jpg`) is a 1×1 placeholder JPEG and renders as a solid black 192 pt band in every onboarding golden; spec `onboarding-allergen-selection.md` §4.4/§7.1 requires a real photograph. Task 1 files it as a divergence.

## Golden inventory (target)

| File | Screen key | States (variants) | New PNGs |
|---|---|---|---|
| `search_scan_golden_test.dart` | `search_scan` | populated (4), recent_empty (2), camera_denied (2) | 8 |
| `active_search_golden_test.dart` | `active_search` | populated (4), loading (2), no_results (2), error (2) | 10 |
| `home_states_golden_test.dart` | `home` | empty_feed (2), loading (2) | 4 |
| `add_product_golden_test.dart` | `add_product` | step1 (4), step1_validation (2), step2 (4), step2_upload_error (2), step3 (4), step3_catalog_error (2), step4 (4), step4_submitting (2), step4_submit_error (2) | 26 |
| `add_product_success_golden_test.dart` | `add_product_success` | default (4) | 4 |
| `community_hub_golden_test.dart` | `community_hub` | populated (4), loading (2), error (2), queue_empty (2) | 10 |
| `community_review_golden_test.dart` (modify) | `community_review` | + empty (2) | 2 |
| `review_next_golden_test.dart` | `review_next` | populated (4), loading (2) | 6 |
| `review_all_clear_golden_test.dart` | `review_all_clear` | default (4) | 4 |
| `settings_golden_test.dart` | `settings` | populated (4), admin (2), loading (2) | 8 |
| `contact_golden_test.dart` | `contact` | form (4), validation_error (2), success (2) | 8 |
| `report_issue_golden_test.dart` | `report_issue` | default (4), submit_error (2) | 6 |
| `report_success_golden_test.dart` | `report_success` | default (4) | 4 |
| `onboarding_step2_golden_test.dart` | `onboarding_step2` | default (4) | 4 |
| `allergen_management_golden_test.dart` | `allergen_management` | populated (4), catalog_error (2) | 6 |
| `nav_drawers_golden_test.dart` | `drawer_user`, `drawer_admin` | open (4) each | 8 |
| `admin_brands_golden_test.dart` | `admin_brands` | populated (4), empty (2), loading (2), load_error (2), denied (2) | 12 |
| `dialogs_golden_test.dart` | `dialog_wizard_exit`, `dialog_logout`, `dialog_brand_delete` | open (4) each | 12 |
| `favorites_golden_test.dart` | `favorites` | list (4), empty (2) | 6 |
| `scan_history_golden_test.dart` | `scan_history` | populated (4), empty (2) | 6 |
| `my_reviews_golden_test.dart` | `my_reviews` | populated (4), loading (2), empty (2), error (2) | 10 |
| `contribution_history_golden_test.dart` | `contribution_history` | populated (4), loading (2), empty (2), error (2) | 10 |
| **Total new** | | | **174** |

After this PR: 28 + 174 = **202 PNGs**; `flutter test --tags golden` reports **205** tests (202 goldens + 3 fixture checks).

States deliberately not covered (unreachable on host or not in the code): live camera viewfinder (no camera in tests; step 1 and the Scan tab render the camera-unavailable placeholder, which is the `add-product step-1 — camera unavailable` Tier-2 art), step-2 thumbnail-filled (needs a real file for `Image.file`), scan-history/favorites loading (SharedPreferences resolves synchronously in tests), settings logged-out (no auth in MVP; V-Art already ⚠ #377).

Screens listed in #437 that are all implemented; nothing is skipped. Implemented screens **not** listed in #437 (Help Center, About, App Preferences, Saved Products, 5 admin placeholder destinations, Help Tips, Scan Instructions, Active Discussion, Weekly Tip, AI Feedback, profile-edit sheet, admin-brand-form sheet, photo-source picker) go to a follow-up issue filed in Task 9.

## Divergence review protocol (used by Tasks 1 and 3–8)

For every screen in the task, after its goldens pass:

1. Open the PNGs with the Read tool: every state's `light__phone`, plus `dark__phone` and `light__wide` of the primary state (open the others if something looks off).
2. Read the spec file named in the test's doc comment (§2 layout, §4 elements, §5 states, §7 deltas). Resolve shared chrome (app bar, bottom nav, wizard chrome, drawer footer, status pills, chips) via `_components-glossary.md` and `_design-decisions.md` (DD-1..DD-19), never from one screen's art. If the Stitch MCP is available, `mcp__stitch__get_screen` with `projectId: "16588854804615693446"` and the Screen ID from the doc comment shows the art; otherwise compare against the spec text only.
3. A **divergence** is a visible difference the spec prescribes against (wrong copy, missing/extra element, wrong token/colour role, broken layout, clipped/overflowing text, black/empty image band). Not divergences: host-only limitations listed above, intentional deltas the spec or a DD already resolves, differences only in the raw art that the spec overrides.
4. For each divergence, search first: `gh issue list --repo Maortz/allergy-detector --state open --search "<screen slug> <keyword>"`. Reuse a matching open issue. Otherwise create one (one issue per distinct divergence; group trivial copy/spacing nits of one screen into one issue):
   `gh issue create --repo Maortz/allergy-detector --title "[visual] <screen>: <divergence>" --label bug --label area:bug --body-file <scratch>/issue-<n>.md`
   Body (write the file with the Write tool first): screen + spec file and section, what the spec prescribes, what the golden shows, the golden file name(s) (`app/test/goldens/images/<name>.png`), "Found by the #437 golden rollout. Part of #425." No absolute paths.
5. Add `// divergence: #NNN <one-line summary>` directly above the affected `GoldenCase(...)` in the test file. Baselines keep **current** behaviour; divergences never block the rollout.
6. Keep a running list `screen | golden | issue | summary` in `<scratch>/divergences.md` for the PR body and Task 9.

---

### Task 1: Regenerate the 12 stale pilot baselines (+ hero divergence)

**Files:**
- Modify (regenerate): `app/test/goldens/images/onboarding__{none_selected,two_selected}__{light,dark}__{phone,wide}.png` (8), `app/test/goldens/images/home__populated__{light,dark}__{phone,wide}.png` (4)
- Modify: `app/test/goldens/onboarding_golden_test.dart` (one `// divergence:` line)

- [ ] **Step 1: Confirm the toolchain**

Run: `env -C <repo>/app flutter --version`
Expected: `Flutter 3.47.7`.

- [ ] **Step 2: Reproduce**

Run: `env -C <repo>/app flutter test --tags golden --reporter expanded 2>&1 | grep -E "Pixel test failed|tests passed|Some tests failed"`
Expected: exactly 12 `Pixel test failed` lines: 8 `onboarding__*` with 173 or 174 px, 4 `home__populated__*` with 217 px; `Some tests failed`.

- [ ] **Step 3: Confirm the diff is #454's reflow only**

Read `<repo>/app/test/goldens/failures/onboarding__none_selected__light__phone_isolatedDiff.png` and `<repo>/app/test/goldens/failures/home__populated__light__phone_isolatedDiff.png`.
Expected: onboarding diff pixels only on the step row (y ≈ 185–195: "שלב 1 מתוך 2" and "בחרו אלרגנים (0 נבחרו)"); home diff pixels only on the "הפרופיל שלך פעיל" banner title row. If anything else differs, STOP and report: the cause is not the one diagnosed above.

- [ ] **Step 4: Delete the failure output**

Run: `rm -r <repo>/app/test/goldens/failures`

- [ ] **Step 5: Regenerate the two pilot files**

Run: `env -C <repo>/app flutter test --update-goldens test/goldens/onboarding_golden_test.dart test/goldens/home_dashboard_golden_test.dart`
Expected: `All tests passed!`

- [ ] **Step 6: Check exactly 12 PNGs changed**

Run: `git -C <repo> status --short`
Expected: exactly the 12 PNGs listed above as ` M`, nothing else.

- [ ] **Step 7: Run the full golden suite**

Run: `env -C <repo>/app flutter test --tags golden`
Expected: `+31: All tests passed!`

- [ ] **Step 8: File the onboarding hero divergence**

Search: `gh issue list --repo Maortz/allergy-detector --state open --search "onboarding hero"`. If no open issue covers it, write `<scratch>/issue-hero.md` (screen `onboarding-allergen-selection`, spec §4.4 and §7.1 require a real food photograph at `assets/images/onboarding_hero.jpg`; the committed asset is a 1×1 grayscale placeholder JPEG, so the 192 pt hero band renders solid black in light and dark (goldens `onboarding__none_selected__light__phone.png`, `onboarding__two_selected__dark__wide.png`); found by the #437 golden rollout; part of #425) and run:
`gh issue create --repo Maortz/allergy-detector --title "[visual] onboarding: hero banner renders as a black band (1x1 placeholder asset)" --label bug --label area:bug --body-file <scratch>/issue-hero.md`

- [ ] **Step 9: Annotate the pilot test**

In `app/test/goldens/onboarding_golden_test.dart`, add above `void main()`'s first `for` loop: `// divergence: #NNN hero band renders black (1x1 placeholder asset).` (NNN from Step 8.) Record it in `<scratch>/divergences.md`.

- [ ] **Step 10: Stage**

Run: `git -C <repo> add app/test/goldens/images app/test/goldens/onboarding_golden_test.dart`

- [ ] **Step 11: Commit**

Run: `git -C <repo> commit -m "test(goldens): regenerate onboarding + home baselines stale since #454 (#437)" -m "On master 2a08acb, 12 pilot goldens failed deterministically (onboarding 173-174 px, home 217 px, identical across runs). #461 (#454 text-scale reflow) merged to master after #451's last master merge (56a0a24) and #451 was squash-merged without regenerating, so its baselines predate #454's Flexible on the Home 'profile active' banner text and the onboarding step-row reflow. The isolated diffs are confined to those two text rows. Regenerated only these 12 PNGs; the other 16 are byte-identical. Also notes the onboarding hero divergence (#NNN)." -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

---

### Task 2: Harness extension, fakes, hosts and fixtures

**Files:**
- Modify: `app/test/goldens/support/golden_harness.dart`
- Create: `app/test/goldens/support/golden_fakes.dart`
- Create: `app/test/goldens/support/golden_hosts.dart`
- Modify: `app/test/goldens/support/golden_fixtures.dart`

**Interfaces (produced; every later task uses exactly these names):**

`golden_harness.dart` additions:
```dart
// On GoldenVariant:
/// Secondary states: light + dark on phone only (matrix rule, #437).
static const List<GoldenVariant> phoneThemes = <GoldenVariant>[
  GoldenVariant(theme: GoldenTheme.light, size: GoldenSize.phone),
  GoldenVariant(theme: GoldenTheme.dark, size: GoldenSize.phone),
];

/// Fixed frame advance for states that never settle (shimmer, spinners).
const Duration goldenFrameStep = Duration(milliseconds: 300);

Future<void> pumpGolden(WidgetTester tester, Widget child,
    {required GoldenVariant variant, bool settle = true});
Future<void> settleGolden(WidgetTester tester);   // pumpAndSettle, precache images, pumpAndSettle
Future<void> pumpGoldenFrame(WidgetTester tester); // pump(), precache images, pump(goldenFrameStep)

@immutable
class GoldenCase {
  const GoldenCase(this.state, this.build,
      {this.variants = GoldenVariant.matrix, this.prepare, this.arrange, this.settle = true});
  final String state;
  final Widget Function() build;
  final List<GoldenVariant> variants;
  final Future<void> Function()? prepare;                 // runs before pumping (seed prefs)
  final Future<void> Function(WidgetTester tester)? arrange; // runs after pumping, must end settled or framed
  final bool settle;                                       // false => pumpGolden uses pumpGoldenFrame
}

/// One goldenTest per case × variant, named '<screen> <state> <theme>__<size>',
/// compared against images/<screen>__<state>__<theme>__<size>.png.
void goldenCases(String screen, List<GoldenCase> cases);
```
`pumpGolden` with `settle: true` must behave exactly as today (pilot PNGs byte-identical). With `settle: false` it does `pumpWidget(...)` then `pumpGoldenFrame(tester)`. Update its doc comment: settling is safe only with the frozen laser; loading states pass `settle: false`. `goldenCases` body: `await c.prepare?.call(); await pumpGolden(tester, c.build(), variant: v, settle: c.settle); await c.arrange?.call(tester); await expectGolden(screen, c.state, v);`.

`golden_fakes.dart`:
```dart
/// Supabase client that is never contacted (all calls are overridden).
SupabaseClient goldenOfflineClient(); // SupabaseClient('http://localhost', 'anon-key', authOptions: const AuthClientOptions(autoRefreshToken: false))

/// A future that never completes: drives loading states.
Future<T> neverCompletes<T>() => Completer<T>().future;

class GoldenProductService extends ProductService {
  GoldenProductService({this.results = const <Product>[], this.searchError,
      this.searchPending = false, this.addError, this.addPending = false})
      : super(goldenOfflineClient());
  final List<Product> results; final Object? searchError; final bool searchPending;
  final Object? addError; final bool addPending;
  // searchProducts(query, {page, limit}): pending -> neverCompletes; error -> Future.error; else results (same list for every query)
  // searchProduct(barcode) -> null
  // addProduct({...exact ProductService.addProduct named params...}): pending -> neverCompletes; error -> Future.error;
  //   else Product(id: 'p-new', nameHe: nameHe, allergens: const [])
  // addBrand(nameHe) -> nameHe
}

class GoldenBrandService extends BrandService {
  GoldenBrandService({this.brands = const <Brand>[], this.fetchError, this.fetchPending = false})
      : super(goldenOfflineClient());
  // fetchBrands(): pending -> neverCompletes; error -> Future.error; else brands
  // updateVerification(id, value) -> completes, no-op
}

/// Photo upload that always fails (step-2 upload-error state).
class FailingPhotoUploadService extends PhotoUploadService {
  const FailingPhotoUploadService();
  @override
  Future<String> upload(String localPath) => Future<String>.error(const SocketException('upload failed'));
}
```

`golden_hosts.dart`:
```dart
/// The real app shell (app bar, drawers, bottom nav) for tab-root goldens.
Widget goldenMainContainer(UserProfile profile); // MainContainer(userProfile: profile, allergens: GoldenFixtures.catalog, onProfileUpdated: (_) {})
/// Switches MainContainer to bottom-nav [index] (0 home, 1 scan, 2 community, 3 favorites) and settles.
Future<void> openMainTab(WidgetTester tester, int index); // tester.state<MainContainerState>(find.byType(MainContainer)).setActiveTab(index); settleGolden
/// Opens the user drawer / admin end-drawer via the app-bar menu button and settles.
Future<void> openMainDrawer(WidgetTester tester); // tap(find.byTooltip('תפריט')); settleGolden
/// Shared setUp for MainContainer hosts: empty prefs + PackageInfo mock (drawer version footer).
Future<void> goldenAppSetUp(); // SharedPreferences.setMockInitialValues({}); GoldenFixtures.mockPackageInfo()
```

`golden_fixtures.dart` additions (all deterministic, relative to `goldenNow` = 2026-01-15 09:00 UTC, no images):
```dart
static const UserProfile adminUser = UserProfile(
  selectedAllergenIds: <String>{'a-gluten', 'a-milk', 'a-peanuts', 'a-tree-nuts', 'a-sesame'},
  hasCompletedOnboarding: true,
  displayName: 'נועה לוי-אברהמי',
  productFilterLevel: ProductFilterLevel.showAll,
  isAdmin: true,
);
static const List<String> brandNames = <String>['תנובה', 'Strauss שטראוס', 'מאפיית השף'];
static final List<Brand> brands = <Brand>[
  Brand(id: 'b-1', name: 'תנובה', isVerified: true, lastUpdated: DateTime.utc(2026, 1, 13, 9)),
  Brand(id: 'b-2', name: 'Strauss שטראוס', isVerified: true),
  Brand(id: 'b-3', name: 'מאפיית השף', isVerified: false),
  Brand(id: 'b-4', name: 'החברה המאוחדת לייצור ושיווק מוצרי מזון טבעיים בע״מ', isVerified: false),
  Brand(id: 'b-5', name: 'Natural Choice', isVerified: true, lastUpdated: DateTime.utc(2026, 1, 15, 7)),
];
static const ReviewQueueItem nextQueueItem = ReviewQueueItem(
  id: 'q-1', name: 'חטיף חלבון Protein Bar בטעם שוקולד', categoryLabel: 'חטיפים',
  description: 'נא לאמת את רשימת האלרגנים מול האריזה', imageUrl: '', alertLabel: 'מכיל בוטנים');
static final List<MyReview> myReviews = <MyReview>[
  MyReview(id: 'mr-1', productName: 'משקה שיבולת שועל Oatly Barista', brandName: 'Oatly',
      note: 'כתוב "עלול להכיל אגוזים" בתחתית האריזה.', status: ContributionStatus.pending,
      submittedAt: DateTime.utc(2026, 1, 15, 7)),
  MyReview(id: 'mr-2', productName: 'יוגורט יווני 5%', brandName: 'תנובה',
      status: ContributionStatus.approved, submittedAt: DateTime.utc(2026, 1, 14, 9)),
  MyReview(id: 'mr-3', productName: 'טחינה גולמית', note: 'הרכיבים לא תואמים לאריזה',
      status: ContributionStatus.rejected, submittedAt: DateTime.utc(2026, 1, 12, 9)),
];
static final List<ProductContribution> contributions = <ProductContribution>[
  ProductContribution(id: 'pc-1', productName: 'גרנולה Crunchy Nuts עם שקדים', brandName: 'Natural Choice',
      status: ContributionStatus.pending, submittedAt: DateTime.utc(2026, 1, 15, 6)),
  ProductContribution(id: 'pc-2', productName: 'חומוס אסלי', brandName: 'צבר',
      status: ContributionStatus.approved, submittedAt: DateTime.utc(2026, 1, 13, 9)),
  ProductContribution(id: 'pc-3', productName: 'עוגיות שוקולד צ׳יפס',
      status: ContributionStatus.rejected, submittedAt: DateTime.utc(2026, 1, 10, 9)),
];
/// Favorites tab list: avoid, caution, safe (newest first).
static Future<void> seedFavorites(DateTime now); // FavoritesService.add for safe (now-2d), caution (now-1d), avoid (now-1h)
static Future<void> mockPackageInfo(); // PackageInfo.setMockInitialValues(appName: 'app', packageName: 'com.example.app', version: '1.0.0', buildNumber: '1', buildSignature: '')
```
Keep the existing fixtures unchanged (pilot PNGs depend on them).

- [ ] **Step 1: Write the harness, fakes, hosts and fixture additions** exactly per the Interfaces block. Use `dart:async` (`Completer`), `dart:io` (`SocketException`), `package:supabase_flutter/supabase_flutter.dart` (`SupabaseClient`, `AuthClientOptions`), `package:shared_preferences/shared_preferences.dart`, `package:package_info_plus/package_info_plus.dart`. `addProduct` must repeat `ProductService.addProduct`'s named parameters exactly (`required String nameHe, String? brandName, String? barcode, String? ingredients, bool isKosher = false, List<String> containAllergenIds = const [], List<String> mayContainAllergenIds = const [], String? imageUrl`).

- [ ] **Step 2: Analyze**

Run: `env -C <repo>/app flutter analyze --no-fatal-infos`
Expected: `No issues found!`

- [ ] **Step 3: Prove the pilots are unchanged**

Run: `env -C <repo>/app flutter test --tags golden`
Expected: `+31: All tests passed!`

Run: `git -C <repo> status --short`
Expected: only the 4 support files; no PNG listed.

- [ ] **Step 4: Stage**

Run: `git -C <repo> add app/test/goldens/support`

- [ ] **Step 5: Commit**

Run: `git -C <repo> commit -m "test(goldens): GoldenCase runner, no-settle frames, fakes and hosts for the rollout (#437)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

---

## Per-screen task pattern (Tasks 3–8)

Every golden file in Tasks 3–8 has this shape (imports omitted; add what the analyzer asks for):

```dart
@Tags(<String>['golden'])
library;

/// <Screen name> — spec `<spec>.md` (§…), Stitch screen `<Screen ID>`
/// (<state>: `<Tier-2 Screen ID>` …). Host: <MainContainer | direct>.
void main() {
  setUp(goldenAppSetUp);
  goldenCases('<screen_key>', <GoldenCase>[ ... ]);
}
```

Each task ends with this cycle, one command per step:

1. `env -C <repo>/app flutter test test/goldens/<file>` → Expected: FAIL, each case reports a missing golden file (proves the cases run and are new).
2. `env -C <repo>/app flutter test --update-goldens test/goldens/<file>` (all files of the task on one command line) → Expected: `All tests passed!`
3. `env -C <repo>/app flutter test test/goldens/<file>` (same files) → Expected: `All tests passed!` (re-render matches).
4. `git -C <repo> status --short app/test/goldens/images` → Expected: only new `??` PNGs, exactly the task's count; no ` M` pilot PNG.
5. Divergence review protocol (above) for every screen of the task; add `// divergence:` lines.
6. `env -C <repo>/app flutter analyze --no-fatal-infos` → `No issues found!`
7. `git -C <repo> add app/test/goldens` then `git -C <repo> commit -m "test(goldens): <screens> (#437)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"` (two separate commands).

If step 2 hangs with `pumpAndSettle timed out`, the case shows a perpetual animation: make it `settle: false` (or end its `arrange` with `pumpGoldenFrame`) and note it; never raise a timeout. If a `prepare` (SharedPreferences seeding) hangs inside the test body, move that seeding into the `setUp` of a `group(...)` that wraps only the seeded `goldenCases` call. `setUp` runs outside the widget test's fake-async body, which is how the pilot home test seeds history.

---

### Task 3: Search & Scan, Active Search results, Home states

**Files:**
- Create: `app/test/goldens/search_scan_golden_test.dart`, `app/test/goldens/active_search_golden_test.dart`, `app/test/goldens/home_states_golden_test.dart`

**Interfaces:** Consumes Task 2 (`goldenCases`, `GoldenCase`, `GoldenVariant.phoneThemes`, `settleGolden`, `goldenMainContainer`, `openMainTab`, `goldenAppSetUp`, `GoldenProductService`, `GoldenFixtures.*`).

`search_scan_golden_test.dart` — doc: spec `search-scan.md` (§5 camera denied, §7.4 recently-scanned empty), Stitch `b075f5753b7948a9bb115786f1b922ed`; denied `a1c46da747004d06bbba53e509eda8f6`; recent-empty `bc36d27a550c4c799e77debf1c80e5d9`. Host: real `MainContainer`, Scan tab (index 1); camera is off on host, so the viewfinder shows the inverse-surface placeholder with the frozen laser.
```dart
goldenCases('search_scan', <GoldenCase>[
  GoldenCase('populated', () => goldenMainContainer(GoldenFixtures.activeUser),
      prepare: () => GoldenFixtures.seedScanHistory(goldenNow),
      arrange: (t) => openMainTab(t, 1)),
  GoldenCase('recent_empty', () => goldenMainContainer(GoldenFixtures.activeUser),
      variants: GoldenVariant.phoneThemes, arrange: (t) => openMainTab(t, 1)),
  GoldenCase('camera_denied', () => goldenMainContainer(GoldenFixtures.activeUser),
      variants: GoldenVariant.phoneThemes,
      prepare: () => GoldenFixtures.seedScanHistory(goldenNow),
      arrange: (t) async {
        await openMainTab(t, 1);
        t.state<SearchScanScreenState>(find.byType(SearchScanScreen)).onScannerError(
            const MobileScannerException(errorCode: MobileScannerErrorCode.permissionDenied));
        await settleGolden(t);
      }),
]);
```

`active_search_golden_test.dart` — doc: spec `active-search-results.md` (§5.1 loading, §5.3 empty, §5.4 error), Stitch `45d081ae18b143ca8e15b12469468d9a`; empty `e504f73fec524b4ba013905f061a5768`; error `70dbaf144e6e42098f63fda967cd4102`; loading `039a3d7b5fb94e3ca509963e9589dd33`. Host: direct `SearchScreenContent`.
```dart
Widget search(GoldenProductService service) => SearchScreenContent(
    userProfile: GoldenFixtures.activeUser, allergens: GoldenFixtures.catalog,
    onProfileUpdated: (_) {}, onAddProductTap: () {}, productService: service);

goldenCases('active_search', <GoldenCase>[
  GoldenCase('populated', () => search(GoldenProductService(results: <Product>[
      GoldenFixtures.avoidProduct, GoldenFixtures.cautionProduct, GoldenFixtures.safeProduct]))),
  GoldenCase('loading', () => search(GoldenProductService(searchPending: true)),
      variants: GoldenVariant.phoneThemes, settle: false),
  GoldenCase('no_results', () => search(GoldenProductService()),
      variants: GoldenVariant.phoneThemes,
      arrange: (t) async {
        await t.enterText(find.byKey(const ValueKey<String>(AppKeys.searchField)), 'קרקר כוסמין');
        FocusManager.instance.primaryFocus?.unfocus();
        await settleGolden(t);
      }),
  GoldenCase('error', () => search(GoldenProductService(
          searchError: const SocketException('Connection refused'))),
      variants: GoldenVariant.phoneThemes),
]);
```
Reviewer check: `no_results` shows "לא נמצאו תוצאות"; `error` shows "אין חיבור לאינטרנט. בדוק את החיבור ונסה שוב.".

`home_states_golden_test.dart` — doc: spec `home-dashboard.md` §5, empty `7ec4966cbb8847bc9d7da908eec05727`, loading `ba2c4baced9c4a3f9bec305480e393ba`. Separate file because the pilot's `setUp` seeds history for every test.
```dart
goldenCases('home', <GoldenCase>[
  GoldenCase('empty_feed', () => goldenMainContainer(GoldenFixtures.activeUser),
      variants: GoldenVariant.phoneThemes),
  GoldenCase('loading', () => Scaffold(body: HomeScreen(
          userProfile: GoldenFixtures.activeUser, allergens: GoldenFixtures.catalog,
          onProfileUpdated: (_) {}, onScanTap: () {}, currentNavIndex: 0,
          onNavIndexChanged: (_) {}, isLoading: true)),
      variants: GoldenVariant.phoneThemes, settle: false),
]);
```

- [ ] **Step 1: Write the three files** as above (doc comments verbatim with the IDs listed).
- [ ] **Steps 2–8: Run the per-screen cycle** for the three files. Expected new PNGs: 8 + 10 + 4 = **22**.

---

### Task 4: Add Product wizard (steps 1–4 + states) and success

**Files:**
- Create: `app/test/goldens/add_product_golden_test.dart`, `app/test/goldens/add_product_success_golden_test.dart`

**Interfaces:** Consumes Task 2. Uses `AddProductWizardState.goToStepForTest(int)`, `selectFrontPhotoForTest(String)`, `containsAllergenIds` (existing `@visibleForTesting` seams) and `AppKeys.wizardName`, `AppKeys.wizardSubmit`, `AppKeys.wizardContainsAllergen(id)`.

`add_product_golden_test.dart` — doc: specs `add-product-step-1-barcode.md` (§7.6 validation, §7.8 camera unavailable), `add-product-step-2-photos.md` (§5 upload error), `add-product-step-3-contains.md` (catalog error), `add-product-step-4-may-contain.md` (§5 submit loading/error); Stitch step 1 `ffdb6626d62944548656cee7494af945` (host renders the camera-unavailable variant `7734213045d84db5b5dc405bb1d6b0b1`), validation `29acef0c7ce74c4c892fa13b4befb8c7`, step 2 `bbda540783f94818b581f4d7dd8f7811`, upload error `b455aadb1abc4f5cbec0f02430ca3899`, step 3 `0161b2a94e354831baac041620b68d6d`, step 4 `723494ade01f454e96e9ae22524ca7cb`, submit loading `853093faac694925980a7d6ca03d3560`, submit error `a525e35fa2ac4c18a79fe876e179453d`. Wizard chrome per DD-5.
```dart
Widget wizard({List<Allergen> allergens = GoldenFixtures.catalog,
        GoldenProductService? service, PhotoUploadService? upload}) =>
    AddProductWizard(allergens: allergens, brands: GoldenFixtures.brandNames,
        productService: service ?? GoldenProductService(),
        photoUploadService: upload, onRetryCatalog: () {});

AddProductWizardState wizardOf(WidgetTester t) =>
    t.state<AddProductWizardState>(find.byType(AddProductWizard));
final Finder nameField = find.byKey(const ValueKey<String>(AppKeys.wizardName));
final Finder submit = find.byKey(const ValueKey<String>(AppKeys.wizardSubmit));

Future<void> goTo(WidgetTester t, int step) async {
  wizardOf(t).goToStepForTest(step);
  await settleGolden(t);
}

/// Step 3 with milk + eggs marked "contains" (first group, on-screen at both sizes).
Future<void> pickContains(WidgetTester t) async {
  await goTo(t, 3);
  await t.tap(find.byKey(ValueKey<String>(AppKeys.wizardContainsAllergen('a-milk'))));
  await t.tap(find.byKey(ValueKey<String>(AppKeys.wizardContainsAllergen('a-eggs'))));
  await settleGolden(t);
  expect(wizardOf(t).containsAllergenIds, <String>{'a-milk', 'a-eggs'});
}

/// Fills the product name on step 1, then submits from step 4.
Future<void> submitFromStep4(WidgetTester t) async {
  await t.enterText(nameField, 'חטיף אורז מלא');
  FocusManager.instance.primaryFocus?.unfocus();
  await goTo(t, 4);
  await t.ensureVisible(submit);
  await t.pump();
  await t.tap(submit);
}

goldenCases('add_product', <GoldenCase>[
  GoldenCase('step1', wizard),
  GoldenCase('step1_validation', wizard, variants: GoldenVariant.phoneThemes,
      arrange: (t) async {
        await t.enterText(nameField, 'x');
        await t.enterText(nameField, '');
        FocusManager.instance.primaryFocus?.unfocus();
        await settleGolden(t);
      }),
  GoldenCase('step2', wizard, arrange: (t) => goTo(t, 2)),
  GoldenCase('step2_upload_error', () => wizard(upload: const FailingPhotoUploadService()),
      variants: GoldenVariant.phoneThemes,
      arrange: (t) async {
        await goTo(t, 2);
        await wizardOf(t).selectFrontPhotoForTest('front.jpg');
        await settleGolden(t);
      }),
  GoldenCase('step3', wizard, arrange: pickContains),
  GoldenCase('step3_catalog_error', () => wizard(allergens: const <Allergen>[]),
      variants: GoldenVariant.phoneThemes, arrange: (t) => goTo(t, 3)),
  GoldenCase('step4', wizard, arrange: (t) async {
    await pickContains(t);
    await goTo(t, 4);
  }),
  GoldenCase('step4_submitting', () => wizard(service: GoldenProductService(addPending: true)),
      variants: GoldenVariant.phoneThemes,
      arrange: (t) async {
        await submitFromStep4(t);
        await pumpGoldenFrame(t); // spinner never settles
      }),
  GoldenCase('step4_submit_error',
      () => wizard(service: GoldenProductService(addError: const SocketException('Connection refused'))),
      variants: GoldenVariant.phoneThemes,
      arrange: (t) async {
        await submitFromStep4(t);
        await settleGolden(t);
        await t.ensureVisible(find.text('אין חיבור לאינטרנט. בדוק את החיבור ונסה שוב.'));
        await settleGolden(t);
      }),
]);
```
Reviewer checks: `step1_validation` shows both "נא למלא שם מוצר" and "נא לבחור מותג"; `step3_catalog_error` shows "טעינת רשימת האלרגנים נכשלה. נסה שוב." with a retry button; `step4` shows milk/eggs locked; `step4_submitting` shows the spinner inside the disabled submit button.

`add_product_success_golden_test.dart` — doc: spec `add-product-success.md`, Stitch `7f85b05267594677827497af62b8de1e`.
```dart
goldenCases('add_product_success', <GoldenCase>[
  GoldenCase('default', () => AddProductSuccessScreen(onReturnToCommunity: () {})),
]);
```

- [ ] **Step 1: Write the two files.**
- [ ] **Steps 2–8: Run the per-screen cycle.** Expected new PNGs: 26 + 4 = **30**.

---

### Task 5: Community Hub, Community Review empty, Review Next, Review All Clear

**Files:**
- Create: `app/test/goldens/community_hub_golden_test.dart`, `app/test/goldens/review_next_golden_test.dart`, `app/test/goldens/review_all_clear_golden_test.dart`
- Modify: `app/test/goldens/community_review_golden_test.dart` (append a `goldenCases` call after the existing loop; do not touch the pilot loop)

**Interfaces:** Consumes Task 2.

`community_hub_golden_test.dart` — doc: spec `community-hub.md` (§5.2 loading, §5.3 error), Stitch `a8c9931205604870a6ecee4456c6e808`; loading `9412dcbd08c34571b1b8c582e477546c`; error `a881dbbdc8834027ad02131e782c120a`. Host: direct in a `Scaffold` (MainContainer cannot inject queue/stats without Supabase; tab chrome is covered by the home/search_scan/favorites goldens).
```dart
Widget hub({bool isLoading = false, bool hasError = false,
        List<PendingReview> queue = GoldenFixtures.reviewQueue, int? verified = 128, int? added = 37}) =>
    Scaffold(body: CommunityScreen(currentNavIndex: 2, onNavIndexChanged: (_) {},
        isLoading: isLoading, hasError: hasError, onRetry: () {},
        pendingReviews: queue, allergens: GoldenFixtures.catalog,
        verifiedCount: verified, addedCount: added,
        onAddProductTap: () {}, onStartReview: () {}));

goldenCases('community_hub', <GoldenCase>[
  GoldenCase('populated', hub),
  GoldenCase('loading', () => hub(isLoading: true, verified: null, added: null),
      variants: GoldenVariant.phoneThemes, settle: false),
  GoldenCase('error', () => hub(hasError: true, verified: null, added: null),
      variants: GoldenVariant.phoneThemes),
  GoldenCase('queue_empty', () => hub(queue: const <PendingReview>[]),
      variants: GoldenVariant.phoneThemes),
]);
```
Reviewer check: `error` shows the "?" stat fallback and the retry banner.

`community_review_golden_test.dart` addition — extend the doc comment with: spec `community-review.md` §7.3, empty queue `76fc099b0447415991d17ff3f4e199a2`; Stitch `521b195cd91443849b0f983487ef5f9c`.
```dart
goldenCases('community_review', <GoldenCase>[
  GoldenCase('empty', () => const CommunityReviewScreen(queue: <PendingReview>[]),
      variants: GoldenVariant.phoneThemes),
]);
```

`review_next_golden_test.dart` — doc: spec `review-next-item.md` (§5.2 loading), Stitch `2d3d5126490f4c5496fc194b35a865a7`; loading `3005fabe856f432a84d011a2ec58779e`.
```dart
Widget next({bool isLoading = false}) => ReviewNextScreen(pointsEarned: 10, newWeeklyRank: 3,
    nextItem: GoldenFixtures.nextQueueItem, isLoading: isLoading,
    onCheckNow: () {}, onSkip: () {}, onGoHome: () {});

goldenCases('review_next', <GoldenCase>[
  GoldenCase('populated', next),
  GoldenCase('loading', () => next(isLoading: true), variants: GoldenVariant.phoneThemes, settle: false),
]);
```

`review_all_clear_golden_test.dart` — doc: spec `review-all-clear.md`, Stitch `3c43a140383248dfa16bbd286c79f4f2`.
```dart
goldenCases('review_all_clear', <GoldenCase>[
  GoldenCase('default', () => ReviewAllClearScreen(totalPointsEarned: 30, productsScanned: 3, onReturnHome: () {})),
]);
```

- [ ] **Step 1: Write / modify the four files.**
- [ ] **Steps 2–8: Run the per-screen cycle.** Expected new PNGs: 10 + 2 + 6 + 4 = **22**. Check that the 4 existing `community_review__queue__*` PNGs are not modified.

---

### Task 6: Settings, Contact, Report Issue, Report Success, Onboarding step 2, Allergen management

**Files:**
- Create: `app/test/goldens/settings_golden_test.dart`, `contact_golden_test.dart`, `report_issue_golden_test.dart`, `report_success_golden_test.dart`, `onboarding_step2_golden_test.dart`, `allergen_management_golden_test.dart` (all under `app/test/goldens/`)

**Interfaces:** Consumes Task 2.

`settings_golden_test.dart` — doc: spec `settings-profile.md` (§5.7 loading), Stitch `3a2bc2f1aac1444886d44def38b72bc4`. Admin row per §4 (TB entry). The appearance section renders because `onThemeModeChanged` is wired, as in production.
```dart
Widget settings(UserProfile profile, {bool isLoading = false}) => SettingsScreen(
    userProfile: profile, allergens: GoldenFixtures.catalog, onProfileUpdated: (_) {},
    currentNavIndex: 0, onNavIndexChanged: (_) {}, onContactTap: () {},
    onAdminBrandsTap: () {}, themeMode: ThemeMode.system, onThemeModeChanged: (_) {},
    isLoading: isLoading);

goldenCases('settings', <GoldenCase>[
  GoldenCase('populated', () => settings(GoldenFixtures.activeUser)),
  GoldenCase('admin', () => settings(GoldenFixtures.adminUser), variants: GoldenVariant.phoneThemes),
  GoldenCase('loading', () => settings(GoldenFixtures.activeUser, isLoading: true),
      variants: GoldenVariant.phoneThemes, settle: false),
]);
```

`contact_golden_test.dart` — doc: spec `contact-us.md` (§5.5 success), Stitch `5a9bc40c2d8a46c7b760d2725cde2cf4`; success `e2e5fe4d593948bf8083412afe865a2c`.
```dart
Future<void> tapSend(WidgetTester t) async {
  await t.ensureVisible(find.text('שלח הודעה'));
  await t.pumpAndSettle();
  await t.tap(find.text('שלח הודעה'));
  await t.pump();
}

goldenCases('contact', <GoldenCase>[
  GoldenCase('form', () => const ContactScreen()),
  GoldenCase('validation_error', () => const ContactScreen(), variants: GoldenVariant.phoneThemes,
      arrange: (t) async {
        await tapSend(t);
        await t.ensureVisible(find.text('נא להזין שם'));
        await settleGolden(t);
      }),
  GoldenCase('success', () => const ContactScreen(), variants: GoldenVariant.phoneThemes,
      arrange: (t) async {
        final fields = find.byType(TextFormField);
        await t.enterText(fields.at(0), 'אביגיל בן-דוד כהן');
        await t.enterText(fields.at(1), 'avigail@example.com');
        await t.enterText(fields.last, 'שלום, מצאתי מוצר עם רשימת רכיבים חסרה.');
        FocusManager.instance.primaryFocus?.unfocus();
        await t.ensureVisible(find.byType(DropdownButtonFormField<String>));
        await t.pumpAndSettle();
        await t.tap(find.byType(DropdownButtonFormField<String>));
        await t.pumpAndSettle();
        await t.tap(find.text('תמיכה טכנית').last);
        await t.pumpAndSettle();
        await tapSend(t);
        await settleGolden(t);
      }),
]);
```
Reviewer check: `validation_error` shows "נא להזין שם"; `success` shows "ההודעה נשלחה בהצלחה!" (the V-Art copy delta vs art is already ⚠ in the tracker, #377; reuse that reference, no new issue for it).

`report_issue_golden_test.dart` — doc: spec `report-issue.md`, Stitch `a6741117c9f14b84938c4abda143a5dd`. Error path uses `AppToast.error` (cross-cutting toast decision).
```dart
Widget report(Future<void> Function(String, String, XFile?) onSubmit) => FeedbackScreen(
    productId: GoldenFixtures.avoidProduct.id, productName: GoldenFixtures.avoidProduct.nameHe,
    productBarcode: GoldenFixtures.avoidProduct.barcode, productImageUrl: null, onSubmit: onSubmit);

goldenCases('report_issue', <GoldenCase>[
  GoldenCase('default', () => report((_, _, _) async {})),
  GoldenCase('submit_error',
      () => report((_, _, _) => Future<void>.error(const SocketException('Connection refused'))),
      variants: GoldenVariant.phoneThemes,
      arrange: (t) async {
        await t.ensureVisible(find.text('שלח דיווח לבדיקה'));
        await t.pumpAndSettle();
        await t.tap(find.text('שלח דיווח לבדיקה'));
        await settleGolden(t);
      }),
]);
```
(`XFile` from `package:image_picker/image_picker.dart`, the type `FeedbackScreen.onSubmit` uses; if the analyzer prefers, drop the explicit function type and inline the lambdas.)

`report_success_golden_test.dart` — doc: spec `report-success.md`, Stitch `4bb210f9ac7143e0a6d1558dd950a62d`.
```dart
goldenCases('report_success', <GoldenCase>[
  GoldenCase('default', () => FeedbackSuccessScreen(onHome: () {})),
]);
```

`onboarding_step2_golden_test.dart` — doc: spec `onboarding-step-2-notifications.md`, Stitch `7142e1d9c3444da28cbe9ad1d182e210`.
```dart
goldenCases('onboarding_step2', <GoldenCase>[
  GoldenCase('default', () => OnboardingStep2Screen(
      userProfile: GoldenFixtures.twoSelected, onProfileUpdated: (_) {})),
]);
```

`allergen_management_golden_test.dart` — doc: spec `allergen-management.md`, Stitch `ae91775d0e3d44698b83c6444ca59490`; catalog error is the #256 `StateView`.
```dart
Widget manage(List<Allergen> allergens) => AllergenManagementScreen(
    allergens: allergens, userProfile: GoldenFixtures.activeUser, onProfileUpdated: (_) {});

goldenCases('allergen_management', <GoldenCase>[
  GoldenCase('populated', () => manage(GoldenFixtures.catalog)),
  GoldenCase('catalog_error', () => manage(const <Allergen>[]), variants: GoldenVariant.phoneThemes),
]);
```

- [ ] **Step 1: Write the six files.**
- [ ] **Steps 2–8: Run the per-screen cycle.** Expected new PNGs: 8 + 8 + 6 + 4 + 4 + 6 = **36**.

---

### Task 7: User drawer, Admin drawer, Manage Trusted Brands, dialogs D-1..D-3

**Files:**
- Create: `app/test/goldens/nav_drawers_golden_test.dart`, `admin_brands_golden_test.dart`, `dialogs_golden_test.dart` (under `app/test/goldens/`)

**Interfaces:** Consumes Task 2 (`openMainDrawer`, `GoldenBrandService`, `GoldenFixtures.adminUser`, `GoldenFixtures.brands`).

`nav_drawers_golden_test.dart` — doc: specs `nav-drawer-user.md` (Stitch `6e8f8bcbe71548b0a7f1bf6920de7343`) and `nav-drawer-admin.md` (Stitch `b4224114bb2e4ff6a2cca1db65a401f6`), DD-14 footer. Host: real `MainContainer`; user profile opens `drawer`, admin opens `endDrawer`.
```dart
goldenCases('drawer_user', <GoldenCase>[
  GoldenCase('open', () => goldenMainContainer(GoldenFixtures.activeUser), arrange: openMainDrawer),
]);
goldenCases('drawer_admin', <GoldenCase>[
  GoldenCase('open', () => goldenMainContainer(GoldenFixtures.adminUser), arrange: openMainDrawer),
]);
```

`admin_brands_golden_test.dart` — doc: spec `admin-trusted-brands.md` (§5.3 empty, §5.9 denied / TB11), Stitch `59e6d26de9a64bec9123ec396aae32fc`; empty `ccda9e77c2ba455a8538b30f7b2a97c0`. Host: `AdminBrandsScreen.testable` (existing seam).
```dart
Widget brands(GoldenBrandService service, {bool isAdmin = true}) =>
    AdminBrandsScreen.testable(brandService: service, isAdmin: isAdmin);

goldenCases('admin_brands', <GoldenCase>[
  GoldenCase('populated', () => brands(GoldenBrandService(brands: GoldenFixtures.brands))),
  GoldenCase('empty', () => brands(GoldenBrandService()), variants: GoldenVariant.phoneThemes),
  GoldenCase('loading', () => brands(GoldenBrandService(fetchPending: true)),
      variants: GoldenVariant.phoneThemes, settle: false),
  GoldenCase('load_error',
      () => brands(GoldenBrandService(fetchError: const SocketException('Connection refused'))),
      variants: GoldenVariant.phoneThemes),
  GoldenCase('denied', () => brands(GoldenBrandService(brands: GoldenFixtures.brands), isAdmin: false),
      variants: GoldenVariant.phoneThemes),
]);
```
Reviewer check: `load_error` shows the "שגיאה בטעינת המותגים" toast over the empty state; `denied` shows "הגישה מוגבלת למנהלים בלבד".

`dialogs_golden_test.dart` — doc: `_dialogs.md` D-1 (Stitch `e04e8b6554954cf9b29b2e956db95e38`), D-2 (`3def9aa18ff44e559b62e77153fc58f1`), D-3 (`4e652f2ece7f466aad8fee02d16baec2`), "Visual conventions (all dialogs)". Each dialog is opened through the real path the user takes.
```dart
goldenCases('dialog_wizard_exit', <GoldenCase>[
  GoldenCase('open', () => AddProductWizard(allergens: GoldenFixtures.catalog,
          brands: GoldenFixtures.brandNames, productService: GoldenProductService()),
      arrange: (t) async {
        await t.enterText(find.byKey(const ValueKey<String>(AppKeys.wizardName)), 'חטיף אורז מלא');
        FocusManager.instance.primaryFocus?.unfocus();
        await settleGolden(t);
        await t.tap(find.byType(BackButton));
        await settleGolden(t);
      }),
]);
goldenCases('dialog_logout', <GoldenCase>[
  GoldenCase('open', () => SettingsScreen(userProfile: GoldenFixtures.activeUser,
          allergens: GoldenFixtures.catalog, onProfileUpdated: (_) {},
          currentNavIndex: 0, onNavIndexChanged: (_) {}),
      arrange: (t) async {
        await t.ensureVisible(find.text('התנתק מהחשבון'));
        await t.pumpAndSettle();
        await t.tap(find.text('התנתק מהחשבון'));
        await settleGolden(t);
      }),
]);
goldenCases('dialog_brand_delete', <GoldenCase>[
  GoldenCase('open', () => AdminBrandsScreen.testable(
          brandService: GoldenBrandService(brands: GoldenFixtures.brands)),
      arrange: (t) async {
        unawaited(showBrandDeleteDialog(t.element(find.byType(AdminBrandsScreen))));
        await settleGolden(t);
      }),
]);
```
Known divergence to file in this task's review (check for an existing issue first): the wizard's exit confirmation (`AddProductWizardState._maybeExitWizard`, inline `AlertDialog`) does not use `showWizardExitDialog` from `utils/app_dialogs.dart`; its copy differs from `_dialogs.md` D-1 ("לצאת מהוספת המוצר?" / "הפרטים שהזנת לא יישמרו." / "צא ללא שמירה" vs spec "לצאת מהוספת מוצר?" / "הנתונים שהזנת לא יישמרו." / "צא") and it may not follow the D-1 destructive-action styling. Golden: `dialog_wizard_exit__open__light__phone.png`. Add the `// divergence:` line above the D-1 case.

- [ ] **Step 1: Write the three files.**
- [ ] **Steps 2–8: Run the per-screen cycle.** Expected new PNGs: 8 + 12 + 12 = **32**.

---

### Task 8: Favorites, Scan history, My reviews, Contribution history

**Files:**
- Create: `app/test/goldens/favorites_golden_test.dart`, `scan_history_golden_test.dart`, `my_reviews_golden_test.dart`, `contribution_history_golden_test.dart` (under `app/test/goldens/`)

**Interfaces:** Consumes Task 2 (`seedFavorites`, `seedScanHistory`, `myReviews`, `contributions`, `neverCompletes`).

`favorites_golden_test.dart` — doc: favorites has no standalone spec (◐; DD-2 tab 4 = Favorites, glossary bottom-nav); Stitch list `1a06439f518f4a25b919c322a25bc5c2`, empty `426bcc95dca14bf0ae93c4500a1f306c`. Host: real `MainContainer`, tab 3.
```dart
goldenCases('favorites', <GoldenCase>[
  GoldenCase('list', () => goldenMainContainer(GoldenFixtures.activeUser),
      prepare: () => GoldenFixtures.seedFavorites(goldenNow), arrange: (t) => openMainTab(t, 3)),
  GoldenCase('empty', () => goldenMainContainer(GoldenFixtures.activeUser),
      variants: GoldenVariant.phoneThemes, arrange: (t) => openMainTab(t, 3)),
]);
```
(The empty-variant copy/icon delta is already V-Art ⚠ #375; reuse it rather than filing a duplicate.)

`scan_history_golden_test.dart` — doc: spec `nav-drawer-user.md` §3 row 2; Stitch `354525c044af4399a12c43659148d1a8`, empty `3964f61e988142e1b09dc7afb5dbd5fb`.
```dart
goldenCases('scan_history', <GoldenCase>[
  GoldenCase('populated', () => const ScanHistoryScreen(),
      prepare: () => GoldenFixtures.seedScanHistory(goldenNow)),
  GoldenCase('empty', () => const ScanHistoryScreen(), variants: GoldenVariant.phoneThemes),
]);
```
(Richer art chrome already V-Art ⚠ #378; reuse.)

`my_reviews_golden_test.dart` — doc: spec `nav-drawer-user.md` §3 row 4; Stitch `f746f3e2e1f64b88be971a69ed947327`.
```dart
goldenCases('my_reviews', <GoldenCase>[
  GoldenCase('populated', () => MyReviewsScreen(loadReviews: () async => GoldenFixtures.myReviews)),
  GoldenCase('loading', () => MyReviewsScreen(loadReviews: neverCompletes<List<MyReview>>),
      variants: GoldenVariant.phoneThemes, settle: false),
  GoldenCase('empty', () => MyReviewsScreen(loadReviews: () async => const <MyReview>[]),
      variants: GoldenVariant.phoneThemes),
  GoldenCase('error', () => MyReviewsScreen(
          loadReviews: () => Future<List<MyReview>>.error(const SocketException('offline'))),
      variants: GoldenVariant.phoneThemes),
]);
```

`contribution_history_golden_test.dart` — doc: spec `settings-profile.md` §4.3; Stitch `dbad30d71d9b4366966a1c28cc33664e`. Same four states as `my_reviews` with `ContributionHistoryScreen(loadContributions: ...)`, `GoldenFixtures.contributions` and `List<ProductContribution>`.

- [ ] **Step 1: Write the four files.**
- [ ] **Steps 2–8: Run the per-screen cycle.** Expected new PNGs: 6 + 6 + 10 + 10 = **32**.

Running total after Task 8: 22 + 30 + 22 + 36 + 32 + 32 = **174** new PNGs.

---

### Task 9: Docs (goldens.md, spec tracker) and follow-up issue

**Files:**
- Modify: `docs/testing/goldens.md`
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/index.md`

- [ ] **Step 1: Update `docs/testing/goldens.md`** (do NOT edit the `Data` row of the Decisions table; open PR #467 changes it):
  - Decisions table, add rows: **Matrix rule** (primary state = full 4-variant matrix; secondary states = `GoldenVariant.phoneThemes`; why: ~174 PNGs instead of ~350, wide/dark layout regressions show up in the primary state, secondary states differ in content not layout); **Tab-root hosts** (Scan, Favorites, Home states and drawers use the real `MainContainer` via `support/golden_hosts.dart`; Community Hub is pumped directly because its queue/stats need Supabase inside `MainContainer`); **Loading states** (`GoldenCase(settle: false)` / `pumpGoldenFrame`: one `pump` + `goldenFrameStep` = 300 ms; never `pumpAndSettle` on shimmer/spinners); **Host-only limits** (no camera: step 1 and the Scan tab show the camera-unavailable placeholder; step-2 thumbnail not covered; prefs-backed loading states are not reachable).
  - Layout block: add `support/golden_fakes.dart` and `support/golden_hosts.dart` with one-line purposes.
  - Replace "Pilot goldens (28)" with "Inventory (202)": the 4 pilot bullets (unchanged) plus the 22 new files with their `<screen>__{states}` and counts from the inventory table; update "`flutter test --tags golden` therefore reports 205 tests (202 goldens + 3 fixture checks)" and the PNG size note (measure with `du -sh <repo>/app/test/goldens/images`).
  - "Writing a new golden": prefer `goldenCases` + `GoldenCase`; doc comment must name the spec file and Stitch Screen ID; mark spec divergences with `// divergence: #NNN`.
  - Add `## Runtime`: the 5-run wall-clock times from Task 10 (fill after Task 10, same commit as Task 10 if Task 9 is already committed) and the 3-minute budget statement; if the median exceeds 180 s, document sharding with `--total-shards`/`--shard-index` instead.
  - Stability section: "Verified for #437 with 5 consecutive runs, all 205 tests green" (fill from Task 10).

- [ ] **Step 2: Update the spec tracker** `index.md`. For each row below, append ` · golden (#437): \`<file>\`` at the end of the V-Art cell (the Edit anchor is the row's unique `| \`<Screen ID>\`` that follows the V-Art cell; include more context if the anchor is not unique). If Tasks 3–8 filed a **new** divergence issue for that row and its V-Art is ✓, change ✓ to ⚠ and append `, divergence #NNN` (legend: ⚠ = diverged).

| Row (Screen ID) | Golden file |
|---|---|
| search-scan `b075f575…`, camera denied `a1c46da7…`, recent empty `bc36d27a…` | `search_scan_golden_test.dart` |
| active-search-results `45d081ae…`, empty `e504f73f…`, error `70dbaf14…`, loading `039a3d7b…` | `active_search_golden_test.dart` |
| home empty `7ec4966c…`, home loading `ba2c4bac…` | `home_states_golden_test.dart` |
| add-product steps 1–4 `ffdb6626…` `bbda5407…` `0161b2a9…` `723494ad…`; step-1 camera unavailable `77342130…`, validation `29acef0c…`; step-2 upload error `b455aadb…`; step-4 submit loading + error (`853093fa…` row) | `add_product_golden_test.dart` |
| add-product-success `7f85b052…` | `add_product_success_golden_test.dart` |
| community-hub `a8c99312…`, loading/error (`a881dbbd…` row) | `community_hub_golden_test.dart` |
| community-review empty `76fc099b…` | `community_review_golden_test.dart` |
| review-next-item `2d3d5126…`, loading `3005fabe…` | `review_next_golden_test.dart` |
| review-all-clear `3c43a140…` | `review_all_clear_golden_test.dart` |
| settings-profile `3a2bc2f1…` | `settings_golden_test.dart` |
| contact-us `5a9bc40c…`, success `e2e5fe4d…` | `contact_golden_test.dart` |
| report-issue `a6741117…` | `report_issue_golden_test.dart` |
| report-success `4bb210f9…` | `report_success_golden_test.dart` |
| nav-drawer-user `6e8f8bcb…`, nav-drawer-admin `b4224114…` | `nav_drawers_golden_test.dart` |
| admin-trusted-brands `59e6d26d…`, empty `ccda9e77…` | `admin_brands_golden_test.dart` |
| onboarding-step-2 `7142e1d9…` | `onboarding_step2_golden_test.dart` |
| allergen-management `ae91775d…` | `allergen_management_golden_test.dart` |
| D-1 `e04e8b65…`, D-2 `3def9aa1…`, D-3 `4e652f2e…` | `dialogs_golden_test.dart` |
| Favorites empty `426bcc95…`, list `1a06439f…` | `favorites_golden_test.dart` |
| ScanHistory `354525c0…`, MyReviews `f746f3e2…`, ContributionHistory `dbad30d7…` | `scan_history_golden_test.dart`, `my_reviews_golden_test.dart`, `contribution_history_golden_test.dart` |

  Also add one bullet to "Status summary": `- **Goldens (#437):** every §1 screen except app-cover, the §2 derived screens onboarding-step-2 / allergen-management / D-1..D-3, and the covered Tier 2/3 states have golden baselines (202 PNGs, docs/testing/goldens.md); divergences found: #… (list).` For the onboarding-allergen-selection row (pilot), append ` · golden hero divergence #NNN` from Task 1 and flip its V-Art ✓ to ⚠.

- [ ] **Step 3: Check for home paths**

Run: `grep -rn -E "/(home|Users)/[a-z]" <repo>/docs/testing/goldens.md <repo>/docs/superpowers/specs/2026-05-19-stitch-screens/index.md <repo>/app/test/goldens`
Expected: no output.

- [ ] **Step 4: File the follow-up issue for unlisted implemented screens.** Write `<scratch>/issue-followup.md`: title "[visual] Golden coverage for implemented screens not listed in #437"; body lists Help Center, About, App Preferences, Saved Products, Admin Dashboard / Reports / System Settings / Product Scans / Community Management placeholders, Help Tips, Scan Instructions, Active Discussion, Weekly Tip, AI Feedback, profile-edit sheet, admin-brand-form sheet, photo-source picker; says to follow `docs/testing/goldens.md` (matrix rule, `goldenCases`); "Part of #425. Follow-up to #437." Run:
`gh issue create --repo Maortz/allergy-detector --title "[visual] Golden coverage for implemented screens not listed in #437" --label area:verify --label effort:M --body-file <scratch>/issue-followup.md`

- [ ] **Step 5: Stage**

Run: `git -C <repo> add docs/testing/goldens.md docs/superpowers/specs/2026-05-19-stitch-screens/index.md`

- [ ] **Step 6: Commit**

Run: `git -C <repo> commit -m "docs(goldens): inventory, matrix rule and tracker V-Art golden refs for #437" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

---

### Task 10: Verification, 5-run stability, drift check

- [ ] **Step 1:** `env -C <repo>/app flutter pub get` → exit 0.
- [ ] **Step 2:** `env -C <repo>/app flutter analyze --no-fatal-infos` → `No issues found!`
- [ ] **Step 3:** `env -C <repo>/app flutter test --exclude-tags golden 2>&1 | tail -3` → `All tests passed!` (CI's blocking step; must stay green).
- [ ] **Step 4:** `env -C <repo>/app flutter test --dart-define=E2E=true test/e2e_mode test/unit/e2e test/widgets/e2e_keys_test.dart test/widgets/screens/search_scan_screen_e2e_mode_test.dart 2>&1 | tail -3` → `All tests passed!` (CI's E2E-mode step, same path list as `.github/workflows/ci.yml`).
- [ ] **Steps 5–9: Five consecutive golden runs.** Run this exact command five times, one tool call each, recording `real` seconds and pass/fail in `<scratch>/runs.md`:
  `/usr/bin/time -p env -C <repo>/app flutter test --tags golden --reporter compact 2>&1 | tail -4`
  Expected each time: `+205: All tests passed!` and a `real` line. Any failure: inspect `app/test/goldens/failures/`, find the nondeterminism source (animation frame, image decode, shadow, font, clock) and fix it in the harness or the case (never by raising tolerance), regenerate only the affected PNGs in a separate commit, then restart the five runs from 1.
- [ ] **Step 10:** `git -C <repo> status --short` → clean except (if Task 9's Runtime/Stability text was left to fill) `docs/testing/goldens.md`. Fill the measured times (min/median/max of the five `real` values) and the stability sentence, then `git -C <repo> add docs/testing/goldens.md` and `git -C <repo> commit -m "docs(goldens): record #437 runtime and 5-run stability" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"` (separate calls). If the median `real` is over 180 s, document the sharding tradeoff in the `## Runtime` section in the same commit.
- [ ] **Step 11:** If `<repo>/app/test/goldens/failures` exists, `rm -r <repo>/app/test/goldens/failures`.
- [ ] **Step 12 (drift):** `git -C <repo> fetch origin`
- [ ] **Step 13:** `git -C <repo> log origin/master..HEAD --oneline` → only this plan's commits (`docs(plan): issue #437 …`, Task 1, 2, 3–8 `test(goldens): …`, Task 9/10 docs). Any other commit = **STOPPED: foreign commits on branch** (report them, do not push).
- [ ] **Step 14:** `git -C <repo> log HEAD..origin/master --oneline` → if empty, go to Task 11. Otherwise `git -C <repo> merge origin/master` (never rebase), then `env -C <repo>/app flutter test --tags golden`. If goldens fail because master changed rendering, inspect the diffs as in Task 1 Step 3, regenerate only the affected files with `--update-goldens`, and commit separately: `test(goldens): regenerate after merging master (<short sha> <subject>)` explaining which change moved which pixels. Then repeat Steps 2–3 and one golden run.

---

### Task 11: Push, PR, issue comment, release claim

- [ ] **Step 1:** `git -C <repo> push -u origin agent/issue-437-golden-rollout`
- [ ] **Step 2: Write the PR body** to `<scratch>/pr-body.md`:
  - `Closes #437`
  - Summary: pre-existing failure fix (Task 1 diagnosis in two sentences), harness additions (`GoldenCase`/`goldenCases`, `settle: false`, `phoneThemes`, fakes, hosts), no production code changes.
  - Golden count: 174 new, 202 total, 205 tagged tests; per-file table (copy the inventory table); PNG size from `du -sh`.
  - Matrix rule and why.
  - Runtime: the 5 `real` times, median vs the 3-minute budget.
  - 5-run stability: run 1..5 pass/fail.
  - Divergence issues filed (from `<scratch>/divergences.md`): `#NNN screen — summary`; existing issues reused.
  - Follow-up issue for unlisted screens: `#NNN`.
  - Updated goldens: the 12 Task 1 PNGs with before/after (per `docs/testing/goldens.md`: link GitHub's image diff for each changed PNG or attach the master/test images).
  - Verification: `flutter analyze --no-fatal-infos` → No issues found; `flutter test --exclude-tags golden` → counts; E2E-mode step → counts; `flutter test --tags golden` → +205.
  - Spec tracker (A6): V-Art golden references added; rows flipped to ⚠ listed.
  - Last line: `🤖 Generated with [Claude Code](https://claude.com/claude-code)`
- [ ] **Step 3:** `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-437-golden-rollout --title "[visual] Golden coverage rollout to all implemented screens + states (#437)" --body-file <scratch>/pr-body.md`
- [ ] **Step 4:** `gh issue comment 437 --repo Maortz/allergy-detector --body "Implementation PR: #<PR>. 174 new goldens (202 total), 5/5 stable runs, divergences filed: #… ."`
- [ ] **Step 5:** `gh issue edit 437 --repo Maortz/allergy-detector --remove-label agent-in-progress`
