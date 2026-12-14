$script:powerConfirmations = @{}
$script:powerTimer = $null
function Stop-PowerTimer { $script:powerTimer = $null }
function Test-PowerTimer {
    if (-not $script:config.allowPower -or -not $script:powerTimer -or $script:powerTimer.due -gt (Get-Date)) { return }
    $action = $script:powerTimer.action
    Stop-PowerTimer
    $label = if ($action -eq 'shutdown') { 'Выключить' } else { 'Перезагрузить' }
    $dialog = New-Object -ComObject WScript.Shell
    if ($dialog.Popup("$label компьютер по запросу Telegram?", 30, 'Codex Telegram', 292) -ne 6) {
        Send-Text $script:config.codexChatId 'Нет подтверждения на ПК. Действие отменено.'
        return
    }
    $flag = if ($action -eq 'shutdown') { '/s' } else { '/r' }
    & "$env:SystemRoot\System32\shutdown.exe" $flag /t 0
    if ($LASTEXITCODE) { Send-Text $script:config.codexChatId 'Windows отклонила команду.' }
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
            Send-Text $chatId 'Укажи время в минутах от 0 до 10080. Например: /shutdown 30 или /reboot 10.'; return
        }
        Request-PowerAction $Message $action $minutes
    } elseif ($text -match '^/cancel(@\w+)?\s*$') {
        foreach ($key in @($script:powerConfirmations.Keys)) {
            if ($script:powerConfirmations[$key].chatId -eq $chatId) { $script:powerConfirmations.Remove($key) }
        }
        Stop-PowerTimer
        Send-Text $chatId 'Таймер выключения или перезагрузки отменён.'
    }
}
function Request-PowerAction($Message, [string]$Action, [int]$Minutes) {
    $chatId = [string]$Message.chat.id
    $userId = [string]$Message.from.id
    if (-not $userId) { Send-Text $chatId 'Не удалось определить отправителя команды.'; return }
    foreach ($key in @($script:powerConfirmations.Keys)) {
        $old = $script:powerConfirmations[$key]
        if ($old.expires -lt [DateTime]::UtcNow -or ($old.chatId -eq $chatId -and $old.userId -eq $userId)) {
            $script:powerConfirmations.Remove($key)
        }
    }
    $nonce = [guid]::NewGuid().ToString('N')
    $label = if ($Action -eq 'shutdown') { 'Выключить' } else { 'Перезагрузить' }
    $when = if ($Minutes -gt 0) { "через $Minutes мин." } else { 'сейчас' }
    $script:powerConfirmations[$nonce] = @{ chatId = $chatId; userId = $userId; action = $Action; minutes = $Minutes; expires = [DateTime]::UtcNow.AddSeconds(60) }
    try {
        $buttons = @(
            @{ text = 'Подтвердить'; callback_data = "power:yes:$nonce" },
            @{ text = 'Отмена'; callback_data = "power:no:$nonce" }
        )
        $row = @(); $row += ,$buttons
        Invoke-Api 'sendMessage' @{
            chat_id = $chatId
            text = "$label компьютер $env:COMPUTERNAME $when ?`nЭто затронет все учётные записи. Подтверждение действует 60 секунд."
            reply_markup = @{ inline_keyboard = $row }
        } | Out-Null
    } catch { $script:powerConfirmations.Remove($nonce); throw }
}
function Handle-PowerCallback($Callback) {
    $chatId = [string]$Callback.message.chat.id
    $answer = 'Подтверждение истекло. Отправь команду заново.'
    if ([string]$Callback.data -notmatch '^power:(yes|no):([a-f0-9]{32})$') { return }
    $choice = $Matches[1]; $nonce = $Matches[2]
    $pending = $script:powerConfirmations[$nonce]
    if ($pending -and $pending.chatId -eq $chatId -and $pending.userId -eq [string]$Callback.from.id -and $pending.expires -gt [DateTime]::UtcNow) {
        $script:powerConfirmations.Remove($nonce)
        $answer = if ($choice -eq 'yes') { 'Подтверждено' } else { 'Отменено' }
    } else { $pending = $null }
    Invoke-Api 'answerCallbackQuery' @{ callback_query_id = [string]$Callback.id; text = $answer } | Out-Null
    if (-not $pending) { return }
    $text = 'Действие отменено.'
    if ($choice -eq 'yes') {
        $label = if ($pending.action -eq 'shutdown') { 'Выключение' } else { 'Перезагрузка' }
        $text = if ($pending.minutes -gt 0) { "$label через $($pending.minutes) мин. /cancel - отменить таймер." }
            else { "$label компьютера. Подтвердите действие на ПК в течение 30 секунд." }
    }
    Invoke-Api 'editMessageText' @{ chat_id = $chatId; message_id = $Callback.message.message_id; text = $text; reply_markup = @{ inline_keyboard = @() } } | Out-Null
    if ($choice -eq 'yes') {
        try { Invoke-PowerAction $pending.action $pending.minutes }
        catch { Write-Log $_.Exception.Message; Send-Text $chatId 'Не удалось выполнить команду Windows. Проверь /status и попробуй снова.' }
    }
}
