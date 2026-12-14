param([string]$Source, [string]$AudioFile, [string]$PythonPath)
$ErrorActionPreference = 'Stop'
$data = (New-Item -ItemType Directory -Path (Join-Path $env:TEMP ([guid]::NewGuid().ToString('N')))).FullName
@{codexChatId='123';allowVoice=$true;allowResume=$true;allowPower=$true;python=$PythonPath;botToken='fixture'} |
    ConvertTo-Json | Set-Content "$data/config.json" -Encoding UTF8
. "$Source/Bot.ps1" -DataRoot $data -LibraryOnly
$script:apiCalls=@()
$script:requests=@()
$script:downloads=0
function Invoke-Api($Method,$Body) {
    $script:apiCalls += @{method=$Method;body=$Body}
    return @{message_id=77}
}
function Read-VoiceBytes($FileId) {
    $script:downloads++
    if (-not $AudioFile) { throw 'Unexpected download' }
    return ,([IO.File]::ReadAllBytes($AudioFile))
}
function Invoke-CodexBridge($Request) {
    $script:requests += $Request
    return @{accepted=$true;title='demo'}
}
function Assert($Condition,$Case) { if (-not $Condition) {throw "Failure: $Case"} }
$msg=@{chat=@{id=123;type='private'};from=@{id=123};message_id=23;voice=@{file_id='voice';duration=3;file_size=2048}}
$cb=@{message=@{chat=$msg.chat;message_id=77};from=$msg.from;id='callback';data='lang:es'}
$reply=@{thread='test-thread';title='demo';at=[DateTimeOffset]::UtcNow.ToUnixTimeSeconds()}
$script:state.codexReplies['11']=$reply
Handle-Message $msg
Assert ($apiCalls[-1].body.text -eq (Get-Label 'voiceHelp')) 'unbound voice'
$msg.reply_to_message=@{message_id=11}
$msg.from.id=42
Handle-Message $msg
Handle-Callback $cb
Assert ($uiLanguage -eq 'ru') 'outsider language'
$msg.from.id=123
$msg.chat.type='group'
Handle-Message $msg
$msg.chat.type='private'
$script:config.allowResume=$false
Handle-Message $msg
$script:config.allowResume=$true
$script:config.allowVoice=$false
Handle-Message $msg
$script:config.allowVoice=$true
$msg.voice.duration=121
Handle-Message $msg
$msg.voice.duration=3
Assert ($downloads -eq 0) 'access, disabled, duration'
Handle-Callback $cb
Assert ($uiLanguage -eq 'es' -and (Get-Label 'refresh') -eq 'Actualizar') 'Spanish'
Handle-Message @{chat=$msg.chat;from=$msg.from;text='/language en'}
Assert ($uiLanguage -eq 'en' -and (Get-Label 'refresh') -eq 'Refresh') 'English'
Assert ((Get-Content "$data/state.json" -Raw | ConvertFrom-Json).language -eq 'en') 'saved language'
$job=@{reply=$reply;message='23'}
Show-VoiceDraft $job '/shutdown'
$cb.data=$apiCalls[-1].body.reply_markup.inline_keyboard[0][0].callback_data
$msg.from.id=42
Handle-Callback $cb
$msg.from.id=123
$cb.message.message_id=15
Handle-Callback $cb
$cb.message.message_id=77
Assert ($requests.Count -eq 0) 'owner and draft binding'
Handle-Callback $cb
Handle-Callback $cb
Assert ($requests.Count -eq 1 -and $requests[0].op -eq 'resume' -and $requests[0].thread -eq 'test-thread' -and $requests[0].prompt -eq '/shutdown' -and -not $powerConfirmations.Count) 'exactly one Codex prompt'
Show-VoiceDraft $job 'cancel me'
$cb.data=$apiCalls[-1].body.reply_markup.inline_keyboard[0][1].callback_data
Handle-Callback $cb
Assert (-not $script:voiceDraft) 'cancel'
Show-VoiceDraft $job 'expired'
$cb.data=$apiCalls[-1].body.reply_markup.inline_keyboard[0][0].callback_data
$script:voiceDraft.expires=[datetime]::UtcNow.AddSeconds(-1)
Handle-Callback $cb
Update-VoiceReply
Assert ($requests.Count -eq 1 -and -not $script:voiceDraft) 'expiration'
if ($AudioFile) {
    Handle-Message $msg
    Assert ($script:voiceJob) 'voice worker start'
    try {
        if (-not $script:voiceJob.process.WaitForExit(90000)) {throw 'Transcription timeout'}
        Update-VoiceReply
        Assert ($script:voiceDraft.prompt -match 'тесты') 'local transcription'
        $cb.data=$apiCalls[-1].body.reply_markup.inline_keyboard[0][0].callback_data
        Handle-Callback $cb
        Assert ($requests.Count -eq 2 -and $requests[-1].prompt -match 'тесты') 'voice routing'
    } finally {Stop-VoiceWorker}
    'PASS: OGG/Opus to local Whisper to confirmed request'
}
'PASS: language, voice guards, routing, cancellation and expiration'
