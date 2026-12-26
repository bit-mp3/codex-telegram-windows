param([string]$Source)
$ErrorActionPreference='Stop'
function Get-CimInstance { @{LastBootUpTime=[DateTime]::Today} }
$data=(New-Item -ItemType Directory -Path (Join-Path $env:TEMP ([guid]::NewGuid().ToString('N')))).FullName
@{codexChatId='123';chatIds=@('123');botToken='777:fixture';language='en';allowResume=$true}|ConvertTo-Json|Set-Content "$data/config.json" -Encoding UTF8
. "$Source/Bot.ps1" -DataRoot $data -LibraryOnly
$script:state.forumChat='-10042'
$script:state.controlGroup='-10042'
$script:thread='11111111-2222-4333-8444-555555555555'
$script:child='11111111-2222-4333-8444-555555555556'
$state.forumTopics["-10042/$thread"]=@{group='-10042';topic=44;thread=$thread}
$script:requests=@()
$script:sent=@()
$script:seq=100
$script:members=2
function Invoke-TelegramTransport($Method,$Body){
    switch($Method){
        getMe {return @{id=777;username='fixture_bot'}}
        getChat {return @{is_forum=$true}}
        getChatMemberCount {return $script:members}
        getChatMember {return @{status='administrator';can_manage_topics=$true}}
        answerCallbackQuery {return}
        createForumTopic {return @{message_thread_id=55}}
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
    if ($Request.op -eq 'resume') {return @{accepted=$true;title='Demo';receipt='123'}}
    if ($Request.op -ne 'workspace') {throw 'Unexpected request'}
    if ($Request.action -eq 'fork') {return @{ok=$true;thread=$child;title='Demo fork'}}
    return @{ok=$true;receipt='compact-20';active=$true;objective='demo';status='active'}
}
$g=@{chat=@{id=-10042;type='supergroup'};from=@{id=123};is_topic_message=$true;message_thread_id=44;message_id=88}
foreach ($cmd in '/plan on','/goal demo','/fork Demo fork','/compact') {
    $g.text=$cmd
    Handle-Message $g
    if ($sent[-1].message_thread_id -ne 44) {throw "Wrong route $cmd"}
}
if ($state.forumTopics["-10042/$child"].topic -ne 55) {throw 'No fork'}
if ($requests.Count -ne 3) {throw 'Ran compact without confirmation'}
$m=$g.Clone();$m.message_id=$seq
$cb=@{message=$m;from=$m.from;id=8;data=$sent[-1].reply_markup.inline_keyboard[0][0].callback_data}
$m.message_thread_id=55
Handle-Callback $cb
if ($requests.Count -ne 3) {throw 'Cross-topic compact'}
$m.message_thread_id=44
Handle-Callback $cb
Handle-Callback $cb
if ($requests.Count -ne 4 -or $requests[-1].action -ne 'compact') {throw 'Compact replay'}
Sync-DeliveryStatus @(@{key='compact-20';status='compacted';thread=$thread})
if ($sent[-1].text -notlike "*$(Get-Label 'ws_compacted')*" -or $state.deliveryStatus.Count) {throw 'No compact receipt'}
$g.text='Hello'
Handle-Message $g
if (!$state.deliveryStatus['123']) {throw 'No prompt receipt'}
Sync-DeliveryStatus @(@{key='123';status='started';thread=$thread})
if ($sent[-1].text -notlike "*$(Get-Label 'ws_started')*") {throw 'No Codex acceptance'}
$g.text='/mirror on'
Handle-Message $g
$batch=@(@{at=$state.mirrorSince+1;key='mirror/demo';thread=$thread;text='from desktop'})
$count=$sent.Count
$script:members=3
Send-MirroredMessages $batch
if ($sent.Count -ne $count) {throw 'Mirror shared with new member'}
$script:members=2
Send-MirroredMessages $batch
Send-MirroredMessages $batch
if ($sent.Count -ne $count+1 -or $sent[-1].message_thread_id -ne 44) {throw 'Wrong mirror destination or duplicate'}
$g.text='/mirror off'
Handle-Message $g
if ($state.mirrorSince) {throw 'Mirror still active'}
$script:tries=0
function Invoke-TelegramTransport($Method,$Body,$SocksPort) {
    $script:tries++
    if ($tries -eq 1) {throw 'Telegram API: Too Many Requests: retry after 1'}
    return 'sent'
}
if ((Invoke-Api sendMessage @{}) -ne 'sent' -or $tries -ne 2) {throw '429 retry'}
'PASS workspace commands, confirmations, prompt delivery receipts, mirror privacy and rate limits'
