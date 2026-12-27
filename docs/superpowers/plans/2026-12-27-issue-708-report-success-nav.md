# Report-success navigation (#708) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking. In the issue-implementer pipeline, the execution agent runs it inline (no sub-agents).

**Goal:** After a product report is sent, "חזרה לדף הבית" opens the Home tab and the success screen's back arrow returns to the screen the report was opened from.

**Architecture:** The bug: `FeedbackScreen._submit` (`app/lib/screens/feedback_screen.dart`) replaces itself with `FeedbackSuccessScreen` and passes `onHome: () => Navigator.of(context).pop()`, where `context` is the form's, which is unmounted by the time anything is tapped, so both taps throw. Both the CTA and the back arrow call `onHome`. The fix moves navigation into `FeedbackSuccessScreen`, which always uses its own (mounted) `BuildContext`:
- `onHome` becomes optional. When null (the production path), the CTA calls the existing `MainContainer.switchToTab(context, 0)`. That pops every route above the root and selects tab 0 on the live `MainContainer` (via `MainContainer.rootKey`). The bottom nav on the same screen already uses this, so there is no new routing mechanism and no refactor.
- The back arrow no longer calls `onHome`. It calls `Navigator.of(context).maybePop()`. Because the form was `pushReplacement`-ed, popping lands on the opener (product page, search results, add-product duplicate sheet, or a `MainContainer` tab), exactly like system back does today.
- `FeedbackScreen` stops passing `onHome`.

**Tech Stack:** Flutter / Dart, `flutter_test` widget tests, single root `Navigator` (no nested navigators in `app/lib`).

**Spec:** `docs/superpowers/specs/2026-05-19-stitch-screens/report-success.md` (§5.2 CTA, §5.4 back), plus issue #708's acceptance criteria. Where §5.4 says back should behave like the CTA, the issue's AC wins ("The back arrow returns to the screen from which the report was opened", matching today's system back). Task 3 updates §5.2/§5.4 to match.

## Global Constraints

- `<repo>` is the repository root. Run `flutter`/`dart` from `<repo>/app` (e.g. `env -C <repo>/app flutter test ...`). Never write an absolute local path in any committed or published text.
- One shell command per tool call, no `&&` chaining.
- Hebrew copy is verbatim: CTA `חזרה לדף הבית`, back tooltip `חזרה`, submit `שלח דיווח לבדיקה`, product-page entry `דווח על טעות`, headline `הדיווח נשלח בהצלחה!`.
- Home is bottom-nav index `0` (`בית`), then `1` סריקה, `2` קהילה, `3` מועדפים (`app/lib/widgets/bottom_nav_bar.dart`).
- Never `pumpAndSettle` while a `MainContainer` is mounted: the Scan tab's laser `AnimationController` repeats forever (CLAUDE.md). Use fixed-duration pumps.
- No visual change: do not regenerate any golden (`report_success_golden_test.dart` stays as is). Do not run release-mode `flutter build`, and do not start or reset a local Supabase stack. CI builds.
- Staff-level standards: navigation stays inside the widget that owns a mounted context, `const` constructors where possible, theme tokens unchanged, RTL only (no LTR test variants).

## Review Focus

1. **Report opened above a `MainContainer` tab that is not Home** (e.g. from Community or Favorites): the CTA must land on Home (index 0), not on the opener tab. Covered by flow test B.
2. **Back arrow from a report opened above a `MainContainer` tab**: it must return to that same tab, not jump to Home. Covered by flow test C.
3. **A tap on a stale context must not be swallowed silently**: every flow test asserts `tester.takeException()` is null, so a regression back to a stale context fails loudly.
4. **Success screen rendered alone** (goldens, a11y, isolated tests, so there is no route below it): the back arrow must not throw or pop the app's last route. `maybePop()` is a no-op there. Covered by the existing isolated renders (golden/a11y/`styled_title_app_bars_test`), which keep passing `onHome: () {}` and must stay green.
5. **Callers that still inject `onHome`** (existing tests): an injected callback still wins for the CTA. The existing test `home CTA invokes onHome` stays green unchanged.

---

## File Structure

