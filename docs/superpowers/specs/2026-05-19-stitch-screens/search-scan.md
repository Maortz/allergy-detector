# חיפוש וסריקה / Search & Scan
Stitch screen: projects/16588854804615693446/screens/b075f5753b7948a9bb115786f1b922ed
Maps to: app/lib/screens/search_scan_screen.dart

## 1. Purpose & context

The Search & Scan screen is the primary product-identification surface of the app. It serves two complementary entry points to a safety verdict:

1. **Barcode scan** — a full-screen-height camera viewfinder lets the user point at a barcode; detection is automatic (no shutter button). A blue corner-frame overlay and the instruction text "יש ליישר את הברקוד בתוך המסגרת" guide alignment.
2. **Text search** — a search bar at the top of the screen allows typing a product name or brand; this overlays the `ActiveSearchScreen` (not designed in this Stitch screen — covered by a separate spec).

Below the viewfinder the screen surfaces two utility areas:
- **"נסרק לאחרונה"** (Recently Scanned) — a single-row entry linking to the last scanned product.
- **Two info/tip cards** — "טיפ בטיחות" (Safety Tip) and "סריקה מהירה" (Quick Scan), giving contextual guidance.

This screen is tab 1 in `MainContainer`'s `IndexedStack`. It is also reachable via the FAB on the Home Dashboard. The bottom-nav "סריקה" tab is the active tab while this screen is in focus.

---

## 2. Visual layout breakdown

Canvas: 780 × 1768 px @2× (390 pt wide logical). Background: `#F8F9FA` (off-white, token TBD — near `AppColors.surface`).

