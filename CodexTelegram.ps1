function Show-ActiveReport([string]$ChatId, [int]$Page = 0, [long]$MessageId = 0) {
    $report = Invoke-CodexBridge @{op='active'}
    if ($report.error -or -not $report.pages) { throw 'Active chat lookup failed.' }
    $pages = @($report.pages)
    $Page = [Math]::Min($Page, ($pages.Count - 1))
    $buttons = @()
    if ($Page -gt 0) { $buttons += @{text=(Get-Label 'back'); callback_data="active:$($Page - 1)"} }
    $buttons += @{text=(Get-Label 'refresh'); style='success'; callback_data="active:$Page"}
    if ($Page + 1 -lt $pages.Count) { $buttons += @{text=(Get-Label 'next'); callback_data="active:$($Page + 1)"} }
    $text = $pages[$Page]
    if ($pages.Count -gt 1) { $text += (Get-Label 'page' @(($Page + 1), ($pages.Count))) }
    $body = @{
        chat_id=$ChatId; text=$text; parse_mode='HTML'; disable_web_page_preview=$true
        reply_markup=@{inline_keyboard=, $buttons}
    }
    if ($MessageId) {
        if (!$topicRoute) {$body.reply_markup.inline_keyboard+=,@(Get-HomeKey)}
        $body.message_id = $MessageId
        Invoke-Api 'editMessageText' $body | Out-Null
    } else {
        Invoke-TopicApi 'sendMessage' $body | Out-Null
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

function Receive-CodexFile($Message) {
    $owner = [string]$script:config.codexChatId
    if (!$owner -or [string]$Message.from.id -ne $owner) {return}
    if (!$topicRoute -and ($Message.chat.type -ne 'private' -or [string]$Message.chat.id -ne $owner)) {return}
    if (!$script:config.allowResume) { Send-TopicText $owner (Get-Label 'resumeOff'); return }
    $mid = [string]$Message.message_id
    $media = $Message.document
    if (!$media) { $media = $Message.video }
    if (!$media) { $media = $Message.audio }
    if (!$media -and $Message.photo) { $media = $Message.photo[-1] }
    if (!$media.file_id -or $mid -notmatch '^[1-9][0-9]{0,19}$') { return }
    $order = [long]$mid
    if ($topicRoute) { $mid = Get-ForumJobId $topicRoute.group $mid }
    $name = [string]$media.file_name
    if (!$name) {
        $ext = if ($Message.photo) { 'jpg' } elseif ($Message.video) { 'mp4' } else { 'bin' }
        $name = "telegram-$mid.$ext"
    }
    $item = @{id=$mid; order=$order; file=[string]$media.file_id; name=$name; size=[long]$media.file_size
        caption=[string]$Message.caption; parent=[string]$Message.reply_to_message.message_id}
    $group = [string]$Message.media_group_id
    if (!$group) { Submit-CodexFiles @($item); return }
    # Telegram may include the reply target only on the first item of an album.
    $group = Get-RouteKey $group
    $batch = $script:state.incoming[$group]
    if (!$batch) {
        $batch = @{route=$topicRoute;owner=$owner;items=@();at=0}
        $script:state.incoming[$group] = $batch
    }
    if ($batch.owner -ne $owner -or $mid -in @($batch.items | ForEach-Object { $_.id })) { return }
    $batch.items = @($batch.items) + $item
    $batch.at = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
}

function Flush-CodexFiles {
    $now = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
    foreach ($key in @($script:state.incoming.Keys)) {
        $batch = $script:state.incoming[$key]
        if ($now -lt $batch.at + 2) { continue }
        if ($batch.owner -eq [string]$script:config.codexChatId -and $now -lt $batch.at + 3600) {
            $topicRoute = $batch.route
            if (!$topicRoute -or $topicRoute.group -eq $script:state.forumChat) {
                if ($topicRoute) {Assert-ForumRights}
                Submit-CodexFiles @($batch.items)
            }
        }
        $script:state.incoming.Remove($key)
        Save-State
    }
}

function Copy-TelegramFileToCodex($Item, $Thread) {
    $file = Invoke-Api 'getFile' @{file_id=$Item.file}
    if ($file.file_size -gt 20000000 -or !$file.file_path) { throw 'Invalid download' }
    [byte[]]$bytes = Invoke-Api 'downloadAttachment' @{file_path=$file.file_path}
    if (!$bytes.Length -or $bytes.Length -gt 20000000 -or
        ($file.file_size -and $file.file_size -ne $bytes.Length) -or
        ($Item.size -and $Item.size -ne $bytes.Length)) { throw 'Invalid length' }
    $sha = [Security.Cryptography.SHA256]::Create()
    try { $digest = [BitConverter]::ToString($sha.ComputeHash($bytes)).Replace('-','').ToLowerInvariant() }
    finally { $sha.Dispose() }
    # The per-user Windows pipe accepts at most 4 MiB including base64 and JSON.
    for ($offset=0; $offset -lt $bytes.Length; $offset+=2000000) {
        $count = [Math]::Min(2000000, $bytes.Length - $offset)
        $part = Invoke-CodexBridge @{op='upload';thread=$Thread;message=$Item.id;name=$Item.name
            offset=$offset;size=$bytes.Length;sha256=$digest;data=[Convert]::ToBase64String($bytes,$offset,$count)}
        if (!$part.accepted -or $part.next -ne ($offset + $count)) { throw 'Upload rejected' }
    }
}

function Submit-CodexFiles($Items) {
    $owner = [string]$script:config.codexChatId
    if (!$script:config.allowResume) { Send-TopicText $owner (Get-Label 'resumeOff'); return }
    $parents = @($Items | ForEach-Object { if ($_.parent) { $_.parent } } | Select-Object -Unique)
    if ($parents.Count -ne 1 -or !$script:state.codexReplies[(Get-RouteKey $parents[0])].thread) {
        Send-TopicText $owner (Get-Label 'uploadHelp'); return
    }
    $ref = $script:state.codexReplies[(Get-RouteKey $parents[0])]
    if ($topicRoute -and $script:state.forumTopics["$($topicRoute.group)/$($ref.thread)"].topic -ne $topicRoute.topic) {return}
    $ordered = @($Items | Sort-Object { if ($_.order) {$_.order} else {[long]$_.id} })
    $prompt = ($ordered | ForEach-Object { if ($_.caption) { $_.caption } }) -join "`n"
    if ($ordered.Count -gt 10 -or $prompt.Length -gt 4096 -or @($ordered | Where-Object size -gt 20000000).Count) {
        Send-TopicText $owner (Get-Label 'uploadLimit'); return
    }
    try {
        foreach ($item in $ordered) { Copy-TelegramFileToCodex $item $ref.thread }
        $uploads=@($ordered | ForEach-Object { [string]$_.id })
        $res = Invoke-CodexBridge @{op='resume';thread=$ref.thread;message=$ordered[0].id
            prompt=[string]$prompt;uploads=$uploads}
        if ($res.chooseDelivery) {
            Show-DeliveryChoice $res $ref.thread ([string]$prompt) $ordered[0].id $uploads
            return
        }
        if ($res.error) { Send-TopicText $owner $res.error; return }
        if (!$res.accepted) { throw 'Resume rejected' }
    } catch {
        Write-Log 'Attachment transfer failed.'
        Send-TopicText $owner (Get-Label 'uploadFailed')
        return
    }
    $sent = Invoke-TopicApi 'sendMessage' @{chat_id=$owner;text=(Get-Label 'uploadAccepted' @($res.title,$ordered.Count))}
    if ($res.receipt) {Watch-Delivery $res.receipt $ref.thread $sent.message_id}
    if ($sent.message_id) {
        $script:state.codexReplies[(Get-RouteKey $sent.message_id)] = @{
            thread=$ref.thread;title=$res.title;at=[DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
        }
        Save-State
    }
}

function Send-CodexPrompt($ChatId,$Thread,$Prompt,$MessageId) {
    $tracking=@{}
    $response=Submit-CodexPrompt $Thread $Prompt $MessageId -TextMessage -Tracking $tracking
    if (!$tracking.accepted -or $topicRoute) {
        if ($response -and $tracking.receipt) {
            $sent=Invoke-TopicApi 'sendMessage' @{chat_id=$ChatId;text=$response}
            Watch-Delivery $tracking.receipt $Thread $sent.message_id
        } elseif ($response) {Send-TopicText $ChatId $response}
        return
    }
    # Private chats have no topic binding. Remember only IDs of accepted prompts
    # and their acknowledgments, never prompt text or an implicit "last chat".
    $ref=@{thread=$Thread;title='Codex';at=[DateTimeOffset]::UtcNow.ToUnixTimeSeconds()}
    $script:state.codexReplies[[string]$MessageId]=$ref
    if ($response) {
        $sent=Invoke-TopicApi 'sendMessage' @{chat_id=$ChatId;text=$response}
        if ($sent.message_id) {$script:state.codexReplies[[string]$sent.message_id]=$ref}
        if ($tracking.receipt) {Watch-Delivery $tracking.receipt $Thread $sent.message_id}
    }
    Save-State
}

function Submit-CodexPrompt([string]$Thread, [string]$Prompt, [string]$MessageId, [switch]$TextMessage, [hashtable]$Tracking) {
    if (-not $script:config.allowResume) { return (Get-Label 'resumeOff') }
    $result=$null
    try {
        $result = Invoke-CodexBridge @{op='resume'; thread=$Thread; prompt=$Prompt; message=$MessageId}
        if ($result.error) { return $result.error }
        if ($result.chooseDelivery) {
            Show-DeliveryChoice $result $Thread $Prompt $MessageId
            if (!$TextMessage) {return (Get-Label 'deliveryPending')}
            return
        }
        if ($result.accepted) {
            if ($null -ne $Tracking) {$Tracking.accepted=$true;$Tracking.receipt=$result.receipt}
            return (Get-Label 'accepted' @($result.title))
        }
    } catch {
        # The same operation also displays a Telegram keyboard. A send failure
        # says nothing about the owner's Windows session or sign-in.
        $kind=$_.Exception.GetType().Name
        if ($result.chooseDelivery) {
            $reason=if ($_.Exception.Message -match 'retry after') {'rate limit'}
                elseif ($_.Exception.Message -match '^Telegram connection|^Telegram request') {'network'}
                else {'keyboard'}
            Write-Log "Delivery keyboard failed ($reason, $kind). No prompt submitted."
            return (Get-Label 'choiceFailed')
        }
        if ($_.Exception.Message -eq 'Codex owner session or capture helper is unavailable.') {
            Write-Log 'No paired helper connection before prompt submission.'
            return (Get-Label 'bridgeOffline')
        }
        Write-Log "Codex prompt receipt unavailable ($kind). No automatic replay."
    }
    return (Get-Label 'ws_unknown')
}

function Send-CodexQuestion($Event, $ChatId, $Now) {
    if (-not $Event.qid -or -not $script:config.allowResume) {
        Send-TopicText $ChatId (Get-Label 'question' @($Event.title))
        return
    }
    $promptHtml = if ($Event.prompt_html) { $Event.prompt_html } else { [Net.WebUtility]::HtmlEncode($Event.prompt) }
    $html = "<b>$([Net.WebUtility]::HtmlEncode($Event.title))</b>`n`n$promptHtml"
    $rows = @()
    $row = @()
    $numbered = @($Event.options | Where-Object { $_.Length -gt 20 }).Count -gt 0 -or ($Event.option_html -join '')
    for ($i=0; $i -lt $Event.options.Count; $i++) {
        $name = [string]$Event.options[$i]
        if ($numbered) {
            $optionHtml = if ($Event.option_html -and $Event.option_html[$i]) { $Event.option_html[$i] } else { [Net.WebUtility]::HtmlEncode($name) }
            $html += "`n$($i+1). $optionHtml"
            $short=[Globalization.StringInfo]::new($name)
            if ($short.LengthInTextElements -gt 32) {$name=$short.SubstringByTextElements(0,31)+'…'}
            $name = "$($i+1) · $name"
        }
        $row += @{text=$name;style="primary";callback_data="qa:$($Event.qid):$i"}
        if ($numbered -or $row.Count -eq 2) { $rows += ,$row; $row = @() }
    }
    if ($row.Count) { $rows += ,$row }
    $body = @{chat_id=$ChatId; parse_mode='HTML';disable_web_page_preview=$true
        text=($html + "`n`n<i>$(Get-Label 'otherAnswer') $(Get-NativeText 10)</i>")}
    if ($rows.Count) { $body.reply_markup=@{inline_keyboard=$rows} }
    $sent = Invoke-TopicApi 'sendMessage' $body
    $script:state.codexReplies[(Get-RouteKey $sent.message_id)] = @{
        at=$Now; qid=$Event.qid; questionThread=$Event.id; questionTurn=$Event.questionTurn; title=$Event.title; prompt=$Event.prompt; promptHtml=$promptHtml; answered=$false
    }
}

function Set-QuestionCard($Ref,$ChatId,$MessageId,$Status) {
    $prompt=if ($Ref.promptHtml) {$Ref.promptHtml} else {[Net.WebUtility]::HtmlEncode($Ref.prompt)}
    $text="<b>$([Net.WebUtility]::HtmlEncode($Ref.title))</b>`n`n$prompt"
    if ($Ref.selected) {$text+="`n`n<b>› $([Net.WebUtility]::HtmlEncode($Ref.selected))</b>"}
    $text+="`n`n<i>$([Net.WebUtility]::HtmlEncode($Status))</i>"
    try {
        Invoke-Api 'editMessageText' @{chat_id=$ChatId;message_id=[long]$MessageId;text=$text;parse_mode='HTML'
            disable_web_page_preview=$true;reply_markup=@{inline_keyboard=@()}} | Out-Null
    } catch {if ($_.Exception.Message -notlike '*message is not modified*') {throw}}
}

function Sync-QuestionAnswers {
    $pending=@()
    $keys=@{}
    foreach ($key in $script:state.codexReplies.Keys) {
        $ref=$script:state.codexReplies[$key]
        if (!$ref.awaitingReceipt) {continue}
        # A receipt check may continue a finished conversation. Revalidate the
        # original topic before the bridge can dispatch a follow-up.
        if ($ref.followup -and $key -match '^(-\d+)/(\d+)/(\d+)$') {
            $group=$Matches[1];$topic=$Matches[2]
            if ($group -ne $script:state.forumChat -or $script:state.forumTopics["$group/$($ref.questionThread)"].topic -ne $topic) {
                $ref.awaitingReceipt=$false
                Save-State
                continue
            }
        }
        $id=if ($ref.additionId) {$ref.additionId} else {$ref.qid}
        if (!$id) {continue}
        $pending+=@{qid=$id;thread=$ref.questionThread;addition=[bool]$ref.additionId
            followup=[bool]($ref.followup -and $script:config.allowResume)}
        $keys[$id]=$key
        if ($pending.Count -ge 20) {break}
    }
    if (!$pending.Count) {return}
    $result=Invoke-CodexBridge @{op='answer_status';pending=$pending}
    foreach ($qid in $keys.Keys) {
        $status=$result.states.$qid
        if ($status -notin 'delivered','queued','unknown','closed') {continue}
        $key=$keys[$qid]
        $ref=$script:state.codexReplies[$key]
        $chat=[string]$script:config.codexChatId
        $mid=$key
        if ($key -match '^(-\d+)/(\d+)/(\d+)$') {
            $chat=$Matches[1];$topic=$Matches[2];$mid=$Matches[3]
            if ($chat -ne $script:state.forumChat -or $script:state.forumTopics["$chat/$($ref.questionThread)"].topic -ne $topic) {
                $ref.awaitingReceipt=$false
                Save-State
                continue
            }
        }
        $label=if ($status -eq 'delivered') {'answerDelivered'} elseif ($status -eq 'queued') {'ws_queued'} elseif ($status -eq 'unknown') {'ws_unknown'} else {'answerExpired'}
        try {
            if ($ref.additionId) {
                $text=if ($status -eq 'delivered') {Get-Label 'deliverySent'} else {Get-Label 'desktopExpired'}
                Invoke-Api 'editMessageText' @{chat_id=$chat;message_id=[long]$mid;text=$text} | Out-Null
            } else {Set-QuestionCard $ref $chat $mid (Get-Label $label)}
        }
        catch {
            if ($_.Exception.Message -notmatch 'message to edit not found|message can.t be edited' -and
                [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()-$ref.at -lt 3700) {continue}
        }
        $ref.awaitingReceipt=$false
        Save-State
    }
}

function Submit-QuestionAnswer($ChatId, $MessageId, $InputData, $CallbackId) {
    $result=$null
    $key=Get-RouteKey $MessageId
    $ref=$script:state.codexReplies[$key]
    $status=Get-Label 'questionClosed'
    if ($script:config.allowResume -and $ref.qid -and !$ref.answered -and $ref.qid -eq $InputData.qid) {
        if ($CallbackId) {
            try {Invoke-Api 'answerCallbackQuery' @{callback_query_id=$CallbackId;text=(Get-Label 'answerSending')} | Out-Null} catch {}
            $CallbackId=$null
        }
        $InputData.op='answer'
        $InputData.followup=[bool]$ref.questionTurn
        $InputData.thread=$ref.questionThread
        try {
            $result=Invoke-CodexBridge $InputData
            if ($result.accepted) {
                $status=if ($result.delivered) {Get-Label 'answerDelivered'} elseif ($result.unknown) {Get-Label 'ws_unknown'} else {Get-Label 'answerSaved'}
                # Keep the option label for the receipt. Do not copy free-form replies into state.json.
                $selected=if ($InputData.ContainsKey('choice')) {$result.answer} else {Get-Label 'customAnswer'}
                $ref=@{at=$ref.at;qid=$ref.qid;questionThread=$ref.questionThread;title=$ref.title
                    followup=$InputData.followup;questionTurn=$ref.questionTurn
                    prompt=$ref.prompt;promptHtml=$ref.promptHtml;answered=$true;selected=$selected
                    awaitingReceipt=(!$result.delivered -and !$result.unknown)}
                $script:state.codexReplies[$key]=$ref
                Save-State
            } elseif ($result.tooLong) {$status=Get-Label 'answerTooLong'}
            elseif (!$result.closed) {$status=Get-Label 'answerFailed'}
        } catch {$status=Get-Label 'answerFailed'}
    }
    $acknowledged=$false
    if ($CallbackId) {
        try {
            Invoke-Api 'answerCallbackQuery' @{callback_query_id=$CallbackId;text=$status} | Out-Null
            $acknowledged=$true
        } catch {}
    }
    if ($result.accepted) {
        try {Set-QuestionCard $ref $ChatId $MessageId $status}
        catch {Send-TopicText $ChatId $status}
    } elseif (!$acknowledged) {Send-TopicText $ChatId $status}
}

function Handle-CodexMessage($Message, [string]$Text) {
    $chatId = [string]$Message.chat.id
    if (-not $script:config.codexChatId -or $chatId -ne [string]$script:config.codexChatId -or
        $Message.chat.type -ne 'private' -or [string]$Message.from.id -ne $chatId) {
        return $false
    }
    if ($Message.reply_to_message) {
        $target = $script:state.codexReplies[[string]$Message.reply_to_message.message_id]
        if ($target.qid -and !$Text.TrimStart().StartsWith('/')) {
            Submit-QuestionAnswer $chatId $Message.reply_to_message.message_id @{qid=$target.qid;answer=$Text} $null
            return $true
        }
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
            Send-CodexPrompt $chatId $thread $prompt $Message.message_id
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
            Send-TopicText $ChatId (Get-Label 'noPreview')
            return
        }
        $caption = '<b>' + [Net.WebUtility]::HtmlEncode([string]$Original.title) + '</b>'
        if ($files.Count -eq 1) {
            $photos = @(Invoke-TopicApi 'sendPhoto' @{chat_id=$ChatId; caption=$caption;parse_mode='HTML'} $files[0])
        } elseif ($Slideshow) {
            $slides = for ($i=0; $i -lt $files.Count; $i++) {
                @{type='photo'; photo=@{type='photo'; media="attach://image$i"}}
            }
            $blocks = @(@{type='heading';size=3; text=$Original.title}, @{type='slideshow'; blocks=$slides})
            $rich = @{blocks=$blocks; skip_entity_detection=$true} | ConvertTo-Json -Compress -Depth 10
            $body = @{chat_id=$ChatId; rich_message=$rich}
            try {
                $photos = @(Invoke-TopicApi 'sendRichMessage' $body -AlbumPaths $files)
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
            $photos = @(Invoke-TopicApi 'sendMediaGroup' $body -AlbumPaths $files)
        }
        foreach ($photo in $photos) {
            $script:state.codexReplies[(Get-RouteKey $photo.message_id)] = $Original
        }
        Save-State
    } catch {
        Write-Log 'Codex gallery delivery failed.'
        Send-TopicText $ChatId (Get-Label 'previewFailed')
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
        return Invoke-TopicApi 'sendMessage' @{chat_id=$ChatId; text=(Get-Label 'large' @($name))}
    }
    if ($Document.size -le 0) {
        if ($Stage) { throw 'Empty document' }
        return Invoke-TopicApi 'sendMessage' @{chat_id=$ChatId; text=(Get-Label 'emptyFile' @($name))}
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
                    return Invoke-TopicApi 'sendMessage' @{chat_id=$ChatId; text=(Get-Label 'missingFile' @($name))}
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
        return Invoke-TopicApi 'sendDocument' $body -DocumentPath $file -DocumentName $name
    } finally {
        if ($file -and [IO.File]::Exists($file)) { [IO.File]::Delete($file) }
    }
}

function Get-CompleteAnswer($Key) {
    $text=[Text.StringBuilder]::new()
    $offset=0
    do {
        $request=@{op='full_answer';key=$Key;offset=$offset}
        if (!$offset -and $script:state.telegraphSince -gt 0 -and $script:config.codexChatId -and
            $script:state.telegraphOwner -eq [string]$script:config.codexChatId -and
            !$script:state.codexSent.ContainsKey("$Key/page/0")) {
            $request.telegraphSince=$script:state.telegraphSince
        }
        try {$part=Invoke-CodexBridge $request} catch {
            if (!$request.telegraphSince) {throw}
            $part=Invoke-CodexBridge @{op='full_answer';key=$Key;offset=$offset}
        }
        if ($part.error -or $null -eq $part.next -or ($part.more -and $part.next -le $offset)) {
            throw 'Cannot read the complete Codex reply'
        }
        if (!$offset) {$blocks=@($part.blocks)}
        [void]$text.Append([string]$part.text)
        $offset=$part.next
    } while ($part.more)
    return @{text=$text.ToString();blocks=$blocks}
}

function Send-AnswerPages($Event,$Original,$ChatId,$Status,$Hint,$Full) {
    # Persist each successful part. A retry resumes at the first unsent part.
    $source="$($Original.title)`n$Status`n`n$($Full.text)$Hint"
    $start=0
    $page=0
    $first=$null
    while ($start -lt $source.Length) {
        $size=[Math]::Min(3800,$source.Length-$start)
        if ($start+$size -lt $source.Length) {
            $line=$source.LastIndexOf("`n",$start+$size-1,$size)
            if ($line -ge $start+1900) {$size=$line-$start+1}
            if ([char]::IsHighSurrogate($source[$start+$size-1])) {$size--}
        }
        $key="$($Event.key)/page/$page"
        $saved=$script:state.codexSent[$key]
        if ($saved) {
            if (!$page) {
                $first=($script:state.codexReplies.Values | Where-Object key -eq $Event.key | Select-Object -First 1).parent
                if (!$first) {throw 'Missing parent for continued reply'}
            }
        } else {
            $body=@{chat_id=$ChatId;text=$source.Substring($start,$size);disable_web_page_preview=$true}
            if ($first) {$body.reply_parameters=@{message_id=$first;allow_sending_without_reply=$true}}
            $sentPage=Invoke-TopicApi 'sendMessage' $body
            if (!$sentPage.message_id) {throw 'Missing Telegram message ID'}
            if (!$page) {$first=$sentPage.message_id;$Original.parent=$first}
            $script:state.codexReplies[(Get-RouteKey $sentPage.message_id)]=$Original
            $script:state.codexSent[$key]=$Event.at
            Save-State
        }
        $start+=$size
        $page++
    }
    return @{message_id=$first}
}

function Send-ResultBundle($Event, $Original, $ChatId, $Status, $Hint, $Full=$null) {
    $files = [Collections.Generic.List[string]]::new()
    $attachments = @()
    try {
        $blocks = @(@{type='heading';size=3;text=$Original.title}, @{type='paragraph';text=$Status})
        if ($Full -and $Full.blocks.Count) { $blocks += $Full.blocks }
        elseif ($Full) {
            if (!$script:config.allowFiles) {return}
            if ($Event.brief) { $blocks += @{type='paragraph';text=[string]$Event.brief} }
        }
        elseif ($Event.result_blocks) { $blocks += @($Event.result_blocks) }
        elseif ($Event.brief) { $blocks += @{type='paragraph';text=[string]$Event.brief} }
        if ($Hint) { $blocks += @{type='footer';text=$Hint.Trim()} }
        try {
            if ($Event.preview -and $script:state.autoPreviews) { Get-ResultImages $Original $files }
            $slides = @(for ($i=0; $i -lt $files.Count; $i++) {
                @{type='photo';photo=@{type='photo';media="attach://image$i"}}
            })
            if ($slides.Count -eq 1) { $blocks += $slides[0] }
            elseif ($slides.Count -gt 1) { $blocks += @{type='slideshow';blocks=$slides} }
            if ($Full -and !$Full.blocks.Count) {
                $path=Join-Path $DataRoot ('answer-'+[guid]::NewGuid().ToString('N')+'.txt')
                $attachments+=@{path=$path;name="$(Get-Label 'fullAnswer').txt"}
                [IO.File]::WriteAllText($path,$Full.text,[Text.UTF8Encoding]::new($false))
                $blocks+=@{type='document';document=@{type='document';media='attach://doc0'}}
            }
            if ($script:config.allowFiles) {
                foreach ($doc in $Event.documents) {
                    $i = $attachments.Count
                    $attachments += Send-CodexDocument $doc $Original $ChatId -Stage
                    if ($attachments[$i].name -match '\.(mp3|m4a)$') {
                        $blocks += @{type='audio';audio=@{type='audio';media="attach://doc$i"}}
                    } else {
                        $blocks += @{type='document';document=@{type='document';media="attach://doc$i"}}
                    }
                }
            }
        } catch { return }
        $rich = @{blocks=$blocks;skip_entity_detection=$true}
        try {
            if (-not $files.Count -and -not $attachments.Count) {
                if (!$Full -and -not $Event.result_blocks) { return }
                return Invoke-TopicApi 'sendRichMessage' @{chat_id=$ChatId;rich_message=$rich}
            }
            $encoded = $rich | ConvertTo-Json -Depth 12 -Compress
            return Invoke-TopicApi 'sendRichMessage' @{chat_id=$ChatId;rich_message=$encoded} -AlbumPaths $files.ToArray() -Documents $attachments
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
        Send-Text (Get-ControlDestination) $item.text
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
    if ($IsMacOS -or -not $script:config.allowAlerts -or -not $script:codexSessionId) { return }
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

function Start-FreshChat($Callback, $Thread) {
    $mid = [string]$Callback.message.message_id
    $ref = $script:state.lowUsage["context/$Thread"]
    $status = Get-Label 'freshExpired'
    if ($script:config.allowResume -and $mid -and $ref.message -eq (Get-RouteKey $mid)) {
        $status = Get-Label 'unavailable'
        try {
            $job = if ($topicRoute) {Get-ForumJobId $topicRoute.group $mid} else {$mid}
            $res = Invoke-CodexBridge @{op='fresh';thread=$Thread;message=$job}
            if ($res.error) { $status = $res.error }
            if ($res.accepted) {
                $status = if ($res.waiting) { Get-Label 'freshWaiting' } else { Get-Label 'freshStarted' }
                $ref.message = ''
                Save-State
                Invoke-Api 'editMessageText' @{chat_id=$Callback.message.chat.id;message_id=$mid
                    text="$($Callback.message.text)`n$status"} | Out-Null
            }
        } catch { Write-Log 'New chat request failed.' }
    }
    Invoke-Api 'answerCallbackQuery' @{callback_query_id=$Callback.id;text=$status} | Out-Null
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
        $body = @{chat_id=$ChatId;text=$text;parse_mode='HTML';disable_web_page_preview=$true}
        if ($script:config.allowResume -and $key -match '^context/([a-f0-9-]{36})$') {
            $button = @{text=(Get-Label 'freshButton');style='primary';callback_data="fresh:$($Matches[1])"}
            $body.reply_markup = @{inline_keyboard=, @($button)}
        }
        $topicRoute = $null
        if ($key -match '^context/([a-f0-9-]{36})$') {
            $topicRoute = Resolve-ForumRoute @{id=$Matches[1];title=$sample.title;at=$sample.at}
        }
        if (!$topicRoute) {$body.chat_id=Get-ControlDestination}
        $sent = Invoke-TopicApi 'sendMessage' $body
        $script:state.lowUsage[$key] = @{reset=$sample.reset;at=$sample.at;message=(Get-RouteKey $sent.message_id)}
        Save-State
    }
}

function Invoke-DueCodexScan {
    if (!$script:config.codexChatId -or [datetime]::UtcNow -lt $script:nextCodexScan) {return}
    $script:scanActive=$false
    try {
        Send-CodexNotifications
        $script:scanFailures=0
        $delay=if ($script:scanActive -or $script:state.topicStarts.Count) {3} else {5}
    } catch {
        # Retry failed scans promptly, but back off during a sustained outage.
        $delay=@(5,10,20,40,60)[[int]$script:scanFailures]
        $script:scanFailures=[Math]::Min(4, [int]$script:scanFailures+1)
        Write-Log "Codex scan or Telegram notification failed. Retrying in $delay seconds."
    }
    $script:nextCodexScan=[datetime]::UtcNow.AddSeconds($delay)
}

function Get-UpdateTimeout {
    # Long polling wakes on a message immediately. Bound it by the next local deadline.
    $wait=5
    if ($script:config.codexChatId) {
        $seconds=($script:nextCodexScan-[datetime]::UtcNow).TotalSeconds
        $wait=[int][Math]::Ceiling([Math]::Max(0.0,[Math]::Min(5.0,$seconds)))
    }
    if ($script:state.incoming.Count) {$wait=[Math]::Min($wait,2)}
    return [Math]::Max(0,$wait)
}

function Send-CodexNotifications {
    $forumCheck = @{}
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
    $checkPause=$script:config.allowResume -and [datetime]::UtcNow -ge $script:nextPauseCheck
    $mirrorSince=if ($script:state.forumChat -and $script:state.mirrorGroup -eq $script:state.forumChat -and (Test-BotCommand 'mirror')) {[double]$script:state.mirrorSince} else {0}
    $topicIds=@($script:state.forumTopics.Values | Where-Object {$_.group -eq $script:state.forumChat} | ForEach-Object {$_.thread})
    $result = Invoke-CodexBridge @{ op = 'scan'; topicIds=$topicIds; recoveryBoot=(Get-RecoveryBoot); mirrorSince=$mirrorSince; receipts=@($script:state.deliveryStatus.Keys); paused=$checkPause; runQueue = [bool]$script:config.allowResume; forum = [bool]($script:state.forumChat -or $script:state.liveSince); since = $since; dialogs = [bool]$script:config.allowAlerts }
    if ($result.error -or -not $result.PSObject.Properties['events']) { throw 'Could not read Codex events.' }
    try {Sync-QuestionAnswers} catch {Write-Log 'Question receipt check failed.'}
    Sync-TopicStarts
    try {Send-NativeInteractions $result.native} catch {Write-Log 'Native interaction pending.'}
    # A completed turn can still be waiting on an ordinary asynchronous question.
    $waitingTurns=@{}
    if ($script:config.allowResume) {
        $answered=@{}
        foreach ($ref in $script:state.codexReplies.Values) {
            if (!$ref.qid) {continue}
            if ($ref.answered) {$answered[$ref.qid]=$true}
            elseif ($ref.questionTurn -and $ref.qid -in $result.openQuestions) {
                $waitingTurns["$($ref.questionThread)/$($ref.questionTurn)"]=$true
            }
        }
        foreach ($q in $result.events) {
            if ($q.qid -and $q.questionTurn -and !$answered[$q.qid]) {
                $waitingTurns["$($q.id)/$($q.questionTurn)"]=$true
            }
        }
    }
    try {Sync-DeliveryStatus $result.receipts} catch {Write-Log 'Delivery receipt pending.'}
    try {Sync-PausedTasks -Snapshot $result.paused} catch {Write-Log 'Pause scan failed.'}
    foreach ($item in $result.activity) {
        if (!$item.ended -and $item.live.fresh) {$script:scanActive=$true;break}
    }
    if ($result.usage) {
        try { Send-UsageWarnings $result.usage $chatId } catch { Write-Log 'Usage warning failed. Will retry.' }
    }
    if ($result.PSObject.Properties['dialogs']) {
        try { Send-DialogAlerts $result.dialogs } catch { Write-Log 'Dialog notification failed.' }
    }
    $retryDocuments = $false
    if (!$script:state.forumChat -and $script:state.liveSince) {
        foreach ($item in $result.activity) {
            try {Update-DirectActivity $item} catch {Write-Log 'Private progress failed.'}
        }
    }
    if ($script:state.forumChat) {
        foreach ($item in $result.activity) {
            try { Update-ForumActivity $item } catch { Write-Log 'Topic progress failed.' }
        }
    }
    try {Sync-TopicLifecycle $result} catch {Write-Log 'Topic lifecycle sync failed.'}
    if ($mirrorSince -and $result.mirrored) {
        try {Send-MirroredMessages $result.mirrored} catch {$retryDocuments=$true;Write-Log 'Message sync pending.'}
    }
    foreach ($event in @($result.events)) {
        $sent = $script:state.codexSent.ContainsKey([string]$event.key)
        if ($sent) {
            if (!$script:config.allowFiles -or !$event.documents) {continue}
            $missing=$false
            foreach ($doc in $event.documents) {
                if (!$script:state.codexSent.ContainsKey("$($event.key)/file/$($doc.id)")) {$missing=$true;break}
            }
            if (!$missing) {continue}
        }
        try {
            $topicRoute = Resolve-ForumRoute $event
            $title = [string]$event.title -replace '[\r\n]+', ' '
            if ($event.question) {
                if ($chatId -match '^[1-9][0-9]*$' -and $event.at -ge $now - 3600) {
                    Send-CodexQuestion $event $chatId $now
                    $script:state.codexSent[[string]$event.key] = $event.at
                    Save-State
                }
                continue
            }
            $status = if ($event.failed) { (Get-Label 'failed') }
                elseif ($waitingTurns[$event.key]) {Get-Label 'questionWaiting'}
                else { (Get-Label 'complete') }
            if ($event.edit_stats.files -gt 0) {
                $status+="`n$(Format-EditStats $event.edit_stats)"
            }
            $hint = if ($event.preview -and -not $script:state.autoPreviews) { Get-Label 'hint' }
            $text = "<b>$([Net.WebUtility]::HtmlEncode($title))</b>`n$status"
            if ($event.brief_html) { $text += "`n`n$($event.brief_html)" }
            elseif ($event.brief) { $text += "`n`n$([Net.WebUtility]::HtmlEncode($event.brief))" }
            $text += $hint
            $original = @{thread=$event.id; at=$now; key=$event.key; title=$title}
            if (-not $sent) {
                $full=$null
                $response=$null
                if ($event.long_result -and !$event.external) {
                    $full=Get-CompleteAnswer $event.key
                    if (!$full.text) {$full=$null}
                }
                if (!$full -or !$script:state.codexSent.ContainsKey("$($event.key)/page/0")) {
                    $response = Send-ResultBundle $event $original $chatId $status $hint $full
                }
                $bundled = [bool]$response.message_id
                if (!$bundled -and $full) {
                    $response = Send-AnswerPages $event $original $chatId $status $hint $full
                } elseif (-not $bundled) {
                    $response = Invoke-TopicApi 'sendMessage' @{chat_id=$chatId; text=$text; parse_mode='HTML'; disable_web_page_preview=$true}
                }
                $original.parent = $response.message_id
                if (!$event.external) { $script:state.codexReplies[(Get-RouteKey $response.message_id)] = $original }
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
                if (!$event.external) { $script:state.codexReplies[(Get-RouteKey $response.message_id)] = $original }
                $script:state.codexSent[$key] = $event.at
                Save-State
            }
        } catch {
            $retryDocuments = $true
            Write-Log 'Result delivery failed. Will retry.'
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
