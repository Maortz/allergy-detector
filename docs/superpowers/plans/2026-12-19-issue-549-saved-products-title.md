# Issue #549 — SavedProductsScreen: detail-bar title style Implementation Plan

**Goal:** The app-bar title of Saved products ("מוצרים שמורים") renders as the glossary detail-bar title: `AppTypography.titleSm` (Public Sans SemiBold 16 pt, the token the specs call `AppTypography.titleMedium`) in `colorScheme.onSurface`, right-aligned, instead of the Material default (large, primary-coloured, centred).

**Architecture:** One widget edit in `app/lib/screens/saved_products_screen.dart`: `centerTitle: false` and an explicit `AppTypography.titleSm.copyWith(color: colorScheme.onSurface)` title style. Same pattern as #484 (PR #547) for the sibling Tier-3 screens. No new token, no shared app-bar widget (#477 owns DD-15 across all app bars).

**Tech Stack:** Flutter 3.47.7 / Dart, `flutter_test`.

**Spec:** `_components-glossary.md#app-bar` (detail bar), `_design-decisions.md` DD-15, `nav-drawer-user.md` §3 row 3. Issue: https://github.com/Maortz/allergy-detector/issues/549

## Global Constraints

- Title token `AppTypography.titleSm`; colour `Theme.of(context).colorScheme.onSurface`; `centerTitle: false` on this `AppBar` only (theme-wide `centerTitle: true` stays, #477 owns it).
- Keep `backgroundColor: colorScheme.surfaceContainer`, `surfaceTintColor: Colors.transparent`, `elevation: 0` and the implicit back button. Hebrew copy unchanged.
- No golden exists for this screen, so no PNGs change.
- Do not run `dart format` on whole files: the repo is not formatted with the current formatter, and it would churn unrelated lines.

## Conflict risks (open PRs, checked 2026-12-19)

- Only open PR is #396 (draft, pipeline files). No overlap.

## Tasks

### Task 1 — Test first

- [ ] In `app/test/widgets/screens/tier3_detail_bar_title_test.dart`, import `saved_products_screen.dart` and add the case `(title: 'מוצרים שמורים', screen: () => const SavedProductsScreen())` to `_cases`. The four existing checks (style, dark onSurface, right-aligned, pushed back arrow + title) then run on it.
- [ ] `env -C <repo>/app flutter test test/widgets/screens/tier3_detail_bar_title_test.dart` — the new cases fail (centred, default style).

### Task 2 — Implement

- [ ] In `SavedProductsScreen.build`, set `centerTitle: false` and `title: Text('מוצרים שמורים', style: AppTypography.titleSm.copyWith(color: colorScheme.onSurface))`, with a short comment citing #549 / DD-15.
- [ ] Re-run the test file — all green.

### Task 3 — Verify

- [ ] `env -C <repo>/app flutter pub get`
- [ ] `env -C <repo>/app flutter analyze lib test` — 0 issues.
- [ ] `env -C <repo>/app flutter test --exclude-tags golden` — all green.

### Task 4 — Tracker (A6)

- [ ] `docs/superpowers/specs/2026-05-19-stitch-screens/index.md`: SavedProductsScreen row only — note the #549 detail-bar title in the V-Spec column. Code/V-Art status unchanged.

### Task 5 — Drift check (A7)

- [ ] `git -C <repo> fetch origin` then `git -C <repo> log origin/master..HEAD --oneline` — STOPPED if foreign commits appear.

### Task 6 — Commit + PR (A8) and close-out (A9)

- [ ] Commit, push `agent/issue-549-saved-products-title`, open a PR to `master` with `Closes #549`, the change summary and analyze/test results.
- [ ] Comment on #549 linking the PR; remove `agent-in-progress`.
