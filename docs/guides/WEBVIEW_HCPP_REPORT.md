# Отчёт об ошибке: WebView 160 + HCPP (для Chromium и Flutter)

Владелец 05.12.2026: «Отчёт об ошибке WebView 160 + HCPP для Chromium —
делаем». Что случилось — [GRAPHICS.md](GRAPHICS.md), раздел «HCPP»
(03.12.2026): с бета-версией Android System WebView 160.0.8195.6 приложение
падало через 2–4 с после открытия письма и «Ответить», с 158 и заводской 137
— нет. Приложение и Flutter при этом не менялись.

Отчёт подаёт владелец: Chromium и GitHub требуют вход своей учётной записью,
и на вопросы разработчиков отвечать тоже ему. Ниже — что проверить и
приложить, затем готовые тексты на английском.

## 1. Перед отправкой (на телефоне с Android 14+)

1. **Ошибка ещё есть?** Google Play → «Android System WebView Beta» —
   установить или обновить до последней. Версия — в диагностике, строка
   «Графика: … WebView …».
2. Ogneliss Mail → «Настройки → Для опытных → Графика» → «Новое
   встраивание окна письма (HCPP)» — включено (с 2.7.13 по умолчанию; если
   выключено после сбоя — включить) → «Перезапустить».
3. Открыть письмо с оформлением (рассылка) → «Ответить» → подождать 5 с.
   - **Не падает** — ошибка, видимо, исправлена в новой бете. Отчёт не
     нужен: напишите мне версию WebView, отмечу в GRAPHICS.md.
   - **Падает** — дальше.
4. **Сразу после падения** — снять отчёт системы. Телефон по USB к
   компьютеру (отладка по USB включена), в PowerShell:

   ```powershell
   & "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe" bugreport bugreport.zip
   ```

   Внутри архива — `FS/data/tombstones/tombstone_NN` (самый новый, в начале
   строка `Cmdline: com.ogneliss.mail`): это стек падения. Весь
   `bugreport.zip` содержит журналы всего телефона (приложения, аккаунты,
   сети) — **в отчёт прикладывать только этот tombstone**, а архив целиком —
   только если разработчики Chromium попросят (у них есть закрытая загрузка).
   Можно прислать tombstone мне — вставлю главные строки стека в текст.
5. Запись экрана падения (системная запись экрана, 10–20 с).
6. **Проверка без HCPP:** выключить HCPP → «Перезапустить» → то же письмо →
   «Ответить». Ожидается: не падает. Результат — в строку «Without HCPP»
   ниже.

В тексты подставить то, что в квадратных скобках.

## 2. Chromium (основной отчёт)

Куда: <https://issues.chromium.org/issues/new?component=1456456&template=1923373>
(форма «Android WebView» из
[Reporting bugs in WebView](https://chromium.googlesource.com/chromium/src/+/main/android_webview/docs/bugreport.md)).
Вложения — tombstone и запись экрана.

**Title**

```
WebView 160 regression: native crash (SIGABRT on ReleaseCallbackThread, gralloc) when the host app composites WebView through SurfaceControl (Flutter HCPP); 158 works
```

**Description**

```
Device: nubia NX721J, Android 15
WebView: crashes on 160.0.8195.6 (Beta) [and on <current beta version> re-tested on <date>]
         works on 158.0.8127.46 and 158.0.8127.92 (Stable), 137.0.7151.115 (factory image)
         159 not tested
Host app: Ogneliss Mail [2.7.14] (open source: https://github.com/oedante/OgnelissMail),
          Flutter 3.47.7 and 3.50.1, Impeller on Vulkan,
          WebView embedded via the flutter_inappwebview 6.2.0-beta.3 plugin as a Flutter platform view.

The crash happens only when Flutter composes platform views with "Hybrid Composition++"
(HCPP, engine flag --enable-hcpp-and-surface-control, Android 14+): the WebView is drawn
into its own surface that the engine places into the host's SurfaceControl hierarchy and
updates with SurfaceControl transactions, instead of classic Hybrid Composition.
Without HCPP (classic Hybrid Composition), the same WebView 160 build: [does not crash].

Steps to reproduce:
1. Install Android System WebView Beta 160 from Google Play.
2. Install Ogneliss Mail from Google Play and add a mailbox.
   Settings > For advanced users ("Advanced" before 2.7.14) > Graphics >
   "New message view embedding (HCPP)" must be on (default since 2.7.13); tap "Restart".
3. Open an HTML email (first WebView), then tap Reply. The reply editor is a second WebView,
   created while the first one is still attached.
4. Wait 2-4 seconds.

Expected: the reply editor opens.
Actual: the app process is killed with SIGABRT. The aborting thread is "ReleaseCallbackThread";
the native stack is in gralloc.default.so and hwui (CommonPool, uirenderer).
[Key frames from the attached tombstone:
 <paste 10-20 lines of "backtrace:" for the aborting thread>]

Reproducibility: every time (2 of 2 attempts in a row). Switching only the WebView package
toggles it: uninstall WebView updates (137) - works; install Beta 160 - crashes;
158 - works. The app and Flutter were not changed between these runs.

Impact: HCPP is the recommended way to host platform views on Android 14+ in Flutter.
Our app detects this crash signature and falls back to Hybrid Composition after the first
crash, but users still get one crash, and other Flutter apps using WebView with HCPP are
likely affected once 160 reaches Stable.

Attachments: tombstone of the crash, screen recording.
```

## 3. Flutter (второй, со ссылкой на Chromium)

Куда: <https://github.com/flutter/flutter/issues/new/choose> → «Report a
bug». Подать после Chromium и вставить номер. Нужен вывод
`flutter doctor -v` (на компьютере, где собираете).

**Title**

```
[Android][HCPP] Native crash (SIGABRT on ReleaseCallbackThread, gralloc) with WebView platform views after Android System WebView 160 update
```

**Steps to reproduce**

```
1. Android 14+ device (seen on nubia NX721J, Android 15), Impeller on Vulkan.
2. App with a WebView platform view (flutter_inappwebview 6.2.0-beta.3) and HCPP enabled
   via the engine flag --enable-hcpp-and-surface-control.
3. Install Android System WebView Beta 160 (160.0.8195.6).
4. Show a WebView, then create a second WebView platform view while the first is attached
   (in our app: open an email, tap Reply).
```

**Expected results**

```
The second WebView is shown.
```

**Actual results**

```
SIGABRT 2-4 s later on thread "ReleaseCallbackThread", native stack in gralloc.default.so and
hwui (CommonPool, uirenderer). Same app with WebView 158.0.8127.x or 137 works; with classic
Hybrid Composition (no HCPP) on WebView 160: [no crash].
Reported to Chromium as [https://issues.chromium.org/issues/<number>], since only the WebView
version changes. Filing here too because HCPP is how the engine hosts the WebView surface
(SurfaceControl transactions, buffer release callbacks).
```

**Code sample**

```
Full app: https://github.com/oedante/OgnelissMail (HCPP flag is set in
android/app/src/main/kotlin/com/ogneliss/mail/GraphicsMode.kt). A minimal sample was not
built yet.
```

**Logs** — главные строки tombstone (как в отчёте Chromium).

**Flutter Doctor output** — вывод `flutter doctor -v`.

## 4. После отправки

Номера отчётов — в [GRAPHICS.md](GRAPHICS.md) (раздел «HCPP») и в
HANDOFF: когда исправят, можно будет убрать из `GraphicsMode.isHcppCrash`
подпись `ReleaseCallbackThread` / `gralloc` + `uirenderer` (сейчас по ней
HCPP выключается сам).
