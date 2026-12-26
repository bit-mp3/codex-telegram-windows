param([string]$Source)
$ErrorActionPreference='Stop'
function Get-CimInstance { @{LastBootUpTime=[DateTime]::Today} }
$data=(New-Item -ItemType Directory -Path (Join-Path $env:TEMP ([guid]::NewGuid().ToString('N')))).FullName
@{codexChatId='123';chatIds=@('123');botToken='777:fixture';language='en';allowResume=$true} | ConvertTo-Json | Set-Content "$data/config.json" -Encoding UTF8
. "$Source/Bot.ps1" -DataRoot $data -LibraryOnly
$script:state.forumChat='-10042'
$script:state.controlGroup='-10042'
$script:thread='11111111-2222-4333-8444-555555555555'
$state.forumTopics["-10042/$thread"]=@{group='-10042';topic=44;thread=$thread}
$script:reqs=@()
$script:sent=@()
function Invoke-Api($Method,$Body){
    switch($Method){
        getMe {return @{id=777;username='fixture_bot'}}
        getChat {return @{is_forum=$true}}
        getChatMemberCount {return 2}
        getChatMember {return @{status='administrator';can_manage_topics=$true}}
        answerCallbackQuery {return}
        editMessageReplyMarkup {return}
        sendMessage {
            $script:sent+=@($Body)
            return @{message_id=($script:sent.Count+100)}
        }
        default {throw "Unexpected $Method"}
    }
}
function Invoke-CodexBridge($Request){
    if ($Request.op -ne 'native') {throw 'Unexpected request'}
    $script:reqs+=@($Request)
    return @{ok=$true;enabled=$Request.action -eq 'on'}
}
$dm=@{chat=@{id=123;type='private'};from=@{id=123};message_id=88;text='/approvals on'}
$group=@{chat=@{id=-10042;type='supergroup'};from=@{id=123};message_id=89;message_thread_id=44;is_topic_message=$true;text='/approvals on'}
Handle-Message $group
if ($reqs.Count -or $sent[-1].message_thread_id -ne 44) {throw 'Group settings change'}
Handle-Message $dm
if ($reqs.Count -ne 1 -or $reqs[0].action -ne 'on' -or !$reqs[0].private) {throw 'Private opt-in'}
$state.disabledCommands=@('approvals')
Handle-Message $dm
if ($reqs.Count -ne 1) {throw 'Disabled setting bypass'}
$state.disabledCommands=@()
$script:sent=@()
$script:reqs=@()
$cards=@(@{kind='question';nonce=('a'*32);thread=$thread;text='<choice>';options=@('A','B')},
         @{kind='command';nonce=('b'*32);thread=$thread;text='example';owner='123'},
         @{kind='question';nonce=('c'*32);thread=$thread;text='Other?';options=@()})
Send-NativeInteractions $cards
Send-NativeInteractions $cards
if ($sent.Count -ne 3 -or $sent[0].message_thread_id -ne 44 -or $sent[0].text -notlike '*&lt;choice&gt;*' -or
    $sent[0].reply_markup.inline_keyboard[0].Count -ne 2 -or $sent[1].chat_id -ne 123 -or $sent[1].message_thread_id -or
    !$sent[1].protect_content -or $sent[2].reply_markup) {throw 'Card routing'}
function Press($Msg,$Mid,$Choice,$User=123){
    $msgCopy=$Msg.Clone();$msgCopy.message_id=$Mid
    Handle-Callback @{id='abc';data=$Choice;message=$msgCopy;from=@{id=$User}}
}
$key=$sent[0].reply_markup.inline_keyboard[0][1].callback_data
$other=$group.Clone();$other.message_thread_id=45
Press $other 101 $key
Press $group 101 $key 456
Press $group 103 $key
if ($reqs.Count) {throw 'Unauthorized choice'}
Press $group 101 $key
Press $group 101 $key
if ($reqs.Count -ne 1 -or $reqs[0].choice -ne 1 -or $reqs[0].private) {throw 'Question delivery'}
$key=$sent[1].reply_markup.inline_keyboard[0][0].callback_data
Press $group 102 $key
$dm.reply_to_message=@{message_id=102}
$dm.text='accept'
Handle-Message $dm
if ($reqs.Count -ne 1) {throw 'Text or group approval'}
Press $dm 102 $key
Press $dm 102 $key
if ($reqs.Count -ne 2 -or $reqs[1].choice -ne 'accept' -or !$reqs[1].private) {throw 'One-time approval'}
$group.reply_to_message=@{message_id=103}
$group.text='my answer'
Handle-Message $group
if ($reqs.Count -ne 3 -or $reqs[-1].text -ne 'my answer' -or $reqs[-1].choice -ne 'text') {throw 'Free reply'}
$dm.text='/approvals off'
Handle-Message $dm
if ($reqs[-1].action -ne 'off') {throw 'Opt-out'}
'PASS native cards, buttons, owner, topic, private opt-in, free reply and no replay'
