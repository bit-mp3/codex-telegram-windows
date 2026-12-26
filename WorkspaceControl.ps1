# Each receipt represents one local submission. Status updates never replay work.
$script:compactRequests=@{}
function Watch-Delivery($Key,$Thread,$Mid) {
    if (!$Mid -or [string]$Key -notmatch '^(compact-)?[1-9][0-9]{0,19}$') {return}
    $chat=if ($topicRoute) {$topicRoute.group} else {$script:config.codexChatId}
    $script:state.deliveryStatus[[string]$Key]=@{mid=$Mid;chat=[string]$chat;thread=$Thread;at=[DateTimeOffset]::UtcNow.ToUnixTimeSeconds()}
    Save-State
}

function Sync-DeliveryStatus($Receipts) {
    if (!$script:state.deliveryStatus.Count) {return}
    $now=[DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
    foreach ($key in @($script:state.deliveryStatus.Keys)) {
        $watch=$script:state.deliveryStatus[$key]
        if ($watch.chat -notin @([string]$script:config.codexChatId,[string]$script:state.forumChat) -or $now-$watch.at -gt 86400) {
            $script:state.deliveryStatus.Remove($key)
            continue
        }
        $r=$Receipts | Where-Object {$_.key -eq $key -and $_.thread -eq $watch.thread} |Select-Object -First 1
        if (!$r -and $now-$watch.at -lt 300) {continue}
        $text=switch ($r.status) {
            started {"🟢 $(Get-Label 'ws_started')"}
            queued {"🕒 $(Get-Label 'ws_queued')"}
            compacted {"✅ $(Get-Label 'ws_compacted')"}
            failed {"⚠️ $(Get-Label 'ws_workspaceError')"}
            default {"❔ $(Get-Label 'ws_unknown')"}
        }
        try {Invoke-Api editMessageText @{chat_id=$watch.chat;message_id=$watch.mid;text=$text}|Out-Null}
        catch {if ($_.Exception.Message -notmatch 'message is not modified|message to edit not found') {continue}}
        $script:state.deliveryStatus.Remove($key)
        Save-State
    }
}

function Send-MirroredMessages($Items) {
    $group=[string]$script:state.forumChat
    if (!$group -or $group -ne $script:state.mirrorGroup -or (Get-ControlDestination) -ne $group) {return}
    foreach ($item in $Items) {
        if (!$item.text -or $item.at -lt $script:state.mirrorSince -or $script:state.codexSent.ContainsKey($item.key)) {continue}
        $topicRoute=$script:state.forumTopics["$group/$($item.thread)"]
        if (!$topicRoute -or $topicRoute.group -ne $group -or $topicRoute.thread -ne $item.thread) {continue}
        $sent=Invoke-TopicApi sendMessage @{text="💻 $($item.text)";disable_web_page_preview=$true}
        if (!$sent.message_id) {throw 'No mirror receipt'}
        $script:state.codexReplies[(Get-RouteKey $sent.message_id)]=@{thread=$item.thread;at=$item.at}
        $script:state.codexSent[$item.key]=$item.at
        Save-State
    }
}

function Handle-WorkspaceCommand($Message,$Binding) {
    $typed=([string]$Message.text).Trim()
    if ($typed -notmatch '(?is)^/(fork|compact|goal|plan|mirror)(?:@(\w+))?(?:\s+(.+))?$') {return $false}
    $action=$Matches[1].ToLowerInvariant();$recipient=$Matches[2];$value=([string]$Matches[3]).Trim()
    $owner=[string]$script:config.codexChatId
    if (!$owner -or $Message.sender_chat -or $Message.from.is_bot -or [string]$Message.from.id -ne $owner) {return $true}
    if ($recipient -and $recipient -ne (Get-ForumBotName)) {return $true}
    if ($topicRoute -and (Get-ControlDestination) -ne $topicRoute.group) {Send-TopicText $owner (Get-Label 'forumPrivateOnly');return $true}
    if ($action -eq 'mirror') {
        if ($value -eq 'off' -or ($topicRoute -and $value -eq 'on')) {
            $script:state.mirrorGroup=if ($value -eq 'on') {$topicRoute.group} else {''}
            $script:state.mirrorSince=if ($value -eq 'on') {[DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()/1000.0} else {0}
            Save-State
        }
        $label=if ($script:state.mirrorGroup -and $script:state.mirrorGroup -eq $script:state.forumChat) {'navOn'} else {'navOff'}
        Send-TopicText $owner "💻 $(Get-Label $label)`n$(Get-Label 'ws_mirrorNote')`n/mirror on · /mirror off"
        return $true
    }
    if (!$script:config.allowResume) {Send-TopicText $owner (Get-Label 'resumeOff');return $true}
    if (!$Binding.thread) {Show-TargetMenu $Message $action $value;return $true}
    $thread=[string]$Binding.thread
    if ($thread -notmatch '^[a-f0-9-]{36}$') {Send-TopicText $owner (Get-Label 'noChat');return $true}
    if ($action -eq 'compact') {
        foreach ($old in @($script:compactRequests.Keys)) {
            if ($script:compactRequests[$old].until -le [datetime]::UtcNow) {$script:compactRequests.Remove($old)}
        }
        $nonce=[guid]::NewGuid().ToString('N')
        $row=@(@{text=(Get-Label 'ws_compact');callback_data="compact:$nonce";style='primary'},@{text=(Get-Label 'cancel');callback_data="compact:no$nonce"})
        $sent=Invoke-TopicApi sendMessage @{chat_id=$owner;text="$(Get-Label 'ws_compact')?";reply_markup=@{inline_keyboard=,$row}}
        if ($sent.message_id) {$script:compactRequests[$nonce]=@{thread=$thread;key=(Get-RouteKey $sent.message_id);until=[datetime]::UtcNow.AddMinutes(2)}}
        return $true
    }
    $r=Invoke-CodexBridge @{op='workspace';action=$action;thread=$thread;argument=$value}
    if (!$r.ok) {Send-TopicText $owner (Get-Label 'ws_workspaceError');return $true}
    if ($action -eq 'goal') {
        $text=if ($r.objective) {"🎯 $($r.objective)`n$($r.status)"} elseif ($r.cleared) {'✅ /goal clear'} else {"🎯 /goal …"}
        Send-TopicText $owner "$text`n/goal pause · /goal resume · /goal clear"
    } elseif ($action -eq 'plan') {
        $label=if ($r.active) {'navOn'} else {'navOff'}
        Send-TopicText $owner "$(Get-Label 'ws_plan') · $(Get-Label $label)`n/plan on · /plan off"
    } elseif ($r.thread -match '^[a-f0-9-]{36}$' -and $r.thread -ne $thread) {
        $name=Get-TopicName $r.title 95
        if (!$name) {$name='Codex'}
        if ($topicRoute) {
            $group=$topicRoute.group
            try {
                $created=Invoke-Api createForumTopic @{chat_id=$group;name=$name}
                $topic=[long]$created.message_thread_id
                if ($topic -le 1) {throw 'No topic id'}
                $script:state.forumTopics["$group/$($r.thread)"]=@{group=$group;topic=$topic;thread=$r.thread;turn='';progress=0;last='';baseName=$name;shownName=$name;codexName=$name}
                Save-State
            } catch {Send-TopicText $owner "$(Get-Label 'ws_forkFallback')`n$name";return $true}
            if ($group -match '^-100(\d+)$') {$name+="`nhttps://t.me/c/$($Matches[1])/$topic"}
            Send-TopicText $owner "⑂ $name"
        } else {
            $sent=Invoke-Api sendMessage @{chat_id=$owner;text="⑂ $name`n$(Get-Label 'reply')"}
            if ($sent.message_id) {
                $script:state.codexReplies[[string]$sent.message_id]=@{thread=$r.thread;title=$name;at=[DateTimeOffset]::UtcNow.ToUnixTimeSeconds()}
                Save-State
            }
        }
    } else {Send-TopicText $owner (Get-Label 'ws_workspaceError')}
    return $true
}

function Handle-CompactCallback($Callback,$Binding) {
    if ($Callback.data -notmatch '^compact:(no)?([a-f0-9]{32})$') {return $false}
    $cancel=$Matches[1];$nonce=$Matches[2];$pick=$script:compactRequests[$nonce];$m=$Callback.message
    $valid=($pick -and $pick.key -eq (Get-RouteKey $m.message_id) -and $pick.until -gt [datetime]::UtcNow -and
        !$Callback.from.is_bot -and [string]$Callback.from.id -eq [string]$script:config.codexChatId -and
        $script:config.allowResume -and (Test-BotCommand 'compact') -and (Test-TargetThread $Binding $pick.thread) -and
        (!$topicRoute -or (Get-ControlDestination) -eq $topicRoute.group))
    $ack=@{callback_query_id=$Callback.id}
    if (!$valid) {$ack.text=Get-Label 'expired'}
    try {Invoke-Api answerCallbackQuery $ack|Out-Null} catch {}
    if (!$valid) {return $true}
    $script:compactRequests.Remove($nonce)
    $text=Get-Label 'cancelled'
    if (!$cancel) {
        $r=Invoke-CodexBridge @{op='workspace';action='compact';thread=$pick.thread;message=(Get-TaskId $m.message_id)}
        if ($r.ok -and $r.receipt) {
            $text="⏳ $(Get-Label 'ws_compact')"
            Watch-Delivery $r.receipt $pick.thread $m.message_id
        } else {$text=Get-Label 'ws_workspaceError'}
    }
    Invoke-Api editMessageText @{chat_id=$m.chat.id;message_id=$m.message_id;text=$text;reply_markup=@{inline_keyboard=@()}}|Out-Null
    return $true
}
