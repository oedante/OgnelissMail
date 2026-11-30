# iPhone: Ogneliss в «Поделиться» — подробная инструкция

Для владельца (29.11.2026: «нужно получить отдельный сертификат и прочее —
подробную инструкцию, что и где делать»). Время: 20–30 минут в первый раз.

## Коротко: что нужно и чего не нужно

- **Отдельный сертификат не нужен.** Сертификаты Apple — на команду, а не на
  приложение: «Apple Development» (запуск на своём телефоне) и «Apple
  Distribution» (App Store, TestFlight) одни на все приложения и расширения
  команды. Ими уже подписываются приложение и виджеты, они же подпишут
  расширение.
- **Нужны две вещи для расширения**, и при автоматической подписи (так
  настроена сборка: `scripts/build_ios.sh`, «Automatically manage signing»)
  Xcode делает их сам — как делал для виджетов (`com.ogneliss.mail.widgets`):
  1. **идентификатор (App ID)** `com.ogneliss.mail.share` с возможностью
     **App Groups** и группой `group.com.ogneliss.mail` (та же, что у
     приложения и виджетов: через неё расширение передаёт приложению файлы);
  2. **профили подготовки (provisioning profiles)** для него — для
     разработки и для App Store.
- Вручную на developer.apple.com это делается, только если автоматическая
  подпись не сработала, — раздел 5.
- В App Store Connect ничего добавлять не нужно: расширение входит в сборку
  приложения, проверка Apple — та же.

Код расширения уже в проекте (`ios/OgnelissShare/`), приложение принимает
присланное (новое письмо с вложениями). Не хватает только **цели (target)**
в проекте Xcode — её создают в Xcode, в архиве её нет: она хранится в
`project.pbxproj`, который ведёте вы.

## 0. Перед началом

1. **Xcode → Settings → Accounts:** вошли в Apple ID команды. Роль — Account
   Holder или Admin (или с доступом к «Certificates, Identifiers &
   Profiles»): иначе Xcode не сможет зарегистрировать новый App ID.
2. **Архив распакован объединением** (не «Заменить» в Finder):
   ```bash
   bash scripts/update_from_archive.sh ~/Downloads/ogneliss-mail-X.Y.Z.zip
   ```
   Иначе следующая распаковка сотрёт созданную цель.
3. **Копия файла проекта** на случай отката (из папки проекта):
   ```bash
   cp ios/Runner.xcodeproj/project.pbxproj ~/project.pbxproj.before-share
   ```
4. Один раз:
   ```bash
   scripts/build_ios.sh --check
   ```
   Положит файл прав `ios/OgnelissShare/OgnelissShare.entitlements` (в
   архиве он лежит в `ios/xcode-base/`).
5. Узнайте версию Xcode: **Xcode → About Xcode**. В Xcode 16 и новее папки
   целей «синхронизированные» — шаги 1.2 и 1.5 ниже для них.

## 1. Цель расширения в Xcode

1.1. **Закройте Xcode.**

1.2. **(Xcode 16 и новее)** Отложите наши файлы, чтобы Xcode создал свою
папку цели, не смешивая шаблон с ними. В Терминале из папки проекта:
```bash
mv ios/OgnelissShare ios/OgnelissShare.src
```

1.3. Откройте **`ios/Runner.xcworkspace`** (именно workspace, не
`.xcodeproj`).

1.4. **File → New → Target…** → вкладка **iOS** → **Share Extension** →
**Next**:
   - Product Name: **`OgnelissShare`** (ровно так);
   - Team: ваша команда;
   - Language: **Swift**;
   - Project: **Runner**, Embed in Application: **Runner**;
   - **Finish**. На вопрос «Activate "OgnelissShare" scheme?» — **Cancel**
     (схема остаётся Runner).

1.5. **(Xcode 16 и новее)** Закройте Xcode и замените файлы шаблона нашими:
```bash
rm -f ios/OgnelissShare/ShareViewController.swift ios/OgnelissShare/Info.plist
rm -rf ios/OgnelissShare/Base.lproj
cp -R ios/OgnelissShare.src/. ios/OgnelissShare/
rm -rf ios/OgnelissShare.src
```
Откройте `ios/Runner.xcworkspace` снова. В левой панели (Project navigator)
в группе **OgnelissShare** выделите по очереди `Info.plist`,
`OgnelissShare.entitlements`, `Share.xcconfig`, `README.md` и справа в
**File inspector** (первая вкладка) → **Target Membership** снимите галочку
**OgnelissShare**: это настройки, а не ресурсы (иначе ошибка «Multiple
commands produce …/Info.plist»). У `ShareViewController.swift` галочка
OgnelissShare должна стоять.

**(Xcode 15 и старше)** вместо 1.2 и 1.5: в группе OgnelissShare удалите
созданные `ShareViewController.swift`, `MainInterface.storyboard`,
`Info.plist` (**Delete → Move to Trash**), затем перетащите в группу файлы
из `ios/OgnelissShare/` (Finder): «Copy items if needed» — снять, Add to
targets — только **OgnelissShare**; у `Info.plist`, `.entitlements`,
`.xcconfig`, `README.md` галочку цели потом снимите, как выше.

