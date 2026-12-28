# Contact opens the mail app instead of claiming "sent" (#707) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task, inline, without sub-agents. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** "צור קשר" never claims a message was sent. It opens the user's own mail app with the support address, the chosen subject and the message filled in, shows a Hebrew fallback with a copyable address when no mail app opens, and the help center offers the AI assistant only in builds where it works.

**Architecture:** A small, widget-free `app/lib/services/contact_mail.dart` owns the single address constant, builds the `mailto:` link and opens it directly with `launchUrl` (no `canLaunchUrl`, which needs a `<queries>` manifest entry on Android 11+ and returned false there). `ContactScreen` drops the name and e-mail fields, the phone and hours rows, the `debugPrint` and the fake success view; it keeps subject + message, adds a product-mistake note and an inline "mail app unavailable" card. `HelpCenterScreen` shows the AI entry only when `AppServices` reports both build-time keys. No manifest change, so no conflict with PR #717.

**Tech Stack:** Flutter 3.47.7 / Dart 3.13, `url_launcher` 6.3.3 (`url_launcher_android` 6.3.33: a failed `launchUrl` throws `PlatformException(code: 'ACTIVITY_NOT_FOUND')`), `url_launcher_platform_interface` (dev dependency, used for fakes), `flutter_test`, `integration_test`.

**Spec:** issue #707 (acceptance criteria), `docs/superpowers/specs/2026-05-19-stitch-screens/contact-us.md` (rewritten in Task 6), `docs/testing/e2e-suite-d.md` (CNT-01, CNT-02).

The branch `agent/issue-707-contact-mail-app` already exists (planning step A3) and holds this plan. Execution starts at Task 1. `<repo>` is the repository root. Run every shell command on its own (no `&&` chaining). Flutter commands: `env -C <repo>/app $HOME/development/flutter/bin/flutter <args>`.

## Global Constraints

