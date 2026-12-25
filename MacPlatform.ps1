function Get-MacLabel($Key,[string]$Template) {
    if ($Key -eq 'shareHelp') {
        return @{
            ru='Выдели область на Mac в течение 90 секунд и подтверди отправку в Telegram.'
            en='Select an area on your Mac within 90 seconds and confirm sending it to Telegram.'
            es='Selecciona un área en tu Mac en 90 segundos y confirma el envío a Telegram.'
            de='Wähle auf deinem Mac innerhalb von 90 Sekunden einen Bereich und bestätige den Versand an Telegram.'
            fr='Sélectionnez une zone sur votre Mac dans les 90 secondes et confirmez son envoi à Telegram.'
            pt='Selecione uma área no Mac em até 90 segundos e confirme o envio ao Telegram.'
            uk='Виділи область на Mac протягом 90 секунд і підтвердь надсилання в Telegram.'
        }[$script:uiLanguage]
    }
    return $Template.Replace('Windows','macOS').Replace('Setup.ps1','macos/Install.command').Replace('ПК','Mac').Replace(' PC',' Mac')
}

function Test-MacConsole {
    . (Join-Path $PSScriptRoot 'MacApps.ps1') -LibraryOnly
    return (Test-MacUserSession)
}

function Invoke-MacTool([string]$Program,[string[]]$Arguments,[int]$Seconds) {
    $info=[Diagnostics.ProcessStartInfo]::new($Program)
    $info.UseShellExecute=$false
    $info.RedirectStandardOutput=$true
    foreach ($arg in $Arguments) {$info.ArgumentList.Add($arg)}
    $process=[Diagnostics.Process]::Start($info)
    try {
        $result=$process.StandardOutput.ReadToEndAsync()
        if (!$process.WaitForExit($Seconds*1000)) {$process.Kill(); return $null}
        if ($process.ExitCode -eq 0) {return $result.Result.Trim()}
    } finally {$process.Dispose()}
}

function Confirm-MacAction([string]$Prompt) {
    if (!(Test-MacConsole)) {return $false}
    $program=@"
on run argv
    set reply to display dialog (item 1 of argv) with title "Codex Telegram" buttons {(item 2 of argv), (item 3 of argv)} default button 1 cancel button 1 giving up after 30
    if not (gave up of reply) and (button returned of reply) is (item 3 of argv) then return "approved"
end run
"@
    $result=Invoke-MacTool '/usr/bin/osascript' @('-e',$program,$Prompt,(Get-Label 'cancel'),(Get-Label 'confirm')) 35
    return ($result -ceq 'approved' -and (Test-MacConsole))
}

function Request-MacScreenshot([string]$Owner) {
    $file=Join-Path $DataRoot ([guid]::NewGuid().ToString('N')+'.png')
    try {
        Send-Text $Owner (Get-Label 'shareHelp')
        if (Test-MacConsole) {
            $null=Invoke-MacTool '/usr/sbin/screencapture' @('-i','-s','-x','-t','png',$file) 90
        }
        if (!(Test-Path -LiteralPath $file -PathType Leaf) -or
            (Get-Item -LiteralPath $file).Length -eq 0 -or (Get-Item -LiteralPath $file).Length -gt 10000000 -or
            !(Confirm-MacAction "$(Get-Label 'shareSend') (Telegram $Owner)")) {
            Send-Text $Owner (Get-Label 'shareCancelled')
            return
        }
        if ($room -and (Get-ControlDestination) -ne $Owner) {return}
        Invoke-Api 'sendPhoto' @{chat_id=$Owner} $file | Out-Null
    } finally {if ([IO.File]::Exists($file)) {[IO.File]::Delete($file)}}
}

function Request-MacPower($Action,$Label) {
    if (!$script:config.allowPower -or $Action -notin 'shutdown','reboot') {return}
    if (!(Confirm-MacAction (Get-Label 'powerLocal' @($Label)))) {
        Send-Text (Get-ControlDestination) (Get-Label 'noConsent')
        return
    }
    $program=if ($Action -eq 'shutdown') {'tell application "System Events" to shut down'} else {'tell application "System Events" to restart'}
    & /usr/bin/osascript -e $program | Out-Null
    if ($LASTEXITCODE) {Send-Text (Get-ControlDestination) (Get-Label 'rejected')}
}
