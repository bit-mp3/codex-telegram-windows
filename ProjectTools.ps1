# Project menus contain short-lived indexes only. No path comes from Telegram.
$script:projectMenus=@{}
$script:agentPrompts=@{}

function Get-ProjectWord($Name) {
    $labels=@{
        select='Выбери проект|Select a project|Elige un proyecto|Projekt wählen|Choisir un projet|Escolha um projeto|Вибери проєкт'
        browse='Только просмотр. Для задания выбери папку в новой теме.|View only. Pick a folder in a new topic to start work.|Solo lectura. Elige la carpeta en un tema nuevo.|Nur Ansicht. Für Aufgaben Ordner in neuem Thema wählen.|Lecture seule. Choisis un dossier dans un nouveau sujet.|Só leitura. Para trabalhar, escolha a pasta em um novo tópico.|Лише перегляд. Для роботи вибери папку в новій темі.'
        launch='Разрешить новой задаче Codex изменять файлы этой папки?|Allow a new Codex task to edit files in this folder?|¿Permitir cambios de Codex en esta carpeta?|Darf die neue Codex-Aufgabe Dateien in diesem Ordner ändern?|Autoriser Codex à modifier ce dossier pour la nouvelle tâche ?|Permitir que a nova tarefa do Codex altere esta pasta?|Дозволити новому завданню Codex змінювати файли цієї папки?'
        privacy='Откроются исходники. Проверка секретов не идеальна.|Source access. Secret detection is imperfect.|Acceso al código. La detección de secretos puede fallar.|Quelltextzugriff. Geheimnisse können unerkannt bleiben.|Accès au code. Des secrets peuvent passer inaperçus.|Acesso ao código. Segredos podem passar despercebidos.|Доступ до коду. Виявлення секретів може помилятися.'
        clear='Сбросить выбор|Clear selection|Borrar selección|Auswahl löschen|Effacer le choix|Limpar seleção|Скинути вибір'
        confirm='Подтвердить|Confirm|Confirmar|Bestätigen|Confirmer|Confirmar|Підтвердити'
        choose='Выбрано|Selected|Selección|Auswahl|Sélection|Selecionado|Вибрано'
        nextTask='Напиши задание в тему.|Send the task in this topic.|Envía la tarea al tema.|Aufgabe im Thema senden.|Envoie la tâche dans ce sujet.|Envie a tarefa neste tópico.|Надішли завдання в тему.'
        missing='Сначала выбери папку|Pick a folder first|Elige la carpeta primero|Zuerst Ordner wählen|Choisis un dossier|Escolha uma pasta|Спочатку вибери папку'
        unavailable='Недоступно. Проверь папку, тип файла и доступ.|Unavailable. Check folder, file type and access.|No disponible. Comprueba carpeta, tipo de archivo y acceso.|Nicht verfügbar. Ordner, Dateityp und Zugriff prüfen.|Indisponible. Vérifie le dossier, le format et les droits.|Indisponível. Verifique a pasta, o formato e as permissões.|Недоступно. Перевір папку, формат і доступ.'
        allowed='Только в личке или в закрытой группе владельца с ботом.|Use the private chat or an owner-only control group.|Solo en privado o en el grupo del propietario.|Nur im Privatchat oder in der privaten Steuergruppe.|En privé ou dans le groupe privé du propriétaire.|Apenas no privado ou no grupo do proprietário.|Лише в особистому чаті чи закритій групі власника з ботом.'
        left='Осталось|Remaining|Disponible|Verbleibend|Restant|Restante|Залишилось'
        reset='Сброс|Reset|Reinicio|Zurücksetzung|Réinitialisation|Renovação|Скидання'
        scan='Журнал|Log|Registro|Protokoll|Journal|Registro|Журнал'
        context='Контекст|Context|Contexto|Kontext|Contexte|Contexto|Контекст'
        agent='Доступные CLI. Вход в аккаунт не проверялся.|Available CLIs. Sign-in not checked.|CLI disponibles. Sesión no verificada.|Verfügbare CLIs. Anmeldung ungeprüft.|CLI disponibles. Connexion non vérifiée.|CLIs disponíveis. Login não verificado.|Доступні CLI. Вхід не перевірено.'
        newAgent='Новая тема без истории|New topic without history|Tema nuevo sin historial|Neues Thema ohne Verlauf|Nouveau sujet sans historique|Novo tópico sem histórico|Нова тема без історії'
        reply='Ответь на это сообщение текстом задания в течение 5 минут.|Reply to this message with a text task within 5 minutes.|Responde con la tarea en 5 minutos.|In 5 Minuten auf diese Nachricht mit der Aufgabe antworten.|Réponds avec la tâche sous 5 min.|Responda com a tarefa em até 5 minutos.|Відповідай текстом завдання протягом 5 хвилин.'
        same='Изменений нет|No changes|Sin cambios|Keine Änderungen|Aucune modification|Sem alterações|Змін немає'
        folder='Папка|Folder|Carpeta|Ordner|Dossier|Pasta|Папка'
    }
    $i=@{ru=0;en=1;es=2;de=3;fr=4;pt=5;uk=6}[$script:uiLanguage]
    if ($null -eq $i) {$i=1}
    return ($labels[$Name] -split '\|')[$i]
}

