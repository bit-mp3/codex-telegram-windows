param([string]$Source)
$ErrorActionPreference='Stop'
$data=(New-Item -ItemType Directory -Path (Join-Path $env:TEMP ([guid]::NewGuid().ToString('N')))).FullName
@{codexChatId='123';chatIds=@('123');botToken='fixture';allowResume=$true;allowFiles=$true} | ConvertTo-Json | Set-Content "$data/config.json" -Encoding UTF8
. "$Source/Bot.ps1" -DataRoot $data -LibraryOnly
$script:state.forumChat='-10042'
$script:state.forumTopics['-10042/a']=@{group='-10042';topic=44;thread='a'}
$script:sent=@()
$script:requests=@()
$script:errors=@()
function Invoke-Api($Method,$Body){
    switch($Method){
        getMe {return @{id=10;username='CodexNoti_Bot'}}
        getChatMember {return @{status='administrator';can_manage_topics=$true}}
        answerCallbackQuery {return}
        default {$script:sent+=@($Body);return @{message_id=100+$script:sent.Count}}
    }
}
function Invoke-CodexBridge($Request){
    $script:requests+=@($Request)
    return @{accepted=$true;title='demo';pages=@('progress');threads=@(@{id='a';title='Test'})}
}
function Copy-TelegramFileToCodex($Item,$Thread){if ($Thread -ne 'a') {throw 'bad thread'}}
function Get-StatusText {throw 'PC details must stay private'}
function Check-Last($Label,$Topic) {
    if (!$script:sent.Count -or $sent[-1].chat_id -ne '-10042' -or $sent[-1].message_thread_id -ne $Topic) {$script:errors+=$Label}
    $script:sent=@()
}
$g=@{id=-10042;type='supergroup'}
$m=@{chat=$g;from=@{id=123};text='/status@CodexNoti_Bot';message_id=50}
Handle-Message $m
Check-Last 'General status' $null
$m.message_thread_id=44
$m.is_topic_message=$true
Handle-Message $m
Check-Last 'topic status' 44
$m.text=$null
$m.photo=@(@{file_id='demo';file_size=10})
Handle-Message $m
Check-Last 'photo route' 44
if ($requests[-1].thread -ne 'a') {$script:errors+='photo missing'}
$m.media_group_id='batch'
$m.message_id++
Handle-Message $m
$m.message_id++
Handle-Message $m
foreach ($batch in $state.incoming.Values) {$batch.at-=5}
Flush-CodexFiles
Check-Last 'album route' 44
if ($requests[-1].uploads.Count -ne 2) {$script:errors+='album missing'}
$m.photo=$null
$m.media_group_id=$null
$m.voice=@{file_id='fixture';duration=130}
Handle-Message $m
Check-Last 'voice route' 44
$m.voice=$null
foreach ($cmd in '/active','/progress','/codex','/menu','/help','/start','/preview','/voice','/apps','/screenshot','/shutdown') {
    $m.text=$cmd
    Handle-Message $m
    Check-Last $cmd 44
}
$cb=@{id='sample';from=@{id=123};message=@{chat=$g;is_topic_message=$true;message_thread_id=44;message_id=88};data='fr:active'}
Handle-Callback $cb
if ($sent[-1].reply_markup.inline_keyboard[0][0].callback_data -ne 'active:0') {throw 'No refresh'}
Check-Last 'active button' 44
$cb.data='active:0'
Handle-Callback $cb
if ($sent[-1].message_id -ne 88 -or $sent[-1].chat_id -ne '-10042') {throw 'refresh edited wrong message'}
$script:sent=@()
$cb.data='fr:codex'
Handle-Callback $cb
Check-Last 'recent button' 44
$cb.from.id=999
Handle-Callback $cb
$badRoute=$false
try {
    & { $topicRoute=@{group='-10042';topic=$null};Send-TopicText '-10042' 'blocked' }
} catch {$badRoute=$true}
if (!$badRoute -or $sent.Count) {throw 'Invalid topic leaked to General'}
$m.text='/status@AnotherBot'
Handle-Message $m
$m.from.id=999
$m.text='/status'
Handle-Message $m
if ($sent.Count) {throw 'Wrong recipient'}
if ($script:errors.Count) {throw ($script:errors -join ', ')}
'PASS forum commands, General, direct photo, album, voice, privacy, sender and bot suffix'
