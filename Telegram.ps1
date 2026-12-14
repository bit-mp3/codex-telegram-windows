function Invoke-Api([string]$Method, [hashtable]$Body, [string]$PhotoPath, [string[]]$AlbumPaths, [string]$DocumentPath, [string]$DocumentName, [object[]]$Documents) {
    # Pass the token over stdin, keeping it out of process command lines.
    $lines = @('silent', 'show-error', 'connect-timeout = 10', 'max-time = 25')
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
                $lines += "form = `"doc$i=@$path;filename=$name;type=application/octet-stream`""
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
    $start.FileName = "$env:SystemRoot\System32\curl.exe"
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
