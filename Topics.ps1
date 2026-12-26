# Names observed on creation or from owner edits survive a restart. No credentials or prompts.
$script:attachChoices=@{}
$script:topicNextEdit=0
$script:topicText=@{
    ru='Открой свободную тему в закрытой группе и отправь /attach.|Выбери чат Codex для этой темы|Открой тему чата и отправь /rename Новое имя|Названия тем и уведомления о задержках|Нет новых событий 10 минут. Проверь /active.|Вопрос ждёт ответа уже 10 минут.|Имя в Codex обновить не удалось. Повтори /rename.|Тема уже привязана или ожидает выбора модели.|Прикрепить|Включи /control_on в личке с ботом. В группе должны быть только ты и бот.'
    en='Open an unused topic in the private group and send /attach.|Choose a Codex chat for this topic|Open a linked topic and send /rename New name|Topic statuses and delay alerts|No new events for 10 minutes. Check /active.|A question has waited 10 minutes for an answer.|Could not rename in Codex. Retry /rename.|Topic already linked or awaiting model selection.|Attach|Send /control_on privately. Only you and the bot can be in the group.'
    es='Abre un tema libre en el grupo privado y envía /attach.|Elige un chat de Codex para este tema|Abre un tema vinculado y envía /rename Nuevo nombre|Estados y avisos de demora|Sin eventos desde hace 10 minutos. Revisa /active.|Una pregunta lleva 10 minutos sin respuesta.|Error al cambiar el nombre en Codex. Repite /rename.|Tema vinculado o pendiente de elegir modelo.|Vincular|Envía /control_on en privado. Solo tú y el bot podéis estar en el grupo.'
    de='Öffne ein freies Thema in der privaten Gruppe und sende /attach.|Codex-Chat für dieses Thema wählen|Öffne ein verknüpftes Thema und sende /rename Neuer Name|Themenstatus und Verzögerungen|Seit 10 Minuten keine Ereignisse. Prüfe /active.|Eine Frage wartet seit 10 Minuten auf Antwort.|Umbenennen in Codex fehlgeschlagen. Wiederhole /rename.|Thema bereits verknüpft oder Modellauswahl ausstehend.|Verknüpfen|Sende /control_on privat. Nur du und der Bot dürfen in der Gruppe sein.'
    fr='Ouvrez un sujet libre du groupe privé et envoyez /attach.|Choisissez une conversation Codex pour ce sujet|Ouvrez un sujet associé et envoyez /rename Nouveau nom|États et alertes de retard|Aucune activité depuis 10 minutes. Vérifiez /active.|Une question attend une réponse depuis 10 minutes.|Impossible de renommer dans Codex. Relancez /rename.|Sujet déjà associé ou en attente du choix du modèle.|Associer|Envoyez /control_on en privé. Seuls vous et le bot devez être dans le groupe.'
    pt='Abra um tópico livre no grupo privado e envie /attach.|Escolha uma conversa do Codex para este tópico|Abra um tópico vinculado e envie /rename Novo nome|Status dos tópicos e avisos de atraso|Sem eventos há 10 minutos. Confira /active.|Uma pergunta aguarda resposta há 10 minutos.|Não foi possível renomear no Codex. Repita /rename.|Tópico vinculado ou aguardando escolha do modelo.|Vincular|Envie /control_on em privado. Só você e o bot podem estar no grupo.'
    uk='Відкрий вільну тему в закритій групі й надішли /attach.|Обери чат Codex для цієї теми|Відкрий підключену тему й надішли /rename Нова назва|Статуси тем і сповіщення про затримки|Немає нових подій 10 хвилин. Перевір /active.|Запитання чекає на відповідь уже 10 хвилин.|Не вдалося перейменувати в Codex. Повтори /rename.|Тему вже підключено або очікується вибір моделі.|Прив''язати|Надішли /control_on в особистому чаті. У групі маєте бути лише ти та бот.'
}

function Get-TopicText([int]$Index) {
    $copy=$script:topicText[$script:uiLanguage]
    if (!$copy) {$copy=$script:topicText.en}
    return $copy.Split('|')[$Index]
}

function Get-TopicName([string]$Name,[int]$Limit=128) {
    $name=($Name -replace '[\x00-\x1f\x7f\u202a-\u202e\u2066-\u2069]',' ' -replace '\s+',' ').Trim()
    if ($name.Length -gt $Limit) {$name=($name.Substring(0,$Limit) -replace '[\uD800-\uDBFF]$','').TrimEnd()}
    return $name
}

