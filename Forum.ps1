# $topicRoute lives only in the calling delivery or reply scope.
function Get-RouteKey($Id) {
    if ($topicRoute) { return "$($topicRoute.group)/$($topicRoute.topic)/$Id" }
    return [string]$Id
}

function Invoke-TopicApi($Method,$Body,$PhotoPath,$AlbumPaths,$DocumentPath,$DocumentName,$Documents) {
    if ($topicRoute -and $Method -like 'send*') {
        $Body.chat_id = $topicRoute.group
        if (!$topicRoute.general) {
            if ([long]$topicRoute.topic -le 1) {throw 'Missing topic destination'}
            $Body.message_thread_id = $topicRoute.topic
        }
    }
    try { Invoke-Api @PSBoundParameters }
    catch {
        if ($topicRoute.thread -and $_.Exception.Message -match 'message thread not found|TOPIC_DELETED') {
            $script:state.forumTopics.Remove("$($topicRoute.group)/$($topicRoute.thread)")
            Save-State
        }
        throw
    }
}

function Send-TopicText($ChatId,$Text) {
    if ($topicRoute) { Invoke-TopicApi 'sendMessage' @{text=$Text} | Out-Null }
    else { Send-Text $ChatId $Text }
}

function Test-ForumRights($Group,$Owner,$Bot) {
    $admin = Invoke-Api 'getChatMember' @{chat_id=$Group;user_id=$Bot}
    $human = Invoke-Api 'getChatMember' @{chat_id=$Group;user_id=$Owner}
    return ($human.status -in 'creator','administrator' -and $admin.status -eq 'administrator' -and $admin.can_manage_topics)
}

function Assert-ForumRights {
    if ($forumCheck.checked) {
        if (!$forumCheck.allowed) {throw 'Forum unavailable'}
        return
    }
    if ($forumCheck) { $forumCheck.checked=$true }
    $owner=$script:config.codexChatId
    $group=$script:state.forumChat
    $bot=($script:config.botToken -split ':')[0]
    if (!(Test-ForumRights $group $owner $bot)) {
        $script:state.forumChat=''
        Save-State
        Send-Text $owner (Get-Label 'forumOff')
        throw 'Forum permissions revoked'
    }
    if ($forumCheck) { $forumCheck.allowed=$true;$forumCheck.group=$group }
}

function Get-ForumJobId($Group,$Id) {
    $hash = [Security.Cryptography.SHA256]::Create()
    try { $bytes=$hash.ComputeHash([Text.Encoding]::UTF8.GetBytes("$Group/$Id")) }
    finally { $hash.Dispose() }
    return '9'+([BitConverter]::ToUInt64($bytes,0).ToString('D20').Substring(2))
}

function Request-Forum($Message,$Owner,$Suffix) {
    $group = [string]$Message.chat.id
    try {
        $bot = Invoke-Api 'getMe' @{}
        if ($Suffix -and $Suffix -ne "@$($bot.username)") { return }
        if ($group -notmatch '^-\d+$' -or !$Message.chat.is_forum -or !(Test-ForumRights $group $Owner $bot.id)) {
            throw 'Not a managed forum'
        }
        $nonce = [guid]::NewGuid().ToString('N')
        $script:pendingForum = @{group=$group;bot=$bot.id;nonce=$nonce;expires=[datetime]::UtcNow.AddMinutes(5)}
        $button = @{text=(Get-Label 'connectForum');callback_data="forum:$nonce";style='primary'}
        Invoke-Api 'sendMessage' @{chat_id=$Owner;text=(Get-Label 'forumConfirm' @($Message.chat.title,$group))
            reply_markup=@{inline_keyboard=@(,@($button))}} | Out-Null
    } catch { Send-Text $Owner (Get-Label 'forumHelp') }
}

function Confirm-Forum($Callback,$Owner,$Nonce) {
    $p = $script:pendingForum
    $status = Get-Label 'forumHelp'
    if ($p -and $p.nonce -ceq $Nonce -and $p.expires -gt [datetime]::UtcNow) {
        $script:pendingForum = $null
        if (Test-ForumRights $p.group $Owner $p.bot) {
            $script:state.controlGroup=''
            $script:state.forumChat = $p.group
            $script:state.forumSince = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()+1
            Save-State
            $status = (Get-Label 'forumOn' @($p.group)) + "`n" + (Get-Label 'controlOff')
        }
    }
    Invoke-Api 'answerCallbackQuery' @{callback_query_id=$Callback.id} | Out-Null
    Invoke-Api 'editMessageText' @{chat_id=$Owner;message_id=$Callback.message.message_id;text=$status;reply_markup=@{inline_keyboard=@()}} | Out-Null
}

