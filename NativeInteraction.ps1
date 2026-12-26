# App-server requests only. Telegram preferences from other cards never authorize actions.
function Get-NativeText([int]$Index) {
    $labels = @{
        ru='Вопрос Codex|Команда|Изменение файлов|Разрешить один раз|Отклонить|Выбери вариант или ответь текстом. Не присылай секреты.|Только в личке с ботом|Разовые подтверждения для новых заданий Codex|Ответ передан обработчику Codex|Подтверждай только после проверки текста. У тебя 5 минут.|Ответить в течение часа'
        en='Codex question|Command|File changes|Allow once|Decline|Choose an option or reply with text. Do not send secrets.|Private bot chat only|One-time approvals for new Codex tasks|Answer sent to the Codex worker|Check the text before approving. You have 5 minutes.|Reply within one hour'
        de='Codex-Frage|Befehl|Dateiänderungen|Einmal erlauben|Ablehnen|Wählen oder mit Text antworten. Keine Geheimnisse senden.|Nur im privaten Bot-Chat|Einmalige Freigaben für neue Codex-Aufgaben|Antwort an den Codex-Prozess gesendet|Vor dem Freigeben prüfen. Du hast 5 Minuten.|Innerhalb einer Stunde antworten'
        es='Pregunta de Codex|Comando|Cambios en archivos|Permitir una vez|Rechazar|Elige una opción o responde con texto. No envíes secretos.|Solo en el chat privado del bot|Permisos de un solo uso para nuevas tareas de Codex|Respuesta enviada al proceso de Codex|Revisa el texto antes de aprobar. Tienes 5 minutos.|Responde en una hora'
        fr='Question de Codex|Commande|Modifications de fichiers|Autoriser une fois|Refuser|Choisissez ou répondez par écrit. Pas de secrets.|Uniquement en privé avec le bot|Autorisations uniques pour les nouvelles tâches Codex|Réponse transmise au processus Codex|Vérifiez avant de confirmer. Vous avez 5 minutes.|Répondez sous une heure'
        pt='Pergunta do Codex|Comando|Alterações em arquivos|Permitir uma vez|Recusar|Escolha ou responda com texto. Não envie segredos.|Só no chat privado do bot|Permissões únicas para novas tarefas do Codex|Resposta enviada ao processo do Codex|Confira o texto antes de aprovar. Você tem 5 minutos.|Responda em até uma hora'
        uk='Запитання Codex|Команда|Зміни файлів|Дозволити один раз|Відхилити|Вибери варіант або дай відповідь текстом. Не надсилай секрети.|Лише в особистому чаті бота|Разові дозволи для нових завдань Codex|Відповідь передано процесу Codex|Перевір текст перед підтвердженням. У тебе 5 хвилин.|Дай відповідь протягом години'
    }
    $line=$labels[$script:uiLanguage]
    if (!$line) {$line=$labels.en}
    return $line.Split('|')[$Index]
}

function Send-NativeInteractions($Cards) {
    $owner=[string]$script:config.codexChatId
    if (!$owner -or !$script:config.allowResume -or !$Cards) {return}
    $seen=@{}
    foreach ($ref in $script:state.codexReplies.Values) {
        if ($ref.nativeId) {$seen[$ref.nativeId]=$true}
    }
    foreach ($card in $Cards) {
        $nonce=[string]$card.nonce
        if ($nonce -cnotmatch '^[0-9a-f]{32}$' -or $seen[$nonce] -or $card.thread -notmatch '^[0-9a-f-]{36}$') {continue}
        $topicRoute=$null
        $rows=@()
        $body=@{chat_id=$owner;disable_web_page_preview=$true;parse_mode='HTML'}
        $hint=[Net.WebUtility]::HtmlEncode([string]$card.text)
        if ($card.kind -eq 'question') {
            $group=$script:state.forumChat
            if ($group) {
                $topicRoute=$script:state.forumTopics["$group/$($card.thread)"]
                if ($topicRoute) {
                    if ($topicRoute.group -ne $group -or $topicRoute.thread -ne $card.thread -or $topicRoute.topic -lt 2) {continue}
                    Assert-ForumRights
                }
            }
            $body.text="<b>$(Get-NativeText 0)</b> · <code>$($card.thread.Substring(0,8))</code>`n`n$hint`n`n<i>$(Get-NativeText 5) $(Get-NativeText 10)</i>"
            $row=@()
            for ($i=0;$i -lt $card.options.Count;$i++) {
                $s=[Globalization.StringInfo]::new([string]$card.options[$i])
                $name=if ($s.LengthInTextElements -gt 30) {$s.SubstringByTextElements(0,29)+'…'} else {$s.String}
                $row+=@{text="$($i+1). $name";callback_data="native:$nonce/$i";style='primary'}
                if ($row.Count -eq 2 -or $i -eq $card.options.Count-1) {$rows+=,$row;$row=@()}
            }
        } elseif ($card.kind -in 'command','patch') {
            if ($card.owner -ne $owner -or !(Test-BotCommand 'approvals')) {continue}
            $title=if ($card.kind -eq 'command') {Get-NativeText 1} else {Get-NativeText 2}
            $body.text="<b>Codex · $title</b> · <code>$($card.thread.Substring(0,8))</code>`n<pre>$hint</pre>`n<i>$(Get-NativeText 9)</i>"
            $body.protect_content=$true
            $rows+=,@(@{text=(Get-NativeText 3);callback_data="native:$nonce/accept";style='success'},
                      @{text=(Get-NativeText 4);callback_data="native:$nonce/decline";style='danger'})
        } else {continue}
        if ($rows.Count) {$body.reply_markup=@{inline_keyboard=$rows}}
        $sent=Invoke-TopicApi 'sendMessage' $body
        if (!$sent.message_id) {continue}
        $script:state.codexReplies[(Get-RouteKey $sent.message_id)]=@{
            nativeId=$nonce;nativeKind=$card.kind;nativeThread=$card.thread;nativeOwner=$owner
            at=[DateTimeOffset]::UtcNow.ToUnixTimeSeconds();answered=$false
        }
        $seen[$nonce]=$true
        Save-State
    }
}

