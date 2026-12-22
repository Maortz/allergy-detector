# Admin drawer opens from the RTL right edge (#480) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Under RTL the admin navigation drawer slides in from the right edge, the same side as the user drawer, on every screen that hosts it, with exactly one menu button that opens it.

**Architecture:** Flutter's `Scaffold.drawer` slot opens from the *start* edge, which is the right edge under RTL. `Scaffold.endDrawer` opens from the left under RTL, and that is the bug. Three hosts mount `AdminNavigationDrawer` on `endDrawer` today: `MainContainer` (root admin shell), `AdminBrandsScreen` (pushed) and `AdminDestinationScaffold` (the five pushed Tier-3 screens). All three move it to `drawer:`. `MainContainer` then picks the variant with one `drawer:` expression (admin drawer or user drawer) and drops `endDrawer:`. The menu buttons already avoid duplicate hamburgers: `BrandAppBar` already prefers `drawer` (`hasDrawer` → `openDrawer()`), and both app bars set `automaticallyImplyLeading: false` plus a non-null `actions`, so `AppBar` injects neither a `DrawerButton` nor an `EndDrawerButton`. `AdminDestinationScaffold`'s menu changes from `openEndDrawer()` to `openDrawer()`. The spec wording that names `Scaffold.endDrawer` is fixed to match the maintainer decision.

**Tech Stack:** Flutter 3.47.7 / Dart, `flutter_test` widget tests, golden tests (`app/test/goldens/`).

**Spec:** `docs/superpowers/specs/2026-05-19-stitch-screens/nav-drawer-admin.md` §1 ("slides in from the right edge"), §2 ("anchored to the right edge", same proportions as `nav-drawer-user.md §2`), §5.1. Issue: GitHub #480. **Maintainer decision (2026-12-21, last comment on #480):** the admin drawer opens from the **right edge** under RTL; the spec's `Scaffold.endDrawer` is an implementation detail to change, not a requirement; fix the spec wording to match.

**Repo root and worktree:** `<repo>` is the repository root. The worktree `<repo>/.claude/worktrees/issue-480` already exists on branch `agent/issue-480-admin-drawer-right-edge`, created from `origin/master` at `57731ac`. Do **not** switch branches in the main checkout. Do all work inside the worktree. Execution starts at Task 1. Address files through `git -C <repo>/.claude/worktrees/issue-480 …` and `env -C <repo>/.claude/worktrees/issue-480/app …`. Flutter binary: `$HOME/development/flutter/bin/flutter`.

**Plan file:** this plan is saved in the worktree but **not committed yet**. The repo convention is to commit plans with their change (see `docs/superpowers/plans/` on master), so Task 3 commits it with the code.

## Global Constraints

