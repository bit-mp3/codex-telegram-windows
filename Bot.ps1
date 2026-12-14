param(
    [string]$DataRoot = (Join-Path $env:LOCALAPPDATA 'CodexTelegramWindows'),
    [switch]$Check,
    [switch]$LibraryOnly
)
$ErrorActionPreference = 'Stop'
Add-Type -Path (Join-Path $PSScriptRoot 'Sessions.cs')
. (Join-Path $PSScriptRoot 'CodexBridge.ps1')
. (Join-Path $PSScriptRoot 'CodexTelegram.ps1')
$script:config = Get-Content -LiteralPath (Join-Path $DataRoot 'config.json') -Raw -Encoding UTF8 | ConvertFrom-Json
. (Join-Path $PSScriptRoot 'Telegram.ps1')
. (Join-Path $PSScriptRoot 'Power.ps1')
. (Join-Path $PSScriptRoot 'Share.ps1')
$script:statePath = Join-Path $DataRoot 'state.json'
$script:state = @{ offset = 0L; notified = @{}; codexSince = 0L; codexReplayApplied = 0L; codexSent = @{}; codexReplies = @{} }
$script:codexSessionId = [Diagnostics.Process]::GetCurrentProcess().SessionId
$script:codexLogonTime = ([TelegramDesktopBot.Sessions]::Read() | Where-Object Id -eq $script:codexSessionId).LogonTime
$script:state.autoPreviews = $false
if (Test-Path -LiteralPath $script:statePath) {
    $saved = Get-Content -LiteralPath $script:statePath -Raw -Encoding UTF8 | ConvertFrom-Json
    $script:state.offset = [long]$saved.offset
    if ($saved.PSObject.Properties['autoPreviews']) { $script:state.autoPreviews = [bool]$saved.autoPreviews }
    $script:state.codexSince = [double]$saved.codexSince
    $script:state.codexReplayApplied = [long]$saved.codexReplayApplied
    foreach ($property in $saved.codexSent.PSObject.Properties) { $script:state.codexSent[$property.Name] = $property.Value }
    foreach ($property in $saved.codexReplies.PSObject.Properties) { $script:state.codexReplies[$property.Name] = $property.Value }
    if ($saved.notified) {
        foreach ($p in $saved.notified.PSObject.Properties) { $script:state.notified[$p.Name] = $p.Value }
    }
}
$script:state.offset = [Math]::Max([long]$script:state.offset, [long]$script:config.initialOffset)
$script:boot = (Get-CimInstance Win32_OperatingSystem).LastBootUpTime.ToUniversalTime().Ticks

