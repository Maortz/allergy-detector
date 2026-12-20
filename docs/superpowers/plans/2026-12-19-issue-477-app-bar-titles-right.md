# Issue #477 — app bars: right-aligned titles (DD-15) Implementation Plan

**Goal:** No app-bar title is centred. Per DD-15 and `_components-glossary.md#app-bar`, the screen title or brand text sits on the RTL-leading (right) side.

**Architecture:** Flip the default at the source: `appBarTheme.centerTitle` → `false` in both `buildAppTheme()` and `buildDarkAppTheme()` (`app/lib/theme/app_theme.dart`). Replace the three remaining local `centerTitle: true` overrides with `false`: `contact_screen.dart`, `admin_destination_screen.dart`, `widgets/top_app_bar.dart`. `review_next_screen.dart` / `review_all_clear_screen.dart` are left to #476 (PR #555), which replaces their bars with `BrandAppBar`; the wizard is #473 (PR #553), which sets `centerTitle: false` itself.

**Tech Stack:** Flutter 3.47.7 / Dart, `flutter_test`, host goldens.

**Spec:** `_design-decisions.md` DD-15, `_components-glossary.md#app-bar`. Issue: https://github.com/Maortz/allergy-detector/issues/477

## Global Constraints
- Alignment only: no title style, colour or copy changes.
- Regenerate exactly the goldens the flip changes (measured: 88 images across 10 screens), and no others.
- Do not run `dart format` on whole files.

## Conflict risks (open PRs, checked 2026-12-19)
- #553 (#473) regenerates the same 30 `add_product__*` / `dialog_wizard_exit__*` PNGs. Whichever merges second must regenerate them on top of the other (binary conflict). #553's wizard bar sets `centerTitle: false` explicitly, so its images already show the right-aligned title.
- #555 (#476) touches the review screens' app bars and their goldens; this plan does not.
- `index.md`: only the contact-us, report-success and allergen-management rows.

## Tasks
1. Tests first: `app/test/theme/app_bar_title_alignment_test.dart` — both themes default `centerTitle` false; a plain `AppBar` under RTL right-aligns its title; contact-us `centerTitle` false. Confirm they fail before the change.
2. Implement the four edits.
3. Goldens: list the failures (must be alignment-only screens), `--update-goldens`, drop the `// divergence: #477` comments, full `--tags golden` green.
4. Verify: `flutter analyze lib test`, `flutter test --exclude-tags golden`.
5. `index.md` rows above; drift check; commit; PR (`Closes #477`); comment; release claim.
