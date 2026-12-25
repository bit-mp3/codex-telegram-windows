param([string]$Source)
if (!$IsMacOS) {return}
$ErrorActionPreference='Stop'
$data=(New-Item -ItemType Directory -Path (Join-Path $env:TEMP ('Bot Test '+[guid]::NewGuid()))).FullName
$env:CODEX_HOME=$data
$path=Join-Path $data 'config.json'
$bot=Join-Path $Source 'Bot.ps1'
$cfg=@{codexChatId='123';botId=777;allowPower=$false;language='ru';python=(Get-Command python3).Source}
function Test-Startup([bool]$Expected) {
    $out=& pwsh -NoLogo -NoProfile -NonInteractive -File $bot -DataRoot $data -Check 2>&1
    if (($LASTEXITCODE -eq 0) -ne $Expected -or ($out -join '') -match '777:fixture') {throw 'Unexpected startup result'}
}
Test-Startup $false
$cfg | ConvertTo-Json | Set-Content -LiteralPath $path
& chmod 600 $path
Test-Startup $false
$cfg.botToken='777:fixture'
$cfg | ConvertTo-Json | Set-Content -LiteralPath $path
& chmod 644 $path
Test-Startup $false
& chmod 600 $path
Test-Startup $true
. $bot -DataRoot $data -LibraryOnly
if ((Get-StatusText) -notmatch 'macOS' -or @(Get-BotCommands).Count -lt 5) {throw 'Missing status or commands'}
'{"models":[{"slug":"fixture","visibility":"list","supported_in_api":true}]}' | Set-Content "$data/models_cache.json"
if ((Invoke-CodexBridge @{op='models'}).models[0].id -ne 'fixture') {throw 'Cannot reach Python worker'}
if ((Invoke-CodexBridge @{op='apps';action='running'}).error -ne 'appsOff') {throw 'Apps enabled by default'}
function Invoke-Api($Method,$Body) {throw 'Unexpected Telegram request'}
function Test-MacConsole {return $false}
function Send-Text($Owner,$Text) {$script:sent=$Text}
Request-MacScreenshot '123'
if ($script:sent -ne (Get-Label 'shareCancelled')) {throw 'Unexpected screenshot'}
$script:config.allowPower=$true
Request-MacPower 'reboot' 'test'
if ($script:sent -ne (Get-Label 'noConsent')) {throw 'Missing local consent'}
[IO.File]::WriteAllText("$data/update-ready","v$script:botVersion")
Confirm-ReleaseStartup
if ($script:sent -notlike "*v$script:botVersion" -or (Test-Path "$data/update-ready")) {throw 'Update confirmation'}
'PASS private configuration, startup, commands, bridge, consent and restart'
