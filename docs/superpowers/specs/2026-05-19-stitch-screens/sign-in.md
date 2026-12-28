# התחברות / Sign in
Stitch screen: none (#647; built from existing components and tokens)
Maps to: app/lib/screens/sign_in_screen.dart

---

## 1. Purpose & context

A guest signs in with only an email address and a 6-digit code sent to it
(community verification design D1 and D10: no password, no Google/Apple
sign-in). Every install already has an anonymous Supabase session; signing in
either upgrades that anonymous user in place (a new address, same user id) or
signs in to the account that already owns the address. The local allergen
profile (SharedPreferences) is kept in both cases and on sign-out.

**Entry points**
- Settings & Profile → account card → "התחברות" (settings-profile.md §4.5).
- `requireSignIn(context, account:, reason:)` (`app/lib/utils/require_sign_in.dart`):
  the reusable "sign in to continue" step for later callers, such as requiring
  an account for contributions (#653). A registered account continues at once.

**Exits**
- Back arrow / system back → cancel; `requireSignIn` returns false.
- Correct code → the screen pops `true`; the caller continues.

---

## 2. Visual layout breakdown

The form is at most 480 dp wide, centred at the top of a scrollable body with
24 pt padding. Detail app bar, no bottom nav.

```
Email step                                Code step
┌─────────────────────────────────┐       ┌─────────────────────────────────┐
│ App bar: "התחברות"   (back) →   │       │ App bar: "התחברות"   (back) →   │
├─────────────────────────────────┤       ├─────────────────────────────────┤
│ [ⓘ optional reason banner     ] │       │ [ⓘ optional reason banner     ] │
│              כניסה עם קוד במייל │       │                       הזנת הקוד │
│ נשלח אליך קוד בן 6 ספרות. אין…  │       │          שלחנו קוד בן 6 ספרות אל │
│                      כתובת מייל │       │                dana@example.com │
│ ┌─────────────────────────────┐ │       │                       קוד אימות │
│ │ name@example.com         ✉  │ │       │ ┌─────────────────────────────┐ │
│ └─────────────────────────────┘ │       │ │      1 2 3 4 5 6         🔢  │ │
│ ┌─────────────────────────────┐ │       │ └─────────────────────────────┘ │
│ │          שליחת קוד          │ │       │ ┌─────────────────────────────┐ │
│ └─────────────────────────────┘ │       │ │       אימות והתחברות        │ │
│ הפרופיל והאלרגנים שלך נשמרים…   │       │ └─────────────────────────────┘ │
│                                 │       │   שליחת קוד חדש בעוד 60 שניות   │
│                                 │       │        שינוי כתובת המייל        │
└─────────────────────────────────┘       └─────────────────────────────────┘
```

---

## 3. Component inventory

| # | Component | Glossary ref | Screen-specific? |
|---|---|---|---|
| 1 | Detail app bar (title "התחברות", right-aligned per DD-15, leading back arrow) | see _components-glossary.md#app-bar (detail variant) | No — shared pattern (as `contact_screen.dart`) |
| 2 | Reason banner (optional) | — | Yes — §4.1 |
| 3 | Labelled text field (email, code) | as contact-us.md §4.3 | Yes — §4.2 |
| 4 | Primary filled button ("שליחת קוד" / "אימות והתחברות") | — | Yes — §4.3 |
| 5 | Text buttons (resend, change address) | — | Yes — §4.4 |

---

## 4. Element design

All colours come from the theme (`colorScheme`), all text from
`AppTypography`, all spacing from `AppSpacing`. The screen is RTL; the email
and code fields and the address line are LTR inside it.

- **Scaffold:** `colorScheme.surfaceContainerLow`. App bar
  `surfaceContainer`, elevation 0, `centerTitle: false`, title
  `AppTypography.titleSm` in `onSurface`. Body in `SafeArea(top: false)`.
- **Headings:** `AppTypography.titleLg`, `onSurface`. Body lines `bodyMd`,
  `onSurfaceVariant`. Field labels `labelBold`, `onSurface`, above the field.

### 4.1 Reason banner
Radius 12, `primaryContainer`, `Icons.info_outline` (20 pt) and the text
(`bodyMd`) both in `onPrimaryContainer`. Shown above the form on both steps
when `reason` is given.

### 4.2 Text fields
Decoration as contact-us.md §4.3: filled `surfaceContainer`, radius 12,
`outlineVariant` border, 2 pt `primary` border when focused, `error` border
on an error, prefix icon 20 pt `onSurfaceVariant`. The error line
(`bodySm`, `error`, up to 3 lines) shows under the current step's field.

- **Email:** `TextDirection.ltr`, left-aligned, email keyboard,
  `AutofillHints.email`, no autocorrect or suggestions, "done" submits.
  Hint `name@example.com`, prefix `Icons.email_outlined`.
- **Code:** `TextDirection.ltr`, centred, number keyboard, digits only, at
  most 6 (`FilteringTextInputFormatter.digitsOnly`,
  `LengthLimitingTextInputFormatter(6)`), `AutofillHints.oneTimeCode`.
  Text `titleLg` with letter spacing `AppSpacing.sm` (the hint and error
  lines keep normal spacing). Hint `6 ספרות`, prefix `Icons.pin_outlined`.
  Takes focus when the code step opens.

### 4.3 Primary button
Full-width `FilledButton`, min height 48, radius 12, `primary` /
`onPrimary`, label `labelBold`. While a request runs it shows a 20 pt
`CircularProgressIndicator` (stroke 2, `onPrimary`) on the same `primary`
fill and ignores taps.

### 4.4 Text buttons
Stacked (one per line, never side by side), full width, min height 48,
`labelBold`. Resend is disabled during the wait.

### 4.5 E2E ids (`AppKeys`)
`signInEmail`, `signInSendCode`, `signInCode`, `signInVerify`,
`signInResend` (and `settingsSignIn` on the Settings account card).

---

## 5. States & interactions

| State | What shows |
|---|---|
| Email | Heading "כניסה עם קוד במייל", body "נשלח אליך קוד בן 6 ספרות. אין צורך בסיסמה.", label "כתובת מייל", button "שליחת קוד", note "הפרופיל והאלרגנים שלך נשמרים במכשיר גם אחרי ההתחברות." |
| Sending | Spinner in "שליחת קוד"; taps ignored (a double tap sends one request). |
| Code | Heading "הזנת הקוד", body "שלחנו קוד בן 6 ספרות אל" and the address on its own LTR line, label "קוד אימות", button "אימות והתחברות", resend button, "שינוי כתובת המייל". |
| Resend wait | 60 s after each code sent: "שליחת קוד חדש בעוד $n שניות" ($n > 1), "שליחת קוד חדש בעוד שנייה" ($n = 1), disabled. Then "שליחת קוד חדש", enabled; a resend restarts the wait. |
| Verifying | Spinner in "אימות והתחברות"; taps ignored. |
| Change address | Back to the email step with the typed address kept; the error and the wait are cleared. |
| Success | The screen pops `true`; Settings shows "התחברת בהצלחה". |

The address is trimmed and lower-cased before it is sent, so `' Dana@Example.com '`
reaches the same account as `dana@example.com`. A code pasted with spaces
(`123 456`) is accepted.

**Errors** (shown under the current field; the step is kept):

| Failure | Copy |
|---|---|
| invalidEmail | נא להזין כתובת מייל תקינה |
| incompleteCode | נא להזין את 6 הספרות של הקוד |
| wrongCode | הקוד שגוי. נא לבדוק ולנסות שוב |
| expiredCode | תוקף הקוד פג. נא לבקש קוד חדש |
| tooManyRequests | יותר מדי ניסיונות. נא לחכות מעט ולנסות שוב |
| network | אין חיבור לאינטרנט. נא לבדוק את החיבור ולנסות שוב |
| unknown | משהו השתבש. נא לנסות שוב |

**Wrong vs expired:** GoTrue answers both a wrong and an expired code with
`403 otp_expired`. The app says "expired" only when at least the code
lifetime (1 hour, `SignInController.defaultCodeLifetime`) has passed since the
code was sent; otherwise "wrong".

Neither the code nor the address is ever logged, printed or shown in a toast.

---

## 6. Data & controller contract

- **`AccountAuth`** (`app/lib/services/account_auth.dart`): `isRegistered`,
  `registeredEmail`, `accountChanges`, `requestCode`, `resendCode`,
  `verifyCode`, `signOut`. Also `classifySignInError()` (error → copy key) and
  `performLogout()` (the one logout rule).
- **`AuthService implements AccountAuth`** (`app/lib/services/auth_service.dart`).
  Two routes:
  - New address → `auth.updateUser(UserAttributes(email:))` on the anonymous
    session, verified with `OtpType.emailChange`: the same user id, so every
    row written as a guest stays with the account.
  - Address that already has an account (`email_exists`) →
    `signInWithOtp(email:, shouldCreateUser: false)`, verified with
    `OtpType.email`. This never creates an account. The guest's earlier server
    rows (e.g. `pending_reviews`) stay with the abandoned guest id; they are
    not merged into the account.
- **`SignInController`** (`app/lib/services/sign_in_controller.dart`,
  `ChangeNotifier`): the two-step flow, error mapping and the clock-driven
  resend countdown (reads `AppServicesScope.of(context).clock`; notifies only
  when the seconds left change, so a frozen clock never schedules frames).
  The screen only renders it.
- **Local profile:** SharedPreferences is never touched by sign-in or
  sign-out.
- **Sign-out:** every logout entry point (Settings, the user drawer, the admin
  screens) goes through `performLogout`: a signed-in account signs out to a
  fresh guest session and keeps the local profile; a guest clears the local
  profile as before (settings-profile.md §5.6).
- **Admin flag:** `AppShell` re-runs `ProfileService.fetchIsAdmin` each time
  the signed-in account changes (`accountSwitches`, #673): a sign-in, a
  sign-out or an account deletion. The admin UI (drawer, Settings' "נהל
  מותגים" row) closes at once and opens again only when the check answers
  admin; an answer for an earlier account is dropped. Token refreshes do not
  re-run it. Server checks are unchanged (#504).

---

## 7. Backend & hosted settings

`supabase/config.toml` (local) and the hosted project must match:

- `[auth.email] enable_confirmations = true`. With `false`, GoTrue applies a
  guest's email change at once, so anyone could claim any address without the
  code. `scripts/auth/check-email-otp.sh` proves both ways on a scratch stack.
- `otp_length = 6`, `otp_expiry = 3600` (matches
  `SignInController.defaultCodeLifetime`).
- Templates `supabase/templates/magic_link.html` (subject "קוד הכניסה שלך")
  and `supabase/templates/email_change.html` (subject "קוד האימות שלך"): Hebrew,
  RTL, the code only (`{{ .Token }}`), no link.
- Minimum interval between emails 60 s (matches
  `SignInController.defaultResendWait`).
- The built-in sender allows very few emails per hour; a custom SMTP sender is
  #658.
- Local proof: `scripts/auth/check-email-otp.sh` (see
  `docs/testing/local-supabase-e2e.md`).

---

## 8. Open questions

- The Hebrew copy is a draft for maintainer review.
