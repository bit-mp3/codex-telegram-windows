param([string]$Source)
$ErrorActionPreference='Stop'
$data=(New-Item -ItemType Directory -Path (Join-Path $env:TEMP ([guid]::NewGuid().ToString('N')))).FullName
@{codexChatId='123';chatIds=@('123');botToken='fixture'} | ConvertTo-Json | Set-Content "$data/config.json" -Encoding UTF8
. "$Source/Bot.ps1" -DataRoot $data -LibraryOnly
function Invoke-Api($Method,$Body){
    if ($Method -eq 'getMe') {return @{username='fixture_bot'}}
    if ($Method -eq 'sendMessage') {
        if ($Body.reply_markup.inline_keyboard -and $Body.reply_markup.inline_keyboard[0][0].url -like '*startgroup*') {$script:invite=$Body}
        $script:last=$Body
    }
    elseif ($Method -notin 'answerCallbackQuery','editMessageText') { throw $Method }
}
function Get-StatusText { 'Demo <test>' }
function Invoke-CodexBridge($Request) { return @{pages=@('Example')} }
$msg=@{from=@{id=123};chat=@{id=123;type='private'}}
Handle-Message @{from=$msg.from;chat=$msg.chat;text='/language'}
$codes=@($last.reply_markup.inline_keyboard | ForEach-Object { $_ | ForEach-Object { $_.callback_data } })
if ($codes.Count -ne 7) { throw 'Language keyboard' }
foreach($language in 'ru','en','es','de','fr','pt','uk'){
    if ("lang:$language" -notin $codes) { throw 'Missing language' }
    Handle-Callback @{message=$msg;id='demo';from=$msg.from;data="lang:$language"}
    if ($script:uiLanguage -ne $language -or (Get-Content "$data/state.json" -Raw -Encoding UTF8|ConvertFrom-Json).language -ne $language) {throw 'Language persistence'}
    Handle-Message @{from=$msg.from;chat=$msg.chat;text="/lang $language"}
    if ($last.text -ne (Get-Label 'selected')) { throw 'Language command' }
    $commands=@(Get-BotCommands)
    $readme=if ($language -eq 'en') {'README.md'} else {"README.$language.md"}
    $guide=Get-Content (Join-Path $Source $readme) -Raw -Encoding UTF8
    foreach ($command in @($commands.command) + @('lang','progress')) {
        if ($guide -notmatch ('/' + [regex]::Escape($command) + '(?![a-z_])')) {throw "Missing /$command in $readme"}
    }
    foreach ($feature in 'Claude Code','Gemini CLI','AfterAgent','Stop','assistant_events.py','ConfigureApps.ps1','Setup.ps1') {
        if (!$guide.Contains($feature)) {throw "Missing $feature in $readme"}
    }
    foreach($command in 'start','help','status','language','active','codex','voice','preview','preview_on','preview_off','apps','open','favorites','running','screenshot','shutdown','reboot','cancel'){
        if ($command -notin $commands.command) {throw "Missing $command"}
    }
    foreach($cmd in '/start','/help@fixture_bot','/status'){
        $script:invite=$null
        $script:last=$null
        $msg.text=$cmd
        Handle-Message $msg
        if ($cmd -eq '/start') {
            if (!$invite.text.Contains('/forum') -or $invite.reply_markup.inline_keyboard[0][0].url -ne 'https://t.me/fixture_bot?startgroup&admin=manage_topics' -or
                $invite.reply_markup.inline_keyboard[1][0].callback_data -ne 'menu:home') {throw 'Group invitation'}
        } elseif ($invite) {throw 'Unexpected invitation'}
        if ($last.text.Length -gt 4096 -or $last.reply_markup.inline_keyboard[0].Count -ne 2){throw 'Guide size or buttons'}
        if ($cmd -eq '/status' -and !$last.text.Contains('&lt;test&gt;')){throw 'Status escaping'}
        foreach($item in $commands){
            if (!$last.text.Contains("/$($item.command) ") -or !$last.text.Contains([Net.WebUtility]::HtmlEncode($item.description)) -or $item.description.Length -gt 256){throw $item.command}
        }
    }
}
foreach($action in 'active','language','help','status'){
    $cb=@{message=$msg;id='demo';from=@{id=999};data="guide:$action"}
    $script:last=$null
    Handle-Callback $cb
    if ($last) {throw 'Other sender'}
    $cb.from.id=123
    Handle-Callback $cb
    if (!$last.reply_markup.inline_keyboard) {throw $action}
}
"PASS $($commands.Count) commands in seven languages and four guide buttons"
