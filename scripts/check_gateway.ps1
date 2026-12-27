# Проверка шлюза Exchange: кого он пропускает (HTTP 403).
# Перебирает, чем соединяться и кем представиться, и выводит таблицу. Тот же движок,
# что в приложении (packages\mail_engine\bin\connect_test.dart); каждый вариант —
# отдельный запуск. Писем не отправляет и не удаляет. Подробно —
# docs\guides\GATEWAY_CHECK.md.
#
# Запуск из корня проекта (пароль спросит скрыто):
#   powershell -ExecutionPolicy Bypass -File scripts\check_gateway.ps1 -Email ivanov@corp.ru -Server mail.corp.ru -Domain CORP
#
# Ещё параметры:
#   -Via winhttp,dart    чем соединяться: winhttp, winhttp-h2, winhttp-tls12 (сеть Windows), curl,
#                        dart (как приложение сейчас), dart-case. По умолчанию — всё, кроме двух последних
#   -All                 все варианты, кем представиться (по умолчанию — четыре основных)
#   -Ua "строка|ещё"     проверить и свои строки User-Agent (через |)
#   -Only "iPhone"       только варианты, в названии которых есть это слово
#   -Pause 10            секунд между вариантами
#   -Insecure            не проверять сертификат сервера (если Windows его не знает)
param(
    [Parameter(Mandatory = $true)][string]$Email,
    [string]$Server = '',
    [string]$Domain = '',
    [string[]]$Via = @('winhttp', 'winhttp-h2', 'winhttp-tls12', 'curl'),
    [string]$Ua = '',
    [string]$Only = '',
    [int]$Pause = 10,
    [switch]$All,
    [switch]$Insecure
)
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
# «-File … -Via curl,dart» приходит одной строкой.
$Via = @($Via | ForEach-Object { $_ -split ',' } | ForEach-Object { $_.Trim() } | Where-Object { $_ })

$variants = @(
    @{ Name = 'Почта Windows'; Args = @('--as', 'windows') }
    @{ Name = 'Outlook (EWS)'; Args = @('--as', 'windows', '--transport', 'ews') }
    @{ Name = 'Почта iPhone'; Args = @('--as', 'iphone') }
    @{ Name = 'Почта iPad (как на Mac)'; Extra = $true; Args = @('--as', 'mac') }
    @{ Name = 'Почта Android'; Extra = $true; Args = @('--as', 'android') }
    @{ Name = 'Ogneliss'; Args = @('--as', 'ogneliss') }
    @{ Name = 'без User-Agent'; Extra = $true; Args = @('--as', 'windows', '--ua', 'none') }
)
if (-not $All -and -not $Only) { $variants = @($variants | Where-Object { -not $_.Extra }) }
foreach ($u in ($Ua -split '\|' | ForEach-Object { $_.Trim() } | Where-Object { $_ })) { $variants += @{ Name = "свой: $u"; Args = @('--as', 'windows', '--ua', $u) } }
if ($Only) { $variants = @($variants | Where-Object { $_.Name -like "*$Only*" }) }
if ($variants.Count -eq 0) { Write-Host "Нет вариантов со словом «$Only»."; exit 2 }

$common = @('--email', $Email, '--quiet')
if ($Server) { $common += @('--server', $Server) }
if ($Domain) { $common += @('--domain', $Domain) }
if ($Insecure) { $common += '--insecure' }

$ownPassword = -not $env:OGN_PASSWORD
if ($ownPassword) {
    $secret = Read-Host "Пароль для $Email" -AsSecureString
    $env:OGN_PASSWORD = (New-Object System.Net.NetworkCredential('', $secret)).Password
}

