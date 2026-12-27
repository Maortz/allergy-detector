# Community Hub / מרכז הקהילה
Stitch screen: projects/16588854804615693446/screens/a8c9931205604870a6ecee4456c6e808
Maps to: app/lib/screens/community_screen.dart

## 1. Purpose & context

The Community Hub is the social contribution layer of the app. It surfaces the signed-in user's impact on the shared allergen database, motivates peer-review actions, and broadcasts community insights. It is reached via bottom-nav tab 3 ("קהילה", index 2 in the canonical `בית / סריקה / קהילה / מועדפים` set).

The screen has **no product safety verdict** — it is purely motivational and editorial. It does not require authentication in the MVP (stats are local/cached); however its content (verified count, added count, pending reviews) is dynamic and must be fetched from Supabase on mount.

Primary user jobs-to-be-done:
1. See personal contribution stats at a glance (verified products, added products).
2. Discover there are products awaiting peer review and jump into the review flow.
3. Add a brand-new product to the database.
4. Read a community insight card (weekly tip or active discussion link).

---

## 2. Visual layout breakdown

Viewport: 780 × 2390 px (mobile, RTL, Hebrew). Top-to-bottom column, no horizontal scroll.

```
┌─────────────────────────────────┐  h ≈ 64 pt  (sticky)
│  AppBar: "קהילת בטיחות מזון"    │
├─────────────────────────────────┤
│  Intro block                    │  ~72 pt
│  h1 "הכוח שלנו הוא בידע"        │
│  body "עזרו לאחרים..."          │
├────────────────┬────────────────┤
│  Stats card L  │  Stats card R  │  ~120 pt  (2-col grid, gap 16 pt)
│  "5 / אומתו   │  "2 / מוצרים   │
│  בהצלחה"      │  נוספו"        │
├─────────────────────────────────┤
│  Bento-Large: "עזרו לקהילה"     │  min 220 pt
│  (gradient; photo slot §4.4)    │
│  CTA button "הוספת מוצר חדש"    │
├─────────────────────────────────┤
│  Bento-Medium: "בקרת עמיתים"    │  ~200 pt
│  icon / h3 / body / CTA button  │
├─────────────────────────────────┤
│  Insight card 1: "טיפ השבוע"    │  ~88 pt
├─────────────────────────────────┤
│  Insight card 2: "דיון פעיל"    │  ~88 pt
├─────────────────────────────────┤  h ≈ 56 pt + safe area  (fixed)
│  BottomNav — "קהילה" active      │
└─────────────────────────────────┘
```

Horizontal margins: 20 pt (`px-margin`). Vertical padding inside `<main>`: top 32 pt, bottom 128 pt (to clear fixed nav bar). Gap between sections: 16 pt.

---

## 3. Component inventory

| # | Component | Source | Notes |
|---|---|---|---|
| 1 | AppBar — community variant | see `_components-glossary.md#app-bar` | Title "קהילת בטיחות מזון", `menu` icon right-trailing; no avatar in this screen |
| 2 | Intro block | screen-specific | h1 + body paragraph, right-aligned |
| 3 | Impact stats row | screen-specific | 2-col grid of `StatCard` widgets |
| 4 | Bento-Large hero card ("עזרו לקהילה") | screen-specific | Primary fill + gradient overlay + CTA; gradient-only for now, the photo slot holds a 1×1 placeholder until #576 (§4.4) |
| 5 | Bento-Medium peer-review card ("בקרת עמיתים") | screen-specific | Icon tile + CTA button |
| 6 | Insight card — weekly tip | screen-specific | Tinted row with icon + text |
| 7 | Insight card — active discussion | screen-specific | Neutral row with icon + text |
| 8 | BottomNav — "קהילה" active | see `_components-glossary.md#bottom-nav` | Tab index 2, `groups` filled icon |

---

## 4. Sub-components / element design

### 4.1 AppBar — community variant

see `_components-glossary.md#app-bar`

Specific values for this screen:
- **RTL leading (right):** text "קהילת בטיחות מזון" — Public Sans SemiBold 20 pt (h3 scale), `AppColors.primary` `#00478D`. Centred horizontally between spacer and menu button.
- **RTL trailing (left):** `menu` icon 24 pt, `AppColors.primary` `#00478D` (note: the Stitch HTML colours the menu icon `text-primary` here, unlike the `#374151` standard; this may be a Stitch artifact — see §7.1).
- No avatar visible.
- Background `#FFFFFF`, bottom border 1 pt `#F1F5F9` (`slate-100`), `BoxShadow` `elevation: 1` (subtle).
- Sticky / `pinned` (does not scroll away).