function Set-TopicField($Route,$Name,$Value) {
    if ($Route -is [Collections.IDictionary]) {$Route[$Name]=$Value}
    else {$Route|Add-Member -NotePropertyName $Name -NotePropertyValue $Value -Force}
}

function Set-LinkedName($Route,$Title) {
    $title=Get-TopicName $Title
    if (!$title -or $Route.thread -notmatch '^[a-f0-9-]{36}$' -or !$script:config.allowResume) {return $false}
    try {$result=Invoke-CodexBridge @{op='rename_thread';thread=$Route.thread;title=$title}}
    catch {return $false}
    if (!$result.ok) {return $false}
    if ($result.title) {$title=Get-TopicName $result.title}
    Set-TopicField $Route baseName $title
    Set-TopicField $Route codexName $title
    # Codex's index may still contain the previous name until its next flush.
    Set-TopicField $Route waitName ([DateTimeOffset]::UtcNow.ToUnixTimeSeconds()+90)
    Save-State
    return $true
}

function Register-TopicMessage($Message,$Binding) {
    $key="topicName/$($topicRoute.group)/$($topicRoute.topic)"
    $service=$Message.forum_topic_created -or $Message.forum_topic_edited
    $title=if ($Message.forum_topic_edited) {$Message.forum_topic_edited.name}
        elseif ($Message.forum_topic_created) {$Message.forum_topic_created.name}
        elseif (!$Binding.baseName -and !$script:state.lowUsage[$key] -and
            $Message.reply_to_message.message_id -eq $topicRoute.topic -and
            (!$Message.reply_to_message.chat.id -or $Message.reply_to_message.chat.id -eq $topicRoute.group)) {
            $Message.reply_to_message.forum_topic_created.name
        }
    $title=Get-TopicName $title
    if (!$title) {return $service}
    if (!$Binding) {
        $script:state.lowUsage[$key]=@{title=$title;at=[DateTimeOffset]::UtcNow.ToUnixTimeSeconds()}
        Save-State
        return $service
    }
    if ($title -ceq $Binding.shownName) {return $service}
    if ($Binding.thread -notmatch '^[a-f0-9-]{36}$') {return $service}
    Set-TopicField $Binding shownName $title
    # A user may rename the subject without deleting the current live marker.
    if ($Binding.marker -and $title.StartsWith($Binding.marker)) {$title=$title.Substring($Binding.marker.Length).Trim()}
    if (!$title) {return $service}
    Set-TopicField $Binding baseName $title
    Set-TopicField $Binding marker ''
    Save-State
    if ($Message.forum_topic_edited -and (Test-BotCommand 'rename') -and (Get-ControlDestination) -eq $topicRoute.group) {
        if (!(Set-LinkedName $Binding $title)) {Send-TopicText $topicRoute.group (Get-TopicText 6)}
    }
    return $service
}

function Test-AttachFree($Route) {
    if (!$Route -or $Route.general -or [long]$Route.topic -le 1 -or $Route.group -ne $script:state.forumChat) {return $false}
    $key="$($Route.group)/$($Route.topic)"
    $picker=$script:modelPicks[$key]
    return (!$script:state.topicStarts[$key] -and (!$picker -or $picker.expires -lt [datetime]::UtcNow) -and
        !(Get-TopicBinding $Route.group $Route.topic))
}

function Show-AttachPage($Choice,$Nonce,[int]$Page) {
    $start=$Page*8
    if ($Page -lt 0 -or $start -ge $Choice.items.Count) {return}
    $rows=@()
    for ($i=$start;$i -lt [math]::Min($start+8,$Choice.items.Count);$i++) {
        $item=$Choice.items[$i]
        $label="$(Get-TopicName $item.title 48) · $($item.id.Substring(0,8))"
        $rows+=,@(@{text=$label;callback_data="attach:$Nonce/$i";style='primary'})
    }
    $nav=@()
    if ($Page -gt 0) {$nav+=@{text=(Get-Label 'back');callback_data="attach:$Nonce/p$($Page-1)"}}
    if ($start+8 -lt $Choice.items.Count) {$nav+=@{text=(Get-Label 'next');callback_data="attach:$Nonce/p$($Page+1)"}}
    $nav+=@{text=(Get-Label 'cancel');callback_data="attach:$Nonce/x"}
    $rows+=,$nav
    $body=@{text=(Get-TopicText 1);reply_markup=@{inline_keyboard=$rows}}
    if ($Choice.key) {
        $body.chat_id=$topicRoute.group
        $body.message_id=$Choice.mid
        Invoke-Api 'editMessageText' $body|Out-Null
    } else {
        $sent=Invoke-TopicApi 'sendMessage' $body
        if (!$sent.message_id) {throw 'No attach message'}
        $Choice.mid=$sent.message_id
        $Choice.key=Get-RouteKey $sent.message_id
        $script:attachChoices[$Nonce]=$Choice
    }
}

