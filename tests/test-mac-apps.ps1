param([string]$Source)
$ErrorActionPreference='Stop'
. "$Source/MacApps.ps1" -LibraryOnly
$target='/Applications/Example App.app'
$a=Get-MacAppId $target 'com.example.App' 'EXAMPLE'
$b=Get-MacAppId $target 'com.example.App' 'ANOTHER'
if ($a -ceq $b -or $a -cnotmatch '^[a-f0-9]{24}$') {throw 'App identity changed'}
$metadata="Identifier=com.example.App`nTeamIdentifier=EXAMPLE"
if ((ConvertTo-MacAppEntry $target $metadata).id -cne $a) {throw 'Signing identity'}
if (ConvertTo-MacAppEntry $target "Identifier=com.example.App`nTeamIdentifier=not set") {throw 'Missing team'}
if (ConvertTo-MacAppEntry $target "Identifier=com.apple.Terminal`nTeamIdentifier=not set") {throw 'Terminal alias'}
if (!(ConvertTo-MacAppEntry $target "Identifier=com.apple.calculator`nTeamIdentifier=not set")) {throw 'System identity'}
foreach ($path in '/tmp/Beta.app','/Applications/Utilities/Terminal.app','/Applications/Vendor/Alpha.app',
    '/Applications/../Beta.app','/Applications/.hidden.app','/Applications/Fake.app/Contents/MacOS/run','/Applications/Script Editor.app') {
    if (Test-MacAppPath $path) {throw 'Invalid target path'}
}
$script:opened=@()
function Test-MacUserSession {return $true}
function Get-MacCatalog {
    [pscustomobject]@{name='Example App';id=$a;target=$target}
    [pscustomobject]@{name='Beta';id=$b;target='/Applications/Beta.app'}
}
function Get-MacRunningBundles {return '/Applications/Beta.app'}
function Start-MacCatalogApp($Entry) {$script:opened+=$Entry.target;return $true}
$req=@{mode='off';action='list';allowed=@($a)}
if ((Invoke-MacCatalogRequest $req).error -ne 'appsOff') {throw 'Off mode'}
$req.mode='selected'
$result=Invoke-MacCatalogRequest $req
if ($result.apps.Count -ne 1 -or $result.apps[0].name -ne 'Example App' -or $result.apps[0].target) {throw 'Selected list'}
$req.action='running'
if ((Invoke-MacCatalogRequest $req).apps.Count) {throw 'Running leak'}
$req.action='open'
foreach ($bad in $b,'/Applications/Beta.app',($a+' '),('open '+$target),'') {
    $req.id=$bad
    if ((Invoke-MacCatalogRequest $req).error -ne 'appsDenied') {throw 'Disallowed launch'}
}
$req.id=$a
$req.target='/Applications/Beta.app'
if ((Invoke-MacCatalogRequest $req).opened -ne 'Example App' -or $opened.Count -ne 1 -or $opened[0] -ne $target) {throw 'App resolution'}
$req.action='running'
$req.mode='all'
$list=Invoke-MacCatalogRequest $req
if ($list.apps.Count -ne 1 -or $list.apps[0].name -ne 'Beta') {throw 'Running filter'}
function Test-MacUserSession {return $false}
$req.action='open'
if ((Invoke-MacCatalogRequest $req).error -ne 'appsError' -or $opened.Count -ne 1) {throw 'Session blocked'}
'PASS macOS catalog permissions, app identifiers, running filter and launch dispatch'