### App bar (top)
- Height: ~56 pt. White background, `elevation: 0`.
- **Right side (RTL leading):** App logo text "בטוח לאכול" — Inter Medium ~16 pt, `#00478D` (AppColors.primary).
- **Left side (RTL trailing):** hamburger icon (`menu`, Material), `#374151`, 24 pt; circular avatar, ~36 pt diameter.
- See [_components-glossary.md#app-bar](_components-glossary.md#app-bar).

### Search bar (below app bar)
- Full-width input field with ~16 pt horizontal margin and ~8 pt top margin.
- Height: ~44 pt, border-radius ~12 pt.
- Background: `#FFFFFF`, border: 1 pt solid `#E5E7EB` (token TBD — near `AppColors.outline`).
- Leading icon (RTL right side): `search`, ~20 pt, `#9CA3AF`.
- Placeholder text: "חפש מוצר, מותג או ברקוד" (#701; ingredients are not searched) — Inter Regular 14 pt, `#9CA3AF`.
- Tapping the field navigates to / overlays `ActiveSearchScreen`.

### Camera viewfinder (main body, below search bar)
- Width: full bleed (no horizontal margin), height: ~320 pt.
- Background: dark photo/camera feed — the screenshot shows a grocery-shelf image (dark-toned) acting as the live camera preview placeholder.
- **Scan-frame overlay:** blue rounded-corner bracket frame centred in the viewfinder. Corners are `#1A8CF8` (light blue, token TBD). The frame appears animated in the live app via `_laserController` (a horizontal laser line sweeping top→bottom, see operational note in CLAUDE.md).
- **Instruction label** — centred overlay pill inside the viewfinder, near the bottom of the frame:
  - Background: semi-transparent dark `rgba(0,0,0,0.55)` (token TBD).
  - Text: "יש ליישר את הברקוד בתוך המסגרת" — Inter Regular ~13 pt, `#FFFFFF`.
  - Padding: ~`EdgeInsets.symmetric(horizontal: 12, vertical: 6)`, border-radius ~20 pt.
- **Viewfinder action buttons** — two circular icon buttons, centred horizontally, positioned below the instruction label, still inside the viewfinder area:
  - Left button: `photo_library` icon, `#FFFFFF`, 24 pt — opens device photo gallery to scan from image.
  - Right button: `flash_on` icon, `#FFFFFF`, 24 pt — toggles camera torch/flash.
  - Button background: semi-transparent circle `rgba(255,255,255,0.20)`, diameter ~40 pt.
  - Gap between buttons: ~16 pt.

### "נסרק לאחרונה" row (recently scanned, below viewfinder)
- Full-width row, background `#FFFFFF`, ~12 pt vertical padding, ~16 pt horizontal padding, 1 pt bottom divider `#E5E7EB`.
- **Right (RTL):** `history` icon, ~20 pt, `#00478D` (AppColors.primary).
- **Centre-right:** Two-line text block:
  - Line 1: "נסרק לאחרונה" — Inter SemiBold 13 pt, `#374151` (section label).
  - Line 2: "יוגורט יווני, 500 גרם" — Inter Regular 13 pt, `#6B7280` (last product name).
- **Left (RTL trailing):** `chevron_left` icon, ~18 pt, `#9CA3AF` (tappable — navigates to that product's detail screen).
- Entire row is tappable.

### Info / tip cards row (below recently-scanned row)
- Two equal-width cards side-by-side, ~8 pt gap, ~16 pt horizontal margin, ~12 pt top margin.
- Each card: `#FFFFFF` background, border-radius 12 pt, ~12 pt internal padding, subtle drop-shadow (0 2 8 `rgba(0,0,0,0.06)`), height ~96 pt.

**Card A — "טיפ בטיחות" (Safety Tip)**
- **Top-right icon:** `info`, ~20 pt, `#00478D` (AppColors.primary).
- **Heading:** "טיפ בטיחות" — Inter SemiBold 13 pt, `#1F2937`.
- **Body text:** "תמיד כדאי לבדוק את רשימת הרכיבים המלאה" — Inter Regular 12 pt, `#6B7280`. Text wraps to 2 lines within the card width.

**Card B — "סריקה מהירה" (Quick Scan)**
- **Top-right icon:** `barcode_reader` (or `qr_code_scanner`), ~20 pt, `#00478D` (AppColors.primary). Exact icon name TBD from HTML — visually resembles a stylised barcode/scanner glyph.
- **Heading:** "סריקה מהירה" — Inter SemiBold 13 pt, `#1F2937`.
- **Body text:** "החזק את הטלפון במרחק 15 ס״מ" — Inter Regular 12 pt, `#6B7280`.

### Bottom navigation bar
- "סריקה" tab (index 1) is the **active** tab on this screen.
- See [_components-glossary.md#bottom-nav](_components-glossary.md#bottom-nav).
- Tabs visible (RTL right → left): "בית" | "סריקה" (active) | "קהילה" | "מועדפים".

### Scroll behaviour
- The viewfinder is fixed / non-scrolling in practice (it fills the interactive camera area).
- The "נסרק לאחרונה" row and info cards below it scroll within a `SingleChildScrollView` or equivalent if the device height is short. On typical devices (390 pt × 844 pt logical) all content fits without scrolling.
- No FAB is present on this screen (FAB lives on Home Dashboard only).

---

## 3. Component inventory

| Element | Design-system token | Font | Icon name | Exact Hebrew copy | Notes |
|---|---|---|---|---|---|
| App bar | `AppColors.surface` / white bg | Inter Medium 16 pt | `menu`, `account_circle` | "בטוח לאכול" | see _components-glossary.md#app-bar |
| Search bar | `AppColors.outline` border (TBD) | Inter Regular 14 pt | `search` | "חפש מוצר, מותג או ברקוד" (placeholder, #701; ingredients are not searched) | Tap → ActiveSearchScreen overlay |
| Scan-frame corners | `#1A8CF8` (token TBD) | — | — | — | Animated laser line via `_laserController` |
| Instruction label | `rgba(0,0,0,0.55)` bg (token TBD) | Inter Regular 13 pt | — | "יש ליישר את הברקוד בתוך המסגרת" | Semi-transparent pill overlay |
| Flash button | `rgba(255,255,255,0.20)` bg | — | `flash_on` | — | Toggles `ScannerService` torch |
| Gallery button | `rgba(255,255,255,0.20)` bg | — | `photo_library` | — | Opens image picker |
| Recently-scanned row — label | `#374151` (token TBD) | Inter SemiBold 13 pt | `history` (`#00478D`) | "נסרק לאחרונה" | Tappable row |
| Recently-scanned row — value | `#6B7280` (token TBD) | Inter Regular 13 pt | `chevron_left` | "יוגורט יווני, 500 גרם" | Example last product |
| Safety Tip card — heading | `#1F2937` (`AppColors.onSurface` TBD) | Inter SemiBold 13 pt | `info` (`#00478D`) | "טיפ בטיחות" | White card, radius 12 pt |
| Safety Tip card — body | `#6B7280` (token TBD) | Inter Regular 12 pt | — | "תמיד כדאי לבדוק את רשימת הרכיבים המלאה" | 2-line wrap |
| Quick Scan card — heading | `#1F2937` (`AppColors.onSurface` TBD) | Inter SemiBold 13 pt | `barcode_reader` / `qr_code_scanner` (`#00478D`) | "סריקה מהירה" | Icon name TBD |
| Quick Scan card — body | `#6B7280` (token TBD) | Inter Regular 12 pt | — | "החזק את הטלפון במרחק 15 ס״מ" | ס״מ = cm (geresh) |
| Bottom nav | see glossary | Inter 11 pt | `home`, `qr_code_scanner`, `groups`, `favorite` | "בית" / "סריקה" / "קהילה" / "מועדפים" | "סריקה" active |

---

## 4. Sub-components / element design

### 4.1 Camera viewfinder widget
The viewfinder is the dominant element of the screen, occupying approximately 320 pt of height. It is implemented via `ScannerService` (wrapping `mobile_scanner`) which provides a platform-aware widget. On web it renders a disabled/placeholder state; on Android/iOS it renders the live camera feed.

- The outer container is full-bleed (no horizontal padding, no border-radius on the left/right).
- The scan-frame is a four-corner bracket overlay drawn via `CustomPaint` or a stack of positioned containers. Corners: `#1A8CF8`, stroke width ~3 pt, corner length ~24 pt, border-radius on each corner ~4 pt.
- The laser animation: a 2 pt tall horizontal bar, gradient `#1A8CF8` → transparent → `#1A8CF8`, animates top→bottom within the frame using `_laserController` (repeating with `reverse: true`). **Do not `pumpAndSettle` in tests — this animation never completes.**
- The instruction pill sits inside the viewfinder, centred horizontally, ~16 pt above the bottom edge of the viewfinder area.
- The two icon buttons (`photo_library`, `flash_on`) are stacked below the instruction pill, still within the camera area. They appear on a single row, centred horizontally, separated by ~16 pt.
- **Camera only while visible (#681).** The camera runs only while the Scan tab is the selected tab and no other screen covers it (product details, search, the not-found sheet, the add-product wizard). The scanner is created the first time the Scan tab is shown, so the system camera-permission dialog appears then, never on Home. Leaving the tab, or a screen pushed over it, stops the camera (`ScannerService.setVisible(false)`); coming back starts it again. Returning from the background on another tab leaves it off. A barcode seen while the tab is hidden is ignored. A denied camera is not restarted on a later visit; the denied card's retry button does that. The Add Product hand-over (#420) is unchanged: while the wizard owns the camera, showing the Scan tab only arms the restart that `CameraSessionCoordinator` performs when the wizard closes.

### 4.2 Search bar
A single-row `TextField` or `GestureDetector`-wrapped `Container`. The field itself may be read-only (acting as a tap target that navigates to `ActiveSearchScreen`) rather than a fully editable field at this view level — consistent with the pattern in `SearchScanScreen` where the active search is a separate overlay route.

### 4.3 Recently-scanned row
A `ListTile`-style row reading from `SearchCache` (last scanned product). If no product has been scanned yet, this row should be hidden or show a "אין מוצרים שנסרקו עדיין" empty-state label (not visible in this design — assume row is conditionally rendered).

- The `history` icon and product label are right-aligned in RTL.
- The `chevron_left` is left-aligned trailing in RTL — in a left-to-right physical position, pointing visually toward the navigation direction.

### 4.4 Info cards
Two side-by-side cards built with `Row` + two `Expanded` children (or fixed `(screenWidth - 48) / 2` width each). These are **static / non-tappable** info-only tiles as designed — no navigation action observed. If the app makes them tappable, that is a delta (see §7).

- Internal layout: `Column` with `CrossAxisAlignment.start`, icon top-right (in RTL — actually top-leading = top-right), heading, body text.
- No divider or bottom CTA within the cards.

---

## 5. States & interactions

| State | Trigger | Visual change |
|---|---|---|
| **Default / camera active** | The Scan tab is shown (selected and not covered) | Viewfinder shows live camera feed; laser animates; recently-scanned row visible if cache non-empty |
| **Camera permission denied** | OS denies camera access | `ScannerService` renders a permission-error widget (platform-defined); viewfinder placeholder shown. The card also says "אפשר גם להקליד את מספר הברקוד בשדה החיפוש." (#701) |
| **Scan tab hidden** | Another tab selected, or a screen pushed over the Scan tab | Camera stopped; barcodes ignored; it restarts when the Scan tab is visible again (#681, §4.1) |
| **Web / unsupported platform** | Running on web | `ScannerService` web-safe fallback — viewfinder shows static placeholder image (no live feed) |
| **Barcode detected** | `mobile_scanner` fires `BarcodeCapture` | App navigates to product-detail screen (or shows a result card); scanner is paused |
| **Barcode not found** | A completed lookup (camera, web manual entry, gallery image) finds no product | Not-found bottom sheet, see §7.9; scanning pauses until it closes, and while the add-product flow it opens is on screen |
| **Lookup failed** | Network or server error, or no answer within 5 s, and no saved entry younger than 30 min | SnackBar "שגיאה בחיפוש מוצר"; never the not-found sheet (§7.9) |
| **Offline, saved entry** | Network or server error, or no answer within 5 s, and the barcode was saved in the last 30 min | Product details from the saved entry, plus the SnackBar "מצב לא מקוון - מוצג מידע שמור שייתכן שאינו עדכני" (§7.10) |
| **Flash toggled on** | Tap `flash_on` button | Icon changes to `flash_off`; `ScannerService.toggleTorch()` called |
| **Search bar tapped** | Tap anywhere on search field | `ActiveSearchScreen` overlay slides in from top (or pushes as a route); viewfinder pauses |
| **Recently-scanned row tapped** | Tap the row | Navigate to the product-detail screen for the last cached product |
| **No recent scan** | Cache empty on first launch | Recently-scanned row hidden (conditional render); info cards shift up |

---

## 6. Data & controller contract

### SearchScanScreen (stateful)

**AnimationController**
```dart
late AnimationController _laserController;
// initState:
_laserController = AnimationController(
  vsync: this,
  duration: const Duration(seconds: 2),
)..repeat(reverse: true);
// dispose: _laserController.dispose();
```
This controller drives the laser sweep animation. Never call `pumpAndSettle` in tests for this screen.

**ScannerService** (`app/lib/services/`)
- Instantiated inline in the screen (not a singleton).
- Receives a `SupabaseClient` if product lookups are triggered from the scan result.
- Exposes: `startScanning()`, `stopScanning()`, `toggleTorch()`, `scanFromGallery()`.
- On barcode detected → calls `ProductService.searchProducts(barcode: code)` → navigates to product detail.

**SearchCache** (`app/lib/services/`)
- Provides `lastScannedProduct` (nullable `Product`) for the recently-scanned row.
- TTL 30 min, SharedPreferences-backed. Barcode entries are only an offline fallback: every scan asks the server first (§7.10).

**Search bar**
- Does **not** own a `TextEditingController` at this level.
- Tap gesture → `Navigator.push` or overlay to `ActiveSearchScreen`, which owns its own `TextEditingController` and calls `ProductService.searchProducts(query: text)`.

**UserProfile** (from AppShell)
- Passed down for allergen comparison; used by any `ProductCard` rendered within this screen's scope.
- Not directly read in the viewfinder widget — only consumed when a scan result is displayed.

---

## 7. Open questions / design-vs-app deltas

### 7.1 App-bar variant — title vs. brand logo
The design shows the brand logo text "בטוח לאכול" (same as Home Dashboard), not a screen-specific "חיפוש וסריקה" title. The app's current implementation may render a different title. **Follow the Stitch design: use the brand-bar variant of app-bar (logo + menu + avatar).**

### 7.2 Bottom-nav tab 4 label — resolved per DD-2
Resolved per _design-decisions.md#dd-2. Canonical bottom-nav tab 4 = "מועדפים".
App must be realigned (replace current "הגדרות" tab with "מועדפים"; Settings
reached via drawer per DD-11).

### 7.3 Info-card tappability — resolved (tappable)
Both info cards ("טיפ בטיחות" + "סריקה מהירה") are tappable. Since #470,
"טיפ בטיחות" pushes `HelpTipsScreen` and "סריקה מהירה" pushes
`ScanInstructionsScreen` (both built in #186). No "בקרוב" toast.

### 7.4 Recently-scanned empty state — resolved (superseded 2026-05-25 by #23)
**Current:** when `SearchCache.lastScannedProduct == null`, render a `StateView`
labelled "אין סריקות אחרונות" + "מוצרים שתסרוק יופיעו כאן." (`history` icon).
The section is **not** hidden — the empty-state is drawn per Stitch
`bc36d27a550c4c799e77debf1c80e5d9` and issue #23's AC.

> Superseded the earlier "hide the row entirely; info cards shift up" decision,
> which conflicted with the drawn Tier-2 empty-state art.

### 7.5 Quick-scan card icon — resolved
Use `qr_code_scanner` (Material canon). The HTML extraction's `barcode_reader`
is an artifact.

### 7.6 Search bar — resolved (passive)
The search field on this screen is **passive** — a tap-target with no
`TextEditingController` at this level. Tap → `Navigator.push` overlay to
`ActiveSearchScreen` which owns the controller and live query state.

### 7.7 App-bar avatar — resolved
The brand-bar variant (logo + menu + avatar) is the canonical app-bar across
all four main tabs (Home, Scan, Community, Favorites). Avatar shows the user's
initials (per `home-dashboard §7.6`) or photo if uploaded.

### 7.8 Implementation deltas — verification pass 2026-05-24 <!-- DIVERGED -->

Spec-parity check of `app/lib/screens/search_scan_screen.dart`.
**Result: diverged.** Verified = ⚠. No code change this pass (documented only).
App-bar + bottom-nav are provided by `MainContainer` (this widget is a tab body),
so those are out of scope here.

| # | Spec requirement | Current code |
|---|---|---|
| SS1 | Scan-frame corners `#1A8CF8` (blue) | ✅ **FIXED** — corners use `context.colors.scanFrame` (`#1A8CF8` light / `#3B9EFF` dark); confirmed in code + goldens 2026-12-21 (#470) |
| SS2 | Laser line blue `#1A8CF8` gradient | ✅ **FIXED** — laser bar + glow use `context.colors.scanFrame`; confirmed 2026-12-21 (#470) |
| SS3 | Instruction pill "יש ליישר את הברקוד בתוך המסגרת" on `rgba(0,0,0,0.55)` | ✅ **FIXED 2026-12-21 (#470)** — pill (`viewfinderScrim`, `bodyXs` in `onViewfinder`, 12×6 padding, radius 20) near the viewfinder bottom, over the live feed and the camera-off placeholder; the old "הצמד את הברקוד למצלמה" caption is gone |
| SS4 | Two in-viewfinder buttons: `photo_library` (gallery) + `flash_on` (torch) | ✅ **FIXED 2026-12-21 (#470)** — `flash_on`/`flash_off` torch button (`ScannerService.toggleTorch`, icon follows `torchState`) and `photo_library` gallery button (`ScannerService.scanFromGallery` → `analyzeImage` → same lookup as a camera scan; "לא נמצא ברקוד בתמונה" toast when the photo has no barcode, "לא ניתן לפתוח את הגלריה" toast when the picker fails, e.g. photo access denied); 40 pt `viewfinderControl` circles below the pill |
| SS5 | Full-bleed viewfinder ~320 pt, no heading above it | ✅ **FIXED 2026-12-21 (#470)** — full-bleed 320 dp viewfinder, no heading; the fixed height keeps "נסרק לאחרונה" in view on wide screens; with no camera it paints the dark `cameraSurfaceUnavailable` placeholder |
| SS6 | Recently-scanned: single row from `SearchCache.lastScannedProduct`, `history` icon, 2-line, `chevron_left`, hidden when empty (§7.4) | ✅ **FIXED** — header "נסרק לאחרונה" with the `history` icon, real `ScanHistoryService` data (#322), §7.4 empty state instead of hiding; confirmed 2026-12-21 (#470) |
| SS7 | Two info cards side-by-side: "טיפ בטיחות" + "סריקה מהירה", tappable → "בקרוב" toast (§7.3/§7.5) | ✅ **FIXED 2026-12-21 (#470)** — "טיפ בטיחות" (rotating tip) and "סריקה מהירה" ("החזק את הטלפון במרחק 15 ס״מ", `qr_code_scanner`) side by side, tappable per §7.3 |
| SS8 | Search hint "חפש מוצר או מותג..."; passive tap-target → `ActiveSearchScreen` overlay (§7.6) | ✅ **FIXED 2026-06-09** — `SearchInput` now `readOnly: true` with `onTap` pushing `SearchScreenContent`; the hint now matches (#701): "חפש מוצר, מותג או ברקוד" |

**Remaining (re-verified against code + goldens 2026-12-21, #470):** none. SS8's hint copy matches since #701. `onDetect` barcode → product lookup wired 2026-06-09 (SS spec §5 "Barcode detected" path implemented).

### 7.9 Barcode not found — add the product (#643)

When a completed lookup (camera, web manual entry or gallery image) finds no product, a modal bottom sheet (`widgets/barcode_not_found_sheet.dart`) opens over the Scan tab. Top to bottom: a `search_off` icon, the title "מוצר לא נמצא במאגר", the label "ברקוד" over the scanned barcode (LTR digits), the body "אפשר להוסיף את המוצר למאגר, והקהילה תבדוק אותו.", a filled "הוספת המוצר" (`add`) and an outlined "סריקה נוספת" (`qr_code_scanner`). Dismissing the sheet (tap outside, swipe, system back) counts as "סריקה נוספת". Scanning pauses while the sheet is open, so repeat detections of the same barcode open no second sheet. It stays paused while the add-product wizard and then its success screen cover the Scan tab: `onAddProduct` returns the wizard route's future and the scan awaits it, and any detection that arrives while another route is above the Scan tab is dropped (the wizard replaces itself with the success screen, which ends that future early).

- **"הוספת המוצר"** opens the add-product wizard through `MainContainer`'s shared add-product entry, the same one the Community tab uses (same inputs, including the brand list). The barcode is filled into the step-1 field; it is not looked up again (the scan just did), and it does not count as unsaved input until the user edits it, so leaving the untouched wizard shows no D-1 dialog.
- **Return:** leaving the wizard (✕ or system back) or finishing it lands back on the Scan tab. On the success screen the CTA reads "חזרה לסריקה" and the Scan tab is active (add-product-success.md §7.8). The camera resumes through `CameraSessionCoordinator` (#420).
- **Errors:** only a completed lookup with no product opens the sheet; `BarcodeLookup` throws on a network or server error or a timeout when no saved entry can stand in (§7.10), and a failure keeps the "שגיאה בחיפוש מוצר" SnackBar. The app never claims a product is missing when the lookup failed.
- A host that does not wire `SearchScanScreen.onAddProduct` shows only "סריקה נוספת".
- **Removed product (#713).** When the barcode belongs to a removed product (archived, and not merged into a live product), `BarcodeLookup` returns `BarcodeRemoved` (`ProductService.isRemovedBarcode`, asked only after `searchProduct` found nothing) and the same sheet opens with the title "המוצר הוסר מהמאגר", the body "אי אפשר להוסיף שוב מוצר שהוסר מהמאגר." and only "סריקה נוספת": `products.barcode` is unique and the removed row keeps it, so adding it again would fail at the last wizard step. A failed or slow removed check is a failed lookup ("שגיאה בחיפוש מוצר"); the removed check gets only what is left of the 5 s, so a scan waits at most 5 s in all (§7.10). Search results never show a removed product.
- No Stitch art and no golden exist for this state.
- **Only real product barcodes (#679).** The camera and the gallery read only EAN-13, EAN-8, UPC-A and UPC-E and use the first valid code (`ScannerService.retailBarcodeOf`); QR codes and misread numbers are ignored. A UPC-A is looked up in its 13-digit form. On web, manual entry shows "מספר הברקוד לא תקין. בדקו את הספרות ונסו שוב." under the field instead of looking the number up, and never opens this sheet. A shop's in-store code (13 digits starting with 2, 02 or 04, or 8 digits starting with 0 or 2, #700) is not looked up: this sheet opens with the in-store explanation as its body and without "הוספת המוצר".
- **Typed in the search field (#701).** A valid barcode typed in the search field is looked up the same way and, when no product has it, the search overlay offers "הוספת המוצר" with that barcode (no sheet; `active-search-results.md` §5.3).

### 7.10 Every scan asks the server (#678)

A scan (camera, web manual entry or gallery image) always asks the server first, so a correction made on the server shows at once (community verification design §4.3, rule 4). `BarcodeLookup` owns the order:

1. Ask the server, waiting at most 5 s (`BarcodeLookup.defaultTimeout`) in all, the removed check in step 3 included.
2. A product: it replaces the saved entry for the barcode and opens product details.
3. No product: the saved entry for the barcode is removed and the not-found sheet opens (§7.9); for a removed product's barcode the sheet says the product was removed and offers no "הוספת המוצר" (#713).
4. An error or no answer in time: a saved entry younger than 30 min (`SearchCache.staleThreshold`) opens product details with the SnackBar "מצב לא מקוון - מוצג מידע שמור שייתכן שאינו עדכני"; with no such entry the "שגיאה בחיפוש מוצר" SnackBar shows.

Text search follows the same order (server first, the cache only offline). Repeat detections of one barcode still cause one lookup: the scan is busy from the first detection until the details screen or the sheet closes. History and recent scans are #641. No Stitch art and no golden exist for the SnackBar.