function Resolve-ForumRoute($Event) {
    $group = $script:state.forumChat
    if (!$group -or $Event.at -lt $script:state.forumSince) { return }
    Assert-ForumRights
    if (!$Event.id) { throw 'No conversation ID' }
    $key = "$group/$($Event.id)"
    if (!$script:state.forumTopics[$key]) {
        $name = ([string]$Event.title -replace '[\x00-\x1f]',' ').Trim()
        if (!$name) { $name='Codex' }
        if ($name.Length -gt 120) { $name=$name.Substring(0,120) -replace '[\uD800-\uDBFF]$','' }
        $created = Invoke-Api 'createForumTopic' @{chat_id=$group;name=$name}
        if ([long]$created.message_thread_id -le 1) { throw 'Invalid topic ID' }
        $script:state.forumTopics[$key] = @{group=$group;topic=$created.message_thread_id;thread=$Event.id;turn='';progress=0;last=''
            baseName=$name;shownName=$name;codexName=$name}
        Save-State
    }
    return $script:state.forumTopics[$key]
}

function Format-EditStats($live,[switch]$Html) {
    if (!$live -or $null -eq $live.files) {return ''}
    $lang=@($script:languages.Keys).IndexOf($script:uiLanguage)
    if ($lang -lt 0) {$lang=1}
    $files=@('Изменено файлов','Files changed','Archivos modificados','Geänderte Dateien','Fichiers modifiés','Arquivos alterados','Змінено файлів')[$lang]
    $n=[int]$live.files
    $amount=if ($live.estimated_files) {"≈$n"} else {"$n"}
    if ($lang -eq 0) {
        $word=if ($n%100 -in 11..14) {'файлов'} elseif ($n%10 -eq 1) {'файл'} elseif ($n%10 -in 2..4) {'файла'} else {'файлов'}
        $files=if ($word -eq 'файл') {"Изменён $amount файл"} else {"Изменено $amount $word"}
    } else {$files+=" $amount"}
    $result="📁 $files"
    if (!$live.estimated_files -and ($live.added -or $live.removed)) {
        $lines="+$([int]$live.added) / −$([int]$live.removed)"
        if ($Html) {$lines="<code>$lines</code>"}
        $result+=" · $lines"
    }
    return $result
}

function Format-LiveCard($Item) {
    $changes=Format-EditStats $Item.live -Html
    $suffix=if ($changes) {"`n$changes"} else {''}
    $title=[Net.WebUtility]::HtmlEncode([string]$Item.title)
    if (!$title) {$title='Codex'}
    $paused=$script:pausedTasks["$($Item.id)/$($Item.turn)"]
    if ($paused) {return "⏸ <b>$title</b>`n$(Get-PauseText $paused)$suffix"}
    if ($Item.ended -eq 'done' -and $waitingTurns -and $waitingTurns["$($Item.id)/$($Item.turn)"]) {
        return "🟡 <b>$title</b>`n$(Get-Label 'questionWaiting')$suffix"
    }
    if ($Item.ended) {
        $status=if ($Item.ended -eq 'done') {Get-Label 'complete'} else {Get-Label 'forumStopped'}
        if ($Item.ended -eq 'done') {return "✅ <b>$title</b>`n<code>▰▰▰▰▰▰▰▰▰▰</code> <b>100%</b>`n$([Net.WebUtility]::HtmlEncode($status))$suffix"}
        return "<b>$title</b>`n$([Net.WebUtility]::HtmlEncode($status))$suffix"
    }
    $live=$Item.live
    if (!$live) {return "<b>$title</b>`n$([Net.WebUtility]::HtmlEncode($Item.detail))"}
    $lang=@($script:languages.Keys).IndexOf($script:uiLanguage)
    if ($lang -lt 0) {$lang=1}
    $seconds=@('сек','s','s','s','s','s','с')[$lang]
    $minute=Get-Label 'min'
    $left=@('осталось','left','restante','übrig','restant','restante','залишилось')[$lang]
    $mark=if ($live.fresh) {'🟢'} else {'🟡'}
    $parts=@("$mark <b>$title</b>")
    if ($live.model) {
        $model=([string]$live.model -creplace '^gpt-', 'GPT-') -creplace '-astra$', ' Astra'
        if ($live.effort) {$model+=' · '+$live.effort.Substring(0,1).ToUpperInvariant()+$live.effort.Substring(1)}
        $parts+=[Net.WebUtility]::HtmlEncode($model)
    }
    $prefix=''
    $percent=$null
    if ($Item.steps -and $Item.steps[1] -gt 0) {
        $percent=[int][math]::Floor(100*$Item.steps[0]/$Item.steps[1])
    } elseif ($live.fresh -and $null -ne $live.estimate_pct) {
        $prefix='≈'
        $percent=[int]$live.estimate_pct
    }
    if ($null -ne $percent) {
        $percent=[math]::Max(0,[math]::Min(100,$percent))
        $filled=[int][math]::Floor($percent/10)
        $bar=('▰'*$filled)+('▱'*(10-$filled))
        $parts+="`n<code>$bar</code> <b>$prefix$percent%</b>"
    } elseif ($live.fresh) {
        $offset=9-[math]::Abs(9-([int][math]::Floor($live.elapsed/15)%18))
        $bar=('▱'*$offset)+'▰'+('▱'*(9-$offset))
        $parts+="`n<code>$bar</code>`n$(Get-Label 'noEta')"
    }
    $timer="⏱ $([math]::Floor($live.elapsed/60)) $minute $($live.elapsed%60) $seconds"
    if ($null -ne $live.remaining) {
        $eta=if ($live.remaining -lt 60) {"$($live.remaining) $seconds"} else {"$([int][math]::Round($live.remaining/60)) $minute"}
        $timer+=" · $left ~$eta"
    }
    if (!$live.fresh) {$timer=[Net.WebUtility]::HtmlEncode(($Item.detail -split "`n")[0])}
    $parts+=$timer
    if ($live.note) {$parts+="`n$([Net.WebUtility]::HtmlEncode($live.note))"}
    if ($changes) {$parts+="`n$changes"}
    return $parts -join "`n"
}

