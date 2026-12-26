param([string]$Source)
$ErrorActionPreference='Stop'
$data=(New-Item -ItemType Directory -Path (Join-Path $env:TEMP ([guid]::NewGuid().ToString('N')))).FullName
@{codexChatId='123';chatIds=@('123');botToken='fixture';allowResume=$true;language='ru'} | ConvertTo-Json | Set-Content "$data/config.json" -Encoding UTF8
. "$Source/Bot.ps1" -DataRoot $data -LibraryOnly
$bootEpoch=Get-RecoveryBoot
if ($bootEpoch -le 0 -or $bootEpoch -gt [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()) {throw 'No boot timestamp'}
$script:state.forumChat='-10042'
$id='12345678-1234-1234-1234-123456789abc'
$state.forumTopics["-10042/$id"]=@{group='-10042';topic=44;thread=$id;progress=11;turn='T'}
$script:sent=@()
$script:reqs=@()
$script:paused=@()
function Invoke-Api($Method,$Body) {
    switch($Method){
        getMe {return @{id=10;username='fixture_bot'}}
        getChatMember {return @{status='administrator';can_manage_topics=$true}}
        sendMessage {$script:sent+=@($Body);return @{message_id=100+$script:sent.Count}}
    }
}
function Invoke-CodexBridge($Request){
    $script:reqs+=@($Request)
    if ($Request.op -ne 'control') {throw 'Command submitted as prompt'}
    switch ($Request.action) {
        pause {$script:paused=@(@{thread=$id;turn='T';title='A & B';reason='manual'})}
        paused {return @{ok=$true;items=$script:paused}}
        resume {$script:paused=@()}
        default {throw 'Unexpected request'}
    }
    return @{ok=$true}
}
$m=@{chat=@{id=-10042;type='supergroup'};from=@{id=123};text='/pause@fixture_bot';is_topic_message=$true;message_thread_id=44;message_id=81}
Handle-Message $m
if ($reqs[0].action -ne 'pause' -or $reqs[0].thread -ne $id -or $sent[-1].message_thread_id -ne 44 -or $sent[-1].text -notlike '*A &amp; B*') {throw 'No pause'}
Sync-PausedTasks -Force
if ($sent.Count -ne 1) {throw 'Repeated alert'}
$live=@{id=$id;turn='T';title='A';ended='aborted'}
if ((Format-LiveCard $live) -notlike '*⏸*' -or (Get-LiveKeyboard $live).inline_keyboard[0][0].callback_data -ne 'live:resume') {throw 'No paused progress'}
$cb=@{message=@{chat=$m.chat;is_topic_message=$true;message_thread_id=44;message_id=101};from=@{id=456};id='1';data=$sent[-1].reply_markup.inline_keyboard[0][0].callback_data}
Handle-Callback $cb
if ($reqs[-1].action -ne 'paused') {throw 'Stranger'}
$cb.from=$m.from
$cb.message.message_thread_id=45
Handle-Callback $cb
if ($reqs[-1].action -ne 'paused') {throw 'Wrong topic'}
$cb.message.message_thread_id=44
Handle-Callback $cb
if ($reqs[-1].action -ne 'resume' -or $reqs[-1].turn -ne 'T' -or $reqs[-1].message -notmatch '^[1-9]\d+$') {throw 'Wrong continuation'}
$m.text='/resume'
Handle-Message $m
if ($reqs[-1].action -ne 'resume' -or $reqs[-1].thread -ne $id) {throw 'Resume command'}
$script:paused=@(@{thread=$id;turn='T2';title='A';reason='interrupted'})
Sync-PausedTasks -Force
if ($sent[-1].text -notlike "*$(Get-Label 'pausedInterrupted')*") {throw 'No interruption notice'}
$snapshot=Get-Content (Join-Path $data 'state.json') -Raw -Encoding UTF8|ConvertFrom-Json
if ($snapshot.lowUsage."pause/$id".turn -ne 'T2') {throw 'Pause notification not persisted'}
$script:pausedTasks=@{}
$count=$sent.Count
Sync-PausedTasks -Force
if ($sent.Count -ne $count -or !$pausedTasks["$id/T2"]) {throw 'Duplicate recovery alert or lost status'}
$script:paused[0].delivery='unknown'
Sync-PausedTasks -Force
if ($sent.Count -ne $count+1 -or $sent[-1].reply_markup -or $sent[-1].text -notlike "*$(Get-Label 'ws_unknown')*") {throw 'No uncertain delivery notice'}
Sync-PausedTasks -Force
if ($sent.Count -ne $count+1) {throw 'Duplicate uncertain delivery notice'}
$script:paused[0].delivery='failed'
Sync-PausedTasks -Force
if ($sent[-1].reply_markup.inline_keyboard[0][0].callback_data -ne 'pa:resume') {throw 'No retry after failure'}
$m.is_topic_message=$false
$m.message_thread_id=1
$m.text='/paused'
Handle-Message $m
if ($sent[-1].message_thread_id -or $sent[-1].chat_id -ne '-10042') {throw 'General routing'}
$script:state.forumChat=''
$script:paused=@(@{thread=$id;turn='T3';title='A';reason='interrupted'})
Sync-PausedTasks -Force
if ($sent[-1].chat_id -ne '123') {throw 'Private routing'}
'PASS pause, resume, notices, restart deduplication, owner, topic and private routes'
