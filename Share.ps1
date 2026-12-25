# The person at the keyboard chooses the pixels to share and approves the image.
function Request-ScreenShare([string]$Owner) {
    if ($IsMacOS) {Request-MacScreenshot $Owner; return}
    Add-Type -AssemblyName System.Windows.Forms
    Add-Type -AssemblyName System.Drawing
    Send-Text $Owner (Get-Label 'shareHelp')
    $form = New-Object Windows.Forms.Form
    $form.Text = (Get-Label 'shareWindow')
    $form.Width = 720
    $form.Height = 500
    $form.KeyPreview = $true
    $form.StartPosition = 'CenterScreen'
    $picture = New-Object Windows.Forms.PictureBox
    $picture.Dock = 'Fill'
    $picture.SizeMode = 'Zoom'
    $send = New-Object Windows.Forms.Button
    $send.Text = (Get-Label 'shareSend')
    $send.Dock = 'Bottom'
    $send.Height = 44
    $send.Enabled = $false
    $send.DialogResult = 'OK'
    $form.Controls.Add($picture)
    $form.Controls.Add($send)
    $form.Add_KeyDown({
        if ($_.Control -and $_.KeyCode -eq 'V' -and [Windows.Forms.Clipboard]::ContainsImage()) {
            $image = [Windows.Forms.Clipboard]::GetImage()
            if ($image) {
                if ($picture.Image) { $picture.Image.Dispose() }
                $picture.Image = $image
                $send.Enabled = $true
            }
        }
    })
    $timer = New-Object Windows.Forms.Timer
    $timer.Interval = 90000
    $timer.Add_Tick({ $form.Close() })
    $file = Join-Path $DataRoot ('share-' + [guid]::NewGuid().ToString('N') + '.png')
    try {
        $timer.Start()
        if ($form.ShowDialog() -ne 'OK' -or -not $picture.Image) {
            Send-Text $Owner (Get-Label 'shareCancelled')
            return
        }
        if ($room -and (Get-ControlDestination) -ne $Owner) {return}
        $picture.Image.Save($file, [Drawing.Imaging.ImageFormat]::Png)
        Invoke-Api 'sendPhoto' @{chat_id=$Owner} $file | Out-Null
    } finally {
        $timer.Dispose()
        if ($picture.Image) { $picture.Image.Dispose() }
        $form.Dispose()
        if ([IO.File]::Exists($file)) { [IO.File]::Delete($file) }
    }
}
