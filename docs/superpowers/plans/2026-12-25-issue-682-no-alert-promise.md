# Issue #682: Onboarding promises no alerts — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: superpowers:executing-plans. Execute inline, task by task, in this session; do NOT spawn sub-agents. Steps use checkbox (`- [ ]`) syntax for tracking. Run every shell command as its own tool call (never `&&`/`;` chaining). `<repo>` is the repository root: substitute your checkout path when running a command, but keep writing `<repo>` in anything you commit or publish.

**Goal:** Remove the notification block (icon, "התראות חכמות", body, "אפשר התראות") from onboarding step 2, and remove the only other active false promise of a message (the Community Review empty state), so the app promises no alerts it cannot send.

**Architecture:** Pure deletion in `OnboardingStep2Screen` (block, `_notifGranted`, `_requestNotifications`, the `permission_handler` and `app_colors` imports). The Community Review empty-state body changes to the Stitch art's copy, which promises nothing. The dead iOS `NSUserNotificationUsageDescription` string ("sends alerts when…") goes too. Specs, index rows, the E2E page object, ONB-03 and 6 golden images follow.

**Tech Stack:** Flutter 3.47.7 / Dart, flutter_test, integration_test, platform goldens (`matchesGoldenFile`).

**Spec:** issue #682 (`gh issue view 682 --repo Maortz/allergy-detector`); `docs/superpowers/specs/2026-05-19-stitch-screens/onboarding-step-2-notifications.md`; `community-review.md §7.3`.

**Branch:** `agent/issue-682-no-alert-promise` already exists (A3 done) and holds this plan's commit. Start at Task 1.

## Global Constraints

- All UI text stays hard-coded Hebrew, RTL. No new strings except the Community Review body below.
- Step 2 keeps: brand header "SafeBite" + ✕ (`tooltip: 'סגור'`), "כמעט סיימנו!", body "השלם את הפרופיל שלך כדי לקבל חוויה מותאמת אישית.", "שלב 2 מתוך 2" / "100% הושלם", progress bar, "מה השם שלך?" + `TextField` (hint "הקלד את שמך"), "סיים" inside `E2ETarget(id: AppKeys.onboardingFinish)`. Their behaviour is unchanged: "סיים" is disabled until `_nameController.text.trim().isNotEmpty`, then emits `copyWith(displayName: trimmed, hasCompletedOnboarding: true)` and pops to the first route.
- New Community Review empty-state body, verbatim (from Stitch art `76fc099b`): `כל המוצרים החדשים נסקרו על ידי הקהילה. חזור מאוחר יותר.`
- Keep `permission_handler` in `pubspec.yaml`: `lib/services/scanner_service.dart` still uses it.
- Keep the spec file name and the slug `onboarding-step-2-notifications`. E2E shot manifests and the UX suite key on that slug.
- Keep the disabled Settings → העדפות אפליקציה notification switches and their "הודעות יהיו זמינות בקרוב" caption (allowed by the issue).
- Theme tokens only (`AppSpacing`, `AppTypography`, `colorScheme`). Use `const` wherever possible.
- Goldens: regenerate only `onboarding_step2__default__{light,dark}__{phone,wide}.png` (4) and `community_review__empty__{light,dark}__phone.png` (2). Do it only on Linux with Flutter 3.47.7.
- No absolute local paths in any committed or published text. `git grep -n --untracked -e "/hom[e]/" -- docs` must print nothing.

## Review Focus

1. A whitespace-only name must keep "סיים" disabled (Task 1 test `finish stays disabled for a whitespace-only name`).
2. A profile that already has a `displayName` (step 2 reopened) must enable "סיים" at once and emit the trimmed name (Task 1 test `prefilled name enables finish and is emitted trimmed`).
3. No leftover notification UI anywhere on step 2: no "התראות" text, no notification icons, no `OutlinedButton` (Task 1 test `shows no notification block (#682)`).
4. Large text / 320 dp: removing the block must not break the existing UX checks for `onboarding-step-2-notifications` in `test/a11y/ux_guidelines_test.dart` (run in Task 7, no edit to that file).
5. Community Review empty state must not promise a future message (Task 2 test `empty queue promises no message (#682)`).