function Get-LiveKeyboard($Item) {
    $rows=@()
    if ($script:pausedTasks["$($Item.id)/$($Item.turn)"] -and $script:config.allowResume) {
        $rows+=,@(@{text="▶️ $(Get-Label 'btnResume')";callback_data='live:resume';style='success'})
    } elseif (!$Item.ended -and $script:config.allowResume) {
        $rows+=,@(@{text="➕ $(Get-Label 'btnAdd')";callback_data='live:add';style='primary'},@{text="⏸ $(Get-Label 'btnPause')";callback_data='live:pause'},@{text="🛑 $(Get-Label 'btnStop')";callback_data='live:stop';style='danger'})
    }
    $rows+=,@(@{text="📊 $(Get-Label 'btnStats')";callback_data='live:stats'},@{text="👁 $(Get-Label 'guideResults')";callback_data='live:preview'})
    return @{inline_keyboard=(Select-CommandRows $rows)}
}

function Update-ForumActivity($Item) {
    if ($Item.at -lt $script:state.forumSince) {return}
    $key = "$($script:state.forumChat)/$($Item.id)"
    if ($Item.ended -and $script:state.forumTopics[$key].turn -ne $Item.turn) {return}
    $previous=$script:state.forumTopics[$key]
    $text=Format-LiveCard $Item
    if ($previous.progress -and $previous.turn -eq $Item.turn -and $previous.last -eq $text) {return}
    $topicRoute = Resolve-ForumRoute $Item
    if (!$topicRoute) {return}
    $body = @{chat_id=$topicRoute.group;text=$text;parse_mode="HTML";disable_web_page_preview=$true}
    $body.reply_markup=Get-LiveKeyboard $Item
    if ($topicRoute.turn -ne $Item.turn -or !$topicRoute.progress) {
        if ($Item.ended) {return}
        $sent = Invoke-TopicApi 'sendMessage' $body
        $topicRoute.progress = $sent.message_id
        $topicRoute.turn = $Item.turn
        if ($sent.message_id -and $Item.id -notlike '*/*') {
            $script:state.codexReplies[(Get-RouteKey $sent.message_id)]=@{thread=$Item.id;turn=$Item.turn
                at=[DateTimeOffset]::UtcNow.ToUnixTimeSeconds();title=$Item.title}
        }
    } elseif ($topicRoute.last -ne $text) {
        $body.message_id=$topicRoute.progress
        Invoke-Api 'editMessageText' $body | Out-Null
    } else {return}
    $topicRoute.last=$text
    Save-State
}

function Get-TopicBinding($Group,$Topic) {
    foreach ($entry in $script:state.forumTopics.Values) {
        if ($entry.group -eq $Group -and $entry.topic -eq $Topic) {return $entry}
    }
}

function Show-TopicModels($Message,$Text) {
    if (!$script:config.allowResume) {Send-TopicText $null (Get-Label 'resumeOff');return}
    $key="$($topicRoute.group)/$($topicRoute.topic)"
    if ($script:state.topicStarts[$key]) {Send-TopicText $null (Get-Label 'busy');return}
    foreach ($old in @($script:modelPicks.Keys)) {
        if ($script:modelPicks[$old].expires -lt [datetime]::UtcNow) {$script:modelPicks.Remove($old)}
    }
    if ($script:modelPicks[$key]) {Send-TopicText $null (Get-Label 'chooseModel');return}
    try {
        $choices=@((Invoke-CodexBridge @{op='models'}).models | Where-Object {$_.id})
        if (!$choices.Count) {throw 'No models'}
        $nonce=[guid]::NewGuid().ToString('N')
        $rows=@()
        for ($i=0;$i -lt $choices.Count;$i+=2) {
            $row=@()
            for ($n=$i;$n -lt [Math]::Min($i+2,$choices.Count);$n++) {
                $row+=@{text=$choices[$n].name;callback_data="model:$nonce/$n";style='primary'}
            }
            $rows+=,$row
        }
        $rows+=,@(@{text=(Get-Label 'cancel');callback_data="model:$nonce/cancel";style='danger'})
        $sent=Invoke-TopicApi 'sendMessage' @{text=(Get-Label 'chooseModel');reply_markup=@{inline_keyboard=$rows}}
        $script:modelPicks[$key]=@{nonce=$nonce;models=$choices;prompt=$Text;mid=$sent.message_id
            expires=[datetime]::UtcNow.AddMinutes(15);job=(Get-ForumJobId $topicRoute.group $Message.message_id)}
    } catch {Send-TopicText $null (Get-Label 'unavailable')}
}