- Modify `app/lib/screens/feedback_success_screen.dart`: `onHome` becomes `VoidCallback?` with a context-based default, and the back arrow calls `maybePop`.
- Modify `app/lib/screens/feedback_screen.dart` (lines 113-121): push `const FeedbackSuccessScreen()` with no `onHome`.
- Create `app/test/widgets/screens/report_success_navigation_test.dart`: flow tests through the real form (`productReportRoute` / `ProductDetailsScreen` + `RecordingFeedbackService`).
- Modify `app/test/widgets/screens/feedback_success_screen_test.dart`: two contract tests for the screen in isolation.
- Modify `docs/superpowers/specs/2026-05-19-stitch-screens/report-success.md` §5.2 and §5.4.
- Modify `docs/superpowers/specs/2026-05-19-stitch-screens/index.md`: row 19 (`report-success`) only.

---

### Task 1: Failing flow tests through the real form

**Files:**
- Create: `app/test/widgets/screens/report_success_navigation_test.dart`

**Interfaces:**
- Consumes (all exist on master): `productReportRoute(Product, {FeedbackService? feedbackService})` (`app/lib/screens/product_report_route.dart`); `ProductDetailsScreen({product, userProfile, feedbackService})`; `MainContainer.rootKey`, `MainContainerState.setActiveTab(int)`, `MainContainerState.currentIndex`; `RecordingFeedbackService` (`app/test/helpers/recording_feedback_service.dart`); `TestFixtures.sampleProduct` / `TestFixtures.sampleProfile` (`app/test/helpers/test_fixtures.dart`); `buildAppTheme()` (`app/lib/theme/app_theme.dart`).

- [ ] **Step 1: Write the test file**

```dart
// Issue #708: after a report is sent, "חזרה לדף הבית" opens the Home tab and
// the back arrow returns to the screen the report was opened from. These
// tests go through the real report form and its real success screen, so
// they run the production navigation callbacks (the older tests inject
// their own `onHome`).
import 'package:app/models/user_profile.dart';
import 'package:app/screens/feedback_screen.dart';
import 'package:app/screens/feedback_success_screen.dart';
import 'package:app/screens/main_container.dart';
import 'package:app/screens/product_details.dart';
import 'package:app/screens/product_report_route.dart';
import 'package:app/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/recording_feedback_service.dart';
import '../../helpers/test_fixtures.dart';

const _reportLabel = 'דווח על טעות';
const _submitLabel = 'שלח דיווח לבדיקה';
const _homeLabel = 'חזרה לדף הבית';

/// The success screen's own app-bar back arrow (other screens below it also
/// have a "חזרה" tooltip).
Finder get _successBackArrow => find.descendant(
      of: find.byType(FeedbackSuccessScreen),
      matching: find.byTooltip('חזרה'),
    );

/// Runs a route transition to its end without pumpAndSettle: MainContainer's
/// Scan tab repeats its laser animation forever (CLAUDE.md).
Future<void> _pumpTransition(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}

/// Sends the open report form and checks the success screen replaced it.
Future<void> _sendReport(WidgetTester tester) async {
  expect(find.byType(FeedbackScreen), findsOneWidget);
  await tester.ensureVisible(find.text(_submitLabel));
  await tester.tap(find.text(_submitLabel));
  await _pumpTransition(tester);
  expect(find.byType(FeedbackSuccessScreen), findsOneWidget);
  expect(find.byType(FeedbackScreen), findsNothing);
}

/// Mounts the real MainContainer (registered on [MainContainer.rootKey]),
/// selects [tab], and opens the report form above it.
Future<void> _openReportAboveTab(WidgetTester tester, int tab) async {
  await tester.pumpWidget(MaterialApp(
    theme: buildAppTheme(),
    home: MainContainer(
      key: MainContainer.rootKey,
      userProfile: const UserProfile(hasCompletedOnboarding: true),
      allergens: const [],
      onProfileUpdated: (_) {},
    ),
  ));
  await tester.pump();
  MainContainer.rootKey.currentState!.setActiveTab(tab);
  await tester.pump();
  expect(MainContainer.rootKey.currentState!.currentIndex, tab);

  Navigator.of(MainContainer.rootKey.currentContext!).push(
    productReportRoute(
      TestFixtures.sampleProduct,
      feedbackService: RecordingFeedbackService(),
    ),
  );
  await _pumpTransition(tester);
}

void main() {
  setUp(() {
    // The favorite toggle and scan history read SharedPreferences.
    SharedPreferences.setMockInitialValues({});
  });

  group('report success navigation (#708)', () {
    testWidgets('A: the back arrow returns to the product page',
        (tester) async {
      final service = RecordingFeedbackService();
      await tester.pumpWidget(MaterialApp(
        theme: buildAppTheme(),
        home: ProductDetailsScreen(
          product: TestFixtures.sampleProduct,
          userProfile: TestFixtures.sampleProfile,
          feedbackService: service,
        ),
      ));
      await tester.scrollUntilVisible(find.text(_reportLabel), 200);
      await tester.tap(find.text(_reportLabel));
      await _pumpTransition(tester);
      await _sendReport(tester);
      expect(service.calls, hasLength(1));

      await tester.tap(_successBackArrow);
      await _pumpTransition(tester);

      expect(tester.takeException(), isNull);
      expect(find.byType(FeedbackSuccessScreen), findsNothing);
      expect(find.byType(FeedbackScreen), findsNothing);
      expect(find.byType(ProductDetailsScreen), findsOneWidget);
    });

    testWidgets('B: "חזרה לדף הבית" opens the Home tab', (tester) async {
      await _openReportAboveTab(tester, 2); // קהילה, away from Home
      await _sendReport(tester);

      await tester.tap(find.widgetWithText(FilledButton, _homeLabel));
      await _pumpTransition(tester);

      expect(tester.takeException(), isNull);
      expect(find.byType(FeedbackSuccessScreen), findsNothing);
      expect(MainContainer.rootKey.currentState!.currentIndex, 0);
    });

    testWidgets('C: the back arrow returns to the opener tab, not Home',
        (tester) async {
      await _openReportAboveTab(tester, 2);
      await _sendReport(tester);

      await tester.tap(_successBackArrow);
      await _pumpTransition(tester);

      expect(tester.takeException(), isNull);
      expect(find.byType(FeedbackSuccessScreen), findsNothing);
      expect(MainContainer.rootKey.currentState!.currentIndex, 2);
    });
  });
}
```