1.6. **Версия и сборка как у приложения.** Слева выберите проект
**Runner** (синий значок вверху) → в центре — **PROJECT Runner** (не
TARGETS) → вкладка **Info** → **Configurations**. Раскройте **Debug**,
**Release**, **Profile**; в строке **OgnelissShare** выберите **Share**
(`Share.xcconfig`) во всех трёх. Иначе App Store отклонит сборку
(«CFBundleVersion of an app extension must match its containing app»).

1.7. **Настройки сборки цели.** TARGETS → **OgnelissShare** → вкладка
**Build Settings** → вверху **All** и **Combined**; находите строку поиском:
   - **iOS Deployment Target** → `15.0`;
   - **Info.plist File** → `OgnelissShare/Info.plist`;
   - **Generate Info.plist File** → `No`;
   - **Marketing Version** — выделите строку и нажмите **Delete** (значение
     пропадёт, будет браться из `Share.xcconfig`); то же для **Current
     Project Version**;
   - **Code Signing Entitlements** → `OgnelissShare/OgnelissShare.entitlements`;
   - **Product Bundle Identifier** → **`com.ogneliss.mail.share`**
     (Xcode предложит `com.ogneliss.mail.OgnelissShare` — замените: по
     префиксу `com.ogneliss.mail.` расширение находит приложение).

1.8. **Библиотеки расширению не нужны.** Нужный расширению код пакета
receive_sharing_intent (UIKit, без Flutter) лежит в папке расширения —
`RSIShareViewController.swift`, `RSIComposeView.swift`, `RSIShared.swift`;
пакет к цели OgnelissShare **не подключайте** (30.11.2026: подключённый
отдельным пакетом, он дублировал пакет, который Flutter подключает
приложению, — «multiple similar targets 'receive_sharing_intent'»,
«Conflicting identity for flutterframework»).
   - Проверьте, что эти три файла и `ShareViewController.swift` входят в цель
     **OgnelissShare**: выделите файл → справа **File inspector → Target
     Membership** — галочка **OgnelissShare** (в Xcode 16 и новее файлы
     синхронизированной папки входят в цель сами).
   - **Если пакет уже добавляли:** слева внизу в Project navigator —
     **Package Dependencies** → правый щелчок по `receive_sharing_intent`
     (не по `FlutterGeneratedPluginSwiftPackage`!) → **Delete**; затем
     TARGETS → OgnelissShare → **General → Frameworks and Libraries** —
     если там осталась строка `receive-sharing-intent`, выделите её и нажмите
     **«−»**. Затем **File → Packages → Reset Package Caches** и **Product →
     Clean Build Folder** (⇧⌘K).

1.9. **Подпись.** TARGETS → **OgnelissShare** → **Signing & Capabilities**:
   - **Automatically manage signing** — включено;
   - **Team** — ваша команда (та же, что у Runner);
   - **«+ Capability»** → **App Groups** → отметьте
     **`group.com.ogneliss.mail`** (если списка нет — «+» и введите имя).
   Через несколько секунд в «Signing Certificate» появится «Apple
   Development», в «Provisioning Profile» — «Xcode Managed Profile». Это и
   есть регистрация App ID и профиля: на developer.apple.com их делать не
   нужно. У цели **Runner** группа `group.com.ogneliss.mail` уже включена
   (с виджетами) — проверьте там же.

1.10. **Порядок шагов сборки.** TARGETS → **Runner** → **Build Phases** →
перетащите **Embed Foundation Extensions** выше **Thin Binary** (иначе
ошибка «Cycle inside Runner; building could produce unreliable results»).

1.11. **File → Save** (⌘S). Цель записана в `project.pbxproj` — следующие
архивы её не затрут (при распаковке объединением).

## 2. Проверка на телефоне

1. Подключите iPhone кабелем (или по Wi-Fi), вверху Xcode — схема
   **Runner** и ваш iPhone → **Product → Run** (⌘R). Или из Терминала:
   `scripts/build_ios.sh --run` с `DEVICE=<имя iPhone>`.
2. Первый запуск на телефоне — «Ненадёжный разработчик»: **Настройки →
   Основные → VPN и управление устройством** → ваш профиль → «Доверять».
3. **Фото → любое фото → «Поделиться»** — в ряду приложений **Ogneliss**.
   Нет — пролистайте ряд до **«Ещё»** и включите Ogneliss (можно
   перетащить выше). Выбор — открывается Ogneliss с новым письмом и фото во
   вложении.
4. То же: **Файлы → файл → «Поделиться»**; несколько фото сразу; ссылка из
   Safari (уходит текстом письма).

## 3. Выпуск

Как обычно: `scripts/build_ios.sh --upload` (или `--prepare` и Xcode →
Product → Archive → Distribute App). Автоматическая подпись
(`-allowProvisioningUpdates`) сама создаст профиль App Store для
`com.ogneliss.mail.share` при первой выгрузке. В TestFlight проверьте пункт 2
ещё раз — уже на сборке из App Store Connect.

