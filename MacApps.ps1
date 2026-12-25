param(
    [switch]$LibraryOnly,
    [switch]$Configure,
    [ValidateSet('ru','en','es','de','fr','pt','uk')][string]$Language='en'
)

# Only opaque app IDs are accepted over the bridge. All paths originate locally.
function Get-MacAppId([string]$Target,[string]$Identifier,[string]$Team) {
    $sha=[Security.Cryptography.SHA256]::Create()
    try {
        $digest=$sha.ComputeHash([Text.Encoding]::UTF8.GetBytes("$Target`0$Identifier`0$Team"))
        return [BitConverter]::ToString($digest,0,12).Replace('-','').ToLowerInvariant()
    } finally { $sha.Dispose() }
}

function Test-MacUserSession {
    if (!$IsMacOS) {return $false}
    $uid=& /usr/bin/id -u
    if ($LASTEXITCODE -ne 0 -or $uid -notmatch '^[1-9][0-9]*$') {return $false}
    $active=& /usr/bin/stat -f '%u' /dev/console
    return ($LASTEXITCODE -eq 0 -and $active -eq $uid)
}

function Test-MacAppPath([string]$Target) {
    if ($Target -cnotmatch '\A/(System/)?Applications/(Utilities/)?[^/]+\.app\z' -or
        $Target -match '[\p{Cc}\p{Cf}]|/(?:\.|Terminal\.|iTerm\d*\.|Script Editor\.|Automator\.|Install|Uninstall|Setup\.|PowerShell\.)') {return $false}
    foreach ($path in ([IO.Path]::GetDirectoryName($Target),$Target,"$Target/Contents",
            "$Target/Contents/MacOS","$Target/Contents/Info.plist")) {
        try {
            if ([IO.File]::GetAttributes($path) -band [IO.FileAttributes]::ReparsePoint) {return $false}
        } catch {return $false}
    }
    return ([IO.Directory]::Exists("$Target/Contents/MacOS") -and [IO.File]::Exists("$Target/Contents/Info.plist"))
}

function Get-MacAppEntry([string]$Target) {
    if (!(Test-MacAppPath $Target)) {return}
    # Display metadata only during discovery. Revalidate the signature before launch.
    $details=& /usr/bin/codesign -dv --verbose=2 $Target 2>&1
    if ($LASTEXITCODE -ne 0) {return}
    return ConvertTo-MacAppEntry $Target ($details -join "`n")
}

function ConvertTo-MacAppEntry([string]$Target,[string]$Details) {
    if ($details -cnotmatch '(?m)^Identifier=([A-Za-z0-9_.-]+)$') {return}
    $identifier=$Matches[1]
    if ($identifier -match '^(com\.apple\.(Terminal|ScriptEditor2|Automator)|com\.googlecode\.iterm2)$' -or
        $details -cnotmatch '(?m)^TeamIdentifier=([A-Z0-9]+|not set)$') {return}
    $team=$Matches[1]
    if ($team -eq 'not set' -and !$identifier.StartsWith('com.apple.')) {return}
    [pscustomobject]@{
        id=(Get-MacAppId $Target $identifier $team)
        name=[IO.Path]::GetFileNameWithoutExtension($Target)
        target=$Target
    }
}

function Get-MacCatalog {
    $apps=foreach ($dir in '/Applications','/System/Applications','/Applications/Utilities','/System/Applications/Utilities') {
        if (![IO.Directory]::Exists($dir) -or ([IO.File]::GetAttributes($dir) -band [IO.FileAttributes]::ReparsePoint)) {continue}
        foreach ($app in Get-ChildItem -LiteralPath $dir -Directory -Filter '*.app' -ErrorAction SilentlyContinue) {
            Get-MacAppEntry $app.FullName
        }
    }
    $apps | Sort-Object name,id
}

function Start-MacCatalogApp($Entry) {
    $app=Get-MacAppEntry $Entry.target
    if (!$app -or $app.id -cne $Entry.id) {return $false}
    & /usr/bin/codesign --verify --strict '-R=anchor apple generic' $app.target 2>$null
    if ($LASTEXITCODE -ne 0 -or !(Test-MacUserSession)) {return $false}
    & /usr/bin/open $app.target >$null 2>&1
    return ($LASTEXITCODE -eq 0)
}

function Get-MacRunningBundles {
    $uid=& /usr/bin/id -u
    if ($LASTEXITCODE -ne 0 -or $uid -notmatch '^[1-9][0-9]*$') {throw 'No user session'}
    # Do not request arguments, window titles or process environments.
    $lines=& /bin/ps -ww -U $uid -o comm=
    if ($LASTEXITCODE -ne 0) {throw 'Process list unavailable'}
    foreach ($line in $lines) {
        if ($line -cmatch '^(/(?:System/)?Applications/(?:Utilities/)?[^/]+\.app)/Contents/MacOS/[^/]+$') {$Matches[1]}
    }
}

