#!/bin/bash
# Закрытая резервная копия файлов, которых нет в репозитории: проект Xcode
# владельца, подпись, ключи сборки. Один зашифрованный образ (AES-256), пароль
# спрашивает macOS. В сеть ничего не отправляет, файлы проекта не меняет.
#   bash tool/release/backup_private.sh [папка для образа]
# Подробно — docs/release/BACKUP_KEYS.md.
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
out="${1:-$HOME/Desktop}"
name="ogneliss-private-$(date +%F)"

files=()
missing=()
need() { # путь — зачем
  if [ -e "$root/$1" ]; then files+=("$1"); else missing+=("$1 — $2"); fi
}
need ios/Runner.xcodeproj/project.pbxproj "проект Xcode (iPhone)"
need ios/Runner/Runner.entitlements "права приложения iPhone"
need ios/Flutter/Signing.xcconfig "команда разработчика Apple"
need android/key.properties "пароль ключа подписи Android"
need android/app/google-services.json "уведомления Android"
need ios/Runner/GoogleService-Info.plist "уведомления iPhone"
need config/dart_defines.json "ключи сборки"
need scripts/.env.build "ключи сборки (скрипты)"
# Схемы и права расширений: новые появляются в Xcode, поэтому — все.
while IFS= read -r f; do files+=("${f#"$root"/}"); done < <(
  find "$root/ios" "$root/macos" \( -name Pods -o -name build -o -name .symlinks -o -name ephemeral \) -prune -o \
    \( -name '*.entitlements' -o -name '*.xcscheme' -o -name '*.xcconfig' \) -type f -print 2>/dev/null)

# Папку macos/ создаёт scripts/build_macos.sh: есть — сохраняем и её проект.
if [ -e "$root/macos/Runner.xcodeproj/project.pbxproj" ]; then files+=(macos/Runner.xcodeproj/project.pbxproj); fi

extra="$root/../ogneliss-private-extra"
echo "Войдёт в копию:"
printf '%s\n' "${files[@]}" | sort -u | sed 's/^/  /'
if [ -d "$extra" ]; then echo "  и папка ogneliss-private-extra"; fi
if [ ${#missing[@]} -gt 0 ]; then
  echo "Не найдено (проверьте, нужно ли):"
  printf '  %s\n' "${missing[@]}"
fi
if [ "${BACKUP_LIST_ONLY:-}" = 1 ]; then exit 0; fi

if ! command -v hdiutil >/dev/null; then
  echo "Образ создаётся на Mac: здесь нет hdiutil." >&2
  exit 1
fi
image="$out/$name.dmg"
if [ -e "$image" ]; then
  echo "Уже есть $image — переименуйте или уберите его." >&2
  exit 1
fi
umask 077
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/$name"
printf '%s\n' "${files[@]}" | sort -u | while IFS= read -r f; do
  mkdir -p "$tmp/$name/$(dirname "$f")"
  cp -p "$root/$f" "$tmp/$name/$f"
done
if [ -d "$extra" ]; then cp -Rp "$extra" "$tmp/$name/"; fi
hdiutil create -encryption AES-256 -volname "$name" -srcfolder "$tmp/$name" -format UDRO "$image"
echo "Готово: $image"
echo "Откройте его и проверьте. Вторую копию — в другое место, пароль — отдельно."
echo "Не забудьте: ключ подписи Android (.jks), сертификат Apple (.p12), ключ уведомлений (.p8), .env серверов."
