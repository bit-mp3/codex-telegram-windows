$script:taskChoices=@{}

function Get-TaskId($Id) {
    if ($topicRoute) {return Get-ForumJobId $topicRoute.group $Id}
    return [string]$Id
}

function Show-TaskChoices($Thread,$Text,$Options) {
    foreach ($old in @($script:taskChoices.Keys)) {
        if ($script:taskChoices[$old].until -lt [datetime]::UtcNow) {$script:taskChoices.Remove($old)}
    }
    $nonce=[guid]::NewGuid().ToString('N')
    $rows=@()
    for ($i=0;$i -lt $Options.Count;$i+=2) {
        $row=@()
        for ($j=$i;$j -lt [math]::Min($i+2,$Options.Count);$j++) {
            $row+=@{text=$Options[$j].label;callback_data="tc:$nonce/$j";style='primary'}
        }
        $rows+=,$row
    }
    $rows+=,@(@{text=(Get-Label 'cancel');callback_data="tc:$nonce/x";style='danger'})
    $sent=Invoke-TopicApi 'sendMessage' @{chat_id=$script:config.codexChatId;text=$Text;reply_markup=@{inline_keyboard=$rows}}
    $script:taskChoices[$nonce]=@{thread=$Thread;key=(Get-RouteKey $sent.message_id);options=$Options;until=[datetime]::UtcNow.AddMinutes(5)}
}

function Show-Comparison($Thread) {
    $result=Invoke-CodexBridge @{op='compare';thread=$Thread}
    $files=[Collections.Generic.List[string]]::new()
    try {
        $media=@()
        foreach ($key in $result.keys) {
            $image=Invoke-CodexBridge @{op='preview';key=$key;number=1}
            if (!$image.png) {break}
            $path=Join-Path $DataRoot ('compare-'+[guid]::NewGuid().ToString('N')+'.png')
            $n=$files.Count
            $files.Add($path)
            [IO.File]::WriteAllBytes($path,[Convert]::FromBase64String($image.png))
            $caption=if ($n) {Get-Label 'afterShot'} else {Get-Label 'beforeShot'}
            $media+=@{type='photo';media="attach://image$n";caption=$caption}
        }
        if ($files.Count -ne 2) {Send-TopicText $script:config.codexChatId (Get-Label 'needTwo');return}
        $body=@{chat_id=$script:config.codexChatId;media=($media|ConvertTo-Json -Compress)}
        $photos=@(Invoke-TopicApi 'sendMediaGroup' $body -AlbumPaths $files.ToArray())
        for ($i=0;$i -lt $photos.Count;$i++) {
            $script:state.codexReplies[(Get-RouteKey $photos[$i].message_id)]=@{thread=$Thread;at=[DateTimeOffset]::UtcNow.ToUnixTimeSeconds();key=$result.keys[$i];title='Codex'}
        }
        Save-State
    } finally {foreach ($path in $files) {[IO.File]::Delete($path)}}
}

function Invoke-TaskControl($Request) {
    $owner=$script:config.codexChatId
    if (!$script:config.allowResume) {Send-TopicText $owner (Get-Label 'resumeOff');return}
    $result=Invoke-CodexBridge $Request
    if (!$result.ok) {
        $text=if ($Request.action -eq 'stop') {Get-Label 'stopLimit'} elseif ($result.error) {$result.error} else {Get-Label 'unavailable'}
        Send-TopicText $owner $text
        return
    }
    $text=if ($result.queued) {Get-Label 'addedQueue'} elseif ($result.model) {"✅ $($result.model) · $($result.effort)"} else {"✅ /$($Request.action)"}
    Send-TopicText $owner $text
    if ($topicRoute -and $Request.action -in 'archive','unarchive' -and !$Request.fromTopic) {
        $method=if ($Request.action -eq 'archive') {'closeForumTopic'} else {'reopenForumTopic'}
        try {Invoke-Api $method @{chat_id=$topicRoute.group;message_thread_id=$topicRoute.topic}|Out-Null}
        catch {Send-TopicText $owner (Get-Label 'topicSyncError')}
    }
}