- Run exactly **one shell command per Bash call**: no `&&`, `;`, or pipes. Each verify step below is its own command.
- Hebrew, RTL-only app. Never add LTR test variants.
- The admin drawer opens from the **right** edge under RTL, on `MainContainer`, `AdminBrandsScreen` and all five Tier-3 admin screens. Mechanism: `Scaffold.drawer` + `openDrawer()`. No admin host keeps an `endDrawer`.
- Exactly one menu button per admin screen, tooltip `'תפריט'`, E2E key `AppKeys.navMenu`, on the RTL trailing (left) side. No `DrawerButton`, `EndDrawerButton` or implied `BackButton` on an admin host.
- The admin chrome stays gated on `AdminBrandsScreen` (#504): no drawer, no menu, no edge swipe while the admin check is pending or denied.
- Theme tokens only (`AppColors`/`colorScheme`, `AppTypography`, `AppSpacing`), `const` where possible. No new state, so nothing new to dispose.
- Goldens: regenerate **only** `drawer_admin__open__{light,dark}__{phone,wide}.png`. Do **not** touch `product_details__*` or `active_search__*` goldens (open PR #572 regenerates them) or any other image.
- `index.md`: edit only rows 21 (`nav-drawer-admin`), 22 (`admin-trusted-brands`) and the five Tier-3 admin rows (`AdminDashboardScreen` … `CommunityManagementScreen`). Do **not** touch the settings rows (#478 is next and edits them) or the product-details / active-search rows (#572).
- Do NOT run the E2E runner (`scripts/e2e/run.sh`, `just e2e-*`) and do not touch the local Supabase stack. The PR body says E2E was skipped.
- Every commit message ends with exactly `Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>` (Sonnet, not Opus). Verify with `git log -1 --format=%B` before pushing.
- The PR body ends with `🤖 Generated with [Claude Code](https://claude.com/claude-code)`.
- Never merge, approve, force-push or push to master. Never write a bare `@name` in GitHub text (use backticks).
- Never write an absolute local path in any committed or published text: write `<repo>` and `$HOME/development/flutter/bin/flutter`.

## Review Focus

1. **A second hamburger comes back.** Moving to `drawer:` makes `AppBar` want to inject a leading `DrawerButton` whenever `automaticallyImplyLeading` is true and `leading` is null. Both app bars set it to false. Pinned in Task 1: `find.byType(DrawerButton)` and `find.byType(EndDrawerButton)` find nothing on `MainContainer` (admin), on the Tier-3 screens and on `AdminBrandsScreen`, and `find.byIcon(Icons.menu)` finds one widget on the pushed admin screens.
2. **The menu opens nothing.** `AdminDestinationScaffold` called `openEndDrawer()`. On a Scaffold with no end drawer that silently does nothing. Pinned: tapping `'תפריט'` makes `ScaffoldState.isDrawerOpen` true and shows `AdminNavigationDrawer`, for all five Tier-3 screens, `AdminBrandsScreen` and `MainContainer`.
3. **The drawer still sits on the left.** A slot can be "drawer" and still render on the left if no RTL `Directionality` is above the Scaffold. Pinned geometrically: after opening, the `Drawer` rect's `right` equals the screen width and its `left` is greater than 0.
4. **Gate leak on `AdminBrandsScreen` (#504).** The denied/pending gate must build no `drawer` either, and the edge swipe that would now open it comes from the **right** edge. Pinned: `expectNoAdminChrome` checks `drawer` and `endDrawer` are null, and the denied test swipes from the right edge leftwards.
5. **Wrong variant for the role.** `MainContainer` now feeds both variants through one slot. Pinned: admin → `AdminNavigationDrawer` and no `DrawerUserScreen`; non-admin → `DrawerUserScreen` and no `AdminNavigationDrawer`; both open from the right edge.

## Shared-file check (done at plan time)

- Open PRs: #572 (`agent/issue-559-detail-bar-title`) edits `index.md` rows 3, 4, 5 and `product-details-caution`, and the `product_details__*` / `active_search__*` goldens. #396 edits pipeline/docker files only. This plan edits other `index.md` rows and only `drawer_admin__*` goldens, so the conflict risk is low (both PRs touch `index.md`, different lines).
- `app/test/a11y/ux_guidelines_test.dart` and `ux_known_issues.dart`: no reference to #480 or `endDrawer`; **no edits**.
- No DD number is needed.
- `app/integration_test/support/pages/admin_page.dart` opens the admin drawer by tapping `AppKeys.navMenu`, so no E2E page object changes.

---

### Task 1: Mount the admin drawer on `Scaffold.drawer` in all three hosts

**Files:**
- Modify: `app/lib/screens/main_container.dart` (doc comment at line 362; `drawer:`/`endDrawer:` at lines 507-533)
- Modify: `app/lib/screens/admin_brands_screen.dart` (comment at lines 186-192; `endDrawer:` at line 199)
- Modify: `app/lib/screens/admin_destination_screen.dart` (class doc line 12; comment lines 81-87; `openEndDrawer()` line 104; `endDrawer:` line 111)
- Modify: `app/lib/screens/admin_navigation_drawer.dart` (class doc lines 25-29, comment only)
- Modify: `app/lib/widgets/brand_app_bar.dart` (class doc lines 17-21, comment only; code unchanged)
- Test: `app/test/widgets/screens/main_container_drawer_gating_test.dart`, `app/test/widgets/screens/admin_destination_menu_test.dart`, `app/test/widgets/screens/admin_brands_chrome_test.dart`, `app/test/widgets/screens/admin_brands_screen_test.dart`, `app/test/widgets/screens/tier3_admin_destinations_test.dart`, `app/test/widgets/screens/admin_navigation_drawer_test.dart`, `app/test/widgets/widgets/brand_app_bar_test.dart`

**Interfaces:**
- Consumes: `AdminNavigationDrawer({String? adminName, required ValueChanged<AdminDrawerDestination> onDestinationSelected, required VoidCallback onLogout, AdminDrawerDestination? activeDestination, String? appVersion})` (unchanged).
- Produces: no public API change. After this task no admin host has an `endDrawer`; every admin host has `Scaffold.drawer` = `AdminNavigationDrawer`.

- [ ] **Step 1: Baseline.** Run `env -C <repo>/.claude/worktrees/issue-480/app $HOME/development/flutter/bin/flutter pub get`. Expected: exit 0. Then run `env -C <repo>/.claude/worktrees/issue-480/app $HOME/development/flutter/bin/flutter test --tags golden`. Expected: `All tests passed!` on the untouched tree. Record the count. If anything fails here, STOP: the baseline is broken and is not this issue's to fix.

- [ ] **Step 2: Write the failing tests.** Edit each test file as follows.

  **a) `main_container_drawer_gating_test.dart`** — replace the admin test (lines 31-46) and add the edge check to the non-admin test:

  ```dart
      testWidgets(
          'admin: menu opens the admin drawer from the RTL right edge (#480)',
          (tester) async {
        await _pumpHost(tester, isAdmin: true);
        expect(find.byType(DrawerButton), findsNothing);
        expect(find.byType(EndDrawerButton), findsNothing);

        // BrandAppBar renders a single menu button (#469); .first is kept for robustness.
        await tester.tap(find.byIcon(Icons.menu).first);
        for (var i = 0; i < 20; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }

        final state = tester.firstState<ScaffoldState>(find.byType(Scaffold));
        expect(state.isDrawerOpen, isTrue);
        expect(state.hasEndDrawer, isFalse);
        expect(find.byType(AdminNavigationDrawer), findsOneWidget);
        expect(find.byType(DrawerUserScreen), findsNothing);
        final drawer = tester.getRect(find.byType(Drawer));
        expect(drawer.right, moreOrLessEquals(440));
        expect(drawer.left, greaterThan(0));
      });
  ```

  In the non-admin test, after `expect(find.byType(AdminNavigationDrawer), findsNothing);` add:

  ```dart
        // Same side as the admin drawer (nav-drawer-user.md §2).
        expect(tester.getRect(find.byType(Drawer)).right, moreOrLessEquals(440));
  ```

  **b) `admin_destination_menu_test.dart`** — doc comment line 8: "opens the admin end drawer" → "opens the admin drawer from the RTL right edge (#480)". In `shows exactly one menu button and no back button` add `expect(find.byType(DrawerButton), findsNothing);` after the `EndDrawerButton` line. Replace the third test with:

  ```dart
        testWidgets('tapping the menu opens the admin drawer from the right edge',
            (tester) async {
          await _pumpPushed(tester, entry.value());
          expect(find.byType(AdminNavigationDrawer), findsNothing);

          await tester.tap(find.byTooltip('תפריט'));
          await tester.pumpAndSettle();

          expect(find.byType(AdminNavigationDrawer), findsOneWidget);
          final state =
              tester.firstState<ScaffoldState>(find.byType(Scaffold));
          expect(state.isDrawerOpen, isTrue);
          expect(state.hasEndDrawer, isFalse);
          final drawer = tester.getRect(find.byType(Drawer));
          expect(drawer.right, moreOrLessEquals(440));
          expect(drawer.left, greaterThan(0));
        });
  ```

  **c) `admin_brands_chrome_test.dart`** — replace `the single menu button opens the admin drawer` (lines 73-81) with:

  ```dart
    testWidgets(
        'the single menu button opens the admin drawer from the RTL right '
        'edge (#480)', (tester) async {
      await _pump(tester);
      expect(find.byType(DrawerButton), findsNothing);
      expect(find.byType(EndDrawerButton), findsNothing);

      await tester.tap(find.byIcon(Icons.menu));
      await tester.pumpAndSettle();
      final scaffold = tester.state<ScaffoldState>(find.byType(Scaffold).first);
      expect(scaffold.isDrawerOpen, isTrue);
      expect(scaffold.hasEndDrawer, isFalse);
      final screen = tester.getRect(find.byType(Scaffold).first);
      final drawer = tester.getRect(find.byType(Drawer));
      expect(drawer.right, moreOrLessEquals(screen.right));
      expect(drawer.left, greaterThan(screen.left));
    });
  ```

  **d) `admin_brands_screen_test.dart`** — comment at line 317: "no end drawer" → "no drawer". `expectNoAdminChrome` becomes:

  ```dart
      void expectNoAdminChrome(WidgetTester tester) {
        expect(scaffoldOf(tester).drawer, isNull);
        expect(scaffoldOf(tester).endDrawer, isNull);
        expect(find.byIcon(Icons.menu), findsNothing);
        expect(find.byType(DrawerButton), findsNothing);
        expect(find.byType(EndDrawerButton), findsNothing);
        expect(find.byType(AdminNavigationDrawer), findsNothing);
      }
  ```

  In `builds no admin drawer or menu button when denied`, replace the swipe (lines 351-355) with a swipe from the right edge, where the drawer opens under RTL:

  ```dart
        // An edge swipe from the RTL start (right) edge opens nothing either.
        await tester.dragFrom(
          tester.getTopRight(find.byType(Scaffold).first) + const Offset(-5, 300),
          const Offset(-300, 0),
        );
  ```

  In `an admin gets the drawer, opened from the menu button`, replace line 380 with:

  ```dart
        expect(scaffoldOf(tester).drawer, isA<AdminNavigationDrawer>());
        expect(scaffoldOf(tester).endDrawer, isNull);
  ```

  **e) `tier3_admin_destinations_test.dart`** — line 36 comment: "Admin drawer mounts on endDrawer (RTL trailing edge)" → "Admin drawer mounts on the `drawer` slot (RTL right edge, #480)". Lines 39 and 108: `.openEndDrawer()` → `.openDrawer()`. Line 107 comment: "inside the endDrawer" → "inside the drawer".

  **f) `admin_navigation_drawer_test.dart`** — the host mounts the widget the way production does. In `pumpOpened`, wrap the `Scaffold` in `Directionality(textDirection: TextDirection.rtl, child: …)`, change `endDrawer:` to `drawer:`, and `openEndDrawer()` to `openDrawer()`. Replace the first test with:

  ```dart
      testWidgets('mounts on the drawer slot, RTL right edge (#480)',
          (tester) async {
        await pumpOpened(tester);

        final state = tester.firstState<ScaffoldState>(find.byType(Scaffold));
        expect(state.hasDrawer, isTrue);
        expect(state.isDrawerOpen, isTrue);
        final screen = tester.getRect(find.byType(Scaffold));
        expect(tester.getRect(find.byType(Drawer)).right,
            moreOrLessEquals(screen.right));
      });
  ```

  (This file tests a host, not production code, so it passes before Step 4. That is expected.)

  **g) `brand_app_bar_test.dart`** — rename the test at line 89 to `'menu falls back to the end drawer when the Scaffold has only one, single hamburger'` (no admin host uses `endDrawer` any more; the generic fallback stays). Body unchanged.

