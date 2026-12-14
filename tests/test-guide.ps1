param([string]$Source)
$ErrorActionPreference='Stop'
$data=(New-Item -ItemType Directory -Path (Join-Path $env:TEMP ([guid]::NewGuid().ToString('N')))).FullName
@{codexChatId='123';chatIds=@('123');botToken='fixture'} | ConvertTo-Json | Set-Content "$data/config.json" -Encoding UTF8
. "$Source/Bot.ps1" -DataRoot $data -LibraryOnly
function Invoke-Api($Method,$Body){
    if ($Method -eq 'sendMessage') { $script:last=$Body }
    elseif ($Method -ne 'answerCallbackQuery') { throw $Method }
}
function Get-StatusText { 'Demo <test>' }
function Invoke-CodexBridge($Request) { return @{pages=@('Example')} }
$msg=@{from=@{id=123};chat=@{id=123;type='private'}}
foreach($language in 'ru','en','es'){
    $script:uiLanguage=$language
    $commands=@(Get-BotCommands)
    foreach($command in 'start','help','status','language','active','codex','voice','preview','preview_on','preview_off','screenshot','shutdown','reboot','cancel'){
        if ($command -notin $commands.command) {throw "Missing $command"}
    }
    foreach($cmd in '/start','/help@fixture_bot','/status'){
        $script:last=$null
        $msg.text=$cmd
        Handle-Message $msg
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
"PASS $($commands.Count) commands in three languages and four guide buttons"
