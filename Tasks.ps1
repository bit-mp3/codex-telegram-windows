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

# Pauses survive restarts. Store the last announced turn separately from live cards.
$script:pausedTasks=@{}
$script:nextPauseCheck=[datetime]::MinValue
$script:recoveryBoot=0

function Get-RecoveryBoot {
    if (!$script:recoveryBoot) {
        try {
            if ($IsMacOS) {
                if ((& /usr/sbin/sysctl -n kern.boottime) -match 'sec\s*=\s*(\d+)') {
                    $script:recoveryBoot=[long]$Matches[1]
                }
            } elseif ($script:boot -is [long]) {
                $script:recoveryBoot=[DateTimeOffset]::new($script:boot,[TimeSpan]::Zero).ToUnixTimeSeconds()
            }
        } catch {return 0}
    }
    return $script:recoveryBoot
}

function Get-PauseText($Entry) {
    if ($Entry.delivery -eq 'unknown') {return Get-Label 'ws_unknown'}
    if ($Entry.delivery -eq 'pending') {return Get-Label 'resumeSent'}
    if ($Entry.delivery -eq 'failed') {return Get-Label 'workerError'}
    if ($Entry.reason -eq 'interrupted') {return Get-Label 'pausedInterrupted'}
    return Get-Label 'pausedManual'
}

function Send-PauseCard($Entry) {
    $title=[Net.WebUtility]::HtmlEncode([string]$Entry.title)
    $row=@(@{text="▶️ $(Get-Label 'btnResume')";callback_data='pa:resume';style='success'})
    $body=@{chat_id=$script:config.codexChatId;parse_mode='HTML';text="⏸ <b>$title</b>`n$(Get-PauseText $Entry)"
        reply_markup=@{inline_keyboard=@(,$row)}}
    if ($Entry.delivery -in 'pending','unknown' -or !(Test-BotCommand 'resume')) {$body.Remove('reply_markup')}
    $sent=Invoke-TopicApi 'sendMessage' $body
    $script:state.codexReplies[(Get-RouteKey $sent.message_id)]=@{thread=$Entry.thread;turn=$Entry.turn
        title=$Entry.title;pause=$true;at=[DateTimeOffset]::UtcNow.ToUnixTimeSeconds()}
}

# Hold unsent additions only in this process. Restarting invalidates old buttons.
$script:deliveryChoices=@{}

function Clear-DeliveryChoices {
    foreach ($old in @($script:commandTargets.Keys)) {
        if ($script:commandTargets[$old].until -le [datetime]::UtcNow) {$script:commandTargets.Remove($old)}
    }
    foreach ($key in @($script:deliveryChoices.Keys)) {
        if ($script:deliveryChoices[$key].until -le [datetime]::UtcNow) {$script:deliveryChoices.Remove($key)}
    }
}

function Get-HookStatusText($Report) {
    switch ($Report.state) {
        'missing' {return Get-Label 'hookMissing'}
        'waiting' {return Get-Label 'hookWaiting'}
        'recent' {return Get-Label 'hookRecent'}
        'direct' {return Get-Label 'deliveryAsk'}
        'live' {return Get-Label 'hookLive'}
        default {return Get-Label 'refreshFailed'}
    }
}

function Show-HookStatus($ChatId,$Thread) {
    $request=@{op='hook_status'}
    if ($Thread -match '^[a-f0-9-]{36}$') {$request.thread=$Thread}
    try {$text=Get-HookStatusText (Invoke-CodexBridge $request)}
    catch {$text=Get-Label 'refreshFailed'}
    Send-TopicText $ChatId $text
}

