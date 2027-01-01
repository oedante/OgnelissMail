# Ogneliss OAuth Proxy

> **С 2.5.5 (решение владельца 15.11.2026) — только для Яндекса на Windows и
> Linux.** Google, Microsoft и Яндекс на телефонах и Mac входят напрямую
> (`lib/services/mail/oauth/direct_oauth.dart`), токены Google и Microsoft
> через сервер не проходят. Ключи других служб из `.env` убрать:
> `sudo bash set-oauth-env.sh --yandex-only`. Логотипы отправителей — в
> службе погоды (`server/weather-proxy`, `/weather/bimi`). Про Google, Microsoft,
> Mail.ru и Yahoo ниже — для истории.

Stateless-посредник OAuth: держит `client_secret` **на сервере**, ловит redirect
провайдера, меняет код на токены и обновляет их по refresh. Приложение секретов
не видит — в него уходит только access-токен и зашифрованный refresh-blob.

## Зачем

* **Секреты не в APK.** Клиент OAuth — этот прокси (тип «веб» в консолях), а не
  мобильное приложение. Отсюда: один client_id на все платформы, никаких
  package name / SHA-256, и `client_secret` невозможно вытащить реверсом.
* **Один redirect_uri** для всех провайдеров и всех платформ.
* **Обновление токенов** — на сервере (`POST /token` с blob).

## Файлы

| Файл | Назначение |
|---|---|
| `install-oauth-proxy.sh` | **Установщик** для Debian 11/12: `install`, `update`, `check`, `key`. Docker рядом с почтой (за Nginx Proxy Manager) или systemd + nginx на чистом сервере. Инструкция — `docs/guides/OAUTH_PROXY_DEBIAN.md`. |
| `set-oauth-env.sh` | **Правка `.env` и перезапуск** (15.11.2026): копия `.env`, замена ключей, пересоздание контейнера (`docker restart` `.env` не перечитывает), проверка `/healthz`, откат при сбое. `sudo bash set-oauth-env.sh --google-scope` — права Google без `gmail.settings.basic`; `--show` — ключи со скрытыми секретами; `GOOGLE_USER_CAP=1` — закрыть новый вход через Google, когда кончился лимит 100 пользователей непроверенного приложения; `--help` — всё остальное. |
| `setup-oauth-ogneliss.sh` | Устарел: вызывает `install-oauth-proxy.sh --mode docker`. Раньше содержал старую копию server.js. |
| `setup-mail-tls-ogneliss.sh` | Установка валидного TLS-сертификата в docker-mailserver (чтобы почтовые клиенты подключались по 993/587). |
| `server.js`, `bimi.js`, `package.json`, `package-lock.json`, `Dockerfile`, `docker-compose.oauth.yml` | Исходники прокси; установщик берёт их из этой папки — копируйте на сервер папку целиком. |
| `test/` | Проверки `bimi.js`: `npm test` (нужен только Node.js, без сети). |
| `.env.example` | Шаблон конфигурации. Реальный `.env` — только на сервере, в git не коммитится. |
| `../../docs/guides/OAUTH_UPDATE_2026-10.md` | **Обновление 10.2026**: календарь и контакты Gmail/Яндекса, Mail.ru — пошагово. |
| `PROVIDERS.md` | Что заполнять в консолях Google / Яндекс / Microsoft (и Exchange Online с Microsoft Graph) / Mail.ru. |
| `docs/guides/OAUTH_UPDATE_2026-10.md` | **Обновление октября 2026:** права календаря и контактов (Google, Яндекс), пароль приложения Mail.ru, порядок шагов. |
| `OGNELISS-OAUTH.md` | Два режима размещения (путь на домене / поддомен) + настройка NPM. |
| `MAIL-TLS-OGNELISS.md` | TLS для `mail.ogneliss.ru`. |

## Установка

Скопируйте на сервер **всю папку** `server/oauth-proxy`, затем:

```bash
# Сервер с почтой, прокси уже работает (как на ogneliss.ru) — обновить:
sudo bash install-oauth-proxy.sh update

# Первая установка рядом с почтой (Docker + Nginx Proxy Manager):
sudo bash install-oauth-proxy.sh install --base-url https://www.ogneliss.ru/oauth

# Чистый Debian 11/12 (Node.js + systemd + nginx + Let's Encrypt):
sudo bash install-oauth-proxy.sh install --base-url https://oauth.ogneliss.ru --email admin@ogneliss.ru

# Проверка и ключ для сборки приложения:
sudo bash install-oauth-proxy.sh check
sudo bash install-oauth-proxy.sh key
```

`ENC_SECRET`, `PROXY_API_KEY` и `STATE_SECRET` создаются один раз и при
обновлении не меняются. Подробно — `docs/guides/OAUTH_PROXY_DEBIAN.md`.

