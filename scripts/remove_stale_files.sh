#!/usr/bin/env bash
# Удаляет файлы, которые убраны из проекта, но остались в папке после
# распаковки нового архива поверх старого (распаковка только добавляет и
# заменяет файлы). То же, что scripts/remove_stale_files.ps1 на Windows.
# Список — tool/dev/removed_files.txt (обновляется при каждой сборке архива).
# Запуск из любой папки:  bash scripts/remove_stale_files.sh
set -euo pipefail
cd "$(dirname "$0")/.."
LIST=tool/dev/removed_files.txt
removed=0
if [[ -f "$LIST" ]]; then
  while IFS= read -r line || [[ -n "$line" ]]; do
    line=${line%$'\r'}
    [[ -z "$line" || "$line" == \#* ]] && continue
    # Только пути внутри проекта.
    [[ "$line" == /* || "$line" == *..* ]] && continue
    if [[ -f "$line" ]]; then
      rm -f -- "$line"
      echo "удалён: $line"
      removed=$((removed + 1))
    fi
  done < "$LIST"
fi
# Свои .dart_tool и pubspec.lock в packages/* остаются после dart pub get
# внутри пакета (проверка подключения из консоли — docs/guides/GATEWAY_CHECK.md).
# Приложение подключает эти пакеты по пути и берёт зависимости из корня
# проекта, а анализатор для файлов пакета — из его собственной, старой папки
# .dart_tool (21.12.2026: xml 6 вместо 7 — ошибки flutter analyze в
# packages/mail_engine). Как в scripts/remove_stale_files.ps1.
for pkg in packages/*/; do
  for name in .dart_tool pubspec.lock; do
    if [[ -e "$pkg$name" ]]; then
      rm -rf -- "$pkg$name"
      echo "удалён: $pkg$name"
      removed=$((removed + 1))
    fi
  done
done
[[ $removed -gt 0 ]] && echo "Устаревших файлов удалено: $removed"
exit 0