function Invoke-AttachChoice($Callback) {
    if ($Callback.data -notmatch '^attach:([a-f0-9]{32})/(x|p?\d{1,3})$') {return}
    $nonce=$Matches[1];$action=$Matches[2]
    $pick=$script:attachChoices[$nonce]
    $ack=@{callback_query_id=$Callback.id}
    $valid=($pick -and $pick.key -eq (Get-RouteKey $Callback.message.message_id) -and $pick.until -gt [datetime]::UtcNow -and
        (Test-BotCommand 'attach') -and (Test-AttachFree $topicRoute) -and (Get-ControlDestination) -eq $topicRoute.group)
    if (!$valid) {$ack.text=Get-Label 'expired'}
    try {Invoke-Api answerCallbackQuery $ack|Out-Null} catch {}
    if (!$valid) {return}
    if ($action -match '^p(\d+)$') {Show-AttachPage $pick $nonce ([int]$Matches[1]);return}
    $script:attachChoices.Remove($nonce)
    $text=Get-Label 'actionCancelled'
    if ($action -ne 'x') {
        $text=Get-Label 'expired'
        $item=$pick.items[[int]$action]
        $group=$topicRoute.group
        $topic=$topicRoute.topic
        if ($item -and !$script:state.forumTopics["$group/$($item.id)"]) {
            $found=(Invoke-CodexBridge @{op='attachable'}).threads | Where-Object {$_.id -eq $item.id}|Select-Object -First 1
            if ($found) {
                $title=Get-TopicName $found.title
                $label=[string]$script:state.lowUsage["topicName/$group/$topic"].title
                $script:state.forumTopics["$group/$($item.id)"]=@{group=$group;topic=$topic;thread=$item.id;turn='';progress=0;last=''
                    baseName=$title;shownName=$label;codexName=$title}
                $script:state.lowUsage.Remove("topicName/$group/$topic")
                Save-State
                $text="✅ $(Get-Label 'topicLinked') · $title"
            }
        }
    }
    Invoke-Api editMessageText @{chat_id=$topicRoute.group;message_id=$pick.mid;text=$text;reply_markup=@{inline_keyboard=@()}}|Out-Null
}

function Handle-TopicCommand($Message,$Binding) {
    $text=([string]$Message.text).Trim()
    if ($text -notmatch '(?is)^/(attach|rename|topicstatus)(?:@(\w+))?(?:\s+(.+))?$') {return $false}
    $name=$Matches[1];$suffix=$Matches[2];$value=([string]$Matches[3]).Trim()
    $owner=[string]$script:config.codexChatId
    if (!$owner -or $Message.sender_chat -or $Message.from.is_bot -or [string]$Message.from.id -ne $owner) {return $true}
    if ($suffix -and $suffix -ne (Get-ForumBotName)) {return $true}
    if ($topicRoute -and (Get-ControlDestination) -ne $topicRoute.group) {
        Send-TopicText $owner (Get-TopicText 9)
        return $true
    }
    if ($name -eq 'topicstatus') {
        if ($value -in 'on','off') {
            $script:state.topicStatusOff=$value -eq 'off'
            if ($value -eq 'on' -and $topicRoute -and !$topicRoute.general) {
                $route=Get-TopicBinding $topicRoute.group $topicRoute.topic
                if ($route -and !$route.baseName) {Set-TopicField $route adoptName $true}
            }
            Save-State
        }
        $status=if ($script:state.topicStatusOff) {Get-Label 'navOff'} else {Get-Label 'navOn'}
        Send-TopicText $owner "$(Get-TopicText 3) · $status`n/topicstatus on · /topicstatus off"
        return $true
    }
    if ($name -eq 'rename') {
        if (!$value -or $Binding.thread -notmatch '^[a-f0-9-]{36}$') {Send-TopicText $owner (Get-TopicText 2);return $true}
        if (!$script:config.allowResume) {Send-TopicText $owner (Get-Label 'resumeOff');return $true}
        $route=$script:state.forumTopics["$($script:state.forumChat)/$($Binding.thread)"]
        if (!$route) {$route=@{thread=$Binding.thread}}
        if (Set-LinkedName $route $value) {Send-TopicText $owner "✅ $($route.baseName)"}
        else {Send-TopicText $owner (Get-TopicText 6)}
        return $true
    }
    if (!$topicRoute -or $topicRoute.general) {Send-TopicText $owner (Get-TopicText 0);return $true}
    if (!(Test-AttachFree $topicRoute)) {Send-TopicText $owner (Get-TopicText 7);return $true}
    $threads=(Invoke-CodexBridge @{op='attachable'}).threads
    $items=@($threads | Where-Object {
        $_.id -match '^[a-f0-9-]{36}$' -and !$script:state.forumTopics["$($topicRoute.group)/$($_.id)"] -and
        (!$value -or $_.id.StartsWith($value,[StringComparison]::OrdinalIgnoreCase) -or
          ([string]$_.title).IndexOf($value,[StringComparison]::OrdinalIgnoreCase) -ge 0)
    } | Select-Object -First 100)
    if (!$items.Count) {Send-TopicText $owner (Get-Label 'noChat');return $true}
    $pick=@{items=$items;until=[datetime]::UtcNow.AddMinutes(5)}
    Show-AttachPage $pick ([guid]::NewGuid().ToString('N')) 0
    return $true
}