function Save-State {
    $temp = "$script:statePath.tmp"
    [System.IO.File]::WriteAllText($temp, ($script:state | ConvertTo-Json -Depth 6), [System.Text.UTF8Encoding]::new($false))
    Move-Item -LiteralPath $temp -Destination $script:statePath -Force
}
function Write-Log([string]$Message) {
    $path = Join-Path $DataRoot 'bot.log'
    # Never write HTTP URLs or credentials to the log.
    $safe = $Message.Replace([string]$script:config.botToken, '[redacted]')
    if ((Test-Path -LiteralPath $path) -and (Get-Item -LiteralPath $path).Length -gt 1048576) {
        Move-Item -LiteralPath $path -Destination "$path.old" -Force
    }
    Add-Content -LiteralPath $path -Value ("{0:yyyy-MM-dd HH:mm:ss zzz} {1}" -f (Get-Date), $safe) -Encoding UTF8
}
function Get-StatusText {
    $current = [TelegramDesktopBot.Sessions]::Read() | Where-Object Id -eq $script:codexSessionId
    $desktop = if ($current.State -ne 0) { 'отключён' } elseif ($current.Flags -eq 0) { 'заблокирован' } else { 'активен' }
    return "Бот работает. Рабочий стол $desktop.`n/active - прогресс`n/codex - недавние чаты`n/preview - настройки превью"
}
function Handle-Message($Message) {
    $owner = [string]$script:config.codexChatId
    if (-not $owner -or $Message.chat.type -ne 'private' -or [string]$Message.chat.id -ne $owner -or
        [string]$Message.from.id -ne $owner -or -not $Message.text) { return }
    if (Handle-CodexMessage $Message $Message.text.Trim()) { return }
    if ($Message.text.Trim() -match '^/screenshot(@\w+)?$') {
        Request-ScreenShare $owner
        return
    }
    if ($Message.text.Trim() -match '^/(shutdown|reboot|cancel)\b') {
        if ($script:config.allowPower) { Request-PowerCommand $Message $Message.text.Trim() }
        else { Send-Text $owner 'Команды питания отключены в Setup.ps1.' }
        return
    }
    Send-Text $owner (Get-StatusText)
}
function Handle-Callback($Callback) {
    $owner = [string]$script:config.codexChatId
    if (-not $owner -or $Callback.message.chat.type -ne 'private' -or
        [string]$Callback.message.chat.id -ne $owner -or [string]$Callback.from.id -ne $owner) { return }
    if ($script:config.allowPower -and $Callback.data -like 'power:*') {
        Handle-PowerCallback $Callback
        return
    }
    if ([string]$Callback.data -match '^active:([0-9]{1,6})$') {
        Handle-ActiveCallback $Callback ([int]$Matches[1])
    }
}
if ($LibraryOnly) { return }
$secret = ConvertTo-SecureString $script:config.protectedToken
$token = [Net.NetworkCredential]::new('', $secret).Password
if ($token -notmatch '^[0-9]+:[a-zA-Z0-9_-]+$' -or $script:config.codexChatId -notmatch '^[1-9][0-9]+$') { throw 'Run Setup.ps1 first.' }
$script:config | Add-Member -NotePropertyName botToken -NotePropertyValue $token
if ($Check) { Get-StatusText; return }
$mutex = [System.Threading.Mutex]::new($false, 'Local\CodexTelegramWindows')
if (-not $mutex.WaitOne(0)) { throw 'Бот уже запущен.' }
try {
    Write-Host 'Бот запущен. Для остановки нажмите Ctrl+C.'
    $online = $false
    # Ignore notifications from past boots, keeping persistent state small.
    foreach ($key in @($script:state.notified.Keys)) {
        if (-not $key.StartsWith("$script:boot/")) { $script:state.notified.Remove($key) }
    }
    $menuSet = $false
    $nextCodexScan = [DateTime]::MinValue
    while ($true) {
        try {
            try { Send-ConsentAlerts } catch { Write-Log 'Consent notification failed.' }
            Test-PowerTimer
            if ($script:config.codexChatId -and [DateTime]::UtcNow -ge $nextCodexScan) {
                $nextCodexScan = [DateTime]::UtcNow.AddSeconds(15)
                try { Send-CodexNotifications }
                catch {
                    Write-Log 'Codex scan or Telegram notification failed. Will retry.'
                    $nextCodexScan = [DateTime]::UtcNow.AddMinutes(1)
                }
            }
            if (-not $menuSet) {
                Invoke-Api 'setMyCommands' @{ commands = @(
                    @{ command = 'status'; description = 'Состояние бота и рабочего стола' },
                    @{ command = 'screenshot'; description = 'Запросить снимок с подтверждением на ПК' }
                    @{ command = 'shutdown'; description = 'Запросить выключение ПК' }
                    @{ command = 'reboot'; description = 'Запросить перезагрузку ПК' }
                    @{ command = 'cancel'; description = 'Отменить таймер питания' }
                    @{ command = 'codex'; description = 'Недавние локальные чаты Codex' }
                    @{ command = 'active'; description = 'Активные чаты, ход работы и прогноз времени' }
                    @{ command = 'preview'; description = 'Показать результат в ответ на уведомление' }
                    @{ command = 'preview_off'; description = 'Снимки только по запросу' }
                    @{ command = 'preview_on'; description = 'Присылать снимки автоматически' }
                ) } | Out-Null
                $menuSet = $true
            }
            if (-not $online) {
                Send-Text $script:config.codexChatId (Get-StatusText)
                $online = $true
            }
            $updates = @(Invoke-Api 'getUpdates' @{ offset = $script:state.offset; timeout = 5; limit = 20; allowed_updates = @('message', 'callback_query') })
            foreach ($update in $updates) {
                try {
                    if ($update.message) { Handle-Message $update.message }
                    if ($update.callback_query) { Handle-Callback $update.callback_query }
                }
                catch { Write-Log $_.Exception.Message }
                $script:state.offset = [long]$update.update_id + 1
                Save-State
            }
        } catch { Write-Log $_.Exception.Message; Start-Sleep -Seconds 5 }
    }
} finally { $mutex.ReleaseMutex(); $mutex.Dispose() }
