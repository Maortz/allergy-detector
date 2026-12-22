# Issue #587: ADM-03 add-brand saves (tap after a frame) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make the nightly E2E case `ADM-03 admin brands: search filters, add brand, toggle verified` (Suite C, web and Android) pass by fixing the test step that taps "שמור שינויים" before the add-brand sheet's save button is enabled.

**Architecture:** The fix is in the **test**, not in the app or the schema. A new page-object method `AdminPage.fillBrandNameAndSave(String name)` types the brand name, pumps one frame (so the sheet rebuilds the save button enabled), then taps save. `suite_c_test.dart` ADM-03 calls it instead of the inline `enterText` + `tap`. A widget test in `app/test/e2e_fixtures/` drives the real `AdminBrandsScreen` + add-brand sheet through that method (and pins the root cause: a tap in the same frame as `enterText` saves nothing).

**Tech Stack:** Flutter / Dart, `flutter_test`, `integration_test`, Supabase local stack (scratch copy) for the E2E re-run.

**Spec:** issue #587 (acceptance criteria), `docs/superpowers/specs/2026-05-19-stitch-screens/admin-brand-form.md` (save button disabled while the name is empty; this plan does not change that behaviour), `docs/testing/e2e-suite-c.md` (ADM-03 row, already "runs"; unchanged).

## Root cause (established by the planner, with evidence)

`AdminBrandFormSheet`'s save button is `onPressed: _isSaving || !_isValid ? null : _save`, where `_isValid` is `_nameController.text.trim().isNotEmpty`, re-evaluated by a `setState` from the controller listener, so only on the **next frame** (`app/lib/widgets/admin_brand_form_sheet.dart`, unchanged since #9). `WidgetTester.enterText` does not pump a frame (the same trap as #530, documented in `integration_test/support/pages/search_page.dart`). ADM-03 does:

```dart
await tester.enterText(find.widgetWithText(TextField, 'הזן שם מותג'), added);
await tester.tap(find.text('שמור שינויים'));   // no frame in between
await pumpUntilFound(tester, find.text(AdminPage.brandSaved)); // 45 s timeout
```

so the tap hits the still-disabled `ElevatedButton`, `_save` never runs, no row is written, no toast appears, and `pumpUntilFound` times out after 45 s. ADM-04 (UI) taps the same button without typing first (edit sheet, name prefilled, button already enabled), which is why it passes.

