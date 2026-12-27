# דף הבית / Home Dashboard
Stitch screen: projects/16588854804615693446/screens/4cbae145a6a34837ab47bdec527b10df
Maps to: app/lib/screens/home_screen.dart

## 1. Purpose & context

The Home Dashboard is the landing screen for returning users (i.e., `has_completed_onboarding == true`). It provides a personalised safety summary — who is logged in, how many allergens are being tracked, and a chip-row of the active allergens — then surfaces the quick-scan CTA and a timestamped feed of recently-scanned products. Secondary utility cards (first-aid tips, nearby restaurants) sit below the feed. This screen is the root of tab 0 in `MainContainer`'s `IndexedStack`.

## 2. Visual layout breakdown

Canvas: 780 × 2192 px @2× (390 pt wide logical). Background: `#F8F9FA` (off-white surface, token TBD — near `AppColors.surface`).

### App bar (top)
- Height: ~56 pt. White background, no elevation shadow visible.
- **Right side (RTL leading):** App logo text "בטוח לאכול" — Inter Medium ~16 pt, `#00478D` (AppColors.primary).
- **Left side (RTL trailing):** hamburger / menu icon (`menu`, Material), `#374151`; avatar circle ~36 pt diameter, light blue-grey fill, initials or photo (shows a person silhouette in the screenshot).
- See [_components-glossary.md#app-bar](_components-glossary.md#app-bar).

### Greeting (above the hero card, below app bar)
- Right-aligned two-line text block, **outside** the hero card. Hierarchy follows the Stitch art and the code (corrected by #472; see "Art check" below).
- Line 1 (small, muted): "שלום, דניאל" — `AppTypography.bodyLg`, `colorScheme.onSurfaceVariant`. Fallback when the display name is null or blank: "שלום, משתמש" (same as the drawer header). Built by `HomeGreeting.hello` (§7.1).
- Line 2 (headline): "בוקר טוב!" — `AppTypography.h1`, `colorScheme.onSurface`. Time-of-day per §7.2 (`HomeGreeting.timeOfDay`).

#### Art check (2026-12-22, #472 review)

Read from the Stitch screen's own HTML export (file `daeb59c59c1e4b139cc54fc88320b5d7`, fetched with the Stitch MCP `download_file`) and its screenshot (file `0d109dc6547b4868a858dfd140e91fce`, 780 × 2192). Content area only; chrome is resolved through the glossary and DDs.

| Element | Art markup | Code | Agree? |
|---|---|---|---|
| Hello line | `<p class="text-label-sm font-label-sm text-tertiary">שלום, דניאל</p>`, first | `bodyLg`, `onSurfaceVariant`, first | Hierarchy yes (small muted line on top). Size/colour token differ slightly (art `label-sm` / `tertiary` `#404850`) |
| Time line | `<h2 class="text-h1 font-h1 text-primary">בוקר טוב!</h2>`, second | `h1`, `onSurface`, second | Hierarchy yes (h1 headline below). Colour differs: art `primary` `#00478D`, code `onSurface` |
| Status row | `verified_user` (filled) + "הפרופיל שלך פעיל", both `text-secondary` `#006B5B` | `verified_user` + text, `safeText` (light `#137333`) | Green "active" signal yes; art token is `secondary` (teal-green), code `safeText` |
| Quick-scan band | `bg-primary-container text-on-primary-container`, `photo_camera` (white, on a `bg-white/20` tile), `chevron_left` | `primaryContainer` bg, `onPrimaryContainer` text, `photo_camera` on a `primary` tile, `chevron_right` mirrored by RTL (DD-18) | Solid primary-container band yes; the chevron renders pointing left in both. Icon tile differs, see the next rows |
| Hero card shell | `bg-surface-container-lowest border border-blue-100 rounded-xl p-lg`, shadow `0 2px 8px rgba(0,0,0,.05)` | `surfaceContainerLowest`, `outlineVariant` border, radius 12, padding 16 (`AppSpacing.md`), shadow 6% | Fill, radius and shadow yes. Border differs (art `blue-100` `#DBEAFE`, code `outlineVariant`) and padding differs (art `p-lg` 24, code 16) |
| Count line | `<p class="text-body-lg font-body-lg text-on-surface">ניטור פעיל של <span class="font-bold text-primary">5 אלרגנים</span></p>` | `labelBold`, `onSurface`, one weight and colour | Text yes. Style differs: art is `body-lg` with only the number phrase bold and `primary`; code is `labelBold` throughout |
| Quick-scan icon tile | `bg-white/20 p-2 rounded-lg`, white `photo_camera` (default size) | solid `colorScheme.primary` tile, padding 16, radius 12, `onPrimary` icon 32 pt | No. Art is a translucent white tile (8 pt padding, radius 8); code is a solid `primary` tile |
| Quick-scan band shell and text | `rounded-xl p-md shadow-md`; title `text-label-bold`; sub-label `text-label-sm opacity-90` | radius 16, padding 16, no shadow; title `h3`; sub-label `bodyMd` | Padding yes. Radius (art 12, code 16), shadow (art `shadow-md`, code none), title (art `label-bold`, code `h3`) and sub-label (art `label-sm` at 90%, code `bodyMd`) differ |
| Recent-activity header | `<h3 class="text-h3 font-h3 text-on-surface">פעילות אחרונה</h3>` plus a `הכל` text button | `h3`, `onSurface`; no `הכל` button | Title yes. The `הכל` link is absent in code |
| Recent-activity card | `bg-white rounded-xl border border-outline-variant p-md shadow-sm`; 64 px thumbnail (`rounded-lg`); name + time in the text column, status pill at the trailing end | `surfaceContainerLow` fill, radius 12, no border, no shadow; 48 px thumbnail; name + brand in the text column, pill with the time under it at the trailing end | Radius, padding and thumbnail radius yes. Fill, border, shadow, thumbnail size and the placement of the timestamp (art under the name, code under the pill; art has no brand line) differ |

Why the earlier spec read the opposite: the screen's embedded Tailwind config defines no `fontSize` for `text-label-sm` / `text-h1` and no `primary-container` colour, so the screenshot renders both greeting lines at the default size (neither bold) and the band with no fill (pale `on-primary-container` text on the page background). The markup, not the rendered pixels, carries the intended hierarchy and band colour. The pre-#472 description ("שלום, דניאל" bold 20 pt, `#EBF4FF` band, `primary` status) matched neither.

What was verified as matching the art: the greeting hierarchy (small muted hello line above the h1 time-of-day line), the green "active" status row (same signal, different token) and the solid `primary-container` band fill. The rest of the screen is **not** a verified match: the element-by-element differences in the table above are open deltas.

Open deltas, all left as they are in the code (under the 2026-12-21 maintainer rule the code is kept unless the spec and the art agree against it, and the pre-#472 spec agreed with the art on none of them); tracked for a maintainer call in #591:

1. Time line: art `primary`, code `onSurface`.
2. Hello line: art `label-sm` / `tertiary`, code `bodyLg` / `onSurfaceVariant`.
3. Status row: art `secondary` `#006B5B`, code `safeText`.
4. Count line: art `body-lg`, only "N אלרגנים" bold and `primary`; code `labelBold` throughout.
5. Hero card: art `border-blue-100` and `p-lg` (24); code `outlineVariant` and 16.
6. Quick-scan icon tile: art `bg-white/20`; code solid `primary`.
7. Quick-scan band shell and text: art radius 12, `shadow-md`, title `label-bold`, sub-label `label-sm`; code radius 16, no shadow, `h3` / `bodyMd`.
8. Recent-activity cards: art white with an `outline-variant` border, shadow, 64 px thumbnail, time under the name; code `surfaceContainerLow`, no border, 48 px thumbnail, time under the pill. The art's `הכל` link is not in code.

The recent-activity rows in §2 below (40 pt thumbnail, `#1F2937` / `#9CA3AF` text) were written from the screenshot and were not re-checked against the markup; they are also unverified.

### Hero card
- Full-width card: `colorScheme.surfaceContainerLowest` (white), radius 12, 1 pt `colorScheme.outlineVariant` border, shadow `colorScheme.shadow` @ 6% / blur 8 / offset (0,2), padding 16 (`AppSpacing.md`).
- Contents, top to bottom:
  - **Profile status row:** `verified_user` icon + "הפרופיל שלך פעיל" — `AppTypography.h3`, `context.colors.safeText` (green "active" signal; the art uses `secondary` `#006B5B`, see Art check).
  - **Allergen count label:** "ניטור פעיל של {N} אלרגנים" — `AppTypography.labelBold`, `colorScheme.onSurface`. Singular: "ניטור פעיל של אלרגן אחד". N = the chips rendered (catalog-resolved selected allergens). Hidden when nothing is selected; "לא נבחרו אלרגנים" is shown instead.
  - **Allergen chip `Wrap`** (RTL), e.g. בוטנים, חלב, ביצים, אגוזים, שומשום. See [_components-glossary.md#allergen-chip](_components-glossary.md#allergen-chip).
  - **Catalog states (#692):** the chips come from the allergen catalog, which `AppShell` keeps on the device (SharedPreferences `allergen_catalog`, the last list that loaded) and refreshes in the background on every start; a failed or empty refresh keeps the stored list. When allergens are selected but none resolves: while the load is in flight a chip skeleton (`HomeScreen.catalogLoadingKey`) replaces the count label and chips; otherwise `cloud_off` (20, `onSurfaceVariant`) + "לא ניתן לטעון את רשימת האלרגנים" (`AppTypography.labelBold`, `onSurface`), "האלרגנים שבחרת שמורים במכשיר ויוצגו כאן כשהחיבור יחזור." (`AppTypography.bodyMd`, `onSurfaceVariant`) and a `TextButton.icon` (`refresh`) "נסה שוב" that reloads the list. When the list did load but none of the selected allergens is in it (removed server-side), the same layout with `info_outline`, "האלרגנים שבחרת אינם זמינים עוד" and "אפשר לבחור אותם מחדש ב"נהל אלרגיות"." and no "נסה שוב" (`HomeScreen.selectionNotInCatalogKey`), since a retry cannot change it. The status row stays. "לא נבחרו אלרגנים" only when nothing is selected. No Stitch art for these states.
- Loading: the shimmer skeleton renders inside the same card (no layout jump); the greeting stays visible.

### Quick-scan CTA band
- Horizontal band below the hero card, 16 pt top margin.
- Background: `colorScheme.primaryContainer` (solid Medical Blue; the art markup is `bg-primary-container text-on-primary-container`, see Art check). The earlier `#EBF4FF` value is dropped (#472).
- Border-radius 16 pt, padding 16 pt.
- **Right (RTL leading):** tile in `colorScheme.primary` holding `photo_camera` (`colorScheme.onPrimary`, 32 pt).
- **Center:** "סריקה מהירה" (`AppTypography.h3`) and the sub-label "בדוק מוצר חדש עכשיו" (`AppTypography.bodyMd`), both `colorScheme.onPrimaryContainer`.
- **Left (RTL trailing):** forward chevron `Icons.chevron_right` (`onPrimaryContainer`, 20 pt). Per DD-18 it mirrors under RTL and points left = forward.
- Tappable; entire band is the touch target; no visible border.

### "פעילות אחרונה" (Recent Activity) section
- Section header: "פעילות אחרונה" — Public Sans SemiBold 16 pt, `#1F2937`. Right-aligned. ~16 pt top margin, ~16 pt horizontal margin.
- Scrollable vertical list of **ProductCards** (not horizontally scrolled), each with ~8 pt vertical gap.
- Three example entries visible:
  1. יוגורט יווני טבעי — status **בטוח** (Safe, green)
  2. חטיף אנרגיה אגוזים — status **להימנע** (Avoid, red)
  3. דגני בוקר קוואקר — status **זהירות** (Caution, orange)
- Each card: white background, border-radius 12 pt, horizontal padding 12 pt, vertical padding 12 pt, subtle shadow.
  - **RTL layout within card:** status pill on the right → product thumbnail (40×40 pt, border-radius 8 pt) on the left, product name + timestamp centre-left.
  - Product name: Inter SemiBold 14 pt, `#1F2937`.
  - Timestamp: Inter Regular 12 pt, `#9CA3AF` — e.g. "לפני שעה", "אתמול", "לפני יומיים".
  - Status pill: see [_components-glossary.md#status-pill](_components-glossary.md#status-pill).

### Utility cards row — dropped from MVP (see §7.3)

The Stitch design rendered two utility cards ("טיפים לעזרה ראשונה" and
"מסעדות בטוחות בסביבה") below the recent-activity section. These are dropped
from MVP per §7.3 — no backing routes or data sources. The Recent Activity
section is therefore the last block above the bottom nav.

### Bottom navigation bar
- 4 tabs (canonical per DD-2/DD-4). See [_components-glossary.md#bottom-nav](_components-glossary.md#bottom-nav).
- Active tab: בית (Home) — tab 0. Pill indicator per DD-6.

## 3. Component inventory

| Element | Design-system token | Font | Icon name | Exact Hebrew copy | Notes |
|---|---|---|---|---|---|
| App bar | see glossary | — | `menu`, avatar | "בטוח לאכול" | see _components-glossary.md#app-bar |
| Hello line | `colorScheme.onSurfaceVariant` | `AppTypography.bodyLg` | — | "שלום, דניאל" | From `UserProfile.displayName`; fallback name "משתמש" ("שלום, משתמש"). Above the hero card |
| Time greeting | `colorScheme.onSurface` | `AppTypography.h1` | — | "בוקר טוב!" | Time-of-day conditional (§7.2) |
| Hero card | `colorScheme.surfaceContainerLowest` bg, `outlineVariant` border | — | — | — | Radius 12, soft shadow; holds status row, count label, chips |
| Profile status | `context.colors.safeText` | `AppTypography.h3` | `verified_user` | "הפרופיל שלך פעיל" | Inside the hero card |
| Allergen count label | `colorScheme.onSurface` | `AppTypography.labelBold` | — | "ניטור פעיל של 5 אלרגנים" / "ניטור פעיל של אלרגן אחד" | N = chips rendered (catalog-resolved selected allergens); hidden when none selected |
| Allergen chips | see glossary | — | — | בוטנים, חלב, ביצים, אגוזים, שומשום | see _components-glossary.md#allergen-chip |
| Quick-scan band | `colorScheme.primaryContainer` bg | `AppTypography.h3` / `bodyMd` | `photo_camera`, `chevron_right` (DD-18) | "סריקה מהירה" / "בדוק מוצר חדש עכשיו" | Navigates to SearchScanScreen |
| Section header | `#1F2937` | Public Sans SemiBold 16 pt | — | "פעילות אחרונה" | — |
| Product card — name | `#1F2937` | Inter SemiBold 14 pt | — | e.g. "יוגורט יווני טבעי" | — |
| Product card — timestamp | `#9CA3AF` | Inter Regular 12 pt | — | "לפני שעה" / "אתמול" / "לפני יומיים" | — |
| Status pill | see glossary | — | `check_circle` / `warning` / `info` | "בטוח" / "להימנע" / "זהירות" | see _components-glossary.md#status-pill |
| Bottom nav | see glossary | — | home, scanner, groups, favorite | בית / סריקה / קהילה / מועדפים | see _components-glossary.md#bottom-nav |

## 4. Sub-components / element design

### Hero card
- The greeting is not part of the card (it sits above it, §2).
- Container: `BoxDecoration(color: colorScheme.surfaceContainerLowest, borderRadius: BorderRadius.circular(12), border: Border.all(color: colorScheme.outlineVariant), boxShadow: [BoxShadow(color: colorScheme.shadow.withValues(alpha: 0.06), blurRadius: 8, offset: Offset(0, 2))])`.
- Padding: `EdgeInsets.all(AppSpacing.md)` (16).
- Profile status row: `Row` (RTL), `AppSpacing.sm` gap between icon and text.
- Count label, then `AppSpacing.sm`, then the allergen chip `Wrap`, chips spaced `AppSpacing.sm` apart, in catalog order.
- Implemented as the private `_HeroCard` shell in `home_screen.dart`, shared by the loaded content and the loading skeleton.

### Quick-scan CTA band
- `InkWell`-wrapped `Container`, `BorderRadius.circular(16)`, background `colorScheme.primaryContainer`.
- Internal layout: `Row` with `MainAxisAlignment.spaceBetween`, icon on right, text column in center, chevron on left.
- Entire band margin: `EdgeInsets.symmetric(horizontal: 16, vertical: 8)`.

### Product activity card
- `Card(elevation: 0)` with custom `BoxDecoration` shadow.
- Internal `Row`: status pill widget (right/leading in RTL) → `Expanded` text column → thumbnail `ClipRRect` (left/trailing in RTL).
- Name truncates at 1 line (`overflow: TextOverflow.ellipsis`).
- Thumbnail: 40×40 pt, `border-radius: 8 pt`, `BoxFit.cover`. Placeholder: grey `#E5E7EB`.

## 5. States & interactions

| State | Trigger | Visual change |
|---|---|---|
| Default (loaded) | Profile exists, activity fetched | Full layout as described |
| Loading | App startup, data fetch in progress | Shimmer skeletons replace the hero card content (inside the same card) and the activity list; the greeting stays visible |
| Empty activity | No scans yet | "פעילות אחרונה" section shows empty-state illustration + "טרם סרקת מוצרים" label |
| Catalog loading | Allergens selected, no list stored yet, load in flight | Chip skeleton under the status row in the hero card |
| Catalog unavailable | Allergens selected, no list stored, load failed | "לא ניתן לטעון את רשימת האלרגנים" + "נסה שוב" in the hero card; a later load replaces it without a restart |
| Selection not in catalog | Allergens selected, list loaded, none of them in it (removed server-side) | "האלרגנים שבחרת אינם זמינים עוד" + "אפשר לבחור אותם מחדש ב"נהל אלרגיות"." in the hero card; no "נסה שוב" |
| Tap quick-scan band | User taps the band | Navigates to `SearchScanScreen` (tab 1 or pushed route) |
| Tap product card | User taps any activity card | Navigates to `ProductDetails` for that product |
| Bottom nav tap | User taps non-home tab | `MainContainer` switches `IndexedStack` index |

## 6. Data & controller contract

**Inputs from `AppShell`:**
- `UserProfile profile` — provides `name`, `selectedAllergenIds`.
- `List<Allergen> allergenCatalog` — maps IDs to display names (Hebrew).
- `List<ScannedProduct> recentActivity` — last N scanned products, ordered newest-first.
- `AllergenCatalogStatus catalogStatus` — from `AllergenCatalog` (#692): `loading` / `ready` / `unavailable`.
- `VoidCallback? onRetryCatalog` — reloads the catalog (#692).

**Computed locally:**
- Active allergen count: number of catalog-resolved selected allergens (the chips shown).
- Allergen chip labels: resolved from `allergenCatalog` by ID.
- Product status per card: `ProductCard.status` (contains/mayContain intersection with `selectedAllergenIds`).
- Time-of-day greeting: "בוקר טוב!" / "צהריים טובים!" / "ערב טוב!" via `HomeGreeting.timeOfDay` (`app/lib/utils/home_greeting.dart`), fed by the injected `AppServices` clock.

**Callbacks:**
- `onScanTap` → navigates to SearchScanScreen.
- `onProductTap(Product)` → navigates to ProductDetails.

**Services called:** None directly — data arrives via constructor params from `AppShell`. `RecentActivity` may be read from `SearchCache` (SharedPreferences).

## 7. Open questions / design-vs-app deltas

1. **Named greeting — resolved.** Add a `displayName` field to `UserProfile` (persisted via SharedPreferences key `display_name`). Greeting renders `"שלום, ${profile.displayName}"`, built by `HomeGreeting.hello`; fallback to `"שלום, משתמש"` if `displayName` is null/blank (consistent with the drawer header and Settings; corrected by #472). Name capture: onboarding step 2 (notifications/permissions screen) collects it, and Settings → "ערוך פרופיל" can edit it.
2. **Time-of-day greeting — resolved.** Derived locally from the injected clock's hour via `HomeGreeting.timeOfDay`: 05–11 → "בוקר טוב!", 12–16 → "צהריים טובים!", 17–04 → "ערב טוב!" (the evening band wraps past midnight). These are the bands of the original resolved decision; #472 at first moved 00–04 to "בוקר טוב!" (the pre-#472 code did that) and then restored the 5-hour boundary after review. Pinned by `home_greeting_test.dart` (band edges 0, 4, 5, 11, 12, 16, 17, 23, plus every hour 0–23) and, through the `AppServices` clock seam, by `clock_driven_ui_test.dart` (hours 2, 8 and 20, #430). The art shows only "בוקר טוב!" and does not define the bands.
3. **Utility cards ("טיפים לעזרה ראשונה" / "מסעדות בטוחות") — dropped from MVP.** No corresponding routes or data sources exist; treated as design aspirations beyond MVP. Remove these cards from the implementation — the Recent Activity section becomes the last block above the bottom nav.
4. **Bottom nav tab set — resolved per DD-2 + DD-4.** Canonical 4-tab nav is בית / סריקה / קהילה / מועדפים. Visual confirms 4 tabs; the HTML extraction's "5 tabs" hint was an extraction artifact. The app's current "Settings" tab is a delta to realign to "מועדפים" — Settings reached via drawer (DD-11).
5. **Quick-scan band replaces the FAB — resolved.** Implement the band as specced in §2 ("Quick-scan CTA band") and remove the Home FAB. Tapping the band navigates to `SearchScanScreen` (same target as the FAB had).
6. **Profile avatar source — resolved.** MVP: local avatar only (image picker → SharedPreferences base64 under key `avatar_data`). If `avatar_data` is null, fall back to the **initials** of `displayName` (e.g., "ד" for "דניאל") on a `#EBF4FF` circle with `#00478D` text, Inter SemiBold 18 pt.

### Implementation deltas — verification pass 2026-05-24 <!-- DIVERGED -->

Spec-parity check of `app/lib/screens/home_screen.dart`.
**Result: aligned for HD1-HD7 (#472, 2026-12-22); HD8 not re-checked.**
App-bar + bottom-nav are provided by `MainContainer` (this widget is a tab body).

| # | Spec requirement | Current code |
|---|---|---|
| HD1 | Greeting "שלום, {displayName}" + time line; fallback "שלום!" (§7.1) | ✅ FIXED 2026-12-22 (#472) — "שלום, {name}" + time-of-day headline; fallback name "משתמש" (doc corrected) |
| HD2 | White hero greeting card (radius 12, shadow) wrapping greeting + profile-status + allergen summary | ✅ FIXED 2026-12-22 (#472) — white hero card; greeting stays above it per the art (doc corrected) |
| HD3 | Profile-status row inside the white hero card | ✅ FIXED 2026-12-22 (#472) — status row inside the hero card, safeText green kept (doc corrected) |
| HD4 | Allergen count label "ניטור פעיל של {N} אלרגנים" above the chip row | ✅ FIXED 2026-12-22 (#472) — "ניטור פעיל של {N} אלרגנים" above the chips |
| HD5 | Quick-scan band: bg `#EBF4FF`, `photo_camera` icon, `chevron_left` trailing | ✅ FIXED 2026-12-22 (#472) — photo_camera + forward chevron (chevron_right, DD-18); solid primaryContainer band kept per the art, #EBF4FF dropped (doc corrected) |
| HD6 | Recent activity from `recentActivity` (AppShell); product-row 40 pt thumb + status-pill + timestamp | ✅ **FIXED 2026-06-09** — `MainContainer` passes `recentActivity: const []`; empty state "טרם סרקת מוצרים" shown per spec §5. Real data pending ScanHistory wiring (ROADMAP #5) |
| HD7 | (none — utility cards dropped per §7.3; Recent Activity is the last block) | ✅ **FIXED 2026-06-09** — `_buildBentoGrid()` removed; Recent Activity is now the last block |
| HD8 | Allergen chips = glossary `allergen-chip` Variant A (display) | `AllergenChip(isSelected: true)` — verify it renders Variant A styling separately |

**Remaining:** HD8 (chip variant) only.