function Test-ProjectScope($Msg,$Sender) {
    $owner=[string]$script:config.codexChatId
    if (!$owner -or $Sender.is_bot -or [string]$Sender.id -ne $owner -or $Msg.sender_chat) {return $false}
    if (!$topicRoute) {return ($Msg.chat.type -eq 'private' -and [string]$Msg.chat.id -eq $owner)}
    return ($Msg.chat.type -eq 'supergroup' -and [string]$Msg.chat.id -eq $topicRoute.group -and
        (Get-ControlDestination) -eq $topicRoute.group)
}

function Format-ProjectTime($Unix) {
    if (!$Unix) {return '?'}
    return [DateTimeOffset]::FromUnixTimeSeconds([long]$Unix).ToLocalTime().ToString('dd.MM HH:mm')
}

function Format-ProjectUsage($Report) {
    $rows=@("📊 Codex · $(Get-ProjectWord 'left')")
    foreach ($row in @($Report.limits)+@($Report.contexts)) {
        if (!$row) {continue}
        $amount=[Math]::Max(0,[Math]::Min(10,[int][Math]::Round($row.left/10)))
        $bar='▰'*$amount+'▱'*(10-$amount)
        if ($row.minutes) {
            $name=if ($row.minutes%1440 -eq 0) {"$($row.minutes/1440)d"} elseif ($row.minutes%60 -eq 0) {"$($row.minutes/60)h"} else {"$($row.minutes)m"}
            $rows+="`n$name · $bar $($row.left)%"
        } else {$rows+="`n$(Get-ProjectWord 'context') · $($row.title)`n$bar $($row.left)%"}
        $stamp="$(Get-ProjectWord 'scan') $(Format-ProjectTime $row.at)"
        if ($row.reset) {$stamp+=" · $(Get-ProjectWord 'reset') $(Format-ProjectTime $row.reset)"}
        $rows+=$stamp
    }
    if ($rows.Count -eq 1) {$rows+=Get-Label 'empty'}
    return $rows -join "`n"
}

function Format-ProjectChecks($Report,$Mode) {
    $lines=@()
    if ($Mode -eq 'doctor') {
        $lines+="🩺 Telegram ✓ · Python $($Report.python) · PowerShell $($PSVersionTable.PSVersion)"
        $lines+="$(Get-ProjectWord 'scan') · $(Format-ProjectTime $Report.scan)"
        $lines+="PostToolUse · $($Report.hook) · /hooks"
        foreach ($check in 'logs','git') {
            $mark=if ($Report.$check) {'✅'} else {'⚪'}
            $lines+="$mark $check"
        }
    }
    $lines+=Get-ProjectWord 'agent'
    foreach ($agent in 'codex','claude','gemini') {
        $mark=if ($Report.agents.$agent) {'✅'} else {'⚪'}
        $lines+="$mark $agent"
    }
    return $lines -join "`n"
}

