param([string]$Source)
$ErrorActionPreference='Stop'
function Get-CimInstance { @{LastBootUpTime=[DateTime]::Today} }
$data=(New-Item -ItemType Directory -Path (Join-Path $env:TEMP ([guid]::NewGuid().ToString('N')))).FullName
@{codexChatId='123';chatIds=@('123');botToken='777:fixture';language='ru';allowResume=$true;allowFiles=$true;allowPower=$true} | ConvertTo-Json | Set-Content "$data/config.json" -Encoding UTF8
. "$Source/Bot.ps1" -DataRoot $data -LibraryOnly
$script:state.forumChat='-10042'
$script:state.controlGroup='-10042'
$script:thread='11111111-2222-4333-8444-555555555555'
$state.forumTopics["-10042/$thread"]=@{group='-10042';topic=44;thread=$thread}
$script:requests=@()
$script:sent=@()
$script:members=2
$script:seq=1000
function Invoke-TelegramTransport($Method,$Body){
    switch($Method){
        getMe {return @{id=777;username='fixture_bot'}}
        getChat {return @{is_forum=$true}}
        getChatMemberCount {return $script:members}
        getChatMember {return @{status='administrator';can_manage_topics=$true}}
        answerCallbackQuery {return}
        closeForumTopic {return $true}
        reopenForumTopic {return $true}
        default {
            if ($Method -notmatch '^(send|edit)') {throw "Unexpected $Method"}
            $script:seq++
            $script:sent+=@($Body)
            return @{message_id=$script:seq}
        }
    }
}
function Invoke-CodexBridge($Request){
    $script:requests+=@($Request)
    if ($Request.op -eq 'provider') {return @{status='failed'}}
    if ($Request.action -eq 'models') {return @{models=@(@{id='sample';name='Model';efforts=@('low','high')})}}
    if ($Request.action -eq 'paused') {return @{ok=$true;items=@()}}
    if ($Request.op -eq 'recent') {return @{threads=@(@{title='Chat';id=$thread})}}
    if ($Request.op -eq 'library') {return @{text='library fixture';page=0;pages=2;files=@()}}
    return @{ok=$true;state='recent';pages=@('active fixture');numbers=@();items=@();keys=@()}
}
function Get-StatusText {'test status'}
function Update-ReleaseAlerts([switch]$Manual) {}
function Test-PowerTimer {}
function Stop-PowerTimer {}
function Invoke-PowerAction {throw 'Never execute power changes'}
function Get-ActiveSessions {return @()}
function Request-ScreenShare($Owner) {Send-Text $Owner 'screen fixture'}
function Open-AnyDesk {throw 'Never open applications'}
function Open-ListedApp {throw 'Never launch applications'}
$dm=@{chat=@{id=123;type='private'};from=@{id=123};message_id=88}
$general=@{chat=@{id=-10042;type='supergroup'};from=@{id=123};message_id=89}
$linked=$general.Clone();$linked.is_topic_message=$true;$linked.message_thread_id=44
$empty=$linked.Clone();$empty.message_thread_id=45
function Click-Here($Msg,$Key,$Id=$script:seq){
    $copy=$Msg.Clone();$copy.message_id=$Id
    Handle-Callback @{message=$copy;from=$Msg.from;id='callback';data=$Key}
}
function Require-Reply($Msg,$Label) {
    if (!$script:sent.Count) {throw "No response $Label"}
    $body=$script:sent[-1]
    if ($body.chat_id -ne $Msg.chat.id -or (!$body.message_id -and $body.message_thread_id -ne $Msg.message_thread_id)) {throw "Wrong route $Label"}
}
function Issue($Msg,$Text) {
    $script:requests=@();$script:sent=@()
    $Msg.text=$Text
    Handle-Message $Msg
    Require-Reply $Msg $Text
    if (@($script:requests|Where-Object {$_.op -in 'new_topic','resume','answer'}).Count) {throw "Leaked command $Text"}
}
$general.reply_to_message=@{message_id=81}
$state.codexReplies["-10042//81"]=@{thread=$thread;key="$thread/turn";at=1;title='Chat'}
Issue $general '/history@fixture_bot'
if ($requests[-1].op -ne 'library' -or $requests[-1].thread -ne $thread -or $sent[-1].text -ne 'library fixture') {throw 'General reply did not run /history'}
$general.Remove('reply_to_message')
Issue $linked '/live_on@fixture_bot'
if (!$state.liveSince) {throw 'live_on ignored in topic'}
$script:sent=@()
Click-Here $linked 'menu:screenshot'
Require-Reply $linked 'button screenshot'
foreach ($m in $general,$empty,$dm) {
    Issue $m '/model@fixture_bot'
    $key=$sent[-1].reply_markup.inline_keyboard[0][0].callback_data
    if ($key -notlike 'target:*') {throw 'No chat selector'}
    $mid=$seq
    Click-Here $linked $key $mid
    if ($requests.action -contains 'models') {throw 'Cross-topic selector'}
    Click-Here $m $key $mid
    if ($requests[-1].action -ne 'models') {throw 'Selection failed'}
    Click-Here $m $sent[-1].reply_markup.inline_keyboard[0][0].callback_data
    Click-Here $m $sent[-1].reply_markup.inline_keyboard[0][1].callback_data
    if ($requests[-1].action -ne 'setmodel' -or $requests[-1].effort -ne 'high' -or $requests[-1].thread -ne $thread) {throw 'Model/effort route'}
    Require-Reply $m 'effort'
}
foreach ($m in $general,$linked,$empty,$dm) {
    $script:sent=@();$script:requests=@()
    $m.text='/shutdown@other_bot'
    Handle-Message $m
    if ($sent.Count -or $requests.Count) {throw 'Wrong recipient'}
}
$names=@(Get-BotCommands|ForEach-Object {$_.command})
if ($names.Count -lt 47) {throw "Incomplete command set $($names.Count)"}
$aliases=@('progress','lang')
if ($names -contains 'anydesk') {$aliases+='screen'}
$argsByName=@{add=' hello';later=' 30m hello';dequeue=' 1';search=' abc';updates=' on'}
$count=0
foreach ($m in $linked,$general,$empty,$dm) {
    foreach ($suffix in '','@fixture_bot') {
        foreach ($name in ($names+$aliases)) {
            $inputText='/'+$name+$suffix+$argsByName[$name]
            try {
                Issue $m $inputText
                if (!$sent[-1].text -or $sent[-1].text -eq (Get-Label 'commandHelp')) {throw 'Unhandled command'}
                if ($sent[-1].text.Length -gt 4096) {throw 'Oversized reply'}
                if ($name -eq 'control_off' -and (Get-ControlDestination) -ne '123') {throw 'Control still enabled'}
                if ($name -eq 'forum_off' -and $m.chat.type -eq 'supergroup' -and !$state.forumChat) {throw 'Unlinked without confirmation'}
                if ($name -eq 'commands' -and !$sent[-1].reply_markup.inline_keyboard) {throw 'Missing picker'}
                $count++
            } catch {throw "$inputText in $($m.chat.id)/$($m.message_thread_id) failed $_ $($_.ScriptStackTrace)"}
            finally {$state.forumChat='-10042';$state.controlGroup='-10042';$state.controlDisabled=$false}
        }
    }
}
foreach ($m in $general,$linked,$empty,$dm) {
    $script:state.disabledCommands=@('status')
    Issue $m '/status@fixture_bot'
    if ($sent[-1].text -ne (Get-Label 'cmdOff')) {throw 'Ignoring command selection'}
    $script:state.disabledCommands=@()
    $stranger=$m.Clone();$stranger.from=@{id=999}
    $script:sent=@();$script:requests=@()
    Handle-Message $stranger
    if ($sent.Count -or $requests.Count) {throw 'Unexpected stranger access'}
    Send-CommandFailure @{message=$m}
    Require-Reply $m 'command failure'
}
foreach ($m in $linked,$general,$empty,$dm) {
    Issue $m '/commands'
    Click-Here $m 'pick:0/off/status'
    if (Test-BotCommand 'status') {throw 'Command picker did not disable status'}
    Click-Here $m 'pick:0/on/status'
    if (!(Test-BotCommand 'status')) {throw 'Command picker did not restore status'}
    Issue $m '/updates'
    Issue $m '/add'
    Issue $m '/preview'
}
$general.reply_to_message=@{message_id=81}
Issue $general '/hooks@fixture_bot'
if ($requests[-1].thread -ne $thread -or $requests[-1].op -ne 'hook_status') {throw 'Lost hooks target'}
$general.Remove('reply_to_message')
Issue $empty '/add hello'
$key=$sent[-1].reply_markup.inline_keyboard[0][0].callback_data
$mid=$seq
Click-Here $empty $key $mid
if ($requests[-1].action -ne 'add' -or $requests[-1].thread -ne $thread -or $requests[-1].prompt -ne 'hello') {throw 'Lost prompt or wrong target'}
$n=$requests.Count
Click-Here $empty $key $mid
if ($requests.Count -ne $n) {throw 'Replayed prompt'}
Issue $general '/stop'
$key=$sent[-1].reply_markup.inline_keyboard[0][0].callback_data
$nonce=($key -split '[:/]')[1]
$script:commandTargets[$nonce].until=[datetime]::MinValue
Clear-DeliveryChoices
Click-Here $general $key
if ($commandTargets.ContainsKey($nonce) -or $requests.Count -gt 1) {throw 'Expired target'}
Issue $empty '/forum_off'
Click-Here $empty $sent[-1].reply_markup.inline_keyboard[0][1].callback_data
if (!$state.forumChat -or $unlinkRequest) {throw 'Unlink cancellation'}
$script:members=3
Issue $empty '/model'
if ($requests.Count -or $sent[-1].text -ne (Get-Label 'noChat')) {throw 'Exposed private list'}
$script:members=2
foreach ($code in $script:languages.Keys) {
    $script:uiLanguage=$code
    foreach ($entry in Get-BotCommands) {
        if (!$entry.description -or $entry.description.Length -gt 256) {throw "Invalid command text $code"}
    }
    Issue $linked '/status'
    if ($sent[-1].text.Length -gt 4096) {throw "Oversized /status $code"}
}
$script:config | Add-Member -NotePropertyName telegramSocksPort -NotePropertyValue 10808 -Force
$script:ports=@()
function Invoke-TelegramTransport($Method,$Body,$SocksPort) {
    $script:ports+=$SocksPort
    if (!$SocksPort) {throw 'Telegram connection failed (56).'}
    return 'ok'
}
try {Invoke-Api sendMessage @{}} catch {}
if ($ports.Count -ne 1) {throw 'Replayed uncertain send'}
$script:preferProxyUntil=[datetime]::MinValue
if ((Invoke-Api getMe @{}) -ne 'ok' -or ($ports -join ',') -ne '0,0,10808') {throw 'No fallback on interrupted read'}
"PASS $count routes, $($names.Count) commands and $($aliases.Count) aliases, controls, sender and error paths"