function Complete-TopicStart($Key,$Result) {
    $start=$script:state.topicStarts[$Key]
    if (!$start -or $Result.pending) {return}
    $status=Get-Label 'unavailable'
    if ($Result.thread -and $start.group -eq $script:state.forumChat -and !(Get-TopicBinding $start.group $start.topic)) {
        $id=[string]$Result.thread
        $script:state.forumTopics["$($start.group)/$id"]=@{group=$start.group;topic=$start.topic;thread=$id;turn='';progress=0;last=''
            baseName=$start.title;shownName=$start.title;codexName=$start.title}
        if (!$start.title -and $Result.title) {
            $route=$script:state.forumTopics["$($start.group)/$id"]
            $route.baseName=$Result.title
            $route.codexName=$Result.title
        }
        $script:state.lowUsage.Remove("topicName/$Key")
        $status=Get-Label 'topicStarted' @($start.model)
    }
    $script:state.topicStarts.Remove($Key)
    Save-State
    if ($start.group -eq $script:state.forumChat) {
        try {
            Invoke-Api 'editMessageText' @{chat_id=$start.group;message_id=$start.mid;text=$status;reply_markup=@{inline_keyboard=@()}}|Out-Null
        } catch {Write-Log 'Could not edit model picker'}
    }
}

function Select-TopicModel($Callback,$Nonce,$Choice) {
    $msg=$Callback.message
    $key="$($msg.chat.id)/$($msg.message_thread_id)"
    $pick=$script:modelPicks[$key]
    if (!$pick -or $pick.nonce -cne $Nonce -or $pick.mid -ne $msg.message_id -or $pick.expires -lt [datetime]::UtcNow -or
        !$script:config.allowResume -or (Get-TopicBinding $msg.chat.id $msg.message_thread_id)) {
        Invoke-Api 'answerCallbackQuery' @{callback_query_id=$Callback.id;text=(Get-Label 'questionClosed')}|Out-Null
        return
    }
    if ($Choice -ne 'cancel' -and [int]$Choice -ge $pick.models.Count) {return}
    try {Invoke-Api 'answerCallbackQuery' @{callback_query_id=$Callback.id}|Out-Null} catch {}
    if ($Choice -eq 'cancel') {
        $script:modelPicks.Remove($key)
        Invoke-Api 'editMessageText' @{chat_id=$msg.chat.id;message_id=$msg.message_id;text=(Get-Label 'actionCancelled');reply_markup=@{inline_keyboard=@()}}|Out-Null
        return
    }
    $model=$pick.models[[int]$Choice]
    $levels=@($model.efforts | Where-Object {$_})
    if ($levels.Count) {
        $next=[guid]::NewGuid().ToString('N')
        $rows=@()
        $options=@()
        for ($i=0;$i -lt $levels.Count;$i++) {
            $level=$levels[$i]
            $label=$level.Substring(0,1).ToUpperInvariant()+$level.Substring(1)
            $options+=@{id=$model.id;name="$($model.name) · $label";effort=$level}
            $button=@{text=$label;callback_data="model:$next/$i"}
            if ($level -eq $model.default) {$button.text="★ $label";$button.style='primary'}
            if ($i % 2 -eq 0) {$rows+=,@($button)} else {$rows[-1]+=$button}
        }
        $rows+=,@(@{text=(Get-Label 'cancel');callback_data="model:$next/cancel";style='danger'})
        Invoke-Api 'editMessageText' @{chat_id=$msg.chat.id;message_id=$msg.message_id
            text=($model.name + "`n" + (Get-Label 'chooseEffort'));reply_markup=@{inline_keyboard=$rows}}|Out-Null
        $pick.models=$options
        $pick.nonce=$next
        return
    }
    $script:modelPicks.Remove($key)
    $title=[string]$script:state.lowUsage["topicName/$key"].title
    $group=[string]$msg.chat.id
    $script:state.topicStarts[$key]=@{group=$group;topic=$msg.message_thread_id;mid=$msg.message_id;model=$model.name;job=$pick.job;title=$title}
    Save-State
    $result=Invoke-CodexBridge @{op='new_topic';model=$model.id;effort=[string]$model.effort;prompt=$pick.prompt;message=$pick.job
        group=$group;topic=$msg.message_thread_id;title=$title;projectAllowed=((Get-ControlDestination) -eq $group)}
    Complete-TopicStart $key $result
}