function New-DeliveryBody($Result,$Nonce) {
    $rows=@()
    $text=if ($Result.notSent -and $Result.state -eq 'unclaimed') {
        Get-Label 'deliveryLaterOnly'
    } elseif ($Result.notSent) {
        "$(Get-HookStatusText $Result)`n`n$(Get-Label 'deliveryLaterOnly')"
    } elseif ($Result.desktop) {Get-Label 'desktopAsk'} else {Get-Label 'deliveryAsk'}
    $rows+=,@(@{text="⚡ $(Get-Label 'deliveryNow')";callback_data="dl:$nonce/steer";style='success'})
    $rows+=,@(@{text="⏳ $(Get-Label 'deliveryLater')";callback_data="dl:$nonce/after";style='primary'})
    $rows+=,@(@{text=(Get-Label 'deliveryCancel');callback_data="dl:$nonce/cancel"})
    $body=@{chat_id=$script:config.codexChatId;text=$text;reply_markup=@{inline_keyboard=$rows}}
    return $body
}

function Show-DeliveryChoice($Result,$Thread,$Prompt,$MessageId,$Uploads=$null) {
    Clear-DeliveryChoices
    if (!$Result.turn -or !$Thread -or $Result.thread -ne $Thread -or (!$Prompt -and !$Uploads) -or
        [string]$MessageId -notmatch '^[1-9][0-9]{0,19}$') {throw 'Invalid delivery choice'}
    foreach ($pending in $script:deliveryChoices.Values) {
        if ($pending.message -eq [string]$MessageId -and $pending.thread -eq $Thread) {return}
    }
    $nonce=[guid]::NewGuid().ToString('N')
    $body=New-DeliveryBody $Result $nonce
    $sent=Invoke-TopicApi 'sendMessage' $body
    if (!$sent.message_id) {throw 'Delivery choice was not sent'}
    $script:deliveryChoices[$nonce]=@{key=(Get-RouteKey $sent.message_id);thread=$Thread;turn=$Result.turn
        message=[string]$MessageId;prompt=$Prompt;uploads=$Uploads;until=[datetime]::UtcNow.AddMinutes(15)}
}

