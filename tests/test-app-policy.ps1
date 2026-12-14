param([string]$Source)
$ErrorActionPreference='Stop'
$data=(New-Item -ItemType Directory -Path (Join-Path $env:TEMP ([guid]::NewGuid().ToString('N')))).FullName
$env:LOCALAPPDATA=$data
Copy-Item "$Source/ConfigureApps.ps1","$Source/Language.ps1","$Source/messages.json" $data
@'
param([switch]$LibraryOnly)
function Get-AppCatalog {
    @{id=('a'*24);name='App A'}
    @{id=('b'*24);name='App B'}
}
'@ | Set-Content "$data/AppCatalog.ps1"
function Read-Host($Prompt) { return $global:appAnswers.Dequeue() }
function Read-TestPolicy($answers) {
    $global:appAnswers=[Collections.Queue]::new([object[]]$answers)
    & "$data/ConfigureApps.ps1" -Language en 6>$null
    return Get-Content "$data/CodexTelegramWindows/apps.json" -Raw | ConvertFrom-Json
}
if ((Read-TestPolicy @('')).mode -ne 'off') {throw 'Default not off'}
if ((Read-TestPolicy @('2')).mode -ne 'all') {throw 'All'}
$policy=Read-TestPolicy @('3','1','1,99','2,2')
if ($policy.mode -ne 'selected' -or $policy.allowed.Count -ne 1 -or $policy.allowed[0] -ne ('b'*24)) {throw 'Selection'}
if ((Read-TestPolicy @('1','')).mode -ne 'off') {throw 'Empty selection'}
'PASS local setup defaults, all, selection, invalid entries, revocation'
