param([string]$Source)
$ErrorActionPreference = 'Stop'
function Get-CimInstance { [pscustomobject]@{ LastBootUpTime = [DateTime]::Today } }
$data = Join-Path $PSScriptRoot 'fixture'
New-Item -ItemType Directory $data -Force | Out-Null
[IO.File]::WriteAllText((Join-Path $data 'config.json'), '{"allowFiles":true,"allowResume":true,"botToken":"fixture","chatIds":["123","456"],"codexChatId":"123","codexOwnerSid":"fixture"}')
$stateFile = Join-Path $data 'state.json'
if (Test-Path $stateFile) { Remove-Item -LiteralPath $stateFile }
. (Join-Path $Source 'Bot.ps1') -DataRoot $data -LibraryOnly
$script:apiCalls = @()
$script:bridgeRequests = @()
$script:eventTime = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds() + 1
$script:eventKey = 'turn-1'
$script:telegramOffline = $false
$script:thread = '11111111-2222-4333-8444-555555555555'
function Invoke-Api($Method, $Body) {
    if ($script:telegramOffline) { throw 'Fixture timeout' }
    $script:apiCalls += $Body
    @{ message_id = 10 + $script:apiCalls.Count }
}
function Invoke-CodexBridge([hashtable]$Request) {
    $script:bridgeRequests += $Request
    switch ($Request.op) {
        'scan' { return [pscustomobject]@{ events = @(@{ id=$script:thread; title='Проверка'; key=$script:eventKey; at=$script:eventTime }) } }
        'recent' { return @{ threads=@(@{ id=$script:thread; title='Проверка' }) } }
        'resume' { return @{ accepted=$true; title='Проверка' } }
    }
}
function Assert($Condition, $Case) { if (-not $Condition) { throw "Failed: $Case" } }
function New-Message($Text, $Chat='123', $Sender='123', $Kind='private') {
    @{ chat=@{id=$Chat;type=$Kind}; from=@{id=$Sender}; text=$Text; message_id=100 }
}
Send-CodexNotifications
Send-CodexNotifications
Assert ($script:apiCalls.Count -eq 1) 'duplicate scan'
Assert ($script:apiCalls[0].text -match 'Проверка') 'thread title'
$mockApi = ${function:Invoke-Api}
$mockBridge = ${function:Invoke-CodexBridge}
. (Join-Path $Source 'Bot.ps1') -DataRoot $data -LibraryOnly
${function:Invoke-Api} = $mockApi
${function:Invoke-CodexBridge} = $mockBridge
function Get-ActiveSessions { @() }
Send-CodexNotifications
Assert ($script:apiCalls.Count -eq 1) 'duplicate after restart'
$msg = New-Message "Проверь тесты`nи напиши итог"
$msg.reply_to_message = @{message_id=11}
Handle-Message $msg
Assert ($script:bridgeRequests[-1].thread -eq $script:thread) 'reply targets same thread after restart'
Assert ($script:bridgeRequests[-1].prompt -eq $msg.text) 'multiline prompt'
$count = $script:bridgeRequests.Count
Handle-Message (New-Message "/codex $script:thread todo" '456' '456')
Handle-Message (New-Message "/codex $script:thread todo" '123' '456')
Handle-Message (New-Message "/codex $script:thread todo" '123' '123' 'group')
Assert ($script:bridgeRequests.Count -eq $count) 'commands restricted to owner private chat'
Handle-Message (New-Message '/codex')
Assert ($script:bridgeRequests[-1].op -eq 'recent') 'listing'
Handle-Message (New-Message "/codex $script:thread explicit")
Assert ($script:bridgeRequests[-1].prompt -eq 'explicit') 'explicit routing'
$script:eventKey = 'turn-2'
$script:telegramOffline = $true
try { Send-CodexNotifications } catch {}
Assert (-not $script:state.codexSent.ContainsKey('turn-2')) 'failed delivery remains pending'
$script:telegramOffline = $false
Send-CodexNotifications
Assert ($script:state.codexSent.ContainsKey('turn-2')) 'recovery retries delivery'
$script:config | Add-Member -NotePropertyName codexReplaySince -NotePropertyValue ($script:eventTime - 120)
Send-CodexNotifications
Assert ($script:bridgeRequests[-1].since -eq $script:config.codexReplaySince) 'replay includes previously missed events'
Send-CodexNotifications
Assert ($script:bridgeRequests[-1].since -gt $script:config.codexReplaySince) 'replay advances after one scan'
Write-Output 'PASS: notifications, replay, restart deduplication, retry, owner checks, reply and explicit routing.'