function Submit-NativeReply($Ref,$Msg,$Mid,$Choice,$Text) {
    $owner=[string]$script:config.codexChatId
    $private=($Msg.chat.type -eq 'private' -and [string]$Msg.chat.id -eq $owner)
    $ttl=if ($Ref.nativeKind -eq 'question') {3600} else {300}
    if (!$Ref.nativeId -or $Ref.answered -or !$script:config.allowResume -or $Ref.nativeOwner -ne $owner -or
        [DateTimeOffset]::UtcNow.ToUnixTimeSeconds() -gt $Ref.at+$ttl) {return Get-Label 'expired'}
    if (!$private) {
        if ($Ref.nativeKind -ne 'question' -or !$topicRoute -or $topicRoute.general -or
            (Get-TopicBinding $topicRoute.group $topicRoute.topic).thread -ne $Ref.nativeThread) {return Get-Label 'expired'}
        Assert-ForumRights
    }
    if ($Ref.nativeKind -ne 'question' -and (!$private -or !(Test-BotCommand 'approvals') -or
        $Choice -notin 'accept','decline')) {return Get-Label 'expired'}
    $req=@{op='native';action='answer';owner=$owner;private=$private;nonce=$Ref.nativeId;thread=$Ref.nativeThread;choice=$Choice}
    if ($Choice -eq 'text') {$req.text=$Text}
    $r=Invoke-CodexBridge $req
    if (!$r.ok) {return Get-Label 'expired'}
    $Ref.answered=$true
    Save-State
    try {
        Invoke-Api 'editMessageReplyMarkup' @{chat_id=$Msg.chat.id;message_id=$Mid;reply_markup=@{inline_keyboard=@()}}|Out-Null
    } catch {}
    return Get-NativeText 8
}

function Handle-NativeMessage($Message) {
    $owner=[string]$script:config.codexChatId
    if (!$owner -or $Message.sender_chat -or $Message.from.is_bot -or [string]$Message.from.id -ne $owner) {return $false}
    $text=([string]$Message.text).Trim()
    $parent=$Message.reply_to_message.message_id
    $settings=$text -match '^/approvals(?:@(\w+))?(?:\s+(\w+))?$'
    if ($settings) {$recipient=$Matches[1];$action=$Matches[2]}
    elseif (!$parent -or !$text -or $text.StartsWith('/')) {return $false}
    $topicRoute=$null
    if ($Message.chat.type -eq 'supergroup' -and [string]$Message.chat.id -eq $script:state.forumChat) {
        $topicRoute=Get-CommandRoute $Message
    } elseif ($Message.chat.type -ne 'private' -or [string]$Message.chat.id -ne $owner) {return $false}
    if ($settings) {
        if ($recipient -and $recipient -ne (Get-ForumBotName)) {return $true}
        if ($topicRoute) {
            Assert-ForumRights
            Send-TopicText $owner (Get-NativeText 6)
            return $true
        }
        if ($action -notin 'on','off') {$action='status'}
        if ($action -ne 'off' -and (!(Test-BotCommand 'approvals') -or !$script:config.allowResume)) {
            Send-Text $owner (Get-Label 'cmdOff')
            return $true
        }
        $r=Invoke-CodexBridge @{op='native';action=$action.ToLowerInvariant();owner=$owner;private=$true}
        if (!$r.ok) {Send-Text $owner (Get-Label 'unavailable');return $true}
        $mode=if ($r.enabled) {Get-Label 'navOn'} else {Get-Label 'navOff'}
        Send-Text $owner "$(Get-NativeText 7) · $mode`n/approvals on · /approvals off"
        return $true
    }
    $ref=$script:state.codexReplies[(Get-RouteKey $parent)]
    if (!$ref.nativeId) {return $false}
    $status=Submit-NativeReply $ref $Message $parent 'text' $text
    Send-TopicText $owner $status
    return $true
}

function Handle-NativeCallback($Callback) {
    if ($Callback.data -cnotmatch '^native:([a-f0-9]{32})/(\d{1,2}|accept|decline)$') {return $false}
    $nonce=$Matches[1];$choice=$Matches[2]
    $owner=[string]$script:config.codexChatId
    if (!$owner -or $Callback.from.is_bot -or [string]$Callback.from.id -ne $owner) {return $true}
    $msg=$Callback.message
    $topicRoute=$null
    if ($msg.chat.type -eq 'supergroup' -and [string]$msg.chat.id -eq $script:state.forumChat) {
        $topicRoute=Get-CommandRoute $msg
    } elseif ($msg.chat.type -ne 'private' -or [string]$msg.chat.id -ne $owner) {return $true}
    $ref=$script:state.codexReplies[(Get-RouteKey $msg.message_id)]
    $status=Get-Label 'expired'
    if ($ref.nativeId -ceq $nonce) {
        if ($choice -match '^\d+$') {$choice=[int]$choice}
        $status=Submit-NativeReply $ref $msg $msg.message_id $choice $null
    }
    try {Invoke-Api 'answerCallbackQuery' @{callback_query_id=$Callback.id;text=$status}|Out-Null} catch {}
    return $true
}
