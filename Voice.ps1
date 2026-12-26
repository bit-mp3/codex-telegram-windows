# One in-memory job or draft at a time. Never store audio or transcripts in state.json.
$script:voiceJob = $null
$script:voiceDraft = $null

function Send-VoiceHelp {
    $key = if ($script:config.allowVoice -and $script:config.allowResume) { 'voiceHelp' } else { 'voiceOff' }
    Send-TopicText $script:config.codexChatId (Get-Label $key)
}

function Read-VoiceBytes([string]$FileId) {
    $file = Invoke-Api 'getFile' @{file_id=$FileId}
    if ($file.file_path -cnotmatch '^voice/[a-zA-Z0-9_-]+\.og[ag]$' -or $file.file_size -gt 5000000) {
        throw 'Invalid Telegram voice file'
    }
    $bytes = Invoke-Api 'downloadVoice' @{file_path=$file.file_path}
    if ($bytes.Length -gt 5000000) { throw 'Voice file too large' }
    return ,$bytes
}

function Stop-VoiceWorker {
    if (-not $script:voiceJob) { return }
    $process = $script:voiceJob.process
    $script:voiceJob = $null
    try { if (-not $process.HasExited) { $process.Kill() } }
    finally { $process.Dispose() }
}

function Start-VoiceReply($Message) {
    $owner = $script:config.codexChatId
    $reply = $script:state.codexReplies[(Get-RouteKey $Message.reply_to_message.message_id)]
    if (-not $script:config.allowVoice -or -not $script:config.allowResume -or -not $reply.thread) {
        Send-VoiceHelp
        return
    }
    if ($script:voiceJob -or ($script:voiceDraft -and $script:voiceDraft.expires -gt [DateTime]::UtcNow)) {
        Send-TopicText $owner (Get-Label 'busy')
        return
    }
    if ($Message.voice.duration -gt 120 -or $Message.voice.file_size -gt 5000000) {
        Send-TopicText $owner (Get-Label 'voiceSize')
        return
    }
    try {
        $bytes = Read-VoiceBytes $Message.voice.file_id
        $start = [Diagnostics.ProcessStartInfo]::new()
        $start.FileName = $script:config.python
        $start.Arguments = '"' + (Join-Path $PSScriptRoot 'voice.py') + '"'
        $start.UseShellExecute = $false
        $start.CreateNoWindow = $true
        $start.RedirectStandardInput = $true
        $start.RedirectStandardOutput = $true
        $start.RedirectStandardError = $true
        $process = [Diagnostics.Process]::Start($start)
        $script:voiceJob = @{
            process=$process; reply=$reply; route=$topicRoute; message=[string]$Message.message_id
            deadline=[DateTime]::UtcNow.AddMinutes(4)
        }
        $script:voiceJob.output = $process.StandardOutput.ReadToEndAsync()
        $script:voiceJob.errors = $process.StandardError.ReadToEndAsync()
        $process.StandardInput.BaseStream.Write($bytes, 0, $bytes.Length)
        $process.StandardInput.Close()
        Send-TopicText $owner (Get-Label 'listen')
    } catch {
        Stop-VoiceWorker
        Send-TopicText $owner (Get-Label 'voiceError')
    }
}

function Show-VoiceDraft($Job, [string]$Transcript) {
    $topicRoute = $Job.route
    if ($topicRoute) {
        if ($topicRoute.group -ne $script:state.forumChat -or $script:state.forumTopics["$($topicRoute.group)/$($Job.reply.thread)"].topic -ne $topicRoute.topic) {return}
        Assert-ForumRights
        $Job.message=Get-ForumJobId $topicRoute.group $Job.message
    }
    if (-not $Transcript.Trim() -or $Transcript.Length -gt 3600) { throw 'Invalid transcript' }
    $id = [guid]::NewGuid().ToString('N')
    $buttons = @(
        @{text=(Get-Label 'send'); callback_data="voice:send:$id"}
        @{text=(Get-Label 'cancel'); callback_data="voice:cancel:$id"}
    )
    $label = Get-Label 'review' @($Job.reply.title)
    $response = Invoke-TopicApi 'sendMessage' @{
        chat_id=$script:config.codexChatId
        text=($label + [Environment]::NewLine + [Environment]::NewLine + $Transcript)
        disable_web_page_preview=$true; reply_markup=@{inline_keyboard=, $buttons}
    }
    $script:voiceDraft = @{
        route=$topicRoute; id=$id; expires=[DateTime]::UtcNow.AddMinutes(5); preview=$response.message_id
        thread=$Job.reply.thread; message=$Job.message; prompt=$Transcript
    }
}

function Clear-ExpiredDraft {
    if (-not $script:voiceDraft -or $script:voiceDraft.expires -gt [DateTime]::UtcNow) { return }
    $destination = if ($script:voiceDraft.route) {$script:voiceDraft.route.group} else {$script:config.codexChatId}
    $preview = $script:voiceDraft.preview
    $script:voiceDraft = $null
    try {
        Invoke-Api 'editMessageText' @{
            chat_id=$destination; message_id=$preview
            text=(Get-Label 'voiceExpired'); reply_markup=@{inline_keyboard=@()}
        } | Out-Null
    } catch { Write-Log 'Could not clear expired voice preview.' }
}

function Update-VoiceReply {
    Clear-ExpiredDraft
    $job = $script:voiceJob
    $topicRoute = $job.route
    if (-not $job -or (-not $job.process.HasExited -and $job.deadline -gt [DateTime]::UtcNow)) { return }
    try {
        if (-not $job.process.HasExited -or $job.process.ExitCode -ne 0) { throw 'Transcription failed' }
        $result = $job.output.Result | ConvertFrom-Json
        Show-VoiceDraft $job $result.text
    } catch {
        Send-TopicText $script:config.codexChatId (Get-Label 'voiceError')
    } finally { Stop-VoiceWorker }
}

function Complete-VoiceReply($Callback, [string]$Choice, [string]$Id) {
    $draft = $script:voiceDraft
    if ($draft.route.group -ne $topicRoute.group -or $draft.route.topic -ne $topicRoute.topic) {return}
    if (-not $draft -or $draft.id -ne $Id -or $draft.preview -ne $Callback.message.message_id -or
        $draft.expires -le [DateTime]::UtcNow -or -not $script:config.allowResume -or -not $script:config.allowVoice) {
        Invoke-Api 'answerCallbackQuery' @{callback_query_id=$Callback.id; text=(Get-Label 'voiceExpired')} | Out-Null
        return
    }
    $script:voiceDraft = $null
    try { Invoke-Api 'answerCallbackQuery' @{callback_query_id=$Callback.id} | Out-Null } catch {}
    $status = Get-Label 'actionCancelled'
    if ($Choice -eq 'send') {
        # Only send to the original Codex thread. Never parse speech as a bot command.
        $delivery=@{}
        $status = Submit-CodexPrompt $draft.thread $draft.prompt $draft.message -Tracking $delivery
        if ($delivery.receipt) {Watch-Delivery $delivery.receipt $draft.thread $draft.preview}
    }
    try {
        Invoke-Api 'editMessageText' @{
            chat_id=$Callback.message.chat.id; message_id=$draft.preview
            text=$status; reply_markup=@{inline_keyboard=@()}
        } | Out-Null
    } catch { Send-TopicText $script:config.codexChatId $status }
}