function Sync-TopicStarts {
    foreach ($key in @($script:state.topicStarts.Keys)) {
        $start=$script:state.topicStarts[$key]
        $result=Invoke-CodexBridge @{op='topic_status';message=$start.job}
        Complete-TopicStart $key $result
    }
}

function Get-ForumBotName {
    if (!$script:forumUsername) {
        $info=Invoke-Api 'getMe' @{}
        if ($info.username -notmatch '^\w+$') {throw 'Bot identity unavailable'}
        $script:forumUsername=[string]$info.username
    }
    return $script:forumUsername
}

function Get-CommandRoute($ChatMessage) {
    $group=[string]$ChatMessage.chat.id
    $threadId=[long]$ChatMessage.message_thread_id
    if ($ChatMessage.forum_topic_created -and [long]$ChatMessage.message_id -gt 1) {
        return @{group=$group;topic=[long]$ChatMessage.message_id}
    }
    if (($ChatMessage.is_topic_message -and $threadId -ne 1) -or
        ($null -eq $ChatMessage.is_topic_message -and $threadId -gt 1 -and (Get-TopicBinding $group $threadId))) {
        if ([long]$ChatMessage.message_thread_id -le 1) {throw 'Invalid forum topic'}
        return @{group=$group;topic=[long]$ChatMessage.message_thread_id}
    }
    return @{group=$group;general=$true}
}

function Show-ForumGuide([switch]$PrivateOnly) {
    $private=@{text=(Get-Label 'forumPrivate');url="https://t.me/$(Get-ForumBotName)"}
    $rows=@()
    if ($PrivateOnly) {
        $text=Get-Label 'forumPrivateOnly'
    } else {
        $binding=Get-TopicBinding $topicRoute.group $topicRoute.topic
        $status=if ($topicRoute.general) {'General'} elseif ($binding) {Get-Label 'topicLinked'} else {Get-Label 'topicNew'}
        $text="🟢 Codex · $status`n`n$(Get-Label 'forumTips')"
        $tips=@('tasks','history','files','queue','model' | Where-Object {Test-BotCommand $_} | ForEach-Object {"/$_"})
        if ($tips.Count) {$text+="`n"+($tips -join ' · ')}
        $rows+=,@(@{text=(Get-Label 'guideActive');callback_data='fr:active';style='success'},
                  @{text=(Get-Label 'recent').TrimEnd(':');callback_data='fr:codex';style='primary'})
        if (!$topicRoute.general) {
            $rows+=,@(@{text=(Get-Label 'guideResults');callback_data='fr:preview'},
                      @{text=(Get-Label 'voiceMenu');callback_data='fr:voice'})
        }
    }
    if ((Get-ControlDestination) -eq $topicRoute.group) {
        if ($PrivateOnly) {$text=Get-Label 'controlOn'}
        $rows+=,@(@{text=(Get-Label 'homeMenu');callback_data='fr:home';style='primary'})
    } else {$rows+=,@($private)}
    $rows=Select-CommandRows $rows
    Invoke-TopicApi 'sendMessage' @{text=$text;reply_markup=@{inline_keyboard=$rows}}|Out-Null
}

function Invoke-ForumCommand($Command,$Parent,$Argument,$MessageId) {
    $group=$topicRoute.group
    $binding=Get-TopicBinding $group $topicRoute.topic
    switch ($Command) {
        {$_ -in 'status','menu','start','help','forum'} {Show-ForumGuide;return}
        {$_ -in 'active','progress'} {
            try {Show-ActiveReport $group} catch {Send-TopicText $group (Get-Label 'statusFailed')}
            return
        }
        'voice' {Send-VoiceHelp;return}
        'codex' {
            if ($Argument) {
                if ($binding -and $Argument -match '(?s)^([a-f0-9-]{36})\s+(.+)$' -and $Matches[1] -eq $binding.thread) {
                    $prompt=$Matches[2]
                    Send-CodexPrompt $group $binding.thread $prompt (Get-ForumJobId $group $MessageId)
                } else {Show-ForumGuide -PrivateOnly}
                return
            }
            $report=Invoke-CodexBridge @{op='recent'}
            if ($report.error) {Send-TopicText $group (Get-Label 'statusFailed');return}
            $lines=@((Get-Label 'recent'))
            foreach ($item in $report.threads) {
                $target=$script:state.forumTopics["$group/$($item.id)"]
                if (!$target) {continue}
                $name=[Net.WebUtility]::HtmlEncode([string]$item.title)
                if ($group -match '^-100(\d+)$') {
                    $lines+="<a href='https://t.me/c/$($Matches[1])/$($target.topic)'>$name</a>"
                } else {$lines+=$name}
            }
            if ($lines.Count -eq 1) {$lines+=[Net.WebUtility]::HtmlEncode((Get-Label 'empty'))}
            Invoke-TopicApi 'sendMessage' @{text=($lines -join "`n");parse_mode='HTML';disable_web_page_preview=$true}|Out-Null
            return
        }
        'preview' {
            if (!$binding -or $binding.thread -like '*/*') {Show-ForumGuide;return}
            if ($Parent -and $Parent -ne $topicRoute.topic) {
                $orig=$script:state.codexReplies[(Get-RouteKey $Parent)]
            } else {
                $prefix=Get-RouteKey ''
                $orig=$script:state.codexReplies.GetEnumerator() | Where-Object {
                    $_.Key.StartsWith($prefix) -and $_.Value.key -and $_.Value.thread -eq $binding.thread
                } | ForEach-Object {$_.Value} | Sort-Object at -Descending | Select-Object -First 1
            }
            if (!$orig.key -or $orig.thread -ne $binding.thread) {Send-TopicText $group (Get-Label 'noImage');return}
            Send-CodexGallery $orig $group -Slideshow
            return
        }
        default {Send-TopicText $group (Get-Label 'commandHelp')}
    }
}

