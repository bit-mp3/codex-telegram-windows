# Keep navigation in the same Telegram message. The callback data is a closed set.
function New-MenuKey($Label, $Route, $Style='primary') {
    $button=@{text=$Label;callback_data="menu:$Route"}
    if ($Style) { $button.style=$Style }
    return $button
}
function Get-HomeKey {
    return New-MenuKey ("⌂ " + (Get-Label 'homeMenu')) 'home'
}
function Show-ControlMenu($Owner, $View='home', $MessageId=$null) {
    $rows=@()
    $title=Get-Label 'homeMenu'
    $detail=''
    switch ($View) {
        'home' {
            if (!$script:state.disabledCommands.Count) {$detail=Get-Label 'menuIntro'}
            $rows+=,@((New-MenuKey (Get-Label 'guideActive') 'active' 'success'))
            $rows+=,@((New-MenuKey (Get-Label 'navChats') 'chats'),(New-MenuKey (Get-Label 'navApps') 'programs'))
            $rows+=,@((New-MenuKey (Get-Label 'navComputer') 'computer'),(New-MenuKey (Get-Label 'navSettings') 'settings'))
            $rows+=,@((New-MenuKey (Get-Label 'navHelp') 'help' ''))
        }
        'chats' {
            $rows+=,@(New-MenuKey (Get-Label 'taskMenu') 'tasks' 'success')
            $title=Get-Label 'guideChats'
            $detail=Get-Label 'guideIntro'
            $rows+=,@((New-MenuKey (Get-Label 'guideActive') 'active' 'success'))
            $rows+=,@((New-MenuKey (Get-Label 'navRecent') 'recent'))
            $rows+=,@((New-MenuKey (Get-Label 'navFiles') 'files' ''),(New-MenuKey (Get-Label 'navVoice') 'voice' ''))
        }
        'tasks' {
            $title=Get-Label 'taskMenu'
            $detail=Get-Label 'taskHelp'
        }
        'files' {
            $title=Get-Label 'navFiles'
            $detail=(Get-Label 'uploadHelp')+"`n`n"+(Get-Label 'uploadLimit')
        }
        'voice' {
            $title=Get-Label 'navVoice'
            $detail=if ($script:config.allowVoice -and $script:config.allowResume) {Get-Label 'voiceHelp'} else {Get-Label 'voiceOff'}
        }
        'recent' {
            $title=Get-Label 'navRecent'
            $result=Invoke-CodexBridge @{op='recent'}
            $detail=Get-Label 'empty'
            if ($result.error) { $detail=Get-Label 'unavailable' }
            elseif ($result.threads) {
                $detail=Get-Label 'reply'
                foreach ($item in $result.threads) {
                    $detail+="`n`n$($item.title)`n$($item.id)"
                }
            }
            $rows+=,@((New-MenuKey (Get-Label 'refresh') 'recent' 'success'))
        }
        'programs' {
            $title=Get-Label 'navApps'
            if ((Test-BotCommand 'apps') -and (Test-BotCommand 'open')) {$detail=Get-Label 'appsHint'}
            $rows+=,@((New-MenuKey (Get-Label 'appsTitle') 'apps'))
            $rows+=,@((New-MenuKey ('★ '+(Get-Label 'appsFavorites')) 'favorites' 'success'))
            $rows+=,@((New-MenuKey (Get-Label 'appsRunning') 'running'))
        }
        'computer' {
            $title=Get-Label 'navComputer'
            if (Test-BotCommand 'status') {$detail=Get-StatusText}
            $rows+=,@((New-MenuKey (Get-Label 'refresh') 'computer' 'success'),(New-MenuKey (Get-Label 'navScreen') 'screenshot'))
            $rows+=,@((New-MenuKey (Get-Label 'navPower') 'power' 'danger'))
        }
        'power' {
            $title=Get-Label 'navPower'
            $detail=Get-Label 'navPowerHint'
            $rows+=,@((New-MenuKey (Get-Label 'shutdown') 'shutdown' 'danger'),(New-MenuKey (Get-Label 'reboot') 'reboot' 'danger'))
            $rows+=,@((New-MenuKey (Get-Label 'menuCancel') 'cancel' ''))
        }
        'settings' {
            $title=Get-Label 'navSettings'
            $detail="Codex · Telegram  v$script:botVersion"
            $rows+=,@(New-MenuKey (Get-Label 'chooseCommands') 'commands' 'success')
            foreach ($setting in 'previews','updates') {
                $enabled=if ($setting -eq 'previews') { [bool]$script:state.autoPreviews } else { !$script:state.releaseMuted }
                $label=if ($setting -eq 'previews') { Get-Label 'navPreviews' } else { Get-Label 'navUpdates' }
                if ($enabled) { $style='success'; $target='off'; $value=Get-Label 'navOn' }
                else { $style=''; $target='on'; $value=Get-Label 'navOff' }
                $rows+=,@((New-MenuKey "$label · $value" "$setting`:$target" $style))
            }
            $value=if ($script:state.telegraphSince) {Get-Label 'navOn'} else {Get-Label 'navOff'}
            $rows+=,@(New-MenuKey "Telegraph · $value" 'telegraph')
            $rows+=,@((New-MenuKey ((Get-Label 'language')+' · '+$script:languages[$script:uiLanguage]) 'languages'))
        }
        'telegraph' {
            $title='Telegraph'
            $detail=Get-Label 'telegraphNotice'
            if ($script:state.telegraphSince) {
                $rows+=,@(New-MenuKey (Get-Label 'telegraphStop') 'telegraph:off' 'danger')
            } elseif ($MessageId) {
                $nonce=[guid]::NewGuid().ToString('N')
                $script:telegraphConfirm=@{chat=$Owner;mid=$MessageId;nonce=$nonce;until=[datetime]::UtcNow.AddMinutes(5)}
                $rows+=,@(New-MenuKey (Get-Label 'telegraphStart') "telegraph:$nonce" 'danger')
            }
        }
        'languages' {
            $title=Get-Label 'language'
            $pair=@()
            foreach ($lang in $script:languages.GetEnumerator()) {
                $button=New-MenuKey $lang.Value "lang:$($lang.Key)" ''
                if ($lang.Key -eq $script:uiLanguage) { $button.style='success';$button.text='✓ '+$lang.Value }
                $pair+=$button
                if ($pair.Count -eq 2) { $rows+=,$pair; $pair=@() }
            }
            if ($pair.Count) { $rows+=,$pair }
        }
        'help' {
            $title=Get-Label 'navHelp'
            $detail=(@(foreach ($entry in Get-BotCommands) { "/$($entry.command) · $($entry.description)" }) -join "`n")
        }
        default { return }
    }
    if ($View -ne 'home') {
        $parent=switch ($View) {
            {$_ -in 'files','voice','recent','tasks'} {'chats'}
            'power' {'computer'}
            'languages' {'settings'}
            'telegraph' {'settings'}
        }
        $nav=@()
        if ($parent) { $nav+=New-MenuKey (Get-Label 'back') $parent '' }
        $nav+=Get-HomeKey
        $rows+=,$nav
    }
    $text='<b>'+[Net.WebUtility]::HtmlEncode($title)+'</b>'
    if ($detail) { $text+="`n`n"+[Net.WebUtility]::HtmlEncode($detail) }
    $rows=Select-CommandRows $rows
    $body=@{chat_id=$Owner;text=$text;parse_mode='HTML';disable_web_page_preview=$true;reply_markup=@{inline_keyboard=$rows}}
    if ($MessageId) {
        $body.message_id=$MessageId
        Invoke-Api 'editMessageText' $body | Out-Null
    } else { Invoke-Api 'sendMessage' $body | Out-Null }
}
function Invoke-MenuCallback($Callback) {
    if (!(Test-AppOwner $Callback.message.chat $Callback.from) -or !$Callback.message.message_id) { return }
    $owner=$Callback.message.chat.id
    $mid=$Callback.message.message_id
    $route=([string]$Callback.data).Substring(5)
    try { Invoke-Api 'answerCallbackQuery' @{callback_query_id=$Callback.id} | Out-Null } catch {}
    try {
        if ($route -eq 'commands') {Show-CommandPicker $owner 0 $mid;return}
        if ($route -match '^(screenshot|shutdown|reboot|cancel)$') {
            # Reuse the normal command handlers, including their existing confirmation checks.
            Handle-Message @{chat=$Callback.message.chat;from=$Callback.from;message_id=$mid;text="/$route";is_topic_message=$Callback.message.is_topic_message;message_thread_id=$Callback.message.message_thread_id}
            return
        }
        if ($route -match '^(apps|favorites|running)$') {
            Show-AppList $owner $route 0 '' $mid
            return
        }
        if ($route -eq 'active') { Show-ActiveReport $owner 0 $mid;return }
        if ($route -match '^telegraph:(off|[0-9a-f]{32})$') {
            $pending=$script:telegraphConfirm
            $enable=$Matches[1] -ne 'off'
            if ($enable -and (!$pending -or $Matches[1] -cne $pending.nonce -or $pending.chat -ne $owner -or
                $pending.mid -ne $mid -or $pending.until -le [datetime]::UtcNow)) {
                Show-ControlMenu $owner 'telegraph' $mid
                return
            }
            $script:telegraphConfirm=$null
            $script:state.telegraphOwner=[string]$script:config.codexChatId
            $script:state.telegraphSince=if ($enable) {[DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()} else {0}
            try {Save-State} catch {$script:state.telegraphSince=0;throw}
            $route='settings'
        } elseif ($route -match '^(previews|updates):(on|off)$') {
            if ($Matches[1] -eq 'previews') { $script:state.autoPreviews=$Matches[2] -eq 'on' }
            else {
                $script:state.releaseMuted=$Matches[2] -eq 'off'
                if (!$script:state.releaseMuted) { $script:nextReleaseCheck=[DateTime]::MinValue }
            }
            Save-State
            $route='settings'
        } elseif ($route -match ('^lang:({0})$' -f $script:languageCodes)) {
            Set-BotLanguage $Matches[1]
            $route='settings'
        }
        Show-ControlMenu $owner $route $mid
    } catch {
        if ($_.Exception.Message -notlike '*message is not modified*') { Send-Text $owner (Get-Label 'refreshFailed') }
    }
}
