param([string]$Source)
$ErrorActionPreference='Stop'
$data=(New-Item -ItemType Directory -Path (Join-Path $env:TEMP ([guid]::NewGuid().ToString('N')))).FullName
@{codexChatId='123';chatIds=@('123');botToken='fixture';allowResume=$true;allowFiles=$true} | ConvertTo-Json | Set-Content "$data/config.json" -Encoding UTF8
. "$Source/Bot.ps1" -DataRoot $data -LibraryOnly
$script:sent=@()
$script:topics=0
$script:admin=$true
function Invoke-Api($Method,$Body,$PhotoPath,$AlbumPaths,$DocumentPath,$DocumentName,$Documents) {
    switch ($Method) {
        getMe {return @{id=10;username='Bot'}}
        getChatMember {return @{status='administrator';can_manage_topics=$script:admin}}
        createForumTopic {$script:topics++;return @{message_thread_id=10+$script:topics}}
        answerCallbackQuery {return}
        default {
            if ($script:missing -and $Body.message_thread_id) {throw 'Telegram API: Bad Request: message thread not found'}
            if ($script:failGroup -and [long]$Body.chat_id -lt 0) {throw 'unavailable'}
            $script:sent+=@($Body)
            return @{message_id=$script:sent.Count}
        }
    }
}
function Invoke-CodexBridge($Request) {
    if ($Request.action -eq 'paused') {return @{ok=$true;items=@()}}
    if ($Request.op -eq 'scan') {return [pscustomobject]@{activity=$script:activity;events=$script:events}}
    if ($Request.op -eq 'models') {return @{models=@(@{id='sample';name='Sample';efforts=@('low','medium','high');default='high'})}}
    if ($Request.op -eq 'new_topic') {$script:received=$Request;return @{thread='created'}}
    $script:received=$Request
    return @{accepted=$true;title='demo'}
}
$g=@{id=-10042;type='supergroup';title='Test';is_forum=$true}
$msg=@{chat=$g;from=@{id=999};text='/forum@Bot'}
Handle-Message $msg
if ($sent.Count) {throw 'outsider'}
$msg.from.id=123
$script:admin=$false
Handle-Message $msg
if ($pendingForum) {throw 'missing rights'}
$script:admin=$true
Handle-Message $msg
if ($state.forumChat -or $sent[-1].chat_id -ne 123) {throw 'no consent'}
$cb=@{message=@{chat=@{id=123;type='private'};message_id=2};from=@{id=123};data=$sent[-1].reply_markup.inline_keyboard[0][0].callback_data;id='1'}
Handle-Callback $cb
if ($state.forumChat -ne '-10042') {throw 'not enabled'}
$at=$state.forumSince+2
$script:activity=@(@{id='a';title='Same';at=$at;turn='turn';detail='working'})
$script:events=@()
Send-CodexNotifications
$script:activity[0].detail='still working'
Send-CodexNotifications
if ($sent[-1].message_id -ne ($sent.Count-1)) {throw 'edit'}
$script:activity=@()
$script:events=@(@{key='one';id='a';title='Same';at=$at},@{key='two';id='b';title='Same';at=$at},
    @{key='ask';id='a';question=$true;prompt='Pick';options=@('A','B');qid=('a'*32);title='Same';at=$at})
