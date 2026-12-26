param([string]$Source)
$ErrorActionPreference='Stop'
function Get-CimInstance { @{LastBootUpTime=[DateTime]::Today} }
$data=(New-Item -ItemType Directory -Path (Join-Path $env:TEMP ([guid]::NewGuid().ToString('N')))).FullName
@{codexChatId='123';chatIds=@('123');botToken='fixture';language='ru';allowResume=$true;allowFiles=$true} | ConvertTo-Json | Set-Content "$data/config.json" -Encoding UTF8
. "$Source/Bot.ps1" -DataRoot $data -LibraryOnly
$env:PYTHONIOENCODING='utf8'
$env:CODEX_HOME=$data
$env:LOCALAPPDATA=$data
$script:state.forumChat='-10042'
$id='12345678-1234-1234-1234-123456789abc'
$state.forumTopics["-10042/$id"]=@{group='-10042';topic=44;thread=$id}
$dir=New-Item -ItemType Directory -Path "$data/sessions/2026/01/01" -Force
$log=Join-Path $dir.FullName "rollout-sample-$id.jsonl"
@{type='session_meta';payload=@{id=$id;cwd=$data}}|ConvertTo-Json -Compress|Set-Content $log -Encoding UTF8
$script:counter=0
$script:pageFails=0
function Invoke-CodexBridge($Request){
    if ($Request.op -eq 'paused') {return @{ok=$true;items=@()}}
    if ($Request.op -eq 'document') {return @{data='YWJj'}}
    if ($Request.op -eq 'full_answer') {
        $raw=$Request|ConvertTo-Json -Compress| & python -B "$Source/codex_bridge.py"
        return $raw|ConvertFrom-Json
    }
    if ($Request.op -eq 'scan') {
        $event=@{id=$id;key="$id/$case";long_result=$true;edit_stats=@{files=3;added=5;removed=2};title='Title';brief='Short';at=[DateTimeOffset]::UtcNow.ToUnixTimeSeconds()}
        if ($case -eq 'file') {$event.documents=@(@{id='doc';path='demo.pdf';size=3})}
        return [pscustomobject]@{events=@($event)}
    }
}
function Invoke-Api($Method,$Body,$AlbumPaths,$Documents){
    if ($Method -eq 'getChatMember') {return @{status='administrator';can_manage_topics=$true}}
    if ($Body.chat_id -ne -10042 -or $Body.message_thread_id -ne 44){throw 'Wrong topic'}
    if ($Method -eq 'sendRichMessage') {
        if ($case -eq 'reject'){throw 'Telegram API: Bad Request: unsupported'}
        if ($case -eq 'file'){
            $script:docNames=@($Documents.name)
            $script:docPath=$Documents[0].path
            $script:docText=[IO.File]::ReadAllText($docPath)
            $script:blocks=($Body.rich_message|ConvertFrom-Json).blocks
        } else {$script:blocks=$Body.rich_message.blocks}
    } elseif ($Method -eq 'sendMessage') {
        if ($case -eq 'pages' -and $script:pages.Count -eq 1 -and !$script:pageFails) {$script:pageFails++;throw 'temporary'}
        if ($Body.text.Length -gt 4096 -or [char]::IsHighSurrogate($Body.text[-1])) {throw 'Invalid length'}
        if ($script:pages.Count -and $Body.reply_parameters.message_id -ne $script:first) {throw 'Unlinked page'}
        $script:pages+=@($Body.text)
    } else {throw "Unexpected method $Method"}
    $script:counter++
    return @{message_id=$script:counter}
}
foreach ($case in 'detail','file','reject','pages') {
    $script:pages=@()
    $script:first=$script:counter+1
    $script:config.allowFiles=$case -ne 'pages'
    $count=if($case -in 'pages','file'){15100}else{4900}
    $long='Head'+[char]::ConvertFromUtf32(128039)*$count+'END'
    @{type='event_msg';payload=@{type='task_complete';turn_id=$case;last_agent_message=$long}}|ConvertTo-Json -Compress|Add-Content $log -Encoding UTF8
    try {Send-CodexNotifications} catch {if ($case -ne 'pages' -or !$pageFails){throw}}
    Send-CodexNotifications
    if ($case -in 'detail','file' -and $blocks[1].text -notlike '*3 *+5*2*') {throw 'Missing file stats in result'}
    if ($case -eq 'detail'){
        if ($blocks[-1].type -ne 'details' -or $blocks[-1].blocks[-1].text -notlike '*END' -or $counter -ne $first){throw 'Lost end of details'}
    } elseif ($case -eq 'file'){
        if ($docText -ne $long -or $docNames.Count -ne 2 -or $docNames[1] -ne 'demo.pdf' -or (Test-Path $docPath) -or $counter -ne $first){throw 'Bundle failed'}
    } else {
        if ($pages.Count -lt 2 -or !(($pages -join '').EndsWith($long)) -or ($pages -join '').Split('H').Count -ne 2) {throw 'Page loss or replay'}
        if ($state.codexReplies["-10042/44/$counter"].thread -ne $id){throw 'Reply route lost'}
    }
}
'PASS folded result, UTF8 attachment bundle, topic, fallback, page retry, Unicode and reply routing'