function Complete-DeliveryChoice($Callback,$Binding,$Nonce,$Mode) {
    $msg=$Callback.message
    $owner=[string]$script:config.codexChatId
    $pick=$script:deliveryChoices[$Nonce]
    $validRoute=if ($topicRoute) {
        $msg.chat.type -eq 'supergroup' -and [string]$msg.chat.id -eq [string]$script:state.forumChat -and
            ($topicRoute.general -or $msg.message_thread_id -eq $topicRoute.topic) -and (Test-TargetThread $Binding $pick.thread)
    } else {$msg.chat.type -eq 'private' -and [string]$msg.chat.id -eq $owner}
    $ack=@{callback_query_id=$Callback.id}
    if (!$owner -or [string]$Callback.from.id -ne $owner -or $Callback.from.is_bot -or !$script:config.allowResume -or
        !$pick -or !$validRoute -or $pick.until -le [datetime]::UtcNow -or $pick.key -ne (Get-RouteKey $msg.message_id) -or
        $Mode -notin 'steer','after','cancel','check') {
        $ack.text=Get-Label 'expired'
        Invoke-Api 'answerCallbackQuery' $ack | Out-Null
        return
    }
    if ($Mode -eq 'check') {
        try {Invoke-Api 'answerCallbackQuery' $ack | Out-Null} catch {}
        try {
            $r=Invoke-CodexBridge @{op='hook_status';thread=$pick.thread}
            if (!$r.state -or $r.state -eq 'unknown') {throw 'No status'}
            if ($r.turn -ne $pick.turn) {
                $body=@{text=(Get-Label 'expired');reply_markup=@{inline_keyboard=@()}}
                $script:deliveryChoices.Remove($Nonce)
            } else {
                $body=New-DeliveryBody $r $Nonce
            }
            $body.chat_id=$msg.chat.id
            $body.message_id=$msg.message_id
            Invoke-Api 'editMessageText' $body | Out-Null
        } catch {
            if ($_.Exception.Message -notlike '*message is not modified*') {Send-TopicText $owner (Get-Label 'refreshFailed')}
        }
        return
    }
    # Consume first. A timeout after submitting must not replay the same prompt.
    $script:deliveryChoices.Remove($Nonce)
    try {Invoke-Api 'answerCallbackQuery' $ack | Out-Null} catch {}
    $status=Get-Label 'actionCancelled'
    if ($Mode -ne 'cancel') {
        $status=Get-Label 'unavailable'
        try {
            $request=@{op='control';action=$Mode;thread=$pick.thread;turn=$pick.turn
                prompt=$pick.prompt;message=$pick.message}
            if ($pick.uploads) {$request.uploads=$pick.uploads}
            $r=Invoke-CodexBridge $request
            if ($Mode -eq 'steer' -and $r.notSent -and !$r.ok) {
                # Only a definite refusal before the bridge claimed the draft is retryable.
                $script:deliveryChoices[$Nonce]=$pick
                $body=New-DeliveryBody $r $Nonce
                $body.chat_id=$msg.chat.id
                $body.message_id=$msg.message_id
                try {Invoke-Api 'editMessageText' $body | Out-Null} catch {
                    if ($_.Exception.Message -notlike '*message is not modified*') {Send-TopicText $owner $body.text}
                }
                return
            }
            if ($r.ok -and $r.pending) {
                $status=Get-Label 'desktopPending'
                $script:state.codexReplies[$pick.key]=@{at=[DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
                    additionId=$r.pending;thread=$pick.thread;questionThread=$pick.thread;awaitingReceipt=$true}
                Save-State
            } elseif ($r.ok) {
                $status=if ($Mode -eq 'steer') {Get-Label 'deliverySent'} else {Get-Label 'addedQueue'}
            } elseif ($r.unknown) {$status=Get-Label 'ws_unknown'}
            elseif ($r.error) {$status=$r.error}
        } catch {$status=Get-Label 'ws_unknown';Write-Log 'Addition status unknown'}
    }
    try {
        Invoke-Api 'editMessageText' @{chat_id=$msg.chat.id;message_id=$msg.message_id;text=$status
            reply_markup=@{inline_keyboard=@()}} | Out-Null
    } catch {Send-TopicText $owner $status}
}

function Sync-PausedTasks([switch]$Force,$Snapshot=$null) {
    Clear-DeliveryChoices
    if (!$script:config.allowResume -or (!$Force -and [datetime]::UtcNow -lt $script:nextPauseCheck)) {return}
    $script:nextPauseCheck=[datetime]::UtcNow.AddSeconds(15)
    $result=$Snapshot
    if (!$result) {$result=Invoke-CodexBridge @{op='control';action='paused'}}
    if (!$result.ok) {throw 'Could not list paused tasks'}
    $cache=@{}
    foreach ($entry in $result.items) {$cache["$($entry.thread)/$($entry.turn)"]=$entry}
    $script:pausedTasks=$cache
    foreach ($entry in $result.items) {
        $key="pause/$($entry.thread)"
        if ($entry.delivery -eq 'pending') {continue}
        if ($script:state.lowUsage[$key].turn -eq $entry.turn -and
            [string]$script:state.lowUsage[$key].delivery -eq [string]$entry.delivery) {continue}
        $topicRoute=$null
        if ($script:state.forumChat) {
            $topicRoute=$script:state.forumTopics["$($script:state.forumChat)/$($entry.thread)"]
            if ($topicRoute) {Assert-ForumRights}
        }
        Send-PauseCard $entry
        $script:state.lowUsage[$key]=@{turn=$entry.turn;delivery=[string]$entry.delivery}
        Save-State
    }
}

function Show-PausedTasks {
    $owner=$script:config.codexChatId
    if (!$script:config.allowResume) {Send-TopicText $owner (Get-Label 'resumeOff');return}
    $result=Invoke-CodexBridge @{op='control';action='paused'}
    if (!$result.ok) {Send-TopicText $owner (Get-Label 'unavailable');return}
    if (!$result.items) {Send-TopicText $owner (Get-Label 'pausedEmpty');return}
    foreach ($entry in $result.items) {Send-PauseCard $entry}
    Save-State
}

function Invoke-TaskControl($Request) {
    $cmd=if ($Request.action -eq 'setmodel') {'model'} else {$Request.action}
    if (!(Test-BotCommand $cmd)) {Send-TopicText $script:config.codexChatId (Get-Label 'cmdOff');return}
    $owner=$script:config.codexChatId
    if (!$script:config.allowResume) {Send-TopicText $owner (Get-Label 'resumeOff');return}
    $result=Invoke-CodexBridge $Request
    if ($Request.action -eq 'add' -and $result.chooseDelivery) {
        Show-DeliveryChoice $result $Request.thread $Request.prompt $Request.message
        return
    }
    if (!$result.ok) {
        $text=if ($Request.action -eq 'pause') {Get-Label 'pauseLimit'} elseif ($Request.action -eq 'stop') {Get-Label 'stopLimit'} elseif ($result.error) {$result.error} else {Get-Label 'unavailable'}
        Send-TopicText $owner $text
        return
    }
    if ($Request.action -eq 'pause') {
        $prior=$script:state.lowUsage["pause/$($Request.thread)"].turn
        try {
            Sync-PausedTasks -Force
            $notice=$script:state.lowUsage["pause/$($Request.thread)"].turn
            $target=$script:state.forumTopics["$($script:state.forumChat)/$($Request.thread)"]
            if (!$notice -or $prior -eq $notice -or $target.topic -ne $topicRoute.topic -or $topicRoute.general) {
                Send-TopicText $owner (Get-Label 'pausedManual')
            }
        } catch {Send-TopicText $owner (Get-Label 'pausedManual')}
        return
    }
    if ($Request.action -eq 'resume') {
        $script:nextPauseCheck=[datetime]::MinValue
        Send-TopicText $owner (Get-Label 'resumeSent')
        return
    }
    $text=if ($result.queued) {Get-Label 'addedQueue'} elseif ($result.model) {"✅ $($result.model) · $($result.effort)"} else {"✅ /$($Request.action)"}
    Send-TopicText $owner $text
    if ($topicRoute -and $Request.action -in 'archive','unarchive' -and !$Request.fromTopic) {
        $method=if ($Request.action -eq 'archive') {'closeForumTopic'} else {'reopenForumTopic'}
        $target=$script:state.forumTopics["$($topicRoute.group)/$($Request.thread)"]
        if (!$target.topic -or $target.thread -ne $Request.thread) {return}
        try {Invoke-Api $method @{chat_id=$topicRoute.group;message_thread_id=$target.topic}|Out-Null}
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
    if (!$Item.ended -or $script:pausedTasks["$($Item.id)/$($Item.turn)"]) {$body.reply_markup=Get-LiveKeyboard $Item}
    if ($old) {
        $body.message_id=$old.message
        Invoke-Api 'editMessageText' $body|Out-Null
        $old.text=$text
    } else {
        $sent=Invoke-Api 'sendMessage' $body
        $script:state.lowUsage[$key]=@{text=$text;message=$sent.message_id}
        $script:state.codexReplies[[string]$sent.message_id]=@{thread=$Item.id;title=$Item.title;at=$Item.at;turn=$Item.turn}
    }
    if ($Item.ended -and !$script:pausedTasks["$($Item.id)/$($Item.turn)"]) {$script:state.lowUsage.Remove($key)}
    Save-State
}

# Command selection never binds a topic or forwards a slash command as a prompt.
$script:commandTargets=@{}

function Test-TargetThread($Binding,$Thread) {
    if (!$topicRoute) {return $true}
    if ($Binding.thread) {return $Binding.thread -eq $Thread}
    # A target selected outside its own topic is allowed only in the owner's control group.
    return ($Thread -match '^[a-f0-9-]{36}$' -and
        $script:state.forumTopics["$($topicRoute.group)/$Thread"].thread -eq $Thread -and
        (Get-ControlDestination) -eq $topicRoute.group)
}

function Write-TargetMenu($Pick,$Nonce,[int]$Page) {
    $rows=@()
    $start=$Page*8
    for ($i=$start;$i -lt [Math]::Min($start+8,$Pick.items.Count);$i++) {
        $entry=$Pick.items[$i]
        $rows+=,@(@{text=$entry.title;callback_data="target:$Nonce/$i";style='primary'})
    }
    $nav=@()
    if ($Page -gt 0) {$nav+=@{text=(Get-Label 'back');callback_data="target:$Nonce/p$($Page-1)"}}
    if ($start+8 -lt $Pick.items.Count) {$nav+=@{text=(Get-Label 'next');callback_data="target:$Nonce/p$($Page+1)"}}
    $nav+=@{text=(Get-Label 'cancel');callback_data="target:$Nonce/x"}
    $rows+=,$nav
    $body=@{chat_id=$Pick.chat;text="/$($Pick.command) · $(Get-Label 'targetChat')";reply_markup=@{inline_keyboard=$rows}}
    if ($Pick.mid) {
        $body.message_id=$Pick.mid
        Invoke-Api 'editMessageText' $body|Out-Null
    } else {
        $sent=Invoke-TopicApi 'sendMessage' $body
        if (!$sent.message_id) {throw 'No target picker message'}
        $Pick.mid=$sent.message_id
        $Pick.key=Get-RouteKey $sent.message_id
    }
}

function Show-TargetMenu($Message,$Command,$Argument) {
    $owner=$script:config.codexChatId
    if ($topicRoute -and (Get-ControlDestination) -ne $topicRoute.group) {
        Send-TopicText $owner (Get-Label 'noChat')
        return
    }
    Clear-DeliveryChoices
    $names=@{}
    $items=@()
    foreach ($ref in @($script:state.codexReplies.Values|Sort-Object at -Descending)) {
        if ($ref.thread -and $ref.title -and !$names[$ref.thread]) {$names[$ref.thread]=$ref.title}
    }
    $ids=[ordered]@{}
    try {
        $recent=Invoke-CodexBridge @{op='recent'}
        foreach ($t in $recent.threads) {
            if ($t.id -match '^[a-f0-9-]{36}$') {$ids[$t.id]=$true;$names[$t.id]=$t.title}
        }
    } catch {Write-Log 'Recent thread list unavailable, using known topics.'}
    if ($topicRoute) {
        foreach ($t in $script:state.forumTopics.Values) {
            if ($t.group -eq $topicRoute.group -and $t.thread -match '^[a-f0-9-]{36}$') {$ids[$t.thread]=$true}
        }
    }
    foreach ($id in $ids.Keys) {
        $mapped=$script:state.forumTopics["$($topicRoute.group)/$id"]
        if ($topicRoute -and (!$mapped -or $mapped.thread -ne $id)) {continue}
        $title=([string]$names[$id] -replace '\s+',' ').Trim()
        if (!$title) {$title="Codex · $($id.Substring(0,8))"}
        if ($title.Length -gt 55) {$title=($title.Substring(0,54) -replace '[\uD800-\uDBFF]$','')+'…'}
        if ($topicRoute) {$title="$title · #$($mapped.topic)"}
        $items+=@{thread=$id;title=$title}
    }
    if (!$items.Count) {Send-TopicText $owner (Get-Label 'noChat');return}
    $nonce=[guid]::NewGuid().ToString('N')
    $pick=@{items=$items;command=$Command;argument=$Argument;until=[datetime]::UtcNow.AddMinutes(5)
        chat=[string]$Message.chat.id;source=$Message.message_id}
    Write-TargetMenu $pick $nonce 0
    $script:commandTargets[$nonce]=$pick
}

function Invoke-TargetCallback($Callback,$Binding,$Nonce,$Choice) {
    $pick=$script:commandTargets[$Nonce]
    $msg=$Callback.message
    $ack=@{callback_query_id=$Callback.id}
    $invalid=(!$pick -or $pick.until -lt [datetime]::UtcNow -or $pick.chat -ne [string]$msg.chat.id -or
        $pick.key -ne (Get-RouteKey $msg.message_id) -or $Binding.thread -or $Callback.from.is_bot -or
        [string]$Callback.from.id -ne [string]$script:config.codexChatId)
    if (!$invalid -and !(Test-BotCommand $pick.command)) {$invalid=$true}
    if (!$invalid -and $topicRoute) {$invalid=(Get-ControlDestination) -ne $topicRoute.group}
    if (!$invalid -and $Choice -match '^\d+$') {
        $entry=$pick.items[[int]$Choice]
        $invalid=(!$entry -or ($topicRoute -and $script:state.forumTopics["$($topicRoute.group)/$($entry.thread)"].thread -ne $entry.thread))
    }
    if ($invalid) {$ack.text=Get-Label 'expired'}
    try {Invoke-Api 'answerCallbackQuery' $ack |Out-Null} catch {}
    if ($invalid) {return}
    if ($Choice -match '^p(\d+)$') {
        if ([int]$Matches[1]*8 -lt $pick.items.Count) {Write-TargetMenu $pick $Nonce ([int]$Matches[1])}
        return
    }
    $script:commandTargets.Remove($Nonce)
    $text=if ($Choice -eq 'x') {Get-Label 'cancelled'} else {"/$($pick.command) · $($entry.title)"}
    try {Invoke-Api 'editMessageText' @{chat_id=$pick.chat;message_id=$pick.mid;text=$text;reply_markup=@{inline_keyboard=@()}}|Out-Null} catch {}
    if ($Choice -eq 'x') {return}
    $inputMessage=@{chat=$msg.chat;from=$Callback.from;message_id=$pick.source
        text=("/$($pick.command) "+$pick.argument).Trim();is_topic_message=$msg.is_topic_message;message_thread_id=$msg.message_thread_id}
    if ($pick.command -eq 'preview') {Send-ThreadPreview $entry.thread;return}
    [void](Handle-TaskMessage $inputMessage $entry)
}

function Send-ThreadPreview($Thread) {
    $result=$script:state.codexReplies.Values | Where-Object {$_.key -and $_.thread -eq $Thread} |
        Sort-Object at -Descending | Select-Object -First 1
    if (!$result) {Send-TopicText $script:config.codexChatId (Get-Label 'noImage');return}
    Send-CodexGallery $result $script:config.codexChatId -Slideshow
}

function Handle-TaskMessage($Message,$Binding) {
    $owner=$script:config.codexChatId
    if (!$topicRoute -and ([string]$Message.text).Trim() -match '^/hooks(?:@(\w+))?(?:\s+.*)?$') {
        if (!$Matches[1] -or $Matches[1] -eq (Get-ForumBotName)) {Show-HookStatus $owner $Binding.thread}
        return $true
    }
    if (Handle-TopicCommand $Message $Binding) {return $true}
    if (Handle-ProjectCommand $Message $Binding) {return $true}
    if (Handle-WorkspaceCommand $Message $Binding) {return $true}
    if (Handle-ProviderMessage $Message $Binding) {return $true}
    $typed=([string]$Message.text).Trim()
    if (!$Binding.thread -and $typed -match '(?is)^/(model|repeat|pause|stop|add|archive|unarchive|queue|later|dequeue|compare|history|search|stats|changes|files|file|preview)(?:@(\w+))?(?:\s+(.+))?$') {
        $command=$Matches[1].ToLowerInvariant();$recipient=$Matches[2];$argument=[string]$Matches[3]
        if ($recipient -and $recipient -ne (Get-ForumBotName)) {return $true}
        if ($topicRoute -or ($command -ne 'search' -and $argument -notmatch '^[a-f0-9-]{36}(?:\s|$)')) {
            Show-TargetMenu $Message $command $argument
            return $true
        }
    }
    if (Handle-LibraryMessage $Message $Binding) {return $true}
    $text=([string]$Message.text).Trim()
    if ($text -match '^/live_(on|off)(?:@(\w+))?$') {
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
    if ($text -notmatch '(?is)^/(tasks|model|repeat|pause|paused|resume|stop|add|archive|unarchive|queue|later|dequeue|compare)(?:@(\w+))?(?:\s+(.+))?$') {return $false}
    $action=$Matches[1].ToLowerInvariant()
    $recipient=$Matches[2]
    $prompt=[string]$Matches[3]
    if ($recipient -and $recipient -ne (Get-ForumBotName)) {return $true}
    if ($action -eq 'paused') {Show-PausedTasks;return $true}
    if ($action -eq 'tasks') {Send-TopicText $owner (Get-Label 'taskHelp');return $true}
    if (!$topicRoute -and $prompt -match '(?s)^([a-f0-9-]{36})(?:\s+(.+))?$') {$thread=$Matches[1];$prompt=[string]$Matches[2]}
    if ($action -eq 'resume' -and !$thread) {Show-PausedTasks;return $true}
    if ($thread -notmatch '^[a-f0-9-]{36}$') {Send-TopicText $owner (Get-Label 'taskHelp');return $true}
    if ($action -eq 'compare') {Show-Comparison $thread;return $true}
    if (!$script:config.allowResume) {Send-TopicText $owner (Get-Label 'resumeOff');return $true}
    $req=@{op='control';thread=$thread;action=$action;message=(Get-TaskId $Message.message_id)}
    switch ($action) {
        {$_ -in 'pause','resume'} {
            if ($prompt) {Send-TopicText $owner (Get-Label 'taskHelp');return $true}
            if (!$topicRoute -and $Binding.pause -and $Binding.thread -eq $thread) {$req.turn=$Binding.turn}
            Invoke-TaskControl $req
        }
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
    if (Handle-CompactCallback $Callback $Binding) {return $true}
    if (Handle-ProjectCallback $Callback $Binding) {return $true}
    if ($Callback.data -match '^target:([a-f0-9]{32})/(p?\d{1,5}|x)$') {
        Invoke-TargetCallback $Callback $Binding $Matches[1] $Matches[2]
        return $true
    }
    if (Handle-LibraryCallback $Callback $Binding) {return $true}
    $msg=$Callback.message
    $owner=$script:config.codexChatId
    if ($Callback.data -match '^dl:([a-f0-9]{32})/(steer|after|check|cancel)$') {
        Complete-DeliveryChoice $Callback $Binding $Matches[1] $Matches[2]
        return $true
    }
    if ($Callback.data -eq 'pa:resume') {
        $ref=$script:state.codexReplies[(Get-RouteKey $msg.message_id)]
        $valid=$ref.pause -and $ref.turn -and $ref.thread -and $script:config.allowResume -and
            [string]$Callback.from.id -eq [string]$owner
        $ack=@{callback_query_id=$Callback.id}
        if (!$valid) {$ack.text=Get-Label 'expired'}
        try {Invoke-Api 'answerCallbackQuery' $ack |Out-Null} catch {}
        if ($valid) {
            Invoke-TaskControl @{op='control';action='resume';thread=$ref.thread;turn=$ref.turn;message=(Get-TaskId $msg.message_id)}
        }
        return $true
    }
    if ($Callback.data -match '^live:(pause|resume|stop|stats|changes|add|preview)$') {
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
        if ($action -in 'pause','resume') {
            if ($Binding.turn -and [string]$Callback.from.id -eq [string]$owner) {
                Invoke-TaskControl @{op='control';action=$action;thread=$Binding.thread;turn=$Binding.turn;message=(Get-TaskId $msg.message_id)}
            }
        } elseif ($action -eq 'stop') {
            $req=@{op='control';action='stop';thread=$Binding.thread;turn=$Binding.turn}
            Show-TaskChoices $Binding.thread '/stop ?' @(@{label='/stop';action='stop';req=$req})
        } elseif ($action -eq 'add') {
            $sent=Invoke-TopicApi 'sendMessage' @{chat_id=$owner;text=(Get-Label 'addTip')}
            if ($sent.message_id) {
                $script:state.codexReplies[(Get-RouteKey $sent.message_id)]=@{thread=$Binding.thread;turn=$Binding.turn
                    title='Codex';at=[DateTimeOffset]::UtcNow.ToUnixTimeSeconds()}
                Save-State
            }
        }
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
        !(Test-TargetThread $Binding $pick.thread) -or !$script:config.allowResume) {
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
        if (!(Test-BotCommand 'model')) {return $true}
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
