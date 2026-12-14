param([string]$Source)
$ErrorActionPreference='Stop'
. "$Source/AppCatalog.ps1" -LibraryOnly
$first=Get-CatalogId 'C:\Apps\Alpha.exe'
$second=Get-CatalogId 'C:\Apps\Beta.exe'
if ($first -eq $second -or $first -cnotmatch '^[a-f0-9]{24}$') {throw 'App IDs'}
if ((Test-DesktopApp 'C:\Windows\System32\cmd.exe') -or (Test-DesktopApp '\\server\share\file.exe') -or (Test-DesktopApp 'C:\foo.ps1')) {throw 'Invalid target'}
$script:opened=@()
function Test-AppSession {return $true}
function Get-AppCatalog {
    [pscustomobject]@{name='Alpha';id=$first;target='C:\Apps\Alpha.exe';package=$false}
    [pscustomobject]@{name='Beta';id=$second;target='C:\Apps\Beta.exe';package=$false}
}
function Get-VisibleAppPaths {return 'C:\Apps\Beta.exe'}
function Start-CatalogApp($Entry) { $script:opened+=$Entry.target }
$req=@{mode='selected';allowed=@($first);action='list'}
$list=Invoke-CatalogRequest $req
if ($list.apps.Count -ne 1 -or $list.apps[0].name -ne 'Alpha' -or $list.apps[0].target) {throw 'List filter'}
$req.action='running'
if ((Invoke-CatalogRequest $req).apps.Count) {throw 'Running leak'}
$req.action='open'
$req.id=$second
if ((Invoke-CatalogRequest $req).error -ne 'appsDenied') {throw 'Disallowed launch'}
$req.id=$first
$req.target='C:\Apps\Beta.exe'
if ((Invoke-CatalogRequest $req).opened -ne 'Alpha' -or $opened.Count -ne 1 -or $opened[0] -ne 'C:\Apps\Alpha.exe') {throw 'Launch mapping'}
$req.mode='all'
$req.action='running'
if ((Invoke-CatalogRequest $req).apps[0].name -ne 'Beta') {throw 'Running'}
function Test-AppSession {return $false}
$req.action='open'
if ((Invoke-CatalogRequest $req).error -ne 'appsError' -or $opened.Count -ne 1) {throw 'Session blocked'}
'PASS catalog permissions, app identifiers, running filter and launch dispatch'
