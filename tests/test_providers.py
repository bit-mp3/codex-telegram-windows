"""CLI adapters tested without a provider account or network."""
import json
from pathlib import Path
import subprocess
import sys
import tempfile
from unittest.mock import patch

sys.path.insert(0, sys.argv[1])
import providers as p


def check_powershell(source):
    script = r"""
$ErrorActionPreference='Stop'
. "$env:PROVIDER_TEST_ROOT/Providers.ps1"
$script:config=@{codexChatId='123';allowResume=$true}
$script:state=@{forumChat='-10042';forumTopics=@{};codexReplies=@{}}
$script:uiLanguage='en'
function Get-CommandRoute($m){return @{group=$m.chat.id;topic=$m.message_thread_id}}
function Get-TopicBinding($group,$topic){return $script:state.forumTopics.Values |Where-Object topic -eq $topic}
function Get-ForumJobId($group,$id){return '9000123456789000000'}
function Save-State {}
function Assert-ForumRights {}
function Send-TopicText($owner,$str){$script:last=$str}
function Invoke-CodexBridge($request){
    $script:req=$request
    return @{status='accepted';thread=('claude/' + 'a'*32)}
}
$m=@{chat=@{id=-10042;type='supergroup'};from=@{id=888};text='/claude hello';is_topic_message=$true;message_thread_id=42;message_id=200}
if (Handle-ProviderMessage $m $null) {throw 'outsider'}
$m.from.id=123
if (!(Handle-ProviderMessage $m $null) -or $req.prompt -ne 'hello' -or $state.forumTopics.Count -ne 1) {throw 'start'}
$m.text='continue'
if (!(Handle-ProviderMessage $m $null) -or $req.thread -ne ('claude/' + 'a'*32)) {throw 'resume'}
$m.text='/stop'
if (!(Handle-ProviderMessage $m $null) -or $req.action -ne 'stop') {throw 'stop'}
$m.chat=@{id=123;type='private'}
$m.text='/gemini status'
if (!(Handle-ProviderMessage $m $null) -or $req.action -ne 'status' -or $req.source -ne 'gemini') {throw 'private'}
"""
    import os
    shell = ["powershell.exe", "-ExecutionPolicy", "RemoteSigned"] if os.name == "nt" else ["pwsh"]
    subprocess.run([*shell, "-NoProfile", "-Command", script],
                   env=dict(os.environ, PROVIDER_TEST_ROOT=str(source.resolve())), check=True)


def check_worker(root):
    jobs = root / "jobs"
    req = dict(source="claude", message="44", action="send", prompt="Hello")
    with patch.object(p, "command", return_value=None):
        assert p.handle_provider(req, jobs, str)["status"] == "missing"
    with patch.object(p, "command", return_value=["cli.exe"]), patch.object(p.subprocess, "Popen") as start:
        first = p.handle_provider(req, jobs, str)
        assert first["status"] == "accepted"
        assert start.return_value.stdin.write.call_args.args[0] == b"Hello"
        assert p.handle_provider(dict(req, action="status"), jobs, str)["status"] == "running"
        assert p.handle_provider(dict(req, action="stop"), jobs, str)["status"] == "stopping"
        assert p.handle_provider(dict(req, thread=first["thread"]), jobs, str)["status"] == "busy"
        assert p.handle_provider(dict(req, thread="claude/../../"), jobs, str)["status"] == "hook"
    path = root / "providers" / first["thread"] / "44"
    assert (path / "stop").exists()
    p.save(path / "result.json", dict(id=first["thread"], key="job/44", at=100,
                                      summary="ok", failed=False, title="Test"))
    assert p.provider_events(jobs, 50, lambda x: {"brief": x})[0]["brief"] == "ok"
    assert not p.provider_events(jobs, 101, lambda x: {})
    with subprocess.Popen([sys.executable, "-c", "import time;time.sleep(10)"],
                          stdin=subprocess.PIPE, stdout=subprocess.PIPE) as run:
        assert p.execute(run, b"task", path / "stop") is None
        assert run.poll() is not None


with tempfile.TemporaryDirectory() as temp:
    check_worker(Path(temp))
check_powershell(Path(sys.argv[1]))
assert p.parse_result("claude", '{"session_id":"abc","result":"hi"}') == ("abc", "hi")
gemini = "\n".join(json.dumps(row) for row in [
    dict(type="init", session_id="abcd"),
    dict(type="message", role="user", content="secret"),
    dict(type="message", role="assistant", content="hello"),
    dict(type="result", status="success"),
])
assert p.parse_result("gemini", gemini) == ("abcd", "hello")
for source in p.NAMES:
    assert p.arguments(source, "abc")[-2:] == ["--resume", "abc"]
    assert "--resume" not in p.arguments(source, None)
    try:
        p.arguments(source, "--invalid")
        raise AssertionError("accepted untrusted option")
    except ValueError:
        pass
print("PASS provider launch, routing, native resume, responses, stop and input validation")
