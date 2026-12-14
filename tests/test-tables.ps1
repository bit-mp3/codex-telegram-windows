param([string]$Source)
$ErrorActionPreference='Stop'
$data=(New-Item -ItemType Directory -Path (Join-Path $env:TEMP ([guid]::NewGuid().ToString('N')))).FullName
@{codexChatId='123';chatIds=@('123');allowFiles=$true;botToken='fixture'} | ConvertTo-Json | Set-Content "$data/config.json" -Encoding UTF8
. "$Source/Bot.ps1" -DataRoot $data -LibraryOnly
$env:PYTHONIOENCODING='utf8'
$example = @'
import sys
sys.path.insert(0,sys.argv[1])
from codex_bridge import result_content
import json
linked=result_content("[Docs & <info>](https://example.org/a_(b)?x=1&y=2) and [Docs](https://example.net)")
assert linked["brief"]=="Docs & <info> and Docs"
assert linked["brief_html"].startswith('<a href="https://example.org/a_(b)?x=1&amp;y=2">Docs &amp; &lt;info&gt;</a>')
assert linked["result_blocks"][0]["text"][2]["url"]=="https://example.net"
assert result_content("See https://example.com.")["result_blocks"][0]["text"][1]["url"]=="https://example.com"
assert "brief_html" not in result_content("[Local](<C:/my doc (1).txt>) [bad](javascript:alert(1))")
assert "private" not in str(result_content("[link](https://example.org/?token=private)"))
assert "private" not in str(result_content("A|Token\n---|---\nX|[key](https://example.com/private)"))
assert 'href="https://example.com"' in result_content("x"*650+" [link](https://example.com)")["brief_html"]
cell=result_content("A|B\n---|---\nX|[link](https://example.com)")["result_blocks"][0]["cells"][1][1]
assert cell["text"]==[dict(type="url",url="https://example.com",text="link")]
s = result_content("Intro\n\n|Name|Price|\n|---|---:|\n|<A>|12|\n|B|24|\n\nEnd")
assert s["result_blocks"][1]["cells"][1][1]["align"]=="right"
assert "secret-value" not in str(result_content("Name|Token\n---|---\nX|secret-value"))
assert "result_blocks" not in result_content("```\nA | B\n---|---\n1|2\n```")
assert "result_blocks" not in result_content("One | Two\nAnother | row")
wide=result_content("ID|A|B|C|D\n---|---|---|---|---\nX|1|2|3|4")["result_blocks"]
assert len(wide)==2 and wide[1]["cells"][1][0]["text"]=="X"
long=result_content(("A|B\n---|---\n"+("one|two\n"*105)))["result_blocks"]
assert len(long[0]["cells"])==106
pipes=result_content(r"""Item|Value
:---|:---:
a\|b|`x|y`
c|""")["result_blocks"][0]
assert [v['text'] for v in pipes['cells'][1]]==['a|b','x|y']
assert pipes['cells'][2][1]['align']=='center'
print(json.dumps(s))
'@ | python -B - $Source
if ($LASTEXITCODE) {throw 'Parsing failure'}
$script:sample=$example | ConvertFrom-Json
$script:mode='plain'
$script:calls=@()
function Invoke-CodexBridge($Request) {
    if($Request.op -eq 'preview'){return @{numbers=@(1);png='YWJj'}}
    if($Request.op -eq 'document'){return @{data='YWJj'}}
    $item=@{thread='test';key=$script:mode;title='Title';brief=$sample.brief;result_blocks=$sample.result_blocks;at=[DateTimeOffset]::UtcNow.ToUnixTimeSeconds()}
    if($script:mode -eq 'mixed') {
        $item.preview=$true
        $item.documents=@(@{id='doc';path='demo.txt';size=3})
    }
    return [pscustomobject]@{events=@($item)}
}
function Invoke-Api($Method,$Body,$AlbumPaths,$Documents) {
    $script:calls+=$Method
    if ($Method -eq 'sendMessage') {
        if ($Body.text -notlike '*&lt;A&gt;*' -or $Body.text -like '*---*') {throw 'Invalid fallback'}
    } else {
        if ($Method -ne 'sendRichMessage') {throw 'Incorrect API'}
        if ($mode -eq 'reject') {throw 'Telegram API: Bad Request: unsupported'}
        if ($mode -eq 'mixed') {
            $blocks=($Body.rich_message | ConvertFrom-Json).blocks
            if ($blocks[-1].type -ne 'document' -or $blocks[-2].type -ne 'photo') {throw 'Missing media'}
        } else {
            $blocks=($Body | ConvertTo-Json -Depth 8 -Compress | ConvertFrom-Json).rich_message.blocks
        }
        if ($blocks[3].type -ne 'table' -or $blocks[3].cells[2][1].text -ne '24' -or -not $blocks[3].cells[0][1].is_header -or $blocks[4].text -ne 'End') {throw 'Broken table'}
    }
    @{message_id=$script:calls.Count}
}
$script:state.autoPreviews=$true
foreach ($case in 'plain','mixed','reject') { $script:mode=$case; Send-CodexNotifications }
if (($calls -join ',') -ne 'sendRichMessage,sendRichMessage,sendRichMessage,sendMessage') {throw 'Unexpected delivery'}
'PASS: Telegram tables, wide columns, inline code, media and fallback'
