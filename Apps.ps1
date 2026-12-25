$script:appSearch=@{}
function Test-AppOwner($Chat,$Sender) {
    $id=[string]$script:config.codexChatId
    if ($room -and $Chat.type -eq 'supergroup' -and [string]$Chat.id -eq $script:state.forumChat -and [string]$Sender.id -eq $id) {return $true}
    return ($id -and $Chat.type -eq 'private' -and [string]$Chat.id -eq $id -and [string]$Sender.id -eq $id)
}
function Request-AppData($Action,$Id) {
    try {
        $request=@{op='apps';action=$Action}
        if ($Action -eq 'open') { $request.id=$Id }
        $r=Invoke-CodexBridge $request
        if ($r -and !$r.error) {return $r}
        if ($r.error -in 'appsOff','appsDenied') {return $r}
    } catch { Write-Log 'Application lookup failed.' }
    return @{error='appsError'}
}
function Open-ListedApp($Id) {
    $r=Request-AppData 'open' $Id
    if ($r.error) {return (Get-Label $r.error)}
    if (!$r.opened) {return (Get-Label 'appsError')}
    return (Get-Label 'appsOpened' @($r.opened))
}
function Show-AppList($Owner,$View,[int]$Page,[string]$Search,$MessageId,$Toggle) {
    $action=if ($View -eq 'running') {'running'} else {'list'}
    $r=Request-AppData $action
    if ($r.error) {
        if ($MessageId) {
            Invoke-Api 'editMessageText' @{chat_id=$Owner;message_id=$MessageId;text=(Get-Label $r.error)
                reply_markup=@{inline_keyboard=, @(Get-HomeKey)}} | Out-Null
        } else { Send-Text $Owner (Get-Label $r.error) }
        return
    }
    $list=@($r.apps | Where-Object { $_.id -cmatch '^[0-9a-f]{24}$' -and $_.name })
    if ($Toggle) {
        if ($Toggle -notin $list.id) {Send-Text $Owner (Get-Label 'appsDenied');return}
        if ($Toggle -in $script:state.appFavorites) {
            $script:state.appFavorites=@($script:state.appFavorites | Where-Object {$_ -ne $Toggle})
        } else { $script:state.appFavorites+=@($Toggle) }
        Save-State
    }
    if ($View -eq 'favorites') {
        $list=@($list | Where-Object { $_.id -in $script:state.appFavorites })
    }
    if ($Search) {
        $list=@($list | Where-Object { $_.name.IndexOf($Search,[StringComparison]::OrdinalIgnoreCase) -ge 0 })
    }
    if ($View -eq 'open') {
        $exact=@($list | Where-Object { $_.name -eq $Search })
        if ($exact.Count -eq 1) { $list=$exact }
        if ($Search -and $list.Count -eq 1) {
            Send-Text $Owner (Open-ListedApp $list[0].id)
            return
        }
        $View='apps'
    }
    $key=if ($View -eq 'favorites') {'appsFavorites'} elseif ($View -eq 'running') {'appsRunning'} else {'appsTitle'}
    $size=7
    $pages=[Math]::Max(1,[int][Math]::Ceiling($list.Count/$size))
    $Page=[Math]::Min($pages-1,[Math]::Max(0,$Page))
    $text="<b>$(Get-Label $key) · $($list.Count)</b>"
    if (!$list.Count) {
        $empty=if ($View -eq 'favorites') {'appsFavoritesEmpty'} else {'appsNone'}
        $text+="`n`n$(Get-Label $empty)"
    } elseif ($View -ne 'running' -and (Test-BotCommand 'apps') -and (Test-BotCommand 'open') -and (Test-BotCommand 'favorites')) { $text+="`n`n$(Get-Label 'appsHint')" }
    if ($pages -gt 1) { $text+=Get-Label 'page' @(($Page+1),$pages) }
    $rows=@()
    $scope=if ($Search) {'query'} else {$View}
    foreach ($entry in @($list | Select-Object -Skip ($Page*$size) -First $size)) {
        if ($View -eq 'running' -or (!(Test-BotCommand 'open') -and !(Test-BotCommand 'favorites'))) {
            $text+="`n• $([Net.WebUtility]::HtmlEncode($entry.name))"
            continue
        }
        $star=if ($entry.id -in $script:state.appFavorites) {'★'} else {'☆'}
        $rows+=,@(@{text=$entry.name;style='primary';callback_data="app:open:$($entry.id)"},
            @{text=$star;callback_data="app:star:$scope`:$Page`:$($entry.id)"})
    }
    $nav=@()
    if ($Page -gt 0) { $nav+=@{text=(Get-Label 'back');callback_data="app:page:$scope`:$($Page-1)"} }
    $nav+=@{text=(Get-Label 'refresh');style='success';callback_data="app:page:$scope`:$Page"}
    if ($Page+1 -lt $pages) { $nav+=@{text=(Get-Label 'next');callback_data="app:page:$scope`:$($Page+1)"} }
    $rows+=,$nav
    if ($MessageId) { $rows+=,@(Get-HomeKey) }
    $rows=Select-CommandRows $rows
    $body=@{chat_id=$Owner;text=$text;parse_mode='HTML';reply_markup=@{inline_keyboard=$rows}}
    if ($MessageId) {
        $body.message_id=$MessageId
        Invoke-Api 'editMessageText' $body | Out-Null
    } else {
        $sent=Invoke-Api 'sendMessage' $body
        if ($Search -and $sent.message_id) {
            if ($script:appSearch.Count -ge 100) { $script:appSearch.Clear() }
            $script:appSearch[[string]$sent.message_id]=$Search
        }
    }
}
function Handle-AppMessage($Message) {
    if (!$Message.text -or $Message.text.Trim() -notmatch '(?s)^/(apps|open|favorites|running)(?:@\w+)?(?:\s+(.+))?$') {return $false}
    $view=$Matches[1].ToLowerInvariant()
    $search=([string]$Matches[2]).Trim()
    if ($view -in 'favorites','running') { $search='' }
    if (!(Test-AppOwner $Message.chat $Message.from)) {return $true}
    Show-AppList $Message.chat.id $view 0 $search
    return $true
}
function Handle-AppCallback($Callback) {
    if ($Callback.data -notlike 'app:*') {return $false}
    if (!(Test-AppOwner $Callback.message.chat $Callback.from)) {return $true}
    $owner=$Callback.message.chat.id
    $mid=[string]$Callback.message.message_id
    try { Invoke-Api 'answerCallbackQuery' @{callback_query_id=$Callback.id} | Out-Null } catch {}
    if ($Callback.data -cmatch '^app:open:([0-9a-f]{24})$') {
        Send-Text $owner (Open-ListedApp $Matches[1])
    } elseif ($Callback.data -cmatch '^app:(page|star):(apps|query|running|favorites):(\d{1,5})(?::([a-f0-9]{24}))?$') {
        $scope=$Matches[2];$page=[int]$Matches[3];$id=$Matches[4]
        if (($Matches[1] -eq 'star') -ne [bool]$id) {return $true}
        $search=''
        if ($scope -eq 'query') {
            $search=$script:appSearch[$mid]
            if (!$search) {Send-Text $owner (Get-Label 'appsExpired');return $true}
            $scope='apps'
        }
        try { Show-AppList $owner $scope $page $search $mid $id }
        catch { if ($_.Exception.Message -notlike '*message is not modified*') {Send-Text $owner (Get-Label 'appsError')} }
    }
    return $true
}