function Handle-ForumMessage($Message) {
    $owner = [string]$script:config.codexChatId
    if (!$owner -or [string]$Message.from.id -ne $owner -or $Message.sender_chat) {return}
    $group = [string]$Message.chat.id
    $text = ([string]$Message.text).Trim()
    if ($Message.chat.type -eq 'private' -and $group -eq $owner) {
        if ($text -match '^/forum_off(?:@\w+)?$') {
            $script:pendingForum=$null
            $script:state.controlGroup=''
            $script:state.forumChat=''
            Save-State
            Send-Text $owner (Get-Label 'forumOff')
        } elseif ($script:state.forumChat) { Send-Text $owner (Get-Label 'forumOn' @($script:state.forumChat)) }
        else { Send-Text $owner (Get-Label 'forumHelp') }
        return
    }
    if ($Message.chat.type -ne 'supergroup') {return}
    if ($Message.from.is_bot) {return}
    if ($group -ne $script:state.forumChat) {
        if ($text -match '^/forum(@\w+)?$') {Request-Forum $Message $owner $Matches[1]}
        return
    }
    $topicRoute=Get-CommandRoute $Message
    $binding=Get-TopicBinding $group $topicRoute.topic
    if (!$topicRoute.general -and (Register-TopicMessage $Message $binding)) {return}
    if ($text -match '^(?:/?превью|preview)$') {
        $text='/preview'
        $Message.text=$text
    }
    $forumCheck=@{}
    if ($text -match '(?is)^/(\w+)(?:@(\w+))?(?:\s+(.+))?$') {
        $command=$Matches[1].ToLowerInvariant()
        $recipient=$Matches[2]
        $argument=$Matches[3]
        if ($recipient -and $recipient -ne (Get-ForumBotName)) {return}
        Assert-ForumRights
        # A bound topic wins over the parent. Never look up a bare chat-wide message id.
        $parent=$Message.reply_to_message.message_id
        if (!$binding -and $parent) {
            $ref=$script:state.codexReplies[(Get-RouteKey $parent)]
            if ($ref.thread -and $script:state.forumTopics["$group/$($ref.thread)"].thread -eq $ref.thread -and
                (Get-ControlDestination) -eq $group) {$binding=$ref}
        }
        if ($command -eq 'hooks') {Show-HookStatus $group $binding.thread;return}
        if ($command -in 'live_on','live_off' -and (Get-ControlDestination) -ne $group) {
            Show-ForumGuide -PrivateOnly
            return
        }
        if ($command -in 'control_on','control_off') {
            # Enabling PC controls for a forum still requires private opt-in.
            if ((Get-ControlDestination) -ne $group) {Show-ForumGuide -PrivateOnly;return}
            if ($command -eq 'control_off') {
                $script:state.controlGroup=''
                Save-State
                Send-TopicText $group (Get-Label 'controlOff')
            } else {Send-TopicText $group (Get-Label 'controlOn')}
            return
        }
        if ($command -eq 'forum_off') {
            if ((Get-ControlDestination) -ne $group) {Show-ForumGuide -PrivateOnly;return}
            $nonce=[guid]::NewGuid().ToString('N')
            $row=@(@{text='/forum_off';callback_data="unlink:$nonce";style='danger'},@{text=(Get-Label 'cancel');callback_data="unlink:no$nonce"})
            $sent=Invoke-TopicApi 'sendMessage' @{text=(Get-Label 'unlinkAsk');reply_markup=@{inline_keyboard=,$row}}
            $script:unlinkRequest=@{nonce=$nonce;key=(Get-RouteKey $sent.message_id);until=[datetime]::UtcNow.AddMinutes(2)}
            return
        }
        if ($command -eq 'preview' -and $binding.thread -and $binding.key) {
            Send-CodexGallery $binding $group -Slideshow
            return
        }
        if (Handle-TaskMessage $Message $binding) {return}
        Invoke-ForumCommand $command $parent $argument $Message.message_id
        return
    }
    if ($text.StartsWith('/')) {
        Assert-ForumRights
        Send-TopicText $group (Get-Label 'commandHelp')
        return
    }
    if (!$topicRoute.general -and ($Message.forum_topic_closed -or $Message.forum_topic_reopened -or
        ($text -and $binding.thread -match '^(claude|gemini)/'))) {
        Assert-ForumRights
        if (Handle-TaskMessage $Message $binding) {return}
    }
    if ($topicRoute.general) {return}
    $quoted=$Message.reply_to_message
    $parent=$quoted.message_id
    if ($quoted.chat.id -and [string]$quoted.chat.id -ne $group) {return}
    if ($quoted.message_thread_id -and $quoted.message_thread_id -ne $topicRoute.topic) {return}
    if (!$binding -and $text -and !$text.StartsWith('/') -and (Invoke-SelectedAgent $Message $binding)) {return}
    $direct=(!$parent -or $parent -eq $topicRoute.topic)
    if (!$direct -and !$script:state.codexReplies[(Get-RouteKey $parent)]) {
        # The topic is the destination even when the parent is the owner's own
        # message or an untracked bot notice. Never forward the quoted content.
        if (!$binding.thread -or $binding.thread -like '*/*' -or [string]$parent -notmatch '^[1-9][0-9]{0,19}$') {return}
        if ($script:state.codexReplies.Keys -like "$group/*/$parent") {return}
        $direct=$true
    }
    if ($direct -and $text -eq 'меню') {
        Assert-ForumRights
        Invoke-ForumCommand 'menu' $null $null $Message.message_id
        return
    }
    $media=($Message.voice -or $Message.document -or $Message.photo -or $Message.audio -or $Message.video)
    if ($direct -and !$media -and $text -and !$text.StartsWith('/')) {
        Assert-ForumRights
        if (!$binding) {Show-TopicModels $Message $text;return}
        if ($binding.thread -like '*/*') {return}
        $job=Get-ForumJobId $group $Message.message_id
        Send-CodexPrompt $group $binding.thread $text $job
        return
    }
    if ($direct -and $binding -and $binding.thread -notlike '*/*' -and $media -and !($Message.media_group_id -and $script:state.incoming[(Get-RouteKey $Message.media_group_id)])) {
        $Message=[pscustomobject]@{message_thread_id=$topicRoute.topic;is_topic_message=$true;from=$Message.from;chat=$Message.chat;message_id=$Message.message_id;media_group_id=$Message.media_group_id
            document=$Message.document;photo=$Message.photo;video=$Message.video;audio=$Message.audio;voice=$Message.voice
            caption=$Message.caption;reply_to_message=@{message_id=$topicRoute.topic}}
        $script:state.codexReplies[(Get-RouteKey $topicRoute.topic)]=@{thread=$binding.thread;title='Codex';at=[DateTimeOffset]::UtcNow.ToUnixTimeSeconds()}
    }
    if ($Message.document -or $Message.video -or $Message.audio -or $Message.photo) {
        if (!$Message.reply_to_message -and !$Message.media_group_id) {return}
        Assert-ForumRights
        Receive-CodexFile $Message
        return
    }
    if ((!$text -and !$Message.voice) -or !$Message.reply_to_message) {return}
    $id = $Message.reply_to_message.message_id
    $ref = $script:state.codexReplies[(Get-RouteKey $id)]
    $thread = if ($ref.qid) {$ref.questionThread} else {$ref.thread}
    if (!$thread -or $script:state.forumTopics["$group/$thread"].topic -ne $topicRoute.topic) {return}
    Assert-ForumRights
    if ($Message.voice) { Start-VoiceReply $Message; return }
    if ($ref.qid -and !$text.StartsWith('/')) {Submit-QuestionAnswer $group $id @{qid=$ref.qid;answer=$text} $null}
    elseif ($text -match '^(?:/preview(?:@\w+)?|/?превью|preview)$') {Send-CodexGallery $ref $group -Slideshow}
    elseif (!$text.StartsWith('/')) {
        $job = Get-ForumJobId $group $Message.message_id
        Send-CodexPrompt $group $thread $text $job
    }
}

