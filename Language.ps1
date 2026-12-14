$script:labels = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'messages.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$script:uiLanguage = 'ru'
$script:languages = [ordered]@{
    ru='Русский'; en='English'; es='Español'; de='Deutsch'
    fr='Français'; pt='Português (BR)'; uk='Українська'
}
$script:languageCodes = $script:languages.Keys -join '|'

function Get-Label([string]$Key, [object[]]$Values = @()) {
    $template = $script:labels.$Key.($script:uiLanguage)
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
        forum='menuForum'; forum_off='menuForumOff'; tasks='taskMenu'; active='menuActive'; codex='menuRecent'; voice='voiceMenu'
        preview='menuPreview'; preview_on='menuAuto'; preview_off='menuManual'
        apps='menuApps'; open='menuOpen'; favorites='menuFavorites'; running='menuRunning'
        screenshot='menuScreen'; shutdown='menuShutdown'; reboot='menuReboot'; cancel='menuCancel'
    }
    foreach ($item in $keys.GetEnumerator()) {
        @{command=$item.Key; description=(Get-Label $item.Value)}
    }
}

function Show-BotGuide($Owner, $Mode) {
    $lines = @('<b>Codex · Telegram</b>')
    if ($Mode -eq 'status') { $lines += [Net.WebUtility]::HtmlEncode((Get-StatusText)) }
    else { $lines += Get-Label 'guideIntro' }
    $groups = @{menu='guideBot';active='guideChats';preview='guideResults';apps='appsTitle';screenshot='Windows'}
    foreach ($item in Get-BotCommands) {
        if ($groups.ContainsKey($item.command)) {
            $heading = if ($item.command -eq 'screenshot') { 'Windows' } else { Get-Label $groups[$item.command] }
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