- [ ] **Step 2: Run it and confirm all three tests fail**

Run: `env -C <repo>/app flutter test test/widgets/screens/report_success_navigation_test.dart`
Expected: 3 failures. Each tap reports `This widget has been unmounted, so the State no longer has a context`, and the success screen is still found. If A, B or C fails for a different reason (setup: a missing fixture, a finder that matches more than one widget, a transition still running), fix the test setup before going on. Do not change app code in this task.

- [ ] **Step 3: Commit the red tests**

```bash
git -C <repo> add app/test/widgets/screens/report_success_navigation_test.dart
git -C <repo> commit -m "test(report): flow tests for leaving the report success screen (#708)" -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"
```

---

### Task 2: Success screen navigates with its own context

**Files:**
- Modify: `app/lib/screens/feedback_success_screen.dart` (fields at lines 9-22, app-bar `leading` at 39-43, `_buildHomeButton` at 194-199)
- Modify: `app/lib/screens/feedback_screen.dart:113-121`
- Test: `app/test/widgets/screens/feedback_success_screen_test.dart`

**Interfaces:**
- Produces: `const FeedbackSuccessScreen({super.key, VoidCallback? onHome, ValueChanged<int>? onNavTap})`. When `onHome` is null, the CTA calls `MainContainer.switchToTab(context, 0)`. The back arrow always calls `Navigator.of(context).maybePop()` and never calls `onHome`.

- [ ] **Step 1: Add two contract tests to `feedback_success_screen_test.dart`** (inside the existing group, after `home CTA invokes onHome`)

```dart
    testWidgets('back arrow pops to the previous route, not onHome (#708)',
        (tester) async {
      var homeTapped = false;
      final navKey = GlobalKey<NavigatorState>();
      await tester.pumpWidget(MaterialApp(
        navigatorKey: navKey,
        home: const Scaffold(body: Text('opener')),
      ));
      navKey.currentState!.push(MaterialPageRoute(
        builder: (_) => FeedbackSuccessScreen(onHome: () => homeTapped = true),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('חזרה'));
      await tester.pumpAndSettle();

      expect(find.byType(FeedbackSuccessScreen), findsNothing);
      expect(find.text('opener'), findsOneWidget);
      expect(homeTapped, isFalse);
    });

    testWidgets('without onHome, the home CTA returns to the first route (#708)',
        (tester) async {
      final navKey = GlobalKey<NavigatorState>();
      await tester.pumpWidget(MaterialApp(
        navigatorKey: navKey,
        home: const Scaffold(body: Text('root')),
      ));
      navKey.currentState!.push(MaterialPageRoute(
        builder: (_) => const Scaffold(body: Text('opener')),
      ));
      navKey.currentState!.push(MaterialPageRoute(
        builder: (_) => const FeedbackSuccessScreen(),
      ));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(FilledButton, 'חזרה לדף הבית'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byType(FeedbackSuccessScreen), findsNothing);
      expect(find.text('opener'), findsNothing);
      expect(find.text('root'), findsOneWidget);
    });
```