function Invoke-MacCatalogRequest($Request) {
    if ($Request.mode -cnotin 'all','selected') {return @{error='appsOff'}}
    if ($Request.action -cnotin 'list','running','open' -or
        ($Request.action -eq 'open' -and $Request.id -cnotmatch '\A[a-f0-9]{24}\z')) {return @{error='appsDenied'}}
    if (!(Test-MacUserSession)) {return @{error='appsError'}}
    $apps=@(Get-MacCatalog | Where-Object {$Request.mode -eq 'all' -or $_.id -cin $Request.allowed})
    if ($Request.action -eq 'open') {
        $app=@($apps | Where-Object {$_.id -ceq $Request.id})
        if ($app.Count -ne 1 -or !(Start-MacCatalogApp $app[0])) {return @{error='appsDenied'}}
        return @{opened=$app[0].name}
    }
    if ($Request.action -eq 'running') {
        $running=@(Get-MacRunningBundles)
        $apps=@($apps | Where-Object {$_.target -cin $running})
    }
    return @{apps=@($apps | Select-Object id,name)}
}

if ($LibraryOnly) {return}
$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$false
if ($Configure) {
    if (!(Test-MacUserSession)) {throw 'Run in your active Mac session.'}
    . (Join-Path $PSScriptRoot 'MacPlatform.ps1')
    . (Join-Path $PSScriptRoot 'Language.ps1')
    $script:uiLanguage=$Language.ToLowerInvariant()
    $instructions=@{
        en='Remote app launch and running list. 0 disabled (default), 1 selected apps, 2 all supported apps including future additions'
        ru='Запуск приложений и список запущенных. 0 выключить (по умолчанию), 1 выбранные, 2 все поддерживаемые, включая будущие'
        de='Apps starten und laufende Apps anzeigen. 0 aus (Standard), 1 ausgewählte, 2 alle unterstützten, auch künftige'
        es='Abrir apps y ver las activas. 0 desactivado (predeterminado), 1 elegidas, 2 todas las compatibles, incluidas las futuras'
        fr='Lancer et lister les apps actives. 0 désactivé (par défaut), 1 sélection, 2 toutes les apps compatibles, y compris les futures'
        pt='Abrir apps e listar as ativas. 0 desativado (padrão), 1 selecionadas, 2 todas as compatíveis, inclusive futuras'
        uk='Запуск програм і список запущених. 0 вимкнути (типово), 1 вибрані, 2 усі підтримувані, включно з майбутніми'
    }
    $policy=@{mode='off';allowed=@()}
    do {$choice=([string](Read-Host $instructions[$script:uiLanguage])).Trim()} until ($choice -in '','0','1','2')
    if ($choice -eq '2') {$policy.mode='all'}
    if ($choice -eq '1') {
        $catalog=@(Get-MacCatalog)
        if (!$catalog.Count) {Write-Host (Get-Label 'setupAppEmpty')}
        for ($i=0;$i -lt $catalog.Count;$i++) {Write-Host ("{0,3}. {1}" -f ($i+1),$catalog[$i].target)}
        while ($catalog.Count) {
            $entry=([string](Read-Host (Get-Label 'setupAppList'))).Trim()
            if (!$entry) {break}
            $indices=$entry -split '\s*,\s*'
            if (@($indices | Where-Object {$_ -notmatch '^[1-9][0-9]{0,5}$' -or [int]$_ -gt $catalog.Count}).Count) {
                Write-Host (Get-Label 'setupAppInvalid')
                continue
            }
            $policy.allowed=@($indices | ForEach-Object {$catalog[([int]$_)-1].id} | Sort-Object -Unique)
            $policy.mode='selected'
            break
        }
    }
    $dir=Join-Path $HOME 'Library/Application Support/CodexTelegram'
    [IO.Directory]::CreateDirectory($dir) | Out-Null
    $path=Join-Path $dir 'apps.json'
    $tmp=Join-Path $dir ([guid]::NewGuid().ToString('N')+'.tmp')
    [IO.File]::WriteAllText($tmp,($policy|ConvertTo-Json -Compress))
    [IO.File]::SetUnixFileMode($tmp,[IO.UnixFileMode]384)
    [IO.File]::Move($tmp,$path,$true)
    return
}

[Console]::InputEncoding=[Text.UTF8Encoding]::new($false)
[Console]::OutputEncoding=[Text.UTF8Encoding]::new($false)
try {$response=Invoke-MacCatalogRequest ([Console]::In.ReadToEnd() | ConvertFrom-Json)}
catch {$response=@{error='appsError'}}
[Console]::Out.WriteLine(($response|ConvertTo-Json -Depth 4 -Compress))
