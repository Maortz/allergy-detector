# Issue #482 — Shared confirmation dialogs follow the `_dialogs.md` visual conventions Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task, inline, without sub-agents. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The three shared confirmation dialogs in `app/lib/utils/app_dialogs.dart` (D-1 wizard exit, D-2 logout, D-3 brand delete) render their title in `AppTypography.titleSm` (Public Sans SemiBold 16 pt) in `onSurface`, their body in `AppTypography.bodySm` (Inter Regular 14 pt) in `onSurfaceVariant`, on a white surface in light, with the action row at the RTL start (right edge), cancel rightmost.

**Architecture:** Checked on master (820b53e) before planning: none of the three divergences is fixed yet. All three dialogs still use Material-default text styles, `backgroundColor: colorScheme.surfaceContainerHighest` (light `#E7E8E9`, grey) and the default `actionsAlignment` (`end`, which is the left edge in RTL). The three functions repeat one `AlertDialog` body, so the fix extracts a private `_ConfirmDialog` `StatelessWidget` that owns the shared layout. Each public function keeps its exact signature, copy and button handlers (D-2 still pops, then calls `onConfirmed` inside the button handler, so the #496 Settings/drawer logout flow is unchanged). Dark mode: the spec prescribes only `Colors.white`; dark keeps the raised `surfaceContainerHighest` the dialogs already use, because the dark `surfaceContainerLowest` (`#0C0F11`) is darker than the page behind the scrim (same reasoning as #557's app bar). The destructive action keeps `context.colors.avoidText` (light `#C5221F`, dark `#F2897F`): the spec's `#DC2626` maps to `avoid`, whose dark value `#EF4444` on the dark dialog surface `#323538` is only about 3.3:1, below AA for text, and the issue does not list the button colour as a divergence.

**Tech Stack:** Flutter 3.47.7 / Dart, `flutter_test`, golden tests (`app/test/goldens/`, tag `golden`).

**Spec:** `<repo>/docs/superpowers/specs/2026-05-19-stitch-screens/_dialogs.md` — header paragraph (title Public Sans SemiBold 16 pt `#1F2937`, body Inter Regular 14 pt `#374151`, actions right-aligned in RTL) and "Visual conventions (all dialogs)" (`backgroundColor: Colors.white`). The app maps the spec greys to scheme roles, as the existing cancel button (`#374151` → `onSurfaceVariant`) and the detail-bar titles (#484, #559, #601: `titleSm` in `onSurface`) already do.

## Conventions for this plan

- `<repo>` is the repository root. The planning agent already created branch `agent/issue-482-dialog-visual-conventions` from `origin/master` in `<repo>` and left this plan untracked on it. Work on that branch in `<repo>`; do not create another branch.
- One shell command per tool call: no `&&` chaining. Before every `flutter` / `dart` command, put the Flutter 3.47.7 SDK on `PATH` as the orchestrator's environment notes say (`export PATH=<flutter-sdk>/bin:$PATH`), then run it as `env -C <repo>/app flutter ...`.
- `gh` works only through `gh api` (REST). `R` below is `Maortz/allergy-detector`.
- Never merge, approve, force-push or push to `master`. Never a bare `git push`: push only with `git -C <repo> push -u origin agent/issue-482-dialog-visual-conventions`.
- RTL-only app: no LTR test variants. Theme tokens only (`AppTypography`, `colorScheme` / `context.colors`). Hebrew copy unchanged.
- Never write an absolute local path or a bare `@name` in anything committed or published.

## Global Constraints

- Title: `AppTypography.titleSm.copyWith(color: scheme.onSurface)` — fontSize 16, w600, height 24/16, Public Sans.
- Body: `AppTypography.bodySm.copyWith(color: scheme.onSurfaceVariant)` — fontSize 14, w400, Inter.
- Surface: light `scheme.surfaceContainerLowest` (`#FFFFFF` = `AppColors.surfaceContainerLowest`); dark `scheme.surfaceContainerHighest` (unchanged, `AppDarkColors.surfaceContainerHighest`).
- `actionsAlignment: MainAxisAlignment.start` (RTL start = right edge); action order unchanged (cancel first → rightmost).
- Unchanged: shape (radius 12), the three paddings, `barrierDismissible: true`, the `Directionality(rtl)` wrapper, cancel foreground `onSurfaceVariant`, destructive foreground `avoidText`, every Hebrew string, every public signature and return value.
- Goldens: regenerate only the 12 `dialog_*` images (3 dialogs × light/dark × phone/wide) from `dialogs_golden_test.dart`. No other golden may change.
- Commit trailer, exactly: `Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>`.

## Review Focus

- D-2 logout behaviour: `onConfirmed` must still run synchronously inside the confirm button's handler right after `Navigator.pop(ctx)` (the #496 Settings flow pops to the root route in that callback). Covered by the existing `app/test/utils/app_dialogs_test.dart` and `settings_logout_navigation_test.dart`.
- Dark mode: the dialog must not turn white (or near-black) in dark; the dark test in Task 1 pins `surfaceContainerHighest` and the dark `onSurface` title.
- Action alignment: the geometry test pins the cancel button to the surface's right edge (minus the 8 pt actions padding) and the confirm button to its left, with free space on the left.
- `ux_guidelines_test.dart` dialog entries (`dialog-d1-wizard-exit`, `dialog-d2-logout`, `dialog-d3-brand-delete`) have no `skips:` and must stay green (planning dry-run: 48/48 dialog checks pass with the change). Do not edit `ux_guidelines_test.dart` or `ux_known_issues.dart`.
- None further: no data loading, no new state.

## File Structure

- Modify `app/lib/utils/app_dialogs.dart` — the three public functions become thin wrappers over a new private `_ConfirmDialog` widget that owns the shared layout.
- Create `app/test/utils/app_dialogs_visual_test.dart` — 15 tests (5 per dialog) for the #482 visual conventions. A separate file keeps the existing behaviour tests in `app_dialogs_test.dart` (which use a theme-less `MaterialApp`) untouched.
- Modify `app/test/goldens/dialogs_golden_test.dart` — the three `// divergence: #482 …` comments become `// #482 …` fact comments.
- Regenerate 12 PNGs `app/test/goldens/images/dialog_{wizard_exit,logout,brand_delete}__open__{light,dark}__{phone,wide}.png`.
- Modify `docs/superpowers/specs/2026-05-19-stitch-screens/_dialogs.md` — "Visual conventions (all dialogs)" background line, plus new alignment and text-token lines.
- Modify `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` — the three `_dialogs` rows (D-1/D-2/D-3, lines ~67–69) and the three Stitch-table rows (lines ~175–177) only.
- Modify `docs/testing/goldens.md` — line 28, which names the dialog titles and #482 as an example of the unbundled-font artefact.
- Add this plan file.

---

### Task 1: `_ConfirmDialog` with the `_dialogs.md` visual conventions

**Files:**
- Create: `<repo>/app/test/utils/app_dialogs_visual_test.dart`
- Modify: `<repo>/app/lib/utils/app_dialogs.dart` (whole file)

**Interfaces:**
- Consumes: `showWizardExitDialog(BuildContext) → Future<bool>`, `showLogoutDialog(BuildContext, {required VoidCallback onConfirmed}) → Future<void>`, `showBrandDeleteDialog(BuildContext) → Future<bool>` (signatures unchanged); `buildAppTheme()` / `buildDarkAppTheme()` (`package:app/theme/app_theme.dart`); `AppTypography.titleSm`, `AppTypography.bodySm`; `AppColors.surfaceContainerLowest`, `AppDarkColors.surfaceContainerHighest`, `AppDarkColors.onSurface`, `BuildContext.colors` (`package:app/theme/app_colors.dart`).
- Produces: nothing new that is public.

- [ ] **Step 1: Install dependencies**

Run: `env -C <repo>/app flutter pub get`
Expected: `Got dependencies!`, exit 0.

- [ ] **Step 2: Write the failing test**

Create `<repo>/app/test/utils/app_dialogs_visual_test.dart` with exactly:

```dart
import 'package:app/theme/app_colors.dart';
import 'package:app/theme/app_theme.dart';
import 'package:app/theme/app_typography.dart';
import 'package:app/utils/app_dialogs.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Issue #482: the shared confirmation dialogs follow `_dialogs.md`
/// "Visual conventions (all dialogs)" — title `AppTypography.titleSm`
/// (Public Sans SemiBold 16 pt) in `onSurface`, body `AppTypography.bodySm`
/// (Inter Regular 14 pt) in `onSurfaceVariant`, a white
/// (`surfaceContainerLowest`) surface in light, and the action row at the
/// RTL start (right edge), cancel rightmost.
typedef _DialogCase = ({
  String name,
  void Function(BuildContext) open,
  String title,
  String body,
  String cancel,
  String confirm,
});

final List<_DialogCase> _cases = <_DialogCase>[
  (
    name: 'D-1 wizard exit',
    open: (c) => showWizardExitDialog(c),
    title: 'לצאת מהוספת מוצר?',
    body: 'הנתונים שהזנת לא יישמרו.',
    cancel: 'המשך עריכה',
    confirm: 'צא',
  ),
  (
    name: 'D-2 logout',
    open: (c) => showLogoutDialog(c, onConfirmed: () {}),
    title: 'התנתק מהחשבון?',
    body: 'כל הגדרות הפרופיל ישמרו במכשיר. תוכל להתחבר שוב בכל עת.',
    cancel: 'ביטול',
    confirm: 'התנתק',
  ),
  (
    name: 'D-3 brand delete',
    open: (c) => showBrandDeleteDialog(c),
    title: 'האם למחוק את המותג?',
    body: 'פעולה זו אינה ניתנת לביטול. '
        'מוצרים המקושרים למותג יישארו במאגר אך יסומנו ללא מותג.',
    cancel: 'ביטול',
    confirm: 'מחק',
  ),
];

Future<void> _open(
  WidgetTester tester,
  _DialogCase c,
  ThemeData theme,
) async {
  await tester.pumpWidget(MaterialApp(
    theme: theme,
    home: Builder(
      builder: (ctx) => Scaffold(
        body: Center(
          child: TextButton(
            onPressed: () => c.open(ctx),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

/// The dialog's own surface: the first [Material] under the [AlertDialog]
/// (the action buttons' Materials sit deeper).
Rect _surface(WidgetTester tester) => tester.getRect(
      find
          .descendant(
            of: find.byType(AlertDialog),
            matching: find.byType(Material),
          )
          .first,
    );

Rect _button(WidgetTester tester, String label) => tester.getRect(
      find.ancestor(of: find.text(label), matching: find.byType(TextButton)),
    );

void main() {
  for (final c in _cases) {
    group('${c.name} visual conventions (#482)', () {
      testWidgets('title is AppTypography.titleSm in onSurface',
          (tester) async {
        await _open(tester, c, buildAppTheme());
        final scheme =
            Theme.of(tester.element(find.byType(AlertDialog))).colorScheme;
        final style = tester.widget<Text>(find.text(c.title)).style;
        expect(style?.fontFamily, AppTypography.titleSm.fontFamily);
        expect(style?.fontSize, 16);
        expect(style?.fontWeight, FontWeight.w600);
        expect(style?.height, 24 / 16);
        expect(style?.color, scheme.onSurface);
      });

      testWidgets('body is AppTypography.bodySm in onSurfaceVariant',
          (tester) async {
        await _open(tester, c, buildAppTheme());
        final scheme =
            Theme.of(tester.element(find.byType(AlertDialog))).colorScheme;
        final style = tester.widget<Text>(find.text(c.body)).style;
        expect(style?.fontFamily, AppTypography.bodySm.fontFamily);
        expect(style?.fontSize, 14);
        expect(style?.fontWeight, FontWeight.w400);
        expect(style?.color, scheme.onSurfaceVariant);
      });

      testWidgets('light surface is white (surfaceContainerLowest)',
          (tester) async {
        await _open(tester, c, buildAppTheme());
        final dialog = tester.widget<AlertDialog>(find.byType(AlertDialog));
        expect(dialog.backgroundColor, AppColors.surfaceContainerLowest);
        expect(dialog.backgroundColor, const Color(0xFFFFFFFF));
      });

      testWidgets('dark surface stays the raised surfaceContainerHighest',
          (tester) async {
        await _open(tester, c, buildDarkAppTheme());
        final dialog = tester.widget<AlertDialog>(find.byType(AlertDialog));
        expect(dialog.backgroundColor, AppDarkColors.surfaceContainerHighest);
        final style = tester.widget<Text>(find.text(c.title)).style;
        expect(style?.color, AppDarkColors.onSurface);
      });

      testWidgets('actions sit at the RTL start (right), cancel rightmost',
          (tester) async {
        await _open(tester, c, buildAppTheme());
        final surface = _surface(tester);
        final cancel = _button(tester, c.cancel);
        final confirm = _button(tester, c.confirm);
        expect(cancel.right, moreOrLessEquals(surface.right - 8, epsilon: 1));
        expect(confirm.right, lessThanOrEqualTo(cancel.left));
        // Free space is left on the RTL end (left), not on the start.
        expect(confirm.left, greaterThan(surface.left + 8 + 1));
      });
    });
  }
}
```

- [ ] **Step 3: Run the test to verify it fails**

Run: `env -C <repo>/app flutter test test/utils/app_dialogs_visual_test.dart`
Expected: `+0 -15: Some tests failed.` (the planning agent dry-ran this exact file on master). Per dialog: title and body tests fail on `fontFamily` (`Actual: <null>`, Material default); the light-surface test fails with the grey `#E7E8E9`; the dark test fails on the title colour (`Actual: <null>`; its background check already passes); the actions test fails on `cancel.right` (the buttons sit on the left). Any other failure (finder found 0 or 2 widgets, exception) means the test is wrong: fix the test before continuing.

- [ ] **Step 4: Rewrite `app_dialogs.dart`**

Replace the whole of `<repo>/app/lib/utils/app_dialogs.dart` with:

```dart
import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_typography.dart';

// `_dialogs.md` "Visual conventions (all dialogs)".
const _shape = RoundedRectangleBorder(
  borderRadius: BorderRadius.all(Radius.circular(12)),
);
const _titlePadding = EdgeInsets.fromLTRB(24, 24, 24, 8);
const _contentPadding = EdgeInsets.fromLTRB(24, 0, 24, 16);
const _actionsPadding = EdgeInsets.fromLTRB(8, 0, 8, 8);

/// D-1 · wizard exit confirmation. Resolves to `true` when the user exits.
Future<bool> showWizardExitDialog(BuildContext context) async {
  final result = await showDialog<bool>(
    context: context,
    barrierDismissible: true,
    builder: (ctx) => _ConfirmDialog(
      title: 'לצאת מהוספת מוצר?',
      body: 'הנתונים שהזנת לא יישמרו.',
      cancelLabel: 'המשך עריכה',
      confirmLabel: 'צא',
      onCancel: () => Navigator.pop(ctx, false),
      onConfirm: () => Navigator.pop(ctx, true),
    ),
  );
  return result ?? false;
}

/// D-2 · logout confirmation. Calls [onConfirmed] after the dialog closes on
/// "התנתק".
Future<void> showLogoutDialog(
  BuildContext context, {
  required VoidCallback onConfirmed,
}) async {
  await showDialog<void>(
    context: context,
    barrierDismissible: true,
    builder: (ctx) => _ConfirmDialog(
      title: 'התנתק מהחשבון?',
      body: 'כל הגדרות הפרופיל ישמרו במכשיר. תוכל להתחבר שוב בכל עת.',
      cancelLabel: 'ביטול',
      confirmLabel: 'התנתק',
      onCancel: () => Navigator.pop(ctx),
      onConfirm: () {
        Navigator.pop(ctx);
        onConfirmed();
      },
    ),
  );
}

/// D-3 · brand delete confirmation. Resolves to `true` on "מחק".
Future<bool> showBrandDeleteDialog(BuildContext context) async {
  final result = await showDialog<bool>(
    context: context,
    barrierDismissible: true,
    builder: (ctx) => _ConfirmDialog(
      title: 'האם למחוק את המותג?',
      body:
          'פעולה זו אינה ניתנת לביטול. מוצרים המקושרים למותג יישארו במאגר אך יסומנו ללא מותג.',
      cancelLabel: 'ביטול',
      confirmLabel: 'מחק',
      onCancel: () => Navigator.pop(ctx, false),
      onConfirm: () => Navigator.pop(ctx, true),
    ),
  );
  return result ?? false;
}

/// The shared D-1/D-2/D-3 layout (`_dialogs.md`, #482): `titleSm` title in
/// `onSurface`, `bodySm` body in `onSurfaceVariant`, and the action row at
/// the RTL start (right edge) — cancel rightmost, the destructive confirm to
/// its left in `avoidText`.
class _ConfirmDialog extends StatelessWidget {
  const _ConfirmDialog({
    required this.title,
    required this.body,
    required this.cancelLabel,
    required this.confirmLabel,
    required this.onCancel,
    required this.onConfirm,
  });

  final String title;
  final String body;
  final String cancelLabel;
  final String confirmLabel;
  final VoidCallback onCancel;
  final VoidCallback onConfirm;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        shape: _shape,
        backgroundColor: _surfaceOf(scheme),
        titlePadding: _titlePadding,
        contentPadding: _contentPadding,
        actionsPadding: _actionsPadding,
        actionsAlignment: MainAxisAlignment.start,
        title: Text(
          title,
          style: AppTypography.titleSm.copyWith(color: scheme.onSurface),
        ),
        content: Text(
          body,
          style: AppTypography.bodySm.copyWith(color: scheme.onSurfaceVariant),
        ),
        actions: [
          TextButton(
            style: TextButton.styleFrom(
              foregroundColor: scheme.onSurfaceVariant,
            ),
            onPressed: onCancel,
            child: Text(cancelLabel),
          ),
          TextButton(
            style: TextButton.styleFrom(
              foregroundColor: context.colors.avoidText,
            ),
            onPressed: onConfirm,
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
  }

  /// White (`surfaceContainerLowest`, #FFFFFF) in light, as the spec
  /// prescribes. The spec has no dark value; dark keeps the raised
  /// `surfaceContainerHighest` these dialogs already used, because the dark
  /// `surfaceContainerLowest` is darker than the page behind the scrim.
  static Color _surfaceOf(ColorScheme scheme) =>
      scheme.brightness == Brightness.dark
          ? scheme.surfaceContainerHighest
          : scheme.surfaceContainerLowest;
}
```

- [ ] **Step 5: Run the new test to verify it passes**

Run: `env -C <repo>/app flutter test test/utils/app_dialogs_visual_test.dart`
Expected: `+15: All tests passed!`

- [ ] **Step 6: Run the existing dialog behaviour and caller tests**

Run, one command each:
- `env -C <repo>/app flutter test test/utils/app_dialogs_test.dart` → `+9: All tests passed!`
- `env -C <repo>/app flutter test test/widgets/screens/settings_logout_navigation_test.dart` → `All tests passed!`
- `env -C <repo>/app flutter test test/a11y/ux_guidelines_test.dart --plain-name dialog` → `+48: All tests passed!`

- [ ] **Step 7: Analyze**

Run: `env -C <repo>/app flutter analyze lib test`
Expected: `No issues found!`

- [ ] **Step 8: Commit**

```
git -C <repo> add app/lib/utils/app_dialogs.dart app/test/utils/app_dialogs_visual_test.dart
```
```
git -C <repo> commit -m "fix(dialogs): shared confirmation dialogs follow the _dialogs.md visual conventions (#482)" -m "D-1 wizard exit, D-2 logout and D-3 brand delete now share a private _ConfirmDialog: title AppTypography.titleSm in onSurface, body AppTypography.bodySm in onSurfaceVariant (were Material defaults, which also fell back to the unbundled platform font), a white surfaceContainerLowest surface in light (was grey surfaceContainerHighest; dark keeps it), and the action row at the RTL start (right edge), cancel rightmost (was the RTL end). Copy, handlers, signatures and the avoidText destructive colour are unchanged." -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"
```

---

### Task 2: Regenerate the dialog goldens

**Files:**
- Modify: `<repo>/app/test/goldens/dialogs_golden_test.dart` (three comment lines)
- Regenerate: the 12 `<repo>/app/test/goldens/images/dialog_*__open__*.png`

**Interfaces:**
- Consumes: Task 1's commit.
- Produces: nothing.

- [ ] **Step 1: Replace the divergence comments**

In `<repo>/app/test/goldens/dialogs_golden_test.dart` the line

```dart
    // divergence: #482 title off AppTypography, grey background, left-aligned actions.
```

occurs three times (above the `dialog_wizard_exit`, `dialog_logout` and `dialog_brand_delete` cases). Replace every occurrence (Edit with `replace_all: true`) with:

```dart
    // #482: titleSm/bodySm text, white surface in light, actions at the RTL start.
```

Check: `git -C <repo> grep -n "divergence: #482" -- app/test` prints nothing.

- [ ] **Step 2: Regenerate only the dialog goldens**

Run: `env -C <repo>/app flutter test --update-goldens test/goldens/dialogs_golden_test.dart`
Expected: `+12: All tests passed!`

- [ ] **Step 3: Confirm exactly the 12 dialog images changed**

Run: `git -C <repo> status --porcelain -- app/test/goldens`
Expected: ` M app/test/goldens/dialogs_golden_test.dart` plus exactly these 12 ` M` lines, nothing else:
`dialog_brand_delete__open__{dark,light}__{phone,wide}.png`, `dialog_logout__open__{dark,light}__{phone,wide}.png`, `dialog_wizard_exit__open__{dark,light}__{phone,wide}.png` (under `app/test/goldens/images/`). Any other image changed → `git -C <repo> checkout -- <that path>` and investigate before continuing.

- [ ] **Step 4: Look at two regenerated images**

Read `<repo>/app/test/goldens/images/dialog_logout__open__light__phone.png` and `<repo>/app/test/goldens/images/dialog_wizard_exit__open__dark__phone.png`. Expected (planning dry-run): light — white dialog, "התנתק מהחשבון?" in a 16 pt semibold title with a real "?" (no box, no wide gaps), body in 14 pt, "ביטול" at the right edge and the red "התנתק" to its left; dark — the dialog stays the raised dark grey with light text, "המשך עריכה" at the right and "צא" to its left.

- [ ] **Step 5: Commit**

```
git -C <repo> add app/test/goldens/dialogs_golden_test.dart app/test/goldens/images
```
```
git -C <repo> commit -m "test(goldens): regenerate the shared dialog goldens for #482" -m "Only the 12 dialog_{wizard_exit,logout,brand_delete}__open__* images change: titleSm/bodySm text (no more unbundled-font boxes), white surface in light, actions at the RTL start." -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"
```

---

### Task 3: Spec, status table (A6), goldens doc, full verification, plan file

**Files:**
- Modify: `<repo>/docs/superpowers/specs/2026-05-19-stitch-screens/_dialogs.md`
- Modify: `<repo>/docs/superpowers/specs/2026-05-19-stitch-screens/index.md` (six rows only)
- Modify: `<repo>/docs/testing/goldens.md` (line 28 only)
- Add: `<repo>/docs/superpowers/plans/2026-12-23-issue-482-dialog-visual-conventions.md` (this plan, untracked)

- [ ] **Step 1: `_dialogs.md` visual conventions**

In "## Visual conventions (all dialogs)", replace the line

```
- `AlertDialog.backgroundColor`: `Colors.white`.
```

with

```
- `AlertDialog.backgroundColor`: white — `colorScheme.surfaceContainerLowest` (`#FFFFFF`) in light. Dark has no spec value and keeps the raised `surfaceContainerHighest`; the dark `surfaceContainerLowest` is darker than the page behind the scrim (#482).
```

and replace the line

```
- `AlertDialog.actionsPadding`: `EdgeInsets.fromLTRB(8, 0, 8, 8)`.
```

with

```
- `AlertDialog.actionsPadding`: `EdgeInsets.fromLTRB(8, 0, 8, 8)`.
- `AlertDialog.actionsAlignment`: `MainAxisAlignment.start` — the action row starts at the RTL right edge, cancel rightmost. Material's default `end` puts it on the left in RTL (#482).
- Text: title `AppTypography.titleSm` in `colorScheme.onSurface`, body `AppTypography.bodySm` in `colorScheme.onSurfaceVariant` — the app's roles for the `#1F2937` / `#374151` greys above (#482).
```

Change nothing else in the file.

- [ ] **Step 2: `index.md` — the three `_dialogs` rows (A6)**

Three Edit-tool replacements in `<repo>/docs/superpowers/specs/2026-05-19-stitch-screens/index.md`. In each `_dialogs` row, the V-Art cell starts with `⚠ (V-Art 2026-06-14:` and contains `divergence #482`. The V-Art was `✓` before the #437 golden rollout flagged #482, and #482 was its only stated divergence, so it returns to `✓`. Code / V-Spec stay `✓`.

D-1 (`| \`_dialogs\` D-1 wizard-exit |` row):
- `old_string`: ``| ✓ | ⚠ (V-Art 2026-06-14: matches the art — "לצאת מהוספת מוצר?" title``
- `new_string`: ``| ✓ | ✓ (V-Art 2026-06-14: matches the art — "לצאת מהוספת מוצר?" title``
- then `old_string`: `divergence #482 (#483 fixed`
- `new_string`: ``#482 resolved 2026-12-23 (title `AppTypography.titleSm` in `onSurface`, body `bodySm` in `onSurfaceVariant`, white `surfaceContainerLowest` surface in light, actions at the RTL start; `dialog_wizard_exit__*` goldens regenerated) (#483 fixed``

D-2 (`| \`_dialogs\` D-2 logout |` row):
- `old_string`: ``| ✓ | ⚠ (V-Art 2026-06-14: matches the art — "התנתק מהחשבון?" title``
- `new_string`: ``| ✓ | ✓ (V-Art 2026-06-14: matches the art — "התנתק מהחשבון?" title``
- then `old_string`: ``"ביטול"/"התנתק" actions) · golden (#437): `dialogs_golden_test.dart`, divergence #482 |``
- `new_string`: ``"ביטול"/"התנתק" actions) · golden (#437): `dialogs_golden_test.dart`, #482 resolved 2026-12-23 (titleSm/bodySm text, white surface in light, actions at the RTL start; `dialog_logout__*` goldens regenerated) |``

D-3 (`| \`_dialogs\` D-3 brand-delete |` row):
- `old_string`: ``| ✓ | ⚠ (V-Art 2026-06-14: matches the art — "האם למחוק את המותג?" title``
- `new_string`: ``| ✓ | ✓ (V-Art 2026-06-14: matches the art — "האם למחוק את המותג?" title``
- then `old_string`: ``"ביטול"/"מחק" actions) · golden (#437): `dialogs_golden_test.dart`, divergence #482 |``
- `new_string`: ``"ביטול"/"מחק" actions) · golden (#437): `dialogs_golden_test.dart`, #482 resolved 2026-12-23 (titleSm/bodySm text, white surface in light, actions at the RTL start; `dialog_brand_delete__*` goldens regenerated) |``

- [ ] **Step 3: `index.md` — the three Stitch-table rows**

Three more replacements (each `old_string` is unique by its title):

- ``| Logout Confirmation Modal · golden (#437): `dialogs_golden_test.dart`, divergence #482 |`` → ``| Logout Confirmation Modal · golden (#437): `dialogs_golden_test.dart`, #482 resolved |``
- ``| Delete Brand Confirmation · golden (#437): `dialogs_golden_test.dart`, divergence #482 |`` → ``| Delete Brand Confirmation · golden (#437): `dialogs_golden_test.dart`, #482 resolved |``
- ``| Exit Confirmation Modal · golden (#437): `dialogs_golden_test.dart`, divergence #482 |`` → ``| Exit Confirmation Modal · golden (#437): `dialogs_golden_test.dart`, #482 resolved |``

Check: `git -C <repo> grep -n "divergence #482" -- docs/superpowers/specs` prints nothing, and `git -C <repo> diff --stat -- docs/superpowers/specs/2026-05-19-stitch-screens/index.md` shows `6 insertions(+), 6 deletions(-)`.

- [ ] **Step 4: `docs/testing/goldens.md` line 28**

Two replacements on line 28 (the "Host-only limits (#437)" row):
- `e.g. some app-bar and dialog titles, form error text` → `e.g. some app-bar titles, form error text`
- `the affected screens have divergence issues (#482).` → `the affected screens have divergence issues (the shared confirmation dialogs were fixed in #482).`

- [ ] **Step 5: Analyze**

Run: `env -C <repo>/app flutter analyze lib test`
Expected: `No issues found!`

- [ ] **Step 6: Full test suite (goldens included locally)**

Run (allow up to 10 minutes): `env -C <repo>/app flutter test`
Expected: `All tests passed!` (planning dry-run with Tasks 1–2 applied: `+2780 ~14: All tests passed!`; the count will be 2780 plus any tests master gained since). **Do not run `--update-goldens` here.** If a non-dialog golden fails, it is unrelated to this change: do not regenerate it, record the test name in the PR body under "Unrelated failures" and continue. A non-golden failure caused by this change must be fixed; otherwise return FAILED per the execution brief.

- [ ] **Step 7: Confirm the golden set**

Run: `git -C <repo> status --porcelain -- app/test/goldens`
Expected: empty (everything was committed in Task 2; `app/test/goldens/failures/` is untracked test output, never add it).

- [ ] **Step 8: Path hygiene**

Run: `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs`
Expected: no output.

- [ ] **Step 9: Commit**

```
git -C <repo> add docs/superpowers/specs/2026-05-19-stitch-screens/_dialogs.md docs/superpowers/specs/2026-05-19-stitch-screens/index.md docs/testing/goldens.md docs/superpowers/plans/2026-12-23-issue-482-dialog-visual-conventions.md
```
```
git -C <repo> commit -m "docs(dialogs): record the #482 dialog visual conventions and status" -m "_dialogs.md: white surfaceContainerLowest in light (dark keeps surfaceContainerHighest), actionsAlignment start, titleSm/bodySm text tokens. index.md: the D-1/D-2/D-3 rows and their Stitch-table rows mark #482 resolved (V-Art back to ✓). goldens.md: dialog titles no longer show the unbundled-font artefact. Adds the implementation plan." -m "Co-Authored-By: Claude Sonnet 5.5 <noreply@anthropic.com>"
```

---

### Task 4: Drift check (A7), PR (A8), issue comment and claim release (A9)

- [ ] **Step 1: Fetch**

Run: `git -C <repo> fetch origin`

- [ ] **Step 2: Drift check**

Run: `git -C <repo> log origin/master..HEAD --oneline`
Expected: exactly the three commits from Tasks 1–3. Any other commit → release the claim (`gh api -X DELETE repos/Maortz/allergy-detector/issues/482/labels/agent-in-progress`) and return `STOPPED foreign commits on branch`.

- [ ] **Step 3: Push**

Run: `git -C <repo> push -u origin agent/issue-482-dialog-visual-conventions`

- [ ] **Step 4: Open the PR**

Write the body to a scratch file outside the repo, then run one command:

`gh api -X POST repos/Maortz/allergy-detector/pulls -f title="fix(dialogs): shared confirmation dialogs follow the _dialogs.md visual conventions (#482)" -f head=agent/issue-482-dialog-visual-conventions -f base=master -F body=@<scratch>/pr-482.md --jq .html_url`

Body (fill the bracketed results from Task 3; write `<repo>` for any path, never an absolute local path, never a bare `@name`):

```markdown
Closes #482

## Change
- `app/lib/utils/app_dialogs.dart`: D-1 wizard exit, D-2 logout and D-3 brand delete share a private `_ConfirmDialog` that applies `_dialogs.md` "Visual conventions (all dialogs)":
  - title `AppTypography.titleSm` (Public Sans SemiBold 16 pt) in `onSurface`, body `AppTypography.bodySm` (Inter Regular 14 pt) in `onSurfaceVariant`. They were Material defaults, which also fell back to the unbundled platform font ("?" rendered as a box);
  - white `surfaceContainerLowest` surface in light (was grey `surfaceContainerHighest`). The spec has no dark value, so dark keeps `surfaceContainerHighest`: the dark `surfaceContainerLowest` is darker than the page;
  - `actionsAlignment: MainAxisAlignment.start`, so the action row sits at the RTL right edge, cancel rightmost (was the RTL end, on the left).
  - Unchanged: copy, public signatures and return values, D-2 calling `onConfirmed` inside the confirm handler (#496 flow), shape and paddings, cancel `onSurfaceVariant`, destructive `avoidText`.
- New `app/test/utils/app_dialogs_visual_test.dart`: 15 tests, 5 per dialog (title tokens, body tokens, light white surface, dark surface and title colour, action-row geometry).
- Docs: `_dialogs.md` visual conventions (background per theme, `actionsAlignment`, text tokens); `index.md` D-1/D-2/D-3 rows and their Stitch-table rows mark #482 resolved (V-Art back to ✓, as before #437); `docs/testing/goldens.md` no longer names the dialog titles as showing the font artefact.

## Goldens
Regenerated (Linux, Flutter 3.47.7), and only these 12:
`app/test/goldens/images/dialog_wizard_exit__open__{light,dark}__{phone,wide}.png`, `dialog_logout__open__{light,dark}__{phone,wide}.png`, `dialog_brand_delete__open__{light,dark}__{phone,wide}.png`.

## Verification
- `flutter analyze lib test`: [No issues found!]
- `flutter test` (goldens included, Flutter 3.47.7, Linux): [All tests passed! / N tests]
- E2E: not run here (no Docker / Supabase CLI); left to CI.

## Notes
- The destructive action keeps `avoidText` (light `#C5221F`) rather than the spec's `#DC2626` (`avoid`): the issue does not list it, and `avoid`'s dark value `#EF4444` on the dark dialog surface is about 3.3:1, below AA for text.

🤖 Generated with [Claude Code](https://claude.com/claude-code)
```

- [ ] **Step 5: Comment on the issue**

Run: `gh api -X POST repos/Maortz/allergy-detector/issues/482/comments -f body="PR opened: <PR url>. The three shared dialogs now use titleSm/bodySm, a white surface in light and right-aligned actions; the 12 dialog goldens were regenerated."`

- [ ] **Step 6: Release the claim**

Run: `gh api -X DELETE repos/Maortz/allergy-detector/issues/482/labels/agent-in-progress`

Return `PR_OPENED <PR url>`.

---

## Risks

- **Open PRs.** At planning time the open PRs were #620, #618, #612, #611, #608, #606, #604, #396. None touches `app_dialogs.dart`, `test/utils/`, `dialogs_golden_test.dart`, any `dialog_*` golden, `_dialogs.md` or `docs/testing/goldens.md`. #618, #606 and #604 each change one `index.md` row (Community Hub, Report Issue, Community Review, lines ~32–39); this plan changes rows ~67–69 and ~175–177 only, so separate hunks. If a rebase still conflicts in `index.md`, keep both sides' row text.
- **Goldens merge last.** This PR changes 12 goldens; auto-merge merges golden-changing PRs after the others. No other open PR regenerates a dialog golden.
- **No DD number needed:** the dark-surface choice is recorded in `_dialogs.md` (as #557 recorded its app-bar surface in the glossary), not in `_design-decisions.md`.
- **Settings golden:** `settings__*` goldens do not show the dialog; only `dialog_logout__*` (opened from Settings) changes. Planning dry-run confirmed no other golden changed.
- **A11y:** the white light surface raises contrast for every text in the dialog; the planning dry-run of `ux_guidelines_test.dart --plain-name dialog` passed 48/48.
