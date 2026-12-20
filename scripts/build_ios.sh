#!/usr/bin/env bash
# Сборка Ogneliss Mail для iPhone/iPad на Mac.
#
#   scripts/build_ios.sh --check              проверить окружение (Xcode, Flutter, CocoaPods)
#   scripts/build_ios.sh --run                запуск на iPhone (по кабелю/Wi-Fi) или в симуляторе
#   scripts/build_ios.sh                      IPA для TestFlight / App Store
#   scripts/build_ios.sh --upload             IPA и выгрузка в App Store Connect (TestFlight)
#   scripts/build_ios.sh --team ABCDE12345    запомнить команду разработчика (один раз)
#   scripts/build_ios.sh --prepare            только подготовить (пакеты, pod install, подпись)
#                                             — дальше Product → Archive в Xcode
#   scripts/build_ios.sh --upgrade            обновить пакеты (flutter pub upgrade) — только
#                                             отдельным шагом, не при выпуске (2.7.10)
#
# Пакеты — те же версии, что в проверочной сборке на GitHub (flutter pub
# upgrade): pubspec.lock в архив не входит, а прежний держал старые версии —
# 08.11.2026 закреплённый archive 4.5.2 сломал сборку («writeRange isn't
# defined in a superclass»).
#
# Команда разработчика хранится ВНЕ проекта: ~/.ogneliss/ios_signing.xcconfig.
# Новый архив проекта её не затирает — при каждом запуске скрипт копирует её
# в ios/Flutter/Signing.xcconfig. Файл проекта Xcode (project.pbxproj) в архив
# не входит (там — project.pbxproj.base): настройки, сделанные в Xcode,
# сохраняются. Подробно — docs/guides/IOS_XCODE_SETUP.md.
#
# Переменные окружения (по желанию):
#   TEAM_ID            — команда разработчика (вместо --team)
#   ASC_KEY_ID, ASC_ISSUER_ID — ключ App Store Connect API для --upload; файл ключа
#                        ~/.appstoreconnect/private_keys/AuthKey_<ASC_KEY_ID>.p8
#   KEYCHAIN_PASSWORD  — пароль входа на Mac: при сборке по SSH (из Windows)
#                        связка ключей заблокирована, и подпись без неё не пройдёт.
# Секреты сборки — config/dart_defines.json (тот же файл, что для Android).
set -euo pipefail
cd "$(dirname "$0")/.."

MODE=build
# Версии пакетов — из pubspec.lock в git (2.7.10, решение владельца
# 01.12.2026: «сюрпризы от библиотек»): каждая сборка — те же версии.
# flutter pub get, а не --enforce-lockfile (02.12.2026): служебные пакеты
# Flutter (test_api и т. п.) задаёт сама версия Flutter — 3.50.0 на Mac
# требовал test_api 0.7.14, а в файле было 0.7.12, и сборка
# останавливалась. pub get меняет только такие пакеты, остальные — как в
# файле.
KEEP_LOCK=1
while [[ $# -gt 0 ]]; do
  case "$1" in
    --keep-lock) KEEP_LOCK=1 ;;
    --upgrade) KEEP_LOCK=0 ;;
    --check) MODE=check ;;
    --run) MODE=run ;;
    --prepare) MODE=prepare ;;
    --upload) MODE=upload ;;
    --team) TEAM_ID="$2"; shift ;;
    *) echo "Неизвестный параметр: $1"; exit 2 ;;
  esac
  shift
done

say() { printf '\n== %s\n' "$*"; }
fail() { printf '\n✗ %s\n' "$*"; exit 1; }

say "Окружение"
xcodebuild -version >/dev/null 2>&1 || fail "Нет Xcode. App Store → Xcode, затем: sudo xcodebuild -license accept && xcodebuild -runFirstLaunch"
xcodebuild -version | head -1
command -v flutter >/dev/null || fail "Нет flutter в PATH (brew install --cask flutter или git clone -b stable https://github.com/flutter/flutter)"
# Rust (rustup) — ядро перетаскивания вложений (super_drag_and_drop, 1.15.0)
# собирается из исходников; нужную версию Rust rustup скачает сам.
command -v rustup >/dev/null 2>&1 || [ -x "$HOME/.cargo/bin/rustup" ] || {
  echo "Нет Rust (rustup). Установите: curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh  (или https://rustup.rs)"; exit 1; }
