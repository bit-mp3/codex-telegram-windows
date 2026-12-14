param([ValidateSet('ru','en','es','de','fr','pt','uk')][string]$Language='ru')
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'Language.ps1')
$script:uiLanguage = $Language.ToLowerInvariant()
$folder = Join-Path $env:LOCALAPPDATA 'CodexTelegramWindows'
$policy = @{mode='off'; allowed=@()}
while ($true) {
    $choice = ([string](Read-Host (Get-Label 'setupApps'))).Trim()
    if ($choice -in '','0','1','2') { break }
    Write-Host (Get-Label 'setupAppInvalid')
}
if ($choice -eq '2') {
    $policy.mode='all'
} elseif ($choice -eq '1') {
    . (Join-Path $PSScriptRoot 'AppCatalog.ps1') -LibraryOnly
    $catalog = @(Get-AppCatalog | Sort-Object { $_.name },{ $_.id })
    if (!$catalog.Count) {
        Write-Host (Get-Label 'setupAppEmpty')
    } else {
        for ($i=0; $i -lt $catalog.Count; $i++) {
            Write-Host ("{0,3}. {1}" -f ($i+1),$catalog[$i].name)
        }
        while ($true) {
            $inputText = ([string](Read-Host (Get-Label 'setupAppList'))).Trim()
            if (!$inputText) { break }
            $indices = $inputText -split '\s*,\s*'
            if (@($indices | Where-Object { $_ -notmatch '^[1-9][0-9]{0,5}$' -or [int]$_ -gt $catalog.Count }).Count) {
                Write-Host (Get-Label 'setupAppInvalid')
                continue
            }
            $policy.allowed = @($indices | ForEach-Object { $catalog[([int]$_)-1].id } | Sort-Object -Unique)
            $policy.mode='selected'
            break
        }
    }
}
New-Item -ItemType Directory -Force -Path $folder | Out-Null
$path = Join-Path $folder 'apps.json'
$policy | ConvertTo-Json -Depth 3 | Set-Content -LiteralPath "$path.tmp" -Encoding UTF8
Move-Item -LiteralPath "$path.tmp" -Destination $path -Force
