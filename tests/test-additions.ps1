param([string]$Source)
$ErrorActionPreference='Stop'
$data=(New-Item -ItemType Directory -Path (Join-Path $env:TEMP ([guid]::NewGuid().ToString('N')))).FullName
@{codexChatId='123';chatIds=@('123');botToken='fixture';allowResume=$true;language='ru'} | ConvertTo-Json | Set-Content "$data/config.json" -Encoding UTF8
. "$Source/Bot.ps1" -DataRoot $data -LibraryOnly
$script:state.forumChat='-10042'
$id='12345678-1234-1234-1234-123456789abc'
$state.forumTopics["-10042/$id"]=@{group='-10042';topic=44;thread=$id;progress=11;turn='T'}
$state.codexReplies['11']=@{thread=$id}
$script:sent=@()
$script:reqs=@()
$script:immediate=$true
function Invoke-Api($Method,$Body){
    switch($Method){
        getChatMember {return @{status='administrator';can_manage_topics=$true}}
        sendMessage {$script:sent+=@($Body);return @{message_id=100+$script:sent.Count}}
        editMessageText {$script:lastEdit=$Body}
    }
}
function Invoke-CodexBridge($Request){
    $script:reqs+=@($Request)
    if ($Request.op -eq 'resume' -or $Request.action -eq 'add') {
        return @{chooseDelivery=$true;thread=$Request.thread;turn='T';immediate=$script:immediate}
    }
    if ($Request.action -notin 'after','steer') {throw 'Unexpected request'}
    return @{ok=$true}
}
$m=@{chat=@{id=-10042;type='supergroup'};from=@{id=123};text='More';is_topic_message=$true;message_thread_id=44;message_id=81}
function New-TestClick($Action){
    $rows=$script:sent[-1].reply_markup.inline_keyboard
    $button=@($rows | ForEach-Object {$_[0].callback_data} | Where-Object {$_ -like "dl:*/$Action"})
    if ($button.Count -ne 1) {throw "Missing action $Action"}
    return @{message=@{chat=$m.chat;is_topic_message=$m.is_topic_message;message_thread_id=$m.message_thread_id;message_id=100+$script:sent.Count};from=$m.from;id='1';data=$button[0]}
}
Handle-Message $m
if ($reqs.Count -ne 1 -or $sent.Count -ne 1 -or $sent[0].message_thread_id -ne 44) {throw 'Direct'}
$cb=New-TestClick 'steer'
$cb.from=@{id=456}
Handle-Callback $cb
$cb.from=$m.from
$cb.message.message_thread_id=45
Handle-Callback $cb
$cb.message.message_thread_id=44
$cb.message.message_id=102
Handle-Callback $cb
if ($reqs.Count -ne 1) {throw 'Invalid callback accepted'}
$cb.message.message_id=101
Handle-Callback $cb
Handle-Callback $cb
if ($reqs.Count -ne 2 -or $reqs[-1].action -ne 'steer' -or $reqs[-1].message -ne $reqs[0].message -or $reqs[-1].prompt -ne 'More' -or $reqs[-1].turn -ne 'T') {throw 'Steer/replay'}
$m.message_id=82
$m.reply_to_message=@{message_id=11}
$script:immediate=$false
Handle-Message $m
if ($reqs.Count -ne 3 -or $sent[-1].reply_markup.inline_keyboard.Count -ne 3) {throw 'Expected both delivery choices and cancel'}
$cb=New-TestClick 'after'
$original=$cb.data
$null=New-TestClick 'steer'
$cb.data=$original.Replace('/after','/invalid')
Handle-Callback $cb
if ($reqs.Count -ne 3) {throw 'Fake steer'}
$cb.data=$original
Handle-Callback $cb
if ($reqs[-1].action -ne 'after') {throw 'After'}
$m.text='/add please'
$m.message_id=83
Handle-Message $m
if ($reqs[-1].action -ne 'add' -or $reqs[-1].prompt -ne 'please') {throw 'Add command'}
$cb=New-TestClick 'cancel'
Handle-Callback $cb
if ($reqs.Count -ne 5 -or $script:deliveryChoices.Count) {throw 'Cancel'}
$m.chat=@{id=123;type='private'}
$m.is_topic_message=$false
$m.message_thread_id=$null
$m.text='private'
$m.message_id=84
Handle-Message $m
$cb=New-TestClick 'after'
if ($sent[-1].chat_id -ne '123') {throw 'Wrong private route'}
foreach ($pick in $script:deliveryChoices.Values) {$pick.until=[datetime]::UtcNow.AddMinutes(-1)}
Handle-Callback $cb
Clear-DeliveryChoices
if ($reqs.Count -ne 6 -or $script:deliveryChoices.Count) {throw 'Expired'}
$m.message_id=85
Handle-Message $m
Handle-Callback (New-TestClick 'after')
if ($reqs[-1].action -ne 'after' -or $reqs[-1].message -ne '85') {throw 'Private'}
'PASS active additions, routing, replay, expiry, cancellation and authorization'

