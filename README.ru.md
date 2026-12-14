# Ogneliss Mail

[English](README.md) · **Русский**

**Почта с открытым кодом, которую можно проверить.** Почта, календарь,
контакты и задачи для Microsoft Exchange (ActiveSync и EWS) и ящиков
IMAP/SMTP, календари и контакты по CalDAV/CardDAV. Android, iPhone и iPad;
сборки для Windows, macOS и Linux — предварительные.

> **Не верьте нам на слово — проверьте.** Почтовая программа видит самую
> личную переписку, поэтому ничего ниже не нужно принимать на веру: каждое
> утверждение можно проверить в этом репозитории.

<p align="center">
  <img src="docs/screenshots/phone-mail.png" width="200" alt="Лента писем">
  <img src="docs/screenshots/phone-message.png" width="200" alt="Письмо">
  <img src="docs/screenshots/phone-calendar.png" width="200" alt="Календарь">
  <img src="docs/screenshots/phone-my-day.png" width="200" alt="Мой день">
</p>
<p align="center">
  <img src="docs/screenshots/phone-contacts.png" width="200" alt="Контакты">
  <img src="docs/screenshots/phone-tasks.png" width="200" alt="Задачи">
  <img src="docs/screenshots/desktop-mail.png" width="560" alt="Почта на компьютере: папки, лента и письмо рядом">
</p>

<p align="center"><sub>Демонстрационные данные.</sub></p>

## Скачать

