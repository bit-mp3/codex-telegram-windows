# The ZIP is data until its SHA256 matches the exact GitHub asset chosen by the owner.
# Only runtime files at the root of a git archive are installed.
function Expand-VerifiedRelease($Archive,$Stage,$Digest,$Tag) {
    if ($Digest -cnotmatch '\A[a-f0-9]{64}\z' -or
        (Get-FileHash -LiteralPath $Archive -Algorithm SHA256).Hash -ne $Digest) {throw 'Integrity check failed'}
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $zip=[IO.Compression.ZipFile]::OpenRead($Archive)
    try {
        $size=0L
        foreach ($entry in $zip.Entries) {
            if ($entry.FullName -cnotmatch '\A(?:[a-zA-Z][a-zA-Z0-9_-]{0,80}\.(?:ps1|py)|Sessions\.cs|messages\.json)\z') {continue}
            $size+=$entry.Length
            if ($size -gt 16777216) {throw 'Archive too large'}
            $path=Join-Path $Stage $entry.FullName
            [IO.Compression.ZipFileExtensions]::ExtractToFile($entry,$path,$false)
            if ($path -like '*.ps1') {
                $errors=$null
                [Management.Automation.Language.Parser]::ParseFile($path,[ref]$null,[ref]$errors)|Out-Null
                if ($errors) {throw 'Invalid script'}
            }
        }
    } finally {$zip.Dispose()}
    foreach ($name in 'Bot.ps1','Commands.ps1','Releases.ps1','UpdateBot.ps1','messages.json','Sessions.cs','codex_bridge.py','task_control.py') {
        if (!(Test-Path -LiteralPath (Join-Path $Stage $name) -PathType Leaf)) {throw 'Missing runtime file'}
    }
    if ($IsMacOS) {
        foreach ($name in 'MacPlatform.ps1','MacApps.ps1') {
            if (!(Test-Path -LiteralPath (Join-Path $Stage $name) -PathType Leaf)) {throw 'Missing macOS runtime file'}
        }
    }
    $scriptText=Get-Content -LiteralPath (Join-Path $Stage 'Releases.ps1') -Raw -Encoding UTF8
    if (!$scriptText.Contains("`$script:botVersion = [version]'$($Tag.Substring(1))'")) {throw 'Wrong release version'}
}

function Get-UpdateShell {
    if ($IsMacOS) {return (Join-Path $PSHOME 'pwsh')}
    if ($PSVersionTable.PSEdition -eq 'Core') {return (Join-Path $PSHOME 'pwsh.exe')}
    return (Join-Path $PSHOME 'powershell.exe')
}

function Install-BotRuntime($Root,$Stage,$Backup,[scriptblock]$Check) {
    $changed=@()
    try {
        foreach ($entry in Get-ChildItem -LiteralPath $Stage -File) {
            $target=Join-Path $Root $entry.Name
            $old=Join-Path $Backup $entry.Name
            if (Test-Path -LiteralPath $target) {
                if ((Get-Item -LiteralPath $target).Attributes -band [IO.FileAttributes]::ReparsePoint) {throw 'Unsafe runtime path'}
                Copy-Item -LiteralPath $target -Destination $old -ErrorAction Stop
            }
            $changed+=$entry.Name
            Copy-Item -LiteralPath $entry.FullName -Destination $target -Force -ErrorAction Stop
            if ((Get-FileHash -LiteralPath $target).Hash -ne (Get-FileHash -LiteralPath $entry.FullName).Hash) {throw 'Copy failed'}
        }
        & $Check
    } catch {
        foreach ($name in $changed) {
            $old=Join-Path $Backup $name
            $target=Join-Path $Root $name
            if (Test-Path -LiteralPath $old) {Copy-Item -LiteralPath $old -Destination $target -Force}
            elseif (Test-Path -LiteralPath $target) {Remove-Item -LiteralPath $target -Force}
        }
        throw
    }
}

function Start-BotUpdate($Tag,$Digest) {
    if ($Tag -cnotmatch '\Av[0-9]{1,9}\.[0-9]{1,9}\.[0-9]{1,9}\z' -or
        $Digest -cnotmatch '\A[a-f0-9]{64}\z') {throw 'Invalid release'}
    if ($IsMacOS) {
        if ($env:CODEX_TELEGRAM_AGENT -ne '1' -or (& /usr/bin/id -u) -notmatch '^[1-9][0-9]*$') {throw 'Run using the user LaunchAgent'}
    } else {
        $identity=[Security.Principal.WindowsPrincipal]::new([Security.Principal.WindowsIdentity]::GetCurrent())
        if ($identity.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {throw 'Run the public bot without elevation'}
    }
    $dataDir=Split-Path -Parent $script:statePath
    $batch=Join-Path $dataDir ('updates/'+$Tag+'-'+[guid]::NewGuid().ToString('N'))
    $stage=Join-Path $batch 'stage'
    $backup=Join-Path $batch 'backup'
    $archive=Join-Path $batch 'release.zip'
    [IO.Directory]::CreateDirectory($stage)|Out-Null
    [IO.Directory]::CreateDirectory($backup)|Out-Null
    $url="https://github.com/bit-mp3/codex-telegram-windows/releases/download/$Tag/codex-telegram-windows-$Tag.zip"
    $curl=if ($IsMacOS) {'/usr/bin/curl'} else {"$env:SystemRoot\System32\curl.exe"}
    & $curl --disable --silent --fail --location --proto '=https' --proto-redir '=https' --max-redirs 3 --max-time 60 --max-filesize 33554432 --output $archive $url
    if ($LASTEXITCODE -ne 0) {throw 'Download failed'}
    Expand-VerifiedRelease $archive $stage $Digest $Tag
    $shell=Get-UpdateShell
    $bot=Join-Path $PSScriptRoot 'Bot.ps1'
    $arguments='-NoProfile -STA -ExecutionPolicy RemoteSigned -File "{0}" -DataRoot "{1}"' -f $bot,$dataDir
    Install-BotRuntime $PSScriptRoot $stage $backup {
        if ($IsMacOS) {
            & $shell -NoLogo -NoProfile -NonInteractive -File $bot -DataRoot $dataDir -Check | Out-Null
            if ($LASTEXITCODE -ne 0) {throw 'Startup check failed'}
            [IO.File]::WriteAllText((Join-Path $dataDir 'update-ready'),$Tag)
            $script:restartForUpdate=$true
            return
        }
        $probe=Start-Process -FilePath $shell -ArgumentList "$arguments -Check" -WindowStyle Hidden -PassThru -Wait
        if ($probe.ExitCode -ne 0) {throw 'Startup check failed'}
        $env:CODEX_TELEGRAM_UPGRADE=$Tag
        try {
            Start-Process -FilePath $shell -ArgumentList $arguments -WindowStyle Hidden -ErrorAction Stop
            $script:restartForUpdate=$true
        } finally {$env:CODEX_TELEGRAM_UPGRADE=$null}
    }
}