function Send-ProjectPage($Text,$Options,$Command,$Thread,$Mid) {
    $owner=$script:config.codexChatId
    $nonce=[guid]::NewGuid().ToString('N')
    $rows=@()
    for ($i=0; $i -lt $Options.Count; $i++) {
        $rows+=,@(@{text=$Options[$i].label;callback_data="pt:$nonce/$i"})
    }
    $body=@{chat_id=$owner;text=$Text;disable_web_page_preview=$true}
    if ($rows.Count -or $Mid) {$body.reply_markup=@{inline_keyboard=$rows}}
    if ($Mid) {
        if ($topicRoute) {$body.chat_id=$topicRoute.group}
        $body.message_id=$Mid
        Invoke-Api 'editMessageText' $body|Out-Null
    } else {
        $sent=Invoke-TopicApi 'sendMessage' $body
        $Mid=$sent.message_id
    }
    foreach ($key in @($script:projectMenus.Keys)) {
        if ($script:projectMenus[$key].until -lt [datetime]::UtcNow) {$script:projectMenus.Remove($key)}
    }
    if ($rows.Count -and $Mid) {
        $script:projectMenus[$nonce]=@{options=$Options;command=$Command;key=(Get-RouteKey $Mid)
            thread=[string]$Thread;until=[datetime]::UtcNow.AddMinutes(5)}
    }
}

