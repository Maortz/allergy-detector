# Issue #675: Help-center status legend explains grey "לא נבדק" — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: superpowers:executing-plans. Execute inline, task by task, in this session; do NOT spawn sub-agents. Steps use checkbox (`- [ ]`) syntax for tracking. Run every shell command as its own tool call (never `&&`/`;` chaining). `<repo>` is the repository root: substitute your checkout path when running a command, but keep writing `<repo>` in anything you commit or publish.

**Goal:** The help-center FAQ "מה המשמעות של צבעי הסטטוס?" also explains the grey "לא נבדק" (unchecked) state added by #640, reusing the `ProductVerdict` strings.

**Architecture:** One copy change in the `static const _faqs` list of `HelpCenterScreen`: the third answer gains a grey clause built by const string interpolation from `ProductVerdict.uncheckedLabel` and `ProductVerdict.uncheckedPageNote`, so the legend follows the pill copy if it changes. One new widget test pins the expanded answer. No layout, theme or behaviour change.

**Tech Stack:** Flutter / Dart, `flutter_test`.

**Spec:** GitHub issue #675 (`gh issue view 675 --repo Maortz/allergy-detector`); the grey state is DD-20 / #640 (`app/lib/models/product_verdict.dart`). HelpCenterScreen has no standalone spec (`◐`, `nav-drawer-user.md §3` row 5); tracker row in `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` §5 "HelpCenterScreen".

**Branch:** `agent/issue-675-help-legend-unchecked` (already created from up-to-date `master`, A3 done; this plan is its first commit). Execution starts at Task 1.

## Global Constraints

- All UI text is hard-coded Hebrew, RTL-first; do not add LTR variants or tests.
- Reuse `ProductVerdict.uncheckedLabel` (`'לא נבדק'`) and `ProductVerdict.uncheckedPageNote` (`'המידע עוד לא אומת. בדקו את התווית'`); do not duplicate those literals in the screen.
- `_faqs` stays `static const`; `_HelpItem` stays a const class. Const string interpolation of const `String`s is a valid constant expression.
- No theme/token change, no new widgets, no golden change (no golden renders this screen; see Task 1 notes).
- `flutter`/`dart` commands run in `<repo>/app` (use `env -C <repo>/app ...`; never `cd app` when already in `app/`).
- Commit footer: `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`. PR body ends with `🤖 Generated with [Claude Code](https://claude.com/claude-code)`.
- No absolute local paths in anything committed or published; `git grep -n --untracked -e "/hom[e]/" -- docs` must print nothing.

## Review Focus

