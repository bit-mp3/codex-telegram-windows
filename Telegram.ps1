function Invoke-Api([string]$Method, [hashtable]$Body, [string]$PhotoPath, [string[]]$AlbumPaths, [string]$DocumentPath, [string]$DocumentName, [object[]]$Documents) {
    if ($controlTopic -and $Method -like 'send*' -and !$Body.message_thread_id -and
        [string]$Body.chat_id -eq $controlTopic.group) {
        $Body.message_thread_id=$controlTopic.topic
    }
    # Fail over only to an explicitly configured local SOCKS endpoint.
    $port=[int]$script:config.telegramSocksPort
    if ($port -lt 1 -or $port -gt 65535) {$port=0}
    $viaProxy=$port -and $script:preferProxyUntil -gt [datetime]::UtcNow
    try {return Invoke-TelegramTransport @PSBoundParameters -SocksPort $(if ($viaProxy) {$port} else {0})}
    catch {
        # A rate-limit rejection contains a definite retry window. Do not retry
        # an ambiguous send, even after the connection recovers.
        if ($_.Exception.Message -match '^Telegram API: Too Many Requests: retry after ([1-5])$') {
            Start-Sleep -Seconds ([int]$Matches[1])
            return Invoke-TelegramTransport @PSBoundParameters -SocksPort $(if ($viaProxy) {$port} else {0})
        }
        if ($_.Exception.Message -notmatch '^Telegram connection failed \((5|6|7|28|35|52|55|56|97)\)') {throw}
        $code=$Matches[1]
        if (!$port) {
            if ($Method -notmatch '^(get|download)') {throw}
            Start-Sleep -Milliseconds 400
            return Invoke-TelegramTransport @PSBoundParameters -SocksPort 0
        }
        $script:preferProxyUntil=if ($viaProxy) {[datetime]::MinValue} else {[datetime]::UtcNow.AddMinutes(5)}
        # A timed out write may already have reached Telegram. Never replay it here.
        if ($code -in '28','52','55','56' -and $Method -notmatch '^(get|download)') {throw}
        return Invoke-TelegramTransport @PSBoundParameters -SocksPort $(if ($viaProxy) {0} else {$port})
    }
}

