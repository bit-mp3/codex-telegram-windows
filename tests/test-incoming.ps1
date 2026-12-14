param([string]$Source)
$ErrorActionPreference='Stop'
$data=(New-Item -ItemType Directory -Path (Join-Path $env:TEMP ([guid]::NewGuid().ToString('N')))).FullName
@{codexChatId='123';chatIds=@('123');allowResume=$true;botToken='fixture'} | ConvertTo-Json | Set-Content "$data/config.json" -Encoding UTF8
. "$Source/Bot.ps1" -DataRoot $data -LibraryOnly
foreach ($path in '../x','photos/../x','documents/file.exe?x','documents/bad"file','https://invalid') {
    try { Invoke-Api 'downloadAttachment' @{file_path=$path}; throw 'Invalid path allowed' }
    catch { if ($_.Exception.Message -ne 'Invalid Telegram attachment path') { throw } }
}
$thread='11111111-2222-4333-8444-555555555555'
$script:state.codexReplies['11']=@{thread=$thread;title='A'}
$script:state.codexReplies['12']=@{thread='other';title='B'}
$script:requests=@()
$script:downloads=0
$script:bytes=[byte[]]::new(2000001)
$script:bytes[2000000]=42
function Invoke-Api($Method,$Body){
    if ($Method -eq 'sendMessage') { $script:last=$Body.text; return @{message_id=71} }
    if ($Method -eq 'getFile') { return @{file_path='documents/file_3.pdf';file_size=$script:bytes.Length} }
    if ($Method -eq 'downloadAttachment') { $script:downloads++; return ,$script:bytes }
    throw $Method
}
function Invoke-CodexBridge($Request) {
    $script:requests+=$Request
    if ($Request.op -eq 'upload') {
        return @{accepted=(!$script:fail);next=($Request.offset+[Convert]::FromBase64String($Request.data).Length)}
    }
    if ($Request.op -eq 'resume') { return @{accepted=$true;title='A'} }
    throw 'Unexpected call'
}
function New-FileReply($id,$parent) {
    @{chat=@{id=123;type='private'};from=@{id=123};message_id=$id;reply_to_message=@{message_id=$parent}
        document=@{file_id='demo';file_name='Report (1).pdf';file_size=$script:bytes.Length}}
}
$msg=New-FileReply 21 11
$msg.from.id=999
Handle-Message $msg
$msg.from.id=123
$msg.chat.type='group'
Handle-Message $msg
$msg.chat.type='private'
$script:config.allowResume=$false
Handle-Message $msg
$script:config.allowResume=$true
Handle-Message (New-FileReply 22 999)
$big=New-FileReply 23 11
$big.document.file_size=20000001
Handle-Message $big
if ($downloads -or $requests.Count -or $last -ne (Get-Label 'uploadLimit')) {throw 'Upload guard'}
$msg.caption='/shutdown 30'
Handle-Message $msg
if ($requests.Count -ne 3 -or $requests[1].offset -ne 2000000 -or $requests[1].data -ne 'Kg==' -or $requests[0].sha256.Length -ne 64) {throw 'Chunks'}
if ($requests[2].op -ne 'resume' -or $requests[2].thread -ne $thread -or $requests[2].prompt -ne $msg.caption -or $requests[2].uploads[0] -ne '21') {throw 'Caption'}
if ($state.codexReplies['71'].thread -ne $thread) {throw 'Receipt'}
$script:bytes=[byte[]](9,10,7)
$a=New-FileReply 24 71
$a.media_group_id='group1'
$b=New-FileReply 25 $null
$b.media_group_id='group1'
$b.Remove('document')
$b.photo=@(@{file_id='small';file_size=1},@{file_id='large';file_size=3})
Handle-Message $a
Handle-Message $a
Handle-Message $b
if ($downloads -ne 1) {throw 'Premature transfer'}
$state.incoming.group1.at-=5
Save-State
$mock=(Get-Item function:Invoke-Api).ScriptBlock
$bridge=(Get-Item function:Invoke-CodexBridge).ScriptBlock
. "$Source/Bot.ps1" -DataRoot $data -LibraryOnly
Set-Item function:Invoke-Api $mock
Set-Item function:Invoke-CodexBridge $bridge
Flush-CodexFiles
Flush-CodexFiles
if ($requests.Count -ne 6 -or ($requests[-1].uploads -join ',') -ne '24,25' -or $requests[-1].prompt -or $requests[-2].name -ne 'telegram-25.jpg') {throw 'Album after restart'}
Submit-CodexFiles @(@{parent='11'},@{parent='12'})
if ($downloads -ne 3) {throw 'Cross-chat album'}
$script:fail=$true
Handle-Message (New-FileReply 26 11)
if ($last -ne (Get-Label 'uploadFailed') -or $requests[-1].op -eq 'resume') {throw 'Incomplete upload'}
# Exercise Windows PowerShell serialization and the Python worker together,
# using an isolated session and no real Telegram traffic or Codex launch.
$env:LOCALAPPDATA=$data
$env:CODEX_HOME=$data
$script:config | Add-Member -NotePropertyName python -NotePropertyValue (Get-Command python.exe -CommandType Application|Select-Object -First 1).Source -Force
$folder=New-Item -ItemType Directory -Path "$data/sessions/2026/01/01" -Force
@{type='session_meta';payload=@{id=$thread;cwd=$data}} | ConvertTo-Json -Compress | Set-Content "$folder/rollout-demo-$thread.jsonl" -Encoding UTF8
$script:bytes=[byte[]]::new(2000001)
$script:bytes[2000000]=42
if (Test-Path "$Source/voice_session.py") {
    function Invoke-CodexBridge($Request) {
        $out=$Request | ConvertTo-Json -Depth 5 -Compress | & $script:config.python -B "$Source/codex_bridge.py"
        return $out | ConvertFrom-Json
    }
} else { . "$Source/CodexBridge.ps1" }
Copy-TelegramFileToCodex @{id='77';file='demo';name='Example.pdf';size=$script:bytes.Length} $thread
$stored=@(Get-ChildItem -LiteralPath $data -Recurse -Filter Example.pdf)
if ($stored.Count -ne 1 -or $stored[0].Length -ne $script:bytes.Length -or [IO.File]::ReadAllBytes($stored[0].FullName)[-1] -ne 42) {throw 'Python transfer'}
'PASS attachment guards, captions, chunking, replies, albums, restart and Python transfer'
