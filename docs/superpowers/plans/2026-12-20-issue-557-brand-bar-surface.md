# Issue #557 — brand bar: white surface + 1 pt bottom hairline Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** `BrandAppBar` paints the glossary's white app-bar surface (`#FFFFFF` in light) with a 1 pt bottom hairline, not the grey `surfaceContainer` (`#EDEEEF`), on every brand-bar screen.

**Architecture:** In `app/lib/widgets/brand_app_bar.dart`, drop the `backgroundColor: colorScheme.surfaceContainer` override so the `AppBar` takes the theme's `appBarTheme.backgroundColor`, the surface every other app bar (detail bar, wizard bar) already uses. That is `surfaceContainerLowest` (`#FFFFFF`) in light and `surfaceContainerLow` (`#191C1E`) in dark. Add `shape: Border(bottom: BorderSide(color: colorScheme.outlineVariant))`, a 1 pt hairline in the app's standard border token (cards, inputs and outlined buttons use the same one). Layout does not change: `Material` paints the border inside the 56 pt bar. Every brand-bar screen inherits the change: the main shell tabs, both drawers, add-product-success, review-next and review-all-clear. Their goldens are regenerated.

**Tech Stack:** Flutter 3.47.7 / Dart, `flutter_test`, host goldens (Linux).

**Spec:** `docs/superpowers/specs/2026-05-19-stitch-screens/_components-glossary.md#app-bar` (Background `#FFFFFF`, `elevation: 0`), `review-all-clear.md` §4.1 (white, 1 pt `#E2E8F0` bottom border), `review-next-item.md` §4.1, DD-8, DD-12. Issue: https://github.com/Maortz/allergy-detector/issues/557

## Design resolution (decided while planning, no new DD)

- **Surface:** the glossary prescribes `#FFFFFF`. Its token line, "`AppColors.surface` or `Colors.white`", is wrong for this app: `AppColors.surface` is `#F8F9FA`. The token that maps to `#FFFFFF` is `surfaceContainerLowest`, and `appBarTheme.backgroundColor` already uses it in light. Dark: a hard-coded `surfaceContainerLowest` would be `#0C0F11`, darker than the `#111416` page. The theme's dark app-bar surface `surfaceContainerLow` (`#191C1E`) matches the other dark app bars, so the bar takes the theme value and doesn't set its own.
- **Hairline:** the glossary doesn't specify a border. The two per-screen specs that do agree on a 1 pt bottom border: review-all-clear `#E2E8F0`, review-next `#E2E8F0`, community-hub `#F1F5F9`. Glossary §material-3-adoption maps `outlineVariant` to borders, so the token is `colorScheme.outlineVariant` (light `#C2C6D4`, dark `#42474E`), the app-wide hairline token. review-next's `#F8FAFC` plus `shadow-sm` and community-hub's `elevation: 1` are per-screen Stitch chrome: resolved through the glossary, as in the design-decisions "Cross-screen recurring artifacts" note. This needs no new DD. The glossary's app-bar token line is corrected in Task 2.

## Global Constraints

