param([string]$Source)
$ErrorActionPreference='Stop'
$root=$Source
$data=(New-Item -ItemType Directory -Path (Join-Path $env:TEMP ([guid]::NewGuid().ToString('N')))).FullName
@{codexChatId='123';chatIds=@('123');botToken='777:fixture'} | ConvertTo-Json | Set-Content "$data/config.json" -Encoding UTF8
. "$root/Bot.ps1" -DataRoot $data -LibraryOnly
$script:state.forumChat='-10042'
$script:countMembers=2
function Invoke-Api($Method,$Body){
 if ($controlTopic) {$script:seenTopic=$controlTopic.topic}
 switch($Method){
 'getChat' {return @{is_forum=$true}}
 'getChatMemberCount' {return $script:countMembers}
 'getChatMember' {return @{status='administrator';can_manage_topics=$true}}
 'getMe' {return @{username='fixture_bot'}}
 'answerCallbackQuery' {return}
 'sendMessage' {$script:last=$Body;return @{message_id=12}}
 'editMessageText' {$script:last=$Body;return}
 default {throw $Method}
 }
}
function Get-StatusText {'test'}
$m=@{chat=@{id=-10042;type='supergroup'};from=@{id=123};text='/menu@fixture_bot';message_id=10}
$dm=@{chat=@{type='private';id=123};from=$m.from;text='/control_on'}
if ((Get-ControlDestination) -ne '123') {throw 'not opted in'}
Handle-Message $dm
foreach($command in '/menu@fixture_bot','/status','/updates','/language','/tasks','/preview_on','/shutdown'){
 $script:last=$null
 $m.text=$command
 Handle-Message $m
 if($last.chat_id -ne '-10042' -or $last.message_thread_id){throw "route $command"}
}
$cb=@{message=$m;from=$m.from;id=13;data='menu:settings'}
$script:last=$null
Handle-Callback $cb
if ($last.message_id -ne 10 -or $last.chat_id -ne '-10042'){throw 'menu callback'}
$m.text='/menu'
$m.is_topic_message=$true
$m.message_thread_id=42
Handle-Message $m
if ($script:seenTopic -ne 42) {throw 'Control command in topic'}
$m.is_topic_message=$false
$script:last=$null
$m.from.id=987
$script:last=$null
Handle-Message $m
Handle-Callback $cb
if($last){throw 'stranger'}
$m.from.id=123
$m.text='/menu@other_bot'
Handle-Message $m
if($last){throw 'wrong bot'}
$script:countMembers=3
if((Get-ControlDestination) -ne '123'){throw 'unsafe group'}
$script:countMembers=2
$script:codexSessionId=1
Send-WindowAlerts 'test' @(@{key='one';text='hello'})
if($last.chat_id -ne '-10042'){throw 'window'}
$dm.text='/control_off'
Handle-Message $dm
if ((Get-ControlDestination) -ne '123') {throw 'disable'}
$script:state.forumChat=''
if((Get-ControlDestination) -ne '123'){throw 'disconnected'}
'PASS General commands, callbacks, sender, membership, alerts and disconnect'
