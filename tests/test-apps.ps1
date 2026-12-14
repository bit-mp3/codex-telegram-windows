param([string]$Source)
$ErrorActionPreference='Stop'
$data=(New-Item -ItemType Directory -Path (Join-Path $env:TEMP ([guid]::NewGuid().ToString('N')))).FullName
@{codexChatId='123';chatIds=@('123');botToken='fixture'} | ConvertTo-Json | Set-Content "$data/config.json" -Encoding UTF8
. "$Source/Bot.ps1" -DataRoot $data -LibraryOnly
$script:sample=@(1..10|ForEach-Object { [pscustomobject]@{name="App $_";id=$_.ToString('x24')} })
$script:opCount=0
$script:opened=0
function Invoke-CodexBridge($Request) {
    $script:opCount++
    if ($Request.op -ne 'apps') { throw 'Wrong operation' }
    if ($script:disallowed) {return @{error='appsOff'}}
    if ($Request.action -eq 'open') {
        $script:opened++
        $script:target=$Request.id
        return @{opened='App 1'}
    }
    return @{apps=$script:sample}
}
function Invoke-Api($Method,$Body){
    if ($Method -ne 'answerCallbackQuery') { $script:last=$Body }
    return @{message_id=11}
}
$msg=@{chat=@{id=123;type='private'};from=@{id=999};message_id=11;text='/apps'}
Handle-Message $msg
if ($opCount) {throw 'Other sender'}
$msg.from.id=123
Handle-Message $msg
$rows=$last.reply_markup.inline_keyboard
if ($rows.Count -ne 8 -or $rows[0][0].text -ne 'App 1') {throw 'List'}
$cb=@{message=$msg;id='1';from=@{id=123};data=$rows[-1][-1].callback_data}
Handle-Callback $cb
if ($last.reply_markup.inline_keyboard[0][0].text -ne 'App 8' -or $last.message_id -ne 11) {throw 'Page'}
$cb.data=$rows[0][1].callback_data
Handle-Callback $cb
if ($state.appFavorites.Count -ne 1 -or $state.appFavorites[0] -ne $sample[0].id) {throw 'Star'}
$api=(Get-Item function:Invoke-Api).ScriptBlock
$bridge=(Get-Item function:Invoke-CodexBridge).ScriptBlock
. "$Source/Bot.ps1" -DataRoot $data -LibraryOnly
Set-Item function:Invoke-Api $api
Set-Item function:Invoke-CodexBridge $bridge
$msg.text='/favorites'
Handle-Message $msg
if ($last.reply_markup.inline_keyboard.Count -ne 2 -or $last.reply_markup.inline_keyboard[0][0].text -ne 'App 1') {throw 'Favorites after restart'}
$msg.text='/open App'
Handle-Message $msg
if ($opened) {throw 'Ambiguous name'}
$msg.text='/open App 1'
Handle-Message $msg
if ($opened -ne 1 -or $target -ne $sample[0].id) {throw 'Exact open'}
$msg.text='/running'
Handle-Message $msg
if ($last.text -notlike '*App 1*' -or $last.reply_markup.inline_keyboard.Count -ne 1) {throw 'Running list'}
$cb.data=$rows[0][0].callback_data
$cb.from.id=999
Handle-Callback $cb
if ($opened -ne 1) {throw 'Other sender callback'}
$cb.from.id=123
Handle-Callback $cb
if ($opened -ne 2) {throw 'Open button'}
$script:disallowed=$true
Handle-Callback $cb
if ($opened -ne 2 -or $last.text -ne (Get-Label 'appsOff')) {throw 'Revoked'}
'PASS app commands, private owner, pages, favorites, ambiguity, buttons and revocation'