| Платформа | Где |
|---|---|
| Android | [Google Play](https://play.google.com/store/apps/details?id=com.ogneliss.mail) · [RuStore](https://www.rustore.ru/catalog/app/com.ogneliss.mail) · [APK в GitHub Releases](https://github.com/oedante/OgnelissMail/releases/latest) |
| iPhone и iPad | [App Store](https://apps.apple.com/app/ogneliss-mail/id6822718339) |
| Windows, macOS, Linux (предварительно) | [GitHub Releases](https://github.com/oedante/OgnelissMail/releases/latest) |

Сайт: https://ogneliss.ru/mail/

Файлы в GitHub Releases собирает GitHub Actions из коммита с меткой версии,
с `SHA256SUMS.txt` и подтверждением происхождения сборки. APK для Android —
в трёх вариантах; почти любому современному телефону подходит `arm64-v8a`.

**Windows:** Windows 10 или 11, 64-бит. Windows 7 и 8 не поддерживаются:
основа программы (Flutter, с версии 3.24) использует функции системы,
которых нет в Windows 7, — программа останавливается при запуске с ошибкой
«Точка входа в процедуру GetHostNameW не найдена в библиотеке DLL
WS2_32.dll», — а показ писем (WebView2) и перевод требуют Windows 10.

## Протоколы

| Протокол | Для чего |
|---|---|
| **Exchange ActiveSync** (EAS 14.1, 16.0, 16.1) | Почта, календарь, контакты, задачи и заметки; push; политики устройства и удалённая очистка |
| **Exchange Web Services** (EWS) | Почта, календарь, контакты, задачи и заметки на Exchange 2013 и новее; уведомления потоком; адресная книга организации, подсказки MailTips, правила на сервере, автоответ |
| **Microsoft Graph** | Exchange Online: справочник организации, MailTips, правила на сервере |
| **IMAP** с IDLE и NOTIFY | Любой ящик IMAP — Gmail, Outlook.com, Яндекс, Mail.ru, iCloud и другие — с мгновенным push о новых письмах |
| **SMTP** | Отправка писем ящиков IMAP |
| **CalDAV / CardDAV** | Календари и контакты (Google, iCloud, Яндекс, Nextcloud…) |
| **OAuth 2.0** | Вход без пароля, где почта это поддерживает; иначе — пароль приложения |
| **S/MIME** | Подписанные и зашифрованные письма |

## Принципы

- **Открытый код.** Приложение, почтовый движок и оба сервера — здесь, под
  лицензией Apache 2.0.
- **Прямое подключение.** Письма идут между вашим устройством и вашим
  почтовым сервером и никогда не проходят через серверы Ogneliss.
- **Данные на устройстве.** Почта хранится на устройстве в зашифрованной
  базе.
- **Без рекламы и аналитики.** Ни рекламных, ни следящих SDK, ни телеметрии,
  ни сборщиков отчётов о сбоях.
- **Бесплатно.** Без подписок, платных версий и платных функций.

## Проверьте сами

| Утверждение | Где смотреть |
|---|---|
| Нет рекламы, аналитики и слежки | `pubspec.yaml` и `android/app/build.gradle.kts` — полный список зависимостей |
| Почта идёт прямо на ваш сервер | `packages/mail_engine` — Exchange ActiveSync, EWS, Microsoft Graph (Exchange Online), IMAP/SMTP; `lib/core/network` — HTTP-клиенты и проверка сертификатов |
| Зашифрованное хранение на устройстве | `lib/data/database/app_database.dart` — SQLite3 Multiple Ciphers; ключ хранится в защищённом хранилище ОС |
| Что делают серверы автора | `server/oauth-proxy` (обмен кода OAuth, токены в памяти не дольше 2 минут; логотипы отправителей BIMI — поиск в DNS только по домену отправителя, домены не записываются в журнал) и `server/push-relay` (пустые сигналы «проверь почту» для iPhone и, через Firebase Cloud Messaging, Android); [политика конфиденциальности, раздел 6](https://ogneliss.ru/mail/privacy#oauth) |
| Файлы выпусков | GitHub Actions собирает их из коммита с меткой, журнал сборки открыт; у каждого файла — подписанное подтверждение происхождения: `gh attestation verify <файл> --repo oedante/OgnelissMail`, контрольные суммы — в `SHA256SUMS.txt` |

Сборки Google Play и App Store делаются из того же кода, но с ключами подписи
и клиентами OAuth автора, которых в репозитории нет, поэтому побайтно их не
сравнить.

## Возможности

- **Microsoft Exchange** по ActiveSync и EWS, Exchange Online — ещё и через
  Microsoft Graph (адресная книга, подсказки, правила сервера): почта,
  календарь, контакты, задачи и заметки, ответы на приглашения, автоответы, адресная книга
  организации, подсказки MailTips, общие и делегированные ящики, правила
  сервера, политики устройства и удалённая очистка.
- **Любой ящик IMAP/SMTP** — Gmail, Outlook.com, Яндекс, Mail.ru, iCloud и
  другие; вход через OAuth или пароль приложения; CalDAV и CardDAV.
- **Каждый день:** «Мой день», контроль и отложенные письма, цепочки (любую
  можно оставить без уведомлений), отмена отправки, отправка по расписанию,
  правила, VIP и тихие часы, виджеты.
- **Архив Ogneliss:** зашифрованный архив на устройстве — письма с
  вложениями и структурой папок, встречи, задачи, контакты и настройки;
  поиск по архиву, копия для другого устройства.
- **Безопасность:** S/MIME, предупреждения о фишинге и внешних отправителях,
  блокировка трекеров, PIN-код и вход по биометрии.
- 27 языков интерфейса; шрифт интерфейса на выбор — Roboto, системный или другие стандартные шрифты платформы.

## Сборка

Нужно: Flutter (stable), Android SDK / Xcode — по платформе.

```bash
flutter pub get
dart run build_runner build --delete-conflicting-outputs
flutter run --dart-define-from-file=config/dart_defines.json
```

В `config/dart_defines.json` — ваши клиенты OAuth и адреса серверов; в
репозиторий файл не входит (пример — `config/dart_defines.example.json`),
см. `docs/guides/OAUTH_SETUP.md` и `docs/guides/QUICKSTART.md`. Руководства
по платформам — `docs/guides/`. Своя версия под своим названием —
`docs/guides/OWN_VERSION.md`.

Строки интерфейса — `assets/l10n/<код>.xml`; инструмент —
`tool/l10n/l10n.py`.

## Лицензия

Apache License 2.0 — см. [LICENSE](LICENSE) и [NOTICE](NOTICE). Название и
значок лицензией не охватываются: [TRADEMARKS.md](TRADEMARKS.md). Сторонние
компоненты, протоколы Exchange и сборки для магазинов приложений —
[docs/LICENSING.md](docs/LICENSING.md).

Протоколы Exchange реализованы по открытым спецификациям Microsoft (Open
Specifications: MS-ASCMD, MS-ASWBXML, MS-OXWS…). Патентное обещание
Microsoft для разработчиков открытого ПО (Interoperability Principles)
распространяется на некоммерческое распространение открытых реализаций этих
спецификаций. Ogneliss Mail распространяется бесплатно: без платной версии,
подписок, покупок в приложении и рекламы. Если вы распространяете изменённую
версию на коммерческой основе, обещание на такое распространение не
распространяется.

## Участие

Замечания (issues) и pull request'ы приветствуются. Отправляя изменения, вы
соглашаетесь, что они распространяются под лицензией Apache 2.0. Об уязвимостях
сообщайте закрыто (см. [SECURITY.md](SECURITY.md)).
