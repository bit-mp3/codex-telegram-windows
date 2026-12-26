param([string]$Source)
if ($env:OS -ne 'Windows_NT') {return}
$ErrorActionPreference='Stop'
$root=(New-Item -ItemType Directory -Path (Join-Path $env:TEMP ('Bot installer '+[guid]::NewGuid()))).FullName
$env:LOCALAPPDATA=$root
$env:CODEX_HOME=Join-Path $root 'empty'
Copy-Item "$Source/Install.ps1","$Source/Language.ps1","$Source/messages.json" $root
foreach ($f in 'ConfigureApps.ps1','Sessions.cs','Telegram.ps1','codex_bridge.py') {New-Item -ItemType File -Path "$root/$f"|Out-Null}
@'
param($PythonPath,$Language,[switch]$PassThru)
if (!$PassThru -or $Language -ne 'fr' -or $PythonPath -ne "$PSScriptRoot\.venv\Scripts\python.exe") {throw 'Bad setup arguments'}
if (!$global:decline) {return $true}
'@|Set-Content "$root/Setup.ps1"
'$global:diagnosed=$true; exit 0'|Set-Content "$root/Doctor.ps1"
'if (!$global:diagnosed) {throw "Missing diagnosis"}; $global:launched=$true'|Set-Content "$root/Bot.ps1"
# No downloads, network access, credentials or real bot startup.
python -I -m venv --without-pip "$root/.venv"
if ($LASTEXITCODE) {throw 'Fixture venv'}
New-Item -ItemType File -Path "$root/.venv/Lib/site-packages/PIL.py" | Out-Null
$global:decline=$true
& "$root/Install.ps1" -Language fr -Start
if ($global:diagnosed -or $global:launched) {throw 'Continued after declined pairing'}
$global:decline=$false
& "$root/Install.ps1" -Language fr
if (!$global:diagnosed -or $global:launched) {throw 'Unexpected auto start'}
& "$root/Install.ps1" -Language fr -Start
if (!$global:launched) {throw 'No startup after check'}
'PASS Windows setup with spaces, local environment, cancellation, doctor and optional start'