### 4.2 Intro block

Right-aligned text block, 8 pt bottom margin.

- **Heading:** "הכוח שלנו הוא בידע" — Public Sans Bold 30 pt (h1), `#191C1D` (`AppColors.onSurface`).
- **Subtext:** "עזרו לאחרים לגלוש בביטחה ולגלות מוצרים חדשים." — Inter Regular 16 pt (body-md), `#424752` (`AppColors.onSurfaceVariant`).

### 4.3 StatCard (shared sub-component, used twice)

A white rounded card showing a single numeric contribution metric.

Structure:
- `Container` — background `#FFFFFF`, `BorderRadius.circular(16)` (rounded-2xl), `BoxShadow` sm (elevation ~2 pt), border 1 pt `#F1F5F9`.
- Padding: 16 pt all sides.
- Internal `Column(mainAxisAlignment: center, crossAxisAlignment: center, textAlign: center)`:
  1. **Number label** — Public Sans Bold 30 pt (h1 scale).
  2. **Description label** — Inter Medium 12 pt (label-sm), `#424752` (`AppColors.onSurfaceVariant`).
  3. **Icon** — Material Symbol filled, 24 pt, 8 pt top margin.

Layout: `GridView` / `Row` with 2 columns, gap 16 pt, equal widths.

Variants used on this screen:

| Field | Verified card | Added card |
|---|---|---|
| Number | 5 | 2 |
| Number color | `AppColors.success` `#0D9488` (per DD-10 widened) | `#00478D` (primary, Medical Blue) |
| Description | "אומתו בהצלחה" | "מוצרים נוספו" |
| Icon | `verified` (filled) | `add_circle` (filled) |
| Icon color | `AppColors.success` `#0D9488` | `#00478D` (primary) |

> The "5" / "2" values are dynamic — see §6 for the data contract.

### 4.4 Bento-Large hero card — "עזרו לקהילה"

A full-width hero promotional card that motivates users to add new products.