FV=$(flutter --version 2>/dev/null | head -1 | awk '{print $2}')
echo "Flutter $FV"
case "$FV" in 3.5[0-9]*|3.[6-9][0-9]*|3.[1-9][0-9][0-9]*|[4-9].*) ;; *) fail "Нужен Flutter 3.50 или новее (сейчас $FV): flutter upgrade" ;; esac
command -v pod >/dev/null || fail "Нет CocoaPods: brew install cocoapods"
echo "CocoaPods $(pod --version)"
xcrun simctl list runtimes 2>/dev/null | grep -q iOS || echo "⚠ Нет симулятора iOS: xcodebuild -downloadPlatform iOS"
[[ "$MODE" == check ]] && { flutter doctor -v | sed -n '1,40p'; exit 0; }

# Файлы, удалённые из проекта, но оставшиеся после распаковки архива поверх
# папки, — убрать (как scripts/remove_stale_files.ps1 на Windows).
bash scripts/remove_stale_files.sh

# Файл проекта Xcode: в архиве его нет (чтобы не затирать настройки Xcode),
# есть project.pbxproj.base. Новая папка — берём базовый.
PBX=ios/Runner.xcodeproj/project.pbxproj
if [[ ! -f "$PBX" && -f "$PBX.base" ]]; then
  cp "$PBX.base" "$PBX"
  echo "Файл проекта Xcode создан из project.pbxproj.base"
fi
if [[ -f "$PBX.base" ]]; then
  NEW=$(shasum -a 256 "$PBX.base" | cut -c1-16)
  OLD=$(cat ios/Runner.xcodeproj/.base_seen 2>/dev/null || true)
  if [[ -n "$OLD" && "$OLD" != "$NEW" ]]; then
    echo "⚠ В архиве изменился базовый файл проекта Xcode (project.pbxproj.base)."
    echo "  Ваш project.pbxproj не тронут; что поменялось и нужно ли переносить — CHANGELOG."
  fi
  echo "$NEW" > ios/Runner.xcodeproj/.base_seen
fi
# Остальные файлы, которые ведёт Xcode (схема, настройки рабочих
# пространств, права виджетов, 1.10.5), лежат в архиве в ios/xcode-base/:
# распаковка поверх папки их не перезаписывает. Своего файла нет (новая
# папка) — берём копию оттуда; есть — не трогаем.
if [[ -d ios/xcode-base ]]; then
  while IFS= read -r f; do
    f="${f#./}"
    if [[ ! -e "ios/$f" ]]; then
      mkdir -p "ios/$(dirname "$f")"
      cp "ios/xcode-base/$f" "ios/$f"
      echo "Создан ios/$f из ios/xcode-base"
    fi
  done < <(cd ios/xcode-base && find . -type f)
fi
# Языки iPhone (1.8.0): InfoPlist.strings и подписи виджетов на всех языках
# приложения — недостающие дописываются в проект Xcode (остальное в нём не
# трогается; копия прежнего — project.pbxproj.bak).
if [[ -f "$PBX" ]]; then
  python3 scripts/ios_localizations.py "$PBX" || echo "⚠ Языки iPhone не добавлены в проект Xcode — запустите: python3 scripts/ios_localizations.py"
fi

# Команда разработчика: ~/.ogneliss/ios_signing.xcconfig (вне проекта) →
# ios/Flutter/Signing.xcconfig (в git и архив не попадает).
KEEP="$HOME/.ogneliss/ios_signing.xcconfig"
if [[ -n "${TEAM_ID:-}" ]]; then
  mkdir -p "$(dirname "$KEEP")"
  printf 'DEVELOPMENT_TEAM = %s\nCODE_SIGN_STYLE = Automatic\n' "$TEAM_ID" > "$KEEP"
  echo "Команда разработчика: $TEAM_ID (сохранена в $KEEP)"
