param(
    [string]$DataRoot = $(if ($IsMacOS) {Join-Path $HOME 'Library/Application Support/CodexTelegram'} else {Join-Path $env:LOCALAPPDATA 'CodexTelegramWindows'}),
    [switch]$Check,
    [switch]$LibraryOnly
)
$ErrorActionPreference = 'Stop'
if ($IsMacOS) {
    . (Join-Path $PSScriptRoot 'MacPlatform.ps1')
} else {Add-Type -Path (Join-Path $PSScriptRoot 'Sessions.cs')}
. (Join-Path $PSScriptRoot 'CodexBridge.ps1')
. (Join-Path $PSScriptRoot 'CodexTelegram.ps1')
$configPath=Join-Path $DataRoot 'config.json'
if ($IsMacOS -and !(Test-Path -LiteralPath $configPath -PathType Leaf)) {throw 'Open macos/Install.command first.'}
$script:config = Get-Content -LiteralPath $configPath -Raw -Encoding UTF8 | ConvertFrom-Json
if ($IsMacOS) {$script:config | Add-Member -NotePropertyName allowAlerts -NotePropertyValue $false -Force}
. (Join-Path $PSScriptRoot 'Telegram.ps1')
. (Join-Path $PSScriptRoot 'Language.ps1')
. (Join-Path $PSScriptRoot 'Apps.ps1')
. (Join-Path $PSScriptRoot 'Commands.ps1')
. (Join-Path $PSScriptRoot 'Menu.ps1')
. (Join-Path $PSScriptRoot 'Forum.ps1')
. (Join-Path $PSScriptRoot 'Library.ps1')
. (Join-Path $PSScriptRoot 'Providers.ps1')
. (Join-Path $PSScriptRoot 'Tasks.ps1')
. (Join-Path $PSScriptRoot 'Topics.ps1')
. (Join-Path $PSScriptRoot 'ProjectTools.ps1')
. (Join-Path $PSScriptRoot 'NativeInteraction.ps1')
. (Join-Path $PSScriptRoot 'WorkspaceControl.ps1')
. (Join-Path $PSScriptRoot 'Releases.ps1')
. (Join-Path $PSScriptRoot 'Voice.ps1')
. (Join-Path $PSScriptRoot 'Power.ps1')
. (Join-Path $PSScriptRoot 'Share.ps1')
$script:statePath = Join-Path $DataRoot 'state.json'
$script:state = @{ offset = 0L; notified = @{}; codexSince = 0L; codexReplayApplied = 0L; codexSent = @{}; codexReplies = @{} }
if (!$IsMacOS) {
    $script:codexSessionId = [Diagnostics.Process]::GetCurrentProcess().SessionId
    $script:codexLogonTime = ([TelegramDesktopBot.Sessions]::Read() | Where-Object Id -eq $script:codexSessionId).LogonTime
}
$script:state.autoPreviews = $false
$script:state.lowUsage = @{}
$script:state.incoming = @{}
$script:state.forumTopics = @{}
$script:state.topicStarts = @{}
$script:modelPicks = @{}
$script:state.appFavorites = @()
$script:state.deliveryStatus=@{}
$script:state.topicStatusSince=[DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
$script:state.disabledCommands=@()
$script:menuSet=$false
$script:nextMenuSync=[datetime]::MinValue
$script:nextWelcome=[datetime]::MinValue
$script:online=$false
if (Test-Path -LiteralPath $script:statePath) {
    $saved = Get-Content -LiteralPath $script:statePath -Raw -Encoding UTF8 | ConvertFrom-Json
    $script:state.appFavorites = @($saved.appFavorites | Where-Object { $_ -cmatch '^[a-f0-9]{24}$' })
    foreach ($entry in $saved.topicStarts.PSObject.Properties) { $script:state.topicStarts[$entry.Name] = $entry.Value }
    $script:state.liveSince = [double]$saved.liveSince
    $script:state.forumChat = [string]$saved.forumChat
    $script:state.controlGroup=[string]$saved.controlGroup
    if ($saved.topicStatusSince) {$script:state.topicStatusSince=[long]$saved.topicStatusSince}
    $script:state.topicStatusOff=[bool]$saved.topicStatusOff
    $script:state.mirrorGroup=[string]$saved.mirrorGroup
    $script:state.mirrorSince=[double]$saved.mirrorSince
    foreach ($pair in $saved.deliveryStatus.PSObject.Properties) {$script:state.deliveryStatus[$pair.Name]=$pair.Value}
    $script:state.disabledCommands=@($script:optionalCommands | Where-Object {$_ -in $saved.disabledCommands})
    $script:state.commandPickerShown=[bool]$saved.commandPickerShown
    $script:state.groupInviteShown=[bool]$saved.groupInviteShown
    $script:state.forumSince = [double]$saved.forumSince
    foreach ($entry in $saved.forumTopics.PSObject.Properties) { $script:state.forumTopics[$entry.Name] = $entry.Value }
    $script:state.releaseMuted = [bool]$saved.releaseMuted
    $script:state.releaseNotified = [string]$saved.releaseNotified
    $script:state.offset = [long]$saved.offset
    foreach ($entry in $saved.incoming.PSObject.Properties) { $script:state.incoming[$entry.Name] = $entry.Value }
    foreach ($entry in $saved.lowUsage.PSObject.Properties) { $script:state.lowUsage[$entry.Name] = $entry.Value }
    if ($saved.language -in $script:languages.Keys) {
        $script:uiLanguage = $saved.language
        $script:state.language = $saved.language
    }
    if ([string]$saved.telegraphOwner -eq [string]$script:config.codexChatId -and $saved.telegraphSince -gt 0) {
        $script:state.telegraphOwner=[string]$saved.telegraphOwner
        $script:state.telegraphSince=[long]$saved.telegraphSince
    }
    if ($saved.PSObject.Properties['autoPreviews']) { $script:state.autoPreviews = [bool]$saved.autoPreviews }
    $script:state.codexSince = [double]$saved.codexSince
    $script:state.codexReplayApplied = [long]$saved.codexReplayApplied
    foreach ($property in $saved.codexSent.PSObject.Properties) { $script:state.codexSent[$property.Name] = $property.Value }
    foreach ($property in $saved.codexReplies.PSObject.Properties) { $script:state.codexReplies[$property.Name] = $property.Value }
    if ($saved.notified) {
        foreach ($p in $saved.notified.PSObject.Properties) { $script:state.notified[$p.Name] = $p.Value }
    }
}
$script:state.offset = [Math]::Max([long]$script:state.offset, [long]$script:config.initialOffset)
if (-not $script:state.language -and $script:config.language -in $script:languages.Keys) {
    $script:uiLanguage = $script:config.language
}
$script:boot = if ($IsMacOS) {'macOS'} else {(Get-CimInstance Win32_OperatingSystem).LastBootUpTime.ToUniversalTime().Ticks}

function Save-State {
    $temp = "$script:statePath.tmp"
    [System.IO.File]::WriteAllText($temp, ($script:state | ConvertTo-Json -Depth 6), [System.Text.UTF8Encoding]::new($false))
    Move-Item -LiteralPath $temp -Destination $script:statePath -Force
}
function Write-Log([string]$Message) {
    $path = Join-Path $DataRoot 'bot.log'
    # Never write HTTP URLs or credentials to the log.
    $safe = $Message.Replace([string]$script:config.botToken, '[redacted]')
    if ((Test-Path -LiteralPath $path) -and (Get-Item -LiteralPath $path).Length -gt 1048576) {
        Move-Item -LiteralPath $path -Destination "$path.old" -Force
    }
    Add-Content -LiteralPath $path -Value ("{0:yyyy-MM-dd HH:mm:ss zzz} {1}" -f (Get-Date), $safe) -Encoding UTF8
}
function Get-StatusText {
    if ($IsMacOS) {return "macOS · v$script:botVersion · $(Get-Label 'online')"}
    $current = [TelegramDesktopBot.Sessions]::Read() | Where-Object Id -eq $script:codexSessionId
    $desktop = if ($current.State -ne 0) { (Get-Label 'offline') } elseif ($current.Flags -eq 0) { (Get-Label 'locked') } else { (Get-Label 'online') }
    return (Get-Label 'status' @($desktop))
}
function Get-ControlDestination {
    $group=[string]$script:state.forumChat
    $owner=[string]$script:config.codexChatId
    if (!$group -or $script:state.controlGroup -ne $group) {return $owner}
    try {
    $chat=Invoke-Api getChat @{chat_id=$group}
    if (!$chat.is_forum -or $chat.username -or (Invoke-Api getChatMemberCount @{chat_id=$group}) -ne 2) {return $owner}
    if ($forumCheck.group -ne $group -or !$forumCheck.allowed) {
        if (!(Test-ForumRights $group $owner ($script:config.botToken -split ':')[0])) {return $owner}
    }
    return $group
    } catch {return $owner}
}

function Test-ControlRoom($ChatMessage,$Sender) {
    if (!$script:state.forumChat -or $ChatMessage.chat.type -ne 'supergroup' -or
        [string]$ChatMessage.chat.id -ne $script:state.forumChat -or ($ChatMessage.is_topic_message -and [long]$ChatMessage.message_thread_id -lt 1) -or
        $Sender.is_bot -or !$Sender.id -or [string]$Sender.id -ne [string]$script:config.codexChatId) {return $false}
    return (Get-ControlDestination) -eq $script:state.forumChat
}

function Send-CommandFailure($Update) {
    $callback=$Update.callback_query
    $msg=if ($callback) {$callback.message} else {$Update.message}
    $sender=if ($callback) {$callback.from} else {$msg.from}
    $owner=[string]$script:config.codexChatId
    if (!$owner -or $sender.is_bot -or [string]$sender.id -ne $owner -or $msg.sender_chat) {return}
    if ($callback) {
        Invoke-Api 'answerCallbackQuery' @{callback_query_id=$callback.id;text=(Get-Label 'commandFailed');show_alert=$true}|Out-Null
        return
    }
    if (([string]$msg.text).Trim() -notmatch '^/\w+(?:@(\w+))?(?:\s|$)') {return}
    if ($Matches[1] -and $Matches[1] -ne $script:forumUsername) {return}
    $topicRoute=$null
    if ($msg.chat.type -eq 'supergroup' -and [string]$msg.chat.id -eq $script:state.forumChat) {
        $topicRoute=Get-CommandRoute $msg
    } elseif ($msg.chat.type -ne 'private' -or [string]$msg.chat.id -ne $owner) {return}
    Send-TopicText $owner (Get-Label 'commandFailed')
}

function Handle-Message($Message) {
    $controlTopic=$null
    $topicRoute=$null
    if ($Message.chat.type -eq 'private' -and [string]$Message.from.id -ne [string]$Message.chat.id) {return}
    $typed=([string]$Message.text).Trim()
    if ($typed.StartsWith('/')) {
        if ($Message.sender_chat -or $Message.from.is_bot) {return}
        if ($typed -match '^/\w+@(\w+)(?:\s|$)') {
            if ([string]$Message.from.id -ne [string]$script:config.codexChatId -and $Message.chat.type -ne 'private') {return}
            if ($Matches[1] -ne (Get-ForumBotName)) {return}
        }
    }
    $room=$false
    if (!$Message.sender_chat -and ([string]$Message.text).Trim() -match '^(?:меню|/(?:start|menu|help|commands|status|lang|language|updates|apps|open|favorites|running|shutdown|reboot|cancel|screenshot|preview_on|preview_off)(?:@(\w+))?)(?:\s|$)' ) {
        $recipient=$Matches[1]
        $room=Test-ControlRoom $Message $Message.from
        if ($room) {
            $origin=Get-CommandRoute $Message
            if (!$origin.general) {$controlTopic=$origin}
        }
        if ($room -and $recipient -and $recipient -ne (Get-ForumBotName)) {return}
    }
    if (!(Test-BotCommand (Get-MessageCommand $Message))) {
        $id=[string]$script:config.codexChatId
        if (!$Message.sender_chat -and $id -and $id -eq [string]$Message.from.id) {
            if ($room -or ($Message.chat.type -eq 'private' -and [string]$Message.chat.id -eq $id)) {
                Send-Text $Message.chat.id (Get-Label 'cmdOff')
            } elseif ($Message.chat.type -eq 'supergroup' -and [string]$Message.chat.id -eq $script:state.forumChat) {
                if ($Message.text -match '^/\w+@(\w+)' -and $Matches[1] -ne (Get-ForumBotName)) {return}
                Assert-ForumRights
                $topicRoute=Get-CommandRoute $Message
                Send-TopicText $Message.chat.id (Get-Label 'cmdOff')
            }
        }
        return
    }
    if (Handle-NativeMessage $Message) {return}
    if ((!$room -and $Message.chat.type -ne 'private') -or $typed -match '^/forum(?:_off)?(?:@\w+)?\s*$') {
        Handle-ForumMessage $Message
        return
    }
    $owner=[string]$script:config.codexChatId
    if ($room) {$owner=[string]$Message.chat.id}
    elseif (!$owner -or $Message.chat.type -ne 'private' -or [string]$Message.chat.id -ne $owner -or [string]$Message.from.id -ne $owner) {return}
    if (([string]$Message.text).Trim() -match '^/commands(?:@\w+)?$') {Show-CommandPicker $owner;return}
    if (!$room -and $typed -match '^/control_(on|off)(?:@\w+)?$') {
        $script:state.controlGroup=if ($Matches[1] -eq 'on') {$script:state.forumChat} else {''}
        if (!$script:state.controlGroup -or (Get-ControlDestination) -ne $script:state.controlGroup) {
            $script:state.controlGroup=''
            Send-Text $owner (Get-Label 'controlOff')
        } else {Send-Text $owner (Get-Label 'controlOn')}
        Save-State
        return
    }
    if ($room -and $Message.text.Trim() -match '^/preview_(on|off)(?:@\w+)?$') {
        $script:state.autoPreviews=$Matches[1] -eq 'on'
        Save-State
        $key=if ($script:state.autoPreviews) {'auto'} else {'manual'}
        Send-Text $owner (Get-Label $key)
        return
    }
    if ($Message.text -and $Message.text.Trim() -match '^(?:/menu(?:@\w+)?|меню)$') { Show-ControlMenu $owner; return }
    if (!$room -and (Handle-TaskMessage $Message $script:state.codexReplies[[string]$Message.reply_to_message.message_id])) {return}
    if (Handle-AppMessage $Message) { return }
    if ($Message.document -or $Message.photo -or $Message.video -or $Message.audio) { Receive-CodexFile $Message; return }
    if ($Message.voice) { Start-VoiceReply $Message; return }
    if (-not $Message.text) { return }
    if ($Message.text.Trim() -match '^/updates(?:@\w+)?(?:\s+(on|off))?$') {
        Set-ReleaseAlerts $owner $Matches[1]
        return
    }
    if ($Message.text.Trim() -match '^/(start|help|status)(?:@\w+)?(?:\s+.*)?$') {
        Show-BotGuide $owner $Matches[1]
        return
    }
    if ($Message.text.Trim() -match ('^/(?:language|lang)(?:@\w+)?(?:\s+({0}))?$' -f $script:languageCodes)) {
        if ($Matches[1]) {
            Set-BotLanguage $Matches[1]
            Send-Text $owner (Get-Label 'selected')
        } else { Show-Languages $owner }
        return
    }
    if ($Message.text.Trim() -match '^/voice(?:@\w+)?$') {
        Send-VoiceHelp
        return
    }
    if (Handle-CodexMessage $Message $Message.text.Trim()) { return }
    if ($Message.text.Trim() -match '^/screenshot(@\w+)?$') {
        Request-ScreenShare $owner
        return
    }
    if ($Message.text.Trim() -match '^/(shutdown|reboot|cancel)\b') {
        if ($script:config.allowPower) { Request-PowerCommand $Message $Message.text.Trim() }
        else { Send-Text $owner (Get-Label 'powerOff') }
        return
    }
    Show-BotGuide $owner 'status'
}
function Handle-Callback($Callback) {
    $topicRoute=$null
    $controlTopic=$null
    if ($Callback.from.is_bot) {return}
    if (!(Test-CommandButton $Callback.data)) {
        if ([string]$Callback.from.id -eq [string]$script:config.codexChatId) {
            Invoke-Api 'answerCallbackQuery' @{callback_query_id=$Callback.id;text=(Get-Label 'cmdOff')} | Out-Null
        }
        return
    }
    if (Handle-NativeCallback $Callback) {return}
    if ($Callback.data -like 'update:*') { Invoke-ReleaseCallback $Callback; return }
    $room=$Callback.data -match '^(menu|pick|app|power|guide|lang):' -and (Test-ControlRoom $Callback.message $Callback.from)
    $controlTopic=$null
    if ($room) {
        $origin=Get-CommandRoute $Callback.message
        if (!$origin.general) {$controlTopic=$origin}
    }
    if (!$room -and ($Callback.message.chat.type -ne 'private' -or $Callback.data -like 'forum:*')) {
        Handle-ForumCallback $Callback
        return
    }
    $owner=[string]$script:config.codexChatId
    if ($room) {$owner=[string]$Callback.message.chat.id}
    elseif (!$owner -or $Callback.message.chat.type -ne 'private' -or [string]$Callback.message.chat.id -ne $owner -or [string]$Callback.from.id -ne $owner) {return}
    if ($Callback.data -like 'pick:*') {Invoke-CommandPicker $Callback;return}
    if ($Callback.data -like 'menu:*') { Invoke-MenuCallback $Callback; return }
    if (Handle-TaskCallback $Callback $null) {return}
    if (Handle-AppCallback $Callback) { return }
    if ($Callback.data -match '^guide:(active|language|help|status)$') {
        Invoke-GuideAction $owner $Callback.id $Matches[1]
        return
    }
    if ($Callback.data -match '^qa:([0-9a-f]{32}):(\d{1,2})$') {
        Submit-QuestionAnswer $owner $Callback.message.message_id @{qid=$Matches[1];choice=[int]$Matches[2]} $Callback.id
        return
    }
    if ($Callback.data -match '^fresh:([a-f0-9-]{36})$') {
        Start-FreshChat $Callback $Matches[1]
        return
    }
    if ($Callback.data -match ('^lang:({0})$' -f $script:languageCodes)) {
        Set-BotLanguage $Matches[1]
        Invoke-Api 'answerCallbackQuery' @{callback_query_id=$Callback.id; text=(Get-Label 'selected')} | Out-Null
        Invoke-Api 'editMessageText' @{chat_id=$owner;message_id=$Callback.message.message_id;text=(Get-Label 'selected')} | Out-Null
        return
    }
    if ($Callback.data -match '^voice:(send|cancel):([a-f0-9]{32})$') {
        Complete-VoiceReply $Callback $Matches[1] $Matches[2]
        return
    }
    if ($script:config.allowPower -and $Callback.data -like 'power:*') {
        Handle-PowerCallback $Callback
        return
    }
    if ([string]$Callback.data -match '^active:([0-9]{1,6})$') {
        Handle-ActiveCallback $Callback ([int]$Matches[1])
    }
}
if ($LibraryOnly) { return }
if ($IsMacOS) {
    if (([int][IO.File]::GetUnixFileMode($configPath) -band 63) -ne 0) {throw 'config.json must be private (chmod 600).'}
    $token=$script:config.botToken
    if (!$script:config.botId -or ($token -split ':')[0] -ne [string]$script:config.botId) {throw 'Run macos/Install.command to pair your bot.'}
} else {
    $secret = ConvertTo-SecureString $script:config.protectedToken
    $token = [Net.NetworkCredential]::new('', $secret).Password
}
if ($token -notmatch '^[0-9]+:[a-zA-Z0-9_-]+$' -or $script:config.codexChatId -notmatch '^[1-9][0-9]+$') { if ($IsMacOS) {throw 'Run macos/Install.command first.'}; throw 'Run Setup.ps1 first.' }
if (!$IsMacOS) {$script:config | Add-Member -NotePropertyName botToken -NotePropertyValue $token}
if ($Check) { Get-StatusText; return }
$mutexName=if ($IsMacOS) {"CodexTelegramMac-$([Environment]::UserName)"} else {'Local\CodexTelegramWindows'}
$mutex = [System.Threading.Mutex]::new($false, $mutexName)
if (-not $mutex.WaitOne(5000)) { throw (Get-Label 'running') }
try {
    Write-Host (Get-Label 'started')
    Confirm-ReleaseStartup
    # Ignore notifications from past boots, keeping persistent state small.
    foreach ($key in @($script:state.notified.Keys)) {
        if (-not $key.StartsWith("$script:boot/")) { $script:state.notified.Remove($key) }
    }
    $script:nextCodexScan = [DateTime]::MinValue
    $script:scanFailures = 0
    while ($true) {
        try {
            try { Send-ConsentAlerts } catch { Write-Log 'Consent notification failed.' }
            try {Test-PowerTimer} catch {Write-Log 'Timer check failed.'}
            try {Update-VoiceReply} catch {Write-Log 'Voice processing failed.'}
            Invoke-DueCodexScan
            Sync-BotMenu
            $updates = @(Invoke-Api 'getUpdates' @{ offset = $script:state.offset; timeout = (Get-UpdateTimeout); limit = 20; allowed_updates = @('message', 'callback_query') })
            foreach ($update in $updates) {
                try {
                    if ($update.message) { Handle-Message $update.message }
                    if ($update.callback_query) { Handle-Callback $update.callback_query }
                }
                catch {
                    Write-Log 'Update handler failed. The action was not automatically replayed.'
                    try {Send-CommandFailure $update} catch {Write-Log 'Could not deliver command status.'}
                }
                $script:state.offset = [long]$update.update_id + 1
                Save-State
                if ($script:restartForUpdate) {if ($IsMacOS) {exit 42}; return}
            }
            if ($updates.Count -lt 20) { Flush-CodexFiles }
            Update-ReleaseAlerts
            $script:pollFailures=0
        } catch {
            Write-Log $_.Exception.Message
            $seconds=@(1,2,4,8,15)[[int]$script:pollFailures]
            $script:pollFailures=[Math]::Min(4,[int]$script:pollFailures+1)
            if ($_.Exception.Message -match 'retry after (\d{1,5})') {$seconds=[Math]::Max($seconds,[int]$Matches[1])}
            Start-Sleep -Seconds $seconds
        }
    }
} finally { Stop-VoiceWorker; $mutex.ReleaseMutex(); $mutex.Dispose() }
