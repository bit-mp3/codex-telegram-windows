$script:powerConfirmations = @{}
$script:powerTimer = $null
function Stop-PowerTimer { $script:powerTimer = $null }
function Test-PowerTimer {
    if (-not $script:config.allowPower -or -not $script:powerTimer -or $script:powerTimer.due -gt (Get-Date)) { return }
    $action = $script:powerTimer.action
    Stop-PowerTimer
    $label = if ($action -eq 'shutdown') { (Get-Label 'shutdown') } else { (Get-Label 'reboot') }
    if ($IsMacOS) {Request-MacPower $action $label; return}
    $dialog = New-Object -ComObject WScript.Shell
    if ($dialog.Popup((Get-Label 'powerLocal' @($label)), 30, 'Codex Telegram', 292) -ne 6) {
        Send-Text (Get-ControlDestination) (Get-Label 'noConsent')
        return
    }
    $flag = if ($action -eq 'shutdown') { '/s' } else { '/r' }
    & "$env:SystemRoot\System32\shutdown.exe" $flag /t 0
    if ($LASTEXITCODE) { Send-Text (Get-ControlDestination) (Get-Label 'rejected') }
}
function Invoke-PowerAction([string]$Action, [int]$Minutes) {
    $script:powerTimer = @{due=(Get-Date).AddMinutes($Minutes);action=$Action}
}
function Request-PowerCommand($Message, [string]$Text) {
    $chatId = [string]$Message.chat.id
    if ($text -match '^/(shutdown|reboot)(@\w+)?(?:\s+(.*))?$') {
        $action = $Matches[1]; $delayText = $Matches[3]
        $minutes = 0
        if ($delayText -and (-not [int]::TryParse($delayText, [ref]$minutes) -or $minutes -lt 0 -or $minutes -gt 10080)) {
            Send-Text $chatId (Get-Label 'timerRange'); return
        }
        Request-PowerAction $Message $action $minutes
    } elseif ($text -match '^/cancel(@\w+)?\s*$') {
        foreach ($key in @($script:powerConfirmations.Keys)) {
            if ($script:powerConfirmations[$key].chatId -eq $chatId) { $script:powerConfirmations.Remove($key) }
        }
        Stop-PowerTimer
        Send-Text $chatId (Get-Label 'timerCancelled')
    }
}
function Request-PowerAction($Message, [string]$Action, [int]$Minutes) {
    $chatId = [string]$Message.chat.id
    $userId = [string]$Message.from.id
    if (-not $userId) { Send-Text $chatId (Get-Label 'unknownSender'); return }
    foreach ($key in @($script:powerConfirmations.Keys)) {
        $old = $script:powerConfirmations[$key]
        if ($old.expires -lt [DateTime]::UtcNow -or ($old.chatId -eq $chatId -and $old.userId -eq $userId)) {
            $script:powerConfirmations.Remove($key)
        }
    }
    $nonce = [guid]::NewGuid().ToString('N')
    $label = if ($Action -eq 'shutdown') { (Get-Label 'shutdown') } else { (Get-Label 'reboot') }
    $when = if ($Minutes -gt 0) { (Get-Label 'delay' @($Minutes)) } else { (Get-Label 'now') }
    $script:powerConfirmations[$nonce] = @{ chatId = $chatId; userId = $userId; action = $Action; minutes = $Minutes; expires = [DateTime]::UtcNow.AddSeconds(60) }
    try {
        $buttons = @(
            @{ text = (Get-Label 'confirm'); style = 'danger'; callback_data = "power:yes:$nonce" },
            @{ text = (Get-Label 'cancel'); style = 'primary'; callback_data = "power:no:$nonce" }
        )
        $row = @(); $row += ,$buttons
        Invoke-Api 'sendMessage' @{
            chat_id = $chatId
            text = (Get-Label 'powerAsk' @($label, [Environment]::MachineName, $when))
            reply_markup = @{ inline_keyboard = $row }
        } | Out-Null
    } catch { $script:powerConfirmations.Remove($nonce); throw }
}
function Handle-PowerCallback($Callback) {
    $chatId = [string]$Callback.message.chat.id
    $answer = (Get-Label 'expired')
    if ([string]$Callback.data -notmatch '^power:(yes|no):([a-f0-9]{32})$') { return }
    $choice = $Matches[1]; $nonce = $Matches[2]
    $pending = $script:powerConfirmations[$nonce]
    if ($pending -and $pending.chatId -eq $chatId -and $pending.userId -eq [string]$Callback.from.id -and $pending.expires -gt [DateTime]::UtcNow) {
        $script:powerConfirmations.Remove($nonce)
        $answer = if ($choice -eq 'yes') { (Get-Label 'confirmed') } else { (Get-Label 'cancelled') }
    } else { $pending = $null }
    Invoke-Api 'answerCallbackQuery' @{ callback_query_id = [string]$Callback.id; text = $answer } | Out-Null
    if (-not $pending) { return }
    $text = (Get-Label 'actionCancelled')
    if ($choice -eq 'yes') {
        $label = if ($pending.action -eq 'shutdown') { (Get-Label 'shutdownNoun') } else { (Get-Label 'rebootNoun') }
        $text = if ($pending.minutes -gt 0) { (Get-Label 'timer' @($label, ($pending.minutes))) }
            else { (Get-Label 'powerConfirm' @($label)) }
    }
    Invoke-Api 'editMessageText' @{ chat_id = $chatId; message_id = $Callback.message.message_id; text = $text; reply_markup = @{ inline_keyboard = @() } } | Out-Null
    if ($choice -eq 'yes') {
        try { Invoke-PowerAction $pending.action $pending.minutes }
        catch { Write-Log $_.Exception.Message; Send-Text $chatId (Get-Label 'powerFailed') }
    }
}