fi
if [[ -f "$KEEP" ]]; then
  cp "$KEEP" ios/Flutter/Signing.xcconfig
  grep DEVELOPMENT_TEAM "$KEEP" | sed 's/^/Подпись: /'
elif [[ -f ios/Flutter/Signing.xcconfig ]]; then
  # Файл от прежних версий скрипта — сохраняем его и вне проекта.
  mkdir -p "$(dirname "$KEEP")"
  cp ios/Flutter/Signing.xcconfig "$KEEP"
elif [[ ! -f ios/Flutter/Signing.xcconfig ]]; then
  echo "⚠ Команда не задана: укажите --team ABCDE12345 (developer.apple.com → Membership → Team ID)"
  echo "  или выберите Team в Xcode: ios/Runner.xcworkspace → Runner → Signing & Capabilities."
fi

# Сборка для App Store без Team не подпишется — останавливаемся сразу, а не
# после 10 минут сборки (симулятору и --prepare Team не нужен).
if [[ ( "$MODE" == build || "$MODE" == upload ) && ! -f ios/Flutter/Signing.xcconfig ]]; then
  fail "Сначала один раз: scripts/build_ios.sh --team ABCDE12345 --upload
  Team ID: developer.apple.com → Account → Membership details (10 символов)."
fi

# Пустой массив + set -u в bash 3.2 (macOS) — «unbound variable» (17.10):
# поэтому ниже массив раскрывается как ${DEFINES[@]+"${DEFINES[@]}"}.
DEFINES=()
if [[ -f config/dart_defines.json ]]; then
  DEFINES+=(--dart-define-from-file=config/dart_defines.json)
else
  echo "⚠ Нет config/dart_defines.json — вход через OAuth-прокси (Gmail, Яндекс, Mail.ru, Outlook) работать не будет"
fi

say "Зависимости"
# Плагины iPhone — через Swift Package Manager (14.11.2026): receive_sharing_intent
# новых версий собирается только так («only compatible with Swift Package
# Manager»). Настройка Flutter общая для всех проектов, а build_macos.sh её
# выключает (macOS — через CocoaPods, как в сборке на GitHub), поэтому — здесь.
flutter config --enable-swift-package-manager >/dev/null
if ! flutter config --list 2>/dev/null | grep -Eiq 'enable-swift-package-manager: *true'; then
  echo "⚠ Swift Package Manager не включился — выполните: flutter config --enable-swift-package-manager"
fi
# Файлы шаблона Xcode в папке виджетов (Xcode 16+ кладёт их при создании цели):
# второй @main — «'main' attribute can only apply to one type in a module»
# (сборка владельца 14.11.2026). Наши файлы — OgnelissWidgets.swift и прочие из
# архива; шаблонные — удалить.
tpl=()
for f in OgnelissWidgetsBundle.swift OgnelissWidgetsControl.swift OgnelissWidgetsLiveActivity.swift AppIntent.swift; do
  [[ -f "ios/OgnelissWidgets/$f" ]] && tpl+=("ios/OgnelissWidgets/$f")
