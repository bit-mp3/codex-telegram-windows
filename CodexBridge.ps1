function Invoke-CodexWorker([string]$Request) {
    $start = [Diagnostics.ProcessStartInfo]::new()
    $start.FileName = $script:config.python
    $start.Arguments = '"' + (Join-Path $PSScriptRoot 'codex_bridge.py') + '"'
    $start.UseShellExecute = $false
    $start.CreateNoWindow = $true
    $start.RedirectStandardInput = $true
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardError = $true
    $start.StandardOutputEncoding = [Text.Encoding]::UTF8
    $process = [Diagnostics.Process]::Start($start)
    try {
        $output = $process.StandardOutput.ReadToEndAsync()
        $stderr = $process.StandardError.ReadToEndAsync()
        $bytes = [Text.Encoding]::UTF8.GetBytes($Request)
        $process.StandardInput.BaseStream.Write($bytes, 0, $bytes.Length)
        $process.StandardInput.Close()
        if (-not $process.WaitForExit(20000)) {
            $process.Kill()
            throw 'Codex worker timed out.'
        }
        if ($process.ExitCode -ne 0) { throw 'Codex worker failed.' }
        $output.Result
    } finally { $process.Dispose() }
}

function Invoke-CodexBridge([hashtable]$Request) {
    $Request.language = $script:uiLanguage
    $body = $Request | ConvertTo-Json -Depth 5 -Compress
    return (Invoke-CodexWorker $body) | ConvertFrom-Json
}