## Shared hotspots and risks

- `docs/superpowers/specs/2026-05-19-stitch-screens/index.md`: open PR #672 edits rows 15 and "settings — logged-out" and adds row 24. Open PR #669 edits rows 2 and 10. This plan edits only the `onboarding-step-2-notifications` row (§2) and the `community-review — empty queue` row (§4). No line overlap, so no conflict is expected.
- `docs/testing/e2e-suites.md`: PR #669 edits the Suite B rows (~line 197). This plan edits only the ONB-03 row (~line 155).
- `app/test/a11y/ux_guidelines_test.dart` (PR #672) and `docs/testing/goldens.md` (PR #672): this plan does not edit them. Golden names are unchanged.
- No `DD-` number is added.
- Auto-merge merges PRs that change goldens after the others. Name the 6 PNGs in the PR body.

## File Structure

| File | Change |
|---|---|
| `app/lib/screens/onboarding_step_2_screen.dart` | Delete the notification block, its state and handler, and 2 imports |
| `app/test/widgets/screens/onboarding_step_2_screen_test.dart` | Replace "shows notification button"; add name tests |
| `app/ios/Runner/Info.plist` | Delete the `NSUserNotificationUsageDescription` key/string pair |
| `app/lib/screens/community_review_screen.dart` | Change the empty-state body string (line ~773) |
| `app/test/widgets/screens/community_review_screen_test.dart` | Add a test after the "empty queue shows the empty state…" test (~line 266) |
| `app/integration_test/support/pages/onboarding_page.dart` | Add a `notificationPrompt` finder and update the doc comment |
| `app/integration_test/suite_a_test.dart` | ONB-03 asserts the prompt is gone |
| `docs/testing/e2e-suites.md` | Update the ONB-03 row |
| `app/test/goldens/images/…` | 6 PNGs regenerated |
| `docs/superpowers/specs/2026-05-19-stitch-screens/onboarding-step-2-notifications.md` | Mark the block removed (#682) |
| `docs/superpowers/specs/2026-05-19-stitch-screens/onboarding-allergen-selection.md` | §7.4 sentence on step 2 |
| `docs/superpowers/specs/2026-05-19-stitch-screens/community-review.md` | §7.3 body copy |
| `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` | Step-2 row and community-review empty row only |

---

### Task 1: Step 2 without the notification block

**Files:**
- Modify: `app/lib/screens/onboarding_step_2_screen.dart` (imports lines 2 and 5; state lines 26 and 45-48; block lines 205-290)
- Modify: `app/ios/Runner/Info.plist:52-53`
- Test: `app/test/widgets/screens/onboarding_step_2_screen_test.dart`

**Interfaces:** `OnboardingStep2Screen({Key? key, required UserProfile userProfile, required ValueChanged<UserProfile> onProfileUpdated})` is unchanged.

- [ ] **Step 1: Write the failing tests.** In `onboarding_step_2_screen_test.dart`, delete the test `'shows notification button'` (lines 55-58) and add these in its place, using the file's existing `buildSubject`:

```dart
  testWidgets('shows no notification block (#682)', (tester) async {
    await tester.pumpWidget(buildSubject());
    expect(find.text('אפשר התראות'), findsNothing);
    expect(find.text('התראות חכמות'), findsNothing);
    expect(find.textContaining('התראות'), findsNothing);
    expect(find.byIcon(Icons.notifications_active), findsNothing);
    expect(find.byIcon(Icons.notifications_none), findsNothing);
    expect(find.byType(OutlinedButton), findsNothing);
  });

  testWidgets('still collects the name', (tester) async {
    await tester.pumpWidget(buildSubject());
    expect(find.text('מה השם שלך?'), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
  });

  testWidgets('finish stays disabled for a whitespace-only name',
      (tester) async {
    await tester.pumpWidget(buildSubject());
    await tester.enterText(find.byType(TextField), '   ');
    await tester.pump();
    final btn = tester.widget<ElevatedButton>(
      find.widgetWithText(ElevatedButton, 'סיים'),
    );
    expect(btn.onPressed, isNull);
  });

  testWidgets('prefilled name enables finish and is emitted trimmed',
      (tester) async {
    UserProfile? emitted;
    await tester.pumpWidget(buildSubject(
      profile: const UserProfile(
        selectedAllergenIds: {'1'},
        displayName: '  דנה  ',
      ),
      onUpdated: (p) => emitted = p,
    ));
    await tester.tap(find.widgetWithText(ElevatedButton, 'סיים'));
    await tester.pump();
    expect(emitted?.displayName, 'דנה');
    expect(emitted?.hasCompletedOnboarding, isTrue);
  });
```

(Before writing it, check in `app/lib/models/user_profile.dart` that `UserProfile` has a `displayName` constructor parameter. The screen reads `widget.userProfile.displayName`, so it does.)

- [ ] **Step 2: Run the tests and see the new block test fail.**
Run: `env -C <repo>/app flutter test test/widgets/screens/onboarding_step_2_screen_test.dart`
Expected: `shows no notification block (#682)` FAILS (it finds "אפשר התראות"). The other tests pass.

- [ ] **Step 3: Remove the block from `onboarding_step_2_screen.dart`.**
  - Delete `import 'package:permission_handler/permission_handler.dart';` and `import '../theme/app_colors.dart';`. `context.colors` was used only in the block, so the analyzer would flag the import as unused.
  - Delete the field `bool _notifGranted = false;` and the method `_requestNotifications()`.
  - Delete the whole `// 5. Notification block` `Padding(...)` (lines 205-290).
  - Renumber the remaining comments: `// 5. Spacer`, `// 6. "סיים" CTA`.
  - Add a one-line comment above the spacer: `// No notification block until the app can send notifications (#682).`
  - Change nothing else (spacing, CTA, header).

- [ ] **Step 4: Delete the iOS alert promise.** In `app/ios/Runner/Info.plist`, delete these two lines and nothing else:

```xml
	<key>NSUserNotificationUsageDescription</key>
	<string>Allergy Detector sends alerts when a newly scanned product may contain your allergens</string>
```

Validate: `python3 -I -c "import plistlib,sys; plistlib.load(open(sys.argv[1],'rb')); print('ok')" <repo>/app/ios/Runner/Info.plist`. Expected: `ok`.

- [ ] **Step 5: Run the tests and see them pass.**
Run: `env -C <repo>/app flutter test test/widgets/screens/onboarding_step_2_screen_test.dart`
Expected: all pass.
Then run: `env -C <repo>/app flutter test test/widgets/screens/onboarding_screen_test.dart`
Expected: all pass.

- [ ] **Step 6: Commit.**
`git -C <repo> add app/lib/screens/onboarding_step_2_screen.dart app/test/widgets/screens/onboarding_step_2_screen_test.dart app/ios/Runner/Info.plist`
`git -C <repo> commit -m "fix(onboarding): step 2 no longer promises allergy alerts (#682)" -m "The app cannot deliver notifications, so the block and its permission request are removed. The unused iOS notification usage string goes too." -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

### Task 2: Community Review empty state promises no message

**Files:**
- Modify: `app/lib/screens/community_review_screen.dart:773`
- Test: `app/test/widgets/screens/community_review_screen_test.dart` (insert after the test ending at line ~266)

- [ ] **Step 1: Write the failing test.** Use the file's existing `host(...)` helper:

```dart
  testWidgets('empty queue promises no message (#682)', (tester) async {
    await tester.pumpWidget(host(const CommunityReviewScreen(queue: [])));
    expect(
      find.text('כל המוצרים החדשים נסקרו על ידי הקהילה. חזור מאוחר יותר.'),
      findsOneWidget,
    );
    expect(find.textContaining('נשלח לך'), findsNothing);
  });
```

(If `host` or the `CommunityReviewScreen` constructor cannot be `const` here, drop `const`.)

- [ ] **Step 2: Run it and see it fail.**
Run: `env -C <repo>/app flutter test test/widgets/screens/community_review_screen_test.dart --plain-name "empty queue promises no message"`
Expected: FAIL (the new text is not found).

- [ ] **Step 3: Replace the body string** `'תודה על תרומתך לקהילה! נשלח לך הודעה כשיהיו מוצרים חדשים לסקירה.'` with `'כל המוצרים החדשים נסקרו על ידי הקהילה. חזור מאוחר יותר.'`. Change nothing else: keep the style, the 280 maxWidth and the CTA "חזרה לקהילה".

- [ ] **Step 4: Run the whole file and see it pass.**
Run: `env -C <repo>/app flutter test test/widgets/screens/community_review_screen_test.dart`
Expected: all pass.

- [ ] **Step 5: Commit.**
`git -C <repo> add app/lib/screens/community_review_screen.dart app/test/widgets/screens/community_review_screen_test.dart`
`git -C <repo> commit -m "fix(community): empty review queue no longer promises a message (#682)" -m "Uses the Stitch art copy. The app cannot send messages yet." -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

### Task 3: E2E page object and ONB-03

**Files:**
- Modify: `app/integration_test/support/pages/onboarding_page.dart` (doc comment lines 11-12; finders near line 29)
- Modify: `app/integration_test/suite_a_test.dart:111-112`
- Modify: `docs/testing/e2e-suites.md:155`

- [ ] **Step 1: Update the page object.** Change the class doc comment to:

```dart
/// Onboarding steps 1–2 (`onboarding-allergen-selection.md`,
/// `onboarding-step-2-notifications.md`). Step 2 collects only the name: its
/// notification block is removed until the app can send notifications (#682).
```

Add after `stepTwoLabel`:

```dart
  /// The removed step-2 notification button (#682). ONB-03 asserts it is gone.
  Finder get notificationPrompt => find.text('אפשר התראות');
```

- [ ] **Step 2: Assert it in ONB-03.** In `suite_a_test.dart`, right after `expect(page.stepTwoTitle, findsOneWidget);`, add `expect(page.notificationPrompt, findsNothing);`.

- [ ] **Step 3: Update the ONB-03 row in `docs/testing/e2e-suites.md`.** Replace `Continue → step 2 (\`שלב 2 מתוך 2\`, \`כמעט סיימנו!\`) → finish` with `Continue → step 2 (\`שלב 2 מתוך 2\`, \`כמעט סיימנו!\`, no \`אפשר התראות\`, #682) → finish`.

- [ ] **Step 4: Analyze the integration tests.**
Run: `env -C <repo>/app flutter analyze integration_test`
Expected: `No issues found!`
Do not run the E2E runner: `db reset` wipes the shared local Supabase stack. Say in the PR body that ONB-03 was analyzed but not run locally.

- [ ] **Step 5: Commit.**
`git -C <repo> add app/integration_test/support/pages/onboarding_page.dart app/integration_test/suite_a_test.dart docs/testing/e2e-suites.md`
`git -C <repo> commit -m "test(e2e): ONB-03 checks step 2 shows no notification prompt (#682)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

### Task 4: Regenerate the 6 affected goldens

**Files:** `app/test/goldens/images/onboarding_step2__default__{light,dark}__{phone,wide}.png`, `app/test/goldens/images/community_review__empty__{light,dark}__phone.png`

- [ ] **Step 1: Check the toolchain.** Run: `env -C <repo>/app flutter --version`. It must report Flutter **3.47.7** on Linux. Otherwise: release the claim, comment on #682 and return `STOPPED goldens need Flutter 3.47.7 on Linux`.

- [ ] **Step 2: Confirm the goldens fail before the update.**
Run: `env -C <repo>/app flutter test --tags golden test/goldens/onboarding_step2_golden_test.dart`
Expected: 4 failures.
Run: `env -C <repo>/app flutter test --tags golden test/goldens/community_review_golden_test.dart`
Expected: exactly 2 failures (`community_review empty light__phone`, `community_review empty dark__phone`); the queue cases pass. Open the `*_testImage.png` files in `app/test/goldens/failures/` with the Read tool: step 2 must show no notification card, and the empty state must show the new body. If any other diff shows up, stop and find out why.

- [ ] **Step 3: Update only those images.**
Run: `env -C <repo>/app flutter test --tags golden --update-goldens test/goldens/onboarding_step2_golden_test.dart`
Run: `env -C <repo>/app flutter test --tags golden --update-goldens test/goldens/community_review_golden_test.dart --plain-name "community_review empty"`

- [ ] **Step 4: Verify.**
Run: `env -C <repo>/app flutter test --tags golden`. Expected: all pass.
Run: `git -C <repo> status --short`. Expected: exactly the 6 PNGs listed above are modified.
Delete `app/test/goldens/failures/` (git-ignored).

- [ ] **Step 5: Commit.**
`git -C <repo> add app/test/goldens/images`
`git -C <repo> commit -m "test(goldens): regenerate step 2 and empty review queue (#682)" -m "onboarding_step2__default__* (4), community_review__empty__* (2)." -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

### Task 5: Specs and index (A6)

**Files:** the four spec files in the File Structure table.

- [ ] **Step 1: `onboarding-step-2-notifications.md`.** Make these edits:
  - Title → `# Onboarding — Step 2 (Name; notifications removed, #682)`.
  - §1: replace "collects the user's display name and optionally requests notification permission." with "collects the user's display name. It used to request notification permission. That block is removed until the app can send notifications (#682)."
  - §2 table: replace the Notification block row with `| ~~Notification block~~ | — | Removed (#682), see §4.2 |`.
  - §3 inventory row 6: `| 6 | ~~Notification request block~~ | Removed (#682) |`.
  - §4.2: replace the whole body with: "**Removed (#682).** The app has no notification delivery (no push or local-notification package, no `POST_NOTIFICATIONS` on Android). A block promising alerts about risky products was a safety promise the app could not keep. The icon, "התראות חכמות", the body text and "אפשר התראות" are not rendered, and no permission is requested. The Stitch art (`7142e1d9…`) still shows the block; this spec overrides it. Bring the block back only together with working notification delivery, in a new issue."
  - §5 table: delete the three rows "Notification button tapped", "Notification granted" and "Notification denied".
  - §6.2: delete the `_notifStatus` bullet.
  - §6.5: replace the body with "None. Step 2 requests no permission (#682)."
  - §7.2: retitle `### 7.2 Notifications — removed until delivery exists (#682)` and replace the body with "Step 2 shows no notification block (§4.2). The Settings → העדפות אפליקציה notification switches stay disabled with "הודעות יהיו זמינות בקרוב" (#259). Building notifications is a separate, future spec."

- [ ] **Step 2: `onboarding-allergen-selection.md` §7.4** (lines 363-364). Replace `(new spec — collects display name + requests notification permission)` with `(collects the display name; its notification block is removed until notifications exist, #682)`.

- [ ] **Step 3: `community-review.md` §7.3** (line 263). Replace `- Body "תודה על תרומתך לקהילה! נשלח לך הודעה כשיהיו מוצרים חדשים לסקירה." —` with `- Body "כל המוצרים החדשים נסקרו על ידי הקהילה. חזור מאוחר יותר." (the Stitch art copy; the earlier body promised a message the app cannot send, #682) —`.

- [ ] **Step 4: `index.md`. Edit only these two rows.**
  - §2 row `onboarding-step-2-notifications`. Set its V-Spec cell to: `✓ (#682: the notification block (icon, "התראות חכמות", body, "אפשר התראות") is removed until the app can send notifications; step 2 collects only the name and "סיים" is unchanged; spec §4.2/§7.2)`. Set its V-Art cell to: `⚠ (#682) (V-Art 2026-06-14: matched the Stitch art — "כמעט סיימנו!" headline, "מה השם שלך?" name field, "התראות חכמות" + "אפשר התראות" toggle, "סיים" CTA, "שלב 2 מתוך 2 / 100% הושלם" progress; #682 removes the art's notification block on purpose (no notification delivery), the rest still matches) · golden (#437): \`onboarding_step2_golden_test.dart\`; #682 \`onboarding_step2__default__*\` (4) regenerated`.
  - §4 row `community-review — empty queue`. In the V-Art cell, replace `body "תודה על תרומתך לקהילה! נשלח לך הודעה כשיהיו מוצרים חדשים לסקירה." vs art "כל המוצרים החדשים נסקרו על ידי הקהילה. חזור מאוחר יותר.";` with `body now the art's "כל המוצרים החדשים נסקרו על ידי הקהילה. חזור מאוחר יותר." (#682; the old body promised a message);`. Replace `· golden (#437): \`community_review_golden_test.dart\` |` in that row with `· golden (#437): \`community_review_golden_test.dart\`; #682 \`community_review__empty__*\` (2) regenerated |`. In the last cell, replace `body "תודה על תרומתך לקהילה! נשלח לך הודעה כשיהיו מוצרים חדשים לסקירה." constrained` with `body "כל המוצרים החדשים נסקרו על ידי הקהילה. חזור מאוחר יותר." (#682) constrained`.
  - The old body string occurs twice in that row, so include the quoted neighbouring text in each Edit so that every match is unique.

- [ ] **Step 5: Check for stale promises and local paths.**
Run: `git -C <repo> grep -n -e "נשלח לך הודעה" -e "אפשר התראות" -e "התראות חכמות" -- app/lib`. Expected: no output.
Run: `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs`. Expected: no output.

- [ ] **Step 6: Commit.**
`git -C <repo> add docs/superpowers/specs/2026-05-19-stitch-screens`
`git -C <repo> commit -m "docs(spec): step 2 and the empty review queue promise no alerts (#682)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"`

### Task 6: Full verification

Run each command from `<repo>/app`, one per tool call:

- [ ] `env -C <repo>/app flutter pub get`. Expected: succeeds.
- [ ] `env -C <repo>/app flutter analyze lib test`. Expected: `No issues found!`
- [ ] `env -C <repo>/app flutter analyze integration_test`. Expected: `No issues found!`
- [ ] `env -C <repo>/app flutter test --exclude-tags golden`. Expected: all pass. This includes `test/a11y/ux_guidelines_test.dart`, which covers `onboarding-step-2-notifications` at 320 dp and 1.3x/2.0x text.
- [ ] `env -C <repo>/app flutter test --tags golden`. Expected: all pass.

If anything is red and cannot be fixed within this plan's scope: comment the failing output on #682, release the claim, return `FAILED <reason>`.

### Task 7: A7 drift check, A8 PR, A9 hand-off

- [ ] **A7.** Run `git -C <repo> fetch origin`, then `git -C <repo> log origin/master..HEAD --oneline`. Expected: only this branch's commits (the plan and Tasks 1-5). If any foreign commit shows up: release the claim and return `STOPPED foreign commits on branch`.
- [ ] **A8 push.** Run `git -C <repo> push -u origin agent/issue-682-no-alert-promise`.
- [ ] **A8 PR.** Write the body to a scratch file and run `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-682-no-alert-promise --title "fix(safety): onboarding no longer promises allergy alerts (#682)" --body-file <file>`. The body holds:
  - `Closes #682`
  - **Summary:** what Tasks 1-5 changed (step 2 block and permission request removed; iOS usage string removed; Community Review empty body now the art copy; E2E ONB-03 and page object; specs and the two index rows).
  - **Results:** analyze (lib/test and integration_test) and test output counts, goldens pass. E2E ONB-03 was analyzed but not run locally.
  - **Regenerated goldens:** list all 6 PNG paths.
  - Last line: `🤖 Generated with [Claude Code](https://claude.com/claude-code)`
- [ ] **A8 before/after links** (`docs/testing/goldens.md` requires them). For each PNG, run `printf '%s' 'app/test/goldens/images/<name>.png' | sha256sum` (one call per file). Add `https://github.com/Maortz/allergy-detector/pull/<n>/files#diff-<sha>` next to each PNG in the body file, then run `gh pr edit <n> --repo Maortz/allergy-detector --body-file <file>`.
- [ ] **A9.** Run `gh issue comment 682 --repo Maortz/allergy-detector --body "PR: <url>"`, then `gh issue edit 682 --repo Maortz/allergy-detector --remove-label agent-in-progress`.
- [ ] Return `PR_OPENED <url>`. Never merge, never force-push.