- [ ] **Step 3: Run the tests and confirm they fail.** Run:
  `env -C <repo>/.claude/worktrees/issue-480/app $HOME/development/flutter/bin/flutter test test/widgets/screens/main_container_drawer_gating_test.dart test/widgets/screens/admin_destination_menu_test.dart test/widgets/screens/admin_brands_chrome_test.dart test/widgets/screens/admin_brands_screen_test.dart test/widgets/screens/tier3_admin_destinations_test.dart test/widgets/screens/admin_navigation_drawer_test.dart test/widgets/widgets/brand_app_bar_test.dart`
  Expected: FAIL. The admin `MainContainer` test fails on `isDrawerOpen` (the end drawer opened). The five `tapping the menu opens the admin drawer from the right edge` tests fail on `isDrawerOpen`. The `AdminBrandsScreen` chrome test fails on `isDrawerOpen`; `an admin gets the drawer…` fails on `.drawer isA<AdminNavigationDrawer>`. The Tier-3 routing tests fail with "zero widgets with text" (`openDrawer()` on a Scaffold that only has an end drawer opens nothing). `admin_navigation_drawer_test.dart` and `brand_app_bar_test.dart` pass.

- [ ] **Step 4: Implement.**
  - `main_container.dart`: replace the separate `drawer:` and `endDrawer:` arguments with one `drawer:` argument. Keep both branches' arguments and inline comments exactly as they are today:
    ```dart
            // Both variants use the `drawer` slot, so under RTL each slides in
            // from the right edge (nav-drawer-user.md §2, nav-drawer-admin.md
            // §1, #480). An admin never sees the user drawer.
            drawer: widget.userProfile.isAdmin
                ? AdminNavigationDrawer(/* today's endDrawer arguments */)
                : Drawer(child: DrawerUserScreen(/* today's arguments */)),
    ```
    Delete the `endDrawer:` argument. In the `_onAdminDestinationSelected` doc comment (line 362), change "(MainContainer's own endDrawer)" to "(MainContainer's own drawer)".
  - `admin_brands_screen.dart`: `endDrawer: isAdmin ? AdminNavigationDrawer(…) : null` → `drawer: isAdmin ? AdminNavigationDrawer(…) : null` (arguments unchanged). Replace the comment block at lines 186-192 with:
    ```dart
          // TB2 / DD-8 (#481): the shared brand bar — "בטוח לאכול", one menu
          // button and the avatar. BrandAppBar shows the menu only when the
          // Scaffold has a drawer, so it stays gated with the drawer below
          // (#504), and it suppresses the AppBar's own drawer buttons. The
          // admin drawer uses the `drawer` slot, so it slides in from the RTL
          // right edge (#480).
          // While the gate is pending or denied there is no drawer to leave by,
          // so a pushed route keeps its back button (review on #561).
    ```
  - `admin_destination_screen.dart`: `endDrawer: AdminNavigationDrawer(` → `drawer: AdminNavigationDrawer(`; `Scaffold.of(context).openEndDrawer()` → `Scaffold.of(context).openDrawer()`. Class doc line 12: "(one trailing menu → endDrawer, #562)" → "(one trailing menu → drawer, #562, right edge #480)". Replace the comment at lines 81-87 with:
    ```dart
          // #562: one menu control. Setting `actions` stops AppBar from
          // injecting an EndDrawerButton, and `automaticallyImplyLeading:
          // false` stops both a leading DrawerButton and the implied back
          // button on this pushed route (the drawer is the way out, as on
          // AdminBrandsScreen #561). The menu sits on the RTL trailing (left)
          // side per _components-glossary.md#app-bar and opens the `drawer`,
          // which slides in from the RTL right edge (#480).
    ```
  - `admin_navigation_drawer.dart`: replace the class doc (lines 25-29) with:
    ```dart
    /// Right-anchored admin drawer (RTL). Callers mount it on the
    /// `Scaffold.drawer` slot when `UserProfile.isAdmin == true`: under RTL the
    /// drawer slot is the start edge, so it slides in from the right, the same
    /// side as the user drawer (nav-drawer-admin.md §1, §5.1; #480).
    /// `Scaffold.endDrawer` would slide in from the left under RTL.
    ```
  - `brand_app_bar.dart`: code unchanged. Replace the doc lines 17-21 with:
    ```dart
    /// The menu opens the enclosing [Scaffold]'s `drawer` (the user and the
    /// admin drawer both use that slot, so under RTL they slide in from the
    /// right, #480), falling back to its `endDrawer` if that is all it has. It
    /// is shown only when the [Scaffold] has one of the two, so a pushed route
    /// with no drawer (e.g. Add Product Success, #474) shows brand + avatar
    /// without a dead button. Because [AppBar.actions] is set and
    /// `automaticallyImplyLeading` is false, the [AppBar] injects no second
    /// drawer or end-drawer button.
    ```

- [ ] **Step 5: Run the tests and confirm they pass.** Run the same command as Step 3. Expected: `All tests passed!`.

- [ ] **Step 6: Confirm no admin host keeps an end drawer.** Run `git -C <repo>/.claude/worktrees/issue-480 grep -n -e "endDrawer:" -e "openEndDrawer" -- app/lib`. Expected: only `app/lib/widgets/brand_app_bar.dart` (the generic `openEndDrawer()` fallback). Nothing in `main_container.dart`, `admin_brands_screen.dart` or `admin_destination_screen.dart`.

---

### Task 2: Regenerate only the admin-drawer goldens

**Files:**
- Modify: `app/test/goldens/nav_drawers_golden_test.dart` (doc lines 13-14; divergence line 26)
- Modify: `app/test/goldens/support/golden_hosts.dart` (doc line 26), `app/test/goldens/support/golden_fixtures.dart` (doc line 213)
- Modify (binary): `app/test/goldens/images/drawer_admin__open__light__phone.png`, `drawer_admin__open__dark__phone.png`, `drawer_admin__open__light__wide.png`, `drawer_admin__open__dark__wide.png`

**Interfaces:**
- Consumes: Task 1 (admin drawer on `drawer:`).
- Produces: the four regenerated PNGs, listed in the PR body.

- [ ] **Step 1: Update the golden comments.**
  - `nav_drawers_golden_test.dart` doc (lines 13-14): "the user profile opens `drawer`, the admin opens `endDrawer`." → "the user and the admin profile both open `drawer`, from the RTL right edge (#480)." Delete line 26 (`// divergence: #480 admin drawer opens from the left edge under RTL.`).
  - `golden_hosts.dart` line 26: "Opens the user drawer / admin end-drawer via" → "Opens the user or admin drawer via".
  - `golden_fixtures.dart` line 213: "opens the admin end-drawer" → "opens the admin drawer".

