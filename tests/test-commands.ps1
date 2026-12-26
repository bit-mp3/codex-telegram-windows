param([string]$Source)
$ErrorActionPreference='Stop'
$data=(New-Item -ItemType Directory -Path (Join-Path $env:TEMP ([guid]::NewGuid().ToString('N')))).FullName
@{codexChatId='123';botToken='777:fixture';allowResume=$true;allowPower=$true} | ConvertTo-Json | Set-Content "$data/config.json" -Encoding UTF8
. "$Source/Bot.ps1" -DataRoot $data -LibraryOnly
$script:sent=@()
$script:rejectCommands=$true
$script:rejectWelcome=$true
$script:calls=0
function Invoke-CodexBridge($Request) {$script:calls++;throw 'Unexpected Codex call'}
function Invoke-TelegramTransport($Method,$Body) {
    switch ($Method) {
        getMe {return @{username='fixture_bot'}}
        getChat {return @{is_forum=$true}}
        getChatMemberCount {return 2}
        getChatMember {return @{status='administrator';can_manage_topics=$true}}
        setMyCommands {
            if ($script:rejectCommands) {throw 'fixture registration error'}
            $script:registered=$Body.commands
            return
        }
        sendMessage {
            if ($script:rejectWelcome) {throw 'fixture send error'}
            $script:sent+=@($Body)
            return @{message_id=14}
        }
        editMessageText {$script:sent+=@($Body);return}
        answerCallbackQuery {return}
        default {throw "Unexpected $Method"}
    }
}
function Click-Key($DataKey) {
    $cb.data=$DataKey
    Handle-Callback $cb
}
function Check-Keyboard($Body) {
    $buttons=@()
    foreach ($row in $Body.reply_markup.inline_keyboard) {
        if ($row -isnot [array] -or !$row.Count) {throw 'Invalid row'}
        foreach ($b in $row) {
            if (!$b.text -or [Text.Encoding]::UTF8.GetByteCount($b.callback_data) -gt 64) {throw 'Invalid key'}
            $buttons+=$b.callback_data
        }
    }
    return $buttons
}
Sync-BotMenu
if ($script:menuSet -or $state.commandPickerShown) {throw 'Failed startup marked successful'}
$script:rejectWelcome=$false
$dm=@{chat=@{id=123;type='private'};from=@{id=123};message_id=14;text='/commands'}
$cb=@{message=$dm;from=@{id=123};id='fixture'}
Handle-Message $dm
if ('pick:0/Basic' -notin (Check-Keyboard $sent[-1])) {throw 'Commands unavailable after failed startup'}
$script:nextWelcome=[datetime]::MinValue
$script:nextMenuSync=[datetime]::MinValue
$script:rejectCommands=$false
Sync-BotMenu
if (!$state.commandPickerShown -or !$script:menuSet -or $registered.Count -ne 67) {throw 'Missing welcome'}
$count=$sent.Count
Sync-BotMenu
if ($sent.Count -ne $count) {throw 'Repeated setup'}
foreach ($language in $script:languages.Keys) {
    $script:uiLanguage=$language
    foreach ($n in 0..($script:commandPages.Count-1)) {
        Click-Key "pick:$n/page"
        if ($sent[-1].message_id -ne 14 -or (Check-Keyboard $sent[-1]).Count -lt 7) {throw 'Missing page'}
    }
}
$cb.from.id=999
Click-Key 'pick:0/None'
$cb.from.id=123
Click-Key 'pick:0/off/commands'
if ($state.disabledCommands.Count) {throw 'Forged change'}
Click-Key 'pick:0/Basic'
Sync-BotMenu
if ('active' -notin $registered.command -or 'open' -in $registered.command) {throw 'Wrong basic selection'}
Click-Key 'pick:0/off/active'
Click-Key 'pick:0/off/active'
Sync-BotMenu
if ('active' -in $registered.command) {throw 'Command remained registered'}
foreach ($text in '/progress','/active@fixture_bot','/open Calculator','/shutdown','/model x','/history') {
    $dm.text=$text
    Handle-Message $dm
    if ($sent[-1].text -ne (Get-Label 'cmdOff')) {throw "Command not blocked $text"}
}
Click-Key 'pick:0/None'
if (@(Get-BotCommands).Count -ne 4) {throw 'Recovery commands'}
Click-Key 'menu:home'
$buttons=Check-Keyboard $sent[-1]
if ('menu:programs' -in $buttons -or 'menu:active' -in $buttons -or 'menu:settings' -notin $buttons) {throw 'Wrong home menu'}
if ((Get-LiveKeyboard @{id='abc'}).inline_keyboard.Count -or (Get-Label 'taskHelp') -match '/model') {throw 'Hidden tasks'}
foreach ($key in 'live:pause','menu:recent','fr:active','app:open:abc','active:0','menu:lang:en','pa:resume','menu:shutdown') {
    if (Test-CommandButton $key) {throw "Stale button $key"}
    Click-Key $key
}
$state.forumChat='-10042'
$group=@{chat=@{id=-10042;type='supergroup'};from=$dm.from;message_id=22;is_topic_message=$true;message_thread_id=44;text='/model x'}
Handle-Message $group
if ($sent[-1].message_thread_id -ne 44 -or $sent[-1].text -ne (Get-Label 'cmdOff')) {throw 'Disabled command in topic'}
$cb.message=$group
Click-Key 'pick:0/All'
if ('active' -notin $state.disabledCommands) {throw 'Untrusted group changed selection'}
$state.controlGroup=$state.forumChat
$group.text='/commands@fixture_bot'
Handle-Message $group
if ($sent[-1].message_thread_id -ne 44 -or 'pick:0/All' -notin (Check-Keyboard $sent[-1])) {throw 'Picker topic'}
Click-Key 'fr:home'
if ($sent[-1].message_thread_id -ne 44) {throw 'Lost topic on navigation'}
Click-Key 'pick:0/All'
if ($state.disabledCommands.Count) {throw 'All preset'}
Click-Key 'menu:cancel'
if ($sent[-1].message_thread_id -ne 44 -or $sent[-1].text -ne (Get-Label 'timerCancelled')) {throw 'Lost control topic'}
$state.controlGroup=''
$state.forumChat=''
$cb.message=$dm
Click-Key 'pick:0/None'
if ($script:calls) {throw 'Disabled command reached Codex'}
. "$Source/Bot.ps1" -DataRoot $data -LibraryOnly
if (@(Get-BotCommands).Count -ne 4 -or !$state.commandPickerShown) {throw 'Lost selection on restart'}
'PASS startup retries, presets, localization, registration, recovery, authorization and stale buttons'
