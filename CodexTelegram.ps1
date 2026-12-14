function Show-ActiveReport([string]$ChatId, [int]$Page = 0, [long]$MessageId = 0) {
    $report = Invoke-CodexBridge @{op='active'}
    if ($report.error -or -not $report.pages) { throw 'Active chat lookup failed.' }
    $pages = @($report.pages)
    $Page = [Math]::Min($Page, ($pages.Count - 1))
    $buttons = @()
    if ($Page -gt 0) { $buttons += @{text=(Get-Label 'back'); callback_data="active:$($Page - 1)"} }
    $buttons += @{text=(Get-Label 'refresh'); callback_data="active:$Page"}
    if ($Page + 1 -lt $pages.Count) { $buttons += @{text=(Get-Label 'next'); callback_data="active:$($Page + 1)"} }
    $text = $pages[$Page]
    if ($pages.Count -gt 1) { $text += (Get-Label 'page' @(($Page + 1), ($pages.Count))) }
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
        $answer.text = if ($_.Exception.Message -like '*message is not modified*') { (Get-Label 'same') }
            else { (Get-Label 'refreshFailed') }
    }
    Invoke-Api 'answerCallbackQuery' $answer | Out-Null
}

function Submit-CodexPrompt([string]$Thread, [string]$Prompt, [string]$MessageId) {
    if (-not $script:config.allowResume) { return (Get-Label 'resumeOff') }
    try {
        $result = Invoke-CodexBridge @{op='resume'; thread=$Thread; prompt=$Prompt; message=$MessageId}
        if ($result.error) { return $result.error }
        if ($result.accepted) { return (Get-Label 'accepted' @($result.title)) }
    } catch { Write-Log 'Codex request failed.' }
    return (Get-Label 'unavailable')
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
        } catch { Send-Text $chatId (Get-Label 'statusFailed') }
        return $true
    }
    if ($Message.reply_to_message -and $Text -match '^(?:/preview(?:@\w+)?|/?превью|preview)$') {
        $original = $script:state.codexReplies[[string]$Message.reply_to_message.message_id]
        if (-not $original.key) {
            Send-Text $chatId (Get-Label 'noImage')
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
            Send-Text $chatId (Get-Label 'auto')
        } else {
            Send-Text $chatId (Get-Label 'manual')
        }
        return $true
    }
    $thread = $null
    $prompt = $null
    if ($Text -match '(?is)^/codex(?:@\w+)?(?:\s+(?<id>[0-9a-f-]{36})\s+(?<prompt>.+))?$') {
        $thread = $Matches['id']
        $prompt = $Matches['prompt']
    } elseif ($Text -match '^/codex(?:@\w+)?\s') {
        Send-Text $chatId (Get-Label 'usage')
        return $true
    } elseif ($Message.reply_to_message -and -not $Text.StartsWith('/')) {
        $reply = $script:state.codexReplies[[string]$Message.reply_to_message.message_id]
        if (-not $reply) { return $false }
        $thread = $reply.thread
        $prompt = $Text
    } else { return $false }
    try {
        if ($thread) {
            Send-Text $chatId (Submit-CodexPrompt $thread $prompt $Message.message_id)
        } else {
            $result = Invoke-CodexBridge @{ op = 'recent' }
            if ($result.error) { Send-Text $chatId $result.error; return $true }
            $lines = @((Get-Label 'reply'), '', (Get-Label 'recent'))
            foreach ($item in @($result.threads)) {
                $lines += ("{0}`n{1}" -f ([string]$item.title -replace '[\r\n]+', ' '), $item.id)
            }
            if (-not @($result.threads).Count) { $lines += (Get-Label 'empty') }
            Send-Text $chatId ($lines -join "`n")
        }
    } catch {
        Write-Log 'Codex command could not be completed.'
        Send-Text $chatId (Get-Label 'unavailable')
    }
    return $true
}

function Get-ResultImages($Original, $Files) {
        $listing = Invoke-CodexBridge @{op='preview'; key=$Original.key; number=0}
        if ($listing.error) { throw 'Preview lookup failed.' }
        foreach ($number in $listing.numbers) {
            $image = Invoke-CodexBridge @{op='preview'; key=$Original.key; number=$number}
            if (-not $image.png) { continue }
            $file = Join-Path $DataRoot ('result-' + [guid]::NewGuid().ToString('N') + '.png')
            [void]$Files.Add($file)
            [IO.File]::WriteAllBytes($file, [Convert]::FromBase64String($image.png))
        }
}