function Handle-ForumCallback($Callback) {
    $msg=$Callback.message
    $owner=[string]$script:config.codexChatId
    if (!$owner -or $Callback.from.is_bot -or [string]$Callback.from.id -ne $owner) {return}
    if ($msg.chat.type -eq 'private' -and [string]$msg.chat.id -eq $owner -and $Callback.data -match '^forum:([0-9a-f]{32})$') {
        Confirm-Forum $Callback $owner $Matches[1]
    } elseif ($msg.chat.type -eq 'supergroup' -and [string]$msg.chat.id -eq $script:state.forumChat) {
        $topicRoute=Get-CommandRoute $msg
        if ($Callback.data -match '^qa:([0-9a-f]{32}):(\d{1,2})$') {
            $qid=$Matches[1];$choice=[int]$Matches[2]
            $ref=$script:state.codexReplies[(Get-RouteKey $msg.message_id)]
            $valid=!$topicRoute.general -and !$Callback.from.is_bot -and $ref.qid -eq $qid -and !$ref.answered -and
                $script:state.forumTopics["$($topicRoute.group)/$($ref.questionThread)"].topic -eq $topicRoute.topic
            $status=if ($valid) {Get-Label 'answerSending'} else {Get-Label 'questionClosed'}
            try {Invoke-Api 'answerCallbackQuery' @{callback_query_id=$Callback.id;text=$status}|Out-Null} catch {}
            if (!$valid) {return}
            try {Assert-ForumRights} catch {Send-Text $owner (Get-Label 'answerFailed');return}
            Submit-QuestionAnswer $topicRoute.group $msg.message_id @{qid=$qid;choice=$choice} $null
            return
        }
        Assert-ForumRights
        if ($Callback.data -like 'attach:*') {Invoke-AttachChoice $Callback;return}
        if ($Callback.data -match '^unlink:(no)?([a-f0-9]{32})$') {
            $cancel=$Matches[1];$nonce=$Matches[2];$pending=$script:unlinkRequest
            $valid=($pending -and $pending.until -gt [datetime]::UtcNow -and $pending.nonce -ceq $nonce -and
                $pending.key -eq (Get-RouteKey $msg.message_id) -and (Get-ControlDestination) -eq $topicRoute.group)
            $ack=@{callback_query_id=$Callback.id}
            if (!$valid) {$ack.text=Get-Label 'expired'}
            try {Invoke-Api 'answerCallbackQuery' $ack|Out-Null} catch {}
            if (!$valid) {return}
            $script:unlinkRequest=$null
            $label='cancelled'
            if (!$cancel) {
                $script:pendingForum=$null
                $script:state.forumChat=''
                $script:state.controlGroup=''
                Save-State
                $label='forumOff'
            }
            Invoke-Api 'editMessageText' @{chat_id=$msg.chat.id;message_id=$msg.message_id;text=(Get-Label $label);reply_markup=@{inline_keyboard=@()}}|Out-Null
            return
        }
        if (Handle-TaskCallback $Callback (Get-TopicBinding $topicRoute.group $topicRoute.topic)) {return}
        if ($Callback.data -eq 'fr:home') {
            Invoke-Api 'answerCallbackQuery' @{callback_query_id=$Callback.id}|Out-Null
            if ((Get-ControlDestination) -eq $topicRoute.group) {$controlTopic=$topicRoute;Show-ControlMenu $topicRoute.group}
            return
        }
        if ($Callback.data -match '^fr:(active|codex|preview|voice)$') {
            $command=$Matches[1]
            try {Invoke-Api 'answerCallbackQuery' @{callback_query_id=$Callback.id}|Out-Null} catch {}
            Invoke-ForumCommand $command $null $null $null
            return
        }
        if ($Callback.data -match '^active:(\d{1,5})$') {
            $page=[int]$Matches[1]
            $answer=@{callback_query_id=$Callback.id}
            try {Show-ActiveReport $topicRoute.group $page $msg.message_id}
            catch {$answer.text=if ($_.Exception.Message -like '*message is not modified*') {Get-Label 'same'} else {Get-Label 'refreshFailed'}}
            Invoke-Api 'answerCallbackQuery' $answer|Out-Null
            return
        }
        if ($topicRoute.general) {return}
        if ($Callback.data -match '^model:([a-f0-9]{32})/(\d{1,2}|cancel)$') {
            Select-TopicModel $Callback $Matches[1] $Matches[2]
            return
        }
        if ($Callback.data -match '^voice:(send|cancel):([a-f0-9]{32})$') {
            $topicRoute=@{group=$script:state.forumChat;topic=$msg.message_thread_id}
            Complete-VoiceReply $Callback $Matches[1] $Matches[2]
            return
        }
        if ($Callback.data -match '^fresh:([a-f0-9-]{36})$') {
            $thread=$Matches[1]
            if ($script:state.forumTopics["$($script:state.forumChat)/$thread"].topic -eq $msg.message_thread_id) {
                $topicRoute=@{group=$script:state.forumChat;topic=$msg.message_thread_id}
                Start-FreshChat $Callback $thread
            }
            return
        }
        return
    }
}
