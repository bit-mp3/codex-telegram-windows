"""Opt-in, privacy, rendering and delivery retries without network access."""
from pathlib import Path
from unittest.mock import patch
from types import SimpleNamespace
import json
import sys
import tempfile

sys.path.insert(0, sys.argv[1])
import codex_bridge as b

thread = "11111111-2222-4333-8444-555555555555"
calls = []
def post(method, **params):
    calls.append((method, params))
    if method == 'createAccount':
        return {"access_token": "fixture"}
    return {"url": "https://telegra.ph/Codex-01-02"}

with patch.object(b.subprocess, 'run') as command:
    command.return_value = SimpleNamespace(returncode=0, stdout=b'{"ok":true,"result":{"url":"ok"}}')
    assert b.telegraph_api("createPage", access_token="keep-private")["url"] == "ok"
    assert "keep-private" not in repr(command.call_args.args)
    assert b'keep-private' in command.call_args.kwargs['input']
    command.return_value.stdout = b'{"ok":false}'
    try:
        b.telegraph_api("createPage")
        raise AssertionError("Invalid response accepted")
    except ValueError:
        pass

with tempfile.TemporaryDirectory(dir=Path.cwd()) as temp, patch.object(b, "telegraph_api", side_effect=post):
    b.CODEX_HOME = Path(temp)
    b.JOBS = Path(temp) / "jobs"
    log = Path(temp) / "sessions/2026/01/01" / f"rollout-{thread}.jsonl"
    log.parent.mkdir(parents=True)
    def answer(turn, text, since=1700000000000, offset=0):
        rows = [dict(type="session_meta",payload=dict(id=thread,cwd=temp)),
                dict(type="event_msg",timestamp="2026-01-01T10:00:00Z",
                 payload=dict(type="task_complete",turn_id=turn,last_agent_message=text))]
        log.write_text("".join(json.dumps(r)+"\n" for r in rows),"utf-8")
        return b.full_answer(dict(key=thread+"/"+turn, telegraphSince=since,offset=offset))

    data = ("Введение\n\n" + "Пример 🐧 " * 300 + "\n\n[Сайт](https://example.org/a)\n\n"
            "A|B\n---|---\n1|2\n\n```python\nprint('ok')\n```\nКонец\n<oai-mem-citation>HIDDEN</oai-mem-citation>")
    for since in (0, None, True, 1900000000000):
        assert "Конец" in answer("off",data,since)["text"]
    assert answer("partial",data,offset=1)
    for i, sample in enumerate(("b"*1800, "ф"*33000, data+"\ntoken=SECRET", data+"\nC:/Users/User/file",
                                data+"\nhttp://localhost:3000", data+"\nhttps://ex.org/?signature=secret")):
        assert answer(f"skip{i}",sample)["text"]
    assert not calls
    a = answer("first",data)
    assert len(calls)==2, calls
    assert a["blocks"][-1]["text"][0]["url"] in a["text"] and "fixture" not in str(a)
    params = calls[-1][1]
    assert "HIDDEN" not in params["content"] and "Конец" in params["content"]
    nodes = json.loads(params['content'])
    assert any(n["tag"]=="pre" and "print" in str(n) for n in nodes)
    assert any(n["tag"]=="pre" and "1 | 2" in str(n) for n in nodes)
    assert any('https://example.org/a' in str(n) for n in nodes)
    assert answer("first",data)==a and len(calls)==2
    assert answer("second","x"*1801)["text"].endswith("01-02") and len(calls)==3
    with patch.object(b,'telegraph_api',side_effect=TimeoutError) as failed:
        for _ in range(2):
            assert "Конец" in answer("timeout",data)["text"]
        assert failed.call_count==1
    with patch.object(b,'telegraph_api',return_value={"url":"https://telegra.ph.evil.org/foo"}):
        assert "Конец" in answer("fake",data)["text"]
print("PASS Telegraph privacy, transport, opt-in, Unicode, links, tables, code, size, timeout and retries")
