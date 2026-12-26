param([string]$Source)
$ErrorActionPreference='Stop'
. "$Source/Language.ps1"
. "$Source/Topics.ps1"
. "$Source/Forum.ps1"
$script:config=@{codexChatId='123';botToken='777:fixture';allowResume=$true}
$script:state=@{forumChat='-10042';forumSince=1;topicStarts=@{};forumTopics=@{};codexReplies=@{};lowUsage=@{}}
$script:modelPicks=@{};$script:pausedTasks=@{};$script:sent=@();$script:edits=@();$script:requests=@()
$script:thread='11111111-2222-4333-8444-555555555555'
$script:other='22222222-2222-4333-8444-555555555555'
$script:members=2
function Get-MacLabel($Key,$Template) {return $Template}
function Invoke-SelectedAgent {return $false}
function Handle-TaskMessage($Message,$Binding) {return Handle-TopicCommand $Message $Binding}
function Handle-TaskCallback {return $false}
function Save-State {}
function Test-BotCommand {return $true}
function Get-ControlDestination {if ($script:members -eq 2) {return '-10042'};return '123'}
function Write-Log {}
function Invoke-Api($Method,$Body) {
    switch ($Method) {
        'answerCallbackQuery' {return}
        'getChatMember' {return @{status='administrator';can_manage_topics=$true}}
        'editForumTopic' {
            if ($script:throttled) {throw 'retry after 21'}
            if ($Body.name.Length -gt 128) {throw 'Telegram title limit'}
            $script:edits+=@($Body)
            return $true
        }
        'sendMessage' {$script:sent+=@($Body);return @{message_id=1000+$sent.Count}}
        'editMessageText' {return $true}
        default {throw "Unexpected method $Method"}
    }
}
function Invoke-CodexBridge($Request) {
    $script:requests+=@($Request)
    switch ($Request.op) {
        'models' {return @{models=@(@{id='sample';name='Model'})}}
        'new_topic' {return @{thread=$script:thread}}
        'rename_thread' {return @{ok=$true}}
        'attachable' {return @{threads=@(@{id=$script:thread;title='Bound'},@{id=$script:other;title='Other'})}}
        default {throw "Unexpected bridge $($Request.op)"}
    }
}
$g=@{id=-10042;type='supergroup'}
$user=@{id=123}
$m=@{chat=$g;from=$user;message_id=44;forum_topic_created=@{name='Blue'} }
Handle-ForumMessage $m
if ($state.lowUsage['topicName/-10042/44'].title -ne 'Blue') {throw 'Creation not recorded'}
$m=@{chat=$g;from=$user;message_id=48;message_thread_id=44;is_topic_message=$true;text='prompt'}
Handle-ForumMessage $m
$cb=@{message=@{chat=$g;message_id=1001;message_thread_id=44;is_topic_message=$true};from=$user;id='1';data=$sent[-1].reply_markup.inline_keyboard[0][0].callback_data}
Handle-ForumCallback $cb
if ($requests[-1].title -ne 'Blue' -or $requests[-1].topic -ne 44 -or $requests[-1].group -ne '-10042' -or !$requests[-1].projectAllowed) {throw 'Creation lost topic title'}
$key="-10042/$thread"
$route=$state.forumTopics[$key]=($state.forumTopics[$key]|ConvertTo-Json|ConvertFrom-Json)
$now=[DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
$item=@{id=$thread;turn='T';started=$now-1000;at=$now;live=@{fresh=$true;estimate_pct=41}}
$snapshot=[pscustomobject]@{threadNames=@{$thread='Blue'};activity=@($item);events=@()}
Sync-TopicLifecycle $snapshot
if ($edits.Count -ne 1 -or $edits[-1].name -ne '🟢 Blue') {throw 'No live status'}
$item.live.estimate_pct=42
$script:topicNextEdit=0
Sync-TopicLifecycle $snapshot
$route.nameAt=$now-600
$script:topicNextEdit=0
$item.live.estimate_pct=87
Sync-TopicLifecycle $snapshot
if ($edits.Count -ne 1) {throw 'Percentage renamed a topic'}
$edit=@{chat=$g;from=$user;message_id=50;message_thread_id=44;is_topic_message=$true;forum_topic_edited=@{name='🟢 Red'}}
Handle-ForumMessage $edit
if ($requests[-1].title -ne 'Red' -or $requests[-1].op -ne 'rename_thread') {throw 'Manual edit was not propagated'}
Sync-TopicLifecycle $snapshot
if ($route.baseName -ne 'Red') {throw 'Old index clobbered an edit'}
$snapshot.threadNames[$thread]='Red'
Sync-TopicLifecycle $snapshot
$snapshot.threadNames[$thread]='Green'
$script:topicNextEdit=0
Sync-TopicLifecycle $snapshot
if ($edits[-1].name -ne '🟢 Green') {throw 'Codex rename failed'}
$before=$requests.Count
$edit.forum_topic_edited.name=$edits[-1].name
Handle-ForumMessage $edit
if ($before -ne $requests.Count) {throw 'Echo loop'}
$m.text='/rename Purple'
Handle-ForumMessage $m
if ($route.baseName -ne 'Purple') {throw 'Command rename'}
$item.at=$now-700
$item.live.fresh=$false
$script:topicNextEdit=0
Sync-TopicLifecycle $snapshot
$count=$sent.Count
if ($edits[-1].name -ne '⏳ Purple' -or $sent[-1].text -notlike '*/active*' -or $sent[-1].message_thread_id -ne 44) {throw 'No silence alert'}
Sync-TopicLifecycle $snapshot
if ($sent.Count -ne $count) {throw 'Duplicate silence alert'}
$script:state.codexReplies['ask']=@{qid='Q';questionThread=$thread;at=$now-630}
$script:topicNextEdit=0
Sync-TopicLifecycle $snapshot
if ($edits[-1].name -ne '🟡 Purple' -or $sent.Count -ne $count+1) {throw 'Question alert'}
$item.ended='done'
$script:topicNextEdit=0
Sync-TopicLifecycle $snapshot
if ($edits[-1].name -ne '🟡 Purple') {throw 'Async question closed on task completion'}
$script:state.codexReplies['ask'].answered=$true
$script:topicNextEdit=0
Sync-TopicLifecycle $snapshot
if ($edits[-1].name -ne '✅ Purple') {throw 'Completion marker'}
$m.text='/topicstatus off'
Handle-ForumMessage $m
$script:topicNextEdit=0
Sync-TopicLifecycle $snapshot
if ($edits[-1].name -ne 'Purple') {throw 'Disabling did not restore the title'}
$m.text='/topicstatus on'
Handle-ForumMessage $m
$script:throttled=$true
$script:topicNextEdit=0
Sync-TopicLifecycle $snapshot
if ($route.retryName -lt $now+21) {throw 'No backoff'}
$m.text='/attach'
Handle-ForumMessage $m
if ($sent[-1].reply_markup) {throw 'Offered to replace a binding'}
$m.message_thread_id=45
Handle-ForumMessage $m
$cb.data=$sent[-1].reply_markup.inline_keyboard[0][0].callback_data
$cb.message.message_id=1000+$sent.Count
if ($cb.data -notlike 'attach:*' -or $sent[-1].reply_markup.inline_keyboard.Count -ne 2) {throw 'Bad attach options'}
Handle-ForumCallback $cb
$cb.message.message_thread_id=45
$cb.from=@{id=999}
Handle-ForumCallback $cb
$cb.from=$user
$script:members=3
Handle-ForumCallback $cb
if ($state.forumTopics["-10042/$other"]) {throw 'Allowed cross-topic or unauthorized attachment'}
$script:members=2
Handle-ForumCallback $cb
Handle-ForumCallback $cb
if ($state.forumTopics["-10042/$other"].topic -ne 45 -or $state.forumTopics[$key].topic -ne 44) {throw 'Attach failed'}
$script:throttled=$false
$script:topicNextEdit=0
$state.topicStatusSince=$now-5
$legacy=$state.forumTopics[$key]=@{group='-10042';thread=$thread;topic=44}
$state.forumTopics.Remove("-10042/$other")
$item=@{id=$thread;turn='new';started=$now-10;at=$now;live=@{fresh=$true;estimate_pct=31}}
$snapshot=[pscustomobject]@{threadNames=@{$thread='Legacy'};activity=@($item);events=@()}
Sync-TopicLifecycle $snapshot
if ($legacy.baseName) {throw 'Overwrote historic topic'}
$item.started=$now
Sync-TopicLifecycle $snapshot
if ($legacy.baseName -ne 'Legacy' -or $edits[-1].name -ne '🟢 Legacy') {throw 'Old binding failed on new work'}
foreach ($lang in $languages.Keys) {
    $script:uiLanguage=$lang
    if (!(Get-TopicText 9)) {throw "Incomplete language $lang"}
}
'PASS topic names, manual edits, sync, live status, delay alerts, permissions, throttle, restart, attach'
