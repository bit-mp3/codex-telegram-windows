param([string]$Source)
$ErrorActionPreference = 'Stop'
function Get-CimInstance { @{LastBootUpTime=[DateTime]::Today} }
$data = (New-Item -ItemType Directory -Path (Join-Path $PSScriptRoot ('preview-' + [guid]::NewGuid().ToString('N')))).FullName
[IO.File]::WriteAllText("$data/config.json",'{"allowFiles":true,"allowResume":true,"botToken":"fixture","chatIds":["123"],"codexChatId":"123"}')
. "$Source/Bot.ps1" -DataRoot $data -LibraryOnly
function Invoke-Api($Method,$Body,$PhotoPath,$AlbumPaths) {
    if ($Method -eq 'sendPhoto' -and -not [IO.File]::Exists($PhotoPath)) {throw 'No PNG'}
    $script:methodUsed=$Method
    if ($Method -eq 'sendMessage') { $script:lastText=$Body.text }
    if ($Method -eq 'sendRichMessage') {
        $blocks = ($Body.rich_message | ConvertFrom-Json).blocks
        if ($blocks[0].type -ne 'heading' -or $blocks[0].text -ne 'UI') {throw 'Bad rich message'}
        $slides = ($blocks | Where-Object type -eq 'slideshow').blocks
        $script:lastText = $blocks.text -join ' '
        if ($slides.Count -ne $AlbumPaths.Count) {throw 'Slide count'}
        for ($i=0; $i -lt $slides.Count; $i++) {
            if ($slides[$i].photo.media -ne "attach://image$i" -or $slides[$i].photo.type -ne 'photo' -or -not [IO.File]::Exists($AlbumPaths[$i])) {throw 'Bad slide'}
        }
        return @{message_id=95}
    }
    if ($Method -eq 'sendMediaGroup') {
        $media = $Body.media | ConvertFrom-Json
        if ($media.Count -ne 2 -or $media[1].media -ne 'attach://image1' -or $AlbumPaths.Count -ne 2) {throw 'Bad album'}
        return @(@{message_id=91},@{message_id=92})
    }
    @{message_id=88}
}
function Invoke-CodexBridge($Request) {
    if ($Request.op -eq 'scan') {
        return [pscustomobject]@{events=@(@{id='thread';key=$script:key;at=[DateTimeOffset]::UtcNow.ToUnixTimeSeconds();preview=$true;title='UI';brief='Result text'})}
    }
    if ($Request.op -eq 'preview') {
        if ($Request.number -eq 0) { return @{numbers=$script:numbers} }
        return @{png='iVBORw0KGgo='}
    }
    if ($Request.op -eq 'resume') { $script:routed=$Request.thread; return @{accepted=$true} }
}
$message=@{from=@{id=123};chat=@{id=123;type='private'};text='/preview_off'}
Handle-Message $message
if ($state.autoPreviews -or (Get-Content "$data/state.json" -Raw | ConvertFrom-Json).autoPreviews) {throw 'Off failed'}
$script:key='test'
$script:numbers=@(1)
Send-CodexNotifications
if ($script:lastText -notmatch 'Result text') {throw 'Missing summary'}
if ($script:methodUsed -ne 'sendMessage') {throw 'Manual mode'}
$message.reply_to_message=@{message_id=88}
$message.text='/preview'
Handle-Message $message
if ($script:methodUsed -ne 'sendPhoto' -or $script:routed) {throw 'Manual photo'}
$script:numbers=@(1,3)
Handle-Message $message
if ($script:methodUsed -ne 'sendRichMessage' -or $state.codexReplies['95'].key -ne 'test') {throw 'Manual slideshow'}
$script:numbers=1..10
$message.text='превью'
Handle-Message $message
if ($script:methodUsed -ne 'sendRichMessage') {throw 'Ten slides'}
$message.reply_to_message=@{message_id=95}
$message.text='next'
Handle-Message $message
if ($script:routed -ne 'thread') {throw 'Slideshow reply routing'}
$script:routed=$null
$message.text='/preview_on'
Handle-Message $message
$script:key='test2'
$script:numbers=@(1,3)
Send-CodexNotifications
if ($script:methodUsed -ne 'sendRichMessage' -or $script:lastText -notmatch 'Result text') {throw 'Missing album or text'}
$message.text='next'
$message.reply_to_message=@{message_id=95}
Handle-Message $message
if ($script:routed -ne 'thread') {throw 'Wrong reply routing'}
if (Get-ChildItem "$data/*.png") {throw 'Temporary image retained'}
'PASS: off, on, persistent state, photo delivery and reply binding'
