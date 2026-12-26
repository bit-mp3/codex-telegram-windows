param([string]$Source)
if ($env:OS -ne 'Windows_NT') {return}
$ErrorActionPreference='Stop'
$root=(New-Item -ItemType Directory -Path (Join-Path $env:TEMP ('Bot diagnostic '+[guid]::NewGuid()))).FullName
$env:LOCALAPPDATA=$root
$env:CODEX_HOME=Join-Path $root 'empty'
$dir=(New-Item -ItemType Directory -Path (Join-Path $root 'CodexTelegramWindows')).FullName
$config=Join-Path $dir 'config.json'
$state=Join-Path $dir 'state.json'
$doctor=Join-Path $Source 'Doctor.ps1'
function Test-Doctor($Code,$Expected) {
    $out=& powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File $doctor 2>&1
    $report=$out -join "\n"
    if ($report -match 'privatefixture|123456789|protectedToken|Bot diagnostic|Traceback') {throw 'Private values in report'}
    if ($LASTEXITCODE -ne $Code) {throw "Unexpected status $LASTEXITCODE. $report"}
    foreach ($fragment in $Expected) {
        if (!$report.Contains($fragment)) {throw "Missing $fragment. $report"}
    }
}
Test-Doctor 1 @('[FAIL] pairing','[INFO] state')
$secret=ConvertTo-SecureString '42:privatefixture' -AsPlainText -Force
$cfg=@{codexChatId='123456789';protectedToken=ConvertFrom-SecureString $secret;python=(Get-Command python.exe -CommandType Application|Select-Object -First 1).Source}
$cfg|ConvertTo-Json|Set-Content -LiteralPath $config -Encoding UTF8
'{"offset":100}'|Set-Content -LiteralPath $state -Encoding UTF8
$before=(Get-FileHash $config).Hash
Test-Doctor 0 @('[OK] pairing','[OK] bridge','[OK] python','[OK] state','[INFO] startup')
if ((Get-FileHash $config).Hash -ne $before) {throw 'Pairing changed'}
(Get-Item $state).LastWriteTimeUtc=[datetime]::UtcNow.AddHours(-1)
$cfg.python='C:\privatefixture\missing.exe'
$cfg.protectedToken='privatefixture'
$cfg|ConvertTo-Json|Set-Content -LiteralPath $config -Encoding UTF8
Test-Doctor 1 @('[FAIL] pairing','[FAIL] python','[WARN] state')
'{"offset":privatefixture'|Set-Content -LiteralPath $state -Encoding UTF8
Test-Doctor 1 @('[FAIL] state')
'PASS Windows offline diagnostics, owner pairing, bridge, stale state, malformed input and redaction'
