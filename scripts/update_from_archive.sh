#!/usr/bin/env bash
# Обновить папку проекта из архива новой версии (Mac; работает и на Linux).
#
#   bash scripts/update_from_archive.sh ~/Downloads/ogneliss-mail-2.7.6.zip
#
# Файлы архива заменяют свои, а то, чего в архиве нет, остаётся на месте:
# файл проекта Xcode, права приложения, Pods, подпись (папка ios), папка
# macos, ключи и настройки сборки.
#
# Почему не Finder (замечание владельца 29.11.2026: «при загрузке архива в ту
# же папку ломаются файлы проекта iOS, для macOS всё отлично»): при
# перетаскивании папки ответ «Заменить» заменяет её ЦЕЛИКОМ — у ios
# пропадали project.pbxproj, Runner.entitlements, Pods и всё, что Xcode ведёт
# сам (в архиве их нет — см. tool/dev/make_archive.sh). Папки macos в архиве
# нет вовсе, поэтому её Finder не трогал. Объединяет папки только ответ
# «Объединить» (держать Option при перетаскивании) — или этот скрипт.
#
# Перед копированием — копия файлов Xcode в ~/.ogneliss/xcode-backup/<дата>/;
# после — удаление файлов, убранных из проекта (remove_stale_files.sh).
set -euo pipefail
ZIP="${1:-}"
if [[ -z "$ZIP" || ! -f "$ZIP" ]]; then
  echo "Укажите архив: bash scripts/update_from_archive.sh ~/Downloads/ogneliss-mail-X.Y.Z.zip"
  exit 1
fi
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
unzip -q "$ZIP" -d "$TMP"
SRC="$TMP/ogneliss-mail"
[[ -d "$SRC" ]] || { echo "В архиве нет папки ogneliss-mail — это не архив проекта"; exit 1; }

# Копия того, что ведут Xcode и владелец (и что архив может заменить).
BK="$HOME/.ogneliss/xcode-backup/$(date +%Y%m%d-%H%M%S)"
SAVE=(ios/Runner.xcodeproj/project.pbxproj ios/Runner/Runner.entitlements ios/Flutter/Signing.xcconfig
      ios/Runner.xcworkspace/contents.xcworkspacedata ios/Runner/Info.plist ios/OgnelissWidgets/Info.plist
      ios/OgnelissShare/Info.plist ios/Podfile)
saved=0
for f in "${SAVE[@]}"; do
  if [[ -f "$ROOT/$f" ]]; then
    mkdir -p "$BK/$(dirname "$f")"
    cp -p "$ROOT/$f" "$BK/$f"
    saved=$((saved + 1))
  fi
done

# Объединение: файлы архива заменяют свои, остальные не удаляются.
if command -v ditto >/dev/null 2>&1; then
  ditto "$SRC" "$ROOT"
else
  cp -R "$SRC/." "$ROOT/"
fi
bash "$ROOT/scripts/remove_stale_files.sh"

echo "Обновлено до $(grep '^version:' "$ROOT/pubspec.yaml" | awk '{print $2}')"
[[ $saved -gt 0 ]] && echo "Копия файлов Xcode: $BK"
# Что из файлов Xcode пришло новым с архивом (новые ключи описаны в «Что
# нового» и шагах владельца) — свои правки в них, сделанные в Xcode, в копии.
changed=()
for f in ios/Runner/Info.plist ios/OgnelissWidgets/Info.plist ios/OgnelissShare/Info.plist ios/Podfile; do
  if [[ -f "$BK/$f" && -f "$ROOT/$f" ]] && ! cmp -s "$BK/$f" "$ROOT/$f"; then
    changed+=("$f")
  fi
done
if (( ${#changed[@]} )); then
  echo "С архивом пришли новые: ${changed[*]} (прежние — в копии выше)"
fi
exit 0
