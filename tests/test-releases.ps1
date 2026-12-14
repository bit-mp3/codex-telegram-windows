param([string]$Source)
$ErrorActionPreference='Stop'
$data=(New-Item -ItemType Directory -Path (Join-Path $env:TEMP ([guid]::NewGuid().ToString('N')))).FullName
@{codexChatId='123';chatIds=@('123');botToken='fixture'} | ConvertTo-Json | Set-Content "$data/config.json" -Encoding UTF8
. "$Source/Bot.ps1" -DataRoot $data -LibraryOnly
$script:botVersion=[version]'0.6.0'
$script:checks=0
$script:sent=@()
function Get-PublicRelease {
    $script:checks++
    if ($script:offline) { throw 'offline' }
    return @{tag_name=$script:tag;draft=$script:draft;prerelease=$script:pre;html_url='https://invalid.invalid'}
}
function Invoke-Api($Method,$Body){
    if ($Method -ne 'sendMessage' -or $Body.chat_id -ne '123') {throw 'Unexpected recipient'}
    if ($script:reject) {throw 'unavailable'}
    if ($Body.reply_markup) { $script:sent+=$Body }
    else { $script:status=$Body.text }
    return @{message_id=44}
}
function Check-Now {
    $script:nextReleaseCheck=[DateTime]::MinValue
    Update-ReleaseAlerts
}
$script:pre=$false
$script:draft=$false
foreach($script:tag in 'v0.5.0','v0.6.0','v0.7.0-rc.1','v0.7.0?token','v0.7.0/evil','bad') { Check-Now }
$script:tag='v0.7.0'
$script:pre=$true
Check-Now
$script:pre=$false
$script:draft=$true
Check-Now
$script:draft=$false
$script:offline=$true
Check-Now
$script:offline=$false
$script:reject=$true
Check-Now
if ($state.releaseNotified -or $sent.Count) {throw 'Unexpected release'}
$script:reject=$false
Check-Now
$count=$checks
Update-ReleaseAlerts
if ($checks -ne $count -or $sent.Count -ne 1 -or $sent[0].text -notlike '*v0.7.0*' -or
    $sent[0].reply_markup.inline_keyboard[0][0].url -ne 'https://github.com/bit-mp3/codex-telegram-windows/releases/tag/v0.7.0') {throw 'Alert or interval'}
$api=(Get-Item function:Invoke-Api).ScriptBlock
$fetch=(Get-Item function:Get-PublicRelease).ScriptBlock
. "$Source/Bot.ps1" -DataRoot $data -LibraryOnly
Set-Item function:Invoke-Api $api
Set-Item function:Get-PublicRelease $fetch
$script:botVersion=[version]'0.6.0'
Check-Now
if ($sent.Count -ne 1 -or $state.releaseNotified -ne '0.7.0') {throw 'Restart duplicate'}
$msg=@{chat=@{id=123;type='private'};from=@{id=456};text='/updates off'}
Handle-Message $msg
if ($state.releaseMuted) {throw 'Outsider changed preferences'}
$msg.from.id=123
Handle-Message $msg
$script:tag='v0.10.0'
$count=$checks
Check-Now
if ($checks -ne $count -or !(Get-Content "$data/state.json" -Raw | ConvertFrom-Json).releaseMuted) {throw 'Mute'}
$msg.text='/updates'
Handle-Message $msg
if (!$state.releaseMuted -or $status -notlike '*v0.6.0*') {throw 'Status'}
$msg.text='/updates on'
Handle-Message $msg
Update-ReleaseAlerts
if ($sent.Count -ne 2 -or $state.releaseNotified -ne '0.10.0') {throw 'Re-enable or numeric order'}
'PASS stable release, version ordering, owner, retry, interval, restart, mute and resume'