Structure:
- Outer `Container` — background `AppColors.primary` `#00478D`, `BorderRadius.circular(24)` (rounded-3xl), padding 24 pt, `BoxShadow` md, `min-height` 220 pt, `clipBehavior: Clip.hardEdge`.
- **Gradient-only for now (maintainer decision 2026-12-21, #475):** the card
  shows no photograph. It renders as the primary fill under the gradient
  overlay, in light and dark, phone and wide, and does not wait for a photo.
- **Background layer (Stack, positioned):**
  - Photo slot: `Image.asset('assets/images/community_hero.jpg')`,
    `BoxFit.cover`, `opacity: 0.30`, `excludeFromSemantics: true`; its
    `errorBuilder` paints the primary fill. The committed asset is a 1×1
    placeholder, so no photograph shows. The real fresh-ingredients photo is
    tracked in #576 and drops into this slot with no code change (§6.4).
  - Gradient overlay: `LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.transparent, primary.withValues(alpha: 0.60), primary])`,
    shared in code as `AppGradients.heroScrim(colorScheme)`
    (`lib/theme/app_gradients.dart`; the onboarding hero reuses it, #468).
- **Foreground layer (Column, mainAxisAlignment: end, crossAxisAlignment: start):**
  1. **Heading:** "עזרו לקהילה" — Public Sans SemiBold 24 pt (h2), `#FFFFFF`.
  2. **Body:** "מצאתם מוצר חדש? הוסיפו אותו כדי שכולם יוכלו לדעת אם הוא בטוח." — Inter Regular 16 pt, `#FFFFFF`, opacity 0.90, `maxWidth` ~85 % of card width, 24 pt bottom margin.
  3. **CTA button:** "הוספת מוצר חדש" with `add` icon (Material Symbol, 24 pt).

CTA button spec:
- `ElevatedButton` or `TextButton` with custom decoration.
- Background `#FFFFFF`, text `AppColors.primary` `#00478D`.
- Font: Inter SemiBold 14 pt (label-bold).
- Padding: `EdgeInsets.symmetric(horizontal: 24, vertical: 12)`.
- Border-radius: 12 pt (rounded-xl).
- Icon: `add` 24 pt `#00478D`, positioned RTL-leading (left in RTL = appears to the right of text visually in a Row).
- `BoxShadow` sm.
- Active: `scale: 0.95` press animation.
- Tap: navigates to Add-Product wizard (step 1).

### 4.5 Bento-Medium peer-review card — "בקרת עמיתים"

A white card with centered content that exposes the pending peer-review queue.

Structure:
- `Container` — background `#FFFFFF`, `BorderRadius.circular(24)` (rounded-3xl), padding 24 pt, `BoxShadow` sm, border 1 pt `#F1F5F9`.
- Internal `Column(mainAxisAlignment: center, crossAxisAlignment: center, spacing: 16)`:
  1. **Icon tile:** `Container` 64×64 pt, `BorderRadius.circular(16)` (rounded-2xl), background `#D6E3FF` at 30 % opacity (`primary-container/30`). Child: `rate_review` Material Symbol filled, 32 pt, `AppColors.primary` `#00478D`.
  2. **Text block (Column):**
     - Title: "בקרת עמיתים" — Public Sans SemiBold 20 pt (h3), `#191C1D`.
     - Body: "ישנם " + **"12 מוצרים"** + " הממתינים לבדיקה שלך" — Inter Regular 16 pt, `#424752`. The bold count ("12 מוצרים") is `#00478D` Inter Bold 16 pt (inline `RichText`/`TextSpan`).
  3. **Primary CTA button:** "התחל בבדיקה" — full-width, height ~52 pt (py-4), `AppColors.primary` fill, white text Inter SemiBold 14 pt, `BorderRadius.circular(12)`, `BoxShadow` md. Active: `scale: 0.95`. Tap: navigates to peer-review queue screen.

> "12" is dynamic — see §6.

### 4.6 Insight cards

Two stacked cards, each a horizontal `Row` with a leading icon and trailing text block. Right-aligned text in RTL means the text `Column` is on the right and the icon is on the left (trailing in LTR reading order, leading in RTL layout).

**Card 1 — "טיפ השבוע" (Weekly tip)**
- Background: `#006B5B` at 5 % opacity (secondary/5), border 1 pt `#006B5B` at 10 %.
- Icon: `lightbulb` Material Symbol outlined, 24 pt, `#006B5B` (secondary color).
- Title: "טיפ השבוע" — Inter SemiBold 14 pt (label-bold), `#006B5B`.
- Body: "איך לקרוא תוויות של יצרנים בינלאומיים בצורה בטוחה ומדויקת." — Inter Regular 14 pt (`text-sm`), `#424752`, leading relaxed.
- `BorderRadius.circular(16)`, padding 24 pt, gap between icon and text 16 pt.
- Not explicitly tappable in Stitch; implementor may add navigation if a tips screen exists (see §7.2).

**Card 2 — "דיון פעיל" (Active discussion)**
- Background: `#F1F5F9` at 50 % (`slate-100/50`), border 1 pt `#E2E8F0` at 50 %.
- Icon: `groups` Material Symbol outlined, 24 pt, `#475569` (`slate-600`).
- Title: "דיון פעיל" — Inter SemiBold 14 pt (label-bold), `#191C1D` (onSurface).
- Body: "תחליפי חלב חדשים בשוק - האם הם בטוחים לאלרגיים לחלבון חלב?" — Inter Regular 14 pt, `#424752`, leading relaxed.
- `BorderRadius.circular(16)`, padding 24 pt, gap 16 pt.
- Not explicitly tappable in Stitch (see §7.2).

### 4.7 BottomNav — "קהילה" active

see `_components-glossary.md#bottom-nav`

Active tab: "קהילה" (index 2). Active indicator in this screen uses a **pill background** on the icon+label pair: `Container` with background `#D6E3FF` at 40 % (primary-container/40), `BorderRadius.circular(12)` (rounded-xl), `padding: EdgeInsets.symmetric(horizontal: 16, vertical: 6)`. Icon: `groups` filled, `#00478D`. Label: "קהילה" Inter SemiBold Bold 11 pt, `#00478D`. This pill indicator is now the **canonical** active-tab style per _design-decisions.md#dd-6; `_components-glossary.md#bottom-nav` has been updated to reflect this.

---

## 5. States & interactions

### 5.1 Default / loaded state
All sections render with real data (stats, pending count, tip text). This is the normal state shown in the Stitch design.

### 5.2 Loading state
On initial mount while awaiting Supabase data:
- `StatCard` numbers show `--` or a `CircularProgressIndicator` (size 20 pt) in place of the digit.
- Peer-review body shows "..." or skeleton text in place of the count.
- Hero card is static (no dynamic content — it renders immediately). Insight cards: see §7.9.

### 5.3 Error / offline state
If Supabase fetch fails:
- `StatCard` numbers remain at last cached values (or `--` if no cache).
- Peer-review count shows last cached value or `?`.
- A non-blocking `SnackBar` may appear: "לא ניתן לטעון נתונים — בדוק חיבור לאינטרנט."

### 5.4 Zero-contribution state
When user has never contributed (stats = 0):
- `StatCard` shows "0" with same styling.
- No special empty-state treatment observed in Stitch.

### 5.5 Button interactions

| Button | Default tap | Active (pressed) |
|---|---|---|
| "הוספת מוצר חדש" | Navigate → Add-Product wizard step 1 | Scale 0.95 |
| "התחל בבדיקה" | Navigate → Peer-review queue | Scale 0.95 |
| Insight card rows | (undefined in Stitch — §7.2) | — |
| `menu` icon | Open navigation drawer | Ripple |

### 5.6 Scroll behaviour
The AppBar is sticky (`position: sticky` / `SliverAppBar(pinned: true)`). The rest of the content scrolls. The BottomNav is fixed.

---

## 6. Data & controller contract

### 6.1 Data model

```dart
class CommunityStats {
  final int verifiedCount;   // products the user verified (peer-reviewed ✓)
  final int addedCount;      // products the user added to the database
  final int pendingReviews;  // products awaiting peer review by anyone
}

class InsightCard {
  final InsightType type;    // weeklyTip | activeDiscussion
  final String title;        // e.g. "טיפ השבוע"
  final String body;
  final String? targetUrl;   // deep-link or null
}
```

### 6.2 Supabase queries (suggested)

```sql
-- "אומתו בהצלחה": checked products (#650; design 4.1)
SELECT COUNT(*) FROM products WHERE status = 'checked' AND NOT is_archived;

-- "מוצרים נוספו": all active products (#650)
SELECT COUNT(*) FROM products WHERE NOT is_archived;

-- Pending peer-review queue (global)
SELECT COUNT(*) FROM products WHERE status = 'pending_review';

-- Insight cards (#614): table community_insights, public read (§7.6).
-- The hub shows the newest row per type.
SELECT type, title, body, target_url, published_at
FROM community_insights
ORDER BY type, published_at DESC;
```

The app sends the two counters as PostgREST exact-count HEAD requests (CommunityReviewController.fetchStats), so the 1000-row limit never undercounts.

Insight cards are read from a `community_insights` table (maintainer decision
2026-12-21, #475). This reverses the #264 removal of the hardcoded cards,
which had no data source. The work is split into #614 (table, RLS, seed),
#615 (model and service), #616 (screen wiring and goldens) and #617 (E2E).
The two seed rows carry the spec copy: weekly-tip body "איך לקרוא תוויות של יצרנים בינלאומיים בצורה בטוחה ומדויקת." and discussion body "תחליפי חלב חדשים בשוק - האם הם בטוחים לאלרגיים לחלבון חלב?"

### 6.3 Controller responsibilities

```dart
class CommunityController {
  Future<CommunityStats> loadStats();    // fetch on mount
  Future<void> navigateToAddProduct();   // → wizard step 1
  Future<void> navigateToPeerReview();  // → review queue
}
```

`CommunityScreen` is a `StatefulWidget`. The controller is instantiated with a `SupabaseClient` injected inline in the screen (see CLAUDE.md architecture note: services are not singletons). Stats are cached in SharedPreferences with a short TTL (e.g. 5 min) to avoid re-fetching on every tab switch.

### 6.4 Hero card image — gradient-only for now (#475)
No photo for now (maintainer decision 2026-12-21): the card is the gradient
described in §4.4. The photo slot reads the local asset
`assets/images/community_hero.jpg` (not a remote URL, to avoid a network
waterfall on tab switch); the committed file is a 1×1 placeholder. The real
photo (licence-clean, landscape, fresh ingredients) will be supplied by the
maintainer and is tracked in #576. When it lands, the asset, the
`community_hub__*` goldens and the photo wording in this spec (§3 row 4, §4.4,
§6.4, §7.7) and in index.md row 11 change (see #576).

---

## 7. Open questions / design-vs-app deltas

### 7.1 AppBar menu icon color — resolved (#374151)
Use `#374151` per glossary. The Stitch `text-primary` rendering is a template
artifact.

### 7.2 Insight card tap targets — resolved (non-tappable in MVP)
Both insight cards ("טיפ השבוע" + "דיון פעיל") are static, non-tappable in
MVP. No `InkWell`, no routes. When dedicated tips/discussion screens land in a
future iteration, the cards become tappable; until then they read as
editorial content only.

### 7.3 Active tab indicator style (bottom-nav pill)
Confirmed canonical per _design-decisions.md#dd-6. The rounded-rectangle pill background (`primary-container/40`, radius 12 pt) around the active tab's icon + label is now the **canonical** active-tab indicator style. `_components-glossary.md#bottom-nav` has been updated to reflect this. This screen was correct; no conflict remains. Earlier screens that described a flat active style should be understood as superseded by DD-6.

### 7.4 Bottom-nav tab set — confirms canonical (DD-2/DD-4)
The screen HTML shows tabs: בית / סריקה / קהילה / מועדפים — exactly matching DD-2 canonical. No delta to record here.

### 7.5 App icon for `barcode_scanner` vs `qr_code_scanner`
The Stitch HTML uses `barcode_scanner` for the Scan tab icon; the glossary documents `qr_code_scanner`. This was already flagged as an open question in `home-dashboard.md §7`. Recorded here for completeness but not a new inconsistency.

### 7.6 Community schema — `community_insights` exists; `CommunityStats` tables not confirmed
**Insight cards — `community_insights` exists (#614).** Unlike the stats
columns below, the insight-card table is in `supabase/schema.sql` (migration
`supabase/migrations/20261223200000_add_community_insights.sql`):

| Column | Type | Notes |
|---|---|---|
| `id` | `uuid` primary key, default `gen_random_uuid()` | |
| `type` | `text not null`, check in (`weekly_tip`, `active_discussion`) | §6.1 `InsightType` |
| `title` | `text not null` | e.g. "טיפ השבוע" |
| `body` | `text not null` | |
| `target_url` | `text`, nullable | §6.1 `targetUrl`; unused while the cards are non-tappable (§7.2) |
| `published_at` | `timestamptz not null default now()` | the hub shows the newest row per type |

Index `idx_community_insights_type_published` on `(type, published_at desc)`.
RLS is on with one policy, `community_insights_public_read`: `select` for
`anon` and `authenticated`. There is no insert, update or delete policy, so the
app cannot write; rows are written with the service role (SQL Editor).
`supabase/seed.sql` inserts the two §6.2 rows (`d0000000-…-000000000001`
weekly tip, `…-000000000002` active discussion). The model, service, screen
wiring and E2E are separate follow-up issues.

**Stats:** The `product_reviews`, `products.added_by`, and `products.status` columns suggested in §6.2 are inferred from product intent and do not appear in the existing `supabase/schema.sql`. Schema additions are required before the controller can be implemented.

### 7.7 Hero card image asset — resolved (gradient-only for now, #475)
Maintainer decision 2026-12-21: no photo for now. The hero keeps the gradient
it renders today (§4.4) and does not wait for an asset. The code keeps the
`Image.asset('assets/images/community_hero.jpg')` slot (registered through the
`assets/images/` folder in `pubspec.yaml`); the committed file is a 1×1
placeholder. The real photo is tracked in #576. This supersedes the earlier
"ship an AI-generated asset" resolution: agents do not invent, download or
generate images.

---

### 7.8 Implementation deltas — verification pass 2026-05-24 <!-- DIVERGED -->

Spec-parity check of `app/lib/screens/community_screen.dart`.
**Result: Screen partially implemented but structurally diverged across every major component.** Verified = ⚠. No code change this pass (documented only).
App-bar + bottom-nav are provided by `MainContainer` (out of scope here).

Aligned: Intro heading "הכוח שלנו הוא בידע" text, RTL `Directionality`, two-column stat row, `verified` icon on first stat card, "אומתו בהצלחה" / "מוצרים נוספו" labels, "התחל בבדיקה" / "הוספת מוצר חדש" button copy, "טיפ השבוע" / "דיון פעיל" section present, `lightbulb` icon on tip card.

| # | Spec requirement | Current code |
|---|---|---|
| CH1 | Intro body: "עזרו לאחרים לגלוש בביטחה ולגלות מוצרים חדשים." | "יחד אנחנו בונים מאגר מזון בטוח לכולם" (wrong copy) |
| CH2 | `StatCard`: white bg `#FFFFFF`, `BorderRadius.circular(16)`, centered column, h1 30pt number, icon at bottom | `BentoCard` widget used — bg is `surfaceContainerLow`, `crossAxisAlignment.start`, number is `h2`, icon is at top |
| CH3 | Verified card number color: `AppColors.success` `#0D9488`; added card number color: `#00478D` | Both cards render number in `AppColors.onSurface` (no per-card color differentiation) |
| CH4 | Added card icon: `add_circle` filled | `Icons.add_shopping_cart` (wrong icon) |
| CH5 | Stat values (5 / 2) are dynamic from Supabase; loading state shows `--` or spinner | Values hardcoded as literal strings "5" and "2"; no loading/error state |
| CH6 | Bento-Large "עזרו לקהילה": full-width hero with `Stack`, image+gradient overlay, heading "עזרו לקהילה" + body paragraph + white CTA button; `BorderRadius.circular(24)`, min-height 220pt | Implemented as a flat `Row` with colored icon tile, "הוספת מוצר חדש" as plain `Text`, `arrow_forward_ios` trailing — no image, no gradient, no body text, `BorderRadius.circular(16)` |
| CH7 | Bento-Medium peer-review: centered `Column` with 64pt icon tile (`rate_review` icon), `RichText` body "ישנם **12 מוצרים** הממתינים לבדיקה שלך", full-width primary CTA; `BorderRadius.circular(24)`, white bg | Flat `Row` with h3 text "12 מוצרים ממתינים לבדיקה" (no rich text, no icon tile, no body), `FilledButton` not full-width, bg `surfaceContainerLow` not white, `BorderRadius.circular(16)` |
| CH8 | Pending-review count (12) is dynamic from Supabase | Hardcoded literal "12" in `'12 מוצרים ממתינים לבדיקה'` |
| CH9 | Weekly tip card: bg `#006B5B` at 5% opacity, border `#006B5B` at 10%, title color `#006B5B`, `lightbulb` outlined icon in `#006B5B`, title "טיפ השבוע", body "איך לקרוא תוויות של יצרנים בינלאומיים בצורה בטוחה ומדויקת." | Bg `surfaceContainerLow`, icon color `AppColors.primary` (blue), title "בדוק את הרכיבים הפעילים" (wrong copy), body "לפעמים אלרגנים מסתתרים בשמות לא צפויים" (wrong copy) |
| CH10 | "דיון פעיל" card: `groups` outlined icon `#475569`; body "תחליפי חלב חדשים בשוק - האם הם בטוחים לאלרגיים לחלבון חלב?"; non-tappable per §7.2 | Icon `Icons.forum` (wrong); body "האם 'סירופ תירס' מכיל גלוטן?" (wrong copy); has `Icons.chevron_left` trailing implying tappability; bg `surfaceContainerLow` (not styled per spec) |
| CH11 | "הוספת מוצר חדש" tap → Add-Product wizard step 1 | ✅ **FIXED 2026-06-09** — `CommunityScreen.onAddProductTap` callback wired in `MainContainer._navigateToAddProduct()` which pushes `AddProductWizard` |
| CH12 | "התחל בבדיקה" tap → peer-review queue screen | ✅ **FIXED 2026-06-09** — pushes `CommunityReviewScreen` with `onApprove`/`onReject` callbacks; in-memory queue updated on each decision |
| CH13 | Loading and error states (§5.2, §5.3) | Not implemented |

**Priority / quick wins:** CH1 (wrong intro copy) and CH9/CH10 (wrong insight card copy) are user-visible text bugs fixable in minutes. CH11/CH12 resolved. CH13 (loading/error states) still outstanding.

### 7.9 Insight cards — not rendered yet; data source decided (#475)
The code renders no insight cards: #264 removed the hardcoded pair because no
data source backed them, so the page ends after "בקרת עמיתים" (phone and
wide, every state). Maintainer decision 2026-12-21: build the data source
(§6.2) rather than restore static copy. §4.6 and §7.2 stay the target design
(two non-tappable cards). Tracked in #614, #615, #616 and #617;
#616 also specifies the cards' loading, error and empty behaviour (§5).

---

## Resolved cross-screen note

**Active bottom-nav tab indicator: flat vs. pill background**

Resolved per _design-decisions.md#dd-6. The rounded-rectangle pill indicator (background `primary-container/40`, radius 12 pt) observed on the "קהילה" active tab in this screen is now **canonical** for all active bottom-nav tabs. `_components-glossary.md#bottom-nav` has been updated accordingly. This screen's Stitch rendering was correct all along; earlier specs that described a flat active style are superseded by DD-6. No code conflict remains — implement the pill indicator for the active tab on all screens.
