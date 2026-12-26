param([string]$Source)
$ErrorActionPreference='Stop'
$data=(New-Item -ItemType Directory -Path (Join-Path $env:TEMP ([guid]::NewGuid().ToString('N')))).FullName
@{codexChatId='123';chatIds=@('123');botToken='fixture';allowResume=$true;language='ru'} | ConvertTo-Json | Set-Content "$data/config.json" -Encoding UTF8
. "$Source/Bot.ps1" -DataRoot $data -LibraryOnly
$script:state.forumChat='-10042'
$id='12345678-1234-1234-1234-123456789abc'
$state.forumTopics["-10042/$id"]=@{group='-10042';topic=44;thread=$id;progress=11;turn='T'}
$script:sent=@()
$script:reqs=@()
function Invoke-Api($Method,$Body){
    switch($Method){
        getMe {return @{username='fixture_bot'}}
        getChatMember {return @{status='administrator';can_manage_topics=$true}}
        sendMessage {$script:sent+=@($Body);return @{message_id=100+$script:sent.Count}}
        editMessageText {$script:lastEdit=$Body}
    }
}
function Invoke-CodexBridge($Request){
    $script:reqs+=@($Request)
    if ($Request.op -eq 'hook_status') {return @{state=$script:mode;turn='T';immediate=($script:mode -eq 'live');desktop=$true}}
    if ($Request.action -eq 'steer') {
        if ($script:mode -eq 'missing') {return @{notSent=$true;state='missing';error='offline'}}
        return @{ok=$true}
    }
    throw 'Unexpected request'
}
$script:mode='missing'
$m=@{chat=@{id=-10042;type='supergroup'};from=@{id=123};text='/hooks@fixture_bot';message_id=81}
Handle-Message $m
if ($reqs.Count -ne 1 -or $reqs[0].op -ne 'hook_status' -or $sent[-1].message_thread_id -or $sent[-1].chat_id -ne -10042) {throw 'No /hooks in control room'}
if ($sent[-1].text -notlike '*PostToolUse*') {throw 'No setup help'}
$m.message_thread_id=44
$m.is_topic_message=$true
$m.text='/hooks'
Handle-Message $m
if ($reqs[-1].thread -ne $id -or $sent[-1].message_thread_id -ne 44) {throw 'Topic lost'}
$m.from.id=987
Handle-Message $m
$m.from.id=123
$m.text='/hooks@AnotherBot'
Handle-Message $m
if ($reqs.Count -ne 2) {throw 'Wrong recipient'}
$m.text='/hooks'
$m.chat=@{id=123;type='private'}
$m.message_thread_id=$null
$m.is_topic_message=$false
Handle-Message $m
if ($reqs.Count -ne 3 -or $sent[-1].chat_id -ne 123) {throw 'Private route'}
Show-DeliveryChoice @{thread=$id;turn='T';immediate=$false} $id 'original prompt' 51
$cb=@{message=@{chat=$m.chat;message_id=100+$sent.Count};from=$m.from;id='1';data=$sent[-1].reply_markup.inline_keyboard[0][0].callback_data}
if ($cb.data -notlike 'dl:*/steer' -or $sent[-1].reply_markup.inline_keyboard[1][0].callback_data -notlike 'dl:*/after') {throw 'Expected Send now and Send later'}
$cb.from.id=987
Handle-Callback $cb
if ($reqs.Count -ne 3) {throw 'Wrong owner'}
$cb.from.id=123
Handle-Callback $cb
if ($lastEdit.message_id -ne $cb.message.message_id -or $lastEdit.text -notlike '*PostToolUse*' -or
    $lastEdit.reply_markup.inline_keyboard[1][0].callback_data -notlike 'dl:*/after') {throw 'Lost draft while offline'}
$script:mode='live'
$cb.data=$lastEdit.reply_markup.inline_keyboard[0][0].callback_data
if ($cb.data -notlike 'dl:*/steer') {throw 'Lost immediate option'}
Handle-Callback $cb
Handle-Callback $cb
if (@($reqs|Where-Object action -eq 'steer').Count -ne 2 -or $reqs[-1].prompt -ne 'original prompt') {throw 'Lost or repeated addition'}
'PASS /hooks in control room, topic and private chat, recipient checks, refresh and one-shot delivery'
