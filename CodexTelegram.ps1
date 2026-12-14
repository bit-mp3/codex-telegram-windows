function Show-ActiveReport([string]$ChatId, [int]$Page = 0, [long]$MessageId = 0) {
    $report = Invoke-CodexBridge @{op='active'}
    if ($report.error -or -not $report.pages) { throw 'Active chat lookup failed.' }
    $pages = @($report.pages)
    $Page = [Math]::Min($Page, ($pages.Count - 1))
    $buttons = @()
    if ($Page -gt 0) { $buttons += @{text='Назад'; callback_data="active:$($Page - 1)"} }
    $buttons += @{text='Обновить'; callback_data="active:$Page"}
    if ($Page + 1 -lt $pages.Count) { $buttons += @{text='Вперёд'; callback_data="active:$($Page + 1)"} }
    $text = $pages[$Page]
    if ($pages.Count -gt 1) { $text += "`n`nСтраница $($Page + 1) из $($pages.Count)" }
    $body = @{
        chat_id=$ChatId; text=$text; disable_web_page_preview=$true
        reply_markup=@{inline_keyboard=, $buttons}
    }
    if ($MessageId) {
        $body.message_id = $MessageId
        Invoke-Api 'editMessageText' $body | Out-Null
    } else {
        Invoke-Api 'sendMessage' $body | Out-Null
    }
}

function Handle-ActiveCallback($Callback, [int]$Page) {
    $chat = $Callback.message.chat
    if (-not $script:config.codexChatId -or [string]$chat.id -ne [string]$script:config.codexChatId -or
        $chat.type -ne 'private' -or [string]$Callback.from.id -ne [string]$chat.id -or
        -not $Callback.message.message_id) { return }
    $answer = @{callback_query_id=[string]$Callback.id}
    try {
        Show-ActiveReport $chat.id $Page $Callback.message.message_id
    } catch {
        $answer.text = if ($_.Exception.Message -like '*message is not modified*') { 'Пока без изменений' }
            else { 'Не удалось обновить сводку. Попробуй ещё раз.' }
    }
    Invoke-Api 'answerCallbackQuery' $answer | Out-Null
}

function Handle-CodexMessage($Message, [string]$Text) {
    $chatId = [string]$Message.chat.id
    if (-not $script:config.codexChatId -or $chatId -ne [string]$script:config.codexChatId -or
        $Message.chat.type -ne 'private' -or [string]$Message.from.id -ne $chatId) {
        return $false
    }
    if ($Text -match '^/(?:active|progress)(?:@\w+)?$') {
        try {
            Show-ActiveReport $chatId
        } catch { Send-Text $chatId 'Не удалось прочитать статус чатов Codex. Попробуй ещё раз.' }
        return $true
    }
    if ($Message.reply_to_message -and $Text -match '^(?:/preview(?:@\w+)?|/?превью|preview)$') {
        $original = $script:state.codexReplies[[string]$Message.reply_to_message.message_id]
        if (-not $original.key) {
            Send-Text $chatId 'Для этого сообщения снимок не сохранён. Ответь на новое уведомление о визуальной работе.'
            return $true
        }
        Send-CodexGallery $original $chatId -Slideshow
        return $true
    }
    if ($Text -match '^(?:/preview(?:_(on|off))?(?:@\w+)?|/?превью|preview)$') {
        if ($Matches[1]) {
            $script:state.autoPreviews = $Matches[1] -eq 'on'
            Save-State
        }
        if ($script:state.autoPreviews) {
            Send-Text $chatId 'Снимки приходят автоматически. Для ручного режима отправь /preview_off.'
        } else {
            Send-Text $chatId 'Ответь на уведомление словом «превью» для получения снимка. Автоотправка включается командой /preview_on.'
        }
        return $true
    }
    $thread = $null
    $prompt = $null
    if ($Text -match '(?is)^/codex(?:@\w+)?(?:\s+(?<id>[0-9a-f-]{36})\s+(?<prompt>.+))?$') {
        $thread = $Matches['id']
        $prompt = $Matches['prompt']
    } elseif ($Text -match '^/codex(?:@\w+)?\s') {
        Send-Text $chatId 'Формат: /codex ID текст задания. Команда /codex покажет недавние чаты.'
        return $true
    } elseif ($Message.reply_to_message -and -not $Text.StartsWith('/')) {
        $reply = $script:state.codexReplies[[string]$Message.reply_to_message.message_id]
        if (-not $reply) { return $false }
        $thread = $reply.thread
        $prompt = $Text
    } else { return $false }
    try {
        if ($thread -and -not $script:config.allowResume) {
            Send-Text $chatId 'Продолжение чатов отключено в Setup.ps1.'
            return $true
        }
        if ($thread) {
            $result = Invoke-CodexBridge @{ op = 'resume'; thread = $thread; prompt = $prompt; message = [string]$Message.message_id }
            if ($result.error) { Send-Text $chatId $result.error }
            elseif ($result.accepted) { Send-Text $chatId "Бот принял задание для чата «$($result.title)»." }
            else { throw 'Unexpected Codex bridge response.' }
        } else {
            $result = Invoke-CodexBridge @{ op = 'recent' }
            if ($result.error) { Send-Text $chatId $result.error; return $true }
            $lines = @('Ответь на уведомление о завершении или пришли /codex ID текст задания.', '', 'Недавние чаты:')
            foreach ($item in @($result.threads)) {
                $lines += ("{0}`n{1}" -f ([string]$item.title -replace '[\r\n]+', ' '), $item.id)
            }
            if (-not @($result.threads).Count) { $lines += 'Локальных чатов пока нет.' }
            Send-Text $chatId ($lines -join "`n")
        }
    } catch {
        Write-Log 'Codex command could not be completed.'
        Send-Text $chatId 'Связь с Codex недоступна. Проверь, что вход выполнен под твоей учётной записью Windows.'
    }
    return $true
}

