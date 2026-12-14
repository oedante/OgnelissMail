# Ogneliss Mail

**English** · [Русский](README.ru.md)

**Open-source email you can verify.** Mail, calendar, contacts and tasks for
Microsoft Exchange (ActiveSync and EWS) and IMAP/SMTP mailboxes, with
CalDAV/CardDAV calendars and contacts. Android, iPhone and iPad; Windows,
macOS and Linux builds are in preview.

> **Don't trust us — verify.** An email client sees your most private
> correspondence, so nothing below asks you to take our word for it: every
> claim can be checked in this repository.

<p align="center">
  <img src="docs/screenshots/phone-mail.png" width="200" alt="Mail list">
  <img src="docs/screenshots/phone-message.png" width="200" alt="Message">
  <img src="docs/screenshots/phone-calendar.png" width="200" alt="Calendar">
  <img src="docs/screenshots/phone-my-day.png" width="200" alt="My Day">
</p>
<p align="center">
  <img src="docs/screenshots/phone-contacts.png" width="200" alt="Contacts">
  <img src="docs/screenshots/phone-tasks.png" width="200" alt="Tasks">
  <img src="docs/screenshots/desktop-mail.png" width="560" alt="Mail on a computer: folders, list and message side by side">
</p>

<p align="center"><sub>Interface in Russian; the app speaks 27 languages. Demo data.</sub></p>

## Download

| Platform | Where |
|---|---|
| Android | [Google Play](https://play.google.com/store/apps/details?id=com.ogneliss.mail) · [RuStore](https://www.rustore.ru/catalog/app/com.ogneliss.mail) · [APK on GitHub Releases](https://github.com/oedante/OgnelissMail/releases/latest) |
| iPhone and iPad | [App Store](https://apps.apple.com/app/ogneliss-mail/id6822718339) |
| Windows, macOS, Linux (preview) | [GitHub Releases](https://github.com/oedante/OgnelissMail/releases/latest) |

Website: https://ogneliss.ru/mail/

Files on GitHub Releases are built by GitHub Actions from a tagged commit,
with `SHA256SUMS.txt` and build provenance attestations. Android APKs come in
three variants — `arm64-v8a` fits almost every modern phone.

**Windows:** Windows 10 or 11, 64-bit. Windows 7 and 8 are not supported: the
app's framework (Flutter, since 3.24) needs system functions that Windows 7
does not have — the app stops at launch with "The procedure entry point
GetHostNameW could not be located in the dynamic link library WS2_32.dll" —
and the email viewer (WebView2) and translation need Windows 10.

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

## Principles

- **Open source.** The app, the mail engine and both servers are here, under
  the Apache License 2.0.
- **Direct connection.** Mail travels between your device and your mail
  server; it never passes through Ogneliss servers.
- **Local-first.** Mail is stored on the device in an encrypted database.
- **No ads, no analytics.** No advertising or tracking SDKs, no telemetry, no
  crash reporters.
- **Free.** No subscriptions, no premium tier, no paid features.

## Verify it yourself

| Claim | Where to look |
|---|---|
| No ads, analytics or tracking | `pubspec.yaml` and `android/app/build.gradle.kts` — the complete dependency list |
| Mail goes straight to your server | `packages/mail_engine` — Exchange ActiveSync, EWS, Microsoft Graph (Exchange Online), IMAP/SMTP; `lib/core/network` — HTTP clients and certificate checks |
| Encrypted local storage | `lib/data/database/app_database.dart` — SQLite3 Multiple Ciphers; the key is kept in the OS secure storage |
| What the author's servers do | `server/oauth-proxy` (OAuth code exchange, tokens kept in memory for at most 2 minutes; sender logos (BIMI): DNS and logo lookup by sender domain only, domains are not logged) and `server/push-relay` (empty "check mail" signals for iPhone and, via Firebase Cloud Messaging, Android); [privacy policy, section 6](https://ogneliss.ru/mail/privacy#oauth) |
| Release files | GitHub Actions builds them from a tagged commit with a public log; each file has a signed build provenance attestation: `gh attestation verify <file> --repo oedante/OgnelissMail`, checksums in `SHA256SUMS.txt` |

The Google Play and App Store builds are made from the same code with the
author's signing keys and OAuth client IDs, which are not in this repository,
so they cannot be compared byte for byte.

## Features

- **Microsoft Exchange** via ActiveSync and EWS, Exchange Online also via
  Microsoft Graph (directory, MailTips, server rules): mail, calendar, contacts,
  tasks and notes, meeting responses, automatic replies, the organisation
  address book, MailTips, shared and delegated mailboxes, server rules,
  device policies and remote wipe.
- **Any IMAP/SMTP mailbox** — Gmail, Outlook.com, Yandex, Mail.ru, iCloud and
  others; OAuth sign-in or app passwords; CalDAV and CardDAV.
- **Every day:** My Day, follow-ups and snooze, conversations (mute any of
  them), undo send, scheduled sending, rules, VIP and quiet hours, widgets.
- **Ogneliss archive:** an encrypted archive on the device — messages with
  attachments and the folder structure, meetings, tasks, contacts and
  settings; archive search, a copy for another device.
- **Security:** S/MIME, phishing and external-sender warnings, tracker
  blocking, PIN and biometric lock.
- 27 interface languages; interface font: Roboto, the system font or other standard fonts of the platform.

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