Evidence:
1. Planner widget repro against the real `AdminBrandsScreen.testable` + sheet with a fake `BrandService`: after `enterText`, `ElevatedButton.onPressed == null`; tap → `saveBrand` calls = 0, toast count 0. With one `tester.pump()` between `enterText` and the tap: `onPressed != null`, `saveBrand` called once, "המותג נשמר" found once.
2. DB layer is fine: on the scratch stack, as role `authenticated` with a `profiles.is_admin = true` uid, the exact upsert `BrandService.saveBrand` issues for a new brand (`insert (name_he, logo_url, is_verified, notes) ... on conflict (id) do update ... returning`) succeeds (trust_score 0.5, last_updated set), and the follow-up `update ... set is_verified = true` succeeds through `brands_set_last_updated` (transaction rolled back). ADM-04 (RLS) also passes in the nightly. So neither the `brands_admin_insert` policy (#504/#544) nor the #543 columns/trigger are involved.
3. History: ADM-03 was `skip: true` until #543 (ecd220b) un-skipped it; the first nightly after that (50464558698) is the first failing one. The case has never passed; nothing regressed in the app.
4. Scratch-stack baseline (planner, 2026-12-22, web, `suite_c_test.dart` at origin/master 4793f50, before the fix): of the 22 Suite C cases exactly **2 fail**, the same two as nightly run 51021071917: `ADD-05 step-1 lookup offline: submit still refuses a second product` (`Bad state: No element` in `add_product_page.dart` `tapKey`, issue #588, out of scope) and `ADM-03 ...` (`Timed out after 0:00:45 waiting for ... "המותג נשמר"`). All other 20 pass.
5. Fix validated by the planner (then reverted, so the executor implements it from this plan): with exactly Task 1's code, the same scratch run shows **only ADD-05 failing**; ADM-03 passed and wrote `ADM-03-search`, `ADM-03-added`, `ADM-03-toggled`; the widget test passed 2/2; `flutter analyze lib test integration_test` reported no issues; `flutter test --exclude-tags golden` passed (2401 tests, 14 skipped).

## Global Constraints

- RTL-only app: no LTR test variants.
- Hebrew copy is exact: `'הזן שם מותג'` (name hint), `'שמור שינויים'` (save), `'המותג נשמר'` (saved toast), `'הוספת מותג חדש'` (add button and sheet title).
- Do not change `app/lib/**` (the app is correct), `supabase/**`, or anything for ADD-05 (#588 is next, same `suite_c_test.dart`; touch only the ADM-03 body there). Avoid `scripts/ci/**`, `scripts/e2e/nightly-report.sh` (#592) and search-scan files (#584).
- One shell command per tool call, no `&&` / `;` chaining. Flutter: `$HOME/development/flutter/bin/flutter`, run as `env -C <repo>/app $HOME/development/flutter/bin/flutter <args>` where `<repo>` is this worktree (`.claude/worktrees/issue-587` under the main checkout).
- Never touch the shared Supabase stack (project `allergy-detector`, ports 54321-54327) or the hosted project. E2E only against the scratch stack `allergy-detector-issue587` (ports 56xxx), see Task 2.
- Every commit message ends with exactly `Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>`; check with `git -C <repo> log -1 --format=%B` after each commit and before pushing.
- No absolute home paths in committed text, PR body or issue comments (`<repo>`, `$HOME/...` instead). No bare `@name` in GitHub text. Never merge, approve, force-push or push to master.

## Review Focus

- A tap on "שמור שינויים" in the same frame as typing must not be relied on: the widget test pins that it saves nothing, so nobody "simplifies" the pump away.
- New brand has no `id`: `Brand.toJson` must omit `id` so the DB default applies; the widget test asserts the saved `Brand.id` is null.
- After save the sheet closes, the saved toast shows on the parent screen and the list reloads (ADM-03's toggle step depends on the reloaded row): asserted in the widget test (`fetchCount == 2`, new name listed, name field gone).
- The tap on "הוספת מותג חדש" must stay exactly where it is in ADM-03 (no extra pump after clearing the search): a pump there would re-layout the full list and could push the add button below the fold on web, turning a fixed case into a missed tap.
- ADD-05 stays failing until #588; it must not be "fixed" or skipped here.

---

### Task 1: `AdminPage.fillBrandNameAndSave` + widget test, wire it into ADM-03

**Files:**
- Create: `app/test/e2e_fixtures/admin_page_add_brand_test.dart`
- Modify: `app/integration_test/support/pages/admin_page.dart` (constants block, new method after `openBrandsFromDrawer`)
- Modify: `app/integration_test/suite_c_test.dart` (ADM-03 body only, the two lines `enterText(... 'הזן שם מותג' ...)` / `tap(find.text('שמור שינויים'))`)

**Interfaces:**
- Produces: `static const brandNameHint = 'הזן שם מותג';`, `static const saveBrandButton = 'שמור שינויים';` and `Future<void> fillBrandNameAndSave(String name)` on `AdminPage`.

- [ ] **Step 1: Write the failing widget test** `app/test/e2e_fixtures/admin_page_add_brand_test.dart` (precedent: `search_page_wait_test.dart`, #530):

```dart
import 'package:app/models/brand.dart';
import 'package:app/screens/admin_brands_screen.dart';
import 'package:app/services/brand_service.dart';
import 'package:app/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../integration_test/support/pages/admin_page.dart';

const _added = 'E2E-C adm03';

void main() {
  Future<_FakeBrandService> openAddBrandSheet(WidgetTester tester) async {
    final service = _FakeBrandService();
    await tester.pumpWidget(MaterialApp(
      theme: buildAppTheme(),
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: AdminBrandsScreen.testable(brandService: service),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text(AdminPage.addBrandButton));
    await tester.pumpAndSettle();
    expect(find.text(AdminPage.brandNameHint), findsOneWidget);
    return service;
  }

  // #587: the sheet's save button is disabled while the name is empty and is
  // rebuilt enabled only on the next frame. `enterText` pumps no frame, so
  // ADM-03 tapped the still-disabled button and never saw "המותג נשמר".
  testWidgets('a tap in the frame of enterText hits the disabled save button',
      (tester) async {
    final service = await openAddBrandSheet(tester);
    await tester.enterText(
        find.widgetWithText(TextField, AdminPage.brandNameHint), _added);
    await tester.tap(find.text(AdminPage.saveBrandButton));
    await tester.pumpAndSettle();
    expect(service.saved, isEmpty);
    expect(find.text(AdminPage.brandSaved), findsNothing);
  });

  testWidgets(
      'AdminPage.fillBrandNameAndSave saves the brand, shows the saved toast '
      'and reloads the list', (tester) async {
    final service = await openAddBrandSheet(tester);
    await AdminPage(tester).fillBrandNameAndSave(_added);
    await tester.pumpAndSettle();
    expect(service.saved.map((b) => b.name), [_added]);
    expect(service.saved.single.id, isNull, reason: 'a new brand has no id');
    expect(find.text(AdminPage.brandSaved), findsOneWidget);
    expect(find.text(AdminPage.brandNameHint), findsNothing,
        reason: 'the sheet closed');
    expect(service.fetchCount, 2, reason: 'initial load + reload after save');
    expect(find.text(_added), findsOneWidget);
  });
}

class _FakeBrandService extends BrandService {
  _FakeBrandService() : super(_FakeSupabaseClient());

  final List<Brand> _brands = [const Brand(id: 'b1', name: 'תנובה')];
  final List<Brand> saved = [];
  int fetchCount = 0;

  @override
  Future<List<Brand>> fetchBrands() async {
    fetchCount++;
    return List.of(_brands);
  }

  @override
  Future<Brand> saveBrand(Brand brand) async {
    saved.add(brand);
    final stored = brand.copyWith(id: 'b${_brands.length + 1}');
    _brands.add(stored);
    return stored;
  }
}

class _FakeSupabaseClient extends Fake implements SupabaseClient {}
```

- [ ] **Step 2: Run it, expect a compile failure**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/e2e_fixtures/admin_page_add_brand_test.dart`
Expected: FAIL to load, errors like `Member not found: 'brandNameHint'` / `The method 'fillBrandNameAndSave' isn't defined for the type 'AdminPage'`.

- [ ] **Step 3: Add the constants and the method to `AdminPage`** (`app/integration_test/support/pages/admin_page.dart`)

After `static const brandSearchHint = 'הקלד שם מותג…';` add `brandNameHint = 'הזן שם מותג'` and `saveBrandButton = 'שמור שינויים'`. After `openBrandsFromDrawer()` add:

```dart
  /// Types [name] into the open add/edit brand sheet and taps "שמור שינויים".
  ///
  /// The save button stays disabled until a frame rebuilds the sheet after
  /// the name changes, and `enterText` does not pump one (#587, like #530).
  /// Without the `pump()` the tap lands on the disabled button and nothing is
  /// saved.
  Future<void> fillBrandNameAndSave(String name) async {
    await tester.enterText(
        find.widgetWithText(TextField, brandNameHint), name);
    await tester.pump();
    await tester.tap(find.text(saveBrandButton));
  }
```

(`TextField` and `find` are already available through the file's `material.dart` / `flutter_test.dart` imports.)

- [ ] **Step 4: Run the widget test, expect PASS**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/e2e_fixtures/admin_page_add_brand_test.dart`
Expected: `+2: All tests passed!` (the planner ran exactly this code: both pass). As a red/green sanity check, temporarily delete the `await tester.pump();` line: the second test must fail (`saved` empty); restore it.

- [ ] **Step 5: Use the method in ADM-03** (`app/integration_test/suite_c_test.dart`, ADM-03 only). Replace

```dart
      await tester.enterText(find.widgetWithText(TextField, 'הזן שם מותג'), added);
      await tester.tap(find.text('שמור שינויים'));
```

with

```dart
      await a.fillBrandNameAndSave(added);
```

Leave every other line of ADM-03 (including `enterText(... brandSearchHint ..., '')` directly followed by the add-button tap, with no pump in between) and every other test unchanged.

- [ ] **Step 6: Static checks and the unit suite**, one command each, from `<repo>/app`:

1. `env -C <repo>/app $HOME/development/flutter/bin/flutter pub get`, expect `Got dependencies!` (or "Changed N dependencies").
2. `env -C <repo>/app $HOME/development/flutter/bin/flutter analyze lib test integration_test`, expect `No issues found!`.
3. `env -C <repo>/app $HOME/development/flutter/bin/flutter test --exclude-tags golden`, expect `All tests passed!`.

- [ ] **Step 7: Commit**

```
git -C <repo> add app/test/e2e_fixtures/admin_page_add_brand_test.dart app/integration_test/support/pages/admin_page.dart app/integration_test/suite_c_test.dart
git -C <repo> commit -m "fix(e2e): ADM-03 pumps a frame before tapping the enabled brand save button (#587)" -m "enterText pumps no frame, so the add-brand sheet's save button was still disabled when ADM-03 tapped it: nothing was saved and the saved toast never came. AdminPage.fillBrandNameAndSave types, pumps, then taps; a widget test pins both the trap and the fix." -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"
git -C <repo> log -1 --format=%B
```

The last command must end with exactly the `Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>` line; if not, `git commit --amend` (the branch is not pushed yet) and re-check.

### Task 2: Scratch-stack E2E re-run of Suite C on web

The planner left the scratch stack **running**: project `allergy-detector-issue587`, workdir `$SCRATCH` = the planner's scratch dir `stack-587` (it contains `supabase/` with `project_id = "allergy-detector-issue587"` and every port 56xxx; API `http://127.0.0.1:56321`), env file `$SCRATCH/e2e.env.json`. The executor gets the absolute `$SCRATCH` path from the planner's report; never write it into committed text. If it is gone, recreate it per `docs/testing/local-supabase-e2e.md` "Isolated stack", but with `56\2` instead of `55\2` in the `sed` and `project_id = "allergy-detector-issue587"`, after `docker ps` shows nothing on 56xxx.

- [ ] **Step 1: Guard.** `grep -E "^project_id|^port" $SCRATCH/supabase/config.toml` must show `allergy-detector-issue587` and only 56xxx ports; `grep -c 56321 $SCRATCH/e2e.env.json` must print `1`. If anything shows 54xxx or project `allergy-detector`, stop.

- [ ] **Step 2: Run Suite C on web** (from the worktree root; the runner resets and seeds only the `$SCRATCH` stack; it prints a WARNING that the project is already running, which is expected for this scratch project):

`env -C <repo> PATH="$HOME/development/flutter/bin:$PATH" SUPABASE_WORKDIR=$SCRATCH E2E_ENV_FILE=$SCRATCH/e2e.env.json scripts/e2e/run.sh web --keep suite_c_test.dart`

(The suite argument is the file name `suite_c_test.dart`; plain `suite_c` is rejected with "suite not found".) Run it in the background, about 15 min.

Expected: ADM-03 no longer in the failure list; screenshots `ADM-03-search`, `ADM-03-added`, `ADM-03-toggled` written under `<repo>/build/e2e/<timestamp>/web/screens/`. Relative to the planner's baseline (see "Root cause" item 4), the only remaining failure may be ADD-05 (#588). Any other new failure is a regression: investigate before pushing.

- [ ] **Step 3: Android.** Do **not** run Android E2E (the attached `emulator-5554` may be shared). State in the PR that Android was not run and why the fix applies equally: the same `AdminPage` step runs on both platforms, the cause is frame scheduling in the test binding, not a platform API.

- [ ] **Step 4: Stop the scratch stack** (only this project): `supabase --workdir $SCRATCH stop --no-backup`, then `docker ps --format "{{.Names}}"` must list no `*_allergy-detector-issue587` container, and the `allergy-detector` containers must still be there.

### Task 3: A6 spec tracker

- [ ] **Step 1:** Skipped by design: no screen's code status changes (only test code changed), so `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` is not edited. `docs/testing/e2e-suite-c.md` already lists ADM-03 as "runs"; no change.

### Task 4: Drift check

- [ ] **Step 1:** `git -C <repo> fetch origin`
- [ ] **Step 2:** `git -C <repo> log HEAD..origin/master --oneline -- app/integration_test/suite_c_test.dart app/integration_test/support/pages/admin_page.dart app/lib/widgets/admin_brand_form_sheet.dart`. If it prints commits (for example #588 landed first), `git -C <repo> rebase origin/master`, keep both sides' intent in `suite_c_test.dart`, and re-run Task 1 Step 6.
- [ ] **Step 3:** `git -C <repo> log origin/master..HEAD --oneline` must list only this branch's commits (the plan commit and Task 1's commit); anything foreign must be removed before pushing.
- [ ] **Step 4:** `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs app` prints nothing.

### Task 5: Push and open the PR

- [ ] **Step 1:** `git -C <repo> log -1 --format=%B` ends with the Sonnet trailer (check every commit with `git -C <repo> log origin/master..HEAD --format=%B`).
- [ ] **Step 2:** `git -C <repo> push -u origin agent/issue-587-adm03-brand-save`
- [ ] **Step 3:** `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-587-adm03-brand-save --title "fix(e2e): ADM-03 taps the brand save button only after it is enabled (#587)" --body-file <file>` with a body (written to a scratch file, no absolute home paths) that contains:
  - `Closes #587`
  - **Root cause:** the add-brand sheet enables "שמור שינויים" only on the frame after the name changes; `enterText` pumps no frame, so ADM-03 tapped the disabled button, nothing was saved and "המותג נשמר" never appeared (45 s timeout). The case had been skipped until #543 and never passed. RLS (`brands_admin_insert`, #504/#544) and the #543 columns/`brands_set_last_updated` trigger were checked and are fine (admin upsert + toggle via psql on a scratch stack; ADM-04 passes).
  - **Fix location:** test only (`AdminPage.fillBrandNameAndSave`, used by ADM-03). No app, schema or seed change.
  - **What was run:** widget test `test/e2e_fixtures/admin_page_add_brand_test.dart`; `flutter analyze lib test integration_test` (0 issues); `flutter test --exclude-tags golden`; `scripts/e2e/run.sh web --keep suite_c_test.dart` on an isolated scratch Supabase stack (ports 56xxx), with the before/after Suite C results (ADD-05 still failing, tracked by #588).
  - **Not run:** Android E2E (shared emulator); reasoning for why the fix applies to Android.
  - Last line: `🤖 Generated with [Claude Code](https://claude.com/claude-code)`

### Task 6: Report on the issue and release the claim (A9)

- [ ] **Step 1:** `gh issue comment 587 --repo Maortz/allergy-detector --body "<PR link>: root cause is a missing frame between typing the brand name and tapping save in ADM-03 (test-only fix). Web Suite C re-run on a scratch stack: ADM-03 passes; Android not run (shared emulator)."` (adjust to the actual results; no bare `@name`).
- [ ] **Step 2:** `gh issue edit 587 --repo Maortz/allergy-detector --remove-label agent-in-progress`