function Send-CodexGallery($Original, [string]$ChatId, [switch]$Slideshow) {
    $files = @()
    try {
        $listing = Invoke-CodexBridge @{op='preview'; key=$Original.key; number=0}
        if ($listing.error) { throw 'Preview lookup failed.' }
        foreach ($number in $listing.numbers) {
            $image = Invoke-CodexBridge @{op='preview'; key=$Original.key; number=$number}
            if (-not $image.png) { continue }
            $file = Join-Path $DataRoot ('result-' + [guid]::NewGuid().ToString('N') + '.png')
            $files += $file
            [IO.File]::WriteAllBytes($file, [Convert]::FromBase64String($image.png))
        }
        if (-not $files.Count) {
            Send-Text $ChatId 'Для этого задания нет сохранённых снимков.'
            return
        }
        $caption = [string]$Original.title
        if ($files.Count -eq 1) {
            $photos = @(Invoke-Api 'sendPhoto' @{chat_id=$ChatId; caption=$caption} $files[0])
        } elseif ($Slideshow) {
            $slides = for ($i=0; $i -lt $files.Count; $i++) {
                @{type='photo'; photo=@{type='photo'; media="attach://image$i"}}
            }
            $blocks = @(@{type='slideshow'; blocks=$slides})
            if ($caption.Trim()) { $blocks += @{type='paragraph'; text=$caption} }
            $rich = @{blocks=$blocks; skip_entity_detection=$true} | ConvertTo-Json -Compress -Depth 10
            $body = @{chat_id=$ChatId; rich_message=$rich}
            try {
                $photos = @(Invoke-Api 'sendRichMessage' $body -AlbumPaths $files)
            } catch {
                if ($_.Exception.Message -notlike 'Telegram API:*') { throw }
                $Slideshow = $false
            }
        }
        if ($files.Count -gt 1 -and -not $Slideshow) {
            $media = for ($i=0; $i -lt $files.Count; $i++) {
                $part = @{type='photo'; media="attach://image$i"}
                if ($i -eq 0) { $part.caption = $caption }
                $part
            }
            $body = @{chat_id=$ChatId; media=($media | ConvertTo-Json -Compress -Depth 4)}
            $photos = @(Invoke-Api 'sendMediaGroup' $body -AlbumPaths $files)
        }
        foreach ($photo in $photos) {
            $script:state.codexReplies[[string]$photo.message_id] = $Original
        }
        Save-State
    } catch {
        Write-Log 'Codex gallery delivery failed.'
        Send-Text $ChatId 'Не удалось отправить снимки. Ответь «превью» на уведомление, чтобы повторить.'
    } finally {
        foreach ($file in $files) {
            if ([IO.File]::Exists($file)) { [IO.File]::Delete($file) }
        }
    }
}

