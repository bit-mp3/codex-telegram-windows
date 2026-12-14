param([string]$PythonPath)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'Telegram.ps1')
$root = Join-Path $env:LOCALAPPDATA 'CodexTelegramWindows'
$path = Join-Path $root 'config.json'
if (-not $PythonPath) {
    $PythonPath = (Get-Command python.exe -CommandType Application | Select-Object -First 1).Source
}
$PythonPath = (Resolve-Path -LiteralPath $PythonPath).Path
& $PythonPath -c 'import sys; sys.exit(sys.version_info < (3,10))'
if ($LASTEXITCODE -ne 0) { throw 'Нужен Python 3.10 или новее. Используйте -PythonPath.' }
& $PythonPath -c 'from PIL import Image'
if ($LASTEXITCODE -ne 0) { throw 'Установите Pillow в выбранный Python для работы превью. См. README.' }
if (-not (Test-Path "$env:SystemRoot\System32\curl.exe")) { throw 'Не найден curl.exe Windows.' }
$secret = Read-Host 'Вставьте токен от @BotFather' -AsSecureString
$script:config = @{botToken=[Net.NetworkCredential]::new('', $secret).Password}
if ($script:config.botToken -notmatch '^[0-9]+:[a-zA-Z0-9_-]+$') { throw 'Проверьте формат токена.' }
$bot = Invoke-Api 'getMe' @{}
if ((Invoke-Api 'getWebhookInfo' @{}).url) { throw 'Для этого бота активен webhook. Создайте отдельного бота.' }
$code = [guid]::NewGuid().ToString('N').Substring(0,16)
Write-Host "Откройте https://t.me/$($bot.username) и отправьте в личный чат эту строку в течение трёх минут"
Write-Host "/start $code" -ForegroundColor Cyan
$end = [DateTime]::UtcNow.AddMinutes(3)
$owner = $null
$offset = 0L
while (-not $owner -and [DateTime]::UtcNow -lt $end) {
    $updates = @(Invoke-Api 'getUpdates' @{offset=$offset; timeout=5; allowed_updates=@('message','callback_query')})
    foreach ($update in $updates) {
        $offset = [long]$update.update_id + 1
        $m = $update.message
        if ($m.chat.type -eq 'private' -and [string]$m.chat.id -eq [string]$m.from.id -and
            [string]$m.chat.id -match '^[1-9][0-9]+$' -and $m.text -ceq "/start $code") {
            $owner = [string]$m.chat.id
            break
        }
    }
}
if (-not $owner) { throw 'Время истекло. Запустите Setup.ps1 ещё раз.' }
if (Test-Path $path) {
    $old = Get-Content $path -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($old.codexChatId -ne $owner -or $old.botId -ne $bot.id) {
        throw 'Эта папка данных принадлежит другой паре бот/владелец. См. README.'
    }
}
function Read-Option([string]$Label) { return (Read-Host "$Label [да/Нет]") -match '^(да|yes|y)$' }
Write-Host 'В Telegram будут передаваться названия локальных чатов, краткие итоги, вопросы и запрошенный прогресс.'
if (-not (Read-Option "Привязать личный чат $owner к @$($bot.username)")) { return }
$settings = [ordered]@{
    protectedToken = ConvertFrom-SecureString $secret
    python = $PythonPath
    codexChatId = $owner
    botId = $bot.id
    initialOffset = $offset
    allowResume = Read-Option 'Разрешить продолжение чатов через Codex CLI (только чтение)'
    allowFiles = Read-Option 'Автоматически отправлять готовые файлы из outputs по ссылкам в ответе'
    allowAlerts = Read-Option 'Сообщать о диалогах Windows и UAC, включая имена приложений'
    allowPower = Read-Option 'Разрешить запросы выключения и перезагрузки с подтверждением на ПК'
}
New-Item -ItemType Directory -Force -Path $root | Out-Null
$settings | ConvertTo-Json | Set-Content -LiteralPath "$path.tmp" -Encoding UTF8
Move-Item -LiteralPath "$path.tmp" -Destination $path -Force
Write-Host 'Настройка завершена. Запустите Bot.ps1.'