- [ ] **Step 2: Run the goldens and confirm exactly the expected failures.** Run `env -C <repo>/.claude/worktrees/issue-480/app $HOME/development/flutter/bin/flutter test --tags golden`. Expected: exactly four failures, `drawer_admin__open__light__phone`, `drawer_admin__open__dark__phone`, `drawer_admin__open__light__wide`, `drawer_admin__open__dark__wide`; every other golden passes. If any other golden fails, STOP and diagnose (`superpowers:systematic-debugging`); never regenerate an unexplained diff.

- [ ] **Step 3: Inspect the new render.** Open `<repo>/.claude/worktrees/issue-480/app/test/goldens/failures/drawer_admin__open__light__phone_testImage.png` with the Read tool (it shows images). Expected: the admin drawer panel is against the **right** edge, the scrim on the left, and the drawer's rounded corners on its inner (left) side. Compare with `app/test/goldens/images/drawer_user__open__light__phone.png`: the two drawers sit on the same side.

- [ ] **Step 4: Delete the failure images.** Run `rm -r <repo>/.claude/worktrees/issue-480/app/test/goldens/failures`. (git-ignored scratch output, per `docs/testing/goldens.md`.)

- [ ] **Step 5: Regenerate the drawer golden file.** Run `env -C <repo>/.claude/worktrees/issue-480/app $HOME/development/flutter/bin/flutter test --update-goldens test/goldens/nav_drawers_golden_test.dart`. Expected: exit 0.