function Update-DirectActivity($Item) {
    if ($Item.at -lt $script:state.liveSince) {return}
    $key="live/$($Item.id)/$($Item.turn)"
    $old=$script:state.lowUsage[$key]
    if (!$old -and $Item.ended) {return}
    $text=Format-LiveCard $Item
    if ($old.text -eq $text) {return}
    $body=@{chat_id=$script:config.codexChatId;text=$text;parse_mode="HTML";disable_web_page_preview=$true}
    if (!$Item.ended) {$body.reply_markup=Get-LiveKeyboard $Item}
    if ($old) {
        $body.message_id=$old.message
        Invoke-Api 'editMessageText' $body|Out-Null
        $old.text=$text
    } else {
        $sent=Invoke-Api 'sendMessage' $body
        $script:state.lowUsage[$key]=@{text=$text;message=$sent.message_id}
        $script:state.codexReplies[[string]$sent.message_id]=@{thread=$Item.id;title=$Item.title;at=$Item.at;turn=$Item.turn}
    }
    if ($Item.ended) {$script:state.lowUsage.Remove($key)}
    Save-State
}

function Handle-TaskMessage($Message,$Binding) {
    $owner=$script:config.codexChatId
    if (Handle-ProviderMessage $Message $Binding) {return $true}
    if (Handle-LibraryMessage $Message $Binding) {return $true}
    $text=([string]$Message.text).Trim()
    if (!$topicRoute -and $text -match '^/live_(on|off)(?:@(\w+))?$') {
        $mode=$Matches[1];$suffix=$Matches[2]
        if ($suffix -and $suffix -ne (Get-ForumBotName)) {return $true}
        $script:state.liveSince=if ($mode -eq 'on') {[DateTimeOffset]::UtcNow.ToUnixTimeSeconds()} else {0}
        Save-State
        Send-TopicText $owner "✅ /live_$mode"
        return $true
    }
    $thread=[string]$Binding.thread
    if ($topicRoute -and ($Message.forum_topic_closed -or $Message.forum_topic_reopened)) {
        if ($script:config.allowResume -and $thread -match '^[a-f0-9-]{36}$') {
            $act=if ($Message.forum_topic_closed) {'archive'} else {'unarchive'}
            $r=Invoke-CodexBridge @{op='control';action=$act;thread=$thread}
            if (!$r.ok) {Send-Text $owner (Get-Label 'topicSyncError')}
        }
        return $true
    }
    if ($text -notmatch '(?is)^/(tasks|model|repeat|stop|add|archive|unarchive|queue|later|dequeue|compare)(?:@(\w+))?(?:\s+(.+))?$') {return $false}
    $action=$Matches[1].ToLowerInvariant()
    $recipient=$Matches[2]
    $prompt=[string]$Matches[3]
    if ($recipient -and $recipient -ne (Get-ForumBotName)) {return $true}
    if ($action -eq 'tasks') {Send-TopicText $owner (Get-Label 'taskHelp');return $true}
    if (!$topicRoute -and $prompt -match '(?s)^([a-f0-9-]{36})(?:\s+(.+))?$') {$thread=$Matches[1];$prompt=[string]$Matches[2]}
    if ($thread -notmatch '^[a-f0-9-]{36}$') {Send-TopicText $owner (Get-Label 'taskHelp');return $true}
    if ($action -eq 'compare') {Show-Comparison $thread;return $true}
    if (!$script:config.allowResume) {Send-TopicText $owner (Get-Label 'resumeOff');return $true}
    $req=@{op='control';thread=$thread;action=$action;message=(Get-TaskId $Message.message_id)}
    switch ($action) {
        'model' {
            $r=Invoke-CodexBridge @{op='control';action='models'}
            $options=@(foreach($model in $r.models){@{label=$model.name;model=$model;action='effort'}})
            if (!$options.Count) {Send-TopicText $owner (Get-Label 'unavailable')}
            else {Show-TaskChoices $thread (Get-Label 'taskModel') $options}
        }
        'add' {
            if (!$prompt) {Send-TopicText $owner '/add …'}
            else {$req.prompt=$prompt;Invoke-TaskControl $req}
        }
        {$_ -in 'queue','later','dequeue'} {
            $req.op='schedule'
            if ($action -eq 'later') {
                if ($prompt -notmatch '(?s)^(\d{1,5}[mh]|\d{4}-\d\d-\d\d \d\d:\d\d)\s+(.+)$') {Send-TopicText $owner (Get-Label 'scheduleHelp');return $true}
                $req.when=$Matches[1];$prompt=$Matches[2]
            }
            if ($action -eq 'dequeue') {
                if ($prompt -notmatch '^\d{1,10}$') {Send-TopicText $owner '/dequeue 1';return $true}
                $req.number=$prompt
            }
            $req.prompt=$prompt.Replace("`r","")
            $r=Invoke-CodexBridge $req
            if ($r.error) {Send-TopicText $owner $r.error}
            elseif ($action -eq 'dequeue') {if ($r.removed) {Send-TopicText $owner "✅ #$prompt"} else {Send-TopicText $owner (Get-Label 'expired')}}
            else {
                $lines=@(Get-Label 'taskQueue')
                foreach($task in $r.items) {
                    $icon=if ($task.started) {'▶'} else {'◷'}
                    $lines+="$icon #$($task.number) · $($task.due) $($task.text)"
                }
                if (!$r.items) {$lines+=Get-Label 'scheduleHelp'}
                Send-TopicText $owner ($lines -join "`n")
            }
        }
        default {
            Show-TaskChoices $thread "/$action ?" @(@{label="/$action";action=$action;req=$req})
        }
    }
    return $true
}

