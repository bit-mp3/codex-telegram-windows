param([string]$Source)
$ErrorActionPreference='Stop'
$data=(New-Item -ItemType Directory -Path (Join-Path $env:TEMP ([guid]::NewGuid().ToString('N')))).FullName
$env:LOCALAPPDATA=$data
$env:CODEX_HOME=$data
$env:CODEX_THREAD_ID='11111111-2222-4333-8444-555555555555'
$python=(Get-Command python.exe -CommandType Application | Select-Object -First 1).Source
@{codexChatId='123';chatIds=@('123');allowResume=$true;botToken='fixture';python=$python} | ConvertTo-Json | Set-Content "$data/config.json" -Encoding UTF8
$dir=New-Item -ItemType Directory -Path "$data/sessions/2026/01/01" -Force
$log=Join-Path $dir.FullName "rollout-sample-$env:CODEX_THREAD_ID.jsonl"
function Add-Record($Kind,$Payload) {
    @{timestamp=[datetime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ss.fffZ');type=$Kind;payload=$Payload} |
        ConvertTo-Json -Compress -Depth 10 | Add-Content $log -Encoding UTF8
}
Add-Record 'session_meta' @{id=$env:CODEX_THREAD_ID;cwd=$data}
Add-Record 'event_msg' @{type='task_started';turn_id='turn1'}
$questions=@(
    @{title='Choose <A> or B?';options=@('Blue','Red')},
    @{title='Second question';options=@('Long option which will not fit','B')},
    @{title='Free text'},
    @{title='Password';isSecret=$true}
)
Add-Record 'response_item' @{type='function_call';name='request_user_input_async';arguments=(@{questions=$questions}|ConvertTo-Json -Depth 6);call_id='call_1'}
Add-Record 'response_item' @{type='function_call_output';call_id='call_1';output='{"accepted":true}'}
. "$Source/Bot.ps1" -DataRoot $data -LibraryOnly
$script:state.codexSince=[DateTimeOffset]::UtcNow.ToUnixTimeSeconds()-10
$script:messages=@()
$script:cards=@{}
function Invoke-Api($Method,$Body){
    if ($Method -eq 'sendMessage') {
        $script:messages+=$Body
        return @{message_id=$script:messages.Count}
    }
    if ($Method -eq 'answerCallbackQuery') { $script:lastAnswer=$Body.text }
    if ($Method -eq 'editMessageText') {$script:cards[[string]$Body.message_id]=$Body.text}
}
Send-CodexNotifications
Send-CodexNotifications
if ($messages.Count -ne 4 -or $messages[3].reply_markup -or $messages[3].text -match 'Password') {throw 'Secret or duplicate'}
$buttons=($messages[0] | ConvertTo-Json -Depth 8 | ConvertFrom-Json).reply_markup.inline_keyboard[0]
if ($buttons.Count -ne 2 -or $buttons[1].text -ne 'Red' -or $messages[0].text -notlike '*&lt;A&gt;*') {throw 'Choice display'}
if ($messages[1].reply_markup.inline_keyboard[0][0].text -notlike '1 · Long option*' -or $messages[1].reply_markup.inline_keyboard.Count -ne 2) {throw 'Long options'}
$mock=(Get-Item function:Invoke-Api).ScriptBlock
. "$Source/Bot.ps1" -DataRoot $data -LibraryOnly
Set-Item function:Invoke-Api $mock
$chat=@{id=123;type='private'}
$cb=@{from=@{id=456};message=@{chat=$chat;message_id=1};id='q';data=$buttons[1].callback_data}
Handle-Callback $cb
if ($script:lastAnswer) {throw 'Outsider'}
$cb.from.id=123
$cb.message.message_id=2
Handle-Callback $cb
if ($lastAnswer -ne (Get-Label 'questionClosed')) {throw 'Wrong message'}
$cb.message.message_id=1
Handle-Callback $cb
if ($cards['1'] -notlike '*Red*' -or !$state.codexReplies['1'].awaitingReceipt) {throw 'Missing selection or pending state'}
if ($lastAnswer -ne (Get-Label 'answerSending')) {throw "Not accepted $lastAnswer"}
Handle-Callback $cb
if ($lastAnswer -ne (Get-Label 'questionClosed')) {throw 'Duplicate'}
Handle-Message @{chat=$chat;from=@{id=123};text='Custom reply';reply_to_message=@{message_id=2}}
$answer= & $python -B "$Source/codex_bridge.py" --wait-answer 0 | ConvertFrom-Json
if ($answer.replies.Count -ne 2 -or $answer.replies[0].answer -ne 'Red' -or $answer.replies[1].answer -ne 'Custom reply') {throw 'Routing'}
$again= & $python -B "$Source/codex_bridge.py" --wait-answer 0 | ConvertFrom-Json
Sync-QuestionAnswers
if (!$cards['1'].Contains((Get-Label 'answerDelivered')) -or $state.codexReplies['1'].awaitingReceipt -or $cards['2'].Contains('Custom reply')) {throw 'Missing receipt or free text exposed'}
if ($again.status -eq 'answered') {throw 'Repeated answer'}
Add-Record 'event_msg' @{type='task_complete';turn_id='turn1'}
Handle-Message @{chat=$chat;from=@{id=123};text='late';reply_to_message=@{message_id=3}}
if (!$state.codexReplies['3'].answered -or !$state.codexReplies['3'].followup) {throw 'Lost late answer'}
Handle-Message @{chat=$chat;from=@{id=123};text='again';reply_to_message=@{message_id=3}}
if ($messages[-1].text -ne (Get-Label 'questionClosed')) {throw 'Duplicate late answer'}
'PASS: buttons, custom reply, private owner, restart, duplicate, secret, closed question and relay'
$one=$env:CODEX_THREAD_ID
$two='22222222-3333-4444-8555-666666666666'
foreach ($id in @($one,$two)) {
    $log=Join-Path $dir.FullName "rollout-sample-$id.jsonl"
    if ($id -eq $two) {Add-Record 'session_meta' @{id=$id;cwd="$data/other"}}
    Add-Record 'event_msg' @{type='task_started';turn_id='another'}
    Add-Record 'response_item' @{type='function_call';name='request_user_input_async';arguments=(@{questions=@(@{title='Choose now';options=@('Blue','Red')})}|ConvertTo-Json -Depth 6);call_id='call_shared'}
}
$scan=Invoke-CodexBridge @{op='scan';since=0}
$both=@($scan.events|Where-Object prompt -eq 'Choose now')
if($both.Count -ne 2 -or $both[0].qid -eq $both[1].qid){throw 'Cross-chat identity'}
foreach($q in $both){
    $res=Invoke-CodexBridge @{op='answer';thread=$q.id;qid=$q.qid;answer="for-$($q.id)"}
    if(-not $res.accepted){throw 'Cross-chat submit'}
}
foreach($id in @($two,$one)) {
    $env:CODEX_THREAD_ID=$id
    $got=& $python -B "$Source/codex_bridge.py" --wait-answer 0 | ConvertFrom-Json
    if ($got.replies.Count -ne 1 -or $got.replies[0].answer -ne "for-$id"){throw 'Cross-chat answer'}
}
'PASS: identical questions in concurrent chats'
Send-UsageWarnings @(@{key="context/$one";left=3;title='One';at=100},@{key='account/300';minutes=300;left=2;at=101}) '123'
$action=$messages[-2].reply_markup.inline_keyboard[0][0].callback_data
if ($action -ne "fresh:$one" -or $messages[-1].reply_markup) {throw 'Button placement'}
$cb.data=$action
$cb.message.message_id=$messages.Count-1
$script:starts=0
function Invoke-CodexBridge($Request) {
    if($Request.op -ne 'fresh' -or $Request.thread -ne $one){throw 'Wrong target'}
    $script:starts++
    return @{accepted=$true;waiting=$true}
}
$cb.from.id=999
Handle-Callback $cb
$cb.from.id=123
$cb.data="fresh:$two"
Handle-Callback $cb
if ($starts) {throw 'Forged callback'}
$cb.data=$action
Handle-Callback $cb
if ($lastAnswer -ne (Get-Label 'freshWaiting')) {throw 'Not queued'}
Handle-Callback $cb
if ($starts -ne 1) {throw 'Repeated click'}
'PASS: context warning button, owner, thread binding and duplicate clicks'
$script:state.codexReplies=@{'-10042/45/200'=@{qid='test';followup=$true;questionThread=$one;awaitingReceipt=$true}}
$script:state.forumChat='-10042'
$script:state.forumTopics=@{"-10042/$one"=@{topic=46}}
Sync-QuestionAnswers
if($state.codexReplies['-10042/45/200'].awaitingReceipt){throw 'Kept unlinked question'}
'PASS: no follow-up after changing the topic binding'