function Show-ProjectPage($Command,$Thread,$Choice,$Mid=0) {
    $owner=$script:config.codexChatId
    $mode=$Choice.mode
    $launch=($topicRoute -and !$topicRoute.general -and !$Thread -and $script:config.allowResume)
    $req=@{op='project_tools';group=[string]$owner;topic=0;action=$mode;page=[int]$Choice.page
        path=[string]$Choice.path;id=[string]$Choice.id;thread=[string]$Thread;launch=$launch}
    if ($topicRoute) {$req.group=[string]$topicRoute.group;$req.topic=[long]$topicRoute.topic}
    $opts=@()
    $text=''
    if ($mode -eq 'ask') {
        $text="📂 $($Choice.name)`n$(Get-ProjectWord 'privacy')"
        if ($launch) {$text+="`n$(Get-ProjectWord 'launch')"} else {$text+="`n$(Get-ProjectWord 'browse')"}
        $opts+=@{label=(Get-ProjectWord 'confirm');mode='select';id=$Choice.id}
        $opts+=@{label=(Get-Label 'cancel');mode='list'}
    } elseif ($mode -eq 'agent') {
        $agent=$Choice.id
        if (!(Test-BotCommand $agent)) {throw 'Command disabled'}
        if ($agent -eq 'codex' -and !$topicRoute) {
            Send-ProjectPage 'Codex · /codex' @() $Command $Thread $Mid
            [void](Handle-CodexMessage @{chat=@{id=$owner;type='private'};from=@{id=$owner}} '/codex')
            return
        }
        if (!$script:config.allowResume) {throw 'No new session'}
        $text="🤖 $agent`n$(Get-ProjectWord 'reply')"
        if ($topicRoute -and !$launch) {
            $group=$topicRoute.group
            $title="$agent · $(Get-Date -Format 'dd.MM HH:mm')"
            $created=Invoke-Api createForumTopic @{chat_id=$group;name=$title}
            if ([long]$created.message_thread_id -le 1) {throw 'New topic unavailable'}
            Send-ProjectPage "✅ $title" @() $Command $Thread $Mid
            $topicRoute=@{group=$group;topic=[long]$created.message_thread_id}
            $sent=Invoke-TopicApi sendMessage @{chat_id=$group;text=$text}
            $Mid=$sent.message_id
            if (!$Mid) {throw 'No agent prompt'}
        } else {
            Send-ProjectPage $text @() $Command $Thread $Mid
        }
        foreach ($key in @($script:agentPrompts.Keys)) {
            if ($script:agentPrompts[$key].until -lt [datetime]::UtcNow) {$script:agentPrompts.Remove($key)}
        }
        $script:agentPrompts[(Get-RouteKey $Mid)]=@{agent=$agent;until=[datetime]::UtcNow.AddMinutes(5)}
        return
    } else {
        $r=Invoke-CodexBridge $req
        if (!$r -or $r.unavailable) {throw 'Project unavailable'}
        if ($r.missing) {
            $text="$(Get-ProjectWord 'missing') · /projects"
            if (Test-BotCommand 'projects') {$opts+=@{label='/projects';mode='list'}}
        } elseif ($mode -eq 'usage') {
            $text=Format-ProjectUsage $r
        } elseif ($mode -in 'doctor','agents') {
            $text=Format-ProjectChecks $r $mode
            if ($mode -eq 'agents') {
                if ($script:config.allowResume) {
                    $prefix=if ($topicRoute -and !$launch) {"➕ $(Get-ProjectWord 'newAgent') · "} else {''}
                    foreach ($agent in 'codex','claude','gemini') {
                        if ($r.agents.$agent -and (Test-BotCommand $agent)) {$opts+=@{label="$prefix$agent";mode='agent';id=$agent}}
                    }
                }
            }
        } elseif ($mode -eq 'list') {
            $text="📂 $(Get-ProjectWord 'select')"
            if (!$launch) {$text+="`n$(Get-ProjectWord 'browse')"}
            foreach ($item in $r.items) {
                $opts+=@{label=$item.name;mode='ask';id=$item.id;name=$item.name}
            }
            if (!$r.items) {$text+="`n$(Get-Label 'empty')"}
            $opts+=@{label=(Get-ProjectWord 'clear');mode='clear'}
        } elseif ($mode -eq 'select') {
            if (!$r.ok) {throw 'Selection failed'}
            $text="✅ $(Get-ProjectWord 'choose') · $($r.name)"
            if ($r.launch) {$text+="`n$(Get-ProjectWord 'nextTask')"}
            if ($script:config.allowFiles -and (Test-BotCommand 'tree')) {$opts+=@{label='/tree';mode='tree';id=$Choice.id}}
        } elseif ($mode -eq 'clear') {
            $text="✅ $(Get-ProjectWord 'clear')"
        } elseif ($mode -eq 'tree') {
            $pathName=[string]$Choice.path
            if ($pathName.Length -gt 300) {$pathName='…/'+($pathName -split '/')[-1]}
            $text="📁 $($r.name)/$pathName · /$Command"
            foreach ($item in $r.items) {
                $target=if ($item.directory) {'tree'} elseif ($Command -eq 'diff') {'diff'} else {'read'}
                if (!(Test-BotCommand $target)) {continue}
                $icon=if ($item.directory) {'📁'} else {'📄'}
                $opts+=@{label="$icon $($item.name)";mode=$target;path=$item.path;id=$r.id}
            }
            if (!$opts.Count) {$text+="`n$(Get-Label 'empty')"}
        } elseif ($mode -in 'read','diff') {
            $snippet=$r.text
            if (!$snippet) {$snippet=if ($mode -eq 'diff') {Get-ProjectWord 'same'} else {Get-Label 'empty'}}
            $fileName=([string]$Choice.path -split '/')[-1]
            $text="📄 $fileName · $($r.page+1)/$($r.pages)`n`n$snippet"
        }
        if ($r.pages -gt 1) {
            foreach ($change in -1,1) {
                $page=[int]$r.page+$change
                if ($page -lt 0 -or $page -ge $r.pages) {continue}
                $word=if ($change -eq -1) {'back'} else {'next'}
                $opts+=@{label=(Get-Label $word);mode=$mode;path=$Choice.path;id=$r.id;page=$page}
            }
        }
        if ($Choice.path -and $mode -in 'tree','read','diff') {
            $parent=([string]$Choice.path) -replace '(^|/)[^/]*$',''
            $opts+=@{label="↑ $(Get-ProjectWord 'folder')";mode='tree';path=$parent;id=$r.id}
        }
    }
    Send-ProjectPage $text $opts $Command $Thread $Mid
}

