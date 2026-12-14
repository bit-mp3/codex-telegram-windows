# $topicRoute lives only in the calling delivery or reply scope.
function Get-RouteKey($Id) {
    if ($topicRoute) { return "$($topicRoute.group)/$($topicRoute.topic)/$Id" }
    return [string]$Id
}

function Invoke-TopicApi($Method,$Body,$PhotoPath,$AlbumPaths,$DocumentPath,$DocumentName,$Documents) {
    if ($topicRoute -and $Method -like 'send*') {
        $Body.chat_id = $topicRoute.group
        $Body.message_thread_id = $topicRoute.topic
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
    if ($forumCheck) { $forumCheck.allowed=$true }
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
            $script:state.forumChat = $p.group
            $script:state.forumSince = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()+1
            Save-State
            $status = Get-Label 'forumOn' @($p.group)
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
        $script:state.forumTopics[$key] = @{group=$group;topic=$created.message_thread_id;thread=$Event.id;turn='';progress=0;last=''}
        Save-State
    }
    return $script:state.forumTopics[$key]
}

function Update-ForumActivity($Item) {
    if ($Item.at -lt $script:state.forumSince) {return}
    $key = "$($script:state.forumChat)/$($Item.id)"
    if ($Item.ended -and $script:state.forumTopics[$key].turn -ne $Item.turn) {return}
    $topicRoute = Resolve-ForumRoute $Item
    if (!$topicRoute) {return}
    $text = if ($Item.ended -eq 'done') {Get-Label 'complete'} elseif ($Item.ended) {Get-Label 'forumStopped'} else {"⏳ $($Item.detail)"}
    $body = @{chat_id=$topicRoute.group;text=$text;disable_web_page_preview=$true}
    if ($topicRoute.turn -ne $Item.turn -or !$topicRoute.progress) {
        if ($Item.ended) {return}
        $sent = Invoke-TopicApi 'sendMessage' $body
        $topicRoute.progress = $sent.message_id
        $topicRoute.turn = $Item.turn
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
        $script:state.forumTopics["$($start.group)/$id"]=@{group=$start.group;topic=$start.topic;thread=$id;turn='';progress=0;last=''}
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
    $script:modelPicks.Remove($key)
    if ($Choice -eq 'cancel') {
        Invoke-Api 'editMessageText' @{chat_id=$msg.chat.id;message_id=$msg.message_id;text=(Get-Label 'actionCancelled');reply_markup=@{inline_keyboard=@()}}|Out-Null
        return
    }
    $model=$pick.models[[int]$Choice]
    $script:state.topicStarts[$key]=@{group=[string]$msg.chat.id;topic=$msg.message_thread_id;mid=$msg.message_id;model=$model.name;job=$pick.job}
    Save-State
    $result=Invoke-CodexBridge @{op='new_topic';model=$model.id;prompt=$pick.prompt;message=$pick.job}
    Complete-TopicStart $key $result
}

function Sync-TopicStarts {
    foreach ($key in @($script:state.topicStarts.Keys)) {
        $start=$script:state.topicStarts[$key]
        $result=Invoke-CodexBridge @{op='topic_status';message=$start.job}
        Complete-TopicStart $key $result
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
            $script:state.forumChat=''
            Save-State
            Send-Text $owner (Get-Label 'forumOff')
        } elseif ($script:state.forumChat) { Send-Text $owner (Get-Label 'forumOn' @($script:state.forumChat)) }
        else { Send-Text $owner (Get-Label 'forumHelp') }
        return
    }
    if ($Message.chat.type -ne 'supergroup') {return}
    if ($text -match '^/forum(@\w+)?$') {Request-Forum $Message $owner $Matches[1];return}
    if ($group -ne $script:state.forumChat -or !$Message.is_topic_message) {return}
    if ([long]$Message.message_thread_id -le 1 -or $Message.from.is_bot) {return}
    $topicRoute=@{group=$group;topic=$Message.message_thread_id}
    $binding=Get-TopicBinding $group $topicRoute.topic
    $parent=$Message.reply_to_message.message_id
    $direct=(!$parent -or $parent -eq $topicRoute.topic)
    $media=($Message.voice -or $Message.document -or $Message.photo -or $Message.audio -or $Message.video)
    if ($direct -and !$media -and $text -and !$text.StartsWith('/')) {
        Assert-ForumRights
        if (!$binding) {Show-TopicModels $Message $text;return}
        if ($binding.thread -like '*/*') {return}
        $job=Get-ForumJobId $group $Message.message_id
        Send-TopicText $group (Submit-CodexPrompt $binding.thread $text $job)
        return
    }
    if ($direct -and $binding -and $binding.thread -notlike '*/*' -and $media -and !($Message.media_group_id -and $script:state.incoming[(Get-RouteKey $Message.media_group_id)])) {
        $Message=[pscustomobject]@{from=$Message.from;chat=$Message.chat;message_id=$Message.message_id;media_group_id=$Message.media_group_id
            document=$Message.document;photo=$Message.photo;video=$Message.video;audio=$Message.audio;voice=$Message.voice
            caption=$Message.caption;reply_to_message=@{message_id=$topicRoute.topic}}
        $script:state.codexReplies[(Get-RouteKey $topicRoute.topic)]=@{thread=$binding.thread;title='Codex';at=[DateTimeOffset]::UtcNow.ToUnixTimeSeconds()}
    }
    if ($Message.document -or $Message.video -or $Message.audio -or $Message.photo) {
        if (!$Message.reply_to_message -and !$Message.media_group_id) {return}
        $topicRoute=@{group=$group;topic=$Message.message_thread_id}
        Assert-ForumRights
        Receive-CodexFile $Message
        return
    }
    if ((!$text -and !$Message.voice) -or !$Message.reply_to_message) {return}
    $id = $Message.reply_to_message.message_id
    $topicRoute = @{group=$group;topic=$Message.message_thread_id}
    $ref = $script:state.codexReplies[(Get-RouteKey $id)]
    $thread = if ($ref.qid) {$ref.questionThread} else {$ref.thread}
    if (!$thread -or $script:state.forumTopics["$group/$thread"].topic -ne $topicRoute.topic) {return}
    Assert-ForumRights
    if ($Message.voice) { Start-VoiceReply $Message; return }
    if ($ref.qid) {Submit-QuestionAnswer $group $id @{qid=$ref.qid;answer=$text} $null}
    elseif ($text -match '^(?:/preview(?:@\w+)?|/?превью|preview)$') {Send-CodexGallery $ref $group -Slideshow}
    elseif (!$text.StartsWith('/')) {
        $job = Get-ForumJobId $group $Message.message_id
        Send-TopicText $group (Submit-CodexPrompt $thread $text $job)
    }
}

function Handle-ForumCallback($Callback) {
    $msg=$Callback.message
    $owner=[string]$script:config.codexChatId
    if (!$owner -or [string]$Callback.from.id -ne $owner) {return}
    if ($msg.chat.type -eq 'private' -and [string]$msg.chat.id -eq $owner -and $Callback.data -match '^forum:([0-9a-f]{32})$') {
        Confirm-Forum $Callback $owner $Matches[1]
    } elseif ($msg.chat.type -eq 'supergroup' -and $msg.is_topic_message -and [string]$msg.chat.id -eq $script:state.forumChat) {
        Assert-ForumRights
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
        if (!($Callback.data -match '^qa:([0-9a-f]{32}):(\d{1,2})$')) {return}
        $topicRoute=@{group=$script:state.forumChat;topic=$msg.message_thread_id}
        $ref=$script:state.codexReplies[(Get-RouteKey $msg.message_id)]
        if ($ref.qid -eq $Matches[1] -and $script:state.forumTopics["$($topicRoute.group)/$($ref.questionThread)"].topic -eq $topicRoute.topic) {
            Submit-QuestionAnswer $topicRoute.group $msg.message_id @{qid=$Matches[1];choice=[int]$Matches[2]} $Callback.id
        }
    }
}
