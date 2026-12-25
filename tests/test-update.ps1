param([string]$Source)
$ErrorActionPreference='Stop'
. "$Source/Releases.ps1"
$script:config=@{codexChatId='123'}
$script:uiLanguage='en'
$script:botVersion=[version]'0.12.2'
$script:release=@{tag_name='v0.13.0';draft=$false;prerelease=$false;assets=@(
    @{name='codex-telegram-windows-v0.13.0.zip';size=9000;state='uploaded';digest=('sha256:'+('a'*64))}
)}
function Get-PublicRelease {$script:release}
function Get-Label {'GitHub'}
function Invoke-Api {}
function Get-ControlDestination {'-100123'}
function Send-Text {$script:errors++}
function Write-Log {}
$script:starts=0
$script:errors=0
function Start-BotUpdate($Tag,$Digest) {
    if ($Tag -ne 'v0.13.0' -or $Digest -ne ('a'*64)) {throw 'Bad asset'}
    $script:starts++
}
$buttons=Get-ReleaseButtons $release $release.tag_name
$cb=@{message=@{chat=@{id='-100999';type='supergroup'}};from=@{id=456};data=$buttons.inline_keyboard[0][1].callback_data}
Invoke-ReleaseCallback $cb
$cb.from.id=123
Invoke-ReleaseCallback $cb
if ($starts -or $errors) {throw 'Unexpected recipient'}
$cb.message.chat.id='-100123'
Invoke-ReleaseCallback $cb
if ($starts -ne 1) {throw 'Missing group update'}
$cb.message.chat=@{id=123;type='private'}
Invoke-ReleaseCallback $cb
$release.assets[0].digest='sha256:'+('b'*64)
Invoke-ReleaseCallback $cb
$release.assets[0].digest='sha256:'+('a'*64)
$script:botVersion=[version]'0.13.0'
Invoke-ReleaseCallback $cb
if ($starts -ne 2 -or $errors -ne 2) {throw 'Update replay or changed digest'}
Add-Type -AssemblyName System.IO.Compression.FileSystem
$dir=Join-Path $env:TEMP ([guid]::NewGuid().ToString('N'))
foreach ($item in 'package','stage','runtime','backup') {[IO.Directory]::CreateDirectory((Join-Path $dir $item))|Out-Null}
foreach ($name in 'Bot.ps1','Commands.ps1','Releases.ps1','UpdateBot.ps1','messages.json','Sessions.cs','codex_bridge.py','task_control.py','MacPlatform.ps1','MacApps.ps1') {
    Copy-Item -LiteralPath (Join-Path $Source $name) -Destination "$dir/package"
}
'bad'|Set-Content "$dir/package/config.json"
'original'|Set-Content "$dir/runtime/config.json"
'previous'|Set-Content "$dir/runtime/Bot.ps1"
$archive=Join-Path $dir 'release.zip'
[IO.Compression.ZipFile]::CreateFromDirectory("$dir/package",$archive)
$hash=(Get-FileHash $archive).Hash.ToLowerInvariant()
$rejected=$false
try {Expand-VerifiedRelease $archive "$dir/stage" ('b'*64) 'v0.13.0'}catch{$rejected=$true}
if (!$rejected) {throw 'Wrong digest accepted'}
$tag='v'+([regex]::Match((Get-Content "$dir/package/Releases.ps1" -Raw),"version\]'([0-9.]+)'")).Groups[1].Value
Expand-VerifiedRelease $archive "$dir/stage" $hash $tag
if (Test-Path "$dir/stage/config.json") {throw 'Configuration in stage'}
try {Install-BotRuntime "$dir/runtime" "$dir/stage" "$dir/backup" {throw 'Forced startup failure'}} catch {
    if ($_.Exception.Message -ne 'Forced startup failure') {throw}
}
if ((Get-Content "$dir/runtime/Bot.ps1") -ne 'previous' -or (Test-Path "$dir/runtime/Sessions.cs")) {throw 'Rollback failed'}
Install-BotRuntime "$dir/runtime" "$dir/stage" "$dir/backup" {}
if ((Get-Content "$dir/runtime/config.json") -ne 'original' -or !(Test-Path "$dir/runtime/Sessions.cs")) {throw 'Install failed'}
'PASS owner, release binding, ZIP integrity, configuration isolation and rollback'
