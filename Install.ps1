# Windows quick setup. Keep dependencies local to this copy of the bot.
param([string]$PythonPath,[ValidateSet('ru','en','es','de','fr','pt','uk')][string]$Language='en',
      [switch]$Start)
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'Language.ps1')
$script:uiLanguage=$Language
foreach ($file in 'Setup.ps1','ConfigureApps.ps1','Doctor.ps1','Bot.ps1','codex_bridge.py','Sessions.cs','Telegram.ps1') {
    if (!(Test-Path -LiteralPath (Join-Path $PSScriptRoot $file) -PathType Leaf)) {throw "Missing $file"}
}
if (!(Test-Path -LiteralPath "$env:SystemRoot\System32\curl.exe")) {throw (Get-Label 'curl')}
$venv=Join-Path $PSScriptRoot '.venv'
$python=Join-Path $venv 'Scripts\python.exe'
if (!(Test-Path -LiteralPath $python -PathType Leaf)) {
    if (Test-Path -LiteralPath $venv) {throw 'Incomplete .venv. Use Setup.ps1 -PythonPath with a working environment.'}
    $argsPy=@()
    if (!$PythonPath) {
        $launcher=Get-Command py.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($launcher) {$PythonPath=$launcher.Source;$argsPy=@('-3')}
        else {$PythonPath=(Get-Command python.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1).Source}
    }
    if (!$PythonPath -or !(Test-Path -LiteralPath $PythonPath -PathType Leaf)) {throw (Get-Label 'python')}
    & $PythonPath @argsPy -I -c 'import sys; sys.exit(sys.version_info < (3,10))'
    if ($LASTEXITCODE) {throw (Get-Label 'python')}
    & $PythonPath @argsPy -I -m venv $venv
    if ($LASTEXITCODE) {throw (Get-Label 'python')}
}
# Never run pip against a global interpreter, even if a stale .venv exists.
& $python -I -c 'import pathlib,sys; sys.exit(sys.version_info < (3,10) or sys.prefix == sys.base_prefix or pathlib.Path(sys.prefix).resolve()!=pathlib.Path(sys.argv[1]).resolve())' $venv
if ($LASTEXITCODE) {throw (Get-Label 'python')}
& $python -I -c 'import importlib.util,sys; sys.exit(importlib.util.find_spec(sys.argv[1]) is None)' PIL
if ($LASTEXITCODE) {
    & $python -I -m pip --isolated --disable-pip-version-check install --only-binary=:all: Pillow
    if ($LASTEXITCODE) {throw (Get-Label 'pillow')}
}
$paired=& (Join-Path $PSScriptRoot 'Setup.ps1') -PythonPath $python -Language $Language -PassThru
if ($paired -ne $true) {return}
& (Join-Path $PSScriptRoot 'Doctor.ps1')
if ($LASTEXITCODE) {throw 'Local diagnostics failed. Check the report before starting the bot.'}
if ($Start) { & (Join-Path $PSScriptRoot 'Bot.ps1') }
