# Issue #476 — review-next / review-all-clear: DD-8 brand bar Implementation Plan

**Goal:** Both review terminal screens show the DD-8 brand bar like every other brand-bar screen: "בטוח לאכול" on the RTL-leading (right) side, not centred, and the user's avatar on the trailing (left) side.

**Architecture:** Replace each screen's hand-built centred `AppBar` with the shared `BrandAppBar(profile: ...)` (`app/lib/widgets/brand_app_bar.dart`, used by the main shell and add-product-success since #474). Add an optional `UserProfile? profile` to `ReviewNextScreen` and `ReviewAllClearScreen`; add `UserProfile? userProfile` to `CommunityScreen`, which passes it at its three push sites; `MainContainer` passes `widget.userProfile` to `CommunityScreen`. The avatar stays decorative (no `onProfilePressed`).

**Menu:** `review-all-clear.md` §2.1 lists "menu + avatar". `BrandAppBar` shows the menu only when the enclosing `Scaffold` has a drawer (the #474 rule: no dead button on a pushed route). Both screens are pushed from the Community tab with no drawer, so they show brand + avatar and no menu. Adding a drawer to these routes is out of scope.

**Tech Stack:** Flutter 3.47.7 / Dart, `flutter_test`, host goldens.

**Spec:** `review-next-item.md` §2.1/§4.1, `review-all-clear.md` §2.1/§4.1, `_components-glossary.md#app-bar` (brand-bar variant), DD-8. Issue: https://github.com/Maortz/allergy-detector/issues/476

## Global Constraints
- Optional params only, so existing call sites and tests stay valid; null profile keeps the person-icon fallback.
- The bar background becomes `BrandAppBar`'s shared `surfaceContainer` (was `surfaceContainerLowest` on these two screens), matching the other brand-bar screens.
- Regenerate only `review_next__*` and `review_all_clear__*` goldens; their golden tests now pass `GoldenFixtures.activeUser` so the avatar shows an initial.
- Do not run `dart format` on whole files.

## Conflict risks (open PRs, checked 2026-12-19)
- #552 edits `main_container.dart` (`_navigateToAddProduct`), this plan edits the `CommunityScreen(...)` constructor call in the same file — different hunks.
- #551/#552/#553 edit other `index.md` rows.

## Tasks
1. Tests first: new `test/widgets/screens/review_brand_bar_test.dart` (both screens: `BrandAppBar`, brand right-aligned, avatar left, initial shown, no profile/menu buttons); `community_screen_test.dart` case: approving the last item lands on all-clear with the profile initial in its avatar; new `main_container_community_profile_test.dart`: `CommunityScreen.userProfile` is the shell profile. Confirm they fail without the change.
2. Implement as in Architecture; re-run — green.
3. Goldens: confirm only `review_next`/`review_all_clear` differ; drop the `// divergence: #476` comments; `--update-goldens` those two files; full `--tags golden` green.
4. Verify: `flutter pub get`, `flutter analyze lib test` (0 issues), `flutter test --exclude-tags golden` (green).
5. `index.md`: review-next-item and review-all-clear rows only.
6. Drift check, commit, push `agent/issue-476-review-brand-bar`, PR (`Closes #476`), comment on the issue, release the claim.
