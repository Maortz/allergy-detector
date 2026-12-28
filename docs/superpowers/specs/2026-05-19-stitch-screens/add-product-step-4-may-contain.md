# הוספת מוצר - שלב 4 / Add Product — Step 4 (May Contain)
Stitch screen: projects/16588854804615693446/screens/723494ade01f454e96e9ae22524ca7cb
Maps to: app/lib/screens/add_product_screen.dart

## 1. Purpose & context

This is the final step (step 4 of 4) of the "Add New Product" community-contribution wizard. The user has already provided the barcode/name (step 1), brand/description (step 2), and "contains" allergens (step 3). Step 4 captures the **"may contain" / trace-level allergens** — those listed on product packaging under phrases such as "עלול להכיל" or "בסביבת עבודה שמעבדת" (may contain / produced in a facility that also processes).

This distinction is safety-critical: "contains" (step 3) drives the **Avoid** verdict; "may contain" (step 4) drives the **Caution** verdict in the allergen-status computation. The user should mark only allergens that are explicitly stated on the label as trace risks, not those already selected in step 3.

Step 4 does not send (#687). Its primary button "המשך" opens the summary (§7.10), where the user checks every allergen against the label and submits with "סיום ושליחה".

## 2. Visual layout breakdown

Canvas: 780 × 2254 px @2× (390 pt wide). Background: `#F8F9FA`.

### App bar (top)
- White background, no elevation.
- **RTL leading (right):** "הוספת מוצר - שלב 4" — Public Sans SemiBold 16 pt, `#1F2937`. (Stitch renders the per-step title here, not "הוספת מוצר חדש" — see §7.1 for delta vs canonical wizard chrome.)
- **RTL trailing (left):** `cancel` / `✕` close icon, `#374151`, 24 pt — exits the wizard entirely.
- Also visible in Stitch: a `chevron_right` / `>` icon on the far left edge, rendered as the back affordance at app-bar level. This is a Stitch-specific artifact — see §7.1.
- See [_components-glossary.md#app-bar](_components-glossary.md#app-bar).

### Progress indicator
- Below app bar, full-width, ~12 pt vertical padding, `#F8F9FA` background.
- Right-aligned text row:
  - "שלב 4 מתוך 4" — Inter Regular 12 pt, `#6B7280`.
  - "100% הושלם" — Inter SemiBold 12 pt, `#00478D`.
- Linear progress track: full-width, 4 pt height, background `#E5E7EB`, filled `#00478D` at **100%** (fully filled), border-radius 2 pt.
- See [_components-glossary.md#wizard-chrome](_components-glossary.md#wizard-chrome).

### Section heading block
- "האם יש חשש לעקבות?" — Public Sans Bold 18 pt, `#1F2937`, right-aligned, ~16 pt horizontal padding, ~16 pt top margin.
- Sub-instruction: "סמן אלרגנים המצוינים תחת 'עלול להכיל' או 'בסביבת עבודה'" — Inter Regular 13 pt, `#6B7280`, right-aligned, ~4 pt below heading.

### Allergen selection grid
Six allergen chips in a 2-column grid, rendered in 3 rows:

| Row | Right chip (RTL col 1) | Left chip (RTL col 2) |
|---|---|---|
| 1 | "חלב" (`water_drop`) — **selected** | "ביצים" (`egg`) — unselected |
| 2 | "גלוטן" (`grass`) — unselected | "אגוזים" (`nutrition`) — unselected |
| 3 | "בוטנים" (`spa`-icon variant) — **selected** | "דגים" (`set_meal`) — unselected |

Notes on this chip set vs step 3:
- The allergen set shown is a subset: only 6 items visible (חלב, ביצים, גלוטן, אגוזים, בוטנים, דגים). Step 3 showed 12–13 items across 3 sub-section groups. Step 4 does not have named sub-section headers — the grid is flat (no "חלב וביצים" / "גלוטן וקטניות" / "אגוזים וזרעים" category rows visible in the Stitch render).
- "אגוזים" (generic Nuts) appears in place of the individual nut breakdown from step 3. This may be a simplified subset for trace-allergen declaration. See §7.2.
- "דגים" (Fish, `set_meal` icon) appears in step 4 but was not visible in step 3. See §7.3.
- **Selected-chip visual**: In the Stitch screenshot, selected chips ("חלב", "בוטנים") render with a **white background, blue `#00478D` border (~1.5–2 pt), and a filled blue circle-check badge** (`check_circle`) overlaid at the top-left corner of the chip. Icon and label remain in their unselected color palette (`#6B7280` icon, `#374151` label). This is visually distinct from step 3's fully-filled blue card. See §7.4.

### Info / warning note
- Below grid, ~16 pt horizontal margin, ~12 pt top margin.
- Container background: amber/yellow tint `#FEF9C3` (caution amber, not the blue `#EBF4FF` used in step 3's info note). Border-radius 8 pt, padding 12 pt.
- `info` icon `#CA8A04` 16 pt on right.
- Title line: "שים לב" — Inter SemiBold 13 pt, `#92400E` (or nearest amber-800 token).
- Body text: Inter Regular 12 pt, `#374151`. Text (from HTML extraction): סמן "עלול להכיל" רק כשמצוין במפורש על האריזה — ודא שהמידע תואם את האריזה האמיתית.

### Navigation / submit area
> Since #687 this button lives on the summary (§7.10); step 4's primary button is "המשך" with `chevron_right`.

- Pinned to bottom above system safe area; no standard bottom-nav in the canonical wizard modal pattern.
- **Single full-width primary button** "סיום ושליחה" with `send` trailing icon (or `arrow_forward` RTL-adapted) — `#00478D` background, white text Inter SemiBold 14 pt, height 48 pt, border-radius 12 pt.
- No separate "חזרה" (Back) button is visible in the Stitch render at this position. See §7.5.
- Stitch also renders a **bottom navigation bar** with 4 tabs (בית/`home`, סריקה/`barcode_scanner`, חיפוש/`search`, פרופיל/`person`). This contradicts the wizard-modal pattern. See §7.6.

## 3. Component inventory

| Element | Design-system token | Font | Icon name | Exact Hebrew copy | Notes |
|---|---|---|---|---|---|
| App bar | see glossary | — | `cancel` (✕) | "הוספת מוצר - שלב 4" | delta vs canonical; see §7.1 |
| Progress step label | `#6B7280` | Inter Regular 12 pt | — | "שלב 4 מתוך 4" | — |
| Progress percent label | `AppColors.primary` `#00478D` | Inter SemiBold 12 pt | — | "100% הושלם" | step 3 used "הושלמו", step 4 uses "הושלם" |
| Progress bar | `#E5E7EB` bg / `#00478D` fill | — | — | — | 4 pt, border-radius 2 pt, 100% fill |
| Section title | `#1F2937` | Public Sans Bold 18 pt | — | "האם יש חשש לעקבות?" | — |
| Section sub-instruction | `#6B7280` | Inter Regular 13 pt | — | "סמן אלרגנים המצוינים תחת 'עלול להכיל' או 'בסביבת עבודה'" | — |
| Allergen chip — unselected | `#FFFFFF` bg, `#E5E7EB` border | Inter SemiBold 13 pt | per allergen | "ביצים", "גלוטן", "אגוזים", "דגים" | see _components-glossary.md#allergen-chip (Variant C) |
| Allergen chip — selected | `#FFFFFF` bg, `#00478D` border, `check_circle` badge | Inter SemiBold 13 pt | per allergen | "חלב", "בוטנים" | **differs from step 3 selected style** — see §4 and §7.4 |
| Info/warning note | `#FEF9C3` bg, `#CA8A04` icon | Inter Regular 12 pt / SemiBold 13 pt | `info` | "שים לב" + body | amber tint differs from step 3 blue note |
| Info note title | `#92400E` (token TBD) | Inter SemiBold 13 pt | — | "שים לב" | — |
| Info note body | `#374151` | Inter Regular 12 pt | — | סמן "עלול להכיל" רק כשמצוין במפורש על האריזה — ודא שהמידע תואם את האריזה האמיתית. | — |
| Submit button | `AppColors.primary` `#00478D` | Inter SemiBold 14 pt | `send` | "סיום ושליחה" | Since #687 this button lives on the summary (§7.10); step 4's primary button is "המשך" with `chevron_right`. See _components-glossary.md#primary-button; terminal wizard action |
| Bottom nav | (stale Stitch artifact) | — | home / barcode_scanner / search / person | "בית" / "סריקה" / "חיפוש" / "פרופיל" | NOT canonical — see §7.6 |

## 4. Sub-components / element design

### Progress bar
Identical spec to step 3 but fill = 100%:
- `LinearProgressIndicator(value: 1.0, backgroundColor: Color(0xFFE5E7EB), color: Color(0xFF00478D))`.
- Wrapped in `ClipRRect(borderRadius: BorderRadius.circular(2))`.
- Text row: right-aligned `Row` → "שלב 4 מתוך 4" Inter Regular 12 pt `#6B7280` + "100% הושלם" Inter SemiBold 12 pt `#00478D`.

### Allergen selection chip — step-4 selected state
The selected chip in step 4 uses a **bordered card with a checkmark overlay**, not the solid-fill style from step 3. The canonical glossary Variant C defines the solid-fill style from step 3. Step 4 introduces a visual variant:

**Unselected (same as Variant C):**
```
Container(
  width: (screenWidth - 48) / 2,
  height: 72,
  decoration: BoxDecoration(
    color: Colors.white,
    border: Border.all(color: Color(0xFFE5E7EB), width: 1.5),
    borderRadius: BorderRadius.circular(12),
  ),
  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
    Icon(allergenIcon, size: 24, color: Color(0xFF6B7280)),
    SizedBox(height: 4),
    Text(label, style: TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w600, fontSize: 13, color: Color(0xFF374151))),
  ]),
)
```

**Selected (step-4 variant — differs from Variant C):**
```
Stack(children: [
  Container(
    width: (screenWidth - 48) / 2,
    height: 72,
    decoration: BoxDecoration(
      color: Colors.white,
      border: Border.all(color: Color(0xFF00478D), width: 2.0),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
      Icon(allergenIcon, size: 24, color: Color(0xFF6B7280)),  // icon unchanged
      SizedBox(height: 4),
      Text(label, style: TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w600, fontSize: 13, color: Color(0xFF374151))),  // label unchanged
    ]),
  ),
  Positioned(
    top: 6, left: 6,  // top-start in RTL = top-left rendered corner
    child: Icon(Icons.check_circle, size: 18, color: Color(0xFF00478D)),
  ),
])
```

> Note: Whether to align the checkmark badge to top-start or top-end in RTL context needs confirmation. The screenshot shows the badge at the top-left of the card which in RTL layout is the trailing/end side. Implementation should use `Positioned` within an RTL-aware `Stack`.

### Allergen icon mapping (step-4 allergen set)
| Allergen (HE) | Allergen (EN) | Material Icon |
|---|---|---|
| חלב | Milk | `water_drop` |
| ביצים | Eggs | `egg` |
| גלוטן | Gluten | `grass` |
| אגוזים | Nuts (generic) | `nutrition` |
| בוטנים | Peanuts | `park` (canonical per DD-9; Stitch step-4 renders `spa` — Stitch artifact, §7 delta) |
| דגים | Fish | `set_meal` |

### Info/warning note (amber variant)
Visually distinct from step 3's blue info note — this uses an amber/caution palette signalling higher-stakes instruction:
```
Container(
  decoration: BoxDecoration(
    color: Color(0xFFFEF9C3),   // amber-100
    borderRadius: BorderRadius.circular(8),
  ),
  padding: EdgeInsets.all(12),
  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
    Icon(Icons.info, color: Color(0xFFCA8A04), size: 16),   // right side in RTL
    SizedBox(width: 8),
    Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
      Text('שים לב', style: TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w600, fontSize: 13, color: Color(0xFF92400E))),
      SizedBox(height: 4),
      Text('סמן "עלול להכיל" רק כשמצוין במפורש על האריזה — ודא שהמידע תואם את האריזה האמיתית.', style: TextStyle(fontFamily: 'Inter', fontSize: 12, color: Color(0xFF374151))),
    ])),
  ]),
)
```

### Submit button
> Since #687 this button lives on the summary (§7.10); step 4's primary button is "המשך" with `chevron_right`.

Terminal wizard CTA — uses the same `primary-button` component as "המשך" in prior steps but with a different label and icon:
- Label: "סיום ושליחה" — Inter SemiBold 14 pt, `#FFFFFF`.
- Icon: `send` (or `arrow_forward`), 18 pt, `#FFFFFF`, trailing (RTL: left side).
- Background: `#00478D`, border-radius 12 pt, height 48 pt, full-width (16 pt margins).
- Loading state: replaces label+icon with `CircularProgressIndicator(color: Colors.white, strokeWidth: 2)` during Supabase write.
- See [_components-glossary.md#primary-button](_components-glossary.md#primary-button).

### Navigation footer (canonical)
> Since #687 this button lives on the summary (§7.10); step 4's primary button is "המשך" with `chevron_right`.

Per [_components-glossary.md#wizard-chrome](_components-glossary.md#wizard-chrome): no bottom navigation bar in the wizard modal. The canonical footer on step 4 is:
- "חזרה" outlined button (left in RTL, border `#00478D`, text `#00478D`, transparent bg, height 48 pt, border-radius 12 pt).
- "סיום ושליחה" primary button (right in RTL, as above).
The Stitch render shows only the submit button and a non-canonical nav bar — see §7.5 and §7.6.

## 5. States & interactions

| State | Trigger | Visual change |
|---|---|---|
| No allergens selected | Default / arrival from step 3 | All chips unselected (white bg, `#E5E7EB` border, grey icon) |
| Chip selected | User taps chip | Chip border → `#00478D` 2 pt; `check_circle` `#00478D` badge appears at top corner; icon+label colors unchanged |
| Chip deselected | User taps selected chip | Border reverts to `#E5E7EB`; badge disappears |
| Multiple selected | Multiple taps | Multiple chips show blue-border + badge simultaneously |
| Continue tapped | User taps "המשך" | Opens the summary (§7.10); nothing is sent |
| Submit tapped (valid) | User taps "סיום ושליחה" | On the summary (§7.10): Button enters loading state; `ProductService.addProduct(...)` called; on success → wizard dismissed, success toast/snackbar shown, user returned to previous screen (Home or Search/Scan) |
| Submit tapped (error) | Supabase write fails | On the summary (§7.10): Loading resolves to error; inline error message or `SnackBar` shown; user can retry |
| Zero selected | Default (valid) | 'המשך' remains enabled; the summary states that nothing is marked (§7.10) |
| Back tapped | User taps "חזרה" | Navigates to step 3, preserving current step-4 selections |
| Close tapped | User taps `✕` | Confirmation dialog ("לצאת מהוספת מוצר?") then dismisses wizard, discards all wizard state |
| Scroll | Grid taller than viewport | Full page scroll; submit button/nav row remain at bottom (sticky, above system bar) |
| Saving | "סיום ושליחה" tapped, the save runs | Spinner in the button; ✕, "חזרה" and system back disabled (#554); on the summary (§7.10), a blue status line (`AddProductSaveStatus`) under the label confirmation: "מעלים את התמונות…" while the step-2 photos upload, then "שומרים את המוצר…" (#703) |
| Saving takes long | 8 s after the save started | The status line adds "זה לוקח יותר זמן מהרגיל. אפשר להפסיק לחכות, והפרטים והתמונות יישארו כאן." and the "הפסקת המתנה" button (#703) |
| Stopped waiting | User taps "הפסקת המתנה" | Wizard unlocked on the summary (§7.10) with every input, photo and the label confirmation; banner "הפסקנו לחכות לתשובה. ייתכן שהמוצר כבר נשמר: ניסיון חוזר לא ישמור אותו פעמיים, וגם לא יעדכן אותו בשינויים שתעשה עכשיו. הפרטים והתמונות נשארו כאן."; a later answer is ignored (#703) |
| Stopped waiting for photos | User taps "הפסקת המתנה" while the status line says "מעלים את התמונות…" | Same, but no save request was sent yet, so the banner says "הפסקנו לחכות להעלאת התמונות, והמוצר עוד לא נשלח. הפרטים והתמונות נשארו כאן, ואפשר לנסות שוב." (PR #741 review) |
| Stopped waiting before the save was sent | User taps "הפסקת המתנה" while "שומרים את המוצר…" shows but the brand lookup/insert is still running (`add_product_with_allergens` not sent yet) | Same, with the banner "הפסקנו לחכות לתשובה, והמוצר עוד לא נשלח. הפרטים והתמונות נשארו כאן, ואפשר לנסות שוב." A retry applies any change (PR #741 review) |
| No answer in time | `add_product_with_allergens` passes its time limit | Banner "החיבור חלש ולא התקבלה תשובה מהשרת. ייתכן שהמוצר כבר נשמר: ניסיון חוזר לא ישמור אותו פעמיים, וגם לא יעדכן אותו בשינויים שתעשה עכשיו. הפרטים והתמונות נשארו כאן."; a photo upload: the photo banner "החיבור חלש והעלאת התמונה לא הסתיימה בזמן, והמוצר עוד לא נשלח. אפשר לנסות שוב או לשלוח בלי התמונה." with "נסה שוב" / "שליחה בלי התמונה" (#703) |
| No answer before the save was sent | The brand lookup or insert passes its time limit | Banner "החיבור חלש ולא התקבלה תשובה מהשרת, והמוצר עוד לא נשלח. הפרטים והתמונות נשארו כאן, ואפשר לנסות שוב." A retry applies any change (PR #741 review) |
| Retry after a lost answer | "סיום ושליחה" again after a failed or stopped save | Same request id; if the first try was saved, the success screen opens and no second product is saved. Someone else's barcode still shows "מוצר עם הברקוד הזה כבר קיים" (#703) |

#### Saving on a weak connection (#703)

- **Time limits:** every request of the save has one: 15 s per request (brand lookup/insert, `add_product_with_allergens`, `product_photo_folder`; the session pre-flight keeps its own 15 s), and a photo upload 15 s + its size at 16 KiB/s, so a ~2 MB label photo still has about 2 minutes on a weak uplink (`SaveTimeouts`).
- **Stop waiting:** after 8 s the user can stop waiting (`AddProductSaveController`). The request is not recalled; its answer is dropped, so it never opens the success screen over what the user is doing, also after the wizard closed.
- **No second product:** the wizard makes one random request id and sends it with every attempt (`p_request_id`). The server claims it in `product_submissions` in the same transaction as the product; a later attempt with the same id returns that product. If the user changed the form between a saved-but-lost attempt and the retry, the first saved content is kept (the community check corrects it). The stopped-waiting and no-answer banners say so: a retry does not update a product that was already saved with changes made now (PR #741 review). They are shown only once `add_product_with_allergens` was sent: `ProductService.addProduct` calls `onSaveSent` right before it and throws `AddProductNoAnswerException` for its own timeout only, so a stop or a timeout during the photo upload or the brand lookup/insert says "המוצר עוד לא נשלח" instead. Applying such a change, or saying on the success screen that it was not applied, is #746.
- **Photos:** an uploaded photo keeps its path, so a retry uploads only what did not finish; a photo whose answer was lost is uploaded again (one unused object may stay in storage).

## 6. Data & controller contract

**Wizard state (accumulated across all 4 steps):**
- `String productName` — from step 1.
- `String barcode` — from step 1 (if scanned).
- `String brandName` — from step 2.
- `String productDescription` — from step 2 (optional).
- `Set<String> containsAllergenIds` — from step 3.
- `Set<String> mayContainAllergenIds` — built on this step; never overlaps step 3: marking "contains" removes the "may contain" mark (`AllergenDeclaration`, #687).

**Static data:**
- `List<Allergen> allergenCatalog` — same catalog fetched at wizard start; presented as a flat list (no sub-section categories, unlike step 3). Step 4 shows 6 allergens in Stitch; the canonical implementation should show the full catalog to be complete (see §7.2).
- Pre-filtering: allergens already marked "contains" in step 3 may optionally be hidden or disabled in step 4 to prevent double-selection (design intent not confirmed — see §7.2).

**On submission:**
From the summary (§7.10), after the label confirmation:
- `ProductService.addProduct(productName, barcode, brandName, description, containsAllergenIds, mayContainAllergenIds)` writes:
  1. `products` table: name, barcode, brand_id, description, created_by (anonymous/device ID for MVP).
  2. `product_allergens` table: one row per allergen ID with `relation_type = 'contains'` (from step 3) and one row per with `relation_type = 'may_contain'` (from step 4).
  3. `pending_reviews` table (#506): one `pending` row for the new product, `contributor_id = auth.uid()`, `allergen_reports` = the step-3 and step-4 picks. All three writes happen in one `add_product_with_allergens` call (see `add-product-step-1-barcode.md` §6).
- On success: dismiss wizard, navigate back, optionally trigger a cache invalidation on `SearchCache` so the new product appears in searches.

**Callbacks / methods:**
- `onAllergenToggled(String allergenId)` — toggles membership in `mayContainAllergenIds`.
- `onSubmit()` — validates, calls service, handles success/error.
- `onBack()` — returns to step 3, preserving current selections.
- `onClose()` — exits wizard with confirmation dialog.

## 7. Open questions / design-vs-app deltas

### 7.1 App-bar title delta (DD-5 ref)
The Stitch screen renders the app-bar title as **"הוספת מוצר - שלב 4"** (per-step variant) with a `chevron_right` back affordance inside the bar. The canonical wizard chrome ([_components-glossary.md#wizard-chrome](_components-glossary.md#wizard-chrome), DD-5) specifies **"הוספת מוצר חדש"** as the fixed title with a "שלב N מתוך 4" subtitle below the app bar, and back navigation in the footer row (not the app bar). Implement the canonical form; the Stitch render is a known inconsistency covered by DD-5 — do not re-flag.

### 7.2 Step-4 allergen set — resolved (full catalog, Step-3 selections disabled)
Step 4 displays the **full allergen catalog** in the same 3 grouped sections as
Step 3 (חלב וביצים / גלוטן וקטניות / אגוזים וזרעים). Allergens already marked
as "contains" in Step 3 render as a **disabled** chip variant: white
background, border 1.5 pt `#E5E7EB`, icon and label at 40% opacity, `IgnorePointer`
wraps the chip so taps are no-ops. A small `lock` 14 pt `#9CA3AF` badge in the
top-start corner indicates the disabled state; tooltip on long-press: "כבר סומן
בשלב 3". Step-3 picks cannot be double-selected in Step 4.

### 7.3 Icon and allergen discrepancies vs step 3 — resolved
Per §7.2 (full catalog), Step 4 renders the same allergens as Step 3 with the
**same icon mapping** (see `_components-glossary.md#allergen-chip` icon table).
The Stitch step-4 render's 6-allergen subset is an artifact.

- "דגים" (Fish, `set_meal`) — add to the Supabase `allergens` seed and to the
  glossary icon-mapping table under a new category "דגים ופירות ים" (Fish &
  Seafood), or extend "חלב וביצים" → "חלב, ביצים ודגים". Coordinator call:
  add as its own row under "אגוזים וזרעים" placement is wrong; treat Fish as a
  fourth category "דגים" with a single entry for now.
- "בוטנים" (Peanuts) — `park` per DD-9.
- "אגוזים" (generic Nuts, `nutrition`) — Step 3 already lists individual nuts;
  do NOT add a separate "generic nuts" entry. The Stitch step-4 render's
  "אגוזים" single chip is an artifact; users select individual nuts under
  "אגוזים וזרעים" in both steps.
- **14-group catalog (#644).** The catalog has the 14 groups of EU 1169/2011 Annex 2. Lupin (תורמוס) is a legume and sits under "גלוטן וקטניות"; fish, crustaceans, molluscs, mustard, celery and sulphites sit under the fourth group "אחר" (`AllergenCategory.other` in `allergen_categories.dart`). Icons: the glossary icon-mapping table.

### 7.4 Selected-chip style delta vs Variant C
Step 3 selected chips use a **solid `#00478D` fill** with white icon+text (Variant C as specced in glossary). Step 4 selected chips use a **white background + blue border + `check_circle` badge** with unchanged icon+label colours. If both step 3 and step 4 share `AllergenChip` Variant C, the implementation must parameterize the selected style, or introduce a **Variant C2** for step 4. Recommend updating the glossary to add `wizardSelectedBordered` to the variant enum once confirmed with PM/designer.

### 7.5 Missing "חזרה" back button in Stitch render
The canonical wizard chrome requires a "חזרה" outlined back button on steps 2–4 ([_components-glossary.md#wizard-chrome](_components-glossary.md#wizard-chrome)). The Stitch render shows only the "סיום ושליחה" submit button in the footer. Implement the canonical two-button footer (חזרה + סיום ושליחה); the Stitch omission is a rendering artifact covered by DD-5.

### 7.6 Bottom navigation bar in Stitch render
The Stitch screenshot shows a 4-tab bottom nav (בית/סריקה/חיפוש/פרופיל) below the submit button. Per DD-4 and the wizard-chrome canon, **no bottom navigation bar** appears in wizard modal flows. The tab labels also differ from the canonical set (DD-2: בית/סריקה/קהילה/מועדפים). This is a known Stitch artifact; do not render a bottom nav in the wizard implementation.

### 7.7 Info note widget — resolved (single NoteCard with variant)
A single shared widget `NoteCard(variant: NoteVariant.info | NoteVariant.caution, icon, title?, body)` covers both cases. Info variant: blue `#EBF4FF` bg, `#00478D` icon. Caution variant: amber `#FEF9C3` bg, `#CA8A04` icon, optional bold "שים לב"-style title. Single widget, parameterised — no separate `CautionNote` class.

### 7.8 Success flow — resolved
On successful `addProduct` submission, `Navigator.pushAndRemoveUntil` to
`MainContainer(initialIndex: 2)` and then push `AddProductSuccessScreen` on top
(per `add-product-success §7.1` resolution). The wizard is fully popped. The
success screen is the dedicated confirmation — no SnackBar fallback.

### 7.9 Implementation deltas — verification pass 2026-05-24 <!-- DIVERGED -->

Spec-parity check of `app/lib/screens/add_product_screen.dart` (step 4 branch — `_buildStep4()`).
**Result: step 4 is substantially diverged — allergen set, chip style, info note, submit button, back button, and success navigation are all wrong or missing.** Verified = ⚠. No code change this pass (documented only).

Aligned: allergen toggle state tracked in `_selectedMayContain` `Set<String>`; `AllergenCard` used for chips; submit button text reads "שמור מוצר" (differs from spec, but at least it's a distinct label from "המשך").

| # | Spec requirement | Current code |
|---|---|---|
| S4-1 | App-bar title "הוספת מוצר חדש" + step subtitle | `AppBar(title: Text('הוסף מוצר'))` — wrong |
| S4-2 | Linear progress bar at 100%, "שלב 4 מתוך 4", "100% הושלם" | `ProgressStepper` (numbered-node stepper) — wrong component |
| S4-3 | Section heading "האם יש חשש לעקבות?" (Public Sans Bold 18 pt) + sub-instruction "סמן אלרגנים המצוינים תחת 'עלול להכיל' או 'בסביבת עבודה'" | Heading is "בחר אלרגנים שהמוצר עשוי להכיל:" (`AppTypography.titleMd`) — wrong copy, wrong typography |
| S4-4 | Full allergen catalog (same 12–13 chips as step 3) in 3 grouped sub-sections; allergens selected in step 3 shown as disabled chips with `lock` badge | Only 6 allergens in `_displayAllergens` (same static list as step 3); no disabled state for step-3 selections |
| S4-5 | Chip variant C (DD-13): 2-per-row grid, 72 pt, white bg, `check_circle` badge selected | Same `AllergenCard` at 3-per-row with wrong selected style (as S3-6); wrong grid and chip styling |
| S4-6 | Icon mapping: peanut = `park` (DD-9) | `_displayAllergens` static map: peanut → `'icon': 'spa'` (wrong; spec = `park`) |
| S4-7 | Amber info/warning note: `#FEF9C3` bg, `#CA8A04` icon, "שים לב" bold title, verbatim body text about "עלול להכיל" labelling | No info/warning note rendered at all in `_buildStep4()` |
| S4-8 | Submit button: "סיום ושליחה", `send` icon, `#00478D` bg, 48 pt height | `ElevatedButton(child: Text('שמור מוצר'))` — label differs ("שמור מוצר" vs "סיום ושליחה"), no icon, default styling |
| S4-9 | "חזרה" outlined back button (back to step 3) in two-button footer row | Absent — only single submit button |
| S4-10 | Submit `onPressed` calls `ProductService.addProduct(...)` then navigates to `AddProductSuccessScreen` | `onPressed: () {}` — no-op; no Supabase write, no navigation |
| S4-11 | Loading state on submit button during Supabase write | Not implemented |

**Priority / quick wins:** The submit `onPressed` no-op (S4-10) is the most critical bug — the wizard cannot save anything. Wiring a real `ProductService.addProduct()` call and navigating to a success screen (even a placeholder) unblocks the entire flow. Adding the amber warning note (S4-7) is a fast, safety-critical UX improvement.

### 7.10 Summary before sending — resolved (#687)

Since #646 the submit records every allergen that is not marked as `absent`, and the submitter's own confirmation counts as the first of the two a green product needs (community-verification design §4.2: "not mentioned" must never be read as "absent"). So step 4 does not send; "המשך" opens a summary.

- **Chrome:** wizard chrome (DD-5) with the subtitle "סיכום ואישור" instead of "שלב N מתוך 4"; progress stays full ("100% הושלם"). Not a numbered step. E2E id `wizard.step.5`.
- **Opens at the top:** the summary, and every wizard step, opens scrolled to its top, so the heading and the "nothing marked" note are on screen after "המשך" at the bottom of step 4. The same holds for "שינוי" and "חזרה" (PR #740 review).
- **Heading** "האם הרשימה תואמת לתווית?" (`titleStrong`) and intro "כך יישמר המוצר. השוו כל אלרגן לרשימת הרכיבים ולתיבת האלרגנים שעל האריזה." (`bodyXs`).
- **Nothing marked:** an amber note (`cautionBackground` / `cautionText`, `info` icon): "לא סימנתם אף אלרגן. המוצר יישמר כמוצר שאינו מכיל אף אחד מהאלרגנים ברשימה."
- **Three groups**, every catalog allergen in exactly one, in the step-3/4 category order (`AllergenDeclarationSummary`): "מכיל" (`avoidText` title, glossary Variant B pills), "עלול להכיל" (`cautionText`, Variant D pills), "לא מופיע בתווית" (neutral grey pills, never green) with the line "המוצר יישמר כמוצר שאינו מכיל אותם.". An empty group reads "אין". "מכיל" and "עלול להכיל" have a "שינוי" link back to step 3 / step 4.
- **One group per allergen:** marking "contains" on step 3 removes a "may contain" mark; a "contains" allergen stays locked on step 4.
- **Confirmation:** checkbox "השוויתי את הרשימה לתווית שעל האריזה, והיא נכונה". "סיום ושליחה" (`send`) is disabled until it is ticked, and so are the photo banner's "נסה שוב" and "שליחה בלי התמונה" (step-2 §7.10). Any step change clears it, so a confirmation always belongs to the list on screen. A failed photo keeps its banner after the user steps back and returns; its actions wait for the confirmation again (PR #740 review).
- **Footer:** "חזרה" (to step 4) + "סיום ושליחה". The loading state with the save status line and its "הפסקת המתנה" (§5, #703), the submit-error banner and the photo banner (step-2 §7.10) are shown here; system back and the ✕ are ignored while sending (#554).
- **Empty catalog:** the catalog error state, no submit.
- **Art:** no Stitch screen; goldens `add_product__summary*`.
