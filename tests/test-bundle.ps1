param([string]$Source)
$ErrorActionPreference='Stop'
$data=(New-Item -ItemType Directory -Path (Join-Path $env:TEMP ([guid]::NewGuid().ToString('N')))).FullName
@{codexChatId='123';chatIds=@('123');allowFiles=$true;botToken='fixture'} | ConvertTo-Json | Set-Content "$data/config.json" -Encoding UTF8
. "$Source/Bot.ps1" -DataRoot $data -LibraryOnly
$script:state.autoPreviews=$true
$script:calls=@()
function Invoke-Api($Method,$Body,$AlbumPaths,$Documents) {
    $script:calls+=$Method
    if ($Method -eq 'sendRichMessage') {
        $blocks=($Body.rich_message | ConvertFrom-Json).blocks
        if (($blocks.type -join ',') -ne 'heading,paragraph,paragraph,slideshow,document,document') {throw 'Expected one mixed result'}
        if ($blocks[0].size -ne 3 -or $blocks[0].text -ne 'A & B' -or $blocks[2].text -ne 'Summary') {throw 'Text missing'}
        if ($blocks[3].blocks.Count -ne 2 -or $blocks[5].document.media -ne 'attach://doc1') {throw 'Broken attachment'}
        if ($AlbumPaths.Count -ne 2 -or $Documents.Count -ne 2 -or [IO.File]::ReadAllText($Documents[1].path) -ne 'abc') {throw 'Bad documents'}
    } elseif ($Method -eq 'sendMessage') {
        if ($Body.parse_mode -ne 'HTML' -or $Body.text -notlike '*<b>*' -or $Body.text -match '<unsafe>') {throw 'Bad formatting'}
    }
    @{message_id=47}
}
function Invoke-CodexBridge($Request) {
    if ($Request.op -eq 'preview') {return @{numbers=@(1,2);png='YWJj'}}
    if ($Request.op -eq 'document') {return @{data='YWJj'}}
    $docs=@(@{id='a';path='one.txt';size=3},@{id='b';path='two.txt';size=3})
    return [pscustomobject]@{events=@(@{key='one';id='test';at=[DateTimeOffset]::UtcNow.ToUnixTimeSeconds();title='A & B';brief='Summary';preview=$true;documents=$docs})}
}
Send-CodexNotifications
Send-CodexNotifications
if (($calls -join ',') -ne 'sendRichMessage' -or $state.codexReplies['47'].thread -ne 'test') {throw 'Duplicate or missing routing'}
if (Get-ChildItem "$data/*.bin","$data/*.png") {throw 'Temporary media retained'}
$account=@{key='account/300';minutes=300;at=100;reset=1000;left=5}
$chat=@{key='context/test';title='<unsafe>';at=100;left=4.9}
Send-UsageWarnings @($account,$chat) '123'
if ($calls.Count -ne 2) {throw 'Boundary failed'}
$account.left=4
1..2 | ForEach-Object {Send-UsageWarnings @($account,$chat) '123'}
if ($calls.Count -ne 3) {throw 'Repeated alert'}
$chat.left=30
Send-UsageWarnings @($chat) '123'
$chat.left=1
$account.at=1100
$account.reset=2000
Send-UsageWarnings @($account,$chat) '123'
if ($calls.Count -ne 5) {throw 'Reset failed'}
'PASS: combined result, escaping, threshold, deduplication and reset'