$engine = Join-Path (Join-Path (Split-Path -Parent $PSScriptRoot) 'packages') 'mail_engine'
# Свои .dart_tool и pubspec.lock пакета мешают flutter analyze — убрать за собой.
$mine = @('.dart_tool', 'pubspec.lock' | ForEach-Object { Join-Path $engine $_ } | Where-Object { -not (Test-Path -LiteralPath $_) })
$rows = @()
Push-Location $engine
try {
    & dart pub get | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'dart pub get не выполнился — запустите его в packages\mail_engine и посмотрите ошибку.' }
    $first = $true
    :ways foreach ($way in $Via) {
        foreach ($v in $variants) {
            if (-not $first -and $Pause -gt 0) { Start-Sleep -Seconds $Pause }
            $first = $false
            Write-Host ''
            Write-Host "===== $($v.Name), соединение $way" -ForegroundColor Cyan
            $lines = New-Object System.Collections.ArrayList
            $argv = @('run', 'bin/connect_test.dart') + $common + @('--via', $way) + $v.Args
            # Предупреждения dart в stderr — не ошибка скрипта (PowerShell 5.1).
            $ErrorActionPreference = 'Continue'
            & dart $argv 2>&1 | ForEach-Object { [void]$lines.Add("$_"); Write-Host "$_" }
            $code = $LASTEXITCODE
            $ErrorActionPreference = 'Stop'
            # «Последний отказ сервера: 403 POST /…, Server: nginx, …»
            $refusal = [regex]::Matches(($lines -join "`n"), '(?m)\b([345]\d\d) (?:OPTIONS|POST|GET) [^\s,]+(?:, Server: ([^,\r\n]*))?')
            $http = ''; $who = ''
            if ($refusal.Count -gt 0) {
                $last = $refusal[$refusal.Count - 1]
                $http = $last.Groups[1].Value; $who = $last.Groups[2].Value
            }
            # Подключилось — только если пришли папки: при 401 на команды
            # проверка 2.10.0 писала «подключено» и «Папок: 0».
            $folders = @($lines | Where-Object { $_ -match '\(inbox, id ' }).Count -gt 0
            if (-not $folders -and -not $http) {
                $codes = [regex]::Matches(($lines -join "`n"), 'HTTP ([345]\d\d) \(')
                if ($codes.Count -gt 0) { $http = $codes[$codes.Count - 1].Groups[1].Value }
            }
            $badCert = @($lines | Where-Object { $_ -match '(?<!«)Сертификат \S+ не подтверждён' }).Count -gt 0
            if ($badCert) {
                # Остальные варианты ответят так же: до шлюза дело не дойдёт.
                $rows += [pscustomobject]@{ 'Вариант' = $v.Name; 'Соединение' = $way; 'Итог' = 'сертификат не подтверждён'; 'Кто ответил' = '' }
                break ways
            }
            $result = if ($code -eq 0 -and $folders) { 'ПОДКЛЮЧИЛОСЬ' }
                elseif ($http -eq '403') { 'отказ 403' }
                elseif ($http -eq '401') { 'шлюз пропустил, вход не принят (401)' }
                elseif ($http) { "ответ $http" }
                else { 'нет ответа' }
            $rows += [pscustomobject]@{ 'Вариант' = $v.Name; 'Соединение' = $way; 'Итог' = $result; 'Кто ответил' = $who }
        }
    }
}
finally {
    Pop-Location
    if ($ownPassword) { Remove-Item Env:OGN_PASSWORD -ErrorAction SilentlyContinue }
    foreach ($path in $mine) { Remove-Item -LiteralPath $path -Recurse -Force -ErrorAction SilentlyContinue }
}

Write-Host ''
Write-Host '===== Итог' -ForegroundColor Cyan
$rows | Format-Table -AutoSize | Out-String -Width 200 | Write-Host
if ($badCert) {
    Write-Host 'Windows не доверяет сертификату сервера, до шлюза запросы не дошли.' -ForegroundColor Yellow
    Write-Host 'Повторите ту же команду, добавив в конец: -Insecure'
    exit 1
}
$passed = @($rows | Where-Object { $_.'Итог' -ne 'отказ 403' -and $_.'Итог' -ne 'нет ответа' })
if ($passed.Count -gt 0) { Write-Host "Шлюз пропускает: $(($passed | ForEach-Object { "$($_.'Вариант') / $($_.'Соединение')" }) -join '; ')" }
else { Write-Host 'Ни один вариант не прошёл. Доступ закрывает организация: обратитесь в её ИТ-отдел, приложив время и ID из ответа шлюза.' }
