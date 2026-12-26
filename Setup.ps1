param([string]$PythonPath, [ValidateSet('ru','en','es','de','fr','pt','uk')][string]$Language, [switch]$PassThru)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'Language.ps1')
if ($Language) { $script:uiLanguage = $Language.ToLowerInvariant() }
. (Join-Path $PSScriptRoot 'Telegram.ps1')
$root = Join-Path $env:LOCALAPPDATA 'CodexTelegramWindows'
$path = Join-Path $root 'config.json'
if (-not $PythonPath) {
    $PythonPath = (Get-Command python.exe -CommandType Application | Select-Object -First 1).Source
}
$PythonPath = (Resolve-Path -LiteralPath $PythonPath).Path
& $PythonPath -c 'import sys; sys.exit(sys.version_info < (3,10))'
if ($LASTEXITCODE -ne 0) { throw (Get-Label 'python') }
& $PythonPath -c 'from PIL import Image'
if ($LASTEXITCODE -ne 0) { throw (Get-Label 'pillow') }
if (-not (Test-Path "$env:SystemRoot\System32\curl.exe")) { throw (Get-Label 'curl') }
$secret = Read-Host (Get-Label 'token') -AsSecureString
$script:config = @{botToken=[Net.NetworkCredential]::new('', $secret).Password}
if ($script:config.botToken -notmatch '^[0-9]+:[a-zA-Z0-9_-]+$') { throw (Get-Label 'badToken') }
$bot = Invoke-Api 'getMe' @{}
if ((Invoke-Api 'getWebhookInfo' @{}).url) { throw (Get-Label 'webhook') }
$code = [guid]::NewGuid().ToString('N').Substring(0,16)
Write-Host (Get-Label 'pairHelp' @(($bot.username)))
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
if (-not $owner) { throw (Get-Label 'pairTimeout') }
if (Test-Path $path) {
    $old = Get-Content $path -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($old.codexChatId -ne $owner -or $old.botId -ne $bot.id) {
        throw (Get-Label 'wrongOwner')
    }
}
function Read-Option([string]$Label) { return (Read-Host (Get-Label 'option' @($Label))) -match '^(да|yes|y|sí|si|s|ja|oui|sim|так)$' }
Write-Host (Get-Label 'privacy')
if (-not (Read-Option (Get-Label 'pair' @($owner, ($bot.username))))) { return }
$settings = [ordered]@{
    protectedToken = ConvertFrom-SecureString $secret
    python = $PythonPath
    codexChatId = $owner
    botId = $bot.id
    initialOffset = $offset
    allowResume = Read-Option (Get-Label 'setupResume')
    allowFiles = Read-Option (Get-Label 'setupFiles')
    allowAlerts = Read-Option (Get-Label 'setupAlerts')
    allowPower = Read-Option (Get-Label 'setupPower')
    allowVoice = $false
    language = $script:uiLanguage
}
if ($settings.allowResume -and (Read-Option (Get-Label 'voiceSetup'))) {
    & $PythonPath (Join-Path $PSScriptRoot 'voice.py') --prepare
    $settings.allowVoice = $LASTEXITCODE -eq 0
    if (-not $settings.allowVoice) { Write-Warning (Get-Label 'voiceMissing') }
}
New-Item -ItemType Directory -Force -Path $root | Out-Null
$settings | ConvertTo-Json | Set-Content -LiteralPath "$path.tmp" -Encoding UTF8
Move-Item -LiteralPath "$path.tmp" -Destination $path -Force
& (Join-Path $PSScriptRoot 'ConfigureApps.ps1') -Language $script:uiLanguage
Write-Host (Get-Label 'done')
if ($PassThru) {return $true}
