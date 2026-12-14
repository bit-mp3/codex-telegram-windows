$script:labels = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'messages.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$script:uiLanguage = 'ru'

function Get-Label([string]$Key, [object[]]$Values = @()) {
    $template = $script:labels.$Key.($script:uiLanguage)
    if (-not $template) { throw "Missing translation: $Key" }
    return [string]::Format($template, $Values)
}

function Set-BotLanguage([string]$Code) {
    if ($Code -notin 'ru','en','es') { return }
    $script:uiLanguage = $Code.ToLowerInvariant()
    $script:state.language = $script:uiLanguage
    $script:menuSet = $false
    Save-State
}

function Show-Languages($Owner) {
    $row = @(
        @{text='Русский';callback_data='lang:ru'}
        @{text='English';callback_data='lang:en'}
        @{text='Español';callback_data='lang:es'}
    )
    Invoke-Api 'sendMessage' @{chat_id=$Owner; text=(Get-Label 'language');reply_markup=@{inline_keyboard=, $row}} | Out-Null
}