function Send-CodexDocument($Document, $Original, [string]$ChatId) {
    $name = [IO.Path]::GetFileName([string]$Document.path)
    if ($Document.size -gt 50000000) {
        return Invoke-Api 'sendMessage' @{chat_id=$ChatId; text="Файл «$name» превышает лимит Telegram в 50 МБ."}
    }
    if ($Document.size -le 0) {
        return Invoke-Api 'sendMessage' @{chat_id=$ChatId; text="Файл «$name» пуст."}
    }
    # Upload only a temporary copy of the validated artifact.
    $file = Join-Path $DataRoot ('document-' + [guid]::NewGuid().ToString('N') + '.bin')
    try {
        $stream = [IO.File]::Open($file, 'CreateNew', 'Write', 'None')
        try {
            while ($stream.Position -lt $Document.size) {
                $chunk = Invoke-CodexBridge @{op='document'; key=$Original.key; id=$Document.id; offset=$stream.Position}
                if ($chunk.unavailable) {
                    return Invoke-Api 'sendMessage' @{chat_id=$ChatId; text="Файл «$name» изменился или больше недоступен."}
                }
                if (-not $chunk.data) { throw 'Document read failed.' }
                $bytes = [Convert]::FromBase64String($chunk.data)
                if ($stream.Position + $bytes.Length -gt $Document.size) { throw 'Invalid document size.' }
                $stream.Write($bytes, 0, $bytes.Length)
            }
        } finally { $stream.Dispose() }
        return Invoke-Api 'sendDocument' @{chat_id=$ChatId; caption=$Original.title} -DocumentPath $file -DocumentName $name
    } finally {
        if ([IO.File]::Exists($file)) { [IO.File]::Delete($file) }
    }
}

function Send-WindowAlerts([string]$Kind, $Items) {
    $chatId = [string]$script:config.codexChatId
    if ($chatId -notmatch '^[1-9][0-9]*$' -or -not $script:codexSessionId) { return }
    $prefix = "$script:boot/attention/$Kind/"
    $current = @{}
    foreach ($item in $Items) {
        $key = "$prefix$script:codexSessionId/$script:codexLogonTime/$($item.key)"
        $current[$key] = $true
        if ($script:state.notified.ContainsKey($key)) { continue }
        Send-Text $chatId $item.text
        $script:state.notified[$key] = [DateTime]::UtcNow.ToString('o')
        Save-State
    }
    $changed = $false
    foreach ($key in @($script:state.notified.Keys)) {
        if ($key.StartsWith($prefix) -and -not $current.ContainsKey($key)) {
            $script:state.notified.Remove($key)
            $changed = $true
        }
    }
    if ($changed) { Save-State }
}

function Send-ConsentAlerts {
    if (-not $script:config.allowAlerts -or -not $script:codexSessionId) { return }
    $items = foreach ($proc in @(Get-Process -Name consent -ErrorAction SilentlyContinue)) {
        if ($proc.SessionId -ne $script:codexSessionId) { continue }
        $session = [TelegramDesktopBot.Sessions]::Read() | Where-Object Id -eq $script:codexSessionId
        if ($session -and $session.LogonTime -eq $script:codexLogonTime) {
            @{key=$proc.Id; text='Windows запрашивает подтверждение прав (UAC). Проверь приложение на экране компьютера.'}
        }
    }
    Send-WindowAlerts 'uac' $items
}