function Handle-TaskCallback($Callback,$Binding) {
    if (Handle-LibraryCallback $Callback $Binding) {return $true}
    $msg=$Callback.message
    $owner=$script:config.codexChatId
    if ($Callback.data -match '^live:(stop|stats|changes|add|preview)$') {
        $action=$Matches[1]
        $destination=$owner
        if ($topicRoute) {$destination=$topicRoute.group}
        else {
            $ref=$script:state.codexReplies[[string]$msg.message_id]
            $old=$script:state.lowUsage["live/$($ref.thread)/$($ref.turn)"]
            $Binding=@{thread=$ref.thread;turn=$ref.turn;progress=$old.message}
        }
        $valid=$Binding.thread -and $Binding.progress -eq $msg.message_id
        $ack=@{callback_query_id=$Callback.id}
        if (!$valid) {$ack.text=Get-Label 'expired'}
        Invoke-Api 'answerCallbackQuery' $ack |Out-Null
        if (!$valid) {return $true}
        if ($action -eq 'stop') {
            $req=@{op='control';action='stop';thread=$Binding.thread;turn=$Binding.turn}
            Show-TaskChoices $Binding.thread '/stop ?' @(@{label='/stop';action='stop';req=$req})
        } elseif ($action -eq 'add') {Send-TopicText $owner (Get-Label 'addTip')}
        elseif ($action -eq 'preview') {
            Send-CodexGallery @{key="$($Binding.thread)/$($Binding.turn)";thread=$Binding.thread;title='Codex';at=[DateTimeOffset]::UtcNow.ToUnixTimeSeconds()} $destination -Slideshow
        }
        else {Show-LibraryPage $Binding.thread $action '' 0}
        return $true
    }
    if ($Callback.data -notmatch '^tc:([a-f0-9]{32})/(\d{1,2}|x)$') {return $false}
    $nonce=$Matches[1];$choice=$Matches[2]
    $pick=$script:taskChoices[$nonce]
    $ack=@{callback_query_id=$Callback.id}
    if (!$pick -or $pick.until -lt [datetime]::UtcNow -or $pick.key -ne (Get-RouteKey $msg.message_id) -or
        ($topicRoute -and $Binding.thread -ne $pick.thread) -or !$script:config.allowResume) {
        $ack.text=Get-Label 'expired'
        Invoke-Api 'answerCallbackQuery' $ack |Out-Null
        return $true
    }
    $script:taskChoices.Remove($nonce)
    try {Invoke-Api 'answerCallbackQuery' $ack |Out-Null} catch {}
    try {Invoke-Api 'editMessageReplyMarkup' @{chat_id=$msg.chat.id;message_id=$msg.message_id;reply_markup=@{inline_keyboard=@()}}|Out-Null} catch {}
    if ($choice -eq 'x') {return $true}
    $option=$pick.options[[int]$choice]
    if (!$option) {return $true}
    if ($option.action -eq 'effort') {
        $model=$option.model
        $levels=@($model.efforts|Where-Object {$_})
        if (!$levels.Count) {$levels=@('')}
        $options=@(foreach($level in $levels){
            $caption=if ($level) {$level} else {$model.name}
            @{label=$caption;action='setmodel';req=@{op='control';thread=$pick.thread;action='setmodel';model=$model.id;effort=$level}}
        })
        Show-TaskChoices $pick.thread $model.name $options
    } else {Invoke-TaskControl $option.req}
    return $true
}
