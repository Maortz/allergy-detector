# What the app keeps on the phone

Written for the privacy policy (#634). Issue #709.

## What is stored

The app saves these on the phone:

- The allergen profile: the selected allergens, the name, the email, and whether onboarding is done.
- The scan history.
- The favorites.
- A search cache.
- The notification preferences.
- The sign-in session (the Supabase tokens).

All of it is in the app's private storage (`SharedPreferences`), not on a server. The only exception is what the account itself holds on the server.

## Android: no backup, no phone-to-phone copy

Since #709 the app opts out of Android backup. Nothing it stores goes into the user's Google backup, and Android's direct phone-to-phone transfer does not copy it.

- `android:allowBackup="false"` on `<application>` in `app/android/app/src/main/AndroidManifest.xml` turns backup off.
- `res/xml/data_extraction_rules.xml` covers Android 12 and newer: its `<cloud-backup>` and `<device-transfer>` sections exclude everything. On these versions `allowBackup="false"` alone does not stop a phone-to-phone transfer.
- `res/xml/backup_rules.xml` covers Android 11 and older: it excludes everything, in case backup is ever turned back on.

`app/test/tool/android_backup_config_test.dart` fails when any of this goes missing.

## What the user sees

- A new phone, or the app installed again after it was removed, starts with onboarding: no allergens, no name, not signed in. The user selects the allergens again.
- An old allergen list can never come back.
- An app update (installing over the existing app) keeps the profile, the history and the favorites.
- Removing the app deletes everything it stored on the phone.

Keeping the allergen list when changing phones is not offered. If it is added later, it must be a visible choice that asks the user to confirm the restored list.

## Not covered

- iOS is not changed by #709. The app's preferences there live in `NSUserDefaults` (`Library/Preferences`), which iCloud and computer backups include. This needs its own decision before an iOS release.
- Web stores the same data in the browser's local storage, which stays in that browser.
