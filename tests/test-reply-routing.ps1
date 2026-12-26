param([string]$Source)
$ErrorActionPreference='Stop'
$data=(New-Item -ItemType Directory -Path (Join-Path $env:TEMP ([guid]::NewGuid().ToString('N')))).FullName
@{codexChatId='123';chatIds=@('123');botToken='fixture';allowResume=$true;language='ru'} | ConvertTo-Json | Set-Content "$data/config.json" -Encoding UTF8
. "$Source/Bot.ps1" -DataRoot $data -LibraryOnly
$script:state.forumChat='-10042'
$id='12345678-1234-1234-1234-123456789abc'
$other='22345678-1234-1234-1234-123456789abc'
$state.forumTopics["-10042/$id"]=@{group='-10042';topic=44;thread=$id;progress=11;turn='T'}
$state.forumTopics["-10042/$other"]=@{group='-10042';topic=45;thread=$other}
$state.codexReplies['-10042/45/42']=@{thread=$other}
$script:sent=@()
$script:reqs=@()
function Invoke-Api($Method,$Body){
    switch($Method){
        getMe {return @{username='fixture_bot'}}
        getChatMember {return @{status='administrator';can_manage_topics=$true}}
        sendMessage {$script:sent+=@($Body);return @{message_id=1000+$script:sent.Count}}
    }
}
function Invoke-CodexBridge($Request){
    $script:reqs+=@($Request)
    if ($script:busy) {return @{chooseDelivery=$true;thread=$id;turn='T';immediate=$true}}
    return @{accepted=$true;title='demo'}
}
function Copy-TelegramFileToCodex($Item,$Thread){if ($Thread -ne $id){throw 'bad thread'}}
function Start-VoiceReply($Message){$script:voiceThread=$script:state.codexReplies[(Get-RouteKey $Message.reply_to_message.message_id)].thread}
$group=@{id=-10042;type='supergroup'}
$m=@{chat=$group;from=@{id=123};text='direct';is_topic_message=$true;message_thread_id=44;message_id=101}
Handle-Message $m
if ($reqs.Count -ne 1 -or $reqs[0].thread -ne $id) {throw 'Direct failed'}
$m.message_id++
$m.text='follow up'
$m.reply_to_message=@{message_id=98;chat=$group;message_thread_id=44;from=$m.from;text='do not relay quoted text'}
Handle-Message $m
if ($reqs.Count -ne 2 -or $reqs[-1].prompt -ne 'follow up' -or $reqs[-1].thread -ne $id) {throw 'Reply to own message was lost'}
if ($reqs[0].message -eq $reqs[1].message -or $sent[-1].message_thread_id -ne 44) {throw 'Job identity or route'}
$m.message_id++
$m.reply_to_message=@{message_id=97;from=@{is_bot=$true;id=5}}
$script:busy=$true
Handle-Message $m
$script:busy=$false
if ($reqs.Count -ne 3 -or $sent[-1].reply_markup.inline_keyboard[0][0].callback_data -notlike 'dl:*/steer') {throw 'Missing busy reply'}
foreach ($bad in @(@{message_id=42},@{message_id=97;message_thread_id=45},@{message_id=97;chat=@{id=-200}})) {
    $m.message_id++
    $m.reply_to_message=$bad
    Handle-Message $m
}
$m.reply_to_message=@{message_id=97}
$m.message_id++
$m.from.id=987
Handle-Message $m
$m.from.id=123
$m.message_thread_id=66
Handle-Message $m
$m.message_thread_id=44
if ($reqs.Count -ne 3) {throw 'Unsafe routing'}
$m.message_id++
$m.text=$null
$m.voice=@{file_id='voice'}
Handle-Message $m
if($voiceThread -ne $id){throw 'Voice reply lost'}
$m.voice=$null
$m.message_id++
$m.photo=@(@{file_id='demo';file_size=10})
$m.caption='picture'
Handle-Message $m
if ($reqs.Count -ne 4 -or !$reqs[-1].uploads -or $reqs[-1].thread -ne $id) {throw 'Photo reply lost'}
$m.photo=$null
$m.message_id++
$state.codexReplies['-10042/44/88']=@{questionThread=$id;qid=('a'*32);prompt='Pick one'}
$m.reply_to_message=@{message_id=88}
$m.text='preference'
Handle-Message $m
if ($reqs.Count -ne 5 -or $reqs[-1].op -ne 'answer') {throw 'Question treated as a prompt'}
'PASS same topic, personal reply, busy reply, voice, file, question, sender and topic isolation'
$dm=@{from=@{id=123};chat=@{id=123;type='private'};message_id=200;text="/codex $id start"}
Handle-Message $dm
$ack=1000+$sent.Count
if($reqs.Count -ne 6 -or $reqs[-1].thread -ne $id){throw 'Initial DM'}
foreach($parent in @($ack,200)){
    $dm.message_id++
    $dm.text="again $parent"
    $dm.reply_to_message=@{message_id=$parent}
    Handle-Message $dm
    if($reqs[-1].prompt -ne $dm.text -or $reqs[-1].thread -ne $id){throw 'Lost DM reply'}
}
$dm.message_id++
$dm.reply_to_message=@{message_id=90909}
Handle-Message $dm
if($reqs.Count -ne 8){throw 'Unknown private reply guessed'}
'PASS private reply chains and no implicit target'
