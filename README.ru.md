# Ogneliss Mail

[English](README.md) · **Русский**

**Вся почта, календари, контакты и задачи в одном бесплатном приложении.**
Работает с Microsoft Exchange, Gmail, Outlook.com, Яндексом, Mail.ru, iCloud
и любым другим ящиком IMAP. Открытый код, без рекламы и подписки.

### Установить

**[Google Play](https://play.google.com/store/apps/details?id=com.ogneliss.mail)** · **[App Store](https://apps.apple.com/app/ogneliss-mail/id6822718339)** · **[RuStore](https://www.rustore.ru/catalog/app/com.ogneliss.mail)** · **[APK, Windows, macOS, Linux](https://github.com/oedante/OgnelissMail/releases/latest)**

<p align="center">
  <img src="docs/screenshots/ru/mail.webp" width="200" alt="Рабочая и личная почта одной лентой">
  <img src="docs/screenshots/ru/message.webp" width="200" alt="Открытое письмо с вложениями">
  <img src="docs/screenshots/ru/calendar.webp" width="200" alt="Календарь: встречи и задачи вместе">
  <img src="docs/screenshots/ru/my-day.webp" width="200" alt="Мой день: задачи и встречи на сегодня">
</p>
<p align="center">
  <img src="docs/screenshots/ru/menu.webp" width="200" alt="Боковое меню с плитками «Избранного»">
  <img src="docs/screenshots/ru/tasks.webp" width="200" alt="Задачи">
  <img src="docs/screenshots/ru/dark.webp" width="200" alt="Лента писем в тёмной теме">
</p>
<p align="center">
  <img src="docs/screenshots/ru/desktop.webp" width="820" alt="Почта на компьютере: папки, лента и письмо рядом">
</p>

<p align="center"><sub>Демонстрационные данные.</sub></p>

## Что умеет

- **Все ящики вместе.** Рабочие и личные письма — одной лентой или по
  отдельности. Вход через OAuth, где почта это поддерживает, или с паролем
  приложения.
- **Удобно работать с Exchange.** Приглашения на встречи и ответы на них,
  адресная книга организации, автоответ, общие и делегированные ящики,
  правила на сервере, задачи и заметки, политики устройства.
- **Вся почта под рукой.** Поиск идёт и на устройстве, и на сервере, до самых
  старых писем. Новые письма приходят по push, если сервер его поддерживает.
- **День на одном экране.** «Мой день» собирает встречи и задачи. Письмо можно
  отложить, взять на контроль или превратить в поручение, а нужное вынести
  виджетом на главный экран.
- **Удобно писать.** Отмена отправки, отправка по расписанию, шаблоны и
  подписи. Шрифт писем — на выбор, в том числе свой файл TTF или OTF.
- **Перевод на устройстве.** Текст писем не уходит в интернет (Android,
  iOS 18, macOS 15, Windows).
- **Настраивается под вас.** Кнопки, свайпы и плитки бокового меню — на выбор.
  Светлая, тёмная и контрастная темы, 27 языков интерфейса.
- **Защита.** Зашифрованное хранение, PIN-код и биометрия, S/MIME,
  предупреждения о фишинге и внешних отправителях, блокировка трекеров.
- **Зашифрованный архив.** Письма с вложениями, встречи, задачи и контакты
  хранятся на устройстве; по архиву можно искать и перенести его на другое
  устройство.

## Скачать

| Платформа | Где |
|---|---|
| Android | [Google Play](https://play.google.com/store/apps/details?id=com.ogneliss.mail) · [RuStore](https://www.rustore.ru/catalog/app/com.ogneliss.mail) · [APK в GitHub Releases](https://github.com/oedante/OgnelissMail/releases/latest) |
| iPhone и iPad | [App Store](https://apps.apple.com/app/ogneliss-mail/id6822718339) |
| Windows, macOS, Linux (предварительно) | [GitHub Releases](https://github.com/oedante/OgnelissMail/releases/latest) |

Сайт: https://ogneliss.ru/mail/

APK для Android — в трёх вариантах; почти любому современному телефону
подходит `arm64-v8a`. Файлы в GitHub Releases собирает GitHub Actions из
коммита с меткой версии, с `SHA256SUMS.txt` и подтверждением происхождения
сборки.

**Windows:** Windows 10 или 11, 64-бит. Windows 7 и 8 не поддерживаются:
основа программы (Flutter, с версии 3.24) использует функции системы,
которых нет в Windows 7, — программа останавливается при запуске с ошибкой
«Точка входа в процедуру GetHostNameW не найдена в библиотеке DLL
WS2_32.dll», — а показ писем (WebView2) и перевод требуют Windows 10.

## Не верьте на слово — проверьте

Почтовая программа видит самую личную переписку, поэтому ничего здесь не
нужно принимать на веру: каждое утверждение можно проверить в этом
репозитории.

- **Открытый код.** Приложение, почтовый движок и оба сервера — здесь, под
  лицензией Apache 2.0.
- **Прямое подключение.** Письма идут между вашим устройством и вашим
  почтовым сервером и никогда не проходят через серверы Ogneliss.
- **Данные на устройстве.** Почта хранится на устройстве в зашифрованной
  базе.
- **Без рекламы и аналитики.** Ни рекламных, ни следящих SDK, ни сборщиков
  отчётов о сбоях. Одна оговорка: перевод на Android делает Google ML Kit, он
  отправляет в Google свою статистику использования, но не ваш текст.
- **Бесплатно.** Без подписок, платных версий и платных функций.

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