function Invoke-TelegramTransport([string]$Method, [hashtable]$Body, [string]$PhotoPath, [string[]]$AlbumPaths, [string]$DocumentPath, [string]$DocumentName, [object[]]$Documents,[int]$SocksPort) {
    # Pass the token over stdin, keeping it out of process command lines.
    $lines = @('silent', 'show-error', 'connect-timeout = 10', 'max-time = 25')
    if ($SocksPort) {$lines += "proxy = `"socks5h://127.0.0.1:$SocksPort`""}
    $binaryDownload = $Method -in 'downloadVoice','downloadAttachment'
    $downloadLimit = if ($Method -eq 'downloadAttachment') { 20000000 } else { 5000000 }
    if ($binaryDownload) {
        if ($Method -eq 'downloadAttachment') {
            if ($Body.file_path -cnotmatch '\A(?:documents|photos|videos|music|audio|animations)/[a-zA-Z0-9_-]+(?:\.[a-zA-Z0-9_-]+)*\z') {
                throw 'Invalid Telegram attachment path'
            }
        } elseif ($Body.file_path -cnotmatch '^voice/[a-zA-Z0-9_-]+\.og[ag]$') { throw 'Invalid voice path' }
        $lines += "url = `"https://api.telegram.org/file/bot$($script:config.botToken)/$($Body.file_path)`""
        $lines += 'fail', "max-filesize = $downloadLimit"
    } else {
        $lines += "url = `"https://api.telegram.org/bot$($script:config.botToken)/$Method`""
    }
    if ($Method -eq 'downloadAttachment') { $lines += 'max-time = 120' }
    if ($PhotoPath -or $AlbumPaths -or $DocumentPath -or $Documents) {
        if ($IsMacOS) {
            foreach ($upload in (@($PhotoPath,$DocumentPath)+@($AlbumPaths)+@($Documents.path))) {
                if ($upload -match '[\x00-\x1f"\\;,]') {throw 'Unsupported upload path'}
            }
        }
        foreach ($key in $Body.Keys) {
            $value = ([string]$Body[$key]).Replace('\', '\\').Replace('"', '\"').Replace("`n", '\n')
            $lines += "form-string = `"$key=$value`""
        }
        if ($DocumentPath) {
            $path = $DocumentPath.Replace('\', '/')
            $name = $DocumentName -replace '[\x00-\x1f"\\/;,]', '_'
            $lines += 'max-time = 120'
            $lines += "form = `"document=@$path;filename=$name;type=application/octet-stream`""
        } elseif ($AlbumPaths -or $Documents) {
            $lines += 'max-time = 120'
            for ($i=0; $i -lt $Documents.Count; $i++) {
                $path = $Documents[$i].path.Replace('\', '/')
                $name = $Documents[$i].name -replace '[\x00-\x1f"\\/;,]', '_'
                $mime = if ($name -match '\.mp3$') {'audio/mpeg'} elseif ($name -match '\.m4a$') {'audio/mp4'} else {'application/octet-stream'}
                $lines += "form = `"doc$i=@$path;filename=$name;type=$mime`""
            }
            for ($i=0; $i -lt $AlbumPaths.Count; $i++) {
                $path = $AlbumPaths[$i].Replace('\', '/')
                $lines += "form = `"image$i=@$path;type=image/png`""
            }
        } else {
            $path = $PhotoPath.Replace('\', '/')
            $lines += "form = `"photo=@$path;type=image/png`""
        }
    } elseif (-not $binaryDownload) {
        $json = $Body | ConvertTo-Json -Depth 14 -Compress
        $json = $json.Replace('\', '\\').Replace('"', '\"')
        $lines += 'header = "Content-Type: application/json; charset=utf-8"'
        $lines += "data = `"$json`""
    }
    $start = [System.Diagnostics.ProcessStartInfo]::new()
    $start.FileName = if ($IsMacOS) {'/usr/bin/curl'} else {"$env:SystemRoot\System32\curl.exe"}
    $start.Arguments = '--disable --config -'
    $start.UseShellExecute = $false
    $start.CreateNoWindow = $true
    $start.RedirectStandardInput = $true
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardError = $true
    $start.StandardOutputEncoding = [System.Text.Encoding]::UTF8
    $process = [System.Diagnostics.Process]::new()
    $process.StartInfo = $start
    try {
        [void]$process.Start()
        if ($binaryDownload) {
            $audio = [IO.MemoryStream]::new()
            $out = $process.StandardOutput.BaseStream.CopyToAsync($audio)
        } else {
            $out = $process.StandardOutput.ReadToEndAsync()
        }
        $err = $process.StandardError.ReadToEndAsync()
        $inputBytes = [System.Text.Encoding]::UTF8.GetBytes(($lines -join "`n") + "`n")
        $process.StandardInput.BaseStream.Write($inputBytes, 0, $inputBytes.Length)
        $process.StandardInput.Close()
        $timeout = if ($Method -eq 'downloadAttachment' -or $DocumentPath -or $AlbumPaths -or $Documents) { 125000 } else { 30000 }
        if (-not $process.WaitForExit($timeout)) { $process.Kill(); throw 'Telegram request timed out.' }
        if ($process.ExitCode -ne 0) { throw "Telegram connection failed ($($process.ExitCode))." }
        if ($binaryDownload) {
            $out.GetAwaiter().GetResult() | Out-Null
            if ($audio.Length -gt $downloadLimit) { throw 'Download too large' }
            return ,$audio.ToArray()
        }
        $response = $out.Result | ConvertFrom-Json
        if (-not $response.ok) { throw "Telegram API: $($response.description)" }
        return $response.result
    } finally {
        if ($binaryDownload -and $audio) { $audio.Dispose() }
        $process.Dispose()
    }
}
function Send-Text([string]$ChatId, [string]$Text) {
    Invoke-Api 'sendMessage' @{ chat_id = $ChatId; text = $Text } | Out-Null
}