function Send-CodexGallery($Original, [string]$ChatId, [switch]$Slideshow) {
    $files = [Collections.Generic.List[string]]::new()
    try {
        Get-ResultImages $Original $files
        if (-not $files.Count) {
            Send-Text $ChatId (Get-Label 'noPreview')
            return
        }
        $caption = '<b>' + [Net.WebUtility]::HtmlEncode([string]$Original.title) + '</b>'
        if ($files.Count -eq 1) {
            $photos = @(Invoke-Api 'sendPhoto' @{chat_id=$ChatId; caption=$caption;parse_mode='HTML'} $files[0])
        } elseif ($Slideshow) {
            $slides = for ($i=0; $i -lt $files.Count; $i++) {
                @{type='photo'; photo=@{type='photo'; media="attach://image$i"}}
            }
            $blocks = @(@{type='heading';size=3; text=$Original.title}, @{type='slideshow'; blocks=$slides})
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
                if ($i -eq 0) { $part.caption = $caption; $part.parse_mode='HTML' }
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
        Send-Text $ChatId (Get-Label 'previewFailed')
    } finally {
        foreach ($file in $files) {
            if ([IO.File]::Exists($file)) { [IO.File]::Delete($file) }
        }
    }
}

function Send-CodexDocument($Document, $Original, [string]$ChatId, [switch]$Stage) {
    $name = [IO.Path]::GetFileName([string]$Document.path)
    if ($Document.size -gt 50000000) {
        if ($Stage) { throw 'Oversized document' }
        return Invoke-Api 'sendMessage' @{chat_id=$ChatId; text=(Get-Label 'large' @($name))}
    }
    if ($Document.size -le 0) {
        if ($Stage) { throw 'Empty document' }
        return Invoke-Api 'sendMessage' @{chat_id=$ChatId; text=(Get-Label 'emptyFile' @($name))}
    }
    # Upload only a temporary copy of the validated artifact.
    $file = Join-Path $DataRoot ('document-' + [guid]::NewGuid().ToString('N') + '.bin')
    try {
        $stream = [IO.File]::Open($file, 'CreateNew', 'Write', 'None')
        try {
            while ($stream.Position -lt $Document.size) {
                $chunk = Invoke-CodexBridge @{op='document'; key=$Original.key; id=$Document.id; offset=$stream.Position}
                if ($chunk.unavailable) {
                    if ($Stage) { throw 'Document changed' }
                    return Invoke-Api 'sendMessage' @{chat_id=$ChatId; text=(Get-Label 'missingFile' @($name))}
                }
                if (-not $chunk.data) { throw 'Document read failed.' }
                $bytes = [Convert]::FromBase64String($chunk.data)
                if ($stream.Position + $bytes.Length -gt $Document.size) { throw 'Invalid document size.' }
                $stream.Write($bytes, 0, $bytes.Length)
            }
        } finally { $stream.Dispose() }
        if ($Stage) {
            $ready = @{path=$file;name=$name}
            $file = $null
            return $ready
        }
        $body = @{chat_id=$ChatId; caption=$Original.title}
        if ($Original.parent) { $body.reply_parameters = @{message_id=$Original.parent;allow_sending_without_reply=$true} | ConvertTo-Json -Compress }
        return Invoke-Api 'sendDocument' $body -DocumentPath $file -DocumentName $name
    } finally {
        if ($file -and [IO.File]::Exists($file)) { [IO.File]::Delete($file) }
    }
}

function Send-ResultBundle($Event, $Original, $ChatId, $Status, $Hint) {
    $files = [Collections.Generic.List[string]]::new()
    $attachments = @()
    try {
        $blocks = @(@{type='heading';size=3;text=$Original.title}, @{type='paragraph';text=$Status})
        if ($Event.brief) { $blocks += @{type='paragraph';text=[string]$Event.brief} }
        if ($Hint) { $blocks += @{type='footer';text=$Hint.Trim()} }
        try {
            if ($Event.preview -and $script:state.autoPreviews) { Get-ResultImages $Original $files }
            $slides = @(for ($i=0; $i -lt $files.Count; $i++) {
                @{type='photo';photo=@{type='photo';media="attach://image$i"}}
            })
            if ($slides.Count -eq 1) { $blocks += $slides[0] }
            elseif ($slides.Count -gt 1) { $blocks += @{type='slideshow';blocks=$slides} }
            if ($script:config.allowFiles) {
                foreach ($doc in $Event.documents) {
                    $i = $attachments.Count
                    $attachments += Send-CodexDocument $doc $Original $ChatId -Stage
                    $blocks += @{type='document';document=@{type='document';media="attach://doc$i"}}
                }
            }
        } catch { return }
        if (-not $files.Count -and -not $attachments.Count) { return }
        $rich = @{blocks=$blocks;skip_entity_detection=$true} | ConvertTo-Json -Depth 10 -Compress
        try {
            return Invoke-Api 'sendRichMessage' @{chat_id=$ChatId;rich_message=$rich} -AlbumPaths $files.ToArray() -Documents $attachments
        } catch {
            if ($_.Exception.Message -notmatch '^Telegram API: (Bad Request|Not Found|Request Entity Too Large)') { throw }
            Write-Log 'Rich media unavailable. Using standard Telegram messages.'
        }
    } finally {
        foreach ($file in $files) { [IO.File]::Delete($file) }
        foreach ($doc in $attachments) { [IO.File]::Delete($doc.path) }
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
            @{key=$proc.Id; text=(Get-Label 'uac')}
        }
    }
    Send-WindowAlerts 'uac' $items
}

