# Windows, offline. Run from the trusted bot folder with the same account as Setup.ps1.
param()
$ErrorActionPreference='Stop'
$failed=$false
function Write-Check($Level,$Code,$Message) {
    if ($Level -eq 'FAIL') {$script:failed=$true}
    "[$Level] $Code  $Message"
}
if ($env:OS -ne 'Windows_NT') {
    Write-Check FAIL platform 'Use macos/Doctor.command on macOS.'
    exit 1
}
$root=Join-Path $env:LOCALAPPDATA 'CodexTelegramWindows'
$bot=Join-Path $PSScriptRoot 'Bot.ps1'
Write-Check INFO offline "PowerShell $($PSVersionTable.PSVersion). No network checks or Telegram messages."
try {
    $release=Get-Content -LiteralPath (Join-Path $PSScriptRoot 'Releases.ps1') -Raw -Encoding UTF8
    if ($release -notmatch '\$script:botVersion\s*=\s*\[version\]''([0-9.]+)''') {throw 'version'}
    $version=[version]$Matches[1]
    $source=Get-Content -LiteralPath $bot -Raw -Encoding UTF8
    $modules=[regex]::Matches($source,'Join-Path \$PSScriptRoot ''([A-Za-z0-9_-]+\.ps1)''')
    $files=@('Sessions.cs','messages.json','codex_bridge.py','task_queue.py','task_control.py','library_tools.py','providers.py','UpdateBot.ps1')
    foreach ($module in $modules) {$files+=$module.Groups[1].Value}
    foreach ($name in $files) {
        if (!(Test-Path -LiteralPath (Join-Path $PSScriptRoot $name) -PathType Leaf)) {throw 'file'}
    }
    Write-Check OK installation "Codex Telegram v$version"
} catch {Write-Check FAIL installation 'Missing bot files or invalid version. Extract the complete Windows release again.'}
if (Test-Path -LiteralPath "$env:SystemRoot\System32\curl.exe" -PathType Leaf) {
    Write-Check OK curl 'Windows curl is present.'
} else {Write-Check FAIL curl 'Restore Windows curl.exe before starting the bot.'}

function Invoke-PythonCheck($Python,$Arguments,$Request) {
    $start=[Diagnostics.ProcessStartInfo]::new()
    $start.FileName=$Python
    $start.Arguments=$Arguments
    $start.WorkingDirectory=$PSScriptRoot
    $start.UseShellExecute=$false
    $start.CreateNoWindow=$true
    $start.RedirectStandardInput=$true
    $start.RedirectStandardOutput=$true
    $start.RedirectStandardError=$true
    $process=[Diagnostics.Process]::Start($start)
    try {
        $output=$process.StandardOutput.ReadToEndAsync()
        $errors=$process.StandardError.ReadToEndAsync()
        if ($Request) {$process.StandardInput.WriteLine($Request)}
        $process.StandardInput.Close()
        if (!$process.WaitForExit(10000)) {$process.Kill();throw 'timeout'}
        if ($process.ExitCode) {throw 'probe'}
        return $output.Result.Trim()
    } finally {$process.Dispose()}
}

# Whitelist diagnostic output. Never echo exceptions, JSON, arguments, stderr or bot logs.
$config=$null
try {
    $config=Get-Content -LiteralPath (Join-Path $root 'config.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    if (!$config -or !$config.protectedToken -or [string]$config.codexChatId -notmatch '^[1-9][0-9]+$') {throw 'pair'}
    $secret=ConvertTo-SecureString -String $config.protectedToken
    try {
        if (([Net.NetworkCredential]::new('', $secret)).Password -cnotmatch '^[0-9]+:[a-zA-Z0-9_-]+$') {throw 'token'}
    } finally {$secret.Dispose()}
    Write-Check OK pairing 'Owner and locally protected token are readable. Online validity is untested.'
} catch {Write-Check FAIL pairing 'Check config.json and run Setup.ps1 as the paired Windows user.'}
if ($config) {
    $python=[string]$config.python
    try {
        if ($python -notmatch '^[A-Za-z]:\\(?:[^\\]+\\)*python(?:[0-9.]+)?\.exe$' -or
            !(Test-Path -LiteralPath $python -PathType Leaf)) {throw 'path'}
        $details=Invoke-PythonCheck $python '-B -c "import platform,PIL; from PIL import Image; print(platform.python_version(),PIL.__version__)"'
        if ($details -notmatch '^(\d+\.\d+\.\d+) ([0-9.]+)$' -or [version]$Matches[1] -lt [version]'3.10') {throw 'version'}
        Write-Check OK python "Python $($Matches[1]), Pillow $($Matches[2])"
        try {
            $reply=Invoke-PythonCheck $python '-B codex_bridge.py' '{"op":"hook_status"}' | ConvertFrom-Json
            if ($reply.state -notin 'missing','waiting','recent','unknown') {throw 'response'}
            Write-Check OK bridge 'Local Codex bridge responded.'
            switch ($reply.state) {
                'missing' {Write-Check INFO hook 'Optional PostToolUse hook not configured. See /hooks for immediate prompts.'}
                'unknown' {Write-Check WARN hook 'Cannot read hook configuration. Check hooks.json.'}
                'waiting' {Write-Check INFO hook 'Hook configured. No recent activity seen.'}
                'recent' {Write-Check OK hook 'Recent hook activity detected.'}
            }
        } catch {Write-Check FAIL bridge 'Bridge failed or timed out. Restore the matching Python files and messages.json.'}
    } catch {Write-Check FAIL python 'Check the local Python 3.10+ path and Pillow in the environment chosen in Setup.ps1.'}
}
try {
    $mutex=[Threading.Mutex]::OpenExisting('Local\CodexTelegramWindows')
    $mutex.Dispose()
    Write-Check OK process 'Bot instance detected in this session.'
} catch {Write-Check WARN process 'No accessible bot instance in this session. Start Bot.ps1 if stopped.'}
try {
    $path=Join-Path $root 'state.json'
    if (Test-Path -LiteralPath $path -PathType Leaf) {
        $state=Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json
        if (!$state -or $null -eq $state.offset) {throw 'state'}
        $age=[math]::Floor(([datetime]::UtcNow-(Get-Item -LiteralPath $path).LastWriteTimeUtc).TotalSeconds)
        if ($age -lt 0 -or $age -gt 180) {
            Write-Check WARN state "State age $age s. Check the clock, bot.log and Telegram connectivity."
        } else {Write-Check OK state "State updated $age s ago. This does not confirm delivery."}
    } else {Write-Check INFO state 'No state yet. Start Bot.ps1 after pairing.'}
} catch {Write-Check FAIL state 'Cannot read state.json. Check permissions and restore a valid backup if damaged.'}
try {
    $folder=[Environment]::GetFolderPath('Startup')
    $shell=New-Object -ComObject WScript.Shell
    $found=$false
    foreach ($link in Get-ChildItem -LiteralPath $folder -Filter '*.lnk' -File) {
        $argsText=$shell.CreateShortcut($link.FullName).Arguments
        if ($argsText -and $argsText.IndexOf($bot,[StringComparison]::OrdinalIgnoreCase) -ge 0) {$found=$true;break}
    }
    if ($found) {Write-Check INFO startup 'Shortcut for this bot found in shell:startup.'}
    else {Write-Check INFO startup 'No shortcut for this bot in shell:startup. Manual launch is the default.'}
} catch {Write-Check INFO startup 'Could not inspect optional shell:startup shortcuts.'}
if ($failed) {exit 1}
exit 0
