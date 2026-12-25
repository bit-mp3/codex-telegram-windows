$script:labels = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'messages.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$script:uiLanguage = 'ru'
$script:languages = [ordered]@{
    ru='Русский'; en='English'; es='Español'; de='Deutsch'
    fr='Français'; pt='Português (BR)'; uk='Українська'
}
$script:languageCodes = $script:languages.Keys -join '|'

function Get-Label([string]$Key, [object[]]$Values = @()) {
    $template = $script:labels.$Key.($script:uiLanguage)
    if ($IsMacOS) {$template=Get-MacLabel $Key $template}
    if (-not $template) { throw "Missing translation: $Key" }
    if ($Key -eq 'taskHelp' -and $script:state.disabledCommands.Count) {
        $lines=foreach ($line in $template.Split("`n")) {
            $entries=@($line -split ' · ' | Where-Object {$_ -notmatch '^/([a-z_]+)' -or (Test-BotCommand $Matches[1])})
            if ($entries.Count) {$entries -join ' · '}
        }
        $template=$lines -join "`n"
    }
    return [string]::Format($template, $Values)
}

function Set-BotLanguage([string]$Code) {
    if ($Code -notin $script:languages.Keys) { return }
    $script:uiLanguage = $Code.ToLowerInvariant()
    $script:state.language = $script:uiLanguage
    $script:menuSet = $false
    $script:nextMenuSync=[datetime]::MinValue
    Save-State
}

function Show-Languages($Owner) {
    $rows = @()
    $row = @()
    foreach ($lang in $script:languages.GetEnumerator()) {
        $row += @{text=$lang.Value;callback_data="lang:$($lang.Key)"}
        if ($row.Count -eq 2) { $rows += ,$row; $row = @() }
    }
    if ($row.Count) { $rows += ,$row }
    Invoke-Api 'sendMessage' @{chat_id=$Owner; text=(Get-Label 'language');reply_markup=@{inline_keyboard=$rows}} | Out-Null
}

function Show-GroupInvite($Owner) {
    if (!(Test-BotCommand 'forum') -or $script:state.forumChat -or [string]$Owner -ne [string]$script:config.codexChatId) {return}
    $copy=@{
        ru='Хочешь отдельную тему для каждого чата Codex? Создай закрытую группу в Telegram. Все участники увидят результаты и файлы.|Добавить в группу|Остаться в личке'
        en='Want a topic for each Codex chat? Create a private group. Members will see results and files.|Add to group|Keep private chat'
        de='Ein Thema pro Codex-Chat? Erstelle eine private Gruppe. Alle Mitglieder sehen Ergebnisse und Dateien.|Zur Gruppe hinzufügen|Im Privatchat bleiben'
        es='¿Un tema por chat de Codex? Crea un grupo privado. Todos verán los resultados y archivos.|Añadir al grupo|Seguir en privado'
        fr='Un sujet par chat Codex ? Crée un groupe privé. Tous verront les résultats et fichiers.|Ajouter au groupe|Rester en privé'
        pt='Um tópico por conversa do Codex? Crie um grupo privado. Todos verão resultados e arquivos.|Adicionar ao grupo|Ficar no privado'
        uk='Окрема тема для кожного чату Codex? Створи приватну групу. Усі учасники бачитимуть результати й файли.|Додати до групи|Залишитися в особистому чаті'
    }
    $parts=$copy[$script:uiLanguage].Split('|')
    $rows=@()
    try {
        $name=Get-ForumBotName
        $rows+=,@(@{text=$parts[1];url="https://t.me/$($name)?startgroup&admin=manage_topics";style='primary'})
    } catch {Write-Log 'Group link unavailable'}
    $rows+=,@(@{text=$parts[2];callback_data='menu:home'})
    Invoke-Api 'sendMessage' @{chat_id=$Owner;text="$($parts[0])`n`n$(Get-Label 'forumHelp')";reply_markup=@{inline_keyboard=$rows}}|Out-Null
}

function Show-BotGuide($Owner, $Mode) {
    if ($Mode -eq 'start') {Show-GroupInvite $Owner}
    $lines = @('<b>Codex · Telegram</b>')
    if ($Mode -eq 'status') { $lines += [Net.WebUtility]::HtmlEncode((Get-StatusText)) }
    else { $lines += Get-Label 'guideIntro' }
    $heading=-1
    foreach ($item in Get-BotCommands) {
        for ($i=0;$i -lt $script:commandPages.Count;$i++) {
            if ($script:commandPages[$i].Contains($item.command)) {
                if ($heading -ne $i) {
                    $heading=$i
                    $lines+="`n<b>$([Net.WebUtility]::HtmlEncode((Get-Label $script:pageTitles[$i])))</b>"
                }
                break
            }
        }
        $lines += "/$($item.command) · $([Net.WebUtility]::HtmlEncode($item.description))"
    }
    if ((Test-BotCommand 'preview') -and (Test-BotCommand 'shutdown')) {$lines += "`n$(Get-Label 'guideTips')"}
    $buttons = @((New-MenuKey (Get-Label 'homeMenu') 'home'))
    if (Test-BotCommand 'active') {$buttons+=New-MenuKey (Get-Label 'guideActive') 'active' 'success'}
    else {$buttons+=New-MenuKey (Get-Label 'chooseCommands') 'commands'}
    $rows=, $buttons
    if (Test-BotCommand 'active') {$rows+=,@(New-MenuKey (Get-Label 'chooseCommands') 'commands')}
    Invoke-Api 'sendMessage' @{chat_id=$Owner;text=($lines -join "`n");parse_mode='HTML'
        disable_web_page_preview=$true;reply_markup=@{inline_keyboard=$rows}} | Out-Null
}

function Invoke-GuideAction($Owner, $CallbackId, $Action) {
    try { Invoke-Api 'answerCallbackQuery' @{callback_query_id=$CallbackId} | Out-Null } catch {}
    switch ($Action) {
        'active' { Show-ActiveReport $Owner }
        'language' { Show-Languages $Owner }
        'help' { Show-BotGuide $Owner 'help' }
        'status' { Show-BotGuide $Owner 'status' }
    }
}
