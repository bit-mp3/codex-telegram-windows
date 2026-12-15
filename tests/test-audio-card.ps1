param([string]$Source)
$ErrorActionPreference='Stop'
$data=(New-Item -ItemType Directory -Path (Join-Path $env:TEMP ([guid]::NewGuid().ToString('N')))).FullName
@{codexChatId='123';chatIds=@('123');allowFiles=$true;botToken='fixture'} | ConvertTo-Json | Set-Content "$data/config.json" -Encoding UTF8
. "$Source/Bot.ps1" -DataRoot $data -LibraryOnly
$script:state.autoPreviews=$true
$script:calls=0
function Invoke-CodexBridge($Request) {
    if ($Request.op -eq 'preview') {return @{numbers=@(1);png='YWJj'}}
    if ($Request.op -eq 'document') {return @{data='YWJj'}}
    throw 'unexpected request'
}
function Invoke-Api($Method,$Body,$AlbumPaths,$Documents) {
    $script:calls++
    if ($Method -ne 'sendRichMessage' -or $Body.chat_id -ne '-10042' -or $Body.message_thread_id -ne 9) {throw 'route'}
    $blocks=($Body.rich_message | ConvertFrom-Json).blocks
    if (($blocks.type -join ',') -ne 'heading,paragraph,paragraph,photo,audio,audio,audio') {throw 'blocks'}
    if ($AlbumPaths.Count -ne 1 -or $Documents.Count -ne 3) {throw 'count'}
    for($i=0;$i -lt 3;$i++) {
        if ($blocks[4+$i].audio.media -ne "attach://doc$i" -or [IO.File]::ReadAllText($Documents[$i].path) -ne 'abc') {throw 'attachment'}
    }
    @{message_id=47}
}
$topicRoute=@{group='-10042';topic=9}
$docs=@(1..3|ForEach-Object {@{id="$_";path="$_.mp3";size=3}})
$res=Send-ResultBundle @{brief='Summary';preview=$true;documents=$docs} @{title='Demo';key='test'} '123' 'done' ''
if ($res.message_id -ne 47 -or $calls -ne 1) {throw 'not bundled'}
if (Get-ChildItem "$data/*.bin","$data/*.png") {throw 'temp files'}
'PASS one topic card, preview, three audio attachments'
