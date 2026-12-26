# Set this to the stable version shipped with the source tree before tagging it.
$script:botVersion = [version]'0.16.0'
$script:nextReleaseCheck = [DateTime]::MinValue

. (Join-Path $PSScriptRoot 'UpdateBot.ps1')

function Get-PublicRelease {
    # No bot token, GitHub credentials, chat ID or local state goes to GitHub.
    $curl=if ($IsMacOS) {'/usr/bin/curl'} else {"$env:SystemRoot\System32\curl.exe"}
    $json = & $curl --disable --silent --fail --max-time 6 --max-filesize 1048576 --user-agent 'CodexTelegramWindows' 'https://api.github.com/repos/bit-mp3/codex-telegram-windows/releases/latest'
    if ($LASTEXITCODE -ne 0) { throw 'GitHub release check failed' }
    return ($json -join "`n") | ConvertFrom-Json
}

function Set-ReleaseAlerts($Owner, $Mode) {
    if ($Mode) {
        $script:state.releaseMuted = $Mode -eq 'off'
        Save-State
        if (!$script:state.releaseMuted) { $script:nextReleaseCheck = [DateTime]::MinValue }
    }
    $key = if ($script:state.releaseMuted) { 'updatesOff' } else { 'updatesOn' }
    Send-Text $Owner (Get-Label $key @("v$script:botVersion"))
    if (!$Mode -and !$script:state.releaseMuted) {
        $script:nextReleaseCheck=[DateTime]::MinValue
        Update-ReleaseAlerts -Manual
    }
}

function Update-ReleaseAlerts([switch]$Manual) {
    $owner = [string]$script:config.codexChatId
    if ($owner -notmatch '^[1-9][0-9]+$' -or $script:state.releaseMuted -or
        [DateTime]::UtcNow -lt $script:nextReleaseCheck) { return }
    $script:nextReleaseCheck = [DateTime]::UtcNow.AddMinutes(15)
    try {
        $release = Get-PublicRelease
        if ($release.draft -ne $false -or $release.prerelease -ne $false) { return }
        $tag = [string]$release.tag_name
        if ($tag -cnotmatch '\Av?((?:0|[1-9][0-9]{0,8})(?:\.(?:0|[1-9][0-9]{0,8})){2})\z') { return }
        $version = [version]$Matches[1]
        if ($version -le $script:botVersion) { return }
        $last = $script:state.releaseNotified
        if (!$Manual -and $last -and $version -le [version]$last) { return }
        $body = @{chat_id=(Get-ControlDestination);parse_mode='HTML';reply_markup=(Get-ReleaseButtons $release $tag)}
        $body.text=(Get-Label 'releaseNotice' @("v$version","v$script:botVersion"))
        $sent = Invoke-Api 'sendMessage' $body
        if (!$sent.message_id) { throw 'Missing Telegram acknowledgement' }
        $script:state.releaseNotified = [string]$version
        Save-State
    } catch { Write-Log 'Release check or delivery failed. Will retry later.' }
}

function Get-UpdateLabel($Index) {
    $labels=@{
        ru='Установить|Скачиваю и проверяю обновление|Установка не удалась. Проверь /updates|Установлена версия'
        en='Install|Downloading and verifying the update|Update failed. Check /updates|Installed version'
        de='Installieren|Update wird geladen und geprüft|Update fehlgeschlagen. Prüfe /updates|Installierte Version'
        es='Instalar|Descargando y verificando la actualización|Error de actualización. Consulta /updates|Versión instalada'
        fr='Installer|Téléchargement et vérification de la mise à jour|Échec de la mise à jour. Voir /updates|Version installée'
        pt='Instalar|Baixando e verificando a atualização|Falha ao atualizar. Consulte /updates|Versão instalada'
        uk='Встановити|Завантажую та перевіряю оновлення|Не вдалося оновити. Перевір /updates|Встановлено версію'
    }
    return $labels[$script:uiLanguage].Split('|')[$Index]
}

function Get-UpdateDigest($Release,$Tag) {
    if ($Tag -cnotmatch '\Av\d{1,9}\.\d{1,9}\.\d{1,9}\z' -or $Release.tag_name -cne $Tag -or
        $Release.draft -ne $false -or $Release.prerelease -ne $false) {return}
    $name="codex-telegram-windows-$Tag.zip"
    $assets=@($Release.assets | Where-Object {$_.name -ceq $name})
    if ($assets.Count -ne 1 -or $assets[0].state -ne 'uploaded' -or
        $assets[0].size -lt 1 -or $assets[0].size -gt 33554432) {return}
    if ($assets[0].digest -cmatch '\Asha256:([a-f0-9]{64})\z') {return $Matches[1]}
}

function Get-ReleaseButtons($Release,$Tag) {
    $link=@{text=(Get-Label 'releaseLink');url="https://github.com/bit-mp3/codex-telegram-windows/releases/tag/$Tag"}
    $row=@($link)
    $digest=Get-UpdateDigest $Release $Tag
    if ($digest -and 'updates' -notin $script:state.disabledCommands) {
        $row+=@{text="$(Get-UpdateLabel 0) $Tag";style='success';callback_data="update:$Tag/$($digest.Substring(0,24))"}
    }
    return @{inline_keyboard=, $row}
}

function Invoke-ReleaseCallback($Callback) {
    $owner=[string]$script:config.codexChatId
    $chat=$Callback.message.chat
    if (!$owner -or $Callback.from.is_bot -or [string]$Callback.from.id -ne $owner) {return}
    if ($chat.type -eq 'private') {
        if ([string]$chat.id -ne $owner) {return}
    } elseif ($chat.type -ne 'supergroup' -or [string]$chat.id -ne (Get-ControlDestination)) {return}
    if ($Callback.data -cnotmatch '\Aupdate:(v[0-9]{1,9}\.[0-9]{1,9}\.[0-9]{1,9})/([a-f0-9]{24})\z') {return}
    $tag=$Matches[1]
    $prefix=$Matches[2]
    try {
        Invoke-Api 'answerCallbackQuery' @{callback_query_id=$Callback.id;text=(Get-UpdateLabel 1)} | Out-Null
        if ([version]$tag.Substring(1) -le $script:botVersion) {throw 'Already installed'}
        $digest=Get-UpdateDigest (Get-PublicRelease) $tag
        if (!$digest -or !$digest.StartsWith($prefix)) {throw 'Asset changed'}
        Start-BotUpdate $tag $digest
    } catch {
        Write-Log 'Update failed. Check the release package and installation directory.'
        Send-Text $chat.id (Get-UpdateLabel 2)
    }
}

function Confirm-ReleaseStartup {
    if ($IsMacOS) {
        $marker=Join-Path (Split-Path -Parent $script:statePath) 'update-ready'
        if (!(Test-Path -LiteralPath $marker -PathType Leaf) -or [IO.File]::ReadAllText($marker) -ne "v$script:botVersion") {return}
        [IO.File]::Delete($marker)
        $env:CODEX_TELEGRAM_UPGRADE="v$script:botVersion"
    }
    if ($env:CODEX_TELEGRAM_UPGRADE -eq "v$script:botVersion") {
        $env:CODEX_TELEGRAM_UPGRADE=$null
        try {Send-Text (Get-ControlDestination) "$(Get-UpdateLabel 3) v$script:botVersion"} catch {Write-Log 'Update confirmation failed.'}
    }
}