- All UI text is hard-coded Hebrew, RTL. Use `AppColors`/`context.colors`, `Theme.of(context).colorScheme`, `AppTypography`, `AppSpacing`; no hard-coded colours or font sizes. Tap targets at least 48 dp (`kMinInteractiveDimension`).
- The support address exists exactly once in app code: `kContactEmail` in `app/lib/services/contact_mail.dart`. Its value stays `support@allergycare.co.il` (a placeholder: its domain does not exist). The maintainer has not given the real address on #634 yet (checked 2026-12-27), so the PR body must say in its first lines that the placeholder is still there.
- No name, e-mail address, subject or message text may reach `debugPrint`, `print` or any log.
- App code never calls `canLaunchUrl`/`canLaunch` (pinned by a test in Task 1).
- `AndroidManifest.xml` is not changed (PR #717 edits its `<application>` tag).
- Exact new Hebrew copy (all of it; use it verbatim):
  - Submit button: `פתח באפליקציית הדוא"ל`
  - Note above the button: `ההודעה תיפתח באפליקציית הדוא"ל שלכם, ותישלח רק כשתלחצו שם על שליחה.`
  - Product-mistake note: `טעות בפרטי מוצר? דווחו עליה בדף המוצר, בכפתור "דווח על טעות". כך הדיווח נשמר אצלנו יחד עם פרטי המוצר.`
  - Fallback title: `לא הצלחנו לפתוח אפליקציית דוא"ל`
  - Fallback body: `אפשר להעתיק את הכתובת ולשלוח לנו את ההודעה מכל תיבת דוא"ל. מה שכתבתם נשאר בטופס.`
  - Copy button: `העתק כתובת`; success toast: `הכתובת הועתקה`; copy-error toast: `לא הצלחנו להעתיק. אפשר לסמן את הכתובת ולהעתיק אותה.`
- Unchanged copy that stays: app-bar `צור קשר`, hero text, section heading `פרטי יצירת קשר`, row label `דואר אלקטרוני`, field labels `נושא` / `הודעה`, hint `בחר נושא` / `כתוב את ההודעה שלך...`, `kContactSubjects` (4 options), errors `נא לבחור נושא` / `נא לכתוב הודעה`. The product page button is `דווח על טעות` (`app/lib/screens/product_details.dart`).
- Removed copy (must not render anywhere on the screen): `ההודעה נשלחה בהצלחה!`, `נחזור אליכם בהקדם האפשרי.`, `חזרה לדף הבית`, `שלח הודעה`, `שם מלא`, `דוא"ל` (field label), `מוקד טלפוני`, `03-1234567`, `שעות פעילות`, `א'-ה' | 09:00-17:00`.
- Goldens: regenerate only `contact__*` images, only on Linux with Flutter 3.47.7, always through `pumpGolden` (see `docs/testing/goldens.md`).
- Commit footer on every commit: `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.

## Review Focus

1. **No mail app on Android** (the case the issue reproduced): the platform throws `PlatformException(ACTIVITY_NOT_FOUND)` instead of returning false. Expected: fallback card, no crash, typed text kept. Pinned in Task 1 (`openContactMail` returns false on throw) and Task 2 (fallback for both `refuses` and `throws`).
2. **Message text with `&`, `=`, `+`, `?`, quotes, newlines and Hebrew**: a naive `queryParameters` build turns spaces into `+`, and an unescaped `&` truncates the body. Expected: the mail app shows exactly what was typed. Pinned in Task 1 (round-trip and `%20` test) and Task 2 (the widget submits such a message).
3. **Double tap on the submit button** while the platform is still answering: expected one launch, not two mail drafts. Pinned in Task 2 (`FakeUrlLauncher.hold`).
4. **A whitespace-only message**: passes `isEmpty`, then opens a mail with no body. Expected: `נא לכתוב הודעה`. Pinned in Task 2 (validator unit test + trim).
5. **Coming back after a failed open, then succeeding**: the stale fallback card must go away; and a successful open must never show any "sent" wording. Pinned in Task 2.

---

## File Structure

| Path | Action | Responsibility |
|---|---|---|
| `app/lib/services/contact_mail.dart` | Create | `kContactEmail`, `buildContactMailUri`, `openContactMail` |
| `app/test/helpers/fake_url_launcher.dart` | Create | `FakeUrlLauncher` + `installFakeUrlLauncher` for widget, unit and golden tests |
| `app/test/unit/services/contact_mail_test.dart` | Create | Address, URI encoding, launch outcomes, "no canLaunchUrl in lib" guard |
| `app/lib/utils/contact_form_validators.dart` | Modify | Drop name/e-mail validators; message rejects whitespace-only |
| `app/test/unit/utils/contact_form_validators_test.dart` | Modify | Match the validators |
| `app/lib/screens/contact_screen.dart` | Modify | The new screen (Task 2) |
| `app/test/widgets/screens/contact_screen_test.dart` | Rewrite | Widget tests for the new behaviour |
| `app/lib/screens/help_center_screen.dart` | Modify | AI entry only when configured |
| `app/test/widgets/screens/tier3_user_destinations_test.dart` | Modify | Help-center AI-entry tests |
| `app/test/goldens/contact_golden_test.dart` | Modify | `form`, `validation_error`, `mail_unavailable` |
| `app/test/goldens/images/contact__*.png` | Regenerate / delete | 8 images |
| `app/integration_test/support/suite_d/suite_d_url_launcher.dart` | Modify | `recordUrlLaunches({bool launches = true})` |
| `app/test/e2e_fixtures/suite_d_harness_test.dart` | Modify | Test the refusing recorder |
| `app/integration_test/support/pages/contact_page.dart` | Rewrite | Page object for the new screen |
| `app/integration_test/support/suite_d/suite_d_data.dart` | Modify | Drop name/e-mail data |
| `app/integration_test/support/suite_d/suite_d_shots.dart` | Modify | New CNT-02 shots |
| `app/integration_test/suite_d_test.dart` | Modify | CNT-01, CNT-02, CNT-02 (mail unavailable), CNT-02 (copy) |
| `app/test/e2e_fixtures/suite_d_manifest_test.dart` | Modify | Drop the contact e-mail data test |
| `docs/superpowers/specs/2026-05-19-stitch-screens/contact-us.md` | Modify | Describe the new behaviour; remove the §5.5 vs §7.3/§7.4 contradiction |
| `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` | Modify | Rows: contact-us (#17), contact-us success state, HelpCenterScreen, AI Feedback |
| `docs/testing/e2e-suite-d.md` | Modify | CNT-01, CNT-02 rows and notes |
| `docs/testing/goldens.md` | Modify | Contact inventory line |

---

### Task 1: `contact_mail.dart` — one address, a correct `mailto:` link, a launch that reports failure

**Files:**
- Create: `app/lib/services/contact_mail.dart`
- Create: `app/test/helpers/fake_url_launcher.dart`
- Test: `app/test/unit/services/contact_mail_test.dart`

**Interfaces:**
- Produces (used by Tasks 2, 4, 5):
  - `const String kContactEmail = 'support@allergycare.co.il';`
  - `Uri buildContactMailUri({String? subject, String? body})`
  - `Future<bool> openContactMail(Uri uri)`
  - Test helper: `enum FakeLaunchOutcome { opens, refuses, throws, missingPlugin }`, `final class FakeUrlLauncher extends UrlLauncherPlatform` with `FakeLaunchOutcome outcome` (mutable), `List<String> launched` (every URL passed to `launchUrl`/`launch`, in order), `int canLaunchCalls`, `Completer<void>? hold`; and `FakeUrlLauncher installFakeUrlLauncher([FakeLaunchOutcome outcome = FakeLaunchOutcome.opens])` which installs it as `UrlLauncherPlatform.instance` and restores the original with `addTearDown`.

- [ ] **Step 1: Write the test helper `app/test/helpers/fake_url_launcher.dart`**

Model it on `app/integration_test/support/suite_d/suite_d_url_launcher.dart` (`linkDelegate => null`, override both `launchUrl(String, LaunchOptions)` and the legacy `launch(...)`, both delegating to one private method). Behaviour: `canLaunch` increments `canLaunchCalls` and returns **false** (what Android 11+ answers without a `<queries>` entry, #707). The launch method first adds the URL to `launched`, then awaits `hold?.future` if `hold` is set, then by `outcome`: `opens` → `true`; `refuses` → `false`; `throws` → `throw PlatformException(code: 'ACTIVITY_NOT_FOUND', message: 'No Activity found to handle intent { $url }')`; `missingPlugin` → `throw MissingPluginException()`.

- [ ] **Step 2: Write the failing tests in `app/test/unit/services/contact_mail_test.dart`**

```dart
import 'package:app/services/contact_mail.dart';
import 'package:app/utils/validators.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/fake_url_launcher.dart';

void main() {
  group('kContactEmail', () {
    test('is a valid address (placeholder until #634)', () {
      expect(Validators.isValidEmail(kContactEmail), isTrue);
    });
  });

  group('buildContactMailUri', () {
    test('without subject or body is a bare mailto: link', () {
      expect(buildContactMailUri().toString(), 'mailto:$kContactEmail');
      expect(buildContactMailUri(subject: '', body: '').toString(),
          'mailto:$kContactEmail');
    });

    test('round-trips Hebrew, newlines and query delimiters', () {
      const subject = 'דיווח על טעות במוצר';
      const body = 'חסר חלב & "גלוטן"\nשורה 2 + 3=5?';
      final uri = buildContactMailUri(subject: subject, body: body);
      expect(uri.scheme, 'mailto');
      expect(uri.path, kContactEmail);
      expect(uri.queryParameters, {'subject': subject, 'body': body});
    });

    test('encodes spaces as %20, never +', () {
      final uri = buildContactMailUri(subject: 'תמיכה טכנית', body: 'a b');
      expect(uri.query, contains('%20'));
      expect(uri.query, isNot(contains('+')));
    });
  });

  group('openContactMail', () {
    final uri = Uri(scheme: 'mailto', path: kContactEmail);

    test('opens directly, never asking canLaunch first', () async {
      final fake = installFakeUrlLauncher();
      expect(await openContactMail(uri), isTrue);
      expect(fake.launched, ['mailto:$kContactEmail']);
      expect(fake.canLaunchCalls, 0);
    });

    for (final outcome in [
      FakeLaunchOutcome.refuses,
      FakeLaunchOutcome.throws,
      FakeLaunchOutcome.missingPlugin,
    ]) {
      test('returns false when the platform ${outcome.name}', () async {
        installFakeUrlLauncher(outcome);
        expect(await openContactMail(uri), isFalse);
      });
    }
  });
}
```

(Task 2 adds the "no `canLaunch` in `lib/`" guard to this file, once `contact_screen.dart` no longer calls it.)

- [ ] **Step 3: Run it and see it fail**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/unit/services/contact_mail_test.dart`
Expected: compilation error, `contact_mail.dart` does not exist.

- [ ] **Step 4: Implement `app/lib/services/contact_mail.dart`**

- `kContactEmail` with a doc comment: the one support address for every mail the app opens (#707); a placeholder from the design whose domain does not exist; replace it with the address the maintainer gives on #634. Do not write the word `canLaunch` anywhere in `lib/` (the guard test greps for it), so describe it as "never asks the platform first whether the link can be opened: on Android 11+ that check needs a `<queries>` manifest entry (#707)".
- `buildContactMailUri`: build the query by hand, `subject=${Uri.encodeComponent(subject)}` and `body=${Uri.encodeComponent(body)}`, skipping null or empty values, joined with `&`; `Uri(scheme: 'mailto', path: kContactEmail, query: params.isEmpty ? null : params.join('&'))`. (Do not use `queryParameters`: it encodes spaces as `+`, which mail apps show literally.)
- `openContactMail`: `return await launchUrl(uri);` (default `LaunchMode.platformDefault`, which on Android sends a non-http link to an external app), `on PlatformException { return false; }`, `on MissingPluginException { return false; }`. Imports: `package:flutter/services.dart`, `package:url_launcher/url_launcher.dart`.

- [ ] **Step 5: Run the test and see it pass**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/unit/services/contact_mail_test.dart`
Expected: all pass.

- [ ] **Step 6: Commit**

```bash
git -C <repo> add app/lib/services/contact_mail.dart app/test/helpers/fake_url_launcher.dart app/test/unit/services/contact_mail_test.dart
git -C <repo> commit -m "feat(contact): one support address and a mailto: link that reports failure (#707)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 2: `ContactScreen` opens the mail app and never claims "sent"

**Files:**
- Modify: `app/lib/screens/contact_screen.dart` (whole file: constants at 18-22, state 36-50, body 67-98, `_returnHome` 100-115, name/email builders 117-166, `_onSubmit` 271-292, `_launchUri` 294-298, `_buildContactMethods` 324-360, submit button 441-460, `_ContactSuccessView` 463-520)
- Modify: `app/lib/utils/contact_form_validators.dart`
- Modify: `app/test/unit/utils/contact_form_validators_test.dart`
- Rewrite: `app/test/widgets/screens/contact_screen_test.dart`

**Interfaces:**
- Consumes: Task 1 (`kContactEmail`, `buildContactMailUri`, `openContactMail`, `installFakeUrlLauncher`, `FakeLaunchOutcome`).
- Produces (used by Tasks 4 and 5): `ContactScreen({Key? key, ValueChanged<int>? onNavTap})` (unchanged constructor); `static const ValueKey<String> mailFallbackKey = ValueKey<String>('contact-mail-fallback')` on `ContactScreen`, set on the fallback card; `static const String submitLabel = 'פתח באפליקציית הדוא"ל'` on `ContactScreen`. `kContactSubjects` stays in `contact_screen.dart`. `ContactFormValidators` keeps only `subjectRequired`, `messageRequired`, `subject`, `message`.

- [ ] **Step 1: Update the validator tests**

In `app/test/unit/utils/contact_form_validators_test.dart`: delete the `ContactFormValidators.name` and `ContactFormValidators.email` groups and the `nameRequired`/`emailInvalid` lines of the copy group. Add to the `message` group:

```dart
test('rejects a message of only spaces and newlines (#707)', () {
  expect(ContactFormValidators.message('  \n '), 'נא לכתוב הודעה');
});
```

- [ ] **Step 2: Rewrite `app/test/widgets/screens/contact_screen_test.dart`**

Pump helper: `MaterialApp(home: Directionality(textDirection: TextDirection.rtl, child: ContactScreen()))` (as today). Helpers: `selectSubject(tester, subject)` (ensureVisible dropdown, tap, `pumpAndSettle`, tap `find.text(subject).last`, `pumpAndSettle`); `enterMessage(tester, text)` (`enterText(find.byType(TextFormField), text)`, the only `TextFormField`); `tapOpen(tester)` (ensureVisible + tap `find.text('פתח באפליקציית הדוא"ל')`, then `pumpAndSettle`). Every test that taps calls `installFakeUrlLauncher(...)` first. Use literal Hebrew strings in the assertions (not the screen's constants), so a typo in the app cannot pass. Tests, with their assertions:

1. `shows only the subject and message fields (#707)`: `find.byType(TextFormField)` → `findsOneWidget`; `find.byType(DropdownButtonFormField<String>)` → `findsOneWidget`; `find.text('שם מלא')`, `find.text('דוא"ל')`, `find.text('שלח הודעה')` → `findsNothing`; `find.text('פתח באפליקציית הדוא"ל')` and `find.text('ההודעה תיפתח באפליקציית הדוא"ל שלכם, ותישלח רק כשתלחצו שם על שליחה.')` → `findsOneWidget`.
2. `empty submit shows the §5.3 subject and message errors and opens nothing`: `fake = installFakeUrlLauncher()`; tap; `נא לבחור נושא` and `נא לכתוב הודעה` → `findsOneWidget`; `נא למלא שם מלא` → `findsNothing`; `fake.launched` → `isEmpty`.
3. `a valid form opens one mailto: link with the address, subject and message`: subject `דיווח על טעות במוצר`, message `'  חסר חלב & "גלוטן"\nשורה 2 + 3=5?  '`; tap; `final uri = Uri.parse(fake.launched.single)`; `uri.scheme == 'mailto'`, `uri.path == kContactEmail`, `uri.queryParameters == {'subject': 'דיווח על טעות במוצר', 'body': 'חסר חלב & "גלוטן"\nשורה 2 + 3=5?'}` (trimmed); `fake.canLaunchCalls == 0`.
4. `never claims the message was sent, and keeps the form`: outcome `opens`, valid form, tap; `find.textContaining('נשלח')` → `findsNothing`; `find.text('ההודעה נשלחה בהצלחה!')` → `findsNothing`; `find.byType(Form)` → `findsOneWidget`; the typed message still found; `find.byKey(ContactScreen.mailFallbackKey)` → `findsNothing`.
5. For `outcome` in `[FakeLaunchOutcome.refuses, FakeLaunchOutcome.throws]`: `when no mail app opens (${outcome.name}) shows the fallback and keeps the text`: valid form, tap; `find.byKey(ContactScreen.mailFallbackKey)` → `findsOneWidget`; inside it (`find.descendant`): `find.text('לא הצלחנו לפתוח אפליקציית דוא"ל')`, `find.text('אפשר להעתיק את הכתובת ולשלוח לנו את ההודעה מכל תיבת דוא"ל. מה שכתבתם נשאר בטופס.')`, `find.text('העתק כתובת')` → `findsOneWidget`, and the single `SelectableText` in it has `data == kContactEmail`; the typed message is still in the field; `tester.takeException()` → `isNull`.
6. `the copy button puts the address on the clipboard`: register `tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, ...)` that records `call.arguments['text']` for `Clipboard.setData` (clear it in `addTearDown` by setting `null`); outcome `refuses`, valid form, tap, tap `העתק כתובת`, `pump()`; recorded text == `kContactEmail`; `find.text('הכתובת הועתקה')` → `findsOneWidget`.
7. `a later successful open hides the fallback`: outcome `refuses`, valid form, tap → card shown; `fake.outcome = FakeLaunchOutcome.opens`; tap again → `find.byKey(ContactScreen.mailFallbackKey)` → `findsNothing`; `fake.launched` has length 2.
8. `a second tap while the mail app is opening launches nothing more`: `fake.hold = Completer<void>()`; valid form; tap the button and `pump()`; tap it again and `pump()`; `fake.launched` has length 1; then `fake.hold!.complete()` and `pumpAndSettle()`.
9. `a message of only spaces is refused`: subject chosen, message `'   '`, tap; `נא לכתוב הודעה` → `findsOneWidget`; `fake.launched` → `isEmpty`.
10. `writes nothing the user typed to the log (#707)`: save `final original = debugPrint;`, set `debugPrint = (String? m, {int? wrapWidth}) { if (m != null) logs.add(m); };`, and restore it in a `try { ... } finally { debugPrint = original; }` inside the test body (not `addTearDown`, which runs after flutter_test's foundation-variable check). Inside: outcome `refuses`, subject `דיווח על טעות במוצר`, message `milk_is_missing`, tap. Then `logs.where((l) => l.contains('milk_is_missing') || l.contains('דיווח על טעות במוצר'))` → `isEmpty`.

Group `ContactScreen direct-contact section`:

11. `renders the hero intro card copy (CC1)`: keep today's test as is.
12. `one address row; no phone or hours rows (#707)`: `דואר אלקטרוני` and `kContactEmail` → `findsOneWidget`; `מוקד טלפוני`, `03-1234567`, `שעות פעילות`, `א'-ה' | 09:00-17:00` → `findsNothing`; `find.byIcon(Icons.phone_outlined)`, `find.byIcon(Icons.schedule_outlined)` → `findsNothing`.
13. `the address row opens a bare mailto: link`: `fake = installFakeUrlLauncher()`; tap `find.text('דואר אלקטרוני')`, `pumpAndSettle`; `fake.launched` → `['mailto:$kContactEmail']`.
14. `the address row shows the fallback when no mail app opens`: outcome `throws`; tap the row; `find.byKey(ContactScreen.mailFallbackKey)` → `findsOneWidget`.
15. `points product mistakes to "דווח על טעות" on the product page`: `find.text('טעות בפרטי מוצר? דווחו עליה בדף המוצר, בכפתור "דווח על טעות". כך הדיווח נשמר אצלנו יחד עם פרטי המוצר.')` → `findsOneWidget`.
16. `renders under the dark theme without exception (#294)`: today's test, with `find.text('פתח באפליקציית הדוא"ל')` instead of `שלח הודעה`.

Also append to `app/test/unit/services/contact_mail_test.dart` (add `import 'dart:io';`):

```dart
test('no app code asks whether a link can be opened (#707)', () {
  final hits = [
    for (final f in Directory('lib').listSync(recursive: true))
      if (f is File &&
          f.path.endsWith('.dart') &&
          f.readAsStringSync().contains('canLaunch'))
        f.path,
  ];
  expect(hits, isEmpty,
      reason: 'canLaunchUrl needs a <queries> entry on Android 11+');
});
```

Delete the old tests `shows in-place success state…`, `tab-host return resets the form…`, `requires a subject before submitting`, `shows format error for invalid email…`, `renders the three contact-method rows (CC2)`, `email and phone rows are tappable…`, `the existing form still renders below the new section` (all are replaced above).

- [ ] **Step 3: Run the tests and see them fail**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/widgets/screens/contact_screen_test.dart test/unit/utils/contact_form_validators_test.dart`
Expected: FAIL (fields, labels, fallback and `ContactScreen.mailFallbackKey` do not exist yet; the whitespace message test fails). Running `test/unit/services/contact_mail_test.dart` also fails the new guard test: it finds `lib/screens/contact_screen.dart`.

- [ ] **Step 4: Update `app/lib/utils/contact_form_validators.dart`**

Remove `nameRequired`, `emailInvalid`, `name`, `email` and the now-unused `validators.dart` import. `message` returns `messageRequired` when `value == null || value.trim().isEmpty`.

- [ ] **Step 5: Rewrite `app/lib/screens/contact_screen.dart`**

- Remove `kContactEmail` (now in `contact_mail.dart`), `kContactPhoneDisplay`, `kContactPhoneDial`, `kContactHours`, the `url_launcher` import, `_nameController`, `_emailController`, `_submitted`, `_returnHome`, `_buildNameField`, `_buildEmailField`, `_launchUri`, the `debugPrint`, and the `_ContactSuccessView` class. Import `../services/contact_mail.dart`, `../utils/app_toast.dart` and `package:flutter/services.dart` (Clipboard).
- Static copy on `ContactScreen`: `submitLabel`, `mailNote`, `productMistakeNote`, `mailUnavailableTitle`, `mailUnavailableBody`, `copyAddressLabel`, `addressCopied`, `copyFailed` (values: Global Constraints) and `mailFallbackKey`.
- State: `_formKey`, `_messageController` (disposed), `String? _selectedSubject`, `bool _opening = false`, `bool _mailUnavailable = false`, `final GlobalKey _fallbackAnchor = GlobalKey()`.
- Body column order: hero card; `SizedBox(height: AppSpacing.md)`; product-mistake note; `AppSpacing.lg`; contact section (heading `פרטי יצירת קשר` + the e-mail row only, `onTap: () => _openMail(buildContactMailUri())`); `AppSpacing.lg`; subject field; `AppSpacing.md`; message field; `AppSpacing.md`; mail note (`AppTypography.bodySm`, `cs.onSurfaceVariant`); `AppSpacing.md`; submit button (`onPressed: _opening ? null : _onSubmit`, label `ContactScreen.submitLabel`, same style as today); then, when `_mailUnavailable`, `SizedBox(height: AppSpacing.md)` + `KeyedSubtree(key: _fallbackAnchor, child: _MailFallbackCard(onCopy: _copyAddress))`.
- `Future<void> _onSubmit()`: validate, then `_openMail(buildContactMailUri(subject: _selectedSubject!, body: _messageController.text.trim()))`.
- `Future<void> _openMail(Uri uri)`: return if `_opening`; `setState(() => _opening = true)`; `final opened = await openContactMail(uri)`; return if `!mounted`; `setState(() { _opening = false; _mailUnavailable = !opened; })`; when not opened, in a post-frame callback `Scrollable.ensureVisible(_fallbackAnchor.currentContext!, duration: const Duration(milliseconds: 250))` if the context is not null. No logging anywhere. The form and typed text are never cleared.
- `Future<void> _copyAddress()`: `await Clipboard.setData(const ClipboardData(text: kContactEmail))`, then (if mounted) `AppToast.success(context, ContactScreen.addressCopied)`; `on PlatformException` → (if mounted) `AppToast.error(context, ContactScreen.copyFailed)`.
- `_ProductMistakeNote` (private `StatelessWidget`, `const`): container with `cs.surfaceContainerLowest`, radius 12, `cs.outlineVariant` border, padding `AppSpacing.md`; a `Row` with `Icon(Icons.info_outline, size: 24, color: cs.primary)`, `SizedBox(width: AppSpacing.sm)`, `Expanded(Text(productMistakeNote, style: AppTypography.bodyMd.copyWith(color: cs.onSurface)))`.
- `_MailFallbackCard` (private `StatelessWidget`, `key: ContactScreen.mailFallbackKey`): `Semantics(liveRegion: true)` around a container with `cs.errorContainer`, radius 12, padding `AppSpacing.md`; a stretched `Column`: title (`AppTypography.labelBold`, `cs.onErrorContainer`), `AppSpacing.xs`, body (`AppTypography.bodyMd`, `cs.onErrorContainer`), `AppSpacing.sm`, `Directionality(textDirection: TextDirection.ltr, child: SelectableText(kContactEmail, style: AppTypography.bodyMdBold.copyWith(color: cs.onErrorContainer)))`, `AppSpacing.sm`, `Align(alignment: AlignmentDirectional.centerStart, child: TextButton.icon(onPressed: onCopy, icon: const Icon(Icons.copy), label: Text(copyAddressLabel), style: TextButton.styleFrom(foregroundColor: cs.onErrorContainer, minimumSize: const Size(kMinInteractiveDimension, kMinInteractiveDimension))))`.
- Keep `_buildContactRow`, `_buildInputDecoration`, `_buildSubjectField`, `_buildMessageField`, `_buildHeroCard` as they are. Update the doc comments that mention the three rows or §5.5.

- [ ] **Step 6: Run the tests and see them pass**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/widgets/screens/contact_screen_test.dart test/unit/utils/contact_form_validators_test.dart test/unit/services/contact_mail_test.dart`
Expected: all pass (the guard test is green now).

- [ ] **Step 7: Run the screen's other host tests**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/a11y/ux_guidelines_test.dart test/theme/app_bar_title_alignment_test.dart test/widgets/screens/styled_title_app_bars_test.dart`
Expected: all pass (`contact-us` has no `skips:` entry; the new widgets must pass the tap-target, contrast and text-scale checks). If `ux_guidelines_test` flags the new widgets, fix the widget, never add a skip.

- [ ] **Step 8: Commit**

```bash
git -C <repo> add app/lib/screens/contact_screen.dart app/lib/utils/contact_form_validators.dart app/test/unit/utils/contact_form_validators_test.dart app/test/widgets/screens/contact_screen_test.dart app/test/unit/services/contact_mail_test.dart
git -C <repo> commit -m "fix(contact): open the mail app instead of claiming the message was sent (#707)" -m "The form keeps the subject and the message and opens the user's mail app with a mailto: link. When nothing opens, a card says so and offers the address to copy; the typed text stays. The name and e-mail fields, the phone and hours rows, the success view and the debugPrint of the form are gone." -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 3: Help center offers the AI assistant only when it is configured

**Files:**
- Modify: `app/lib/screens/help_center_screen.dart:6-17, 71-84`
- Test: `app/test/widgets/screens/tier3_user_destinations_test.dart` (group `HelpCenterScreen`, after the `contact button calls onContactTap` test)

**Interfaces:**
- Consumes: `AppServices.isIssueAiConfigured`, `AppServices.isGitHubIssueConfigured` (`app/lib/core/app_services.dart`), `AppServicesScope.of(context)` (`app/lib/core/app_services_scope.dart`), `E2EAppServices` (`app/lib/e2e/e2e_app_services.dart`, both getters true).
- Produces: `static bool assistantAvailable(AppServices services)` on `HelpCenterScreen`. `MainContainer` is not changed.

- [ ] **Step 1: Write the failing tests**

Add at file level (below `_wrap`): `class _NoAi extends E2EAppServices { @override bool get isIssueAiConfigured => false; }` and `class _NoGitHub extends E2EAppServices { @override bool get isGitHubIssueConfigured => false; }`, and `Widget _scoped(AppServices s, Widget child) => AppServicesScope(services: s, child: MaterialApp(home: child));`. Tests:

1. `the AI entry shows and works when the assistant is configured`: `_scoped(E2EAppServices(), HelpCenterScreen(onReportIssueTap: () => tapped = true))`; `find.text('דווח על תקלה או הצעה')` → `findsOneWidget`; tap it → `tapped` is true.
2. For `(name, services)` in `[('Gemini key', _NoAi()), ('GitHub token', _NoGitHub())]`: `the AI entry is hidden without the $name (#707)`: `_scoped(services, HelpCenterScreen(onReportIssueTap: () {}, onContactTap: () {}))`; `find.text('דווח על תקלה או הצעה')` → `findsNothing`; `find.text('פנה אלינו')` → `findsOneWidget`.

Imports to add: `package:app/core/app_services.dart`, `package:app/core/app_services_scope.dart`, `package:app/e2e/e2e_app_services.dart`.

- [ ] **Step 2: Run them and see the hidden-entry tests fail**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/widgets/screens/tier3_user_destinations_test.dart`
Expected: the two `is hidden` tests FAIL (the entry is shown whenever the callback is set).

- [ ] **Step 3: Implement**

Add `assistantAvailable(services) => services.isIssueAiConfigured && services.isGitHubIssueConfigured`, with a doc comment: the assistant needs `GEMINI_API_KEY` and `GITHUB_ISSUE_TOKEN` at build time; the store build gets neither, because anyone can read them out of an APK, so there the entry is hidden instead of leading to a "not configured" screen (#707). In `build`, `final showAssistant = onReportIssueTap != null && assistantAvailable(AppServicesScope.of(context));` and use it in place of `onReportIssueTap != null`. Update the `onReportIssueTap` field comment ("omitted when null or when the assistant is not configured").

- [ ] **Step 4: Run the tests and see them pass**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/widgets/screens/tier3_user_destinations_test.dart test/widgets/screens/default_title_app_bars_test.dart`
Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git -C <repo> add app/lib/screens/help_center_screen.dart app/test/widgets/screens/tier3_user_destinations_test.dart
git -C <repo> commit -m "fix(help): offer the AI report only in builds where it works (#707)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 4: Contact goldens

**Files:**
- Modify: `app/test/goldens/contact_golden_test.dart`
- Regenerate: `app/test/goldens/images/contact__form__{light,dark}__{phone,wide}.png`, `contact__validation_error__{light,dark}__phone.png`
- Create: `app/test/goldens/images/contact__mail_unavailable__{light,dark}__phone.png`
- Delete: `app/test/goldens/images/contact__success__{light,dark}__phone.png`
- Modify: `docs/testing/goldens.md:68`

**Interfaces:**
- Consumes: `ContactScreen.submitLabel`, `ContactScreen.mailFallbackKey` (Task 2), `installFakeUrlLauncher`, `FakeLaunchOutcome` (Task 1, import `'../helpers/fake_url_launcher.dart'`), `GoldenCase.prepare`/`arrange`, `settleGolden`.

- [ ] **Step 1: Update the golden test**

- Doc comment: spec `contact-us.md` (§4, §5.6); drop the success Stitch screen id and the `// divergence: #377` line (the state is gone by design).
- `tapSend` taps `find.text(ContactScreen.submitLabel)`.
- `validation_error`: unchanged except `ensureVisible(find.text('נא לבחור נושא'))`.
- Replace `success` with `GoldenCase('mail_unavailable', () => const ContactScreen(), variants: GoldenVariant.phoneThemes, prepare: () async { installFakeUrlLauncher(FakeLaunchOutcome.refuses); }, arrange: ...)`. `arrange`: `enterText(find.byType(TextFormField), 'שלום, מצאתי מוצר עם רשימת רכיבים חסרה.')`, `FocusManager.instance.primaryFocus?.unfocus()`, choose `תמיכה טכנית` in the dropdown (as the old `success` case did), `tapSend`, `settleGolden`, `ensureVisible(find.byKey(ContactScreen.mailFallbackKey))`, `settleGolden`.

- [ ] **Step 2: Check the Flutter version**

Run: `$HOME/development/flutter/bin/flutter --version`
Expected: `Flutter 3.47.7`. Any other version: stop and do not regenerate (see `docs/testing/goldens.md`).

- [ ] **Step 3: Delete the success baselines**

```bash
git -C <repo> rm app/test/goldens/images/contact__success__light__phone.png app/test/goldens/images/contact__success__dark__phone.png
```

- [ ] **Step 4: Regenerate**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test --update-goldens test/goldens/contact_golden_test.dart`
Expected: 8 tests pass; `git -C <repo> status --short app/test/goldens/images` lists only `contact__form__*` (4, modified), `contact__validation_error__*` (2, modified), `contact__mail_unavailable__*` (2, new) and the 2 deleted `contact__success__*`.

- [ ] **Step 5: Look at the new images**

Open `contact__form__light__phone.png`, `contact__mail_unavailable__light__phone.png` and `contact__mail_unavailable__dark__phone.png` with the Read tool. Check: one address row, no phone/hours rows, no name/e-mail fields, the product-mistake note, the mail note, the button reads `פתח באפליקציית הדוא"ל`; the fallback card is fully visible with title, body, LTR address and `העתק כתובת`; text is right-aligned, nothing overflows, the dark card is readable.

- [ ] **Step 6: Verify the baselines**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test --tags golden test/goldens/contact_golden_test.dart`
Expected: 8 pass.

- [ ] **Step 7: Update `docs/testing/goldens.md:68`**

`contact__{form,validation_error,success}` → `contact__{form,validation_error,mail_unavailable}` (count stays 8, inventory total stays 220).

- [ ] **Step 8: Commit**

```bash
git -C <repo> add app/test/goldens/contact_golden_test.dart app/test/goldens/images docs/testing/goldens.md
git -C <repo> commit -m "test(goldens): contact form without the fake success state (#707)" -m "contact__form__* (4) and contact__validation_error__* (2) regenerated, contact__mail_unavailable__* (2) added, contact__success__* (2) removed." -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 5: Suite D (CNT-01, CNT-02) describes the new behaviour

**Files:**
- Modify: `app/integration_test/support/suite_d/suite_d_url_launcher.dart`
- Modify: `app/test/e2e_fixtures/suite_d_harness_test.dart:101-118`
- Rewrite: `app/integration_test/support/pages/contact_page.dart`
- Modify: `app/integration_test/support/suite_d/suite_d_data.dart:20-25`
- Modify: `app/integration_test/support/suite_d/suite_d_shots.dart:104-118, 164-166`
- Modify: `app/integration_test/suite_d_test.dart:507-573` (group `Contact`)
- Modify: `app/test/e2e_fixtures/suite_d_manifest_test.dart:4, 69-72`
- Modify: `docs/testing/e2e-suite-d.md:16, 54-56, 62, 69`

**Interfaces:**
- Consumes: `kContactEmail` (`package:app/services/contact_mail.dart`), `ContactScreen.mailFallbackKey`, `ContactScreen.submitLabel` is NOT used here (the page object keeps its own literal, as today).
- Produces: `RecordingUrlLauncher recordUrlLaunches({bool launches = true})`; `RecordingUrlLauncher({this.launches = true})` records every URL and answers `launches`.

- [ ] **Step 1: Write the failing harness test**

In the `recordUrlLaunches` group of `suite_d_harness_test.dart`, add before the restore test:

```dart
test('a refusing recorder still records and answers "not launched"', () async {
  final rec = recordUrlLaunches(launches: false);
  expect(await launchUrl(Uri(scheme: 'mailto', path: 'a@example.com')), isFalse);
  expect(rec.launched, ['mailto:a@example.com']);
});
```

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/e2e_fixtures/suite_d_harness_test.dart`
Expected: FAIL (no `launches` parameter).

- [ ] **Step 2: Implement the recorder parameter**

`RecordingUrlLauncher({this.launches = true})`, `final bool launches;`, both launch overrides return `launches` after recording; `recordUrlLaunches({bool launches = true})` passes it on. Header comment: add that `launches: false` stands in for "no app can open this link" (the real Android plugin throws `ACTIVITY_NOT_FOUND`; the widget tests cover that path). Re-run Step 1's command: PASS.

- [ ] **Step 3: Rewrite the page object `contact_page.dart`**

Header comment: the contact sheet (`contact-us.md`), opened from the help center's "פנה אלינו" entry as a bottom sheet; it opens the mail app (#707). Remove `ContactField`, `returnHome`, `successTitle`, `successBody`, `returnHomeLabel`, `invalidEmailError`, `phoneRow`, `hoursRow`. Members:

```dart
static const emailRow = 'דואר אלקטרוני';
static const removedRows = ['מוקד טלפוני', 'שעות פעילות'];
static const submitLabel = 'פתח באפליקציית הדוא"ל';
static const subjectHint = 'בחר נושא';
static const productMistakeNote =
    'טעות בפרטי מוצר? דווחו עליה בדף המוצר, בכפתור "דווח על טעות". כך הדיווח נשמר אצלנו יחד עם פרטי המוצר.';
static const mailUnavailableTitle = 'לא הצלחנו לפתוח אפליקציית דוא"ל';
/// Removed by #707; must never show again.
static const oldSuccessTitle = 'ההודעה נשלחה בהצלחה!';
/// `contact-us.md` §5.3 inline error copy (subject, message).
static const specErrors = ['נא לבחור נושא', 'נא לכתוב הודעה'];
```

Keep `screen`, `form`, `text`, `tapRow`, `chooseSubject`, `submit`, `errorCount` as they are. Add `Finder get mailFallback` (descendant of `screen` by `ContactScreen.mailFallbackKey`) and `Future<void> enterMessage(String value)` (the one `TextFormField` in `screen`: ensureVisible, `settle`, `enterText`, `pump`).

- [ ] **Step 4: Data and shots**

- `suite_d_data.dart`: delete `contactName`, `contactEmail`, `contactBadEmail`; the comment above the remaining `contactSubject`/`contactMessage` becomes `CNT-02: the contact form values (contact-us.md §4.3).`
- `suite_d_shots.dart`: `cnt01Contact.description` → `'Contact sheet: one address row and the product-mistake note'`; `cnt02Errors.description` → `'Empty submit: two inline errors'`; replace `cnt02Success` with `cnt02MailOpened` (`id: 'CNT-02-mail-opened'`, `screen: 'contact-us'`, `description: 'Valid submit: mail app asked to open, the form stays'`) and add `cnt02MailUnavailable` (`id: 'CNT-02-mail-unavailable'`, `screen: 'contact-us'`, `description: 'No mail app: fallback card, typed text kept'`); `all` lists `cnt01Contact, cnt02Errors, cnt02MailOpened, cnt02MailUnavailable` in that place.
- `suite_d_manifest_test.dart`: delete the `contact e-mails are valid / invalid for the app validator` test and the then-unused `validators.dart` import. The case-id set stays as is.

- [ ] **Step 5: Rewrite the `Contact` group in `suite_d_test.dart`**

Add `import 'package:app/services/contact_mail.dart';`. Cases (all `_case`, persona `E2ePersona.peanutMilk`, opened with `help.open()` then `help.openContact()`):

```dart
_case('CNT-01 the contact sheet has one address row that opens mailto:, no '
    'phone or hours rows, and points product mistakes to the product page',
    (tester) async {
  final launches = recordUrlLaunches();
  // launch, open help center and contact sheet
  expect(contact.text(kContactEmail), findsOneWidget);
  for (final row in ContactPage.removedRows) {
    expect(contact.text(row), findsNothing, reason: row);
  }
  expect(contact.text(ContactPage.productMistakeNote), findsOneWidget);
  await _shot(tester, SuiteDShots.cnt01Contact);
  await contact.tapRow(ContactPage.emailRow);
  expect(launches.launched, ['mailto:$kContactEmail']);
  expect(contact.screen, findsOneWidget);
});

_case('CNT-02 the contact form validates on submit, then opens the mail app '
    'with the subject and message and claims nothing was sent', (tester) async {
  final launches = recordUrlLaunches();
  // launch, open
  await contact.submit();
  expect(contact.errorCount, 2);
  expect(launches.launched, isEmpty);
  await _shot(tester, SuiteDShots.cnt02Errors);
  await contact.chooseSubject(SuiteDData.contactSubject);
  await contact.enterMessage(SuiteDData.contactMessage);
  await contact.submit();
  final mail = Uri.parse(launches.launched.single);
  expect(mail.scheme, 'mailto');
  expect(mail.path, kContactEmail);
  expect(mail.queryParameters, {
    'subject': SuiteDData.contactSubject,
    'body': SuiteDData.contactMessage,
  });
  expect(contact.form, findsOneWidget);
  expect(contact.text(ContactPage.oldSuccessTitle), findsNothing);
  expect(contact.text(SuiteDData.contactMessage), findsOneWidget);
  await _shot(tester, SuiteDShots.cnt02MailOpened);
});

_case('CNT-02 (mail unavailable) a launch nothing can open shows the '
    'fallback card and keeps the typed text', (tester) async {
  final launches = recordUrlLaunches(launches: false);
  // launch, open, chooseSubject, enterMessage, submit
  expect(launches.launched, hasLength(1));
  await pumpUntilFound(tester, contact.mailFallback);
  expect(contact.text(ContactPage.mailUnavailableTitle), findsOneWidget);
  expect(contact.text(SuiteDData.contactMessage), findsOneWidget);
  expect(contact.text(ContactPage.oldSuccessTitle), findsNothing);
  await _shot(tester, SuiteDShots.cnt02MailUnavailable);
});
```

`CNT-02 (copy)` stays as it is (it loops over the two-item `specErrors`). Update the file header line 5 only if it lists shot ids (it lists case ids: leave it).

- [ ] **Step 6: Analyze and run the host-side Suite D tests**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter analyze`
Expected: `No issues found!` (the whole package, so `integration_test/` is checked too).

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test test/e2e_fixtures`
Expected: PASS.

- [ ] **Step 7: Run Suite D on the web, if a private stack can be started**

Only if `docker info` works on this machine and you can use a stack of your own: follow `docs/testing/e2e-suite-d.md` §6 (scratch copy of `<repo>/supabase` with ports moved to `57xxx`, `SUPABASE_WORKDIR`, `E2E_ENV_FILE`, `E2E_ARTIFACTS_ROOT`, `E2E_CHROMEDRIVER_PORT`), then from `<repo>`: `scripts/e2e/run.sh web --keep suite_d_test.dart`. Expected: CNT-01, CNT-02, CNT-02 (mail unavailable) and CNT-02 (copy) pass. Stop only the stack you started. If this cannot run here (no Docker, no chromedriver, or inside the `docker/` container without a host stack), skip it and say so in the PR body; the nightly E2E run covers it.

- [ ] **Step 8: Update `docs/testing/e2e-suite-d.md`**

- Line 16: `` `RecordingUrlLauncher`, `recordUrlLaunches()` `` → `` `RecordingUrlLauncher`, `recordUrlLaunches({launches})` ``.
- Replace rows 54-56 with:

```markdown
| CNT-01 | `peanutMilk` | One address row (`kContactEmail`), no phone or hours rows, the product-mistake note; the row asks the platform to launch `mailto:<address>` (contact-us §4.2, §4.5, §5.7) | run |
| CNT-02 | `peanutMilk` | Empty submit: two inline errors (subject, message) and no launch; valid form: one `mailto:` launch with the subject and message, the form stays, nothing says the message was sent (contact-us §5.3, §5.4, §5.5) | run |
| CNT-02 (mail unavailable) | `peanutMilk` | The recorder answers "not launched": the mail-unavailable card shows and the typed message stays (contact-us §5.6) | run |
| CNT-02 (copy) | `peanutMilk` | Inline errors use the §5.3 copy | run |
```

- Line 62 (CNT-01 bullet): append `` `recordUrlLaunches(launches: false)` answers "not launched" instead, for CNT-02 (mail unavailable). On Android the real plugin throws `ACTIVITY_NOT_FOUND` there; the widget tests cover that path. ``
- Line 69: replace the whole bullet with `- **No contact success state (#707).** The app only opens the user's mail app and cannot know whether the mail was sent, so CNT-02 asserts that nothing claims it was. `contact-us.md` §5.5 and §7.3/§7.4 now agree.`

- [ ] **Step 9: Commit**

```bash
git -C <repo> add app/integration_test app/test/e2e_fixtures docs/testing/e2e-suite-d.md
git -C <repo> commit -m "test(e2e): CNT-01 and CNT-02 check the mail app hand-off (#707)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 6: Spec and tracker (A6)

**Files:**
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/contact-us.md`
- Modify: `docs/superpowers/specs/2026-05-19-stitch-screens/index.md` (lines 41, 83, 113, 122 only)

- [ ] **Step 1: Rewrite the affected sections of `contact-us.md`**

- §1 (lines 9-14): replace the paragraph and goals with:

```markdown
The Contact Us screen gives users one working way to reach the team: their own mail app. It is opened as a bottom sheet from the help center's "פנה אלינו" entry and from Settings. There is no authentication requirement. The app has no server that receives messages (#707), so the form only prepares a mail: the user sends it from the mail app, and the app never says that a message was sent.

Goals:
- Show the one support address, `kContactEmail` in `app/lib/services/contact_mail.dart` (a placeholder until the maintainer gives the real address on #634).
- Let the user choose a subject and write a message, then open their mail app with the address, subject and message filled in.
- When no mail app opens, say so in Hebrew and let the user copy the address; keep what they typed.
- Send product mistakes to "דווח על טעות" on the product page, which stores the report (#509).
- Maintain the app's Medical-Blue Clinical Clarity RTL aesthetic and Hebrew-first copy.
```

- §2 tree (lines 25-42): hero card; product-mistake note (§4.5); contact methods section with only `Contact method row — Email`; message form section with `DropdownButtonFormField — Subject`, `TextField (multiline) — Message`, `Mail-app note (§4.4)`, `PrimaryButton — "פתח באפליקציית הדוא"ל"`, `Mail-unavailable card (§5.6, only after a failed open)`; NavigationBar. §2.2 line 57: "above three rows" → "above one row".
- §3 table: row 4 → `| 4 | ContactMethodRow × 1 | Email only (§4.2); the phone and hours rows were removed (#707) | — |`; delete rows 5 and 6 (full name, e-mail); row 9 label → `"פתח באפליקציית הדוא"ל"`; add `| 10 | Product-mistake note | §4.5 | — |` and `| 11 | Mail-unavailable card | §5.6 | — |`.
- §4.2: intro "Three rows" → "One row"; delete the Phone and Hours table rows; replace line 130 with "The email row opens the mail app with a bare `mailto:` link (§5.7). The phone and opening-hours rows of the Stitch art are not shown: the number and hours were placeholders (#707)."
- §4.3 table: delete the `שם מלא` and `דואר אלקטרוני` rows; the `הודעה` validation → "Required; not only spaces".
- §4.4: label **"פתח באפליקציית הדוא"ל"**; add: "Above the button, the note **"ההודעה תיפתח באפליקציית הדוא"ל שלכם, ותישלח רק כשתלחצו שם על שליחה."** (Inter Regular 12-13 pt, `onSurfaceVariant`)." Replace the Disabled/Loading lines with "Disabled while the platform answers the open request; no spinner."
- New §4.5 Product-mistake note: card `surfaceContainerLowest`, radius 12, `outlineVariant` border, `info_outline` 24 pt in primary, copy **"טעות בפרטי מוצר? דווחו עליה בדף המוצר, בכפתור "דווח על טעות". כך הדיווח נשמר אצלנו יחד עם פרטי המוצר."**
- §5.3: delete the `שם מלא` and `דואר אלקטרוני` copy examples.
- §5.4 → "Opening the mail app": with valid fields, the app builds `mailto:<address>?subject=<subject>&body=<message>` (percent-encoded, spaces as `%20`, message trimmed) and asks the platform to open it directly, without first asking whether it can (on Android 11+ that check needs a `<queries>` manifest entry and answered false, #707). The form and the typed text stay; nothing says the message was sent.
- §5.5 → "Success state — removed (#707)": the app cannot know whether the user sent the mail, so there is no success state. The Stitch success art (`e2e5fe4d593948bf8083412afe865a2c`) is not followed, on purpose.
- §5.6 → "Mail app unavailable": when the platform reports that nothing opened (it answers false or throws), a card (`errorContainer` / `onErrorContainer`, radius 12) appears below the button and scrolls into view: title **"לא הצלחנו לפתוח אפליקציית דוא"ל"**, body **"אפשר להעתיק את הכתובת ולשלוח לנו את ההודעה מכל תיבת דוא"ל. מה שכתבתם נשאר בטופס."**, the address as selectable LTR text, and a **"העתק כתובת"** button that copies it and shows the success toast **"הכתובת הועתקה"** (on a clipboard error, the error toast **"לא הצלחנו להעתיק. אפשר לסמן את הכתובת ולהעתיק אותה."**). The subject and message stay. The card goes away after a later open succeeds. On the web the browser always reports success, so the card does not appear there.
- §5.7: "Email row tap → opens a bare `mailto:<address>` the same way (§5.4); on failure the §5.6 card appears. There are no phone or hours rows."
- §6.1 code block: fields `_formKey`, `_messageController`, `String? _selectedSubject`, `bool _opening`, `bool _mailUnavailable`.
- §6.3: replace the code block with one sentence: validate, then `openContactMail(buildContactMailUri(subject: _selectedSubject!, body: _messageController.text.trim()))`; `_mailUnavailable = !opened`; nothing is logged.
- §6.4 → "Mail helpers": no `ContactService`; `app/lib/services/contact_mail.dart` holds `kContactEmail`, `buildContactMailUri({String? subject, String? body})` and `openContactMail(Uri) → Future<bool>` (false when the platform answers false, throws `PlatformException` or has no plugin).
- §6.5: replace the code block with "Both the row and the form use `openContactMail`; `canLaunchUrl` is never called (a host test greps `lib/` for it)."
- §7.3 → "Submit endpoint — resolved by #707": no backend; the form opens the user's mail app (§5.4). This replaces both the earlier "בקרוב" toast and the §5.5 success state, which contradicted each other.
- §7.4 → "Success state — removed by #707 (§5.5)."
- §7.7: leave the 2026-05-24 history table as it is.

- [ ] **Step 2: Update `index.md`, only these four lines**

- Line 41 (`contact-us`): replace `E2E CNT-02 (copy) un-skipped)` with `E2E CNT-02 (copy) un-skipped; 2026-12-27 #707: the form (נושא + הודעה only) opens the user's mail app with a mailto: link to the single address constant and never claims a message was sent; a failed open shows a Hebrew card with a copyable address and keeps the typed text; the phone and hours rows and the name and e-mail fields are gone; a note sends product mistakes to "דווח על טעות"; §1–§7 updated, the §5.5 vs §7.3/§7.4 contradiction removed)`. Then replace `(goldens regenerated) | \`5a9bc40c` with `(goldens regenerated); #707: the art's phone and hours rows, name and e-mail fields and success view are dropped on purpose, goldens contact__{form,validation_error} regenerated and contact__mail_unavailable added | \`5a9bc40c`.
- Line 83 (AI Feedback): replace `Reached from Help Center via \`onReportIssueTap\`.` with `Reached from Help Center via \`onReportIssueTap\`, shown only when both keys were given at build time (\`HelpCenterScreen.assistantAvailable\`, #707; the store build gets neither).`
- Line 113 (`contact-us — success state`): replace the whole row with:

```markdown
| contact-us — success state | `contact-us.md §5.5` | ✓ | ◐ | ✗ (removed by #707, 2026-12-27: the app only opens the user's mail app and cannot know whether the mail was sent, so it shows no success state; §5.5 records the removal; golden `contact__success` replaced by `contact__mail_unavailable`) | — | — | `e2e5fe4d593948bf8083412afe865a2c` (not followed, by design, #707) |
```

- Line 122 (`HelpCenterScreen`): replace `built from \`ProductVerdict.uncheckedLabel\` + \`uncheckedPageNote\`)` with `built from \`ProductVerdict.uncheckedLabel\` + \`uncheckedPageNote\`; #707: the "דווח על תקלה או הצעה" entry shows only when \`GEMINI_API_KEY\` and \`GITHUB_ISSUE_TOKEN\` were both given at build time, so the store build, which gets neither, no longer offers an assistant that cannot work)`. If that text occurs more than once on the line, use the first occurrence in the V-Spec cell.

- [ ] **Step 3: Check the docs**

Run: `git -C <repo> diff --stat docs/superpowers/specs/2026-05-19-stitch-screens/index.md`
Expected: 1 file, 4 lines changed (4 insertions, 4 deletions).

Run: `git -C <repo> grep -n -e "allergycare" -e "03-1234567" -- docs/superpowers/specs/2026-05-19-stitch-screens/contact-us.md`
Expected: no `03-1234567`; `allergycare` only where the spec names the current placeholder (§4.2 table value), nowhere in a code block.

Run: `git -C <repo> grep -n --untracked -e "/hom[e]/" -- docs`
Expected: prints nothing.

- [ ] **Step 4: Commit**

```bash
git -C <repo> add docs/superpowers/specs/2026-05-19-stitch-screens/contact-us.md docs/superpowers/specs/2026-05-19-stitch-screens/index.md
git -C <repo> commit -m "docs(spec): contact opens the mail app; no success state (#707)" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 7: Full verification, Android debug build, drift check, PR, issue (A7–A9)

- [ ] **Step 1: Dependencies**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter pub get`
Expected: `Got dependencies!` and no change to `pubspec.lock` (`git -C <repo> status --short app/pubspec.lock` prints nothing).

- [ ] **Step 2: Analyze**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter analyze lib test`
Expected: `No issues found!`

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter analyze`
Expected: `No issues found!` (also covers `integration_test/`).

- [ ] **Step 3: All tests**

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test --exclude-tags golden`
Expected: all pass.

Run: `env -C <repo>/app $HOME/development/flutter/bin/flutter test --tags golden`
Expected: all pass (224 tests).

- [ ] **Step 4: No user text in logs, no stale copy in app code**

Run: `git -C <repo> grep -n -e "debugPrint" -e "print(" -- app/lib/screens/contact_screen.dart app/lib/services/contact_mail.dart`
Expected: prints nothing.

Run: `git -C <repo> grep -n -e "allergycare" -- app/lib`
Expected: exactly one line, `app/lib/services/contact_mail.dart` (the constant).

Run: `git -C <repo> grep -n -e "ההודעה נשלחה" -e "1234567" -e "09:00-17:00" -- app/lib app/integration_test`
Expected: only `ContactPage.oldSuccessTitle` in `app/integration_test/support/pages/contact_page.dart` (and no `1234567` from the contact screen; unrelated barcodes such as `7290001234567` in other files are fine).

- [ ] **Step 5: Android debug build**

Run (timeout 600000 ms): `env -C <repo>/app $HOME/development/flutter/bin/flutter build apk --debug`
Expected: `✓ Built build/app/outputs/flutter-apk/app-debug.apk`. (Release-mode builds are not run by the agent.)

Run: `find <repo>/app/build/app/intermediates -name AndroidManifest.xml -path "*merged_manifest*"`
Then run `grep -c "<queries" <that file>` on the debug merged manifest it lists.
Expected: record the count in the PR body. The app needs no `<queries>` entry: it never asks whether a link can be opened and handles a failed launch.

- [ ] **Step 6: Drift check (A7)**

Run: `git -C <repo> fetch origin`
Run: `git -C <repo> log origin/master..HEAD --oneline`
Expected: only this branch's commits (the plan commit and the Task 1-6 commits). Any other commit → stop and return `STOPPED foreign commits on the branch`.

- [ ] **Step 7: Push and open the PR (A8)**

Run: `git -C <repo> push -u origin agent/issue-707-contact-mail-app`

Write the PR body to a scratch file, then run `gh pr create --repo Maortz/allergy-detector --base master --head agent/issue-707-contact-mail-app --title "fix(contact): open the mail app instead of claiming the message was sent (#707)" --body-file <that file>`. Body, in this order:

1. `Closes #707`
2. **Placeholder still in use:** `kContactEmail` (`app/lib/services/contact_mail.dart`) is still `support@allergycare.co.il`, whose domain does not exist. The maintainer has not given the real address on #634 yet. Mail sent through the app goes nowhere until that one line is changed. Do not ship a store build before that.
3. Summary of changes (one bullet per Task 1-6), including: no `<queries>` added and `AndroidManifest.xml` untouched (the code launches directly and handles the failure); help center hides "דווח על תקלה או הצעה" unless both keys were given at build time.
4. Goldens changed (by name): `contact__form__{light,dark}__{phone,wide}`, `contact__validation_error__{light,dark}__phone` regenerated; `contact__mail_unavailable__{light,dark}__phone` added; `contact__success__{light,dark}__phone` removed.
5. Results: analyze (both commands), `flutter test --exclude-tags golden`, `--tags golden`, `flutter build apk --debug`, the merged-manifest `<queries>` count, and whether Suite D ran on the web (Task 5 Step 7) or why not.
6. **Maintainer checklist (real Android release build; the agent has no emulator or release build):**
   - [ ] On a device with Gmail: choose a subject, write a message with Hebrew, spaces, `&` and a line break, tap "פתח באפליקציית הדוא"ל": the mail app opens with the address, subject and message exactly as typed; nothing in the app says the message was sent.
   - [ ] The "דואר אלקטרוני" row opens the mail app with the address.
   - [ ] With every mail app disabled: the card "לא הצלחנו לפתוח אפליקציית דוא"ל" appears, "העתק כתובת" copies the address, the typed text is still in the form.
   - [ ] `adb logcat` while sending shows no name, address, subject or message text.
   - [ ] The help center in the release APK has no "דווח על תקלה או הצעה".
   - [ ] After #634 gives the address: change `kContactEmail`, regenerate `contact__*` goldens.
7. Expected conflicts: `index.md` (other open PRs edit other rows; keep both sides).
8. Footer line: `🤖 Generated with [Claude Code](https://claude.com/claude-code)`

- [ ] **Step 8: Comment on the issue and release the claim (A9)**

Run: `gh issue comment 707 --repo Maortz/allergy-detector --body "PR: <PR url>. The contact form now opens the mail app; the support address is still the placeholder until #634 gives the real one."`
Run: `gh issue edit 707 --repo Maortz/allergy-detector --remove-label agent-in-progress`

---

## Risks

- **Placeholder address.** The real address is not on #634 yet. The PR ships the placeholder and says so first in the body; one constant changes later (plus regenerated `contact__*` goldens, since the address is drawn).
- **Web reports success for `mailto:` even without a mail handler**, so the fallback never shows on the web. Accepted and documented in `contact-us.md` §5.6.
- **iOS** needs no `LSApplicationQueriesSchemes` entry: that is only for `canOpenURL`, which the app no longer calls; `launchUrl` answers false when nothing opens, and the fallback covers it.
- **Shared hotspot files.** `index.md`: open PRs #718, #716, #711, #697, #696, #695, #694 and #691 edit other rows (#716 edits the settings-profile row two lines above `contact-us`); no PR edits lines 41, 83, 113 or 122, so a conflict is unlikely; if one happens, keep both sides. `AndroidManifest.xml` (PR #717) and `main_container.dart` (PRs #695, #691) are deliberately not changed. No open PR touches the contact screen, the help center, the `contact__*` goldens, the Suite D files, `e2e-suite-d.md`, `goldens.md`, `ux_guidelines_test.dart` or `ux_known_issues.dart` (checked 2026-12-27).
- **Very long messages** make long `mailto:` links. Android intents and Gmail accept them; no length limit is added.
- **`ux_guidelines_test`** checks the screen at larger text scales; the new note, mail note and fallback card use `Expanded`/`Column` text, so they wrap. If a check fails, fix the widget; do not add a skip.