## Эндпоинты

При `BASE_URL=https://www.ogneliss.ru/oauth` все пути идут с префиксом `/oauth`.

| Метод | Путь | Назначение |
|---|---|---|
| GET | `/` | заглушка (статус + список эндпоинтов) |
| GET | `/healthz` | проверка живости: `{"ok":true,"providers":[...]}` |
| GET | `/oauth/:provider/login?redirect=&cc=` | старт авторизации (302 к провайдеру); без `cc` (сборка до PKCE) — возврат в приложение с `error=update_required` |
| GET | `/callback` | приём кода, обмен на токены, возврат в приложение с одноразовым кодом `oc` |
| POST | `/exchange` | одноразовый код `oc` + `cv` → токены (PKCE), нужен API-ключ |
| POST | `/token` | `{rt, provider}` → новый access, нужен API-ключ; `{…, provider:"exchange", resource:"graph"}` — токен Microsoft Graph тем же входом Exchange Online (1.8.11) |
| POST | `/revoke` | `{rt, provider}` — отзыв (Google), нужен API-ключ |
| GET | `/bimi?d=<домен>[&s=<селектор>]` | логотип отправителя BIMI (1.9.x), нужен API-ключ: `{"policy":"reject\|quarantine\|none"\|null,"logo":"<svg…>"\|null}` |

## Поток в приложении

```
app → <BASE_URL>/oauth/google/login?redirect=com.ogneliss.mail://oauth
прокси → провайдер (redirect_uri = <BASE_URL>/callback)
провайдер → прокси /callback?code=...    (обмен на токены, secret на сервере)
прокси → app  com.ogneliss.mail://oauth?oc=..&provider=..   (одноразовый код)
app → POST <BASE_URL>/exchange {oc, cv} + x-api-key → {access_token, rt, ...}
```

Возврат в приложение: своя схема (Android/iOS/macOS) или `http://localhost:{port}`
(Windows/Linux) — оба варианта разрешены в `ALLOWED_REDIRECTS` / проверке loopback.

## Модель токенов — stateless (важно)

Базы нет. Refresh-токен шифруется ключом `ENC_SECRET` (AES-256-GCM) и хранится
**в приложении** как blob. На `/token` приложение присылает blob, прокси
расшифровывает, обновляет и возвращает новый access. Потеря `ENC_SECRET` = все
blob'ы недействительны (потребуется повторный вход).

## Безопасность

* `.env` — права `600`, в git не коммитится (`.gitignore`).
* `PROXY_API_KEY` — обязателен для `/exchange`, `/token`, `/revoke`, `/bimi`.
* `ALLOWED_REDIRECTS` — защита от open-redirect (плюс разрешён loopback).
* `STATE_SECRET` — подпись `state` (защита CSRF).
* Вход только с PKCE (`cc`): токены не уходят в адресе возврата. Хранения
  токенов на сервере нет (режим `store.json`, `GET /token?session`,
  `POST /refresh` убран 24.11.2026).
* `id_token` принимается только с верной подписью провайдера (ключи JWKS,
  кэш в памяти), `iss`, `aud`, `exp` — `oidc.js`. Не прошёл — адрес ящика
  из него не берётся (приложение узнаёт его само).
* Ограничение частоты (`limits.js`, счётчики в памяти) на адрес клиента:
  вход — 20 за 10 мин, возврат от провайдера — 40 за 10 мин (и 300 за
  10 мин на провайдера), обмен кода — 30 за 10 мин, обновление токена — 120
  в минуту, отзыв — 30 за 10 мин, BIMI — 120 в минуту. 10 неверных `state`
  или одноразовых кодов за 10 мин — пауза адреса на 15 мин. Ответ — 429 и
  `Retry-After`; счётчики отказов — в `/healthz` (`limits`, `idToken`).
* Адрес клиента — из `X-Forwarded-For` только от прокси во внутренней сети
  (`loopback, linklocal, uniquelocal`); иной порядок — переменная
  `TRUST_PROXY` (значение Express «trust proxy», например `1`).
* Секреты, попавшие в git-историю или чат, **перевыпускать** в консолях провайдеров.

## Сборка приложения под этот прокси

```bash
flutter build apk \
  --dart-define=OAUTH_PROXY_URL=https://www.ogneliss.ru/oauth \
  --dart-define=OAUTH_PROXY_KEY=<PROXY_API_KEY из .env>
```

Проще — через единый скрипт сборки: `scripts/setup.sh --build apk`
(читает секреты из `.env.build`, см. корневой `README.md`).

## Логотипы отправителей (BIMI, 1.9.x)