1. Grey is shown only when nothing the user selected matched; an unchecked product with a match still shows red/orange (#640). The new clause must not claim grey replaces red/orange: it only says what grey means. Pinned by the Task 1 test asserting the red and orange clauses are still present unchanged.
2. The answer is longer now; at 2.0x text it must wrap, not overflow. `Text` in an `ExpansionTile` child wraps by default, and the a11y UX suite (`app/test/a11y/ux_guidelines_test.dart`, `help-center`) renders the screen collapsed, so no skip change is needed. Full `flutter test` in Task 2 covers it.
3. Bidi punctuation: the clause mixes Hebrew with `=`, `:` and `.`; the existing answer already uses `=` the same way. No code change, reviewer eyeballs the rendered string in the test.
4. Copy drift: if `uncheckedLabel` / `uncheckedPageNote` change, the FAQ follows automatically. The test uses the constants, not literals, so it keeps passing; the literal is recorded in the PR body for the reviewer.
5. E2E CON-01 (`app/integration_test/suite_d_test.dart`) expands only the first FAQ and lists the questions, which are unchanged, so the E2E page object (`app/integration_test/support/pages/help_center_page.dart`) needs no edit.

## Shared hotspot files / risks

Open PRs checked on 2026-12-25 (#685, #684, #683, #672, #669, #396): none touches `app/lib/screens/help_center_screen.dart` or `app/test/widgets/screens/tier3_user_destinations_test.dart`. #685, #672 and #669 edit `index.md`, but other rows (community-review, onboarding, settings, sign-in, search-scan, add-product-success), not the HelpCenterScreen row. Change only that row (Task 2), so a rebase conflict is unlikely. No golden images change.

---

### Task 1: Grey clause in the status-colour FAQ answer

**Files:**
- Modify: `app/lib/screens/help_center_screen.dart` (imports at lines 1-3; third `_HelpItem` at lines 29-33)
- Test: `app/test/widgets/screens/tier3_user_destinations_test.dart` (`group('HelpCenterScreen', ...)`, lines 128-158)

**Interfaces:**
- Consumes: `ProductVerdict.uncheckedLabel`, `ProductVerdict.uncheckedPageNote` (static const `String`s in `app/lib/models/product_verdict.dart`).
- Produces: nothing other tasks use.

- [ ] **Step 1: Write the failing test**

In `tier3_user_destinations_test.dart` add the import (keep the `package:app/...` imports alphabetical, next to `package:app/models/product.dart`):

```dart
import 'package:app/models/product_verdict.dart';
```

Add this test inside `group('HelpCenterScreen', ...)`, after `'expanding a question reveals its answer'`:

```dart
    testWidgets('status-colour answer explains the grey unchecked state (#675)',
        (tester) async {
      await tester.pumpWidget(_wrap(const HelpCenterScreen()));
      await tester.tap(find.text('מה המשמעות של צבעי הסטטוס?'));
      await tester.pumpAndSettle();

      final answer = find.textContaining('ירוק = בטוח');
      expect(answer, findsOneWidget);
      final text = tester.widget<Text>(answer).data!;
      expect(text, contains('כתום = ייתכנו עקבות (זהירות)'));
      expect(
        text,
        contains('אדום = מכיל אלרגן שסימנת והאפליקציה ממליצה להימנע'),
      );
      expect(text, contains('אפור = ${ProductVerdict.uncheckedLabel}: '));
      expect(text, contains(ProductVerdict.uncheckedPageNote));
    });
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `env -C <repo>/app flutter test test/widgets/screens/tier3_user_destinations_test.dart --plain-name "grey unchecked"`
Expected: FAIL on the `'אפור = לא נבדק: '` expectation (the other three pass).

- [ ] **Step 3: Implement the copy change in `help_center_screen.dart`**

Add `import '../models/product_verdict.dart';` above the theme imports. Replace the third `_HelpItem` answer with exactly:

```dart
      answer:
          'ירוק = בטוח, כתום = ייתכנו עקבות (זהירות), אדום = מכיל אלרגן שסימנת והאפליקציה ממליצה להימנע, '
          'אפור = ${ProductVerdict.uncheckedLabel}: ${ProductVerdict.uncheckedPageNote}.',
```

Rendered string (for the PR body): `ירוק = בטוח, כתום = ייתכנו עקבות (זהירות), אדום = מכיל אלרגן שסימנת והאפליקציה ממליצה להימנע, אפור = לא נבדק: המידע עוד לא אומת. בדקו את התווית.`

Add a one-line comment above that `_HelpItem` (`// Grey = DD-20 unchecked (#640, #675); copy from ProductVerdict.`). Keep `_faqs` `static const`.

- [ ] **Step 4: Run the test to verify it passes**

Run: `env -C <repo>/app flutter test test/widgets/screens/tier3_user_destinations_test.dart`
Expected: all tests in the file PASS.

- [ ] **Step 5: Commit**

```bash
git -C <repo> add app/lib/screens/help_center_screen.dart app/test/widgets/screens/tier3_user_destinations_test.dart
git -C <repo> commit -m "fix(help): status-colour FAQ explains grey 'לא נבדק' (#675)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

### Task 2: Verify, tracker row, drift check, PR, issue hand-off

**Files:**
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` (§5 Tier 3, row `| HelpCenterScreen |` only)

- [ ] **Step 1: Install dependencies**

Run: `env -C <repo>/app flutter pub get`
Expected: exits 0 ("Got dependencies!" or "Resolving dependencies... done").

- [ ] **Step 2: Analyze**

Run: `env -C <repo>/app flutter analyze lib test`
Expected: `No issues found!`

- [ ] **Step 3: Full test suite**

Run: `env -C <repo>/app flutter test`
Expected: `All tests passed!` (goldens are skipped/excluded by their own config off-platform; no golden covers this screen, so `flutter test --tags golden` is not required. If you are on Linux with Flutter 3.47.7 you may run `env -C <repo>/app flutter test --tags golden` as a sanity check; expected: all pass, no image diffs. Do NOT run `--update-goldens`.)

- [ ] **Step 4: A6, update the HelpCenterScreen tracker row**

In `index.md`, row `| HelpCenterScreen | ...`, edit only the V-Spec cell. Replace this unique text (old):

```text
was Material `titleLarge` in primary) | ⚠ (V-Art 2026-07-01, #378: app-bar "מרכז עזרה"
```

with (new):

```text
was Material `titleLarge` in primary; #675: the "מה המשמעות של צבעי הסטטוס?" answer also explains grey — "אפור = לא נבדק: המידע עוד לא אומת. בדקו את התווית" (DD-20, #640), built from `ProductVerdict.uncheckedLabel` + `uncheckedPageNote`) | ⚠ (V-Art 2026-07-01, #378: app-bar "מרכז עזרה"
```

Code/V-Spec/V-Art symbols stay `✓` / `✓` / `⚠`.

- [ ] **Step 5: Path hygiene**

Run: `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs`
Expected: no output.

- [ ] **Step 6: Commit the tracker row**

```bash
git -C <repo> add docs/superpowers/specs/2026-05-19-stitch-screens/index.md
git -C <repo> commit -m "docs(spec): help-center row notes the grey legend clause (#675)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

- [ ] **Step 7: A7 drift check**

Run: `git -C <repo> fetch origin`
Then: `git -C <repo> log origin/master..HEAD --oneline`
Expected: exactly the three commits of this branch (plan, `fix(help): ...`, `docs(spec): ...`). Any other commit is foreign: release the claim (A9 release command) and return `STOPPED foreign commits on branch`. If `origin/master` moved, that is fine (no rebase needed unless GitHub later reports a conflict).

- [ ] **Step 8: A8 push and open the PR**

Run: `git -C <repo> push -u origin agent/issue-675-help-legend-unchecked`

Then `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-675-help-legend-unchecked --title "fix(help): status-colour FAQ explains grey 'לא נבדק' (#675)" --body-file <scratch file>` with this body (fill the results from Steps 2-3):

```markdown
Closes #675

## Summary
- Help center FAQ "מה המשמעות של צבעי הסטטוס?" now also explains the grey DD-20 state added by #640:
  `ירוק = בטוח, כתום = ייתכנו עקבות (זהירות), אדום = מכיל אלרגן שסימנת והאפליקציה ממליצה להימנע, אפור = לא נבדק: המידע עוד לא אומת. בדקו את התווית.`
- The grey clause is built from `ProductVerdict.uncheckedLabel` and `ProductVerdict.uncheckedPageNote`, so it follows the pill copy.
- New widget test in `tier3_user_destinations_test.dart` expands the FAQ and checks all four colours.
- `index.md`: HelpCenterScreen row notes the change.
- No golden images changed (no golden renders this screen); E2E CON-01 only expands the first FAQ, unchanged.

## Results
- `flutter analyze lib test`: <result>
- `flutter test`: <result>

🤖 Generated with [Claude Code](https://claude.com/claude-code)
```

Write the body file in the session scratchpad, not in the repo. Expected: a PR URL is printed.

- [ ] **Step 9: A9 comment on the issue and release the claim**

Run: `gh issue comment 675 --repo Maortz/allergy-detector --body "PR opened: <PR URL>. The status-colour FAQ answer now explains grey 'לא נבדק' using the ProductVerdict strings."`
Then: `gh issue edit 675 --repo Maortz/allergy-detector --remove-label agent-in-progress`

- [ ] **Step 10: Clean tree**

Run: `git -C <repo> status --short`
Expected: nothing from this change (an untracked `.claude/jobs/` that predates the branch may remain; leave it alone).

Return `PR_OPENED <url>`.
