# Shared Confirmation Dialogs

Three modal `AlertDialog`s reused across the spec set. Each is RTL, uses
`AppTypography` tokens, and follows the same structural pattern: title (Public
Sans SemiBold 16 pt, `#1F2937`) → body (Inter Regular 14 pt, `#374151`) →
`Row` of action `TextButton`s (right-aligned in RTL, destructive action gets
`#DC2626` foreground, implemented as the AA-safe `avoidText` token — see
"Visual conventions" below).

> No Stitch screen exists for these dialogs — they are derived from the
> per-screen behavior specs (`add-product-step-* §5`, `nav-drawer-user §5.4`,
> `settings-profile §5.6`, `admin-trusted-brands §5.8`). They are written here
> once so per-screen specs reference rather than re-spec.

---

## D-1 · Wizard exit confirmation

Shown when the user taps `cancel` (✕) on any Add-Product wizard step (1–4)
with non-empty wizard state.

- **Title:** "לצאת מהוספת מוצר?"
- **Body:** "הנתונים שהזנת לא יישמרו."
- **Actions (RTL order, right → left):**
  - **"המשך עריכה"** (cancel) — `TextButton`, foreground `#374151`. Dismisses the dialog; wizard stays open.
  - **"צא"** (confirm exit) — `TextButton`, foreground `#DC2626`. Pops the wizard route via `Navigator.pop(context)` (full pop, all wizard state discarded).

If wizard state is empty (user is on Step 1 with no input), the dialog is
skipped and the wizard pops directly.

**Used by:** `add-product-step-1-barcode §5`, `-step-2-photos §5`,
`-step-3-contains §5`, `-step-4-may-contain §5`.

```dart
Future<bool> showWizardExitDialog(BuildContext context) async {
  final shouldExit = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('לצאת מהוספת מוצר?'),
      content: const Text('הנתונים שהזנת לא יישמרו.'),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('המשך עריכה'),
        ),
        TextButton(
          style: TextButton.styleFrom(foregroundColor: const Color(0xFFDC2626)),
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('צא'),
        ),
      ],
    ),
  );
  return shouldExit ?? false;
}
```

---

## D-2 · Logout confirmation

Shown when the user taps "התנתקות" in the user or admin nav drawer, OR taps
"התנתק מהחשבון" in Settings.

- **Title:** "התנתק מהחשבון?"
- **Body** (#674) follows the account, by the rule `performLogout` applies (`logoutKeepsProfile(account)`: a registered account keeps the profile; a guest or no account clears it):
  - Signed in: "כל הגדרות הפרופיל ישמרו במכשיר. תוכל להתחבר שוב בכל עת." (the Stitch art's text)
  - Guest: "הפרופיל והאלרגנים שלך יימחקו מהמכשיר. כדי לשמור אותם, אפשר להתחבר קודם עם קוד במייל." No Stitch art; same layout.
  - Every caller passes `keepsProfile: logoutKeepsProfile(account)` to `showLogoutDialog`, read when the logout is tapped. Title and actions are the same for both.
- **Actions:**
  - **"ביטול"** — `TextButton`, foreground `#374151`. Dismiss; drawer/Settings stays.
  - **"התנתק"** — `TextButton`, foreground `#DC2626`. Confirms logout through `performLogout` (#647, `settings-profile §5.6`). A signed-in account signs out to a new guest session and keeps the local profile; the current screen stays and shows "התנתקת מהחשבון. הפרופיל נשמר במכשיר.". A guest's logout clears `UserProfile` from SharedPreferences (`display_name`, `email`, `selected_allergen_ids`, `avatar_data`, `weekly_scans_count`, `product_filter_level`), sets `has_completed_onboarding = false`, and leaves `OnboardingScreen` as the only screen, with no drawer or Settings route left in the stack. `OnboardingScreen` is `AppShell`'s `home` once the profile is cleared, so a caller on a pushed route (Settings) pops back to the root route (`popUntil(route.isFirst)`) instead of pushing a second onboarding with `pushAndRemoveUntil`, which would also remove `AppShell` (#496).

**Used by:** `nav-drawer-user §5.4`, `nav-drawer-admin §5.3`, `settings-profile §5.6`.

---

## D-3 · Brand delete confirmation (admin)

Shown when the admin taps "מחק מותג" in the brand edit form (`admin-brand-form.md`).

- **Title:** "האם למחוק את המותג?"
- **Body:** "פעולה זו אינה ניתנת לביטול. מוצרים המקושרים למותג יישארו במאגר אך יסומנו ללא מותג."
- **Actions:**
  - **"ביטול"** — `TextButton`, foreground `#374151`.
  - **"מחק"** — `TextButton`, foreground `#DC2626`. Calls `BrandService.deleteBrand(id)`, closes both the dialog and the parent edit sheet, refreshes the brand list, shows a `SnackBar`: "המותג נמחק בהצלחה".

**Used by:** `admin-trusted-brands §5.8`, `admin-brand-form.md §5`.

---

## D-4 · Account deletion confirmation (#654)

Shown when a signed-in user taps "מחיקת חשבון" in Settings (`settings-profile §4.6`). No Stitch art; same visual conventions.

- **Title:** "למחוק את החשבון?"
- **Body:** "החשבון, כתובת המייל, הפרופיל בשרת, המועדפים והביקורות האישיות יימחקו לצמיתות. מוצרים, תיקונים ותמונות ששלחת יישארו במאגר בלי קישור אליך. פרופיל האלרגיות במכשיר נשמר, אלא אם מסמנים למטה."
- **Checkbox** (leading, starts unticked): "למחוק גם את פרופיל האלרגיות מהמכשיר".
- **Actions:**
  - **"ביטול"** — `TextButton`, foreground `#374151`; nothing is deleted.
  - **"מחיקת החשבון"** — `TextButton`, foreground `#DC2626` (`avoidText`, see Visual conventions). Resolves to the checkbox value; Settings then deletes the account.

**Used by:** `settings-profile §4.6`.

---

## Visual conventions (all dialogs)

- `AlertDialog.shape`: `RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))`.
- `AlertDialog.backgroundColor`: white — `colorScheme.surfaceContainerLowest` (`#FFFFFF`) in light. Dark has no spec value and keeps the raised `surfaceContainerHighest`; the dark `surfaceContainerLowest` is darker than the page behind the scrim (#482).
- `AlertDialog.titlePadding`: `EdgeInsets.fromLTRB(24, 24, 24, 8)`.
- `AlertDialog.contentPadding`: `EdgeInsets.fromLTRB(24, 0, 24, 16)`.
- `AlertDialog.actionsPadding`: `EdgeInsets.fromLTRB(8, 0, 8, 8)`.
- `AlertDialog.actionsAlignment`: `MainAxisAlignment.start` — the action row starts at the RTL right edge, cancel rightmost. Material's default `end` puts it on the left in RTL (#482).
- Text: title `AppTypography.titleSm` in `colorScheme.onSurface`, body `AppTypography.bodySm` in `colorScheme.onSurfaceVariant` — the app's roles for the `#1F2937` / `#374151` greys above (#482).
- Destructive action foreground: `context.colors.avoidText` (light `#C5221F`, dark `#F2897F`), the AA-safe text role of the `#DC2626` written in D-1/D-2/D-3/D-4 above. `#DC2626` is the `avoid` token, whose dark value `#EF4444` on the dark dialog surface (`#323538`) is about 3.3:1, below WCAG AA for text (#482).
- Wrap with `Directionality(textDirection: TextDirection.rtl, ...)` if not already inside an RTL context.
- Dismissible by tapping the scrim (`barrierDismissible: true`) — equivalent to the cancel action.