- Theme tokens only (`Theme.of(context).colorScheme` / theme defaults). No hex literals in `lib/`.
- RTL only. No LTR test variants.
- One shell command per step. Never chain with `&&` or `;`. Flutter is `$HOME/development/flutter/bin/flutter`, run from `<repo>/app`. Paths below are relative to `<repo>` (the worktree root).
- Do not run `dart format` on whole files.
- Regenerate **only** the 8 golden files / 44 PNGs listed in Task 3. Never regenerate `admin_brands__*`, `add_product__*`, `dialog_*` (owned by open PRs #561 / #553; on master those screens do not use `BrandAppBar`) or `community_hub__*` (the hub golden is pumped in a bare `Scaffold` with no bar).
- Commit trailer exactly: `Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>`. PR body ends with `🤖 Generated with [Claude Code](https://claude.com/claude-code)`.
- Never merge, approve, force-push or push to master. Push only `agent/issue-557-brand-bar-surface`.
- No bare `@name` in GitHub text.

## Conflict risks (open PRs, checked 2026-12-20)

- **#561** (admin brands) edits `app/lib/widgets/brand_app_bar.dart`. It adds a `leading` constructor param and a `leading: leading,` line two lines above the `backgroundColor:` line this plan deletes. Expect a **textual conflict** in that file. Resolve it by keeping both: `leading: leading,` and no `backgroundColor`, plus the new `shape:`. #561 also adopts `BrandAppBar` on admin_brands. **Whichever PR merges second must regenerate `admin_brands__*` and `dialog_brand_delete__*` goldens**, because the bar on that screen becomes white with a hairline once both are in.
- **#553** (wizard chrome) edits `index.md` rows 6–9. **#561** edits row 22. This plan edits rows 1, 2, 10, 11, 13, 14, 20, 21 and the two FavoritesScreen rows: different lines, so no textual conflict is expected.
- #565 (`community_screen.dart`), #566 (deletes `top_app_bar.dart`) and #396 (pipeline) touch no file this plan changes.
- No open PR edits `_components-glossary.md` or `_design-decisions.md`.

## Review Focus

1. **Dark mode:** the bar must not turn black or go darker than the page. The test pins dark = `AppDarkColors.surfaceContainerLow` with the dark `outlineVariant` hairline (Task 1).
2. **Scrolled-under state** (Home / Scan scroll under the bar): the surface and hairline must stay. M3 raises elevation, and `surfaceTintColor` stays transparent so the bar is not tinted. Pinned by the scroll test (Task 1).
3. **Pushed routes with no drawer** (success, review-next, review-all-clear): same bar, no menu. Covered by the existing `brand_app_bar_test.dart` no-drawer case and the regenerated goldens.
4. **Admin shell** (end drawer): same bar. Covered by `drawer_admin__open` goldens.
5. **Contrast** of the brand text (`primary`) and the menu icon (`onSurfaceVariant`) on the new white surface. Contrast rises versus `#EDEEEF`; checked by the a11y UX-guideline suite inside `flutter test --exclude-tags golden` (Task 1 Step 6).

## File Structure

- Modify `app/lib/widgets/brand_app_bar.dart`: drop the `backgroundColor` override, add the bottom-hairline `shape`, update the class doc.
- Modify `app/test/widgets/widgets/brand_app_bar_test.dart`: `host()` gains `theme` and `body` params, plus a `surface (#557)` group (3 tests).
- Modify `app/lib/screens/review_all_clear_screen.dart:46-49`: comment only (it currently says the white bar is pending #557).
- Modify `docs/superpowers/specs/2026-05-19-stitch-screens/_components-glossary.md`: app-bar section, Background and token lines.
- Modify `docs/superpowers/specs/2026-05-19-stitch-screens/index.md`: rows for the screens whose bar changed.
- Regenerate 44 PNGs under `app/test/goldens/images/` (list in Task 3).

---

### Task 1: BrandAppBar surface + hairline (TDD)

**Files:**
- Modify: `app/lib/widgets/brand_app_bar.dart:10-23` (doc), `:63-68` (`AppBar(...)` args)
- Modify: `app/lib/screens/review_all_clear_screen.dart:46-49` (comment)
- Test: `app/test/widgets/widgets/brand_app_bar_test.dart`

**Interfaces:**
- Consumes: `buildAppTheme()`, `buildDarkAppTheme()` (`app/lib/theme/app_theme.dart`); `AppColors.surfaceContainerLowest`, `AppColors.outlineVariant`, `AppDarkColors.surfaceContainerLow`, `AppDarkColors.outlineVariant` (`app/lib/theme/app_colors.dart`).
- Produces: no API change. `BrandAppBar({Key? key, UserProfile? profile, VoidCallback? onProfilePressed})` is unchanged.

- [ ] **Step 1: Extend the test host and add the failing tests**

In `app/test/widgets/widgets/brand_app_bar_test.dart`, change `host()` to accept a theme and a body. All existing callers keep working:

```dart
Widget host({
  UserProfile? profile,
  VoidCallback? onProfilePressed,
  bool endDrawerOnly = false,
  bool noDrawer = false,
  ThemeData? theme,
  Widget body = const SizedBox.expand(),
}) =>
    MaterialApp(
      theme: theme ?? buildAppTheme(),
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          appBar:
              BrandAppBar(profile: profile, onProfilePressed: onProfilePressed),
          drawer: endDrawerOnly || noDrawer
              ? null
              : const Drawer(child: Text('user drawer')),
          endDrawer: endDrawerOnly && !noDrawer
              ? const Drawer(child: Text('admin drawer'))
              : null,
          body: body,
        ),
      ),
    );
```

Add a top-level helper below `host()`:

```dart
/// The AppBar's own Material: the first Material under BrandAppBar.
Material barMaterial(WidgetTester tester) => tester.widget<Material>(find
    .descendant(of: find.byType(BrandAppBar), matching: find.byType(Material))
    .first);
```

Append this group at the end of `main()`:

```dart
  group('surface (#557, glossary app-bar)', () {
    testWidgets(
        'light: white surfaceContainerLowest bar with a 1 pt outlineVariant '
        'bottom border', (tester) async {
      await tester.pumpWidget(host());
      final bar = barMaterial(tester);
      expect(bar.color, AppColors.surfaceContainerLowest);
      expect(bar.shape,
          const Border(bottom: BorderSide(color: AppColors.outlineVariant)));
    });

    testWidgets(
        'dark: the theme app-bar surface (surfaceContainerLow), not darker '
        'than the page, with the dark outlineVariant border', (tester) async {
      await tester.pumpWidget(host(theme: buildDarkAppTheme()));
      final bar = barMaterial(tester);
      expect(bar.color, AppDarkColors.surfaceContainerLow);
      expect(bar.shape,
          const Border(bottom: BorderSide(color: AppDarkColors.outlineVariant)));
    });

    testWidgets('scrolled under: keeps the white surface and the hairline',
        (tester) async {
      await tester.pumpWidget(host(
        body: ListView(
          children: [for (var i = 0; i < 60; i++) Text('שורה $i')],
        ),
      ));
      await tester.drag(find.byType(ListView), const Offset(0, -400));
      await tester.pumpAndSettle();
      final bar = barMaterial(tester);
      expect(bar.elevation, greaterThan(0)); // scrolled-under state is active
      expect(bar.color, AppColors.surfaceContainerLowest);
      expect(bar.shape,
          const Border(bottom: BorderSide(color: AppColors.outlineVariant)));
    });
  });
```

(`pumpAndSettle` is safe here: this host has no `SearchScanScreen` laser.)

- [ ] **Step 2: Run the tests and confirm they fail**

Run (from `<repo>/app`): `$HOME/development/flutter/bin/flutter test test/widgets/widgets/brand_app_bar_test.dart`
Expected: the 9 existing tests pass. The 3 new tests FAIL on `bar.color`: the light test expects `Color(... red: 1.0000, green: 1.0000, blue: 1.0000 ...)` and gets `red: 0.9294, green: 0.9333, blue: 0.9373`, which is `#EDEEEF`. (Checked while planning against master `4cb5a70`.)

- [ ] **Step 3: Implement in `app/lib/widgets/brand_app_bar.dart`**

In the `AppBar(...)` call:
- Delete `backgroundColor: colorScheme.surfaceContainer,`.
- Add `shape: Border(bottom: BorderSide(color: colorScheme.outlineVariant)),`, with a short comment: the surface comes from the theme's `appBarTheme` (white `surfaceContainerLowest` in light, `surfaceContainerLow` in dark), the same as the detail and wizard bars, and there is a 1 pt `outlineVariant` hairline (glossary `#app-bar`, #557).
- Keep `surfaceTintColor: Colors.transparent` and `elevation: 0` unchanged.

Add one paragraph to the class doc comment: "Surface: the theme's app-bar background (white in light, glossary `#app-bar`) with a 1 pt `outlineVariant` bottom hairline (#557)."

- [ ] **Step 4: Fix the stale comment in `app/lib/screens/review_all_clear_screen.dart:46-49`**

Replace the four comment lines above `backgroundColor: colorScheme.surfaceContainerLowest,` with:

```dart
        // Spec §4.1: the page is the lowest container surface (white), not
        // the page-grey background token. The shared BrandAppBar is white
        // too, separated from the page by its 1 pt hairline (#557).
```

Code is unchanged.

- [ ] **Step 5: Run the brand-bar tests and confirm they pass**

Run: `$HOME/development/flutter/bin/flutter test test/widgets/widgets/brand_app_bar_test.dart`
Expected: `All tests passed!` (12 tests).

- [ ] **Step 6: Verification gate (one command per step)**

1. `$HOME/development/flutter/bin/flutter pub get`. Expected: exits 0. `pubspec.lock` is unchanged in `git status`.
2. `$HOME/development/flutter/bin/flutter analyze lib test`. Expected: `No issues found!`
3. `$HOME/development/flutter/bin/flutter test --exclude-tags golden`. Expected: all pass. This includes `test/a11y/ux_guidelines_test.dart` (contrast on the new surface), `main_container_brand_bar_test.dart`, `review_brand_bar_test.dart` and `add_product_success_screen_test.dart`. If anything fails, stop and investigate with superpowers:systematic-debugging. Do not edit unrelated assertions.

---

### Task 2: Goldens, docs, PR

**Files:**
- Regenerate: the 44 PNGs below
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/_components-glossary.md` (app-bar section)
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/index.md`

**Interfaces:**
- Consumes: Task 1's `BrandAppBar` change.
- Produces: the PR.

**Golden set.** These are the golden tests that render `BrandAppBar`, found by grepping `test/goldens` for `MainContainer`, `AddProductSuccessScreen`, `ReviewNextScreen` and `ReviewAllClearScreen`. 8 files, 44 PNGs:

| Golden test file | PNGs (`app/test/goldens/images/`) |
|---|---|
| `test/goldens/home_dashboard_golden_test.dart` | `home__populated__{light,dark}__{phone,wide}` (4) |
| `test/goldens/home_states_golden_test.dart` | `home__empty_feed__{light,dark}__phone`, `home__loading__{light,dark}__phone` (4) |
| `test/goldens/search_scan_golden_test.dart` | `search_scan__populated__{light,dark}__{phone,wide}`, `search_scan__recent_empty__{light,dark}__phone`, `search_scan__camera_denied__{light,dark}__phone` (8) |
| `test/goldens/favorites_golden_test.dart` | `favorites__list__{light,dark}__{phone,wide}`, `favorites__empty__{light,dark}__phone` (6) |
| `test/goldens/nav_drawers_golden_test.dart` | `drawer_user__open__{light,dark}__{phone,wide}`, `drawer_admin__open__{light,dark}__{phone,wide}` (8; the bar shows behind the scrim) |
| `test/goldens/add_product_success_golden_test.dart` | `add_product_success__default__{light,dark}__{phone,wide}` (4) |
| `test/goldens/review_next_golden_test.dart` | `review_next__populated__{light,dark}__{phone,wide}`, `review_next__loading__{light,dark}__phone` (6) |
| `test/goldens/review_all_clear_golden_test.dart` | `review_all_clear__default__{light,dark}__{phone,wide}` (4) |

- [ ] **Step 1: Confirm the Flutter version**

Run: `$HOME/development/flutter/bin/flutter --version`
Expected: `Flutter 3.47.7`. Any other version means STOP: goldens must not be regenerated.

- [ ] **Step 2: Run all goldens and confirm only the expected set fails**

Run: `$HOME/development/flutter/bin/flutter test --tags golden`
Expected: failures only in the 8 files above (up to 44 cases). Every other golden file passes, including `community_hub`, `admin_brands`, `dialogs`, `add_product`, `settings` and `product_details`. If any other golden fails, STOP and investigate: it means the change reached a screen that is not a brand-bar screen. Keep `app/test/goldens/failures/` for the before/after check, and spot-check one `*_masterImage.png` against its `*_testImage.png` (e.g. `review_all_clear__default__light__phone`): grey bar before, white bar with a hairline after, nothing else moved.

- [ ] **Step 3: Regenerate only the affected files**

Run: `$HOME/development/flutter/bin/flutter test --update-goldens test/goldens/home_dashboard_golden_test.dart test/goldens/home_states_golden_test.dart test/goldens/search_scan_golden_test.dart test/goldens/favorites_golden_test.dart test/goldens/nav_drawers_golden_test.dart test/goldens/add_product_success_golden_test.dart test/goldens/review_next_golden_test.dart test/goldens/review_all_clear_golden_test.dart`
Expected: all pass.

- [ ] **Step 4: Run the full golden suite**

Run: `$HOME/development/flutter/bin/flutter test --tags golden`
Expected: all pass, with the same test count as Step 2 (205 per `docs/testing/goldens.md`) and 0 failures.

- [ ] **Step 5: Check that only the expected files changed**

Run: `git -C <repo> status --short`
Expected entries, and nothing else:
- ` M app/lib/widgets/brand_app_bar.dart`
- ` M app/lib/screens/review_all_clear_screen.dart`
- ` M app/test/widgets/widgets/brand_app_bar_test.dart`
- ` M app/test/goldens/images/<name>.png`, only names from the table above (≤ 44)
- `?? docs/superpowers/plans/2026-12-20-issue-557-brand-bar-surface.md`

If any other PNG or file appears (e.g. `admin_brands__*`, `dialog_*`, `community_hub__*`, `pubspec.lock`), STOP and investigate. Do not commit it. `app/test/goldens/failures/` is git-ignored. Delete it after the PR is open.

- [ ] **Step 6: Glossary: correct the app-bar surface tokens**

In `_components-glossary.md` `## app-bar`:
- `### Structure`, replace the line
  `- Background: \`#FFFFFF\` (white), \`elevation: 0\` (no shadow in resting state; may add 2 pt shadow on scroll).`
  with
  `- Background: \`#FFFFFF\` (white), \`elevation: 0\` (no shadow in resting state; may add 2 pt shadow on scroll). Brand bar: 1 pt bottom hairline (#557).`
- `### Token references`, replace the line
  `- Background: \`AppColors.surface\` or \`Colors.white\`.`
  with
  `- Background: \`surfaceContainerLowest\` (\`#FFFFFF\` in light), from the theme's \`appBarTheme\`; dark uses the theme's \`surfaceContainerLow\`. Not \`AppColors.surface\`, which is \`#F8F9FA\`. Brand-bar bottom hairline: 1 pt \`colorScheme.outlineVariant\` (#557). Per-screen renderings (\`#E2E8F0\` / \`#F1F5F9\` borders, review-next's \`#F8FAFC\` + \`shadow-sm\`, community-hub's \`elevation: 1\`) are Stitch chrome resolved here.`

- [ ] **Step 7: index.md: rows whose bar changed only**

In `docs/superpowers/specs/2026-05-19-stitch-screens/index.md`, make these exact replacements (each anchor occurs once unless noted):

1. Row 1 home-dashboard: `· golden (#437): \`home_dashboard_golden_test.dart\`) |` → `· golden (#437): \`home_dashboard_golden_test.dart\`; #557 brand bar white (\`surfaceContainerLowest\`) + 1 pt \`outlineVariant\` bottom hairline per the glossary, goldens regenerated) |`
2. Row 2 search-scan: `divergence #470 (#469 shell brand bar fixed) |` → `divergence #470 (#469 shell brand bar fixed; #557 brand bar white + 1 pt hairline, goldens regenerated) |`
3. Row 10 add-product-success: `#474 resolved (DD-8 brand bar + avatar, title no longer centred; goldens regenerated) |` → `#474 resolved (DD-8 brand bar + avatar, title no longer centred; goldens regenerated); #557 brand bar white + 1 pt hairline (goldens regenerated) |`
4. Row 11 community-hub: `` `community_hub_golden_test.dart`, divergence #475 | `` → `` `community_hub_golden_test.dart`, divergence #475; #557 the shell brand bar over this tab is white + 1 pt hairline (the hub golden has no bar, unchanged) | ``
5. Rows 13 + 14 (review-next, review-all-clear). This anchor occurs **exactly twice**, so use `replace_all`: `the bar is now the shared grey \`surfaceContainer\` instead of the spec's white, tracked for all brand bars in #557)` → `#557 resolved: the bar is the spec's white (\`surfaceContainerLowest\`, via the theme's \`appBarTheme\`) with a 1 pt \`outlineVariant\` bottom hairline, goldens regenerated)`
6. Row 20 nav-drawer-user: `` `nav_drawers_golden_test.dart` | `6e8f8bcbe71548b0a7f1bf6920de7343` `` → `` `nav_drawers_golden_test.dart` (#557: regenerated for the white shell brand bar behind the scrim) | `6e8f8bcbe71548b0a7f1bf6920de7343` ``
7. Row 21 nav-drawer-admin: `` `nav_drawers_golden_test.dart`, divergence #480 | `` → `` `nav_drawers_golden_test.dart`, divergence #480 (#557: regenerated for the white shell brand bar behind the scrim) | ``
8. FavoritesScreen empty row: `` `favorites_golden_test.dart` | `426bcc95dca14bf0ae93c4500a1f306c` `` → `` `favorites_golden_test.dart` (#557 brand bar white + 1 pt hairline, regenerated) | `426bcc95dca14bf0ae93c4500a1f306c` ``
9. FavoritesScreen list row: `` `favorites_golden_test.dart` (#469 shell brand bar fixed) | `` → `` `favorites_golden_test.dart` (#469 shell brand bar fixed; #557 white + 1 pt hairline, regenerated) | ``

Do not touch rows 6–9 (#553) or 22 (#561).

- [ ] **Step 8: Path hygiene**

Run: `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs`
Expected: no output.

- [ ] **Step 9: Drift check (one command each)**

1. `git -C <repo> fetch origin`
2. `git -C <repo> log origin/master..HEAD --oneline`. Expected: empty, since nothing is committed yet. Any line is a foreign commit: STOP.
3. `git -C <repo> log HEAD..origin/master --oneline`. If master moved, note the commits. After committing (Step 10), run `git -C <repo> rebase origin/master` (the branch is not pushed yet, so this is not a force-push). Then re-run Task 1 Step 6 (analyze + tests) and Task 2 Step 4 (goldens). If master touched `brand_app_bar.dart` or any golden in the table, regenerate those files again (Step 3) and re-check Step 5.

- [ ] **Step 10: Commit**

Run: `git -C <repo> add app/lib/widgets/brand_app_bar.dart app/lib/screens/review_all_clear_screen.dart app/test/widgets/widgets/brand_app_bar_test.dart app/test/goldens/images docs/superpowers/specs/2026-05-19-stitch-screens/_components-glossary.md docs/superpowers/specs/2026-05-19-stitch-screens/index.md docs/superpowers/plans/2026-12-20-issue-557-brand-bar-surface.md`

Then: `git -C <repo> commit -m "fix(brand-bar): white surface with a 1 pt bottom hairline (#557)" -m "BrandAppBar no longer overrides the app-bar background with surfaceContainer (#EDEEEF). It takes the theme's appBarTheme surface (white surfaceContainerLowest in light, surfaceContainerLow in dark) like the detail and wizard bars, and draws a 1 pt colorScheme.outlineVariant bottom border, per _components-glossary.md#app-bar. Regenerated the home, scan, favorites, drawer, add-product-success, review-next and review-all-clear goldens; corrected the glossary token line and the index.md rows." -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"`

Then: `git -C <repo> log origin/master..HEAD --oneline`. Expected: exactly this one commit.

- [ ] **Step 11: Push**

Run: `git -C <repo> push -u origin agent/issue-557-brand-bar-surface`

- [ ] **Step 12: Open the PR**

Write the body to a file **outside the repo** (the session scratchpad). Contents:
- `Closes #557`
- Summary: the surface comes from the theme `appBarTheme` (light `surfaceContainerLowest` `#FFFFFF`, dark `surfaceContainerLow`), there is a 1 pt `colorScheme.outlineVariant` bottom border, and no hex in `lib/`. Explain why the theme default is used and not a hard-coded `surfaceContainerLowest` (dark `#0C0F11` would be darker than the page). Explain why `outlineVariant` (the app-wide hairline token, glossary M3 mapping). Per-screen `#F8FAFC` + `shadow-sm` is Stitch chrome resolved through the glossary. Mention the glossary token-line correction.
- Regenerated goldens, listed by name from the Task 2 table (44, or the actual count from Step 5). Note that `community_hub`, `admin_brands`, `dialog_*` and `add_product__*` are unchanged.
- Before/after: per `docs/testing/goldens.md`, point reviewers to GitHub's rich image diff for each PNG in this PR's "Files changed" tab: grey `#EDEEEF` bar before, white bar with a hairline after.
- Results: `flutter analyze lib test`: No issues found. `flutter test --exclude-tags golden`: all passed (give the count). `flutter test --tags golden`: all passed (give the count).
- Conflict note: #561 edits `brand_app_bar.dart` next to the removed line, so a textual conflict is expected. Whichever PR merges second regenerates the `admin_brands__*` + `dialog_brand_delete__*` goldens.
- Last line: `🤖 Generated with [Claude Code](https://claude.com/claude-code)`

Run: `gh pr create --base master --repo Maortz/allergy-detector --head agent/issue-557-brand-bar-surface --title "fix(brand-bar): white surface with a 1 pt bottom hairline (#557)" --body-file <scratchpad>/pr-557-body.md`
Expected: prints the PR URL.

- [ ] **Step 13: Comment on the issue and release the claim**

1. `gh issue comment 557 --repo Maortz/allergy-detector --body "Implemented in <PR URL>: BrandAppBar takes the theme app-bar surface (white in light) with a 1 pt outlineVariant bottom hairline; brand-bar goldens regenerated."`
2. `gh issue edit 557 --repo Maortz/allergy-detector --remove-label agent-in-progress`
3. Delete `app/test/goldens/failures/` if present: `rm -rf <repo>/app/test/goldens/failures`