function Get-TopicMarker($Item,[bool]$Waiting,[bool]$Failure) {
    if ($script:state.topicStatusOff) {return ''}
    if ($Item -and $script:pausedTasks["$($Item.id)/$($Item.turn)"]) {return '⏸ '}
    if ($Failure) {return '🔴 '}
    if (!$Item) {return ''}
    if ($Waiting -and $Item.ended -eq 'done') {return '🟡 '}
    if ($Item.ended -eq 'done') {return '✅ '}
    if ($Item.ended) {return '⏹ '}
    if ($Waiting) {return '🟡 '}
    if (!$Item.live.fresh) {return '⏳ '}
    # Telegram posts a service message on each title edit. Progress belongs on the card.
    return '🟢 '
}

function Send-TopicDelay($Item,$Route,$Question,$Now) {
    if ($script:state.topicStatusOff -or !$Item -or $Item.ended -or
        $script:pausedTasks["$($Item.id)/$($Item.turn)"]) {return}
    $since=if ($Question) {$Question.at} else {$Item.at}
    if (!$since -or $Now-$since -lt 600 -or $Now-$since -gt 86400 -or $Question.nativeId) {return}
    $key="delay/$($Item.id)"
    $kind=if ($Question) {$Question.qid} else {'idle'}
    $old=$script:state.lowUsage[$key]
    if ($old.turn -eq $Item.turn -and $old.kind -eq $kind) {return}
    $topicRoute=$Route
    if ($topicRoute) {Assert-ForumRights}
    $detail=if ($Question) {Get-TopicText 5} else {Get-TopicText 4}
    $title=if ($Route.baseName) {$Route.baseName} else {Get-TopicName $Item.title}
    Send-TopicText $script:config.codexChatId "⏳ $title`n$detail"
    $script:state.lowUsage[$key]=@{at=$Now;turn=$Item.turn;kind=$kind}
    Save-State
}

function Update-TopicName($Route,$Marker,$Now) {
    if (!$Route.baseName -or $Now -lt $script:topicNextEdit -or $Now -lt $Route.retryName) {return}
    $desired=$Marker+(Get-TopicName $Route.baseName (128-$Marker.Length))
    if ($desired -ceq $Route.shownName) {return}
    Assert-ForumRights
    # Limit title edits across all topics.
    $script:topicNextEdit=$Now+5
    try {
        Invoke-Api editForumTopic @{chat_id=$Route.group;message_thread_id=$Route.topic;name=$desired}|Out-Null
    } catch {
        if ($_.Exception.Message -notmatch 'TOPIC_NOT_MODIFIED|topic is not modified') {
            $seconds=60
            if ($_.Exception.Message -match 'retry after (\d{1,6})') {
                $seconds=[Math]::Max(5,[int]$Matches[1]+1)
                $script:topicNextEdit=$Now+$seconds
            }
            Set-TopicField $Route retryName ($Now+$seconds)
            Save-State
            Write-Log 'Deferred Telegram topic rename.'
            return
        }
    }
    Set-TopicField $Route shownName $desired
    Set-TopicField $Route marker $Marker
    Set-TopicField $Route nameAt $Now
    Save-State
}

