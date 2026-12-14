function Get-ProviderText($Status) {
    $labels = @{
        accepted='Задание принято|Task accepted|Tarea aceptada|Auftrag angenommen|Tâche acceptée|Tarefa aceita|Завдання прийнято'
        busy='Уже выполняется|Already running|En curso|Läuft bereits|Déjà en cours|Já em andamento|Уже виконується'
        idle='Нет активной задачи|Idle|Sin tarea activa|Keine aktive Aufgabe|Aucune tâche active|Sem tarefa ativa|Немає активних завдань'
        running='В работе|Running|En curso|Aktiv|En cours|Em execução|У роботі'
        stopping='Запрошена остановка|Stop requested|Parada solicitada|Stopp angefordert|Arrêt demandé|Parada solicitada|Надіслано запит на зупинку'
        missing='Установи CLI и войди на ПК|Install the CLI and sign in on the PC|Instala la CLI e inicia sesión en el PC|CLI installieren und am PC anmelden|Installe la CLI et connecte-toi sur le PC|Instale a CLI e entre na conta no PC|Установи CLI та увійди на ПК'
        hook='Для нового чата используй новую тему|Start a chat in a new topic|Inicia un chat en un tema nuevo|Chat in neuem Thema starten|Démarre une conversation dans un nouveau sujet|Inicie em um novo tópico|Створи чат у новій темі'
        duplicate='Уже принято|Already accepted|Ya aceptada|Bereits angenommen|Déjà reçue|Já aceita|Уже прийнято'
        failed='Проверь CLI и вход в аккаунт|Check CLI installation and sign-in|Comprueba la CLI y la cuenta|CLI und Anmeldung prüfen|Vérifie la CLI et la connexion|Verifique a CLI e a conta|Перевір CLI та вхід в обліковий запис'
        invalid='Укажи задание текстом|Send a text prompt|Envía una tarea escrita|Aufgabe als Text senden|Envoie la demande par écrit|Envie a tarefa por escrito|Надішли завдання текстом'
    }
    if (!$labels[$Status]) {$Status='failed'}
    $index=@{ru=0;en=1;es=2;de=3;fr=4;pt=5;uk=6}[$script:uiLanguage]
    if ($null -eq $index) {$index=1}
    return ($labels[$Status] -split '\|')[$index]
}

function Handle-ProviderMessage($Message,$Binding) {
    $owner=[string]$script:config.codexChatId
    $group=[string]$Message.chat.id
    $text=([string]$Message.text).Trim()
    if (!$owner -or !$text -or [string]$Message.from.id -ne $owner -or $Message.sender_chat -or $Message.from.is_bot) {return $false}
    if ($Message.chat.type -eq 'private' -and $group -eq $owner) {
        $topicRoute=$null
        $Binding=$script:state.codexReplies[[string]$Message.reply_to_message.message_id]
    } elseif ($Message.chat.type -eq 'supergroup' -and $group -eq $script:state.forumChat -and $Message.is_topic_message -and [long]$Message.message_thread_id -gt 1) {
        $topicRoute=Get-CommandRoute $Message
        $Binding=Get-TopicBinding $group $topicRoute.topic
    } else {return $false}
    $thread=[string]$Binding.thread
    $action='send'
    $prompt=$text
    $source=''
    if ($text -match '(?is)^/(claude|gemini)(?:@(\w+))?(?:\s+(.+))?$') {
        $source=$Matches[1].ToLowerInvariant()
        $recipient=$Matches[2]
        $prompt=[string]$Matches[3]
        if ($recipient -and $recipient -ne (Get-ForumBotName)) {return $true}
        if ($prompt -in 'status','stop') {$action=$prompt.ToLowerInvariant()}
        elseif ($prompt -match '(?is)^new\s+(.+)$') {
            $prompt=$Matches[1]
            if (!$topicRoute) {$thread=''}
            elseif ($thread) {$thread='unavailable'}
        }
    } elseif ($thread -match '^(claude|gemini)/') {
        $source=$Matches[1]
        if ($text -match '^/(stop|status)(?:@(\w+))?$') {
            $action=$Matches[1].ToLowerInvariant()
            $recipient=$Matches[2]
            if ($recipient -and $recipient -ne (Get-ForumBotName)) {return $true}
        } elseif ($text.StartsWith('/')) {return $false}
    } else {return $false}
    if ($topicRoute) {Assert-ForumRights}
    if (!$script:config.allowResume) {Send-TopicText $owner (Get-Label 'resumeOff');return $true}
    if ($thread -and $thread -notmatch "^$source/[0-9a-f]{32}$") {
        Send-TopicText $owner (Get-ProviderText 'hook')
        return $true
    }
    if (!$prompt -or ($topicRoute -and !$thread -and $action -ne 'send')) {
        Send-TopicText $owner ("$source · $(Get-ProviderText 'invalid')`n/$source status · /$source stop")
        return $true
    }
    $messageId=if ($topicRoute) {Get-ForumJobId $group $Message.message_id} else {[string]$Message.message_id}
    try {
        $result=Invoke-CodexBridge @{op='provider';action=$action;source=$source;thread=$thread;message=$messageId;prompt=$prompt}
        if ($result.status -eq 'accepted' -and $topicRoute -and !$thread -and $result.thread -match "^$source/[0-9a-f]{32}$") {
            $script:state.forumTopics["$group/$($result.thread)"]=@{group=$group;topic=$topicRoute.topic;thread=$result.thread;turn='';progress=0;last=''}
            Save-State
        }
        $status=$result.status
    } catch {$status='failed'}
    Send-TopicText $owner ("$source · $(Get-ProviderText $status)")
    return $true
}
