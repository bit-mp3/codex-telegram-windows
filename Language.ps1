$script:labels = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'messages.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$script:uiLanguage = 'ru'

function Get-Label([string]$Key, [object[]]$Values = @()) {
    $template = $script:labels.$Key.($script:uiLanguage)
    if (-not $template) { throw "Missing translation: $Key" }
    return [string]::Format($template, $Values)
}

function Set-BotLanguage([string]$Code) {
    if ($Code -notin 'ru','en','es') { return }
    $script:uiLanguage = $Code.ToLowerInvariant()
    $script:state.language = $script:uiLanguage
    $script:menuSet = $false
    Save-State
}

function Show-Languages($Owner) {
    $row = @(
        @{text='Русский';callback_data='lang:ru'}
        @{text='English';callback_data='lang:en'}
        @{text='Español';callback_data='lang:es'}
    )
    Invoke-Api 'sendMessage' @{chat_id=$Owner; text=(Get-Label 'language');reply_markup=@{inline_keyboard=, $row}} | Out-Null
}

function Get-BotCommands {
    $keys = [ordered]@{
        start='menuStart'; help='menuHelp'; status='menuStatus'; language='language'
        active='menuActive'; codex='menuRecent'; voice='voiceMenu'
        preview='menuPreview'; preview_on='menuAuto'; preview_off='menuManual'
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
    $groups = @{start='guideBot';active='guideChats';preview='guideResults';screenshot='Windows'}
    foreach ($item in Get-BotCommands) {
        if ($groups.ContainsKey($item.command)) {
            $heading = if ($item.command -eq 'screenshot') { 'Windows' } else { Get-Label $groups[$item.command] }
            $lines += "`n<b>$heading</b>"
        }
        $lines += "/$($item.command) · $([Net.WebUtility]::HtmlEncode($item.description))"
    }
    $lines += "`n$(Get-Label 'guideTips')"
    $buttons = @(@{text=(Get-Label 'guideActive');callback_data='guide:active'},
                 @{text=(Get-Label 'language');callback_data='guide:language'})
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