function Send-DialogAlerts($Dialogs) {
    $items = foreach ($dialog in $Dialogs) {
        $proc = Get-Process -Id $dialog.pid -ErrorAction SilentlyContinue
        if ($proc -and $proc.SessionId -eq $script:codexSessionId -and $proc.ProcessName -ne 'consent') {
            $name = $proc.ProcessName -replace '[^\p{L}\p{N} ._-]', ''
            @{key="$($dialog.pid)/$($dialog.window)"; text="Приложение «$name» открыло диалоговое окно. Возможно, нужен твой ответ на компьютере."}
        }
    }
    Send-WindowAlerts 'dialog' $items
}

function Send-CodexNotifications {
    $chatId = [string]$script:config.codexChatId
    if (-not $chatId) { return }
    $now = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
    if (-not $script:state.codexSince) {
        $script:state.codexSince = $now
        Save-State
    }
    $replay = [long]$script:config.codexReplaySince
    if ($replay -gt 0 -and $script:state.codexReplayApplied -ne $replay) {
        $script:state.codexSince = [Math]::Min([double]$script:state.codexSince, $replay)
        $script:state.codexReplayApplied = $replay
        Save-State
    }
    $since = [Math]::Max([double]$script:state.codexSince, $now - 604800)
    $result = Invoke-CodexBridge @{ op = 'scan'; since = $since; dialogs = [bool]$script:config.allowAlerts }
    if ($result.error -or -not $result.PSObject.Properties['events']) { throw 'Could not read Codex events.' }
    if ($result.PSObject.Properties['dialogs']) {
        try { Send-DialogAlerts $result.dialogs } catch { Write-Log 'Dialog notification failed.' }
    }
    $retryDocuments = $false
    foreach ($event in @($result.events)) {
        $sent = $script:state.codexSent.ContainsKey([string]$event.key)
        if ($sent -and (-not $script:config.allowFiles -or -not $event.documents)) { continue }
        $title = [string]$event.title -replace '[\r\n]+', ' '
        if ($event.question) {
            if ($chatId -match '^[1-9][0-9]*$' -and $event.at -ge $now - 3600) {
                Send-Text $chatId "В чате «$title» появился запрос. Проверь вопрос или подтверждение в Codex на компьютере."
                $script:state.codexSent[[string]$event.key] = $event.at
                Save-State
            }
            continue
        }
        $status = if ($event.failed) { 'Codex не смог выполнить задание' } else { 'Codex закончил работу' }
        $text = "$status`n$title"
        if ($event.brief) { $text += "`n`n$($event.brief)" }
        if ($event.preview -and -not $script:state.autoPreviews) { $text += "`n`nДля снимков ответь «превью»." }
        $original = @{thread=$event.id; at=$now; key=$event.key; title=$title}
        if (-not $sent) {
            $response = Invoke-Api 'sendMessage' @{chat_id=$chatId; text=$text; disable_web_page_preview=$true}
            $script:state.codexReplies[[string]$response.message_id] = $original
            $script:state.codexSent[[string]$event.key] = $event.at
            Save-State
            if ($event.preview -and $script:state.autoPreviews) { Send-CodexGallery $original $chatId }
        }
        if (-not $script:config.allowFiles) { continue }
        foreach ($document in $event.documents) {
            $key = "$($event.key)/file/$($document.id)"
            if ($script:state.codexSent.ContainsKey($key)) { continue }
            try {
                $response = Send-CodexDocument $document $original $chatId
            } catch {
                $retryDocuments = $true
                Write-Log 'Codex document delivery failed. Will retry.'
                continue
            }
            $script:state.codexReplies[[string]$response.message_id] = $original
            $script:state.codexSent[$key] = $event.at
            Save-State
        }
    }
    if ($retryDocuments) { throw 'Pending documents.' }
    # Retain a short overlap for events appended while the scan was running.
    $script:state.codexSince = [Math]::Max($since, $now - 60)
    foreach ($key in @($script:state.codexSent.Keys)) {
        if ($script:state.codexSent[$key] -lt $script:state.codexSince) { $script:state.codexSent.Remove($key) }
    }
    foreach ($key in @($script:state.codexReplies.Keys)) {
        if ($script:state.codexReplies[$key].at -lt $now - 2592000) { $script:state.codexReplies.Remove($key) }
    }
    Save-State
}