function Invoke-SelectedAgent($Message,$Binding) {
    $parent=$Message.reply_to_message.message_id
    if (!$parent -or !$Message.text -or ([string]$Message.text).TrimStart().StartsWith('/')) {return $false}
    $key=Get-RouteKey $parent
    $pending=$script:agentPrompts[$key]
    if (!$pending) {return $false}
    if (!(Test-ProjectScope $Message $Message.from)) {return $true}
    $agent=$pending.agent
    $script:agentPrompts.Remove($key)
    if ($pending.until -lt [datetime]::UtcNow -or $Binding.thread -or !$script:config.allowResume -or
        !(Test-BotCommand 'agents') -or !(Test-BotCommand $agent)) {
        Send-TopicText $script:config.codexChatId (Get-Label 'expired')
        return $true
    }
    if ($agent -eq 'codex' -and $topicRoute -and !$topicRoute.general) {
        Show-TopicModels $Message $Message.text
    } elseif ($agent -in 'claude','gemini') {
        # Never pass the parent text or a linked session to the selected CLI.
        $copy=@{chat=$Message.chat;from=$Message.from;message_id=$Message.message_id
            message_thread_id=$Message.message_thread_id;is_topic_message=$Message.is_topic_message
            text="/$agent new $($Message.text)"}
        [void](Handle-ProviderMessage $copy $null)
    }
    return $true
}

function Handle-ProjectCommand($Message,$Binding) {
    $inputText=([string]$Message.text).Trim()
    if ($inputText -notmatch '^/(projects|project|usage|doctor|tree|read|diff|agents)(?:@(\w+))?(?:\s|$)') {
        if (!$topicRoute) {return (Invoke-SelectedAgent $Message $Binding)}
        return $false
    }
    $command=$Matches[1].ToLowerInvariant()
    $recipient=$Matches[2]
    $owner=$script:config.codexChatId
    if (!$owner -or [string]$Message.from.id -ne [string]$owner -or $Message.from.is_bot -or $Message.sender_chat) {return $true}
    if ($recipient -and $recipient -ne (Get-ForumBotName)) {return $true}
    if (!(Test-ProjectScope $Message $Message.from)) {
        if ($topicRoute -and $topicRoute.group -eq $script:state.forumChat) {Send-TopicText $owner (Get-ProjectWord 'allowed')}
        return $true
    }
    if (!$script:config.allowFiles -and $command -in 'tree','read','diff') {
        Send-TopicText $owner (Get-Label 'unavailable')
        return $true
    }
    $mode=switch ($command) {
        {$_ -in 'projects','project'} {'list'}
        {$_ -in 'tree','read','diff'} {'tree'}
        default {$command}
    }
    try {Show-ProjectPage $command $Binding.thread @{mode=$mode}}
    catch {
        if ($command -eq 'doctor') {Send-TopicText $owner "Telegram ✅ · Python ⚠️ · $(Get-Label 'unavailable')"}
        else {Send-TopicText $owner (Get-ProjectWord 'unavailable')}
    }
    return $true
}

function Handle-ProjectCallback($Callback,$Binding) {
    if ($Callback.data -notmatch '^pt:([a-f0-9]{32})/(\d{1,2})$') {return $false}
    $nonce=$Matches[1];$index=[int]$Matches[2]
    $msg=$Callback.message
    $pick=$script:projectMenus[$nonce]
    $ack=@{callback_query_id=$Callback.id}
    $invalid=(!$pick -or $index -ge $pick.options.Count -or $pick.until -lt [datetime]::UtcNow -or
        $pick.key -ne (Get-RouteKey $msg.message_id) -or !(Test-ProjectScope $msg $Callback.from) -or
        !(Test-BotCommand $pick.command) -or ($topicRoute -and $pick.thread -ne [string]$Binding.thread))
    if (!$invalid) {
        $choice=$pick.options[$index]
        if ($choice.mode -in 'read','diff','tree') {
            $invalid=!$script:config.allowFiles -or !(Test-BotCommand $choice.mode)
        }
        if ($choice.mode -in 'ask','list','select','clear' -and $pick.command -notin 'projects','project') {
            $invalid=!(Test-BotCommand 'projects')
        }
    }
    if ($invalid) {$ack.text=Get-Label 'expired'}
    try {Invoke-Api 'answerCallbackQuery' $ack |Out-Null} catch {}
    if ($invalid) {return $true}
    $script:projectMenus.Remove($nonce)
    try {Show-ProjectPage $pick.command $pick.thread $choice $msg.message_id}
    catch {Send-TopicText $script:config.codexChatId (Get-ProjectWord 'unavailable')}
    return $true
}