Send-CodexNotifications
if ($topics -ne 2 -or $sent[-2].message_thread_id -ne 12 -or $sent[-3].message_thread_id -ne 11) {throw 'separate routes'}
if (@($sent[3..($sent.Count-1)]|Where-Object chat_id -ne '-10042').Count) {throw 'private copy'}
$cb.message=@{chat=$g;is_topic_message=$true;message_thread_id=11;message_id=$sent.Count}
$cb.data=$sent[-1].reply_markup.inline_keyboard[0][0].callback_data
$msg.reply_to_message=@{message_id=$sent.Count-2}
$msg.text='continue'
$msg.is_topic_message=$true
$msg.message_thread_id=12
$msg.message_id=45
Handle-Message $msg
if ($received) {throw 'cross topic'}
$msg.message_thread_id=11
Handle-Message $msg
if ($received.op -ne 'resume' -or $received.thread -ne 'a') {throw 'resume'}
Handle-Callback $cb
if ($received.op -ne 'answer' -or $received.thread -ne 'a') {throw 'question'}
function Copy-TelegramFileToCodex($Item,$Thread) {if ($Thread -ne 'a') {throw 'wrong thread'}}
$msg.document=@{file_id='abc';file_name='demo.txt';file_size=10}
$msg.media_group_id='album'
$msg.caption='first'
Handle-Message $msg
$msg.reply_to_message=$null
$msg.message_id=46
$msg.caption='second'
Handle-Message $msg
$state.incoming['-10042/11/album'].at-=5
Flush-CodexFiles
if ($received.uploads.Count -ne 2 -or $received.prompt -notmatch 'first\s+second' -or $sent[-1].message_thread_id -ne 11) {throw 'album'}
$script:config | Add-Member -NotePropertyName allowVoice -NotePropertyValue $true -Force
Show-VoiceDraft @{reply=@{thread='a';title='Same'};route=@{group='-10042';topic=11};message=58} 'hello'
if ($sent[-1].message_thread_id -ne 11) {throw 'draft'}
$cb.message.message_id=$sent.Count
$cb.data=$sent[-1].reply_markup.inline_keyboard[0][0].callback_data
Handle-Callback $cb
if ($received.prompt -ne 'hello' -or $received.thread -ne 'a' -or $sent[-1].chat_id -ne '-10042') {throw 'voice'}
$count=$sent.Count
Send-CodexNotifications
if ($sent.Count -ne $count) {throw 'duplicate'}
$apiMock=(Get-Item function:Invoke-Api).ScriptBlock
$bridgeMock=(Get-Item function:Invoke-CodexBridge).ScriptBlock
. "$Source/Bot.ps1" -DataRoot $data -LibraryOnly
Set-Item function:Invoke-Api $apiMock
Set-Item function:Invoke-CodexBridge $bridgeMock
if ($state.forumTopics['-10042/a'].topic -ne 11) {throw 'restart'}
$script:events=@(@{key='after';id='a';title='Same';at=$at})
$script:failGroup=$true
try {Send-CodexNotifications} catch {}
if ($sent.Count -ne $count -or $state.codexSent.ContainsKey('after')) {throw 'unsafe fallback'}
$script:failGroup=$false
Send-CodexNotifications
if ($sent[-1].message_thread_id -ne 11 -or $topics -ne 2) {throw 'retry'}
$direct=@{chat=$g;from=@{id=123};is_topic_message=$true;message_thread_id=11;message_id=1234;text='plain text'}
Handle-Message $direct
if ($received.prompt -ne 'plain text' -or $received.thread -ne 'a') {throw 'Plain text in mapped topic ignored'}
$direct.message_thread_id=77
$direct.text='start a new task'
$direct.message_id++
Handle-Message $direct
if ($sent[-1].message_thread_id -ne 77 -or !$sent[-1].reply_markup) {throw 'Missing model picker'}
$pick=@{message=@{chat=$g;is_topic_message=$true;message_thread_id=77;message_id=$sent.Count};from=@{id=888};data=$sent[-1].reply_markup.inline_keyboard[0][0].callback_data;id='q'}
Handle-Callback $pick
if ($received.op -eq 'new_topic') {throw 'Outsider created a chat'}
$pick.from.id=123
Handle-Callback $pick
if ($received.op -eq 'new_topic' -or $sent[-1].reply_markup.inline_keyboard[1][0].text -notlike '*High') {throw 'Expected effort picker'}
$effortPick=$sent[-1].reply_markup.inline_keyboard[0][0].callback_data
Handle-Callback $pick
if ($received.op -eq 'new_topic') {throw 'Stale picker'}
$pick.data=$effortPick
Handle-Callback $pick
if ($received.effort -ne 'low' -or $received.model -ne 'sample' -or $received.prompt -ne 'start a new task' -or $state.forumTopics['-10042/created'].topic -ne 77) {throw 'Model selection'}
$direct.message_id++
$direct.text='follow up'
Handle-Message $direct
Handle-Callback $pick
if ($received.op -ne 'resume' -or $received.thread -ne 'created') {throw 'Follow-up or duplicate'}
$script:missing=$true
$script:events[0].key='missing'
try {Send-CodexNotifications} catch {}
$script:missing=$false
Send-CodexNotifications
if ($sent[-1].message_thread_id -ne 13 -or $topics -ne 3) {throw 'recreate'}
$script:events[0].key='revoked'
$script:admin=$false
try {Send-CodexNotifications} catch {}
if ($state.forumChat -or $state.codexSent.ContainsKey('revoked')) {throw 'revocation'}
$state.forumChat='-10042'
Handle-Message @{chat=@{id=123;type='private'};from=@{id=123};text='/forum_off'}
if ($state.forumChat) {throw 'disable'}
'PASS forum owner, rights, routing, edits, questions, retry, restart and disconnect'
