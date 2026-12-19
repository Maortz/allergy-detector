# Issue #550 — add-product-success: wire the user profile into the brand-bar avatar Implementation Plan

**Goal:** After a wizard submit, the success screen's DD-8 brand-bar avatar shows the user's initial or photo, like every other brand-bar screen, instead of always the person-icon fallback.

**Architecture:** Thread the profile down the existing constructor chain, no new state: `MainContainer._navigateToAddProduct` passes `widget.userProfile` to `AddProductWizard(profile:)`; the wizard's `_submit` forwards `widget.profile` to `AddProductSuccessScreen(profile:)` (the optional param added by #474 / PR #546). The avatar stays decorative (no `onProfilePressed`).

**Tech Stack:** Flutter 3.47.7 / Dart, `flutter_test`.

**Spec:** `add-product-success.md` SU-9, `_design-decisions.md` DD-8. Issue: https://github.com/Maortz/allergy-detector/issues/550

## Global Constraints

- `AddProductWizard.profile` is optional (`UserProfile?`, default null) so the many existing test call sites stay valid; null keeps the person-icon fallback.
- No change to `AddProductSuccessScreen` or `BrandAppBar`; no golden changes (goldens pump the success screen directly).
- Do not run `dart format` on whole files (the repo is not formatted with the current formatter).

## Conflict risks (open PRs, checked 2026-12-19)

- #551 (issue #549) touches `saved_products_screen.dart`, the Tier-3 title test and a different `index.md` row. No overlap. #542 (named in the issue) has merged.

## Tasks

### Task 1 — Test first

- [ ] `app/test/widgets/screens/add_product_submit_test.dart`: `host()` takes an optional `profile`; new test submits the wizard with `UserProfile(displayName: 'דניאל')` and expects the success screen's `ProfileAvatar` to contain `'ד'`, no person icon, and no `'פרופיל'` tooltip (still decorative).
- [ ] Run the file — the new test fails (person icon).

### Task 2 — Implement

- [ ] `AddProductWizard`: add documented `final UserProfile? profile;` + constructor param; pass `profile: widget.profile` to `AddProductSuccessScreen` in `_submit`.
- [ ] `MainContainer._navigateToAddProduct`: pass `profile: widget.userProfile`.
- [ ] Re-run the file — green.

### Task 3 — Verify

- [ ] `env -C <repo>/app flutter pub get`
- [ ] `env -C <repo>/app flutter analyze lib test` — 0 issues.
- [ ] `env -C <repo>/app flutter test --exclude-tags golden` — all green.

### Task 4 — Tracker (A6)

- [ ] `index.md`: add-product-success row only — note #550 in the V-Spec column.

### Task 5 — Drift check (A7)

- [ ] `git -C <repo> fetch origin` then `git -C <repo> log origin/master..HEAD --oneline`.

### Task 6 — Commit + PR (A8) and close-out (A9)

- [ ] Commit, push `agent/issue-550-success-avatar-profile`, open a PR with `Closes #550`, summary and results.
- [ ] Comment on #550 linking the PR; remove `agent-in-progress`.
