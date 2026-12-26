# Expiring, message-bound navigation. Never take a path from Telegram.
$script:libraryPages=@{}

function Get-LibraryScope {
    if (!$topicRoute) {return "dm/$($script:config.codexChatId)"}
    return "$($topicRoute.group)/$($topicRoute.topic)"
}

function Show-LibraryPage($Thread,$Action,$Query,[int]$Page,[long]$MessageId=0) {
    $owner=$script:config.codexChatId
    if ($Action -eq 'files' -and !$script:config.allowFiles) {
        Send-TopicText $owner (Get-Label 'unavailable')
        return
    }
    try {
        $r=Invoke-CodexBridge @{op='library';action=$Action;query=$Query;thread=$Thread;page=$Page}
        if ($r.error) {Send-TopicText $owner $r.error;return}
        if (!$r.text) {throw 'No library response'}
        $id=[guid]::NewGuid().ToString('N')
        $rows=@()
        $row=@()
        for ($i=0;$i -lt $r.files.Count;$i++) {
            $row+=@{text="📥 $($r.first+$i)";callback_data="lib:$id/f$i"}
            if ($row.Count -eq 4) {$rows+=,$row;$row=@()}
        }
        if ($row.Count) {$rows+=,$row}
        $nav=@()
        if ($r.page -gt 0) {$nav+=@{text=(Get-Label 'back');callback_data="lib:$id/back"}}
        if ($r.page+1 -lt $r.pages) {$nav+=@{text=(Get-Label 'next');callback_data="lib:$id/next"}}
        if ($nav.Count) {$rows+=,$nav}
        $rows=Select-CommandRows $rows
        $body=@{chat_id=$owner;text=$r.text;disable_web_page_preview=$true}
        if ($rows.Count -or $MessageId) {$body.reply_markup=@{inline_keyboard=$rows}}
        if ($MessageId) {
            if ($topicRoute) {$body.chat_id=$topicRoute.group}
            $body.message_id=$MessageId
            Invoke-Api 'editMessageText' $body|Out-Null
        } else {
            $sent=Invoke-TopicApi 'sendMessage' $body
            $MessageId=$sent.message_id
        }
        foreach ($old in @($script:libraryPages.Keys)) {
            if ($script:libraryPages[$old].expires -lt [datetime]::UtcNow) {$script:libraryPages.Remove($old)}
        }
        if ($rows.Count) {
            $script:libraryPages[$id]=@{mid=$MessageId;scope=(Get-LibraryScope);action=$Action;thread=$Thread
                query=$Query;page=$r.page;files=$r.files;expires=[datetime]::UtcNow.AddMinutes(15)}
        }
    } catch {Send-TopicText $owner (Get-Label 'unavailable')}
}

function Send-LibraryFile($Thread,$Id) {
    $owner=$script:config.codexChatId
    if (!$script:config.allowFiles -or $Id -notmatch '^[a-f0-9]{16}$') {
        Send-TopicText $owner (Get-Label 'unavailable')
        return
    }
    $path=Join-Path $DataRoot ('library-'+[guid]::NewGuid().ToString('N')+'.bin')
    try {
        $stream=[IO.File]::Open($path,'CreateNew','Write','None')
        try {
            $size=0
            do {
                $part=Invoke-CodexBridge @{op='library';action='file';thread=$Thread;id=$Id;offset=$stream.Position}
                if (!$part.data -or $part.size -le 0 -or $part.size -gt 50000000) {throw 'Unavailable'}
                if (!$size) {$size=$part.size;$name=[IO.Path]::GetFileName($part.name)}
                if ($size -ne $part.size -or $part.name -cne $name) {throw 'File changed'}
                $bytes=[Convert]::FromBase64String($part.data)
                if (!$bytes.Length -or $stream.Position+$bytes.Length -gt $size) {throw 'Invalid chunk'}
                $stream.Write($bytes,0,$bytes.Length)
            } while ($stream.Position -lt $size)
        } finally {$stream.Dispose()}
        $sent=Invoke-TopicApi 'sendDocument' @{chat_id=$owner} -DocumentPath $path -DocumentName $name
        if ($sent.message_id) {
            $script:state.codexReplies[(Get-RouteKey $sent.message_id)]=@{thread=$Thread;title='Codex';at=[DateTimeOffset]::UtcNow.ToUnixTimeSeconds()}
            Save-State
        }
    } catch {Send-TopicText $owner (Get-Label 'unavailable')}
    finally {if ([IO.File]::Exists($path)) {[IO.File]::Delete($path)}}
}

function Handle-LibraryMessage($Message,$Binding) {
    if (([string]$Message.text).Trim() -notmatch '(?is)^/(history|search|stats|changes|files|file)(?:@(\w+))?(?:\s+(.+))?$') {return $false}
    $action=$Matches[1].ToLowerInvariant()
    $recipient=$Matches[2]
    $query=[string]$Matches[3]
    $owner=[string]$script:config.codexChatId
    if (!$owner -or [string]$Message.from.id -ne $owner) {return $true}
    if ($recipient -and $recipient -ne (Get-ForumBotName)) {return $true}
    $thread=[string]$Binding.thread
    if (!$topicRoute) {
        if ($action -eq 'search') {$thread=''}
        elseif ($query -match '(?is)^([a-f0-9-]{36})(?:\s+(.+))?$') {$thread=$Matches[1];$query=[string]$Matches[2]}
        elseif (!$thread -and $Message.reply_to_message) {
            $thread=[string]$script:state.codexReplies[[string]$Message.reply_to_message.message_id].thread
        }
    }
    if (!($action -eq 'search' -and !$topicRoute) -and $thread -notmatch '^[a-f0-9-]{36}$') {
        Send-TopicText $owner (Get-Label 'noChat')
        return $true
    }
    if ($action -eq 'file' -and !$query) {Show-LibraryPage $thread 'files' '' 0}
    elseif ($action -eq 'file') {Send-LibraryFile $thread $query}
    else {Show-LibraryPage $thread $action $query 0}
    return $true
}

function Handle-LibraryCallback($Callback,$Binding) {
    if ($Callback.data -notmatch '^lib:([a-f0-9]{32})/(next|back|f[0-7])$') {return $false}
    $id=$Matches[1]
    $action=$Matches[2]
    $entry=$script:libraryPages[$id]
    $owner=[string]$script:config.codexChatId
    if (!$owner -or [string]$Callback.from.id -ne $owner) {return $true}
    if (!$entry -or $entry.mid -ne $Callback.message.message_id -or $entry.scope -ne (Get-LibraryScope) -or
        $entry.expires -lt [datetime]::UtcNow -or !(Test-TargetThread $Binding $entry.thread)) {
        Invoke-Api 'answerCallbackQuery' @{callback_query_id=$Callback.id;text=(Get-Label 'questionClosed')}|Out-Null
        return $true
    }
    try {Invoke-Api 'answerCallbackQuery' @{callback_query_id=$Callback.id}|Out-Null} catch {}
    if ($action.StartsWith('f')) {
        $index=[int]$action.Substring(1)
        if ($index -lt $entry.files.Count) {Send-LibraryFile $entry.thread $entry.files[$index]}
    } else {
        $delta=if ($action -eq 'back') {-1} else {1}
        Show-LibraryPage $entry.thread $entry.action $entry.query ($entry.page+$delta) $entry.mid
        $script:libraryPages.Remove($id)
    }
    return $true
}
