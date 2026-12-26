# A single owner chooses the bot's commands. OS permissions are enforced separately.
$script:fixedCommands=[ordered]@{menu='homeMenu';start='menuStart';help='menuHelp';commands='chooseCommands'}
$script:commandPages=@(
    [ordered]@{status='menuStatus';active='menuActive';codex='menuRecent';tasks='taskMenu';hooks='hookMenu';language='language';updates='menuUpdates'}
    [ordered]@{pause='btnPause';resume='btnResume';paused='pausedList';add='btnAdd';stop='btnStop';model='taskModel';repeat='cmdRepeat'}
    [ordered]@{queue='taskQueue';later='cmdLater';dequeue='cmdDequeue';archive='cmdArchive';unarchive='cmdUnarchive';history='cmdHistory';search='cmdSearch'}
    [ordered]@{preview='menuPreview';preview_on='menuAuto';preview_off='menuManual';compare='cmdCompare';files='navFiles';file='cmdFile';voice='voiceMenu'}
    [ordered]@{forum='menuForum';forum_off='menuForumOff';control_on='cmdControl';control_off='cmdControl';live_on='cmdLive';live_off='cmdLive'}
    [ordered]@{stats='btnStats';changes='btnDiff';claude='Claude Code';gemini='Gemini CLI';apps='menuApps';open='menuOpen';favorites='menuFavorites';running='menuRunning'}
    [ordered]@{screenshot='menuScreen';shutdown='menuShutdown';reboot='menuReboot';cancel='menuCancel'}
    [ordered]@{attach='ws_attach';rename='ws_rename';topicstatus='ws_topicstatus';mirror='ws_mirror';approvals='ws_approvals'}
    [ordered]@{projects='ws_projects';project='ws_project';tree='ws_tree';read='ws_read';diff='ws_diff';usage='ws_usage';doctor='ws_doctor'}
    [ordered]@{agents='ws_agents';fork='ws_fork';plan='ws_plan';goal='ws_goal';compact='ws_compact'}
)
$script:pageTitles='guideBot','guideChats','taskQueue','guideResults','menuForum','navApps','navComputer','menuForum','ws_projects','guideChats'
$script:optionalCommands=@(foreach ($pageMap in $script:commandPages) {$pageMap.Keys})
$script:basicCommands='status','active','codex','tasks','hooks','language','updates','pause','resume','paused','stop','add','preview','forum','forum_off'

function Get-CommandDescription($Name,$Key) {
    if ($Name -in 'claude','gemini') {return $Key}
    $description=Get-Label $Key
    if ($Name -match '^(control|live)_(on|off)$') {
        $mode=if ($Matches[2] -eq 'on') {'navOn'} else {'navOff'}
        $description+=" · $(Get-Label $mode)"
    }
    return $description
}

function Test-BotCommand([string]$Name) {
    # Keep recovery actions available until the timer or group has been disconnected.
    if ($Name -eq 'cancel' -and ($script:powerTimer -or $script:powerConfirmations.Count)) {return $true}
    if ($Name -eq 'forum_off' -and $script:state.forumChat) {return $true}
    if ($Name -eq 'control_off' -and $script:state.controlGroup) {return $true}
    return ($Name -notin $script:state.disabledCommands)
}

function Get-BotCommands {
    foreach ($section in (@($script:fixedCommands)+$script:commandPages)) {
        foreach ($item in $section.GetEnumerator()) {
            if (Test-BotCommand $item.Key) {
                @{command=$item.Key;description=(Get-CommandDescription $item.Key $item.Value)}
            }
        }
    }
}

function Get-MessageCommand($Message) {
    $text=([string]$Message.text).Trim()
    if ($text -match '^/?(превью|preview)$') {return 'preview'}
    if ($text -notmatch '^/([a-z_]+)(?:@\w+)?(?:\s|$)') {return ''}
    switch ($Matches[1]) {
        'progress' {return 'active'}
        'lang' {return 'language'}
        default {return $_.ToLowerInvariant()}
    }
}

function Test-CommandButton([string]$Data) {
    if (!$script:state.disabledCommands.Count) {return $true}
    switch -Regex ($Data) {
        '^menu:chats$' {
            foreach ($command in 'tasks','active','codex','files','voice') {if (Test-BotCommand $command) {return $true}}
            return $false
        }
        '^menu:programs$' {return ((Test-BotCommand 'apps') -or (Test-BotCommand 'favorites') -or (Test-BotCommand 'running'))}
        '^menu:power$' {return ((Test-BotCommand 'shutdown') -or (Test-BotCommand 'reboot') -or (Test-BotCommand 'cancel'))}
        '^menu:computer$' {return ((Test-BotCommand 'status') -or (Test-BotCommand 'screenshot') -or (Test-CommandButton 'menu:power'))}
        '^menu:recent$' {return Test-BotCommand 'codex'}
        '^(menu:)?lang(uages$|:)' {return Test-BotCommand 'language'}
        '^menu:previews:(on|off)$' {return Test-BotCommand "preview_$($Matches[1])"}
        '^(update:|menu:updates:)' {return Test-BotCommand 'updates'}
        '^active:' {return Test-BotCommand 'active'}
        '^forum:' {return Test-BotCommand 'forum'}
        '^voice:send:' {return Test-BotCommand 'voice'}
        '^app:open:' {return Test-BotCommand 'open'}
        '^app:star:' {return Test-BotCommand 'favorites'}
        '^app:page:(\w+):' {
            if ($Matches[1] -eq 'query') {return Test-BotCommand 'apps'}
            return Test-BotCommand $Matches[1]
        }
        '^power:yes:([a-f0-9]{32})$' {return Test-BotCommand $script:powerConfirmations[$Matches[1]].action}
        '^lib:([a-f0-9]{32})/(.*)$' {
            if ($Matches[2] -like 'f*') {return Test-BotCommand 'file'}
            return Test-BotCommand $script:libraryPages[$Matches[1]].action
        }
        '^(?:menu|fr|guide|pa|live):([a-z_]+)$' {return Test-BotCommand $Matches[1]}
    }
    return $true
}

