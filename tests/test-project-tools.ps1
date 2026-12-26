param([string]$Source)
$ErrorActionPreference='Stop'
. "$Source/ProjectTools.ps1"
. "$Source/Providers.ps1"
$script:config=@{codexChatId='123';allowFiles=$true;allowResume=$true}
$script:state=@{forumChat='-10042';codexReplies=@{};forumTopics=@{}}
$script:uiLanguage='ru'
$script:allowed=$true
$script:sent=@()
$script:reqs=@()
$script:mid=500
$script:disabled='none'
$script:ack=''
function Test-BotCommand($Name) {return ($script:disabled -ne $Name)}
function Get-ControlDestination {if ($script:allowed) {'-10042'} else {'123'}}
function Get-RouteKey($Id) {if ($topicRoute) {return "$($topicRoute.group)/$($topicRoute.topic)/$Id"};return [string]$Id}
function Get-Label($Key) {$Key}
function Get-ForumBotName {'fixture_bot'}
function Save-State {}
function Get-CommandRoute {$topicRoute}
function Get-TopicBinding {return $null}
function Get-ForumJobId {'177'}
function Assert-ForumRights {}
function Show-TopicModels($Message,$Text) {$script:codexPrompt=$Text}
function Invoke-Api($Method,$Body){
    if ($Method -eq 'answerCallbackQuery') {$script:ack=$Body.text;return}
    if ($Method -eq 'createForumTopic') {
        if ($Body.chat_id -ne '-10042') {throw 'Wrong target'}
        return @{message_thread_id=55}
    }
    if ($Method -ne 'editMessageText') {throw $Method}
    if ($topicRoute -and $Body.chat_id -ne $topicRoute.group) {throw 'Wrong edit scope'}
    $script:sent+=@($Body)
}
function Invoke-TopicApi($Method,$Body){
    if ($Method -ne 'sendMessage') {throw $Method}
    $script:mid++
    $script:sent+=@($Body)
    return @{message_id=$script:mid}
}
function Send-TopicText($Owner,$Text) {$script:sent+=@(@{text=$Text})}
function Invoke-CodexBridge($Request){
    $script:reqs+=@($Request)
    if ($Request.op -eq 'provider') {return @{status='accepted';thread='claude/'+('a'*32)}}
    if ($Request.op -ne 'project_tools') {throw 'Unexpected operation'}
    switch ($Request.action) {
        list {return @{items=@(@{name='Test';id='fixture'})}}
        select {return @{name='Test';ok=$true;launch=$Request.launch}}
        clear {return @{ok=$true}}
        tree {return @{name='Test';id='fixture';items=@(@{name='hello.py';path='hello.py';directory=$false})}}
        read {return @{text='content';page=0;pages=2;id='fixture'}}
        diff {return @{text='diff';page=0;pages=1;id='fixture'}}
        usage {return @{limits=@(@{at=100;left=50;reset=1000;minutes=300});contexts=@(@{title='Chat';left=33;at=100})}}
        agents {return @{agents=@{codex=$true;claude=$true;gemini=$false}}}
        doctor {return @{agents=@{codex=$true;claude=$true;gemini=$false};python='3.11';hook='recent';logs=$true;scan=100}}
        default {throw 'Unexpected request'}
    }
}
$sender=@{id=123}
$dm=@{from=$sender;chat=@{id=123;type='private'};message_id=11}
$group=@{from=$sender;chat=@{id=-10042;type='supergroup'};message_id=12;message_thread_id=33;is_topic_message=$true}
function Issue($Msg,$Name) {
    $msg.text="/$Name@fixture_bot"
    $before=$sent.Count
    if (!(Handle-ProjectCommand $Msg $null) -or $sent.Count -eq $before) {throw "$Name did not answer"}
    if (!$sent[-1].text -or $sent[-1].text -match 'Недоступно') {throw "Unexpected $Name reply"}
}
function Click($Msg,$Number,$Key=$null,$Id=$script:mid) {
    $copy=$Msg.Clone();$copy.message_id=$Id
    if (!$Key) {$Key=$sent[-1].reply_markup.inline_keyboard[$Number][0].callback_data}
    if (!(Handle-ProjectCallback @{message=$copy;from=$Msg.from;id=10;data=$Key} $null)) {throw 'Unrecognised callback'}
}
foreach ($m in $dm,$group) {
    $topicRoute=if ($m.chat.type -eq 'supergroup') {@{group='-10042';topic=33}} else {$null}
    Issue $m 'project'
    Click $m 0
    if ($reqs[-1].action -ne 'list') {throw 'Saved without confirmation'}
    Click $m 0
    if ($reqs[-1].action -ne 'select' -or $reqs[-1].launch -ne [bool]$topicRoute -or $reqs[-1].group -ne $m.chat.id) {throw 'Selection scope'}
    Issue $m 'projects'
    Click $m 1
    if ($reqs[-1].action -ne 'clear') {throw 'Clear failed'}
    Issue $m 'tree'
    Click $m 0
    if ($sent[-1].text -notlike '*content*' -or $reqs[-1].path -ne 'hello.py') {throw 'Reading failed'}
    Click $m 0
    if ($reqs[-1].page -ne 1) {throw 'Page failed'}
    Issue $m 'diff'
    Click $m 0
    if ($reqs[-1].action -ne 'diff') {throw 'Diff failed'}
    Issue $m 'usage'
    if ($sent[-1].text -notlike '*50%*Chat*33%*') {throw 'Usage failed'}
    Issue $m 'doctor'
    if ($sent[-1].text -notlike '*3.11*PostToolUse*') {throw 'Doctor failed'}
    Issue $m 'agents'
    if ($sent[-1].reply_markup.inline_keyboard.Count -ne 2) {throw 'Agent count'}
    Click $m 1
    $prompt=$m.Clone();$prompt.message_id=15;$prompt.text='test'
    if (Invoke-SelectedAgent $prompt $null) {throw 'Unrelated text intercepted'}
    $prompt.reply_to_message=@{message_id=$mid}
    if (!(Invoke-SelectedAgent $prompt $null) -or $reqs[-1].source -ne 'claude' -or $reqs[-1].prompt -ne 'test' -or $reqs[-1].thread) {throw 'Wrong agent'}
    if (Invoke-SelectedAgent $prompt $null) {throw 'Replayed choice'}
}
Issue $group 'agents'
Click $group 0
$prompt.reply_to_message.message_id=$mid
if (!(Invoke-SelectedAgent $prompt $null) -or $codexPrompt -ne 'test') {throw 'Codex picker'}
$topicRoute=@{group='-10042';general=$true}
Issue $group 'agents'
Click $group 0
if (!$script:agentPrompts["-10042/55/$mid"] -or !$topicRoute.general) {throw 'New agent topic lost'}
$topicRoute=@{group='-10042';topic=33}
Issue $group 'tree'
$key=$sent[-1].reply_markup.inline_keyboard[0][0].callback_data
$n=$reqs.Count
$topicRoute.topic=44
Click $group 0 $key
$topicRoute.topic=33
$script:disabled='read'
Click $group 0 $key
$script:disabled='none'
$script:allowed=$false
Click $group 0 $key
$script:allowed=$true
$foreign=$group.Clone();$foreign.from=@{id=456}
Click $foreign 0 $key
Click $group 0 $key 123
$script:projectMenus[($key -split '[:/]')[1]].until=[datetime]::MinValue
Click $group 0 $key
if ($reqs.Count -ne $n -or $ack -ne 'expired') {throw 'Rejected choice called backend'}
$script:config.allowFiles=$false
[void](Handle-ProjectCommand $group $null)
if ($reqs.Count -ne $n) {throw 'File access bypass'}
'PASS project selection, explicit confirmation, owner, topic, callbacks, usage and isolated agent reply'