Приложение показывает логотип вместо буквы у писем, прошедших DMARC у
почтового сервера пользователя. Логотип ищет этот сервер: по `GET /bimi?d=`
он читает в DNS `_dmarc.<домен>` и `default._bimi.<домен>` (или селектор `s`;
для поддомена — ещё и у организационного домена), скачивает SVG по HTTPS и
очищает его. Публичный DNS-over-HTTPS не используется: домены отправителей
не уходят третьим лицам (решено 31.10.2026).

* **Когда есть логотип.** Политика DMARC домена — `quarantine` или `reject`
  (для поддомена — `sp`, если задано) при `pct=100`, в записи BIMI есть `l=`
  с адресом `https://`. Сертификат VMC (`a=`) не проверяется — в приложении
  нет отметки «проверено».
* **Загрузка SVG.** Только HTTPS, 5 секунд, не больше 32 КБ, переадресация —
  только на HTTPS (до трёх шагов), адреса внутренней сети (127.0.0.0/8,
  10/8, 192.168/16 и т. п.) отвергаются.
* **Очистка.** Строгий список профиля SVG Tiny PS: фигуры, группы,
  градиенты, `use` и ссылки только внутрь файла (`#id`, `url(#id)`), текст.
  Скрипты, `foreignObject`, картинки, внешние ссылки, обработчики событий,
  `style` с `url()` выбрасываются; DTD со своими сущностями, CDATA и кривой
  XML — отказ. Приложение проверяет SVG ещё раз тем же списком.
* **Кэш общий для всех:** найденный логотип — 7 дней, «логотипа нет» —
  1 день, сбой DNS или сайта — 10 минут (только в памяти). Не больше 1000
  доменов. Файл — `bimi-cache.json` в папке данных `DATA_DIR` (прежний
  `.env` со `STORE_PATH` — в его папке; переменная `BIMI_CACHE_PATH`); если каталог только для чтения (контейнер установщика
  без тома), кэш живёт в памяти до перезапуска.
* **Ограничение** — 120 запросов в минуту с одного адреса (счётчик в памяти).
* **Что сервер знает и пишет.** Домен приходит в параметре запроса; в журнал
  пишется путь без параметров (`GET /oauth/bimi → 200`), домены не
  записываются. Кэш на диске — домены с логотипами и пометками «нет» на
  сутки–неделю, без адресов, IP и сведений о том, кто спрашивал. В
  `/healthz` — только счётчики (`bimi.requests`, `cacheHits`, `lookups`,
  `logos`, `failures`, `cached`). Адреса, письма и заголовки на сервер не
  передаются. Это нужно добавить и в политику конфиденциальности на сайте
  (раздел 6).
* **Выключить** — `BIMI=0` в `.env`: эндпоинт отвечает 404, приложение
  показывает буквы, как раньше.

## Перезапуск и несколько копий

Начатый вход перезапуск переживает: данные входа — в подписанном `state`, для
Mail.ru (у него `state` короткий) — в cookie `ogneliss_login` на 10 минут.
Одноразовый код `oc` хранится в памяти 2 минуты; при остановке сервер до
6 секунд ждёт, пока приложение обменяет выданные коды.

Копии с одинаковыми `STATE_SECRET`, `ENC_SECRET` и `PROXY_API_KEY`
взаимозаменяемы для `/token`. Для `/callback` и `/exchange` нужна одна и та же
копия: в nginx — `ip_hash`. Счётчики лимитов у каждой копии свои.

Провайдер не отвечает, вернул 5xx или 429 — `/token` отвечает 503 с
`Retry-After`; 400 — отказ самого провайдера (например, вход отозван).

## Изменения безопасности (аудит, октябрь 2026)

- **PKCE между приложением и прокси.** Новые версии приложения передают на
  `/oauth/:provider/login` параметр `cc` (SHA-256 от случайного секрета).
  Тогда в адрес возврата уходит только одноразовый код `oc` (действует
  2 минуты), а токены приложение получает по `POST /exchange {oc, cv}` с
  заголовком `x-api-key`. Старые версии приложения (без `cc`) по-прежнему
  получают `at`/`rt` в адресе возврата.
- Ответы с ошибками — `text/plain` (значение `error` от провайдера больше не
  вставляется в HTML).
- Сравнение ключа API и подписи state — за постоянное время; неверная
  подпись даёт 400, а не 500.
- Запуск останавливается, если не заданы `STATE_SECRET` или `PROXY_API_KEY`
  (раньше подставлялся случайный ключ, и после перезапуска все refresh-blob
  становились недействительными). Если `ENC_SECRET` не задан, ключ шифрования,
  как и раньше, выводится из `STATE_SECRET` — ранее выданные blob продолжают
  работать.
- Заголовки `X-Content-Type-Options: nosniff`, `Referrer-Policy: no-referrer`,
  `Cache-Control: no-store`; ограничение тела запроса 16 КБ.

Порядок обновления: сначала сервер (он совместим со старыми приложениями),
затем приложение.