- [ ] **Step 6: Check which images changed.** Run `git -C <repo>/.claude/worktrees/issue-480 status --short -- app/test/goldens/images`. Expected: exactly the four `drawer_admin__open__*` PNGs as ` M`. If any `drawer_user__*` PNG shows up, restore it with `git -C <repo>/.claude/worktrees/issue-480 checkout -- app/test/goldens/images/<that file>` (one command per file); the user drawer did not change.

- [ ] **Step 7: Re-run the goldens.** Run `env -C <repo>/.claude/worktrees/issue-480/app $HOME/development/flutter/bin/flutter test --tags golden`. Expected: `All tests passed!`, same count as Task 1 Step 1. Record the count.

---

### Task 3: Spec and tracker docs, full verification, commit, PR, release the claim

**Files:**
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/nav-drawer-admin.md` (§1 lines 12-15, §5.1 lines 160-165, §6 lines 198 and 238, new §7.9 at the end)
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` (row 21 at line 45, row 22 at line 46, Tier-3 rows at lines 125-129)
- Commit: everything from Tasks 1-2, the two docs, and this plan file

**Interfaces:**
- Consumes: Tasks 1-2.
- Produces: branch `agent/issue-480-admin-drawer-right-edge` pushed, a PR against `master`, claim released, worktree removed.