(No live `MainContainer` is mounted here, so `switchToTab` only pops. Tab selection is covered by flow test B.)

- [ ] **Step 2: Run them and confirm they fail**

Run: `env -C <repo>/app flutter test test/widgets/screens/feedback_success_screen_test.dart`
Expected: compile error, because `const FeedbackSuccessScreen()` is missing the required `onHome`.

- [ ] **Step 3: Change `FeedbackSuccessScreen`**

- `final VoidCallback? onHome;` and drop `required` from the constructor. Doc comment: called by "חזרה לדף הבית"; when null, the button pops to the root and selects the Home tab (index 0) via `MainContainer.switchToTab` (report-success.md §5.2, #708).
- Replace `void _goHome() => onHome();` with `void _goHome(BuildContext context)`: call `onHome` if non-null, else `MainContainer.switchToTab(context, 0)`. `context` is this screen's own build context, which is mounted while its button can be tapped.
- `_buildHomeButton`: `onPressed: () => _goHome(context)`.
- App-bar `leading` `onPressed: () => Navigator.of(context).maybePop()`, with a one-line comment: returns to the screen the report was opened from, because the form was replaced (§5.4, #708).

- [ ] **Step 4: Change `FeedbackScreen._submit`**

In `app/lib/screens/feedback_screen.dart` lines 114-120, push `MaterialPageRoute(builder: (_) => const FeedbackSuccessScreen())` with no `onHome`. Add a short comment that the success screen navigates with its own context: this form is gone once it is replaced (#708).

- [ ] **Step 5: Run the screen tests and the flow tests**

Run: `env -C <repo>/app flutter test test/widgets/screens/feedback_success_screen_test.dart`
Expected: all pass, including the unchanged `home CTA invokes onHome`.

Run: `env -C <repo>/app flutter test test/widgets/screens/report_success_navigation_test.dart`
Expected: A, B and C all pass.

Run: `env -C <repo>/app flutter test test/widgets/screens/main_container_switch_to_tab_test.dart`
Expected: all pass.

Run: `env -C <repo>/app flutter test test/widgets/screens/product_details_report_test.dart`
Expected: all pass.

Run: `env -C <repo>/app flutter test test/feedback_test.dart`
Expected: all pass.

- [ ] **Step 6: Commit**

```bash
git -C <repo> add app/lib/screens/feedback_success_screen.dart app/lib/screens/feedback_screen.dart app/test/widgets/screens/feedback_success_screen_test.dart
git -C <repo> commit -m "fix(report): back to home and the back arrow work after a report is sent (#708)" -m "The success screen navigated with the replaced form's context, so both taps threw. It now uses its own context: the home button opens the Home tab via MainContainer.switchToTab and the back arrow returns to the screen the report was opened from." -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"
```

---

### Task 3: Spec and index (A6)

**Files:**
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/report-success.md` §5.2 and §5.4
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` row 19 only (slug `report-success`)

- [ ] **Step 1: Update `report-success.md`**

- §5.2 "Flutter routing" bullet: replace it with: the button calls `MainContainer.switchToTab(context, 0)` with the success screen's own context. That pops every route above the main shell and selects the Home tab. A caller may inject `onHome` instead (tests) (#708).
- §5.4: replace the bullet with: the app-bar back arrow and hardware/swipe back return to the screen the report was opened from (product page, search results, add-product, or the tab below). They cannot re-enter the form, because the form was replaced (`pushReplacement`) on success. Per #708 this deliberately differs from the CTA, which goes to Home.

- [ ] **Step 2: Update index row 19**

In the V-Spec cell of the `report-success` row (the cell that ends `#479: §7.3 footer brand now "בטוח לאכול" (DD-8))`), append before the closing `)`: `; #708: "חזרה לדף הבית" now opens the Home tab via `MainContainer.switchToTab(context, 0)` (§5.2) and the back arrow returns to the screen the report was opened from (§5.4 updated). Both used the replaced form's stale context and did nothing`. Leave the Code and V-Art cells unchanged (no visual change, no golden change). Do not touch any other row.

- [ ] **Step 3: Check for absolute paths**

Run: `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs`
Expected: no output.

- [ ] **Step 4: Commit**

```bash
git -C <repo> add docs/superpowers/specs/2026-05-19-stitch-screens/report-success.md docs/superpowers/specs/2026-05-19-stitch-screens/index.md
git -C <repo> commit -m "docs(report-success): home button and back arrow navigation (#708)" -m "Co-Authored-By: Claude Opus 4.8 <noreply@anthropic.com>"
```

---

### Task 4: Verify, drift check, PR, release (A7-A9)

- [ ] **Step 1:** Run `env -C <repo>/app flutter pub get`. Expected: exit 0.
- [ ] **Step 2:** Run `env -C <repo>/app flutter analyze lib test`. Expected: `No issues found!`
- [ ] **Step 3:** Run `env -C <repo>/app flutter test --exclude-tags golden`. Expected: `All tests passed!` (this is the same scope as CI's blocking Test step).
- [ ] **Step 4 (goldens, only if `flutter --version` reports 3.47.7 on Linux):** Run `env -C <repo>/app flutter test --tags golden test/goldens/report_success_golden_test.dart`. Expected: pass with no image changes. Otherwise skip, note it in the PR body, and leave it to CI. Never pass `--update-goldens`.
- [ ] **Step 5 (A7 drift check):** Run `git -C <repo> fetch origin`, then `git -C <repo> log origin/master..HEAD --oneline`. Expected: only the plan commit and this plan's three commits. If any foreign commit shows up, release the claim and return `STOPPED foreign commits on branch`.
- [ ] **Step 6 (A8 push):** Run `git -C <repo> push -u origin agent/issue-708-report-success-nav`.
- [ ] **Step 7 (A8 PR):** Run `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-708-report-success-nav --title "fix(report): back to home and the back arrow work after a report is sent (#708)"` with a body containing: `Closes #708`; the cause (stale form context in `FeedbackScreen._submit`); the change (CTA calls `MainContainer.switchToTab(context, 0)`, back arrow calls `maybePop`, `onHome` optional); the new flow tests A/B/C through the real form; the analyze/test results from Steps 2-4; "No golden changes"; and the closing line `🤖 Generated with [Claude Code](https://claude.com/claude-code)`.
- [ ] **Step 8 (A9):** Run `gh issue comment 708 --repo Maortz/allergy-detector --body "PR: <url>"`, then `gh issue edit 708 --repo Maortz/allergy-detector --remove-label agent-in-progress`.

## Risks

- **Open-PR overlap (checked 2026-12-27 against all 17 open PRs):** no open PR changes `feedback_screen.dart`, `feedback_success_screen.dart`, `product_report_route.dart`, `feedback_success_screen_test.dart` or `product_details_report_test.dart`. Many PRs edit `index.md`, but none touches the `report-issue` or `report-success` rows, so no conflict is expected there. #715 edits `feedback_service.dart` but keeps the `submitFeedback` signature, so `RecordingFeedbackService` still compiles. #721, #695 and #691 edit `main_container.dart`. This plan does not edit that file, but it calls `MainContainer.switchToTab` / `setActiveTab` / `currentIndex` / `rootKey`. If one of those merges first and renames them, update the flow test and success screen to match. #697 touches `product.dart` (new fields); `TestFixtures.sampleProduct` is unaffected unless it adds required constructor arguments. Related open issue #710 (report photo after guest cleanup) is independent.
- **Flow tests and `MainContainer` mount cost:** tests B/C mount the real `MainContainer` the same way `main_container_switch_to_tab_test.dart` does. If a `MainContainer` child newly needs Supabase at mount time (from a PR merged in the meantime), inject the same fakes that test then uses.
- **Spec §5.4 change:** the old spec text wanted back to behave like the CTA. Issue #708's AC (back returns to the opener) supersedes it, and Task 3 records that.
