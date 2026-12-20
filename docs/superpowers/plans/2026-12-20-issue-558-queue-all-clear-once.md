# Issue #558 — community review: queue path pushes the all-clear screen once Implementation Plan

> **For agentic workers:** follow this plan task by task, in order. Steps use checkbox (`- [ ]`) syntax. Run ONE shell command per tool call (no `&&` / `;` chaining). `flutter` means `$HOME/development/flutter/bin/flutter`, run from `<repo>/app` (e.g. `env -C <repo>/app $HOME/development/flutter/bin/flutter test ...`). `<repo>` is the worktree root on branch `agent/issue-558-queue-all-clear-once`.

**Goal:** On the `ReviewQueueService` path of `CommunityScreen`, finishing the last queued item (approve or reject) pushes `ReviewAllClearScreen` exactly once instead of twice.

**Root cause (verified on master `4cb5a70` with a throwaway probe test):** `_buildReviewScreen` wires both `onApprove` / `onReject` → `_onReviewCompleted(moreRemain: false)` **and** `onQueueExhausted` → `_onReviewCompleted(moreRemain: false)`. `CommunityReviewScreen._handleApprove` awaits `onApprove` (first `pushReplacement`, review route → all-clear #1), then calls `_advance()`, which sees `_index >= queue.length` and fires `onQueueExhausted` (second `pushReplacement`, all-clear #1 → all-clear #2). Probe result: the `NavigatorObserver` saw **2** `didReplace` calls and `find.byType(ReviewAllClearScreen)` found **2** widgets 350 ms after the tap (1 once the transitions settle). With the guard below applied: **1** replace, **1** widget, and the whole `community_screen_test.dart` file stayed green.

**Architecture:** Guard `_onReviewCompleted`'s exhausted branch so a second call for the same session does nothing. "Session" is the `ReviewQueueService` instance (`_startReviewSession` makes a fresh one for every session), so the guard is a nullable field holding the service whose exhaustion was already routed, compared with `identical`. A new session gets a new service, so nothing has to be reset. The same guard also covers a double-tap on "דלג" in `ReviewNextScreen` when it exhausts the queue. Why not drop `onQueueExhausted` from `_buildReviewScreen`: without a handler, the exiting `CommunityReviewScreen` would show its inline "אין מוצרים לסקירה כרגע" empty state under the incoming route during the transition (its `_advance` doc says the handler is what stops that flash). Why not drop the handlers' `moreRemain: false` routing: that would make the service path depend on `CommunityReviewScreen`'s internal cursor matching the service's cursor. The guard keeps both callers and makes the transition idempotent.

**Tech Stack:** Flutter 3.47.7 / Dart, `flutter_test`.

**Spec:** `review-all-clear.md` §6.4 (queue exhaustion → celebration screen), `review-next-item.md` §6.4 / §7.1. Issue: https://github.com/Maortz/allergy-detector/issues/558 (spun off from PR #555).

## Global Constraints

- RTL-only app: no LTR test variants.
- Only `app/lib/screens/community_screen.dart` and `app/test/widgets/screens/community_screen_test.dart` change, plus this plan file. No change to `CommunityReviewScreen`, `ReviewQueueService`, `ReviewAllClearScreen` or the in-memory fallback path (`_onApprove` / `_onReject` / `_onQueueExhausted` do not route from the handlers, so that path already pushes once).
- No rendered screen changes, so **no golden changes**. Do not run `--update-goldens`.
- Never `pumpAndSettle` here. Use bounded `pump` / `pump(Duration)` calls like the surrounding tests do.
- Do not run `dart format` on whole files (the repo is not formatted with the current formatter). Match the surrounding style by hand.
- Widget tests only. Do not touch the local Supabase stack, and do not run the E2E runner.

## File Structure

| File | Change |
|---|---|
| `app/lib/screens/community_screen.dart` | New field `_allClearShownFor` + guard in `_onReviewCompleted`'s exhausted branch + doc/comment updates |
| `app/test/widgets/screens/community_screen_test.dart` | `_RouteCountingObserver` test double; `navigatorObservers` param on `createWidgetUnderTest`; tighten the `queue path: …` loop from `findsWidgets` to `findsOneWidget`; new approve/reject "replaces once" tests |
| `docs/superpowers/plans/2026-12-20-issue-558-queue-all-clear-once.md` | This plan (committed with the code) |

## Conflict risks (open PRs, checked 2026-12-20)

- #553 (`add_product_screen.dart`, `grid_layout.dart`, wizard goldens, `index.md` add-product rows): no overlap.
- #561 (`admin_brands_screen.dart`, `main_container.dart`, `brand_app_bar.dart`, admin_brands goldens, `index.md`): no overlap. This plan does not touch `index.md`, so no conflict there either.
- #396 (pipeline/docker/CI/`CLAUDE.md`): no overlap.

## Tasks

### Task 1 — Failing tests first

**File:** `app/test/widgets/screens/community_screen_test.dart`

- [ ] **Step 1: Add a route-counting observer test double.** Insert it directly after the `_StaticController` class (before the `/// A [CommunityReviewController] whose queue fetch always throws` doc comment of `_ThrowingReviewController`):

```dart
/// Counts the routes pushed and replaced on the root [Navigator], so the
/// queue-path tests can check that the all-clear transition runs once (#558).
class _RouteCountingObserver extends NavigatorObserver {
  int pushes = 0;
  int replaces = 0;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      pushes++;

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) =>
      replaces++;
}
```

- [ ] **Step 2: Let `createWidgetUnderTest` take navigator observers.** Add a parameter after `UserProfile? userProfile,`:

```dart
      UserProfile? userProfile,
      List<NavigatorObserver> navigatorObservers = const [],
    }) {
      return MaterialApp(
        // The stat-card accents now resolve from the theme (context.colors /
        // colorScheme), so tests assert against the canonical light theme.
        theme: theme ?? buildAppTheme(),
        navigatorObservers: navigatorObservers,
        home: Scaffold(
```

(Only the new parameter line and the `navigatorObservers: navigatorObservers,` line are new. Everything else stays as it is.)

- [ ] **Step 3: Tighten the existing `queue path: $name brand-bar avatar …` loop test.** Replace:

```dart
          // findsWidgets: the queue all-clear path currently pushes the
          // screen twice (#558); that is not what this test pins.
          expect(find.byType(screen), findsWidgets);
          expect(
            find.descendant(
              of: find.byType(screen).last,
```

with:

```dart
          // Exactly one: the queue all-clear transition runs once (#558).
          expect(find.byType(screen), findsOneWidget);
          expect(
            find.descendant(
              of: find.byType(screen),
```

- [ ] **Step 4: Add the "replaces once" tests.** Insert this loop directly after the closing `}` of the `for (final (name, count, screen) in [...]) { ... }` loop from Step 3 (before the `'"חזרה לבית" on the all-clear screen returns to the Home tab (#326)'` test):

```dart
    for (final decision in ['approve', 'reject']) {
      testWidgets(
        'queue path: $decision on the last item replaces the review route '
        'with the all-clear screen exactly once (#558)',
        (tester) async {
          final observer = _RouteCountingObserver();
          await tester.pumpWidget(
            createWidgetUnderTest(
              navigatorObservers: [observer],
              reviewController: _StaticController(const [
                PendingReview(
                  id: 'r1',
                  productId: 'p1',
                  productName: 'מוצר 1',
                  brandName: 'מותג',
                  categoryLabel: 'חטיפים',
                ),
              ]),
            ),
          );
          await tester.pump();

          await tester.ensureVisible(
              find.widgetWithText(FilledButton, 'התחל בבדיקה'));
          await tester.tap(find.widgetWithText(FilledButton, 'התחל בבדיקה'));
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 350));
          expect(find.byType(CommunityReviewScreen), findsOneWidget);
          final pushesBefore = observer.pushes;
          final replacesBefore = observer.replaces;

          if (decision == 'approve') {
            await tester.ensureVisible(
                find.widgetWithText(FilledButton, 'אישור מוצר'));
            await tester.tap(find.widgetWithText(FilledButton, 'אישור מוצר'));
          } else {
            // Reject requires a non-empty reason before the callback fires.
            await tester.enterText(find.byType(TextField), 'מידע שגוי');
            await tester.pump();
            await tester.ensureVisible(
                find.widgetWithText(OutlinedButton, 'פסילת מוצר'));
            await tester.tap(find.widgetWithText(OutlinedButton, 'פסילת מוצר'));
          }
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 350));

          // One pushReplacement (review route → all-clear), no extra push.
          expect(observer.replaces - replacesBefore, 1);
          expect(observer.pushes - pushesBefore, 0);
          expect(find.byType(ReviewAllClearScreen), findsOneWidget);

          // Once the transitions settle, it is still the single all-clear
          // route on top of the hub.
          await tester.pump(const Duration(seconds: 1));
          expect(find.byType(ReviewAllClearScreen), findsOneWidget);
          expect(observer.replaces - replacesBefore, 1);
        },
      );
    }
```

- [ ] **Step 5: Run the file and confirm the new assertions fail for the right reason.**

```bash
env -C <repo>/app $HOME/development/flutter/bin/flutter test test/widgets/screens/community_screen_test.dart
```

Expected: exactly these 3 tests fail. Everything else passes.
- `queue path: queue all-clear brand-bar avatar shows the user profile (#476)`: `Expected: exactly one matching candidate`, `Actual: … Found 2 widgets with type "ReviewAllClearScreen"`.
- `queue path: approve on the last item replaces … exactly once (#558)` and `queue path: reject on the last item …`: `Expected: <1>`, `Actual: <2>` on the `observer.replaces - replacesBefore` line.

`queue path: review-next …` must still pass with `findsOneWidget` (only one `ReviewNextScreen` is pushed when items remain). If a failure differs from this list, stop and investigate. Do not change the fix to fit it.

### Task 2 — Fix: route the exhausted transition once per session

**File:** `app/lib/screens/community_screen.dart`

- [ ] **Step 1: Add the session guard field.** Directly after the existing `ReviewQueueService? _reviewQueueService;` field (and its doc comment), insert:

```dart

  /// The [ReviewQueueService] session whose exhaustion has already been routed
  /// to [ReviewAllClearScreen]. Finishing the last item reaches the exhausted
  /// branch of [_onReviewCompleted] twice: once from the approve / reject
  /// handler (`moreRemain: false`) and once from
  /// [CommunityReviewScreen.onQueueExhausted]. The second call for the same
  /// session is ignored so the celebration screen is pushed once (#558). Keyed
  /// on the service instance: every session gets a fresh service from
  /// [_startReviewSession], so a new session is never blocked.
  ReviewQueueService? _allClearShownFor;
```

- [ ] **Step 2: Guard the exhausted branch in `_onReviewCompleted`.** Replace:

```dart
    if (!moreRemain || service == null || service.currentItem == null) {
      // Queue exhausted → celebration screen.
      final points = service?.sessionPoints ?? _sessionPoints;
```

with:

```dart
    if (!moreRemain || service == null || service.currentItem == null) {
      // Route a session's exhaustion only once (#558): the last approve /
      // reject lands here from both its handler and onQueueExhausted.
      if (service != null) {
        if (identical(_allClearShownFor, service)) return;
        _allClearShownFor = service;
      }
      // Queue exhausted → celebration screen.
      final points = service?.sessionPoints ?? _sessionPoints;
```

- [ ] **Step 3: Update the method's doc comment.** The doc comment above `void _onReviewCompleted({required bool moreRemain})` currently ends `(spec review-all-clear §6.4 / review-next-item §7.1).`. Append one line so it reads:

```dart
  /// Called by [CommunityReviewScreen] after each approve / reject when the
  /// session is driven by [ReviewQueueService]. Routes to [ReviewNextScreen]
  /// if items remain, or [ReviewAllClearScreen] when the queue is exhausted
  /// (spec review-all-clear §6.4 / review-next-item §7.1). The all-clear route
  /// is pushed at most once per session (see [_allClearShownFor], #558).
```

- [ ] **Step 4: Note the double caller at the wiring site.** In `_buildReviewScreen`, replace:

```dart
      onQueueExhausted: () => _onReviewCompleted(moreRemain: false),
```

with:

```dart
      // Also fires right after the last approve / reject has already routed;
      // _onReviewCompleted ignores that repeat (#558). Kept so the exiting
      // review screen never flashes its empty state.
      onQueueExhausted: () => _onReviewCompleted(moreRemain: false),
```

- [ ] **Step 5: Re-run the file. Everything is green.**

```bash
env -C <repo>/app $HOME/development/flutter/bin/flutter test test/widgets/screens/community_screen_test.dart
```

Expected: `All tests passed!` (the earlier tests plus the 2 new ones).

### Task 3 — Verify

Run each as a separate tool call:

- [ ] `env -C <repo>/app $HOME/development/flutter/bin/flutter pub get`
- [ ] `env -C <repo>/app $HOME/development/flutter/bin/flutter analyze lib test`. Expected: `No issues found!` (0 issues, warnings and infos included).
- [ ] `env -C <repo>/app $HOME/development/flutter/bin/flutter test`. Expected: all green, goldens included. No rendered screen changes, so the goldens must pass unchanged. If a golden fails, do **not** regenerate it: it means something unintended changed, so investigate.

Goldens: none affected. `community_hub`, `community_review`, `review_next` and `review_all_clear` goldens pump the screens directly with fixed inputs and never drive the `CommunityScreen` routing.

### Task 4 — Tracker (A6)

- [ ] **No `index.md` change.** This fixes routing inside `community_screen.dart`. No screen's spec conformance, art or rendered output changes. The Community Hub (11), Community Review (12), Review Next (13) and Review All Clear (14) rows stay as they are. Skip this step.

### Task 5 — Drift check (A7)

- [ ] `git -C <repo> fetch origin`
- [ ] `git -C <repo> log origin/master..HEAD --oneline`. Before the commit this must print nothing. After the Task 6 commit it must print only our commit. Any foreign commit → stop and report.
- [ ] `git -C <repo> status --short`. Only these three paths may be listed: `app/lib/screens/community_screen.dart`, `app/test/widgets/screens/community_screen_test.dart`, `docs/superpowers/plans/2026-12-20-issue-558-queue-all-clear-once.md`.

### Task 6 — Commit, push, PR (A8)

- [ ] `git -C <repo> add app/lib/screens/community_screen.dart app/test/widgets/screens/community_screen_test.dart docs/superpowers/plans/2026-12-20-issue-558-queue-all-clear-once.md`
- [ ] Commit (one command, message via repeated `-m`):

```bash
git -C <repo> commit -m "fix(community): push the queue all-clear screen once (#558)" -m "On the ReviewQueueService path the last approve / reject reached _onReviewCompleted's exhausted branch twice (handler + CommunityReviewScreen.onQueueExhausted), so ReviewAllClearScreen was pushReplaced twice. Guard the branch per session (keyed on the service instance) so the transition runs once; tighten the queue all-clear test to findsOneWidget and add approve/reject tests that count Navigator replaces." -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"
```

- [ ] `git -C <repo> log origin/master..HEAD --oneline`. Exactly one line, our commit.
- [ ] `git -C <repo> push -u origin agent/issue-558-queue-all-clear-once`
- [ ] Write the PR body to a scratch file with the Write tool (not under `<repo>`), then create the PR:

```bash
gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-558-queue-all-clear-once --title "fix(community): push the queue all-clear screen once (#558)" --body-file <scratch>/pr-558.md
```

PR body (fill in the real counts from Task 3):

```markdown
Closes #558

## Summary
- On the `ReviewQueueService` path, the last approve / reject reached `_onReviewCompleted`'s exhausted branch twice (from the handler's `moreRemain: false` and from `CommunityReviewScreen.onQueueExhausted`), so `ReviewAllClearScreen` was `pushReplacement`-ed twice.
- `CommunityScreen` now remembers which `ReviewQueueService` session already routed to the all-clear screen (`_allClearShownFor`, compared with `identical`) and ignores the repeat. A new session gets a fresh service, so nothing needs resetting. This also covers a double-tap on "דלג" that exhausts the queue.
- `onQueueExhausted` stays wired, so the exiting review screen never flashes its empty state.

## Tests
- `queue path: queue all-clear brand-bar avatar …` tightened from `findsWidgets` back to `findsOneWidget`.
- New `queue path: approve|reject on the last item replaces the review route with the all-clear screen exactly once (#558)`: a `NavigatorObserver` counts exactly 1 replace and 0 pushes (was 2 replaces), and there is one `ReviewAllClearScreen` both mid-transition and after it settles.

## Verification
- `flutter analyze lib test`: No issues found
- `flutter test`: <N> passed, 0 failed (goldens unchanged)
- No golden or `index.md` changes (no rendered screen changed).

🤖 Generated with [Claude Code](https://claude.com/claude-code)
```

Never merge, approve, or force-push.

### Task 7 — Close-out (A9)

- [ ] `gh issue comment 558 --repo Maortz/allergy-detector --body "Fix is up for review in <PR URL>: the queue-path exhausted transition is now guarded per review session, so ReviewAllClearScreen is pushed once; the queue all-clear test is back to findsOneWidget and new tests count the Navigator replaces."`
- [ ] `gh issue edit 558 --repo Maortz/allergy-detector --remove-label agent-in-progress`