done
if (( ${#tpl[@]} )); then
  echo "✗ В папке виджетов остались файлы шаблона Xcode — удалите их и запустите снова:"
  echo "    rm ${tpl[*]}"
  exit 1
fi
if [[ "$KEEP_LOCK" == 1 ]]; then flutter pub get; else flutter pub upgrade; fi
# Код базы (drift) — всегда заново, под установленную версию drift: файл,
# сгенерированный другой версией drift_dev, не собирается («Method not found:
# '$_getPrefetchedDataByColumns'», 29.10.2026 — в архиве лежал файл от drift
# 2.35.3, а на Mac стоял 2.35.2). Без изменений — секунды.
dart run build_runner build --delete-conflicting-outputs
# Podfile.lock может держать старые версии зависимостей плагинов после
# flutter pub upgrade (30.11.2026, macOS: AppAuth 1.7.4 против 2.1.0) — тогда
# pod update, как без Podfile.lock в сборке на GitHub.
PODLOG=$(mktemp)
if ! (cd ios && pod install --repo-update 2>&1 | tee "$PODLOG"; exit "${PIPESTATUS[0]}"); then
  grep -q "could not find compatible versions" "$PODLOG" || fail "pod install не прошёл — причина в строках с [!] выше"
  say "Podfile.lock держит старые версии зависимостей — pod update"
  (cd ios && pod update) || fail "pod update не прошёл — причина в строках с [!] выше"
fi
# «Поделиться»: код пакета receive_sharing_intent, нужный расширению, лежит в
# ios/OgnelissShare (RSI*.swift); пакет, подключённый к расширению отдельно,
# дублирует пакет приложения («multiple similar targets», «Conflicting identity
# for flutterframework») — docs/guides/IOS_SHARE_EXTENSION.md, шаг 1.8.
PBX=ios/Runner.xcodeproj/project.pbxproj
if [[ -f "$PBX" ]] && grep -q 'productName = "receive-sharing-intent"' "$PBX"; then
  echo "⚠ «Поделиться»: к расширению подключён пакет receive_sharing_intent — удалите его в Xcode:"
  echo "  docs/guides/IOS_SHARE_EXTENSION.md, шаг 1.8 («Если пакет уже добавляли»)"
fi
if grep -q '^import receive_sharing_intent' ios/OgnelissShare/ShareViewController.swift 2>/dev/null; then
  echo "⚠ «Поделиться»: ios/OgnelissShare/ShareViewController.swift — старый, с import receive_sharing_intent;"
  echo "  возьмите файл из архива (с RSIShareViewController.swift, RSIComposeView.swift, RSIShared.swift)"
fi
# Ядро Rust (super_native_extensions) собирается из исходников; сборщик сам
# ставит Rust нужной версии и цель aarch64-apple-ios (packages/
# native_toolchain_rust, 2.3.0: раньше цели не было — «could not compile
# `cfg-if` … due to 1 previous error» на каждом крейте).
echo "Первая сборка ядра Rust (перетаскивание вложений) — несколько минут: скачиваются Rust нужной версии и цель платформы."

if [[ -n "${KEYCHAIN_PASSWORD:-}" ]]; then
  security unlock-keychain -p "$KEYCHAIN_PASSWORD" "$HOME/Library/Keychains/login.keychain-db"
fi

if [[ "$MODE" == prepare ]]; then
  # Версия, номер сборки и dart-define — в Generated.xcconfig, как при flutter build.
  flutter build ios --config-only --release ${DEFINES[@]+"${DEFINES[@]}"}
  say "Готово к сборке в Xcode"
  echo "open ios/Runner.xcworkspace → схема Runner, Any iOS Device (arm64) → Product → Archive"
  exit 0
fi

if [[ "$MODE" == run ]]; then
  say "Запуск"
  # Устройство: DEVICE=<id или имя> (iPhone по кабелю — см. flutter devices);
  # иначе — симулятор iPhone: запущенный или первый доступный (в Xcode 26 —
  # iPhone 17…, «iPhone 16» может не быть).
  DEV=()
  if [[ -n "${DEVICE:-}" ]]; then
    DEV=(-d "$DEVICE")
  else
    xcrun simctl list runtimes 2>/dev/null | grep -q '^iOS' ||
      fail "Нет симулятора iOS: xcodebuild -downloadPlatform iOS (несколько ГБ), затем снова --run"
    SIM=$(xcrun simctl list devices booted | grep -E '^ +iP(hone|ad)' | grep -Eo '[0-9A-F-]{36}' | head -1 || true)
    if [[ -z "$SIM" ]]; then
      SIM=$(xcrun simctl list devices available | grep -E '^ +iPhone' | grep -Eo '[0-9A-F-]{36}' | head -1 || true)
      [[ -n "$SIM" ]] || fail "Нет симулятора iPhone: Xcode → Window → Devices and Simulators → Simulators → +"
      xcrun simctl boot "$SIM" || true
    fi
    open -a Simulator || true
    echo "Симулятор: $(xcrun simctl list devices | grep "$SIM" | sed 's/^ *//')"
    DEV=(-d "$SIM")
  fi
  flutter run "${DEV[@]}" ${DEFINES[@]+"${DEFINES[@]}"}
  exit 0
fi

say "Сборка IPA $(grep '^version:' pubspec.yaml | awk '{print $2}')"
# Архив собирает flutter. Подпись и IPA — xcodebuild с -allowProvisioningUpdates:
# автоматическая подпись сама создаёт сертификат распространения и профиль.
# У «flutter build ipa» без этого архив собирался, а подпись падала
# («No signing certificate "iOS Distribution"», 17.10.2026) — и сборку
# приходилось загружать из Xcode, где AppDelegate не находил модули плагинов.
ARCHIVE=build/ios/archive/Runner.xcarchive
rm -rf "$ARCHIVE" build/ios/ipa
flutter build ipa --release ${DEFINES[@]+"${DEFINES[@]}"} || true
[[ -d "$ARCHIVE" ]] || fail "Архив не собран — ошибка выше (это не подпись)"
# «Поделиться»: App Store отклоняет расширение без NSExtension в Info.plist
# («90348: Missing Info.plist key … NSExtensionPointIdentifier», 30.11.2026) —
# так бывает, если у цели OgnelissShare Xcode генерирует свой Info.plist вместо
# нашего. Проверяем до подписи и выгрузки.
SHARE_PLIST="$ARCHIVE/Products/Applications/Runner.app/PlugIns/OgnelissShare.appex/Info.plist"
if [[ -f "$SHARE_PLIST" ]] && ! /usr/libexec/PlistBuddy -c 'Print :NSExtension:NSExtensionPointIdentifier' "$SHARE_PLIST" >/dev/null 2>&1; then
  fail "«Поделиться»: в Info.plist расширения нет NSExtension — у цели OgnelissShare в Build Settings: Info.plist File = OgnelissShare/Info.plist, Generate Info.plist File = No (docs/guides/IOS_SHARE_EXTENSION.md, шаг 1.7)"
fi
# Расширение уведомлений (этап В): без NSExtension iOS его не запустит, а App
# Store отклонит сборку — тот же случай, что с «Поделиться».
NOTIF_PLIST="$ARCHIVE/Products/Applications/Runner.app/PlugIns/OgnelissNotifications.appex/Info.plist"
if [[ -f "$NOTIF_PLIST" ]] && ! /usr/libexec/PlistBuddy -c 'Print :NSExtension:NSExtensionPrincipalClass' "$NOTIF_PLIST" >/dev/null 2>&1; then
  fail "Уведомления: в Info.plist расширения нет NSExtension — у цели OgnelissNotifications в Build Settings: Info.plist File = OgnelissNotifications/Info.plist, Generate Info.plist File = No (docs/guides/IOS_PUSH_SETUP.md, раздел 2)"
fi
# Версия и сборка расширений — как у приложения (90056 / 90057 / 90360 «missing
# CFBundleVersion … OgnelissShare.appex», 30.11.2026): пусто, если цели не
# назначен свой xcconfig (Share.xcconfig, Widgets.xcconfig,
# Notifications.xcconfig) — Runner → PROJECT
# → Info → Configurations.
APP_PLIST="$ARCHIVE/Products/Applications/Runner.app/Info.plist"
pv() { /usr/libexec/PlistBuddy -c "Print :$2" "$1" 2>/dev/null || true; }
APP_VER="$(pv "$APP_PLIST" CFBundleShortVersionString) ($(pv "$APP_PLIST" CFBundleVersion))"
# Имена переменных — в фигурных скобках: bash 3.2 на Mac считает «» и другие
# не-ASCII знаки сразу после $имя частью имени («ver?: unbound variable»,
# 01.12.2026).
BAD_EXT=""
for ext in OgnelissShare:Share OgnelissWidgetsExtension:Widgets OgnelissNotifications:Notifications; do
  name=${ext%%:*}; cfg=${ext##*:}
  plist="$ARCHIVE/Products/Applications/Runner.app/PlugIns/${name}.appex/Info.plist"
  [[ -f "$plist" ]] || continue
  ver="$(pv "$plist" CFBundleShortVersionString) ($(pv "$plist" CFBundleVersion))"
  echo "Версия ${name}: ${ver}"
  if [[ "$ver" != "$APP_VER" ]]; then
    [[ "$ver" == " ()" ]] && ver="пусто"
    BAD_EXT+="  ${name}: «${ver}» — нужен ${cfg} (${cfg}.xcconfig)"$'\n'
  fi
done
if [[ -n "$BAD_EXT" ]]; then
  printf '\nВерсия приложения: %s. У расширений другая:\n%s' "$APP_VER" "$BAD_EXT"
  fail "Xcode → проект Runner (синий значок) → PROJECT Runner → Info → Configurations: в Debug, Release и Profile у строки расширения — xcconfig из списка выше; у цели расширения в Build Settings удалите значения Marketing Version и Current Project Version (выделить → Delete). Затем снова scripts/build_ios.sh --upload"
fi

TEAM=$(sed -n 's/^DEVELOPMENT_TEAM *= *//p' ios/Flutter/Signing.xcconfig 2>/dev/null | head -1 || true)
export_archive() { # $1: export | upload
  local opts
  opts="$(mktemp -d)/ExportOptions.plist"
  cat > "$opts" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>method</key><string>app-store-connect</string>
  <key>destination</key><string>$1</string>
  <key>signingStyle</key><string>automatic</string>
  ${TEAM:+<key>teamID</key><string>$TEAM</string>}
  <key>manageAppVersionAndBuildNumber</key><false/>
  <key>uploadSymbols</key><true/>
</dict>
</plist>
PLIST
  xcodebuild -exportArchive -archivePath "$ARCHIVE" -exportOptionsPlist "$opts" \
    -exportPath build/ios/ipa -allowProvisioningUpdates
}
organizer_hint() {
  echo "Архив готов: $ARCHIVE — открываю в Xcode (Organizer)."
  echo "Там: Distribute App → App Store Connect → Upload. Собирать заново в Xcode не нужно."
  open "$ARCHIVE" || true
}

IPA=$(ls -t build/ios/ipa/*.ipa 2>/dev/null | head -1 || true)
if [[ -z "$IPA" ]]; then
  say "Подпись (xcodebuild -exportArchive)"
  [[ -n "$TEAM" ]] || echo "⚠ Команда не задана: scripts/build_ios.sh --team ABCDE12345"
  export_archive export || { organizer_hint; fail "Подпись не прошла: войдите в Apple ID команды в Xcode → Settings → Accounts"; }
  IPA=$(ls -t build/ios/ipa/*.ipa 2>/dev/null | head -1 || true)
fi
[[ -n "$IPA" ]] && echo "Готово: $IPA"

if [[ "$MODE" == upload ]]; then
  say "Выгрузка в App Store Connect"
  if [[ -n "${ASC_KEY_ID:-}" && -n "${ASC_ISSUER_ID:-}" ]]; then
    xcrun altool --upload-app -t ios -f "$IPA" --apiKey "$ASC_KEY_ID" --apiIssuer "$ASC_ISSUER_ID"
  else
    # Без ключа API — учётной записью Xcode (Settings → Accounts).
    export_archive upload || { organizer_hint; fail "Выгрузка не прошла"; }
  fi
  echo "Сборка загружена: через 10–30 минут она появится в App Store Connect → TestFlight."
else
  echo "Загрузка: scripts/build_ios.sh --upload, приложение Transporter (перетащить IPA)"
  echo "или open $ARCHIVE → Distribute App."
fi
