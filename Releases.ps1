# Set this to the stable version shipped with the source tree before tagging it.
$script:botVersion = [version]'0.12.2'
$script:nextReleaseCheck = [DateTime]::MinValue

function Get-PublicRelease {
    # No bot token, GitHub credentials, chat ID or local state goes to GitHub.
    $json = & "$env:SystemRoot\System32\curl.exe" --disable --silent --fail --max-time 6 --max-filesize 1048576 --user-agent 'CodexTelegramWindows' 'https://api.github.com/repos/bit-mp3/codex-telegram-windows/releases/latest'
    if ($LASTEXITCODE -ne 0) { throw 'GitHub release check failed' }
    return ($json -join "`n") | ConvertFrom-Json
}

function Set-ReleaseAlerts($Owner, $Mode) {
    if ($Mode) {
        $script:state.releaseMuted = $Mode -eq 'off'
        Save-State
        if (!$script:state.releaseMuted) { $script:nextReleaseCheck = [DateTime]::MinValue }
    }
    $key = if ($script:state.releaseMuted) { 'updatesOff' } else { 'updatesOn' }
    Send-Text $Owner (Get-Label $key @("v$script:botVersion"))
}

function Update-ReleaseAlerts {
    $owner = [string]$script:config.codexChatId
    if ($owner -notmatch '^[1-9][0-9]+$' -or $script:state.releaseMuted -or
        [DateTime]::UtcNow -lt $script:nextReleaseCheck) { return }
    $script:nextReleaseCheck = [DateTime]::UtcNow.AddMinutes(15)
    try {
        $release = Get-PublicRelease
        if ($release.draft -ne $false -or $release.prerelease -ne $false) { return }
        $tag = [string]$release.tag_name
        if ($tag -cnotmatch '\Av?((?:0|[1-9][0-9]{0,8})(?:\.(?:0|[1-9][0-9]{0,8})){2})\z') { return }
        $version = [version]$Matches[1]
        if ($version -le $script:botVersion) { return }
        $last = $script:state.releaseNotified
        if ($last -and $version -le [version]$last) { return }
        $button = @{text=(Get-Label 'releaseLink')
            url="https://github.com/bit-mp3/codex-telegram-windows/releases/tag/$tag"}
        $body = @{chat_id=(Get-ControlDestination);parse_mode='HTML';reply_markup=@{inline_keyboard=, @($button)}
            text=(Get-Label 'releaseNotice' @("v$version","v$script:botVersion"))}
        $sent = Invoke-Api 'sendMessage' $body
        if (!$sent.message_id) { throw 'Missing Telegram acknowledgement' }
        $script:state.releaseNotified = [string]$version
        Save-State
    } catch { Write-Log 'Release check or delivery failed. Will retry later.' }
}