- [ ] **Step 1 (A6): Fix the contradictory wording in `nav-drawer-admin.md`.** Use the Edit tool, one edit at a time.
  - §1, old:
    ```
    the screen (RTL convention, `Scaffold.endDrawer`). The rest of the screen dims
    ```
    new:
    ```
    the screen (RTL convention). In Flutter that is the `Scaffold.drawer` slot,
    which opens from the start edge (the right edge under RTL);
    `Scaffold.endDrawer` would open from the left (#480). The rest of the screen dims
    ```
  - §5.1, old (lines 160-165):
    ```
    Identical mechanism to the user drawer (see `nav-drawer-user.md §5.1`):
    `Scaffold.of(context).openEndDrawer()`, scrim tap or right-swipe to close.

    The admin drawer is only mounted when the authenticated user has admin role;
    the `Scaffold.endDrawer` parameter receives `AdminNavigationDrawer` instead
    of `UserNavigationDrawer` (role switching happens at `AppShell` level — see §6).
    ```
    new:
    ```
    Opens from the right edge under RTL, the same side as the user drawer. The
    drawer is mounted on `Scaffold.drawer` and opened with
    `Scaffold.of(context).openDrawer()` (the app-bar `menu` button) or an edge
    swipe from the right; scrim tap or right-swipe closes it (#480).

    The admin drawer is only mounted when the authenticated user has admin role;
    the `Scaffold.drawer` parameter receives `AdminNavigationDrawer` instead
    of the user drawer (role switching happens at `AppShell` level — see §6).
    ```
  - §6 doc line: `/// Mounted as Scaffold.endDrawer when AdminProfile.isAdmin == true.` → `/// Mounted as Scaffold.drawer (RTL: right edge) when AdminProfile.isAdmin == true.`
  - §6 pseudocode: `endDrawer: userProfile.isAdmin` → `drawer: userProfile.isAdmin`.
  - Append at the end of the file (after the §7.8 "Priority / quick wins" paragraph, one blank line before):
    ```
    ### 7.9 Drawer side — resolved (#480)

    Maintainer decision 2026-12-21: the admin drawer opens from the **right edge**
    under RTL, the same side as the user drawer. In Flutter that is the
    `Scaffold.drawer` slot (start edge = right under RTL); `Scaffold.endDrawer`
    opens from the left under RTL. Earlier wording that named `endDrawer`
    (including DA7 in §7.8) was an implementation detail and is superseded.
    `MainContainer`, `AdminBrandsScreen` and `AdminDestinationScaffold` mount
    `AdminNavigationDrawer` on `drawer:`, and their single app-bar `menu` button
    calls `openDrawer()`.
    ```
  Check: `git -C <repo>/.claude/worktrees/issue-480 grep -n -e "endDrawer" -- docs/superpowers/specs/2026-05-19-stitch-screens/nav-drawer-admin.md` prints only the new §1 sentence, the DA7 row and its "Priority / quick wins" line (both historical, §7.8), and the new §7.9.

