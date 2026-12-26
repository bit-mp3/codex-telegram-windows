"""Completed answers, oversized payloads, and privacy filters."""
import json
from pathlib import Path
import sys
import tempfile
from datetime import datetime, timezone

sys.path.insert(0,sys.argv[1])
import codex_bridge as b

thread = "11111111-2222-4333-8444-555555555555"
turn = "aaaaaaaa-2222-4333-8444-555555555555"
with tempfile.TemporaryDirectory(dir=Path.cwd()) as temp:
    root = Path(temp)
    b.CODEX_HOME = root
    b.JOBS = root / "jobs"
    log = root / "sessions/2026/01/01" / f"rollout-{thread}.jsonl"
    log.parent.mkdir(parents=True)
    def complete(text):
        records = [dict(type="session_meta",payload=dict(id=thread,cwd=temp)),
                   dict(type="event_msg",timestamp=datetime.now(timezone.utc).isoformat(),
                        payload=dict(type="task_complete",turn_id=turn,last_agent_message=text))]
        log.write_text("".join(json.dumps(r)+"\n" for r in records),"utf-8")
        return b.read_completions(log,{},0)[0]

    assert not complete("Ready").get("long_result")
    data = "First.\n\n"+("Работа 🐧 " * 580)+"\n\n[Docs](https://example.org/a)\n\nDone!"
    event = complete(data)
    assert event.get("long_result"), "Long answer cut to %d characters" % len(event["brief"])
    def read(offset=0):
        return b.full_answer({"key":event["key"],"offset":offset})
    full = read()
    assert full["text"].endswith("Done!") and full["text"].count("🐧")==580
    assert "https://example.org/a" in full["text"]
    assert full["blocks"][-1]["type"]=="details" and "Done!" in str(full["blocks"][-1])
    assert len(str(event)) < 2500
    assert not b.full_answer({"key":thread+"/"+thread})
    sample = "Header\n\n" + "a"*800 + "\n\nA|Token\n---|---\n" + "k|SHOULD_HIDE\n"*200 + "\n\nBottom\npassword=SHOULD_HIDE\nhttps://example.com/?token=SHOULD_HIDE\n<oai-mem-citation>SHOULD_HIDE</oai-mem-citation>"
    event = complete(sample)
    full = read()
    assert "SHOULD_HIDE" not in str(full)+str(event)
    assert "Bottom" in full["text"] and full["text"].count("k | ") == 200
    event = complete("😊"*170000+"FINISH")
    first = read()
    assert not first["blocks"] and first["more"]
    assert len(json.dumps(first)) < 4194304
    last = read(first["next"])
    assert not last["more"] and first["text"]+last["text"]=="😊"*170000+"FINISH"
    event = complete("x"*700+"\n"+chr(96)*3+"python\nprint(123)\n"+chr(96)*3)
    assert "print(123)" in read()["text"]
    fence = chr(96)*3
    event = complete(fence+'json\n{"password": "SHOULD_HIDE with spaces"}\n'+fence)
    assert 'SHOULD_HIDE' not in str(read())
    for lang in b.LABELS["fullAnswer"]:
        b.LANGUAGE=lang
        body=b.answer_parts('Top line ' * 45 + '[Docs](https://example.org) ' + 'text ' * 650 + 'END',0)
        assert body["blocks"][0]["type"] == "paragraph"
        assert body["blocks"][-1]["summary"] == b.label("readMore")
        assert "https://example.org" in str(body["blocks"])
print("PASS complete text, links, tables, code, privacy, large responses and thread/turn isolation")
