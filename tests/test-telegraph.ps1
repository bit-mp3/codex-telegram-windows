param([string]$Source)
$ErrorActionPreference='Stop'
function Get-CimInstance { @{LastBootUpTime=[DateTime]::Today} }
$data=(New-Item -ItemType Directory -Path (Join-Path $env:TEMP ([guid]::NewGuid().ToString('N')))).FullName
@{codexChatId='123';chatIds=@('123');botToken='fixture';language='ru';allowResume=$true;allowFiles=$true} | ConvertTo-Json | Set-Content "$data/config.json" -Encoding UTF8
. "$Source/Bot.ps1" -DataRoot $data -LibraryOnly
$script:sent=0
function Invoke-Api($Method,$Body){
    if ($Method -eq 'answerCallbackQuery') {return}
    if ($Method -eq 'editMessageText') {$script:last=$Body;return}
    if ($Method -eq 'getChatMember') {return @{status='administrator';can_manage_topics=$true}}
    if ($Method -eq 'sendRichMessage') {
        if ($Body.chat_id -ne -10042 -or $Body.message_thread_id -ne 44) {throw 'Topic'}
        $script:sent++
        $script:card=$Body.rich_message
        return @{message_id=88}
    }
    throw "Unexpected $Method"
}
function Invoke-CodexBridge($Request){
    if ($Request.op -eq 'paused') {return @{ok=$true;items=@()}}
    if ($Request.op -eq 'scan') {return [pscustomobject]@{events=@(@{id=$thread;key="$thread/abc";at=[DateTimeOffset]::UtcNow.ToUnixTimeSeconds();title='Demo';long_result=$true})}}
    if ($Request.op -eq 'full_answer') {
        $script:since=$Request.telegraphSince
        return @{text='summary';next=2000;blocks=@(@{type='paragraph';text=@(@{type='url';url='https://telegra.ph/Test';text='Read'})})}
    }
    throw 'Unexpected request'
}
$msg=@{chat=@{id=123;type='private'};from=@{id=123};message_id=14}
$cb=@{message=$msg;from=@{id=123};id='btn';data='menu:settings'}
Handle-Callback $cb
if ($state.telegraphSince -or ($last|ConvertTo-Json -Depth 9) -notmatch 'menu:telegraph') {throw 'Missing opt-in'}
$cb.data='menu:telegraph'
Handle-Callback $cb
if ($last.text -notlike '*1800*') {throw 'Missing disclosure'}
$cb.data=$last.reply_markup.inline_keyboard[0][0].callback_data
if ($cb.data -notmatch '^menu:telegraph:[a-f0-9]{32}$') {throw 'Bad nonce'}
$cb.from.id=999
Handle-Callback $cb
if ($state.telegraphSince) {throw 'Outsider'}
$cb.from.id=123
Handle-Callback $cb
if ($state.telegraphSince -lt 1000000000000 -or $state.telegraphOwner -ne '123') {throw 'No consent recorded'}
$saved=Get-Content "$data/state.json" -Raw -Encoding UTF8 | ConvertFrom-Json
if ($saved.telegraphSince -ne $state.telegraphSince) {throw 'Not persisted'}
$thread='12345678-1234-1234-1234-123456789abc'
$state.forumChat='-10042'
$state.forumTopics["-10042/$thread"]=@{group='-10042';topic=44;thread=$thread}
Send-CodexNotifications
if ($sent -ne 1 -or $since -ne $saved.telegraphSince -or $card.blocks[-1].text[0].url -ne 'https://telegra.ph/Test' -or
    $state.codexReplies['-10042/44/88'].thread -ne $thread) {throw 'Topic delivery'}
$state.codexSent['testing/page/0']=1
Get-CompleteAnswer 'testing' | Out-Null
if ($since) {throw 'Publication after partial delivery'}
$stale=$cb.data
$cb.data='menu:telegraph:off'
Handle-Callback $cb
$cb.data=$stale
Handle-Callback $cb
Get-CompleteAnswer 'test' | Out-Null
if ($state.telegraphSince -or $since) {throw 'Disabled or stale'}
'PASS Telegraph menu, opt-in, owner, stale buttons, forum, reply route and toggle'