function Send-DialogAlerts($Dialogs) {
    $items = foreach ($dialog in $Dialogs) {
        $proc = Get-Process -Id $dialog.pid -ErrorAction SilentlyContinue
        if ($proc -and $proc.SessionId -eq $script:codexSessionId -and $proc.ProcessName -ne 'consent') {
            $name = $proc.ProcessName -replace '[^\p{L}\p{N} ._-]', ''
            @{key="$($dialog.pid)/$($dialog.window)"; text=(Get-Label 'dialog' @($name))}
        }
    }
    Send-WindowAlerts 'dialog' $items
}

function Send-UsageWarnings($Samples, $ChatId) {
    foreach ($sample in $Samples) {
        $key = [string]$sample.key
        if (-not $key -or $null -eq $sample.left) { continue }
        if ($sample.left -ge 5) {
            $script:state.lowUsage.Remove($key)
            continue
        }
        $previous = $script:state.lowUsage[$key]
        if ($previous -and (-not $previous.reset -or $previous.reset -gt $sample.at)) { continue }
        $percent = [Math]::Floor(10 * [double]$sample.left) / 10
        if ($key -like 'context/*') {
            $title = [Net.WebUtility]::HtmlEncode([string]$sample.title)
            $text = Get-Label 'contextLow' @($title, $percent)
        } else {
            $period = if ($sample.minutes -eq 10080) { Get-Label 'weekly' }
                elseif ($sample.minutes % 60 -eq 0) { "$($sample.minutes / 60) $(Get-Label 'hour')" }
                else { "$($sample.minutes) $(Get-Label 'min')" }
            $text = Get-Label 'accountLow' @($period, $percent)
            if ($sample.reset) {
                $local = [DateTimeOffset]::FromUnixTimeSeconds([long]$sample.reset).ToLocalTime().ToString('dd.MM HH:mm')
                $text += Get-Label 'resetTime' @($local)
            }
        }
        Invoke-Api 'sendMessage' @{chat_id=$ChatId;text=$text;parse_mode='HTML';disable_web_page_preview=$true} | Out-Null
        $script:state.lowUsage[$key] = @{reset=$sample.reset;at=$sample.at}
        Save-State
    }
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
    if ($result.usage) {
        try { Send-UsageWarnings $result.usage $chatId } catch { Write-Log 'Usage warning failed. Will retry.' }
    }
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
                Send-Text $chatId (Get-Label 'question' @($title))
                $script:state.codexSent[[string]$event.key] = $event.at
                Save-State
            }
            continue
        }
        $status = if ($event.failed) { (Get-Label 'failed') } else { (Get-Label 'complete') }
        $hint = if ($event.preview -and -not $script:state.autoPreviews) { Get-Label 'hint' }
        $text = "<b>$([Net.WebUtility]::HtmlEncode($title))</b>`n$status"
        if ($event.brief) { $text += "`n`n$([Net.WebUtility]::HtmlEncode($event.brief))" }
        $text += $hint
        $original = @{thread=$event.id; at=$now; key=$event.key; title=$title}
        if (-not $sent) {
            $response = Send-ResultBundle $event $original $chatId $status $hint
            $bundled = [bool]$response.message_id
            if (-not $bundled) {
                $response = Invoke-Api 'sendMessage' @{chat_id=$chatId; text=$text; parse_mode='HTML'; disable_web_page_preview=$true}
            }
            $original.parent = $response.message_id
            $script:state.codexReplies[[string]$response.message_id] = $original
            $script:state.codexSent[[string]$event.key] = $event.at
            if ($bundled -and $script:config.allowFiles) {
                foreach ($doc in $event.documents) { $script:state.codexSent["$($event.key)/file/$($doc.id)"] = $event.at }
            }
            Save-State
            if (-not $bundled -and $event.preview -and $script:state.autoPreviews) { Send-CodexGallery $original $chatId -Slideshow }
        } elseif ($event.documents) {
            $original.parent = ($script:state.codexReplies.Values | Where-Object key -eq $event.key | Select-Object -First 1).parent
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
