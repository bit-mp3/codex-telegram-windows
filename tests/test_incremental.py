"""Replay a growing Codex journal at awkward boundaries, offline."""
from datetime import datetime, timezone
import json
import os
from pathlib import Path
import sys
import tempfile
from unittest.mock import patch

sys.path.insert(0,sys.argv[1])
import codex_bridge as b

thread = "11111111-2222-4333-8444-555555555555"
def line(kind, at, **fields):
    payload = dict(timestamp=datetime.fromtimestamp(at,timezone.utc).isoformat(),
                   type=kind, payload=fields)
    return (json.dumps(payload,ensure_ascii=False)+"\r\n").encode()

def evt(at, name, **fields):
    return line("event_msg",at,type=name,**fields)

with tempfile.TemporaryDirectory(dir=Path.cwd()) as temp, patch.object(b.time,"time",return_value=200):
    root=Path(temp)
    b.CODEX_HOME=root
    b.JOBS=root/"jobs"
    b.SCAN_CACHE=root/"cache.json"
    path=root/"sessions/2026/01/02"/f"rollout-{thread}.jsonl"
    path.parent.mkdir(parents=True)
    (b.JOBS/"job").mkdir(parents=True)
    (b.JOBS/"job"/"failure.json").write_text("{","utf8")
    initial=line("session_meta",90,id=thread,cwd="project")
    path.write_bytes(initial+evt(100,"task_started",turn_id="one")+
        line("turn_context",101,model="codex",effort="high",turn_id="one")+
        line("response_item",102,type="function_call_output",output="DO_NOT_CACHE"*120000)+
        evt(103,"item_completed",item={"type":"FileChange","status":"completed","changes":{"one":{"type":"add","content":"a\nb"}}})+
        evt(104,"token_count",info={"model_context_window":200,"last_token_usage":{"total_tokens":198}}))
    def append(blob):
        before=path.stat()
        with path.open("ab") as stream:
            stream.write(blob)
        os.utime(path,ns=(before.st_atime_ns,before.st_mtime_ns))
    def read(since=90):
        return b.scan(since,forum=True)
    def cache():
        return json.loads(b.SCAN_CACHE.read_bytes())
    first=read()
    assert first["activity"][0]["live"]["added"]==2
    assert b.SCAN_CACHE.stat().st_size<10000
    offset=path.stat().st_size
    question=line("response_item",105,type="function_call",name="request_user_input_async",
                  call_id="abc",arguments={"questions":[{"title":"Вопрос 🐧","options":["A","B"]}]})
    cut=question.index("🐧".encode())+2
    append(question[:cut])
    assert not read()["events"]
    assert cache()["files"][str(path)]["cursor"]["offset"]==offset
    append(question[cut:])
    positions=[]
    original=b.scan_rows
    def track(stream, end, cursor, questions):
        positions.append(cursor.get("offset"))
        yield from original(stream,end,cursor,questions)
    with patch.object(b,"scan_rows",track):
        second=read()
        assert positions==[offset], "rescanned the old journal"
    assert second["events"][0]["questionTurn"]=="one"
    assert second["usage"]==first["usage"]
    append(line("response_item",106,type="function_call_output",call_id="abc",output="ok"))
    assert read()["events"][0]["prompt"]=="Вопрос 🐧"
    append(line("response_item",107,type="message",role="user",content=[dict(text="<send_user_message_question_reply>abc")]))
    assert not read()["events"]
    append(evt(110,"task_complete",turn_id="one",last_agent_message="first"))
    result=read()
    assert result["events"][0]["edit_stats"]["added"]==2
    key=result["events"][0]["key"]
    append(evt(111,"task_complete",turn_id="one",last_agent_message="duplicate"))
    assert len(read()["events"])==1
    assert b.full_answer({"key":key})["text"]=="first"
    append(evt(112,"task_started",turn_id="two")+evt(120,"task_complete",turn_id="two",last_agent_message="next"))
    assert [e["brief"] for e in read()["events"]]==["first","next"]
    assert len(read(115)["events"])==1
    assert len(read(90)["events"])==2
    for damaged in (None,{"fingerprint":None},{"fingerprint":cache()["files"][str(path)]["fingerprint"]}):
        state=cache()
        state["files"][str(path)]=damaged
        b.SCAN_CACHE.write_text(json.dumps(state),"utf8")
        assert len(read()["events"])==2
    b.SCAN_CACHE.write_text("{","utf8")
    assert len(read()["events"])==2
    assert b.full_answer({"key":key})["text"]=="first"
    path.write_bytes(initial+evt(130,"task_started",turn_id="three"))
    assert not read()["events"]
    path.write_bytes(initial+evt(140,"task_complete",turn_id="four",last_agent_message="fresh "*200))
    current=read()
    assert len(current["events"])==1 and current["events"][0]["key"].endswith("/four")
    assert not b.full_answer({"key":key})
print("PASS incremental scan, same mtime, partial UTF-8, questions, stats, duplicate, rewind, corrupt cache, rewrite")
