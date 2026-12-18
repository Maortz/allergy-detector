# Issue #474: Add Product Success uses the DD-8 brand bar, implementation plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace the stale, centred "בטיחות מזון" `AppBar` on `AddProductSuccessScreen` with the shared DD-8 `BrandAppBar`. That bar shows "בטוח לאכול" on the RTL-leading (right) side and a profile avatar. Then regenerate the 4 `add_product_success` goldens.

**Architecture:** Reuse `BrandAppBar` (`app/lib/widgets/brand_app_bar.dart`, from #534) instead of building a new bar. The success screen is a pushed route with its own `Scaffold` and **no drawer**, so the bar's `menu` button would do nothing there. `BrandAppBar` therefore learns to show its menu only when the enclosing `Scaffold` has a `drawer` or `endDrawer`. This is the same rule Flutter's own `AppBar` uses to decide on an automatic drawer button. The main shell always has one of the two, so its bar does not change. `AddProductSuccessScreen` gets an optional `UserProfile? profile` for the avatar, which is decorative (no `onProfilePressed`) and falls back to the person icon when `profile` is null.

**Tech Stack:** Flutter 3.47.7 / Dart 3.13.5, `flutter_test`, golden harness in `app/test/goldens/support/`.

**Spec:** `docs/superpowers/specs/2026-05-19-stitch-screens/add-product-success.md` (§3 row 1, §7.1, §7.2, §7.7 SU-9), `_design-decisions.md` DD-8, `_components-glossary.md#app-bar` (brand-bar variant).

## Preconditions (already done by the planner; do NOT repeat)

- Worktree `<repo>/.claude/worktrees/issue-474` exists on branch `agent/issue-474-success-brand-bar`, created from `origin/master` at `c50cef8`.
- Issue #474 carries the `agent-in-progress` claim label.
- Execution starts at **Task 1** inside the worktree. Below, `<wt>` means `<repo>/.claude/worktrees/issue-474` and `<repo>` means the repository root.

## Global Constraints

- One shell command per Bash call. No `&&`, `;` or chained pipes. Use `git -C <wt>` and `env -C <wt>/app` instead of `cd`.
- Flutter binary: `$HOME/development/flutter/bin/flutter`, run from `<wt>/app`, for example `env -C <wt>/app $HOME/development/flutter/bin/flutter test`.
- The brand text is exactly `בטוח לאכול` (DD-8). The string `בטיחות מזון` must no longer appear in `app/lib/`.
- RTL only. Do not add LTR test variants.
- Use theme tokens only (`AppColors`/`context.colors`, `AppTypography`, `AppSpacing`, `colorScheme`). No new hex values or font sizes.
- Do NOT edit files owned by open PRs: `app/lib/screens/add_product_screen.dart` (#542), `app/lib/screens/product_details.dart` (#540), `app/lib/screens/admin_brands_screen.dart` and `app/lib/services/profile_service.dart` (#544). This is why the wizard does not yet pass a profile to the success screen (see Follow-up).
- Do NOT edit `app/test/a11y/ux_guidelines_test.dart` or `app/test/a11y/ux_known_issues.dart`. No open PR touches them, but this change does not need them.
- Do NOT run the E2E runner. Do NOT touch the local Supabase stack.
- Regenerate ONLY the 4 `add_product_success__default__*` goldens.
- Commit trailer, exactly: `Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>`.
- Never push to master, force-push, merge or approve. In GitHub text, never write a bare `@name`.

## Review Focus

1. **Pushed route without a drawer.** If the menu button showed on the success screen, it would do nothing when tapped. Expect no `Icons.menu` and no `AppKeys.navMenu` on that screen. This is pinned in Task 1 (`BrandAppBar` with no drawer) and Task 2 (success screen).
2. **Main shell regression.** The user shell has a `drawer` and the admin shell has an `endDrawer`, and both must keep exactly one menu button. The existing `brand_app_bar_test.dart` drawer/endDrawer cases and `main_container_drawer_gating_test.dart` must stay green (Task 1, Step 4 and Task 3, Step 3).
3. **Null profile.** The wizard passes no profile today. The avatar must show the person-icon fallback without throwing. Pinned in Task 2 (`ProfileAvatar` found, no tooltip `פרופיל`).
4. **Title alignment.** The theme sets `appBarTheme.centerTitle: true`, but the brand text must sit on the RTL-leading (right) side. Pinned in Task 2 (brand-text centre x is greater than half the screen width; avatar centre x is less than half).
5. **Duplicate E2E keys.** The success screen is pushed over `MainContainer`, which keeps its own `navMenu` key offstage. Hiding the menu on the success screen avoids a second `navMenu` key in the tree. This is covered by Review Focus item 1's assertion `find.byKey(ValueKey(AppKeys.navMenu))` → `findsNothing`.

## File Structure

| File | Change | Responsibility |
|---|---|---|
| `app/lib/widgets/brand_app_bar.dart` | Modify | Show the menu button only when the enclosing `Scaffold` has a `drawer` or `endDrawer`, and update the dartdoc. |
| `app/test/widgets/widgets/brand_app_bar_test.dart` | Modify | `host()` gains a "no drawer" mode, plus one new test. |
| `app/lib/screens/add_product_success_screen.dart` | Modify | `appBar: BrandAppBar(profile: profile)` and a new optional `UserProfile? profile`. |
| `app/test/widgets/screens/add_product_success_screen_test.dart` | Modify | Assert the DD-8 bar, the avatar, no menu, and RTL-leading alignment. |
| `app/test/goldens/add_product_success_golden_test.dart` | Modify | Drop the now-resolved divergence comments. |
| `app/test/goldens/images/add_product_success__default__{light,dark}__{phone,wide}.png` | Regenerate | The 4 baselines. |
| `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` | Modify | Row 10 (`add-product-success`) only: the V-Spec and V-Art cells. |
| `docs/superpowers/plans/2026-12-18-issue-474-success-brand-bar.md` | Add | This plan, committed together with the change. |

---

### Task 0: Baseline

- [ ] **Step 1: Install dependencies**

Run: `env -C <wt>/app $HOME/development/flutter/bin/flutter pub get`
Expected: `Got dependencies!` (or `Resolving dependencies...` with exit code 0).

- [ ] **Step 2: Confirm the Flutter version for goldens**

Run: `$HOME/development/flutter/bin/flutter --version`
Expected: the output contains `Flutter 3.47.7`. If it does not, STOP: goldens cannot be regenerated.

---

### Task 1: `BrandAppBar` hides the menu when there is no drawer

**Files:**
- Modify: `app/lib/widgets/brand_app_bar.dart` (the class dartdoc at lines 10-21, and `build` at lines 47-92)
- Test: `app/test/widgets/widgets/brand_app_bar_test.dart`

**Interfaces:**
- Consumes: nothing new.
- Produces: `BrandAppBar({Key? key, UserProfile? profile, VoidCallback? onProfilePressed})`. The constructor is unchanged. New behaviour: the `menu` `IconButton` and its `E2ETarget(id: AppKeys.navMenu)` render only when `Scaffold.maybeOf(context)` is non-null and has `hasDrawer || hasEndDrawer`. Brand text, avatar and trailing `SizedBox(width: AppSpacing.sm)` are unchanged.

- [ ] **Step 1: Write the failing test**

In `brand_app_bar_test.dart`, add a `bool noDrawer = false` flag to `host()` so it can build a `Scaffold` with neither drawer. Existing call sites stay valid:

```dart
Widget host({
  UserProfile? profile,
  VoidCallback? onProfilePressed,
  bool endDrawerOnly = false,
  bool noDrawer = false,
}) =>
    MaterialApp(
      theme: buildAppTheme(),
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
          body: const SizedBox.expand(),
        ),
      ),
    );
```

Add this test after the `'menu opens the end drawer when only endDrawer is set (admin), single hamburger'` test:

```dart
  testWidgets(
      'hides the menu on a Scaffold with no drawer (pushed route, #474)',
      (tester) async {
    await tester.pumpWidget(host(
        noDrawer: true, profile: const UserProfile(displayName: 'דניאל')));
    expect(find.byIcon(Icons.menu), findsNothing);
    expect(find.byTooltip('תפריט'), findsNothing);
    expect(find.byKey(const ValueKey<String>(AppKeys.navMenu)), findsNothing);
    expect(find.text('בטוח לאכול'), findsOneWidget);
    expect(find.byType(ProfileAvatar), findsOneWidget);
    expect(find.text('ד'), findsOneWidget);
  });
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `env -C <wt>/app $HOME/development/flutter/bin/flutter test test/widgets/widgets/brand_app_bar_test.dart`
Expected: the new test FAILS at `expect(find.byIcon(Icons.menu), findsNothing)` ("Found 1 widget"). The other 8 tests pass.

- [ ] **Step 3: Implement the menu gating in `BrandAppBar.build`**

In `build`, compute this once:

```dart
final scaffold = Scaffold.maybeOf(context);
final hasMenu =
    scaffold != null && (scaffold.hasDrawer || scaffold.hasEndDrawer);
```

Prefix the `E2ETarget(...)` entry in `actions` with `if (hasMenu)`. Leave `_openDrawer` unchanged.

Update the class dartdoc. Keep the existing paragraphs and replace the "The menu opens..." paragraph with:

```dart
/// The menu opens the enclosing [Scaffold]'s `drawer` if it has one, otherwise
/// its `endDrawer` (the admin shell). It is shown only when the [Scaffold] has
/// one of the two, so a pushed route with no drawer (e.g. Add Product Success,
/// #474) shows brand + avatar without a dead button. Because [AppBar.actions]
/// is set, the [AppBar] does not auto-inject a second end-drawer button.
```

- [ ] **Step 4: Run the tests to verify they pass**

Run: `env -C <wt>/app $HOME/development/flutter/bin/flutter test test/widgets/widgets/brand_app_bar_test.dart`
Expected: all 9 tests pass.

Run: `env -C <wt>/app $HOME/development/flutter/bin/flutter test test/widgets/screens/main_container_brand_bar_test.dart test/widgets/screens/main_container_drawer_gating_test.dart`
Expected: all tests pass, which shows the main shell is unaffected.

- [ ] **Step 5: Commit**

Run: `git -C <wt> add app/lib/widgets/brand_app_bar.dart app/test/widgets/widgets/brand_app_bar_test.dart`

Run: `git -C <wt> commit -m "fix(brand-bar): hide the menu when the Scaffold has no drawer (#474)" -m "BrandAppBar now renders its menu button only when the enclosing Scaffold has a drawer or endDrawer, matching AppBar's own drawer-button rule. Pushed routes without a drawer get brand + avatar and no dead button; the main shell is unchanged." -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"`

---

### Task 2: `AddProductSuccessScreen` uses `BrandAppBar` (SU-9)

**Files:**
- Modify: `app/lib/screens/add_product_success_screen.dart` (imports at lines 1-5, the fields and constructor at lines 7-18, and `appBar:` at lines 29-40)
- Test: `app/test/widgets/screens/add_product_success_screen_test.dart`

**Interfaces:**
- Consumes: `BrandAppBar` from Task 1 (its constructor and its hide-the-menu-without-a-drawer behaviour). `UserProfile` from `app/lib/models/user_profile.dart` (`displayName`, `avatarData`, `displayInitial`).
- Produces: `const AddProductSuccessScreen({super.key, required VoidCallback onReturnToCommunity, ValueChanged<int>? onNavTap, UserProfile? profile})`. The new field is `final UserProfile? profile;`. Existing call sites (`add_product_screen.dart:423`, the goldens, and the a11y test) compile unchanged.

- [ ] **Step 1: Write the failing tests**

In `add_product_success_screen_test.dart`:

- Add imports: `package:app/models/user_profile.dart`, `package:app/widgets/brand_app_bar.dart`, `package:app/widgets/profile_avatar.dart`.
- Give `buildSubject` a `UserProfile? profile` parameter and pass it as `profile: profile`.
- Replace the test `'renders brand app-bar and community bottom nav'` with:

```dart
    testWidgets('renders the DD-8 brand app-bar and community bottom nav',
        (tester) async {
      await tester.pumpWidget(buildSubject());

      expect(find.byType(BrandAppBar), findsOneWidget);
      expect(find.text('בטוח לאכול'), findsOneWidget);
      expect(find.text('בטיחות מזון'), findsNothing);
      expect(find.byType(BottomNavBar), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'חזרה לקהילה'), findsOneWidget);
    });

    testWidgets('app bar: decorative avatar, no dead menu button',
        (tester) async {
      await tester.pumpWidget(buildSubject());

      expect(find.byType(ProfileAvatar), findsOneWidget);
      expect(find.byIcon(Icons.person), findsOneWidget);
      expect(find.byTooltip('פרופיל'), findsNothing);
      expect(find.byIcon(Icons.menu), findsNothing);
      expect(find.byKey(const ValueKey<String>(AppKeys.navMenu)), findsNothing);
    });

    testWidgets('avatar shows the profile initial when a profile is passed',
        (tester) async {
      await tester.pumpWidget(
          buildSubject(profile: const UserProfile(displayName: 'דניאל')));

      expect(find.text('ד'), findsOneWidget);
    });

    testWidgets('RTL: brand on the leading (right) side, avatar left, not centred',
        (tester) async {
      await tester.pumpWidget(buildSubject());

      final halfWidth = tester.getSize(find.byType(Scaffold)).width / 2;
      expect(tester.getCenter(find.text('בטוח לאכול')).dx,
          greaterThan(halfWidth));
      expect(tester.getCenter(find.byType(ProfileAvatar)).dx,
          lessThan(halfWidth));
    });
```

Also add the import `package:app/core/app_keys.dart`, which provides `AppKeys.navMenu`. If `find.byIcon(Icons.person)` matches more than one widget (for example a bottom-nav icon), change only that line to `find.descendant(of: find.byType(ProfileAvatar), matching: find.byIcon(Icons.person))`.

- [ ] **Step 2: Run the tests to verify they fail**

Run: `env -C <wt>/app $HOME/development/flutter/bin/flutter test test/widgets/screens/add_product_success_screen_test.dart`
Expected: compilation FAILS with `No named parameter with the name 'profile'`.

- [ ] **Step 3: Implement it in `add_product_success_screen.dart`**

- Imports: add `../models/user_profile.dart` and `../widgets/brand_app_bar.dart`. Keep `app_typography.dart`, which the card still uses.
- Add this field, with the constructor param `this.profile` placed after `this.onNavTap`:

```dart
  /// Profile shown in the DD-8 brand-bar avatar. Null renders the
  /// person-icon fallback. The avatar is decorative (not a button).
  final UserProfile? profile;
```

- Replace the whole `appBar: AppBar(...)` (including the stale "Spec §3 row 1 / §7.2 resolves the divergence" comment) with:

```dart
        // SU-9 / §7.1 / DD-8: the canonical brand bar ("בטוח לאכול" + avatar),
        // not the stale Stitch "בטיחות מזון". No drawer on this pushed route,
        // so BrandAppBar omits its menu button.
        appBar: BrandAppBar(profile: profile),
```

- [ ] **Step 4: Run the tests to verify they pass**

Run: `env -C <wt>/app $HOME/development/flutter/bin/flutter test test/widgets/screens/add_product_success_screen_test.dart`
Expected: all 8 tests pass.

Run: `env -C <wt>/app $HOME/development/flutter/bin/flutter test test/widgets/screens/add_product_submit_test.dart test/a11y/ux_guidelines_test.dart`
Expected: all tests pass. The wizard still reaches the success screen, and the a11y tap-target and contrast checks for `add-product-success` stay green.

- [ ] **Step 5: Confirm the stale string is gone from app code**

Run: `git -C <wt> grep -n "בטיחות מזון" -- app/lib`
Expected: no output (exit code 1).

- [ ] **Step 6: Commit**

Run: `git -C <wt> add app/lib/screens/add_product_success_screen.dart app/test/widgets/screens/add_product_success_screen_test.dart`

Run: `git -C <wt> commit -m "fix(add-product-success): DD-8 brand bar with avatar (#474)" -m "The success screen's app bar is now the shared BrandAppBar: 'בטוח לאכול' on the RTL-leading side (not centred) plus a decorative ProfileAvatar, replacing the stale Stitch 'בטיחות מזון' title (spec §7.2, SU-9). Adds an optional UserProfile? profile for the avatar." -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"`

---

### Task 3: Regenerate the `add_product_success` goldens and run the full verification

**Files:**
- Modify: `app/test/goldens/add_product_success_golden_test.dart` (lines 16-17)
- Regenerate: `app/test/goldens/images/add_product_success__default__light__phone.png`, `add_product_success__default__light__wide.png`, `add_product_success__default__dark__phone.png`, `add_product_success__default__dark__wide.png`

**Interfaces:**
- Consumes: Task 2's screen. The golden keeps `AddProductSuccessScreen(onReturnToCommunity: () {})` with **no** profile, which matches production today (person-icon avatar).

- [ ] **Step 1: Update the golden test comments**

Delete these two lines in `add_product_success_golden_test.dart`:

```dart
    // divergence: #474 app bar shows stale brand "בטיחות מזון" (DD-8).
    // divergence: #477 centred title (DD-15).
```

`BrandAppBar` sets `centerTitle: false`, so this screen no longer shows #477 (centred title). Leave #477 open, because it covers other screens.

- [ ] **Step 2: Regenerate only this screen's goldens**

Run: `env -C <wt>/app $HOME/development/flutter/bin/flutter test --update-goldens --tags golden test/goldens/add_product_success_golden_test.dart`
Expected: all tests pass.

Run: `git -C <wt> status --short -- app/test/goldens/images`
Expected: exactly the 4 `add_product_success__default__*.png` files are shown as modified (` M`). If any other image changed, restore it with `git -C <wt> checkout -- <that path>` and investigate before continuing.

Open `app/test/goldens/images/add_product_success__default__light__phone.png` with the Read tool. Check that "בטוח לאכול" sits on the right side in primary blue, a round person-icon avatar sits on the left, there is no hamburger, and the card, button and bottom nav are unchanged. Check `add_product_success__default__dark__wide.png` the same way.

- [ ] **Step 3: Full verification (one command each)**

Run: `env -C <wt>/app $HOME/development/flutter/bin/flutter analyze lib test`
Expected: `No issues found!`

Run: `env -C <wt>/app $HOME/development/flutter/bin/flutter test --exclude-tags golden`
Expected: `All tests passed!`

Run: `env -C <wt>/app $HOME/development/flutter/bin/flutter test --tags golden`
Expected: `All tests passed!` This shows that no other golden changed, including any screen that renders `BrandAppBar` through `MainContainer`.

- [ ] **Step 4: Commit**

Run: `git -C <wt> add app/test/goldens/add_product_success_golden_test.dart app/test/goldens/images/add_product_success__default__light__phone.png app/test/goldens/images/add_product_success__default__light__wide.png app/test/goldens/images/add_product_success__default__dark__phone.png app/test/goldens/images/add_product_success__default__dark__wide.png`

Run: `git -C <wt> commit -m "test(goldens): regenerate add_product_success for the DD-8 brand bar (#474)" -m "Light/dark x phone/wide baselines now show 'בטוח לאכול' right-aligned with the profile avatar; the #474 and #477 divergence notes are dropped for this screen." -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"`

---

### Task 4 (A6): Update the spec index row and commit the plan

**Files:**
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/index.md`, row `| 10 | הוספה הצליחה (Add Product Success) | ...` only (line 34 at `c50cef8`)
- Add: `docs/superpowers/plans/2026-12-18-issue-474-success-brand-bar.md`

PRs #542 and #544 also edit `index.md`, but in other rows (D-1 wizard-exit / Exit Confirmation Modal, and admin-trusted-brands). Change no other row, so git can merge the edits cleanly.

- [ ] **Step 1: Edit the V-Spec cell of row 10**

Replace exactly:

```
✓ (SU-1–SU-10 built #20; wizard-submit wiring #13) |
```

with:

```
✓ (SU-1–SU-10 built #20; wizard-submit wiring #13; #474: SU-9 app bar is now the shared DD-8 `BrandAppBar` — "בטוח לאכול" on the RTL-leading side (not centred) + decorative `ProfileAvatar` via optional `profile`; menu hidden because this pushed route has no drawer) |
```

The Code column stays `✓`.

- [ ] **Step 2: Edit the V-Art cell of row 10**

Replace exactly (this substring is unique to row 10):

```
· golden (#437): `add_product_success_golden_test.dart`, divergence #474 |
```

with:

```
· golden (#437): `add_product_success_golden_test.dart`; #474 resolved (DD-8 brand bar + avatar, title no longer centred; goldens regenerated) |
```

- [ ] **Step 3: Check the diff touches one row and has no absolute paths**

Run: `git -C <wt> diff --stat -- docs/superpowers/specs/2026-05-19-stitch-screens/index.md`
Expected: `1 file changed, 1 insertion(+), 1 deletion(-)`.

Run: `git -C <wt> grep -n --untracked -e "/hom[e]/" -- docs`
Expected: no output.

- [ ] **Step 4: Commit**

Run: `git -C <wt> add docs/superpowers/specs/2026-05-19-stitch-screens/index.md docs/superpowers/plans/2026-12-18-issue-474-success-brand-bar.md`

Run: `git -C <wt> commit -m "docs(index): add-product-success DD-8 brand bar resolved (#474)" -m "Updates only the add-product-success row (V-Spec/V-Art) and adds the implementation plan." -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"`

---

### Task 5 (A7): Drift check

- [ ] **Step 1: Fetch**

Run: `git -C <repo> fetch origin`

- [ ] **Step 2: List the branch's commits**

Run: `git -C <wt> log origin/master..HEAD --oneline`
Expected: exactly the 4 commits from Tasks 1-4, with subjects starting `fix(brand-bar)`, `fix(add-product-success)`, `test(goldens)`, `docs(index)`. If any other commit appears, STOP. Report `STOPPED foreign commits on branch` with the list, and do not push.

If `origin/master` has moved past `c50cef8`, that is fine as long as the list above is unchanged. Do not rebase unless `gh pr create` later reports conflicts.

---

### Task 6 (A8): Push and open the PR

- [ ] **Step 1: Push**

Run: `git -C <wt> push -u origin agent/issue-474-success-brand-bar`

- [ ] **Step 2: Create the PR**

Run (one command; the body is a single quoted argument):

```
gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-474-success-brand-bar --title "fix(add-product-success): DD-8 brand bar with avatar (#474)" --body "Closes #474

## Summary
- \`AddProductSuccessScreen\` now uses the shared \`BrandAppBar\` (#534): \"בטוח לאכול\" on the RTL-leading side (no longer centred) plus a decorative \`ProfileAvatar\`, replacing the stale Stitch \"בטיחות מזון\" title (spec \`add-product-success.md\` §7.2 / SU-9, DD-8).
- \`BrandAppBar\` shows its menu button only when the enclosing \`Scaffold\` has a \`drawer\`/\`endDrawer\` (the same rule as Flutter's \`AppBar\`). The success screen is a pushed route with no drawer, so it shows no dead hamburger. The main shell (user drawer / admin endDrawer) is unchanged.
- New optional \`UserProfile? profile\` on \`AddProductSuccessScreen\` for the avatar. Null shows the person-icon fallback.
- Spec index: only the add-product-success row is updated.

## Follow-up (not in this PR)
The wizard does not pass the user profile yet, so the avatar shows the person icon in the app. Wiring it needs \`add_product_screen.dart\` (open in #542) and \`main_container.dart\`, so it should land after #542 merges.

This also removes the #477 centred-title symptom for this screen only. #477 stays open for the other screens.

## Goldens changed
- \`app/test/goldens/images/add_product_success__default__light__phone.png\`
- \`app/test/goldens/images/add_product_success__default__light__wide.png\`
- \`app/test/goldens/images/add_product_success__default__dark__phone.png\`
- \`app/test/goldens/images/add_product_success__default__dark__wide.png\`

Regenerated on Linux with Flutter 3.47.7. No other golden changed.

## Verification
- \`flutter analyze lib test\`: No issues found
- \`flutter test --exclude-tags golden\`: all passed
- \`flutter test --tags golden\`: all passed

🤖 Generated with [Claude Code](https://claude.com/claude-code)"
```

Before running it, replace the three Verification lines with the actual results from Task 3, Step 3. Expected: the command prints the PR URL. Record it as `<pr-url>`.

---

### Task 7 (A9): Link the PR on the issue and release the claim

- [ ] **Step 1: Comment on the issue**

Run: `gh issue comment 474 --repo Maortz/allergy-detector --body "PR <pr-url> replaces the stale \"בטיחות מזון\" app bar with the shared DD-8 BrandAppBar (\"בטוח לאכול\" + avatar) and regenerates the 4 add_product_success goldens. Follow-up: once #542 merges, pass the user profile from the wizard so the avatar shows the user's photo or initial."`

- [ ] **Step 2: Release the claim**

Run: `gh issue edit 474 --repo Maortz/allergy-detector --remove-label agent-in-progress`
Expected: the command prints the issue URL.
