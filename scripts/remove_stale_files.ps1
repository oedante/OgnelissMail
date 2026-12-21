# Удаляет файлы, которые убраны из проекта, но остались в папке после
# распаковки нового архива поверх старого (распаковка только добавляет и
# заменяет файлы). Без этого flutter analyze и flutter test находят ошибки в
# уже несуществующем коде.
# Запуск из корня проекта:  powershell -ExecutionPolicy Bypass -File scripts\remove_stale_files.ps1
$root = Split-Path -Parent $PSScriptRoot
$list = Join-Path $root 'tool\dev\removed_files.txt'
$removed = 0
Get-Content $list -Encoding UTF8 | Where-Object { $_ -and -not $_.StartsWith('#') } | ForEach-Object {
    $path = Join-Path $root ($_ -replace '/', '\')
    if (Test-Path $path) {
        Remove-Item $path -Force
        Write-Host "удалён: $_"
        $removed++
    }
}
# Свои .dart_tool и pubspec.lock в packages\* остаются после dart pub get
# внутри пакета (проверка подключения из консоли — docs\guides\GATEWAY_CHECK.md).
# Приложение подключает эти пакеты по пути и берёт зависимости из корня
# проекта, а анализатор для файлов пакета — из его собственной, старой папки
# .dart_tool. 21.12.2026: xml 6 вместо 7 — пять ошибок flutter analyze в
# packages\mail_engine\lib\src\transport\ews_engine.dart.
$pkgs = Join-Path $root 'packages'
if (Test-Path $pkgs) {
    Get-ChildItem $pkgs -Directory | ForEach-Object {
        $dir = $_
        foreach ($name in '.dart_tool', 'pubspec.lock') {
            $path = Join-Path $dir.FullName $name
            if (Test-Path -LiteralPath $path) {
                try {
                    Remove-Item -LiteralPath $path -Recurse -Force -ErrorAction Stop
                    Write-Host "удалён: packages/$($dir.Name)/$name"
                    $removed++
                } catch {
                    Write-Host "не удалось удалить packages/$($dir.Name)/$name — $($_.Exception.Message)"
                }
            }
        }
    }
}
Write-Host "Готово, удалено: $removed"
