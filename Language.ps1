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
    return [string]::Format($template, $Values)
}

function Set-BotLanguage([string]$Code) {
    if ($Code -notin $script:languages.Keys) { return }
    $script:uiLanguage = $Code.ToLowerInvariant()
    $script:state.language = $script:uiLanguage
    $script:menuSet = $false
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

function Get-BotCommands {
    $keys = [ordered]@{
        menu='homeMenu'; start='menuStart'; help='menuHelp'; status='menuStatus'; language='language'; updates='menuUpdates'
        forum='menuForum'; forum_off='menuForumOff'; tasks='taskMenu'; pause='btnPause'; resume='btnResume'; paused='pausedList'; active='menuActive'; codex='menuRecent'; voice='voiceMenu'
        preview='menuPreview'; preview_on='menuAuto'; preview_off='menuManual'
        apps='menuApps'; open='menuOpen'; favorites='menuFavorites'; running='menuRunning'
        screenshot='menuScreen'; shutdown='menuShutdown'; reboot='menuReboot'; cancel='menuCancel'
    }
    foreach ($item in $keys.GetEnumerator()) {
        @{command=$item.Key; description=(Get-Label $item.Value)}
    }
}

function Show-GroupInvite($Owner) {
    if ($script:state.forumChat -or [string]$Owner -ne [string]$script:config.codexChatId) {return}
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
    $groups = @{menu='guideBot';active='guideChats';preview='guideResults';apps='appsTitle';screenshot='Windows'}
    foreach ($item in Get-BotCommands) {
        if ($groups.ContainsKey($item.command)) {
            $heading = if ($item.command -eq 'screenshot') { if ($IsMacOS) {'macOS'} else {'Windows'} } else { Get-Label $groups[$item.command] }
            $lines += "`n<b>$heading</b>"
        }
        $lines += "/$($item.command) · $([Net.WebUtility]::HtmlEncode($item.description))"
    }
    $lines += "`n$(Get-Label 'guideTips')"
    $buttons = @((New-MenuKey (Get-Label 'homeMenu') 'home'),
                 (New-MenuKey (Get-Label 'guideActive') 'active' 'success'))
    Invoke-Api 'sendMessage' @{chat_id=$Owner;text=($lines -join "`n");parse_mode='HTML'
        disable_web_page_preview=$true;reply_markup=@{inline_keyboard=, $buttons}} | Out-Null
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
