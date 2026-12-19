# Admin brands screen enforces the server admin gate (issue #504) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make `AdminBrandsScreen` enforce the TB11 admin gate itself (`admin-trusted-brands.md` §5.9 / §6.4). Opened through the production constructor by a non-admin, it shows the §5.9 denied view instead of the admin layout. Then un-skip E2E case ADM-01 (pushed screen).

**Architecture:** The production constructor hardwires `_isAdminOverride = true` today, so only the `@visibleForTesting` constructor can ever deny. The fix makes the screen run a server check on every open: `ProfileService(client).fetchIsAdmin`, which reads the server-trusted `profiles.is_admin` (#47). The fail-closed policy ("any error → not admin") is a pure static helper, `ProfileService.resolveAdminGate(AdminCheck)`, so the widget holds no business logic. The screen keeps a tri-state `bool? _isAdmin`: `null` shows a centred spinner, `true` shows the existing admin body and only then fetches brands, and `false` shows the existing denied body. `AdminBrandsScreen.testable(isAdmin: …)` keeps its synchronous behaviour, so every existing test, UX check and golden renders exactly as before. A new optional `adminCheck:` parameter on `.testable` lets tests drive the async path. Callers (`MainContainer`, `main.dart`) do not change.

**Tech Stack:** Flutter 3.47.7 / Dart, `supabase_flutter`, `flutter_test`, golden harness (`app/test/goldens/support/`), `integration_test` (analyze only).

**Spec:** `<repo>/docs/superpowers/specs/2026-05-19-stitch-screens/admin-trusted-brands.md` §5.9, §6.3, §6.4, §7.8 row TB11. Issue: https://github.com/Maortz/allergy-detector/issues/504

**Branch:** `agent/issue-504-admin-brands-server-gate` is **already created** from up-to-date `origin/master` in the worktree `<repo>/.claude/worktrees/issue-504` (`pub get` already run). This plan file is in it, uncommitted. **Commit it with Task 1.** Execution starts at Task 1. Do not create another branch, and never switch branches in the main checkout `<repo>`.

## Global Constraints

- Denied-view copy and icon stay exactly as they are now (§5.9): `Icons.lock` 48 pt, `'הגישה מוגבלת למנהלים בלבד'`, no action button. Do not restyle the denied or authorised bodies. Goldens must stay byte-identical.
- Fail closed: a non-admin, no session, an error or a thrown exception all resolve to the denied view. The admin body (H1 `'ניהול מותגים מאושרים'`) must never render before the check returns `true`.
- `BrandService.fetchBrands()` must not be called unless the gate resolved `true`.
- Every `setState` after an `await` is guarded by `if (!mounted) return;`.
- Theme tokens only (`Theme.of(context).colorScheme.*`, `AppSpacing`, `AppTypography`). No hard-coded colours or sizes. The gate spinner is `CircularProgressIndicator(color: cs.primary)`, the same as the §5.2 list spinner.
- Hebrew/RTL-only app. Never add LTR test variants.
- Do **not** edit `app/lib/screens/main_container.dart`, `app/lib/main.dart` or `app/lib/models/user_profile.dart`. Open PR #534 changes them, and this fix does not need them.
- Shell rule: ONE command per Bash call. No `&&`, `;` or `|`. Use `git -C <worktree>` and `env -C <worktree>/app <flutter> …` instead of `cd`, where `<worktree>` = `<repo>/.claude/worktrees/issue-504` and `<flutter>` = `$HOME/development/flutter/bin/flutter` (must report 3.47.7).
- Do NOT run `scripts/e2e/run.sh` or `just e2e-*`, and do not touch the shared local Supabase stack. `integration_test` gets `flutter analyze integration_test` only. The PR says E2E was not run.
- Every commit ends with exactly this trailer line: `Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>`
- Never write a bare `@name` in GitHub text. Never merge, approve, force-push or push to `master`. Leave the untracked `.claude/jobs/` alone (never `git add -A` / `git add .`).
- Write `<repo>` for the repo root in every committed file. No absolute local paths or home paths.

## Review Focus

1. **The profiles read fails (offline, RLS error, timeout).** Expected: the denied view, not the admin layout and not an endless spinner. Pinned by `a throwing check fails closed to the denied view` (Task 2) and the `resolveAdminGate` error tests (Task 1).
2. **A slow server check.** Expected: a spinner only. No admin header and no brand fetch until the answer arrives. Pinned by `shows a spinner and fetches nothing while the check is pending` (Task 2).
3. **The user backs out while the check is in flight.** Expected: no `setState() called after dispose()`. Pinned by `disposing before the check resolves throws nothing` (Task 2).
4. **Direct navigation by a non-admin through the production constructor** (the issue's repro, ADM-01). Expected: the denied view. Pinned by `production constructor without a session shows the denied view (ADM-01, #504)` (Task 2) and by the un-skipped E2E (Task 3, not run here).
5. **A real admin opening from the drawer or settings** (ADM-02/03). Expected: after one extra `profiles` read, the brand list loads exactly once. Pinned by `a check resolving true shows the admin body and fetches brands once` (Task 2).

---

## File Structure

| File | Change | Responsibility |
|---|---|---|
| `app/lib/services/profile_service.dart` | Modify (top-level typedef after the import; static method after `parseIsAdmin`, ~line 44) | `AdminCheck` typedef + fail-closed `resolveAdminGate` |
| `app/test/unit/services/profile_service_test.dart` | Modify (new group at end of `main`) | Unit tests for `resolveAdminGate` |
| `app/lib/screens/admin_brands_screen.dart` | Modify (fields/ctors lines 26-61, state 63-111, `build` body 160-162) | Screen-level server gate, tri-state body, mounted guards |
| `app/test/widgets/screens/admin_brands_screen_test.dart` | Modify (`_FakeBrandService` lines 13-27, gate group lines 201-215) | Fetch counter + async-gate widget tests |
| `app/integration_test/suite_c_test.dart` | Modify (lines 437-444) | Un-skip ADM-01 (pushed screen) and wait for the async gate |
| `docs/testing/e2e-suite-c.md` | Modify (line 63) | ADM-01 (pushed screen) status `runs` |
| `docs/superpowers/specs/2026-05-19-stitch-screens/admin-trusted-brands.md` | Modify (§6.3 last bullet line 239; §6.4 lines 241-246) | Describe the gate as now implemented |
| `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` | Modify (row 22, line 46, V-Spec cell) | Record #504 |

**Unchanged on purpose:** `main_container.dart` keeps calling `AdminBrandsScreen(client: …, onLogout: …, onDestinationSelected: …)`. `main.dart` keeps its own `fetchIsAdmin` try/catch. Goldens (`admin_brands_golden_test.dart`, `dialogs_golden_test.dart`), `app/test/a11y/ux_guidelines_test.dart`, `ux_known_issues.dart` and `admin_brands_narrow_width_test.dart` use `.testable` without `adminCheck`, so their behaviour is unchanged. No golden PNG is regenerated. The denied view keeps the existing AppBar and admin `endDrawer` chrome: §5.9 replaces only the body.

**Conflict risk (shared hotspots, checked 2026-12-18 against open PRs #396, #534, #537–#543):**
- **PR #543 (issue #503)** edits `suite_c_test.dart` at the ADM-03 skip (~line 462) and the ADM-04 (UI) skip (~line 525). Our hunk is lines 437-444, separate. It also edits `e2e-suite-c.md` lines 65 and 67. Ours is line 63, with one unchanged line between, so it merges cleanly. It edits `admin-trusted-brands.md` §6.1 (~lines 213-224). Ours is §6.3/§6.4 (lines 239-246), separate. It **also edits `index.md` row 22 (line 46), the same line we edit → a textual conflict is certain** for whichever PR merges second. Resolution: keep both clauses in the row-22 V-Spec cell, #503's first, then #504's, before the closing `)`.
- PRs #534, #537, #538, #539 and #542 edit other `index.md` rows (1-2, 15/D-2, 3, 18-19 and D-1). Those are separate hunks, so the risk is low. #538 edits `ux_guidelines_test.dart` and #542 edits `dialogs_golden_test.dart`. This plan edits neither.
- PR #534 edits `main_container.dart`, `user_profile.dart` and the drawer goldens. This plan touches none of them.
- PR #396 touches no file in this plan.

---

### Task 1: Fail-closed admin-gate helper in `ProfileService`

**Files:**
- Modify: `app/lib/services/profile_service.dart`
- Test: `app/test/unit/services/profile_service_test.dart`
- Also commit: `docs/superpowers/plans/2026-12-18-issue-504-admin-brands-server-gate.md` (this plan)

**Interfaces:**
- Produces (Task 2 relies on these exact names):
  - top-level `typedef AdminCheck = Future<bool> Function();` in `profile_service.dart`, with a doc comment: "Resolves the server-trusted admin flag, e.g. [ProfileService.fetchIsAdmin]."
  - `static Future<bool> ProfileService.resolveAdminGate(AdminCheck check)`. It returns `await check()` and returns `false` on any thrown error or failed future, whether the throw is synchronous or asynchronous. Its doc comment says it fails closed, the same as the `fetchIsAdmin` contract.

- [ ] **Step 1: Write the failing tests.** Append this group inside `main()` in `profile_service_test.dart`:

```dart
  group('ProfileService.resolveAdminGate (#504)', () {
    test('returns true when the check resolves true', () async {
      expect(await ProfileService.resolveAdminGate(() async => true), isTrue);
    });

    test('returns false when the check resolves false', () async {
      expect(await ProfileService.resolveAdminGate(() async => false), isFalse);
    });

    test('fails closed when the check throws synchronously', () async {
      expect(
        await ProfileService.resolveAdminGate(() => throw StateError('boom')),
        isFalse,
      );
    });

    test('fails closed when the check future completes with an error', () async {
      expect(
        await ProfileService.resolveAdminGate(
          () => Future<bool>.error(Exception('network')),
        ),
        isFalse,
      );
    });
  });
```

- [ ] **Step 2: Run it and check that it fails.**
Run: `env -C <worktree>/app <flutter> test test/unit/services/profile_service_test.dart`
Expected: compile error `Member not found: 'ProfileService.resolveAdminGate'`.

- [ ] **Step 3: Implement** the `AdminCheck` typedef and `resolveAdminGate` from the Interfaces block in `profile_service.dart`. Use a `try { return await check(); } catch (_) { return false; }` body. The `await` must sit inside the `try`, so that both synchronous throws and failed futures are caught.

- [ ] **Step 4: Run it and check that it passes.**
Run: `env -C <worktree>/app <flutter> test test/unit/services/profile_service_test.dart`
Expected: `All tests passed!` (10 tests).

- [ ] **Step 5: Commit** (one command per call):

```
git -C <worktree> add docs/superpowers/plans/2026-12-18-issue-504-admin-brands-server-gate.md app/lib/services/profile_service.dart app/test/unit/services/profile_service_test.dart
git -C <worktree> commit -m "feat(admin): fail-closed admin-gate helper in ProfileService (#504)" -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"
```

---

### Task 2: `AdminBrandsScreen` enforces the server gate

**Files:**
- Modify: `app/lib/screens/admin_brands_screen.dart`
- Test: `app/test/widgets/screens/admin_brands_screen_test.dart`

**Interfaces:**
- Consumes: `AdminCheck` and `ProfileService.resolveAdminGate` (Task 1). Existing `ProfileService(SupabaseClient).fetchIsAdmin()`.
- Produces (public API; the callers `main_container.dart` and `integration_test/support/pages/admin_page.dart` stay source-compatible):
  - `const AdminBrandsScreen({Key? key, required SupabaseClient? client, VoidCallback? onLogout, ValueChanged<AdminDrawerDestination>? onDestinationSelected})`. The signature is unchanged. It now initialises `_isAdminOverride = null, _adminCheckOverride = null`.
  - `@visibleForTesting const AdminBrandsScreen.testable({Key? key, required BrandService brandService, bool isAdmin = true, AdminCheck? adminCheck, VoidCallback? onLogout, ValueChanged<AdminDrawerDestination>? onDestinationSelected})`. Without `adminCheck` the gate is `isAdmin` synchronously, on the first frame, as it is today. With `adminCheck` the async path runs and `isAdmin` is ignored.
  - Private fields: `final bool? _isAdminOverride;` and `final AdminCheck? _adminCheckOverride;`. The old `final bool _isAdminOverride` is replaced.

- [ ] **Step 1: Add a fetch counter to the test fake.** In `admin_brands_screen_test.dart`, give `_FakeBrandService` an `int fetchCount = 0;` field. Increment it as the first statement of `fetchBrands()`, before the `throwOnFetch` check. Add `import 'dart:async';` at the top (for `Completer`).

- [ ] **Step 2: Write the failing tests.** Add this line to the existing `'shows denied view when isAdmin=false'` test, after the existing expectations: hoist the `_FakeBrandService()` into a `final service = _FakeBrandService();` and add `expect(service.fetchCount, 0, reason: 'a denied screen never fetches brands');`. Then add these at the top of `main()` and as a new group:

```dart
  // A real client with no session: fetchIsAdmin short-circuits to false with
  // no network. Created in setUpAll, outside the widget tester's fake-async
  // zone, so its internals leave no pending timers in the tests.
  late SupabaseClient noSessionClient;
  setUpAll(() {
    noSessionClient = SupabaseClient(
      'http://localhost',
      'anon-key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
  });
  tearDownAll(() => noSessionClient.dispose());
```

```dart
  group('AdminBrandsScreen — server admin gate (#504)', () {
    const deniedText = 'הגישה מוגבלת למנהלים בלבד';
    const adminHeader = 'ניהול מותגים מאושרים';
    const brand = Brand(id: '1', name: 'תנובה', isVerified: true);

    testWidgets('shows a spinner and fetches nothing while the check is pending',
        (tester) async {
      final service = _FakeBrandService(brands: [brand]);
      final check = Completer<bool>();
      await tester.pumpWidget(_wrap(AdminBrandsScreen.testable(
        brandService: service,
        adminCheck: () => check.future,
      )));
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text(adminHeader), findsNothing);
      expect(find.text(deniedText), findsNothing);
      expect(service.fetchCount, 0);
    });

    testWidgets('a check resolving true shows the admin body and fetches brands once',
        (tester) async {
      final service = _FakeBrandService(brands: [brand]);
      final check = Completer<bool>();
      await tester.pumpWidget(_wrap(AdminBrandsScreen.testable(
        brandService: service,
        adminCheck: () => check.future,
      )));
      check.complete(true);
      await tester.pump();
      await tester.pump();
      expect(find.text(adminHeader), findsOneWidget);
      expect(find.text('תנובה'), findsOneWidget);
      expect(find.text(deniedText), findsNothing);
      expect(service.fetchCount, 1);
    });

    testWidgets('a check resolving false shows the denied view and fetches nothing',
        (tester) async {
      final service = _FakeBrandService(brands: [brand]);
      await tester.pumpWidget(_wrap(AdminBrandsScreen.testable(
        brandService: service,
        adminCheck: () async => false,
      )));
      await tester.pump();
      expect(find.byIcon(Icons.lock), findsOneWidget);
      expect(find.text(deniedText), findsOneWidget);
      expect(find.text(adminHeader), findsNothing);
      expect(service.fetchCount, 0);
    });

    testWidgets('a throwing check fails closed to the denied view', (tester) async {
      final service = _FakeBrandService(brands: [brand]);
      await tester.pumpWidget(_wrap(AdminBrandsScreen.testable(
        brandService: service,
        adminCheck: () async => throw Exception('profiles read failed'),
      )));
      await tester.pump();
      expect(find.text(deniedText), findsOneWidget);
      expect(find.text(adminHeader), findsNothing);
      expect(service.fetchCount, 0);
    });

    testWidgets('disposing before the check resolves throws nothing', (tester) async {
      final check = Completer<bool>();
      await tester.pumpWidget(_wrap(AdminBrandsScreen.testable(
        brandService: _FakeBrandService(brands: [brand]),
        adminCheck: () => check.future,
      )));
      await tester.pumpWidget(const SizedBox());
      check.complete(true);
      await tester.pump();
      expect(tester.takeException(), isNull);
    });

    testWidgets('production constructor without a session shows the denied view (ADM-01, #504)',
        (tester) async {
      await tester.pumpWidget(_wrap(AdminBrandsScreen(client: noSessionClient)));
      await tester.pump();
      expect(find.text(deniedText), findsOneWidget);
      expect(find.text(adminHeader), findsNothing);
    });
  });
```

- [ ] **Step 3: Run the tests and check that they fail.**
Run: `env -C <worktree>/app <flutter> test test/widgets/screens/admin_brands_screen_test.dart`
Expected: compile error `No named parameter with the name 'adminCheck'`. If you temporarily comment out the `adminCheck` tests, the production-constructor test fails with `Found 0 widgets with text "הגישה מוגבלת למנהלים בלבד"`, which is the issue's symptom.

- [ ] **Step 4: Implement the gate in `admin_brands_screen.dart`:**
  - Import `'../services/profile_service.dart'`.
  - Fields and constructors as in the Interfaces block. Drop the stale `.testable` doc line about the "optional [isAdmin] override" only if it no longer reads true. Otherwise extend it to mention `adminCheck`.
  - State: add `bool? _isAdmin;` (`null` = checking). In `initState`, after the search-listener setup and in place of the unconditional `_loadBrands()`:
    - if `widget._adminCheckOverride == null && widget._isAdminOverride != null`: set `_isAdmin = widget._isAdminOverride` synchronously and call `_loadBrands()` only when it is `true`;
    - otherwise call `_checkAdmin(widget._adminCheckOverride ?? ProfileService(widget.client!).fetchIsAdmin)`.
  - `Future<void> _checkAdmin(AdminCheck check)`: `await ProfileService.resolveAdminGate(check)`, then `if (!mounted) return;`, then `setState(() => _isAdmin = result)`, then `_loadBrands()` only if `result`.
  - `_loadBrands`: add `if (!mounted) return;` after the `await` in the success path and at the top of the `catch` (before its `setState`). The toast then no longer needs its own `if (mounted)`.
  - `build` body: `switch (_isAdmin) { null => Center(child: CircularProgressIndicator(color: cs.primary)), true => _buildAuthorisedBody(), false => _buildDeniedBody() }`. Keep the AppBar and `endDrawer` unchanged.

- [ ] **Step 5: Run the tests and check that they pass.**
Run: `env -C <worktree>/app <flutter> test test/widgets/screens/admin_brands_screen_test.dart`
Expected: `All tests passed!` (23 tests: the existing 17 plus 6 new).

- [ ] **Step 6: Check that the existing goldens did not move.**
Run: `env -C <worktree>/app <flutter> test --tags golden test/goldens/admin_brands_golden_test.dart`
Expected: `All tests passed!`. Do **not** pass `--update-goldens`. A failure here means the sync `.testable` path changed, so fix the code, not the baseline.

- [ ] **Step 7: Commit:**

```
git -C <worktree> add app/lib/screens/admin_brands_screen.dart app/test/widgets/screens/admin_brands_screen_test.dart
git -C <worktree> commit -m "fix(admin-brands): screen enforces the server admin gate on direct navigation (#504)" -m "The production constructor hardwired admin. It now checks profiles.is_admin via ProfileService.fetchIsAdmin, shows a spinner while checking, fails closed to the TB11 denied view and never fetches brands for a non-admin." -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"
```

---

### Task 3: Un-skip ADM-01 (pushed screen) and update the docs

**Files:**
- Modify: `app/integration_test/suite_c_test.dart:437-444`
- Modify: `docs/testing/e2e-suite-c.md:63`
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/admin-trusted-brands.md:239,241-246`
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/index.md:46`

**Interfaces:**
- Consumes: `AdminPage.pushProductionBrandsScreen()` and `AdminPage.deniedTitle` (existing, unchanged); `pumpUntilFound` from `integration_test/support/harness/e2e_waits.dart` (already imported by the suite).

- [ ] **Step 1: Un-skip the E2E case.** In `suite_c_test.dart`, delete the line `// Skipped: spec divergence, see #504.` and remove `skip: true, ` from the `'ADM-01 (pushed screen) …'` `testWidgets`. The gate is now async (a real `profiles` round trip in E2E), so replace the immediate `expect(find.text(AdminPage.deniedTitle), findsOneWidget);` with:

```dart
      await pumpUntilFound(tester, find.text(AdminPage.deniedTitle));
      expect(find.text(AdminPage.deniedTitle), findsOneWidget);
      expect(find.text('ניהול מותגים מאושרים'), findsNothing);
```

- [ ] **Step 2: Analyze the integration suites.**
Run: `env -C <worktree>/app <flutter> analyze integration_test`
Expected: `No issues found!`

- [ ] **Step 3: Update `docs/testing/e2e-suite-c.md` line 63.** Change the status cell `skipped → #504` to `runs`. Leave the rest of the row unchanged.

- [ ] **Step 4: Update the spec `admin-trusted-brands.md`.**
  - §6.3: replace the last bullet (`- Profile/admin-gate check is passed down from \`AppShell\` via a \`bool isAdmin\` prop or read from \`SharedPreferences\` (key \`is_admin\`).`) with:
    `- \`bool? _isAdmin\` — the admin gate: \`null\` while the server check runs, then \`true\` / \`false\` (§6.4).`
  - §6.4: keep the heading and replace the body (the paragraph and its three bullets) with:

```markdown
The gate is the server-trusted `profiles.is_admin` flag (#47), read by `ProfileService.fetchIsAdmin`. The client-mutable SharedPreferences `is_admin` flag is no longer an authority. The gate is enforced in three places:
- `AppShell` reads it on session load into `UserProfile.isAdmin`, which selects the admin drawer and shows the settings "נהל מותגים" row to admins only.
- The screen itself enforces the gate (§5.9) on every open, including direct navigation (#504). The production constructor runs `fetchIsAdmin` and shows a centred `CircularProgressIndicator` while it runs. It fails closed: a non-admin, no session or a failed read shows the §5.9 denied view, and brands are never fetched.
- Writes are enforced server-side by the `brands_admin_*` RLS policies (`is_admin()`), whatever the UI shows.
```

- [ ] **Step 5: Update `index.md` row 22 (line 46), V-Spec cell only.** Append this clause at the end of the V-Spec cell, just before its closing `)`, whatever text currently precedes it (if #543 merged first, it goes after #503's clause):
  `; #504 TB11 is now enforced by the screen itself (§6.4) — the production \`AdminBrandsScreen\` checks the server-trusted \`profiles.is_admin\` via \`ProfileService.fetchIsAdmin\` on open (spinner while checking; fails closed to the §5.9 denied view on non-admin, no session or a failed read, and never fetches brands), so direct navigation no longer renders the admin layout for a non-admin; E2E ADM-01 (pushed screen) un-skipped`
  Do not change any other cell or row.

- [ ] **Step 6: Check for local paths.**
Run: `git -C <worktree> grep -n --untracked -e "/hom[e]/" -- docs`
Expected: no output.

- [ ] **Step 7: Commit:**

```
git -C <worktree> add app/integration_test/suite_c_test.dart docs/testing/e2e-suite-c.md docs/superpowers/specs/2026-05-19-stitch-screens/admin-trusted-brands.md docs/superpowers/specs/2026-05-19-stitch-screens/index.md
git -C <worktree> commit -m "test(e2e): un-skip ADM-01 pushed screen; document the TB11 server gate (#504)" -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"
```

---

### Task 4: Full verification

Run each command separately. If any fails, fix it in the owning task's files, re-run, and commit the fix with the same trailer.

- [ ] `env -C <worktree>/app <flutter> pub get`. Expected: exits 0.
- [ ] `env -C <worktree>/app <flutter> analyze lib test`. Expected: `No issues found!`
- [ ] `env -C <worktree>/app <flutter> analyze integration_test`. Expected: `No issues found!`
- [ ] `env -C <worktree>/app <flutter> test --exclude-tags golden`. Expected: `All tests passed!` Record the pass count for the PR.
- [ ] `env -C <worktree>/app <flutter> test --tags golden`. Expected: `All tests passed!`, with no golden regenerated and no PNG in `git -C <worktree> status --porcelain`.

---

### Task 5: Integrate (A7–A9)

- [ ] **A7: Check for foreign commits.** Run `git -C <worktree> fetch origin`, then `git -C <worktree> log origin/master..HEAD --oneline`. Expected: exactly the 3 (or more, if Task 4 added fix commits) #504 commits from this plan. If any commit is not yours, STOP. Do not push, and report `STOPPED foreign commits on branch`.
- [ ] **A8: Push and open the PR.** Run `git -C <worktree> push -u origin agent/issue-504-admin-brands-server-gate`. Write the PR body with the Write tool to the session scratchpad (not the repo), then run `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-504-admin-brands-server-gate --title "fix(admin-brands): screen enforces the server admin gate (#504)" --body-file <scratch>/pr-504.md`. The body must contain:
  - `Closes #504`
  - Summary: the production constructor hardwired admin. The screen now checks `profiles.is_admin` via `ProfileService.fetchIsAdmin` (fail-closed `resolveAdminGate`), shows a spinner while checking, shows the §5.9 denied view to non-admins, and never fetches brands for them. `.testable(isAdmin:)` is unchanged; a new `adminCheck:` drives the async path in tests. No caller changes. ADM-01 (pushed screen) is un-skipped, and the spec §6.3/§6.4, `e2e-suite-c.md` and `index.md` row 22 are updated.
  - Results: the `analyze lib test`, `analyze integration_test`, `test --exclude-tags golden` (with count) and `test --tags golden` results. State that no goldens were regenerated.
  - **"E2E was not executed in this pass"**: ADM-01 (pushed screen) is un-skipped but was not run locally (shared Supabase stack). It now waits for the async gate with `pumpUntilFound`.
  - Conflict note: `index.md` row 22 conflicts with open PR #543 (#503). Resolve by keeping both clauses.
  - Final line: `🤖 Generated with [Claude Code](https://claude.com/claude-code)`
- [ ] **A9: Comment and release the claim.** Run `gh issue comment 504 --repo Maortz/allergy-detector --body "Fix proposed in <PR URL>: AdminBrandsScreen now enforces the server admin gate itself (TB11, §5.9/§6.4); ADM-01 (pushed screen) un-skipped (E2E not run in this pass)."`, then `gh issue edit 504 --repo Maortz/allergy-detector --remove-label agent-in-progress`.
