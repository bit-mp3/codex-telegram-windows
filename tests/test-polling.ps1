param([string]$Source)
$ErrorActionPreference='Stop'
function Get-CimInstance { @{LastBootUpTime=[DateTime]::Today} }
$data=(New-Item -ItemType Directory -Path (Join-Path $env:TEMP ([guid]::NewGuid().ToString('N')))).FullName
@{codexChatId='123';chatIds=@('123');botToken='fixture';language='ru';allowResume=$true;allowFiles=$true} | ConvertTo-Json | Set-Content "$data/config.json" -Encoding UTF8
. "$Source/Bot.ps1" -DataRoot $data -LibraryOnly
$script:nextCodexScan=[datetime]::MinValue
$script:scanFailures=0
$script:state.forumChat='-10042'
$script:state.codexSent['t/r']=[DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
$script:state.codexSince=$script:state.codexSent['t/r']-30
$script:state.codexSent['t/r/file/x']=$state.codexSent['t/r']
$script:state.forumTopics['-10042/t']=@{group='-10042';topic=44;turn='r';progress=88}
$script:item=@{id='t';title='demo';at=$state.codexSent['t/r'];turn='r';live=@{fresh=$true;elapsed=45;files=0}}
$state.forumTopics['-10042/t'].last=Format-LiveCard $item
$script:scans=0
$script:other=0
$script:apiCalls=0
function Invoke-Api($Method,$Body){$script:apiCalls++;throw "Unexpected API call $Method"}
function Invoke-CodexBridge($Request){
    if ($Request.op -ne 'scan') {$script:other++;throw "Unexpected Python worker $($Request.op)"}
    $script:scans++
    if ($script:outage) {throw 'fixture offline'}
    if ($script:scans -eq 1 -and !$Request.paused) {throw 'No pause snapshot requested'}
    return [pscustomobject]@{activity=$(if ($script:item) {$script:item});events=@(@{id='t';key='t/r';at=$state.codexSent['t/r'];documents=@(@{id='x'})});paused=@{ok=$true;items=@()}}
}
Invoke-DueCodexScan
Invoke-DueCodexScan
if ($scans -ne 1 -or $other -or $apiCalls -or $scanFailures -or (Get-UpdateTimeout) -ne 3) {throw "Unexpected work or active deadline $scans/$other/$apiCalls/$scanFailures"}
$script:item=$null
$script:nextCodexScan=[datetime]::MinValue
Invoke-DueCodexScan
if ((Get-UpdateTimeout) -ne 5 -or $scanFailures) {throw "idle deadline time=$(Get-UpdateTimeout) fail=$scanFailures active=$script:scanActive calls=$apiCalls other=$other scans=$scans"}
$script:state.incoming['fixture']=@{}
if ((Get-UpdateTimeout) -ne 2) {throw 'album blocked'}
$script:state.incoming.Clear()
$script:outage=$true
foreach ($delay in 5,10,20,40,60,60) {
    $script:nextCodexScan=[datetime]::MinValue
    if ((Get-UpdateTimeout) -ne 0) {throw 'late scan'}
    Invoke-DueCodexScan
    if ([Math]::Ceiling(($script:nextCodexScan-[datetime]::UtcNow).TotalSeconds) -ne $delay) {throw "bad backoff $delay"}
}
$script:outage=$false
$script:nextCodexScan=[datetime]::MinValue
Invoke-DueCodexScan
if ($script:scanFailures -or $apiCalls) {throw "Recovery failed $scanFailures $apiCalls $other $scans"}
'PASS adaptive polling, batched pause status, no redundant requests, retry and recovery'
