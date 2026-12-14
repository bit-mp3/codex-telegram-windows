param([switch]$LibraryOnly)
function Get-CatalogId([string]$Target) {
    $sha=[Security.Cryptography.SHA256]::Create()
    try {
        $digest=$sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($Target.ToLowerInvariant()))
        return [BitConverter]::ToString($digest,0,12).Replace('-','').ToLowerInvariant()
    } finally { $sha.Dispose() }
}
function Test-AppSession {
    $user=[Security.Principal.WindowsIdentity]::GetCurrent()
    return (!$user.IsSystem -and [Diagnostics.Process]::GetCurrentProcess().SessionId -gt 0 -and
        ![Security.Principal.WindowsPrincipal]::new($user).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator))
}
function Test-DesktopApp([string]$Target) {
    if ($Target -notmatch '^[A-Za-z]:\\[^:"]+\.exe$' -or
        $Target -match '\\(?:unins\w*|setup|install\w*|update|powershell\w*|pwsh|cmd|mshta|cscript|wscript|rundll32|regsvr32|regedit|mmc|wt|bash|wsl|pythonw?|node|conhost|msiexec|taskkill|shutdown)\.exe$') {return $false}
    try {
        if ([IO.DriveInfo]::new($Target.Substring(0,3)).DriveType -ne 'Fixed') {return $false}
        $file=[IO.File]::OpenRead($Target)
        try {
            # Only a Windows GUI executable, never a console tool or script.
            $reader=[IO.BinaryReader]::new($file)
            if ($reader.ReadUInt16() -ne 0x5a4d) {return $false}
            $file.Position=60
            $pe=$reader.ReadUInt32()
            $file.Position=$pe
            if ($reader.ReadUInt32() -ne 0x4550) {return $false}
            $file.Position=$pe+92
            return ($reader.ReadUInt16() -eq 2)
        } finally { $file.Dispose() }
    } catch { return $false }
}
function Get-AppCatalog {
    if (!(Test-AppSession)) {return}
    $map=@{}
    $shell=New-Object -ComObject WScript.Shell
    $folders=@([Environment]::GetFolderPath('Programs'),[Environment]::GetFolderPath('CommonPrograms'))
    foreach($item in Get-ChildItem -LiteralPath $folders -Recurse -Filter '*.lnk' -File -ErrorAction SilentlyContinue) {
        try {
            if ($item.BaseName -match 'uninstall|удален|удалить|деинстал|remove|installer|setup') {continue}
            $link=$shell.CreateShortcut($item.FullName)
            $target=$link.TargetPath
            if (!$target -or ($link.Arguments -and $target -notmatch '\\(?:chrome|msedge|firefox|discord|steam|telegram)\.exe$') -or !(Test-DesktopApp $target)) {continue}
            $id=Get-CatalogId $target
            $name=$item.BaseName -replace '[\x00-\x1f\u202a-\u202e]',''
            if (!$map.ContainsKey($id) -or $name.Length -lt $map[$id].name.Length) {
                $map[$id]=[pscustomobject]@{name=$name;id=$id;target=$target;package=$false}
            }
        } catch {continue}
    }
    foreach($entry in Get-StartApps -ErrorAction SilentlyContinue) {
        $target=$entry.AppID
        if ($target -notmatch '^[A-Za-z0-9._-]+_[a-z0-9]{13}![A-Za-z0-9._-]+$' -or
            $target -match 'WindowsTerminal|AppInstaller|PowerShell|WindowsSubsystemForLinux|Ubuntu|KaliLinux|Debian|CommandPrompt') {continue}
        $id=Get-CatalogId $target
        $map[$id]=[pscustomobject]@{name=($entry.Name -replace '[\x00-\x1f\u202a-\u202e]','');id=$id;target=$target;package=$true}
    }
    $map.Values | Sort-Object name,id
}
function Get-VisibleAppPaths {
    foreach ($proc in Get-Process -ErrorAction SilentlyContinue) {
        try {
            if ($proc.SessionId -eq [Diagnostics.Process]::GetCurrentProcess().SessionId -and $proc.MainWindowHandle -ne 0 -and $proc.Path) { $proc.Path }
        } catch {continue}
    }
}
function Start-CatalogApp($Entry) {
    $start=[Diagnostics.ProcessStartInfo]::new()
    $start.UseShellExecute=$true
    if ($Entry.package) {
        $start.FileName='shell:AppsFolder\'+$Entry.target
    } else {
        $start.FileName=$Entry.target
        $start.WorkingDirectory=[IO.Path]::GetDirectoryName($Entry.target)
    }
    $process=[Diagnostics.Process]::Start($start)
    if ($process) { $process.Dispose() }
}
function Invoke-CatalogRequest($Request) {
    if ($Request.mode -notin 'selected','all') {return @{error='appsOff'}}
    if (!(Test-AppSession)) {return @{error='appsError'}}
    if ($Request.action -notin 'open','running','list') {return @{error='appsDenied'}}
    $apps=@(Get-AppCatalog | Where-Object { $Request.mode -eq 'all' -or $_.id -in $Request.allowed })
    if ($Request.action -eq 'open') {
        $entry=@($apps | Where-Object { $_.id -ceq $Request.id })
        if ($entry.Count -ne 1) {return @{error='appsDenied'}}
        Start-CatalogApp $entry[0]
        return @{opened=$entry[0].name}
    }
    if ($Request.action -eq 'running') {
        $paths=@(Get-VisibleAppPaths)
        $packages=@{}
        foreach ($app in $apps) {
            if (!$app.package) {continue}
            $family=$app.target.Split('!')[0]
            $parts=$family.Split('_')
            foreach ($path in $paths) {
                if ($path -match ('\\'+[regex]::Escape($parts[0])+'_[^\\]+_'+[regex]::Escape($parts[1])+'\\')) {
                    $packages[$app.id]=$true
                }
            }
        }
        $apps=@($apps|Where-Object {$_.target -in $paths -or $packages[$_.id]})
    }
    return @{apps=@($apps | Select-Object id,name)}
}
if (!$LibraryOnly) {
    $ErrorActionPreference='Stop'
    [Console]::InputEncoding=[Text.UTF8Encoding]::new($false)
    [Console]::OutputEncoding=[Text.UTF8Encoding]::new($false)
    try { $response=Invoke-CatalogRequest ([Console]::In.ReadToEnd() | ConvertFrom-Json) }
    catch { $response=@{error='appsError'} }
    [Console]::Out.WriteLine(($response|ConvertTo-Json -Compress -Depth 4))
}
