# Contact Us / צור קשר
Stitch screen: projects/16588854804615693446/screens/5a9bc40c2d8a46c7b760d2725cde2cf4
Maps to: app/lib/screens/contact_screen.dart

---

## 1. Purpose & context

The Contact Us screen gives users one working way to reach the team: their own mail app. It is opened as a bottom sheet from the help center's "פנה אלינו" entry and from Settings. There is no authentication requirement. The app has no server that receives messages (#707), so the form only prepares a mail: the user sends it from the mail app, and the app never says that a message was sent.

Goals:
- Show the one support address, `kContactEmail` in `app/lib/services/contact_mail.dart` (a placeholder until the maintainer gives the real address on #634).
- Let the user choose a subject and write a message, then open their mail app with the address, subject and message filled in.
- When no mail app opens, say so in Hebrew and let the user copy the address; keep what they typed.
- Send product mistakes to "דווח על טעות" on the product page, which stores the report (#509).
- Maintain the app's Medical-Blue Clinical Clarity RTL aesthetic and Hebrew-first copy.

Screen height is taller than a single viewport (Stitch canvas: 2954 px @ 780 px wide), so the body scrolls.

---

## 2. Visual layout breakdown

Layout is a single `Scaffold` with:

```
Scaffold
├── AppBar (Detail bar variant)           — see _components-glossary.md#app-bar
├── Scrollable body (SingleChildScrollView)
│   ├── Hero intro card
│   ├── Product-mistake note (§4.5)
│   ├── Contact methods section
│   │     └── Contact method row — Email
│   ├── Divider / vertical gap
│   └── Message form section
│         ├── DropdownButtonFormField — Subject
│         ├── TextField (multiline) — Message
│         ├── Mail-app note (§4.4)
│         ├── PrimaryButton — "פתח באפליקציית הדוא"ל"
│         └── Mail-unavailable card (§5.6, only after a failed open)
└── NavigationBar                         — see _components-glossary.md#bottom-nav
```

**Horizontal margins:** 16 pt on both sides throughout the body.
**Vertical rhythm:** 16 pt between major sections; 12 pt between form fields; 8 pt between a label and its input.

### 2.1 Hero intro card

Full-width card below the app bar.
- Background: `#EBF4FF` (light Medical-Blue tint, same as allergen-chip Variant A).
- Corner radius: 12 pt.
- Padding: 16 pt all sides.
- Content: optional icon (e.g. `support_agent` or `mail_outline`, 32 pt, `#00478D`) centred or leading, followed by body copy (see §4.1).

### 2.2 Contact methods section

Heading "פרטי יצירת קשר" (or implied by grouping) above one row. Each row is a horizontal card:
- Background: `#FFFFFF`, corner radius 12 pt, padding 14 pt horizontal / 12 pt vertical.
- `BoxShadow`: `0 1 3 0 rgba(0,0,0,0.08)` (subtle elevation).
- Rows are separated by an 8 pt gap (not a full divider).

### 2.3 Message form section

Section heading above a white card containing all fields:
- Card: `#FFFFFF`, corner radius 12 pt, padding 16 pt, `BoxShadow` same as contact rows.
- Fields are listed vertically with 12 pt spacing.
- The submit button sits **outside** the card, full-width with 16 pt top margin.

---

## 3. Component inventory

| # | Component | Variant / notes | Reference |
|---|---|---|---|
| 1 | AppBar | Detail bar — screen title "צור קשר", no back arrow (accessed from drawer, not a push route); hamburger `menu` icon on RTL-left | see _components-glossary.md#app-bar |
| 2 | NavigationBar | Canonical 4-tab bar; no tab is "active" in drawer-origin context (or "בית" may stay active as default) | see _components-glossary.md#bottom-nav |
| 3 | Hero intro card | Screen-specific card (§4.1) | — |
| 4 | ContactMethodRow × 1 | Email only (§4.2); the phone and hours rows were removed (#707) | — |
| 7 | DropdownButtonFormField — Subject | 4 options (§4.3) | §4.3 |
| 8 | TextField — Message | Multiline (minLines 4), Hebrew placeholder | §4.3 |
| 9 | PrimaryButton — Send | Standard `#00478D` fill, label "פתח באפליקציית הדוא"ל" | see _components-glossary.md#primary-button |
| 10 | Product-mistake note | §4.5 | — |
| 11 | Mail-unavailable card | §5.6 | — |

No `status-pill`, `allergen-chip`, or `wizard-chrome` appear on this screen.

---

## 4. Sub-components / element design

### 4.1 Hero intro card

```
╔══════════════════════════════════════════╗
║  [icon: support_agent 32pt #00478D]     ║
║                                          ║
║  אנחנו כאן כדי לעזור לכם לשמור         ║
║  על ביטחון תזונתי. צרו איתנו קשר       ║
║  בכל שאלה או משוב.                      ║
╚══════════════════════════════════════════╝
```

- Icon: `support_agent` (or `headset_mic`), 32 pt, `#00478D`, centred horizontally above text, 8 pt gap to text.
- Body text: Inter Regular 14 pt, `#374151` (AppColors.onSurface / token TBD), text-align centre, line-height 1.5.
- Exact copy: **"אנחנו כאן כדי לעזור לכם לשמור על ביטחון תזונתי. צרו איתנו קשר בכל שאלה או משוב."**

### 4.2 ContactMethodRow

One row:

```
╔══════════════════════════════════════════╗
║  [icon 24pt]  label         value-text  ║
╚══════════════════════════════════════════╝
```

RTL layout (right-to-left reading order):
- **Icon** (rightmost, RTL leading): Material icon, 24 pt, `#00478D`.
- **Label** (Inter Medium 13 pt, `#1F2937`): immediately left of icon, 8 pt gap.
- **Value** (Inter Regular 13 pt, `#6B7280`): pushed to trailing (leftmost) end of row, or placed on a second line below the label if space is tight.

Alternatively the label sits above the value in a Column, with the icon to the right — either layout is acceptable as long as the three rows are visually consistent.

| Row | Icon | Label | Value |
|---|---|---|---|
| Email | `email` | **"דואר אלקטרוני"** | `kContactEmail` (currently the placeholder `support@allergycare.co.il`, #634) |

The email row opens the mail app with a bare `mailto:` link (§5.7). The phone and opening-hours rows of the Stitch art are not shown: the number and hours were placeholders (#707).

Tappable rows get `InkWell` with `borderRadius: BorderRadius.circular(12)` and a subtle highlight on tap.

### 4.3 Message form fields

All text fields use the shared `InputDecoration` style:
- `OutlineInputBorder`, corner radius 8 pt, border color `#E5E7EB` (1 pt), focused border `#00478D` (1.5 pt).
- Background fill: `#F9FAFB` (token TBD).
- Label / floating label: Inter Medium 13 pt, `#374151` unfocused, `#00478D` focused.
- Placeholder / hint: Inter Regular 13 pt, `#9CA3AF`.

| Field | Type | Placeholder (Hebrew) | Validation |
|---|---|---|---|
| נושא | `DropdownButtonFormField` | **"בחר נושא"** | Required; one of four options |
| הודעה | `TextFormField` `minLines: 4, maxLines: 8` | **"הודעה"** | Required; not only spaces |

**Subject dropdown options** (exact Hebrew, in display order):
1. "תמיכה טכנית"
2. "דיווח על טעות במוצר"
3. "הצעת שיתוף פעולה"
4. "אחר"

The dropdown uses the same `OutlineInputBorder` decoration as the text fields.

### 4.4 Send button

see _components-glossary.md#primary-button (Standard variant).

- Label: **"פתח באפליקציית הדוא"ל"**
- Width: full-width within 16 pt horizontal margins.
- Height: 48 pt, `BorderRadius.circular(12)`.
- Leading icon: `send` (optional, mirrored for RTL), or no icon.
- Disabled while the platform answers the open request; no spinner.

Above the button, the note **"ההודעה תיפתח באפליקציית הדוא"ל שלכם, ותישלח רק כשתלחצו שם על שליחה."** (Inter Regular 12-13 pt, `onSurfaceVariant`).

### 4.5 Product-mistake note

Between the hero card and the contact methods: a card (`surfaceContainerLowest`, radius 12, `outlineVariant` border, padding 16 pt) with an `info_outline` icon (24 pt, primary) and the copy **"טעות בפרטי מוצר? דווחו עליה בדף המוצר, בכפתור "דווח על טעות". כך הדיווח נשמר אצלנו יחד עם פרטי המוצר."**

---

## 5. States & interactions

### 5.1 Default / idle

All form fields empty. Send button is **enabled** (Stitch does not show a disabled pre-touch state, so eager-enable is acceptable; validation fires on submit). Contact method rows display static content with tappable email/phone rows.

### 5.2 Field focus

Tapping a `TextFormField` raises the keyboard (mobile) or activates caret (web).
- Border transitions to `#00478D` (1.5 pt).
- Floating label lifts and turns `#00478D`.
- No other layout change.

### 5.3 Inline validation (on submit or on-leave)

If a required field is empty (or the message is only spaces):
- Border: `#DC2626` (1 pt).
- Error text below field: Inter Regular 12 pt, `#DC2626`.
- Copy examples:
  - נושא: **"נא לבחור נושא"**
  - הודעה: **"נא לכתוב הודעה"**

### 5.4 Opening the mail app

With valid fields, the app builds `mailto:<address>?subject=<subject>&body=<message>` (percent-encoded, spaces as `%20`, message trimmed) and asks the platform to open it directly, without first asking whether it can (on Android 11+ that check needs a `<queries>` manifest entry and answered false, #707). The form and the typed text stay; nothing says the message was sent.

### 5.5 Success state — removed (#707)

The app cannot know whether the user sent the mail, so there is no success state. The Stitch success art (`e2e5fe4d593948bf8083412afe865a2c`) is not followed, on purpose.

### 5.6 Mail app unavailable

When the platform reports that nothing opened (it answers false or throws), a card (`errorContainer` / `onErrorContainer`, radius 12) appears below the button and scrolls into view: title **"לא הצלחנו לפתוח אפליקציית דוא"ל"**, body **"אפשר להעתיק את הכתובת ולשלוח לנו את ההודעה מכל תיבת דוא"ל. מה שכתבתם נשאר בטופס."**, the address as selectable LTR text, and a **"העתק כתובת"** button that copies it and shows the success toast **"הכתובת הועתקה"** (on a clipboard error, the error toast **"לא הצלחנו להעתיק. אפשר לסמן את הכתובת ולהעתיק אותה."**). The subject and message stay. The card goes away after a later open succeeds. On the web the browser always reports success, so the card does not appear there.

### 5.7 Email row tap (ContactMethodRow)

Email row tap → opens a bare `mailto:<address>` the same way (§5.4); on failure the §5.6 card appears. There are no phone or hours rows.

---

## 6. Data & controller contract

### 6.1 State fields

```dart
class ContactScreenState extends State<ContactScreen> {
  final _formKey = GlobalKey<FormState>();

  final _messageController = TextEditingController();

  String? _selectedSubject;      // one of the four Hebrew option strings
  bool _opening = false;         // the platform is answering an open request
  bool _mailUnavailable = false; // true → show the §5.6 card
}
```

### 6.2 Subject options constant

```dart
const List<String> kContactSubjects = [
  'תמיכה טכנית',
  'דיווח על טעות במוצר',
  'הצעת שיתוף פעולה',
  'אחר',
];
```

### 6.3 Submit handler

Validate, then `openContactMail(buildContactMailUri(subject: _selectedSubject!, body: _messageController.text.trim()))`; `_mailUnavailable = !opened`; nothing is logged.

### 6.4 Mail helpers

No `ContactService`. `app/lib/services/contact_mail.dart` holds `kContactEmail`, `buildContactMailUri({String? subject, String? body})` and `openContactMail(Uri) → Future<bool>` (false when the platform answers false, throws `PlatformException` or has no plugin).

### 6.5 External URL launching

Both the row and the form use `openContactMail`; `canLaunchUrl` is never called (a host test greps `lib/` for it).

### 6.6 Navigation

Reached via `Navigator.push` (or `pushNamed`) from `nav-drawer-user`. The AppBar does **not** show a back arrow in the Stitch design (drawer-origin context), but a back arrow (`Icons.arrow_back_ios`) should be added in the Flutter implementation for accessibility (the drawer closes and returns to the previous main tab on pop). This is a design-vs-app delta (see §7.3).

---

## 7. Open questions / design-vs-app deltas

### 7.1 Back navigation — resolved per DD-15
Detail-bar variant (DD-15) gives this screen the canonical back-arrow leading
on the RTL-trailing side. Drop the hamburger; use `AppBar` with
`automaticallyImplyLeading: true` (or explicit `IconButton(icon: Icons.arrow_back_ios)`).

### 7.2 Bottom nav active-tab state

**Delta:** The bottom nav is present in the Stitch HTML (canonical 4-tab set, consistent with DD-2/DD-4). When Contact Us is reached from the drawer, no bottom tab strictly "owns" this screen. The app should leave the previously active tab highlighted (e.g. "בית" if launched from home).
**No new decision needed** — this is an implementation detail consistent with the canonical bottom nav (see _components-glossary.md#bottom-nav).

### 7.3 Submit endpoint — resolved by #707
No backend; the form opens the user's mail app (§5.4). This replaces both the
earlier "בקרוב" toast and the §5.5 success state, which contradicted each other.

### 7.4 Success state — removed by #707 (§5.5).

### 7.5 Bottom nav tab set observed in HTML

The HTML extraction confirms: **בית / סריקה / קהילה / מועדפים** — this matches the DD-2/DD-4 canonical set exactly. No divergence delta to record here.

### 7.6 Stitch title says "Contact Us (Updated)" — "(Updated)" suffix

The Stitch screen title is "Contact Us (Updated)". This suffix is a Stitch project artefact (likely a revision of an earlier draft). It has no mapping to any in-app copy. The in-app screen title remains **"צור קשר"**.

### 7.7 Implementation deltas — verification pass 2026-05-24 <!-- PARTIAL -->

Spec-parity check of `app/lib/screens/contact_screen.dart`.
**Result: partial — form skeleton present, contact-info section and several
form details missing.** Verified = ⚠. No code change this pass (documented only).

Present & aligned: name / email / message `TextFormField`s with label-above-input
rhythm, `OutlineInputBorder` (radius 12, focused `AppColors.primary` 2 pt),
required-field validators, send button "שלח הודעה" (filled, `AppColors.primary`,
radius 12), bottom nav (4-tab, index 0).

| # | Spec requirement | Current code |
|---|---|---|
| CC1 | Hero intro card (§4.1): `#EBF4FF` card, `support_agent` 32 pt icon, intro copy | absent |
| CC2 | Three `ContactMethodRow`s (§4.2): Email/Phone/Hours with `mailto:`/`tel:` via `url_launcher` | absent — no direct-contact section at all |
| CC3 | Subject `DropdownButtonFormField` (§4.3) with 4 options (`kContactSubjects`) | absent |
| CC4 | Submit (MVP, §7.3/§7.4): SnackBar "בקרוב — שליחת הודעות תתאפשר בעדכון הבא"; do **not** claim success | shows "ההודעה נשלחה בהצלחה!" — false success claim, no backend |
| CC5 | App bar — detail-bar (DD-15): right-aligned title + back-arrow leading | `centerTitle: true`, no explicit back arrow |
| CC6 | Email validation: valid email format (§4.3) | weak `value.contains('@')` only |
| CC7 | Field placeholders per §4.3 ("שם מלא" / "דואר אלקטרוני" / "הודעה") | variants ("הזן את שמך" etc.) — acceptable, minor |

**Recommended fix order:** CC4 first (a false "sent successfully" toast is a
correctness/trust bug — quick one-line copy fix), then CC2 (direct contact rows
are the screen's primary value), then CC1/CC3/CC5/CC6.