## 4. Если что-то пошло не так

| Сообщение | Что сделать |
|---|---|
| 90056 / 90057 / 90360: missing CFBundleVersion / CFBundleShortVersionString … OgnelissShare.appex (при выгрузке) | цели не назначен `Share.xcconfig`: шаг 1.6 (PROJECT Runner → Info → Configurations → OgnelissShare → Share в Debug, Release, Profile); `scripts/build_ios.sh` проверяет версии расширений до выгрузки |
| 90348: Missing Info.plist key … NSExtensionPointIdentifier (при выгрузке) | у цели OgnelissShare не наш Info.plist: шаг 1.7 — Info.plist File = `OgnelissShare/Info.plist`, Generate Info.plist File = `No`; `scripts/build_ios.sh` теперь проверяет это до выгрузки |
| No such module 'receive_sharing_intent' | в `ShareViewController.swift` осталась строка `import receive_sharing_intent` — файл из архива 2.7.7 (после 30.11.2026) без неё; шаг 1.8 |
| Cannot find type 'RSIShareViewController' in scope | `RSIShareViewController.swift`, `RSIComposeView.swift`, `RSIShared.swift` не в цели OgnelissShare — шаг 1.8 (Target Membership) |
| multiple similar targets 'receive_sharing_intent' / Conflicting identity for flutterframework / Missing package product 'receive-sharing-intent' | пакет добавлен к расширению — удалить, шаг 1.8 («Если пакет уже добавляли») |
| Multiple commands produce …/Info.plist | шаг 1.5: снять Target Membership у Info.plist, .entitlements, .xcconfig, README.md |
| Cycle inside Runner | шаг 1.10 |
| Embedded binary's bundle identifier is not prefixed with the parent app's bundle identifier | шаг 1.7: Bundle Identifier ровно `com.ogneliss.mail.share` |
| CFBundleVersion / CFBundleShortVersionString of an app extension must match | шаги 1.6 и 1.7 (Share.xcconfig, удалить Marketing Version и Current Project Version) |
| No profiles for 'com.ogneliss.mail.share' were found / Failed to register bundle identifier | Xcode → Settings → Accounts: вошли ли в Apple ID команды и есть ли права Admin; Signing & Capabilities → Team выбран; или раздел 5 |
| Provisioning profile doesn't include the com.apple.security.application-groups entitlement | шаг 1.9: App Groups у цели OgnelissShare; при ручной подписи — раздел 5, шаг 2 и новый профиль |
| 'main' attribute can only apply to one type | в папке OgnelissShare остался файл шаблона — шаг 1.5 |
| Ogneliss нет в «Поделиться» | «Ещё» в ряду приложений; перезапуск телефона; проверка, что расширение в сборке: Build Phases → Embed Foundation Extensions содержит OgnelissShare.appex |
| Приложение открылось, но письма с файлом нет | у Runner и у OgnelissShare одна группа `group.com.ogneliss.mail` (шаг 1.9) |

Откат: закрыть Xcode и вернуть копию
`cp ~/project.pbxproj.before-share ios/Runner.xcodeproj/project.pbxproj`
(файлы `ios/OgnelissShare` можно оставить — без цели они не мешают).

## 5. Вручную на developer.apple.com (только если автоматика не справилась)

Сайт **developer.apple.com → Account → Certificates, IDs & Profiles**.

1. **Identifiers → «+» → App IDs → Continue → App → Continue:**
   - Description: `Ogneliss Mail Share`;
   - Bundle ID: **Explicit** → `com.ogneliss.mail.share`;
   - Capabilities: отметьте **App Groups** → **Continue → Register**.
2. Откройте созданный `com.ogneliss.mail.share` → у **App Groups** —
   **Configure** (или Edit) → отметьте **`group.com.ogneliss.mail`** →
   **Continue → Save**. (Группа уже есть — её создали для виджетов; если
   нет: Identifiers → «+» → App Groups → `group.com.ogneliss.mail`.)
3. **Profiles → «+»:**
   - для телефона: **iOS App Development** → App ID
     `com.ogneliss.mail.share` → сертификат «Apple Development» → ваши
     устройства → имя `Ogneliss Share Dev` → **Generate → Download**;
   - для App Store: **App Store Connect** → тот же App ID → сертификат
     «Apple Distribution» → имя `Ogneliss Share AppStore` → **Generate →
     Download**.
   Дважды щёлкните скачанные файлы — они попадут в Xcode.
4. В Xcode: TARGETS → OgnelissShare → **Signing & Capabilities** → снять
   «Automatically manage signing» → **Provisioning Profile** — выбрать
   `Ogneliss Share Dev` (Debug) и `Ogneliss Share AppStore` (Release).
   Тогда и у Runner подпись должна быть ручной с его профилями; проще —
   вернуть автоматическую подпись, когда App ID уже создан: Xcode
   подхватит его сам.

Сертификаты в разделе **Certificates** для расширения создавать не нужно.
