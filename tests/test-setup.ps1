param([string]$Source)
$ErrorActionPreference = 'Stop'
$root = (New-Item -ItemType Directory -Path (Join-Path $env:TEMP ([guid]::NewGuid().ToString('N')))).FullName
$env:LOCALAPPDATA = $root
$env:CODEX_HOME = Join-Path $root 'empty'
Copy-Item "$Source/Setup.ps1","$Source/ConfigureApps.ps1" $root
Copy-Item "$Source/Language.ps1","$Source/messages.json" $root
@'
function Invoke-Api($Method,$Body) {
    switch ($Method) {
        'getMe' { @{id=42;username='fixture_bot'} }
        'getWebhookInfo' { @{url=''} }
        'getUpdates' {
            foreach ($kind in 'group','private') {
                $id=if ($kind -eq 'group') {456} else {123}
                @{update_id=50;message=@{chat=@{id=$id;type=$kind};from=@{id=$id};text="/start $code"}}
            }
        }
        default { throw 'Unexpected call' }
    }
}
'@ | Set-Content "$root/Telegram.ps1"
function Read-Host($Prompt,[switch]$AsSecureString) {
    if ($AsSecureString) { return ConvertTo-SecureString '42:fixture' -AsPlainText -Force }
    if ($global:fixtureAffirmative) {
        $yes=$global:fixtureAffirmative
        $global:fixtureAffirmative=''
        return $yes
    }
    if ($Prompt -like 'Привязать*') { return 'да' }
    return ''
}
$data = Join-Path $root 'CodexTelegramWindows'
foreach ($test in @{fr='oui';de='ja';pt='sim';uk='так';es='sí';en='yes'}.GetEnumerator()) {
    $global:fixtureAffirmative=$test.Value
    & "$root/Setup.ps1" -Language $test.Key 6>$null
    $config = Get-Content "$data/config.json" -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($config.language -ne $test.Key -or $config.allowResume -or $config.allowPower) {throw 'Localized setup'}
}
& "$root/Setup.ps1"
$raw = Get-Content "$data/config.json" -Raw -Encoding UTF8
$cfg = $raw | ConvertFrom-Json
if ($cfg.codexChatId -ne '123' -or $raw.Contains('42:fixture') -or $cfg.allowResume -or $cfg.allowAlerts -or $cfg.allowFiles -or $cfg.allowPower) { throw 'Unsafe settings' }
& "$Source/Bot.ps1" -Check
. "$Source/Bot.ps1" -LibraryOnly
if ($script:state.offset -ne 51) { throw 'Pairing update was not consumed' }
$report = Invoke-CodexBridge @{op='active'}
if (-not $report.pages) {throw 'Python worker failed'}
$script:methods=@()
function Invoke-Api($Method,$Body) {
    $script:methods+=$Method
    if ($Method -eq 'editMessageText' -and $Body.message_id -ne 1) {throw 'Wrong target'}
}
$msg=@{chat=@{type='private';id=123};from=@{id=123};message_id=1;text='/active'}
Handle-Message $msg
$cb=@{message=$msg;from=$msg.from;data='active:0';id='fixture'}
Handle-Callback $cb
$msg.from.id=456
Handle-Callback $cb
if (($methods -join ',') -ne 'sendMessage,editMessageText,answerCallbackQuery') {throw 'Refresh or owner filter failed'}
$msg.from.id=123
$msg.text='/shutdown 10'
Handle-Message $msg
if ($powerConfirmations.Count) {throw 'Disabled timer accepted'}
$script:config.allowPower=$true
Handle-Message $msg
if ($powerConfirmations.Count -ne 1) {throw 'No confirmation'}
$msg.text='/cancel'
Handle-Message $msg
if ($powerConfirmations.Count -or $powerTimer) {throw 'Timer not cancelled'}
'PASS: pairing, encrypted token, defaults, worker, refresh, owner and timer cancellation'
