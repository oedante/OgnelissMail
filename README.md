# Ogneliss Mail

**English** · [Русский](README.ru.md)

**All your mail, calendars, contacts and tasks in one free app.** Works with
Microsoft Exchange, Gmail, Outlook.com, Yandex, Mail.ru, iCloud and any other
IMAP mailbox. Open source, no ads, no subscription.

### Get the app

**[Google Play](https://play.google.com/store/apps/details?id=com.ogneliss.mail)** · **[App Store](https://apps.apple.com/app/ogneliss-mail/id6822718339)** · **[RuStore](https://www.rustore.ru/catalog/app/com.ogneliss.mail)** · **[APK, Windows, macOS, Linux](https://github.com/oedante/OgnelissMail/releases/latest)**

<p align="center">
  <img src="docs/screenshots/en/mail.webp" width="200" alt="Work and personal mail in one list">
  <img src="docs/screenshots/en/message.webp" width="200" alt="An open message with attachments">
  <img src="docs/screenshots/en/calendar.webp" width="200" alt="Calendar: meetings and tasks together">
  <img src="docs/screenshots/en/my-day.webp" width="200" alt="My day: tasks and meetings for today">
</p>
<p align="center">
  <img src="docs/screenshots/en/menu.webp" width="200" alt="Side menu with Favorites tiles">
  <img src="docs/screenshots/en/tasks.webp" width="200" alt="Tasks">
  <img src="docs/screenshots/en/dark.webp" width="200" alt="Mail list in the dark theme">
</p>
<p align="center">
  <img src="docs/screenshots/en/desktop.webp" width="820" alt="Mail on a computer: folders, list and message side by side">
</p>

<p align="center"><sub>Demo data.</sub></p>

## What it does

- **Every mailbox in one place.** Read work and personal mail in one list or
  separately. Sign in with OAuth where the provider supports it, or with an
  app password.
- **Made for work with Exchange.** Meeting invitations and replies, the
  organisation address book, automatic replies, shared and delegated
  mailboxes, server rules, tasks and notes, device policies.
- **The whole mailbox within reach.** Search covers the device and the
  server, back to your oldest messages. New mail arrives by push where the
  server supports it.
- **Your day on one screen.** My Day puts meetings and tasks together. Snooze
  a message, track a reply, assign a task by email, add home screen widgets.
- **Comfortable writing.** Undo send, scheduled sending, templates and
  signatures. Choose the font of your messages, including your own TTF or OTF
  files.
- **Translation on the device.** Message text is not sent to the internet
  (Android, iOS 18, macOS 15, Windows).
- **Fits your habits.** Choose the buttons, swipes and side menu tiles. Light,
  dark and high-contrast themes, 27 interface languages.
- **Protection.** Encrypted storage, PIN and biometric lock, S/MIME, warnings
  about phishing and external senders, tracker blocking.
- **Encrypted archive.** Keep messages with attachments, meetings, tasks and
  contacts on the device, search them and copy them to another device.

## Download

| Platform | Where |
|---|---|
| Android | [Google Play](https://play.google.com/store/apps/details?id=com.ogneliss.mail) · [RuStore](https://www.rustore.ru/catalog/app/com.ogneliss.mail) · [APK on GitHub Releases](https://github.com/oedante/OgnelissMail/releases/latest) |
| iPhone and iPad | [App Store](https://apps.apple.com/app/ogneliss-mail/id6822718339) |
| Windows, macOS, Linux (preview) | [GitHub Releases](https://github.com/oedante/OgnelissMail/releases/latest) |

Website: https://ogneliss.ru/mail/

Android APKs come in three variants; `arm64-v8a` fits almost every modern
phone. Files on GitHub Releases are built by GitHub Actions from a tagged
commit, with `SHA256SUMS.txt` and build provenance attestations.

**Windows:** Windows 10 or 11, 64-bit. Windows 7 and 8 are not supported: the
app's framework (Flutter, since 3.24) needs system functions that Windows 7
does not have — the app stops at launch with "The procedure entry point
GetHostNameW could not be located in the dynamic link library WS2_32.dll" —
and the email viewer (WebView2) and translation need Windows 10.

## Don't trust us, verify

An email client sees your most private correspondence, so nothing here asks
you to take our word for it: every claim can be checked in this repository.

- **Open source.** The app, the mail engine and both servers are here, under
  the Apache License 2.0.
- **Direct connection.** Mail travels between your device and your mail
  server; it never passes through Ogneliss servers.
- **Local-first.** Mail is stored on the device in an encrypted database.
- **No ads, no analytics.** No advertising or tracking SDKs and no crash
  reporters. One thing to know: on Android, translation uses Google ML Kit
  by default, which sends Google its own usage metrics, but not your text;
  Settings → Mail → Translation has an engine without Google (Bergamot by Mozilla).
- **Free.** No subscriptions, no premium tier, no paid features.

| Claim | Where to look |
|---|---|
| No ads, analytics or tracking | `pubspec.yaml` and `android/app/build.gradle.kts` — the complete dependency list |
| Mail goes straight to your server | `packages/mail_engine` — Exchange ActiveSync, EWS, Microsoft Graph (Exchange Online), IMAP/SMTP; `lib/core/network` — HTTP clients and certificate checks |
| Encrypted local storage | `lib/data/database/app_database.dart` — SQLite3 Multiple Ciphers; the key is kept in the OS secure storage |
| What the author's servers do | `server/oauth-proxy` (OAuth code exchange: the code is valid for 2 minutes, tokens are kept in memory only and removed once handed over or shortly after that time; sender logos (BIMI): DNS and logo lookup by sender domain only, domains are not logged), `server/push-relay` (empty "check mail" signals for iPhone and, via Firebase Cloud Messaging, Android; the device identifier is removed after 30 days without contact) and `server/weather-proxy` (only if you turn weather on: place coordinates rounded to about a kilometre and the city name you search for; not logged); [privacy policy, section 6](https://ogneliss.ru/mail/privacy#oauth) |
| Dictating a message or a task | When the phone can't recognise speech by itself, the app asks for consent for that mailbox, and the audio goes to the phone's recognition service (Google or another one on Android, Apple on iPhone) — `lib/services/speech`; without consent, online dictation stays off |
| Release files | GitHub Actions builds them from a tagged commit with a public log; each file has a signed build provenance attestation: `gh attestation verify <file> --repo oedante/OgnelissMail`, checksums in `SHA256SUMS.txt` |

The Google Play and App Store builds are made from the same code with the
author's signing keys and OAuth client IDs, which are not in this repository,
so they cannot be compared byte for byte.

## Supported protocols

| Protocol | What it is used for |
|---|---|
| **Exchange ActiveSync** (EAS 14.1, 16.0, 16.1) | Mail, calendar, contacts, tasks and notes; push; device policies and remote wipe |
| **Exchange Web Services** (EWS) | Mail, calendar, contacts, tasks and notes on Exchange 2013 and later; streaming notifications; organisation address book, MailTips, server rules, automatic replies |
| **Microsoft Graph** | Exchange Online: directory, MailTips, server rules |
| **IMAP** with IDLE and NOTIFY | Any IMAP mailbox — Gmail, Outlook.com, Yandex, Mail.ru, iCloud and others — with instant new-mail push |
| **SMTP** | Sending mail for IMAP mailboxes |
| **CalDAV / CardDAV** | Calendars and contacts (Google, iCloud, Yandex, Nextcloud…) |
| **OAuth 2.0** | Sign-in without a password where the provider supports it; app passwords otherwise |
| **S/MIME** | Signed and encrypted messages |

## Building

Requirements: Flutter (stable), Android SDK / Xcode as needed.

```bash
flutter pub get
dart run build_runner build --delete-conflicting-outputs
flutter run --dart-define-from-file=config/dart_defines.json
```

`config/dart_defines.json` holds your own OAuth client IDs and server
addresses and is not part of the repository; see `docs/guides/OAUTH_SETUP.md`
and `docs/guides/QUICKSTART.md`. Platform guides: `docs/guides/`. Releasing
your own version under your own name: `docs/guides/OWN_VERSION.md`.

Interface strings live in `assets/l10n/<code>.xml`; tool: `tool/l10n/l10n.py`.

## License

Apache License 2.0 — see [LICENSE](LICENSE) and [NOTICE](NOTICE). The name
and icon are not covered by the license: [TRADEMARKS.md](TRADEMARKS.md).
Third-party components, Exchange protocols and app store builds:
[docs/LICENSING.md](docs/LICENSING.md).

Exchange protocols are implemented from Microsoft Open Specifications
(MS-ASCMD, MS-ASWBXML, MS-OXWS… ). Microsoft's Interoperability Principles
patent pledge for open source developers covers non-commercial distribution
of open source implementations of these specifications. Ogneliss Mail is
distributed free of charge: no paid version, subscriptions, in-app purchases
or ads. If you distribute a modified version commercially, the pledge does
not cover that distribution.

## Contributing

Issues and pull requests are welcome. By contributing you agree that your
contribution is licensed under the Apache License 2.0. Please report
security issues privately (see [SECURITY.md](SECURITY.md)).
