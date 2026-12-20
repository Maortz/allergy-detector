# Issue #481 — admin-trusted-brands: brand bar and add-button alignment Implementation Plan

**Goal:** TB2 and TB10 from #481. The app bar is the DD-8 brand bar ("בטוח לאכול" + one menu button + avatar) instead of two hamburgers and no brand; "הוספת מותג חדש" is right-aligned (§4.6). The third item (cramped phone brand rows) is left open: §4.4 prescribes one row with a 20 pt name, logo, toggle and edit, and #454 deliberately keeps that row single-line at 1.0x on 360 dp+ phones, so the fix (stack on phones, shrink the name, or move the toggle) is a design call.

**Architecture:**
- `AdminBrandsScreen`: replace the hand-built `AppBar` (leading hamburger + the end-drawer button the `AppBar` adds for `endDrawer`) with the shared `BrandAppBar(profile: widget.profile)`. `BrandAppBar` shows one menu only when the `Scaffold` has a drawer or end drawer, opens the end drawer when there is no drawer, and suppresses the `AppBar`'s own end-drawer button (it sets `actions`). The admin gate (#504) is unchanged: the end drawer is still built only for a confirmed admin, so pending/denied states show brand + avatar and no menu.
- New optional `UserProfile? profile` on both constructors; `MainContainer._navigateToAdminBrands` passes `widget.userProfile`.
- `_buildAddBrandButton`: `AlignmentDirectional.centerEnd` → `centerStart` (right side under RTL).

**Spec:** `admin-trusted-brands.md` §3 row 1, §4.6, TB2, TB10; `_components-glossary.md#app-bar`; DD-8. Issue: https://github.com/Maortz/allergy-detector/issues/481

## Constraints
- Only `admin_brands__*` and `dialog_brand_delete__*` goldens change (the D-3 dialog opens over this screen). The admin goldens now pass `GoldenFixtures.adminUser`.
- Do not run `dart format` on whole files.

## Conflict risks (open PRs, checked 2026-12-19)
- #552 / #555 edit other parts of `main_container.dart`; this edits the `AdminBrandsScreen(...)` call. #556 regenerates other screens' goldens only (not admin_brands / dialog_brand_delete).

## Tasks
1. Tests first: new `admin_brands_chrome_test.dart` (brand bar with one menu + avatar initial; the menu opens the end drawer; no menu for a non-admin; add button right of centre at 390 dp). Confirm they fail before.
2. Implement; existing `admin_brands_screen_test.dart` / narrow-width / a11y tests stay green.
3. Goldens: confirm only the two screens differ; regenerate; update the divergence comment to the remaining phone-row item.
4. Verify analyze + full non-golden suite; `index.md` admin-trusted-brands row; commit; PR (`Part of #481`); comment; release the claim.