- [ ] **Step 2 (A6): Update `index.md`, affected rows only.** Code stays ✓ everywhere. Use the Edit tool.
  - Row 21 (`nav-drawer-admin`), V-Spec note + V-Art ⚠ → ✓ (#480 was the only recorded divergence). Old:
    `` RLS policies on `brands`) | ⚠ (V-Art 2026-06-14: matches the Stitch art ``
    New:
    `` RLS policies on `brands`; #480: mounted on the `Scaffold.drawer` slot in `MainContainer`, `AdminBrandsScreen` and `AdminDestinationScaffold`, so it slides in from the RTL right edge like the user drawer (§1/§5.1 wording fixed, §7.9)) | ✓ (V-Art 2026-06-14: matches the Stitch art ``
  - Row 21, golden note. Old:
    `` `nav_drawers_golden_test.dart`, divergence #480 (#557: regenerated for the white shell brand bar behind the scrim) ``
    New:
    `` `nav_drawers_golden_test.dart` (#557: regenerated for the white shell brand bar behind the scrim); #480 resolved — the admin drawer opens from the right edge, `drawer_admin__open__*` goldens regenerated ``
  - Row 22 (`admin-trusted-brands`), V-Spec. Old:
    `E2E ADM-01 (pushed screen) un-skipped) | ⚠ (V-Art 2026-06-15, #222`
    New:
    `` E2E ADM-01 (pushed screen) un-skipped; #480: the admin drawer moved from `endDrawer` to the `drawer` slot, so it slides in from the RTL right edge) | ⚠ (V-Art 2026-06-15, #222 ``
  - Row 22, V-Art. Old: `gated with the admin endDrawer, + avatar` New: `gated with the admin drawer (right edge, #480), + avatar`
  - Tier-3 rows 125-129, V-Spec: Edit with `replace_all: true`. Old: `` tagged `AppKeys.navMenu`, opens the admin endDrawer; `` New: `` tagged `AppKeys.navMenu`, opens the admin drawer (the `drawer` slot since #480, so it slides in from the RTL right edge); ``

  Checks (one command each):
  - `git -C <repo>/.claude/worktrees/issue-480 grep -c -e "opens the admin drawer (the" -- docs/superpowers/specs/2026-05-19-stitch-screens/index.md` → `…index.md:5`
  - `git -C <repo>/.claude/worktrees/issue-480 grep -c -e "#480" -- docs/superpowers/specs/2026-05-19-stitch-screens/index.md` → `…index.md:7` (`-c` counts lines: row 21, row 22 and the five Tier-3 rows)
  - `git -C <repo>/.claude/worktrees/issue-480 grep -c -e "admin endDrawer" -- docs/superpowers/specs/2026-05-19-stitch-screens/index.md` → no output (exit 1: no line still says the admin drawer is the endDrawer)
  - `git -C <repo>/.claude/worktrees/issue-480 diff --stat -- docs/superpowers/specs/2026-05-19-stitch-screens/index.md` → `1 file changed, 7 insertions(+), 7 deletions(-)`

- [ ] **Step 3: Fetch packages.** Run `env -C <repo>/.claude/worktrees/issue-480/app $HOME/development/flutter/bin/flutter pub get`. Expected: exit 0.

- [ ] **Step 4: Analyze.** Run `env -C <repo>/.claude/worktrees/issue-480/app $HOME/development/flutter/bin/flutter analyze lib test`. Expected: `No issues found!`.

- [ ] **Step 5: Full test suite.** Run `env -C <repo>/.claude/worktrees/issue-480/app $HOME/development/flutter/bin/flutter test`. Expected: `All tests passed!` (this run includes goldens). Record the count.

- [ ] **Step 6: Golden suite on its own.** Run `env -C <repo>/.claude/worktrees/issue-480/app $HOME/development/flutter/bin/flutter test --tags golden`. Expected: `All tests passed!`. Record the count.

- [ ] **Step 7: No local paths in docs.** Run `git -C <repo>/.claude/worktrees/issue-480 grep -n --untracked -e "/hom[e]/" -- docs`. Expected: no output.

- [ ] **Step 8: Stage.** Run:
  `git -C <repo>/.claude/worktrees/issue-480 add app/lib/screens/main_container.dart app/lib/screens/admin_brands_screen.dart app/lib/screens/admin_destination_screen.dart app/lib/screens/admin_navigation_drawer.dart app/lib/widgets/brand_app_bar.dart app/test/widgets/screens/main_container_drawer_gating_test.dart app/test/widgets/screens/admin_destination_menu_test.dart app/test/widgets/screens/admin_brands_chrome_test.dart app/test/widgets/screens/admin_brands_screen_test.dart app/test/widgets/screens/tier3_admin_destinations_test.dart app/test/widgets/screens/admin_navigation_drawer_test.dart app/test/widgets/widgets/brand_app_bar_test.dart app/test/goldens/nav_drawers_golden_test.dart app/test/goldens/support/golden_hosts.dart app/test/goldens/support/golden_fixtures.dart app/test/goldens/images/drawer_admin__open__light__phone.png app/test/goldens/images/drawer_admin__open__dark__phone.png app/test/goldens/images/drawer_admin__open__light__wide.png app/test/goldens/images/drawer_admin__open__dark__wide.png docs/superpowers/specs/2026-05-19-stitch-screens/nav-drawer-admin.md docs/superpowers/specs/2026-05-19-stitch-screens/index.md docs/superpowers/plans/2026-12-21-issue-480-admin-drawer-right-edge.md`
  Then run `git -C <repo>/.claude/worktrees/issue-480 status --short`. Expected: those 22 paths staged and nothing else modified or untracked.

- [ ] **Step 9 (A8): Commit.** Run:
  `git -C <repo>/.claude/worktrees/issue-480 commit -m "fix(admin-drawer): open the admin drawer from the RTL right edge (#480)" -m "MainContainer, AdminBrandsScreen and AdminDestinationScaffold mounted AdminNavigationDrawer as Scaffold.endDrawer, which opens from the left under RTL. All three now use Scaffold.drawer (start edge = right under RTL), the same side as the user drawer, and the Tier-3 menu calls openDrawer(). Still one menu button per screen: automaticallyImplyLeading is false and actions is set, so AppBar injects no DrawerButton or EndDrawerButton. nav-drawer-admin.md wording fixed per the maintainer decision; drawer_admin goldens regenerated." -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"`

- [ ] **Step 10: Verify the trailer.** Run `git -C <repo>/.claude/worktrees/issue-480 log -1 --format=%B`. Expected: the last line is exactly `Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>` and no other `Co-Authored-By` line. If wrong, `git -C <repo>/.claude/worktrees/issue-480 commit --amend` (not pushed yet) and check again.

- [ ] **Step 11 (A7): Drift check.** Run `git -C <repo>/.claude/worktrees/issue-480 fetch origin`. Then run `git -C <repo>/.claude/worktrees/issue-480 log origin/master..HEAD --oneline`. Expected: exactly one line, the Step 9 commit. If any other commit appears, STOP: do not push; report `STOPPED foreign commits on branch` and do Step 14.

- [ ] **Step 12: Push (plain, never force).** Run `git -C <repo>/.claude/worktrees/issue-480 push -u origin agent/issue-480-admin-drawer-right-edge`. Expected: new branch on origin.

- [ ] **Step 13: Open the PR.** Write the body with the Write tool to a file in your session scratchpad directory (outside the repo), then run one command:
  `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-480-admin-drawer-right-edge --title "fix(admin-drawer): open the admin drawer from the RTL right edge (#480)" --body-file <scratchpad body file>`
  Body (fill the counts from Steps 5-6; no bare `@name`):

  ```
  Closes #480

  ## Change
  - The admin drawer was `Scaffold.endDrawer` in `MainContainer`, `AdminBrandsScreen` and `AdminDestinationScaffold` (the 5 Tier-3 admin screens), so under RTL it opened from the **left**. Per the maintainer decision on #480 it now uses `Scaffold.drawer` (start edge = **right** under RTL), the same side as the user drawer.
  - `MainContainer` picks the variant with one `drawer:` (admin or user drawer) and has no `endDrawer`.
  - Still exactly one menu button per admin screen (#481 / #562): `automaticallyImplyLeading: false` + non-null `actions` keep `AppBar` from injecting a `DrawerButton` or `EndDrawerButton`. `BrandAppBar` code is unchanged (it already prefers `drawer`); the Tier-3 menu now calls `openDrawer()`.
  - `nav-drawer-admin.md`: §1, §5.1 and §6 no longer say `Scaffold.endDrawer`; new §7.9 records the decision. `index.md`: rows 21, 22 and the 5 Tier-3 admin rows (row 21 V-Art ⚠ → ✓, #480 was its only divergence).
  - Tests: drawer-side assertions (`isDrawerOpen`, drawer rect flush with the right edge, no `DrawerButton`/`EndDrawerButton`) for `MainContainer`, `AdminBrandsScreen` and all 5 Tier-3 screens; the #504 gate test now also checks `drawer` is null and swipes from the right edge.

  ## Regenerated goldens
  Only these four (before/after: GitHub's image diff for each PNG under Files changed):
  - `app/test/goldens/images/drawer_admin__open__light__phone.png`
  - `app/test/goldens/images/drawer_admin__open__dark__phone.png`
  - `app/test/goldens/images/drawer_admin__open__light__wide.png`
  - `app/test/goldens/images/drawer_admin__open__dark__wide.png`

  ## Verification
  - `flutter analyze lib test`: No issues found
  - `flutter test`: <N> passed, 0 failed
  - `flutter test --tags golden`: <M> passed, 0 failed (Linux, Flutter 3.47.7)
  - E2E skipped: shared local Supabase stack not to be touched.

  🤖 Generated with [Claude Code](https://claude.com/claude-code)
  ```

- [ ] **Step 14 (A9): Link the PR, release the claim, remove the worktree.** Run each as its own command:
  - `gh issue comment 480 --repo Maortz/allergy-detector --body "Implemented in <PR URL>: the admin drawer now uses Scaffold.drawer, so it opens from the right edge under RTL on MainContainer, AdminBrandsScreen and the Tier-3 admin screens, with one menu button each. Spec wording in nav-drawer-admin.md fixed."`
  - `gh issue edit 480 --repo Maortz/allergy-detector --remove-label agent-in-progress`
  - `git -C <repo> worktree remove <repo>/.claude/worktrees/issue-480` (the branch stays). If it refuses, run `git -C <repo>/.claude/worktrees/issue-480 status --short`; only if that prints nothing, retry the remove with `--force`. Otherwise report what is left.
  Do not merge, approve or push to master.
