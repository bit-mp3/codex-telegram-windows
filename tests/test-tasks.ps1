param([string]$Source)
$ErrorActionPreference='Stop'
$data=(New-Item -ItemType Directory -Path (Join-Path $env:TEMP ([guid]::NewGuid().ToString('N')))).FullName
@{codexChatId='123';chatIds=@('123');botToken='fixture';allowResume=$true;allowFiles=$true;telegramSocksPort=10808} | ConvertTo-Json | Set-Content "$data/config.json" -Encoding UTF8
. "$Source/Bot.ps1" -DataRoot $data -LibraryOnly
$script:ports=@()
function Invoke-TelegramTransport($Method,$Body,$SocksPort){
    $script:ports+=$SocksPort
    if (!$SocksPort) {throw 'Telegram connection failed (28).'}
    return 'ok'
}
try {Invoke-Api sendMessage @{}} catch {}
if ($ports.Count -ne 1) {throw 'Replayed uncertain send'}
$script:preferProxyUntil=[datetime]::MinValue
if ((Invoke-Api getMe @{}) -ne 'ok' -or ($ports -join ',') -ne '0,0,10808') {throw 'Proxy fallback'}
$script:state.forumChat='-10042'
$id='12345678-1234-1234-1234-123456789abc'
$state.forumTopics["-10042/$id"]=@{group='-10042';topic=44;thread=$id}
$script:sent=@()
$script:reqs=@()
function Invoke-Api($Method,$Body,$AlbumPaths){
    if ($Method -eq 'getChatMember') {return @{status='administrator';can_manage_topics=$true}}
    if ($Method -like 'send*') {
        $script:sent+=$Body
        return @{message_id=100+$script:sent.Count}
    }
}
function Invoke-CodexBridge($Request){
    $script:reqs+=@($Request)
    return @{ok=$true;models=@(@{id='sample';name='Model';efforts=@('medium','high')});items=@(@{number=2;due='12:30';text='hello'});keys=@('a','b');png='dGVzdA=='}
}
$m=@{chat=@{id=-10042;type='supergroup'};from=@{id=123};text='/model';is_topic_message=$true;message_thread_id=44;message_id=81}
function Click-Task([int]$index){
    $cb=@{message=@{chat=$m.chat;is_topic_message=$true;message_thread_id=44;message_id=100+$sent.Count};from=$m.from;id='1';data=$sent[-1].reply_markup.inline_keyboard[0][$index].callback_data}
    Handle-Callback $cb
}
Handle-Message $m
Click-Task 0
Click-Task 1
if ($reqs[-1].action -ne 'setmodel' -or $reqs[-1].effort -ne 'high' -or $reqs[-1].thread -ne $id) {throw 'model selection'}
foreach($cmd in 'stop','repeat','archive','unarchive') {
    $m.text="/$cmd"
    Handle-Message $m
    Click-Task 0
    if ($reqs[-1].action -ne $cmd) {throw $cmd}
}
$m.text='/later 30m hello'
Handle-Message $m
if ($reqs[-1].when -ne '30m' -or $reqs[-1].prompt -ne 'hello') {throw 'schedule'}
$m.text='/compare'
Handle-Message $m
if (($sent[-1].media|ConvertFrom-Json).Count -ne 2 -or $sent[-1].message_thread_id -ne 44) {throw 'compare'}
$m.text='/tasks'
Handle-Message $m
if ($sent[-1].text -notmatch '/queue') {throw 'tasks'}
$state.liveSince=1
$sample=@{title='a & b';live=@{model='gpt-6.3-astra';effort='high';elapsed=272;fresh=$true;remaining=120;note='<test>';files=7;added=342;removed=128};steps=@(4,5)}
$card=Format-LiveCard $sample
if ($card -notlike '🟢 <b>a &amp; b</b>*GPT-6.3 Astra &#183; High*▰▰▰▰▰▰▰▰▱▱*80%*4 мин 32 сек · осталось ~2 мин*&lt;test&gt;*Изменено 7 файлов*+342 / −128*') {throw $card}
$kb=Get-LiveKeyboard $sample
if ($kb.inline_keyboard.Count -ne 2 -or $kb.inline_keyboard[1].Count -ne 2) {throw 'keyboard'}
$sample.steps=$null
$sample.live.remaining=$null
if ((Format-LiveCard $sample) -match '%|осталось') {throw 'invented progress'}
$sample.live.elapsed=15
if ((Format-LiveCard $sample) -notlike '*▱▰▱▱▱▱▱▱▱▱*') {throw 'Activity indicator'}
$sample.live.estimate_pct=35
$sample.live.remaining=42
if ((Format-LiveCard $sample) -notlike '*▰▰▰▱▱▱▱▱▱▱*≈35%*осталось ~42 сек*') {throw 'Estimated progress'}
$sample.ended='done'
if ((Format-LiveCard $sample) -notlike '*▰▰▰▰▰▰▰▰▰▰*100%*') {throw 'Final progress'}
if ((Format-LiveCard $sample) -notlike '*Изменено 7 файлов*+342 / −128*') {throw 'Lost file counts at 100%'}
$sample.live.estimated_files=$true
$estimate=Format-LiveCard $sample
if ($estimate -notlike '*≈7 файлов*' -or $estimate -like '*+342*') {throw 'Misleading line totals'}
$sample.ended='aborted'
if ((Format-LiveCard $sample) -like '*100%*') {throw 'Aborted progress'}
$activity=@{id=$id;title='demo';turn='t1';at=100;detail='one'}
Update-DirectActivity $activity
$n=$sent.Count
Update-DirectActivity $activity
if ($sent.Count -ne $n -or !$state.lowUsage["live/$id/t1"].message) {throw 'Live duplicate'}
$activity.ended='done'
Update-DirectActivity $activity
if ($state.lowUsage["live/$id/t1"]) {throw 'Live status remained active'}
$m.from.id=987
$count=$reqs.Count
Handle-Message $m
if ($reqs.Count -ne $count) {throw 'outsider'}
'PASS model, stop, archive, repeat, schedule, comparison, proxy and owner checks'
