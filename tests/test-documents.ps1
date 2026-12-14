param([string]$Source)
$ErrorActionPreference = 'Stop'
function Get-CimInstance { @{LastBootUpTime=[DateTime]::Today} }
$data = (New-Item -ItemType Directory -Path (Join-Path $PSScriptRoot ('doc-' + [guid]::NewGuid().ToString('N')))).FullName
[IO.File]::WriteAllText("$data/config.json",'{"allowFiles":true,"allowResume":true,"botToken":"fixture","chatIds":["123"],"codexChatId":"123"}')
. "$Source/Bot.ps1" -DataRoot $data -LibraryOnly
$script:sent = @()
$script:fail = $true
function Invoke-Api($Method,$Body,$DocumentPath,$DocumentName) {
    if ($Method -eq 'sendRichMessage') {throw 'Telegram API: Bad Request: unsupported'}
    if ($Method -eq 'sendDocument') {
        if ($DocumentName -eq 'second.pdf' -and $script:fail) {throw 'fixture offline'}
        if ([IO.File]::ReadAllText($DocumentPath) -ne 'abcabc') {throw 'bad bytes'}
    }
    $script:sent += "$Method/$DocumentName"
    @{message_id=$script:sent.Count}
}
function Invoke-CodexBridge($Request) {
    if ($Request.op -eq 'document') { return @{data='YWJj'} }
    if ($Request.op -eq 'resume') { $script:routed=$Request.thread; return @{accepted=$true} }
    $docs=@(@{id='a';path='first.dwg';size=6},@{id='b';path='second.pdf';size=6})
    return [pscustomobject]@{events=@(@{id='thread';key='test';at=[DateTimeOffset]::UtcNow.ToUnixTimeSeconds();documents=$docs;title='UI'})}
}
try { Send-CodexNotifications } catch { if ($_.Exception.Message -ne 'Pending documents.') {throw} }
$script:fail=$false
Send-CodexNotifications
Send-CodexNotifications
if (($script:sent -join ',') -ne 'sendMessage/,sendDocument/first.dwg,sendDocument/second.pdf') {throw 'Delivery mismatch'}
Handle-Message @{from=@{id=123};chat=@{id=123;type='private'};text='next';reply_to_message=@{message_id=3}}
if ($script:routed -ne 'thread') {throw 'reply failed'}
if (Get-ChildItem "$data/*.bin") {throw 'temporary files retained'}
'PASS: two documents, retry without repeats, reply binding, temporary file cleanup'