function Sync-TopicLifecycle($Result) {
    $now=[DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
    $group=[string]$script:state.forumChat
    foreach ($nonce in @($script:attachChoices.Keys)) {
        if ($script:attachChoices[$nonce].until -le [datetime]::UtcNow) {$script:attachChoices.Remove($nonce)}
    }
    foreach ($key in @($script:state.lowUsage.Keys)) {
        if ($key -match '^(delay|topicName)/' -and $script:state.lowUsage[$key].at -lt $now-2592000) {
            $script:state.lowUsage.Remove($key)
        }
    }
    if (!$group -and !$script:state.liveSince) {return}
    $active=@{};$failed=@{};$pending=@{}
    $baseline=if ($group) {$script:state.forumSince} else {$script:state.liveSince}
    foreach ($item in $Result.activity) {
        if ($item.id -match '^[a-f0-9-]{36}$' -and $item.at -ge $baseline) {
            $active[$item.id]=$item
        }
    }
    foreach ($event in $Result.events) {
        if ($event.failed -and $event.id -and $event.at -ge $script:state.forumSince) {$failed[$event.id]=$event.at}
    }
    foreach ($ref in $script:state.codexReplies.Values) {
        if ($ref.nativeId -and !$ref.answered -and $ref.nativeKind -eq 'question' -and
            $active[$ref.nativeThread] -and $ref.at -ge $active[$ref.nativeThread].started -and $now-$ref.at -lt 3600) {
            $pending[$ref.nativeThread]=$ref
        }
        if ($ref.qid -and !$ref.answered -and $now-$ref.at -lt 3600 -and
            ($null -eq $Result.openQuestions -or $ref.qid -in $Result.openQuestions) -and
            ($active[$ref.questionThread] -or $ref.questionTurn) -and
            (!$active[$ref.questionThread] -or ($ref.at -ge $active[$ref.questionThread].started -and
                (!$ref.questionTurn -or $ref.questionTurn -eq $active[$ref.questionThread].turn)))) {
            $pending[$ref.questionThread]=$ref
        }
    }
    foreach ($thread in $active.Keys) {
        $route=$null
        if ($group) {
            $route=$script:state.forumTopics["$group/$thread"]
            if (!$route) {continue}
        }
        try {Send-TopicDelay $active[$thread] $route $pending[$thread] $now} catch {Write-Log 'Could not deliver topic delay alert.'}
    }
    if (!$group) {return}
    foreach ($route in @($script:state.forumTopics.Values)) {
        $thread=[string]$route.thread
        if ($route.group -ne $group -or $thread -notmatch '^[a-f0-9-]{36}$' -or [long]$route.topic -le 1) {continue}
        $item=$active[$thread]
        $source=Get-TopicName $Result.threadNames.$thread
        # Older installations did not save Telegram titles. On new work only,
        # adopt a known Codex name in the owner's private control group.
        $adopt=(!$route.baseName -and $source -and $source -notmatch '^[0-9]{10,}$' -and
            !$script:state.topicStatusOff -and $script:state.topicStatusSince -and
            $item.started -ge $script:state.topicStatusSince -and ($item.live.fresh -or $item.ended) -and
            (Get-ControlDestination) -eq $group)
        if (($route.adoptName -or $adopt) -and !$route.baseName) {
            if (!$source -and $item) {$source=Get-TopicName $item.title}
            if ($source) {
                Set-TopicField $route baseName $source
                Set-TopicField $route codexName $source
                Set-TopicField $route adoptName $false
                Save-State
            }
        }
        if (!$route.baseName) {continue}
        if ($source -and $route.codexName -cne $source -and [long]$route.waitName -le $now) {
            # For an old mapping, record the initial Codex name but keep the owner's Telegram name.
            if ($route.codexName) {Set-TopicField $route baseName $source}
            Set-TopicField $route codexName $source
            Save-State
        } elseif ($route.waitName -and $source -ceq $route.codexName) {
            Set-TopicField $route waitName 0
            Save-State
        }
        $failure=($failed.ContainsKey($thread) -and $failed[$thread] -ge $item.at)
        $marker=if (!$item -and !$failure -and !$script:state.topicStatusOff) {
                if ($route.marker -eq '🟡 ' -and !$pending[$thread]) {'✅ '}
                elseif ($route.marker -match '^🟢 [0-9]+% $') {'🟢 '}
                else {[string]$route.marker}
            }
            else {Get-TopicMarker $item ([bool]$pending[$thread]) $failure}
        Update-TopicName $route $marker $now
    }
}