function Select-CommandRows($Rows) {
    $filtered=@()
    foreach ($row in $Rows) {
        $buttons=@(foreach ($key in $row) {if (Test-CommandButton $key.callback_data) {$key}})
        if ($buttons.Count) {$filtered+=,$buttons}
    }
    return ,$filtered
}

function Show-CommandPicker($Owner,[int]$Page=0,$MessageId=$null) {
    $count=$script:commandPages.Count
    if ($Page -lt 0 -or $Page -ge $count) {return}
    $rows=@()
    $presets=@()
    foreach ($item in 'Basic','All','None') {
        $presets+=@{text=(Get-Label "cmd$item");callback_data="pick:$Page/$item";style='primary'}
    }
    $rows+=,$presets
    foreach ($entry in $script:commandPages[$Page].GetEnumerator()) {
        $name=$entry.Key
        $on=$name -notin $script:state.disabledCommands
        $verb=if ($on) {'off'} else {'on'}
        $mark=if ($on) {'✓'} else {'○'}
        $button=@{text="$mark /$name · $(Get-CommandDescription $name $entry.Value)";callback_data="pick:$Page/$verb/$name"}
        if ($on) {$button.style='success'}
        $rows+=,@($button)
    }
    $prev=($Page+$count-1)%$count
    $next=($Page+1)%$count
    $rows+=,@(@{text="‹ $(Get-Label 'back')";callback_data="pick:$prev/page"},
              @{text="$(Get-Label 'next') ›";callback_data="pick:$next/page"})
    $rows+=,@(@{text="✓ $(Get-Label 'cmdDone')";callback_data='menu:home';style='primary'})
    $text="<b>$(Get-Label 'chooseCommands')</b> · $($Page+1)/$count`n$(Get-Label $script:pageTitles[$Page])`n`n$(Get-Label 'chooseHint')`n`n$(Get-Label 'cmdFixed') · /start /menu /help /commands"
    $body=@{chat_id=$Owner;text=$text;parse_mode='HTML';reply_markup=@{inline_keyboard=$rows}}
    if ($MessageId) {
        $body.message_id=$MessageId
        Invoke-Api 'editMessageText' $body | Out-Null
    } else {Invoke-Api 'sendMessage' $body | Out-Null}
}

function Invoke-CommandPicker($Callback) {
    if ($Callback.data -notmatch '^pick:([0-9])/(page|Basic|All|None|on|off)(?:/([a-z_]+))?$') {return}
    $page=[int]$Matches[1];$action=$Matches[2];$name=$Matches[3]
    if ($page -ge $script:commandPages.Count -or !$Callback.message.message_id) {return}
    if ($action -in 'on','off' -and (!$name -or !$script:commandPages[$page].Contains($name))) {return}
    try {Invoke-Api 'answerCallbackQuery' @{callback_query_id=$Callback.id} | Out-Null} catch {}
    if ($action -ne 'page') {
        $previous=$script:state.disabledCommands
        $disabled=switch ($action) {
            'Basic' {$script:optionalCommands | Where-Object {$_ -notin $script:basicCommands}}
            'None' {$script:optionalCommands}
            'All' {}
            'on' {$previous | Where-Object {$_ -ne $name}}
            'off' {@($previous)+$name}
        }
        $script:state.disabledCommands=@($script:optionalCommands | Where-Object {$_ -in $disabled})
        try {Save-State} catch {$script:state.disabledCommands=$previous;throw}
        $script:menuSet=$false
        $script:nextMenuSync=[datetime]::MinValue
    }
    try {Show-CommandPicker $Callback.message.chat.id $page $Callback.message.message_id}
    catch {if ($_.Exception.Message -notlike '*message is not modified*') {throw}}
}

function Sync-BotMenu {
    # Telegram may reject one operation temporarily. Polling must continue independently.
    if (!$script:menuSet -and [datetime]::UtcNow -ge $script:nextMenuSync) {
        $script:nextMenuSync=[datetime]::UtcNow.AddMinutes(1)
        try {
            Invoke-Api 'setMyCommands' @{commands=@(Get-BotCommands)} | Out-Null
            $script:menuSet=$true
        } catch {Write-Log 'Command registration failed. Will retry.'}
    }
    if ([datetime]::UtcNow -lt $script:nextWelcome) {return}
    $script:nextWelcome=[datetime]::UtcNow.AddMinutes(1)
    try {
        $owner=$script:config.codexChatId
        if (!$script:state.commandPickerShown) {
            Show-CommandPicker (Get-ControlDestination)
            $script:state.commandPickerShown=$true
            $script:online=$true
            Save-State
        }
        if (!$script:online -and !$script:state.forumChat) {
            Show-BotGuide $owner 'status'
            $script:online=$true
        }
        if (!$script:state.groupInviteShown -and $owner) {
            if (Test-BotCommand 'forum') {Show-GroupInvite $owner}
            $script:state.groupInviteShown=$true
            Save-State
        }
        $script:nextWelcome=[datetime]::MaxValue
    } catch {Write-Log 'Welcome message failed. Will retry.'}
}