$m.chat=@{id=-10042;type='supergroup'}
$m.is_topic_message=$true
$m.message_thread_id=44
$m.message_id=86
Handle-Callback @{message=@{chat=$m.chat;is_topic_message=$true;message_thread_id=44;message_id=11};from=$m.from;id='1';data='live:add'}
$m.reply_to_message=@{message_id=100+$script:sent.Count}
$m.text='tip reply'
$script:immediate=$true
Handle-Message $m
if ($reqs[-1].prompt -ne 'tip reply' -or $reqs[-1].thread -ne $id) {throw 'Lost reply to addition tip'}
$click=New-TestClick 'steer'
function Invoke-CodexBridge($Request) {
    if ($Request.action -eq 'steer') {return @{ok=$true;pending='post1'}}
    if ($Request.op -eq 'answer_status' -and $Request.pending[0].addition) {return @{states=@{post1='delivered'}}}
    throw 'Wrong operation'
}
Handle-Callback $click
if ($lastEdit.text -ne (Get-Label 'desktopPending')) {throw 'Premature receipt'}
Sync-QuestionAnswers
if ($lastEdit.text -ne (Get-Label 'deliverySent') -or $lastEdit.chat_id -ne -10042 -or $lastEdit.message_id -ne $click.message.message_id) {throw 'No receipt'}
'PASS progress reply without fake binding, tip reply and desktop receipt'

$script:order=@()
$script:denied=$true
function Invoke-Api($Method,$Body){
    $script:order+=$Method
    if($Method -eq 'getChatMember'){
        if ($script:denied) {throw 'fixture unavailable'}
        return @{status='administrator';can_manage_topics=$true}
    }
    if ($Method -eq 'editMessageText') {$script:lastEdit=$Body}
}
function Send-Text($ChatId,$Text){$script:notice=$Text}
function Invoke-CodexBridge($Request){
    $script:order+=$Request.op
    if ($Request.thread -ne $id -or $Request.choice -ne 1) {throw 'Wrong question destination'}
    return @{accepted=$true;answer='Blue';delivered=$true}
}
$qid='b'*32
$state.codexReplies['-10042/44/19']=@{questionThread=$id;qid=$qid;prompt='Which?';title='Test'}
$cb=@{message=@{chat=$m.chat;is_topic_message=$true;message_thread_id=44;message_id=19};from=$m.from;id='1';data="qa:$qid`:1"}
Handle-Callback $cb
if (($order -join ',') -ne 'answerCallbackQuery,getChatMember' -or !$notice) {throw 'Rights failure'}
$script:denied=$false
$script:order=@()
Handle-Callback $cb
if (($order -join ',') -ne 'answerCallbackQuery,getChatMember,getChatMember,answer,editMessageText' -or $lastEdit.text -notlike '*Blue*') {throw "Question ack order $order"}
'PASS group question responds before network checks, fails closed and supports retry'

function Copy-TelegramFileToCodex {}
function Invoke-Api($Method,$Body){
    if($Method -eq 'sendMessage') {$script:sent+=@($Body);return @{message_id=100+$script:sent.Count}}
    if($Method -eq 'getChatMember'){return @{status='administrator';can_manage_topics=$true}}
    if($Method -eq 'editMessageText') {$script:lastEdit=$Body}
}
function Invoke-CodexBridge($Request){
    $script:reqs+=@($Request)
    if ($Request.op -eq 'resume') {return @{chooseDelivery=$true;thread=$Request.thread;turn='T';immediate=$true}}
    if ($Request.action -eq 'steer'){return @{notSent=$true;state='unclaimed'}}
    if ($Request.action -eq 'after'){return @{ok=$true}}
    throw 'Unexpected operation'
}
$topicRoute=@{group='-10042';topic=44}
$state.codexReplies['-10042/44/11']=@{thread=$id}
Submit-CodexFiles @(@{parent=11;id=92;size=1},@{parent=11;id=91;size=9})
$click=New-TestClick 'steer'
Handle-Callback $click
if (($reqs[-1].uploads -join ',') -ne '91,92' -or $reqs[-1].prompt -or $reqs[-1].action -ne 'steer' -or
    $lastEdit.text -ne (Get-Label 'deliveryLaterOnly')) {throw 'Upload retry lost sorted references or claimed delivery'}
Handle-Callback (New-TestClick 'after')
if ($reqs[-1].action -ne 'after' -or ($reqs[-1].uploads -join ',') -ne '91,92') {throw 'After lost attachments'}
'PASS attachment additions, unclaimed worker draft and safe retry'
function Invoke-Api($Method,$Body){throw 'Telegram API: Too Many Requests: retry after 12'}
if ((Submit-CodexPrompt $id 'test' '8181') -ne (Get-Label 'choiceFailed')) {throw 'Keyboard error attributed to Windows'}
function Invoke-CodexBridge($Request){throw 'Codex owner session or capture helper is unavailable.'}
if ((Submit-CodexPrompt $id 'test' '8182') -ne (Get-Label 'bridgeOffline')) {throw 'No helper status'}
function Invoke-CodexBridge($Request){throw 'Codex bridge disconnected.'}
if ((Submit-CodexPrompt $id 'test' '8183') -ne (Get-Label 'ws_unknown')) {throw 'Unconfirmed delivery must not trigger a retry'}
'PASS Telegram keyboard, missing helper and uncertain delivery get distinct messages'
