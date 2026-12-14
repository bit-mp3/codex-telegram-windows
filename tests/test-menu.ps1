param([string]$Source)
$ErrorActionPreference='Stop'
$data=(New-Item -ItemType Directory -Path (Join-Path $env:TEMP ([guid]::NewGuid().ToString('N')))).FullName
@{codexChatId='123';chatIds=@('123');botToken='fixture';allowPower=$true} | ConvertTo-Json | Set-Content "$data/config.json" -Encoding UTF8
. "$Source/Bot.ps1" -DataRoot $data -LibraryOnly
$script:operations=0
function Invoke-Api($Method,$Body){
    $script:operations++
    if ($Method -eq 'answerCallbackQuery') {return}
    if ($Method -notin 'editMessageText','sendMessage') {throw $Method}
    $script:last=$Body | ConvertTo-Json -Depth 12 -Compress | ConvertFrom-Json
}
function Invoke-CodexBridge($Request){
    return @{pages=@('Example');threads=@(@{id='sample';title='A & B'});apps=@([pscustomobject]@{id='a'*24;name='Test'})}
}
function Get-StatusText { 'Demo <test>' }
function Invoke-PowerAction {throw 'No actual power command allowed'}
$msg=@{chat=@{id=123;type='private'};from=@{id=123};message_id=14;text='/menu'}
$cb=@{message=$msg;from=@{id=999};id='btn';data='menu:settings'}
Handle-Callback $cb
if ($operations) {throw 'Outsider'}
$cb.from.id=123
function Test-Page($Route){
    $script:last=$null
    $cb.data="menu:$Route"
    Handle-Callback $cb
    if ($last.message_id -ne 14 -or !$last.reply_markup.inline_keyboard -or $last.text.Length -gt 4096) {throw "Navigation $Route"}
    $found=$false
    foreach($row in $last.reply_markup.inline_keyboard){
        if ($row -isnot [array] -or !$row.Count) {throw "Keyboard row $Route"}
        foreach($key in $row) {
            if (!$key.text -or !$key.callback_data -or $key.callback_data.Length -gt 64) {throw "Button $Route"}
            if ($key.style -and $key.style -notin 'primary','success','danger') {throw 'Style'}
            if ($key.callback_data -eq 'menu:home') {$found=$true}
        }
    }
    if ($Route -ne 'home' -and !$found) {throw "Missing home $Route"}
}
foreach($lang in $script:languages.Keys){
    $script:uiLanguage=$lang
    Handle-Message $msg
    if ($last.reply_markup.inline_keyboard[0][0].style -ne 'success' -or $last.reply_markup.inline_keyboard[1][0].style -ne 'primary') {throw 'Home colors'}
    foreach($route in 'home','chats','tasks','active','recent','voice','files','programs','apps','running','favorites','computer','settings','languages','help','power') {
        Test-Page $route
    }
    if ($last.reply_markup.inline_keyboard[0][0].style -ne 'danger') {throw 'Power color'}
}
Test-Page 'previews:on'
Test-Page 'updates:off'
Test-Page 'lang:de'
if (!$state.autoPreviews -or !$state.releaseMuted -or $uiLanguage -ne 'de') {throw 'Settings'}
Test-Page 'updates:on'
Test-Page 'previews:off'
if ($state.autoPreviews -or $state.releaseMuted) {throw 'Reset'}
$cb.data='menu:shutdown'
Handle-Callback $cb
if ($powerConfirmations.Count -ne 1 -or $last.reply_markup.inline_keyboard[0][0].callback_data -notlike 'power:yes:*') {throw 'Power confirmation missing'}
'PASS menu, seven locales, private access, navigation, colors, settings and power confirmation'
