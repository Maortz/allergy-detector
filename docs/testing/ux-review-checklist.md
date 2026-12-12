# UX review checklist (E2E screenshot report, issue #439)

Use this when you go through `build/e2e/<ts>/report.html` (see [e2e-screenshots.md](e2e-screenshots.md)), as a human or as Claude. Start with the open rows (`changed`, `new`, `removed`); skim the collapsed `unchanged` rows once per release.

**Ground rule.** Judge shared chrome (app bar, bottom nav, drawer, wizard shell, status pills, chips, buttons) against [`_components-glossary.md`](../superpowers/specs/2026-05-19-stitch-screens/_components-glossary.md) and [`_design-decisions.md`](../superpowers/specs/2026-05-19-stitch-screens/_design-decisions.md) (DD-1..DD-19), **never** against a single screen's Stitch art. Per-screen Stitch art carries stale chrome (other bottom-nav tab sets, other brand strings, other wizard steppers). Use the Stitch art column only for screen-specific content, and the screen's spec file (linked in each row) for copy and layout.

The app is RTL-only. Never ask for an LTR variant.

## 1. RTL alignment

- [ ] Text, titles and list rows start at the **right** edge; numbers and Latin words inside Hebrew read naturally (bidi), for example the `mixedBidi` fixture "חטיף Crunchy Bites בטעם BBQ".
- [ ] The first item of grids and chip rows sits at the right (onboarding allergen grid: first card at the right edge).
- [ ] Forward chevrons point **left**, back arrows point **right** (DD-18). The wizard continue button has the RTL-forward chevron (DD-5).
- [ ] Drawers open from the right.

## 2. Truncation and overlap

- [ ] No clipped or overflowing text, no Flutter overflow stripes, no text under icons or badges.
- [ ] Long Hebrew names (`longHebrewName`, brand `longName`) wrap or ellipsize cleanly.
- [ ] Chip rows with many allergens (`everyAllergen`) wrap and do not overlap.
- [ ] Nothing overlaps on the narrow web viewport (412×915) or the Android screen.

## 3. Status colour semantics

- [ ] Safe = green, Caution = amber, Avoid = red, consistently in pills, chips, filter chips and banners (glossary `#status-pill`; DD-16 reuses that palette for `filter-chip`).
- [ ] Pill labels are exactly בטוח / זהירות / להימנע; longer context is separate text next to the pill (DD-3).
- [ ] Product details Safe/Caution use the compact pill; only Avoid uses the full-width red banner (DD-1).
- [ ] The contribution/verified success accent is teal `AppColors.success`, distinct from the "safe for you" green (DD-10).
- [ ] The verdict shown matches the fixture's declared verdict (`scripts/README.md`, Products table).

## 4. Bottom navigation

- [ ] Exactly four tabs, right to left: בית / סריקה / קהילה / מועדפים (DD-2, DD-4). Settings is not a tab; it is reached from the drawer's פרופיל row (DD-11).
- [ ] The active tab has the Material 3 pill indicator (DD-6).
- [ ] No bottom nav on pushed routes and wizard flows (product details, add-product wizard, review flow).

## 5. Brand and app-bar text

- [ ] The brand bar reads "בטוח לאכול" (DD-8), never "בטיחות מזון" or "בדיקת אלרגנים".
- [ ] App bars are one of three variants: brand, detail or wizard (DD-15). The wizard title is "הוספת מוצר חדש" with a step subtitle (DD-5).
- [ ] Drawer footers show only the version string, no tagline (DD-14).

## 6. System insets

- [ ] Android: content clears the status bar at the top and the gesture pill / navigation bar at the bottom. Last buttons and FABs are not under the bottom inset.
- [ ] Web: nothing is cut off at the viewport edges, and scrolling reaches the last element.

## 7. Dark mode

- [ ] For dark checkpoints (for example the `darkMode` persona or SET-01): no light-only surfaces, white cards or black text left over.
- [ ] Status colours stay distinguishable and readable on dark surfaces (DD-19 dark `onAvoid`, `avoidText`, `iconMuted`).
- [ ] Icons and dividers remain visible.

## 8. Contrast and touch targets (quick look)

- [ ] Muted text is readable (DD-19 AA tokens). The automated checks live in `app/test/a11y/ux_guidelines_test.dart` (#438); flag only what they cannot see on a real device.

## Recording findings

- A real divergence from the spec or a DD: open a `bug` issue, link epic #425, attach the screenshot from the report.
- An intended change: approve the run (`just e2e-approve`) so it becomes the new baseline.
- A Stitch-art-only difference in shared chrome: not a finding (see the ground rule).
